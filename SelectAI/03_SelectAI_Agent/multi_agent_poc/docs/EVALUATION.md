# 같은 질문에는 같은 SQL이, 같은 뜻에는 같은 결과가 나오는가?

[POC 소개](../README.md) · [실행별 근거](./VALIDATION.md) · [생성 SQL과 결과 JSON](../native/tests/results/sql-consistency-20261218.json) · [전체 Agent 기록](../native/tests/results/native-chain-20261218.json)

**다섯 가지 표현으로 얻은 SQL을 각각 실행하니 매출액이 모두 6,063,776.96으로 일치했다.** 원문은 네 종류였다. 조건의 순서, 공백, 매출액 열의 별칭이 달랐지만 다섯 SQL 모두 같은 고객과 상품을 대상으로 같은 금액을 합산했다.

## 1. 평가 지표와 결과

2026년 12월 18일 [LAB 검증본](https://github.com/kairkowy/Oracle26ai_AI_Feature/blob/13c6dfb40c05715b3e7945304d7e52182c658ab2/SelectAI/03_SelectAI_Agent/multi_agent_poc/docs/NATIVE_SQL.md)에서 측정했다. 이 수치는 이후 작성한 세 Task 설계 예시의 시험 결과로 사용할 수 없다. 대상은 전체 기간의 미국 여성 고객이 구매한 야구용품 매출이다. 답변의 통화는 원천에 기록돼 있지 않다.

| 평가 지표 | 목표 | 관측 결과 | 판정 기준 |
|---|---:|---:|---|
| 동일 질문 SQL 원문 일치율 | 100% | **9/9 · 100%** | 첫 응답을 기준으로 이후 9개 `SHOWSQL` 원문을 각각 대조 |
| 표현별 표준화 정확도 | 100% | **4/5 · 80%** | 국가·성별·분류 및 매출액과 합계에 대한 사전 힌트가 모두 일치 |
| SQL 업무 조건 일치율 | 100% | **5/5 · 100%** | 필수 조인, 필터 3개, 지표와 집계, 전체 기간 및 전체 합계 여부 확인 |
| 기준 SQL 대비 결과 일치율 | 100% | **5/5 · 100%** | 같은 데이터에서 기준 SQL과 각 생성 SQL의 반환 행 수와 금액 비교 |
| 최종 답변의 근거 없는 값·단위 발생률 | 0% | **2/4 · 50%** | 전체 Agent 시험에서 사용자에게 도달한 4개 답변 중 원천에 없는 원화 단위를 붙인 횟수 |

앞의 네 지표는 SQL Tool에 대한 시험이고, 마지막 지표는 사용자에게 전달된 답변에 대한 시험이다. 두 시험의 설정과 분모가 다르므로 지표를 평균해 전체 정확도를 계산하지 않는다. 목표는 이 POC에서 정한 판정 기준이다. 측정값은 한 가지 매출 질문과 제한된 사례에만 적용된다.

## 2. 같은 질문을 10번 보냈을 때

> 미국 여성 고객의 야구용품 매출액 합계를 알려줘.

[시험 당시 실행 가이드 5절](https://github.com/kairkowy/Oracle26ai_AI_Feature/blob/13c6dfb40c05715b3e7945304d7e52182c658ab2/SelectAI/03_SelectAI_Agent/multi_agent_poc/docs/RUNBOOK.md)에 따라 매번 새 DB 세션에서 표준화 문맥을 만들고 읽은 뒤 `POC_N3_CTX.execute_sql('SHOWSQL')`을 한 번 호출했다. 어댑터는 `POC_N3_SALES_SQL`에 자연어 `QUERY`와 `ACTION=SHOWSQL`을 전달했다. 설정은 Oracle AI Database 23.26.4.0.0, `granite4.1:8b`, `temperature=0`, `conversation=false`다.

- A01을 기준으로 A02부터 A10까지 비교했다. 표현 변경 시험에도 A01을 사용해 총 호출 수는 14회다.
- 원문 비교에서는 SQL 문자열의 공백, 대소문자, 별칭, 조건 순서를 바꾸지 않았다. 자연어 입력과 SQL 원문을 각각 UTF-8로 인코딩해 SHA-256을 기록했다.
- 10개 입력 QUERY와 10개 SQL 원문은 각각 동일했다. 첫 번째 응답 이후 9개가 모두 A01과 일치했다. 각 호출의 문맥 ID와 SQL 관찰 ID는 서로 달랐다.
- 동일한 SQL이 반환됐다는 사실만으로 LLM이 매번 새로 추론했다고 판단할 수 없다. 커서 공유와 SQL 재사용, 실제 재실행 여부는 DB 동작으로 분리했다. SQL 원문이 없는 요청을 일치 또는 불일치로 추정하지 않았다.

## 3. 표현을 바꾼 다섯 질문

모든 문장에 같은 기간과 지표를 적용했다. 기간을 지정하지 않으면 전체 기간으로 해석한다. 이 시험에서는 구매금액도 판매 이력에 기록된 매출액으로 정의했다.

| ID | 사용자 질문 | 사전의 지표·집계 힌트 | SQL 원문 | 조회 결과 |
|---|---|---|---|---:|
| A01 | 미국 여성 고객의 야구용품 매출액 합계를 알려줘. | `revenue`, `SUM` | ① | 6,063,776.96 |
| B | 미국 여자 고객의 야구용품 매상 총액은? | `revenue`, `SUM` | ② | 6,063,776.96 |
| C | USA 여성 고객의 Baseball 매출 합계는? | `revenue`, `SUM` | ③ | 6,063,776.96 |
| D | 야구용품을 구매한 미국 여성 고객의 총 구매금액은? | **둘 다 누락** | ④ | 6,063,776.96 |
| E | 미국 여성 야구용품 총매출 | `revenue`, `SUM` | ① | 6,063,776.96 |

다섯 질문 모두 `country=United States of America`, `gender=F`, `category=Baseball`로 표준화됐다. 조건값만 보면 5/5이고, 매출액 지표와 합계까지 포함하면 4/5다.

**D에서 사전의 빈틈이 드러났다.** “총 구매금액”에 대해 `question_hints`가 비어 있었는데도 SQL Tool은 `SUM(s.AMOUNT_SOLD)`를 생성했다. 이 사례는 결과 일치로 기록하고 표준화 완전성에서는 누락으로 기록했다. 구매금액과 매출액을 같은 지표로 볼 수 있는 업무 범위를 정한 뒤 사전 보완 여부를 결정해야 한다.

### SQL은 어디가 달랐는가

①은 A01과 E에서 관찰한 원문이다. ②는 성별과 국가 조건의 순서가 달랐다. ③은 공백이 달라지고 열 별칭이 `revenue`로 바뀌었다. ④의 열 별칭은 `total_purchase_amount`였다. 이 질문에서는 단일 합계 값만 요구해 별칭을 결과 비교에서 제외했다.

```sql
SELECT SUM(s.AMOUNT_SOLD) AS total_revenue
FROM SALES s
JOIN PRODUCTS p ON s.PROD_ID = p.PROD_ID
JOIN CUSTOMERS c ON s.CUST_ID = c.CUST_ID
JOIN COUNTRIES co ON c.COUNTRY_ID = co.COUNTRY_ID
WHERE p.PROD_CATEGORY = 'Baseball'
  AND co.COUNTRY_NAME = 'United States of America'
  AND c.CUST_GENDER = 'F'
```

### 독립 기준 SQL

```sql
SELECT SUM(s.amount_sold) AS revenue_sum
FROM sales s
JOIN products p  ON p.prod_id = s.prod_id
JOIN customers c ON c.cust_id = s.cust_id
JOIN countries n ON n.country_id = c.country_id
WHERE c.cust_gender = 'F'
  AND n.country_name = 'United States of America'
  AND p.prod_category = 'Baseball';
```

조인 키 3개와 필터 3개, `AMOUNT_SOLD`의 합계, 임의의 날짜 조건이나 그룹화가 없는지를 확인했다. 검토한 다섯 SQL과 기준 SQL을 같은 읽기 전용 트랜잭션에서 실행했다. 모두 한 행에 숫자 하나를 반환했다. 단일 데이터에서 같은 금액을 반환해도 모든 데이터에서의 동등성이 보장되지는 않는다.

## 4. 최종 답변까지 확인한 사례

전체 Agent는 `SELECT AI AGENT`로 시작하고 기본 SQL Tool의 `RUNSQL`로 데이터를 조회했다. 이 시험에서 `RUNSQL` 내부 SQL 원문은 수집하지 않았다. 앞서 본 `SHOWSQL` 원문을 실제 `RUNSQL` 실행문으로 간주하지 않는다.

| 시도 | 사용자에게 전달된 답변 | 판정 |
|---|---|---|
| 최초 매출 | 6,063,776.96 원 | 금액 일치, 원화 표기에 근거 없음 |
| 최초 상품 | 응답 없음 | 540초 호출 제한 초과 |
| 지침 수정 후 상품 | 129 Pro Maple Bat 192.99 | 상품번호, 상품명, 정가 일치 |
| 지침 수정 후 원래 매출 문장 | 6,063,776.96 원 | 원화 표기 오류. 새 실행 이력 없음 |
| 지침 수정 후 매출 어순 변경 | 6063776.96 | 금액 일치, 임의 단위 없음 |

5회 요청 중 응답은 4회, 시간 초과는 1회였다. 원화 표기는 같은 문장이 두 번 전달된 사례다. 사용자가 본 오류는 2회로 집계했으며, 두 번의 독립적인 LLM 생성 오류라고 단정하지 않는다. 새 이력이 없다는 사실 자체에는 감점을 주지 않았다. 지침 수정 전후를 모두 포함한 관측치로 최종 설정의 일반적인 오류율을 추정할 수 없다.

## 5. 다음 검증에서 확인할 사항

- 같은 기준으로 제외 조건, 월별 집계, 명시적 기간과 다중 상품 질문을 비교한다.
- 표준화 사전과 메타정보의 효과는 동일한 질문·모델·데이터에서 적용 전후를 비교해야 한다. 이번에는 적용 상태에서만 측정했다.
- 표준화·검토 함수 및 오프라인 검사 51건은 구현 검사다. 사용자 질문 51개에 대한 SQL 생성 성공률과 구분한다.
