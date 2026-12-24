# Oracle Private Agent Factory 26.10.1 설치 및 실행

[실습 목차](./README.md) · [운영 PAF로 이관](./PAF_PRODUCTION_CHAT.md) · [예제와 기준 SQL](./04_SELECT_AI_DNL2SQL.md)

이 문서의 명령은 **개발 PAF**를 설치하고 진단할 때 사용합니다. 운영 인스턴스는 별도 OS 계정과 볼륨으로 구성했습니다. 개발용 Compose 재생성 명령을 운영 인스턴스에 적용하지 마세요.

Oracle Linux에서 전용 OS 계정 `paf`와 rootless Podman으로 PAF를 실행합니다. **Production 모드**에서 기존 Oracle AI Database 26ai의 PDB를 저장소로 사용합니다. PAF 설치 화면에서 연결을 시험하기 전에 DB 서버에서 PDB와 저장소 계정의 권한을 준비합니다. [Oracle 배포 요건](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/prerequisites.html)

**기존 환경에서 앱을 실행하려면** 8절의 새 채팅 절차를 사용합니다. 신규 설치는 1~6절, Ollama와 데이터 소스 등록은 7절, 커스텀 튜닝과 검증은 9~10절을 참고합니다. 부록에는 실제 적용한 패치, 파생 이미지 빌드와 복구 명령이 있습니다.


## 1. 서버 점검

Oracle Linux VM에 SSH로 연결해 아키텍처와 메모리, 디스크, 사용 중인 포트를 확인합니다.

```bash
uname -m
cat /etc/os-release
df -h / /home /tmp
free -h
ss -ltn
```

| 항목 | 실습 환경에서 확인한 결과 |
| --- | --- |
| 운영체제와 아키텍처 | Oracle Linux Server 9.8, `x86_64` |
| 디스크 | Production 모드에 약 10 GB 필요. 설치 키트 압축 해제와 이미지 빌드에 사용할 여유 공간도 확인 |
| 메모리 | Production 모드에 약 8 GB 필요 |
| 포트 | PAF 서버의 HTTPS `8080`과 PAF에서 DB 리스너로 향하는 연결 확인 |

## 2. `paf` OS 계정과 Podman 준비

관리자 권한이 있는 OS 계정에서 실행합니다.

```bash
getent passwd paf >/dev/null || sudo useradd -m -s /bin/bash paf
getent passwd paf
sudo grep '^paf:' /etc/subuid /etc/subgid
sudo dnf -y install podman fuse-overlayfs
rpm -q podman fuse-overlayfs
sudo loginctl enable-linger paf
loginctl show-user paf -p Linger
sudo -iu paf podman info --format '{{.Host.Security.Rootless}} {{.Store.GraphDriverName}}'
```

