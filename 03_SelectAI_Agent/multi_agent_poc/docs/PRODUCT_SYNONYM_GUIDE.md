# 상품 한글명과 동의어로 판매 이력 조회하기

[판매 이력 조회 POC](../README.md) · [고객 구현 가이드](./IMPLEMENTATION_GUIDE.md) · [점검 SQL](../hybrid/08_product_lookup.sql) · [검증 기록](./VALIDATION.md)

> 2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은?

**LAB에서 확인한 답은 53,347.67이다.** 사용자가 입력한 “프로 단풍나무 야구방망이”는 상품 ID 129의 동의어다. 표준명 “프로 메이플 배트”와 같은 상품을 가리킨다. 두 이름을 영문으로 번역할 필요 없이 같은 상품 ID로 판매 이력을 조회한다.

이 실습은 `POC_H3_CHAIN_TEAM`의 첫 Task에서 시작한다. 기존 H3를 사용하고 있다면 [설치 상태를 확인](./RUNBOOK.md)한 뒤 진행한다. 이전 실습의 `DATA_STANDARD`, `STD_PRODUCT_TEAM`을 추가로 설치할 필요가 없다.

## 1. 실제 상품 ID를 확인한다

상품과 사전의 연결 키는 상품 ID다. `product` 영역의 `value_key`는 ID를 문자로 저장하고 `db_value`는 영문 상품명을 저장한다. 표준 한글명도 검색할 수 있도록 `POC_STD_ALIAS`에 등록한다.

```sql
-- ==========================================================
-- LAB에서 상품명과 사전 표현 확인
-- ==========================================================
SELECT p.prod_id, p.prod_name, v.ko_name, a.alias_text
  FROM poc_std_alias a
  JOIN poc_std_value v ON v.domain_key = a.domain_key AND v.value_key = a.value_key
  JOIN products p ON TO_CHAR(p.prod_id) = v.value_key
 WHERE a.domain_key = 'product' AND a.language = 'KO'
   AND p.prod_id IN (41,129)
 ORDER BY p.prod_id, a.alias_text;
```

| 상품 ID | 실제 상품명 | 한글 표준명 | 검색 가능한 다른 표현 |
|---:|---|---|---|
| 41 | Team shirt | 남아프리카공화국 크리켓 대표팀 셔츠 | 남아공 크리켓 팀 유니폼 |
| 129 | Pro Maple Bat | 프로 메이플 배트 | 프로 단풍나무 야구방망이 |

`Team shirt`라는 상품명은 서로 다른 상품 6개가 공유한다. 한글 동의어가 ID 41을 가리키더라도 영문명으로 다시 검색하면 다른 상품이 섞인다. 또 별칭을 판매 행에 직접 조인하면 한 상품의 별칭 수만큼 매출액이 중복될 수 있다.

## 2. 상품 단독 검색과 전체 질문을 구분한다

```sql
-- ==========================================================
-- LLM 호출 없이 한 상품 표현의 후보 확인
-- ==========================================================
SELECT POC_PRODUCT_RESOLVE('남아공 크리켓 팀 유니폼') AS resolution
  FROM dual;
```

LAB의 함수 결과에서 주요 항목을 추렸다.

| 검색어 | 상태 | 전체 후보 | 반환 후보 | 확정 ID |
|---|---|---:|---:|---:|
| 남아공 크리켓 팀 유니폼 | `MATCH` | 1 | 1 | 41 |
| 프로 메이플 배트 | `MATCH` | 1 | 1 | 129 |
| 프로 단풍나무 야구방망이 | `MATCH` | 1 | 1 | 129 |
| 프로메이플배트 | `MATCH` | 1 | 1 | 129 |
| Team shirt | `AMBIGUOUS` | 6 | 5 | 미확정 |
| 존재하지않는테스트상품XYZ | `NOT_FOUND` | 0 | 0 | 미확정 |

