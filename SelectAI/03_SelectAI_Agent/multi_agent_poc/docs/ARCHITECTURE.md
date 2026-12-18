# Oracle Select AI Agent 구조와 역할

[POC 소개](../README.md) · [질문 처리](./QUESTION_TO_ANSWER.md) · [평가 지표와 결과](./EVALUATION.md)

![전체 구조](../diagrams/architecture.svg)

## Team, Agent, Task, Tool의 관계

| Oracle Select AI Agent 용어 | 생성 API | 이 POC의 예 |
|---|---|---|
| Team (실행 단위) | `DBMS_CLOUD_AI_AGENT.CREATE_TEAM` | `POC_N3_CHAIN_TEAM`에 Agent와 Task의 실행 순서를 등록한다. |
| Agent (수행 주체) | `DBMS_CLOUD_AI_AGENT.CREATE_AGENT` | `POC_N3_QUERY`에 `role` (역할)과 `profile_name` (모델 설정)을 지정한다. |
| Task (업무) | `DBMS_CLOUD_AI_AGENT.CREATE_TASK` | `POC_N3_CONTEXT_TASK`의 `instruction` (수행 지침)과 `tools` (사용 가능한 도구)를 지정한다. |
| Tool (사용 도구) | `DBMS_CLOUD_AI_AGENT.CREATE_TOOL` | `POC_N3_READ_TOOL`은 저장 문맥을 읽고 `POC_N3_SALES_SQL`은 판매 이력을 조회한다. |

