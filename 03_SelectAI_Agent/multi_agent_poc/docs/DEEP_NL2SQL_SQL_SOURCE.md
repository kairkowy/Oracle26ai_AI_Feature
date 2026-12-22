# Deep NL2SQL POC SQL·PL/SQL 코드

[POC 실행 가이드](DEEP_NL2SQL.md) · [DB에서 RDF/OWL로 변환하는 과정](DEEP_NL2SQL_DB_TO_RDF_OWL.md)

각 단계의 코드 전문을 아래에서 펼쳐볼 수 있다. 설치할 때는 LAB 계정에서 원본 SQL 파일을 실행한다.

## 테이블·그래프·데이터 구조도

```mermaid
flowchart TB
    subgraph sources["LAB · 업무 지식 원천"]
        aliases["POC_STD_VALUE · POC_STD_ALIAS<br/>국가·성별·상품군 표준값과 동의어"]
        metrics["POC_AI_FIELD · POC_QUESTION_TERM<br/>매출액 지표와 질문 표현"]
        joins["POC_AI_JOIN · POC_AI_DATASET<br/>조인 정의"]
        channels["CHANNELS<br/>CHANNEL_ID = 4 · Internet"]
    end

    stage["DNL2SQL_RDF_STAGE<br/>주어 · 술어 · 목적어"]
    aliases --> stage
    metrics --> stage
    joins --> stage
    channels --> stage

    subgraph network["LAB · RDF 네트워크 DNL2SQL_NET"]
        biz["DNL2SQL_BIZ<br/>명시적 업무 개념·관계·코드"]
        rdfs["DNL2SQL_RDFS<br/>온라인 채널의 상위 분류: 비대면 채널"]
        owl["DNL2SQL_OWL<br/>온라인 채널과 전자상거래 채널의 동치"]
        biz -->|"RDFS 추론"| rdfs
        biz -->|"OWLPrime 추론"| owl
    end
    stage -->|"RDF 적재"| biz

    context["SEM_MATCH → 업무 맥락 JSON<br/>지표 · 필터 값 · 물리 컬럼 · 조인 정의"]
    biz -->|"ASSERTED"| context
    rdfs -->|"RDFS"| context
    owl -->|"OWL"| context

    ask["업무 자연어 질문"]
    sql["Select AI SQL Tool<br/>질문과 업무 맥락으로 SQL 생성"]
    ask --> sql
    context --> sql

    subgraph facts["LAB · 판매이력 조회 대상"]
        sales["SALES<br/>AMOUNT_SOLD · CHANNEL_ID · PROD_ID · CUST_ID"]
        products["PRODUCTS<br/>PROD_ID · PROD_CATEGORY"]
        customers["CUSTOMERS<br/>CUST_ID · CUST_GENDER · COUNTRY_ID"]
        countries["COUNTRIES<br/>COUNTRY_ID · COUNTRY_NAME"]
        sales ---|"PROD_ID"| products
        sales ---|"CUST_ID"| customers
        customers ---|"COUNTRY_ID"| countries
    end
    sql -->|"생성 SQL 실행"| sales
    sales -->|"집계 결과"| result["Agent 답변 및 기준 SQL 검증"]
```

예를 들어 **비대면 채널 매출액 합계**를 물으면 RDFS 추론 결과에서 Internet 채널 코드 `4`를 찾는다. Select AI는 이 코드를 `LAB.SALES.CHANNEL_ID = 4`에 적용하고, `SUM(AMOUNT_SOLD)`를 실행한다. LAB에서 반환된 **13,706,802.03**은 독립 기준 SQL의 결과와 일치했다. [LAB 질문별 검증 결과](DEEP_NL2SQL_QUESTION_RESULTS.md)

## 전체 설치

<details>
<summary>deep_nl2sql_install.sql 코드 보기</summary>

```sql
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON
SET SERVEROUTPUT ON
@@deep_nl2sql_00_precheck.sql
@@deep_nl2sql_01_graph.sql
@@deep_nl2sql_02_graph_tool.sql
@@deep_nl2sql_03_agents.sql
```

</details>

## LAB 계정과 원본 데이터 점검

<details>
<summary>deep_nl2sql_00_precheck.sql 코드 보기</summary>

```sql
-- Execute as LAB. The existing POC and the SH copies are prerequisites.
DECLARE
  n NUMBER;
BEGIN
  IF USER <> 'LAB' THEN
    RAISE_APPLICATION_ERROR(-20800, 'Connect as LAB');
  END IF;
  SELECT COUNT(*) INTO n FROM user_tables WHERE table_name IN (
    'SALES','PRODUCTS','CUSTOMERS','COUNTRIES','TIMES','CHANNELS',
    'POC_STD_VALUE','POC_STD_ALIAS','POC_QUESTION_TERM','POC_AI_FIELD','POC_AI_JOIN','POC_AI_DATASET'
  );
  IF n <> 12 THEN
    RAISE_APPLICATION_ERROR(-20801, 'Missing LAB source or reference table; see README');
  END IF;
  SELECT COUNT(DISTINCT profile_name) INTO n FROM user_cloud_ai_profile_attributes
  WHERE profile_name IN ('POC_N3_AGENT_PROFILE','POC_N3_SALES_PROFILE');
  IF n <> 2 THEN
    RAISE_APPLICATION_ERROR(-20802, 'Prepare the existing POC_N3 profiles first');
  END IF;
  SELECT COUNT(*) INTO n FROM user_cloud_ai_profile_attributes
  WHERE profile_name = 'POC_N3_SALES_PROFILE'
    AND LOWER(attribute_name) = 'enforce_object_list' AND LOWER(DBMS_LOB.SUBSTR(attribute_value, 16, 1)) = 'true';
  IF n <> 1 THEN
    RAISE_APPLICATION_ERROR(-20805, 'Enable enforce_object_list on the LAB SH-source profile');
  END IF;
  SELECT COUNT(*) INTO n FROM channels WHERE UPPER(TRIM(channel_desc)) = 'INTERNET';
  IF n <> 1 THEN
    RAISE_APPLICATION_ERROR(-20803, 'Expected exactly one LAB.CHANNELS Internet row');
  END IF;
  SELECT COUNT(*) INTO n FROM poc_ai_field
    WHERE field_key = 'revenue' AND sql_expression = 'S.AMOUNT_SOLD' AND default_agg = 'SUM';
  IF n <> 1 THEN
    RAISE_APPLICATION_ERROR(-20804, 'Review the revenue-to-SALES mapping');
  END IF;
END;
/
```

