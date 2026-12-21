-- 사전 검색 패키지와 상품 ID 확인 함수. 기존 객체를 교체하지 않는다.
-- 먼저 01_schema.sql부터 03_metadata.sql까지 완료한다.
WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON

-- 정규화, 값 검색, 질문 용어 해석에 사용하는 공통 함수 목록
CREATE PACKAGE POC_STANDARD AUTHID CURRENT_USER AS
    FUNCTION norm(p_text VARCHAR2) RETURN VARCHAR2;
    FUNCTION setting(p_key VARCHAR2) RETURN VARCHAR2;
    FUNCTION prompt_text(p_key VARCHAR2) RETURN CLOB;
    FUNCTION resolve_value(p_domain VARCHAR2, p_term VARCHAR2) RETURN CLOB;
    FUNCTION scan_question(p_question VARCHAR2) RETURN CLOB;
    FUNCTION planning_context(p_question VARCHAR2) RETURN CLOB;
    FUNCTION question_hints(p_question VARCHAR2) RETURN CLOB;
    FUNCTION normalize_plan(p_plan CLOB, p_question VARCHAR2) RETURN CLOB;
    FUNCTION localized_rows(p_rows CLOB, p_plan CLOB, p_question VARCHAR2) RETURN CLOB;
    FUNCTION answer_report(p_rows CLOB, p_plan CLOB, p_question VARCHAR2) RETURN CLOB;
END;
/
SHOW ERRORS PACKAGE POC_STANDARD
DECLARE
  n NUMBER;
BEGIN
  SELECT COUNT(*) INTO n FROM user_objects
   WHERE object_name = 'POC_STANDARD' AND object_type = 'PACKAGE' AND status = 'VALID';
  IF n <> 1 THEN
    RAISE_APPLICATION_ERROR(-20606, 'Check compilation of PACKAGE POC_STANDARD.');
  END IF;
END;
/

