# Oracle Select AI Agent 구조와 역할

[고객 구현 가이드](./IMPLEMENTATION_GUIDE.md) · [POC 소개](../README.md) · [질문 처리 흐름](./QUESTION_TO_ANSWER.md) · [실행 SQL](./NATIVE_SQL.md)

[![Hybrid Team 객체와 호출 관계](../diagrams/architecture.svg)](../diagrams/architecture.svg)

## 1. Team (실행 단위)과 Task (업무)

`POC_H3_CHAIN_TEAM`은 `process = sequential`로 실행한다. Agent (수행 주체)는 한 Task씩 맡는다. Task에 등록한 Tool은 해당 Agent가 사용할 수 있는 기능이다. 실제 호출 여부와 순서는 실행 이력에서 확인한다.

| Agent | Task | Tool (도구) | PL/SQL 함수 |
|---|---|---|---|
| `POC_H3_STANDARD` (표준화) | `POC_H3_STANDARD_TASK` | `POC_H3_STANDARD_TOOL` | `POC_H3_STANDARD_FN` |
| 같은 Agent에서 상품이 모호한 경우 | 같은 Task | Human Tool과 `POC_H3_CONFIRM_TOOL` | `POC_H3_CONFIRM_FN` |
| `POC_H3_QUERY` (조회) | `POC_H3_QUERY_TASK` | `POC_H3_EXECUTE_TOOL` | `POC_H3_EXEC_FN` |
| `POC_H3_REVIEW` (검토) | `POC_H3_REVIEW_TASK` | `POC_H3_REVIEW_TOOL` | `POC_H3_REVIEW_FN` |

## 2. 원문을 가져오는 방법

`POC_H3_STANDARD_TOOL`과 `POC_H3_REVIEW_TOOL`은 `P_QUESTION`에 고정값 `CURRENT`를 받는다. `POC_H3_CTX.active_request`는 `DBMS_CLOUD_AI.GET_CONVERSATION_ID()`로 현재 대화를 확인한다. `USER_AI_AGENT_TEAM_HISTORY`와 `USER_AI_AGENT_TASK_HISTORY`에서 이 대화와 Team에 속하고 지정한 Agent와 Task가 실행 중인 행을 한 건으로 좁힌다. 같은 `TEAM_EXEC_ID`를 가진 첫 Task의 `INPUT`이 원문이다.

질문이 없거나 동시에 일치하는 실행이 둘 이상이면 오류로 중단한다. 검토할 때에는 표준화 시점에 저장한 `poc_h3_request_exec`와 현재 실행 ID도 대조한다. `CURRENT`는 이 POC의 PL/SQL 함수에서 정한 값이다. Oracle의 Task 지침에서 사용자 입력을 나타내는 `{query}`와 구분한다. [Oracle의 Task와 실행 변수 설명](https://docs.oracle.com/en-us/iaas/autonomous-database-serverless/doc/dbms-cloud-ai-agent-package.html)을 참고한다.

## 3. 조회 Task 안에서 RUN_TOOL을 호출하는 이유

`SELECT AI AGENT`가 현재 Team을 시작한다. 사용자가 `RUN_TEAM`이나 `RUN_TOOL`을 한 번 더 실행할 필요는 없다. Hybrid에서는 Agent에게 처리 방식인 `P_ACTION`만 맡긴다. Function Tool (사용자 정의 함수 도구)이 원문과 확정값을 읽어 SQL Tool의 입력을 직접 구성한다. LLM이 앞 단계의 기준값을 다시 옮길 때 생길 수 있는 누락을 줄이기 위해서다.

```sql
-- ==========================================================
-- 2.1 패키지 내부의 SQL Tool 호출 부분
-- POC_H3_CTX.execute_sql
-- ==========================================================
input_json.put('TOOL_NAME', toolname);
input_json.put('QUERY', query_string);
input_json.put('ACTION', act);
native_output := DBMS_CLOUD_AI_AGENT.RUN_TOOL(
  tool_name => toolname,
  input     => input_json.to_clob()
);
```

`QUERY`는 원문과 기준값을 포함한 자연어 요청이다. `ACTION`에 `RUNSQL`을 지정하면 SQL 생성과 실행, 결과 반환이 한 번의 SQL Tool 호출에서 이뤄진다. `SHOWSQL`은 생성문 비교 시험에서 따로 호출했다. `EXPLAINSQL`은 설명 요청에 사용한다. 명시적 실행 금지 표현을 보조 검사하지만 모든 표현을 판별할 수는 없다.

| SQL Tool | 공유 Profile | 조회 범위 |
|---|---|---|
| `POC_H3_PRODUCT_SQL` | `POC_N3_PRODUCT_PROFILE` | 상품 기준정보 |
| `POC_H3_SALES_SQL` | `POC_N3_SALES_PROFILE` | 판매·상품·고객·국가·기간 |

Agent의 공유 Profile은 `POC_N3_AGENT_PROFILE`이다. 세 Profile은 기존 LAB 설정을 재사용한다.

## 4. 실행 문맥과 정답을 확인하는 방법

`POC_H3_CTX`는 `SET_VARIABLE`과 `GET_VARIABLE`로 같은 실행의 문맥을 공유한다. 조회 함수가 문맥 ID, 버전, 길이와 해시를 대조한다. 검토 함수는 같은 문맥에서 재구성한 `QUERY`, Tool 이름, `ACTION`, 원시 결과와 해시를 확인하고 표시 문자열 `answer_text`를 만든다. Agent는 이 값을 그대로 답하도록 지시받는다.

해시는 실행 중 입력과 결과가 달라졌는지 확인한다. 업무 의미는 [생성 SQL과 독립 기준 SQL 비교](./EVALUATION.md)로, 최종 응답은 [실제 사용자 질문 시험](./VALIDATION.md)으로 확인한다. 검사 프로그램은 시험 도구이며 사용자 응답을 가로채거나 수정하지 않는다.

## 판매 지표를 확인하는 위치

별도 Agent나 Task를 추가하지 않았다. `POC_H3_STANDARD_TOOL`로 지표를 확정하고 `POC_H3_EXECUTE_TOOL`이 SQL Tool로 전달한다. `POC_H3_REVIEW_TOOL`에서 해당 대화의 `RUNSQL`로 생성된 SQL을 찾아 지원하는 단일 지표와 상품 순위 조건을 대조한다. [전체 구현 과정과 적용 범위](./IMPLEMENTATION_GUIDE.md)
