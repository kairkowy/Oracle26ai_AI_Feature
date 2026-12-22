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
