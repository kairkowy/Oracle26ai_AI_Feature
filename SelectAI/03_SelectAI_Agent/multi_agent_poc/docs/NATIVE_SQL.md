# Oracle Select AI Agent 실행 스크립트

[고객 구현 가이드](./IMPLEMENTATION_GUIDE.md) · [POC 소개](../README.md) · [실행 가이드](./RUNBOOK.md) · [설치 소스](../hybrid/)

이전 버전은 [기존 H3에 지표 검토 추가](#upgrade_metricssql)를 확인한다. 변경이 반영된 LAB에서는 [현재 세션에서 Team 선택](#04_set_sessionsql)부터 시작한다. 신규 설치 시 Profile이 없다면 3절을 먼저 확인한다. 아래 SQL은 저장소의 각 파일과 같다.

| 순서 | 파일 | SQL 보기 | 역할 |
|---:|---|---|---|
| 1 | [install.sql](../hybrid/install.sql) | [신규 환경에 설치하기](./NATIVE_SQL.md#installsql) | 선행 조건을 검사하고 사전에 표현을 추가한다. PL/SQL 컴파일 상태를 확인한 다음 Tool, Agent, Task, Team을 등록한다. 기존 LAB에는 재실행하지 않는다. |
| 2 | [00_precheck.sql](../hybrid/00_precheck.sql) | [기존 데이터와 선행 객체 점검](./NATIVE_SQL.md#00_prechecksql) | SH와 사전, 메타정보, Profile 및 필수 API를 확인한다. 같은 이름의 H3 객체가 있으면 중단한다. |
| 3 | [01_profiles.sql](../hybrid/01_profiles.sql) | [Profile (모델과 조회 범위) 준비](./NATIVE_SQL.md#01_profilessql) | 선택 단계다. 세 Profile이 모두 없는 별도 환경에서 기존 POC_AI_PROFILE과 모델 연결을 확인한 뒤 설치 전에 실행한다. |
| 3a | [01a_metric_terms.sql](../hybrid/01a_metric_terms.sql) | [사전에 판매 지표 표현 등록](./NATIVE_SQL.md#01a_metric_termssql) | 기존 사전의 키와 뜻을 유지하고 누락된 표현만 추가한 뒤 커밋한다. 신규 설치와 기존 H3 업데이트가 함께 사용한다. |
| 4 | [02_context_tools.sql](../hybrid/02_context_tools.sql) | [표준화, SQL Tool 호출 및 결과 검토 구현](./NATIVE_SQL.md#02_context_toolssql) | POC_H3_CTX의 패키지 명세와 본문, Function Tool에 연결할 PL/SQL 함수 네 개를 생성한다. |
| 5 | [03_agents.sql](../hybrid/03_agents.sql) | [Tool, Agent, Task 등록](./NATIVE_SQL.md#03_agentssql) | Function Tool 네 개와 SQL Tool 두 개를 등록한다. Agent 세 개가 각각 한 Task를 맡는다. |
| 6 | [07_sequential_diagnostic.sql](../hybrid/07_sequential_diagnostic.sql) | [Team (순차 실행 단위) 등록](./NATIVE_SQL.md#07_sequential_diagnosticsql) | 표준화 → 조회 → 검토 순서로 세 Task를 연결한다. |
| 7 | [04_set_session.sql](../hybrid/04_set_session.sql) | [현재 세션에서 Team 선택](./NATIVE_SQL.md#04_set_sessionsql) | Agent용 Profile과 POC_H3_CHAIN_TEAM을 사용한다. |
| 8 | [05_examples.sql](../hybrid/05_examples.sql) | [사용자 질문 실행](./NATIVE_SQL.md#05_examplessql) | 한 번에 한 문장씩 선택해 주석을 해제한다. 상품 선택은 실제 후보 목록과 같은 대화가 필요하다. |
| 9 | [06_inspect.sql](../hybrid/06_inspect.sql) | [실행 이력과 기준 SQL 대조](./NATIVE_SQL.md#06_inspectsql) | 대상 실행 ID로 세 Task와 Tool 행을 조회한다. 상품과 매출의 독립 기준 SQL도 포함한다. |
| 10 | [08_product_lookup.sql](../hybrid/08_product_lookup.sql) | [한글 상품명과 판매 기준값 확인](./NATIVE_SQL.md#08_product_lookupsql) | 기존 상품 사전의 한글 표현, 상품 후보 수, ID와 정가, 독립 매출 기준값을 확인한다. 기존 데이터를 읽으며 Agent는 호출하지 않는다. |
| 별도 | [upgrade_metrics.sql](../hybrid/upgrade_metrics.sql) | [기존 H3에 지표 검토 추가](./NATIVE_SQL.md#upgrade_metricssql) | 기존 H3 설치에서 한 번 실행한다. 사전 표현을 등록하고 PL/SQL 패키지와 함수만 교체한다. |

<a name="installsql"></a>

## 1. 신규 환경에 설치하기

선행 조건을 검사하고 PL/SQL 컴파일 상태를 확인한 다음 Tool, Agent, Task, Team을 등록한다. 기존 LAB에는 재실행하지 않는다.

```sql
-- ==========================================================
-- 1. Hybrid Team 최초 설치. 기존 SH와 Profile을 재사용하고 사전에 누락 표현만 추가한다.
-- 이미 설치한 환경에서는 04_set_session.sql만 실행한다.
-- ==========================================================
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON
@@00_precheck.sql
@@01a_metric_terms.sql
@@02_context_tools.sql

DECLARE
  n NUMBER;
BEGIN
  SELECT COUNT(*) INTO n
    FROM user_objects
   WHERE object_name IN ('POC_H3_CTX','POC_H3_STANDARD_FN','POC_H3_CONFIRM_FN',
                         'POC_H3_EXEC_FN','POC_H3_REVIEW_FN')
     AND status = 'VALID'
     AND object_type IN ('PACKAGE','PACKAGE BODY','FUNCTION');
  IF n <> 6 THEN
    RAISE_APPLICATION_ERROR(-20502, 'Verify USER_ERRORS before registering tools.');
  END IF;
END;
/

@@03_agents.sql
@@07_sequential_diagnostic.sql
@@04_set_session.sql
```

<a name="00_prechecksql"></a>

## 2. 기존 데이터와 선행 객체 점검

SH와 사전, 메타정보, Profile 및 필수 API를 확인한다. 같은 이름의 H3 객체가 있으면 중단한다.

```sql
-- ==========================================================
-- 2. 선행 객체와 실행 환경 확인
-- 00_precheck.sql
-- ==========================================================

-- Oracle Select AI Agent 조회 POC: 기존 데이터·사전·메타정보와 필수 API 확인.
-- 읽기 점검만 수행한다. 기존 데이터를 생성·재적재·수정하지 않는다.
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON
DECLARE
  n NUMBER;
  h VARCHAR2(64);
  PROCEDURE need(p_name VARCHAR2) IS
  BEGIN
    SELECT COUNT(*)
      INTO n
      FROM user_objects
     WHERE object_name = p_name
       AND status = 'VALID';
    IF n = 0 THEN
      RAISE_APPLICATION_ERROR(-20501, 'Missing valid prerequisite: ' || p_name);
    END IF;
  END;
BEGIN
  FOR r IN (
    SELECT column_value name
      FROM TABLE(SYS.ODCIVARCHAR2LIST(
        'PRODUCTS', 'SALES', 'CUSTOMERS', 'COUNTRIES', 'TIMES',
        'POC_STANDARD', 'POC_PRODUCT_RESOLVE',
        'POC_STD_DOMAIN', 'POC_STD_VALUE', 'POC_STD_ALIAS', 'POC_QUESTION_TERM',
        'POC_AI_DATASET', 'POC_AI_FIELD', 'POC_AI_DATASET_FIELD',
        'POC_AI_JOIN', 'POC_AI_OPERATOR', 'POC_AI_AGGREGATE',
        'POC_AI_POLICY', 'POC_SETTING', 'POC_PROMPT'
      ))
  ) LOOP
    need(r.name);
  END LOOP;

  -- H3 전용 객체만 신규 생성한다. 기존 N3 또는 같은 이름의 객체를 덮어쓰지 않는다.
  -- 실행 이력 열에 대한 접근이 가능한지 사전 변경 전에 확인한다.
  SELECT COUNT(*) INTO n FROM user_cloud_ai_conversation_prompts
   WHERE conversation_id IS NULL AND prompt_action = 'RUNSQL'
     AND profile_name IS NOT NULL AND created IS NOT NULL
     AND prompt IS NOT NULL AND prompt_response IS NOT NULL AND 1 = 0;

  SELECT COUNT(*) INTO n FROM (
    SELECT object_name FROM user_objects WHERE SUBSTR(object_name,1,7) = 'POC_H3_'
    UNION ALL SELECT agent_name FROM user_ai_agents WHERE SUBSTR(agent_name,1,7) = 'POC_H3_'
    UNION ALL SELECT tool_name FROM user_ai_agent_tools WHERE SUBSTR(tool_name,1,7) = 'POC_H3_'
    UNION ALL SELECT task_name FROM user_ai_agent_tasks WHERE SUBSTR(task_name,1,7) = 'POC_H3_'
    UNION ALL SELECT agent_team_name FROM user_ai_agent_teams WHERE SUBSTR(agent_team_name,1,7) = 'POC_H3_'
  );
  IF n > 0 THEN
    RAISE_APPLICATION_ERROR(-20501, 'H3 objects already exist. Check status and use 04_set_session.sql.');
  END IF;
  SELECT COUNT(DISTINCT profile_name) INTO n
    FROM user_cloud_ai_profile_attributes
   WHERE profile_name IN ('POC_N3_AGENT_PROFILE','POC_N3_PRODUCT_PROFILE','POC_N3_SALES_PROFILE')
     AND attribute_name = 'model';
  IF n <> 3 THEN
    RAISE_APPLICATION_ERROR(-20501, 'Check the three shared profiles and 01_profiles.sql.');
  END IF;

  SELECT COUNT(DISTINCT procedure_name)
    INTO n
    FROM all_procedures
   WHERE object_name = 'DBMS_CLOUD_AI_AGENT'
     AND procedure_name IN ('GET_VARIABLE', 'SET_VARIABLE', 'RUN_TOOL');
  IF n <> 3 THEN
    RAISE_APPLICATION_ERROR(-20501, 'Agent runtime variable APIs unavailable in this installation');
  END IF;
  -- 확인값은 추가 DBMS_CRYPTO 권한 없이 SQL STANDARD_HASH와 명시적 UTF-8 변환을 사용한다.
  SELECT RAWTOHEX(STANDARD_HASH(UTL_I18N.STRING_TO_RAW('abc', 'AL32UTF8'), 'SHA256'))
    INTO h
    FROM dual;
  IF h <> 'BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD' THEN
    RAISE_APPLICATION_ERROR(-20501, 'UTF-8 SHA-256 receipt prerequisite failed');
  END IF;
END;
/
```

<a name="01_profilessql"></a>

## 3. Profile (모델과 조회 범위) 준비

선택 단계다. 세 Profile이 모두 없는 별도 환경에서 기존 POC_AI_PROFILE과 모델 연결을 확인한 뒤 설치 전에 실행한다.

```sql
-- 선택 사항. 기존 프로파일이 없는 별도 실습 환경에서만 먼저 실행한다.
-- 기존 POC_AI_PROFILE 연결 정보와 아래 Agent의 엔드포인트를 확인한다.
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON
-- ==========================================================
-- 3. Profile (SQL Tool 및 Agent의 모델 설정) 생성
-- 01_profiles.sql
-- ==========================================================

-- 기본 SQL Tool용 프로파일 2개와 Agent 조정 프로파일을 만든다.
-- 기존 POC_AI_PROFILE은 변경하지 않는다. 최초 설치용이며 프로파일을 덮어쓰지 않는다.
-- provider_endpoint와 모델은 실행 환경에 맞게 확인한다.
DECLARE
  n NUMBER;
  a JSON_OBJECT_T := JSON_OBJECT_T();
  v CLOB;
  items JSON_ARRAY_T;
  o JSON_OBJECT_T;
BEGIN
  SELECT COUNT(*) INTO n FROM user_cloud_ai_profile_attributes
   WHERE profile_name IN ('POC_N3_AGENT_PROFILE','POC_N3_PRODUCT_PROFILE','POC_N3_SALES_PROFILE');
  IF n > 0 THEN
    RAISE_APPLICATION_ERROR(-20503, 'One or more shared profiles already exist.');
  END IF;
  FOR r IN (
    SELECT attribute_name, attribute_value
      FROM user_cloud_ai_profile_attributes
     WHERE profile_name = 'POC_AI_PROFILE'
  ) LOOP
    IF r.attribute_name IN ('temperature', 'max_tokens', 'conversation_length') THEN
      a.put(r.attribute_name, TO_NUMBER(r.attribute_value));
    ELSIF r.attribute_name = 'conversation' THEN
      a.put(r.attribute_name, LOWER(r.attribute_value) = 'true');
    ELSE
      a.put(r.attribute_name, r.attribute_value);
    END IF;
  END LOOP;
  -- SQL은 RUNSQL 내부에서 재사용되므로 종결 세미콜론/마크다운을 생성하지 않도록 지시한다.
  a.put('conversation', FALSE);
  a.put('model', 'granite4.1:8b');
  -- 사전의 실제 대소문자를 보존한다. 기본값 false의 UPPER 처리와 확정 리터럴이 충돌하지 않게 한다.
  a.put('case_sensitive_values', TRUE);
  a.put('constraints', TRUE);
  a.put('comments', TRUE);
  a.put('annotations', TRUE);
  a.put('enforce_object_list', TRUE);
  a.put('role', 'You are an Oracle SQL assistant using only the supplied schema.');
  a.put(
    'additional_instructions',
    'For generated SQL return one bare Oracle SELECT with no markdown and NO ' ||
    'trailing semicolon. Never emit a semicolon in generated SQL: it is embedded as ' ||
    'a subquery. Preserve requested action, conditions and grain. ' ||
    'For EXPLAINSQL provide the requested explanation. ' ||
    'Business field mappings: category means PRODUCTS.PROD_CATEGORY, not ' ||
    'PROD_CATEGORY_DESC; country means COUNTRIES.COUNTRY_NAME; gender means ' ||
    'CUSTOMERS.CUST_GENDER; revenue means SALES.AMOUNT_SOLD. ' ||
    'Canonical dictionary values are exact case-sensitive database values. ' ||
    'Do not apply UPPER/LOWER to only one side of a comparison. ' ||
    'With aliases, qualify columns using the alias, not the original owner/table ' ||
    'name.'
  );

  items := JSON_ARRAY_T();
  FOR r IN (
    SELECT column_value name
      FROM TABLE(SYS.ODCIVARCHAR2LIST(
        'PRODUCTS', 'SALES', 'CUSTOMERS', 'COUNTRIES', 'TIMES'
      ))
  ) LOOP
    o := JSON_OBJECT_T();
    o.put('owner', USER);
    o.put('name', r.name);
    items.append(o);
  END LOOP;
  a.put('object_list', items);
  v := a.to_clob();

  DBMS_CLOUD_AI.CREATE_PROFILE(
    profile_name => 'POC_N3_SALES_PROFILE',
    attributes   => v
  );

  items := JSON_ARRAY_T();
  o := JSON_OBJECT_T();
  o.put('owner', USER);
  o.put('name', 'PRODUCTS');
  items.append(o);
  a.put('object_list', items);
  v := a.to_clob();

  DBMS_CLOUD_AI.CREATE_PROFILE(
    profile_name => 'POC_N3_PRODUCT_PROFILE',
    attributes   => v
  );

  DBMS_CLOUD_AI.CREATE_PROFILE(
    profile_name => 'POC_N3_AGENT_PROFILE',
    attributes   => q'!
    {
      "provider_endpoint": "http://service-ollama/v1",
      "model": "granite4.1:8b",
      "conversation": false,
      "conversation_length": 30,
      "temperature": 0,
      "max_tokens": 2048
    }
    !'
  );
END;
/
```

<a name="01a_metric_termssql"></a>

## 3a. 사전에 판매 지표 표현 등록

기존 사전의 키와 뜻을 유지하고 누락된 표현만 추가한 뒤 커밋한다. 신규 설치와 기존 H3 업데이트가 함께 사용한다.

```sql
-- ==========================================================
-- 판매 수량과 매출액을 구분하는 사전 표현 추가
-- 기존 키와 고객의 뜻을 보존한다. 별도 설치 세션에서 실행한다.
-- ==========================================================
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON
DECLARE
  PROCEDURE add_field(phrase VARCHAR2, metric VARCHAR2, meaning VARCHAR2) IS
    n NUMBER;
    correct NUMBER;
  BEGIN
    -- POC_STANDARD의 공백 및 문장 부호 처리와 같은 방식으로 비교한다.
    SELECT COUNT(*), COUNT(CASE WHEN target_key = metric AND match_mode = 'PHRASE' THEN 1 END)
      INTO n, correct
      FROM poc_question_term
     WHERE term_kind = 'FIELD' AND language = 'KO'
       AND REGEXP_REPLACE(UPPER(term_text), '[[:space:][:punct:]]+', '') =
           REGEXP_REPLACE(UPPER(phrase), '[[:space:][:punct:]]+', '');
    IF n <> correct THEN
      RAISE_APPLICATION_ERROR(-20511, 'Conflicting dictionary entry: ' || phrase);
    ELSIF n = 0 THEN
      INSERT INTO poc_question_term
        (term_key, term_text, term_kind, target_key, language, match_mode, description)
      SELECT NVL(MAX(term_key), 0) + 1, phrase, 'FIELD', metric, 'KO', 'PHRASE', meaning
        FROM poc_question_term;
    END IF;
  END;
BEGIN
  -- 이 실습의 TERM_KEY는 숫자 기본 키다. 동시에 두 설치가 같은 번호를 잡지 않게 한다.
  LOCK TABLE poc_question_term IN EXCLUSIVE MODE NOWAIT;
  add_field('많이 판매된', 'quantity', '판매 수량의 합계로 순위를 구한다.');
  add_field('많이 팔린',   'quantity', '판매 수량의 합계로 순위를 구한다.');
  add_field('판매 개수',   'quantity', '판매 수량을 뜻한다.');
  add_field('판매 대금',   'revenue',  '판매 금액을 뜻한다.');
END;
/
COMMIT;
```

<a name="02_context_toolssql"></a>

## 4. 표준화, SQL Tool 호출 및 결과 검토 구현

POC_H3_CTX의 패키지 명세와 본문, Function Tool에 연결할 PL/SQL 함수 네 개를 생성한다.

```sql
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
  -- SQL 문자열을 실행하지 않고 단일 지표에 대해 지원하는 구조만 확인한다.
  FUNCTION metric_error(p_sql CLOB, p_plan CLOB) RETURN VARCHAR2;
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

  -- 사전 표현을 업무 지표 하나와 메타정보의 허용 집계로 해석한다.
  -- 복합 계산식은 단일 집계로 바꾸지 않는다. 순위의 기준이 불분명하면 중단한다.
  FUNCTION metric_plan(q VARCHAR2, hints JSON_ARRAY_T) RETURN JSON_OBJECT_T IS
    plan JSON_OBJECT_T := JSON_OBJECT_T();
    h JSON_OBJECT_T;
    metric VARCHAR2(128);
    agg VARCHAR2(128);
    target VARCHAR2(128);
    col POC_AI_FIELD.sql_expression%TYPE;
    allowed POC_AI_FIELD.allowed_aggs%TYPE;
    def POC_AI_FIELD.default_agg%TYPE;
    n VARCHAR2(100);
    compact VARCHAR2(3500 CHAR) := REGEXP_REPLACE(q,'[[:space:]]+', '');
    ranked BOOLEAN := REGEXP_LIKE(compact, '상품|제품')
      AND REGEXP_LIKE(compact,'많이판매된|많이팔린|상위|인기|높은순|많은순|TOP[0-9]', 'i');
    ambiguous BOOLEAN := FALSE;
  BEGIN
    FOR i IN 0..hints.get_size()-1 LOOP
      h := TREAT(hints.get(i) AS JSON_OBJECT_T);
      target := h.get_string('target');
      IF h.get_string('kind') = 'FIELD' AND target IN ('quantity','revenue') THEN
        IF metric IS NOT NULL AND metric <> target THEN ambiguous := TRUE; END IF;
        metric := target;
      ELSIF h.get_string('kind') = 'AGGREGATE' THEN
        IF agg IS NOT NULL AND agg <> target THEN ambiguous := TRUE; END IF;
        agg := target;
      END IF;
    END LOOP;
    IF ranked AND (metric IS NULL OR ambiguous OR REGEXP_LIKE(compact, '하위|오름차순')) THEN
      plan.put('error_code','RANK_METRIC_CLARIFICATION_REQUIRED');
      RETURN plan;
    END IF;
    IF metric IS NULL OR ambiguous OR REGEXP_LIKE(compact,'증가율|증감률|성장률|비중|비율|대비|전년') THEN
      RETURN NULL;
    END IF;
    SELECT sql_expression, allowed_aggs, default_agg INTO col, allowed, def
      FROM poc_ai_field WHERE field_key = metric AND field_kind = 'MEASURE';
    agg := NVL(agg, def);
    IF agg IS NULL OR agg NOT IN ('SUM','AVG','MIN','MAX')
       OR INSTR(','||allowed||',', ','||agg||',') = 0
       OR NVL(UPPER(col),'?') <> (CASE metric WHEN 'quantity' THEN 'S.QUANTITY_SOLD' ELSE 'S.AMOUNT_SOLD' END) THEN
      plan.put('error_code','METRIC_METADATA_UNSUPPORTED');
      RETURN plan;
    END IF;
    plan.put('metric',metric);
    plan.put('column',SUBSTR(UPPER(col),3));
    plan.put('aggregate',agg);
    IF ranked THEN
      n := REGEXP_SUBSTR(compact,'([0-9]+)(개|위)',1,1,'c',1);
      IF n IS NULL THEN n := REGEXP_SUBSTR(compact,'(상위|TOP)([0-9]+)',1,1,'i',2); END IF;
      IF n IS NULL OR LENGTH(n) > 3 OR TO_NUMBER(n) NOT BETWEEN 1 AND 100 THEN
        plan.put('error_code','RANK_LIMIT_CLARIFICATION_REQUIRED');
        RETURN plan;
      END IF;
      plan.put('group_by','PROD_ID');
      plan.put('direction','DESC');
      plan.put('top_n',TO_NUMBER(n));
      plan.put('tie_breaker','PROD_ID ASC');
    END IF;
    RETURN plan;
  EXCEPTION
    WHEN NO_DATA_FOUND OR TOO_MANY_ROWS THEN
      plan.put('error_code','METRIC_METADATA_UNAVAILABLE');
      RETURN plan;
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
    bindings JSON_ARRAY_T;
    binding JSON_OBJECT_T;
    hints JSON_ARRAY_T;
    plan JSON_OBJECT_T;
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
      IF old.get_number('schema_version') = 2 AND old.get_string('original_question') = p_question THEN
        IF NOT same_receipt('poc_h3_context_written', control_receipt(previous)) THEN
          RETURN problem('CONTEXT_WRITE_STAMP_MISMATCH');
        END IF;
        RETURN previous;
      END IF;
    END IF;
    scan := JSON_OBJECT_T.parse(POC_STANDARD.scan_question(p_question));
    hints := business_hints(p_question);
    plan := metric_plan(p_question,hints);
    IF plan IS NOT NULL AND plan.has('error_code') THEN
      DBMS_CLOUD_AI_AGENT.SET_VARIABLE(namespace=>'state_variables',name=>'poc_h3_standard_context',value=>NULL);
      RETURN problem(plan.get_string('error_code'));
    END IF;
    o.put('schema_version', 2);
    o.put('context_id', RAWTOHEX(SYS_GUID()));
    o.put('revision', 1);
    o.put('original_question', p_question);
    o.put('status', 'READY');
    o.put('needs_human', FALSE);
    o.put('bindings', scan.get_array('bindings'));
    o.put('question_hints', hints);
    IF plan IS NOT NULL THEN o.put('metric_plan',plan); END IF;
    o.put('metadata', JSON_ELEMENT_T.parse(metadata()));
    o.put('currency_note', 'SH has no currency column. Do not infer a currency or convert values.');
    IF scan.has('product_term') THEN
      prod := JSON_OBJECT_T.parse(POC_PRODUCT_RESOLVE(scan.get_string('product_term')));
      o.put('product_resolution', prod);
      IF prod.get_string('status') = 'MATCH' THEN
        matches := prod.get_array('matches');
        chosen := TREAT(matches.get(0) AS JSON_OBJECT_T);
        -- 한 상품으로 확정한 뒤 다른 상품 ID를 같은 질문에 섞지 않는다.
        bindings := scan.get_array('bindings');
        FOR i IN 0..bindings.get_size()-1 LOOP
          binding := TREAT(bindings.get(i) AS JSON_OBJECT_T);
          IF binding.get_string('domain') = 'product' AND
             NVL(binding.get_string('value_key'),'?') <> TO_CHAR(chosen.get_number('prod_id')) THEN
            DBMS_CLOUD_AI_AGENT.SET_VARIABLE(namespace=>'state_variables',
              name=>'poc_h3_standard_context',value=>NULL);
            RETURN problem('SINGLE_PRODUCT_REQUIRED');
          END IF;
        END LOOP;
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
      -- 상품 영역의 db_value는 상품명이다. 조회 조건에는 확정한 숫자 ID를 전달한다.
      IF b.get_string('domain') = 'product' THEN
        x.put('value', o.get_number('confirmed_product_id'));
      ELSE
        x.put('value', b.get_string('db_value'));
      END IF;
      values_json.append(x);
    END LOOP;
    g.put('context_id', o.get_string('context_id'));
    g.put('revision', o.get_number('revision'));
    g.put('original_question', o.get_string('original_question'));
    g.put('canonical_values', values_json);
    g.put('question_hints', o.get_array('question_hints'));
    IF o.has('metric_plan') THEN g.put('metric_plan',o.get_object('metric_plan')); END IF;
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
    plan JSON_OBJECT_T;
    instruction VARCHAR2(1500);
    restriction VARCHAR2(180) := 'below. Do not translate canonical values, add product IDs, or invent optional ';
  BEGIN
    -- SQL Tool에는 집계의 대상과 순위 기준을 자연어 지시와 JSON으로 함께 전달한다.
    IF o.has('metric_plan') THEN
      plan := o.get_object('metric_plan');
      instruction := 'Use ' || plan.get_string('aggregate') || ' of SALES.' ||
                     plan.get_string('column') || ' as the requested metric. ';
      IF plan.has('top_n') THEN
        instruction := instruction ||
          'Use one SELECT. Return PROD_ID, PROD_NAME and the aggregate AS METRIC_VALUE. ' ||
          'Group by product ID and name. Sort by METRIC_VALUE descending, then product ID ascending. ' ||
          'Fetch first ' || plan.get_number('top_n') || ' rows only. ';
      END IF;
    END IF;
    IF o.has('confirmed_product_id') THEN
      restriction := 'below. Do not change the confirmed product ID, translate canonical values or invent optional ';
      instruction := instruction || 'Filter by PROD_ID = ' ||
        TO_CHAR(o.get_number('confirmed_product_id')) ||
        '. The product is already resolved. Do not filter by product name or translate the product term. ';
    END IF;
    g.remove('context_id');
    g.remove('revision');
    g.remove('full_context_sha256');
    RETURN TO_CLOB(
      period_hint(o.get_string('original_question')) || instruction ||
      'Answer this natural-language request using the exact canonical database values ' ||
      restriction ||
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
    started_at VARCHAR2(48);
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
    started_at := TO_CHAR(SYSTIMESTAMP,'YYYY-MM-DD HH24:MI:SS.FF6 TZH:TZM');
    native_output := DBMS_CLOUD_AI_AGENT.RUN_TOOL(
      tool_name => toolname,
      input     => input_json.to_clob()
    );
    -- 현재 실행 구간만 검토한다. 이전 대화 또는 같은 질문의 과거 SQL은 사용하지 않는다.
    IF act = 'RUNSQL' AND o.has('metric_plan') THEN
      m.put('started_at',started_at);
      m.put('ended_at',TO_CHAR(SYSTIMESTAMP,'YYYY-MM-DD HH24:MI:SS.FF6 TZH:TZM'));
      m.put('conversation',DBMS_CLOUD_AI.GET_CONVERSATION_ID());
    END IF;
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

  -- 이 실습의 단일 합계/평균과 상품 상위 N에 한정한 검사다.
  -- 임의 SQL의 의미를 증명하는 파서가 아니다. 모르는 구조는 답변으로 내보내지 않는다.
  FUNCTION metric_error(p_sql CLOB, p_plan CLOB) RETURN VARCHAR2 IS
    p JSON_OBJECT_T := JSON_OBJECT_T.parse(p_plan);
    s VARCHAR2(32767);
    expr VARCHAR2(512);
    agg VARCHAR2(20) := p.get_string('aggregate');
    col VARCHAR2(60) := p.get_string('column');
    field VARCHAR2(100) := '([A-Z][A-Z0-9_$#]*\.)?';
    n NUMBER;
    part VARCHAR2(32767);
  BEGIN
    IF p_sql IS NULL OR DBMS_LOB.GETLENGTH(p_sql) > 8000
       OR NVL(agg,'?') NOT IN ('SUM','AVG','MIN','MAX')
       OR NVL(col,'?') NOT IN ('QUANTITY_SOLD','AMOUNT_SOLD') THEN
      RETURN 'METRIC_PLAN_UNSUPPORTED';
    END IF;
    s := UPPER(DBMS_LOB.SUBSTR(p_sql,8000,1));
    IF REGEXP_LIKE(s,'--|/\*|;') THEN RETURN 'METRIC_SQL_UNSUPPORTED'; END IF;
    -- 문자 리터럴 안의 열 이름이나 집계식은 근거가 될 수 없다.
    s := REGEXP_REPLACE(s, q'~'(''|[^'])*'~', '?');
    s := REGEXP_REPLACE(s, '"([A-Z][A-Z0-9_$#]*)"', '\1');
    s := TRIM(REGEXP_REPLACE(s,'[[:space:]]+',' '));
    IF REGEXP_LIKE(s, CASE col WHEN 'QUANTITY_SOLD' THEN 'AMOUNT_SOLD' ELSE 'QUANTITY_SOLD' END) THEN
      RETURN 'METRIC_AGGREGATE_MISMATCH';
    END IF;
    IF s IS NULL OR NOT REGEXP_LIKE(s,'^SELECT ')
       OR REGEXP_COUNT(s,'(^|[^A-Z0-9_])SELECT ') <> 1
       OR REGEXP_LIKE(s,' (UNION|MINUS|INTERSECT|MODEL|HAVING|CONNECT|OVER)( |\()') THEN
      RETURN 'METRIC_SQL_UNSUPPORTED';
    END IF;
    part := SUBSTR(s,8,INSTR(s,' FROM ')-8);
    expr := agg || ' *\( *' || field || col || ' *\)';
    -- 국가 이름만 묻는 1위 질문에서는 집계가 ORDER BY에만 나올 수 있다.
    IF NOT p.has('top_n') AND REGEXP_LIKE(part, '^'||field||'COUNTRY_NAME$')
       AND REGEXP_LIKE(s, ' GROUP BY '||field||'COUNTRY_NAME ORDER BY '||expr||
                          ' DESC FETCH FIRST 1 ROWS? ONLY$') THEN
      RETURN NULL;
    END IF;
    IF part IS NULL OR NOT REGEXP_LIKE(part,'(^|, *)' || expr ||
         '( +(AS +)?("[^"]+"|[A-Z][A-Z0-9_$#]*))? *(,|$)')
       OR REGEXP_COUNT(part, '(^|[^A-Z0-9_])(AVG|SUM|COUNT|MIN|MAX) *\(') <> 1 THEN
      RETURN 'METRIC_AGGREGATE_MISMATCH';
    END IF;
    IF p.has('top_n') THEN
      n := p.get_number('top_n');
      IF n IS NULL OR n NOT BETWEEN 1 AND 100 OR n <> TRUNC(n)
         OR NVL(p.get_string('direction'),'?') <> 'DESC'
         OR NVL(p.get_string('group_by'),'?') <> 'PROD_ID'
         OR NOT REGEXP_LIKE(part,expr || ' +(AS +)?METRIC_VALUE( *,|$)')
         OR NOT REGEXP_LIKE(s,' GROUP BY ('||field||'PROD_ID *, *'||field||'PROD_NAME|'||
                               field||'PROD_NAME *, *'||field||'PROD_ID) ORDER BY ')
         OR NOT REGEXP_LIKE(s,' ORDER BY (METRIC_VALUE|'||expr||') DESC *, *'||field||
                              'PROD_ID( ASC)? FETCH FIRST '||n||' ROWS? ONLY$') THEN
        RETURN 'RANK_SQL_MISMATCH';
      END IF;
    END IF;
    RETURN NULL;
  EXCEPTION
    WHEN OTHERS THEN RETURN 'METRIC_SQL_UNSUPPORTED';
  END;

  -- RUNSQL 실행과 동일한 대화, 시간 구간, Profile, 질문 전체가 일치하는 한 건만 사용한다.
  -- 이력에서 읽은 문장을 다시 실행하지 않는다. 0행도 같은 검사를 거친다.
  FUNCTION verify_metric(m JSON_OBJECT_T, plan JSON_OBJECT_T, result IN OUT JSON_OBJECT_T) RETURN VARCHAR2 IS
    cid VARCHAR2(4000) := DBMS_CLOUD_AI.GET_CONVERSATION_ID();
    q CLOB := m.get_object('native_input').get_clob('QUERY');
    started TIMESTAMP WITH TIME ZONE;
    finished TIMESTAMP WITH TIME ZONE;
    stmt CLOB;
    err VARCHAR2(100);
  BEGIN
    IF cid IS NULL OR NVL(m.get_string('conversation'),'?') <> cid THEN
      RETURN 'METRIC_CONVERSATION_MISMATCH';
    END IF;
    started := TO_TIMESTAMP_TZ(m.get_string('started_at'),'YYYY-MM-DD HH24:MI:SS.FF6 TZH:TZM');
    finished := TO_TIMESTAMP_TZ(m.get_string('ended_at'),'YYYY-MM-DD HH24:MI:SS.FF6 TZH:TZM');
    SELECT prompt_response INTO stmt
      FROM user_cloud_ai_conversation_prompts
     WHERE conversation_id = cid AND prompt_action = 'RUNSQL'
       AND profile_name = 'POC_N3_SALES_PROFILE'
       AND created BETWEEN started AND finished
       AND DBMS_LOB.COMPARE(prompt,q) = 0;
    err := metric_error(stmt,plan.to_clob());
    IF err IS NULL THEN
      result.put('metric_check','MATCH');
      result.put('sql_sha256',digest(DBMS_LOB.SUBSTR(stmt,8000,1)));
    END IF;
    RETURN err;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN RETURN 'METRIC_SQL_HISTORY_MISSING';
    WHEN TOO_MANY_ROWS THEN RETURN 'METRIC_SQL_HISTORY_AMBIGUOUS';
    WHEN OTHERS THEN RETURN 'METRIC_SQL_HISTORY_ERROR';
  END;

  -- SQL Tool이 행 순서를 보장하지 않을 때에도 반환된 행만 이용해 표시 순서를 복원한다.
  FUNCTION ranked_rows(payload CLOB, max_rows NUMBER) RETURN CLOB IS
    arr JSON_ARRAY_T := JSON_ARRAY_T.parse(payload);
    ordered JSON_ARRAY_T := JSON_ARRAY_T();
    seen JSON_OBJECT_T := JSON_OBJECT_T();
  BEGIN
    IF arr.get_size() > max_rows THEN RETURN NULL; END IF;
    FOR t IN (
      SELECT seq, pid, pname, val
        FROM JSON_TABLE(payload, '$[*]' COLUMNS (
          seq FOR ORDINALITY, pid NUMBER PATH '$.PROD_ID',
          pname VARCHAR2(400) PATH '$.PROD_NAME', val NUMBER PATH '$.METRIC_VALUE'))
       ORDER BY val DESC, pid
    ) LOOP
      IF t.pid IS NULL OR t.pname IS NULL OR t.val IS NULL OR seen.has(TO_CHAR(t.pid)) THEN
        RETURN NULL;
      END IF;
      seen.put(TO_CHAR(t.pid),TRUE);
      ordered.append(arr.get(t.seq-1));
    END LOOP;
    RETURN ordered.to_clob();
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
    plan JSON_OBJECT_T;
    display CLOB;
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
    IF o.has('metric_plan') AND stored.get_string('action') = 'RUNSQL' THEN
      plan := o.get_object('metric_plan');
      err := verify_metric(stored,plan,r);
      IF err IS NOT NULL THEN RETURN problem(err); END IF;
    END IF;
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
      IF plan IS NOT NULL AND plan.has('top_n') THEN
        display := ranked_rows(obs.get_clob('result'),plan.get_number('top_n'));
        IF display IS NULL THEN RETURN problem('RANK_ROWS_INVALID'); END IF;
      ELSE
        display := display_rows(obs.get_clob('result'));
      END IF;
      r.put('answer_text', display);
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
```

<a name="03_agentssql"></a>

## 5. Tool, Agent, Task 등록

Function Tool 네 개와 SQL Tool 두 개를 등록한다. Agent 세 개가 각각 한 Task를 맡는다.

```sql
-- ==========================================================
-- 5.1 Tool (표준화 사전과 메타정보 조회) 생성
-- 03_agents.sql
-- POC_H3_STANDARD_TOOL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'function' VALUE 'POC_H3_STANDARD_FN',
      'instruction' VALUE
        'Read existing standard dictionaries, real product candidates and metadata. ' ||
        'Save complete context with Oracle SET_VARIABLE. ' ||
        'Return READY or NEEDS_CLARIFICATION. Does not run a business query.',
      'tool_inputs' VALUE JSON_ARRAY(
        JSON_OBJECT(
          'name' VALUE 'P_QUESTION',
          'description' VALUE
            'Pass only the literal CURRENT. The function reads the original request from this Oracle execution.'
        )
      )
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_H3_STANDARD_TOOL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.2 Tool (실제 SQL Tool 결과 검토) 생성
-- POC_H3_REVIEW_TOOL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'function' VALUE 'POC_H3_REVIEW_FN',
      'instruction' VALUE
        'Verify the stored SQL Tool input and output of this request. ' ||
        'Use the exact answer_text. Never generate SQL or add currency units.',
      'tool_inputs' VALUE JSON_ARRAY(
        JSON_OBJECT(
          'name' VALUE 'P_QUESTION',
          'description' VALUE
            'Pass only the literal CURRENT. The function reads the original request from this Oracle execution.'
        )
      )
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_H3_REVIEW_TOOL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.3 Tool (사용자가 선택한 상품 확인) 생성
-- POC_H3_CONFIRM_TOOL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'function' VALUE 'POC_H3_CONFIRM_FN',
      'instruction' VALUE
        'Validate a REAL human reply against actual offered product candidates; update ' ||
        'run-scoped context. Use ONLY after a real human tool reply, never choose an ID ' ||
        'yourself.',
      'tool_inputs' VALUE JSON_ARRAY(
        JSON_OBJECT(
          'name' VALUE 'P_PRODUCT_ID',
          'description' VALUE
            'The real human selected product ID from the actual offered candidates. ' ||
            'Never infer a choice.'
        )
      )
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_H3_CONFIRM_TOOL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.4 SQL Tool (판매 이력 조회) 생성
-- POC_H3_SALES_SQL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'tool_type' VALUE 'SQL',
      'tool_params' VALUE JSON_OBJECT(
        'profile_name' VALUE 'POC_N3_SALES_PROFILE'
      ),
      'instruction' VALUE
        'QUERY MUST BE A NATURAL LANGUAGE QUESTION, NEVER SQL. ' ||
        'Do not write SELECT or invent column names. ' ||
        'Include the original business request and confirmed canonical values in ' ||
        'natural language. ACTION=RUNSQL for data; SHOWSQL for SQL-only/no-execution; ' ||
        'EXPLAINSQL for SQL explanation. Whole total has no product grouping. ' ||
        'Preserve negatives, values and requested grain. ' ||
        'Never execute for SQL-only or explanation-only prompts.'
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_H3_SALES_SQL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.5 SQL Tool (상품 기준정보 조회) 생성
-- POC_H3_PRODUCT_SQL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'tool_type' VALUE 'SQL',
      'tool_params' VALUE JSON_OBJECT(
        'profile_name' VALUE 'POC_N3_PRODUCT_PROFILE'
      ),
      'instruction' VALUE
        'QUERY MUST BE A NATURAL LANGUAGE QUESTION, NEVER SQL. ' ||
        'This is an NL-to-SQL service, not an execute-SQL function. ' ||
        'Do not write SELECT or invent column names. ' ||
        'Example: QUERY="Get product ID, product name and list price for product ID ' ||
        '129", ACTION="RUNSQL". For SQL-only use ACTION="SHOWSQL" with the natural ' ||
        'question. For SQL explanation use ACTION="EXPLAINSQL". ' ||
        'Product catalog only, one row per product, no SALES joins. ' ||
        'Use real returned results; errors are not empty data.'
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_H3_PRODUCT_SQL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.6 Tool (원문과 확정값을 SQL Tool에 전달) 생성
-- POC_H3_EXECUTE_TOOL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'function' VALUE 'POC_H3_EXEC_FN',
      'instruction' VALUE
        'Execute the user requested Select AI action using the saved original question ' ||
        'and verified canonical context. ' ||
        'The function passes the actual context to an Oracle built-in SQL tool via ' ||
        'DBMS_CLOUD_AI_AGENT.RUN_TOOL, stores the untouched native result, and returns ' ||
        'only an execution receipt. Never supply SQL or rewrite canonical values.',
      'tool_inputs' VALUE JSON_ARRAY(
        JSON_OBJECT(
          'name' VALUE 'P_ACTION',
          'description' VALUE
            'Choose exactly RUNSQL for actual data, SHOWSQL for SQL-only/no execution, or ' ||
            'EXPLAINSQL for explanation-only/no execution.'
        )
      )
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_H3_EXECUTE_TOOL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.7 Agent (표준화 담당) 생성
-- POC_H3_STANDARD
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'profile_name' VALUE 'POC_N3_AGENT_PROFILE',
      'role' VALUE
        'You ONLY look up standard dictionaries with your listed tool. ' ||
        'You do NOT answer the business question, compute totals, write SQL, or ' ||
        'interpret a context ID as business data. ' ||
        'Follow the task output format exactly. ' ||
        'A READY observation ends your dictionary task only; the query worker has not ' ||
        'run.',
      'enable_human_tool' VALUE 'true' FORMAT JSON,
      'short_term_memory_length' VALUE 30
    );

  DBMS_CLOUD_AI_AGENT.CREATE_AGENT(
    agent_name => 'POC_H3_STANDARD',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.8 Agent (조회 담당) 생성
-- POC_H3_QUERY
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'profile_name' VALUE 'POC_N3_AGENT_PROFILE',
      'role' VALUE
        'Use assigned tools for the user question. ' ||
        'Use actual tool results and preserve exact values. ' ||
        'Follow the assigned task, including diagnostic tasks. Never invent SQL results.',
      'enable_human_tool' VALUE 'false' FORMAT JSON,
      'short_term_memory_length' VALUE 30
    );

  DBMS_CLOUD_AI_AGENT.CREATE_AGENT(
    agent_name => 'POC_H3_QUERY',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.9 Agent (검토 담당) 생성
-- POC_H3_REVIEW
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'profile_name' VALUE 'POC_N3_AGENT_PROFILE',
      'role' VALUE
        'Review the delegated real SQL/result against original requirements. ' ||
        'Follow assigned tools. Never call an unlisted tool or invent a passed check.',
      'enable_human_tool' VALUE 'false' FORMAT JSON,
      'short_term_memory_length' VALUE 30
    );

  DBMS_CLOUD_AI_AGENT.CREATE_AGENT(
    agent_name => 'POC_H3_REVIEW',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.10 Task (질문 표준화와 상품 후보 확인) 생성
-- POC_H3_STANDARD_TASK
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'instruction' VALUE
        'Original question: {query}' || CHR(10) ||
        'This is a dictionary lookup. First call POC_H3_STANDARD_TOOL. ' ||
        'Use the fixed input CURRENT. A later task retrieves the data. ' ||
        'Output the two plain lines below. Action Input must be valid JSON. Never use Markdown.' || CHR(10) ||
        'Action: POC_H3_STANDARD_TOOL' || CHR(10) ||
        'Action Input: {"P_QUESTION":"CURRENT"}' || CHR(10) ||
        'Wait for the real tool observation. Return a control status only, never any product or amount. On READY finish with exactly this line:' || CHR(10) ||
        'Final Answer: READY' || CHR(10) ||
        'Oracle keeps the context ID. Do not repeat it or answer the business question. ' ||
        'Never request optional filters. ' ||
        'Only if needs_human is true, use the Human tool with the actual candidate IDs ' ||
        'and names. Wait for a real reply, then call POC_H3_CONFIRM_TOOL with the ' ||
        'selected ID. Never invent a reply or choose an ID. ' ||
        'On ERROR return the actual error code.',
      'tools' VALUE JSON_ARRAY('POC_H3_STANDARD_TOOL', 'POC_H3_CONFIRM_TOOL'),
      'enable_human_tool' VALUE 'true' FORMAT JSON
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'POC_H3_STANDARD_TASK',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.11 Task (데이터 조회) 생성
-- POC_H3_QUERY_TASK
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'instruction' VALUE
        'Original question: {query}' || CHR(10) ||
        'Call POC_H3_EXECUTE_TOOL once. ' ||
        'Use plain text labels without Markdown or asterisks. ' ||
        'Choose RUNSQL for data, SHOWSQL for SQL only, EXPLAINSQL for explanation only. ' ||
        'The one argument is P_ACTION. Example for data:' || CHR(10) ||
        'Action: POC_H3_EXECUTE_TOOL' || CHR(10) ||
        'Action Input: {"P_ACTION":"RUNSQL"}' || CHR(10) ||
        'Wait for the real tool observation. It contains a receipt only. ' ||
        'If status is NATIVE_SQL_OBSERVED, finish with exactly this line:' || CHR(10) ||
        'Final Answer: NATIVE_SQL_OBSERVED' || CHR(10) ||
        'Otherwise return the actual error code. ' ||
        'Never write a number, SQL, or a business answer. ' ||
        'The reviewer reads the saved result.',
      'tools' VALUE JSON_ARRAY('POC_H3_EXECUTE_TOOL'),
      'input' VALUE 'POC_H3_STANDARD_TASK',
      'enable_human_tool' VALUE 'false' FORMAT JSON
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'POC_H3_QUERY_TASK',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.12 Task (실제 결과 검토) 생성
-- POC_H3_REVIEW_TASK
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'instruction' VALUE
        'Original question: {query}' || CHR(10) ||
        'Ignore preceding answers. Your first response is this required tool call only:' || CHR(10) ||
        'Action: POC_H3_REVIEW_TOOL' || CHR(10) ||
        'Action Input: {"P_QUESTION":"CURRENT"}' || CHR(10) ||
        'Wait for the real observation. Return its answer_text verbatim as your final answer. ' ||
        'Do not add currency, units or commentary. If status is ERROR return only the error code.',
      'tools' VALUE JSON_ARRAY('POC_H3_REVIEW_TOOL'),
      'enable_human_tool' VALUE 'false' FORMAT JSON,
      'input' VALUE 'POC_H3_QUERY_TASK'
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'POC_H3_REVIEW_TASK',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/
```

<a name="07_sequential_diagnosticsql"></a>

## 6. Team (순차 실행 단위) 등록

표준화 → 조회 → 검토 순서로 세 Task를 연결한다.

```sql
-- ==========================================================
-- 6. Team (기본 순차 실행) 생성
-- 07_sequential_diagnostic.sql
-- POC_H3_CHAIN_TEAM
-- ==========================================================

-- Agent 세 개가 각각 하나의 Task를 수행한다.
BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TEAM(
    team_name  => 'POC_H3_CHAIN_TEAM',
    attributes => q'!
    {
      "process": "sequential",
      "agents": [
        { "name": "POC_H3_STANDARD",  "task": "POC_H3_STANDARD_TASK" },
        { "name": "POC_H3_QUERY",     "task": "POC_H3_QUERY_TASK" },
        { "name": "POC_H3_REVIEW",    "task": "POC_H3_REVIEW_TASK" }
      ],
      "long_term_memory_length": 1
    }
    !',
    status     => 'enabled'
  );
END;
/
```

<a name="04_set_sessionsql"></a>

## 7. 현재 세션에서 Team 선택

Agent용 Profile과 POC_H3_CHAIN_TEAM을 사용한다.

```sql
-- ==========================================================
-- 7. Team (현재 세션에서 실행할 대상) 선택
-- 04_set_session.sql
-- ==========================================================

-- 현재 DB 세션에서 Oracle Select AI Agent Team을 선택한다.
-- 사용자 질문마다 별도 Gate/요청 ID 초기화 함수를 호출하지 않는다.
SET SQLBLANKLINES ON
DECLARE
  v_cid VARCHAR2(4000);
BEGIN
  DBMS_CLOUD_AI.SET_PROFILE('POC_N3_AGENT_PROFILE');
  -- 이미 활성화된 Team에 ENABLE_TEAM을 다시 호출하면 ORA-20053이 나므로 상태를 확인한다.
  FOR r IN (
    SELECT status
      FROM user_ai_agent_teams
     WHERE agent_team_name = 'POC_H3_CHAIN_TEAM'
  ) LOOP
    IF r.status <> 'ENABLED' THEN
      DBMS_CLOUD_AI_AGENT.ENABLE_TEAM(
        team_name => 'POC_H3_CHAIN_TEAM'
      );
    END IF;
  END LOOP;

  -- 새 실습 대화를 시작한다. 상품 선택으로 대기 중일 때는 이 스크립트를 재실행하지 않는다.
  v_cid := DBMS_CLOUD_AI.CREATE_CONVERSATION(
    attributes => '{"title":"Hybrid sales","conversation_length":30}'
  );
  DBMS_CLOUD_AI.SET_CONVERSATION_ID(v_cid);
  DBMS_CLOUD_AI_AGENT.SET_TEAM(
    team_name => 'POC_H3_CHAIN_TEAM',
    params    => JSON_OBJECT('conversation_id' VALUE v_cid)
  );
END;
/
SET LONG 200000
SET LONGCHUNKSIZE 200000
```

<a name="05_examplessql"></a>

## 8. 사용자 질문 실행

한 번에 한 문장씩 선택해 주석을 해제한다. 상품 선택은 실제 후보 목록과 같은 대화가 필요하다.

```sql
-- ==========================================================
-- 8. SELECT AI AGENT 실행 예시
-- 05_examples.sql
-- ==========================================================

-- @04_set_session.sql 실행 후 아래 질문을 한 문장씩 실행한다.
-- SELECT AI AGENT 자체가 사용자 진입점이다. 아래 예제는 자동으로 일괄 실행하지 않는다.

-- 1. 상품 ID로 상품 기준정보 조회.
-- SELECT AI AGENT 상품번호 129에 해당하는 상품 ID, 상품명, 정가를 조회해줘;

-- 2. 사전 조건과 메타정보를 활용하는 전체 판매 집계.
-- SELECT AI AGENT 전체 기간에 미국 여성 고객이 구매한 야구용품의 매출액 합계는?;

-- 3. 표준화 함수가 구매금액을 매출액에 연결하고 합계를 지정하는지 확인한다.
-- SELECT AI AGENT 야구용품을 구매한 미국 여성 고객의 총 구매금액은?;

-- 4. 기본 SQL Tool SHOWSQL. 실행 이력의 실제 ACTION을 확인한다.
-- SELECT AI AGENT 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL만 작성해줘. 실행하지 말아줘;

-- 5. 기본 SQL Tool EXPLAINSQL. 실제 ACTION과 반환 설명을 확인한다.
-- SELECT AI AGENT 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL을 설명해줘. 실행하지 말아줘;

-- 추가 실습. 모호한 실제 상품 후보. 응답에서 제시한 후보만 사용자가 선택한다.
-- SELECT AI AGENT Team shirt의 상품 ID와 상품명과 정가를 조회해줘;
-- 같은 conversation_id의 대기 실행에 실제 답변을 입력한다.
-- SELECT AI AGENT 41;
-- 위 41은 고정 정답이 아니다. 실제 응답에 있고 사용자가 원하는 후보일 때만 사용한다.

-- 일반화 시험. 질문마다 별도 대화를 열고 실행 이력에서 지표와 순위를 비교한다.
-- SELECT AI AGENT 2021년에 가장 많이 판매된 상품 5개는?;
-- SELECT AI AGENT 2021년 매출액 상위 상품 5개는?;
-- SELECT AI AGENT 2001년에 가장 많이 판매된 상품 5개는?;
-- @06_inspect.sql

-- 한글 동의어와 표준명의 상품 ID 및 판매 합계를 비교한다.
-- @08_product_lookup.sql
-- SELECT AI AGENT 2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은?;
-- SELECT AI AGENT 2021년에 미국 여성 고객이 구매한 프로 메이플 배트의 총매출액은?;
-- SELECT AI AGENT 남아공 크리켓 팀 유니폼의 상품 ID와 영문 상품명과 정가를 보여줘.;
```

<a name="06_inspectsql"></a>

## 9. 실행 이력과 기준 SQL 대조

대상 실행 ID로 세 Task와 Tool 행을 조회한다. 상품과 매출의 독립 기준 SQL도 포함한다.

```sql
-- ==========================================================
-- 9. 실행 이력과 기준 SQL 확인
-- 06_inspect.sql
-- ==========================================================

-- Oracle이 제공하는 실행 이력으로 실제 위임·도구·action·표준화 전달을 확인한다.
-- 자체 요청/승인 테이블이나 Gate의 성공 문자열을 검증 근거로 사용하지 않는다.
-- 위아래 세부 이력은 같은 Team 실행 ID를 사용한다. 동시 실행 시 원하는 ID를 직접 지정한다.
SET LONG 200000
SET LONGCHUNKSIZE 200000

SELECT team_exec_id, team_name, conversation_id, state, start_date, end_date
  FROM user_ai_agent_team_history
 WHERE team_name = 'POC_H3_CHAIN_TEAM'
     AND conversation_id = DBMS_CLOUD_AI.GET_CONVERSATION_ID()
 ORDER BY start_date DESC
 FETCH FIRST 20 ROWS ONLY;

-- 기본값은 현재 대화의 최신 H3 실행이다. 사용자와 질문이 일치하는지 확인한다.
VARIABLE team_exec_id VARCHAR2(128)
BEGIN
  :team_exec_id := NULL;
  SELECT team_exec_id INTO :team_exec_id
    FROM user_ai_agent_team_history
   WHERE team_name = 'POC_H3_CHAIN_TEAM'
     AND conversation_id = DBMS_CLOUD_AI.GET_CONVERSATION_ID()
   ORDER BY start_date DESC, team_exec_id DESC
   FETCH FIRST 1 ROW ONLY;
EXCEPTION
  WHEN NO_DATA_FOUND THEN
    :team_exec_id := NULL;
    RAISE_APPLICATION_ERROR(-20504, 'No H3 execution for the current conversation.');
END;
/
-- 특정 실행을 확인하려면 다음 EXEC의 주석을 풀고 실제 ID를 지정한다.
-- EXEC :team_exec_id := '<Team 실행 ID>';
PRINT team_exec_id

SELECT task_order, agent_name, task_name, state, input, result
  FROM user_ai_agent_task_history
 WHERE team_exec_id = :team_exec_id
 ORDER BY task_order;

SELECT invocation_id, agent_name, task_name, tool_name, input, output, tool_output
  FROM user_ai_agent_tool_history
 WHERE team_exec_id = :team_exec_id
 ORDER BY invocation_id;

-- STANDARD_TOOL 또는 CONFIRM_TOOL의 문맥 ID, 버전과 해시를 확인한다.
-- 같은 실행의 REVIEW_TOOL 출력에서 원문과 확정값이 QUERY에 반영됐는지 확인한다.
-- EXECUTE_TOOL의 실행 확인값과 REVIEW_TOOL의 native_sql_input/native_output_json을 대조한다.
-- 내부 RUN_TOOL 호출은 별도 SQL Tool 이력 행으로 기록되지 않을 수 있다.
-- 실제 ACTION과 자연어 QUERY, 확정값, 원시 결과 SHA-256을 확인한다.
-- 읽기에 성공했다는 사실만으로 SQL에 반영됐다고 판단하지 않는다.

-- 선택한 실행에서 필수 Tool의 호출과 검토 결과를 확인한다.
-- MATCH는 검토 Task의 결과와 Tool 표시값이 일치했다는 뜻이다.
-- SQL 의미와 최종 클라이언트 응답은 별도 기준 SQL 및 실행 시험에서 대조한다.
WITH calls AS (
  SELECT task_order, tool_name,
         JSON_VALUE(COALESCE(tool_output, output), '$.result'
                    RETURNING CLOB NULL ON ERROR) AS payload
    FROM user_ai_agent_tool_history
   WHERE team_exec_id = :team_exec_id
),
counts AS (
  SELECT COUNT(CASE WHEN task_order = 0 AND tool_name = 'POC_H3_STANDARD_TOOL' THEN 1 END) AS std_calls,
         COUNT(CASE WHEN task_order = 1 AND tool_name = 'POC_H3_EXECUTE_TOOL' THEN 1 END) AS sql_calls,
         COUNT(CASE WHEN task_order = 2 AND tool_name = 'POC_H3_REVIEW_TOOL' THEN 1 END) AS rev_calls
    FROM calls
),
checked AS (
  SELECT JSON_VALUE(c.payload, '$.status') AS review_status,
         JSON_VALUE(c.payload, '$.answer_text' RETURNING CLOB NULL ON ERROR) AS answer_text,
         t.result AS task_result
    FROM calls c
    JOIN user_ai_agent_task_history t
      ON t.team_exec_id = :team_exec_id AND t.task_order = c.task_order
   WHERE c.task_order = 2
     AND c.tool_name = 'POC_H3_REVIEW_TOOL'
     AND t.task_name = 'POC_H3_REVIEW_TASK'
     AND t.state = 'SUCCEEDED'
)
SELECT n.std_calls, n.sql_calls, n.rev_calls,
       CASE
         WHEN n.std_calls <> 1 OR n.sql_calls <> 1 OR n.rev_calls <> 1 THEN 'CHECK_TOOL_CALLS'
         WHEN EXISTS (
           SELECT 1 FROM checked r
            WHERE r.review_status = 'OBSERVED_NATIVE_SQL_RESULT'
              AND DBMS_LOB.COMPARE(r.answer_text, TRIM(r.task_result)) = 0
         ) THEN 'MATCH'
         ELSE 'CHECK_REVIEW'
       END AS review_check
  FROM counts n;

-- 선택한 실행에서 검토한 지표와 SQL 해시, 실패 시 오류 코드를 확인한다.
-- METRIC_CHECK는 단일 지표 검토가 적용된 RUNSQL에서만 MATCH로 표시된다.
WITH reviewed AS (
  SELECT JSON_VALUE(COALESCE(tool_output,output), '$.result' RETURNING CLOB) AS payload
    FROM user_ai_agent_tool_history
   WHERE team_exec_id = :team_exec_id AND tool_name = 'POC_H3_REVIEW_TOOL'
)
SELECT JSON_VALUE(payload,'$.status') AS review_status,
       JSON_VALUE(payload,'$.metric_check') AS metric_check,
       JSON_VALUE(payload,'$.sql_sha256') AS sql_sha256,
       JSON_VALUE(payload,'$.error_code') AS error_code,
       JSON_VALUE(payload,'$.native_sql_input.QUERY' RETURNING CLOB) AS query_text
  FROM reviewed;

-- 현재 대화의 실행 구간에 기록된 SQL과 입력을 함께 살펴본다.
SELECT p.created, p.prompt, p.prompt_response
  FROM user_cloud_ai_conversation_prompts p
  JOIN user_ai_agent_team_history h ON h.conversation_id = p.conversation_id
 WHERE h.team_exec_id = :team_exec_id AND p.prompt_action = 'RUNSQL'
   AND p.created BETWEEN h.start_date AND h.end_date
 ORDER BY p.created;

-- 모델 응답과 독립적인 상품·판매 기준 SQL.
SELECT prod_id, prod_name, prod_list_price
  FROM products
 WHERE prod_id = 129;

SELECT SUM(s.amount_sold) revenue_sum
  FROM sales s
  JOIN products p ON p.prod_id = s.prod_id
  JOIN customers c ON c.cust_id = s.cust_id
  JOIN countries n ON n.country_id = c.country_id
 WHERE c.cust_gender = 'F'
   AND n.country_name = 'United States of America'
   AND p.prod_category = 'Baseball';

-- 상품 이름이 같아도 ID가 다르면 별도 상품이다. 동률은 ID로 정렬한다.
SELECT p.prod_id, p.prod_name, SUM(s.quantity_sold) AS metric_value
  FROM sales s JOIN products p ON p.prod_id = s.prod_id
 WHERE s.time_id >= DATE '2021-01-01' AND s.time_id < DATE '2022-01-01'
 GROUP BY p.prod_id, p.prod_name
 ORDER BY metric_value DESC, p.prod_id
 FETCH FIRST 5 ROWS ONLY;
```

<a name="08_product_lookupsql"></a>

## 10. 한글 상품명과 판매 기준값 확인

기존 상품 사전의 한글 표현, 상품 후보 수, ID와 정가, 독립 매출 기준값을 확인한다. 기존 데이터를 읽으며 Agent는 호출하지 않는다.

```sql
-- ==========================================================
-- 상품 표준명, 동의어와 판매 이력 연결 점검
-- 기존 상품 사전을 읽기만 한다. Team을 실행하거나 데이터를 추가하지 않는다.
-- ==========================================================
SET SQLBLANKLINES ON
SET LONG 100000
SET PAGESIZE 100

-- 1. 한글 별칭이 연결된 상품 수와 한글 표현 수를 확인한다.
SELECT COUNT(DISTINCT a.value_key) AS products_with_korean_terms,
       COUNT(*) AS korean_terms
  FROM poc_std_alias a
 WHERE a.domain_key = 'product' AND a.language = 'KO';

-- 2. 같은 상품의 표준명과 동의어가 가리키는 실제 ID와 정가를 비교한다.
SELECT p.prod_id, p.prod_name, p.prod_list_price, v.ko_name, a.alias_text,
       CASE WHEN a.alias_text = v.ko_name THEN 'STANDARD' ELSE 'SYNONYM' END AS term_type
  FROM poc_std_alias a
  JOIN poc_std_value v ON v.domain_key = a.domain_key AND v.value_key = a.value_key
  JOIN products p ON TO_CHAR(p.prod_id) = v.value_key
 WHERE a.domain_key = 'product' AND a.language = 'KO'
   AND p.prod_id IN (41,129)
 ORDER BY p.prod_id, term_type;

-- 3. 동명이거나 등록되지 않은 상품은 ID를 임의로 확정하지 않는다.
-- 전체 후보 수와 이번에 표시한 후보 수가 다를 수 있다.
WITH terms AS (
  SELECT column_value AS term
    FROM TABLE(SYS.ODCIVARCHAR2LIST('프로 메이플 배트','프로 단풍나무 야구방망이',
                '남아공 크리켓 팀 유니폼','Team shirt','존재하지않는테스트상품XYZ'))
)
SELECT t.term, r.status, r.match_count, r.returned_count, r.truncated,
       CASE WHEN r.status = 'MATCH' THEN r.first_id END AS confirmed_id
  FROM terms t,
       JSON_TABLE(POC_PRODUCT_RESOLVE(t.term), '$' COLUMNS (
         status         VARCHAR2(30) PATH '$.status',
         match_count    NUMBER PATH '$.match_count',
         returned_count NUMBER PATH '$.returned_count',
         truncated      VARCHAR2(5) PATH '$.truncated',
         first_id       NUMBER PATH '$.matches[0].prod_id'
       )) r
 ORDER BY t.term;

-- 4. 상위 Task의 검색 결과와 독립적으로 정답을 계산한다.
-- 별칭을 판매 행에 조인하지 않는다. 상품 ID 한 개당 판매 행을 한 번씩 더한다.
SELECT COUNT(*) AS sales_rows, SUM(s.amount_sold) AS revenue
  FROM sales s
  JOIN customers c ON c.cust_id = s.cust_id
  JOIN countries n ON n.country_id = c.country_id
 WHERE s.prod_id = 129
   AND s.time_id >= DATE '2021-01-01' AND s.time_id < DATE '2022-01-01'
   AND n.country_name = 'United States of America'
   AND c.cust_gender = 'F';

-- 5. 같은 영문명을 쓰는 여섯 상품 중 동의어가 가리킨 상품을 확인한다.
SELECT prod_id, prod_name, prod_list_price FROM products WHERE prod_id = 41;
```

<a name="upgrade_metricssql"></a>

## 기존 H3에 지표 검토 추가

기존 H3 설치에서 한 번 실행한다. 사전 표현을 등록하고 PL/SQL 패키지와 함수만 교체한다.

```sql
-- ==========================================================
-- 기존 H3 설치에 판매 지표 표준화와 검토 기능 추가
-- 같은 팀을 사용하는 작업이 없는 별도 설치 세션에서 실행한다.
-- 기존 Profile, Tool, Agent, Task, Team은 재등록하지 않는다.
-- ==========================================================
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON
DECLARE
  n NUMBER;
BEGIN
  SELECT COUNT(*) INTO n FROM user_ai_agent_teams
   WHERE agent_team_name = 'POC_H3_CHAIN_TEAM';
  IF n <> 1 THEN
    RAISE_APPLICATION_ERROR(-20512,'Install the H3 team first.');
  END IF;
  -- RUNSQL 이력의 필수 컬럼이 없으면 사전 변경 전에 중단한다.
  SELECT COUNT(*) INTO n FROM user_cloud_ai_conversation_prompts
   WHERE conversation_id IS NULL AND prompt_action = 'RUNSQL'
     AND profile_name IS NOT NULL AND created IS NOT NULL
     AND prompt IS NOT NULL AND prompt_response IS NOT NULL AND 1 = 0;
END;
/
@@01a_metric_terms.sql
@@02_context_tools.sql
DECLARE
  n NUMBER;
BEGIN
  SELECT COUNT(*) INTO n FROM user_objects
   WHERE object_name IN ('POC_H3_CTX','POC_H3_STANDARD_FN','POC_H3_CONFIRM_FN',
                         'POC_H3_EXEC_FN','POC_H3_REVIEW_FN')
     AND status = 'VALID' AND object_type IN ('PACKAGE','PACKAGE BODY','FUNCTION');
  IF n <> 6 THEN
    RAISE_APPLICATION_ERROR(-20502,'Verify USER_ERRORS for the H3 package and functions.');
  END IF;
END;
/
```
