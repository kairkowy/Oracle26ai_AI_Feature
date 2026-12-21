# Oracle Select AI Agent

자연어 질문으로 테이블을 조회하거나 문서에서 답변의 근거를 찾는 실습입니다. 먼저 [온프레미스 환경 구성](./OnPremises_Setup.md)에서 실습 환경을 점검하고 [기본 개념과 아키텍처](./SelectAI%20Agent-overview.md)에서 Agent, Task, Tool, Team의 관계를 확인합니다.

> 온프레미스 Oracle AI Database 26ai에서는 [기능 지원표](https://docs.oracle.com/en/database/oracle/oracle-database/26/saicm/index.html)의 **Oracle AI Database 23.26.1** 열을 기준으로 Agent와 내장 RAG 지원 여부를 확인합니다. 23.7+ 열과 지원 범위가 다릅니다.

## 문서 안내

| 실습 | 질문 예시 | 사용할 Tool과 확인할 내용 |
| --- | --- | --- |
| [SQL Tool 기본 Agent 예제](./Oracle26ai%20SelectAI%20Agent-HR.md) | 유럽 지역 직원의 직무별 평균 급여와 직원 수는? | SQL Tool `HR_SQL`로 단일 테이블 조회부터 여러 테이블의 JOIN까지 실습합니다. |
| [관광 데이터 분석 Agent 예제](./SAIAgent-analytic-agent-example.md) | 제주 관광객의 카드 결제 금액이 큰 업종은? | SQL Tool로 업종별 결제 금액과 원본 행 수를 집계하고, 별도 예제에서 성별 합계를 구합니다. |
| [RAG Agent 예제(폴더 저장 문서)](./Oracle26ai%20SelectAI%20Agent.md) | PDF에서 질문의 근거가 되는 내용과 파일명은? | 내장 RAG Tool `SAIAGENT_RAG_TOOL`로 폴더에서 적재한 문서를 검색합니다. |
| [RAG Agent 예제(테이블 저장 문서)](./SAIAgent-plsql4vectorsearch-example.md) | 답변을 뒷받침하는 문서번호와 청크 ID는? | 사용자 정의 Tool `VECTOR_SEARCH_TOOL`로 테이블에 저장한 문서 조각과 벡터를 검색합니다. |
| [판매 이력 조회 멀티 에이전트 POC](./multi_agent_poc/README.md) | 같은 상품의 한글 표준명과 동의어로 물으면 매출이 같을까? | [표준화 사전](./multi_agent_poc/docs/PRODUCT_SYNONYM_GUIDE.md)에서 상품 ID를 확인하고 판매 이력 조회와 검토를 순서대로 실행합니다. [고객 구현 가이드](./multi_agent_poc/docs/IMPLEMENTATION_GUIDE.md) · [검증 기록](./multi_agent_poc/docs/VALIDATION.md) |

## 권장 학습 순서

1. **Agent를 처음 구성할 때**는 [SQL Tool 기본 Agent 예제](./Oracle26ai%20SelectAI%20Agent-HR.md)에서 Team을 지정하고 `SELECT AI AGENT`로 질문한 뒤 Tool의 실행 결과를 기준 SQL과 비교합니다.
2. **업무 데이터를 분석할 때**는 [관광 데이터 분석 Agent 예제](./SAIAgent-analytic-agent-example.md)에서 집계 기준과 정렬 순서를 검증합니다. 질문에 포함된 상품명과 동의어까지 처리하려면 [판매 이력 조회 멀티 에이전트 POC](./multi_agent_poc/README.md)를 참고합니다.
3. **문서를 검색할 때**는 보유한 자료에 맞춰 예제를 선택합니다. 원본 PDF가 있으면 [RAG Agent 예제(폴더 저장 문서)](./Oracle26ai%20SelectAI%20Agent.md), 문서 조각과 벡터를 이미 적재했다면 [RAG Agent 예제(테이블 저장 문서)](./SAIAgent-plsql4vectorsearch-example.md)를 진행합니다. 두 실습은 각각 독립적으로 실행할 수 있습니다.

Select AI를 처음 사용하는 경우 [Select AI 소개 및 실습](../01_SelectAI_Intro_Lab/README.md)에서 환경 구성과 데이터 준비를 먼저 진행합니다.

## 실습 전 준비

이 폴더의 예제는 Oracle AI Database 26ai와 Ollama 기반 LLM 연결 구성을 사용합니다. 예제별로 사용하는 모델과 데이터가 다르므로 해당 문서의 설정을 확인합니다.

| 구분 | 확인 사항 |
| --- | --- |
| 데이터베이스와 권한 | 실습 환경에서 `DBMS_CLOUD_AI`와 `DBMS_CLOUD_AI_AGENT`를 사용할 수 있는지, 실습 계정에 필요한 패키지 실행 권한과 데이터 접근 권한이 있는지 확인합니다. |
| LLM 연결 | 데이터베이스에서 Ollama 서비스에 접근할 수 있도록 네트워크와 프록시를 구성하고, 예제에서 사용할 모델을 준비합니다. [Ollama·Nginx 프록시 구성](../99_SelectAI_ETC/Ollama_Proxy_Config.md)을 참고합니다. |
| 실행 도구 | SQL과 PL/SQL 스크립트를 실행할 수 있는 SQL 클라이언트를 준비합니다. |

원본 관광 데이터, PDF, HR 샘플 스키마와 ONNX 모델은 이 폴더에 포함되어 있지 않습니다. 각 예제의 사전 준비에서 실제 데이터·모델의 존재와 구조를 확인합니다.

### 예제별 데이터 준비

| 예제 | 필요한 데이터·객체 |
| --- | --- |
| [SQL Tool 기본 Agent 예제](./Oracle26ai%20SelectAI%20Agent-HR.md) | HR 샘플 테이블 7개, SELECT 권한과 기본 키·외래 키 정보. Annotation은 준비한 경우에 활용합니다. |
| [관광 데이터 분석 Agent 예제](./SAIAgent-analytic-agent-example.md) | 업종별 분석에는 `LABADMIN.TOUR_HIST_TBL`, 성별 분석에는 `LABADMIN.TOUR_HIST_TBL_ENG`를 사용합니다. 선택한 실습의 테이블만 준비합니다. |
| [RAG Agent 예제(폴더 저장 문서)](./Oracle26ai%20SelectAI%20Agent.md) | DB 서버의 PDF, 폴더를 가리키는 `DOC_DIR`, `MULTILINGUAL_E5_SMALL` 임베딩 모델과 적재 Pipeline 실행 권한 |
| [RAG Agent 예제(테이블 저장 문서)](./SAIAgent-plsql4vectorsearch-example.md) | 문서 조각과 벡터를 저장한 `RAG_TBL_V`, 기존 벡터 생성에 사용한 임베딩 모델, `VECTOR_SEARCH` 함수 생성 권한 |
| 판매 이력 조회 멀티 에이전트 POC | SH의 `PRODUCTS`·`SALES`·`TIMES`·`CUSTOMERS`·`COUNTRIES`, `POC_STD_*` 사전과 [기존 함수 및 메타정보](./multi_agent_poc/docs/DATA_AND_MEMORY.md). 이전 실습의 `DATA_STANDARD`는 별도로 설치하지 않습니다. |

## 에이전트 구성과 실행 흐름

각 예제는 다음 객체를 구성한 뒤 팀을 실행합니다. 객체 생성 순서는 예제별 스크립트를 따릅니다.

| 객체 | 역할 |
| --- | --- |
| AI Profile | 사용할 LLM과 연결 정보를 설정합니다. SQL·RAG 도구용 프로파일에는 조회 대상 객체나 검색 관련 설정도 지정합니다. |
| Tool | SQL 조회, RAG 검색, PL/SQL 함수 호출 등 실제 작업을 수행합니다. |
| Task | 수행할 작업, 사용할 도구, 응답 지침을 정의합니다. |
| Agent | AI 프로파일과 역할을 바탕으로 작업을 수행합니다. |
| Team | Agent와 Task를 연결하고 실행 흐름을 정의합니다. |

구성 후에는 `DBMS_CLOUD_AI_AGENT.SET_TEAM`으로 세션에 팀을 지정해 `SELECT AI AGENT`로 요청하거나, `DBMS_CLOUD_AI_AGENT.RUN_TEAM`을 호출합니다. 대화형 실행과 실행 이력 조회 방법은 각 예제를 참고합니다.

## 실행 시 확인 사항

- 예제의 `provider_endpoint`, 모델명, 스키마명, 테이블명, 디렉터리명은 자신의 환경에 맞게 변경합니다.
- 각 예제 끝에 실습 객체 정리 구문이 있습니다. 재실행 전에는 대상 객체명과 공유 여부를 확인한 뒤 정리합니다.
- 모델 응답을 정답으로 고정하지 않고, 비교 SQL·함수 직접 호출·검색 청크와 실제 결과를 대조합니다.

## 공식 문서와 확인 범위

- [26ai Select AI 사용자 가이드](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/index.html)
- [Select AI·Agent 기능 지원표](https://docs.oracle.com/en/database/oracle/oracle-database/26/saicm/index.html)
- [온프레미스 DBMS_CLOUD 설치](https://docs.oracle.com/en/database/oracle/oracle-database/26/sutil/installing-dbms_cloud.html)
- [Agent 사전 조건과 권한](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/prerequisites-using-select-ai-agent.html)
- [Agent 패키지](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/select-ai-agent-pl-sql-package.html) 및 [조회 뷰](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/dbms_cloud_ai_agent-views.html)

일부 26ai 가이드의 API 링크는 Autonomous 공통 참조로 연결됩니다. 온프레미스 지원 여부는 기능 지원표를 우선 확인하며, 클라우드 서비스의 사전 구성까지 온프레미스에 적용하지 않습니다. 위 네 가지 단일 Agent 예제는 문서와 코드 기준으로 검토했습니다. 멀티 에이전트 POC의 실제 DB 실행 결과는 [검증 기록](./multi_agent_poc/docs/VALIDATION.md)에서 확인합니다.

---

[Select AI 전체 실습](../README.md)