-- 사전과 업무 정의를 조회해 후보, 기준값, 지표와 집계를 구성한다.
CREATE PACKAGE BODY POC_STANDARD AS
    FUNCTION norm(p_text VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        RETURN REGEXP_REPLACE(UPPER(TRIM(p_text)), '[[:space:][:punct:]]+', '');
    END;
    FUNCTION setting(p_key VARCHAR2) RETURN VARCHAR2 IS
        l_value VARCHAR2(4000);
    BEGIN
        SELECT setting_value INTO l_value FROM POC_SETTING WHERE setting_key = p_key;
        RETURN l_value;
    END;
    FUNCTION prompt_text(p_key VARCHAR2) RETURN CLOB IS
        l_value CLOB;
    BEGIN
        SELECT prompt_text INTO l_value FROM POC_PROMPT WHERE prompt_key = p_key;
        RETURN l_value;
    END;
    FUNCTION occurs(p_question VARCHAR2, p_alias VARCHAR2, p_mode VARCHAR2) RETURN BOOLEAN IS
    BEGIN
        IF p_question IS NULL OR p_alias IS NULL THEN RETURN FALSE; END IF;
        IF p_mode = 'CODE' THEN
            RETURN REGEXP_LIKE(UPPER(p_question), '(^|[^A-Z0-9_])' || UPPER(p_alias) || '([^A-Z0-9_]|$)');
        END IF;
        RETURN INSTR(norm(p_question), norm(p_alias)) > 0;
    END;
    FUNCTION resolve_value(p_domain VARCHAR2, p_term VARCHAR2) RETURN CLOB IS
        l_out JSON_OBJECT_T := JSON_OBJECT_T();
        l_matches JSON_ARRAY_T := JSON_ARRAY_T();
        l_item JSON_OBJECT_T;
        l_key VARCHAR2(1000) := norm(p_term);
        l_exact NUMBER;
        l_total NUMBER := 0;
        l_best NUMBER := 0;
        l_second NUMBER := 0;
        l_limit NUMBER;
        l_min NUMBER;
        l_gap NUMBER;
        l_length NUMBER;
    BEGIN
        SELECT number_value INTO l_limit FROM POC_AI_POLICY WHERE policy_key = 'candidate_rows';
        SELECT number_value INTO l_min FROM POC_AI_POLICY WHERE policy_key = 'match_min_score';
        SELECT number_value INTO l_gap FROM POC_AI_POLICY WHERE policy_key = 'match_min_gap';
        SELECT number_value INTO l_length FROM POC_AI_POLICY WHERE policy_key = 'match_min_length';
        SELECT COUNT(DISTINCT value_key) INTO l_exact FROM POC_STD_ALIAS
        WHERE domain_key = p_domain AND alias_norm = l_key;
        FOR r IN (
            WITH scores AS (
                SELECT a.value_key, MAX(FUZZY_MATCH(LEVENSHTEIN, l_key, a.alias_norm)) AS score
                FROM POC_STD_ALIAS a WHERE a.domain_key = p_domain GROUP BY a.value_key
            )
            SELECT v.value_key, v.db_value, v.ko_name, v.en_name, s.score,
                   COUNT(*) OVER() AS total_count
            FROM scores s JOIN POC_STD_VALUE v ON v.domain_key = p_domain AND v.value_key = s.value_key
            WHERE (l_exact > 0 AND s.score = 100) OR (l_exact = 0 AND s.score >= 50)
            ORDER BY s.score DESC, v.value_key
            FETCH FIRST l_limit ROWS ONLY
        ) LOOP
            l_total := r.total_count;
            IF l_matches.get_size() = 0 THEN l_best := r.score;
            ELSIF l_matches.get_size() = 1 THEN l_second := r.score; END IF;
            l_item := JSON_OBJECT_T();
            l_item.put('value_key', r.value_key);
            l_item.put('db_value', r.db_value);
            l_item.put('ko_name', r.ko_name);
            l_item.put('en_name', r.en_name);
            l_item.put('score', r.score);
            l_matches.append(l_item);
        END LOOP;
        l_out.put('domain', p_domain);
        l_out.put('input_term', p_term);
        l_out.put('matches', l_matches);
        l_out.put('match_count', l_total);
        l_out.put('returned_count', l_matches.get_size());
        l_out.put('truncated', l_total > l_matches.get_size());
        l_out.put('best_score', l_best);
        l_out.put('score_gap', l_best-l_second);
        IF (l_exact > 0 AND l_total = 1) OR
           (l_exact = 0 AND LENGTH(l_key) >= l_length AND l_best >= l_min AND l_best-l_second >= l_gap) THEN
            l_out.put('status', 'MATCH');
        ELSIF l_total > 0 THEN l_out.put('status', 'AMBIGUOUS');
        ELSE l_out.put('status', 'NOT_FOUND'); END IF;
        RETURN l_out.to_clob();
    END;
    FUNCTION scan_question(p_question VARCHAR2) RETURN CLOB IS
        TYPE t_seen IS TABLE OF BOOLEAN INDEX BY VARCHAR2(600);
        l_seen t_seen;
        l_spans JSON_ARRAY_T := JSON_ARRAY_T();
        l_bindings JSON_ARRAY_T := JSON_ARRAY_T();
        l_out JSON_OBJECT_T := JSON_OBJECT_T();
        l_span JSON_OBJECT_T;
        l_item JSON_OBJECT_T;
        l_position PLS_INTEGER;
        l_raw_position PLS_INTEGER;
        l_contained BOOLEAN;
        l_q VARCHAR2(32767) := norm(p_question);
        l_signature VARCHAR2(600);
    BEGIN
        IF p_question IS NULL THEN RETURN '{"bindings":[]}'; END IF;
        FOR r IN (
            SELECT a.*, v.db_value, v.ko_name, v.en_name, d.field_key
            FROM POC_STD_ALIAS a
            JOIN POC_STD_VALUE v ON v.domain_key = a.domain_key AND v.value_key = a.value_key
            JOIN POC_STD_DOMAIN d ON d.domain_key = a.domain_key
            ORDER BY LENGTH(a.alias_norm) DESC,
                     CASE WHEN INSTR(UPPER(p_question), UPPER(a.alias_text)) > 0 THEN 0 ELSE 1 END,
                     a.domain_key, a.value_key, a.alias_text
        ) LOOP
            l_position := INSTR(l_q, r.alias_norm);
            IF l_position = 0 OR NOT occurs(p_question, r.alias_text, r.match_mode) THEN CONTINUE; END IF;
            l_contained := FALSE;
            IF l_spans.get_size() > 0 THEN
                FOR i IN 0..l_spans.get_size()-1 LOOP
                    l_span := TREAT(l_spans.get(i) AS JSON_OBJECT_T);
                    IF l_position >= l_span.get_number('start') AND
                       l_position+LENGTH(r.alias_norm) <= l_span.get_number('finish') AND
                       LENGTH(r.alias_norm) < l_span.get_number('length') THEN l_contained := TRUE; EXIT; END IF;
                END LOOP;
            END IF;
            IF l_contained THEN CONTINUE; END IF;
            l_signature := r.domain_key || ':' || r.value_key;
            IF l_seen.EXISTS(l_signature) THEN CONTINUE; END IF;
            l_seen(l_signature) := TRUE;
            l_span := JSON_OBJECT_T();
            l_span.put('start', l_position);
            l_span.put('finish', l_position+LENGTH(r.alias_norm));
            l_span.put('length', LENGTH(r.alias_norm));
            l_spans.append(l_span);
            l_item := JSON_OBJECT_T();
            l_item.put('domain', r.domain_key);
            l_item.put('field', r.field_key);
            l_item.put('value_key', r.value_key);
            l_item.put('db_value', r.db_value);
            l_item.put('ko_name', r.ko_name);
            l_item.put('en_name', r.en_name);
            l_raw_position := INSTR(UPPER(p_question), UPPER(r.alias_text));
            IF l_raw_position > 0 THEN l_item.put('term', SUBSTR(p_question, l_raw_position, LENGTH(r.alias_text)));
            ELSE l_item.put('term', r.alias_text); END IF;
            l_bindings.append(l_item);
            IF r.domain_key = 'product' AND NOT l_out.has('product_term') THEN
                l_out.put('product_term', l_item.get_string('term'));
            END IF;
        END LOOP;
        l_out.put('bindings', l_bindings);
        RETURN l_out.to_clob();
    END;
    FUNCTION planning_context(p_question VARCHAR2) RETURN CLOB IS
        l_context JSON_OBJECT_T := JSON_OBJECT_T.parse(scan_question(p_question));
        l_bindings JSON_ARRAY_T := l_context.get_array('bindings');
        l_out JSON_ARRAY_T := JSON_ARRAY_T();
        l_item JSON_OBJECT_T;
        l_fact JSON_OBJECT_T;
        l_field VARCHAR2(30);
        l_type VARCHAR2(10);
    BEGIN
        IF l_bindings.get_size()>0 THEN
            FOR i IN 0..l_bindings.get_size()-1 LOOP
                l_item:=TREAT(l_bindings.get(i) AS JSON_OBJECT_T);
                l_field:=l_item.get_string('field');
                SELECT data_type INTO l_type FROM POC_AI_FIELD WHERE field_key=l_field;
                l_fact:=JSON_OBJECT_T();
                l_fact.put('field',l_field);
                l_fact.put('term',l_item.get_string('term'));
                IF l_type='NUMBER' THEN l_fact.put('value',TO_NUMBER(l_item.get_string('value_key')));
                ELSE l_fact.put('value',l_item.get_string('db_value')); END IF;
                l_out.append(l_fact);
            END LOOP;
        END IF;
        RETURN l_out.to_clob();
    END;
    FUNCTION question_hints(p_question VARCHAR2) RETURN CLOB IS
        l_items JSON_ARRAY_T := JSON_ARRAY_T();
        l_item JSON_OBJECT_T;
    BEGIN
        FOR r IN (SELECT * FROM POC_QUESTION_TERM ORDER BY LENGTH(term_text) DESC, term_key) LOOP
            IF occurs(p_question, r.term_text, r.match_mode) THEN
                l_item := JSON_OBJECT_T();
                l_item.put('term', r.term_text);
                l_item.put('kind', r.term_kind);
                l_item.put('target', r.target_key);
                l_item.put('meaning', r.description);
                l_items.append(l_item);
            END IF;
        END LOOP;
        RETURN l_items.to_clob();
    END;
    FUNCTION normalize_plan(p_plan CLOB, p_question VARCHAR2) RETURN CLOB IS
        l_plan JSON_OBJECT_T := JSON_OBJECT_T.parse(p_plan);
        l_context JSON_OBJECT_T := JSON_OBJECT_T.parse(scan_question(p_question));
        l_bindings JSON_ARRAY_T := l_context.get_array('bindings');
        l_filters JSON_ARRAY_T;
        l_item JSON_OBJECT_T;
        l_match JSON_OBJECT_T;
        l_resolved JSON_OBJECT_T;
        l_candidates JSON_ARRAY_T;
        l_values JSON_ARRAY_T;
        l_normalized JSON_ARRAY_T;
        l_seen JSON_ARRAY_T := JSON_ARRAY_T();
        l_domain VARCHAR2(30);
        l_field VARCHAR2(30);
        l_code VARCHAR2(400);
        l_found BOOLEAN;
        l_coverage JSON_OBJECT_T;
        l_unique_key VARCHAR2(30);
        l_select JSON_ARRAY_T;
        l_groups JSON_ARRAY_T;
        l_has_aggregate BOOLEAN := FALSE;
        l_has_unique_select BOOLEAN := FALSE;
        l_has_unique_group BOOLEAN := FALSE;
        l_kind VARCHAR2(10);
        FUNCTION canonical(p_domain VARCHAR2, p_value JSON_ELEMENT_T) RETURN JSON_ELEMENT_T IS
            l_wrap JSON_OBJECT_T := JSON_OBJECT_T();
            l_result JSON_OBJECT_T;
            l_candidates JSON_ARRAY_T;
            l_candidate JSON_OBJECT_T;
            l_value VARCHAR2(400);
        BEGIN
            IF p_value IS NULL THEN RAISE_APPLICATION_ERROR(-20201, '표준값 조건에 값이 없습니다.'); END IF;
            IF p_value.is_null THEN RAISE_APPLICATION_ERROR(-20201, '표준값을 null로 추측할 수 없습니다.'); END IF;
            l_wrap.put('value', p_value);
            l_value := l_wrap.get_string('value');
            l_result := JSON_OBJECT_T.parse(resolve_value(p_domain, l_value));
            IF l_result.get_string('status') <> 'MATCH' THEN
                RAISE_APPLICATION_ERROR(-20201, '표준값을 하나로 확정할 수 없습니다: ' || p_domain || '/' || l_value);
            END IF;
            l_candidates := l_result.get_array('matches');
            l_candidate := TREAT(l_candidates.get(0) AS JSON_OBJECT_T);
            l_wrap.put('value', l_candidate.get_string('db_value'));
            RETURN l_wrap.get('value');
        END;
    BEGIN
        IF l_plan.get_string('status') <> 'READY' THEN RETURN p_plan; END IF;
        IF NOT l_plan.has('filters') THEN l_plan.put('filters', JSON_ARRAY_T()); END IF;
        l_filters := l_plan.get_array('filters');
        IF l_filters.get_size() > 0 THEN
            FOR i IN 0..l_filters.get_size()-1 LOOP
                l_item := TREAT(l_filters.get(i) AS JSON_OBJECT_T);
                l_field := LOWER(TRIM(l_item.get_string('field')));
                BEGIN SELECT standard_domain INTO l_domain FROM POC_AI_FIELD WHERE field_key = l_field;
                EXCEPTION WHEN NO_DATA_FOUND THEN l_domain := NULL; END;
                IF l_domain IS NOT NULL AND l_domain <> 'product' AND
                   TRIM(l_item.get_string('operator')) IN ('=', '<>', 'IN', 'in') THEN
                    IF UPPER(TRIM(l_item.get_string('operator'))) = 'IN' THEN
                        l_values := l_item.get_array('value');
                        l_normalized := JSON_ARRAY_T();
                        FOR j IN 0..l_values.get_size()-1 LOOP
                            l_normalized.append(canonical(l_domain, l_values.get(j)));
                        END LOOP;
                        l_item.put('value', l_normalized);
                    ELSE l_item.put('value', canonical(l_domain, l_item.get('value'))); END IF;
                    l_filters.put(i, l_item);
                END IF;
            END LOOP;
        END IF;
        l_plan.put('filters', l_filters);
        BEGIN
            l_field := LOWER(TRIM(l_plan.get_string('dataset')));
            SELECT unique_key_field INTO l_unique_key FROM POC_AI_DATASET WHERE dataset_key=l_field;
        EXCEPTION WHEN NO_DATA_FOUND THEN l_unique_key:=NULL; END;
        IF l_unique_key IS NOT NULL AND l_plan.has('select') AND l_plan.has('group_by') THEN
            l_select:=l_plan.get_array('select');
            l_groups:=l_plan.get_array('group_by');
            FOR i IN 0..l_select.get_size()-1 LOOP
                l_item:=TREAT(l_select.get(i) AS JSON_OBJECT_T);
                l_field:=LOWER(TRIM(l_item.get_string('field')));
                IF l_field=l_unique_key THEN l_has_unique_select:=TRUE; END IF;
                BEGIN SELECT field_kind INTO l_kind FROM POC_AI_FIELD WHERE field_key=l_field;
                EXCEPTION WHEN NO_DATA_FOUND THEN l_kind:=NULL; END;
                IF TRIM(l_item.get_string('aggregate')) IS NOT NULL OR l_kind='MEASURE' THEN l_has_aggregate:=TRUE; END IF;
            END LOOP;
            IF l_groups.get_size()>0 THEN
                FOR i IN 0..l_groups.get_size()-1 LOOP
                    IF LOWER(TRIM(l_groups.get_string(i)))=l_unique_key THEN l_has_unique_group:=TRUE; END IF;
                END LOOP;
            END IF;
            IF NOT l_has_aggregate AND l_has_unique_select AND l_has_unique_group THEN
                l_plan.put('group_by',JSON_ARRAY_T());
            END IF;
        END IF;
        IF l_bindings.get_size() > 0 THEN
            FOR i IN 0..l_bindings.get_size()-1 LOOP
                l_match := TREAT(l_bindings.get(i) AS JSON_OBJECT_T);
                l_domain := l_match.get_string('domain');
                IF l_domain = 'product' THEN CONTINUE; END IF;
                l_found := FALSE;
                IF l_filters.get_size() > 0 THEN
                    FOR j IN 0..l_filters.get_size()-1 LOOP
                        l_item := TREAT(l_filters.get(j) AS JSON_OBJECT_T);
                        IF LOWER(TRIM(l_item.get_string('field'))) = l_match.get_string('field') AND l_item.has('value') THEN
                            IF l_item.get('value').is_array THEN
                                l_values := l_item.get_array('value');
                                FOR k IN 0..l_values.get_size()-1 LOOP
                                    IF l_values.get_string(k) = l_match.get_string('db_value') THEN l_found := TRUE; END IF;
                                END LOOP;
                            ELSIF l_item.get_string('value') = l_match.get_string('db_value') THEN l_found := TRUE; END IF;
                        END IF;
                    END LOOP;
                END IF;
                IF NOT l_found THEN
                    RAISE_APPLICATION_ERROR(-20202, '원문 표준화 조건 누락: ' || l_match.get_string('term') ||
                        ' -> ' || l_match.get_string('field') || '=' || l_match.get_string('db_value') ||
                        '. 원문의 비교 연산자를 보존해 조건에 반영하세요.');
                END IF;
            END LOOP;
        END IF;
        RETURN l_plan.to_clob();
    END;
    FUNCTION display_value(p_domain VARCHAR2, p_value VARCHAR2, p_question VARCHAR2, p_product_id VARCHAR2 DEFAULT NULL)
    RETURN VARCHAR2 IS
        l_context JSON_OBJECT_T := JSON_OBJECT_T.parse(scan_question(p_question));
        l_bindings JSON_ARRAY_T := l_context.get_array('bindings');
        l_item JSON_OBJECT_T;
        l_label VARCHAR2(400);
        l_count NUMBER;
    BEGIN
        IF l_bindings.get_size() > 0 THEN
            FOR i IN 0..l_bindings.get_size()-1 LOOP
                l_item := TREAT(l_bindings.get(i) AS JSON_OBJECT_T);
                IF l_item.get_string('domain') = p_domain AND
                   (l_item.get_string('db_value') = p_value OR
                    (p_domain = 'product' AND p_product_id = l_item.get_string('value_key'))) THEN
                    RETURN l_item.get_string('term');
                END IF;
            END LOOP;
        END IF;
        SELECT COUNT(*), MIN(CASE WHEN REGEXP_LIKE(p_question, '[가-힣]') THEN ko_name ELSE en_name END)
        INTO l_count, l_label FROM POC_STD_VALUE
        WHERE domain_key = p_domain AND
              ((p_domain = 'product' AND p_product_id IS NOT NULL AND value_key = p_product_id) OR
               ((p_domain <> 'product' OR p_product_id IS NULL) AND db_value = p_value));
        IF l_count = 1 THEN RETURN l_label; END IF;
        RETURN p_value;
    END;
    FUNCTION field_label(p_field VARCHAR2, p_aggregate VARCHAR2, p_question VARCHAR2) RETURN VARCHAR2 IS
        l_label VARCHAR2(400);
        l_prefix VARCHAR2(100);
    BEGIN
        SELECT label_ko INTO l_label FROM POC_AI_FIELD WHERE field_key = p_field;
        FOR r IN (
            SELECT * FROM POC_QUESTION_TERM
            WHERE term_kind = 'FIELD' AND target_key = p_field
            ORDER BY LENGTH(REGEXP_REPLACE(UPPER(term_text),'[[:space:][:punct:]]+','')) DESC,
                     CASE WHEN INSTR(UPPER(p_question), UPPER(term_text)) > 0 THEN 0 ELSE 1 END,
                     term_key
        ) LOOP
            IF occurs(p_question, r.term_text, r.match_mode) THEN l_label := r.term_text; EXIT; END IF;
        END LOOP;
        IF NOT REGEXP_LIKE(p_question, '[가-힣]') THEN l_label := p_field; END IF;
        IF p_aggregate IS NOT NULL THEN
            SELECT label_prefix INTO l_prefix FROM POC_AI_AGGREGATE WHERE aggregate_key = p_aggregate;
            l_label := l_prefix || l_label;
        END IF;
        RETURN l_label;
    END;
    FUNCTION localized_rows(p_rows CLOB, p_plan CLOB, p_question VARCHAR2) RETURN CLOB IS
        l_plan JSON_OBJECT_T := JSON_OBJECT_T.parse(p_plan);
        l_select JSON_ARRAY_T := l_plan.get_array('select');
        l_rows JSON_ARRAY_T := JSON_ARRAY_T.parse(p_rows);
        l_out JSON_ARRAY_T := JSON_ARRAY_T();
        l_source JSON_OBJECT_T;
        l_target JSON_OBJECT_T;
        l_item JSON_OBJECT_T;
        l_field VARCHAR2(30);
        l_agg VARCHAR2(30);
        l_alias VARCHAR2(100);
        l_domain VARCHAR2(30);
        l_default VARCHAR2(30);
        l_kind VARCHAR2(10);
        l_pid VARCHAR2(100);
        l_label VARCHAR2(400);
    BEGIN
        IF l_rows.get_size() > 0 THEN
            FOR i IN 0..l_rows.get_size()-1 LOOP
                l_source := TREAT(l_rows.get(i) AS JSON_OBJECT_T);
                l_target := JSON_OBJECT_T();
                l_pid := l_source.get_string('PRODUCT_ID');
                FOR j IN 0..l_select.get_size()-1 LOOP
                    l_item := TREAT(l_select.get(j) AS JSON_OBJECT_T);
                    l_field := LOWER(TRIM(l_item.get_string('field')));
                    SELECT standard_domain, default_agg, field_kind INTO l_domain, l_default, l_kind
                    FROM POC_AI_FIELD WHERE field_key = l_field;
                    l_agg := UPPER(TRIM(l_item.get_string('aggregate')));
                    IF l_agg IS NULL AND l_kind = 'MEASURE' THEN l_agg := l_default; END IF;
                    l_alias := UPPER(l_field || CASE WHEN l_agg IS NOT NULL THEN '_' || l_agg END);
                    l_label := field_label(l_field, l_agg, p_question);
                    IF l_domain IS NOT NULL AND l_source.get(l_alias).is_string THEN
                        l_target.put(l_label, display_value(l_domain, l_source.get_string(l_alias), p_question, l_pid));
                    ELSE l_target.put(l_label, l_source.get(l_alias)); END IF;
                END LOOP;
                l_out.append(l_target);
            END LOOP;
        END IF;
        RETURN l_out.to_clob();
    END;
    FUNCTION answer_report(p_rows CLOB, p_plan CLOB, p_question VARCHAR2) RETURN CLOB IS
        l_rows JSON_ARRAY_T := JSON_ARRAY_T.parse(localized_rows(p_rows, p_plan, p_question));
        l_context JSON_OBJECT_T := JSON_OBJECT_T.parse(scan_question(p_question));
        l_bindings JSON_ARRAY_T := l_context.get_array('bindings');
        l_item JSON_OBJECT_T;
        l_report CLOB := '조회 결과' || CHR(10);
        l_limit NUMBER;
        l_currency VARCHAR2(400) := setting('base_currency');
    BEGIN
        SELECT number_value INTO l_limit FROM POC_AI_POLICY WHERE policy_key = 'report_rows';
        IF l_bindings.get_size() > 0 THEN
            l_report := l_report || '질문 표현과 표준값: ';
            FOR i IN 0..l_bindings.get_size()-1 LOOP
                l_item := TREAT(l_bindings.get(i) AS JSON_OBJECT_T);
                l_report := l_report || l_item.get_string('term') || ' → ' || l_item.get_string('db_value') || '; ';
            END LOOP;
            l_report := l_report || CHR(10);
        END IF;
        l_report := l_report || '반환 행 수: ' || l_rows.get_size() || CHR(10);
        IF l_rows.get_size() > 0 THEN
            FOR i IN 0..LEAST(l_rows.get_size(), l_limit)-1 LOOP
                l_report := l_report || l_rows.get(i).to_clob() || CHR(10);
            END LOOP;
        END IF;
        l_report := l_report || '기준 통화: ' || display_value('currency', l_currency, p_question) ||
            ' (' || setting('currency_note') || ')' || CHR(10);
        IF l_rows.get_size() > l_limit THEN l_report := l_report || '나머지 행은 POC_QUERY_RUNS의 display_rows에 저장했습니다.' || CHR(10); END IF;
        RETURN l_report;
    END;
END;
/
SHOW ERRORS PACKAGE BODY POC_STANDARD
DECLARE
  n NUMBER;
BEGIN
  SELECT COUNT(*) INTO n FROM user_objects
   WHERE object_name = 'POC_STANDARD' AND object_type = 'PACKAGE BODY' AND status = 'VALID';
  IF n <> 1 THEN
    RAISE_APPLICATION_ERROR(-20606, 'Check compilation of PACKAGE BODY POC_STANDARD.');
  END IF;
END;
/

-- 실제 상품 ID로 영문 상품명, 정가와 한글 표현을 조회한다.
CREATE FUNCTION POC_PRODUCT_RESOLVE(p_term VARCHAR2)
RETURN CLOB AUTHID CURRENT_USER IS
    l_result JSON_OBJECT_T := JSON_OBJECT_T.parse(POC_STANDARD.resolve_value('product',p_term));
    l_candidates JSON_ARRAY_T := l_result.get_array('matches');
    l_matches JSON_ARRAY_T := JSON_ARRAY_T();
    l_candidate JSON_OBJECT_T;
    l_item JSON_OBJECT_T;
    l_id NUMBER;
    l_name VARCHAR2(200);
    l_price NUMBER;
    l_terms CLOB;
BEGIN
    IF l_candidates.get_size() > 0 THEN
        FOR i IN 0..l_candidates.get_size()-1 LOOP
            l_candidate := TREAT(l_candidates.get(i) AS JSON_OBJECT_T);
            l_id := TO_NUMBER(l_candidate.get_string('value_key'));
            SELECT prod_name,prod_list_price INTO l_name,l_price FROM products WHERE prod_id=l_id;
            SELECT JSON_ARRAYAGG(alias_text ORDER BY alias_text RETURNING CLOB)
            INTO l_terms FROM POC_STD_ALIAS WHERE domain_key='product' AND value_key=TO_CHAR(l_id) AND language='KO';
            l_item := JSON_OBJECT_T();
            l_item.put('prod_id',l_id);
            l_item.put('prod_name',l_name);
            l_item.put('prod_list_price',l_price);
            l_item.put('score',l_candidate.get_number('score'));
            IF l_terms IS NOT NULL THEN l_item.put('korean_terms',JSON_ARRAY_T.parse(l_terms)); END IF;
            l_matches.append(l_item);
        END LOOP;
    END IF;
    l_result.put('matches',l_matches);
    l_result.put('source','POC_STD_VALUE + POC_STD_ALIAS + PRODUCTS');
    RETURN l_result.to_clob();
END;
/
SHOW ERRORS FUNCTION POC_PRODUCT_RESOLVE
DECLARE
  n NUMBER;
BEGIN
  SELECT COUNT(*) INTO n FROM user_objects
   WHERE object_name = 'POC_PRODUCT_RESOLVE' AND object_type = 'FUNCTION' AND status = 'VALID';
  IF n <> 1 THEN
    RAISE_APPLICATION_ERROR(-20606, 'Check compilation of FUNCTION POC_PRODUCT_RESOLVE.');
  END IF;
END;
/
