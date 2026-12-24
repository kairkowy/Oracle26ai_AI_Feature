# 02. PAF 주요 기능

[실습 목차](./README.md) · [이전 장 — PAF 개요와 버전별 개선 사항](./01_PAF_OVERVIEW.md) · [다음 장 — 개발·운영 환경](./PAF_PRODUCTION_CHAT.md)

Oracle AI Database Private Agent Factory(PAF)에서는 **내장 에이전트를 선택**해 문서 검색이나 데이터 분석을 시작할 수 있습니다. 하나의 요청에 여러 판단과 작업이 필요하면 **Agent Builder**에서 모델, 데이터, 도구를 연결해 업무에 맞는 워크플로우를 만듭니다.

이 장은 [Oracle PAF 26.10 사용자 가이드](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/toc.htm)를 기준으로 각 기능의 용도와 차이를 설명합니다.

## 1. 업무에 맞는 내장 에이전트 선택

| 하고 싶은 일 | 내장 에이전트 | 질문 예시 |
| --- | --- | --- |
| 업무 문서에서 관련 내용을 찾아 답변 받기 | [RAG Agent](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/create-knowledge-agent.html) | “해외 출장 전에 어떤 서류를 제출해야 하나요?” |
| 여러 자료를 조사해 출처와 함께 비교·정리하기 | [Deep Research RAG Agent](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/deep-data-research-agent.html) | “세 지역의 출장 규정을 비교하고 숙박비 예외 조항의 출처를 정리해 주세요.” |
| 데이터베이스의 수치와 추세를 설명이나 차트로 살펴보기 | [Data Analysis Agent](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/create-data-analysis-agent.html) | “지난 1년간 부서별 출장비 추이를 월별 그래프로 보여 주세요.” |
| 자연어를 SQL로 변환해 실행하고 조회 근거 확인하기 | [Deep NL2SQL](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/deep-nl2sql-agents.html) | “지난 분기에 출장 예산을 초과한 부서와 초과 금액을 조회하고 사용한 SQL을 보여 주세요.” |

**데이터의 형태와 원하는 결과**를 함께 고려하면 선택이 쉽습니다. 예를 들어 같은 출장비 질문이라도 규정의 근거가 필요하면 문서를 검색하고, 실제 지출액이 필요하면 데이터베이스를 조회합니다. Deep NL2SQL의 **Agent activity**에서는 생성한 SQL과 처리 단계를 확인할 수 있습니다.

## 2. 모델과 데이터 소스 연결

에이전트가 어떤 정보를 참조하고 어떻게 처리할지는 모델과 데이터 소스 설정에 따라 달라집니다.

- **생성 모델**은 질문의 의도를 해석하거나 자료를 요약하고 답변을 작성합니다.
- **임베딩 모델**은 질문과 문서의 내용을 벡터로 표현합니다. 이를 활용하면 검색어와 표현이 다른 문장도 의미가 가까우면 찾을 수 있습니다.
- **데이터 소스**는 에이전트가 참조할 정보의 위치와 접근 방법을 정의합니다. 데이터베이스, 파일, 웹사이트, REST API, SharePoint, Confluence, 오브젝트 스토리지 등을 연결할 수 있습니다.

[LLM Management](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/llm-management.html)에서 모델 연결을 관리합니다. 기능에 따라 필요한 모델과 지원하는 제공자가 다릅니다.

### 문서 검색과 DB 조회는 어떻게 다른가요?

| 구분 | 문서 검색 | 데이터베이스 조회 |
| --- | --- | --- |
| 준비 | [Ingestion Service](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/ingestion-service.html)로 문서에서 검색할 내용을 추출하고 출처 정보를 보관합니다. | 데이터베이스 연결을 등록하고 조회할 테이블·뷰와 접근 범위를 정합니다. |
| 질문 처리 | 검색 증강 생성(RAG)은 질문과 관련된 내용을 검색해 생성 모델에 답변 근거로 제공합니다. | Deep NL2SQL은 질문에 맞는 SQL을 생성하고 실행합니다. |
| 결과 검토 | 인용한 원문이 답변을 뒷받침하는지, 검색 대상이 최신인지 확인합니다. | 실제 SQL의 필터, 조인, 집계 기준과 결과를 확인합니다. |

