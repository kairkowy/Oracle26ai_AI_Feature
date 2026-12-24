# 03. PAF 개발·운영 환경 Best Practice

[실습 목차](./README.md) · [이전 장 — 기능](./02_PAF_FEATURES.md) · [다음 장 — DNL2SQL 예제](./04_SELECT_AI_DNL2SQL.md)

**개발 서버에서 검증한 워크플로우를 암호화한 `.paf`로 이관합니다.** 운영 서버에서는 연결을 확인하고 Publish한 뒤 WLS 채팅 앱에 등록합니다. 사용자가 질문할 때는 운영 PAF만 호출합니다.

## 1. 서버를 분리하는 권장 구성

```mermaid
flowchart LR
    subgraph DEV["개발 서버"]
        D["개발 PAF · Agent Builder"] --> T["Playground 검증"]
    end
    T -->|Export Selected| F["암호화된 .paf"]
    subgraph PROD["운영 서버"]
        I["운영 PAF · Import Flows"] --> V["운영 연결 확인과 테스트"]
        V -->|Publish| A["운영 PAF · 게시된 에이전트"]
        W["WebLogic Server · Agent Chat"] -->|HTTPS REST API| A
    end
    F -->|Import| I
    U["사용자 브라우저"] -->|HTTPS| W
    A --> R["운영 PAF 저장소"]
    A --> B["업무 DB · Select AI Agent 팀"]
```

- **이관 경로**는 개발 서버 → 파일 → 운영 서버입니다. 개발과 운영의 PAF 버전, 적용한 패치, 플로우 버전, 참조 객체와 검증 질문을 이관 기록에 남깁니다.
- **실행 경로**는 사용자 → WLS → 운영 PAF → 업무 DB입니다. 응답은 역순으로 돌아옵니다. 브라우저에는 운영 PAF의 키를 보내지 않습니다.
- **관리 경로**는 관리자 전용입니다. 외부 사용자에게는 WLS 채팅 주소만 안내하고 관리 화면은 내부망이나 SSH 터널로 엽니다.

## 2. POC 환경 구조

1절의 Best Practice를 검증하기 위해 **한 대의 Oracle Linux 서버에 개발 PAF와 운영 PAF를 각각 구성하고, 운영 PAF를 호출하는 채팅 앱을 WebLogic Server(WLS)에 배포했습니다.** 이번 POC의 검증 목표는 개발에서 만든 워크플로우를 운영으로 이관한 뒤, 개발 PAF에 의존하지 않고 운영 채팅 앱에서 실행하는 것입니다.

### 2.1 구성 요소와 연결 경로

```mermaid
flowchart TB
    U["사용자 브라우저"]
    subgraph HOST["Oracle Linux 9.8 · POC 애플리케이션 서버"]
        subgraph DEV["개발 영역 · OS 계정 paf"]
            D["개발 PAF · 8080<br/>Agent Builder / Playground"]
        end
        subgraph PROD["운영 영역 · OS 계정 weblogic"]
            W["WLS · 8443<br/>Agent Chat"]
            P["운영 PAF · 127.0.0.1:8081<br/>컨테이너 paf-prod"]
            W -->|HTTPS REST API| P
        end
    end
    subgraph DB["Oracle AI Database 26ai · ORCLPDB2"]
        R["개발 PAF 저장소 · LAB"]
        S["운영 PAF 저장소 · PAF_PROD"]
        T["업무 DB · LAB.POC_H3_CHAIN_TEAM"]
    end
    U -->|HTTPS| W
    D --> R
    P --> S
    D -->|개발 데이터 소스 lab| T
    D -.->|.paf Export / Import| P
    P -.->|운영 데이터 소스 lab| T
```

실선은 POC에 구성한 연결입니다. 점선은 운영 데이터 소스를 등록하고 워크플로우를 이관할 때 확인할 경로입니다. 개발 저장소와 업무용 팀은 같은 `LAB` 스키마에 있으며, 그림에서는 역할별로 나누어 표시했습니다.

| 구성 요소 | POC에서의 역할과 설정 |
| --- | --- |
| 개발 PAF | `paf` 계정으로 Agent Builder에서 워크플로우를 작성하고 Playground에서 DB 팀의 결과를 검증합니다. |
| 운영 PAF | `weblogic` 계정의 Rootless Podman에서 실행합니다. 호스트 `127.0.0.1:8081`을 컨테이너 내부 `8080`에 연결하고 설정과 실행 이력은 전용 저장소 `PAF_PROD`에 보관합니다. 읽기 전용 보조 계정은 `AAI_RO_PAF_PROD`입니다. |
| WLS 채팅 앱 | `/select-ai-agent/`에서 사용자가 에이전트를 선택합니다. WLS가 서버에 등록된 운영 Agent ID와 API Key로 운영 PAF를 호출합니다. |
| 업무 DB와 모델 | 기존 `LAB.POC_H3_CHAIN_TEAM`이 질문 표준화, SQL 조회, 결과 검토를 담당합니다. 두 PAF에는 Ollama의 `granite4.1:8b` 모델을 연결했습니다. |

