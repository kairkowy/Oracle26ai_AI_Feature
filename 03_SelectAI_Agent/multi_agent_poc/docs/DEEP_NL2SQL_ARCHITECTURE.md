# Deep NL2SQL POC 아키텍처

[실행 가이드](../../README.md#rdfowl-그래프-활용-deep-nl2sql) · [DB → RDF/OWL 변환 가이드](DEEP_NL2SQL_DB_TO_RDF_OWL.md) · [SQL·PL/SQL 코드 전문](DEEP_NL2SQL_SQL_SOURCE.md)

## Agent 아키텍처

```mermaid
sequenceDiagram
    participant U as 사용자
    participant P as DNL2SQL_RUN
    participant T as DNL2SQL_TEAM
    participant K as 업무 지식 Agent
    participant G as RDF 그래프 조회 도구
    participant Q as 판매 조회 Agent
    participant S as Select AI SQL Tool
    participant L as LAB 판매이력 테이블

    U->>P: 업무 자연어 질문
    P->>G: RDF 그래프에서 업무 범위 확인
    alt 업무 범위 미해소
        G-->>P: 확인 사유
        P-->>U: 확인 사유 안내
    else 업무 범위 확인
    P->>T: 실행 범위 내 질문
    T->>K: 첫 번째 Task
    K->>G: DNL2SQL_LOOKUP_TOOL 호출
    G->>G: SEM_MATCH로 업무 개념·지표·코드 조회
    G-->>T: 실행 상태에 그래프 맥락 JSON 저장
    T->>Q: 두 번째 Task
    Q->>Q: DNL2SQL_QUERY_TOOL로 저장된 맥락 확인
    alt 업무 맥락 해소
        Q->>S: 원 질문과 그래프 맥락을 QUERY에 전달
        S->>L: LAB 판매용 프로파일로 생성한 SQL 실행
        L-->>S: 조회 결과
        S-->>Q: SQL Tool 원시 결과
        Q-->>U: 판매 조회 답변
    else 필요한 업무 개념을 해소하지 못함
        Q-->>U: 확인이 필요한 이유 반환
    end
    end
```

| 구성 | 코드에서 맡는 역할 |
|---|---|
| `DNL2SQL_RUN` | 질문마다 대화를 생성하고 그래프에서 범위를 먼저 확인한다. 범위가 해소되면 원문과 추론 모드를 실행 상태에 넣어 순차 Team을 실행한다. 범위가 해소되지 않으면 확인 사유를 반환한다. |
| `DNL2SQL_KNOWLEDGE_AGENT` | `DNL2SQL_LOOKUP_TOOL`을 호출한다. 조회 도구가 `dnl2sql_context`에 해소된 지표, 실물 코드, 컬럼과 조인 정보를 저장한다. |
| `DNL2SQL_QUERY_AGENT` | `DNL2SQL_QUERY_TOOL`을 호출한다. 도구가 원문과 저장된 맥락으로 자연어 프롬프트를 만들고, `READY` 상태에서 `DNL2SQL_NATIVE_SQL`을 호출한다. |
| `DNL2SQL_NATIVE_SQL` | `POC_N3_SALES_PROFILE`로 SQL을 생성하고 `RUNSQL`로 실행한다. Agent의 모델 설정은 `POC_N3_AGENT_PROFILE`을 사용한다. |
| 검증 SQL | 대화 ID로 Tool 호출 순서, 전달된 그래프 맥락, 실행 SQL, 원시 결과를 확인하고 LAB 기준 집계와 비교한다. |

[그래프 조회 도구](../deep_nl2sql_02_graph_tool.sql) · [Agent·Team 등록 및 실행](../deep_nl2sql_03_agents.sql) · [실행 검증](../deep_nl2sql_05_verify_agent.sql)

## 데이터 아키텍처

```mermaid
flowchart LR
    subgraph LAB["Oracle AI Database 26ai · LAB"]
        direction LR
        STD["기존 표준화 테이블<br/>용어·동의어·표준값·지표·조인 정의"]
        CH["CHANNELS<br/>실제 채널 ID·표시명"]
        STG["DNL2SQL_RDF_STAGE<br/>주어·술어·목적어"]
        RDF["DNL2SQL_BIZ<br/>명시적 RDF/OWL 업무 지식"]
        RDFS["DNL2SQL_RDFS<br/>하위 클래스 추론"]
        OWL["DNL2SQL_OWL<br/>OWLPrime 동치 클래스 추론"]
        CTX["SEM_MATCH<br/>업무 맥락 JSON"]
        DATA["SH 판매이력 기본 테이블<br/>SALES · PRODUCTS · CUSTOMERS · COUNTRIES · TIMES"]

        STD --> STG
        CH --> STG
        STG -->|"RDF 적재"| RDF
        RDF -->|"RDFS"| RDFS
        RDF -->|"OWLPrime"| OWL
        RDF -->|"ASSERTED 모드"| CTX
        RDFS -->|"RDFS 모드"| CTX
        OWL -->|"OWL 모드"| CTX
    end

    CTX -->|"지표·필터·조인 근거"| N["Select AI SQL Tool"]
    N -->|"생성 SQL"| DATA
    DATA -->|"조회·집계 결과"| N
```

| 데이터 경로 | 실제로 이동하는 정보 |
|---|---|
| **LAB 표준화 테이블 → RDF** | 질문 용어를 지표에, 표준값을 물리 컬럼과 실제 DB 값에 연결한다. 채널 분류에는 `LAB.CHANNELS`의 코드와 표시명을 사용한다. |
| **명시적 RDF → 추론 그래프** | RDFS는 온라인 채널 구성원을 비대면 채널에도 포함한다. OWLPrime은 온라인 채널과 전자상거래 채널의 동치 관계를 적용한다. |
| **그래프 → SQL 생성** | 그래프 조회 도구가 적용할 지표와 집계, 컬럼·조인, 실제 필터 값을 JSON으로 반환한다. |
| **LAB 기본 테이블 → 조회 결과** | 생성된 SQL이 LAB에 있는 SH 샘플 데이터에서 판매이력을 직접 집계한다. 그래프에서 얻은 채널 ID는 `LAB.SALES.CHANNEL_ID` 조건에 사용된다. |

[그래프 구축 SQL](../deep_nl2sql_01_graph.sql) · [RDFS·OWL 검증 SQL](../deep_nl2sql_04_verify_graph.sql)