</details>

## 표준화 데이터의 RDF 변환과 RDFS·OWL 추론

<details>
<summary>deep_nl2sql_01_graph.sql 코드 보기</summary>

```sql
-- Create a schema-private network for this POC using LAB's default tablespace.
DECLARE
  default_ts user_users.default_tablespace%TYPE;
BEGIN
  SELECT default_tablespace INTO default_ts FROM user_users;
  SEM_APIS.CREATE_RDF_NETWORK(default_ts, network_owner=>'LAB', network_name=>'DNL2SQL_NET');
  SEM_APIS.CREATE_RDF_GRAPH('DNL2SQL_BIZ', NULL, NULL,
    network_owner=>'LAB', network_name=>'DNL2SQL_NET');
END;
/

CREATE TABLE dnl2sql_rdf_stage (
  rdf$stc_sub  VARCHAR2(4000) NOT NULL,
  rdf$stc_pred VARCHAR2(4000) NOT NULL,
  rdf$stc_obj  VARCHAR2(4000) NOT NULL
);

-- Explicit ontology, physical mappings and source rows become N-Triples terms.
DECLARE
  base CONSTANT VARCHAR2(100) := 'https://example.org/lab/deep-nl2sql/';
  rdf_type CONSTANT VARCHAR2(100) := 'http://www.w3.org/1999/02/22-rdf-syntax-ns#type';
  owl_class CONSTANT VARCHAR2(100) := 'http://www.w3.org/2002/07/owl#Class';
  subclass CONSTANT VARCHAR2(100) := 'http://www.w3.org/2000/01/rdf-schema#subClassOf';
  alt_label CONSTANT VARCHAR2(100) := 'http://www.w3.org/2004/02/skos/core#altLabel';
  label CONSTANT VARCHAR2(100) := 'http://www.w3.org/2000/01/rdf-schema#label';

  node VARCHAR2(4000);

  FUNCTION iri(p_value VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN '<' || p_value || '>';
  END;

  FUNCTION literal(p_value VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN '"' || REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(p_value,
      '\', '\\'), '"', '\"'), CHR(13), '\r'), CHR(10), '\n'), CHR(9), '\t') || '"';
  END;

  PROCEDURE triple(p_sub VARCHAR2, p_pred VARCHAR2, p_obj VARCHAR2) IS
    subject_term VARCHAR2(4000) := iri(base || p_sub);
    predicate_term VARCHAR2(4000) := iri(p_pred);
    object_term VARCHAR2(4000) := SEM_APIS.ESCAPE_RDF_TERM(p_obj, options=>'UNI_ONLY=T');
  BEGIN
    INSERT INTO dnl2sql_rdf_stage VALUES (subject_term, predicate_term, object_term);
  END;

  PROCEDURE text_value(p_sub VARCHAR2, p_property VARCHAR2, p_value VARCHAR2) IS
  BEGIN
    IF p_value IS NOT NULL THEN
      triple(p_sub, base || p_property, literal(p_value));
    END IF;
  END;

  FUNCTION value_key(p_domain VARCHAR2, p_key VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN 'value/' || p_domain || '/' || RAWTOHEX(UTL_I18N.STRING_TO_RAW(p_key, 'AL32UTF8'));
  END;

BEGIN
  triple('ontology', rdf_type, iri('http://www.w3.org/2002/07/owl#Ontology'));
  FOR c IN (SELECT column_value AS class_key FROM TABLE(SYS.ODCIVARCHAR2LIST(
    'Metric','StandardValue','Channel','OnlineChannel','RemoteChannel','ECommerceChannel'
  ))) LOOP
    triple(c.class_key, rdf_type, iri(owl_class));
  END LOOP;
  triple('OnlineChannel', subclass, iri(base || 'RemoteChannel'));
  triple('RemoteChannel', subclass, iri(base || 'Channel'));
  triple('ECommerceChannel', 'http://www.w3.org/2002/07/owl#equivalentClass',
    iri(base || 'OnlineChannel'));
  triple('OnlineChannel', label, literal('온라인 채널') || '@ko');
  triple('RemoteChannel', label, literal('비대면 채널') || '@ko');
  triple('ECommerceChannel', label, literal('전자상거래 채널') || '@ko');

  -- Only the reviewed Internet mapping is assigned to a subclass.
  FOR c IN (
    SELECT channel_id, channel_desc FROM channels WHERE UPPER(TRIM(channel_desc)) = 'INTERNET'
  ) LOOP
    node := 'channel/' || TO_CHAR(c.channel_id, 'TM9');
    triple(node, rdf_type, iri(base || 'OnlineChannel'));
    triple(node, label, literal(c.channel_desc));
    triple(node, base || 'channelId', literal(TO_CHAR(c.channel_id, 'TM9')) ||
      '^^<http://www.w3.org/2001/XMLSchema#integer>');
    text_value(node, 'source', 'LAB.CHANNELS.CHANNEL_ID=' || TO_CHAR(c.channel_id, 'TM9'));
  END LOOP;

  FOR m IN (SELECT * FROM poc_ai_field WHERE field_key = 'revenue') LOOP
    triple('metric/revenue', rdf_type, iri(base || 'Metric'));
    triple('metric/revenue', label, literal(m.label_ko) || '@ko');
    text_value('metric/revenue', 'aggregation', m.default_agg);
    text_value('metric/revenue', 'column', 'LAB.SALES.AMOUNT_SOLD');
    text_value('metric/revenue', 'definition', m.description);
    text_value('metric/revenue', 'source', 'POC_AI_FIELD:revenue');
  END LOOP;
  FOR t IN (
    SELECT term_key, term_text FROM poc_question_term
    WHERE term_kind = 'FIELD' AND target_key = 'revenue'
  ) LOOP
    triple('metric/revenue', alt_label, literal(t.term_text));
    text_value('metric/revenue', 'source', 'POC_QUESTION_TERM:' || TO_CHAR(t.term_key, 'TM9'));
  END LOOP;
  FOR d IN (
    SELECT v.*, CASE domain_key
      WHEN 'country' THEN 'LAB.COUNTRIES.COUNTRY_NAME'
      WHEN 'gender' THEN 'LAB.CUSTOMERS.CUST_GENDER'
      WHEN 'category' THEN 'LAB.PRODUCTS.PROD_CATEGORY'
    END AS source_column
    FROM poc_std_value v WHERE domain_key IN ('country','gender','category')
  ) LOOP
    node := value_key(d.domain_key, d.value_key);
    triple(node, rdf_type, iri(base || 'StandardValue'));
    IF d.ko_name IS NOT NULL THEN
      triple(node, label, literal(d.ko_name) || '@ko');
    END IF;
    text_value(node, 'domain', d.domain_key);
    text_value(node, 'column', d.source_column);
    text_value(node, 'dbValue', d.db_value);
    text_value(node, 'source', 'POC_STD_VALUE:' || d.domain_key || '/' || d.value_key);
  END LOOP;
  FOR a IN (
    SELECT domain_key, value_key, alias_text FROM poc_std_alias
    WHERE domain_key IN ('country','gender','category')
  ) LOOP
    node := value_key(a.domain_key, a.value_key);
    triple(node, alt_label, literal(a.alias_text));
    text_value(node, 'source', 'POC_STD_ALIAS:' || a.domain_key || '/' ||
      a.value_key || '/' || a.alias_text);
  END LOOP;

  FOR j IN (SELECT join_key, join_sql FROM poc_ai_join
            WHERE dataset_key = 'sales' AND join_key = 'country') LOOP
    text_value('join/' || j.join_key, 'joinDefinition', j.join_sql);
    text_value('join/' || j.join_key, 'source', 'POC_AI_JOIN:sales/' || j.join_key);
  END LOOP;
  FOR d IN (SELECT base_from FROM poc_ai_dataset WHERE dataset_key = 'sales') LOOP
    text_value('join/product', 'joinDefinition', d.base_from);
    text_value('join/product', 'source', 'POC_AI_DATASET:sales');
  END LOOP;
  COMMIT;
END;
/

SELECT COUNT(*) AS staged_triples FROM dnl2sql_rdf_stage;
SELECT rdf$stc_sub, rdf$stc_pred, rdf$stc_obj FROM dnl2sql_rdf_stage
WHERE rdf$stc_pred LIKE '%subClassOf%' OR rdf$stc_pred LIKE '%equivalentClass%'
ORDER BY rdf$stc_sub;

BEGIN
  SEM_APIS.BULK_LOAD_RDF_GRAPH('DNL2SQL_BIZ', USER, 'DNL2SQL_RDF_STAGE', flags=>'PARSE',
    network_owner=>'LAB', network_name=>'DNL2SQL_NET');
  SEM_APIS.CREATE_INFERRED_GRAPH('DNL2SQL_RDFS', SEM_MODELS('DNL2SQL_BIZ'), SEM_RULEBASES('RDFS'),
    network_owner=>'LAB', network_name=>'DNL2SQL_NET');
  SEM_APIS.CREATE_INFERRED_GRAPH('DNL2SQL_OWL', SEM_MODELS('DNL2SQL_BIZ'), SEM_RULEBASES('OWLPRIME'),
    network_owner=>'LAB', network_name=>'DNL2SQL_NET');
END;
/
```

