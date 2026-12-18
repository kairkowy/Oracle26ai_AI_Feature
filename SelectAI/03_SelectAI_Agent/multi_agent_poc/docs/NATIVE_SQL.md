# Oracle Select AI Agent SQL 스크립트와 주석

[POC 소개](../README.md) · [파일별 설명](./PROGRAMS.md) · [실행 가이드](./RUNBOOK.md) · [평가 결과](./EVALUATION.md)

2026년 12월 18일 LAB에서 검증한 `POC_N3_CHAIN_TEAM` 구성의 SQL 파일과 주석을 수록했다. 이미 구성한 LAB에서는 [세션 설정](#04_set_sessionsql)부터 확인한다. **처음 설치할 때만** 아래 코드 블록을 각각 제목에 표시된 이름으로 별도의 `native` 폴더에 UTF-8로 저장한다. 설치 전에 [선행 객체와 모델 설정](./RUNBOOK.md)을 확인한다. 이전 Gate용 스크립트와 섞어 실행하지 않는다.

| 파일 | 용도 |
|---|---|
| [install.sql](#installsql) | 최초 설치 순서 |
| [00_precheck.sql](#00_prechecksql) | 준비 상태 확인 |
| [01_profiles.sql](#01_profilessql) | Agent 및 SQL 프로파일 |
| [02_context_tools.sql](#02_context_toolssql) | 표준화와 문맥 전달 및 결과 검토 |
| [03_agents.sql](#03_agentssql) | Tool, Agent, Task 및 비교·진단용 Team 생성 |
| [07_sequential_diagnostic.sql](#07_sequential_diagnosticsql) | 순차 Team 구성 |
| [04_set_session.sql](#04_set_sessionsql) | 세션 설정 |
| [05_examples.sql](#05_examplessql) | 예제 질문 |
| [06_inspect.sql](#06_inspectsql) | 실행 이력과 독립 기준 SQL |

> [HR 실습 문서](../../Oracle26ai%20SelectAI%20Agent-HR.md)의 형식에 맞춰 단계별 주석과 패키지 인자를 정리했다. 긴 JSON 설정은 `JSON_OBJECT`와 `JSON_ARRAY`로 풀어 썼다. `role` (역할)과 `instruction` (수행 지침)의 영문은 시험에 사용한 값을 유지했다. 각 파일은 코드 블록 하나에 담았다.

## install.sql

**1. 최초 설치 순서**

기존 데이터와 표준화 사전을 재사용한다. 설치를 마치면 네 Team을 비활성화한다.

```sql
-- ==========================================================
-- 1. 최초 설치 순서
-- install.sql
-- ==========================================================

-- 현재 조회 POC의 최초 설치 진입점. 루트 install.sql도 이 파일로 연결한다.
-- SQL*Plus 작업 디렉터리를 native 폴더로 지정한 뒤 실행한다.
-- 원천/표준화 데이터 재적재, 이전 POC 객체 변경, DML 업무 구현은 포함하지 않는다.
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON
@@00_precheck.sql
@@01_profiles.sql
@@02_context_tools.sql
@@03_agents.sql
@@07_sequential_diagnostic.sql

-- 미검토 환경에서 자동 실행하지 않도록 설치 후 비활성화한다.
BEGIN
  DBMS_CLOUD_AI_AGENT.DISABLE_TEAM(
    team_name => 'POC_N3_CHAIN_TEAM'
  );
  DBMS_CLOUD_AI_AGENT.DISABLE_TEAM(
    team_name => 'POC_N3_TEAM'
  );
  DBMS_CLOUD_AI_AGENT.DISABLE_TEAM(
    team_name => 'POC_N3_SQL_TEAM'
  );
  DBMS_CLOUD_AI_AGENT.DISABLE_TEAM(
    team_name => 'POC_N3_HANDOFF_TEAM'
  );
END;
/
```

## 00_precheck.sql

**2. 선행 객체와 실행 환경 확인**

테이블과 함수, 기존 AI Profile, 실행 상태 변수 API와 해시 계산을 확인한다.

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

  SELECT COUNT(*)
    INTO n
    FROM user_cloud_ai_profile_attributes
   WHERE profile_name = 'POC_AI_PROFILE';
  IF n = 0 THEN
    RAISE_APPLICATION_ERROR(-20501, 'Missing POC_AI_PROFILE');
  END IF;

  SELECT COUNT(DISTINCT procedure_name)
    INTO n
    FROM all_procedures
   WHERE object_name = 'DBMS_CLOUD_AI_AGENT'
     AND procedure_name IN ('GET_VARIABLE', 'SET_VARIABLE');
  IF n <> 2 THEN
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

## 01_profiles.sql

**3. Profile (SQL Tool 및 Agent의 모델 설정) 생성**

기존 `POC_AI_PROFILE` 설정을 읽어 SQL Tool용 Profile 두 개와 Agent용 Profile 두 개를 생성한다.

```sql
-- ==========================================================
-- 3. Profile (SQL Tool 및 Agent의 모델 설정) 생성
-- 01_profiles.sql
-- ==========================================================

-- 기본 SQL Tool용 프로파일 2개와 Agent 조정 프로파일을 만든다.
-- 기존 POC_AI_PROFILE은 변경하지 않는다. 최초 설치용이며 객체 덮어쓰기를 하지 않는다.
-- provider_endpoint와 모델은 실행 환경에 맞게 확인한다.
DECLARE
  a JSON_OBJECT_T := JSON_OBJECT_T();
  v CLOB;
  items JSON_ARRAY_T;
  o JSON_OBJECT_T;
BEGIN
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

  -- Supervisor Agent의 프로파일을 다른 Agent와 분리하고 같은 Granite 모델을 사용한다.

  DBMS_CLOUD_AI.CREATE_PROFILE(
    profile_name => 'POC_N3_SUP_PROFILE',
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

## 02_context_tools.sql

**4. Package (문맥 관리와 결과 검토) 정의**

`POC_N3_CTX` 명세와 본문을 만든 뒤 `CREATE_TOOL`에 연결할 PL/SQL 함수 다섯 개를 정의한다.

```sql
-- ==========================================================
-- 4.1 Package (문맥 관리와 결과 검토) 정의
-- POC_N3_CTX
-- ==========================================================

-- 사용자 정의 기능: 사전/메타 조회, 문맥/결과 전달, 후보 검사, Oracle 기본 SQL Tool 호출 어댑터.
-- SQL 생성/실행은 Oracle 기본 SQL Tool에 맡긴다. 자체 SQL 생성기/문자열 실행기/Agent 호출 루프는 없다.
-- 전달 검증은 실제 Tool 이력과 상태에 보존한 RUN_TOOL 입력/원시 출력을 연결한다.
-- 별도의 요청/워크플로 상태 테이블을 만들지 않는다.

CREATE OR REPLACE PACKAGE POC_N3_CTX AUTHID CURRENT_USER AS
  FUNCTION standardize(p_question VARCHAR2) RETURN CLOB;
  FUNCTION read_context(p_question VARCHAR2) RETURN CLOB;
  FUNCTION review_context(p_question VARCHAR2) RETURN CLOB;
  FUNCTION review_observation(p_question VARCHAR2) RETURN CLOB;
  FUNCTION execute_sql(p_action VARCHAR2) RETURN CLOB;
  FUNCTION confirm_product(p_product_id VARCHAR2) RETURN CLOB;
  FUNCTION control_receipt(p_context CLOB) RETURN CLOB;
END;
/

-- ==========================================================
-- 4.2 Package Body (문맥 저장과 SQL Tool 호출 및 결과 검토)
-- POC_N3_CTX
-- ==========================================================

CREATE OR REPLACE PACKAGE BODY POC_N3_CTX AS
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
      name      => 'poc_standard_context',
      value     => v
    );
    -- 쓰기 시점과 조회 시점의 확인값을 분리한다. 같은 실행 안에서만 비교한다.
    DBMS_CLOUD_AI_AGENT.SET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_n3_context_written',
      value     => control_receipt(v)
    );
    DBMS_CLOUD_AI_AGENT.SET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_n3_context_read',
      value     => NULL
    );
    DBMS_CLOUD_AI_AGENT.SET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_n3_sql_observation',
      value     => NULL
    );
    DBMS_CLOUD_AI_AGENT.SET_VARIABLE(
      namespace => 'instruction_variables',
      name      => 'poc_n3_query_context',
      value     => NULL
    );
  END;

  -- 전체 문맥은 Oracle 상태 변수에 저장하고 Agent (표준화 담당)에는 작은 확인값만 반환한다.
  -- UTF-8 전체 문맥의 SHA-256을 다음 Agent의 실제 읽기 값과 비교한다. 잘린 문자열은 해시하지 않는다.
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
      name      => 'poc_standard_context'
    );
    IF previous IS NOT NULL THEN
      old := JSON_OBJECT_T.parse(previous);
      IF old.get_string('original_question') = p_question THEN
        IF NOT same_receipt('poc_n3_context_written', control_receipt(previous)) THEN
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
    o.put('question_hints', JSON_ELEMENT_T.parse(POC_STANDARD.question_hints(p_question)));
    o.put('metadata', JSON_ELEMENT_T.parse(metadata()));
    o.put('currency_note', 'SH has no currency column. USD is a POC assumption; no conversion.');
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
      name      => 'poc_standard_context'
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
    IF NOT same_receipt('poc_n3_context_written', control_receipt(v)) THEN
      RETURN problem('CONTEXT_WRITE_STAMP_MISMATCH');
    END IF;
    RETURN v;
  END;

  -- 문맥과 해시로부터 같은 안내를 재구성한다. 읽기 확인값은 여기에서 변경하지 않는다.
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

  -- 읽기 확인값을 발행할 수 있는 경로는 READ_TOOL 하나다.
  FUNCTION read_context(p_question VARCHAR2) RETURN CLOB IS
    v CLOB;
    o JSON_OBJECT_T;
    g JSON_OBJECT_T;
    proof JSON_OBJECT_T;
  BEGIN
    DBMS_CLOUD_AI_AGENT.SET_VARIABLE(
      namespace => 'instruction_variables',
      name      => 'poc_n3_query_context',
      value     => NULL
    );
    DBMS_CLOUD_AI_AGENT.SET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_n3_context_read',
      value     => NULL
    );
    v := read_saved(p_question);
    o := JSON_OBJECT_T.parse(v);
    IF NVL(o.get_string('status'), '?') <> 'READY' THEN
      RETURN v;
    END IF;
    proof := JSON_OBJECT_T.parse(control_receipt(v));
    IF proof.get_string('status') = 'ERROR' THEN
      RETURN proof.to_clob();
    END IF;
    g := build_guide(o, proof);
    DBMS_CLOUD_AI_AGENT.SET_VARIABLE(
      namespace => 'instruction_variables',
      name      => 'poc_n3_query_context',
      value     => g.to_clob()
    );
    DBMS_CLOUD_AI_AGENT.SET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_n3_context_read',
      value     => proof.to_clob()
    );
    RETURN v;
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
        RETURN 'POC_N3_SALES_SQL';
      END IF;
    END LOOP;
    a := o.get_array('bindings');
    FOR i IN 0..a.get_size()-1 LOOP
      x := TREAT(a.get(i) AS JSON_OBJECT_T);
      IF x.get_string('field') IN ('country', 'gender') THEN
        RETURN 'POC_N3_SALES_SQL';
      END IF;
    END LOOP;
    IF REGEXP_LIKE(
      o.get_string('original_question'),
      '매출|매상|판매|구매|고객|수량|sales|revenue|customer|purchase|quantity|sold',
      'i'
    ) THEN
      RETURN 'POC_N3_SALES_SQL';
    END IF;
    RETURN 'POC_N3_PRODUCT_SQL';
  END;

  FUNCTION native_query(o JSON_OBJECT_T, proof JSON_OBJECT_T) RETURN CLOB IS
    g JSON_OBJECT_T := build_guide(o, proof);
  BEGIN
    g.remove('context_id');
    g.remove('revision');
    g.remove('full_context_sha256');
    RETURN TO_CLOB(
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
    stamp CLOB;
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
      name      => 'poc_standard_context'
    );
    IF v IS NULL THEN
      RETURN problem('STANDARD_CONTEXT_MISSING');
    END IF;
    o := JSON_OBJECT_T.parse(v);
    IF NVL(o.get_string('status'), '?') <> 'READY' THEN
      RETURN problem('CLARIFICATION_REQUIRED');
    END IF;
    receipt := control_receipt(v);
    proof := JSON_OBJECT_T.parse(receipt);
    IF proof.get_string('status') = 'ERROR' THEN
      RETURN receipt;
    END IF;
    IF NOT same_receipt('poc_n3_context_written', receipt) THEN
      RETURN problem('CONTEXT_WRITE_STAMP_MISMATCH');
    END IF;
    stamp := DBMS_CLOUD_AI_AGENT.GET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_n3_context_read'
    );
    IF stamp IS NULL THEN
      RETURN problem('CONTEXT_NOT_READ');
    END IF;
    IF NVL(DBMS_LOB.COMPARE(stamp, receipt), -1) <> 0 THEN
      RETURN problem('CONTEXT_READ_STAMP_MISMATCH');
    END IF;
    IF act = 'RUNSQL' AND forbids_run(o.get_string('original_question')) THEN
      RETURN problem('ACTION_CONFLICT_WITH_NO_EXECUTION');
    END IF;
    previous := DBMS_CLOUD_AI_AGENT.GET_VARIABLE(
      namespace => 'state_variables',
      name      => 'poc_n3_sql_observation'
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
      name      => 'poc_n3_sql_observation',
      value     => m.to_clob()
    );
    IF result_kind(native_output, act) = 'ERROR' THEN
      RETURN problem('NATIVE_SQL_TOOL_ERROR');
    END IF;
    RETURN sql_receipt(m.to_clob());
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
      name      => 'poc_n3_sql_observation'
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
    r.put('standard_context_json', DBMS_LOB.SUBSTR(v, 32767, 1));
    r.put('sql_tool', stored.get_string('native_sql_tool'));
    r.put('action', stored.get_string('action'));
    r.put('sql_observation_id', stored.get_string('sql_observation_id'));
    r.put('native_sql_input', stored.get_object('native_input'));
    r.put('native_output_json', stored.get_string('native_output_json'));
    r.put('native_result_sha256', stored.get_string('native_result_sha256'));
    IF kind = 'ROWS' THEN
      r.put('actual_result', JSON_ARRAY_T.parse(obs.get_clob('result')));
    ELSIF kind = 'NO_ROWS' THEN
      r.put('actual_result', JSON_ARRAY_T());
      r.put('guidance', '조회 조건에 해당하는 데이터가 없습니다. 요청하신 정보가 현재 허용된 조회 범위에 없을 수도 있습니다.');
    ELSE
      r.put('actual_result_text', obs.get_string('result'));
    END IF;
    r.put('review_scope',
        'Verified native SQL tool input and raw output. Executed SQL text was not inspected.');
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
      name      => 'poc_standard_context'
    );
    IF v IS NULL THEN
      RETURN problem('STANDARD_CONTEXT_MISSING');
    END IF;
    o := JSON_OBJECT_T.parse(v);
    IF NVL(o.get_string('status'), '?') <> 'NEEDS_CLARIFICATION'
       OR NOT o.has('product_resolution') THEN
      RETURN problem('NOT_WAITING_FOR_PRODUCT');
    END IF;
    IF NOT same_receipt('poc_n3_context_written', control_receipt(v)) THEN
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
END;
/

-- ==========================================================
-- 4.3 Function (Tool에 등록하는 PL/SQL 함수)
-- CREATE_TOOL의 function 속성으로 지정한다.
-- ==========================================================

CREATE OR REPLACE FUNCTION POC_N3_STANDARD_FN(p_question VARCHAR2) RETURN CLOB AUTHID CURRENT_USER IS
BEGIN
  RETURN POC_N3_CTX.control_receipt(POC_N3_CTX.standardize(p_question));
END;
/

CREATE OR REPLACE FUNCTION POC_N3_READ_FN(p_question VARCHAR2) RETURN CLOB AUTHID CURRENT_USER IS
BEGIN
  RETURN POC_N3_CTX.read_context(p_question);
END;
/

CREATE OR REPLACE FUNCTION POC_N3_REVIEW_FN(p_question VARCHAR2) RETURN CLOB AUTHID CURRENT_USER IS
BEGIN
  RETURN POC_N3_CTX.review_observation(p_question);
END;
/

CREATE OR REPLACE FUNCTION POC_N3_CONFIRM_FN(p_product_id VARCHAR2) RETURN CLOB AUTHID CURRENT_USER IS
BEGIN
  RETURN POC_N3_CTX.control_receipt(POC_N3_CTX.confirm_product(p_product_id));
END;
/

-- 원문/표준 문맥을 읽어 Oracle 기본 SQL Tool의 RUN_TOOL API로 전달하는 어댑터다.
-- 모델은 세 가지 action 중 하나만 선택한다. SQL 작성이나 Agent/Team 실행 제어는 하지 않는다.
CREATE OR REPLACE FUNCTION POC_N3_EXEC_FN(p_action VARCHAR2) RETURN CLOB AUTHID CURRENT_USER IS
BEGIN
  RETURN POC_N3_CTX.execute_sql(p_action);
END;
/
```

## 03_agents.sql

**5. Tool, Agent, Task 및 Team (진단·비교용) 생성**

5.1~5.7은 Tool, 5.8~5.10은 Agent, 5.11~5.16은 Task다. 5.17부터는 Supervisor Agent와 비교·진단에 쓰는 Team을 생성한다. 기본 Team은 다음 파일에서 생성한다.

```sql
-- ==========================================================
-- 5.1 Tool (표준화 사전과 메타정보 조회) 생성
-- POC_N3_STANDARD_TOOL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'function' VALUE 'POC_N3_STANDARD_FN',
      'instruction' VALUE
        'Read existing standard dictionaries, real product candidates and metadata. ' ||
        'Save complete context with Oracle SET_VARIABLE. ' ||
        'Return READY or NEEDS_CLARIFICATION. Does not run a business query.',
      'tool_inputs' VALUE JSON_ARRAY(
        JSON_OBJECT(
          'name' VALUE 'P_QUESTION',
          'description' VALUE
            'The EXACT original user question, copied verbatim without adding instructions ' ||
            'or changing punctuation.'
        )
      )
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_N3_STANDARD_TOOL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.2 Tool (저장한 문맥 확인) 생성
-- POC_N3_READ_TOOL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'function' VALUE 'POC_N3_READ_FN',
      'instruction' VALUE
        'Read the exact standard context with Oracle GET_VARIABLE. ' ||
        'MUST be called before the SQL tool. ' ||
        'Missing, mismatched or unresolved context is an ERROR: stop; never silently ' ||
        'resolve it yourself.',
      'tool_inputs' VALUE JSON_ARRAY(
        JSON_OBJECT(
          'name' VALUE 'P_QUESTION',
          'description' VALUE
            'The EXACT original user question, copied verbatim without adding instructions ' ||
            'or changing punctuation.'
        )
      )
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_N3_READ_TOOL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.3 Tool (실제 SQL Tool 결과 검토) 생성
-- POC_N3_REVIEW_TOOL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'function' VALUE 'POC_N3_REVIEW_FN',
      'instruction' VALUE
        'Read the saved standard context and the actual Oracle SQL Tool history for the ' ||
        'same context ID. Validate canonical literal inclusion and return the real SQL ' ||
        'Tool result with an explicit review scope. ' ||
        'Does not generate or execute SQL, and does not certify full SQL semantics.',
      'tool_inputs' VALUE JSON_ARRAY(
        JSON_OBJECT(
          'name' VALUE 'P_QUESTION',
          'description' VALUE
            'The EXACT original user question, copied verbatim without adding instructions ' ||
            'or changing punctuation.'
        )
      )
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_N3_REVIEW_TOOL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.4 Tool (사용자가 선택한 상품 확인) 생성
-- POC_N3_CONFIRM_TOOL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'function' VALUE 'POC_N3_CONFIRM_FN',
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
    tool_name  => 'POC_N3_CONFIRM_TOOL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.5 SQL Tool (판매 이력 조회) 생성
-- POC_N3_SALES_SQL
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
    tool_name  => 'POC_N3_SALES_SQL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.6 SQL Tool (상품 기준정보 조회) 생성
-- POC_N3_PRODUCT_SQL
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
    tool_name  => 'POC_N3_PRODUCT_SQL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.7 Tool (원문과 확정값을 SQL Tool에 전달) 생성
-- POC_N3_EXECUTE_TOOL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'function' VALUE 'POC_N3_EXEC_FN',
      'instruction' VALUE
        'Execute the user requested Select AI action using the saved original question ' ||
        'and verified canonical context. ' ||
        'The function passes the actual context to an Oracle built-in SQL tool via ' ||
        'DBMS_CLOUD_AI_AGENT.RUN_TOOL, stores the untouched native result, and returns ' ||
        'only an execution receipt. Never supply SQL or rewrite canonical values. ' ||
        'Requires the context-read stage first.',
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
    tool_name  => 'POC_N3_EXECUTE_TOOL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.8 Agent (표준화 담당) 생성
-- POC_N3_STANDARD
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
    agent_name => 'POC_N3_STANDARD',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.9 Agent (조회 담당) 생성
-- POC_N3_QUERY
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
    agent_name => 'POC_N3_QUERY',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.10 Agent (검토 담당) 생성
-- POC_N3_REVIEW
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
    agent_name => 'POC_N3_REVIEW',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.11 Task (질문 표준화와 상품 후보 확인) 생성
-- POC_N3_STANDARD_TASK
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'instruction' VALUE
        'Original question: {query}' || CHR(10) ||
        'This is a dictionary lookup. First call POC_N3_STANDARD_TOOL. ' ||
        'Use plain text labels without Markdown or asterisks.' || CHR(10) ||
        'Action: POC_N3_STANDARD_TOOL' || CHR(10) ||
        'Action Input: {"P_QUESTION":"<exact original question>"}' || CHR(10) ||
        'Wait for the real tool observation. On READY finish with exactly this line:' || CHR(10) ||
        'Final Answer: READY' || CHR(10) ||
        'Oracle keeps the context ID. Do not repeat it or answer the business question. ' ||
        'Never request optional filters. ' ||
        'Only if needs_human is true, use the Human tool with the actual candidate IDs ' ||
        'and names. Wait for a real reply, then call POC_N3_CONFIRM_TOOL with the ' ||
        'selected ID. Never invent a reply or choose an ID. ' ||
        'On ERROR return the actual error code.',
      'tools' VALUE JSON_ARRAY('POC_N3_STANDARD_TOOL', 'POC_N3_CONFIRM_TOOL'),
      'enable_human_tool' VALUE 'true' FORMAT JSON
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'POC_N3_STANDARD_TASK',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.12 Task (저장한 문맥 확인) 생성
-- POC_N3_CONTEXT_TASK
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'instruction' VALUE
        'Original question: {query}' || CHR(10) ||
        'Call POC_N3_READ_TOOL once. ' ||
        'Use plain text labels without Markdown or asterisks.' || CHR(10) ||
        'Action: POC_N3_READ_TOOL' || CHR(10) ||
        'Action Input: {"P_QUESTION":"<exact original question>"}' || CHR(10) ||
        'Wait for the real tool observation. ' ||
        'If status is READY, finish with exactly this line:' || CHR(10) ||
        'Final Answer: READY' || CHR(10) ||
        'Otherwise return the actual error code. The verified context stays in Oracle. ' ||
        'Never copy metadata, calculate values or answer the business question.',
      'tools' VALUE JSON_ARRAY('POC_N3_READ_TOOL'),
      'input' VALUE 'POC_N3_STANDARD_TASK',
      'enable_human_tool' VALUE 'false' FORMAT JSON
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'POC_N3_CONTEXT_TASK',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.13 Task (데이터 조회) 생성
-- POC_N3_QUERY_TASK
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'instruction' VALUE
        'Original question: {query}' || CHR(10) ||
        'Call POC_N3_EXECUTE_TOOL once. ' ||
        'Use plain text labels without Markdown or asterisks. ' ||
        'Choose RUNSQL for data, SHOWSQL for SQL only, EXPLAINSQL for explanation only. ' ||
        'The one argument is P_ACTION. Example for data:' || CHR(10) ||
        'Action: POC_N3_EXECUTE_TOOL' || CHR(10) ||
        'Action Input: {"P_ACTION":"RUNSQL"}' || CHR(10) ||
        'Wait for the real tool observation. It contains a receipt only. ' ||
        'If status is NATIVE_SQL_OBSERVED, finish with exactly this line:' || CHR(10) ||
        'Final Answer: NATIVE_SQL_OBSERVED' || CHR(10) ||
        'Otherwise return the actual error code. ' ||
        'Never write a number, SQL, or a business answer. ' ||
        'The reviewer reads the saved result.',
      'tools' VALUE JSON_ARRAY('POC_N3_EXECUTE_TOOL'),
      'input' VALUE 'POC_N3_CONTEXT_TASK',
      'enable_human_tool' VALUE 'false' FORMAT JSON
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'POC_N3_QUERY_TASK',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.14 Task (실제 결과 검토) 생성
-- POC_N3_REVIEW_TASK
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'instruction' VALUE
        'Original question: {query}' || CHR(10) ||
        'Ignore any preceding worker answer. Call POC_N3_REVIEW_TOOL once. ' ||
        'Use plain text labels without Markdown or asterisks.' || CHR(10) ||
        'Action: POC_N3_REVIEW_TOOL' || CHR(10) ||
        'Action Input: {"P_QUESTION":"<exact original question>"}' || CHR(10) ||
        'Wait for the real tool observation. On ERROR finish with the error code only. ' ||
        'On OBSERVED_NATIVE_SQL_RESULT give a concise Korean Final Answer: using only ' ||
        'actual_result or actual_result_text. Copy names and numbers exactly. ' ||
        'For an amount or price give the number alone. ' ||
        'The source has no currency column. Never append a currency, unit or symbol. ' ||
        'Do not convert or round. For NO_ROWS use guidance. Zero is a valid result. ' ||
        'NULL is not zero. Do not claim to have inspected executed SQL text.',
      'tools' VALUE JSON_ARRAY('POC_N3_REVIEW_TOOL'),
      'enable_human_tool' VALUE 'false' FORMAT JSON,
      'input' VALUE 'POC_N3_QUERY_TASK'
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'POC_N3_REVIEW_TASK',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.15 Task (SQL Tool 단독 진단) 생성
-- POC_N3_SQL_TASK
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'instruction' VALUE
        'Use PLAIN TEXT labels at the start of lines: Thought:, Action:, Action Input:, ' ||
        'Final Answer:. No Markdown, ** or code fences around labels, tool names or ' ||
        'arguments. Action Input is one valid JSON object. ' ||
        'Emit one action, then wait for the real observation. ' ||
        'Never write an Observation yourself. ' ||
        'After a successful result end with the plain label Final Answer: and the ' ||
        'actual answer.' || CHR(10) ||
        'The original user question is {query}. Call ONE suitable SQL tool. ' ||
        'Its QUERY argument MUST be the original NATURAL LANGUAGE question, copied ' ||
        'verbatim, NEVER a SELECT statement or column list. ' ||
        'The tool generates SQL itself. ' ||
        'Product catalog -> POC_N3_PRODUCT_SQL; sales/purchase -> POC_N3_SALES_SQL. ' ||
        'Set ACTION RUNSQL for actual data, SHOWSQL for SQL writing only, EXPLAINSQL ' ||
        'for SQL explanation. If the actual tool returns error, report that error; do ' ||
        'not invent rows or retry the same bad input. ' ||
        'After a real result finish with Final Answer: followed by that actual result. ' ||
        'Answer the user in Korean. Only when the ACTUAL successful query returns no ' ||
        'matching rows, say: 조회 조건에 해당하는 데이터가 없습니다. 조건을 바꾸거나 질문을 구체화해 주세요. ' ||
        '요청하신 정보가 현재 허용된 조회 범위에 없을 수도 있습니다. COUNT=0 is a valid result: report 0. ' ||
        'A SQL/connection/tool ERROR is an error, not no data. ' ||
        'Never fabricate example rows after an error. ' ||
        'A NULL aggregate means no valid aggregate value, not automatically zero.',
      'tools' VALUE JSON_ARRAY('POC_N3_PRODUCT_SQL', 'POC_N3_SALES_SQL'),
      'enable_human_tool' VALUE 'false' FORMAT JSON
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'POC_N3_SQL_TASK',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.16 Task (문맥 전달 진단) 생성
-- POC_N3_HANDOFF_TASK
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'instruction' VALUE
        'Use PLAIN TEXT labels at the start of lines: Thought:, Action:, Action Input:, ' ||
        'Final Answer:. No Markdown, ** or code fences around labels, tool names or ' ||
        'arguments. Action Input is one valid JSON object. ' ||
        'Emit one action, then wait for the real observation. ' ||
        'Never write an Observation yourself. ' ||
        'After a successful result end with the plain label Final Answer: and the ' ||
        'actual answer.' || CHR(10) ||
        'Handoff-only test. The input includes the exact original business question. ' ||
        'Call POC_N3_READ_TOOL with only that exact question. ' ||
        'Return Final Answer: followed by the real status, context_id, revision and ' ||
        'canonical bindings observed. Do not call SQL or reconstruct missing state. ' ||
        'ERROR must remain ERROR.',
      'tools' VALUE JSON_ARRAY('POC_N3_READ_TOOL'),
      'enable_human_tool' VALUE 'false' FORMAT JSON,
      'input' VALUE 'POC_N3_STANDARD_TASK'
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'POC_N3_HANDOFF_TASK',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.17 Supervisor Agent (위임 담당) 생성
-- POC_N3_SUPERVISOR
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'profile_name' VALUE 'POC_N3_SUP_PROFILE',
      'supervisor' VALUE 'true' FORMAT JSON,
      'enable_human_tool' VALUE 'false' FORMAT JSON,
      'role' VALUE
        'Coordinate the workers using Oracle delegation. ' ||
        'Preserve the exact original question. ' ||
        'First delegate POC_N3_STANDARD / POC_N3_STANDARD_TASK. ' ||
        'After READY, delegate POC_N3_QUERY / POC_N3_CONTEXT_TASK to read the actual ' ||
        'stored context. After it succeeds, delegate POC_N3_QUERY / POC_N3_QUERY_TASK ' ||
        'for the real SQL Tool result. ' ||
        'Finally delegate POC_N3_REVIEW / POC_N3_REVIEW_TASK with the original question ' ||
        'and actual query output. Finish only after review. ' ||
        'A context ID is not a business result. ' ||
        'You do not call worker tools or write SQL yourself. ' ||
        'Preserve actual values, report errors, and never invent observations, human ' ||
        'replies or database facts.',
      'short_term_memory_length' VALUE 30
    );

  DBMS_CLOUD_AI_AGENT.CREATE_AGENT(
    agent_name => 'POC_N3_SUPERVISOR',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.18 Team (위임 비교) 생성
-- POC_N3_TEAM
-- ==========================================================

-- 위임 비교용이다. 전체 시험을 통과한 기본 Team은 07에서 생성한다.
BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TEAM(
    team_name  => 'POC_N3_TEAM',
    attributes => q'!
    {
      "process": "sequential",
      "supervisor_agent": "POC_N3_SUPERVISOR",
      "agents": [
        { "name": "POC_N3_STANDARD",  "task": "POC_N3_STANDARD_TASK" },
        { "name": "POC_N3_QUERY",     "task": "POC_N3_CONTEXT_TASK" },
        { "name": "POC_N3_QUERY",     "task": "POC_N3_QUERY_TASK" },
        { "name": "POC_N3_REVIEW",    "task": "POC_N3_REVIEW_TASK" }
      ],
      "long_term_memory_length": 1
    }
    !',
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.19 Team (SQL Tool 단독 진단) 생성
-- POC_N3_SQL_TEAM
-- ==========================================================

BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TEAM(
    team_name  => 'POC_N3_SQL_TEAM',
    attributes => q'!
    {
      "process": "sequential",
      "agents": [
        { "name": "POC_N3_QUERY",     "task": "POC_N3_SQL_TASK" }
      ],
      "long_term_memory_length": 1
    }
    !',
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.20 Team (문맥 전달 진단) 생성
-- POC_N3_HANDOFF_TEAM
-- ==========================================================

BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TEAM(
    team_name  => 'POC_N3_HANDOFF_TEAM',
    attributes => q'!
    {
      "process": "sequential",
      "supervisor_agent": "POC_N3_SUPERVISOR",
      "agents": [
        { "name": "POC_N3_STANDARD",  "task": "POC_N3_STANDARD_TASK" },
        { "name": "POC_N3_QUERY",     "task": "POC_N3_HANDOFF_TASK" }
      ],
      "long_term_memory_length": 1
    }
    !',
    status     => 'enabled'
  );
END;
/
```

## 07_sequential_diagnostic.sql

**6. Team (순차 실행) 생성**

`POC_N3_CHAIN_TEAM`의 `agents` 배열에서 두 번째와 세 번째 항목은 같은 Agent에 서로 다른 Task를 지정한다.

```sql
-- ==========================================================
-- 6. Team (기본 순차 실행) 생성
-- POC_N3_CHAIN_TEAM
-- ==========================================================

-- Agent 3개에 Task 4개를 연결한다. POC_N3_QUERY는 두 번 등록한다.
-- 최초 설치용이다. 기존 Team에 Task 수만 늘렸을 때 필요한 Scheduler 작업이
-- 생성되지 않았으므로 이미 설치한 환경에서는 이 파일을 다시 실행하지 않는다.
BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TEAM(
    team_name  => 'POC_N3_CHAIN_TEAM',
    attributes => q'!
    {
      "process": "sequential",
      "agents": [
        { "name": "POC_N3_STANDARD",  "task": "POC_N3_STANDARD_TASK" },
        { "name": "POC_N3_QUERY",     "task": "POC_N3_CONTEXT_TASK" },
        { "name": "POC_N3_QUERY",     "task": "POC_N3_QUERY_TASK" },
        { "name": "POC_N3_REVIEW",    "task": "POC_N3_REVIEW_TASK" }
      ],
      "long_term_memory_length": 1
    }
    !',
    status     => 'enabled'
  );
END;
/
```

## 04_set_session.sql

**7. Team (현재 세션에서 실행할 대상) 선택**

`POC_N3_CHAIN_TEAM`의 상태를 확인하고 필요할 때만 활성화한다. 기존 LAB에서 조회를 시작할 때 사용한다.

```sql
-- ==========================================================
-- 7. Team (현재 세션에서 실행할 대상) 선택
-- 04_set_session.sql
-- ==========================================================

-- 구현 검토 후 현재 DB 세션에서 Oracle Select AI Agent Team을 선택한다.
-- 검증된 고정 순서 Team을 선택한다. Supervisor Agent를 쓰는 비교용 Team은 미통과다.
-- 검증된 기본 SQL Tool 단독 Team 선택은 05_examples.sql / RUNBOOK.md를 참고한다.
-- 사용자 질문마다 별도 Gate/요청 ID 초기화 함수를 호출하지 않는다.
BEGIN
  DBMS_CLOUD_AI.SET_PROFILE('POC_N3_AGENT_PROFILE');
  -- 이미 활성화된 Team에 ENABLE_TEAM을 다시 호출하면 ORA-20053이 나므로 상태를 확인한다.
  FOR r IN (
    SELECT status
      FROM user_ai_agent_teams
     WHERE agent_team_name = 'POC_N3_CHAIN_TEAM'
  ) LOOP
    IF r.status <> 'ENABLED' THEN
      DBMS_CLOUD_AI_AGENT.ENABLE_TEAM(
        team_name => 'POC_N3_CHAIN_TEAM'
      );
    END IF;
  END LOOP;

  DBMS_CLOUD_AI_AGENT.SET_TEAM(
    team_name => 'POC_N3_CHAIN_TEAM'
  );
END;
/
SET LONG 200000
SET LONGCHUNKSIZE 200000

-- 필요하면 새 대화를 시작한다. 계속되는 사용자 확인은 같은 대화에서 답한다.
-- DECLARE
--   cid VARCHAR2(128);
-- BEGIN
--   cid := DBMS_CLOUD_AI.CREATE_CONVERSATION(
--     attributes => '{"title":"조회 POC","conversation_length":30}'
--   );
--   DBMS_CLOUD_AI.SET_CONVERSATION_ID(cid);
-- END;
-- /
```

## 05_examples.sql

**8. SELECT AI AGENT 실행 예시**

실행할 질문 한 문장의 주석을 해제한다. 마지막 두 블록은 진단용 Team을 선택하는 예다.

```sql
-- ==========================================================
-- 8. SELECT AI AGENT 실행 예시
-- 05_examples.sql
-- ==========================================================

-- @04_set_session.sql 실행 후 아래 질문을 한 문장씩 실행한다.
-- SELECT AI AGENT 자체가 사용자 진입점이다. 아래 예제는 자동으로 일괄 실행하지 않는다.

-- 1. 표준화 상품명 → 실제 상품 ID → 상품 기준정보.
-- SELECT AI AGENT 프로 메이플 배트의 상품 ID와 상품명과 정가를 조회해줘;

-- 2. 사전 조건과 메타정보를 활용하는 전체 판매 집계.
-- SELECT AI AGENT 미국 여자 고객이 구매한 야구용품의 매상 합계를 조회해줘;

-- 3. 모호한 실제 상품 후보. 응답에서 제시한 후보만 사용자가 선택한다.
-- SELECT AI AGENT Team shirt의 상품 ID와 상품명과 정가를 조회해줘;
-- 같은 conversation_id의 대기 실행에 실제 답변을 입력한다.
-- SELECT AI AGENT 41;
-- 위 41은 고정 정답이 아니다. 실제 응답에 있고 사용자가 원하는 후보일 때만 사용한다.

-- 4. 기본 SQL Tool SHOWSQL. 실행 이력의 실제 ACTION을 확인한다.
-- SELECT AI AGENT 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL만 작성해줘. 실행하지 말아줘;

-- 5. 기본 SQL Tool EXPLAINSQL. 실제 ACTION과 반환 설명을 확인한다.
-- SELECT AI AGENT 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL을 설명해줘. 실행하지 말아줘;

-- Team (SQL Tool 단독 진단)으로 전환한다.
-- BEGIN
--   DBMS_CLOUD_AI_AGENT.ENABLE_TEAM(
--     team_name => 'POC_N3_SQL_TEAM'
--   );
--   DBMS_CLOUD_AI_AGENT.SET_TEAM(
--     team_name => 'POC_N3_SQL_TEAM'
--   );
-- END;
-- /
-- SELECT AI AGENT 상품 ID 129의 상품 ID, 상품명, 정가를 조회해줘;

-- Team (Agent 간 SET_VARIABLE과 GET_VARIABLE 전달 진단)으로 전환한다.
-- BEGIN
--   DBMS_CLOUD_AI_AGENT.ENABLE_TEAM(
--     team_name => 'POC_N3_HANDOFF_TEAM'
--   );
--   DBMS_CLOUD_AI_AGENT.SET_TEAM(
--     team_name => 'POC_N3_HANDOFF_TEAM'
--   );
-- END;
-- /
-- SELECT AI AGENT 미국 여자 고객이 구매한 야구용품의 매상 합계를 조회해줘;
```

## 06_inspect.sql

**9. 실행 이력과 기준 SQL 확인**

Team 실행 ID로 Task와 Tool 이력을 조회한다. 마지막 두 쿼리로 상품 기준정보와 매출 합계를 독립적으로 확인한다.

```sql
-- ==========================================================
-- 9. 실행 이력과 기준 SQL 확인
-- 06_inspect.sql
-- ==========================================================

-- Oracle이 제공하는 실행 이력으로 실제 위임·도구·action·표준화 전달을 확인한다.
-- 자체 요청/승인 테이블이나 Gate의 성공 문자열을 검증 근거로 사용하지 않는다.
SET LONG 200000
SET LONGCHUNKSIZE 200000

SELECT team_exec_id, team_name, conversation_id, state, start_date, end_date
  FROM user_ai_agent_team_history
 WHERE team_name IN ('POC_N3_CHAIN_TEAM', 'POC_N3_TEAM', 'POC_N3_SQL_TEAM', 'POC_N3_HANDOFF_TEAM')
 ORDER BY start_date DESC
 FETCH FIRST 20 ROWS ONLY;

-- :team_exec_id는 위 실행에서 반환한 실제 ID로 바인딩한다.
SELECT task_order, agent_name, task_name, state, input, result
  FROM user_ai_agent_task_history
 WHERE team_exec_id = :team_exec_id
 ORDER BY task_order;

SELECT invocation_id, agent_name, task_name, tool_name, input, output, tool_output
  FROM user_ai_agent_tool_history
 WHERE team_exec_id = :team_exec_id
 ORDER BY invocation_id;

-- STANDARD_TOOL 또는 CONFIRM_TOOL의 실제 JSON과 READ_TOOL JSON의
-- context_id/revision/원문 및 전체 내용을 비교한다(native/tests/direct-agent.cjs 참고).
-- EXECUTE_TOOL의 실행 확인값과 REVIEW_TOOL의 native_sql_input/native_output_json을 대조한다.
-- 내부 RUN_TOOL 호출은 별도 SQL Tool 이력 행으로 기록되지 않을 수 있다.
-- 실제 ACTION과 자연어 QUERY, 확정값, 원시 결과 SHA-256을 확인한다.
-- 읽기에 성공했다는 사실만으로 SQL에 반영됐다고 판단하지 않는다.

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
```
