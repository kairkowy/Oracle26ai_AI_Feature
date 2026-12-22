# Oracle 멀티에이전트로 판매이력 조회하기

**[고객 구현 가이드](./docs/IMPLEMENTATION_GUIDE.md)** · [상품 한글명·동의어 검색](./docs/PRODUCT_SYNONYM_GUIDE.md) · [평가 지표와 결과](./docs/EVALUATION.md) · [구조도와 객체명](./docs/ARCHITECTURE.md) · [실행 가이드](./docs/RUNBOOK.md) · [검증 기록](./docs/VALIDATION.md)

서로 다른 조직에서 같은 판매 실적을 “매출액 합계”, “매상 총액”, “총 구매금액”으로 묻는다고 가정한다. Oracle Select AI Agent가 [표준화 사전과 업무 메타정보](./reference_data/README.md)를 사용해 같은 조건과 집계식으로 해석하는지 확인한다. 아래 질문에 대한 LAB의 답은 **6,063,776.96**이다. 판매 이력에는 통화 열이 없어 단위를 붙이지 않았다.

```sql
SELECT AI AGENT 야구용품을 구매한 미국 여성 고객의 총 구매금액은?;
```

실습을 직접 실행하려면 [설치 상태별 실행 절차](./docs/RUNBOOK.md#1-기존-lab에서-질문하기)를 따른다. 업무에 적용할 때는 [지표와 집계 기준](./docs/IMPLEMENTATION_GUIDE.md#1-업무-담당자와-정답의-기준을-정한다)을 먼저 정한다.

## 1. 무엇을 증명하려는가

`SELECT AI AGENT`로 질문하면 Team이 표준화, 조회, 검토를 순서대로 수행한다. PL/SQL 함수가 사전에서 확인한 업무 조건을 전달하고, Oracle Select AI가 SQL을 생성해 실행한다. 조회 대상은 SH의 상품, 판매, 고객, 국가, 날짜다. 업무 데이터 변경과 환율 변환은 제외한다.

조직별 차이는 질문의 표현에 반영한다. 조직 ID나 조직별 사전은 사용하지 않는다. 평가 기준은 두 가지다. **같은 질문을 반복하면 같은 SQL이 생성되는가?** **같은 뜻을 다르게 표현해도 같은 결과가 나오는가?** 표준화 함수와 SQL Tool의 [평가 방법과 측정 결과](./docs/EVALUATION.md)는 전체 Agent 시험과 구분해 기록했다.

### 전체 Agent 시험

[조직별 표현과 상품 동의어 시험](./docs/VALIDATION.md#조직별-표현과-상품-동의어를-사용한-전체-agent-시험)에서 `SELECT AI AGENT`로 일곱 질문을 실행했다. **답변 7개가 모두 기준 SQL과 일치했다.** 야구용품 전체 매출을 묻는 다섯 표현은 **6,063,776.96**, 2021년 특정 상품을 한글명과 동의어로 지정한 두 질문은 **53,347.67**을 반환했다.

일곱 질문 모두 SQL Tool의 `RUNSQL` 실행 이력이 한 건씩이었다. 세 Task가 각 Function Tool을 한 번씩만 호출한 질문은 **6/7**이었다. 한 질문에서는 조회 함수가 추가 `SHOWSQL` 요청을 차단했다. [실제 SQL과 판정 결과](./hybrid/tests/results/dictionary-20261222.json)

### 추가로 검증한 질문 유형

LAB에서 아래 항목도 별도로 시험했다. 시험마다 질문 구성이 달라 결과를 합산하지 않는다.

| 시험 항목 | 확인한 내용 | 통과한 질문 수 |
|---|---|---:|
| 일반화 능력 | 매출 합계, 판매 수량 순위, 국가별 평균, 특정 국가 제외, 분류별 증가율 | **5/5** |
| 판매 이력이 있는 기간의 조회 | 2021년 판매 수량 상위 5개 상품과 2020년 대비 2021년 분류별 증가율 | **2/2** |
| 매출액 기준 상품 순위 | 2021년 매출액 상위 5개 상품의 순위와 금액 | **1/1** |
| 상품 한글명과 동의어 검색 | 표준명과 동의어로 각각 조회한 매출액 2건, 상품 정보와 정가 조회 1건 | **3/3** |

“가장 많이 판매된 상품”은 판매 수량으로, “매출액이 가장 큰 상품”은 매출액으로 순위를 계산했다. 표의 결과는 [검증 기록](./docs/VALIDATION.md)에 수록된 질문에 한정된다.

### 상품 한글명과 동의어를 사용한 판매 이력 조회

> 2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은?

이 질문에서 “프로 단풍나무 야구방망이”는 “프로 메이플 배트”의 동의어다. 표준화 Task가 `POC_PRODUCT_RESOLVE`로 상품 ID 129를 확인한다. 조회 Task는 이 ID와 국가, 성별, 연도를 사용하고 검토 Task는 집계 결과를 확인한다. 두 표현으로 각각 질문했을 때 생성된 SQL 원문이 같았고, 두 답변 모두 판매 이력 268행의 합계인 **53,347.67**과 일치했다.

[상품 한글명·동의어 검색](./docs/PRODUCT_SYNONYM_GUIDE.md)은 이 POC의 표준화 단계다. SH 상품 72개에 맞춰 한글 표준명 72개와 동의어 72개를 만들어 [공통 사전에 등록했다](./reference_data/02_dictionary.sql). 이전 검색 실습의 별도 Team을 설치할 필요가 없다. [질문별 검증 기록](./docs/VALIDATION.md)

## 2. 질문에서 조회 결과까지

> 야구용품을 구매한 미국 여성 고객의 총 구매금액은?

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

LAB에 실습 객체가 준비되어 있으면 `multi_agent_poc` 폴더에서 SQLcl 또는 SQL*Plus의 같은 세션으로 아래 두 명령을 실행한다. 설치와 업데이트 절차는 [실행 가이드](./docs/RUNBOOK.md)에서 확인한다.

```sql
@hybrid/04_set_session.sql
SELECT AI AGENT 야구용품을 구매한 미국 여성 고객의 총 구매금액은?;
```

### 사용자 질문 예시 5개

1. 남아공 크리켓 팀 유니폼의 상품 ID와 영문 상품명과 정가를 보여줘.
2. 2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은?
3. 야구용품을 구매한 미국 여성 고객의 총 구매금액은?
4. 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL만 작성해줘. 실행하지 말아줘.
5. 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL을 설명해줘. 실행하지 말아줘.

0행이면 “조회 조건에 해당하는 데이터가 없습니다. 요청하신 정보가 현재 허용된 조회 범위에 없을 수도 있습니다.”라고 안내하도록 함수를 구성했다. 집계값 0과 `NULL`, SQL 오류는 따로 구분한다. 안내 문구는 실제 0행 질문과 함수 시험에서 확인했다.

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
| [전체 Agent 검증](./docs/VALIDATION.md) · [일반화 시험 데이터](./hybrid/tests/results/metric-review-20261221.json) | 12월 18일과 21일의 실제 실행과 한계 |
| [다음 검증 항목](./NEXT_STEPS.md) · [이전 Gate 구현](./docs/LEGACY_GATE_V2.md) | 추가 시험 범위와 기존 소스 |

[기존 상품 검색 실습과 진단 기록](./legacy/annotation_info_table/README.md) · [상위 Select AI Agent 문서](../README.md)
