-- Reuse the existing LAB SH-source profile and separate orchestration profile.
DECLARE
  PROCEDURE add_tool(p_name VARCHAR2, p_function VARCHAR2, p_description VARCHAR2) IS
    attrs CLOB;
  BEGIN
    SELECT JSON_OBJECT('function' VALUE p_function, 'instruction' VALUE p_description,
      'tool_inputs' VALUE JSON_ARRAY(JSON_OBJECT('name' VALUE 'P_REQUEST',
        'description' VALUE 'Pass the literal CURRENT.')) RETURNING CLOB)
    INTO attrs FROM dual;
    DBMS_CLOUD_AI_AGENT.CREATE_TOOL(p_name, attrs, 'enabled');
  END;

  PROCEDURE add_stage(p_agent VARCHAR2, p_task VARCHAR2, p_tool VARCHAR2,
    p_rule VARCHAR2, p_previous VARCHAR2 DEFAULT NULL) IS
    attrs CLOB;
  BEGIN
    SELECT JSON_OBJECT('profile_name' VALUE 'POC_N3_AGENT_PROFILE',
      'role' VALUE p_rule, 'enable_human_tool' VALUE 'false' FORMAT JSON RETURNING CLOB)
    INTO attrs FROM dual;
    DBMS_CLOUD_AI_AGENT.CREATE_AGENT(p_agent, attrs, 'enabled');
    SELECT JSON_OBJECT('instruction' VALUE
      ('Question: {query}' || CHR(10) || p_rule || CHR(10) ||
      'When a tool call is required, emit exactly the two plain-text lines below. Do not use Markdown, asterisks, or backticks.' || CHR(10) ||
      'Action: ' || p_tool || CHR(10) || 'Action Input: {"P_REQUEST":"CURRENT"}'),
      'tools' VALUE JSON_ARRAY(p_tool), 'input' VALUE p_previous,
      'enable_human_tool' VALUE 'false' FORMAT JSON ABSENT ON NULL RETURNING CLOB)
    INTO attrs FROM dual;
    DBMS_CLOUD_AI_AGENT.CREATE_TASK(p_task, attrs, 'enabled');
  END;
BEGIN
  DBMS_CLOUD_AI_AGENT.CREATE_TOOL('DNL2SQL_NATIVE_SQL', q'~{
    "tool_type":"SQL","tool_params":{"profile_name":"POC_N3_SALES_PROFILE"},
    "instruction":"The QUERY is a natural-language prompt with RDF context. Use the confirmed physical mappings, business definitions and IDs."
  }~','enabled');
  add_tool('DNL2SQL_LOOKUP_TOOL','DNL2SQL_LOOKUP',
    'Read the RDF business ontology and save its resolved context for the SQL tool.');
  add_tool('DNL2SQL_QUERY_TOOL','DNL2SQL_QUERY',
    'Pass saved RDF context to the LAB SH-source SQL tool and return the real observation.');
  add_stage('DNL2SQL_KNOWLEDGE_AGENT','DNL2SQL_KNOWLEDGE_TASK','DNL2SQL_LOOKUP_TOOL',
    'Call the graph tool once using CURRENT. Return exactly READY after a READY graph observation. Otherwise return the actual reason code. Do not answer the sales question.');
  add_stage('DNL2SQL_QUERY_AGENT','DNL2SQL_QUERY_TASK','DNL2SQL_QUERY_TOOL',
    'If the prior task reports a scope or clarification failure, return its reason in Korean without invoking tools. For READY or unclear status, call the query tool once using CURRENT. After the real observation, report the result in Korean. Preserve numeric values exactly. Never add a currency or unit. If the observation needs clarification, report its reason.',
    'DNL2SQL_KNOWLEDGE_TASK');
  DBMS_CLOUD_AI_AGENT.CREATE_TEAM('DNL2SQL_TEAM', q'~{
    "process":"sequential",
    "agents":[
      {"name":"DNL2SQL_KNOWLEDGE_AGENT","task":"DNL2SQL_KNOWLEDGE_TASK"},
      {"name":"DNL2SQL_QUERY_AGENT","task":"DNL2SQL_QUERY_TASK"}
    ]
  }~','enabled');
END;
/

CREATE OR REPLACE PROCEDURE dnl2sql_run(
  p_question IN VARCHAR2, p_mode IN VARCHAR2 DEFAULT 'RDFS',
  p_answer OUT CLOB, p_conversation_id OUT VARCHAR2
) AUTHID CURRENT_USER IS
  params_json CLOB;
  screening JSON_OBJECT_T;
  scope_reason VARCHAR2(100);
BEGIN
  IF TRIM(p_question) IS NULL OR LENGTH(p_question) > 1000 OR p_mode IS NULL
     OR UPPER(p_mode) NOT IN ('ASSERTED','RDFS','OWL') THEN
    RAISE_APPLICATION_ERROR(-20816,'Supply a business question and a supported inference mode');
  END IF;
  p_conversation_id := DBMS_CLOUD_AI.CREATE_CONVERSATION(
    attributes=>'{"title":"Deep NL2SQL RDF POC","conversation_length":30}');
  -- Reject unresolved scope deterministically before launching model or SQL tasks.
  screening := JSON_OBJECT_T.parse(dnl2sql_graph.context_for(p_question, p_mode));
  IF NVL(screening.get_string('status'),'?') <> 'READY' THEN
    scope_reason := screening.get_string('reason');
    CASE scope_reason
      WHEN 'CHANNEL_MEMBERS_NOT_RESOLVED' THEN
        p_answer := '선택한 그래프 모드에서는 해당 채널의 구성 채널을 확인할 수 없습니다.';
      WHEN 'DATASET_SCOPE_UNRESOLVED' THEN
        p_answer := 'LAB 판매이력 데이터셋에서 요청한 매출 집계 대상을 확인할 수 없습니다.';
      WHEN 'REQUEST_OUTSIDE_SUPPORTED_TOTALS' THEN
        p_answer := '이 질문은 LAB 판매이력 데이터셋의 매출액 합계 조회 범위 밖입니다.';
      ELSE
        p_answer := 'LAB 판매이력 조회에 필요한 업무 조건을 확인해 주세요.';
    END CASE;
    RETURN;
  END IF;
  DBMS_CLOUD_AI.SET_CONVERSATION_ID(p_conversation_id);
  SELECT JSON_OBJECT('conversation_id' VALUE p_conversation_id,
    'state_variables' VALUE JSON_OBJECT('dnl2sql_question' VALUE p_question,
                                       'dnl2sql_mode' VALUE UPPER(p_mode)) RETURNING CLOB)
  INTO params_json FROM dual;
  p_answer := DBMS_CLOUD_AI_AGENT.RUN_TEAM('DNL2SQL_TEAM', p_question, params_json);
END;
/
SHOW ERRORS
DECLARE
  n NUMBER;
BEGIN
  SELECT COUNT(*) INTO n FROM user_errors
    WHERE name = 'DNL2SQL_RUN' AND attribute = 'ERROR';
  IF n > 0 THEN RAISE_APPLICATION_ERROR(-20817,'DNL2SQL_RUN did not compile'); END IF;
END;
/