Team의 `agents`에는 Agent와 Task를 한 쌍씩 등록한다. 같은 Agent에 서로 다른 Task를 지정할 수 있다. [Oracle 패키지 문서](https://docs.oracle.com/en-us/iaas/autonomous-database-serverless/doc/dbms-cloud-ai-agent-package.html)와 [이 POC의 Team 정의](./NATIVE_SQL.md#07_sequential_diagnosticsql)를 함께 보면 실행 순서를 확인할 수 있다.

| 순서 | Agent (수행 주체) | Task (업무) | Tool (사용 도구) |
|---|---|---|---|
| 01 | `POC_N3_STANDARD` (표준화 담당) | `POC_N3_STANDARD_TASK` (질문 표준화) | `POC_N3_STANDARD_TOOL` |
| 02 | `POC_N3_QUERY` (조회 담당) | `POC_N3_CONTEXT_TASK` (저장한 문맥 확인) | `POC_N3_READ_TOOL` |
| 03 | `POC_N3_QUERY` (조회 담당) | `POC_N3_QUERY_TASK` (데이터 조회) | `POC_N3_EXECUTE_TOOL` |
| 04 | `POC_N3_REVIEW` (검토 담당) | `POC_N3_REVIEW_TASK` (실제 결과 검토) | `POC_N3_REVIEW_TOOL` |

두 번째 Task부터 `input` (선행 Task의 출력)에 직전 Task 이름을 지정한다. `POC_N3_STANDARD_TASK`와 `POC_N3_CONTEXT_TASK`는 `READY`, `POC_N3_QUERY_TASK`는 `NATIVE_SQL_OBSERVED`를 반환하도록 지시한다. 실제 문맥과 SQL Tool 결과는 Oracle 실행 변수에 저장한다.

```sql
-- ==========================================================
-- Team (실행 단위) 구성 예시
-- POC_N3_QUERY가 서로 다른 Task 두 개를 수행한다.
-- 최초 설치용이므로 이미 존재하는 Team에 다시 실행하지 않는다.
-- ==========================================================
BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TEAM(
    team_name  => 'POC_N3_CHAIN_TEAM',
    attributes => q'!
    {
      "process": "sequential",
      "agents": [
        { "name": "POC_N3_STANDARD", "task": "POC_N3_STANDARD_TASK" },
        { "name": "POC_N3_QUERY",    "task": "POC_N3_CONTEXT_TASK" },
        { "name": "POC_N3_QUERY",    "task": "POC_N3_QUERY_TASK" },
        { "name": "POC_N3_REVIEW",   "task": "POC_N3_REVIEW_TASK" }
      ],
      "long_term_memory_length": 1
    }
    !',
    status     => 'enabled'
  );
END;
/
```

## SQL Tool 연결

`POC_N3_EXECUTE_TOOL`은 모델에서 `P_ACTION` (처리 방식) 하나만 받는다. 이 Tool에 연결한 PL/SQL 함수는 `GET_VARIABLE`로 원문·확정값과 문맥 읽기 확인값을 검증하고 `QUERY` (자연어 입력)를 구성한다. `DBMS_CLOUD_AI_AGENT.RUN_TOOL`로 `POC_N3_PRODUCT_SQL` 또는 `POC_N3_SALES_SQL`을 호출한다. 둘 다 `CREATE_TOOL`에서 `tool_type`을 `SQL`로 지정해 등록한 Oracle 기본 SQL Tool이다.

`ACTION` (처리 방식)은 `RUNSQL` (SQL 생성·실행·결과 반환), `SHOWSQL` (SQL 작성), `EXPLAINSQL` (SQL 설명) 중에서 선택한다. 사용자 정의 함수는 SQL을 생성하거나 실행하지 않는다. 실행 순서는 Oracle Team, SQL 처리는 Oracle Select AI가 맡는다. SHOWSQL을 RUNSQL 앞에 강제하는 Task는 없다.

## 표준화와 결과 전달

`POC_N3_STANDARD_TOOL`은 기존 사전·메타정보 전체 JSON을 Oracle state_variables에 저장하고 ID·revision·SHA-256 확인값을 반환한다. `POC_N3_READ_TOOL`은 전체 JSON을 읽고 동일 문맥을 읽었다는 확인값을 저장한다. `POC_N3_EXECUTE_TOOL`은 확인값을 대조한 후 원문과 확정값을 실제 SQL Tool QUERY에 넣는다. 따라서 Agent의 요약문에 기준값이 빠져도 SQL Tool은 확정된 값을 입력으로 받는다.

어댑터는 실제 Oracle RUN_TOOL 입력·원시 출력·결과 해시를 실행 변수에 저장한다. 같은 문맥과 action의 반복 호출은 검사를 다시 거친 뒤 저장한 결과를 재사용한다. `POC_N3_REVIEW_TOOL`은 저장된 원문과 기준값에서 재구성한 자연어 QUERY, 지정 Tool, action, 결과 해시 및 응답 형식을 검사한다. Oracle이 내부에서 생성한 SQL의 필터와 집계 의미는 별도 기준 SQL과 결과를 대조해 평가한다.

내부 RUN_TOOL 호출은 LAB에서 별도 SQL Tool 이력 행으로 나타나지 않았다. `POC_N3_EXECUTE_TOOL` 확인값과 `POC_N3_REVIEW_TOOL`의 native_sql_input/native_output_json을 대조하고 원시 출력 해시를 외부 시험에서 재계산한다. 이 증거를 직접 SQL Tool 이력 행처럼 표시하지 않는다.

## 세 가지 검증 범위

| 확인할 내용 | 확인할 근거 |
|---|---|
| 같은 질문에 같은 SQL을 생성하는가 | 동일한 표준화 입력으로 SQL Tool을 반복 호출해 `SHOWSQL`의 SQL 원문을 비교한다. |
| 표현이 바뀌어도 같은 업무 조건을 적용하는가 | 표준화된 값과 지표를 확인하고 각 SQL의 조인·조건·집계와 기준 SQL의 반환 행을 대조한다. |
| 사용자에게 정확한 답이 전달되는가 | `SELECT AI AGENT`에서 `RUNSQL`이 반환한 행과 사용자에게 전달된 최종 문장을 각각 확인한다. |

실행계획과 결과의 재사용, 새 실행 이력 유무는 DB 동작을 살펴보는 자료다. 이력 유무로 SQL 생성 품질을 판정하지 않는다. 실제 생성 원문을 얻지 못하면 SQL 원문 비교에서 제외한다.

## 비교 구성과 검증 범위

- `POC_N3_CHAIN_TEAM` (기본 조회)은 등록한 네 Task를 순서대로 실행한다.
- `POC_N3_TEAM` (위임 비교)은 Supervisor Agent (위임 담당)인 `POC_N3_SUPERVISOR`가 세 Agent에 업무를 할당한다. 위임 누락과 반복, 형식 오류로 전체 시험을 통과하지 못했다.
- `POC_N3_SQL_TEAM` (SQL Tool 단독 진단)은 SQL Tool 동작을, `POC_N3_HANDOFF_TEAM` (문맥 전달 진단)은 Supervisor Agent를 거치는 상태 전달을 확인한다.

상품 후보가 여러 개이면 Human Tool (사용자 선택 요청)로 실제 후보를 제시하도록 설정했다. `POC_N3_CONFIRM_TOOL`은 선택한 ID가 제시된 후보에 포함되는지 확인한다. 사람이 응답한 뒤 같은 대화에서 재개하는 과정은 아직 검증하지 않았다.
