# RDF/OWL 그래프 활용 Deep NL2SQL

기존 판매이력 POC의 업무 표준화 정보를 RDF/OWL로 변환한다. Select AI Agent가 업무 개념과 규칙을 찾아 Select AI의 SQL 생성에 전달하고, 그 SQL로 LAB의 SH 판매이력 기본 테이블을 조회한다. 검증에서는 실제 SQL Tool의 결과를 독립적인 기준 SQL과 대조한다.

- [DB에서 RDF/OWL로 변환하고 추론하는 과정](DEEP_NL2SQL_DB_TO_RDF_OWL.md)
- [설치·그래프 변환·Agent·검증 코드 전문](DEEP_NL2SQL_SQL_SOURCE.md)
- [Agent·데이터 아키텍처](DEEP_NL2SQL_ARCHITECTURE.md)
- [자연어 질문과 답변 결과](DEEP_NL2SQL_QUESTION_RESULTS.md)
- [실행과 검증](#실행과-검증)
- [기존 표준화 데이터 원본과 준비 절차](../reference_data/README.md)

## 실행 구조

```mermaid
flowchart LR
    A["업무 자연어 질문"] --> S["그래프 범위 확인"]
    S -->|"범위 확인"| B["업무 지식 Agent"]
    S -->|"범위 미해소"| X["확인 사유 응답"]
    B --> C["그래프 조회 도구"]
    D["LAB의 표준화 테이블과 SH 채널"] --> E["RDF/OWL 그래프와 추론 그래프"]
    E --> C
    C --> F["실행 범위 내 업무 맥락 JSON"]
    F --> G["판매 조회 Agent"]
    G --> H["Select AI SQL Tool"]
    H --> I["LAB의 SH 판매이력 기본 테이블"]
    I --> J["SQL Tool 원시 조회 결과"]
```

| 역할 | 구성 |
|---|---|
| 그래프 범위 확인 | `DNL2SQL_RUN`이 질문을 그래프에 대조한다. 업무 범위가 해소된 질문만 Agent Team에 전달한다. |
| 업무 지식 Agent | `DNL2SQL_KNOWLEDGE_AGENT`가 `SEM_MATCH` 기반 도구를 호출한다. |
| 판매 조회 Agent | `DNL2SQL_QUERY_AGENT`가 저장된 그래프 맥락과 원문으로 SQL Tool의 `QUERY`를 만든다. 그래프가 필수 채널을 해소하지 못하면 SQL 실행 단계에서 확인 사유를 반환한다. |
| 모델 및 SQL 생성 | `POC_N3_AGENT_PROFILE`은 모델을 호출한다. `POC_N3_SALES_PROFILE`은 LAB의 SH 판매이력 테이블을 사용하며 `RUNSQL`로 데이터를 조회한다. |
| 실행 증거 | 같은 대화의 Tool 순서, 그래프 맥락, SQL 입력, 실행 SQL, 원시 조회 결과를 확인한다. |

## LAB 준비

- Oracle AI Database 26ai의 LAB 계정에서 기존 POC가 사용하는 `DBMS_CLOUD_AI`, `DBMS_CLOUD_AI_AGENT`와 Oracle RDF Graph를 사용한다. LAB의 기본 테이블스페이스에 RDF 네트워크를 만들 수 있어야 한다. [Oracle 스키마 전용 RDF 네트워크](https://docs.oracle.com/en/database/oracle/oracle-database/26/rdfrm/getting-started-rdf-data-schema-private-network.html)
- LAB에 원본 판매이력의 `SALES`, `PRODUCTS`, `CUSTOMERS`, `COUNTRIES`, `TIMES`, `CHANNELS`가 있어야 한다. 기존 POC의 준비 절차에서 `CHANNELS`가 빠진 경우, 같은 SH 샘플 버전의 채널 데이터를 LAB에 준비한다. `CHANNEL_ID`는 LAB의 실제 값을 읽는다. [Oracle SH 테이블 정의](https://docs.oracle.com/en/database/oracle/oracle-database/26/comsc/SH-sample-schema-table-descriptions.html)
- 기존 [표준화 테이블](../reference_data/README.md)과 [Agent·판매용 프로파일](../hybrid/01_profiles.sql)을 준비한다. 판매용 프로파일은 LAB 소유 SH 판매 테이블로 범위가 제한되어 있어야 한다. 계정명과 데이터를 그래프에 맞추는 작업은 LAB에서 수행한다. SH 계정 로그인이나 SH 스키마에 대한 DDL은 필요하지 않다.

## 실행과 검증

`multi_agent_poc` 폴더에서 SQLcl 또는 SQL*Plus로 실행한다. SQL 파일은 UTF-8이다. 새 POC 설치는 `DNL2SQL_` 이름을 사용한다. 설치 SQL은 최초 설치용이다. 오류로 중간에 중단되면 생성된 POC 객체와 `USER_ERRORS`를 확인한 후 완료된 단계 다음부터 실행한다. DDL은 커밋된다.

```sql
@deep_nl2sql_install.sql
```

정상적으로 진행되면 `STAGED_TRIPLES`와 두 종류의 온톨로지 관계가 표시된다. 그래프 검증은 모델을 호출하지 않는다.

```sql
@deep_nl2sql_04_verify_graph.sql
```

실제 LAB에서 반환되는 채널 코드는 설치된 데이터에 따라 확인한다. 그래프만 검증했을 때 기대하는 동작은 다음과 같다.

| 질문의 채널 표현 | 모드 | 기대 |
|---|---|---|
| 온라인 채널 | `ASSERTED` | 직접 분류된 Internet 채널 코드 |
| 비대면 채널 | `ASSERTED` | 코드 미해소 |
| 비대면 채널 | `RDFS` | 하위 클래스에서 추론한 Internet 채널 코드 |
| 전자상거래 채널 | `RDFS` | 코드 미해소 |
| 전자상거래 채널 | `OWL` | 동치 클래스에서 추론한 Internet 채널 코드 |

```sql
@deep_nl2sql_05_verify_agent.sql
```

위 스크립트는 ① 기존 사전의 “미국 여자 고객의 야구용품 매상 총액” ② 비대면 채널 매출 합계의 명시 모드 ③ 같은 질문의 RDFS 모드 ④ 전자상거래 채널 매출 합계의 OWL 모드 ⑤ 날씨 질문 ⑥ 경쟁사 매출 질문을 실행한다. 실제 이력에서 **그래프 도구 → SQL 도구 순서**, **그래프 JSON이 들어간 실제 입력**, **그 입력으로 실행된 SQL**을 확인한다. 숫자 결과는 LAB의 원본 테이블을 별도로 집계한 값과 일치해야 한다. 비대면 채널을 해소하지 못한 명시 모드와 두 비도메인 질문에서 `RUNSQL` 실행이 없어야 한다.

개별 질문을 실행할 수도 있다.

```sql
VARIABLE answer CLOB
VARIABLE cid VARCHAR2(4000)
EXEC dnl2sql_run('비대면 채널의 매출액 합계를 알려줘.', 'RDFS', :answer, :cid);
PRINT cid
PRINT answer
```

이 POC는 전체 기간의 매출액 합계와 위 예제의 단일 값 필터를 대상으로 한다. 한국어 용어와 기존 사전의 영문 별칭을 조회한다. 평균, 순매출, 상위 N, 복수 값·제외 조건과 다중 턴은 별도 검증 대상이다. 시험 결과를 기록할 때는 실행 일시와 모델, 대화 ID, 그래프 조회 결과, 실행 SQL, 기준 값과 일치 여부를 함께 보관한다.
LAB에서 ‘비대면 채널’과 ‘전자상거래 채널’ 모두 **13,706,802.03**을 반환했다. 날씨와 경쟁사 매출 질문은 그래프의 업무 범위 확인 단계에서 응답했고, 판매 SQL은 두 건 모두 실행되지 않았다. [LAB 질문별 실제 답변과 기준 SQL](DEEP_NL2SQL_QUESTION_RESULTS.md)