수집한 문서 집합은 여러 에이전트가 재사용할 수 있습니다. 워크플로우의 **Vector Search** 노드에서 검색한 내용을 다음 단계로 전달하거나 에이전트가 호출할 도구로 제공할 수도 있습니다. [Vector Search 노드 안내](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/agent-builder-components.html)

## 3. Agent Builder로 업무 흐름 설계

[Agent Builder](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/agent-builder.html)에서는 입력, 모델 호출, 검색, 도구 실행, 조건 분기, 출력 등의 작업을 **노드**로 배치합니다. 노드의 출력과 다음 노드의 입력을 연결하면 어떤 정보를 어느 단계에 전달할지 정할 수 있습니다.

예를 들어 하나의 채팅 창에서 출장 규정과 지출 내역을 모두 문의할 수 있도록 다음과 같이 설계할 수 있습니다.

```mermaid
flowchart TD
    Q["사용자 질문"] --> C{"질문 의도 분류"}
    C -->|규정 문의| D["규정 문서 검색"]
    C -->|지출 문의| S["지출 데이터 조회"]
    C -->|조건 부족| F["필요한 기간이나 부서 확인"]
    D --> R["근거를 반영해 답변 작성"]
    S --> R
    R --> O["채팅 화면에 표시"]
    F --> O
```

위 그림은 기능을 조합한 설계 예시입니다. 실제로 사용할 데이터 소스와 도구, 분기 조건은 업무에 맞게 지정합니다.

| 기능 | 활용 방법 |
| --- | --- |
| [Template Gallery](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/template-gallery.html) | 질문 의도에 따른 분기, 도구 호출, 여러 에이전트의 협업 예제를 가져와 수정합니다. |
| Playground | 워크플로우에 질문을 보내 노드 간 데이터 전달과 최종 응답을 시험합니다. |
| [Prompt Lab](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/prompt-lab.html) | 같은 입력에 대해 프롬프트, 모델, 생성 설정을 바꿔 응답을 비교합니다. |
| [Datasets](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/use-datasets.html) | 샘플 데이터를 가져와 업무 데이터 연결 전에 에이전트 동작을 실험합니다. |

### Oracle AI Database와 연동하는 방법

- **[Select AI Framework](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/select-ai.html)**에서 Oracle Database 연결과 Select AI 설정을 관리합니다. Agent Builder의 **In-Database Team** 노드를 사용하면 DB에 정의한 에이전트 팀을 워크플로우의 한 단계로 호출할 수 있습니다.
- **[DB Agent Engine](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/in-db-executor.html)**은 호환되는 워크플로우를 승인된 Oracle AI Database의 플러거블 데이터베이스(PDB) 안에서 실행합니다. 실행 대상 DB를 지정하고 모델과 노드의 호환성을 검증한 뒤 활성화합니다.

두 기능은 실행 범위가 다릅니다. 기존 DB 팀을 재사용하려면 In-Database Team을, 워크플로우 자체를 DB에서 실행하려면 DB Agent Engine의 지원 조건을 확인합니다.

## 4. 업무 지식과 대화 메모리 관리

“이번 분기 출장비”에서 **출장비에 어떤 항목을 포함하는지**는 조직의 업무 정의입니다. 반면 **사용자가 ‘우리 부서’라고 부르는 대상**은 대화 중에 확인할 수 있는 정보입니다. PAF는 업무 지식과 대화에서 얻은 정보를 각각 관리합니다.

