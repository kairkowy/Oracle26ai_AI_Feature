# RAG Agent 예제(테이블 저장 문서)

**테이블에 저장한 문서 조각(청크)과 벡터를 재사용해 질문에 답하고, 문서번호와 청크 ID로 답변의 근거를 확인합니다.** 이 예제에서는 직접 작성한 PL/SQL 검색 함수를 `DBMS_CLOUD_AI_AGENT.CREATE_TOOL`로 등록합니다.

> 온프레미스 Oracle AI Database 26ai 환경을 기준으로 합니다. [공통 환경 구성](./OnPremises_Setup.md)에서 지원 RU, PDB, 권한과 LLM 연결을 확인하고 예제의 엔드포인트와 모델명을 실습 환경에 맞게 변경합니다.

| 단계 | 사용할 객체 | 확인할 내용 |
| --- | --- | --- |
| 문서 보관 | `RAG_TBL_V` | 각 행에 문서번호, 청크 ID, 텍스트와 벡터가 있습니다. |
| 문서 검색 | `VECTOR_SEARCH` | 질문을 벡터로 변환하고 코사인 거리가 가까운 청크를 최대 5개 반환합니다. |
| Tool 등록 | `VECTOR_SEARCH_TOOL` | `function` 속성으로 검색 함수와 연결합니다. |
| 답변 작성 | `RETURN_AGENCY`, `INFOSERVICE_AGENT`, `INFO_SERVICE_TASK` | Team에 연결된 Agent가 검색 결과를 요약하고 근거가 된 문서번호와 청크 ID를 제시합니다. |

원본 PDF부터 적재하려면 [RAG Agent 예제(폴더 저장 문서)](./Oracle26ai%20SelectAI%20Agent.md)를 참고합니다. 이 예제는 기존 테이블을 직접 검색하므로 `DOC_DIR`과 별도의 문서 적재 Pipeline은 필요하지 않습니다.

## 사전 준비

실습 스키마의 `RAG_TBL_V`에서 `"문서번호"`, `"청크ID"`, `"문서내용"`과 `"벡터"`의 데이터형을 확인합니다. 1단계 함수는 문서 내용을 `CLOB`으로, 벡터를 `VECTOR`로 처리합니다. 원본 파일만 BLOB에 저장했다면 텍스트 추출, 청크 분할과 임베딩 생성을 먼저 진행합니다.

```sql
SELECT column_name, data_type FROM user_tab_columns
WHERE table_name = 'RAG_TBL_V' ORDER BY column_id;
SELECT COUNT(*) AS chunk_count FROM RAG_TBL_V;
SELECT model_name FROM user_mining_models
WHERE model_name = 'MULTILINGUAL_E5_SMALL';
```

