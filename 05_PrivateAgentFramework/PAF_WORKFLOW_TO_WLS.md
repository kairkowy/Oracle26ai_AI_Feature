# WLS 운영 채팅 앱 빌드·배포와 REST API 점검

[실습 목차](./README.md) · [개발·운영 이관](./PAF_PRODUCTION_CHAT.md) · [판매 이력 예제](./04_SELECT_AI_DNL2SQL.md)

워크플로우를 추가할 때는 운영 PAF에서 Publish하고 WLS에 등록합니다. **채팅 앱 소스나 배포 설정을 변경할 때만 WAR를 다시 빌드합니다.** 이 문서는 기존 실습 서버의 WLS 15.1.1, JDK 21, `paf_domain`과 배포 스크립트를 기준으로 합니다.

## 1. 대상 확인

| 구분 | 운영 채팅 앱 | 비교용 JDBC 앱 |
| --- | --- | --- |
| WAR | `select-ai-agent.war` | `select-ai-direct.war` |
| 웹 경로 | `/select-ai-agent/` | `/select-ai-direct/` |
| 백엔드 | 운영 PAF REST API | WLS 데이터 소스 `jdbc/SelectAiLab` |
| 대화 | WLS가 선택한 에이전트의 `roomId`를 유지 | DB 대화 ID를 직접 설정·해제 |
| 검증 기록 | 배포·인증·빈 목록 차단, 전환은 테스트 데이터로 확인 | 첫 질문 성공, 후속 질문은 시간 초과 |

**빌드 폴더를 먼저 확인하세요.** 운영용 프로젝트는 `builds/select-ai-production`입니다. 예전 단일 에이전트 프로젝트 `builds/select-ai-agent`도 같은 이름의 WAR를 만듭니다. 아래 명령에서는 해당 폴더의 Node.js와 캐시만 빌려 씁니다. [과거 비교 실습과 진단 기록](./archive/WLS_POC.md)

## 2. 운영 PAF의 서비스 상태 확인

`opc`의 SSH 세션에서 필요한 명령을 한 개씩 실행합니다. 개발 PAF 기동은 [개발 설치 가이드](./INSTALL.md)를 따릅니다.

```bash
sudo -iu weblogic /home/weblogic/bin/paf-prod-status.sh
sudo -iu weblogic /home/weblogic/bin/paf-agent list
```

실습에서는 `paf-prod.service`에서 `active`와 `enabled`를 확인했습니다. 에이전트 목록은 등록 전에는 비어 있습니다. 다음 명령은 실제 중지 또는 기동이 필요할 때만 실행합니다.

```bash
sudo -iu weblogic /home/weblogic/bin/paf-prod-stop.sh
sudo -iu weblogic /home/weblogic/bin/paf-prod-start.sh
```

운영 PAF는 `weblogic`의 사용자 서비스와 linger로 자동 시작하도록 설정했습니다. `/data/ai-platform`이 마운트돼야 합니다. 이 서버에서 최초 재기동 시 컨테이너 내부 설정 파일의 쓰기 권한 오류가 발생해 Rootless 컨테이너에 `DAC_OVERRIDE`를 추가하고 기존 운영 볼륨으로 재기동했습니다. 이는 해당 이미지의 실습 조치입니다. 초기 컨테이너 `paf-prod-bootstrap`은 정지 상태로 보관합니다. 같은 볼륨에서 두 컨테이너를 동시에 기동하지 않습니다.

## 3. 요청이 지나가는 두 API

### 브라우저 → WLS

사용자는 HTTPS로 로그인하며 `SelectAiUsers` 그룹을 웹앱의 `chat-user` 역할에 매핑합니다. 기준 경로는 `/select-ai-agent/`입니다. 아래에서 `sales`는 관리자가 등록할 수 있는 별칭의 예입니다.

| 요청 | 본문 또는 반환값 | 의미 |
| --- | --- | --- |
| `GET api/chat` | `{"agents":[{"alias":"sales","name":"판매 이력 분석"}]}` | 등록한 별칭과 표시 이름만 반환 |
| `POST api/chat` | `{"agent":"sales","requestId":"<새 UUID>","message":"<질문>"}` | 작업을 접수하고 HTTP 202와 `job` 반환 |
| `POST api/chat` | `{"agent":"sales","poll":"<job>"}` | 처리 중 HTTP 202, 완료 시 HTTP 200과 `message`·`thread` 반환 |
| 후속 질문 | 새 요청 ID, 같은 별칭과 이전 `thread` 포함 | 같은 에이전트의 대화를 이어감 |

POST에는 `Content-Type: application/json`과 `X-Select-AI-Chat: 1`이 필요합니다. 한 세션은 한 번에 한 작업을 처리합니다. 브라우저는 약 2.5초마다 처리 결과를 확인합니다. 조회 요청마다 PAF에 원래 질문을 다시 보내지는 않습니다.

### WLS → 운영 PAF

`PafClient.java`는 운영 서버의 등록 파일에서 ID와 키를 읽고 다음과 같이 호출합니다. 실제 키는 서버에서만 사용합니다. 아래는 요청 형식입니다.

