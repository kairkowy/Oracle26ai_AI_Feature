# 04. Select AI Agent 기반 DNL2SQL 예제

[실습 목차](./README.md) · [이전 장 — 개발·운영 이관](./PAF_PRODUCTION_CHAT.md) · [WLS 실행 점검](./PAF_WORKFLOW_TO_WLS.md)

3장의 [PAF 개발·운영 환경 Best Practice](./PAF_PRODUCTION_CHAT.md)에 따라 구성한 POC 환경에서 Select AI Agent 기반 DNL2SQL 예제를 검증합니다.

> 야구용품을 구매한 미국 여성 고객의 총 구매금액은?

개발 PAF에서 확인한 실습 데이터의 기준 금액은 **6,063,776.96**입니다. 이 장에서는 질문을 SQL 조건으로 풀어 보고, DB 팀이 실제로 조회한 값과 채팅 답변을 비교합니다. 데이터에 통화 근거가 없으므로 금액에 임의의 통화 단위를 붙이지 않습니다.

## 1. 세 가지 실행 경로를 구분합니다

| 대상 | 실행 구조 | 검증 범위 |
| --- | --- | --- |
| **이 프로젝트의 `SelectAIAgent_DNL2SQL`** | Agent Builder에서 기존 `LAB.POC_H3_CHAIN_TEAM` 호출 | 개발 PAF에서 세 태스크와 금액을 확인했습니다. 2~6절에서 재현합니다. |
| **저장소의 RDF/OWL 기반 Deep NL2SQL** | `DNL2SQL_RUN`이 범위를 확인하고 `DNL2SQL_TEAM`의 그래프 조회와 SQL 실행을 조정 | DB에서 검증한 확장 예제입니다. 7절에서 별도로 실행합니다. |
| **PAF 26.10 내장 Deep NL2SQL** | 테이블·뷰를 선택하고 선택적으로 게시한 Business Knowledge Graph를 연결 | [제품 기본 기능](https://docs.oracle.com/en/database/oracle/agent-factory/26.10/paias/whats-new.html)입니다. 이 프로젝트의 세 노드 플로우는 기존 DB 팀을 사용합니다. |

## 2. 먼저 기준 금액을 계산합니다

SQLcl 또는 SQL*Plus에서 `LAB@ORCLPDB2`로 접속합니다. DB가 처음이면 [판매 이력 POC 준비](../03_SelectAI_Agent/multi_agent_poc/README.md)와 [표준화 사전](../03_SelectAI_Agent/multi_agent_poc/reference_data/README.md)을 확인합니다. 이미 팀과 데이터가 있으면 설치 스크립트를 다시 실행할 필요가 없습니다.

| 자연어 | 이 실습의 해석 | SQL 조건 |
| --- | --- | --- |
| 야구용품 | 상품 대분류 | `P.PROD_CATEGORY = 'Baseball'` |
| 미국 | 고객이 속한 국가 | `N.COUNTRY_NAME = 'United States of America'` |
| 여성 | 고객 성별 | `C.CUST_GENDER = 'F'` |
| 총 구매금액 | 조건에 맞는 판매 행의 금액 합계 | `SUM(S.AMOUNT_SOLD)` |
| 기간 미지정 | 실습 데이터 전체 기간 | 날짜 필터 생략 |

여기서 합계는 미국 여성 고객의 **야구용품 구매 행**만 대상으로 합니다. 야구용품을 한 번이라도 산 고객의 다른 품목까지 더하면 질문의 집계 범위가 달라집니다.

```sql
SELECT SUM(s.amount_sold) AS total_amount
FROM sales s
JOIN products  p ON p.prod_id = s.prod_id
JOIN customers c ON c.cust_id = s.cust_id
JOIN countries n ON n.country_id = c.country_id
WHERE p.prod_category = 'Baseball'
  AND n.country_name = 'United States of America'
  AND c.cust_gender = 'F';
```

| 실습 기준 SQL | 개발 PAF의 검토 결과 |
| ---: | ---: |
| 6,063,776.96 | 6,063,776.96 |

데이터가 다르면 같은 DB에서 위 SQL을 다시 실행해 그 결과를 해당 환경의 기준값으로 사용합니다. [기존 질문별 결과와 SQL](../03_SelectAI_Agent/multi_agent_poc/docs/DEEP_NL2SQL_QUESTION_RESULTS.md)

## 3. Agent Builder에서 플로우를 만듭니다

1. **Data Sources → Add data source → Database**에서 `lab`을 선택하거나 등록합니다. **Test Connection** 후 저장합니다.
2. **Settings → Select AI Framework**에서 `lab`을 선택합니다. `POC_N3_AGENT_PROFILE`과 팀에 필요한 DB 객체가 준비되어 있는지 확인합니다.
3. **Agent Builder**에서 새 플로우를 만들고 아래 세 노드를 추가합니다. 기존 `SelectAIAgent_DNL2SQL`을 확인할 때는 **My Custom Flows**에서 열어 포트 연결만 대조합니다.
4. **In-Database Team → Choose Existing**에서 Database는 `lab`, Team은 `POC_H3_CHAIN_TEAM`으로 선택합니다.
5. **Chat Input → Message**를 팀의 **Prompt**에 연결하고 팀의 결과를 **Chat Output → Message**에 연결합니다. Prompt에 예제 질문을 고정하지 않습니다.
6. `SelectAIAgent_DNL2SQL`로 저장하고 **Playground → 새 대화**에서 첫 질문을 보냅니다.

```mermaid
flowchart LR
    I["Chat Input"] -->|Message → Prompt| N["In-Database Team"]
    N -->|결과| O["Chat Output"]
    N -->|RUN_TEAM| S["표준화"]
    subgraph DB["LAB.POC_H3_CHAIN_TEAM"]
        S --> Q["SQL 조회"] --> R["결과 검토"]
    end
    R -->|최종 답변| N
```

캔버스에는 입력·팀·출력 노드 세 개만 놓습니다. **표준화·조회·검토**는 DB 팀에 정의한 태스크입니다. [팀 소스](../03_SelectAI_Agent/multi_agent_poc/hybrid/03_agents.sql) · [도구 구현](../03_SelectAI_Agent/multi_agent_poc/hybrid/02_context_tools.sql)

## 4. 답변과 실제 도구 실행을 대조합니다

질문한 시각을 기록하고 같은 업무 계정에서 최근 실행을 찾습니다. 별도 SQL 세션의 현재 대화 ID로 검색하면 앱이 사용한 세션과 다를 수 있습니다.

```sql
SET LINESIZE 220
SET LONG 4000
SELECT team_exec_id, conversation_id, state,
       SYS_EXTRACT_UTC(start_date) AS start_utc
FROM user_ai_agent_team_history
WHERE team_name = 'POC_H3_CHAIN_TEAM'
ORDER BY start_date DESC
FETCH FIRST 10 ROWS ONLY;
```

대상 실행의 `TEAM_EXEC_ID`를 입력하고 첫 태스크 입력이 실제 질문과 같은지 확인합니다.

```sql
SET DEFINE ON
ACCEPT run_id CHAR PROMPT 'TEAM_EXEC_ID > '
VARIABLE exec_id VARCHAR2(128)
EXEC :exec_id := '&run_id';
UNDEFINE run_id

SELECT task_order, task_name, state, input, result
FROM user_ai_agent_task_history
WHERE team_exec_id = :exec_id
ORDER BY task_order;

SELECT task_order, tool_name, tool_output, output
FROM user_ai_agent_tool_history
WHERE team_exec_id = :exec_id
ORDER BY task_order, invocation_id;
```

개발 PAF의 2026년 12월 23일 04:47:13 UTC 실행 기록은 다음과 같습니다. [도구 JSON에서 상태·오류 코드를 읽는 SQL](./INSTALL.md)도 함께 확인할 수 있습니다.

| 태스크 | 실행한 도구 | 도구가 반환한 상태 | 태스크 상태 |
| --- | --- | --- | --- |
| `POC_H3_STANDARD_TASK` | `POC_H3_STANDARD_TOOL` | `READY` | `SUCCEEDED` |
| `POC_H3_QUERY_TASK` | `POC_H3_EXECUTE_TOOL` | `NATIVE_SQL_OBSERVED` | `SUCCEEDED` |
| `POC_H3_REVIEW_TASK` | `POC_H3_REVIEW_TOOL` | `OBSERVED_NATIVE_SQL_RESULT` | `SUCCEEDED` |

태스크가 모두 성공했더라도 SQL의 분류·국가·성별 조건과 검토 결과 `6063776.96`을 확인합니다. 화면의 답변 문구만으로 SQL 실행 여부를 판단하지 않습니다.

## 5. 운영 채팅 앱에서 인수 시험을 합니다

[3장의 Export → Import → Publish → 등록](./PAF_PRODUCTION_CHAT.md)을 끝낸 뒤 `/select-ai-agent/`에서 아래 순서대로 확인합니다. **아래 항목은 운영 시험 계획입니다.**

| 시험 | 조작 | 합격 기준 |
| --- | --- | --- |
| 첫 질문 | 판매 에이전트를 선택하고 새 대화로 기준 질문 전송 | 동일 DB의 기준 SQL, DB 검토 결과, 채팅 금액이 일치 |
| 후속 질문 | “같은 조건으로 남성 고객의 총 구매금액은?” | 같은 대화를 이어가며 성별만 `M`으로 바꾼 기준 SQL과 일치 |
| 대화 초기화 | 새 대화에서 첫 질문 재실행 | 새 대화 ID를 사용하고 앞선 성별 조건이 남지 않음 |
| 대상 전환 | 두 번째 에이전트 선택 후 질문 | 이전 화면이 초기화되고 기존 `roomId`가 새 대상으로 전달되지 않음 |
| 미등록 대상 | 등록을 비활성화한 뒤 목록 새로고침 | 선택 목록에서 사라지고 이전 대상으로 실행되지 않음 |

## 6. 결과가 다를 때 확인할 곳

| 관찰한 현상 | 다음 확인 |
| --- | --- |
| `long_term_memory_length` 속성 오류 | 팀 조회 전에 번들 SDK 1.4.1과 커스텀 이미지 적용 여부 확인 |
| 기간이나 품목을 되묻고 `WAITING_FOR_HUMAN` 상태 | 첫 도구의 `CONVERSATION_REQUIRED` 여부 확인. 이 오류가 있으면 팀 호출에 쓴 DB 연결의 세션 대화 ID를 확인 |
| `ORA-20052` 또는 `Invalid tool` | 같은 실행의 도구명과 등록된 이름을 대조. 초기 REST 실습에서 도구명에 `**`가 포함된 사례가 있었음 |
| 웹 응답 지연 또는 시간 초과 | WLS 작업 상태, 운영 PAF 실행 시각, DB 태스크의 마지막 단계 순서로 확인. 중복 실행 전 기존 작업 종료 여부 확인 |

기존 JDBC 비교 앱에서 후속 질문이 546초 후 HTTP 504로 끝난 이력이 있습니다. 그 앱의 JDBC 제한은 540초였습니다. 운영 REST 앱의 시간 제한과 검증 결과는 [별도 문서](./PAF_WORKFLOW_TO_WLS.md)에서 관리합니다.

## 7. 확장 실습 — RDF/OWL로 업무 용어를 해석하는 Select AI Agent

“비대면 채널”처럼 원본 테이블에 동일한 단어가 없으면 그래프에서 채널 범위를 찾은 뒤 SQL을 생성할 수 있습니다. 이 경로를 시험하려면 [RDF/OWL POC 준비 절차](../03_SelectAI_Agent/multi_agent_poc/docs/DEEP_NL2SQL.md)로 그래프와 프로시저를 먼저 구성합니다.

```sql
VARIABLE answer CLOB
VARIABLE cid VARCHAR2(4000)
EXEC dnl2sql_run('비대면 채널의 매출액 합계를 알려줘.', 'RDFS', :answer, :cid);
PRINT cid
PRINT answer
```

기존 DB 검증에서 RDFS 추론으로 Internet 채널 코드 `4`를 찾았고 매출 합계는 **13,706,802.03**이었습니다. 같은 질문을 `ASSERTED`로 실행했을 때는 범위를 해소하지 못해 판매 SQL을 실행하지 않았습니다. 날씨나 경쟁사 매출도 판매 SQL 실행 0건을 확인한 사례입니다.

`DNL2SQL_RUN`에는 팀 호출 전의 업무 범위 확인과 추론 모드 처리가 있습니다. 캔버스에서 팀 이름만 `DNL2SQL_TEAM`으로 교체하면 이 절차가 빠집니다. PAF로 확장할 때는 프로시저의 입력과 출력, 범위 판정, 대화 ID를 함께 연결하고 별도로 검증해야 합니다.

[프로시저와 팀 정의](../03_SelectAI_Agent/multi_agent_poc/deep_nl2sql_03_agents.sql) · [그래프 검증](../03_SelectAI_Agent/multi_agent_poc/deep_nl2sql_04_verify_graph.sql) · [Agent 검증](../03_SelectAI_Agent/multi_agent_poc/deep_nl2sql_05_verify_agent.sql)
