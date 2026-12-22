# 조직마다 다른 질문을 표준화 사전으로 해석하기

[판매 이력 조회 POC](../README.md) · [고객 구현 가이드](../docs/IMPLEMENTATION_GUIDE.md) · [실행 가이드](../docs/RUNBOOK.md) · [시험 기록](../docs/VALIDATION.md)

같은 판매 실적을 두고 한 조직에서는 “매출액 합계”, 다른 조직에서는 “매상 총액”이라고 묻는다고 가정한다. 이 실습은 **질문에 쓰인 표현만 바꾸고** 데이터, 조회 범위와 계산 기준을 고정한다. 조직 이름이나 조직 ID를 입력받지 않는다. 조직별 접근 권한이나 조직별로 다른 계산식은 이번 시험 범위에 들어가지 않는다.

## 1. 질문을 같은 업무 조건으로 연결한다

| 구분 | 실제 질문 | 확인할 표현 |
|---|---|---|
| A01 | 미국 여성 고객의 야구용품 매출액 합계를 알려줘. | 매출액 합계 |
| B | 미국 여자 고객의 야구용품 매상 총액은? | 여자, 매상 총액 |
| C | USA 여성 고객의 Baseball 매출 합계는? | USA, Baseball, 매출 합계 |
| D | 야구용품을 구매한 미국 여성 고객의 총 구매금액은? | 총 구매금액 |
| E | 미국 여성 야구용품 총매출 | 총매출 |

다섯 질문의 기준은 전체 기간, 국가 `United States of America`, 성별 `F`, 상품군 `Baseball`, 집계식 `SUM(SALES.AMOUNT_SOLD)`이다. [독립 기준 SQL](./06_check.sql)로 LAB의 판매 이력을 집계하면 **6,063,776.96**이다.

[![질문 B와 C에서 표준값과 업무 정의를 찾고 원천 데이터를 조회하는 과정](../diagrams/dictionary-flow.svg)](../diagrams/dictionary-flow.svg)

B를 예로 들면 Task (표준화)가 다음 두 종류의 정보를 찾는다.

| 질문에 쓴 표현 | 참조하는 테이블 | Task (조회)에 전달할 의미 |
|---|---|---|
| 미국, 여자, 야구용품 | `POC_STD_DOMAIN`, `POC_STD_ALIAS`, `POC_STD_VALUE` | 국가, 성별, 상품군의 실제 DB 값 |
| 매상, 총액 | `POC_QUESTION_TERM`, `POC_AI_FIELD` | `revenue`와 `SUM`을 선택해 `SALES.AMOUNT_SOLD` 합산 |

D의 “총 구매금액”은 SH 판매 이력에서 매출액 합계를 뜻한다고 정했다. `POC_H3_CTX.business_hints`가 사전의 “매출액”과 “합계” 정의를 참조해 이 표현을 처리한다. 할인이나 반품으로 구매금액과 매출액이 달라지는 업무라면 지표를 따로 정의한다. 같은 표현에 두 뜻이 있고 질문만으로 구분할 수 없다면 먼저 사용자에게 뜻을 확인한다.

## 2. 실습 환경에 맞게 준비한다

SQLcl 또는 SQL*Plus에서 `multi_agent_poc` 폴더를 기준으로 실행한다. SQL 파일은 UTF-8이다.

**이미 설치된 LAB**에서는 아래 파일만 실행해 사전과 업무 정의, 상품별 한글 표현 144개, Oracle 객체 정보와 기준 금액을 확인한다. 조회만 수행하며 모델을 호출하지 않는다.

```sql
@reference_data/06_check.sql
```

**새 실습 스키마**에서는 [SH 데이터 준비](../../../02_SelectAI/01_SelectAI_Intro_Lab/SampleDataConfig.md)를 참고해 `PRODUCTS`, `SALES`, `CUSTOMERS`, `COUNTRIES`, `TIMES`를 같은 계정에 준비한다. 이 실습의 상품 ID와 영문명이 일치하는지 먼저 확인한다. 상품이나 기간이 다른 데이터셋에서는 사전과 기준 SQL을 해당 데이터에 맞춰야 한다.

| 순서 | 파일 | 수행하는 일 |
|---|---|---|
| 1 | [테이블과 인덱스 생성](./01_schema.sql) | 원천 5개와 객체명 중복을 확인하고 사전 4개, 업무 메타정보와 공통 설정 9개를 만든다. |
| 2 | [표준화 예제 데이터 등록](./02_dictionary.sql) | 영역 5개, 기준값 117개, 별칭 469개, 질문 용어 100개를 등록한다. 상품 72개의 ID와 영문명, 한글 표현 쌍을 대조한다. |
| 3 | [업무 메타정보 등록](./03_metadata.sql) | 데이터셋, 필드, 조인, 집계, 정책과 공통 설정 67행을 등록한다. |
| 4 | [공통 패키지와 상품 검색 함수 생성](./04_standard_api.sql) | `POC_STANDARD`와 `POC_PRODUCT_RESOLVE`를 컴파일하고 상태를 확인한다. |
| 5 | [상품 Annotation 설정](./05_product_annotations.sql) | 현재 설명을 보관한 뒤 상품 테이블과 영문 상품명 열에 설명을 등록한다. |
| 6 | [조회 전용 점검](./06_check.sql) | 사전과 업무 정의, 실제 객체 정보, SQL Tool용 Profile 설정 및 두 기준값을 확인한다. |

