# Oracle Select AI Agent로 업무 조회 서비스를 구현하는 방법

[POC 소개](../README.md) · [실행 가이드](./RUNBOOK.md) · [실행 스크립트](./NATIVE_SQL.md) · [검증 기록](./VALIDATION.md)

판매 이력 조회를 예로 들어 업무 용어를 DB의 컬럼과 연결하고, Oracle Select AI Agent가 생성한 SQL과 답변을 검증한다. 업무 데이터는 조회만 하며 DML은 다루지 않는다.

> **2021년에 가장 많이 판매된 상품 5개는?**

이 질문에 답하려면 판매 수량과 매출액을 구분해야 한다. LAB에서 두 기준으로 각각 상위 5개 상품을 구했더니 겹치는 상품이 없었다. “많이 판매된”을 어떤 열에 연결할지가 답을 결정한다.

질문에 특정 상품명이 들어 있으면 [상품 한글명·동의어 검색](./PRODUCT_SYNONYM_GUIDE.md)으로 상품 ID를 먼저 확인한다. 상품이 정해지면 같은 Team에서 지표를 선택하고 조회 결과를 검토한다.

## 1. 업무 담당자와 정답의 기준을 정한다

조직별로 실제 사용하는 질문을 수집한다. 예를 들어 “미국 여자 고객의 야구용품 매상 총액”과 “USA 여성 고객의 Baseball 매출 합계”를 같은 뜻으로 볼 수 있는지 확인한다. [다섯 가지 질문과 표준화 사전](../reference_data/README.md)처럼 표현을 달리하고 조회 조건과 계산 기준은 고정한다.

실제 업무에서 자주 묻는 질문 하나를 고른다. 아래 표를 기준으로 업무 담당자와 집계 단위, 동점 처리, 예외 조건을 정한 뒤 비교용 SQL을 작성한다.

| 결정할 항목 | 판매 이력 POC의 기준 | 적용할 업무에서 확인할 사항 |
|---|---|---|
| 질문의 범위 | 판매 실적이 있는 상품 | 주문, 출고, 결제 중 어느 시점의 실적인가 |
| 지표와 집계 | “많이 팔린”은 `SUM(QUANTITY_SOLD)`, “매출액 상위”는 `SUM(AMOUNT_SOLD)` | 취소와 반품을 빼야 하는가 |
| 한 행의 기준 | 상품 ID별로 합산하고 상품명을 함께 표시 | 이름이 같아도 다른 상품인가 |
| 기간 | 2021년 1월 1일 이상, 2022년 1월 1일 미만 | 달력 연도와 회계 연도 중 어느 기준인가 |
| 정렬과 개수 | 지표 내림차순, 같은 값은 상품 ID 오름차순, 5개 | 동점을 모두 포함할 것인가 |
| 단위와 예외 | 통화 열이 없어 금액에 통화를 붙이지 않는다 | 단위와 환산 기준을 어디에서 읽을 수 있는가 |

“인기 상품 5개”처럼 지표가 모호하면 표준화 함수는 `RANK_METRIC_CLARIFICATION_REQUIRED`를 반환한다. 이때 화면에 “판매 수량과 매출액 중 어떤 기준으로 정렬할까요?”라고 표시한다. 선택한 기준을 질문에 포함해 다시 요청한다. 상품 후보를 고르는 Human Tool은 상품 ID를 확정할 때 사용한다.

## 2. Oracle 객체와 직접 구현할 부분을 연결한다

[![Oracle Team과 세 Agent, Task, Tool의 연결 구조](../diagrams/architecture.svg)](./ARCHITECTURE.md)

사용자의 진입점은 `SELECT AI AGENT`다. 이 POC의 Team (실행 단위) `POC_H3_CHAIN_TEAM`은 세 Task (작업)를 순차 실행한다. 한 Agent (수행 주체)가 한 Task를 맡는다.

