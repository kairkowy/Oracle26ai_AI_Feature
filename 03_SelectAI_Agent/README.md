# Oracle Select AI Agent

Oracle AI Database 26ai에서 SQL과 문서 검색 도구를 사용하는 방법을 다섯 가지 예제로 살펴봅니다. 먼저 HR 데이터로 SQL Tool 사용법을 익히고, 제주 관광객의 카드 이용 이력을 분석합니다. 판매 이력 조회 POC에서는 세 Agent가 표준화, 조회, 검토를 맡습니다.

문서 검색은 준비한 데이터에 따라 선택합니다. 원본 PDF를 DB 서버에 보관하고 있다면 [폴더 저장 문서 예제](./Oracle26ai%20SelectAI%20Agent.md)를, 문서 조각과 벡터를 테이블에 저장해 두었다면 [테이블 저장 문서 예제](./SAIAgent-plsql4vectorsearch-example.md)를 사용합니다.

[예제별 데이터 준비](#예제별-데이터-준비) · [환경 구성 - 서버 및 DBMS 준비](./OnPremises_Setup.md) · [참조문서](#참조문서) · [RDF/OWL 그래프 활용 Deep NL2SQL](./multi_agent_poc/docs/DEEP_NL2SQL.md)

## [기본 개념과 아키텍처](./SelectAI%20Agent-overview.md)

Team(팀)은 Agent(에이전트)와 Task(작업)를 연결합니다. 세션에 Team을 지정하고 `SELECT AI AGENT`로 질문하면 Agent가 Task의 지침에 따라 Tool(도구)을 사용해 답합니다. AI Profile에는 사용할 모델과 연결 정보를 지정합니다.

[객체 구성도](./SelectAI%20Agent-overview.md#select-ai-agent-구조) · [질문부터 응답까지의 흐름](./SelectAI%20Agent-overview.md#select-ai-agent-실행-흐름) · [Team 실행 방법](./SelectAI%20Agent-overview.md#select-ai-agent-실행-방법)

## [SQL Tool 기본 Agent 예제](./Oracle26ai%20SelectAI%20Agent-HR.md)

> 유럽 지역 직원의 직무별 평균 급여와 직원 수를 알려줘.

HR 샘플 데이터로 SQL Tool `HR_SQL`을 구성합니다. 전체 직원 수를 먼저 조회한 뒤, 여러 테이블을 연결해 유럽 지역의 직무별 평균 급여와 직원 수를 구합니다. 두 답변을 각각 기준 SQL과 비교합니다.

## [관광 데이터 분석 Agent 예제](./SAIAgent-analytic-agent-example.md)

> 제주 관광객의 카드 결제 금액을 업종별로 합산해서 금액이 큰 순서로 보여줘.

SQL Tool로 업종별 결제 금액과 원본 행 수를 구합니다. 이미 집계된 자료라면 한 행에 여러 거래가 포함될 수 있어 행 수와 거래 건수를 구분합니다. 성별 카드 이용 금액을 분석하는 예제도 있어 준비한 테이블에 맞춰 선택할 수 있습니다.

## [RAG Agent 예제(폴더 저장 문서)](./Oracle26ai%20SelectAI%20Agent.md)

> 공공기관 소프트웨어 분리발주 대상 사업을 설명하고 근거가 된 PDF 파일명을 알려줘.

DB 서버 폴더에 있는 PDF를 청크(문서 조각)로 나누고 임베딩을 생성합니다. 내장 RAG Tool `SAIAGENT_RAG_TOOL`로 관련 청크를 검색한 뒤, 답변의 내용과 출처를 원본 PDF에서 확인합니다.

## [RAG Agent 예제(테이블 저장 문서)](./SAIAgent-plsql4vectorsearch-example.md)

> 검색된 문서 조각의 주요 내용을 요약하고 문서번호와 청크 ID를 함께 알려줘.

`RAG_TBL_V`에 저장된 문서 조각과 벡터를 재사용합니다. PL/SQL 함수 `VECTOR_SEARCH`를 사용자 정의 Tool `VECTOR_SEARCH_TOOL`로 등록하고, 답변에 나온 문서번호와 청크 ID로 원문을 조회합니다.

## [판매 이력 조회 멀티 에이전트 POC](./multi_agent_poc/README.md)

> **질문** 2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은?
>
> **LAB Agent 답변** `53347.67`

[상품 표준명](./multi_agent_poc/docs/PRODUCT_SYNONYM_GUIDE.md)인 “프로 메이플 배트”로 바꿔 물어도 같은 상품 ID 129로 조회해 **53,347.67**을 반환했습니다. [질문별 생성 SQL과 조회 결과](./multi_agent_poc/README.md#사용자-질문-예시-5개)

<details>
<summary>프로 단풍나무 야구방망이 매출액 조회 SQL과 결과</summary>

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

</details>

`POC_H3_CHAIN_TEAM`에서는 세 Agent가 질문 표준화, 데이터 조회, 결과 검토를 차례로 수행합니다. 조직마다 다르게 묻는 “매출액 합계”와 “매상 총액”을 [공통 표준화 사전](./multi_agent_poc/reference_data/README.md)으로 해석합니다.

[평가 지표와 결과](./multi_agent_poc/docs/EVALUATION.md)에서는 같은 질문을 반복했을 때 생성된 SQL 원문이 일치하는지 확인합니다. 같은 뜻을 다르게 표현한 질문은 조회 조건과 집계식, 최종 답변을 기준 SQL과 대조합니다.

[구조도와 객체 이름](./multi_agent_poc/docs/ARCHITECTURE.md) · [실행 검증 기록](./multi_agent_poc/docs/VALIDATION.md)

## [RDF/OWL 그래프 활용 Deep NL2SQL](./multi_agent_poc/docs/DEEP_NL2SQL.md)

기존 판매이력 POC의 표준화 사전을 RDF/OWL 그래프로 구축합니다. Select AI Agent는 RDFS·OWL 추론으로 질문에 필요한 업무 개념과 채널 코드를 찾아 Select AI에 전달하고, LAB 판매이력에서 생성 SQL을 실행합니다.

[도메인·비도메인 질문과 LAB 검증 결과](./multi_agent_poc/docs/DEEP_NL2SQL_QUESTION_RESULTS.md)

## 예제별 데이터 준비

실행할 예제에 필요한 데이터만 준비합니다. HR 샘플 스키마, 관광 원본 데이터, PDF와 ONNX 모델 파일은 이 폴더에 포함되어 있지 않습니다.

| 예제 | 필요한 데이터와 객체 | 먼저 확인할 사항 |
| --- | --- | --- |
| [SQL Tool 기본 Agent 예제](./Oracle26ai%20SelectAI%20Agent-HR.md#사전-준비) | HR 샘플 테이블 7개 | 조회 권한과 기본 키·외래 키를 확인합니다. Annotation을 준비한 경우에만 사용합니다. |
| [관광 데이터 분석 Agent 예제](./SAIAgent-analytic-agent-example.md#준비한-데이터에-따라-실습-선택) | 업종별 분석은 `TOUR_HIST_TBL`, 성별 분석은 `TOUR_HIST_TBL_ENG` | 결제 금액의 단위와 한 행이 의미하는 범위를 확인합니다. |
| [RAG Agent 예제(폴더 저장 문서)](./Oracle26ai%20SelectAI%20Agent.md#1-db-서버의-pdf-폴더-연결) | PDF, `DOC_DIR`, `MULTILINGUAL_E5_SMALL` | DB 서버에서 파일을 읽을 수 있는지, 임베딩 모델의 출력 차원이 인덱스 설정과 일치하는지 확인합니다. |
| [RAG Agent 예제(테이블 저장 문서)](./SAIAgent-plsql4vectorsearch-example.md#사전-준비) | `RAG_TBL_V`와 문서 벡터를 생성할 때 사용한 임베딩 모델 | 문서번호, 청크 ID, 내용, 벡터 컬럼과 질의 벡터의 차원을 확인합니다. |
| [판매 이력 조회 멀티 에이전트 POC](./multi_agent_poc/docs/DATA_AND_MEMORY.md) | SH의 `PRODUCTS`, `SALES`, `TIMES`, `CUSTOMERS`, `COUNTRIES`와 `POC_STD_*` 사전 | SH를 재사용합니다. [사전과 메타정보 준비 SQL](./multi_agent_poc/reference_data/README.md)에서 예제 데이터와 Annotation 설정을 확인합니다. |
| [RDF/OWL 그래프 활용 Deep NL2SQL](./multi_agent_poc/docs/DEEP_NL2SQL.md#lab-준비) | LAB 계정의 SH 판매이력 테이블 `SALES`, `PRODUCTS`, `CUSTOMERS`, `COUNTRIES`, `TIMES`, `CHANNELS`와 기존 표준화 사전·업무 메타정보 | [표준화 데이터 준비](./multi_agent_poc/reference_data/README.md)를 참고하고, `LAB.CHANNELS`에 Internet 채널이 있는지 확인합니다. [RDF/OWL 그래프와 추론 데이터](./multi_agent_poc/docs/DEEP_NL2SQL_DB_TO_RDF_OWL.md)는 설치 SQL이 이 원천 데이터로 생성합니다. |

## [환경 구성 - 서버 및 DBMS 준비](./OnPremises_Setup.md)

실습을 실행하기 전에 서버에서 LLM에 연결할 수 있는지, 대상 PDB에서 필요한 패키지와 데이터를 사용할 수 있는지 확인합니다. 상세 문서에는 서버 설정과 DBMS 점검 SQL, [실습 객체 정리 절차](./OnPremises_Setup.md#6-재실행과-실습-정리)가 있습니다.

| 구분 | 준비와 점검 |
| --- | --- |
| 서버 | 예제에 사용할 Ollama 모델을 준비하고 DB 서버에서 LLM 주소와 포트에 접근할 수 있는지 확인합니다. 프록시를 사용한다면 [Ollama·Nginx 구성](../02_SelectAI/99_SelectAI_ETC/Ollama_Proxy_Config.md)을 참고합니다. |
| DBMS | [버전과 지원 범위](./OnPremises_Setup.md#1-지원-버전과-환경-구분)를 확인한 뒤 [패키지 설치와 계정 권한](./OnPremises_Setup.md#2-패키지-설치와-계정-권한)을 점검합니다. LLM 연결에 필요한 ACL과 Wallet도 확인합니다. |
| 실행 확인 | SQLcl 또는 SQL*Plus로 실습 PDB에 접속합니다. `SELECT AI CHAT`으로 연결을 확인한 뒤 예제별 Team을 구성하고 [실행 이력](./OnPremises_Setup.md#5-실행-이력과-문제-확인)에서 Tool의 입력과 출력을 대조합니다. |

## [고객 구현 가이드](./multi_agent_poc/docs/IMPLEMENTATION_GUIDE.md)

판매 이력 조회 예제에 맞춰 표준화 사전과 메타정보를 구성합니다. Task 사이에 조회 조건이 정확히 전달되는지 확인하고, 실제 업무 질문으로 답변을 검증합니다.

## 참조문서

- **기본 개념과 지원 범위** — [26ai Select AI 사용자 가이드](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/index.html) · [Select AI·Agent 기능 지원표](https://docs.oracle.com/en/database/oracle/oracle-database/26/saicm/index.html)
- **설치와 권한** — [온프레미스 DBMS_CLOUD 설치](https://docs.oracle.com/en/database/oracle/oracle-database/26/sutil/installing-dbms_cloud.html) · [Agent 사전 조건과 권한](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/prerequisites-using-select-ai-agent.html)
- **객체 구성과 실행 이력** — [Agent 패키지](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/select-ai-agent-pl-sql-package.html) · [조회 뷰](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/dbms_cloud_ai_agent-views.html)
- **관련 실습** — [Select AI 소개 및 실습](../02_SelectAI/01_SelectAI_Intro_Lab/README.md) · [Select AI RAG 실습](../02_SelectAI/02_SelectAI_RAG/SelectAI_RAG.md)

단일 Agent 예제 4개는 문서와 코드 수준에서 검토했습니다. 판매 이력 조회 멀티 에이전트 POC는 [LAB에서 실행한 질문과 결과](./multi_agent_poc/docs/VALIDATION.md)를 함께 제공합니다.

[Select AI 전체 실습](../02_SelectAI/README.md)