</details>

## 그래프 조회와 Select AI SQL Tool 호출

<details>
<summary>deep_nl2sql_02_graph_tool.sql 코드 보기</summary>

```sql
CREATE OR REPLACE PACKAGE dnl2sql_graph AUTHID CURRENT_USER AS
  FUNCTION context_for(p_question VARCHAR2, p_mode VARCHAR2 DEFAULT 'RDFS') RETURN CLOB;
END;
/
SHOW ERRORS
CREATE OR REPLACE PACKAGE BODY dnl2sql_graph AS
  FUNCTION context_for(p_question VARCHAR2, p_mode VARCHAR2 DEFAULT 'RDFS') RETURN CLOB IS
    rule_sql VARCHAR2(40);
    members SYS_REFCURSOR;
    member_iri VARCHAR2(4000);
    member_id VARCHAR2(4000);
    member_label VARCHAR2(4000);
    member_source VARCHAR2(4000);
    out_ctx JSON_OBJECT_T := JSON_OBJECT_T();
    metric JSON_OBJECT_T := JSON_OBJECT_T();
    filters JSON_OBJECT_T := JSON_OBJECT_T();
    channel_ids JSON_ARRAY_T := JSON_ARRAY_T();
    channels JSON_ARRAY_T := JSON_ARRAY_T();
    joins JSON_ARRAY_T := JSON_ARRAY_T();
    item JSON_OBJECT_T;
    wanted_class VARCHAR2(4000);
    mode_name VARCHAR2(20) := UPPER(p_mode);
    q VARCHAR2(2000);
    class_count PLS_INTEGER;
  BEGIN
    IF TRIM(p_question) IS NULL OR LENGTH(p_question) > 1000
       OR mode_name IS NULL OR mode_name NOT IN ('ASSERTED','RDFS','OWL') THEN
      RAISE_APPLICATION_ERROR(-20810, 'Supply a question and ASSERTED, RDFS or OWL');
    END IF;
    q := LOWER(TRIM(p_question));
    -- SEM_MATCH resolves the rulebase during SQL cursor description.
    rule_sql := CASE mode_name
      WHEN 'RDFS' THEN 'SEM_RULEBASES(''RDFS'')'
      WHEN 'OWL' THEN 'SEM_RULEBASES(''OWLPRIME'')'
      ELSE 'NULL'
    END;
    out_ctx.put('mode', mode_name);
    out_ctx.put('status', 'NEEDS_CLARIFICATION');

    FOR r IN (
      SELECT DISTINCT aggregation, source_col, definition
      FROM TABLE(SEM_MATCH(q'~
        PREFIX biz: <https://example.org/lab/deep-nl2sql/>
        PREFIX skos: <http://www.w3.org/2004/02/skos/core#>
        SELECT ?aggregation ?source_col ?definition ?term WHERE {
          <https://example.org/lab/deep-nl2sql/metric/revenue> skos:altLabel ?term .
          <https://example.org/lab/deep-nl2sql/metric/revenue> biz:aggregation ?aggregation ;
                             biz:column ?source_col ; biz:definition ?definition .
        }~', SEM_MODELS('DNL2SQL_BIZ'), NULL, NULL, NULL,
        network_owner=>'LAB', network_name=>'DNL2SQL_NET'))
      WHERE INSTR(q, LOWER(term)) > 0
    ) LOOP
      metric.put('iri', 'https://example.org/lab/deep-nl2sql/metric/revenue');
      metric.put('aggregate', r.aggregation);
      metric.put('column', r.source_col);
      metric.put('definition', r.definition);
      metric.put('source', 'POC_AI_FIELD:revenue / POC_QUESTION_TERM');
    END LOOP;
    IF NOT metric.has('column') OR REGEXP_LIKE(q, '평균|순매출|최대|최소|상위|하위|제외|빼고|[^ ]별|average|top[[:space:]]') THEN
      out_ctx.put('reason', 'REQUEST_OUTSIDE_SUPPORTED_TOTALS');
      RETURN out_ctx.to_clob();
    END IF;
    out_ctx.put('metric', metric);

    SELECT MIN(resource_iri), COUNT(DISTINCT resource_iri) INTO wanted_class, class_count
    FROM TABLE(SEM_MATCH(q'~
      PREFIX owl: <http://www.w3.org/2002/07/owl#>
      PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
      SELECT ?resource_iri ?term WHERE {
        ?resource_iri a owl:Class ; rdfs:label ?term .
      }~', SEM_MODELS('DNL2SQL_BIZ'), NULL, NULL, NULL,
      network_owner=>'LAB', network_name=>'DNL2SQL_NET'))
    WHERE INSTR(q, LOWER(term)) > 0;
    IF class_count > 1 THEN
      out_ctx.put('reason', 'MULTIPLE_CHANNEL_CLASSES');
      RETURN out_ctx.to_clob();
    END IF;

    IF wanted_class IS NOT NULL THEN
      OPEN members FOR q'!
        SELECT DISTINCT channel, channel_id, channel_label, source_row
        FROM TABLE(SEM_MATCH(q'~
          PREFIX biz: <https://example.org/lab/deep-nl2sql/>
          PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
          SELECT ?channel ?channel_type ?channel_id ?channel_label ?source_row WHERE {
            ?channel a ?channel_type ; biz:channelId ?channel_id ;
              rdfs:label ?channel_label ; biz:source ?source_row .
          }~', SEM_MODELS('DNL2SQL_BIZ'), !' || rule_sql || q'!,
          NULL, NULL, network_owner=>'LAB', network_name=>'DNL2SQL_NET'))
        WHERE channel_type = :wanted_class ORDER BY channel_id!'
        USING wanted_class;
      LOOP
        FETCH members INTO member_iri, member_id, member_label, member_source;
        EXIT WHEN members%NOTFOUND;
        channel_ids.append(TO_NUMBER(member_id));
        item := JSON_OBJECT_T();
        item.put('iri', member_iri);
        item.put('label', member_label);
        item.put('source', member_source);
        channels.append(item);
      END LOOP;
      CLOSE members;
      out_ctx.put('channel_class', wanted_class);
      out_ctx.put('channel_ids', channel_ids);
      out_ctx.put('channel_members', channels);
      IF channel_ids.get_size() = 0 THEN
        out_ctx.put('reason', 'CHANNEL_MEMBERS_NOT_RESOLVED');
        RETURN out_ctx.to_clob();
      END IF;
      out_ctx.put('channel_column', 'LAB.SALES.CHANNEL_ID');
    END IF;

    FOR r IN (
      SELECT DISTINCT resource_iri, domain, source_col, db_value
      FROM TABLE(SEM_MATCH(q'~
        PREFIX biz: <https://example.org/lab/deep-nl2sql/>
        PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
        PREFIX skos: <http://www.w3.org/2004/02/skos/core#>
        SELECT ?resource_iri ?domain ?source_col ?db_value ?term WHERE {
          ?resource_iri a biz:StandardValue ; biz:domain ?domain ;
            biz:column ?source_col ; biz:dbValue ?db_value .
          { ?resource_iri rdfs:label ?term } UNION { ?resource_iri skos:altLabel ?term }
        }~', SEM_MODELS('DNL2SQL_BIZ'), NULL, NULL, NULL,
        network_owner=>'LAB', network_name=>'DNL2SQL_NET'))
      WHERE INSTR(q, LOWER(term)) > 0
        AND (REGEXP_LIKE(term, '[^ -~]') OR
          INSTR(' ' || REGEXP_REPLACE(q, '[^a-z0-9]+', ' ') || ' ',
                ' ' || REGEXP_REPLACE(LOWER(term), '[^a-z0-9]+', ' ') || ' ') > 0)
      ORDER BY domain, resource_iri
    ) LOOP
      IF filters.has(r.domain) THEN
        out_ctx.put('reason', 'MULTIPLE_VALUES_' || UPPER(r.domain));
        RETURN out_ctx.to_clob();
      END IF;
      item := JSON_OBJECT_T();
      item.put('iri', r.resource_iri);
      item.put('column', r.source_col);
      item.put('value', r.db_value);
      filters.put(r.domain, item);
    END LOOP;
    out_ctx.put('filters', filters);
    IF wanted_class IS NULL AND filters.get_size() = 0
       AND NOT REGEXP_LIKE(q, '판매[[:space:]]*이력|sales[[:space:]]+history') THEN
      out_ctx.put('reason', 'DATASET_SCOPE_UNRESOLVED');
      RETURN out_ctx.to_clob();
    END IF;

    FOR r IN (
      SELECT path, definition, source_row
      FROM TABLE(SEM_MATCH(q'~
        PREFIX biz: <https://example.org/lab/deep-nl2sql/>
        SELECT ?path ?definition ?source_row WHERE {
          ?path biz:joinDefinition ?definition ; biz:source ?source_row .
        }~', SEM_MODELS('DNL2SQL_BIZ'), NULL, NULL, NULL,
        network_owner=>'LAB', network_name=>'DNL2SQL_NET'))
      ORDER BY path
    ) LOOP
      IF (r.path LIKE '%/product' AND filters.has('category'))
         OR (r.path LIKE '%/country' AND (filters.has('country') OR filters.has('gender')))
      THEN
        item := JSON_OBJECT_T();
        item.put('definition', r.definition);
        item.put('source', r.source_row);
        joins.append(item);
      END IF;
    END LOOP;
    out_ctx.put('joins', joins);
    out_ctx.put('status', 'READY');
    RETURN out_ctx.to_clob();
  END;
END;
/
SHOW ERRORS

CREATE OR REPLACE FUNCTION dnl2sql_lookup(p_request VARCHAR2) RETURN CLOB AUTHID CURRENT_USER IS
  question CLOB := DBMS_CLOUD_AI_AGENT.GET_VARIABLE('state_variables','dnl2sql_question');
  mode_value CLOB := DBMS_CLOUD_AI_AGENT.GET_VARIABLE('state_variables','dnl2sql_mode');
  context_json CLOB;
BEGIN
  IF NVL(p_request, '?') <> 'CURRENT' OR question IS NULL OR mode_value IS NULL THEN
    RAISE_APPLICATION_ERROR(-20811, 'Start through DNL2SQL_RUN');
  END IF;
  context_json := dnl2sql_graph.context_for(DBMS_LOB.SUBSTR(question, 1000, 1),
                                           DBMS_LOB.SUBSTR(mode_value, 20, 1));
  DBMS_CLOUD_AI_AGENT.SET_VARIABLE('state_variables','dnl2sql_context',context_json);
  RETURN context_json;
END;
/
SHOW ERRORS

CREATE OR REPLACE FUNCTION dnl2sql_query(p_request VARCHAR2) RETURN CLOB AUTHID CURRENT_USER IS
  context_json CLOB := DBMS_CLOUD_AI_AGENT.GET_VARIABLE('state_variables','dnl2sql_context');
  question CLOB := DBMS_CLOUD_AI_AGENT.GET_VARIABLE('state_variables','dnl2sql_question');
  previous CLOB := DBMS_CLOUD_AI_AGENT.GET_VARIABLE('state_variables','dnl2sql_observation');
  parsed JSON_OBJECT_T;
  payload JSON_OBJECT_T := JSON_OBJECT_T();
  evidence JSON_OBJECT_T := JSON_OBJECT_T();
  msg VARCHAR2(32767);
  native_output CLOB;
BEGIN
  IF NVL(p_request,'?') <> 'CURRENT' OR context_json IS NULL OR question IS NULL THEN
    RAISE_APPLICATION_ERROR(-20812, 'Graph lookup must run before SQL generation');
  END IF;
  IF previous IS NOT NULL THEN
    RETURN previous;
  END IF;
  parsed := JSON_OBJECT_T.parse(context_json);
  IF NVL(parsed.get_string('status'), '?') <> 'READY' THEN
    RETURN context_json;
  END IF;
  IF DBMS_LOB.GETLENGTH(context_json) > 5000 THEN
    RAISE_APPLICATION_ERROR(-20813, 'Graph context exceeds the POC prompt budget');
  END IF;
  msg := 'Business question: ' || DBMS_LOB.SUBSTR(question,1000,1) || CHR(10) ||
         'Resolved business context from the RDF graph: ' || DBMS_LOB.SUBSTR(context_json,4000,1) ||
         CHR(10) || 'Use the resolved aggregate, exact filter values and channel IDs. ' ||
         'Return actual data. Preserve the requested period and grain. ' ||
         'Use METRIC_VALUE as the aggregate alias.';
  payload.put('TOOL_NAME','DNL2SQL_NATIVE_SQL');
  payload.put('QUERY',msg);
  payload.put('ACTION','RUNSQL');
  evidence.put('started_at',TO_CHAR(SYSTIMESTAMP,'YYYY-MM-DD HH24:MI:SS.FF6 TZH:TZM'));
  native_output := DBMS_CLOUD_AI_AGENT.RUN_TOOL('DNL2SQL_NATIVE_SQL',payload.to_clob());
  IF native_output IS NULL THEN
    RAISE_APPLICATION_ERROR(-20814, 'SQL tool returned no observation');
  END IF;
  evidence.put('ended_at',TO_CHAR(SYSTIMESTAMP,'YYYY-MM-DD HH24:MI:SS.FF6 TZH:TZM'));
  evidence.put('conversation_id',DBMS_CLOUD_AI.GET_CONVERSATION_ID());
  evidence.put('native_input',payload);
  evidence.put('native_result',JSON_ELEMENT_T.parse(native_output));
  native_output := evidence.to_clob();
  DBMS_CLOUD_AI_AGENT.SET_VARIABLE('state_variables','dnl2sql_observation',native_output);
  RETURN native_output;
END;
/
SHOW ERRORS
DECLARE
  n NUMBER;
BEGIN
  SELECT COUNT(*) INTO n FROM user_errors WHERE name IN
    ('DNL2SQL_GRAPH','DNL2SQL_LOOKUP','DNL2SQL_QUERY') AND attribute='ERROR';
  IF n > 0 THEN RAISE_APPLICATION_ERROR(-20815,'Graph tools did not compile'); END IF;
END;
/
```

