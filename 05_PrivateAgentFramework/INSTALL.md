# Oracle Private Agent Factory 26.10.1 설치 및 실행

Oracle Linux에서 전용 OS 계정 `paf`와 rootless Podman으로 PAF를 실행합니다. **Production 모드**에서 기존 Oracle AI Database 26ai의 PDB를 저장소로 사용합니다. PAF 설치 화면에서 연결을 시험하기 전에 DB 서버에서 PDB와 저장소 계정의 권한을 준비합니다. [Oracle 배포 요건](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/prerequisites.html)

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
4. **Test Connection → Next → Install** 순으로 진행합니다. **LLM Configuration**에서 사용할 모델의 연결을 확인한 뒤 **Save Configuration → Finish Installation**을 완료하고 로그인합니다. [Oracle 초기 설정 가이드](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/setup-linux.html)

서비스를 중지할 때는 스테이징 디렉터리에서 `make stop`을 실행합니다. `make start`로 기존 컨테이너를 다시 시작할 수 있습니다. [Oracle 서비스 관리](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/lifecycle-management.html)

## 실습 진행 상태

PAF Production 컨테이너 배포와 HTTPS 초기 설치 화면 응답을 확인했습니다. DB 연결과 LLM 설정은 대상 환경에서 4절로 준비한 뒤 검증합니다.