- `MATCH`이면 실제 상품 ID와 명칭을 확인한다. 현재 사전 함수는 공백 등을 정규화하고, 정확한 일치가 없을 때는 유사도와 후보 간 점수 차이도 사용한다.
- `AMBIGUOUS`이면 `NEEDS_CLARIFICATION` 상태로 조회를 보류한다. `truncated = true`이면 화면에 나온 후보가 전체 목록의 일부다. 원하는 후보가 없으면 구체적인 이름을 다시 받는다. `POC_H3_CONFIRM_TOOL`은 제시된 ID만 허용한다.
- `NOT_FOUND`는 위 함수에 **상품 표현을 직접 전달한 결과**다. 자유로운 질문에서는 `POC_STANDARD.scan_question`이 상품 표현을 찾지 못하면 이 함수가 호출되지 않을 수 있다. 상품을 반드시 지정해야 하는 서비스에서는 확정 ID가 없을 때 조회를 보류하는 규칙이 필요하다. 상품 미확정과 판매 이력 0행은 구분한다.

## 3. 한글 표현에서 SQL 조건까지 추적한다

| Task (작업) | 실제 처리 | 확인할 값 |
|---|---|---|
| `POC_H3_STANDARD_TASK` (표준화) | `POC_H3_STANDARD_TOOL`이 질문 원문을 읽는다. `POC_STANDARD.scan_question`이 별칭과 조건을 찾고 `POC_PRODUCT_RESOLVE`가 상품을 확인한다. | 상품 ID 129, 미국, 여성, 매출액 합계 |
| `POC_H3_QUERY_TASK` (조회) | `POC_H3_EXECUTE_TOOL`이 저장된 문맥으로 자연어 `QUERY`를 만들고 `POC_H3_SALES_SQL`에 `RUNSQL`을 요청한다. | `product_id`와 `confirmed_product_id`가 모두 숫자 129 |
| `POC_H3_REVIEW_TASK` (검토) | `POC_H3_REVIEW_TOOL`이 같은 실행의 입력과 조회 결과, 지원하는 지표와 집계를 확인한다. | `SUM(AMOUNT_SOLD)`, 표시값 `53347.67` |

SQL Tool에 실제 전달한 값 중 핵심 항목이다.

```json
{
  "canonical_values": [
    {"field": "product_id", "value": 129},
    {"field": "country", "value": "United States of America"},
    {"field": "gender", "value": "F"}
  ],
  "confirmed_product_id": 129,
  "metric_plan": {"metric": "revenue", "column": "AMOUNT_SOLD", "aggregate": "SUM"}
}
```

연도는 질문 원문과 연도 힌트로 전달한다. 아래는 같은 대화의 `RUNSQL` 이력에 기록된 SQL이다.

```sql
SELECT SUM(s.AMOUNT_SOLD) AS total_revenue
FROM SALES s
JOIN PRODUCTS p ON s.PROD_ID = p.PROD_ID
JOIN CUSTOMERS c ON s.CUST_ID = c.CUST_ID
JOIN COUNTRIES co ON c.COUNTRY_ID = co.COUNTRY_ID
JOIN TIMES t ON s.TIME_ID = t.TIME_ID
WHERE p.PROD_ID = 129
  AND co.COUNTRY_NAME = 'United States of America'
  AND c.CUST_GENDER = 'F'
  AND t.CALENDAR_YEAR = 2021;
```

상품 ID와 연도, 국가, 성별이 들어갔는지는 [시험 프로그램](../hybrid/tests/evidence.cjs)에서 생성 SQL과 기준값을 대조한다. 검토 Tool의 `metric_check` 하나로 모든 조건의 정확성을 판정하지 않는다.

## 4. 같은 Team에서 세 질문을 실행한다

`multi_agent_poc` 폴더의 SQLcl 또는 SQL*Plus 세션에서 실행한다. 독립된 질문마다 새 대화를 열고 다음 질문을 보내기 전에 이력을 확인한다.

