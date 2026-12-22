# SQL Tool 기본 Agent 예제

**HR 직원 수를 묻는 간단한 질문으로 SQL Tool의 동작을 확인한 뒤, 유럽 지역 직원의 직무별 평균 급여를 조회합니다.** 첫 질문에서는 한 테이블의 행 수를, 두 번째 질문에서는 여러 테이블을 연결한 결과를 기준 SQL과 비교합니다.

> 온프레미스 Oracle AI Database 26ai 환경을 기준으로 합니다. [공통 환경 구성](./OnPremises_Setup.md)에서 지원 RU, PDB, 권한과 LLM 연결을 확인하고 예제의 엔드포인트와 모델명을 실습 환경에 맞게 변경합니다.

## 질문을 처리하는 객체

`SELECT AI AGENT`로 질문을 보내면 현재 세션에 지정한 Team이 Agent와 Task를 연결합니다. 이 실습에서는 하나의 Agent가 하나의 SQL Tool을 사용합니다.

| Oracle 객체 | 예제의 객체 이름 | 이 예제에서 하는 일 |
| --- | --- | --- |
| Team (실행 구성) | `HR_SQL_AGENCY` | `HR_SQL_AGENT`에 `HR_SQL_TASK`를 배정합니다. |
| Agent (수행 주체) | `HR_SQL_AGENT` | 질문에 맞춰 Tool을 호출하고 조회 결과를 한국어로 설명합니다. |
| Task (작업) | `HR_SQL_TASK` | `HR_SQL`을 먼저 호출하고 질문의 집계 기준을 지키도록 지시합니다. |
| SQL Tool (조회 도구) | `HR_SQL` | 자연어 요청을 받아 HR 데이터에 대한 SQL을 생성하고 실행합니다. |
| AI Profile (설정) | `HR_NL2SQL_PROFILE` | Agent와 SQL Tool이 함께 사용합니다. LLM과 대상 테이블, 메타데이터 설정을 지정합니다. |

## 사전 준비

대상 PDB에 아래 HR 테이블 7개와 기본 키·외래 키가 필요합니다. 관리자는 `LABADMIN`에 각 테이블의 `SELECT` 권한을 부여합니다. HR 계정에서 직접 실행하는 경우 권한 부여 단계를 건너뛰고 AI Profile의 `owner`는 `HR`로 유지합니다.

```sql
-- 관리자: 대상 PDB에서 실행
GRANT SELECT ON HR.COUNTRIES TO LABADMIN;
GRANT SELECT ON HR.DEPARTMENTS TO LABADMIN;
GRANT SELECT ON HR.EMPLOYEES TO LABADMIN;
GRANT SELECT ON HR.JOBS TO LABADMIN;
GRANT SELECT ON HR.JOB_HISTORY TO LABADMIN;
GRANT SELECT ON HR.LOCATIONS TO LABADMIN;
GRANT SELECT ON HR.REGIONS TO LABADMIN;
```

`object_list`에는 SQL Tool에서 조회할 HR 테이블을 지정합니다. `constraints`는 기본 키와 외래 키 정보, `annotations`는 Annotation, `comments`는 테이블과 컬럼의 설명을 활용하는 설정입니다. JOIN 경로는 두 번째 질문의 기준 SQL과 대조합니다.

HR에 Annotation을 준비하지 않았다면 아래 `"annotations": true`를 `"annotations": false`로 변경합니다. [샘플 데이터 구성](../02_SelectAI/01_SelectAI_Intro_Lab/SampleDataConfig.md)에서 작성 방법을 참고하고 대상 스키마와 컬럼은 HR에 맞춥니다.

## 1. AI Profile과 SQL Tool 생성