- **임베딩 모델**은 문서 벡터를 만들 때 사용한 모델과 일치해야 합니다. 이 예제는 `MULTILINGUAL_E5_SMALL`과 코사인 거리를 사용합니다. 질문과 문서의 접두어, 전처리, 벡터 차원도 기존 적재 기준에 맞춥니다. 아래 함수는 질문을 그대로 사용합니다. 기존 모델이 질문에 접두어를 요구한다면 `VECTOR_EMBEDDING`에 전달할 입력에 반영합니다.
- **함수 생성**에는 `CREATE PROCEDURE` 권한이 필요합니다. `AUTHID DEFINER`로 실행하므로 함수 소유자가 조회할 수 있는 데이터 중 사용자에게 허용할 범위를 확인합니다. 다른 스키마의 객체를 참조할 때는 직접 부여된 권한과 스키마 이름을 확인합니다.
- 새 실습 환경에서는 [문서 테이블 생성과 샘플 데이터 적재](../01_Vector/similarity_search/2-1.RAG_DOC.md#테이블-생성과-샘플-데이터-적재-sql)를 참고합니다. 이 자료의 `문서내용`은 `VARCHAR2(4000)`입니다. 해당 구조를 사용한다면 아래 함수의 `DBMS_LOB.SUBSTR(t.chunk_text, 2000, 1)` 대신 `SUBSTR(t.chunk_text, 1, 2000)`을 사용합니다.
- **기존 벡터를 재사용할 때는 연결된 실습의 `TRUNCATE TABLE RAG_TBL_V`와 재적재 단계를 건너뜁니다.**

## 1. 테이블에서 청크를 찾는 함수 생성

`VECTOR_SEARCH`는 질문 하나를 `p_query`로 받아 JSON 배열을 반환합니다. `CREATE OR REPLACE`는 기존 함수를 교체하므로 같은 이름의 업무 함수가 있는지 확인합니다.

```sql
CREATE OR REPLACE FUNCTION VECTOR_SEARCH (
    p_query IN VARCHAR2
) RETURN CLOB
AUTHID DEFINER
IS
    l_result CLOB;
BEGIN
    IF TRIM(p_query) IS NULL THEN
      RETURN TO_CLOB('[]');
    END IF;

    SELECT JSON_ARRAYAGG(
             JSON_OBJECT(
               'document_id' VALUE t.doc_id,
               'chunk_id' VALUE t.chunk_id,
               'distance' VALUE t.distance_value,
               'text' VALUE DBMS_LOB.SUBSTR(t.chunk_text, 2000, 1)
               RETURNING CLOB
             ) ORDER BY t.distance_value RETURNING CLOB
           )
    INTO l_result
    FROM (
      SELECT v."문서번호" AS doc_id, v."청크ID" AS chunk_id,
             v."문서내용" AS chunk_text,
             VECTOR_DISTANCE(
               v."벡터",
               VECTOR_EMBEDDING(MULTILINGUAL_E5_SMALL USING p_query AS data),
               COSINE
             ) AS distance_value
      FROM RAG_TBL_V v
      WHERE v."벡터" IS NOT NULL
      ORDER BY distance_value
      FETCH FIRST 5 ROWS ONLY
    ) t;

    RETURN COALESCE(l_result, TO_CLOB('[]'));
END;
/
SHOW ERRORS FUNCTION VECTOR_SEARCH
```

### 검색 결과를 먼저 확인하기

```sql
SET LONG 100000
SELECT VECTOR_SEARCH('검색된 문서 조각의 주요 내용을 요약하고 문서번호와 청크ID를 함께 알려줘') AS retrieved_chunks
FROM dual;
```

| JSON 항목 | 의미 | 검증 방법 |
| --- | --- | --- |
| `document_id`, `chunk_id` | 원문이 저장된 행을 찾는 두 식별자 | 같은 조합으로 테이블에서 원문을 찾습니다. |
| `distance` | 질문과 문서 조각의 코사인 거리 | 거리가 작은 순서로 반환됐는지 확인합니다. |
| `text` | 문서 조각의 앞부분 최대 2,000자 | 답변에 필요한 근거가 잘리지 않았는지 확인합니다. |

함수는 거리 순서로 최대 5개를 가져옵니다. 관련성이 낮은 질문에도 행이 반환될 수 있습니다. 업무에 맞는 거리 기준을 정할 때는 답변 근거가 있는 질문과 없는 질문의 거리를 함께 비교합니다.

## 2. 검색 함수를 Tool로 등록

`VECTOR_SEARCH_TOOL`의 `function` 값에 `VECTOR_SEARCH`를 지정합니다. Tool은 검색 결과를 전달하고, 답변 형식은 다음 단계의 Task에서 지정합니다.

```sql
-- PL/SQL 기반의 Agent Tool(VECTOR_SEARCH_TOOL) 생성

BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name   => 'VECTOR_SEARCH_TOOL',
    attributes  => '{
      "instruction": "Use this tool only to retrieve top 5 relevant chunks from RAG_TBL_V. This tool requires exactly one parameter: p_query (string). Return only retrieved context text. Do not summarize. Do not provide the final answer.",
      "function": "VECTOR_SEARCH"
    }',
    description => 'Vector search context tool'
  );
END;
/
```

## 3. 근거를 표시하는 Task 생성

`INFO_SERVICE_TASK`는 먼저 Tool을 호출하고 요약, 근거, 추가 확인 사항을 한국어로 답하도록 지시합니다. 검색 내용에 답이 없으면 `Insufficient evidence`로 근거 부족을 표시하도록 설정합니다.

```sql
DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes := JSON_OBJECT(
    'instruction' VALUE
             'You are an information retrieval agent. Use the provided information to answer the user request: {query}. ' ||
              'You must first call VECTOR_SEARCH_TOOL to retrieve relevant context. ' ||
              'After retrieving the context, generate the final answer in Korean. ' ||
              'Do not end the response by returning the tool output directly. ' ||
              'Always organize the final response in the following format: ' ||
              '1) Summary ' ||
              '2) Evidence (문서번호, 청크ID) ' ||
              '3) Additional checks. ' ||
               'If the requested information is not found in the context, explicitly state "Insufficient evidence". ' ||
              'The final answer must end with natural language sentences.',
    'tools' VALUE JSON_ARRAY('VECTOR_SEARCH_TOOL'),
    'enable_human_tool' VALUE false
  );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'INFO_SERVICE_TASK',
    attributes => v_attributes
  );
END;
/
```

## 4. AI Profile과 Agent 생성

`INFOSERVICE_PROFILE`은 답변을 작성하는 LLM을 지정합니다. 질문을 벡터로 바꾸는 임베딩 모델은 1단계의 `VECTOR_SEARCH` 함수에서 지정합니다.

```sql
BEGIN
  -- 답변을 작성할 LLM과 연결합니다.
  DBMS_CLOUD_AI.CREATE_PROFILE(
    profile_name => 'INFOSERVICE_PROFILE',
    attributes   => '{
      "provider_endpoint": "http://service-ollama",
      "model": "gemma2:9b",
      "conversation": true
    }',
    status       => 'enabled'
  );
END;
/

BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_AGENT(
    agent_name => 'INFOSERVICE_AGENT',
    attributes => q'{
                {
                  "profile_name": "INFOSERVICE_PROFILE",
                  "role": "You are a RAG-based information retrieval agent. Always retrieve relevant context using the VECTOR_SEARCH_TOOL before answering. Use the retrieved context as the primary evidence to generate the final response in Korean. always provide a clear and user-friendly explanation."
                }
    }'
  );
END;
/
```

## 5. Team 생성

```sql
BEGIN

  -- 팀 생성
  DBMS_CLOUD_AI_AGENT.CREATE_TEAM(
    team_name  => 'RETURN_AGENCY',
    attributes => '{
      "agents": [
        { "name": "INFOSERVICE_AGENT", "task": "INFO_SERVICE_TASK" }
      ],
      "process": "sequential"
    }'
  );
END;
/
```

## 6. Agent 실행과 원문 대조

1단계에서 함수에 전달한 질문을 같은 문장으로 실행합니다. 실제 업무 문서에 맞게 질문을 바꿀 때도 두 곳을 함께 바꿉니다.

```sql
EXEC DBMS_CLOUD_AI_AGENT.SET_TEAM('RETURN_AGENCY');
SELECT DBMS_CLOUD_AI_AGENT.GET_TEAM() AS current_team FROM dual;
SELECT AI AGENT 검색된 문서 조각의 주요 내용을 요약하고 문서번호와 청크ID를 함께 알려줘;
EXEC DBMS_CLOUD_AI_AGENT.CLEAR_TEAM;
```

[실행 이력](./OnPremises_Setup.md#5-실행-이력과-문제-확인)에서 `RETURN_AGENCY`의 `team_exec_id`로 `VECTOR_SEARCH_TOOL`이 받은 `p_query`와 반환한 JSON을 확인합니다. Agent가 검색어를 바꿨다면 Tool에 실제로 전달된 문장으로 `VECTOR_SEARCH`를 다시 호출해 비교합니다.

답변에 나온 문서번호와 청크 ID가 Tool의 검색 결과에 함께 있는지 확인합니다. 이어서 아래 SQL의 바인드 변수에 해당 값을 지정하고, 답변의 수치와 조건이 원문에 있는지 대조합니다.

```sql
SELECT "문서번호", "청크ID", "문서내용"
FROM RAG_TBL_V
WHERE "문서번호" = :document_id
  AND "청크ID" = :chunk_id;
```

## 실습 객체 정리

이번에 만든 Agent 관련 객체만 정리합니다. `VECTOR_SEARCH` 함수와 `RAG_TBL_V` 테이블, 임베딩 모델은 그대로 남습니다.

```sql
BEGIN
  DBMS_CLOUD_AI_AGENT.CLEAR_TEAM;
  DBMS_CLOUD_AI_AGENT.DROP_TEAM('RETURN_AGENCY', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_TASK('INFO_SERVICE_TASK', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_TOOL('VECTOR_SEARCH_TOOL', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_AGENT('INFOSERVICE_AGENT', force => TRUE);
  DBMS_CLOUD_AI.DROP_PROFILE('INFOSERVICE_PROFILE', force => TRUE);
END;
/
```

[Oracle 사용자 정의 Tool 예제](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/examples-using-select-ai-agent1.html) · [Agent 패키지](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/select-ai-agent-pl-sql-package.html)

[Select AI Agent 실습 목록](./README.md) · [RAG Agent 예제(폴더 저장 문서)](./Oracle26ai%20SelectAI%20Agent.md)