`Linger=yes`와 `true overlay`를 확인합니다. `paf` 계정의 `PATH`에 `podman-compose`를 준비한 후 `sudo -iu paf podman-compose --version`으로 확인합니다. 이후 PAF 설치와 운영 명령은 `paf`에서 실행합니다. [Oracle Linux의 Podman Compose 설치](https://docs.oracle.com/en/learn/ol-podman-compose/index.html)

## 3. 설치 키트 다운로드 및 전송

Oracle 공식 다운로드 페이지에서 라이선스를 확인하고 Linux x86-64용 `oracle_agent_factory_X86_26.10.1.tar.gz`를 받습니다. 이 절차에서는 공식 키트의 `make buildaai`로 PAF 이미지를 빌드합니다. [Oracle 배포본 다운로드](https://www.oracle.com/database/technologies/private-agent-factory-downloads.html) · [Oracle 이미지 빌드 명령](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/lifecycle-management.html)

Windows PowerShell에서 경로와 호스트를 바꿔 설치 키트를 업로드합니다. 이 문서의 `<SSH 사용자>`는 `sudo` 권한이 있는 서버 계정입니다.

```powershell
scp.exe -i '<SSH 키 경로>' '<다운로드 폴더>\oracle_agent_factory_X86_26.10.1.tar.gz' '<SSH 사용자>@<PAF 호스트>:~/'
ssh.exe -i '<SSH 키 경로>' '<SSH 사용자>@<PAF 호스트>'
```

## 4. DB 서버에서 PDB와 저장소 계정 준비

### 4.1 리스너와 `MAX_STRING_SIZE` 확인

DB 서버에서 Oracle 소프트웨어 소유자로 `lsnrctl status`를 실행합니다. PDB 서비스가 등록되어 있는지 확인하고, 리스너에 표시되는 호스트, 포트, 프로토콜(`TCP` 또는 `TCPS`)을 기록합니다. PAF 화면의 연결 값은 실제 리스너와 일치해야 합니다. [Oracle Net 리스너 설정](https://docs.oracle.com/en/database/oracle/oracle-database/26/netrf/protocol-address-configuration.html)

DB 서버에서 `sqlplus / as sysdba`로 연결하고 대상 PDB로 전환합니다. 아래는 `ORCLPDB2` 예제입니다.

```sql
ALTER SESSION SET CONTAINER = ORCLPDB2;
SHOW CON_NAME

SELECT value
FROM sys.v_$parameter
WHERE name = 'max_string_size';

SELECT directory_name, directory_path
FROM dba_directories
WHERE directory_name = 'DATA_PUMP_DIR';
```

`MAX_STRING_SIZE`가 `EXTENDED`인지 확인합니다. `STANDARD`라면 DBA가 대상 PDB에 대한 Oracle 전환 절차를 별도 작업으로 적용한 뒤 진행합니다. `DATA_PUMP_DIR`는 아래 권한을 부여하기 전에 대상 PDB에서 확인합니다. [Oracle PDB 사전 요건](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/faq.html)

### 4.2 저장소 계정과 필수 권한

같은 PDB에서 전용 저장소 계정 `PAF_REPO`와 읽기 전용 보조 계정 `AAI_RO_PAF_REPO`를 만듭니다. 두 계정에 같은 비밀번호를 지정합니다. 아래 `PAF_REPO_PASSWORD`를 실제 비밀번호로 바꾸고 `USERS` 테이블스페이스와 할당량은 DB 환경에 맞춥니다. [Oracle 26.10 PDB 권한 목록](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/database-setup.html) · [Oracle 보조 계정 비밀번호 요건](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/deploy-from-image.html)

`AAI_RO_`는 PAF가 보조 계정을 찾는 데 사용하는 고정 접두사입니다. 저장소 사용자 이름 앞에 붙입니다. 예를 들어 `LAB`의 보조 계정은 `AAI_RO_LAB`입니다. 이 이름으로 계정을 만든 후 `CREATE SESSION`을 별도로 부여합니다. [Oracle PAF 보조 계정 명명 규칙](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/database-setup.html)

```sql
CREATE USER PAF_REPO IDENTIFIED BY "PAF_REPO_PASSWORD"
  DEFAULT TABLESPACE USERS QUOTA UNLIMITED ON USERS;

GRANT CREATE SESSION, CREATE TABLE, CREATE SEQUENCE, CREATE TRIGGER,
      CREATE TYPE, CREATE PROCEDURE, CREATE VIEW, CREATE SYNONYM,
      CREATE JOB TO PAF_REPO;
GRANT READ, WRITE ON DIRECTORY DATA_PUMP_DIR TO PAF_REPO;
GRANT SELECT ON SYS.V_$PARAMETER TO PAF_REPO;
GRANT CTXAPP TO PAF_REPO;
GRANT EXECUTE ON CTXSYS.CTX_DDL TO PAF_REPO;
GRANT SELECT ON SYS.V_$SQL_PLAN TO PAF_REPO;
GRANT EXECUTE ON SYS.DBMS_AQ TO PAF_REPO;
GRANT EXECUTE ON SYS.DBMS_AQADM TO PAF_REPO;

CREATE USER AAI_RO_PAF_REPO IDENTIFIED BY "PAF_REPO_PASSWORD" ACCOUNT UNLOCK;
GRANT CREATE SESSION TO AAI_RO_PAF_REPO;
```

### 4.3 부여 결과 확인

DBA 세션에서 계정 상태와 보조 계정의 직접 권한을 확인합니다.

```sql
SELECT username, account_status
FROM dba_users
WHERE username IN ('PAF_REPO', 'AAI_RO_PAF_REPO');

SELECT grantee, privilege
FROM dba_sys_privs
WHERE grantee IN ('PAF_REPO', 'AAI_RO_PAF_REPO')
ORDER BY grantee, privilege;

SELECT granted_role
FROM dba_role_privs
WHERE grantee = 'PAF_REPO' AND granted_role = 'CTXAPP';

SELECT owner, table_name, privilege
FROM dba_tab_privs
WHERE grantee = 'PAF_REPO'
  AND table_name IN ('DATA_PUMP_DIR', 'V_$PARAMETER', 'V_$SQL_PLAN',
                     'CTX_DDL', 'DBMS_AQ', 'DBMS_AQADM')
ORDER BY owner, table_name, privilege;
```

`PAF_REPO`로 로그인해 `SELECT value FROM sys.v_$parameter WHERE name = 'max_string_size';`가 `EXTENDED`를 반환하는지 확인합니다. 화면에서 기존 `LAB`을 저장소 계정으로 사용하는 경우 보조 계정은 `AAI_RO_LAB`입니다. `MISSING: companion`이 나오면 DBA 세션에서 보조 계정이 있는지 확인해 없을 때만 생성하고 `CREATE SESSION`을 부여합니다.

```sql
CREATE USER AAI_RO_LAB IDENTIFIED BY "LAB의_현재_비밀번호" ACCOUNT UNLOCK;
GRANT CREATE SESSION TO AAI_RO_LAB;
```

기존 저장소 계정의 권한은 실제 조회 결과를 보고 보완합니다. `Unverified`는 권한 확인이 끝나지 않았다는 의미이므로 DBA가 조회 결과를 확인한 후 누락된 권한만 부여합니다.

## 5. PAF Production 설치

SSH 세션에서 키트를 `paf` 전용 스테이징 경로에 복사합니다. `paf` 계정으로 PAF 이미지를 빌드하고 배포합니다.

```bash
sudo install -d -m 0700 -o paf -g paf /home/paf/agent-factory-26.10.1
sudo install -m 0600 -o paf -g paf "$HOME/oracle_agent_factory_X86_26.10.1.tar.gz" /home/paf/agent-factory-26.10.1/
sudo -iu paf
cd "$HOME/agent-factory-26.10.1"
tar -xzf oracle_agent_factory_X86_26.10.1.tar.gz
make buildaai
make install
```

설치기는 DB 이미지가 없는 구성에서 Production 모드를 사용합니다. 접근 범위를 묻는 경우 SSH 터널로 접속하려면 **Private to this host**를 선택합니다. [Oracle Linux Production 설치](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/setup-linux.html)

## 6. 실행과 초기 설정

설치 완료 후 스테이징 디렉터리에서 실행 상태를 확인합니다. 중지된 서비스를 다시 시작할 때는 `make start`를 사용합니다.

```bash
sudo -iu paf
cd "$HOME/agent-factory-26.10.1"
podman ps
make logs
```

SSH 터널을 사용할 경우 Windows PowerShell에서 다음을 실행하고 [PAF 초기 화면](https://localhost:18080/agentFactory/)을 엽니다.

```powershell
ssh.exe -i '<SSH 키 경로>' -o ExitOnForwardFailure=yes -N -L 127.0.0.1:18080:127.0.0.1:8080 '<SSH 사용자>@<PAF 호스트>'
```

### 웹 초기 설정 (Basic / TCP)

1. **User Configuration**에서 PAF 웹 관리자 이메일과 비밀번호를 설정합니다.
2. **Database Configuration**에서 **Connection type → Basic**, **Connection protocol → TCP**를 선택합니다. 4절에서 확인한 리스너 호스트와 포트(예제 `1521`), PDB 서비스명, 저장소 사용자(`PAF_REPO` 또는 `LAB`)와 비밀번호를 입력합니다.
3. **Air-gapped**는 DB 서버의 인터넷 접속 여부에 맞춥니다. Wallet을 사용하지 않는 TCP 구성에서는 **Does the database server use a wallet? → No**로 설정합니다. 이전에 Wallet을 `Yes`로 선택했다면 **Air-gapped → No**를 잠시 선택해 질문을 다시 표시하고 Wallet을 `No`로 바꾼 뒤, 폐쇄망이면 **Air-gapped → Yes**로 되돌립니다. 폐쇄망에서는 기본 Knowledge Assistant 설치를 건너뜁니다.
4. **Test Connection → Next → Install** 순으로 진행합니다. **LLM Configuration**에서 7.1절의 모델 연결을 확인한 뒤 **Save Configuration → Finish Installation**을 완료하고 로그인합니다. [Oracle 초기 설정 가이드](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/setup-linux.html)

### 일상 운영과 웹 접속

일반 설치에서는 `paf` 계정으로 설치 디렉터리에서 다음 명령을 사용합니다. 시작과 중지는 필요한 동작 하나만 실행합니다.

| 작업 | 명령 |
| --- | --- |
| 시작 | `make start` |
| 상태 확인 | `podman ps --filter name=oracle-applied-ai-label` |
| 로그 확인 | `make logs` |
| 중지 | `make stop` |

실습 서버에는 사용자용 시작·중지 스크립트도 구성했습니다. `paf-start.sh`는 `podman-start.sh`로 사용자 `podman.socket`을 시작한 뒤 `make start`를 실행합니다. `paf-stop.sh`는 `make stop`을 실행한 뒤 `podman-stop.sh`로 소켓과 API 서비스를 중지합니다. 이 스크립트가 설치된 서버에서는 관리 계정에서 다음과 같이 호출합니다.

```bash
# 시작
sudo -iu paf /home/paf/bin/paf-start.sh
sudo -iu paf podman ps
```

```bash
# 중지할 때만 실행
sudo -iu paf /home/paf/bin/paf-stop.sh
```

`podman port oracle-applied-ai-label`로 게시 주소를 확인합니다. `127.0.0.1:8080`이면 6절의 SSH 터널을 사용합니다. 외부 인터페이스에 포트를 게시한 환경에서는 접근이 허용된 PC에서 `https://<PAF 호스트>:8080/agentFactory/`를 엽니다. [Oracle 서비스 관리](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/lifecycle-management.html)

## 7. 모델과 데이터 소스 구성

이 실습은 `LAB@ORCLPDB2`에 기존 판매 이력 POC와 `POC_H3_CHAIN_TEAM`이 준비된 환경을 사용합니다. PAF 저장소에는 앱 설정과 워크플로우가 저장됩니다. Agent Builder에서 팀을 조회하고 실행할 때는 별도로 등록한 데이터 소스 `lab`을 사용합니다. 초기 개발 실습은 두 연결에 `LAB` 계정을 사용했습니다. 운영 저장소는 `PAF_PROD`와 `AAI_RO_PAF_PROD`로 분리했습니다. 운영의 업무 데이터 소스 `lab`은 관리자가 따로 등록합니다.

### 7.1 Ollama 연결

**LLM Configuration → Generative model**에서 다음 값을 입력하고 **Test connection**을 실행합니다.

| 항목 | 실습 값 |
| --- | --- |
| Configuration name | `llm_model_entry` |
| LLM provider | `Ollama` |
| Model ID | `granite4.1:8b` |
| URL | `http://service-ollama` |
| Port | `80` |

포트 `80`은 실습망에서 Ollama를 제공하는 포트입니다. 컨테이너에서 이름을 해석할 수 없다면 `podman-compose.yaml`과 `podman-compose-prod.yaml`의 기존 `services.oracle_applied_ai` 아래에 다음 매핑을 추가합니다. 먼저 두 파일을 백업하고 `<Ollama 서버 IP>`를 실제 주소로 바꿉니다. 기존 `extra_hosts`가 있으면 목록에 한 줄만 추가합니다.

```yaml
services:
  oracle_applied_ai:
    extra_hosts:
      - "service-ollama:<Ollama 서버 IP>"
```

매핑을 변경했다면 `paf` 계정으로 설치 디렉터리에서 PAF 컨테이너를 재생성합니다. 실행 중인 PAF 요청이 끝난 뒤 진행합니다.

```bash
cd "$HOME/agent-factory-26.10.1"
podman-compose -p applied-ai-agent_factory -f podman-compose.yaml \
  up -d --no-deps --force-recreate oracle_applied_ai
podman exec oracle-applied-ai-label getent hosts service-ollama
podman exec oracle-applied-ai-label curl -fsS http://service-ollama:80/api/tags
```

응답 목록에서 모델 이름과 태그를 확인합니다. **Embedding model**과 **Configure Agent Memory**는 이번 실습에서 건너뛰었습니다. DB에 등록한 ONNX 모델 `LAB.MULTILINGUAL_E5_SMALL`은 PAF의 `Local` 모델 ID 입력란에서 자동으로 검색되지 않습니다. 팀이 사용하는 DB의 AI 프로파일은 다음 단계에서 별도로 확인합니다.

### 7.2 데이터 소스 `lab` 등록

1. 로그인 후 **Data Sources → Add data source → Database**를 엽니다. `lab`이 이미 있으면 해당 연결을 열어 값을 확인합니다.
2. 이름은 `lab`, DB 연결은 **Basic / TCP**, 포트는 `1521`로 설정합니다. 기존 POC의 DB 호스트, `ORCLPDB2`의 리스너 서비스명, `LAB` 계정과 비밀번호를 입력합니다.
3. **Test Connection**에 성공하면 저장합니다. **Settings → Select AI Framework**에서 데이터 소스 `lab`을 선택하고 기존 `POC_N3_AGENT_PROFILE`을 확인합니다. 선택 목록에는 등록한 이름 `lab`이 표시됩니다.
4. Agent Builder에서 기존 팀이 보이는지 확인합니다. 팀이 없으면 `lab`이 가리키는 사용자와 PDB, 해당 PDB의 POC 배포 상태를 점검합니다. [Oracle Select AI 구성](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/select-ai.html)

## 8. Agent Builder에서 판매 이력 조회 실행

### 8.1 워크플로우 만들기

```text
Chat Input (Message) → In-Database Team (Prompt) → Chat Output
                                │
                     LAB.POC_H3_CHAIN_TEAM
                       표준화 → 조회 → 검토
```

1. **Agent Builder**에서 새 플로우를 열고 **Chat Input**, **In-Database Team**, **Chat Output**을 캔버스에 놓습니다.
2. **In-Database Team**에서 **Choose Existing**을 선택합니다. Database는 `lab`, Team은 `POC_H3_CHAIN_TEAM`으로 지정합니다.
3. **Chat Input**의 **Message** 출력을 **In-Database Team**의 **Prompt** 입력에 연결합니다. 질문은 채팅할 때마다 사용자가 입력합니다. Prompt에 고정 문구를 넣을 필요가 없습니다.
4. **In-Database Team**의 결과 출력을 **Chat Output**의 메시지 입력에 연결하고 저장합니다. 세 태스크는 DB 팀에 정의된 순서로 실행됩니다. [Oracle Agent Builder 노드 설명](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/agent-builder-components.html)

### 8.2 새 채팅에서 실행하기

저장한 플로우의 **Playground**에서 새 채팅을 열고 다음 질문을 보냅니다.

> 야구용품을 구매한 미국 여성 고객의 총 구매금액은?

실습 데이터의 기준 결과는 **6,063,776.96**입니다. PAF가 채팅별 대화 ID를 관리합니다. 이전 실행이 `WAITING_FOR_HUMAN`이면 같은 채팅의 다음 입력이 기존 질문에 대한 보충 답변으로 처리될 수 있습니다. 수정 전후를 비교할 때는 새 채팅에서 같은 질문을 실행합니다.

## 9. 커스텀 튜닝 적용 범위와 원인

실습 환경은 PAF `26.10.1.0.0`과 번들 Select AI Python SDK `1.4.1`을 사용합니다. 아래 두 변경은 이 환경에서 확인한 호환성 문제를 해결하기 위해 PAF 컨테이너에 적용했습니다. 기존 POC의 PL/SQL 함수와 Agent, Task, Tool, Team 정의는 그대로 사용합니다. **새로 구축할 때 두 오류가 재현되면 부록의 이미지 빌드와 배포 절차를 진행합니다.** 적용된 서버에서는 10절에서 실행 결과를 확인합니다.

| 구분 | SDK의 기존 팀 조회 | PAF의 팀 실행 |
| --- | --- | --- |
| 파일 | `select_ai/agent/team.py` | `selectaiUtils/select_ai_team.py` |
| 증상 | `TeamAttributes.__init__() got an unexpected keyword argument 'long_term_memory_length'` | 표준화 도구가 `CONVERSATION_REQUIRED`를 반환하고 영어로 상품 종류와 기간을 재질문 |
| 적용 범위 | 해당 이미지에서 동기 방식으로 기존 팀을 조회하는 경로 전체 | 접속 사용자 `LAB`, PDB `ORCLPDB2`, 팀 `POC_H3_CHAIN_TEAM`이 모두 일치하는 호출 |
| 변경 사항 | `TeamAttributes` 생성 직전에 응답 사본에서 해당 키 하나를 제외 | 같은 DB 연결에 채팅의 대화 ID를 설정해 팀 실행 후 이전 상태 복원 |

### 9.1 SDK의 팀 속성 처리

DB가 반환한 `long_term_memory_length`를 번들 SDK의 `TeamAttributes` 생성자가 받지 못해 팀 조회에서 중단됐습니다. 동기 `_get_attributes`에서 `post_processed_attributes.pop("long_term_memory_length", None)`를 실행합니다. DB에 저장된 팀 속성은 유지됩니다.

### 9.2 DB 세션의 대화 ID 설정

기존 POC는 SQL*Plus에서 `SET_PROFILE`, `SET_CONVERSATION_ID`, `SET_TEAM`으로 세션을 준비한 뒤 `SELECT AI AGENT`를 실행합니다. PAF 노드는 SDK의 `team_obj.run`을 통해 `DBMS_CLOUD_AI_AGENT.RUN_TEAM`의 `params.conversation_id`로 채팅 ID를 전달합니다.

실패한 실행의 팀 이력에는 대화 ID가 있었습니다. 같은 실행의 표준화 도구가 `DBMS_CLOUD_AI.GET_CONVERSATION_ID()`로 읽은 세션 값은 `NULL`이었습니다. 이 도구는 현재 대화와 실행 중인 태스크를 연결해야 원래 질문을 찾을 수 있습니다.

1. PAF의 `run_team()`에서 현재 세션의 사용자와 PDB를 확인하고 이전 대화 ID를 읽습니다.
2. 채팅 ID와 다르면 `DBMS_CLOUD_AI.SET_CONVERSATION_ID`로 설정합니다. 기존 SDK 호출의 `params.conversation_id`에도 같은 값을 넘깁니다.
3. 실행이 끝나거나 예외가 발생하면 `finally`에서 이전 ID를 복원합니다. 이전 값이 없었다면 `CLEAR_CONVERSATION_ID`를 호출합니다. 복원에 실패하면 서버 로그에 `Could not restore Select AI team conversation` 경고가 남습니다.

별도 SQL 세션에서 ID를 설정하면 그 세션에만 적용됩니다. PAF의 **In-Database Team**이 사용하는 연결에서 설정과 실행이 함께 이뤄져야 합니다. [Oracle DBMS_CLOUD_AI 대화 관리](https://docs.oracle.com/en/database/oracle/oracle-database/26/arpls/DBMS_CLOUD_AI.html)

## 10. PAF 실행 이력과 결과 확인

`LAB@ORCLPDB2`로 접속한 SQL*Plus 또는 SQLcl에서 실행합니다. PAF와 다른 세션에서 이력을 볼 때는 실행 시각과 대화 제목으로 대상 실행을 찾고 **같은 `TEAM_EXEC_ID`**로 태스크와 도구를 조회합니다.

```sql
SET LINESIZE 220
SET PAGESIZE 50
SET LONG 4000
COLUMN conversation_title FORMAT A42
COLUMN team_exec_id FORMAT A36
COLUMN conversation_id FORMAT A36

SELECT h.team_exec_id, h.conversation_id, h.state,
       SYS_EXTRACT_UTC(h.start_date) AS start_utc, c.conversation_title
FROM user_ai_agent_team_history h
LEFT JOIN user_cloud_ai_conversations c ON c.conversation_id = h.conversation_id
WHERE h.team_name = 'POC_H3_CHAIN_TEAM'
ORDER BY h.start_date DESC
FETCH FIRST 10 ROWS ONLY;
```

테스트 시각에 해당하는 `TEAM_EXEC_ID`를 아래 입력란에 붙여 넣습니다. 첫 태스크의 입력이 보낸 질문과 일치하는지 확인합니다.

```sql
SET DEFINE ON
ACCEPT run_id CHAR PROMPT 'TEAM_EXEC_ID > '
VARIABLE team_exec_id VARCHAR2(128)
EXEC :team_exec_id := '&run_id';
UNDEFINE run_id

SELECT task_order, task_name, state, input, result
FROM user_ai_agent_task_history
WHERE team_exec_id = :team_exec_id
ORDER BY task_order;

WITH calls AS (
  SELECT task_order, invocation_id, tool_name,
         COALESCE(JSON_VALUE(tool_output, '$.result' RETURNING CLOB),
                  JSON_VALUE(output, '$.result' RETURNING CLOB),
                  tool_output, output) AS payload
  FROM user_ai_agent_tool_history
  WHERE team_exec_id = :team_exec_id
)
SELECT task_order, tool_name,
       JSON_VALUE(payload, '$.status') AS tool_status,
       JSON_VALUE(payload, '$.error_code') AS error_code
FROM calls
ORDER BY task_order, invocation_id;
```

2026년 12월 23일 04:47:13 UTC에 시작한 `Agent Factory Select AI conversation` 실행에서 기준 질문과 다음 이력을 확인했습니다.

| 순서 | Task | 상태 | Tool | Tool 결과 |
| --- | --- | --- | --- | --- |
| 0 | `POC_H3_STANDARD_TASK` | `SUCCEEDED` | `POC_H3_STANDARD_TOOL` | `READY` |
| 1 | `POC_H3_QUERY_TASK` | `SUCCEEDED` | `POC_H3_EXECUTE_TOOL` | `NATIVE_SQL_OBSERVED` |
| 2 | `POC_H3_REVIEW_TASK` | `SUCCEEDED` | `POC_H3_REVIEW_TOOL` | `OBSERVED_NATIVE_SQL_RESULT` |

팀 상태는 `SUCCEEDED`였고 최종 검토 결과에 `6063776.96`이 기록됐습니다. 배포된 PAF 팀 메서드를 직접 호출한 별도 검증에서도 같은 금액과 실행 후 대화 ID 정리를 확인했습니다.

| 증상 | 확인 및 조치 |
| --- | --- |
| 팀 선택 또는 조회 시 `long_term_memory_length` 오류 | 9.1절의 SDK 보정이 포함된 이미지가 실제 구동 중인지 확인합니다. |
| 추가 질문이 나오고 `WAITING_FOR_HUMAN`에 머무름 | 첫 도구의 `error_code`를 확인합니다. `CONVERSATION_REQUIRED`이면 9.2절의 사용자·PDB·팀 조건과 배포 이미지를 대조합니다. |
| `RUNNING` 상태가 지속됨 | 같은 실행 ID에서 마지막으로 끝난 태스크와 도구를 확인합니다. 표준화, 조회, 검토가 각각 모델을 호출하므로 완료까지 수 분이 걸릴 수 있습니다. |
| 팀은 성공했지만 답이 다름 | 첫 태스크 입력과 검토 태스크 결과, 검토 도구가 사용한 SQL과 POC 기준 SQL의 조건을 비교합니다. |

## 부록. 커스텀 이미지 재현과 복구

### A. 원본 파일 추출

아래 명령은 Linux의 `paf` 계정으로 같은 Bash 세션에서 순서대로 실행합니다. 원본 이미지 `26.10.1.0.0`과 GNU `patch`가 필요합니다. `patch`가 없으면 OS 관리자가 `sudo dnf install patch`로 설치합니다. 버전을 올릴 때는 새 원본에서 두 증상의 재현 여부와 SDK 시그니처를 먼저 확인합니다.

```bash
sudo -iu paf
cd "$HOME/agent-factory-26.10.1"
stage="$PWD"
base=localhost/applied-ai-label:26.10.1.0.0
sdk_image="$base-team-fetch-compat"
team_image="$base-team-session-compat"
root=/home/aaiuser/install/agent_factory
sdk_path="$root/third_party/python3/lib/python3.12/site-packages/select_ai/agent/team.py"
team_path="$root/app/util/agent_builder_utils/selectaiUtils/select_ai_team.py"
podman image exists "$base"
work=$(mktemp -d "$stage/team-compat.XXXXXX")
cd "$work"
(
  set -eu
  cid=$(podman create --pull=never --network=none "$base")
  trap 'podman rm "$cid" >/dev/null' EXIT
  podman cp "$cid:$sdk_path" team.py
  podman cp "$cid:$team_path" select_ai_team.py
)
```

### B. 두 파일에 변경분 적용

아래 블록은 26.10.1 실습 이미지와 원본을 비교해 얻은 변경분입니다. `--dry-run`에서 실패하면 파일 경로와 버전을 확인합니다.

```bash
cat > team-compat.patch <<'PATCH'
--- team.py
+++ team.py
@@ -132,4 +132,5 @@
                     else:
                         post_processed_attributes[k] = v
+                post_processed_attributes.pop("long_term_memory_length", None)
                 return TeamAttributes(**post_processed_attributes)
             else:
--- select_ai_team.py
+++ select_ai_team.py
@@ -391,5 +391,22 @@
                 previous_timeout_ms = connection.call_timeout
                 connection.call_timeout = max(previous_timeout_ms, 480_000)
+                restore_conversation = False
+                previous_conversation = None
                 try:
+                    if team_eff.upper() == "POC_H3_CHAIN_TEAM":
+                        cursor.execute(
+                            "select sys_context('USERENV', 'SESSION_USER'), "
+                            "sys_context('USERENV', 'CON_NAME') from dual"
+                        )
+                        if cursor.fetchone() == ("LAB", "ORCLPDB2"):
+                            previous_conversation = cursor.callfunc(
+                                "DBMS_CLOUD_AI.GET_CONVERSATION_ID", str
+                            )
+                            if previous_conversation != conv_eff:
+                                cursor.callproc(
+                                    "DBMS_CLOUD_AI.SET_CONVERSATION_ID", [conv_eff]
+                                )
+                                restore_conversation = True
+
                     team_obj = SelectAIConnection.team_fetch(team_eff)
                     resp = team_obj.run(
@@ -400,4 +417,18 @@
                 finally:
                     try:
+                        if restore_conversation:
+                            if previous_conversation is None:
+                                cursor.callproc("DBMS_CLOUD_AI.CLEAR_CONVERSATION_ID")
+                            else:
+                                cursor.callproc(
+                                    "DBMS_CLOUD_AI.SET_CONVERSATION_ID",
+                                    [previous_conversation],
+                                )
+                    except Exception as exc:
+                        logger.warning(
+                            "Could not restore Select AI team conversation "
+                            "exception_class=%s", exc.__class__.__name__,
+                        )
+                    try:
                         connection.call_timeout = previous_timeout_ms
                     except Exception as exc:
PATCH
patch --dry-run --fuzz=0 -p0 < team-compat.patch &&
  patch --fuzz=0 -p0 < team-compat.patch
```

### C. 파생 이미지 빌드

SDK 보정 이미지를 먼저 만들고 이를 기반으로 세션 보정 이미지를 만듭니다. 첫 번째 이미지에는 SDK 변경만, 두 번째 이미지에는 두 변경이 모두 들어갑니다.

```bash
(
  set -eu
  cd "$work"
  cat > Containerfile.sdk <<EOF
FROM $base
COPY --chmod=0755 team.py $sdk_path
EOF
  podman build --pull=never -f Containerfile.sdk -t "$sdk_image" .
  cat > Containerfile.team <<EOF
FROM $sdk_image
COPY --chmod=0755 select_ai_team.py $team_path
EOF
  podman build --pull=never -f Containerfile.team -t "$team_image" .
)
```

### D. Compose 적용 및 확인

실행 중인 요청이 끝난 뒤 진행합니다. 실습에서 사용한 프로젝트는 `applied-ai-agent_factory`, 서비스는 `oracle_applied_ai`입니다. 다른 설치 환경에서는 `podman inspect`로 실제 이름을 확인합니다. 두 Compose 파일을 백업하고 이미지 항목만 변경합니다.

```bash
cd "$stage"
podman inspect oracle-applied-ai-label --format '{{ index .Config.Labels "com.docker.compose.project" }} {{ index .Config.Labels "com.docker.compose.service" }}'
backup="before-team-compat.$(date -u +%Y%m%d%H%M%S)"
echo "$backup"
(
  set -eu
  podman image exists "$team_image"
  for file in podman-compose.yaml podman-compose-prod.yaml; do
    test "$(grep -Fc "image: $base" "$file")" = 1
    cp -p "$file" "$file.$backup"
  done
  for file in podman-compose.yaml podman-compose-prod.yaml; do
    sed -i -E "s|^([[:space:]]*image: )localhost/applied-ai-label:26[.]10[.]1[.]0[.]0(-team-fetch-compat)?[[:space:]]*$|\1$team_image|" "$file"
    grep -F "image: $team_image" "$file"
  done
  podman-compose -p applied-ai-agent_factory -f podman-compose.yaml \
    up -d --no-deps --force-recreate oracle_applied_ai
)
```

서비스 기동이 끝나면 다음을 실행합니다. `curl -k`는 실습용 자체 서명 인증서를 사용하는 로컬 응답 확인에 사용합니다.

```bash
podman inspect oracle-applied-ai-label --format '{{.ImageName}}'
curl -ksS -o /dev/null -w 'HTTP %{http_code}\n' https://127.0.0.1:8080/agentFactory/
```

```text
localhost/applied-ai-label:26.10.1.0.0-team-session-compat
HTTP 200
```

8절의 새 채팅을 실행하고 10절의 태스크 상태와 금액을 확인합니다. 웹 응답 코드만으로 팀 실행 성공을 판정할 수 없습니다.

### E. 이전 이미지로 복구

D절에서 출력한 `backup` 값을 사용합니다. 새 셸에서는 설치 디렉터리로 이동해 `backup`을 다시 지정합니다. 백업 이후 Compose에 추가한 설정이 있다면 먼저 차이를 확인합니다.

```bash
(
  set -eu
  cd "$HOME/agent-factory-26.10.1"
  test -f "podman-compose.yaml.$backup"
  test -f "podman-compose-prod.yaml.$backup"
  cp -p "podman-compose.yaml.$backup" podman-compose.yaml
  cp -p "podman-compose-prod.yaml.$backup" podman-compose-prod.yaml
  podman-compose -p applied-ai-agent_factory -f podman-compose.yaml \
    up -d --no-deps --force-recreate oracle_applied_ai
  podman inspect oracle-applied-ai-label --format '{{.ImageName}}'
)
```

복구 후 D절의 HTTPS 응답과 실제 이미지 태그를 다시 확인합니다.