```http
POST /agentFactory/v1/integrations/agents/<운영-Agent-ID>/run HTTP/1.1
Host: 127.0.0.1:8081
Authorization: Bearer <운영-API-Key>
Content-Type: application/json

{"message":"야구용품을 구매한 미국 여성 고객의 총 구매금액은?"}
```

첫 질문에서는 `roomId`를 생략합니다. 성공한 응답의 `message`는 화면에 표시하고 `roomId`는 서버의 웹 세션에 보관합니다. 같은 대화의 후속 요청은 아래 형태입니다.

```json
{"message":"같은 조건으로 남성 고객의 총 구매금액은?","roomId":"<직전 운영 PAF 응답의 roomId>"}
```

이 프로젝트의 호출 제한은 840초입니다. `PafClient.java`의 운영 주소는 `https://127.0.0.1:8081`로 고정했습니다. 운영 PAF와 WLS를 서로 다른 서버로 분리하면 대상 호스트와 인증서의 SAN을 확인하고 클라이언트 주소를 변경해 재빌드합니다. 등록 디렉터리 `paf-prod/config/agents`는 권한 700, 각 파일은 600입니다. 인증서 교체 시 지문을 확인하고 `paf-prod/config/paf.crt`를 갱신합니다.

## 4. 빌드와 WebLogic 검사

기존 실습 서버의 `weblogic` 계정에서 실행합니다. 이 명령은 서버에 준비된 소스, npm 캐시, JDK, WLS를 사용합니다. 신규 서버에서는 먼저 운영 채팅 소스 패키지와 동일한 도구를 준비합니다.

```bash
set -eu
cd /data/ai-platform/weblogic
export JAVA_HOME="$PWD/jdk"
export ORACLE_HOME="$PWD/oracle_home"
export PATH="$JAVA_HOME/bin:$PWD/builds/select-ai-agent/toolchain/bin:$PATH"
cd builds/select-ai-production
npm ci --offline --ignore-scripts --no-audit --no-fund \
  --cache "$PWD/../select-ai-agent/toolchain/npm-cache"
bash build.sh
mkdir -p validation
java -cp "$ORACLE_HOME/wlserver/server/lib/weblogic.jar" weblogic.appc \
  -output validation/checked.war dist/select-ai-agent.war
sha256sum dist/select-ai-agent.war
```

기록된 배포본의 SHA-256은 `c5c3acf141019a323bfc12f698c6d2788faeec8b443298180ee0c3beb8b9c4b1`입니다. 재빌드 시 값이 달라질 수 있으므로 새 배포본과 서버에 복사한 WAR를 서로 대조합니다.

## 5. 배포와 복구

실행 중인 질문이 끝난 뒤 이전 WAR를 보관합니다. 이 서버에 설치한 `bin/deploy-war`가 AdminServer에 배포하거나 기존 앱을 갱신합니다.

```bash
set -eu
cd /data/ai-platform/weblogic
backup="builds/select-ai-production/validation/backup-$(date +%Y%m%d%H%M%S).war"
if test -f apps/select-ai-agent.war; then
  cp -p apps/select-ai-agent.war "$backup"
  printf '%s\n' "$backup"
fi
install -m 600 builds/select-ai-production/dist/select-ai-agent.war apps/select-ai-agent.war
cmp builds/select-ai-production/dist/select-ai-agent.war apps/select-ai-agent.war
bin/deploy-war select-ai-agent
```

```text
DEPLOYMENT select-ai-agent STATE_ACTIVE
```

실제 배포 후 로그인 전 HTTP 401과 로그인 후 HTTP 200을 확인했습니다. 운영 에이전트 등록 전에는 목록이 비어 있고 전송 버튼이 비활성화되며 직접 보낸 실행 요청에는 HTTP 503을 반환했습니다.

복구할 때는 이전 단계에서 확인한 백업 경로를 지정합니다. 되돌릴 대상이 운영 다중 에이전트 버전인지 먼저 확인합니다.

```bash
cd /data/ai-platform/weblogic
backup='<검증한 이전 WAR 경로>'
test -f "$backup" && install -m 600 "$backup" apps/select-ai-agent.war &&
  bin/deploy-war select-ai-agent
```

## 6. 오류 구분

| 관찰한 위치와 상태 | 확인할 내용 |
| --- | --- |
| 로그인 전 WLS 401 | 보호된 화면의 인증 요청. 로그인 후라면 계정과 WLS 역할 매핑 확인 |
| 운영 PAF REST 401 또는 403 | 운영 Agent ID, 키의 범위·만료·폐기 상태 확인. WLS는 이 오류를 사용자에게 502로 전달 |
| WLS 409 | 현재 세션의 최근 작업인지, 같은 에이전트인지, 이전 질문이 진행 중인지 확인 |
| WLS 503 | 미등록 별칭, 등록 파일 형식·권한 또는 실행 대기열 확인 |
| WLS 502 또는 504 | 인증서, PAF 응답, 실행 이력과 제한 시간 확인. 이미 시작한 DB 실행의 상태를 먼저 확인 |
| HTTP 200인데 금액이 다름 | [4장의 기준 SQL과 실행 이력](./04_SELECT_AI_DNL2SQL.md)을 동일 데이터와 질문으로 대조 |