두 PAF는 동일한 버전의 이미지를 사용하며 OS 계정별로 Podman 저장소와 영속 볼륨을 분리했습니다. 물리 호스트와 블록 볼륨은 공유하므로 이번 POC의 검증 범위는 **환경의 논리적 분리와 서비스 연동**입니다. 호스트 장애 시의 서비스 연속성은 별도 검증 항목입니다.

### 2.2 Best Practice 검증 항목

| 검증 항목 | 확인 결과와 다음 단계 |
| --- | --- |
| 개발·운영 분리 | 운영 PAF를 중지·재기동한 뒤 개발과 운영 관리 화면에서 각각 HTTP 200 응답을 확인했습니다. |
| 운영 서비스 접근 제어 | WLS 로그인과 운영 PAF REST API의 무인증 요청 차단을 확인했습니다. 에이전트 전환과 대화 초기화는 브라우저 테스트 데이터로 확인했습니다. |
| 워크플로우 이관 | 4~5절에 따라 개발 PAF에서 새 `.paf`를 내보내고 운영 PAF에 `lab`을 등록한 뒤 Import, 연결 확인, Publish를 진행합니다. |
| 운영 채팅 실행 | 6절에서 게시한 에이전트를 WLS에 등록합니다. [4장의 기준 질문](./04_SELECT_AI_DNL2SQL.md)을 보내 개발 PAF와 운영 채팅 앱의 금액 및 DB 실행 이력을 대조합니다. |

[Oracle 저장소 권한 안내](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/database-setup.html) · [컨테이너 이미지 배포](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/deploy-from-image.html)

## 3. 관리 화면 열기

실습 PC에 제공한 운영 앱 소스 폴더에서는 PowerShell로 다음 스크립트를 사용합니다. PC용 스크립트가 없는 환경에서는 아래 SSH 명령을 사용합니다. 두 방법 중 하나만 실행합니다.

```powershell
.\Open-PafAdmin.ps1 -Action Start
.\Open-PafAdmin.ps1 -Action Status
```

```text
DEV   https://localhost:18080/agentFactory/
PROD  https://127.0.0.1:18081/agentFactory/
```

SSH를 직접 실행할 때는 접속 계정과 호스트를 바꿉니다. 서버가 분리된 경우 각 명령을 별도 터미널에서 실행합니다. 운영 서버의 호스트 포트가 `8081`인지 먼저 확인합니다.

```powershell
ssh.exe -N -o ExitOnForwardFailure=yes -L 127.0.0.1:18080:127.0.0.1:8080 -i '<개발 키 경로>' '<사용자>@<개발 서버>'
ssh.exe -N -o ExitOnForwardFailure=yes -L 127.0.0.1:18081:127.0.0.1:8081 -i '<운영 키 경로>' '<사용자>@<운영 서버>'
```

각 환경의 관리자 계정으로 로그인합니다. 실습에서는 두 관리 화면의 쿠키가 섞이지 않도록 `localhost`와 `127.0.0.1`을 구분합니다. 자체 서명 인증서는 신뢰하는 경로에서 지문을 대조합니다. 작업이 끝나면 스크립트의 `-Action Stop` 또는 직접 연 SSH 세션의 종료로 터널을 닫습니다.

## 4. 개발 PAF에서 Export

1. **My Custom Flows**에서 `SelectAIAgent_DNL2SQL`을 열고 변경 내용을 저장합니다. [4장 기준 질문과 SQL](./04_SELECT_AI_DNL2SQL.md)로 Playground의 새 대화를 검증합니다.
2. 이관 대상만 선택하고 **Import/Export → Export Selected**를 누릅니다. 여러 플로우를 함께 내보낼 수 있습니다.
3. 아카이브 암호를 지정하고 **Export**를 실행합니다. 새 파일 `exported_flows_<날짜>_<시간>.paf`를 접근이 제한된 위치에 보관합니다.
4. 파일과 암호를 별도로 전달합니다. 이관 기록에는 파일명, 해시, 개발 PAF 버전, 대상 플로우와 검증 결과를 남깁니다. 파일과 암호는 Git 또는 WAR에 넣지 않습니다.

```powershell
Get-FileHash -Algorithm SHA256 -LiteralPath '<내보낸 .paf 경로>'
```

## 5. 운영 PAF에서 Import와 Publish

