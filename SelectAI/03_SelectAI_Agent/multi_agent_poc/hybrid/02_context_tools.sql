-- ==========================================================
-- 4.1 Package (문맥 관리와 결과 검토) 정의
-- 02_context_tools.sql
-- POC_H3_CTX
-- ==========================================================

-- 사용자 정의 기능: 사전/메타 조회, 문맥/결과 전달, 후보 검사, Oracle 기본 SQL Tool 호출 어댑터.
-- SQL 생성/실행은 Oracle 기본 SQL Tool에 맡긴다. 자체 SQL 생성기/문자열 실행기/Agent 호출 루프는 없다.
-- 전달 검증은 실제 Tool 이력과 상태에 보존한 RUN_TOOL 입력/원시 출력을 연결한다.
-- 별도의 요청/워크플로 상태 테이블을 만들지 않는다.

CREATE OR REPLACE PACKAGE POC_H3_CTX AUTHID CURRENT_USER AS
  FUNCTION active_request(p_role VARCHAR2, p_marker VARCHAR2) RETURN CLOB;
  FUNCTION standardize(p_question VARCHAR2) RETURN CLOB;
  FUNCTION review_context(p_question VARCHAR2) RETURN CLOB;
  FUNCTION review_observation(p_question VARCHAR2) RETURN CLOB;
  FUNCTION execute_sql(p_action VARCHAR2) RETURN CLOB;
  FUNCTION confirm_product(p_product_id VARCHAR2) RETURN CLOB;
  FUNCTION control_receipt(p_context CLOB) RETURN CLOB;
END;
/

-- ==========================================================
-- 4.2 Package Body (문맥 저장과 SQL Tool 호출 및 결과 검토)
-- POC_H3_CTX
-- ==========================================================

