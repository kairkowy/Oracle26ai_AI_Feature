# 사용자 정의 표준화 테이블을 참조하는 Agent 구현 시 주의사항

[POC 소개](../README.md) · [테이블과 메모리](./DATA_AND_MEMORY.md) · [SQL 설계 예시](./NATIVE_SQL.md) · [평가 결과](./EVALUATION.md)

> 야구용품을 구매한 미국 여성 고객의 총 구매금액은?

이 질문에 대한 조회 결과는 기준 SQL과 같은 **6,063,776.96**이었다. 그런데 사전이 반환한 `question_hints`에는 매출액(`revenue`)과 합계(`SUM`)가 모두 빠져 있었다. [LAB 시험 D](./EVALUATION.md)에서 SQL Tool은 힌트가 빠진 상태에서도 `SUM(s.AMOUNT_SOLD)`를 생성했다. 금액만 대조했다면 사전의 누락을 발견하기 어려웠다.

따라서 **사전에서 찾은 값, SQL Tool에 전달한 값, 실제 조회 결과**를 따로 확인한다. 아래 구현 설명은 [표준화 → 조회 → 검토 설계](./ARCHITECTURE.md)를 기준으로 한다. 시험 수치는 [기존 LAB 기록](./VALIDATION.md)에서 가져왔으며, 세 Task 구성은 아직 DB에서 재시험하지 않았다.

## 1. 표준화 사전을 어느 Tool에서 조회할지 정한다

