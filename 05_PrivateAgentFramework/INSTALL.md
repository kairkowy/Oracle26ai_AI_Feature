# Oracle Private Agent Factory 26.10.1 설치 및 실행

Oracle Linux VM에서 전용 OS 계정 `paf`와 rootless Podman을 사용합니다. Quickstart는 개발과 평가에 사용할 로컬 Oracle AI Database Free를 PAF 저장소로 구성합니다. 설치 키트에서 `make build`를 실행하면 `build-image.sh`가 서비스 이미지를 빌드합니다. [Oracle 배포 요건](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/prerequisites.html) · [Oracle 빌드 및 실행 관리](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/lifecycle-management.html)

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
| 운영체제와 아키텍처 | Oracle Linux Server 8.10, `x86_64` |
| 디스크 | `/home`과 `/tmp`가 있는 파일시스템에 35 GiB 사용 가능 |
| 메모리 | 전체 15 GiB, 가용 13 GiB |
| 포트 | 점검 시 `8080`, `1521`, `11434`에 리스너 없음 |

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

실습에서는 `/home/paf`와 subordinate UID/GID 할당을 확인했습니다. Podman 4.9.4와 `fuse-overlayfs` 1.13이 설치됐으며, `Linger=yes`와 `true overlay`가 출력됐습니다. 이후 PAF 설치와 운영 명령은 `paf`에서 실행합니다.

## 3. 설치 키트 다운로드 및 전송

Oracle 공식 다운로드 페이지에서 라이선스를 확인하고 Linux x86-64용 `oracle_agent_factory_X86_26.10.1.tar.gz`를 받습니다. 실습 서버에서 Registry의 `database/applied-ai` 이미지에 익명으로 접근했을 때 `401 Unauthorized`가 반환됐습니다. 설치기가 인증을 요청하면 Oracle Container Registry 사용자 이름과 발급받은 토큰을 프롬프트에서 입력합니다. [Oracle 배포본 다운로드](https://www.oracle.com/database/technologies/private-agent-factory-downloads.html) · [Oracle Container Registry](https://container-registry.oracle.com/)

Windows PowerShell에서 경로와 호스트를 바꿔 설치 키트를 업로드합니다. 이 문서의 `<SSH 사용자>`는 `sudo` 권한이 있는 서버 계정입니다.

```powershell
scp.exe -i '<SSH 키 경로>' '<다운로드 폴더>\oracle_agent_factory_X86_26.10.1.tar.gz' '<SSH 사용자>@<PAF 호스트>:~/'
ssh.exe -i '<SSH 키 경로>' '<SSH 사용자>@<PAF 호스트>'
```

## 4. Quickstart 설치

SSH 세션에서 키트를 `paf` 전용 스테이징 경로로 복사한 뒤 설치기를 실행합니다.

```bash
sudo install -d -m 0700 -o paf -g paf /home/paf/agent-factory-26.10.1
sudo install -m 0600 -o paf -g paf "$HOME/oracle_agent_factory_X86_26.10.1.tar.gz" /home/paf/agent-factory-26.10.1/
sudo -iu paf
cd "$HOME/agent-factory-26.10.1"
tar -xzf oracle_agent_factory_X86_26.10.1.tar.gz
bash interactive_install.sh
```

설치기에서 호스트 유형과 프록시를 실제 환경에 맞게 선택하고 OS 사용자 이름에 `paf`를 입력합니다. 수동 데이터베이스 설정은 건너뛰고 `2) quickstart`를 선택합니다. [Oracle Linux Quickstart 설치 가이드](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/setup-linux.html)

## 5. 실행과 초기 설정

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

브라우저에서 관리자 계정을 만들고 구성 요소를 설치합니다. LLM 연결을 **Test Connection**으로 확인하고 **Save Configuration → Finish Installation**을 완료합니다. 다시 로그인해 Agent Builder에 접근할 수 있는지 확인합니다. [Oracle 초기 설정 가이드](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/setup-linux.html)

서비스를 중지할 때는 스테이징 디렉터리에서 `make stop`을 실행합니다. `make start`로 기존 컨테이너를 다시 시작할 수 있습니다. [Oracle 서비스 관리](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/lifecycle-management.html)

## 실습 진행 상태

`paf` 계정 생성과 Podman의 rootless 실행까지 확인했습니다. 이 환경의 PAF 설치와 브라우저 기동 검증은 공식 키트 다운로드와 Registry 인증 후 진행합니다.
