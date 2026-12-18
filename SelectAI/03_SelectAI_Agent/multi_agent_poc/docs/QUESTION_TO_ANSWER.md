# 질문 하나가 답변이 되는 과정

[POC 소개](../README.md) · [구조와 역할](./ARCHITECTURE.md) · [평가 지표와 결과](./EVALUATION.md)

![처리 흐름](../diagrams/question-flow.svg)

2026년 12월 18일 실제로 실행한 질문은 “미국 여성 고객의 야구용품 매출액 합계를 전체 판매기간 기준으로 알려줘.”였다.

1. 사용자가 SELECT AI AGENT로 질문한다. 세션에 선택한 POC_N3_CHAIN_TEAM이 시작한다.
2. 표준화 Worker가 STANDARD_TOOL을 호출한다. 기존 사전에서 미국 → United States of America, 여성 → F, 야구용품 → Baseball을 찾고 매출액 지표와 데이터셋 메타정보를 읽는다. 원문을 바꾸지 않고 전체 JSON을 poc_standard_context에 저장한다.
3. 조회 Worker의 CONTEXT_TASK가 READ_TOOL을 호출한다. 원문과 READY 상태, 쓰기 시점의 확인값을 검증한다. 문맥 ID·revision·SHA-256을 포함하는 읽기 확인값을 저장하고 다음 Task에는 READY만 전달하도록 지시한다.
4. QUERY_TASK가 EXECUTE_TOOL(P_ACTION=RUNSQL)을 호출한다. 어댑터가 저장 문맥과 읽기 확인값을 대조하고 원문·확정 기준값·지표 안내를 자연어 QUERY로 구성한다. 모델이 국가명이나 성별 코드를 다시 적지 않는다.
5. 어댑터가 DBMS_CLOUD_AI_AGENT.RUN_TOOL로 SALES_SQL을 호출한다. 실제 인수는 TOOL_NAME, QUERY, ACTION이다. QUERY는 자연어이며 SELECT AI RUNSQL 문장이나 SQL문이 아니다. RUNSQL 내부에서 Oracle Select AI가 SQL 생성·실행·반환을 수행한다.
6. 어댑터는 실제 입력·원시 출력과 결과 SHA-256을 Oracle 실행 변수에 보존한다. 조회 Worker는 성공 시 `NATIVE_SQL_OBSERVED`만 전달하도록 지시받는다. REVIEW_TASK는 REVIEW_TOOL로 같은 실행의 문맥, 실제 SQL Tool 입력과 결과 해시를 대조하고 반환된 행으로 답한다. Task의 설명은 조회 근거로 사용하지 않는다.

SQL Tool은 `[{"TOTAL_REVENUE":6063776.96}]`을 반환했고 최종 답변은 `6063776.96`이었다. [실행 기록](../native/tests/results/native-chain-20261218.json)에서 `revised-aggregate-rephrased`를 보면 문맥과 원시 결과의 해시, 반환 행, 최종 답변까지 확인할 수 있다. 독립 기준 SQL의 결과도 **6,063,776.96**이다. SH에는 통화 컬럼이 없다. USD는 POC 가정이므로 금액에 단위를 임의로 붙이지 않는다.

## SQL 작성·설명 요청

“SQL만 작성, 실행하지 말아줘”는 SHOWSQL, “SQL 설명, 실행하지 말아줘”는 EXPLAINSQL이다. 어댑터는 명시적 실행 금지 요청에 RUNSQL을 선택하면 거부한다. SHOWSQL 결과를 검토한 뒤 동일 SQL을 실행하는 승인 절차는 구현 범위에 포함하지 않는다.

## 검토와 오류의 의미

검토는 같은 원문·확정값과 실제 관찰 결과를 연결하는 검사다. RUNSQL이 실제 실행한 SQL 텍스트 전체를 조사하거나 SQL 의미의 완전성을 증명하는 기능은 아니다. 정확성 시험은 반환 행을 별도 기준 SQL과 비교한다.

실제 0행이면 조회 조건에 맞는 데이터가 없음을 알리고 “요청하신 정보가 현재 허용된 조회 범위에 없을 수도 있습니다”라고 안내하는 것이 정책이다. COUNT=0은 정상적인 0, SUM=NULL은 유효 집계값 없음, SQL/연결 오류는 오류로 구분한다. 현재 기본 구성에서 이 세 경우의 전체 Agent 회귀 시험은 남아 있다. 이전 단독 Tool 안내 시험 통과와 구분한다.
