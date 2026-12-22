# 05_PrivateAgentFramework 기반 Select AI Agent 앱

기존 판매 이력 조회 POC의 **질문 표준화 → 조회 → 결과 검토** 흐름을 Oracle Private Agent Factory(PAF)에서 실행하는 앱을 구성합니다.

## 1. PAF 환경 구성

[Oracle Private Agent Factory 26.10.1 설치 및 실행](./INSTALL.md)에서 전용 `paf` OS 계정 준비, rootless Podman 확인, Quickstart 설치 및 초기 화면 접속 절차를 확인합니다.

## 2. 기존 POC를 PAF 워크플로우로 구현

PAF 환경 구성을 마치면 기존 POC의 표준화 사전, 조회 도구 및 검토 기준을 사용해 Agent Builder에서 워크플로우를 구성합니다. 기존 POC에서 검증한 질문을 동일한 데이터에 다시 실행해 조회 조건과 집계 결과를 대조합니다. 워크플로우 구현과 재검증은 예정 단계입니다. [기존 멀티 에이전트 POC](../03_SelectAI_Agent/multi_agent_poc/README.md) · [표준화 사전과 메타정보](../03_SelectAI_Agent/multi_agent_poc/reference_data/README.md) · [기존 POC 검증 결과](../03_SelectAI_Agent/multi_agent_poc/docs/VALIDATION.md)