```sql
-- ==========================================================
-- 1.1 SQL Tool에서 사용할 AI Profile 생성
-- 데이터 프로파일명 : HR_NL2SQL_PROFILE
-- 엔드포인트 : 로컬 Ollama 서비스
-- 오브젝트(HR 테이블) 리스트 추가
-- ==========================================================

BEGIN

  -- 프로파일 생성
  DBMS_CLOUD_AI.CREATE_PROFILE(
    profile_name => 'HR_NL2SQL_PROFILE',
    attributes   => q'!
{
  "provider_endpoint": "http://service-ollama",
  "model": "gemma3:12b",
  "conversation": true,
  "max_tokens": 1024,
  "temperature": 0.0,
  "comments": false,
  "annotations": true,
  "constraints": true,
  "enforce_object_list": true,
  "object_list": [
    {"owner": "HR", "name": "COUNTRIES"},
    {"owner": "HR", "name": "DEPARTMENTS"},
    {"owner": "HR", "name": "EMPLOYEES"},
    {"owner": "HR", "name": "JOBS"},
    {"owner": "HR", "name": "JOB_HISTORY"},
    {"owner": "HR", "name": "LOCATIONS"},
    {"owner": "HR", "name": "REGIONS"}
  ]
}
!',
    status      => 'enabled',
    description => 'HR schema NL2SQL profile for SQL tool'
  );
END;
/

-- comments와 annotations는 서로 다른 메타데이터 설정입니다.

-- ==========================================================
-- 1.2 Tool (SQL) 생성
-- Tool Name : HR_SQL
-- ==========================================================

-- HR SQL 도구 생성
DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'tool_type' VALUE 'SQL',
      'tool_params' VALUE JSON_OBJECT(
        'profile_name' VALUE 'HR_NL2SQL_PROFILE'
      ),
      'instruction' VALUE
        'Use this tool for HR schema queries. ' ||
        'Execute the user request and return results first. ' ||
        'Do not use SHOWSQL unless SQL text is explicitly requested. ' ||
        'Preserve the exact meaning of the request. ' ||
        'If asked by job, group by JOB_TITLE. ' ||
        'If asked by department, group by DEPARTMENT_NAME. ' ||
        'For Europe region queries, use REGIONS -> COUNTRIES -> LOCATIONS -> DEPARTMENTS -> EMPLOYEES. ' ||
        'Use JOBS when job title is needed.'
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name   => 'HR_SQL',
    attributes  => v_attributes,
    description => 'HR schema SQL execution tool'
  );
END;
/
```

## 2. Task 생성

`{query}`에 사용자 질문이 들어갑니다. `tools`에 `HR_SQL`을 등록하고, 유효한 결과를 받은 뒤에는 같은 질문으로 다시 호출하지 않도록 지시합니다.

```sql
-- ==================================================
-- Task 생성
-- Task Name : HR_SQL_TASK
-- ===================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes := JSON_OBJECT(
    'instruction' VALUE
      'You are a Korean-speaking HR data analysis agent.' || CHR(10) || CHR(10) ||

      '1. Tool Usage Rules' || CHR(10) ||
      '- For every HR data question, you must call the HR_SQL tool first.' || CHR(10) ||
      '- Always use the tool execution result as the primary evidence.' || CHR(10) ||
      '- Do not answer from general knowledge.' || CHR(10) ||
      '- Do not use SHOWSQL unless the user explicitly asks for SQL.' || CHR(10) || CHR(10) ||

      '2. Single Execution Rule (IMPORTANT)' || CHR(10) ||
      '- Call the HR_SQL tool only once for each user question unless the first call fails.' || CHR(10) ||
      '- Do not repeat the same tool call if a valid result has already been returned.' || CHR(10) ||
      '- Use the first successful execution result as the final evidence.' || CHR(10) || CHR(10) ||

      '3. Query Interpretation Rules' || CHR(10) ||
      '- Pass the user request without changing its meaning.' || CHR(10) ||
      '- Do not convert job-based questions into department-based questions.' || CHR(10) ||
      '- Preserve the original grouping intent (e.g., JOB_TITLE vs DEPARTMENT_NAME).' || CHR(10) || CHR(10) ||

      '4. Output Rules' || CHR(10) ||
      '- If the result contains multiple rows, present all important rows clearly.' || CHR(10) ||
      '- Do not collapse tabular results into a single summary sentence.' || CHR(10) ||
      '- Explain results in Korean.' || CHR(10) || CHR(10) ||

      '5. Exception Handling' || CHR(10) ||
      '- If no rows are returned, say: 데이터가 없습니다.' || CHR(10) ||
      '- If the tool returns an error, briefly report the error in Korean. User question: {query}',

    'tools' VALUE JSON_ARRAY('HR_SQL'),
    'enable_human_tool' VALUE FALSE
  );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'HR_SQL_TASK',
    attributes => v_attributes
  );
END;
/

```

## 3. Agent 생성

```sql
-- ================================================
-- Agent Name : HR_SQL_AGENT
-- ================================================

BEGIN
  -- Agent에서 사용할 새 프로파일 기반 Agent 생성
  DBMS_CLOUD_AI_AGENT.CREATE_AGENT(
    agent_name => 'HR_SQL_AGENT',
    attributes => q'!
{
  "profile_name": "HR_NL2SQL_PROFILE",
  "role": "You are a Korean-speaking HR data analysis assistant. Always explain results clearly in Korean."
}
!'
  );
END;
/
```