CREATE OR REPLACE PACKAGE BODY POC_H3_CTX AS
  -- 실패를 빈 업무 결과로 표현하지 않는다. Agent는 이 코드에서 멈춰야 한다.
  FUNCTION problem(p_code VARCHAR2) RETURN CLOB IS
    o JSON_OBJECT_T := JSON_OBJECT_T();
  BEGIN
    o.put('status', 'ERROR');
    o.put('error_code', p_code);
    RETURN o.to_clob();
  END;

  -- 업무 메타정보를 작게 구성한다. 기본 SQL Tool이 자동으로 이 내용을 읽는 것은 아니다.
  FUNCTION metadata RETURN CLOB IS
    v CLOB;
  BEGIN
    SELECT JSON_OBJECT(
             'datasets' VALUE (
               SELECT JSON_ARRAYAGG(
                        JSON_OBJECT(
                          'key' VALUE dataset_key,
                          'meaning' VALUE description,
                          'identity' VALUE unique_key_field
                        ) RETURNING CLOB
                      )
                 FROM POC_AI_DATASET
             ) FORMAT JSON,
             'fields' VALUE (
               SELECT JSON_ARRAYAGG(
                        JSON_OBJECT(
                          'key' VALUE field_key,
                          'expression' VALUE CASE
                            WHEN field_key = 'currency' THEN '''USD'''
                            ELSE sql_expression
                          END,
                          'type' VALUE data_type,
                          'aggregates' VALUE allowed_aggs,
                          'label' VALUE label_ko
                        ) RETURNING CLOB
                      )
                 FROM POC_AI_FIELD
             ) FORMAT JSON,
             'membership' VALUE (
               SELECT JSON_ARRAYAGG(
                        JSON_OBJECT(
                          'dataset' VALUE dataset_key,
                          'field' VALUE field_key
                        ) RETURNING CLOB
                      )
                 FROM POC_AI_DATASET_FIELD
             ) FORMAT JSON,
             'joins' VALUE (
               SELECT JSON_ARRAYAGG(
                        JSON_OBJECT(
                          'dataset' VALUE dataset_key,
                          'expression' VALUE join_sql
                        ) RETURNING CLOB
                      )
                 FROM POC_AI_JOIN
                WHERE INSTR(UPPER(join_sql), 'POC_SETTING') = 0
             ) FORMAT JSON
             RETURNING CLOB
           )
      INTO v
      FROM dual;
    RETURN v;
  END;

  -- 저장 상태가 READY인 경우에도 다음 SQL Tool에서 실제 반영됐는지 별도 검증한다.
  PROCEDURE save_context(o JSON_OBJECT_T) IS
    v CLOB;
  BEGIN
    v := o.to_clob();
    DBMS_CLOUD_AI_AGENT.SET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_h3_standard_context',
      value     => v
    );
    -- 조회 Tool에서 대조할 문맥 ID와 버전, SHA-256을 보관한다.
    DBMS_CLOUD_AI_AGENT.SET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_h3_context_written',
      value     => control_receipt(v)
    );
    DBMS_CLOUD_AI_AGENT.SET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_h3_sql_observation',
      value     => NULL
    );
  END;

  -- 전체 문맥은 Oracle 상태 변수에 저장하고 Agent (표준화 담당)에는 작은 확인값만 반환한다.
  -- 조회 시 전체 JSON의 SHA-256을 다시 계산한다. 잘린 문자열은 해시하지 않는다.
  FUNCTION control_receipt(p_context CLOB) RETURN CLOB IS
    o JSON_OBJECT_T;
    r JSON_OBJECT_T := JSON_OBJECT_T();
    v VARCHAR2(32767);
    h VARCHAR2(64);
  BEGIN
    o := JSON_OBJECT_T.parse(p_context);
    IF o.get_string('status') = 'ERROR' THEN
      RETURN p_context;
    END IF;
    v := DBMS_LOB.SUBSTR(p_context, 32767, 1);
    -- 양쪽 모두 CLOB 길이로 비교해 보충 문자(예: 이모지)의 문자 수 기준 차이도 처리한다.
    IF DBMS_LOB.GETLENGTH(TO_CLOB(v)) <> DBMS_LOB.GETLENGTH(p_context) THEN
      RETURN problem('CONTEXT_TOO_LARGE_FOR_RECEIPT');
    END IF;
    SELECT RAWTOHEX(STANDARD_HASH(UTL_I18N.STRING_TO_RAW(v, 'AL32UTF8'), 'SHA256'))
      INTO h
      FROM dual;
    r.put('receipt_version', 1);
    r.put('status', o.get_string('status'));
    r.put('context_id', o.get_string('context_id'));
    r.put('revision', o.get_number('revision'));
    r.put('needs_human', o.get_boolean('needs_human'));
    r.put('context_sha256', h);
    r.put('context_chars', DBMS_LOB.GETLENGTH(p_context));
    IF o.get_boolean('needs_human') AND o.has('product_resolution') THEN
      r.put('product_resolution', o.get_object('product_resolution'));
    END IF;
    RETURN r.to_clob();
  END;

  -- 직접 생성한 확인값 전체를 비교한다. NULL 또는 필드가 빠진 JSON은 일치할 수 없다.
  FUNCTION same_receipt(p_name VARCHAR2, p_receipt CLOB) RETURN BOOLEAN IS
    v CLOB;
  BEGIN
    v := DBMS_CLOUD_AI_AGENT.GET_VARIABLE(
      namespace => 'state_variables',
      name      => p_name
    );
    RETURN v IS NOT NULL AND p_receipt IS NOT NULL AND NVL(DBMS_LOB.COMPARE(v, p_receipt), -1) = 0;
  END;

  -- 이 SH 판매 분석에서만 구매금액을 매출액으로 해석한다.
  -- 사전 테이블은 읽기 전용이다. 기존 인식 결과와 원문을 보존하고 누락된 항목만 추가한다.
  FUNCTION business_hints(q VARCHAR2) RETURN JSON_ARRAY_T IS
    hints JSON_ARRAY_T := JSON_ARRAY_T.parse(POC_STANDARD.question_hints(q));
    h JSON_OBJECT_T;
    has_amount BOOLEAN := FALSE;
    has_aggregate BOOLEAN := FALSE;
    phrase VARCHAR2(400);
    PROCEDURE add_term(p_label VARCHAR2, p_kind VARCHAR2, p_source VARCHAR2) IS
      extra JSON_OBJECT_T := JSON_OBJECT_T();
      target POC_QUESTION_TERM.target_key%TYPE;
      note POC_QUESTION_TERM.description%TYPE;
    BEGIN
      SELECT target_key, description
        INTO target, note
        FROM POC_QUESTION_TERM
       WHERE term_kind = p_kind AND term_text = p_label;
      extra.put('term', p_source);
      extra.put('kind', p_kind);
      extra.put('target', target);
      extra.put('meaning', note);
      hints.append(extra);
    END;
  BEGIN
    phrase := REGEXP_SUBSTR(q, '구매[[:space:]]*금액');
    IF phrase IS NULL THEN
      RETURN hints;
    END IF;
    FOR i IN 0 .. hints.get_size() - 1 LOOP
      h := TREAT(hints.get(i) AS JSON_OBJECT_T);
      IF h.get_string('target') = 'revenue' THEN has_amount := TRUE; END IF;
      IF h.get_string('kind') = 'AGGREGATE' THEN has_aggregate := TRUE; END IF;
    END LOOP;
    IF NOT has_amount THEN
      add_term('매출액', 'FIELD', phrase);
    END IF;
    IF NOT has_aggregate AND REGEXP_LIKE(q, '총[[:space:]]*구매[[:space:]]*금액') THEN
      add_term('합계', 'AGGREGATE', '총');
    END IF;
    RETURN hints;
  END;

  -- 기존 사전과 상품 해소 함수를 읽는다. 모델 번역으로 실제 DB 값을 대체하지 않는다.
  FUNCTION standardize(p_question VARCHAR2) RETURN CLOB IS
    o JSON_OBJECT_T := JSON_OBJECT_T();
    scan JSON_OBJECT_T;
    prod JSON_OBJECT_T;
    matches JSON_ARRAY_T;
    chosen JSON_OBJECT_T;
    previous CLOB;
    old JSON_OBJECT_T;
  BEGIN
    IF p_question IS NULL OR LENGTH(p_question) > 3500 THEN
      RETURN problem('INVALID_QUESTION');
    END IF;
    previous := DBMS_CLOUD_AI_AGENT.GET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_h3_standard_context'
    );
    IF previous IS NOT NULL THEN
      old := JSON_OBJECT_T.parse(previous);
      IF old.get_string('original_question') = p_question THEN
        IF NOT same_receipt('poc_h3_context_written', control_receipt(previous)) THEN
          RETURN problem('CONTEXT_WRITE_STAMP_MISMATCH');
        END IF;
        RETURN previous;
      END IF;
    END IF;
    scan := JSON_OBJECT_T.parse(POC_STANDARD.scan_question(p_question));
    o.put('schema_version', 1);
    o.put('context_id', RAWTOHEX(SYS_GUID()));
    o.put('revision', 1);
    o.put('original_question', p_question);
    o.put('status', 'READY');
    o.put('needs_human', FALSE);
    o.put('bindings', scan.get_array('bindings'));
    o.put('question_hints', business_hints(p_question));
    o.put('metadata', JSON_ELEMENT_T.parse(metadata()));
    o.put('currency_note', 'SH has no currency column. Do not infer a currency or convert values.');
    IF scan.has('product_term') THEN
      prod := JSON_OBJECT_T.parse(POC_PRODUCT_RESOLVE(scan.get_string('product_term')));
      o.put('product_resolution', prod);
      IF prod.get_string('status') = 'MATCH' THEN
        matches := prod.get_array('matches');
        chosen := TREAT(matches.get(0) AS JSON_OBJECT_T);
        o.put('confirmed_product_id', chosen.get_number('prod_id'));
      ELSE
        o.put('status', 'NEEDS_CLARIFICATION');
        o.put('needs_human', TRUE);
      END IF;
    END IF;
    save_context(o);
    RETURN o.to_clob();
  END;

  -- Agent 경계에서 문맥이 사라졌으면 사전을 몰래 재조회하지 않고 명확히 실패한다.
  FUNCTION read_saved(p_question VARCHAR2) RETURN CLOB IS
    v CLOB;
    o JSON_OBJECT_T;
  BEGIN
    v := DBMS_CLOUD_AI_AGENT.GET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_h3_standard_context'
    );
    IF v IS NULL THEN
      RETURN problem('STANDARD_CONTEXT_MISSING');
    END IF;
    o := JSON_OBJECT_T.parse(v);
    IF p_question IS NULL
       OR o.get_string('original_question') IS NULL
       OR o.get_string('original_question') <> p_question THEN
      RETURN problem('ORIGINAL_QUESTION_MISMATCH');
    END IF;
    IF NVL(o.get_string('status'), '?') <> 'READY' THEN
      RETURN problem('CLARIFICATION_REQUIRED');
    END IF;
    IF NOT same_receipt('poc_h3_context_written', control_receipt(v)) THEN
      RETURN problem('CONTEXT_WRITE_STAMP_MISMATCH');
    END IF;
    RETURN v;
  END;

  -- 저장한 원문과 확정값으로 조회와 검토에 사용할 안내를 구성한다.
  FUNCTION build_guide(o JSON_OBJECT_T, proof JSON_OBJECT_T) RETURN JSON_OBJECT_T IS
    g JSON_OBJECT_T := JSON_OBJECT_T();
    a JSON_ARRAY_T;
    values_json JSON_ARRAY_T := JSON_ARRAY_T();
    b JSON_OBJECT_T;
    x JSON_OBJECT_T;
  BEGIN
    a := o.get_array('bindings');
    FOR i IN 0..a.get_size()-1 LOOP
      b := TREAT(a.get(i) AS JSON_OBJECT_T);
      x := JSON_OBJECT_T();
      x.put('field', b.get_string('field'));
      x.put('value', b.get_string('db_value'));
      values_json.append(x);
    END LOOP;
    g.put('context_id', o.get_string('context_id'));
    g.put('revision', o.get_number('revision'));
    g.put('original_question', o.get_string('original_question'));
    g.put('canonical_values', values_json);
    g.put('question_hints', o.get_array('question_hints'));
    g.put('datasets', o.get_object('metadata').get_array('datasets'));
    g.put('currency_note', o.get_string('currency_note'));
    g.put('date_policy', 'An omitted date means all available dates; do not request optional filters.');
    g.put('full_context_sha256', proof.get_string('context_sha256'));
    IF o.has('confirmed_product_id') THEN
      g.put('confirmed_product_id', o.get_number('confirmed_product_id'));
    END IF;
    RETURN g;
  END;

  FUNCTION review_context(p_question VARCHAR2) RETURN CLOB IS
  BEGIN
    RETURN read_saved(p_question);
  END;

  -- 실제 SQL Tool 반환값은 상태 변수에 보존하고 Agent (조회 담당)에는 작은 실행 확인값만 반환한다.
  FUNCTION sql_receipt(p_observation CLOB) RETURN CLOB IS
    m JSON_OBJECT_T := JSON_OBJECT_T.parse(p_observation);
    r JSON_OBJECT_T := JSON_OBJECT_T();
  BEGIN
    r.put('sql_receipt_version', 1);
    r.put('status', 'NATIVE_SQL_OBSERVED');
    r.put('context_id', m.get_string('context_id'));
    r.put('revision', m.get_number('revision'));
    r.put('sql_observation_id', m.get_string('sql_observation_id'));
    r.put('native_sql_tool', m.get_string('native_sql_tool'));
    r.put('action', m.get_string('action'));
    r.put('native_result_sha256', m.get_string('native_result_sha256'));
    RETURN r.to_clob();
  END;

  -- 프로파일과 실제 자연어 입력은 실행과 검토 양쪽에서 같은 규칙을 쓴다.
  FUNCTION sql_tool(o JSON_OBJECT_T) RETURN VARCHAR2 IS
    a JSON_ARRAY_T;
    x JSON_OBJECT_T;
  BEGIN
    a := o.get_array('question_hints');
    FOR i IN 0..a.get_size()-1 LOOP
      x := TREAT(a.get(i) AS JSON_OBJECT_T);
      IF LOWER(x.get_string('target')) IN ('sales', 'revenue', 'quantity', 'year', 'month', 'sale_date') THEN
        RETURN 'POC_H3_SALES_SQL';
      END IF;
    END LOOP;
    a := o.get_array('bindings');
    FOR i IN 0..a.get_size()-1 LOOP
      x := TREAT(a.get(i) AS JSON_OBJECT_T);
      IF x.get_string('field') IN ('country', 'gender') THEN
        RETURN 'POC_H3_SALES_SQL';
      END IF;
    END LOOP;
    IF REGEXP_LIKE(
      o.get_string('original_question'),
      '매출|매상|판매|구매|고객|수량|sales|revenue|customer|purchase|quantity|sold',
      'i'
    ) THEN
      RETURN 'POC_H3_SALES_SQL';
    END IF;
    RETURN 'POC_H3_PRODUCT_SQL';
  END;

  -- 전 기간이라는 표현이 있고 별도 기간 제한이나 제외 조건이 없는 경우에만 보완한다.
  FUNCTION period_hint(q VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    IF REGEXP_LIKE(q, '전체[[:space:]]*(판매[[:space:]]*)?기간')
       AND NOT REGEXP_LIKE(q, '[[:digit:]]|제외|말고|빼고|아니|아닌|대신|비교|최근|이번|작년|올해|지난|전년|부터|까지|이전|이후|분기|월별|일별|연도|년도|매년|매월|년간|월간|마지막|첫[[:space:]]*해|상반기|하반기|except|exclude|last |since |between |before |after ', 'i')
    THEN
      RETURN 'Use all available dates for the explicit full period request. ';
    END IF;
    RETURN NULL;
  END;

  FUNCTION native_query(o JSON_OBJECT_T, proof JSON_OBJECT_T) RETURN CLOB IS
    g JSON_OBJECT_T := build_guide(o, proof);
  BEGIN
    g.remove('context_id');
    g.remove('revision');
    g.remove('full_context_sha256');
    RETURN TO_CLOB(
      period_hint(o.get_string('original_question')) ||
      'Answer this natural-language request using the exact canonical database values ' ||
      'below. Do not translate canonical values, add product IDs, or invent optional ' ||
      'date filters. Original request: '
    ) || o.get_string('original_question') || CHR(10) || g.to_clob();
  END;

  -- 명시적인 실행 금지와 SQL 설명 요청에 대한 보조 검사다. 모든 자연어 의도를 판정하지는 않는다.
  FUNCTION forbids_run(q VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    RETURN REGEXP_LIKE(
      q,
      '실행[[:space:]]*(하지|하지마|금지|없이|안[[:space:]]*하고|말고|은[[:space:]]*(하지|금지))|' ||
      '(SQL|쿼리)(문)?[[:space:]]*((을|를)?[[:space:]]*설명|만)|do not (execute|run)|' ||
      'without (executing|running)|SQL only',
      'i'
    );
  END;

  FUNCTION digest(s VARCHAR2) RETURN VARCHAR2 IS
    h VARCHAR2(64);
  BEGIN
    SELECT RAWTOHEX(STANDARD_HASH(UTL_I18N.STRING_TO_RAW(s, 'AL32UTF8'), 'SHA256'))
      INTO h
      FROM dual;
    RETURN h;
  END;

  -- RUNSQL은 행 배열 또는 실제 Oracle 무결과 응답만 허용한다.
  -- 외부 성공 봉투 속의 오류 JSON, SQL 생성 실패, 임의의 모델 문장을 업무 행으로 처리하지 않는다.
  FUNCTION result_kind(raw_result CLOB, act VARCHAR2) RETURN VARCHAR2 IS
    outer_obj JSON_OBJECT_T;
    payload CLOB;
    rows_json JSON_ARRAY_T;
    item JSON_ELEMENT_T;
  BEGIN
    outer_obj := JSON_OBJECT_T.parse(raw_result);
    IF NVL(outer_obj.get_string('status'), '?') <> 'success' OR NOT outer_obj.has('result')
       OR NOT outer_obj.get('result').is_string() THEN
      RETURN 'ERROR';
    END IF;
    payload := outer_obj.get_clob('result');
    IF payload IS NULL OR NOT REGEXP_LIKE(payload, '[^[:space:]]')
       OR REGEXP_LIKE(
         payload,
         '^[[:space:]]*(ORA-[0-9]{5}|Error[[:space:]]*:)|' ||
         'valid SELECT statement could not be generated|' ||
         'Exception encountered:[[:space:]]*ORA-[0-9]{5}',
         'i'
       ) THEN
      RETURN 'ERROR';
    END IF;
    IF act = 'RUNSQL' THEN
      IF REGEXP_LIKE(payload, '^[[:space:]]*No data found for the prompt[.]?[[:space:]]*$', 'i') THEN
        RETURN 'NO_ROWS';
      END IF;
      IF NOT REGEXP_LIKE(payload, '^[[:space:]]*\[') THEN
        RETURN 'ERROR';
      END IF;
      rows_json := JSON_ARRAY_T.parse(payload);
      IF rows_json.get_size() = 0 THEN
        RETURN 'NO_ROWS';
      END IF;
      FOR i IN 0..rows_json.get_size()-1 LOOP
        item := rows_json.get(i);
        IF NOT item.is_object() THEN
          RETURN 'ERROR';
        END IF;
      END LOOP;
      RETURN 'ROWS';
    ELSIF act = 'SHOWSQL'
       AND REGEXP_LIKE(payload, '^[[:space:]]*(SELECT|WITH)[[:space:]]', 'i') THEN
      RETURN 'SQL_TEXT';
    ELSIF act = 'EXPLAINSQL' AND NOT REGEXP_LIKE(payload, '^[[:space:]]*(\{|\[)') THEN
      RETURN 'EXPLANATION';
    END IF;
    RETURN 'ERROR';
  EXCEPTION
    WHEN OTHERS THEN
      RETURN 'ERROR';
  END;

  -- 같은 검사를 재호출과 검토에 적용한다. 누락된 JSON 필드의 NULL 비교가 통과하지 않게 한다.
  FUNCTION observation_error(m JSON_OBJECT_T, o JSON_OBJECT_T, proof JSON_OBJECT_T) RETURN VARCHAR2 IS
    j JSON_OBJECT_T;
    act VARCHAR2(32767);
    raw_result CLOB;
    s VARCHAR2(32767);
  BEGIN
    IF NVL(m.get_number('sql_observation_version'), 0) <> 1
       OR m.get_string('sql_observation_id') IS NULL
       OR NVL(m.get_string('context_id'), '?') <> o.get_string('context_id')
       OR NVL(m.get_number('revision'), -1) <> o.get_number('revision')
       OR NVL(m.get_string('context_sha256'), '?') <> proof.get_string('context_sha256') THEN
      RETURN 'SQL_OBSERVATION_CONTEXT_MISMATCH';
    END IF;
    act := m.get_string('action');
    j := m.get_object('native_input');
    IF j IS NULL OR act IS NULL OR act NOT IN ('RUNSQL', 'SHOWSQL', 'EXPLAINSQL')
       OR NVL(j.get_string('ACTION'), '?') <> act OR NVL(m.get_string('native_sql_tool'), '?') <> sql_tool(o)
       OR NVL(j.get_string('TOOL_NAME'), '?') <> m.get_string('native_sql_tool')
       OR NVL(DBMS_LOB.COMPARE(j.get_clob('QUERY'), native_query(o, proof)), -1) <> 0
       OR (act = 'RUNSQL' AND forbids_run(o.get_string('original_question'))) THEN
      RETURN 'INVALID_NATIVE_SQL_TOOL_INPUT';
    END IF;
    raw_result := m.get_clob('native_output_json');
    s := DBMS_LOB.SUBSTR(raw_result, 32767, 1);
    IF s IS NULL OR DBMS_LOB.GETLENGTH(TO_CLOB(s)) <> DBMS_LOB.GETLENGTH(raw_result)
       OR NVL(m.get_string('native_result_sha256'), '?') <> digest(s) THEN
      RETURN 'NATIVE_SQL_RESULT_HASH_MISMATCH';
    END IF;
    IF result_kind(raw_result, act) = 'ERROR' THEN
      RETURN 'NATIVE_SQL_TOOL_ERROR';
    END IF;
    RETURN NULL;
  END;

  -- 실제 입력과 원시 출력은 상태에 보존한다. 모델은 ACTION만 고른다.
  FUNCTION execute_sql(p_action VARCHAR2) RETURN CLOB IS
    act VARCHAR2(32767) := UPPER(TRIM(p_action));
    v CLOB;
    o JSON_OBJECT_T;
    receipt CLOB;
    proof JSON_OBJECT_T;
    query_text CLOB;
    query_string VARCHAR2(32767);
    native_output CLOB;
    native_string VARCHAR2(32767);
    toolname VARCHAR2(128);
    input_json JSON_OBJECT_T := JSON_OBJECT_T();
    m JSON_OBJECT_T := JSON_OBJECT_T();
    previous CLOB;
    err VARCHAR2(128);
  BEGIN
    IF act IS NULL OR act NOT IN ('RUNSQL', 'SHOWSQL', 'EXPLAINSQL') THEN
      RETURN problem('INVALID_SELECT_AI_ACTION');
    END IF;
    v := DBMS_CLOUD_AI_AGENT.GET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_h3_standard_context'
    );
    IF v IS NULL THEN
      RETURN problem('STANDARD_CONTEXT_MISSING');
    END IF;
    o := JSON_OBJECT_T.parse(v);
    IF NVL(o.get_string('status'), '?') <> 'READY' THEN
      RETURN problem('CLARIFICATION_REQUIRED');
    END IF;
    -- 조회 Tool 안에서 저장 시점과 동일한 문맥인지 확인한다.
    IF o.get_string('original_question') IS NULL THEN
      RETURN problem('INVALID_QUESTION');
    END IF;
    receipt := control_receipt(v);
    proof := JSON_OBJECT_T.parse(receipt);
    IF proof.get_string('status') = 'ERROR' THEN
      RETURN receipt;
    END IF;
    IF NOT same_receipt('poc_h3_context_written', receipt) THEN
      RETURN problem('CONTEXT_WRITE_STAMP_MISMATCH');
    END IF;
    IF act = 'RUNSQL' AND forbids_run(o.get_string('original_question')) THEN
      RETURN problem('ACTION_CONFLICT_WITH_NO_EXECUTION');
    END IF;
    previous := DBMS_CLOUD_AI_AGENT.GET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_h3_sql_observation'
    );
    IF previous IS NOT NULL THEN
      m := JSON_OBJECT_T.parse(previous);
      err := observation_error(m, o, proof);
      IF err IS NOT NULL THEN
        RETURN problem(err);
      END IF;
      IF m.get_string('action') <> act THEN
        RETURN problem('SQL_ACTION_ALREADY_OBSERVED');
      END IF;
      RETURN sql_receipt(previous);
    END IF;
    toolname := sql_tool(o);
    query_text := native_query(o, proof);
    query_string := DBMS_LOB.SUBSTR(query_text, 32767, 1);
    IF DBMS_LOB.GETLENGTH(TO_CLOB(query_string)) <> DBMS_LOB.GETLENGTH(query_text) THEN
      RETURN problem('NATIVE_SQL_PROMPT_TOO_LARGE');
    END IF;
    input_json.put('TOOL_NAME', toolname);
    input_json.put('QUERY', query_string);
    input_json.put('ACTION', act);
    native_output := DBMS_CLOUD_AI_AGENT.RUN_TOOL(
      tool_name => toolname,
      input     => input_json.to_clob()
    );
    native_string := DBMS_LOB.SUBSTR(native_output, 32767, 1);
    IF native_string IS NULL THEN
      RETURN problem('NATIVE_SQL_TOOL_ERROR');
    END IF;
    IF DBMS_LOB.GETLENGTH(TO_CLOB(native_string)) <> DBMS_LOB.GETLENGTH(native_output) THEN
      RETURN problem('NATIVE_SQL_RESULT_TOO_LARGE');
    END IF;
    m.put('sql_observation_version', 1);
    m.put('sql_observation_id', RAWTOHEX(SYS_GUID()));
    m.put('context_id', o.get_string('context_id'));
    m.put('revision', o.get_number('revision'));
    m.put('context_sha256', proof.get_string('context_sha256'));
    m.put('native_sql_tool', toolname);
    m.put('action', act);
    m.put('native_input', input_json);
    m.put('native_output_json', native_string);
    m.put('native_result_sha256', digest(native_string));
    -- 실패도 같은 실행 안에 남겨서 같은 오류를 정상 결과로 재사용하거나 SQL을 반복하지 않게 한다.
    DBMS_CLOUD_AI_AGENT.SET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_h3_sql_observation',
      value     => m.to_clob()
    );
    IF result_kind(native_output, act) = 'ERROR' THEN
      RETURN problem('NATIVE_SQL_TOOL_ERROR');
    END IF;
    RETURN sql_receipt(m.to_clob());
  END;

  -- 조회된 값을 그대로 표시한다. 단일 숫자에 추정 통화를 붙이지 않는다.
  -- 여러 행은 열 이름과 행 경계를 유지하기 위해 JSON으로 제공한다.
  FUNCTION display_rows(payload CLOB) RETURN CLOB IS
    rows_found JSON_ARRAY_T := JSON_ARRAY_T.parse(payload);
    item JSON_OBJECT_T;
    names JSON_KEY_LIST;
    elem JSON_ELEMENT_T;
    answer CLOB;
  BEGIN
    IF rows_found.get_size() <> 1 THEN
      RETURN payload;
    END IF;
    item := TREAT(rows_found.get(0) AS JSON_OBJECT_T);
    names := item.get_keys();
    IF names.COUNT = 0 THEN
      RETURN payload;
    END IF;
    FOR i IN 1 .. names.COUNT LOOP
      elem := item.get(names(i));
      IF i > 1 THEN
        answer := answer || ' ';
      END IF;
      IF elem.is_string() THEN
        answer := answer || item.get_string(names(i));
      ELSIF elem.is_null() THEN
        answer := answer || 'NULL';
      ELSE
        answer := answer || elem.to_string();
      END IF;
    END LOOP;
    RETURN answer;
  END;

  -- 검토는 해당 실행의 관찰값만 사용한다. 다른 실행의 이력이나 모델의 문장으로 대체하지 않는다.
  FUNCTION review_observation(p_question VARCHAR2) RETURN CLOB IS
    v CLOB;
    o JSON_OBJECT_T;
    saved CLOB;
    stored JSON_OBJECT_T;
    proof JSON_OBJECT_T;
    err VARCHAR2(128);
    r JSON_OBJECT_T := JSON_OBJECT_T();
    obs JSON_OBJECT_T;
    raw_result CLOB;
    kind VARCHAR2(32);
  BEGIN
    v := read_saved(p_question);
    o := JSON_OBJECT_T.parse(v);
    IF NVL(o.get_string('status'), '?') <> 'READY' THEN
      RETURN v;
    END IF;
    saved := DBMS_CLOUD_AI_AGENT.GET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_h3_sql_observation'
    );
    IF saved IS NULL THEN
      RETURN problem('SQL_OBSERVATION_MISSING');
    END IF;
    proof := JSON_OBJECT_T.parse(control_receipt(v));
    IF proof.get_string('status') = 'ERROR' THEN
      RETURN proof.to_clob();
    END IF;
    stored := JSON_OBJECT_T.parse(saved);
    err := observation_error(stored, o, proof);
    IF err IS NOT NULL THEN
      RETURN problem(err);
    END IF;
    raw_result := stored.get_clob('native_output_json');
    obs := JSON_OBJECT_T.parse(raw_result);
    kind := result_kind(raw_result, stored.get_string('action'));
    r.put('review_version', 1);
    r.put('status', 'OBSERVED_NATIVE_SQL_RESULT');
    r.put('result_kind', kind);
    r.put('context_receipt', proof);
    r.put('sql_tool', stored.get_string('native_sql_tool'));
    r.put('action', stored.get_string('action'));
    r.put('sql_observation_id', stored.get_string('sql_observation_id'));
    r.put('native_sql_input', stored.get_object('native_input'));
    r.put('native_output_json', stored.get_string('native_output_json'));
    r.put('native_result_sha256', stored.get_string('native_result_sha256'));
    IF kind = 'ROWS' THEN
      r.put('answer_text', display_rows(obs.get_clob('result')));
    ELSIF kind = 'NO_ROWS' THEN
      r.put('answer_text', '조회 조건에 해당하는 데이터가 없습니다. 요청하신 정보가 현재 허용된 조회 범위에 없을 수도 있습니다.');
    ELSE
      r.put('answer_text', obs.get_string('result'));
    END IF;
    RETURN r.to_clob();
  END;

  -- 제시한 후보에 포함된 ID만 확정한다. 실제 Human 응답인지는 이 함수만으로 증명하지 못한다.
  -- 실제 대기/응답 이력은 Human Tool에서 검증해야 한다.
  FUNCTION confirm_product(p_product_id VARCHAR2) RETURN CLOB IS
    v CLOB;
    o JSON_OBJECT_T;
    p JSON_OBJECT_T;
    items JSON_ARRAY_T;
    x JSON_OBJECT_T;
    chosen JSON_OBJECT_T;
    filtered JSON_ARRAY_T := JSON_ARRAY_T();
    selected_matches JSON_ARRAY_T := JSON_ARRAY_T();
    bindings JSON_ARRAY_T;
    found BOOLEAN := FALSE;
    pid NUMBER;
  BEGIN
    v := DBMS_CLOUD_AI_AGENT.GET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_h3_standard_context'
    );
    IF v IS NULL THEN
      RETURN problem('STANDARD_CONTEXT_MISSING');
    END IF;
    o := JSON_OBJECT_T.parse(v);
    IF NVL(o.get_string('status'), '?') <> 'NEEDS_CLARIFICATION'
       OR NOT o.has('product_resolution') THEN
      RETURN problem('NOT_WAITING_FOR_PRODUCT');
    END IF;
    IF NOT same_receipt('poc_h3_context_written', control_receipt(v)) THEN
      RETURN problem('CONTEXT_WRITE_STAMP_MISMATCH');
    END IF;
    IF p_product_id IS NULL OR NOT REGEXP_LIKE(p_product_id, '^[0-9]+$') THEN
      RETURN problem('ACTUAL_CANDIDATE_ID_REQUIRED');
    END IF;
    pid := TO_NUMBER(p_product_id);
    p := o.get_object('product_resolution');
    items := p.get_array('matches');
    FOR i IN 0..items.get_size()-1 LOOP
      x := TREAT(items.get(i) AS JSON_OBJECT_T);
      IF x.get_number('prod_id') = pid THEN
        chosen := x;
        found := TRUE;
        EXIT;
      END IF;
    END LOOP;
    IF NOT found THEN
      RETURN problem('CANDIDATE_NOT_OFFERED');
    END IF;
    -- 최초 후보는 이력으로 보존하고, 다음 Agent가 읽는 현재 해소 결과는 선택한 한 건으로 맞춘다.
    o.put('offered_product_resolution', JSON_ELEMENT_T.parse(p.to_clob()));
    selected_matches.append(chosen);
    p.put('matches', selected_matches);
    p.put('status', 'MATCH');
    p.put('match_count', 1);
    p.put('truncated', FALSE);
    o.put('product_resolution', p);
    bindings := o.get_array('bindings');
    FOR i IN 0..bindings.get_size()-1 LOOP
      x := TREAT(bindings.get(i) AS JSON_OBJECT_T);
      IF x.get_string('domain') <> 'product' OR x.get_string('value_key') = TO_CHAR(pid) THEN
        filtered.append(x);
      END IF;
    END LOOP;
    o.put('bindings', filtered);
    o.put('confirmed_product_id', pid);
    o.put('selected_product', chosen);
    o.put('revision', o.get_number('revision') + 1);
    o.put('status', 'READY');
    o.put('needs_human', FALSE);
    save_context(o);
    RETURN o.to_clob();
  END;

  -- LLM에는 CURRENT만 전달하게 한다. 질문 원문은 Oracle의 현재 대화와 실행에서 읽는다.
  -- 프로세스 전체의 최신 행을 사용하지 않는다. 실행이 없거나 둘 이상이면 조회를 중단한다.
  FUNCTION active_request(p_role VARCHAR2, p_marker VARCHAR2) RETURN CLOB IS
    cid      VARCHAR2(4000) := DBMS_CLOUD_AI.GET_CONVERSATION_ID();
    exec_id  VARCHAR2(4000);
    saved_id VARCHAR2(4000);
    original_text CLOB;
    q VARCHAR2(32767);
  BEGIN
    IF p_marker IS NULL OR p_marker <> 'CURRENT' OR p_role IS NULL
       OR p_role NOT IN ('STANDARD','REVIEW') THEN
      RETURN problem('INVALID_REQUEST_MARKER');
    END IF;
    IF cid IS NULL THEN RETURN problem('CONVERSATION_REQUIRED'); END IF;
    BEGIN
      -- 현재 Task와 최초 표준화 Task의 실행 ID가 같아야 한다.
      SELECT h.team_exec_id, first_task.input
        INTO exec_id, original_text
        FROM user_ai_agent_team_history h
        JOIN user_ai_agent_task_history t
          ON t.team_exec_id = h.team_exec_id AND t.team_name = h.team_name
        JOIN user_ai_agent_task_history first_task
          ON first_task.team_exec_id = h.team_exec_id AND first_task.team_name = h.team_name
       WHERE h.conversation_id = cid
         AND h.team_name = 'POC_H3_CHAIN_TEAM'
         AND h.state = 'RUNNING'
         AND t.state = 'RUNNING'
         AND t.agent_name = 'POC_H3_' || p_role
         AND t.task_name = 'POC_H3_' || p_role || '_TASK'
         AND first_task.task_order = 0
         AND first_task.task_name = 'POC_H3_STANDARD_TASK';
    EXCEPTION
      WHEN NO_DATA_FOUND THEN RETURN problem('ACTIVE_REQUEST_MISSING');
      WHEN TOO_MANY_ROWS THEN RETURN problem('ACTIVE_REQUEST_AMBIGUOUS');
    END;
    IF original_text IS NULL OR DBMS_LOB.GETLENGTH(original_text) NOT BETWEEN 1 AND 3500 THEN
      RETURN problem('INVALID_QUESTION');
    END IF;
    q := DBMS_LOB.SUBSTR(original_text,3500,1);
    IF p_role = 'STANDARD' THEN
      DBMS_CLOUD_AI_AGENT.SET_VARIABLE(namespace => 'state_variables',
        name => 'poc_h3_request_exec', value => exec_id);
      RETURN control_receipt(standardize(q));
    END IF;
    saved_id := DBMS_CLOUD_AI_AGENT.GET_VARIABLE(namespace => 'state_variables',
      name => 'poc_h3_request_exec');
    IF saved_id IS NULL OR saved_id <> exec_id THEN
      RETURN problem('REQUEST_EXECUTION_MISMATCH');
    END IF;
    RETURN review_observation(q);
  END;
