# 비교 실습 기록 · WLS JDBC 직접 호출과 초기 REST 연동

[실습 목차](../README.md) · [현재 운영 앱 절차](../PAF_WORKFLOW_TO_WLS.md)

> **과거 구성 보관용**
> 아래 코드는 초기 JDBC 비교 앱과 단일 에이전트 REST 앱을 시험한 당시의 기록입니다. 초기 REST 앱의 8080 주소, `PafChatUsers` 역할, 단일 ID·키 파일과 배포 상태는 현행 운영 설정과 다릅니다. 운영과 WAR 이름이 같으므로 현재 운영 서버에서는 아래 배포 명령을 실행하지 마세요. 현행 앱은 운영 PAF 8081 포트와 `SelectAiUsers` 그룹, 에이전트별 등록 파일을 사용합니다.

## WLS 독립형 웹앱

실습 서버에서는 `select-ai-direct.war`를 AdminServer에 배포했습니다. 이 절의 웹앱은 다음 경로를 사용합니다.

```text
브라우저 → HTTPS 8443 → WLS /select-ai-direct/ → jdbc/SelectAiLab
        → LAB@ORCLPDB2 → POC_H3_CHAIN_TEAM → Ollama
```

`SelectAIAgent_DNL2SQL`에서 Chat Input을 팀의 prompt에 연결하고 팀의 tool_output을 Chat Output에 전달하는 동작을 Java로 구현했습니다. `workflow.json`과 `compile-flow.mjs`가 빌드할 때 이 구성을 검사합니다. 운영 중에는 PAF API Key를 사용하지 않습니다. 같은 채팅에서는 DB 대화 ID를 재사용합니다. PAF에 저장된 다른 대화의 메모리는 가져오지 않습니다.

