# 01. PAF 개요와 버전별 개선 사항

[실습 목차](./README.md) · [다음 장 — PAF 주요 기능](./02_PAF_FEATURES.md)

## PAF란

**Oracle AI Database Private Agent Factory(PAF)**는 기업의 데이터와 업무 도구를 AI 모델에 연결해 **에이전트를 만들고, 테스트하고, 배포하는 노코드 플랫폼**입니다. 업무 담당자와 개발자는 문서 검색이나 데이터 분석에 적합한 내장 에이전트를 선택하거나, Agent Builder의 캔버스에서 업무에 맞는 워크플로우를 직접 설계할 수 있습니다. [Oracle PAF 26.10 제품 개요](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/index.html)

### 에이전트와 워크플로우는 어떻게 다른가요?

**에이전트**는 사용자의 요청을 해석하고 주어진 도구를 사용해 작업을 수행합니다. **워크플로우**는 입력을 어디로 보내고 각 단계의 결과를 다음 단계에 어떻게 전달할지 정의합니다. 하나의 워크플로우에 여러 에이전트와 도구를 연결할 수 있습니다.

예를 들어 사내 규정에 답하는 업무라면 검색 단계에서 관련 조항을 찾고, 에이전트가 그 조항을 근거로 답변을 작성하도록 구성할 수 있습니다. 이미 Oracle AI Database에 Select AI Agent 팀을 만들어 둔 경우에는 **In-Database Team** 노드에서 기존 팀을 선택해 워크플로우의 한 단계로 재사용할 수 있습니다. [Agent Builder 구성 요소](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/agent-builder-components.html)

### 기업 내부 환경에서는 어떻게 운영하나요?

PAF는 온프레미스 등 조직이 관리하는 환경에 컨테이너로 설치할 수 있습니다. Oracle AI Database의 **PAF 저장소**에는 설정, 워크플로우 정의, 실행 메타데이터를 보관합니다. 에이전트가 실제로 조회하는 **업무 데이터 소스**는 별도로 연결하고 접근 권한을 지정합니다. [Oracle 배포 요건](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/prerequisites.html)

데이터가 이동하는 범위는 연결한 모델과 도구에 따라 달라집니다. 내부망에서만 처리해야 하는 업무라면 모델 추론과 문서 검색, 외부 API 호출 등 각 단계가 데이터를 어디로 보내는지 확인해야 합니다.

이 프로젝트에서는 개발 PAF에서 검증한 워크플로우를 `.paf` 파일로 운영 PAF에 이관합니다. 운영에서 연결을 확인하고 **Publish**하면 WebLogic Server(WLS)의 채팅 앱이 REST API로 해당 에이전트를 호출합니다. [개발·운영 환경 구성과 이관 절차](./PAF_PRODUCTION_CHAT.md)

## 버전별 주요 변화

아래 표는 프로젝트 이미지가 속한 **26.10 계열까지** Oracle의 릴리스별 변경 문서에서 실습과 관련된 항목을 추린 것입니다. 각 버전 링크에서 전체 변경 내역을 확인할 수 있습니다.

| PAF 릴리스 | Oracle이 발표한 주요 변화 | 프로젝트에 적용할 때의 의미 |
| --- | --- | --- |
| [25.3.0.0.8](https://docs.oracle.com/en/database/oracle/agent-factory/25.3/paias/whats-new.html) | Select AI 설정 유틸리티와 노드, MCP 서버 관리, Gemini 모델 및 신뢰 인증서 관리 | 기존 DB의 Select AI 객체를 워크플로우에 연결할 수 있습니다. |
| [26.4](https://docs.oracle.com/en/database/oracle/agent-factory/26.4/paias/whats-new.html) | `.paf` 내보내기·가져오기, 플로우 복제, 실행 추적, Oracle PL/SQL 실행 노드, DB 주석 활용 | 개발 환경에서 시험한 플로우를 다른 PAF로 옮기고 단계별 실행을 추적할 수 있습니다. |
| [26.7](https://docs.oracle.com/en/database/oracle/agent-factory/26.7/paias/whats-new.html) | 아카이브 기반 버전 관리, Agent Spec 교환, API Key 연동, 컨테이너 이미지 배포, Agent Memory와 A2A | 반복 이관 시 버전을 관리하고 게시된 에이전트를 외부 채팅 앱에서 호출할 수 있습니다. |
| [26.10](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/whats-new.html) | 내장 Deep NL2SQL, Memory Workbench, DB Agent Engine, 관측 대시보드, Vector Search 노드, Python SDK와 REST 연동 확대 | DB 팀을 호출하는 기존 플로우와 내장 에이전트의 차이를 검토하고 세션·추적 정보를 확인할 수 있습니다. |

**업그레이드 주의점** — Oracle은 최초 `25.3.0.0.0`에서 직접 올릴 수 있는 마지막 대상 릴리스를 26.4로 명시합니다. 최초 버전을 쓰는 경우 26.4를 거친 뒤 다음 릴리스의 지원 경로를 확인합니다. [26.4 업그레이드 안내](https://docs.oracle.com/en/database/oracle/agent-factory/26.4/paias/whats-new.html)

## 실습 버전과 자체 변경 사항

| 구분 | 실습 기준 |
| --- | --- |
| PAF | `26.10.1.0.0`, 개발과 운영에서 같은 파생 이미지 사용 |
| 실행 환경 | Oracle Linux 9.8, Rootless Podman, 기존 Oracle AI Database 26ai의 `ORCLPDB2` |
| 모델 | Ollama `granite4.1:8b` |
| 웹 서비스 | WebLogic Server 15.1.1, JDK 21, `select-ai-agent.war` |

설치 이미지 번호와 위 표의 제품 릴리스 단위를 구분합니다. 이 프로젝트에서 직접 수정한 항목은 두 가지입니다.

1. 번들 Select AI Python SDK 1.4.1이 기존 팀을 읽을 때 처리하지 못한 `long_term_memory_length` 속성을 응답 사본에서 제외했습니다.
2. `LAB@ORCLPDB2`의 `POC_H3_CHAIN_TEAM`을 호출할 때 같은 DB 연결에 대화 ID를 설정하고 실행 후 원래 상태로 복원했습니다.

두 변경의 적용 범위가 다릅니다. 새 버전으로 올릴 때는 원본 이미지에서 기존 팀 조회와 첫 질문을 먼저 시험한 뒤 필요한 변경만 다시 적용합니다. [기술 상세 및 재현 절차](./INSTALL.md)

## 설치 모드와 개발·운영의 관계

**Quickstart**는 평가용 로컬 DB가 포함된 구성입니다. **Production**은 관리자가 준비한 저장소 DB와 모델을 지정합니다. 이 프로젝트는 개발 PAF와 운영 PAF에 모두 Production 모드를 사용합니다. 개발·운영은 시스템의 역할이고 설치 모드는 DB와 서비스 준비 방식입니다. [Oracle 배포 요건](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/prerequisites.html)