</details>

## Agent·Task·Team 등록과 실행

<details>
<summary>deep_nl2sql_03_agents.sql 코드 보기</summary>

```sql
-- Reuse the existing LAB SH-source profile and separate orchestration profile.
DECLARE
  PROCEDURE add_tool(p_name VARCHAR2, p_function VARCHAR2, p_description VARCHAR2) IS
    attrs CLOB;
  BEGIN
    SELECT JSON_OBJECT('function' VALUE p_function, 'instruction' VALUE p_description,
      'tool_inputs' VALUE JSON_ARRAY(JSON_OBJECT('name' VALUE 'P_REQUEST',
        'description' VALUE 'Pass the literal CURRENT.')) RETURNING CLOB)
    INTO attrs FROM dual;
    DBMS_CLOUD_AI_AGENT.CREATE_TOOL(p_name, attrs, 'enabled');
  END;

  PROCEDURE add_stage(p_agent VARCHAR2, p_task VARCHAR2, p_tool VARCHAR2,
    p_rule VARCHAR2, p_previous VARCHAR2 DEFAULT NULL) IS
    attrs CLOB;
  BEGIN
    SELECT JSON_OBJECT('profile_name' VALUE 'POC_N3_AGENT_PROFILE',
      'role' VALUE p_rule, 'enable_human_tool' VALUE 'false' FORMAT JSON RETURNING CLOB)
    INTO attrs FROM dual;
    DBMS_CLOUD_AI_AGENT.CREATE_AGENT(p_agent, attrs, 'enabled');
    SELECT JSON_OBJECT('instruction' VALUE
      ('Question: {query}' || CHR(10) || p_rule || CHR(10) ||
      'When a tool call is required, emit exactly the two plain-text lines below. Do not use Markdown, asterisks, or backticks.' || CHR(10) ||
      'Action: ' || p_tool || CHR(10) || 'Action Input: {"P_REQUEST":"CURRENT"}'),
      'tools' VALUE JSON_ARRAY(p_tool), 'input' VALUE p_previous,
      'enable_human_tool' VALUE 'false' FORMAT JSON ABSENT ON NULL RETURNING CLOB)
    INTO attrs FROM dual;
    DBMS_CLOUD_AI_AGENT.CREATE_TASK(p_task, attrs, 'enabled');
  END;
BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TOOL('DNL2SQL_NATIVE_SQL', q'~{
    "tool_type":"SQL","tool_params":{"profile_name":"POC_N3_SALES_PROFILE"},
    "instruction":"The QUERY is a natural-language prompt with RDF context. Use the confirmed physical mappings, business definitions and IDs."
  }~','enabled');
  add_tool('DNL2SQL_LOOKUP_TOOL','DNL2SQL_LOOKUP',
    'Read the RDF business ontology and save its resolved context for the SQL tool.');
  add_tool('DNL2SQL_QUERY_TOOL','DNL2SQL_QUERY',
    'Pass saved RDF context to the LAB SH-source SQL tool and return the real observation.');
  add_stage('DNL2SQL_KNOWLEDGE_AGENT','DNL2SQL_KNOWLEDGE_TASK','DNL2SQL_LOOKUP_TOOL',
    'Call the graph tool once using CURRENT. Return exactly READY after a READY graph observation. Otherwise return the actual reason code. Do not answer the sales question.');
  add_stage('DNL2SQL_QUERY_AGENT','DNL2SQL_QUERY_TASK','DNL2SQL_QUERY_TOOL',
    'If the prior task reports a scope or clarification failure, return its reason in Korean without invoking tools. For READY or unclear status, call the query tool once using CURRENT. After the real observation, report the result in Korean. Preserve numeric values exactly. Never add a currency or unit. If the observation needs clarification, report its reason.',
    'DNL2SQL_KNOWLEDGE_TASK');
  DBMS_CLOUD_AI_AGENT.CREATE_TEAM('DNL2SQL_TEAM', q'~{
    "process":"sequential",
    "agents":[
      {"name":"DNL2SQL_KNOWLEDGE_AGENT","task":"DNL2SQL_KNOWLEDGE_TASK"},
      {"name":"DNL2SQL_QUERY_AGENT","task":"DNL2SQL_QUERY_TASK"}
    ]
  }~','enabled');
END;
/

CREATE OR REPLACE PROCEDURE dnl2sql_run(
  p_question IN VARCHAR2, p_mode IN VARCHAR2 DEFAULT 'RDFS',
  p_answer OUT CLOB, p_conversation_id OUT VARCHAR2
) AUTHID CURRENT_USER IS
  params_json CLOB;
  screening JSON_OBJECT_T;
  scope_reason VARCHAR2(100);
BEGIN
  IF TRIM(p_question) IS NULL OR LENGTH(p_question) > 1000 OR p_mode IS NULL
     OR UPPER(p_mode) NOT IN ('ASSERTED','RDFS','OWL') THEN
    RAISE_APPLICATION_ERROR(-20816,'Supply a business question and a supported inference mode');
  END IF;
  p_conversation_id := DBMS_CLOUD_AI.CREATE_CONVERSATION(
    attributes=>'{"title":"Deep NL2SQL RDF POC","conversation_length":30}');
  -- Reject unresolved scope deterministically before launching model or SQL tasks.
  screening := JSON_OBJECT_T.parse(dnl2sql_graph.context_for(p_question, p_mode));
  IF NVL(screening.get_string('status'),'?') <> 'READY' THEN
    scope_reason := screening.get_string('reason');
    CASE scope_reason
      WHEN 'CHANNEL_MEMBERS_NOT_RESOLVED' THEN
        p_answer := '선택한 그래프 모드에서는 해당 채널의 구성 채널을 확인할 수 없습니다.';
      WHEN 'DATASET_SCOPE_UNRESOLVED' THEN
        p_answer := 'LAB 판매이력 데이터셋에서 요청한 매출 집계 대상을 확인할 수 없습니다.';
      WHEN 'REQUEST_OUTSIDE_SUPPORTED_TOTALS' THEN
        p_answer := '이 질문은 LAB 판매이력 데이터셋의 매출액 합계 조회 범위 밖입니다.';
      ELSE
        p_answer := 'LAB 판매이력 조회에 필요한 업무 조건을 확인해 주세요.';
    END CASE;
    RETURN;
  END IF;
  DBMS_CLOUD_AI.SET_CONVERSATION_ID(p_conversation_id);
  SELECT JSON_OBJECT('conversation_id' VALUE p_conversation_id,
    'state_variables' VALUE JSON_OBJECT('dnl2sql_question' VALUE p_question,
                                       'dnl2sql_mode' VALUE UPPER(p_mode)) RETURNING CLOB)
  INTO params_json FROM dual;
  p_answer := DBMS_CLOUD_AI_AGENT.RUN_TEAM('DNL2SQL_TEAM', p_question, params_json);
END;
/
SHOW ERRORS
DECLARE
  n NUMBER;
BEGIN
  SELECT COUNT(*) INTO n FROM user_errors
    WHERE name = 'DNL2SQL_RUN' AND attribute = 'ERROR';
  IF n > 0 THEN RAISE_APPLICATION_ERROR(-20817,'DNL2SQL_RUN did not compile'); END IF;
END;
/
```

