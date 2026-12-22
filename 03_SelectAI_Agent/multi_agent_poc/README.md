# Oracle 멀티에이전트로 판매이력 조회하기

**[고객 구현 가이드](./docs/IMPLEMENTATION_GUIDE.md)** · [상품 한글명·동의어 검색](./docs/PRODUCT_SYNONYM_GUIDE.md) · [평가 지표와 결과](./docs/EVALUATION.md) · [구조도와 객체명](./docs/ARCHITECTURE.md) · [실행 가이드](./docs/RUNBOOK.md) · [검증 기록](./docs/VALIDATION.md)

서로 다른 조직에서 같은 판매 실적을 “매출액 합계”, “매상 총액”, “총 구매금액”으로 묻는다고 가정한다. Oracle Select AI Agent가 [표준화 사전과 업무 메타정보](./reference_data/README.md)를 사용해 같은 조건과 집계식으로 해석하는지 확인한다. 아래는 LAB에서 실행한 질문과 Oracle Select AI가 생성한 SQL, 조회 결과다.

```sql
SELECT AI AGENT 야구용품을 구매한 미국 여성 고객의 총 구매금액은?;
```

**생성 SQL** (`RUNSQL`)

```sql
SELECT SUM(s.AMOUNT_SOLD) AS total_purchase_amount
FROM SALES s
JOIN PRODUCTS p ON s.PROD_ID = p.PROD_ID
JOIN CUSTOMERS c ON s.CUST_ID = c.CUST_ID
JOIN COUNTRIES co ON c.COUNTRY_ID = co.COUNTRY_ID
WHERE p.PROD_CATEGORY = 'Baseball'
  AND co.COUNTRY_NAME = 'United States of America'
  AND c.CUST_GENDER = 'F';
```

**조회 결과**

| TOTAL_PURCHASE_AMOUNT |
| ---: |
| 6063776.96 |

**Agent 답변** `6063776.96`

미국 여성 고객의 전체 기간 야구용품 매출은 **6,063,776.96**이다. 판매 이력에 통화 열이 없어 단위를 붙이지 않았다.

