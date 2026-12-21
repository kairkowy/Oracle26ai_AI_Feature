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
