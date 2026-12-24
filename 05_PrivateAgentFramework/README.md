# Oracle Private Agent Factory 기반 Select AI Agent 앱

개발 PAF에서 판매 이력 조회 워크플로우를 만들고, 운영 PAF로 이관해 WebLogic Server(WLS)의 채팅 앱에서 실행합니다. 예제 질문은 **“야구용품을 구매한 미국 여성 고객의 총 구매금액은?”**입니다.

| 순서 | 문서 | 이 문서에서 확인할 내용 |
| --- | --- | --- |
| 01 | [PAF 개요와 버전별 개선 사항](./01_PAF_OVERVIEW.md) | PAF·Oracle AI Database·WLS의 역할과 25.3~26.10의 주요 변화 |
| 02 | [PAF 주요 기능](./02_PAF_FEATURES.md) | 모델과 데이터 소스 연결, Agent Builder, 지식 검색, 메모리, 관측과 외부 연동 |
| 03 | [개발·운영 환경 Best Practice](./PAF_PRODUCTION_CHAT.md) | 개발 서버에서 내보내고 운영 서버에서 가져온 뒤 Publish하고 WLS에 등록하는 절차 |
| 04 | [Select AI Agent 기반 DNL2SQL 예제](./04_SELECT_AI_DNL2SQL.md) | 세 노드 연결, DB 팀 실행, 기준 SQL 대조, RDF/OWL 확장 실습 |

## 이관과 서비스 실행

| 시점 | 경로 |
| --- | --- |
| 워크플로우를 배포할 때 | 개발 PAF → Export → 암호화한 `.paf` → 운영 PAF에서 Import → 검증 → Publish |
| 사용자가 질문할 때 | 브라우저 → WLS 채팅 앱 → REST API → 운영 PAF → Select AI Agent 팀 → 판매 데이터 |

`.paf`에는 PAF가 가져올 워크플로우를 담습니다. WLS에서는 별도로 빌드한 `select-ai-agent.war`가 실행됩니다. 운영 에이전트가 추가되면 관리자가 해당 Agent ID와 API Key를 WLS에 등록합니다. 같은 채팅 앱에서 에이전트를 선택할 수 있습니다.

## 어디까지 검증했나요?

- **개발 PAF**에서 기존 `POC_H3_CHAIN_TEAM`의 세 태스크가 성공했고 기준 금액 **6,063,776.96**과 일치했습니다.
- **운영 환경**에서 PAF 설치, 모델 연결, 재기동, WLS 배포와 인증을 확인했습니다. 에이전트 선택과 대화 분리는 브라우저 테스트 데이터로 확인했습니다.
- **운영 업무 검증**에는 관리자의 `lab` 데이터 소스 등록, 새 아카이브 이관, Publish, 키 등록과 실제 WLS 질의가 남아 있습니다.

## 설치와 운영 참고 문서

- [PAF 설치, DB 권한, SDK 호환성 및 대화 ID 처리](./INSTALL.md)
- [WLS 채팅 앱 빌드·배포와 REST API 점검](./PAF_WORKFLOW_TO_WLS.md)
- [기존 Select AI Agent POC와 검증 자료](../03_SelectAI_Agent/multi_agent_poc/README.md)
- [비교 실습 기록 — DB 직접 호출 앱과 초기 단일 에이전트 앱](./archive/WLS_POC.md)

저장소 경로 `05_PrivateAgentFramework`는 기존 링크를 위해 유지합니다. 공식 제품명은 Oracle AI Database Private Agent Factory입니다.