1. WLS의 DefaultAuthenticator에 `SelectAiUsers` 그룹을 만들고 일반 사용자를 추가합니다. `WEB-INF/weblogic.xml`에서 이 그룹에 `chat-user` 역할을 매핑합니다.
2. AdminServer의 `jdbc/SelectAiLab`이 `LAB@ORCLPDB2`에 연결되는지 검사합니다. DB가 늦게 시작될 경우를 위해 연결 생성 재시도 간격을 30초로 설정했습니다. [Oracle의 연결 풀 설정 안내](https://docs.oracle.com/middleware/12212/wls/JDBCA/ds_tuning.htm)를 참고하세요.
3. 실습 서버의 `weblogic` 계정으로 아래 명령을 실행합니다. 이미 배포된 상태에서는 조회 명령만 사용하고 WAR를 변경했을 때만 재배포합니다.

```bash
cd /data/ai-platform/weblogic
bin/check-select-ai
```

```text
APP_NAMES ['paf-check', 'select-ai-direct']
TARGETS ['AdminServer']
GROUP DefaultAuthenticator SelectAiUsers True
JDBC_VERIFIED SelectAiLab Running
```

```bash
install -m 600 builds/select-ai-direct/dist/select-ai-direct.war apps/select-ai-direct.war
bin/deploy-war select-ai-direct
```

```text
DEPLOYMENT select-ai-direct STATE_ACTIVE
```

4. `https://<WLS 호스트>:8443/select-ai-direct/`에서 인증서를 확인하고 로그인합니다. 비인증 상태에서는 화면과 API 모두 HTTP 401이 반환됩니다.

### 긴 질의와 대화 처리

이 실습에서 동기 요청은 2분 뒤 연결이 닫혀 브라우저 재요청이 HTTP 409로 끝났습니다. 현재 앱은 WLS의 `java:comp/DefaultManagedExecutorService`에 작업을 제출합니다. 브라우저는 다음 두 종류의 요청을 같은 세션에서 보냅니다. 두 요청 모두 `POST /select-ai-direct/api/chat`과 `Content-Type: application/json`, `X-Select-AI-Chat: 1`을 사용합니다.

| 구분 | 요청 본문 예시 | 응답 |
| --- | --- | --- |
| 질문 제출 | `{"requestId":"<새 UUID>","message":"야구용품을 구매한 미국 여성 고객의 총 구매금액은?"}` | HTTP 202와 `job` |
| 결과 확인 | `{"poll":"<job 값>"}` | 처리 중에는 HTTP 202, 완료 시 HTTP 200과 `message`, `thread` |

- 화면은 약 2.5초마다 결과를 확인합니다. 후속 질문에는 새 `requestId`와 직전의 `thread`를 보냅니다. **새 대화**를 선택하면 다음 질문에서 `thread`를 생략합니다.
- 한 웹 세션에서는 한 번에 한 작업만 실행하고 가장 최근 작업의 결과만 유지합니다. 다른 세션에서 해당 작업을 조회하면 HTTP 409를 반환합니다. DB 연결은 실행 중에만 빌리며, 결과 확인 요청으로 DB 팀을 다시 호출하지 않습니다.
- 웹 세션은 30분간 유휴 상태이면 만료됩니다. 서버 재기동이나 재배포 시 메모리에 있던 조회 상태는 사라질 수 있습니다. 화면이 종료되더라도 이미 시작한 DB 실행은 끝까지 진행될 수 있습니다.

### 공인 HTTPS 브라우저 검증

| 검증 | 결과 |
| --- | --- |
| 로그인 전 웹 화면 및 API | HTTP 401 |
| Chrome 로그인 후 웹 화면 | HTTP 200 |
| 기준 질문 | 116초 후 HTTP 200, 화면에 `6063776.96` 표시 |
| 다른 웹 세션에서 결과 조회 | HTTP 409로 차단 |
| 같은 채팅에서 “같은 조건으로 남성 고객의 총 구매금액은?” | 546초 후 HTTP 504, WLS에 JDBC 오류 코드 1013 기록 |
| 새 대화 | 작성 중인 입력 초기화 확인 |

후속 질문은 540초 JDBC 질의 제한에 도달했다. 처리 후 `POOL_STATE Running`, `active 0`, `POOL_TEST None`을 확인했다. 이 결과는 풀의 연결이 반환된 사실만 확인해 준다. DB 내부 작업 종료 여부와 지연 원인은 별도 점검이 필요하다. 동일 대화의 후속 답변은 검증되지 않았다.

## PAF REST API 연동형 웹앱

아래 1~8절은 별도로 빌드한 `select-ai-agent.war`를 다룹니다. 당시 배포한 독립형 앱에서는 이 절의 PAF 연동 절차를 생략합니다.

기존 판매 이력 조회 워크플로우를 대상 Oracle AI Database Private Agent Factory(PAF)에 이관하고, WebLogic Server(WLS)에서 실행하는 채팅 웹앱으로 연결하는 절차입니다. 실습은 PAF 26.10.1, Oracle AI Database 26ai, WebLogic Server 15.1.1, Oracle JDK 21을 사용합니다.

```mermaid
flowchart LR
    A["원본 PAF 워크플로우"] -->|Export| B[".paf 아카이브"]
    B -->|Import| C["대상 PAF 워크플로우"]
    C -->|Publish| D["Published Agent"]
    E["React 화면 + Java 코드"] -->|Build| F["select-ai-agent.war"]
    F -->|Deploy| G["WLS 웹앱"]
    H["사용자"] -->|HTTPS| G
    G -->|"REST API · message, roomId"| D
    D --> I["LAB.POC_H3_CHAIN_TEAM"]
```

**`.paf`는 PAF가 가져오는 워크플로우 아카이브이고, `.war`는 별도 웹앱 소스로 빌드하는 Java 웹 애플리케이션입니다.** WLS에 배포한 웹앱은 PAF의 Agent ID와 API Key로 에이전트를 호출합니다. 워크플로우를 같은 PAF에서 계속 사용할 때는 2절부터 시작합니다.

| 단계 | 이 실습에서 확인한 범위 |
| --- | --- |
| `.paf` 이관 | 다른 PAF로 옮길 때의 절차를 정리했습니다. 실습에서는 동일 PAF의 기존 워크플로우를 사용했습니다. |
| PAF 실행 | Published Agent에 기준 질문을 보내 HTTP 200, 금액과 `roomId`를 확인했습니다. |
| WAR 빌드 | TypeScript 검사, Java 컴파일, WAR 생성, `weblogic.appc` 오프라인 검사와 패키지 내용 확인을 완료했습니다. |
| WLS 배포 | `paf-check.war`로 WLS → PAF HTTPS 연결을 확인했습니다. 초기 단일 에이전트 버전은 당시 배포를 보류했습니다. 6~8절은 배포 시 실행할 절차입니다. |

## 1. 대상 워크플로우를 선택해 이관하기

### 1.1 원본 PAF에서 Export

1. **My Custom Flows**에서 이관할 워크플로우를 열고 구성을 저장합니다. 실습 대상은 `Chat Input → In-Database Team → Chat Output`으로 연결한 판매 이력 조회 플로우입니다.
2. 목록에서 해당 항목의 체크박스만 선택합니다. **Import/Export → Export Selected**를 클릭합니다.
3. 아카이브 암호를 지정하고 **Export**를 누릅니다. 생성되는 파일 이름은 `exported_flows_<날짜>_<시간>.paf` 형식입니다. 이 암호는 가져올 때 필요합니다.
4. 파일과 암호는 따로 보관합니다. 워크플로우 아카이브, 암호, API Key는 소스 저장소와 WAR에 포함하지 않습니다.

### 1.2 대상 PAF에서 Import

1. 대상 PAF의 **My Custom Flows → Import/Export → Import Flows**를 선택합니다.
2. `.paf` 파일을 올리고 내보낼 때 사용한 암호를 입력한 뒤 가져오기를 실행합니다.
3. 완료 알림에 표시되는 신규 생성 및 업데이트 수를 확인합니다. PAF는 워크플로우의 계보 메타데이터로 기존 항목을 식별합니다. 일치하면 기존 워크플로우의 새 버전으로 저장합니다. 가져오기 전에 대상 버전을 기록해 두면 복구할 때 사용할 수 있습니다.
4. 대상 플로우를 열고 DB 연결과 팀, 모델 등 참조 리소스를 확인합니다. 대상 서버의 PAF 커스텀 이미지와 DB의 POC 객체는 각각 별도로 준비합니다. [Oracle 워크플로우 내보내기 및 가져오기](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/export-import-flow.html)

## 2. 대상 PAF에서 테스트하고 Publish하기

| 확인 위치 | 실습 설정 |
| --- | --- |
| Data Sources | `lab` → `LAB@ORCLPDB2` |
| Settings → Select AI Framework | 기존 프로파일 `POC_N3_AGENT_PROFILE` |
| In-Database Team | `Choose Existing` → `lab` → `POC_H3_CHAIN_TEAM` |
| Prompt | Chat Input의 Message 출력을 연결 |
| Chat Output | In-Database Team의 결과를 연결 |

1. **Playground**에서 새 채팅을 열고 “야구용품을 구매한 미국 여성 고객의 총 구매금액은?”을 전송합니다. 실습 데이터의 기준 금액은 **6,063,776.96**입니다.
2. 팀 조회에서 `long_term_memory_length` 오류가 나거나 표준화 도구가 `CONVERSATION_REQUIRED`를 반환하면 대상 PAF의 SDK 보정과 DB 세션 초기화 설정을 먼저 확인합니다. 실습의 세션 보정은 `LAB`, `ORCLPDB2`, `POC_H3_CHAIN_TEAM`이 모두 일치할 때 적용됩니다.
3. **My Custom Flows**에서 검증한 워크플로우를 열어 **Publish**합니다.
4. 채팅 화면의 **Integration options → Agent ID SDK**에서 **대상 환경의 Agent ID**를 확인합니다. **API Key → Generate API key**로 해당 에이전트의 키를 발급하고 안전하게 보관합니다. API Key 메뉴에는 관리자 또는 편집자 권한이 필요합니다.
5. **Sample Code**에서 호출 URL의 `/agents/<agent_id>/run` 부분을 대조합니다. 다른 환경으로 이관한 경우 해당 대상에서 확인한 값으로 설정합니다. [Oracle Published Agent 외부 연동](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/agent-builder.html)

## 3. WLS 서버의 연동 정보 준비

이 예제는 PAF와 WLS가 같은 Linux 서버에 있습니다. 브라우저는 WLS의 HTTPS 8443으로 접속하고, Java는 `https://127.0.0.1:8080/agentFactory/`로 PAF를 호출합니다. 별도 PAF 서버를 사용하면 `PafClient.java`의 호스트와 포트를 수정하고 해당 호스트 인증서를 신뢰하도록 구성한 후 WAR를 다시 빌드합니다.

관리 계정에서 `sudo -iu weblogic`으로 전환합니다. 아래 명령은 모두 `weblogic` 계정에서 실행합니다.

```bash
export WLS_BASE=/data/ai-platform/weblogic
export JAVA_HOME="$WLS_BASE/jdk"
export ORACLE_HOME="$WLS_BASE/oracle_home"
export PATH="$JAVA_HOME/bin:$PATH"
cd "$WLS_BASE"
umask 077
install -d -m 700 config
```

| 파일 | 용도 |
| --- | --- |
| `config/paf-agent.id` | 서버에서 읽을 대상 Agent ID 한 줄 |
| `config/paf-agent.key` | 에이전트 전용 API Key 한 줄. `Bearer ` 접두사는 Java에서 추가 |
| `config/paf.crt` | PAF HTTPS 연결을 검증하는 실습 서버의 공개 인증서 |
| `config/wls.crt` | WLS 웹앱 HTTPS 응답을 점검할 때 사용하는 공개 인증서 |

실습 서버에는 위 파일이 준비돼 있습니다. 신규 서버에서는 신뢰할 수 있는 경로로 PAF 인증서를 확보해 `config/paf.crt`에 설치합니다. 인증서의 SAN에는 Java가 연결할 호스트 이름 또는 IP가 포함되어야 합니다. 연결 확인은 다음과 같습니다.

```bash
curl --cacert config/paf.crt -fsS -o /dev/null -w 'PAF HTTP %{http_code}\n' \
  https://127.0.0.1:8080/agentFactory/
```

```text
PAF HTTP 200
```

Agent ID와 API Key를 새로 등록하거나 교체할 때만 다음을 실행합니다. 실습 서버의 `bin/configure-paf-key`는 입력값을 화면에 표시하지 않고 임시 파일을 거쳐 키를 교체합니다. 셸 이력에 키를 직접 입력하지 않습니다.

```bash
read -r -p 'Agent ID: ' agent_id
printf '%s\n' "$agent_id" > config/paf-agent.id
chmod 600 config/paf-agent.id
bin/configure-paf-key
stat -c '%a %U %n' config/paf-agent.id config/paf-agent.key
```

```text
600 weblogic config/paf-agent.id
600 weblogic config/paf-agent.key
```

신규 서버에 실습 스크립트가 없으면 다음 명령으로 같은 형식의 키 파일을 만듭니다.

```bash
(
  set -eu
  umask 077
  temp_key=$(mktemp config/.paf-key.XXXXXX)
  trap 'rm -f -- "$temp_key"' EXIT
  read -r -s -p 'PAF API Key: ' agent_key
  printf '\n'
  test -n "$agent_key"
  printf '%s\n' "$agent_key" > "$temp_key"
  unset agent_key
  mv -T "$temp_key" config/paf-agent.key
)
```

웹앱은 초기화할 때 Agent ID와 인증서를 읽고 매 요청마다 키 파일을 읽습니다. 같은 Agent의 키 교체는 다음 요청부터 적용됩니다. Agent ID나 인증서를 바꾼 경우에는 웹앱을 다시 로드하고 새 대화를 시작합니다.

## 4. WAR 빌드 전 REST API 검증

`POST /agentFactory/v1/integrations/agents/{agent_id}/run`에 첫 질문은 `message`만 보내고 후속 질문에는 첫 응답의 `roomId`를 함께 보냅니다. PAF의 `roomId`와 DB 팀의 `CONVERSATION_ID`, `TEAM_EXEC_ID`는 각각 용도가 다릅니다. [Oracle Agent Factory REST API](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/rest-api-integration.html)

실습 서버에서 `bin/test-paf-agent`를 사용해 기준 질문을 보낸 결과입니다. 이 스크립트는 실습 당시의 Agent ID를 사용합니다. 다른 대상에서는 아래 예제처럼 설정 파일에서 ID를 읽습니다.

```text
HTTP: 200 roomId present: True seconds: 186
Baseline match: True
```

```bash
cd "$WLS_BASE"
python3.12 - <<'PY'
import json
import ssl
import urllib.request
from pathlib import Path

config = Path("config")
agent = (config / "paf-agent.id").read_text().strip()
key = (config / "paf-agent.key").read_text().strip()
url = f"https://127.0.0.1:8080/agentFactory/v1/integrations/agents/{agent}/run"
tls = ssl.create_default_context(cafile=str(config / "paf.crt"))

def ask(question, room=None):
    payload = {"message": question}
    if room:
        payload["roomId"] = room
    request = urllib.request.Request(
        url,
        data=json.dumps(payload).encode(),
        headers={"Authorization": "Bearer " + key, "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(request, context=tls, timeout=540) as response:
        body = json.load(response)
        print(response.status, body["message"], "roomId present:", bool(body.get("roomId")))
        return body["roomId"]

room = ask("야구용품을 구매한 미국 여성 고객의 총 구매금액은?")
# 같은 대화를 이어갈 때만 다음 줄을 실행합니다.
# ask("같은 조건으로 남성 고객의 총 구매금액은?", room)
PY
```

기준 질문은 186초가 걸렸습니다. 샘플의 120초 제한을 그대로 사용하면 정상 실행 중에도 클라이언트가 먼저 종료될 수 있습니다. 실습 앱의 Java 요청 제한은 540초, 브라우저 대기 제한은 570초입니다. 중간 프록시가 있으면 해당 경로의 응답 제한 시간도 점검합니다.

## 5. 채팅 웹앱을 WAR로 빌드하기

빌드는 JDK와 웹 빌드 도구가 설치된 개발 PC, 빌드 서버 또는 WLS 호스트의 별도 작업 디렉터리에서 수행할 수 있습니다. 실습에서는 WLS 호스트의 `builds/select-ai-agent`에서 Node.js 22, React, TypeScript, esbuild, JDK 21을 사용했습니다. WLS 도메인은 빌드에 참여하지 않습니다.

### 5.1 소스와 연동 구조

이 절은 실습용 소스 묶음 `select-ai-agent-src.tar.gz` 또는 서버에 준비한 소스 디렉터리를 사용합니다. 이미 빌드한 `select-ai-agent.war`를 전달받았다면 5.3절에서 파일을 확인합니다.

```text
select-ai-agent/
├── package.json, package-lock.json, tsconfig.json
├── ui/chat.tsx, ui/chat.css
├── java/lab/paf/PafClient.java
├── java/lab/paf/ChatServlet.java
├── web/index.html
├── web/WEB-INF/web.xml
├── web/WEB-INF/weblogic.xml
└── build.sh
```

| 구성 | 역할 |
| --- | --- |
| `chat.tsx` | 질문 입력, 새 대화, 답변 복사, 응답 대기 시간 표시 |
| `ChatServlet.java` | `POST /select-ai-agent/api/chat` 처리. 사용자별 HTTP 세션에서 대화 식별자와 PAF `roomId`를 연결 |
| `PafClient.java` | 서버 설정에서 Agent ID와 키를 읽고, 인증서를 검증한 뒤 PAF를 HTTPS로 호출 |
| `web.xml` | HTTPS, BASIC 로그인, 30분 세션, `chat-user` 역할 적용 |
| `weblogic.xml` | 컨텍스트 경로 `/select-ai-agent`와 WLS 그룹 `PafChatUsers` 매핑 |

브라우저는 `message`와 같은 대화를 이어갈 때 사용할 `thread`를 웹앱으로 보냅니다. Java가 현재 세션에서 해당 `thread`에 연결된 `roomId`를 찾아 PAF 요청을 만듭니다. **새 대화**는 `thread` 없이 시작합니다. PAF 호출은 API Key를 발급한 사용자 권한으로 실행됩니다. WLS 그룹은 이 웹앱을 사용할 수 있는 사용자를 제어합니다.

### 5.2 빌드 명령

실습 서버에 이미 구성된 작업 폴더에서 실행합니다. 새 환경에서는 소스 묶음을 빈 디렉터리에 `tar -xzf select-ai-agent-src.tar.gz`로 풀고 `package.json`이 있는 위치에서 시작합니다. 3절의 `JAVA_HOME`과 `ORACLE_HOME`을 확인합니다.

```bash
cd "$WLS_BASE/builds/select-ai-agent"
# 실습 서버의 프로젝트 전용 Node.js를 사용합니다.
export PATH="$PWD/toolchain/bin:$JAVA_HOME/bin:$PATH"
node --version
javac -version
test -r "$ORACLE_HOME/wlserver/server/lib/jakarta.jakartaee-api-9.1.0.jar"
npm ci --ignore-scripts --no-audit --no-fund
bash build.sh
```

`build.sh`는 TypeScript 타입을 검사하고 React 코드를 `web/chat.js`와 `web/chat.css`로 번들링합니다. `javac --release 21`은 WLS의 Jakarta EE 9.1 API를 참조해 Java 클래스를 컴파일합니다. `jar`가 화면과 `WEB-INF`를 합쳐 `dist/select-ai-agent.war`를 만듭니다. 실행 시 Node.js는 필요하지 않습니다.

폐쇄망에서는 인터넷에 연결할 수 있는 빌드 환경에서 의존성을 먼저 준비합니다. 동일 OS와 아키텍처에서 검증한 npm 캐시를 사용하면 `npm ci --offline --ignore-scripts --cache <캐시_경로>`로 설치할 수 있습니다. 완성된 WAR만 WLS로 전달하는 경우에는 대상 서버의 npm 설치를 생략합니다.

### 5.3 배포 전 오프라인 검사

```bash
cd "$WLS_BASE/builds/select-ai-agent"
jar tf dist/select-ai-agent.war
mkdir -p validation
java -Xmx512m -cp "$ORACLE_HOME/wlserver/server/lib/weblogic.jar" \
  weblogic.appc -output "$PWD/validation/checked-$(date +%s).war" \
  "$PWD/dist/select-ai-agent.war"
sha256sum dist/select-ai-agent.war
```

`index.html`, `chat.js`, `chat.css`, `WEB-INF/classes/lab/paf/`의 클래스와 두 배포 설명자를 확인합니다. `appc`는 별도 검사본을 생성합니다. 배포할 원본은 `dist/select-ai-agent.war`입니다. 실습에서 최종 빌드한 **84,928바이트** 파일의 SHA-256은 다음과 같습니다.

```text
1c1ccd720cbfd552189e32646ca519b505592fbf3f8bf68a5913975b3884d819
```

위 값은 이번에 전달한 파일을 비교할 때 사용합니다. 재빌드하면 ZIP 항목의 시각 등에 따라 값이 달라질 수 있습니다. 서버와 PC에 같은 파일을 복사한 경우 양쪽 체크섬을 비교합니다.

## 6. WLS에 배포하기 전 계정과 경로 준비

**여기부터는 배포 승인 후 진행합니다.** 실습 WLS는 단일 `AdminServer` 도메인 `paf_domain`을 사용합니다. 웹앱 HTTPS는 `8443`, 관리 채널은 서버 내부 `9002`입니다. 다른 환경에서는 실제 대상 서버 또는 클러스터를 선택합니다.

1. WLS 관리자가 WebLogic Remote Console에서 해당 도메인의 보안 영역을 엽니다. 실습의 기본 보안 영역은 `myrealm`입니다.
2. 인증 공급자에 `PafChatUsers` 그룹을 만들고 웹앱용 일반 사용자를 이 그룹에 추가합니다. 이미 연결된 외부 디렉터리를 사용하는 경우 WLS에서 같은 그룹을 확인할 수 있어야 합니다.
3. `WEB-INF/weblogic.xml`의 `chat-user` 역할에 `PafChatUsers`가 매핑됐는지 확인합니다. 브라우저 로그인에는 이 그룹의 사용자 계정을 사용합니다. [Oracle 웹앱 보안](https://docs.oracle.com/en/middleware/standalone/weblogic-server/15.1.1/scprg/thin_client.html)
4. OS 관리 계정에서 WLS 상태를 확인합니다. 중지되어 있으면 실습용 `sudo -iu weblogic /home/weblogic/bin/wls-start.sh`로 시작합니다. 운영 중인 WLS에 WAR를 올릴 때는 서버 전체를 재기동할 필요가 없습니다.

```bash
systemctl is-active paf-wls.service
sudo -iu weblogic
export WLS_BASE=/data/ai-platform/weblogic
cd "$WLS_BASE"
test -s config/paf-agent.id
test -s config/paf-agent.key
test -s config/paf.crt
test -s builds/select-ai-agent/dist/select-ai-agent.war
```

## 7. WAR 배포와 사용자 검증

### 7.1 실습 서버의 WLST 스크립트로 배포

`bin/deploy-war`와 `bin/deploy-war.py`는 실습 서버에 준비한 배포 도구입니다. `apps/<앱 이름>.war`를 찾아 내부 관리 채널로 접속합니다. 처음 설치할 때는 `deploy`, 이미 등록된 앱에는 `redeploy`를 사용합니다. `apps`에 파일을 복사한 다음 반드시 배포 명령을 실행합니다.

```bash
(
  set -eu
  cd /data/ai-platform/weblogic
  umask 077
  app=select-ai-agent
  artifact="builds/$app/dist/$app.war"
  test -s "$artifact"
  mkdir -p backups
  if test -f "apps/$app.war"; then
    backup="backups/$app-$(date -u +%Y%m%d%H%M%S).war"
    cp -p "apps/$app.war" "$backup"
    echo "Backup $backup"
  fi
  install -m 600 "$artifact" "apps/$app.war.new"
  cmp "$artifact" "apps/$app.war.new"
  mv -T "apps/$app.war.new" "apps/$app.war"
  bin/deploy-war "$app"
)
```

예상 완료 메시지는 `DEPLOYMENT select-ai-agent STATE_ACTIVE`입니다. 일반 WLS 환경에서는 WebLogic Remote Console의 애플리케이션 배포 화면에서 WAR를 선택하고 대상 서버를 지정해 변경을 활성화한 다음 앱 상태가 `Active`인지 확인합니다. [Oracle WLS 배포 절차](https://docs.oracle.com/en/middleware/standalone/weblogic-server/15.1.1/depgd/deploy.html)

### 7.2 접속과 질문 확인

1. `https://<WLS 호스트>:8443/select-ai-agent/`를 열고 `PafChatUsers` 사용자의 계정으로 로그인합니다. 실습 서버의 자체 서명 인증서를 사용하는 경우 신뢰할 수 있는 경로에서 인증서를 받아 호스트 이름과 신뢰 상태를 확인합니다.
2. 첫 화면에서 기준 예시를 선택한 뒤 전송합니다. 입력란의 `Enter`는 전송, `Shift + Enter`는 줄바꿈입니다.
3. 답변이 `6,063,776.96`과 일치하는지 확인합니다. 같은 채팅에서는 이전 `roomId`가 재사용됩니다. **새 대화**를 눌러 다시 질문하면 새 대화로 처리됩니다.
4. 로그인 전 접근 거부, 권한이 없는 사용자 접근 거부, 정상 사용자 질문, 새 대화, 같은 대화의 후속 질문을 각각 확인합니다. `/paf-check/`의 HTTP 200은 WLS와 PAF 간 HTTPS 연결을 확인하는 용도입니다.

다음 명령은 인증된 사용자의 첫 화면 응답을 확인합니다. `<인증서에 등록된 WLS 호스트>`를 실제 호스트로 바꿉니다. `curl`이 비밀번호를 별도로 요청합니다.

```bash
cd /data/ai-platform/weblogic
read -r -p 'WLS application user: ' chat_user
curl --cacert config/wls.crt --user "$chat_user" -sS -o /dev/null \
  -w 'Web UI HTTP %{http_code}\n' \
  'https://<인증서에 등록된 WLS 호스트>:8443/select-ai-agent/'
```

## 8. 실행 이력, 오류 확인과 복구

### 8.1 실제 REST 검증 결과와 후속 질문 오류

| 실행 조건 | 확인한 결과 |
| --- | --- |
| Python REST 호출, 새 대화 | HTTP 200, `roomId` 반환, `6063776.96` 일치 |
| Java 클라이언트 단독 실행, 새 대화 | `roomId` 반환, 표준화·조회·검토 성공, `6063776.96` 일치 |
| 같은 `roomId`로 동일 질문 재전송 | 같은 대화 ID에서 새 팀 실행이 시작됨. 표준화 성공 후 조회 태스크에서 `ORA-20052: Invalid tool - ** POC_H3_EXECUTE_TOOL` 발생 |

두 번째 Java 호출에서 대화가 이어진 사실과 DB 팀의 조회 성공 여부를 구분해야 합니다. 해당 실행에서 조회 도구 이름 앞에 `**`가 포함된 오류가 기록됐습니다. 이 문자열이 생성된 원인은 추가 확인이 필요합니다. 실습 앱은 PAF 답변에 해당 오류가 포함되면 새 대화를 안내하도록 구현했습니다. 아직 같은 대화에서 후속 질문의 정상 완료를 확인하지 못했습니다.

`LAB@ORCLPDB2`에서 다음 SQL로 실제 질문 시각과 실행 ID를 대조합니다. PAF와 별도의 SQL 세션에서 조회하므로 이 세션의 `GET_CONVERSATION_ID()`로 필터링하지 않습니다.

```sql
SET LINESIZE 220
SET LONG 4000
WITH runs AS (
  SELECT team_exec_id, conversation_id, state, start_date
  FROM user_ai_agent_team_history
  WHERE team_name = 'POC_H3_CHAIN_TEAM'
  ORDER BY start_date DESC
  FETCH FIRST 5 ROWS ONLY
)
SELECT SYS_EXTRACT_UTC(r.start_date) AS start_utc, r.conversation_id,
       r.team_exec_id, r.state AS team_state, t.task_order, t.task_name,
       t.state AS task_state, t.result
FROM runs r
JOIN user_ai_agent_task_history t ON t.team_exec_id = r.team_exec_id
ORDER BY r.start_date DESC, t.task_order;
```

| 증상 | 확인할 위치 |
| --- | --- |
| WLS에서 401 또는 403 | WLS 사용자와 `PafChatUsers` 그룹, `chat-user` 역할 매핑 |
| PAF에서 401 또는 403 | 대상 Agent ID에 연결된 API Key와 발급 사용자의 접근 권한 |
| `INTEGRATION_AGENT_NOT_PUBLISHED` | 대상 플로우의 Publish 여부 |
| TLS 검증 오류 | 인증서 만료, SAN, `config/paf.crt`와 실제 PAF 인증서 일치 여부 |
| `ORA-20052` | 같은 실행 ID의 Task 결과와 Tool 이력, 실제 등록된 도구 이름 확인 |
| 502 또는 504 | WLS의 `domains/paf_domain/servers/AdminServer/logs/AdminServer.log`, PAF 로그, 같은 시각의 팀 상태를 확인한 뒤 재실행 여부 결정 |

### 8.2 이전 WAR로 복구

기존 앱을 교체한 경우 7.1절에서 출력한 백업 파일을 지정합니다. 복구 후 `STATE_ACTIVE`와 7.2절의 로그인 및 질문 결과를 다시 확인합니다.

```bash
(
  set -eu
  cd /data/ai-platform/weblogic
  read -r -p 'Backup WAR path: ' backup
  test -s "$backup"
  install -m 600 "$backup" apps/select-ai-agent.war.new
  mv -T apps/select-ai-agent.war.new apps/select-ai-agent.war
  bin/deploy-war select-ai-agent
)
```

첫 배포여서 백업이 없다면 WLS 관리 화면에서 `select-ai-agent`만 중지한 후 배포를 해제합니다. PAF 워크플로우도 변경했다면 해당 버전과 참조 리소스를 별도로 확인하고 대상 버전을 다시 Publish합니다.
