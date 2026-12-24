# 01. PAF 개요와 버전별 개선 사항

[실습 목차](./README.md) · [다음 장 — PAF 주요 기능](./02_PAF_FEATURES.md)

**Oracle AI Database Private Agent Factory(PAF)**는 모델과 데이터 소스, 도구를 연결해 AI 에이전트를 만들고 실행하는 플랫폼입니다. 개발자는 Agent Builder에서 노드를 연결하고 질문으로 동작을 시험합니다. 검증한 워크플로우를 게시하면 외부 애플리케이션이 API로 호출할 수 있습니다. [Oracle Agent Builder 안내](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/agent-builder.html)

## 판매 조회 질문을 누가 처리하나요?

| 구성 요소 | 이 프로젝트에서 맡은 일 | 변경할 때 확인할 대상 |
| --- | --- | --- |
| WLS의 Agent Chat | 사용자 인증, 에이전트 선택, 질문 접수, 대화 분리와 결과 표시 | WAR, WLS 그룹, 운영 등록 파일 |
| 운영 PAF | 게시한 워크플로우에서 입력을 받아 DB 팀을 호출하고 출력을 반환 | 플로우 버전, 노드 연결, 데이터 소스, Agent ID와 API Key |
| Oracle AI Database | `POC_H3_CHAIN_TEAM`이 용어를 표준화하고 SQL 조회 결과를 검토 | LAB의 프로파일·팀·태스크·도구와 판매 테이블 |
| Ollama | 설정된 생성 모델로 언어 처리 요청에 응답 | 모델 ID, 서비스 주소, 호출 주체별 연결 상태 |

예를 들어 “야구용품”을 상품 분류 `Baseball`로 해석하는 규칙은 DB의 업무 용어와 도구에서 확인합니다. 화면에 어떤 에이전트를 표시할지는 WLS 등록 목록에서 관리합니다.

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
