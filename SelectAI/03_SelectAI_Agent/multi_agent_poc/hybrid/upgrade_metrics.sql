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