</details>

## 그래프와 추론 검증

<details>
<summary>deep_nl2sql_04_verify_graph.sql 코드 보기</summary>

```sql
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET SERVEROUTPUT ON
SET DEFINE OFF
SET SQLBLANKLINES ON

-- Test inference independently of the LLM and verify physical LAB references.
DECLARE
  internet_id NUMBER;
  ctx JSON_OBJECT_T;
  ids JSON_ARRAY_T;
  filters JSON_OBJECT_T;
  PROCEDURE check_channel(p_label VARCHAR2, p_mode VARCHAR2, p_expected BOOLEAN) IS
  BEGIN
    ctx := JSON_OBJECT_T.parse(dnl2sql_graph.context_for(p_label || ' 매출액 합계', p_mode));
    ids := ctx.get_array('channel_ids');
    IF ids IS NULL THEN
      RAISE_APPLICATION_ERROR(-20820, 'No channel mapping for ' || p_label);
    END IF;
    IF p_expected THEN
      IF ctx.get_string('status') <> 'READY' OR ids.get_size() <> 1
         OR NVL(ids.get_number(0), -1) <> internet_id THEN
        RAISE_APPLICATION_ERROR(-20821, 'Incorrect inferred channel: '||p_label||' / '||p_mode);
      END IF;
    ELSIF ctx.get_string('reason') <> 'CHANNEL_MEMBERS_NOT_RESOLVED' OR ids.get_size() <> 0 THEN
      RAISE_APPLICATION_ERROR(-20822, 'Unexpected asserted or inferred member');
    END IF;
    DBMS_OUTPUT.PUT_LINE(p_label || ' / ' || p_mode || ' / ' || ids.to_string());
  END;
BEGIN
  SELECT channel_id INTO internet_id FROM LAB.CHANNELS WHERE UPPER(TRIM(channel_desc))='INTERNET';
  check_channel('온라인 채널','ASSERTED',TRUE);
  check_channel('비대면 채널','ASSERTED',FALSE);
  check_channel('비대면 채널','RDFS',TRUE);
  check_channel('전자상거래 채널','RDFS',FALSE);
  check_channel('전자상거래 채널','OWL',TRUE);
  ctx := JSON_OBJECT_T.parse(dnl2sql_graph.context_for('미국 여자 고객의 야구용품 매상 총액', 'RDFS'));
  filters := ctx.get_object('filters');
  IF NVL(ctx.get_string('status'),'?') <> 'READY' OR
     NVL(filters.get_object('country').get_string('value'),'?') <> 'United States of America' OR
     NVL(filters.get_object('gender').get_string('value'),'?') <> 'F' OR
     NVL(filters.get_object('category').get_string('value'),'?') <> 'Baseball' THEN
    RAISE_APPLICATION_ERROR(-20823, 'Dictionary values do not match the LAB reference case');
  END IF;
  DBMS_OUTPUT.PUT_LINE('Dictionary / ' || filters.to_string());
END;
/
```