| 기능 | 관리하는 정보 |
| --- | --- |
| [Annotation Workbench](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/annotation-workbench.html) | 테이블·뷰·컬럼의 설명과 주석을 작성합니다. 예를 들어 금액 컬럼이 신청액인지 승인액인지 설명합니다. |
| [Knowledge Workbench](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/knowledge-workbench.html) | 업무 개념과 규칙을 Business Knowledge Graph로 구성합니다. 그래프를 게시한 뒤 Deep NL2SQL에 연결하면 질문 해석과 SQL 생성에 이 정보를 활용할 수 있습니다. |
| [AI Knowledge Store](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/ai-knowledge-store.html) | 연결한 DB 객체의 주석과 업무 지식 그래프 등 데이터의 의미를 설명하는 정보를 Oracle DB 스키마에 저장합니다. |
| [Agent Memory](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/configure-agent-memory.html) | 활성화한 Agent Builder 워크플로우에서 이후 대화에 쓸 정보를 저장하고 검색합니다. 메모리는 사용자와 워크플로우별로 구분됩니다. |
| [Memory Workbench](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/memory-workbench.html) | Deep NL2SQL이 질문의 의미를 확인하는 과정에서 저장한 답변을 검토하거나 에이전트에 필요한 메모리를 직접 등록·삭제합니다. |

## 5. 외부 도구 연결과 에이전트 협업

에이전트가 외부 기능을 직접 사용할지, 다른 에이전트에게 업무를 맡길지에 따라 연결 방법을 선택합니다.

- **Oracle PL/SQL Executor**는 허용한 DB 프로시저나 함수를 도구로 연결합니다. 기존 업무 로직을 재사용할 때 적합합니다. [Agent Builder 노드](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/agent-builder-components.html)
- **[MCP(Model Context Protocol)](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/add-mcp-server.html)**는 외부 서버가 제공하는 도구를 에이전트에 연결합니다. 예를 들어 일정 조회 도구를 등록해 필요한 시점에 호출할 수 있습니다.
- **[A2A(Agent2Agent)](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/a2a-agents.html)**는 서로 다른 애플리케이션의 에이전트가 협업할 때 사용합니다. 원격 에이전트에게 작업을 요청하거나 PAF에 게시한 워크플로우를 다른 에이전트가 호출하도록 구성할 수 있습니다.

## 6. 게시, 외부 연동과 운영 관리

| 기능 | 무엇을 할 수 있나요? |
| --- | --- |
| **[Publish](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/agent-builder.html)** | 검증한 워크플로우를 게시하고 지원되는 외부 호출 방법을 확인합니다. |
| [REST API](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/rest-api-integration.html) · [Python SDK](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/agent-factory-sdk.html) | 외부 애플리케이션에서 권한이 있는 에이전트를 실행하거나 지원되는 데이터 소스와 모델 연결을 관리합니다. 작업에 따라 지원하는 인증 방식이 다릅니다. |
| **[Export / Import](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/export-import-flow.html)** | 하나 이상의 워크플로우를 암호화한 `.paf` 파일로 옮깁니다. 대상 환경에서 같은 계보의 워크플로우가 확인되면 새 버전으로 저장합니다. |
| **[사용자 및 접근 관리](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/manage-users.html)** | 사용자와 그룹에 역할을 할당하고 공유 리소스의 접근 범위를 관리합니다. |
| **[Observability](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/observability.html)** | 대시보드에서 실행 지표를 살펴보고 세션별 실행 기록을 따라가며 모델 호출, 검색, 도구 실행 단계의 지연과 오류를 확인합니다. |

**Publish**는 워크플로우를 호출할 수 있게 게시하는 작업이고, **Export / Import**는 워크플로우를 다른 환경으로 옮기는 작업입니다. 이관한 워크플로우를 외부 앱에서 사용하려면 대상 환경의 연결과 권한을 확인하고 게시합니다.

[다음 장에서 개발·운영 환경 구성과 워크플로우 이관 절차 보기](./PAF_PRODUCTION_CHAT.md)