DDL을 실행하면 앞선 변경이 커밋된다. 등록 파일은 각각 끝에서 커밋한다. 별도 설치 세션을 사용하고 오류가 발생하면 완료된 단계와 `USER_ERRORS`를 확인한다. 기존 사전에 새 데이터를 합칠 때는 아래 초기화 절차를 건너뛰고 [중복과 충돌 점검](../docs/STANDARDIZATION_GUIDE.md)부터 진행한다.

```sql
-- 새 실습 스키마에서만 실행한다.
@reference_data/01_schema.sql
@reference_data/02_dictionary.sql
@reference_data/03_metadata.sql
@reference_data/04_standard_api.sql
```

5단계의 두 Annotation은 같은 이름의 기존 값을 덮어쓴다. [4절](#4-oracle-객체-메타데이터와-업무-메타정보를-확인한다)에서 설명을 검토하고 적용한다. 이후 [Profile 준비와 Agent 설치](../docs/RUNBOOK.md#4-다른-실습-환경에서-처음-설치하기)를 진행한다. `@install.sql`은 이 폴더의 SQL을 자동 실행하지 않는다. Profile을 준비하기 전에는 6단계의 Profile 조회 결과가 비어 있을 수 있다.

## 3. 합성한 상품 표현을 실제 상품과 연결한다

처음에는 SH 상품 72개에 한글 표준명과 동의어를 하나씩 만들어 [상품 사전 등록 자료](../legacy/annotation_info_table/scripts/prepare_data_standard.sql)에 담았다. 이렇게 만든 144개 표현을 공통 사전에 옮겼다. 판매 이력은 SH 데이터를 그대로 사용한다. 현재 설치에는 이전 실습의 `DATA_STANDARD` 테이블이 필요하지 않다.

```sql
-- 하나의 상품 ID에 한글 표준명과 동의어가 함께 연결되는지 확인한다.
SELECT v.value_key AS prod_id, v.db_value AS prod_name, v.ko_name,
       a.alias_text, a.alias_norm
  FROM poc_std_value v
  JOIN poc_std_alias a
    ON a.domain_key = v.domain_key AND a.value_key = v.value_key
 WHERE v.domain_key = 'product' AND v.value_key = '129' AND a.language = 'KO'
 ORDER BY a.alias_text;
```

| 상품 ID | 영문명 | 한글 표준명 | 질문에 쓸 수 있는 표현 | 비교용 표현 |
|---|---|---|---|---|
| 129 | Pro Maple Bat | 프로 메이플 배트 | 프로 단풍나무 야구방망이 | 프로단풍나무야구방망이 |
| 129 | Pro Maple Bat | 프로 메이플 배트 | 프로 메이플 배트 | 프로메이플배트 |

실제 [등록 SQL](./02_dictionary.sql) 중 두 행이다. `alias_norm`은 검색용 값이다. 원문과 표준명은 그대로 보관한다.

```sql
INSERT INTO POC_STD_ALIAS (DOMAIN_KEY, VALUE_KEY, ALIAS_TEXT, ALIAS_NORM, LANGUAGE, MATCH_MODE)
VALUES ('product', '129', '프로 단풍나무 야구방망이', '프로단풍나무야구방망이', 'KO', 'PHRASE');
INSERT INTO POC_STD_ALIAS (DOMAIN_KEY, VALUE_KEY, ALIAS_TEXT, ALIAS_NORM, LANGUAGE, MATCH_MODE)
VALUES ('product', '129', '프로 메이플 배트', '프로메이플배트', 'KO', 'PHRASE');
```

Task (표준화)가 `POC_PRODUCT_RESOLVE`로 상품을 확인하고 `confirmed_product_id`와 `canonical_values`에 숫자 `129`를 담는다. SQL Tool은 확정된 상품 ID로 필터링한다. 별칭을 판매 행에 직접 조인하면 한 상품에 연결된 표현 수만큼 매출이 중복될 수 있다. “야구용품”처럼 상품군만 지정한 경우에는 `PROD_CATEGORY`만 제한한다. [상품명이 여러 ID와 연결되는 경우](../docs/PRODUCT_SYNONYM_GUIDE.md)

## 4. Oracle 객체 메타데이터와 업무 메타정보를 확인한다

**Oracle 객체 메타데이터**에는 테이블과 열 이름, 데이터형, 키와 제약 조건, Comment, Annotation이 있다. LAB의 `POC_N3_PRODUCT_PROFILE`과 `POC_N3_SALES_PROFILE`은 `annotations`, `comments`, `constraints`, `enforce_object_list`가 모두 `true`다. SQL Tool의 조회 대상은 각각 `PRODUCTS` 한 개와 SH 테이블 다섯 개다.

```sql
-- 기존 값을 먼저 확인해 보관한다.
SELECT object_name, column_name, annotation_name, annotation_value
  FROM user_annotations_usage
 WHERE object_name = 'PRODUCTS'
   AND annotation_name IN ('AI_TERM_SEARCH', 'AI_TERM_LOOKUP');

-- 새 환경에서 두 설명을 검토한 뒤 테이블 소유자로 실행한다.
@reference_data/05_product_annotations.sql
```

| 대상 | Annotation | SQL 생성에 필요한 설명 |
|---|---|---|
| `PRODUCTS` | `AI_TERM_SEARCH` | 상품군(`PROD_CATEGORY`)과 하위 분류(`PROD_SUBCATEGORY`)를 구분한다. 특정 상품은 확정된 ID로 제한하며 `SALES`와는 `PROD_ID`로 연결한다. |
| `PRODUCTS.PROD_NAME` | `AI_TERM_LOOKUP` | 영문명의 대소문자를 보존한다. 같은 영문명으로 여러 상품이 존재할 수 있다. |

`Baseball`은 상품군이다. 이 상품군에 속한 상품 21개의 하위 분류에는 `Bats`, `Baseballs` 등 여섯 값이 있다. 두 열을 바꿔 쓰면 집계식이 맞아도 결과가 비어 있을 수 있다. SH 예제에는 다섯 상품군을 모두 Annotation에 명시했다. 다른 데이터셋에서는 [점검 SQL](./06_check.sql)로 실제 분류를 확인한 뒤 설명을 맞춘다. 상품명과 동의어는 사전에서 관리한다.

**업무 메타정보**는 현업에서 쓰는 지표와 실제 열, 사용할 수 있는 집계와 조인 경로를 정의한다. 예를 들어 `POC_AI_FIELD`에서 매출액과 판매 수량은 다음처럼 구분된다.

```sql
SELECT field_key, sql_expression, allowed_aggs, default_agg
  FROM poc_ai_field
 WHERE field_key IN ('revenue', 'quantity')
 ORDER BY field_key;
```

| 지표 | 실제 열 | 허용 집계 | 기본 집계 |
|---|---|---|---|
| quantity | S.QUANTITY_SOLD | SUM,AVG,MIN,MAX | SUM |
| revenue | S.AMOUNT_SOLD | SUM,AVG,MIN,MAX | SUM |

`POC_AI_DATASET`, `POC_AI_DATASET_FIELD`, `POC_AI_JOIN`에서 데이터셋과 허용 필드, 조인 관계를 확인한다. `POC_SETTING`과 `POC_PROMPT`는 공통 패키지의 참조 데이터다. H3에서 사용하는 Agent 지시는 [Agent 등록 SQL](../hybrid/03_agents.sql)에 있다. 원천에 통화 열이 없어 H3는 금액에 단위를 붙이거나 환산하지 않는다.

## 5. 업무 질문으로 검증한다

```sql
-- 아래와 같이 각 질문을 새 대화에서 실행한다.
@hybrid/04_set_session.sql
SELECT AI AGENT 미국 여자 고객의 야구용품 매상 총액은?;

@hybrid/04_set_session.sql
SELECT AI AGENT 2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은?;
```

1. 같은 의미의 질문을 묶어 조건과 집계식을 먼저 정한다. 전체 상품군과 특정 상품은 서로 다른 기준 SQL을 사용한다.
2. 질문마다 새 Team 실행과 Task 세 개를 확인한다. 표준화 결과가 SQL Tool의 `QUERY`에 전달됐는지 확인한다.
3. `RUNSQL`의 생성 SQL에서 조인, 조건, 집계식을 확인하고 최종 답변과 기준값을 대조한다. 결과 열의 별칭 차이는 허용한다.
4. 뜻이 다른 질문도 함께 시험한다. 판매 수량과 매출액이 서로 다른 열로 계산되는지 보고, 사전에 추가하지 않은 새 질문으로 [일반화 능력](../docs/VALIDATION.md#판매-수량과-매출액을-구분하는-일반화-시험)을 별도로 평가한다.

[실행 이력 점검](../docs/RUNBOOK.md) · [전체 Agent 시험 결과](../docs/VALIDATION.md#조직별-표현과-상품-동의어를-사용한-전체-agent-시험) · [테이블별 역할과 메모리](../docs/DATA_AND_MEMORY.md) · [Oracle의 데이터와 메타데이터 설명](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/data-and-metadata-concepts.html)
