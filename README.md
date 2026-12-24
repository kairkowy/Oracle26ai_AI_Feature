# Oracle AI Database 26ai 실습

Oracle AI Database 26ai에서 문서와 이미지를 벡터로 검색하고, 자연어로 데이터를 조회하고, 여러 Agent로 판매 이력을 분석하는 실습입니다. 처음에는 [LLM 환경 준비](./00_LLM%20환경%20준비/Readme.md)에서 사용할 모델과 설치 방법을 선택합니다. 환경이 준비되어 있다면 원하는 실습부터 시작할 수 있습니다.

## 폴더별 실습 안내

| 폴더 | 실습 내용 | 시작 문서 |
|---|---|---|
| [00_LLM 환경 준비](./00_LLM%20환경%20준비/) | Oracle Linux에서 Ollama 또는 vLLM으로 모델을 서비스합니다. 인터넷 연결 환경과 폐쇄망의 설치 절차를 구분합니다. | [LLM 설치와 서버 구성](./00_LLM%20환경%20준비/Readme.md) |
| [01_Vector](./01_Vector/) | 문서와 이미지의 유사도를 계산하고, 키워드와 벡터를 조합한 하이브리드 검색 및 검색 증강 생성(RAG)을 실습합니다. | [벡터 검색과 데이터 준비](./01_Vector/README.md) |
| [02_SelectAI](./02_SelectAI/) | AI Profile을 설정하고 자연어 질문을 SQL로 변환합니다. Annotation을 적용한 결과를 비교하고 문서 검색과 합성 데이터 생성도 실습합니다. | [Select AI 소개 및 실습](./02_SelectAI/README.md) |
| [03_SelectAI_Agent](./03_SelectAI_Agent/) | SQL과 RAG를 Tool로 사용하는 Agent를 구성합니다. 판매 이력 조회에서는 여러 Agent가 질문 표준화, 조회, 검토를 나누어 수행합니다. | [Select AI Agent 예제](./03_SelectAI_Agent/README.md) |
| [04_INDB-EMBEDDING환경](./04_INDB-EMBEDDING환경/) | ONNX 모델을 준비하고 Oracle Database 안에서 문서의 텍스트를 추출해 임베딩을 생성합니다. | [DB 내 임베딩 실습](./04_INDB-EMBEDDING환경/README.md) |
| [05_PrivateAgentFramework](./05_PrivateAgentFramework/) | Private Agent Factory에서 Select AI Agent를 구성하고, 개발·운영 간 워크플로우 이관과 WLS 채팅 연동을 실습합니다. | [PAF 개요·기능·운영·DNL2SQL](./05_PrivateAgentFramework/README.md) |

## 목적별 바로가기

- **PAF 기반 채팅 앱** — [버전별 개선](./05_PrivateAgentFramework/01_PAF_OVERVIEW.md) → [기능](./05_PrivateAgentFramework/02_PAF_FEATURES.md) → [운영 이관](./05_PrivateAgentFramework/PAF_PRODUCTION_CHAT.md) → [Select AI Agent DNL2SQL](./05_PrivateAgentFramework/04_SELECT_AI_DNL2SQL.md)
- **문서와 이미지 검색** — [Jupyter 환경 구성](./01_Vector/similarity_search/notebook/README.md) → [유사도 검색과 RAG](./01_Vector/similarity_search/readme.md) → [하이브리드 인덱스](./01_Vector/HybridSearch/hybrid%20indexing%20사용%20방법.md)
- **자연어로 판매 이력 조회** — [SH 데이터 준비](./02_SelectAI/01_SelectAI_Intro_Lab/SampleDataConfig.md) → [Select AI 예제](./02_SelectAI/01_SelectAI_Intro_Lab/SelectAiExample.md) → [멀티 에이전트 POC](./03_SelectAI_Agent/multi_agent_poc/README.md)
- **조직별 용어 표준화** — [표준화 사전과 메타정보](./03_SelectAI_Agent/multi_agent_poc/reference_data/README.md) → [고객 구현 가이드](./03_SelectAI_Agent/multi_agent_poc/docs/IMPLEMENTATION_GUIDE.md) → [질문별 검증 결과](./03_SelectAI_Agent/multi_agent_poc/docs/VALIDATION.md)
