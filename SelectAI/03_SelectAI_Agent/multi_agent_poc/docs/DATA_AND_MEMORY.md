# 데이터·표준화·메타정보·메모리

[고객 구현 가이드](./IMPLEMENTATION_GUIDE.md) · [POC 소개](../README.md) · [질문 하나 따라가기](./QUESTION_TO_ANSWER.md) · [표현별 평가 결과](./EVALUATION.md)

## 1. 원천 데이터는 무엇인가

상품을 설명하는 기준정보와 실제 판매가 발생한 이력은 용도가 다르다. “상품 ID와 정가”는 상품 기준정보에서 찾고, “매상 합계”는 판매 이력에서 계산한다. 고객과 국가, 날짜는 판매 이력의 조건이나 집계 기준을 해석할 때 연결한다.

![데이터 관계](../diagrams/data-model.svg)

| 테이블 | 내용 | 주요 연결·사용 컬럼 | 검증 당시 행 수 |
|---|---|---|---:|
| PRODUCTS | 상품명·정가·분류 | PROD_ID, PROD_NAME, PROD_LIST_PRICE, PROD_CATEGORY, PROD_SUBCATEGORY | 72 |
| SALES | 판매금액·판매수량 | PROD_ID, CUST_ID, TIME_ID, AMOUNT_SOLD, QUANTITY_SOLD | 918,843 |
| CUSTOMERS | 고객 성별과 국가 | CUST_ID, CUST_GENDER, COUNTRY_ID | 55,500 |
| COUNTRIES | 국가 기준정보 | COUNTRY_ID, COUNTRY_NAME | 35 |
| TIMES | 날짜·연도 | TIME_ID, CALENDAR_YEAR | 1,826 |

상품과 판매는 PROD_ID, 판매와 고객은 CUST_ID, 고객과 국가는 COUNTRY_ID, 판매와 날짜는 TIME_ID로 연결한다. SALES 한 행을 상품 한 개나 주문 한 건과 동일시하지 않는다. 월별 집계는 연도를 포함한 YYYY-MM로 구분한다.

LAB의 SH를 재사용한다. [표준화 사전과 메타정보 준비](../reference_data/README.md)에서 원천 데이터와 별도로 구성하는 실습 데이터를 확인할 수 있다. 설치가 끝난 뒤 업무 질문을 처리할 때 사전은 읽기만 한다. SH에 통화 컬럼이 없어 금액만 반환한다. 환율 변환은 지원하지 않는다.

## 2. 표준화는 표현을 실제 값에 연결한다

사용자는 “미국”, DB는 United States of America라는 값을 사용할 수 있다. “여자”와 코드 F도 같은 방식이다. 표준화 사전은 이 연결을 보관한다. 상품은 이름 번역만으로 특정하지 않고 실제 상품 ID까지 연결한다.

| 사용자 표현 | 연결 결과 | 쓰임 |
|---|---|---|
| 미국 | United States of America | 국가 필터 |
| 여자 | F | 성별 필터 |
| 야구용품 | Baseball | 상품분류 필터 |
| 프로 메이플 배트, 프로 단풍나무 야구방망이 | 상품 ID 129 | 표준명과 동의어가 같은 ID로 연결됨 |
| 남아공 크리켓 팀 유니폼 | 상품 ID 41 | 영문명이 Team shirt인 6개 상품 중 한 상품 |
| 매상 | revenue | 매출액 지표 해석 |

위 표에서 “매상”은 국가·성별처럼 DB 조건값에 연결되는 표현과 성격이 다르다. 업무 지표를 가리키는 용어이므로 질문 용어 정보로 관리한다.

“총 구매금액”은 `revenue`와 `SUM`으로 해석한다. SH 판매 이력에서만 적용하는 `POC_H3_CTX.business_hints`가 `POC_QUESTION_TERM`의 매출액과 합계 정의를 참조해 누락된 힌트를 채운다. [표현별 평가 결과](./EVALUATION.md)

