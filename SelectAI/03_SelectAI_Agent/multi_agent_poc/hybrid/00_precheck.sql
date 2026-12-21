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