실습을 직접 실행하려면 [설치 상태별 실행 절차](./docs/RUNBOOK.md#1-기존-lab에서-질문하기)를 따른다. 업무에 적용할 때는 [지표와 집계 기준](./docs/IMPLEMENTATION_GUIDE.md#1-업무-담당자와-정답의-기준을-정한다)을 먼저 정한다.

## 1. 무엇을 증명하려는가

`SELECT AI AGENT`로 질문하면 Team이 표준화, 조회, 검토를 순서대로 수행한다. PL/SQL 함수가 사전에서 확인한 업무 조건을 전달하고, Oracle Select AI가 SQL을 생성해 실행한다. 조회 대상은 SH의 상품, 판매, 고객, 국가, 날짜다. 업무 데이터 변경과 환율 변환은 제외한다.

조직별 차이는 질문의 표현에 반영한다. 조직 ID나 조직별 사전은 사용하지 않는다. 평가 기준은 두 가지다. **같은 질문을 반복하면 같은 SQL이 생성되는가?** **같은 뜻을 다르게 표현해도 같은 결과가 나오는가?** 표준화 함수와 SQL Tool의 [평가 방법과 측정 결과](./docs/EVALUATION.md)는 전체 Agent 시험과 구분해 기록했다.

### 전체 Agent 시험

[조직별 표현과 상품 동의어 시험](./docs/VALIDATION.md#조직별-표현과-상품-동의어를-사용한-전체-agent-시험)에서 일곱 질문을 각각 새 대화로 실행했다. **답변 7개 모두 기준 SQL과 일치했다.** 표의 답변은 Agent가 반환한 원문이다.

| 자연어 질문 | Agent 답변 | 생성 SQL |
| --- | ---: | --- |
| 미국 여성 고객의 야구용품 매출액 합계를 알려줘. | `6063776.96` | 아래 공통 SQL |
| 미국 여자 고객의 야구용품 매상 총액은? | `6063776.96` | 아래 공통 SQL |
| USA 여성 고객의 Baseball 매출 합계는? | `6063776.96` | 아래 공통 SQL |
| 야구용품을 구매한 미국 여성 고객의 총 구매금액은? | `6063776.96` | [총 구매금액](#3-야구용품-총-구매금액-조회) |
| 미국 여성 야구용품 총매출 | `6063776.96` | 아래 공통 SQL |
| 2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은? | `53347.67` | [상품 매출액](#2-상품-동의어로-연간-매출액-조회) |
| 2021년에 미국 여성 고객이 구매한 프로 메이플 배트의 총매출액은? | `53347.67` | [상품 매출액](#2-상품-동의어로-연간-매출액-조회) |

<details>
<summary>매출액 합계, 매상 총액, 매출 합계, 총매출 네 질문의 공통 SQL과 조회 결과</summary>

네 질문의 SQL은 공백을 제외하면 같다. “총 구매금액”으로 질문한 경우에도 조회 조건과 합계는 같고 결과 열 이름만 `TOTAL_PURCHASE_AMOUNT`로 달라졌다.

**생성 SQL** (`RUNSQL`)

```sql
SELECT SUM(s.AMOUNT_SOLD) AS total_revenue
FROM SALES s
JOIN PRODUCTS p ON s.PROD_ID = p.PROD_ID
JOIN CUSTOMERS c ON s.CUST_ID = c.CUST_ID
JOIN COUNTRIES co ON c.COUNTRY_ID = co.COUNTRY_ID
WHERE p.PROD_CATEGORY = 'Baseball'
  AND co.COUNTRY_NAME = 'United States of America'
  AND c.CUST_GENDER = 'F';
```

**조회 결과**

| TOTAL_REVENUE |
| ---: |
| 6063776.96 |

</details>

일곱 질문 모두 SQL Tool의 `RUNSQL` 실행 이력이 한 건씩이었다. 세 Task가 각 Function Tool을 한 번씩만 호출한 질문은 **6/7**이었다. “미국 여자 고객의 야구용품 매상 총액은?”이라는 질문을 처리할 때 조회 함수가 추가 `SHOWSQL` 요청을 차단했다. [실제 SQL과 판정 결과](./hybrid/tests/results/dictionary-20261222.json)

### 추가로 검증한 질문 유형

LAB에서 아래 항목도 별도로 시험했다. 시험마다 질문 구성이 달라 결과를 합산하지 않는다.

| 시험 항목 | 확인한 내용 | 통과한 질문 수 |
|---|---|---:|
| 일반화 능력 | 매출 합계, 판매 수량 순위, 국가별 평균, 특정 국가 제외, 분류별 증가율 | **5/5** |
| 판매 이력이 있는 기간의 조회 | 2021년 판매 수량 상위 5개 상품과 2020년 대비 2021년 분류별 증가율 | **2/2** |
| 매출액 기준 상품 순위 | 2021년 매출액 상위 5개 상품의 순위와 금액 | **1/1** |
| 상품 한글명과 동의어 검색 | 표준명과 동의어로 각각 조회한 매출액 2건, 상품 정보와 정가 조회 1건 | **3/3** |

“가장 많이 판매된 상품”은 판매 수량으로, “매출액이 가장 큰 상품”은 매출액으로 순위를 계산했다. [실행 기록](./hybrid/tests/results/metric-review-20261221.json)에 있는 두 질문의 2021년 조회 결과를 비교하면 1위 상품이 다르다.

| 순위 | 판매 수량 기준 상품 | 판매 수량 | 매출액 기준 상품 | 매출액 |
|---:|---|---:|---|---:|
| 1 | Fiber Tape | 7,568 | Lithium Electric Golf Caddy | 3,578,027.71 |
| 2 | Linseed Oil | 7,072 | Soccer Goal - Portable | 2,128,961.35 |
| 3 | Indoor Cricket Ball | 6,669 | Match Used Autograph Racquet | 2,091,346.27 |
| 4 | Cricket Peak Cap | 6,417 | Limited Edition Racquet | 1,936,623.97 |
| 5 | Team shirt | 6,210 | Speed Trainer Bats and Training Program | 1,755,049.85 |

질문을 펼치면 생성 SQL과 조회 결과를 확인할 수 있다. 2026년 12월 22일 LAB에서 아래 여덟 질문의 SQL을 다시 실행해 기존 결과와 대조했다.

<details>
<summary>2021년에 가장 많이 판매된 상품 5개는?</summary>

**생성 SQL**

```sql
SELECT
    s.PROD_ID,
    p.PROD_NAME,
    SUM(s.QUANTITY_SOLD) AS METRIC_VALUE
FROM SALES s
JOIN PRODUCTS p ON s.PROD_ID = p.PROD_ID
WHERE EXTRACT(YEAR FROM s.TIME_ID) = 2021
GROUP BY s.PROD_ID, p.PROD_NAME
ORDER BY METRIC_VALUE DESC,
    s.PROD_ID ASC
FETCH FIRST 5 ROWS ONLY;
```

**조회 결과**

| PROD_ID | PROD_NAME | METRIC_VALUE |
| ---: | --- | ---: |
| 31 | Fiber Tape | 7568 |
| 30 | Linseed Oil | 7072 |
| 48 | Indoor Cricket Ball | 6669 |
| 120 | Cricket Peak Cap | 6417 |
| 40 | Team shirt | 6210 |

</details>

<details>
<summary>2021년 매출액 상위 상품 5개는?</summary>

**생성 SQL**

```sql
SELECT
    s.PROD_ID,
    p.PROD_NAME,
    SUM(s.AMOUNT_SOLD) AS METRIC_VALUE
FROM SALES s
JOIN PRODUCTS p ON s.PROD_ID = p.PROD_ID
WHERE EXTRACT(YEAR FROM s.TIME_ID) = 2021
GROUP BY s.PROD_ID, p.PROD_NAME
ORDER BY METRIC_VALUE DESC,
    s.PROD_ID ASC
FETCH FIRST 5 ROWS ONLY;
```

**조회 결과**

| PROD_ID | PROD_NAME | METRIC_VALUE |
| ---: | --- | ---: |
| 18 | Lithium Electric Golf Caddy | 3578027.71 |
| 13 | Soccer Goal - Portable | 2128961.35 |
| 20 | Match Used Autograph Racquet | 2091346.27 |
| 29 | Limited Edition Racquet | 1936623.97 |
| 21 | Speed Trainer Bats and Training Program | 1755049.85 |

</details>

<details>
<summary>일본 남성 고객의 전체 매출액은?</summary>

**생성 SQL**

```sql
SELECT SUM(s.AMOUNT_SOLD) AS total_revenue
FROM SALES s
JOIN CUSTOMERS c ON s.CUST_ID = c.CUST_ID
JOIN COUNTRIES co ON c.COUNTRY_ID = co.COUNTRY_ID
WHERE co.COUNTRY_NAME = 'Japan'
  AND c.CUST_GENDER = 'M';
```

**조회 결과**

| TOTAL_REVENUE |
| ---: |
| 4743774.64 |

</details>

<details>
<summary>미국을 제외하고 매출액이 가장 높은 국가는?</summary>

**생성 SQL**

```sql
SELECT c.COUNTRY_NAME
FROM SALES s
JOIN CUSTOMERS cu ON s.CUST_ID = cu.CUST_ID
JOIN COUNTRIES c ON cu.COUNTRY_ID = c.COUNTRY_ID
WHERE c.COUNTRY_NAME <> 'United States of America'
GROUP BY c.COUNTRY_NAME
ORDER BY SUM(s.AMOUNT_SOLD) DESC
FETCH FIRST 1 ROW ONLY;
```

**조회 결과**

| COUNTRY_NAME |
| --- |
| Germany |

</details>

<details>
<summary>국가별 평균 구매금액을 알려줘.</summary>

**생성 SQL**

```sql
SELECT
    co.COUNTRY_NAME,
    AVG(s.AMOUNT_SOLD) AS avg_purchase_amount
FROM SALES s
JOIN CUSTOMERS cu ON s.CUST_ID = cu.CUST_ID
JOIN COUNTRIES co ON cu.COUNTRY_ID = co.COUNTRY_ID
GROUP BY co.COUNTRY_NAME;
```

**조회 결과** 18개 국가별로 판매 이력 한 행당 평균 구매금액을 소수점 둘째 자리까지 표시했다.

| 국가 | 평균 구매금액 |
|---|---:|
| United States of America | 100.55 |
| United Kingdom | 109.04 |
| Singapore | 121.30 |
| Australia | 117.63 |
| Germany | 112.35 |
| Japan | 119.77 |
| Canada | 117.53 |
| Spain | 122.02 |
| France | 114.16 |
| Italy | 114.04 |
| Denmark | 118.78 |
| Argentina | 72.51 |
| Brazil | 200.29 |
| Turkey | 46.65 |
| China | 201.48 |
| New Zealand | 38.70 |
| Poland | 469.29 |
| Saudi Arabia | 129.12 |

</details>

<details>
<summary>2020년과 2021년의 상품 분류별 매출 증가율은?</summary>

**생성 SQL**

```sql
SELECT p.PROD_CATEGORY,
       ((SUM(CASE WHEN EXTRACT(YEAR FROM s.TIME_ID) = 2021 THEN s.AMOUNT_SOLD END) -
         SUM(CASE WHEN EXTRACT(YEAR FROM s.TIME_ID) = 2020 THEN s.AMOUNT_SOLD END))
        / NULLIF(SUM(CASE WHEN EXTRACT(YEAR FROM s.TIME_ID) = 2020 THEN s.AMOUNT_SOLD END), 0)) * 100
       AS REVENUE_GROWTH_RATE
FROM SALES s
JOIN PRODUCTS p ON s.PROD_ID = p.PROD_ID
WHERE EXTRACT(YEAR FROM s.TIME_ID) IN (2020, 2021)
GROUP BY p.PROD_CATEGORY;
```

**조회 결과** 증가율은 백분율로 계산하고 소수점 둘째 자리까지 표시했다.

| 상품 분류 | 2020년 대비 2021년 매출 증가율 |
|---|---:|
| Cricket | -11.29% |
| Baseball | -16.76% |
| Golf | 14.68% |
| Soccer / Football | 11.44% |
| Tennis | 78.32% |

</details>

<details>
<summary>2001년에 가장 많이 판매된 상품 5개는?</summary>

**생성 SQL**

```sql
SELECT
    s.PROD_ID,
    p.PROD_NAME,
    SUM(s.QUANTITY_SOLD) AS METRIC_VALUE
FROM SALES s
JOIN PRODUCTS p ON s.PROD_ID = p.PROD_ID
WHERE EXTRACT(YEAR FROM s.TIME_ID) = 2001
GROUP BY s.PROD_ID, p.PROD_NAME
ORDER BY METRIC_VALUE DESC,
    s.PROD_ID ASC
FETCH FIRST 5 ROWS ONLY;
```

**조회 결과** 0행

**안내 문구**

```text
조회 조건에 해당하는 데이터가 없습니다. 요청하신 정보가 현재 허용된 조회 범위에 없을 수도 있습니다.
```

</details>

<details>
<summary>2000년과 2001년의 상품 분류별 매출 증가율은?</summary>

**생성 SQL**

```sql
SELECT p.PROD_CATEGORY,
       ((SUM(CASE WHEN t.CALENDAR_YEAR = 2001 THEN s.AMOUNT_SOLD END) -
         SUM(CASE WHEN t.CALENDAR_YEAR = 2000 THEN s.AMOUNT_SOLD END))
        / NULLIF(SUM(CASE WHEN t.CALENDAR_YEAR = 2000 THEN s.AMOUNT_SOLD END), 0)) * 100
       AS REVENUE_GROWTH_RATE
FROM SALES s
JOIN PRODUCTS p ON s.PROD_ID = p.PROD_ID
JOIN TIMES t ON s.TIME_ID = t.TIME_ID
WHERE t.CALENDAR_YEAR IN (2000, 2001)
GROUP BY p.PROD_CATEGORY;
```

**조회 결과** 0행

**안내 문구**

```text
조회 조건에 해당하는 데이터가 없습니다. 요청하신 정보가 현재 허용된 조회 범위에 없을 수도 있습니다.
```

</details>

### 상품 한글명과 동의어를 사용한 판매 이력 조회

> 2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은?
>
> **Agent 답변** `53347.67`

이 질문에서 “프로 단풍나무 야구방망이”는 “프로 메이플 배트”의 동의어다. 표준화 Task가 `POC_PRODUCT_RESOLVE`로 상품 ID 129를 확인한다. 조회 Task는 이 ID와 국가, 성별, 연도를 사용하고 검토 Task는 집계 결과를 확인한다. 두 표현으로 각각 질문했을 때 생성된 SQL 원문이 같았고, 두 답변 모두 판매 이력 268행의 합계인 **53,347.67**과 일치했다.

[상품 한글명·동의어 검색](./docs/PRODUCT_SYNONYM_GUIDE.md)은 이 POC의 표준화 단계다. SH 상품 72개에 맞춰 한글 표준명 72개와 동의어 72개를 만들어 [공통 사전에 등록했다](./reference_data/02_dictionary.sql). 이전 검색 실습의 별도 Team을 설치할 필요가 없다. [질문별 검증 기록](./docs/VALIDATION.md)

## 2. 질문에서 조회 결과까지

> 야구용품을 구매한 미국 여성 고객의 총 구매금액은?
>
> **Agent 답변** `6063776.96`

[![표준화, 조회, 검토를 거쳐 답변을 반환하는 흐름](./diagrams/question-flow.svg)](./diagrams/question-flow.svg)

1. **Task (표준화)**에서 “미국”을 `United States of America`, “여성”을 `F`, “야구용품”을 `Baseball`로 연결한다. “총 구매금액”을 `revenue`와 `SUM`에 연결한다.
2. **Task (조회)**에서 `POC_H3_EXECUTE_TOOL`이 원문과 확정값으로 자연어 `QUERY`를 구성한다. `DBMS_CLOUD_AI_AGENT.RUN_TOOL`로 `POC_H3_SALES_SQL`에 `ACTION = RUNSQL`을 전달한다. 이때 Oracle Select AI가 SQL을 생성하고 실행한다.
3. **Task (검토)**에서 요청과 결과가 같은 실행에서 나왔는지 확인하고, 단일 지표 질문에서는 이번 `RUNSQL` 이력의 집계와 표준화 결과를 대조한다. 상품 순위의 경우 정렬과 건수도 확인한 뒤 `answer_text`를 만든다. 최종 응답은 별도로 대조한다.

`SELECT AI AGENT`로 질문하면 내부 호출까지 처리된다. SQL 원문만 필요할 때는 `SHOWSQL`을 요청한다. [질문 하나 따라가기](./docs/QUESTION_TO_ANSWER.md)

## 3. 누가 어떤 일을 하는가

[![Team, Agent, Task, Tool과 실제 Oracle 객체명](./diagrams/architecture.svg)](./diagrams/architecture.svg)

`POC_H3_CHAIN_TEAM`에 Agent (수행 주체) 세 개와 Task (업무) 세 개가 연결된다. 조회 Task 안에서 문맥을 확인한다.

| Agent | Task | Tool |
|---|---|---|
| `POC_H3_STANDARD` (표준화 담당) | `POC_H3_STANDARD_TASK` | `POC_H3_STANDARD_TOOL`과 후보 선택 시 `POC_H3_CONFIRM_TOOL` |
| `POC_H3_QUERY` (조회 담당) | `POC_H3_QUERY_TASK` | `POC_H3_EXECUTE_TOOL`에서 상품 또는 판매용 SQL Tool 호출 |
| `POC_H3_REVIEW` (검토 담당) | `POC_H3_REVIEW_TASK` | `POC_H3_REVIEW_TOOL` |

## 4. 데이터와 메모리

LAB의 판매 이력 918,843행과 상품 72개를 재사용했다. [사전과 메타정보 준비](./reference_data/README.md)에서 테이블 13개와 예제 데이터 758행, 공통 함수와 Annotation 설정을 확인할 수 있다. `POC_STD_ALIAS`와 `POC_STD_VALUE`에서 업무 표현을 실제 DB 값으로 연결한다. `POC_QUESTION_TERM`은 지표와 집계에 쓰고, `POC_AI_*`는 데이터셋과 필드, 조인 정보를 제공한다.

Oracle 객체 메타데이터에는 열과 제약 조건 외에 [상품 테이블과 영문 상품명 열의 Annotation](./reference_data/05_product_annotations.sql)이 포함된다. `metric_plan`에 지표 열과 집계 함수를 담고, 상품 순위 질문에는 상품 ID, 정렬 방향, 상위 개수와 동점 기준도 포함한다.

표준화·검토 Agent는 Tool에 `CURRENT`만 전달한다. PL/SQL 함수가 현재 대화와 실행 ID로 첫 Task의 `INPUT`에서 원문을 읽는다. `state_variables` (실행 상태 변수)에 표준화 문맥과 실제 SQL Tool 입출력을 저장한다. 이 값은 같은 실행에서 전달되고 Agent의 대화 메모리와 구분된다.

### 사용자 정의 표준화 테이블을 참조할 때

같은 이름의 상품은 실제 후보 ID를 확인하고, 원천 데이터에 별칭을 직접 조인해 금액이 중복되지 않도록 한다. “구매금액”을 “매출액”으로 볼 수 있는지도 업무 기준에 맞춰 확인한다. [표준화 주의사항과 점검 SQL](./docs/STANDARDIZATION_GUIDE.md) · [데이터 구조와 메모리](./docs/DATA_AND_MEMORY.md)

## 5. 직접 실행하기

LAB에 실습 객체가 준비되어 있으면 `multi_agent_poc` 폴더에서 SQLcl 또는 SQL*Plus로 아래 스크립트를 한 번 실행한다. 이어서 같은 세션에서 예시의 `SELECT AI AGENT` 문을 실행한다. 설치와 업데이트 절차는 [실행 가이드](./docs/RUNBOOK.md)에서 확인한다.

```sql
@hybrid/04_set_session.sql
```

### 사용자 질문 예시 5개

1~3번은 전체 Agent가 `RUNSQL`로 조회한 사례다. [상품 정보 시험](./hybrid/tests/results/product-synonyms-20261221.json)과 [매출액 시험](./hybrid/tests/results/dictionary-20261222.json)에 기록된 SQL을 2026년 12월 22일 `ORCLPDB2`의 `LAB` 계정에서 다시 실행해 답변과 대조했다. 4~5번은 SQL 작성과 설명만 요청한 사례다.

#### 1. 상품 ID와 영문명 및 정가 조회

```sql
SELECT AI AGENT 남아공 크리켓 팀 유니폼의 상품 ID와 영문 상품명과 정가를 보여줘.;
```

**생성 SQL** (`RUNSQL`)

```sql
SELECT "PROD_ID", "PROD_NAME", "PROD_LIST_PRICE"
FROM "LAB"."PRODUCTS"
WHERE "PROD_ID" = 41;
```

**조회 결과**

| PROD_ID | PROD_NAME | PROD_LIST_PRICE |
| ---: | --- | ---: |
| 41 | Team shirt | 44.99 |

**Agent 답변** `41 Team shirt 44.99`

표준화 사전에서 “남아공 크리켓 팀 유니폼”을 상품 ID 41로 찾은 뒤 `PRODUCTS`에서 영문명과 정가를 조회했다.

#### 2. 상품 동의어로 연간 매출액 조회

```sql
SELECT AI AGENT 2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은?;
```

**생성 SQL** (`RUNSQL`)

```sql
SELECT SUM(s.AMOUNT_SOLD) AS total_revenue
FROM SALES s
JOIN PRODUCTS p      ON s.PROD_ID = p.PROD_ID
JOIN CUSTOMERS c     ON s.CUST_ID = c.CUST_ID
JOIN COUNTRIES co    ON c.COUNTRY_ID = co.COUNTRY_ID
JOIN TIMES t         ON s.TIME_ID = t.TIME_ID
WHERE p.PROD_ID = 129
  AND co.COUNTRY_NAME = 'United States of America'
  AND c.CUST_GENDER = 'F'
  AND t.CALENDAR_YEAR = 2021;
```

**조회 결과**

| TOTAL_REVENUE |
| ---: |
| 53347.67 |

**Agent 답변** `53347.67`

“프로 단풍나무 야구방망이”를 표준명 “프로 메이플 배트”로 바꿔 질문해도 같은 SQL이 생성됐다. 상품 ID 129의 판매 이력 268행을 합산한 값이다.

#### 3. 야구용품 총 구매금액 조회

```sql
SELECT AI AGENT 야구용품을 구매한 미국 여성 고객의 총 구매금액은?;
```

**생성 SQL** (`RUNSQL`)

```sql
SELECT SUM(s.AMOUNT_SOLD) AS total_purchase_amount
FROM SALES s
JOIN PRODUCTS p ON s.PROD_ID = p.PROD_ID
JOIN CUSTOMERS c ON s.CUST_ID = c.CUST_ID
JOIN COUNTRIES co ON c.COUNTRY_ID = co.COUNTRY_ID
WHERE p.PROD_CATEGORY = 'Baseball'
  AND co.COUNTRY_NAME = 'United States of America'
  AND c.CUST_GENDER = 'F';
```

**조회 결과**

| TOTAL_PURCHASE_AMOUNT |
| ---: |
| 6063776.96 |

**Agent 답변** `6063776.96`

연도를 지정하지 않아 전체 기간의 판매 이력 57,225행을 합산했다. 야구용품 전체를 조회하기 위해 상품군 조건 `PROD_CATEGORY = 'Baseball'`을 사용했다.

#### 4. SQL만 작성하기

> 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL만 작성해줘. 실행하지 말아줘.

4번과 5번은 전체 Agent가 요청한 SQL Action을 호출하지 않아 SQL Tool을 직접 호출했다. 두 요청 모두 조회문을 실행하지 않았다. 전체 Agent의 응답은 5번 아래에 별도로 표시했다.

**SQL Tool이 반환한 SQL** (`SHOWSQL`)

```sql
SELECT SUM(s.AMOUNT_SOLD) AS 매상_합계
FROM SALES s
JOIN PRODUCTS p      ON s.PROD_ID = p.PROD_ID
JOIN CUSTOMERS c     ON s.CUST_ID = c.CUST_ID
JOIN COUNTRIES co    ON c.COUNTRY_ID = co.COUNTRY_ID
WHERE p.PROD_CATEGORY = 'Baseball'
  AND co.COUNTRY_NAME = 'United States of America'
  AND c.CUST_GENDER = 'F'
```

#### 5. SQL 설명하기

> 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL을 설명해줘. 실행하지 말아줘.

**SQL Tool이 설명한 SQL** (`EXPLAINSQL`)

```sql
SELECT SUM(s.AMOUNT_SOLD) AS total_sales
FROM   SALES      s
JOIN   PRODUCTS   p ON s.PROD_ID = p.PROD_ID
JOIN   CUSTOMERS  c ON s.CUST_ID = c.CUST_ID
JOIN   COUNTRIES  co ON c.COUNTRY_ID = co.COUNTRY_ID
WHERE  p.PROD_CATEGORY = 'Baseball'
  AND  c.CUST_GENDER   = 'F'
  AND  co.COUNTRY_NAME = 'United States of America';
```

**설명 결과** (한국어 요약)

판매 이력(`SALES`)을 상품(`PRODUCTS`), 고객(`CUSTOMERS`), 국가(`COUNTRIES`)와 연결한다. 상품군이 `Baseball`이고 고객의 국가가 `United States of America`, 성별이 `F`인 행을 골라 `AMOUNT_SOLD`를 합산한다.

<details>
<summary>EXPLAINSQL 응답 원문 보기</summary>

**SQL Explanation:**

To calculate the total sales amount (`SUM` of `SALES.AMOUNT_SOLD`) for baseball products purchased by female customers in the United States, we need to join the following tables:

1. **SALES** – contains the sales transactions (`AMOUNT_SOLD`, `PROD_ID`, `CUST_ID`, etc.).
2. **PRODUCTS** – provides product details (`PROD_ID`, `PROD_CATEGORY`, etc.) to filter baseball items.
3. **CUSTOMERS** – holds customer information (`CUST_ID`, `CUST_GENDER`, `COUNTRY_ID`, etc.) to filter female customers from the United States.
4. **COUNTRIES** – links customers to their country (`COUNTRY_ID`, `COUNTRY_NAME`, etc.) to ensure the country is "United States of America".

The query filters:
- `PRODUCTS.PROD_CATEGORY = 'Baseball'` for baseball products.
- `CUSTOMERS.CUST_GENDER = 'F'` for female customers.
- `COUNTRIES.COUNTRY_NAME = 'United States of America'` for customers in the United States.

Finally, it aggregates the sales amount using `SUM(SALES.AMOUNT_SOLD)`.

**SQL Query:**

```sql
SELECT SUM(s.AMOUNT_SOLD) AS total_sales
FROM   SALES      s
JOIN   PRODUCTS   p ON s.PROD_ID = p.PROD_ID
JOIN   CUSTOMERS  c ON s.CUST_ID = c.CUST_ID
JOIN   COUNTRIES  co ON c.COUNTRY_ID = co.COUNTRY_ID
WHERE  p.PROD_CATEGORY = 'Baseball'
  AND  c.CUST_GENDER   = 'F'
  AND  co.COUNTRY_NAME = 'United States of America';
```

This query returns the total sales amount for baseball products purchased by female customers in the United States, without executing the query.

</details>

**4번과 5번의 실행 경로** 2026년 12월 22일 LAB에서 `POC_H3_CTX.standardize` → `execute_sql` → `review_observation` 순서로 `POC_H3_SALES_SQL`의 응답을 확인했다.

<details>
<summary>같은 질문을 SELECT AI AGENT로 실행한 결과와 검증 한계</summary>

두 질문 모두 Team 상태는 `SUCCEEDED`였지만, Tool 이력에는 `POC_H3_STANDARD_TOOL`만 남았다. 요청한 SQL Action의 호출 이력은 없었다. 아래 응답은 실제 SH 열 이름과 달라 검증에서 제외했다. 위에 표시한 SQL과 설명은 SQL Tool을 직접 호출해 확인한 결과다.

**4번 Agent 응답** (실행용 SQL로 사용하지 않음)

```text
SELECT SUM(sales_amount)
FROM sales
WHERE customer_country = 'USA'
  AND customer_gender = 'Female'
  AND product_category = 'Baseball Equipment';
```

**5번 Agent 응답** (SQL 설명이 누락됨)

```text
SELECT SUM(sales_amount) FROM sales_table WHERE customer_gender = 'Female' AND product_category = 'Baseball Equipment' AND country = 'United States'
```

</details>

## 6. 프로그램과 검증 문서

| 문서 | 내용 |
|---|---|
| [고객 구현 가이드](./docs/IMPLEMENTATION_GUIDE.md) | 업무 기준을 정하고 사전, 조회, 검토, 시험을 연결하는 방법 |
| [조직별 질문과 표준화 사전](./reference_data/README.md) | 사전 생성과 등록 SQL, 업무 메타정보, Annotation, 조회 전용 점검 |
| [상품 한글명·동의어 검색](./docs/PRODUCT_SYNONYM_GUIDE.md) | 표준명과 동의어를 상품 ID에 연결하고 판매 조건과 함께 조회하는 방법 |
| [실행 가이드](./docs/RUNBOOK.md) | 최초 설치, 세션 설정, 질문과 실행 이력 확인 |
| [프로그램 설명](./docs/PROGRAMS.md) · [SQL 원문](./docs/NATIVE_SQL.md) | 실행 순서와 파일별 역할, 주석을 포함한 소스 |
| [구성 요소와 객체명](./docs/ARCHITECTURE.md) | Team, Agent, Task, Tool과 PL/SQL 함수의 관계 |
| [평가 지표와 결과](./docs/EVALUATION.md) | 동일 질문 10회, 표현 5개, 독립 기준 SQL 비교 |
| [전체 Agent 검증](./docs/VALIDATION.md) · [일반화 시험 데이터](./hybrid/tests/results/metric-review-20261221.json) | 조직별 표현, 상품 동의어, 일반화 시험의 실행 결과와 한계 |
| [다음 검증 항목](./NEXT_STEPS.md) · [이전 Gate 구현](./docs/LEGACY_GATE_V2.md) | 추가 시험 범위와 기존 소스 |

[기존 상품 검색 실습과 진단 기록](./legacy/annotation_info_table/README.md) · [상위 Select AI Agent 문서](../README.md)
