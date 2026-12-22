# RAG Agent 예제(폴더 저장 문서)

**DB 서버 폴더에 있는 PDF를 검색하고, 답변의 근거를 원본 파일에서 확인합니다.** 이 예제는 Select AI가 PDF를 문서 조각(청크)으로 나누고 벡터로 변환해 검색할 수 있도록 준비하는 과정부터 다룹니다.

> 온프레미스 Oracle AI Database 26ai 환경을 기준으로 합니다. [공통 환경 구성](./OnPremises_Setup.md)에서 지원 RU, PDB, 권한과 LLM 연결을 확인하고 예제의 엔드포인트와 모델명을 실습 환경에 맞게 변경합니다.

| 단계 | 사용할 객체 | 확인할 내용 |
| --- | --- | --- |
| PDF 준비 | `DOC_DIR` | DB 서버 폴더에서 `*.pdf`에 해당하는 파일을 읽을 수 있는지 확인합니다. |
| 문서 적재 | `SAIAGENT_RAG_PIPELINE`, `SAIAGENT_RAG_IDX` | 문서에서 추출한 텍스트를 청크로 나누고 임베딩을 생성해 검색에 사용합니다. |
| 문서 검색 | `SAIAGENT_RAG_PROFILE`, `SAIAGENT_RAG_TOOL` | 내장 RAG Tool이 질문과 관련된 청크를 찾습니다. |
| 답변 작성 | `RETURNAGENCY_RAG`, `SAIAGENT_RAG`, `VSEARCH_TASK` | Team에 연결된 Agent가 Task 지침에 따라 검색 근거로 답합니다. |

PDF는 적재할 때 읽습니다. 질문할 때는 준비한 벡터 인덱스를 검색합니다. 문서 조각과 벡터가 이미 업무 테이블에 있다면 [RAG Agent 예제(테이블 저장 문서)](./SAIAgent-plsql4vectorsearch-example.md)에서 기존 데이터를 재사용하는 방법을 확인합니다.

## 1. DB 서버의 PDF 폴더 연결

예제 질문은 [Select AI RAG 실습](../02_SelectAI/02_SelectAI_RAG/SelectAI_RAG.md)에 나오는 `software_order.pdf`를 기준으로 작성했습니다. 다른 PDF로 실습할 때는 4단계와 6단계의 질문을 그 문서에서 답을 확인할 수 있는 **같은 질문**으로 바꿉니다.

관리자는 DB 서버에 폴더를 준비하고 Oracle 실행 계정이 PDF를 읽을 수 있는지 확인합니다. 파일명은 영문과 숫자로 준비합니다. 대상 PDB에서 `DOC_DIR`이 이미 있다면 먼저 경로와 권한을 확인하고 생성 구문을 건너뜁니다.

```sql
-- 관리자 계정에서 기존 디렉터리 경로 확인
SELECT directory_name, directory_path
FROM dba_directories
WHERE directory_name = 'DOC_DIR';

-- DOC_DIR이 없을 때만 실제 서버 경로에 맞게 생성
CREATE DIRECTORY DOC_DIR AS '/home/oracle/labs/data/docs/rag';

-- 실습 계정에 필요한 권한 부여
GRANT READ, WRITE ON DIRECTORY DOC_DIR TO LABADMIN;
```

이후 단계는 `LABADMIN`으로 실행합니다. Pipeline 실행 권한과 테이블스페이스 할당량은 [공통 환경 구성](./OnPremises_Setup.md)에서 확인합니다.

## 2. 임베딩 모델과 AI Profile 준비

`MULTILINGUAL_E5_SMALL` 모델을 적재한 뒤 아래 쿼리로 질의 벡터의 차원을 확인합니다. 예제는 384차원을 사용합니다. 다른 모델을 쓰면 Profile의 `embedding_model`과 다음 단계의 `vector_dimension`을 함께 맞춥니다.

```sql
SELECT model_name FROM user_mining_models
WHERE model_name = 'MULTILINGUAL_E5_SMALL';
SELECT VECTOR_DIMENSION_COUNT(
  VECTOR_EMBEDDING(MULTILINGUAL_E5_SMALL USING '검색 테스트' AS data)
) AS dimensions FROM dual;
```

