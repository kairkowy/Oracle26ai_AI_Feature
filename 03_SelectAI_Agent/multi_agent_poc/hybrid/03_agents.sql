-- ==========================================================
-- 5.1 Tool (표준화 사전과 메타정보 조회) 생성
-- 03_agents.sql
-- POC_H3_STANDARD_TOOL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'function' VALUE 'POC_H3_STANDARD_FN',
      'instruction' VALUE
        'Read existing standard dictionaries, real product candidates and metadata. ' ||
        'Save complete context with Oracle SET_VARIABLE. ' ||
        'Return READY or NEEDS_CLARIFICATION. Does not run a business query.',
      'tool_inputs' VALUE JSON_ARRAY(
        JSON_OBJECT(
          'name' VALUE 'P_QUESTION',
          'description' VALUE
            'Pass only the literal CURRENT. The function reads the original request from this Oracle execution.'
        )
      )
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_H3_STANDARD_TOOL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.2 Tool (실제 SQL Tool 결과 검토) 생성
-- POC_H3_REVIEW_TOOL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'function' VALUE 'POC_H3_REVIEW_FN',
      'instruction' VALUE
        'Verify the stored SQL Tool input and output of this request. ' ||
        'Use the exact answer_text. Never generate SQL or add currency units.',
      'tool_inputs' VALUE JSON_ARRAY(
        JSON_OBJECT(
          'name' VALUE 'P_QUESTION',
          'description' VALUE
            'Pass only the literal CURRENT. The function reads the original request from this Oracle execution.'
        )
      )
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_H3_REVIEW_TOOL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.3 Tool (사용자가 선택한 상품 확인) 생성
-- POC_H3_CONFIRM_TOOL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'function' VALUE 'POC_H3_CONFIRM_FN',
      'instruction' VALUE
        'Validate a REAL human reply against actual offered product candidates; update ' ||
        'run-scoped context. Use ONLY after a real human tool reply, never choose an ID ' ||
        'yourself.',
      'tool_inputs' VALUE JSON_ARRAY(
        JSON_OBJECT(
          'name' VALUE 'P_PRODUCT_ID',
          'description' VALUE
            'The real human selected product ID from the actual offered candidates. ' ||
            'Never infer a choice.'
        )
      )
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_H3_CONFIRM_TOOL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.4 SQL Tool (판매 이력 조회) 생성
-- POC_H3_SALES_SQL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'tool_type' VALUE 'SQL',
      'tool_params' VALUE JSON_OBJECT(
        'profile_name' VALUE 'POC_N3_SALES_PROFILE'
      ),
      'instruction' VALUE
        'QUERY MUST BE A NATURAL LANGUAGE QUESTION, NEVER SQL. ' ||
        'Do not write SELECT or invent column names. ' ||
        'Include the original business request and confirmed canonical values in ' ||
        'natural language. ACTION=RUNSQL for data; SHOWSQL for SQL-only/no-execution; ' ||
        'EXPLAINSQL for SQL explanation. Whole total has no product grouping. ' ||
        'Preserve negatives, values and requested grain. ' ||
        'Never execute for SQL-only or explanation-only prompts.'
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_H3_SALES_SQL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.5 SQL Tool (상품 기준정보 조회) 생성
-- POC_H3_PRODUCT_SQL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'tool_type' VALUE 'SQL',
      'tool_params' VALUE JSON_OBJECT(
        'profile_name' VALUE 'POC_N3_PRODUCT_PROFILE'
      ),
      'instruction' VALUE
        'QUERY MUST BE A NATURAL LANGUAGE QUESTION, NEVER SQL. ' ||
        'This is an NL-to-SQL service, not an execute-SQL function. ' ||
        'Do not write SELECT or invent column names. ' ||
        'Example: QUERY="Get product ID, product name and list price for product ID ' ||
        '129", ACTION="RUNSQL". For SQL-only use ACTION="SHOWSQL" with the natural ' ||
        'question. For SQL explanation use ACTION="EXPLAINSQL". ' ||
        'Product catalog only, one row per product, no SALES joins. ' ||
        'Use real returned results; errors are not empty data.'
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_H3_PRODUCT_SQL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.6 Tool (원문과 확정값을 SQL Tool에 전달) 생성
-- POC_H3_EXECUTE_TOOL
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'function' VALUE 'POC_H3_EXEC_FN',
      'instruction' VALUE
        'Execute the user requested Select AI action using the saved original question ' ||
        'and verified canonical context. ' ||
        'The function passes the actual context to an Oracle built-in SQL tool via ' ||
        'DBMS_CLOUD_AI_AGENT.RUN_TOOL, stores the untouched native result, and returns ' ||
        'only an execution receipt. Never supply SQL or rewrite canonical values.',
      'tool_inputs' VALUE JSON_ARRAY(
        JSON_OBJECT(
          'name' VALUE 'P_ACTION',
          'description' VALUE
            'Choose exactly RUNSQL for actual data, SHOWSQL for SQL-only/no execution, or ' ||
            'EXPLAINSQL for explanation-only/no execution.'
        )
      )
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TOOL(
    tool_name  => 'POC_H3_EXECUTE_TOOL',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.7 Agent (표준화 담당) 생성
-- POC_H3_STANDARD
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'profile_name' VALUE 'POC_N3_AGENT_PROFILE',
      'role' VALUE
        'You ONLY look up standard dictionaries with your listed tool. ' ||
        'You do NOT answer the business question, compute totals, write SQL, or ' ||
        'interpret a context ID as business data. ' ||
        'Follow the task output format exactly. ' ||
        'A READY observation ends your dictionary task only; the query worker has not ' ||
        'run.',
      'enable_human_tool' VALUE 'true' FORMAT JSON,
      'short_term_memory_length' VALUE 30
    );

  DBMS_CLOUD_AI_AGENT.CREATE_AGENT(
    agent_name => 'POC_H3_STANDARD',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.8 Agent (조회 담당) 생성
-- POC_H3_QUERY
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'profile_name' VALUE 'POC_N3_AGENT_PROFILE',
      'role' VALUE
        'Use assigned tools for the user question. ' ||
        'Use actual tool results and preserve exact values. ' ||
        'Follow the assigned task, including diagnostic tasks. Never invent SQL results.',
      'enable_human_tool' VALUE 'false' FORMAT JSON,
      'short_term_memory_length' VALUE 30
    );

  DBMS_CLOUD_AI_AGENT.CREATE_AGENT(
    agent_name => 'POC_H3_QUERY',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.9 Agent (검토 담당) 생성
-- POC_H3_REVIEW
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'profile_name' VALUE 'POC_N3_AGENT_PROFILE',
      'role' VALUE
        'Review the delegated real SQL/result against original requirements. ' ||
        'Follow assigned tools. Never call an unlisted tool or invent a passed check.',
      'enable_human_tool' VALUE 'false' FORMAT JSON,
      'short_term_memory_length' VALUE 30
    );

  DBMS_CLOUD_AI_AGENT.CREATE_AGENT(
    agent_name => 'POC_H3_REVIEW',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.10 Task (질문 표준화와 상품 후보 확인) 생성
-- POC_H3_STANDARD_TASK
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'instruction' VALUE
        'Original question: {query}' || CHR(10) ||
        'This is a dictionary lookup. First call POC_H3_STANDARD_TOOL. ' ||
        'Use the fixed input CURRENT. A later task retrieves the data. ' ||
        'Output the two plain lines below. Action Input must be valid JSON. Never use Markdown.' || CHR(10) ||
        'Action: POC_H3_STANDARD_TOOL' || CHR(10) ||
        'Action Input: {"P_QUESTION":"CURRENT"}' || CHR(10) ||
        'Wait for the real tool observation. Return a control status only, never any product or amount. On READY finish with exactly this line:' || CHR(10) ||
        'Final Answer: READY' || CHR(10) ||
        'Oracle keeps the context ID. Do not repeat it or answer the business question. ' ||
        'Never request optional filters. ' ||
        'Only if needs_human is true, use the Human tool with the actual candidate IDs ' ||
        'and names. Wait for a real reply, then call POC_H3_CONFIRM_TOOL with the ' ||
        'selected ID. Never invent a reply or choose an ID. ' ||
        'On ERROR return the actual error code.',
      'tools' VALUE JSON_ARRAY('POC_H3_STANDARD_TOOL', 'POC_H3_CONFIRM_TOOL'),
      'enable_human_tool' VALUE 'true' FORMAT JSON
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'POC_H3_STANDARD_TASK',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.11 Task (데이터 조회) 생성
-- POC_H3_QUERY_TASK
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'instruction' VALUE
        'Original question: {query}' || CHR(10) ||
        'Call POC_H3_EXECUTE_TOOL once. ' ||
        'Use plain text labels without Markdown or asterisks. ' ||
        'Choose RUNSQL for data, SHOWSQL for SQL only, EXPLAINSQL for explanation only. ' ||
        'The one argument is P_ACTION. Example for data:' || CHR(10) ||
        'Action: POC_H3_EXECUTE_TOOL' || CHR(10) ||
        'Action Input: {"P_ACTION":"RUNSQL"}' || CHR(10) ||
        'Wait for the real tool observation. It contains a receipt only. ' ||
        'If status is NATIVE_SQL_OBSERVED, finish with exactly this line:' || CHR(10) ||
        'Final Answer: NATIVE_SQL_OBSERVED' || CHR(10) ||
        'Otherwise return the actual error code. ' ||
        'Never write a number, SQL, or a business answer. ' ||
        'The reviewer reads the saved result.',
      'tools' VALUE JSON_ARRAY('POC_H3_EXECUTE_TOOL'),
      'input' VALUE 'POC_H3_STANDARD_TASK',
      'enable_human_tool' VALUE 'false' FORMAT JSON
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'POC_H3_QUERY_TASK',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/

-- ==========================================================
-- 5.12 Task (실제 결과 검토) 생성
-- POC_H3_REVIEW_TASK
-- ==========================================================

DECLARE
  v_attributes CLOB;
BEGIN
  v_attributes :=
    JSON_OBJECT(
      'instruction' VALUE
        'Original question: {query}' || CHR(10) ||
        'Ignore preceding answers. Your first response is this required tool call only:' || CHR(10) ||
        'Action: POC_H3_REVIEW_TOOL' || CHR(10) ||
        'Action Input: {"P_QUESTION":"CURRENT"}' || CHR(10) ||
        'Wait for the real observation. Return its answer_text verbatim as your final answer. ' ||
        'Do not add currency, units or commentary. If status is ERROR return only the error code.',
      'tools' VALUE JSON_ARRAY('POC_H3_REVIEW_TOOL'),
      'enable_human_tool' VALUE 'false' FORMAT JSON,
      'input' VALUE 'POC_H3_QUERY_TASK'
    );

  DBMS_CLOUD_AI_AGENT.CREATE_TASK(
    task_name  => 'POC_H3_REVIEW_TASK',
    attributes => v_attributes,
    status     => 'enabled'
  );
END;
/