| Agent와 Task | Tool (도구) | 구현할 업무 규칙 |
|---|---|---|
| `POC_H3_STANDARD` · `POC_H3_STANDARD_TASK` | `POC_H3_STANDARD_TOOL` | 최초 질문을 읽고 사전과 메타정보에서 조건값과 지표를 확인한다. 상품 후보가 여럿이면 사용자 선택 뒤 `POC_H3_CONFIRM_TOOL`로 확인한다. |
| `POC_H3_QUERY` · `POC_H3_QUERY_TASK` | `POC_H3_EXECUTE_TOOL` | 저장한 원문과 조건으로 자연어 `QUERY`를 구성한다. 상품 조회에는 `POC_H3_PRODUCT_SQL`, 판매 조회에는 `POC_H3_SALES_SQL`을 선택한다. |
| `POC_H3_REVIEW` · `POC_H3_REVIEW_TASK` | `POC_H3_REVIEW_TOOL` | 요청과 조회 결과를 대조하고, 지원하는 단일 지표 질문은 해당 실행의 SQL까지 검사한 뒤 `answer_text`를 돌려준다. |

[등록 스크립트](./NATIVE_SQL.md#03_agentssql)에서 `DBMS_CLOUD_AI_AGENT.CREATE_TOOL`로 Function Tool (PL/SQL 함수)과 SQL Tool을 등록한다. 조회 함수는 `DBMS_CLOUD_AI_AGENT.RUN_TOOL`로 선택한 SQL Tool을 한 번 호출한다. `ACTION`에는 `RUNSQL`을 넣고 `QUERY`에는 원문과 표준화 결과를 전달한다. 사용자가 `RUN_TEAM`이나 `RUN_TOOL`을 별도로 실행할 필요는 없다.

이 구성에서 `RUNSQL`은 SQL 생성과 실행을 담당한다. `SHOWSQL`과 `EXPLAINSQL`은 따로 요청하는 작업이다. 검토는 `RUNSQL`이 반환된 뒤 진행하므로 DB 접근 권한과 조회 허용 범위는 실행 전에 별도로 제한해야 한다.

## 3. 사전과 메타정보를 나누어 관리한다

| 필요한 정보 | 이 POC의 출처 | 적용 예 |
|---|---|---|
| 조건값 | `POC_STD_ALIAS`, `POC_STD_VALUE` | 미국 → `United States of America`, 여성 → `F` |
| 질문 표현 | `POC_QUESTION_TERM` | 많이 판매된, 많이 팔린, 판매 개수 → `quantity` / 매출액, 판매 대금 → `revenue` |
| 지표의 실제 열과 집계 | `POC_AI_FIELD` | `quantity` → `S.QUANTITY_SOLD`, 기본 `SUM`, 허용 집계 중 하나인 `AVG` |
| 데이터셋과 조인 | `POC_AI_DATASET`, `POC_AI_DATASET_FIELD`, `POC_AI_JOIN` | 상품 ID로 `SALES`와 `PRODUCTS` 연결 |

```sql
-- ==========================================================
-- 사전 표현과 실제 지표가 어떻게 연결되는지 확인
-- ==========================================================
SELECT t.term_text, t.target_key, f.sql_expression,
       f.default_agg, f.allowed_aggs
  FROM poc_question_term t
  JOIN poc_ai_field f ON f.field_key = t.target_key
 WHERE t.term_kind = 'FIELD'
   AND t.term_text IN ('많이 판매된', '많이 팔린', '판매 개수', '매출액', '판매 대금')
 ORDER BY t.term_text;
```

업무 표현은 사전에 추가한다. 같은 표현이 다른 지표로 등록돼 있으면 [설치문](../hybrid/01a_metric_terms.sql)이 중단된다. 공용 사전이므로 다른 업무에서 쓰는 뜻도 확인한다. 별칭 테이블을 판매 행에 직접 조인하면 여러 별칭 때문에 판매액을 중복 합산할 수 있다.

실제 컬럼명이나 집계 규칙이 예제와 다르면 `POC_AI_FIELD`, `POC_H3_CTX.metric_plan`의 허용 목록, `metric_error`의 검사 조건을 함께 조정한다. Profile의 조회 범위와 기준 SQL에도 같은 규칙을 적용한다. [사전 설계 시 주의사항](./STANDARDIZATION_GUIDE.md)

### 지표와 조회 조건을 따로 확인한다

`SUM(AMOUNT_SOLD)`가 맞아도 `Baseball`을 하위 분류인 `PROD_SUBCATEGORY`에 적용하면 조회 결과가 달라진다. `metric_check = MATCH`는 지표 검사 결과다. 모든 필터가 맞다는 보장은 없다.

1. “야구용품”과 “Baseball”을 같은 `category` 값으로 연결한다.
2. [상품 Annotation](../reference_data/05_product_annotations.sql)에 상품군과 하위 분류의 열과 의미를 구분해 적는다.
3. [점검 SQL](../reference_data/06_check.sql)로 `POC_AI_FIELD`의 열 정의와 원천의 실제 상품군을 대조한다. 생성 SQL이 `PROD_CATEGORY`를 사용했는지와 기준 금액도 확인한다.

이 실습의 `expressions` 시험은 다섯 질문의 필터를 별도로 검사한다. 운영에서 잘못된 필터를 차단해야 한다면 검토 단계에서 지원하는 조건별로 원천 열과 값까지 대조하고, 검증할 수 없는 질문은 사용자에게 확인한다.

### 상품 이름이 포함된 질문의 처리

“2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은?”은 특정 상품의 합계를 묻는다. “가장 많이 판매된 상품 5개”는 모든 상품의 순위를 묻는다. 두 질문에서 상품 ID의 역할이 다르다.

| 질문 유형 | 표준화 결과 | 조회 기준 |
|---|---|---|
| 동의어로 한 상품 지정 | `confirmed_product_id = 129` | 상품 129로 범위를 제한한다. |
| 여러 상품이 공유하는 이름만 지정 | `NEEDS_CLARIFICATION` | 사용자가 후보를 고를 때까지 조회를 보류한다. |
| 전체 상품의 순위 | `metric_plan.group_by = PROD_ID` | 특정 상품으로 제한하지 않고 ID별로 합산한다. |

상품 72개의 표준명 72개와 동의어 72개를 사전에서 확인해 재사용했다. [기존 상품 사전과의 대응 관계](./PRODUCT_SYNONYM_GUIDE.md#5-기존-상품-사전을-연결한다)

## 4. 표준화 결과를 다음 Task에 전달한다

표준화 Tool은 `CURRENT`를 받아 현재 대화와 Team 실행에 속한 첫 Task의 `INPUT`을 읽는다. `POC_H3_CTX.standardize`가 만든 문맥을 `DBMS_CLOUD_AI_AGENT.SET_VARIABLE`로 보관하고 조회 Tool이 `GET_VARIABLE`로 읽는다. 이 질문의 `metric_plan` (지표와 순위 기준)은 다음과 같다.

```json
{
  "metric": "quantity",
  "column": "QUANTITY_SOLD",
  "aggregate": "SUM",
  "group_by": "PROD_ID",
  "direction": "DESC",
  "top_n": 5,
  "tie_breaker": "PROD_ID ASC"
}
```

`metric_plan`은 POC에서 직접 설계한 JSON이다. 원문에 있는 연도와 사전에서 얻은 `question_hints`도 함께 전달한다. `POC_H3_CTX.native_query`는 SQL Tool이 상품 ID와 이름, `METRIC_VALUE`를 반환하도록 요청한다.

| `state_variables`에 저장한 값 | 다음 단계의 확인 방법 |
|---|---|
| `poc_h3_request_exec` | 첫 Task와 검토 Task의 실행 ID가 같은지 확인한다. |
| `poc_h3_standard_context`, `poc_h3_context_written` | 원문, 조건, 지표가 들어 있는 문맥의 ID, 버전과 해시를 대조한다. |
| `poc_h3_sql_observation` | 실제 Tool, action, 입력, 원시 결과, 해시와 해당 호출 구간을 대조한다. |

대화 메모리는 앞선 대화에 쓰인다. 현재 작업의 확정 조건은 실행 상태 변수에서 가져온다. 사용자가 상품 후보를 고르면 선택이 끝날 때까지 같은 대화를 유지한다. 독립된 시험은 새 대화로 시작한다. [데이터 구조와 메모리](./DATA_AND_MEMORY.md)

## 5. 검토 결과에 따라 답변을 결정한다

`POC_H3_REVIEW_TOOL`의 PL/SQL 함수가 같은 대화, 같은 판매 Profile, 같은 자연어 입력, 이번 `RUNSQL` 호출 시간에 해당하는 이력을 `USER_CLOUD_AI_CONVERSATION_PROMPTS`에서 찾는다. 일치하는 한 건의 `PROMPT_RESPONSE`를 검사한다. 이 SQL을 다시 실행하거나 별도로 생성한 SQL로 대체하지 않는다.

| 확인 결과 | 처리 방법 |
|---|---|
| `metric_check = MATCH` | 지원하는 지표와 집계가 맞다. 상품 순위라면 상품 ID, 정렬 방향, 동점 기준, 건수, 결과 열과 ID 중복도 확인한다. |
| `METRIC_AGGREGATE_MISMATCH` | 수량과 금액이 바뀌었거나 집계가 다르다. 0행이어도 결과를 보류한다. |
| `RANK_SQL_MISMATCH`, `RANK_ROWS_INVALID` | 순위 조건이나 반환 행을 확인한다. 상품 ID와 상품명이 모두 있어야 한다. |
| `METRIC_SQL_HISTORY_MISSING`, `METRIC_SQL_HISTORY_AMBIGUOUS` | 일치하는 SQL을 특정할 수 없다. 이전 이력으로 답하지 않는다. |
| `METRIC_SQL_UNSUPPORTED` | 지원 범위를 벗어난 SQL이다. 정답일 수 있는 다른 표현도 거부될 수 있다. |
| 정상 조회 0행 | 조건에 맞는 데이터가 없다고 안내한다. 숫자 0, `NULL`, SQL 오류와 구분한다. |

**검사의 범위**는 단일 지표와 지원하는 상품 순위 SQL 형태다. 검토 함수는 모든 조인과 기간 조건의 의미를 증명하지 않는다. 증가율처럼 여러 값을 계산하는 질문과 상품 기준정보 조회에는 이 지표 검사를 적용하지 않는다. 이런 질문은 따로 준비한 정답과 비교한다. 서비스 화면에 결과를 표시하기 전에는 새 실행 이력, 필요한 검사 통과 여부와 최종 답변까지 확인한다.

### 잘못된 집계를 차단하는지 확인하기

다음 예는 표준화 단계에서 판매 수량을 기대했는데 생성 SQL이 매출액을 선택한 경우다. 검토 함수에 SQL을 문자열로 전달한다. 함수는 문자열을 검사하며 전달받은 SQL을 실행하지 않는다.

```sql
-- ==========================================================
-- 데이터가 없어도 집계 대상의 차이를 찾아야 한다.
-- ==========================================================
SELECT poc_h3_ctx.metric_error(
         'SELECT SUM(s.amount_sold) FROM sales s WHERE 1=0',
         '{"column":"QUANTITY_SOLD","aggregate":"SUM"}'
       ) AS error_code
  FROM dual;
```

```text
ERROR_CODE
-------------------------
METRIC_AGGREGATE_MISMATCH
```

## 6. 설치하고 첫 질문을 실행한다

| 현재 환경 | 수행할 작업 |
|---|---|
| 표준화 사전과 SH 데이터가 없는 환경 | SH를 먼저 준비하고 [사전과 메타정보 생성 절차](../reference_data/README.md)에 따라 테이블과 예제 데이터, 공통 함수 및 Annotation을 준비한다. |
| 기존 데이터와 Profile이 있고 H3를 처음 설치하는 환경 | [실행 가이드](./RUNBOOK.md)에 따라 `@install.sql`을 한 번 실행한다. |
| 이전 상품 검색 실습만 설치한 환경 | [상품 한글명·동의어 검색](./PRODUCT_SYNONYM_GUIDE.md)에서 데이터 대응 관계를 먼저 확인한다. 공통 사전과 함수가 없다면 [사전 준비 절차](../reference_data/README.md)를 따른다. |
| H3를 사용 중이지만 지표 검토 또는 상품 ID 전달 기능이 없는 환경 | [기존 H3 업데이트 절차](./RUNBOOK.md#1-기존-lab에서-질문하기)를 확인한다. 사전 변경이 커밋되고 PL/SQL 객체가 교체되므로 먼저 백업한다. |
| 두 기능을 모두 적용한 H3 환경 | 아래 세션 설정부터 실행한다. |

```sql
-- ==========================================================
-- multi_agent_poc 폴더에서 세션 설정, 질문 실행, 이력 확인
-- ==========================================================
@hybrid/04_set_session.sql
SELECT AI Agent 2021년에 가장 많이 판매된 상품 5개는?;
@hybrid/06_inspect.sql
```

질문 전후의 `team_exec_id`를 비교한다. 현재 대화에서 새 Team 실행을 확인할 수 없다면 [검증 기록](./VALIDATION.md#재시험에서-구분한-기록)과 같이 해당 답변을 평가에서 제외한다.

아래는 LAB에서 새 실행 이력을 확인한 순위다. 응답에 쓰인 `METRIC_VALUE`는 이 질문에서 판매 수량이다.

| 순위 | 상품 ID | 상품명 | 판매 수량 |
|---:|---:|---|---:|
| 1 | 31 | Fiber Tape | 7,568 |
| 2 | 30 | Linseed Oil | 7,072 |
| 3 | 48 | Indoor Cricket Ball | 6,669 |
| 4 | 120 | Cricket Peak Cap | 6,417 |
| 5 | 40 | Team shirt | 6,210 |

`Team shirt`는 같은 이름으로 상품 ID가 6개다. 이름만으로 묶으면 판매 수량이 21,958개가 되어 순위가 달라진다.

<a name="7-고객-데이터로-일반화-능력을-평가한다"></a>

## 7. 실제 업무 데이터로 일반화 능력을 평가한다

```sql
-- ==========================================================
-- Agent와 독립적인 정답 확인
-- ==========================================================
SELECT p.prod_id, p.prod_name, SUM(s.quantity_sold) AS metric_value
  FROM sales s
  JOIN products p ON p.prod_id = s.prod_id
 WHERE s.time_id >= DATE '2021-01-01' AND s.time_id < DATE '2022-01-01'
 GROUP BY p.prod_id, p.prod_name
 ORDER BY metric_value DESC, p.prod_id
 FETCH FIRST 5 ROWS ONLY;
```

1. **같은 뜻, 다른 표현**을 비교한다. “가장 많이 판매된”, “많이 팔린”, “판매량 상위”가 같은 지표와 결과로 연결되는지 본다.
2. **다른 뜻, 비슷한 표현**을 비교한다. “매출액 상위”라면 기준 SQL의 집계 열만 `AMOUNT_SOLD`로 바꾼다. 이때 LAB의 1위는 `Lithium Electric Golf Caddy`다.
3. **데이터가 없는 기간과 있는 기간**을 함께 쓴다. 2001년에는 두 집계 모두 0행이므로 잘못된 지표를 놓칠 수 있다. 2021년에는 두 순위에 겹치는 상품이 없다.
4. **실행, SQL 의미, 실제 조회값, 최종 답변**을 분리해 기록한다. 새 Team 실행이 확인되지 않으면 이번 버전의 성공으로 집계하지 않는다. 그대로 반복한 질문의 결과와 새 표현의 결과도 나누어 본다.

[검증 기록과 시험 범위](./VALIDATION.md) · [재실행 절차](./RUNBOOK.md) · [SQL과 PL/SQL 전체 소스](./NATIVE_SQL.md)

### 운영 전 확인할 사항

- 사용자별 조회 권한과 민감한 컬럼의 표시 범위를 정한다. 질문과 결과가 남는 이력의 열람 권한과 보관 기간도 정한다.
- 지표 정의를 바꿀 때 사전과 메타정보, 검토 함수, 기준 SQL, 회귀 시험을 함께 검토한다.
- 여러 사용자의 동시 실행, 사용자 선택 대기, 이력 누락, 모델 변경과 응답 지연을 시험한다. 새 이력 또는 검토 근거가 없을 때 답변을 보류하는 정책을 화면과 API에도 적용한다.
- 업무 담당자가 별도로 보관한 질문으로 평가한다. 한 번 성공한 질문 수만으로 전체 업무의 정답률이나 반복 안정성을 추정하지 않는다.