표준화 사전은 영역, 기준값, 별칭으로 구성된다. 예를 들어 product 영역의 기준값은 상품 ID, 실제 DB 명칭, 한글명과 영문명을 구분해 저장한다. 한 기준값에 여러 별칭이 연결될 수 있고, 같은 영어명이 여러 상품에 연결될 수도 있다. 후자의 경우 실제 후보 중 하나를 사용자에게 확인한다.

`POC_STANDARD`가 용어 정규화·질문 검색·표시명 처리를 담당한다. POC_PRODUCT_RESOLVE는 사전에서 찾은 상품 ID로 PRODUCTS의 실제 명칭과 정가를 읽는다.

상품 영역의 `POC_STD_ALIAS` 288행 중 한글은 144행이다. `POC_STD_VALUE.value_key`는 상품 ID이고 `db_value`는 실제 상품명이다. SQL Tool의 `canonical_values`에는 확정된 숫자 ID를 전달한다. [상품 한글명·동의어 검색](./PRODUCT_SYNONYM_GUIDE.md)에서 이전 사전과의 대응 관계를 확인할 수 있다.

별칭을 추가하기 전후에 [표준화 사전 점검 SQL](./STANDARDIZATION_GUIDE.md#4-사전-변경-전후에-실행할-점검-sql)로 같은 표현이 여러 기준값에 연결되는지, 지표와 집계가 유지되는지 확인한다.

## 3. 메타정보는 조회의 의미와 규칙을 설명한다

“매상”이 매출액이라는 것을 알아도 어느 컬럼을 더할지, 어떤 테이블을 연결할지, 무엇을 한 행으로 볼지는 더 알아야 한다. 메타정보는 AI와 검토 프로그램이 사용할 이 업무 정의를 제공한다.

데이터셋 정의는 상품 기준정보와 판매 분석을 나눈다. 필드 정의는 매출액을 SALES.AMOUNT_SOLD에 연결하고 가능한 집계와 필요한 조인을 설명한다. 데이터셋별 필드 소속은 조회 범위 해석에 쓰인다. 현재 Hybrid 경로에서 이 메타정보 전체를 강제 검사기로 사용하지는 않는다. 상품 고유 키는 상품당 한 행이라는 기준을 검토할 때 사용한다.

기존 정책에는 조회·보고 행 수, 후보 수, 생성 재시도 같은 한도가 있다. 모든 정책/연산자 정의가 현재 Hybrid 경로에서 자동 강제되는 것은 아니다. 연산자·집계 정의와 한글 표시명도 기존 메타정보를 재사용한다. 다만 SQL 자체는 LLM이 생성하며, 모든 메타정보를 결정형 컴파일러로 변환하는 구조는 아니다. 주요 요구 추출·검토 프롬프트 일부는 PL/SQL 코드에 있다.


## 4. Oracle 상태 변수와 Agent 메모리

`POC_H3_STANDARD_TOOL` (표준화)에서 `DBMS_CLOUD_AI_AGENT.SET_VARIABLE`로 원문과 표준화 결과를 `poc_h3_standard_context`에 저장한다. 조회와 검토에 쓰는 `POC_H3_EXECUTE_TOOL`과 `POC_H3_REVIEW_TOOL`은 같은 실행의 `state_variables` (실행 상태 변수)에서 `GET_VARIABLE`로 이 JSON을 읽는다.

| JSON 필드 | 의미 |
|---|---|
| schema_version / context_id / revision | 전달 데이터 형식과 식별·후보 확정 버전 |
| original_question | 바꾸지 않은 원문 |
| status / needs_human | READY 또는 사용자 확인 필요 |
| bindings | 원래 표현, 표준화 영역·필드·실제 값 |
| question_hints / metadata | 기존 질문 용어와 데이터셋·필드·조인 정보 |
| product_resolution / confirmed_product_id | 실제 후보와 확정한 상품 ID |

`POC_H3_STANDARD_TOOL`과 `POC_H3_CONFIRM_TOOL` (후보 확정)은 전체 문맥을 저장하고 `receipt_version`, `status`, `context_id`, `revision`, `needs_human`, `context_sha256`, `context_chars`를 반환한다. 사용자 확인이 필요하면 실제 상품 후보인 `product_resolution`도 포함한다.

조회 Tool은 저장된 JSON을 UTF-8로 변환해 SHA-256을 다시 계산한다. 문맥 ID, 버전과 해시를 포함한 확인값 전체를 표준화 시점의 값과 비교한다. 실행 이력에서는 실제 SQL Tool의 `QUERY`에 질문 원문과 기준값이 포함됐는지도 확인한다.

확인값 계산은 SQL `STANDARD_HASH`와 `UTL_I18N.STRING_TO_RAW`를 사용한다. 추가 DBMS_CRYPTO 권한을 요구하지 않는다. [패키지 구현](./NATIVE_SQL.md#02_context_toolssql)에서는 VARCHAR2 32767바이트 안에서 전체 문맥을 변환할 수 있는지 먼저 확인한다. 초과하면 `CONTEXT_TOO_LARGE_FOR_RECEIPT` 오류를 반환하며, 일부만 잘라 해시하지 않는다.

실제 후보 확정 후에는 현재 `product_resolution`을 MATCH/한 건으로 맞춘다. 최초 제시 목록은 `offered_product_resolution`에 보존한다. 후보 목록에 포함된 ID라는 검사는 실제 사람의 응답을 증명하지 않는다. 실제 Human 대기·응답 이력이 별도로 필요하다.

Agent용 Profile은 conversation=false로 설정하고 Agent 프레임워크가 관리하는 실행 문맥을 사용한다. `short_term_memory_length`는 Task가 아닌 Agent 속성이며 30을 명시한다. Team long_term_memory_length는 1이다. SQL 프로파일도 별도 대화 이력을 끄고 현재 자연어 QUERY와 객체 정보를 사용한다.

실행 이력은 USER_AI_AGENT_TEAM_HISTORY, USER_AI_AGENT_TASK_HISTORY, USER_AI_AGENT_TOOL_HISTORY를 사용한다. 상태 변수는 실행 범위이며 사용자별 영구 정답 저장소나 이전 질문의 “그중”을 자동 해석하는 분석 메모리를 구현한 것은 아니다. Human 대기 중 상태 보존·재개는 해당 LAB에서 별도 검증할 항목이다.

이전 Gate 방식의 POC_V2_RUNS/EXECS는 새 실행의 상태 저장소로 사용하지 않는다.

### Oracle 객체 메타데이터

테이블과 열 이름, 데이터형, 기본 키와 외래 키, Comment와 Annotation은 Oracle이 관리하는 객체 정보다. SQL Tool용 Profile은 조회 가능한 SH 객체와 사용할 메타데이터를 정한다. LAB에서는 `PRODUCTS` 테이블의 `AI_TERM_SEARCH`와 `PROD_NAME` 열의 `AI_TERM_LOOKUP`에 상품 식별과 조인 기준을 기록했다. [설정 SQL](../reference_data/05_product_annotations.sql) · [객체와 Profile 조회](../reference_data/06_check.sql)

### 표준화·메타정보 테이블

2026년 12월 21일 LAB에서 확인한 13개 테이블의 합계는 **758행**이다. [테이블 정의](../reference_data/01_schema.sql) · [표준화 사전 691행](../reference_data/02_dictionary.sql) · [업무 정의와 공통 설정 67행](../reference_data/03_metadata.sql) · [공통 패키지와 함수](../reference_data/04_standard_api.sql)

| 테이블 | 주요 키·정보 | 건수 |
|---|---|---:|
| POC_STD_DOMAIN | domain_key, field_key. product/gender/country/category/currency 영역 | 5 |
| POC_STD_VALUE | (domain_key,value_key), db_value, ko_name, en_name | 117 |
| POC_STD_ALIAS | (domain_key,value_key,alias_text), alias_norm, language, match_mode | 469 |
| POC_QUESTION_TERM | term_key, term_text, term_kind, target_key. 지표·집계·동작 표현 | 100 |
| POC_AI_DATASET | dataset_key, base_from, description, unique_key_field | 2 |
| POC_AI_FIELD | field_key, sql_expression, data_type, field_kind, allowed_aggs, default_agg, required_join, description, dictionary_managed, standard_domain, label_ko | 13 |
| POC_AI_DATASET_FIELD | (dataset_key,field_key). 데이터셋별 허용 필드 | 19 |
| POC_AI_JOIN | (dataset_key,join_key), join_sql | 4 |
| POC_AI_OPERATOR | operator_key, sql_token, arity, data_types | 11 |
| POC_AI_AGGREGATE | aggregate_key, sql_template, label_prefix | 5 |
| POC_AI_POLICY | policy_key, number_value | 9 |
| POC_PROMPT | prompt_key, prompt_text, description | 1 |
| POC_SETTING | setting_key, setting_value, description. 기존 프로파일·통화 가정 | 3 |

기존 메타정보에는 통화 관련 가정이 있다. Hybrid는 SQL Tool에 원천 통화를 유추하거나 금액을 환산하지 말라는 `currency_note`를 전달한다.

## 5. 세 Task가 문맥과 조회 결과를 공유하는 방식

| Oracle 실행 변수 | 내용과 수명 |
|---|---|
| state_variables.poc_h3_request_exec | 최초 Task를 실행하는 Team의 실행 ID. 검토할 때 같은 실행인지 확인한다. |
| state_variables.poc_h3_standard_context | 원문·기준값·메타정보 전체 JSON. 표준화/후보 확정 시 갱신 |
| state_variables.poc_h3_context_written | 저장 시점의 문맥 ID, revision, 상태, 전체 JSON의 SHA-256과 길이가 담긴 확인값 |
| state_variables.poc_h3_sql_observation | 실제 RUN_TOOL 입력·원시 출력·결과 SHA-256. 같은 문맥/action의 재호출은 같은 관찰 사용 |

`POC_H3_CTX.execute_sql`은 저장된 문맥이 없거나 `READY` 상태가 아니거나 저장 시점의 확인값과 다르면 SQL Tool을 호출하기 전에 중단한다. 상품을 확정해 문맥이 바뀌면 기존 조회 결과를 지우고 새 버전의 확인값을 기록한다.

REVIEW_TOOL은 해당 실행의 문맥으로 자연어 입력을 재구성해 저장된 QUERY와 비교한다. Tool 이름과 action을 확인하고 원시 결과의 SHA-256을 다시 계산한다. 관찰값이 없으면 `SQL_OBSERVATION_MISSING`으로 중단한다. 재호출 시에도 같은 검사를 거친다. 해시는 전달 중 누락과 변경을 찾는 용도이며 상태 변수 전체를 덮어쓸 수 있는 주체를 인증하지는 않는다.

`POC_H3_REVIEW_TOOL`은 `context_receipt`, `native_sql_input`, `native_output_json`, `native_result_sha256`, `answer_text`를 반환한다. 전체 문맥을 LLM이 다시 작성할 필요가 없다. 내부 `RUN_TOOL`의 SQL Tool 호출이 별도 이력 행으로 보이지 않으면 같은 실행의 검토 결과와 조회 Tool의 확인값을 연결한다.

## 지표를 전달하고 확인하는 방법

`poc_h3_standard_context`에 저장하는 버전 2 문맥에는 단일 지표의 `metric_plan`이 들어간다. 상품 순위의 경우 열, 집계, 상품 ID, 정렬, 동점 기준과 개수가 포함된다. 이 값은 SQL Tool의 자연어 입력에도 포함된다. 검토 Tool은 호출 구간, 대화, 판매 Profile, 전체 입력을 이용해 `USER_CLOUD_AI_CONVERSATION_PROMPTS`에서 해당 SQL을 하나로 좁힌다. 이력 접근 권한과 보관 정책을 함께 검토한다. [실제 문맥 예시](./IMPLEMENTATION_GUIDE.md)
