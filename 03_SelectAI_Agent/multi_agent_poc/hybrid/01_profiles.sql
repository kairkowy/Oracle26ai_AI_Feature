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