| 순서 | 운영 관리자가 하는 작업 | 다음 단계로 넘어갈 조건 |
| --- | --- | --- |
| 1. 업무 DB 등록 | **Data Sources → Add data source → Database**에서 `lab`을 직접 등록합니다. Basic / TCP와 업무 계정 `LAB@ORCLPDB2`를 사용합니다. | Test Connection 성공. 운영 PAF 저장소 `PAF_PROD`와 업무용 `lab`의 용도를 확인 |
| 2. 참조 확인 | **Settings → Select AI Framework**에서 `lab`과 `POC_N3_AGENT_PROFILE`을 확인합니다. Agent Builder에서 팀을 찾습니다. | `POC_H3_CHAIN_TEAM` 선택 가능. Ollama 모델과 DB 프로파일 확인 |
| 3. 이관 | 기존 운영 버전을 기록하고 **My Custom Flows → Import/Export → Import Flows**에서 새 파일과 암호를 입력합니다. | 신규 생성 및 업데이트 수가 계획과 일치 |
| 4. 연결 확인 | 가져온 플로우의 In-Database Team에서 운영 `lab`과 팀을 다시 확인합니다. 모델 및 도구 참조를 확인하고 저장합니다. | 새 대화에서 기준 금액과 세 태스크의 이력 일치 |
| 5. 게시 | 검증한 운영 플로우를 열어 **Publish**합니다. | 운영 채팅 창에서 **Integration options** 확인 가능 |
| 6. 연동 | **Agent ID SDK** 또는 **Sample Code**의 `/agents/<id>/run`에서 운영 ID를 확인합니다. **API Key → Generate API key**에서 이 에이전트의 키를 발급합니다. | 개발 키와 구분해 WLS에 등록할 준비 완료 |

**동일한 파일을 다시 가져올 때** PAF는 워크플로우의 계보 정보로 일치 여부를 판정합니다. 일치하면 기존 항목에 새 버전을 추가합니다. 이름만 바꿔 별도 항목이 생길 것으로 가정하지 마세요. 실패한 가져오기에서도 이미 업데이트한 기존 플로우가 남을 수 있으므로 대상 버전을 재확인합니다. [Oracle 아카이브 이관 규칙](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/export-import-flow.html) · [게시와 외부 호출](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/agent-builder.html)

## 6. WLS에 여러 에이전트 등록

실습 서버에 설치한 `paf-agent`는 프로젝트에서 만든 관리 도구입니다. SSH로 접속해 첫 번째 에이전트를 등록합니다. 표시 이름, 운영 Agent ID, API Key 순으로 입력합니다. 키 입력은 화면에 표시되지 않습니다.

```bash
sudo -iu weblogic /home/weblogic/bin/paf-agent add sales
sudo -iu weblogic /home/weblogic/bin/paf-agent list
```

두 번째 에이전트를 Publish했다면 다른 별칭으로 등록합니다. 다음 명령은 필요한 작업만 선택해 사용합니다.

| 작업 | 서버에서 `weblogic`으로 실행 | 실습 PC의 PowerShell에서 실행 |
| --- | --- | --- |
| 목록 확인 | `~/bin/paf-agent list` | `.\Manage-PafAgent.ps1 -Action list` |
| 추가 | `~/bin/paf-agent add guide` | `.\Manage-PafAgent.ps1 -Action add -Alias guide` |
| ID 또는 키 교체 | `~/bin/paf-agent update sales` | `.\Manage-PafAgent.ps1 -Action update -Alias sales` |
| 목록에서 제외 | `~/bin/paf-agent disable guide` | `.\Manage-PafAgent.ps1 -Action disable -Alias guide` |
| 다시 표시 | `~/bin/paf-agent enable guide` | `.\Manage-PafAgent.ps1 -Action enable -Alias guide` |

등록 후 `https://<WLS 호스트>:8443/select-ai-agent/`를 새로고침하거나 최대 30초 기다립니다. 목록에서 에이전트를 선택하고 첫 질문과 후속 질문을 각각 시험합니다. 대상을 변경하면 작성 중인 질문과 이전 대화 표시가 사라집니다. ID와 키 변경에는 WAR 재배포가 필요 없습니다. `disable`은 목록에서만 제외하므로 키 폐기는 운영 PAF에서 별도로 처리합니다.

![운영 WLS 채팅 앱의 에이전트 등록 전 화면](./images/agent-chat-before-registration.png)

*실제 배포 직후의 화면입니다. 운영 에이전트를 등록할 때까지 전송을 차단합니다.*

## 7. 운영 전환과 복구 기준

| 변경 | 먼저 확인할 항목 | 되돌리는 방법 |
| --- | --- | --- |
| 플로우 변경 | 운영 버전, 기준 질문, 후속 질문, Tool 이력 | 이전 검증 버전 또는 보관한 아카이브로 복원한 뒤 재검증·Publish하고 운영 ID 확인 |
| 연동 대상 변경 | 별칭, 표시 이름, Agent ID, 접근 역할과 키 유효성 | 해당 별칭을 제외하거나 이전 대상과 유효한 키로 갱신하고 새 대화로 시험 |
| 웹앱 변경 | WAR 해시, 활성 요청, 배포 상태, 로그인·세션 분리 | [WLS 배포·복구 절차](./PAF_WORKFLOW_TO_WLS.md)에 따라 이전 WAR 재배포 |

설치와 운영 서비스 점검은 완료했습니다. 실습 기록상 운영 `lab` 등록부터 실제 질문 검증까지는 남아 있습니다. 다음 장에서 **개발 검증값과 운영에서 확인할 항목**을 구분합니다.