```sql
-- 사전과 상품을 확인하고 판매 이력에서 독립 기준값을 계산한다.
@hybrid/08_product_lookup.sql

-- 동의어로 매출 조회
@hybrid/04_set_session.sql
SELECT AI AGENT 2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은?;
@hybrid/06_inspect.sql

-- 같은 상품의 표준명으로 매출 조회
@hybrid/04_set_session.sql
SELECT AI AGENT 2021년에 미국 여성 고객이 구매한 프로 메이플 배트의 총매출액은?;
@hybrid/06_inspect.sql

-- 상품 기준정보만 조회
@hybrid/04_set_session.sql
SELECT AI AGENT 남아공 크리켓 팀 유니폼의 상품 ID와 영문 상품명과 정가를 보여줘.;
@hybrid/06_inspect.sql
```

| 질문 | 실행된 SQL Tool | 기준 SQL과 일치한 답변 |
|---|---|---|
| 상품 129 동의어와 판매 조건 | `POC_H3_SALES_SQL` | 53,347.67 |
| 상품 129 표준명과 같은 조건 | `POC_H3_SALES_SQL` | 53,347.67 |
| 상품 41의 동의어로 정가 확인 | `POC_H3_PRODUCT_SQL` | `41 Team shirt 44.99` |

두 매출 질문은 생성된 SQL 원문까지 같았다. 기준 SQL에서 `SALES.PROD_ID = 129`와 판매 날짜 범위, 미국, 여성 조건을 직접 지정해 확인한 판매 이력은 268행이며 합계는 53,347.67이다. [세 질문의 실제 답변](./VALIDATION.md)에는 임의의 통화 단위가 붙지 않았다.

<a name="5-고객의-기존-상품-사전을-연결한다"></a>

## 5. 기존 상품 사전을 연결한다

`DATA_STANDARD`와 비슷한 사전이 있다면 아래 표에 따라 컬럼과 값을 대조한다. 표준화 함수는 `POC_STD_VALUE`와 `POC_STD_ALIAS`를 읽으므로 원래 사전과 연결하는 방법을 먼저 정한다.

| 이전 실습 | 현재 표준화 사전에서의 의미 |
|---|---|
| `PROD_ID` | `domain_key = 'product'` 영역의 `value_key`. 원천 상품 ID와 대조한다. |
| `STANDARD_VALUE` | `POC_STD_VALUE.db_value`와 `en_name`. 실제 `PRODUCTS.PROD_NAME`을 확인한다. |
| `TERM_KO` 중 `STANDARD` | `POC_STD_VALUE.ko_name`과 검색용 한글 별칭 |
| `TERM_KO` 중 `SYNONYM` | 같은 ID에 연결하는 `POC_STD_ALIAS.alias_text`. 검색용 정규화 값과 언어, 매칭 방식도 관리한다. |

기존 상품 사전을 사용할 때는 상품 ID의 누락, 상품명 변경, 정규화 뒤 여러 ID에 연결되는 표현을 점검한다. 한 상품의 동의어가 늘어도 Agent의 지침에 목록을 복사할 필요는 없다. 새 표현은 사전에 등록하고 표준명과 동의어가 같은 ID와 기준값을 반환하는지 시험한다.

현재 사전의 [생성 SQL](../reference_data/01_schema.sql)과 [한글 표현 등록 SQL](../reference_data/02_dictionary.sql)을 확인할 수 있다. [조회 전용 점검](../reference_data/06_check.sql)의 5번 쿼리는 한글 표현 144개를 상품 ID별로 보여준다.

LAB에서는 [이전 실습의 등록 자료](../legacy/annotation_info_table/scripts/prepare_data_standard.sql)와 현재 사전을 대조했다. 상품 72개와 한글 표현 144개가 모두 일치해 기존 데이터를 그대로 사용했다. `node hybrid/tests/run.cjs dictionary`는 등록 자료를 파일로 읽고 현재 사전과 함수의 결과를 비교한다. SQL 파일을 실행하지 않는다.

[이전 검색 전용 Agent의 구성과 당시 진단 기록](../legacy/annotation_info_table/README.md)에는 별도 Profile과 Team으로 `SHOWSQL`을 시도했던 과정이 남아 있다. 당시 실험의 미완료 상태와 현재 H3의 `RUNSQL` 시험은 [검증 기록](./VALIDATION.md)에서 구분한다.