`SAIAGENT_RAG_PROFILE`에 LLM, 임베딩 모델과 검색할 인덱스 이름을 지정합니다. Agent와 RAG Tool이 이 Profile을 함께 사용합니다.

```sql
-- 프로파일 생성

BEGIN
  DBMS_CLOUD_AI.CREATE_PROFILE(
    profile_name => 'SAIAGENT_RAG_PROFILE',
    attributes   => '{
      "provider_endpoint": "http://service-ollama",
      "model": "qwen2.5-coder:7b",
      "conversation": false,
      "temperature": 0.1,
      "max_tokens": 1024,
      "vector_index_name":"SAIAGENT_RAG_IDX",
      "embedding_model": "database:MULTILINGUAL_E5_SMALL"
    }',
    status => 'enabled'
  );
END;
/

EXEC DBMS_CLOUD_AI.SET_PROFILE('SAIAGENT_RAG_PROFILE');

-- Agent 생성
BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_AGENT(
    agent_name => 'SAIAGENT_RAG',
    attributes => '{
      "profile_name": "SAIAGENT_RAG_PROFILE",
      "role": "You are a document retrieval assistant. Use only retrieved evidence and answer in Korean."
    }'
  );
END;
/
```

## 3. PDF 적재와 벡터 인덱스 생성

`location`에 `DOC_DIR:*.pdf`를 지정합니다. `chunk_size`와 `chunk_overlap`은 문서를 나누는 기준이며, `match_limit`은 검색할 청크 수의 상한입니다. 이 예제에서는 최대 5개를 검색합니다.

```sql
BEGIN

  -- 벡터 인덱스 생성
  DBMS_CLOUD_AI.CREATE_VECTOR_INDEX(
    index_name => 'SAIAGENT_RAG_IDX',
    wait_for_completion => TRUE,
    attributes        => '{
          "vector_db_provider": "oracle",
          "location": "DOC_DIR:*.pdf",
          "profile_name": "SAIAGENT_RAG_PROFILE",
          "vector_dimension": 384,
          "vector_distance_metric": "cosine",
          "pipeline_name": "SAIAGENT_RAG_PIPELINE",
          "chunk_size":700,
          "chunk_overlap":50,
          "match_limit" : 5
        }'
  );
END;
/
```

`wait_for_completion => TRUE`로 생성 작업이 완료될 때까지 기다립니다. 인덱스 상태와 최근 Pipeline 실행의 오류를 확인합니다.

```sql
-- 적재 파이프라인 완료를 기다린 뒤 검색합니다.
SELECT index_name, status FROM user_cloud_vector_indexes
WHERE index_name = 'SAIAGENT_RAG_IDX';

SELECT pipeline_name, status, start_date, end_date, error_message
FROM user_cloud_pipeline_history
WHERE pipeline_name = 'SAIAGENT_RAG_PIPELINE'
ORDER BY start_date DESC;
```

## 4. 같은 질문으로 검색 결과 확인

먼저 같은 AI Profile에서 두 가지 Select AI Action을 직접 실행해 검색 결과를 점검합니다. `RUNSQL` 결과에서 질문에 답할 수 있는 문장과 PDF 파일명을 찾고, `NARRATE`의 설명을 해당 문장과 대조합니다. 검색 결과가 비었으면 파일 경로, PDF의 텍스트 추출 여부와 Pipeline 이력을 먼저 확인합니다.

```sql
EXEC DBMS_CLOUD_AI.SET_PROFILE('SAIAGENT_RAG_PROFILE');
SELECT AI RUNSQL 공공기관 소프트웨어 분리발주 대상 사업을 설명하고 근거가 된 PDF 파일명을 알려줘;
SELECT AI NARRATE 공공기관 소프트웨어 분리발주 대상 사업을 설명하고 근거가 된 PDF 파일명을 알려줘;
EXEC DBMS_CLOUD_AI.CLEAR_PROFILE;
```

## 5. 내장 RAG Tool과 Task를 Team에 연결

`CREATE_TOOL`에서 `tool_type`을 `RAG`로 설정합니다. `VSEARCH_TASK`는 검색 결과에 근거가 없을 때 이를 사용자에게 알리도록 지시합니다. `RETURNAGENCY_RAG`는 이 Task를 `SAIAGENT_RAG`에 배정합니다.

