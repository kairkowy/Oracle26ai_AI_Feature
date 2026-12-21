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
