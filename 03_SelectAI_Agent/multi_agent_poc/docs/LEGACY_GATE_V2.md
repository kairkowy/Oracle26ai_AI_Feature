# 이전 Gate 방식 보존본

[현재 POC](../README.md)

루트의 00_profiles.sql, 01_state.sql, 01a_executions.sql, 02_api.sql, 03_gateway.sql, 03a_cancel.sql, 04_agents.sql과 기존 client.cjs/tests는 POC_V2_GATE를 진입점으로 사용한 이전 구현이다. 현재 SELECT AI AGENT의 실행 경로는 [hybrid](../hybrid/)다. 이전 설치 순서는 [legacy-gate-v2/install.sql](../legacy-gate-v2/install.sql)에 보존한다.

이전 구현의 데이터·SQL·시험 이력은 보존한다. 이미 배치된 POC_V2_* DB 객체도 변경하지 않는다. [이전 시험 결과](./VALIDATION_GATE_V2.md)를 현재 Oracle 기본 SQL Tool 방식의 통과 근거로 사용하지 않는다.

이전 Gate의 설치와 실행은 [기존 버전 문서](https://github.com/kairkowy/Oracle26ai_AI_Feature/tree/dd58e28e27a7293f3be0ee6199012150e06c86ad/SelectAI/03_SelectAI_Agent/multi_agent_poc)를 참고한다. 순차 Team의 [실행 가이드](./RUNBOOK.md)와 [SQL 소스](./NATIVE_SQL.md)를 별도로 제공한다.
