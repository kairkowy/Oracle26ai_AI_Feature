# 02. PAF 주요 기능

[실습 목차](./README.md) · [이전 장 — 버전별 개선](./01_PAF_OVERVIEW.md) · [다음 장 — 개발·운영 환경](./PAF_PRODUCTION_CHAT.md)

판매 이력 앱에서 PAF가 하는 일은 **채팅으로 받은 질문을 기존 DB 팀에 전달하고, 검토된 답변을 웹앱으로 돌려주는 것**입니다. 아래 순서로 설정하면 어느 계층에서 오류가 발생했는지 구분할 수 있습니다.

## 1. 연결과 실행 준비

| 기능 | PAF에서 하는 작업 | 이 프로젝트의 확인 기준 |
| --- | --- | --- |
| 생성 모델 | Generative model에서 제공자·주소·모델 ID를 설정하고 연결을 시험합니다. | `llm_model_entry`에서 Ollama `granite4.1:8b`를 사용할 수 있습니다. |
| 데이터 소스 | Data Sources에서 업무용 Oracle DB 연결을 등록합니다. | `lab` 연결 시험이 성공하고 `LAB@ORCLPDB2`의 객체가 보입니다. |
| Select AI Framework | 등록한 DB 연결에서 Select AI 설정과 프로파일을 확인합니다. | `lab`을 선택했을 때 `POC_N3_AGENT_PROFILE`이 보입니다. |
| Agent Builder | 입력·처리·출력 노드의 포트를 연결합니다. | Chat Input의 메시지가 기존 DB 팀의 Prompt로 전달됩니다. |
| Playground | 저장한 플로우를 새 대화에서 시험합니다. | 최초 질문의 금액과 DB 실행 이력을 대조합니다. |
| My Custom Flows | 내보내기, 가져오기, 버전 확인과 Publish를 수행합니다. | 운영에 가져온 플로우에서 팀·모델 참조를 다시 확인합니다. |
| Integration options | 게시한 에이전트의 호출 정보와 인증 수단을 확인합니다. | 운영의 Agent ID와 키로 WLS에서 호출할 수 있습니다. |

[Select AI 설정](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/select-ai.html) · [Agent Builder 구성 요소](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/agent-builder-components.html) · [워크플로우 관리와 외부 호출](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/agent-builder.html)

**연결 시험을 두 곳에서 수행합니다.** PAF의 모델 연결 시험은 PAF에서 Ollama로 가는 경로를 확인합니다. DB 팀의 프롬프트와 SQL 생성은 DB 프로파일 설정에도 의존합니다. PAF의 모델 시험만 성공했다면 DB 팀을 새 대화에서 한 번 더 실행해야 합니다.

## 2. 질문에 맞는 실행 방식 선택

| 요구 사항 | 사용할 기능 | 적용 범위 |
| --- | --- | --- |
| 기존 Select AI Agent 팀에 질문 전달 | **In-Database Team** 노드에서 기존 팀 선택 | 이 앱의 기본 방식입니다. 팀의 도구와 태스크가 DB에 이미 있어야 합니다. |
| 테이블·뷰를 고르고 SQL과 결과를 검토하며 대화 | **Deep NL2SQL** 내장 에이전트 | 선택적으로 게시한 Business Knowledge Graph를 연결할 수 있습니다. |
| 호환되는 플로우를 승인된 PDB 안에서 실행 | **DB Agent Engine** | 지원 노드, 실행 DB, 모델과 준비 상태를 별도로 확인합니다. 단일 In-Database Team 노드 연결과 실행 범위가 다릅니다. |
| 문서 근거를 찾아 응답 | **Ingestion Service**, **RAG Agent**, **Vector Search** | 문서를 수집하고 검색할 콘텐츠를 준비한 뒤 검색 결과를 다음 노드에 전달합니다. |
| 기존 업무 함수나 외부 서비스 사용 | **Oracle PL/SQL Executor**, **MCP**, **A2A** | 허용할 함수, 도구 또는 외부 에이전트와 인증 범위를 정합니다. |

[26.10 기능 변경 안내](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/whats-new.html) · [노드별 구성 방법](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/agent-builder-components.html)

## 3. 지식·메모리·관측

- **업무 지식** — Annotation Workbench에서 테이블과 컬럼의 업무 의미를 설명하고 Knowledge Workbench에서 업무 지식을 관리할 수 있습니다. 이번 예제의 표준화 사전과 RDF/OWL 그래프는 기존 DB POC에서 구축한 자산입니다.
- **메모리** — Agent Memory는 대화에서 추출한 정보를 이후에 활용합니다. Memory Workbench에서는 Deep NL2SQL이 저장한 확인 답변을 검토할 수 있습니다. 이 실습은 PAF 초기 설정에서 임베딩 모델과 Agent Memory를 건너뛰었습니다.
- **실행 관측** — Observability에서 세션과 추적을 찾아 지연된 단계를 확인합니다. 같은 질문을 DB의 `TEAM_EXEC_ID`로 좁혀 태스크와 도구 결과를 확인하면 화면 응답과 DB 실행을 구분할 수 있습니다. [Oracle 26.10 기능 안내](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/whats-new.html)

### 대화 식별자는 어디에서 쓰나요?

| 식별자 | 발급·관리 위치 | 쓰임 |
| --- | --- | --- |
| `requestId` / `job` | 브라우저와 WLS | 한 질문을 접수하고 같은 처리 결과를 조회합니다. |
| `thread` | WLS 웹 세션 | 후속 질문을 같은 에이전트의 대화와 연결합니다. |
| `roomId` | 운영 PAF REST 응답 | WLS가 다음 질문에 전달합니다. 새 대화에서는 생략합니다. |
| `CONVERSATION_ID` | Oracle AI Database | DB 도구가 같은 대화의 원래 질문과 실행 맥락을 찾습니다. |
| `TEAM_EXEC_ID` | Oracle AI Database | 팀을 한 번 실행한 이력과 소속 태스크·도구를 조회합니다. |

기존 대화를 이어가는 데 필요한 ID와 장기 메모리는 역할이 다릅니다. 화면에서 **새 대화**를 누르거나 다른 에이전트를 선택하면 다음 질문은 새 대화로 전송됩니다. 이 동작이 기존 서버 기록을 삭제하지는 않습니다.

## 4. 기본 기능과 프로젝트 구현의 경계

PAF가 제공하는 기능은 플로우 작성, 이관, Publish와 외부 호출입니다. 웹앱의 에이전트 선택 목록, 비동기 접수와 결과 조회, 역할 매핑은 이 프로젝트에서 구현했습니다. 운영 PAF에 Publish한 뒤에도 **WLS에 등록한 에이전트만** 선택 목록에 나타납니다. [WLS 구현과 점검](./PAF_WORKFLOW_TO_WLS.md)
