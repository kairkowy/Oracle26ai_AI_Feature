# 05_PrivateAgentFramework 기반 Select AI Agent 앱

Oracle AI Database Private Agent Factory(PAF)에서 기존 판매 이력 조회 팀 `POC_H3_CHAIN_TEAM`을 실행합니다. PAF는 사용자의 질문을 전달하고, DB 팀은 **질문 표준화 → SQL 조회 → 결과 검토**를 수행합니다.

```text
Chat Input → In-Database Team (lab / POC_H3_CHAIN_TEAM) → Chat Output
```

실습은 Oracle Linux 9.8의 rootless Podman에서 PAF 26.10.1을 Production 모드로 실행하고 기존 Oracle AI Database 26ai PDB에 연결합니다. PAF 이미지에는 기존 팀을 조회할 때 발생한 SDK 속성 오류와 실행 시 DB 세션의 대화 ID 누락을 보완한 두 가지 커스텀 변경을 적용했습니다.

**실행 예시**

> 야구용품을 구매한 미국 여성 고객의 총 구매금액은?

실습 데이터의 기준값은 **6,063,776.96**입니다. PAF 채팅의 DB 실행 이력에서 세 태스크가 모두 성공하고 최종 검토 결과가 기준값과 일치하는 것을 확인했습니다.
