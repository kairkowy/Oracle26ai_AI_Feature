# 같은 질문과 같은 의미의 질문을 어떻게 평가했나

같은 질문을 반복하거나 표현만 바꿨을 때 표준화 함수와 SQL Tool의 결과가 일치하는지 평가했다. 이 시험은 판매 지표 검토 기능을 추가하기 전에 진행했다. [전체 Agent의 일반화 시험](./VALIDATION.md#판매-수량과-매출액을-구분하는-일반화-시험)은 별도로 집계했다.

[고객 구현 가이드](./IMPLEMENTATION_GUIDE.md) · [POC 소개](../README.md) · [전체 Agent 시험](./VALIDATION.md) · [시험별 근거 JSON](../hybrid/tests/results/hybrid-20261221.json)

[2026년 12월 21~22일 전체 Agent 시험](./VALIDATION.md#조직별-표현과-상품-동의어를-사용한-전체-agent-시험)에서도 같은 다섯 질문의 최종 답변이 모두 기준값과 일치했다. 이 중 B에서 추가 Tool 호출이 한 번 차단됐다. 아래 수치는 표준화 함수와 SQL Tool을 직접 호출한 시험 결과다.

**표현별 표준화는 5개 중 5개가 일치했다.** 미국, 여성, 야구용품이라는 조건 세 개와 매출액, 합계라는 분석 의도가 SQL Tool 입력까지 전달되는지 확인했다. 결과 금액이 맞아도 이 다섯 요소 중 하나가 누락되면 표준화 오류로 판정했다.

| 평가 항목 | 목표 | LAB 결과 |
|---|---:|---|
| 동일 질문의 SQL 원문 일치율 | 100% | **100% (10/10)** · 첫 원문과 나머지 9건이 동일 |
| 표현별 표준화 정확도 | 100% | **100% (5/5)** · 조건값 3개와 지표·집계 모두 일치 |
| 생성 SQL의 업무 조건 일치율 | 100% | **100% (5/5)** · 조인·필터·집계 확인 |
| 기준 SQL 대비 결과 일치율 | 100% | **100% (5/5)** · 다섯 표현 모두 6,063,776.96 |

2026년 12월 18일 LAB에서 `POC_H3_CTX.standardize → execute_sql('SHOWSQL') → review_observation`을 호출해 측정했다. 12월 21일에는 같은 질문으로 사전과 표준화 함수의 반환값을 다시 비교했다. SQL 생성 품질을 따로 측정하기 위해 이 시험에서는 Agent의 Tool 선택을 거치지 않았다. **[SELECT AI AGENT 전체 시험](./VALIDATION.md)은 별도로 판정했다.**

## 1. 같은 뜻을 다섯 가지로 표현한 결과

| 번호 | 자연어 질문 | 조건값 | 지표와 집계 | 실행 결과 |
|---|---|---|---|---:|
| A01 | 미국 여성 고객의 야구용품 매출액 합계를 알려줘. | 3/3 | `revenue` · `SUM` | 6,063,776.96 |
| B | 미국 여자 고객의 야구용품 매상 총액은? | 3/3 | `revenue` · `SUM` | 6,063,776.96 |
| C | USA 여성 고객의 Baseball 매출 합계는? | 3/3 | `revenue` · `SUM` | 6,063,776.96 |
| D | 야구용품을 구매한 미국 여성 고객의 총 구매금액은? | 3/3 | `revenue` · `SUM` | 6,063,776.96 |
| E | 미국 여성 야구용품 총매출 | 3/3 | `revenue` · `SUM` | 6,063,776.96 |

각 질문에서 `country = United States of America`, `gender = F`, `category = Baseball`을 확인했다. 매출액은 `SALES.AMOUNT_SOLD`이고 집계는 `SUM`이다. 고객과 상품은 판매 키로, 국가는 고객의 국가 키로 연결했다. 불필요한 날짜나 상품 ID 조건, 추가 그룹은 없었다.

### ‘총 구매금액’은 어떻게 달라졌나

| 비교 대상 | D에서 얻은 지표와 집계 | 다섯 표현 중 통과 |
|---|---|---:|
| 기존 `POC_STANDARD.question_hints`만 호출 | 둘 다 누락 | 4/5 |
| Hybrid의 `POC_H3_CTX.standardize`와 실제 `QUERY` 확인 | `revenue`, `SUM` | **5/5** |

기존 사전을 단독으로 호출하면 D에서 같은 누락을 확인할 수 있다. **사전 원본은 유지했다.** SH 판매 이력에 한해 [PL/SQL 보완 규칙](./STANDARDIZATION_GUIDE.md)으로 두 힌트를 채웠다. “구매금액 평균”은 `AVG`를 유지하고, “총 구매수량”에는 매출액 힌트를 넣지 않았다. 다섯 표현은 보완에 사용한 회귀 시험 문장이다. 새 표현에서의 정확도는 별도 표본으로 평가해야 한다.

## 2. 같은 질문을 반복하면 SQL이 같은가

A01을 새 세션에서 10회 요청했다. SQL Tool에 전달한 `QUERY`와 `SHOWSQL`이 반환한 SQL 원문 각각의 UTF-8 SHA-256이 10회 모두 같았다. 첫 번째를 기준으로 한 추가 비교는 9/9다. SQL의 공백·줄바꿈·별칭을 정규화하지 않았다.

표현을 바꾼 다섯 문장에서는 SQL 원문이 세 종류였다. A01·B·E는 `total_revenue`, C는 `revenue`, D는 `total_purchase_amount`를 결과 컬럼 별칭으로 사용했다. 같은 의미의 질문은 결과 행과 업무 조건으로 판정한다. SQL 재사용 여부, 실행 계획, 물리 실행 횟수와 CPU 응답 시간은 이 지표에 포함하지 않는다.

## 3. 생성 SQL과 기준 SQL

D에서 `SHOWSQL`로 받은 실제 SQL이다.

```sql
SELECT SUM(s.AMOUNT_SOLD) AS total_purchase_amount
FROM SALES s
JOIN PRODUCTS p ON s.PROD_ID = p.PROD_ID
JOIN CUSTOMERS c ON s.CUST_ID = c.CUST_ID
JOIN COUNTRIES co ON c.COUNTRY_ID = co.COUNTRY_ID
WHERE p.PROD_CATEGORY = 'Baseball'
  AND co.COUNTRY_NAME = 'United States of America'
  AND c.CUST_GENDER = 'F'
```

생성한 SQL 14건의 원문을 검토하고 확인한 세 해시만 허용했다. 읽기 전용 트랜잭션에서 아래 기준 SQL과 14건을 각각 실행했다. 모두 한 행, 한 값으로 일치했다. 표현별 결과에서는 A01을 한 번만 집계했다.

```sql
-- ==========================================================
-- 3.1 판매 이력의 독립 기준 SQL
-- SH 원천에서 매출액 합계 확인
-- ==========================================================
SELECT SUM(s.amount_sold) revenue_sum
  FROM sales s
  JOIN products p ON p.prod_id = s.prod_id
  JOIN customers c ON c.cust_id = s.cust_id
  JOIN countries n ON n.country_id = c.country_id
 WHERE c.cust_gender = 'F'
   AND n.country_name = 'United States of America'
   AND p.prod_category = 'Baseball';
```

`SHOWSQL` 평가에 사용한 생성문과 실제 Agent의 `RUNSQL`은 별도 호출이다. 두 호출이 동일한 SQL 원문을 사용했다고 가정하지 않는다. 기존 지침으로 얻은 결과와 과거 지표는 [이전 평가 기록](https://github.com/kairkowy/Oracle26ai_AI_Feature/blob/0f4bc74df5aab55617c866bb4ea2166261602f4c/SelectAI/03_SelectAI_Agent/multi_agent_poc/docs/EVALUATION.md)에서 확인할 수 있다.