이 POC에서는 [`DBMS_CLOUD_AI_AGENT.CREATE_TOOL`](./NATIVE_SQL.md#03_agentssql)로 `POC_N3_STANDARD_TOOL` (표준화)을 등록하고 Task의 `tools`에 지정한다. 이 Tool에 연결한 PL/SQL 함수가 기존 표준화 테이블을 조회한다. SQL Tool의 Profile (모델과 조회 대상 설정)에 테이블 이름을 추가하는 것만으로는 어떤 표현을 어떤 기준값으로 바꿀지 정해지지 않는다.

| 사용자 표현 | 참조할 정보 | SQL에 반영할 내용 |
|---|---|---|
| 미국, USA | `POC_STD_ALIAS` → `POC_STD_VALUE`, `country` 영역 | `COUNTRIES.COUNTRY_NAME`에 저장된 `United States of America` |
| 여성, 여자 | 같은 사전의 `gender` 영역 | `CUSTOMERS.CUST_GENDER`의 `F` |
| 야구용품 | 같은 사전의 `category` 영역 | `PRODUCTS.PROD_CATEGORY`의 `Baseball` |
| 매상, 매출액 | `POC_QUESTION_TERM`의 `revenue`와 `POC_AI_FIELD`의 필드 정의 | `SALES.AMOUNT_SOLD` |
| 합계, 총액 | `POC_QUESTION_TERM`의 `SUM`과 업무상 허용한 집계 | `SUM(s.amount_sold)` |

`POC_N3_STANDARD_FN`이 호출하는 `POC_N3_CTX.standardize`는 `POC_STANDARD.scan_question`에서 `bindings` (조건값)를 얻고, `POC_STANDARD.question_hints`에서 지표와 집계 등의 힌트를 얻는다.

“구매금액”을 “매출액”과 같은 지표로 쓸 수 있는지는 반품·할인 등의 업무 기준을 확인한 뒤 결정한다. 매출액으로 정의했다면 `POC_QUESTION_TERM`에서 “구매금액”이 `revenue`에, “총”이 해당 문맥에서 `SUM`에 연결되는지 각각 점검한다. “총”처럼 짧은 표현은 “총수량”과 “총매출”에서 서로 다른 지표와 결합하므로 문장 전체로 시험한다.

## 2. 같은 표현이 여러 기준값을 가리키는 경우를 처리한다

- **영역과 키를 함께 사용한다.** `POC_STD_DOMAIN`에서 영역과 필드를 확인하고, `POC_STD_ALIAS`와 `POC_STD_VALUE`를 연결할 때는 `domain_key`와 `value_key`를 함께 쓴다. 상품의 경우 `value_key`가 상품 ID를, `db_value`가 상품명을 담는다. 이름이 같은 상품은 ID로 구분한다.
- **짧은 별칭과 긴 표현이 겹치는지 확인한다.** 예를 들어 “미국 달러”가 통화만 뜻하는 질문에서 “미국”이 고객 국가 필터로도 들어가면 조회 범위가 달라진다. `match_mode` (매칭 방식)와 단어 경계를 확인하고, 영역을 결정할 수 없으면 사용자에게 뜻을 묻는다.
- **검색용 표현과 DB 값을 구분한다.** 공백과 대소문자를 정리한 `alias_norm`은 후보 검색에 사용한다. 필터에는 원천의 대소문자를 보존한 값을 쓴다. [LAB의 `SHOWSQL` 진단](./RETEST_20261126.md)에서는 `UPPER(country_name)`과 혼합 대소문자 값을 비교해 조건이 맞지 않는 사례가 있었다. [Profile 설정](./NATIVE_SQL.md#01_profilessql)과 [Oracle SQL 생성 지침](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/best-practices-for-select-ai-sql-generation.html)을 참고한다.
- **별칭 때문에 매출 행이 늘어나지 않게 한다.** 기준값 하나에 별칭이 세 개면 판매 행을 별칭 테이블에 직접 조인할 때 한 건이 세 건으로 늘어날 수 있다. 먼저 기준값이나 고유 ID를 확정하고 그 값으로 원천 데이터를 필터링한다.

| 상황 | 권장 처리 |
|---|---|
| 필수 조건을 해석하지 못함 | 누락된 조건을 버리고 전체 범위로 조회하지 않는다. 어떤 표현을 확인해야 하는지 사용자에게 알린다. |
| 원천에 존재하는 상품 후보 한 건 | `POC_PRODUCT_RESOLVE`로 실제 상품 ID와 이름을 확인한다. |
| `Team shirt`처럼 후보가 여러 건 | `NEEDS_CLARIFICATION` 상태에서 조회를 멈춘다. Human Tool (사용자 선택 요청)로 후보를 제시하고 `POC_N3_CONFIRM_TOOL`로 선택한 ID가 제시 목록에 있는지 검사한다. |
| 조건을 확정한 뒤 조회 결과가 0행 | “조회 조건에 해당하는 데이터가 없습니다. 요청하신 정보가 현재 허용된 조회 범위에 없을 수도 있습니다.”라고 안내한다. 사전 미등록, SQL 오류, `COUNT(*) = 0`과 구분한다. |

[LAB 함수 시험](../native/tests/results/context-contracts-20261126.json)에서는 복수 후보 판정과 제시하지 않은 ID의 거부를 확인했다. 실제 사용자의 응답을 기다렸다가 같은 대화에서 조회를 재개하는 과정은 추가 시험이 필요하다.

## 3. 표준화 결과를 조회 Tool에 정확히 전달한다

1. **Task (표준화)**에서 `POC_N3_STANDARD_TOOL`이 질문 원문, `bindings`, `question_hints`, 메타정보를 `SET_VARIABLE`로 `poc_standard_context`에 저장한다. `READY`만으로 모든 필수 조건을 찾았다고 판단할 수 없다. 예를 들어 “미국 제외”는 국가 값과 함께 제외 조건도 보존해야 한다.
2. **Task (조회)**에서 `POC_N3_EXECUTE_TOOL`이 `GET_VARIABLE`로 문맥을 읽는다. 문맥이 없거나 `READY` 상태가 아니거나 문맥 ID·버전·SHA-256이 저장 시점과 다르면 조회를 중단한다. 모델은 `P_ACTION` (처리 방식)만 선택한다. [`POC_N3_CTX.execute_sql`](./NATIVE_SQL.md#02_context_toolssql)은 내부 함수 `native_query`로 원문과 확정값을 담은 `QUERY`를 구성해 `RUN_TOOL`로 SQL Tool을 호출한다.
3. **Task (검토)**에서 `POC_N3_REVIEW_TOOL`이 원문과 기준값으로 다시 만든 질문을 `native_sql_input.QUERY`와 대조하고, `native_output_json`의 해시와 응답 형식을 검사한다. 해시가 같아도 잘못된 매핑이나 조인까지 검출할 수는 없다.

**정확성 시험**에서는 `SHOWSQL`로 생성된 SQL의 필터·조인·집계를 살펴보고, `RUNSQL`의 반환 행은 독립 기준 SQL과 비교한다. `SHOWSQL` 원문을 `RUNSQL`이 실제 실행한 SQL로 간주하지 않는다.

[LAB에서 Task가 성공으로 끝났는데도 필수 Tool의 이력이 빠진 사례](./FRAMEWORK_REVIEW_20261218.md)가 있었다. `instruction` (수행 지침)에 Tool 호출을 명시하고, [같은 실행 ID의 Task·Tool 이력](./NATIVE_SQL.md#06_inspectsql)에서 실제 호출과 입력을 확인한다.

### 운영 전 점검할 항목

- **실행 범위**를 확인한다. [Oracle 실행 변수](https://docs.oracle.com/en-us/iaas/autonomous-database-serverless/doc/runtime-configuration-teams.html)에서 세션에 설정한 값과 현재 실행의 값을 구분한다. 같은 연결로 고객 A와 B의 질문을 연속 처리했을 때 이전 상품 ID나 조회 결과가 섞이지 않는지 시험한다.
- **조회 권한**을 제한한다. 사전을 관리하는 계정과 읽는 계정의 권한을 구분한다. 상품용 Profile은 `PRODUCTS`만, 판매용 Profile은 SH 테이블 다섯 개만 `object_list`에 둔다. [`enforce_object_list`](https://docs.oracle.com/en-us/iaas/autonomous-database-serverless/doc/dbms-cloud-ai-package.html) 설정과 함께 DB 계정의 실제 조회 권한을 점검한다.
- **모델에 전달하는 정보**를 줄인다. SQL Tool의 `QUERY`에는 원문과 해당 질문에 필요한 기준값·힌트만 선별해 넣는다. 사전 전체를 프롬프트에 붙이지 않는다. 별칭과 설명은 데이터로 다루고, 지시문이나 실행할 SQL로 해석하지 않는다. 검토 Tool의 반환값과 이력에 포함된 원문·메타정보·조회 행도 민감정보 점검 대상이다.
- **사전 변경 이력**을 남긴다. 문맥의 `revision`은 상품 후보 확정 등으로 문맥이 바뀔 때 증가한다. 사전 배포 버전은 따로 기록하고, 별칭이나 집계 정의를 바꾸기 전후에 같은 질문 묶음으로 비교한다.

## 4. 사전 변경 전후에 실행할 점검 SQL

기존 LAB 사전을 읽는 점검 예시다. 두 쿼리는 사전이나 판매 데이터를 수정하지 않는다.

### 하나의 별칭이 가리키는 기준값 수

`alias_norm`이 같아도 언어와 `match_mode`에 따라 실제 매칭이 달라질 수 있다. 아래 결과는 검토할 후보 목록이다. 중복 상품명을 일괄 삭제하면 사용자가 선택할 수 있는 후보까지 사라진다.

```sql
-- ==========================================================
-- 4.1 같은 영역에서 여러 기준값을 가리키는 별칭 확인
-- POC_STD_ALIAS
-- ==========================================================

SELECT domain_key,
       alias_norm,
       COUNT(DISTINCT value_key) AS candidate_count
  FROM poc_std_alias
 GROUP BY domain_key, alias_norm
HAVING COUNT(DISTINCT value_key) > 1
 ORDER BY domain_key, alias_norm;
```

### 같은 뜻의 질문에서 빠진 조건과 집계 찾기

`SELECT AI AGENT`를 호출하기 전에 사전 함수의 출력부터 비교한다. 질문 A01과 D를 같은 지표로 정의한 업무에서 기대하는 값은 국가·성별·상품분류 세 조건과 `revenue`, `SUM`이다.

```sql
-- ==========================================================
-- 4.2 질문별 조건값과 지표·집계 힌트 비교
-- POC_STANDARD
-- ==========================================================

SET LONG 20000

WITH questions (id, question_text) AS (
  SELECT 'A01', '미국 여성 고객의 야구용품 매출액 합계를 알려줘.'
    FROM dual
  UNION ALL
  SELECT 'D', '야구용품을 구매한 미국 여성 고객의 총 구매금액은?'
    FROM dual
)
SELECT id,
       POC_STANDARD.scan_question(question_text)  AS standard_context,
       POC_STANDARD.question_hints(question_text) AS question_hints
  FROM questions
 ORDER BY id;
```

위 쿼리는 두 질문의 매핑만 비교한다. [다섯 질문 전체의 기존 측정값](../native/tests/results/sql-consistency-20261218.json)에서 조건값은 **5/5**, 지표와 집계까지 포함한 표준화는 **4/5**, 기준 SQL과의 결과 일치는 **5/5**였다. 변경 후에는 세 수치를 각각 비교한다. “미국 제외”, “매출액 평균”, “월별 매출액”처럼 의미가 달라지는 질문도 추가해 조건 방향, 집계 함수, 집계 단위가 실제로 바뀌는지 확인한다.