END;
/

-- ==========================================================
-- 4.3 Function (Tool에 등록하는 PL/SQL 함수)
-- CREATE_TOOL의 function 속성으로 지정한다.
-- ==========================================================

CREATE OR REPLACE FUNCTION POC_H3_STANDARD_FN(p_question VARCHAR2) RETURN CLOB AUTHID CURRENT_USER IS
BEGIN
  RETURN POC_H3_CTX.active_request('STANDARD',p_question);
END;
/

CREATE OR REPLACE FUNCTION POC_H3_REVIEW_FN(p_question VARCHAR2) RETURN CLOB AUTHID CURRENT_USER IS
BEGIN
  RETURN POC_H3_CTX.active_request('REVIEW',p_question);
END;
/

CREATE OR REPLACE FUNCTION POC_H3_CONFIRM_FN(p_product_id VARCHAR2) RETURN CLOB AUTHID CURRENT_USER IS
BEGIN
  RETURN POC_H3_CTX.control_receipt(POC_H3_CTX.confirm_product(p_product_id));
END;
/

-- 원문/표준 문맥을 읽어 Oracle 기본 SQL Tool의 RUN_TOOL API로 전달하는 어댑터다.
-- 모델은 세 가지 action 중 하나만 선택한다. SQL 작성이나 Agent/Team 실행 제어는 하지 않는다.
CREATE OR REPLACE FUNCTION POC_H3_EXEC_FN(p_action VARCHAR2) RETURN CLOB AUTHID CURRENT_USER IS
BEGIN
  RETURN POC_H3_CTX.execute_sql(p_action);
END;
/