```sql
BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'SAIAGENT_RAG_TOOL',
    attributes => '{
      "tool_type": "RAG",
      "tool_params": {"profile_name": "SAIAGENT_RAG_PROFILE"}
    }'
  );
END;
/

BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'VSEARCH_TASK',
    attributes => '{
      "instruction": "반드시 RAG 도구 결과(문서 근거)만 사용해서 답변하세요. 근거가 없으면 \"제공된 문서(DOC_DIR)에서 근거를 찾지 못했습니다\"라고만 답하고, 일반 지식으로 추측하지 마세요. User question: {query}",
      "tools": ["SAIAGENT_RAG_TOOL"],
      "enable_human_tool": false
    }'
  );
END;
/

BEGIN

  -- 팀 생성
  DBMS_CLOUD_AI_AGENT.CREATE_TEAM(
    team_name  => 'RETURNAGENCY_RAG',
    attributes => '{
      "agents": [
        { "name": "SAIAGENT_RAG", "task": "VSEARCH_TASK" }
      ],
      "process": "sequential"
    }'
  );
END;
/
```

## 6. Agent 실행과 출처 확인

Team을 구성한 뒤에는 `SELECT AI AGENT`로 질문합니다. 매번 4단계의 두 명령을 먼저 실행할 필요는 없습니다.

```sql
EXEC DBMS_CLOUD_AI_AGENT.SET_TEAM('RETURNAGENCY_RAG');
SELECT DBMS_CLOUD_AI_AGENT.GET_TEAM() AS current_team FROM dual;
SELECT AI AGENT 공공기관 소프트웨어 분리발주 대상 사업을 설명하고 근거가 된 PDF 파일명을 알려줘;
EXEC DBMS_CLOUD_AI_AGENT.CLEAR_TEAM;
```

1. [실행 이력](./OnPremises_Setup.md#5-실행-이력과-문제-확인)에서 같은 `team_exec_id`의 `SAIAGENT_RAG_TOOL` 입력과 출력을 확인합니다.
2. 답변에 제시된 파일명과 조건을 Tool 결과 및 원본 PDF에서 찾습니다. 4단계의 직접 검색 결과는 비교 자료로 사용합니다.
3. 문서에서 근거를 찾을 수 없는 질문도 시도합니다. Task가 지정한 안내 문구는 “제공된 문서(DOC_DIR)에서 근거를 찾지 못했습니다”입니다.

## 실습 객체 정리

이번 실습에서 만든 객체만 정리합니다. 아래 첫 블록은 Agent에 연결된 객체를 정리하고 벡터 인덱스와 AI Profile은 남깁니다.

```sql
BEGIN
  DBMS_CLOUD_AI.CLEAR_PROFILE;
  DBMS_CLOUD_AI_AGENT.CLEAR_TEAM;
  DBMS_CLOUD_AI_AGENT.DROP_TEAM('RETURNAGENCY_RAG', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_TASK('VSEARCH_TASK', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_TOOL('SAIAGENT_RAG_TOOL', force => TRUE);
  DBMS_CLOUD_AI_AGENT.DROP_AGENT('SAIAGENT_RAG', force => TRUE);
END;
/
```

**실습용 벡터 데이터까지 삭제할 때만** 다음 블록을 실행합니다. `include_data => TRUE`로 인덱스와 관련 데이터를 제거한 후 AI Profile을 삭제합니다. 원본 PDF와 `DOC_DIR`은 유지합니다.

```sql
BEGIN
  DBMS_CLOUD_AI.DROP_VECTOR_INDEX(
    index_name => 'SAIAGENT_RAG_IDX', include_data => TRUE, force => TRUE);
  DBMS_CLOUD_AI.DROP_PROFILE('SAIAGENT_RAG_PROFILE', force => TRUE);
END;
/
```

[Oracle RAG 예제](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/use-retrieval-augmented-generation-and-vectors.html) · [AI 제공자와 모델](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/select-your-ai-provider-and-ai-models.html) · [Agent 패키지](https://docs.oracle.com/en/database/oracle/oracle-database/26/selai/select-ai-agent-pl-sql-package.html)

[Select AI Agent 실습 목록](./README.md) · [RAG Agent 예제(테이블 저장 문서)](./SAIAgent-plsql4vectorsearch-example.md)
