# 관광 데이터 분석 Agent 예제

**제주 관광객의 카드 이용 이력을 분석합니다.** 업종별로 결제 금액이 큰 순서를 확인하거나 성별로 카드 이용 금액을 합산합니다. [SQL Tool 기본 Agent 예제](./Oracle26ai%20SelectAI%20Agent-HR.md)에서 익힌 방법으로 SQL Tool을 구성하고 집계 대상과 기준이 질문과 일치하는지 확인합니다.

> 온프레미스 Oracle AI Database 26ai 환경을 기준으로 합니다. [공통 환경 구성](./OnPremises_Setup.md)에서 지원 RU, PDB, 권한과 LLM 연결을 확인하고 예제의 엔드포인트와 모델명을 실습 환경에 맞게 변경합니다.

## 준비한 데이터에 따라 실습 선택

| 실습 | 대상 테이블 | Team | SQL Tool |
| --- | --- | --- | --- |
| [업종별 결제 금액과 원본 행 수](#업종별-결제-금액과-원본-행-수) | `LABADMIN.TOUR_HIST_TBL` | `ANALYTIC_TEAM` | `SQL_ANALYSIS_TOOL` |
| [성별 카드 이용 금액](#성별-카드-이용-금액) | `LABADMIN.TOUR_HIST_TBL_ENG` | `RETURNAGENCY` | `SQL` |

각 실습은 독립적으로 실행합니다. 보유한 테이블에 해당하는 절만 진행하면 됩니다. 원본 데이터와 DDL은 포함되어 있지 않습니다. 두 테이블의 합계를 서로 비교하려면 수집 기간과 데이터 범위가 일치하는지 먼저 확인합니다.

금액의 단위, 취소 거래 처리 방식과 한 행이 의미하는 내용을 먼저 확인합니다. 이미 집계한 데이터라면 한 행에 여러 건의 카드 결제가 포함될 수 있습니다.

## 업종별 결제 금액과 원본 행 수

> 업종별 카드 결제 금액의 합계와 원본 행 수를 계산하고 합계가 큰 순서로 보여줘.

### 1. 업종과 결제 금액 컬럼 확인

`LABADMIN`에서 다음 SQL로 컬럼명과 데이터형을 확인합니다. 업종을 구분하는 컬럼, 결제 금액을 저장한 숫자 컬럼과 전체 행 수를 기록합니다.

```sql
SELECT column_name, data_type FROM all_tab_columns
WHERE owner = 'LABADMIN' AND table_name = 'TOUR_HIST_TBL'
ORDER BY column_id;
SELECT COUNT(*) AS row_count FROM LABADMIN.TOUR_HIST_TBL;
```

### 2. AI Profile과 SQL Tool 생성

`ANALYSIS_PROFILE`의 `object_list`에 `TOUR_HIST_TBL`을 지정합니다. `SQL_ANALYSIS_TOOL`은 집계와 순위 질문을 이 테이블에서 처리합니다.

```sql
-- ==========================================================
-- 관광 데이터 조회에 사용할 AI Profile 생성
-- 프로파일명 : ANALYSIS_PROFILE
-- 설명 : Ollama 연결·모델·대상 객체·응답 옵션을 지정합니다.
-- ==========================================================

BEGIN
  DBMS_CLOUD_AI.CREATE_PROFILE(
    profile_name => 'ANALYSIS_PROFILE',
    attributes   => '{
      "provider_endpoint": "http://service-ollama",
      "model": "gemma2:9b",
      "enforce_object_list": true,
      "object_list": [
        {"owner": "LABADMIN", "name": "TOUR_HIST_TBL"}
      ],
      "max_tokens": 4096,
      "temperature": 0.1,
      "conversation": false
    }',
    status       => 'enabled',
    description  => 'Select AI profile for private Ollama via Nginx proxy'
  );
END;
/
```

```sql
-- ================================================================================
-- 관광 데이터 집계에 사용할 SQL Tool 생성
-- Tool Name: SQL_ANALYSIS_TOOL
-- 업종별 합계와 순위는 TOUR_HIST_TBL의 실제 조회 결과를 사용합니다.
-- ================================================================================

BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name   => 'SQL_ANALYSIS_TOOL',
    attributes  => '{
      "tool_type": "SQL",
      "tool_params": {"profile_name": "ANALYSIS_PROFILE"},
      "instruction": "Use this tool whenever the user asks for statistics, aggregation, distribution, totals, ranking, trends, or grouped analysis. Generate SQL only against approved objects in the profile, execute it, and return the actual database result."
    }',
    description => 'Queries the database for TOUR_HIST_TBL.  Use this tool for SQL-based analysis'
  );
END;
/
```

### 3. Task와 Agent를 Team에 연결

`ANALYSIS_TASK`는 통계 질문에 `SQL_ANALYSIS_TOOL`을 먼저 호출하고 실제 조회 결과를 한국어로 설명하도록 지시합니다. `ANALYTIC_TEAM`은 `ANALYTIC_BOT`에 이 Task를 배정합니다.

```sql
-- 업종별 집계를 요청할 Task 생성
DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes := JSON_OBJECT(
    'instruction' VALUE
      'Analyze tourism card spending and answer in Korean. User request: {query} ' ||
      'For statistical or aggregation questions, you MUST use SQL_ANALYSIS_TOOL first. ' ||
      'Query only approved database objects from the profile. ' ||
      'Do not answer from general knowledge. Do not ask the user for clarification unless the request is impossible. ' ||
      'Execute SQL_ANALYSIS_TOOL, read the query result, and then summarize the actual result in Korean. ' ||
      'If no rows are returned, say that no data was found. If the required columns do not exist, explicitly say which columns are missing.',
    'tools' VALUE JSON_ARRAY('SQL_ANALYSIS_TOOL'),
    'enable_human_tool' VALUE false
  );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'ANALYSIS_TASK',
    attributes => v_attributes
  );
END;
/
```

```sql
-- Agent 생성
BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_AGENT(
    agent_name => 'ANALYTIC_BOT',
    attributes => '{
      "profile_name": "ANALYSIS_PROFILE",
      "role": "You analyze tourism card spending. Explain the results clearly in Korean and preserve the units in the source data."
    }'
  );
END;
/

-- Team 생성
BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TEAM(
    team_name  => 'ANALYTIC_TEAM',
    attributes => '{
      "agents": [
        { "name": "ANALYTIC_BOT", "task": "ANALYSIS_TASK" }
      ],
      "process": "sequential"
    }'
  );
END;
/
```

### 4. Agent 실행과 기준 SQL 비교

```sql
EXEC DBMS_CLOUD_AI_AGENT.SET_TEAM('ANALYTIC_TEAM');
SELECT DBMS_CLOUD_AI_AGENT.GET_TEAM() AS current_team FROM dual;
SELECT AI AGENT 업종별 카드 결제 금액의 합계와 원본 행 수를 계산하고 합계가 큰 순서로 보여줘;
EXEC DBMS_CLOUD_AI_AGENT.CLEAR_TEAM;
```

아래 SQL의 `<업종_컬럼>` 두 곳과 `<결제금액_컬럼>`을 1단계에서 확인한 실제 컬럼명으로 바꿉니다. 한글이나 공백이 포함된 식별자는 실제 이름을 큰따옴표로 감쌉니다.

```sql
SELECT <업종_컬럼> AS industry,
       COUNT(*) AS row_count,
       SUM(<결제금액_컬럼>) AS total_amount
FROM LABADMIN.TOUR_HIST_TBL
GROUP BY <업종_컬럼>
ORDER BY total_amount DESC NULLS LAST;
```

| 확인할 항목 | 판단 기준 |
| --- | --- |
| 집계 대상 | 업종별 `SUM`은 결제 금액을, `COUNT(*)`는 원본 행 수를 나타냅니다. 카드 이용 건수가 필요하면 원본의 건수 컬럼과 집계 방식부터 확인합니다. |
| 누락 여부 | 별도 조건이 없다면 업종 값이 비어 있는 그룹까지 포함해 각 그룹의 행 수를 더한 값이 1단계의 전체 행 수와 같아야 합니다. |
| 정렬과 단위 | 결제 합계가 큰 업종부터 표시됐는지, 원본의 금액 단위를 유지했는지 확인합니다. |

## 성별 카드 이용 금액

> 카드 이용금액을 성별로 구분해 합계를 알려줘.

### 1. 성별과 카드 이용 금액 컬럼 확인

`TOUR_HIST_TBL_ENG`에서 `GENDER`와 `CARD_TR_AMOUNT`를 확인합니다. 실제 컬럼명이 다르면 3단계의 Task 지침과 4단계의 기준 SQL을 함께 수정합니다.

```sql
SELECT column_name, data_type FROM all_tab_columns
WHERE owner = 'LABADMIN' AND table_name = 'TOUR_HIST_TBL_ENG'
ORDER BY column_id;
SELECT COUNT(*) AS row_count FROM LABADMIN.TOUR_HIST_TBL_ENG;
```

### 2. Agent와 SQL Tool 생성

이 실습에서는 Agent용 `AGENT_OLLAMA_PROFILE`과 SQL Tool용 `NL2SQL_PROFILE`을 따로 둡니다. 조회 대상은 `NL2SQL_PROFILE`에서 지정합니다. `SQL`이라는 이름의 Tool이 이미 있으면 기존 용도를 먼저 확인하고, 새 이름을 사용할 때는 Tool 생성, Task의 `tools`와 지침, 정리 구문의 이름을 함께 바꿉니다.

```sql
-- Agent용 프로파일 생성

BEGIN
  DBMS_CLOUD_AI.CREATE_PROFILE(
    profile_name => 'AGENT_OLLAMA_PROFILE',
    attributes   => '{
      "provider_endpoint": "http://service-ollama",
      "model": "qwen2.5-coder:7b",
      "conversation": false
    }',
    status       => 'enabled'
  );
END;
/

-- Agent 생성
BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_AGENT(
    agent_name => 'SQL_TOOL_AGENT',
    attributes => '{
      "profile_name": "AGENT_OLLAMA_PROFILE",
      "role": "You analyze tourism card spending. Use the assigned SQL tool and answer in Korean."
    }'
  );
END;
/
```

```sql
-- SQL Tool용 프로파일 생성
BEGIN
  DBMS_CLOUD_AI.CREATE_PROFILE(
    profile_name => 'NL2SQL_PROFILE',
    attributes   => '{
      "provider_endpoint": "http://service-ollama",
      "model": "qwen2.5-coder:7b",
      "conversation": false,
      "enforce_object_list": true,
      "object_list": [
        {"owner": "LABADMIN", "name": "TOUR_HIST_TBL_ENG"}
      ]
    }'
  );
END;
/

-- SQL Tool 생성
BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'SQL',
    attributes => '{
      "tool_type": "SQL",
      "tool_params": {"profile_name": "NL2SQL_PROFILE"}
    }'
  );
END;
/
```

### 3. Task와 Team 생성

`SQL_ONLY_TASK`에 SQL Tool을 지정하고 `RETURNAGENCY`에서 `SQL_TOOL_AGENT`와 연결합니다.

```sql
BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'SQL_ONLY_TASK',
    attributes => '{
      "tools": ["SQL"],
      "instruction": "Use SQL to query TOUR_HIST_TBL_ENG for the user request: {query}. Group by GENDER and sum CARD_TR_AMOUNT when asked for spending by gender. Report results or errors in Korean without guessing.",
      "enable_human_tool": false
    }'
  );
END;
/

BEGIN

  -- 팀 생성
  DBMS_CLOUD_AI_AGENT.CREATE_TEAM(
    team_name  => 'RETURNAGENCY',
    attributes => '{
      "agents": [
        { "name": "SQL_TOOL_AGENT", "task": "SQL_ONLY_TASK" }
      ],
      "process": "sequential"
    }'
  );
END;
/
```

### 4. 성별 합계 검증

```sql
EXEC DBMS_CLOUD_AI_AGENT.SET_TEAM('RETURNAGENCY');
SELECT DBMS_CLOUD_AI_AGENT.GET_TEAM() AS current_team FROM dual;
SELECT AI AGENT 카드 이용금액을 성별로 구분해 합계를 알려줘;
EXEC DBMS_CLOUD_AI_AGENT.CLEAR_TEAM;
```

```sql
-- 에이전트 결과 비교용 SQL. 실제 컬럼 정의와 금액 단위를 먼저 확인합니다.
SELECT gender, SUM(card_tr_amount) AS total_amount
FROM LABADMIN.TOUR_HIST_TBL_ENG
GROUP BY gender
ORDER BY gender;
```

성별 코드마다 합계가 일치하는지 확인합니다. 코드의 의미는 데이터 정의를 따릅니다. 성별 값이 비어 있는 행이 있다면 해당 그룹도 비교합니다.

두 실습 모두 [실행 이력](./OnPremises_Setup.md#5-실행-이력과-문제-확인)에서 해당 Team의 `team_exec_id`로 Tool 입력과 결과를 확인합니다. 업종별 질문은 `SQL_ANALYSIS_TOOL`, 성별 질문은 `SQL`을 찾습니다.

## 실습 객체 정리

실행한 실습에 해당하는 블록만 선택합니다. 다른 실습과 공유하는 객체는 제외합니다. 두 블록은 관광 데이터 테이블을 유지합니다.

### 업종별 분석 객체

```sql
BEGIN
  DBMS_CLOUD_AI_AGENT.CLEAR_TEAM;
  DBMS_CLOUD_AI_AGENT.DROP_TEAM('ANALYTIC_TEAM', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_TASK('ANALYSIS_TASK', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_TOOL('SQL_ANALYSIS_TOOL', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_AGENT('ANALYTIC_BOT', force => TRUE);
  DBMS_CLOUD_AI.DROP_PROFILE('ANALYSIS_PROFILE', force => TRUE);
END;
/
```

### 성별 분석 객체

```sql
BEGIN
  DBMS_CLOUD_AI_AGENT.CLEAR_TEAM;
  DBMS_CLOUD_AI_AGENT.DROP_TEAM('RETURNAGENCY', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_TASK('SQL_ONLY_TASK', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_TOOL('SQL', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_AGENT('SQL_TOOL_AGENT', force => TRUE);
  DBMS_CLOUD_AI.DROP_PROFILE('NL2SQL_PROFILE', force => TRUE);
  DBMS_CLOUD_AI.DROP_PROFILE('AGENT_OLLAMA_PROFILE', force => TRUE);
END;
/
```

[Oracle Agent 생성·실행 예제](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/examples-using-select-ai-agent1.html) · [Agent 조회 뷰](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/dbms_cloud_ai_agent-views.html)

[Select AI Agent 실습 목록](./README.md) · [SQL Tool 기본 Agent 예제](./Oracle26ai%20SelectAI%20Agent-HR.md)