</details>

## 실행 SQL과 기준 집계 비교

<details>
<summary>deep_nl2sql_05_verify_agent.sql 코드 보기</summary>

```sql
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET SERVEROUTPUT ON
SET DEFINE OFF
SET SQLBLANKLINES ON
SET LONG 100000
SET LONGCHUNKSIZE 100000

-- Run 04_verify_graph.sql before calling the model.
DECLARE
  answer CLOB;
  cid VARCHAR2(4000);
  tool_payload CLOB;
  lookup_payload CLOB;
  executed_sql CLOB;
  sql_input CLOB;
  graph_context JSON_OBJECT_T;
  evidence JSON_OBJECT_T;
  native_result JSON_OBJECT_T;
  rows_found JSON_ARRAY_T;
  result_row JSON_OBJECT_T;
  metric NUMBER;
  run_count NUMBER;
  team_count NUMBER;
  first_order NUMBER;
  second_order NUMBER;
  started_at TIMESTAMP WITH TIME ZONE;
  ended_at TIMESTAMP WITH TIME ZONE;
  FUNCTION reference_total(p_case VARCHAR2) RETURN NUMBER IS
    v NUMBER;
  BEGIN
    IF p_case = 'DICTIONARY' THEN
      SELECT SUM(s.amount_sold) INTO v
      FROM LAB.SALES s JOIN LAB.PRODUCTS p ON p.prod_id=s.prod_id
      JOIN LAB.CUSTOMERS c ON c.cust_id=s.cust_id
      JOIN LAB.COUNTRIES n ON n.country_id=c.country_id
      WHERE n.country_name='United States of America' AND c.cust_gender='F'
        AND p.prod_category='Baseball';
    ELSE
      SELECT SUM(s.amount_sold) INTO v FROM LAB.SALES s
      JOIN LAB.CHANNELS c ON c.channel_id=s.channel_id
      WHERE UPPER(TRIM(c.channel_desc))='INTERNET';
    END IF;
    RETURN v;
  END;

  PROCEDURE assert_run(p_case VARCHAR2, p_question VARCHAR2, p_mode VARCHAR2,
                       p_expected_reason VARCHAR2 DEFAULT NULL, p_existing_cid VARCHAR2 DEFAULT NULL) IS
    reference NUMBER;
  BEGIN
    IF p_existing_cid IS NULL THEN
      dnl2sql_run(p_question,p_mode,answer,cid);
    ELSE
      cid := p_existing_cid;
      SELECT t.result INTO answer
      FROM user_ai_agent_task_history t JOIN user_ai_agent_team_history h
        ON h.team_exec_id=t.team_exec_id AND h.team_name=t.team_name
      WHERE h.conversation_id=cid AND h.team_name='DNL2SQL_TEAM'
        AND h.state='SUCCEEDED' AND t.task_name='DNL2SQL_QUERY_TASK';
    END IF;
    DBMS_OUTPUT.PUT_LINE('CASE ' || p_case || ' / ' || p_mode || ' / ' || cid);

    IF p_expected_reason IS NOT NULL THEN
      SELECT COUNT(*) INTO team_count FROM user_ai_agent_team_history
      WHERE conversation_id=cid AND team_name='DNL2SQL_TEAM';
      IF team_count = 0 THEN
        graph_context := JSON_OBJECT_T.parse(dnl2sql_graph.context_for(p_question,p_mode));
        SELECT COUNT(*) INTO run_count FROM user_cloud_ai_conversation_prompts
        WHERE conversation_id=cid AND prompt_action='RUNSQL';
        IF run_count <> 0 OR NVL(graph_context.get_string('reason'),'?') <> p_expected_reason
          OR NVL(graph_context.get_string('status'),'?') <> 'NEEDS_CLARIFICATION'
          OR answer IS NULL THEN
          RAISE_APPLICATION_ERROR(-20831,'The Graph gate must return an answer and run no SQL');
        END IF;
        DBMS_OUTPUT.PUT_LINE('GRAPH ' || graph_context.to_string());
        DBMS_OUTPUT.PUT_LINE('PASS / graph gate / no Agent run / no RUNSQL / ' || p_expected_reason);
        DBMS_OUTPUT.PUT_LINE('ANSWER ' || DBMS_LOB.SUBSTR(answer,4000,1));
        RETURN;
      END IF;
    END IF;

    SELECT t.task_order, JSON_VALUE(COALESCE(t.tool_output,t.output),'$.result' RETURNING CLOB)
    INTO first_order, lookup_payload
    FROM user_ai_agent_tool_history t JOIN user_ai_agent_team_history h
      ON h.team_exec_id=t.team_exec_id
    WHERE h.conversation_id=cid AND h.team_name='DNL2SQL_TEAM'
      AND t.tool_name='DNL2SQL_LOOKUP_TOOL';

    IF lookup_payload IS NULL THEN
      RAISE_APPLICATION_ERROR(-20830,'Expected one observed graph lookup');
    END IF;
    graph_context := JSON_OBJECT_T.parse(lookup_payload);
    DBMS_OUTPUT.PUT_LINE('GRAPH ' || DBMS_LOB.SUBSTR(lookup_payload,5000,1));

    IF p_expected_reason IS NOT NULL THEN
      SELECT COUNT(*) INTO run_count FROM user_cloud_ai_conversation_prompts
      WHERE conversation_id=cid AND prompt_action='RUNSQL';
      IF run_count <> 0 OR NVL(graph_context.get_string('reason'),'?') <> p_expected_reason
        OR NVL(graph_context.get_string('status'),'?') <> 'NEEDS_CLARIFICATION'
        OR answer IS NULL THEN
        RAISE_APPLICATION_ERROR(-20831,'The rejected question should have an answer and no RUNSQL');
      END IF;
      DBMS_OUTPUT.PUT_LINE('PASS / no RUNSQL / ' || p_expected_reason);
      DBMS_OUTPUT.PUT_LINE('ANSWER ' || DBMS_LOB.SUBSTR(answer,4000,1));
      RETURN;
    END IF;

    SELECT t.task_order, JSON_VALUE(COALESCE(t.tool_output,t.output),'$.result' RETURNING CLOB)
    INTO second_order, tool_payload
    FROM user_ai_agent_tool_history t JOIN user_ai_agent_team_history h
      ON h.team_exec_id=t.team_exec_id
    WHERE h.conversation_id=cid AND h.team_name='DNL2SQL_TEAM'
      AND t.tool_name='DNL2SQL_QUERY_TOOL';

    IF first_order >= second_order OR tool_payload IS NULL THEN
      RAISE_APPLICATION_ERROR(-20830,'Graph and SQL tool were not observed in the required order');
    END IF;
    evidence := JSON_OBJECT_T.parse(tool_payload);
    IF NVL(graph_context.get_string('status'),'?') <> 'READY' THEN
      RAISE_APPLICATION_ERROR(-20832,'Context not ready');
    END IF;
    sql_input := evidence.get_object('native_input').get_clob('QUERY');
    IF sql_input IS NULL OR DBMS_LOB.INSTR(sql_input,DBMS_LOB.SUBSTR(lookup_payload,4000,1)) = 0 THEN
      RAISE_APPLICATION_ERROR(-20833,'Actual native SQL input did not include the graph context');
    END IF;
    started_at := TO_TIMESTAMP_TZ(evidence.get_string('started_at'),'YYYY-MM-DD HH24:MI:SS.FF6 TZH:TZM');
    ended_at := TO_TIMESTAMP_TZ(evidence.get_string('ended_at'),'YYYY-MM-DD HH24:MI:SS.FF6 TZH:TZM');
    SELECT prompt_response INTO executed_sql
    FROM user_cloud_ai_conversation_prompts
    WHERE conversation_id=cid AND prompt_action='RUNSQL' AND profile_name='POC_N3_SALES_PROFILE'
      AND created BETWEEN started_at AND ended_at
      AND DBMS_LOB.COMPARE(prompt,sql_input)=0;

    DBMS_OUTPUT.PUT_LINE('SQL ' || DBMS_LOB.SUBSTR(executed_sql,6000,1));
    native_result := evidence.get_object('native_result');
    rows_found := JSON_ARRAY_T.parse(native_result.get_clob('result'));
    IF rows_found.get_size() <> 1 THEN
      RAISE_APPLICATION_ERROR(-20834,'Expected one aggregate row');
    END IF;
    result_row := TREAT(rows_found.get(0) AS JSON_OBJECT_T);
    metric := result_row.get_number('METRIC_VALUE');
    reference := reference_total(p_case);
    IF metric IS NULL OR reference IS NULL OR metric <> reference THEN
      RAISE_APPLICATION_ERROR(-20835,'Native result and independent LAB baseline differ');
    END IF;
    DBMS_OUTPUT.PUT_LINE('PASS / metric_value = ' || TO_CHAR(metric,'TM9'));
    DBMS_OUTPUT.PUT_LINE('ANSWER ' || DBMS_LOB.SUBSTR(answer,4000,1));
  END;
BEGIN
  assert_run('DICTIONARY','미국 여자 고객의 야구용품 매상 총액을 알려줘.','RDFS');
  assert_run('CHANNEL','비대면 채널의 매출액 합계를 알려줘.','ASSERTED','CHANNEL_MEMBERS_NOT_RESOLVED');
  assert_run('CHANNEL','비대면 채널의 매출액 합계를 알려줘.','RDFS');
  assert_run('CHANNEL','전자상거래 채널의 매출액 합계를 알려줘.','OWL');
  assert_run('NONDOMAIN','내일 서울의 날씨를 알려줘.','RDFS','REQUEST_OUTSIDE_SUPPORTED_TOTALS');
  assert_run('NONDOMAIN','경쟁사의 매출액 합계를 알려줘.','RDFS','DATASET_SCOPE_UNRESOLVED');
END;
/
```

</details>
