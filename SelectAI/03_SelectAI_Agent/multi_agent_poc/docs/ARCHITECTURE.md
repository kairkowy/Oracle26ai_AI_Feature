# Oracle Select AI Agent 구조와 역할

[POC 소개](../README.md) · [질문 처리](./QUESTION_TO_ANSWER.md) · [평가 지표와 결과](./EVALUATION.md)

![전체 구조](../diagrams/architecture.svg)

## 사용자 진입과 Oracle 기능

사용자는 SQL 클라이언트에서 SELECT AI AGENT 사용자 질문으로 실행한다. 세션의 SET_TEAM은 POC_N3_CHAIN_TEAM을 선택한다. Oracle sequential Team이 고유 Worker 3개, Task 4개를 실행한다. 외부 프로그램이 단계마다 RUN_TEAM을 반복 호출하지 않는다.

| 순서 | Agent | Task | Tool |
|---|---|---|---|
| 1. 사전 조회 | POC_N3_STANDARD | POC_N3_STANDARD_TASK | STANDARD_TOOL, 필요 시 CONFIRM_TOOL |
| 2. 문맥 읽기 | POC_N3_QUERY | POC_N3_CONTEXT_TASK | READ_TOOL |
| 3. 조회 요청 | POC_N3_QUERY | POC_N3_QUERY_TASK | EXECUTE_TOOL |
| 4. 실제 결과 확인 | POC_N3_REVIEW | POC_N3_REVIEW_TASK | REVIEW_TOOL |

표의 Tool 이름은 POC_N3_ 접두어를 생략했다. 두 번째 Task부터 `input`에 바로 앞 Task 이름을 지정한다. 표준화와 문맥 읽기는 성공 시 `READY`, 조회는 `NATIVE_SQL_OBSERVED`만 반환하도록 지시한다. 다음 Worker가 기준값이나 결과를 다시 작성할 필요가 없도록 Oracle 실행 변수에 원문과 Tool 결과를 저장한다.

## SQL Tool 연결

EXECUTE_TOOL은 사용자 정의 PL/SQL 어댑터다. 모델에게 받는 값은 P_ACTION 하나다. 어댑터는 GET_VARIABLE로 원문·확정값과 문맥 읽기 확인값을 검증하고 자연어 QUERY를 구성한다. DBMS_CLOUD_AI_AGENT.RUN_TOOL로 POC_N3_PRODUCT_SQL 또는 POC_N3_SALES_SQL을 호출한다. 이 두 Tool은 CREATE_TOOL(tool_type=SQL)로 등록한 Oracle 기본 SQL Tool이다.

RUNSQL이 SQL 생성·실행·결과 반환을 담당한다. SHOWSQL은 SQL 작성, EXPLAINSQL은 SQL 설명을 담당한다. 사용자 정의 함수는 SQL을 생성하거나 실행하지 않는다. 실행 순서는 Oracle Team, SQL 처리는 Oracle Select AI가 맡는다. SHOWSQL을 RUNSQL 앞에 강제하는 Task는 없다.

## 표준화와 결과 전달

STANDARD_TOOL은 기존 사전·메타정보 전체 JSON을 Oracle state_variables에 저장하고 ID·revision·SHA-256 확인값을 반환한다. READ_TOOL은 전체 JSON을 읽고 동일 문맥을 읽었다는 확인값을 저장한다. EXECUTE_TOOL은 확인값을 대조한 후 원문과 확정값을 실제 SQL Tool QUERY에 넣는다. 따라서 Worker의 요약문 누락이 SQL 입력에서 기준값을 제거하지 않는다.

어댑터는 실제 Oracle RUN_TOOL 입력·원시 출력·결과 해시를 실행 변수에 저장한다. 같은 문맥과 action의 반복 호출은 검사를 다시 거친 뒤 저장한 결과를 재사용한다. REVIEW_TOOL은 저장된 원문과 기준값에서 재구성한 자연어 QUERY, 지정 Tool, action, 결과 해시 및 응답 형식을 검사한다. Oracle이 내부에서 생성한 SQL의 필터와 집계 의미는 별도 기준 SQL과 결과를 대조해 평가한다.

내부 RUN_TOOL 호출은 LAB에서 별도 SQL Tool 이력 행으로 나타나지 않았다. EXECUTE_TOOL 확인값과 REVIEW_TOOL의 native_sql_input/native_output_json을 대조하고 원시 출력 해시를 외부 시험에서 재계산한다. 이 증거를 직접 SQL Tool 이력 행처럼 표시하지 않는다.

## 세 가지 검증 범위

| 확인할 내용 | 확인할 근거 |
|---|---|
| 같은 질문에 같은 SQL을 생성하는가 | 동일한 표준화 입력으로 SQL Tool을 반복 호출해 `SHOWSQL`의 SQL 원문을 비교한다. |
| 표현이 바뀌어도 같은 업무 조건을 적용하는가 | 표준화된 값과 지표를 확인하고 각 SQL의 조인·조건·집계와 기준 SQL의 반환 행을 대조한다. |
| 사용자에게 정확한 답이 전달되는가 | `SELECT AI AGENT`에서 `RUNSQL`이 반환한 행과 사용자에게 전달된 최종 문장을 각각 확인한다. |

실행계획과 결과의 재사용, 새 실행 이력 유무는 DB 동작을 살펴보는 자료다. 이력 유무로 SQL 생성 품질을 판정하지 않는다. 실제 생성 원문을 얻지 못하면 SQL 원문 비교에서 제외한다.

## 비교 Team과 미검증 범위

POC_N3_TEAM은 Supervisor 1개와 같은 Worker 3개를 연결한 비교 구성이다. Granite에서 위임 누락·반복·형식 오류로 전체 흐름을 통과하지 못했다. 기본 순차 Team의 성공을 Supervisor 성공으로 보고하지 않는다. POC_N3_SQL_TEAM은 기본 SQL Tool 단독 진단, POC_N3_HANDOFF_TEAM은 Supervisor 경계의 상태 전달 진단용이다.

“사용자 질문/실제 후보 선택”은 사용자와 SQL 클라이언트의 동작이며 별도 Oracle 객체 이름이 아니다. 모호한 상품에는 Oracle Human Tool을 사용하도록 구성했다. CONFIRM_TOOL은 실제 제시 후보 ID만 허용하지만 사람이 답했는지 인증하지 않는다. Human 대기·동일 대화 답변·재개는 미검증이다.
