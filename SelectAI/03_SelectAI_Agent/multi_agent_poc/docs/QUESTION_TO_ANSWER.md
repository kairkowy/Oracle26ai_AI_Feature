# SELECT AI AGENT (질문에서 조회 결과까지)

[POC 소개](../README.md) · [구조와 역할](./ARCHITECTURE.md) · [평가 지표와 결과](./EVALUATION.md)

2026년 12월 18일 `POC_N3_CHAIN_TEAM`에서 실행한 질문이다.

```sql
SELECT AI AGENT 미국 여성 고객의 야구용품 매출액 합계를 전체 판매기간 기준으로 알려줘;
```

[![SELECT AI AGENT 질문부터 네 Task를 거쳐 최종 답변까지](../diagrams/question-flow.svg)](../diagrams/question-flow.svg)

## Task 01 (질문 표준화)

Agent `POC_N3_STANDARD` (표준화 담당)가 `POC_N3_STANDARD_TASK`를 수행한다. Tool `POC_N3_STANDARD_TOOL`이 표준화 사전에서 미국 → `United States of America`, 여성 → `F`, 야구용품 → `Baseball`을 찾는다. 매출액과 합계에 대한 힌트도 함께 읽는다. 원문과 표준화 결과는 `poc_standard_context`에 저장한다.

## Task 02 (저장한 문맥 확인)

Agent `POC_N3_QUERY` (조회 담당)가 `POC_N3_CONTEXT_TASK`를 수행한다. Tool `POC_N3_READ_TOOL`이 원문, `READY` 상태와 저장 시점의 확인값을 대조한다. 문맥 ID, revision, SHA-256을 포함한 읽기 확인값을 저장한다.

## Task 03 (매출 합계 조회)

같은 Agent `POC_N3_QUERY`가 `POC_N3_QUERY_TASK`를 수행한다. Tool `POC_N3_EXECUTE_TOOL`은 `P_ACTION=RUNSQL`을 받고 원문과 기준값을 `QUERY` (자연어 입력)에 포함한다. `DBMS_CLOUD_AI_AGENT.RUN_TOOL`로 SQL Tool `POC_N3_SALES_SQL`을 호출한다.

`RUNSQL` (SQL 생성·실행·결과 반환)이 끝나면 실제 입력·원시 출력·해시를 Oracle 실행 변수에 저장한다. 다음 Task에는 `NATIVE_SQL_OBSERVED` (결과 저장 완료)만 전달하도록 지시한다.

## Task 04 (실제 조회 결과 검토)

Agent `POC_N3_REVIEW` (검토 담당)가 `POC_N3_REVIEW_TASK`를 수행한다. Tool `POC_N3_REVIEW_TOOL`이 같은 실행의 원문과 SQL Tool 입력, 결과 해시를 대조하고 실제 행을 반환한다.

SQL Tool은 `[{"TOTAL_REVENUE":6063776.96}]`을 반환했고 최종 답변은 `6063776.96`이었다. [실행 기록](../native/tests/results/native-chain-20261218.json)에서 `revised-aggregate-rephrased`를 보면 문맥과 원시 결과의 해시, 반환 행, 최종 답변까지 확인할 수 있다. 독립 기준 SQL의 결과도 **6,063,776.96**이다. SH에는 통화 컬럼이 없다. USD는 POC 가정이므로 금액에 단위를 임의로 붙이지 않는다.

## SQL 작성·설명 요청

“SQL만 작성, 실행하지 말아줘”는 SHOWSQL, “SQL 설명, 실행하지 말아줘”는 EXPLAINSQL이다. 어댑터는 명시적 실행 금지 요청에 RUNSQL을 선택하면 거부한다. SHOWSQL 결과를 검토한 뒤 동일 SQL을 실행하는 승인 절차는 구현 범위에 포함하지 않는다.

## 검토와 오류의 의미

검토는 같은 원문·확정값과 실제 관찰 결과를 연결하는 검사다. RUNSQL이 실제 실행한 SQL 텍스트 전체를 조사하거나 SQL 의미의 완전성을 증명하는 기능은 아니다. 정확성 시험은 반환 행을 별도 기준 SQL과 비교한다.

실제 0행이면 조회 조건에 맞는 데이터가 없음을 알리고 “요청하신 정보가 현재 허용된 조회 범위에 없을 수도 있습니다”라고 안내하는 것이 정책이다. COUNT=0은 정상적인 0, SUM=NULL은 유효 집계값 없음, SQL/연결 오류는 오류로 구분한다. 현재 기본 구성에서 이 세 경우의 전체 Agent 회귀 시험은 남아 있다. 이전 단독 Tool 안내 시험 통과와 구분한다.