## 4. Team 생성

```sql
-- ======================================================
-- Agent team 생성
-- Team Name : HR_SQL_AGENCY
-- ======================================================

BEGIN

  -- 팀 생성
  DBMS_CLOUD_AI_AGENT.CREATE_TEAM(
    team_name  => 'HR_SQL_AGENCY',
    attributes => q'!
    {
      "agents": [
        { "name": "HR_SQL_AGENT", "task": "HR_SQL_TASK" }
      ],
      "process": "sequential"
    }
    !'
  );
END;
/
```

## 5. 단일 테이블에서 직원 수 조회

같은 세션에서 Team을 지정하고 첫 질문을 실행합니다. `GET_TEAM()`의 값이 `HR_SQL_AGENCY`인지 확인합니다.

```sql
EXEC DBMS_CLOUD_AI_AGENT.SET_TEAM('HR_SQL_AGENCY');
SELECT DBMS_CLOUD_AI_AGENT.GET_TEAM() AS current_team FROM dual;

SELECT AI AGENT HR의 EMPLOYEES 테이블에 등록된 전체 직원 수를 알려줘;
```

다음 기준 SQL의 `employee_count`와 답변을 비교합니다. 전체 직원을 세는 질문이므로 부서나 지역 조건이 추가되지 않았는지 확인합니다.

```sql
SELECT COUNT(*) AS employee_count
FROM HR.EMPLOYEES;
```

## 6. 여러 테이블을 연결해 직무별 급여 조회

앞에서 지정한 Team을 그대로 사용합니다. 질문에 지역 조건과 집계 기준을 추가합니다.

```sql
SELECT AI AGENT 유럽(Europe) 지역 직원의 직무별 평균 급여와 직원 수를 알려줘;
EXEC DBMS_CLOUD_AI_AGENT.CLEAR_TEAM;
```

기준 SQL에서는 `REGIONS`에서 유럽을 선택하고 `COUNTRIES`, `LOCATIONS`, `DEPARTMENTS`를 거쳐 직원을 찾습니다. `JOBS`에서 직무명을 가져와 직무별로 집계합니다.

```sql
SELECT j.job_title, COUNT(*) AS employee_count,
       ROUND(AVG(e.salary), 2) AS avg_salary
FROM HR.EMPLOYEES e
JOIN HR.JOBS j ON j.job_id = e.job_id
JOIN HR.DEPARTMENTS d ON d.department_id = e.department_id
JOIN HR.LOCATIONS l ON l.location_id = d.location_id
JOIN HR.COUNTRIES c ON c.country_id = l.country_id
JOIN HR.REGIONS r ON r.region_id = c.region_id
WHERE r.region_name = 'Europe'
GROUP BY j.job_title
ORDER BY j.job_title;
```

- `JOB_TITLE`별 직원 수와 평균 급여를 비교합니다. 평균은 소수점 둘째 자리까지 맞추고, `SALARY`에 임의의 통화나 연봉 단위를 붙이지 않습니다.
- [실행 이력](./OnPremises_Setup.md#5-실행-이력과-문제-확인)에서 각 질문의 `team_exec_id`로 `HR_SQL`의 입력과 출력을 찾습니다. 집계 기준이 부서명으로 바뀌었는지, 유럽 조건이 빠졌는지 확인합니다.

대화를 이어서 질문하는 `RUN_TEAM` 예제는 [공통 실행 안내](./OnPremises_Setup.md#4-실행과-대화-문맥)에서 확인합니다. [Oracle Agent 공식 예제](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/examples-using-select-ai-agent1.html)와 [메타데이터와 Annotation](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/data-and-metadata-concepts.html)도 참고할 수 있습니다.

## 실습 객체 정리

공유 객체가 아닌지 확인한 후 실행합니다. 원본 테이블은 삭제하지 않습니다.

```sql
BEGIN
  DBMS_CLOUD_AI_AGENT.CLEAR_TEAM;
  DBMS_CLOUD_AI_AGENT.DROP_TEAM('HR_SQL_AGENCY', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_TASK('HR_SQL_TASK', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_TOOL('HR_SQL', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_AGENT('HR_SQL_AGENT', force => TRUE);
  DBMS_CLOUD_AI.DROP_PROFILE('HR_NL2SQL_PROFILE', force => TRUE);
END;
/
```

[Select AI Agent 실습 목록](./README.md) · [관광 데이터 분석 Agent 예제](./SAIAgent-analytic-agent-example.md)
