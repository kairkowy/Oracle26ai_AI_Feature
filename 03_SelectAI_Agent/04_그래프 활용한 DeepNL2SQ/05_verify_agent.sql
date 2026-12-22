WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET SERVEROUTPUT ON
SET DEFINE OFF
SET SQLBLANKLINES ON
SET LONG 100000
SET LONGCHUNKSIZE 100000

-- Run 04_verify_graph.sql before calling the model.
DECLARE
  answer CLOB;
  cid VARCHAR2(4000);
  tool_payload CLOB;
  lookup_payload CLOB;
  executed_sql CLOB;
  sql_input CLOB;
  graph_context JSON_OBJECT_T;
  evidence JSON_OBJECT_T;
  native_result JSON_OBJECT_T;
  rows_found JSON_ARRAY_T;
  result_row JSON_OBJECT_T;
  metric NUMBER;
  run_count NUMBER;
  team_count NUMBER;
  first_order NUMBER;
  second_order NUMBER;
  started_at TIMESTAMP WITH TIME ZONE;
  ended_at TIMESTAMP WITH TIME ZONE;
  FUNCTION reference_total(p_case VARCHAR2) RETURN NUMBER IS
    v NUMBER;
  BEGIN
    IF p_case = 'DICTIONARY' THEN
      SELECT SUM(s.amount_sold) INTO v
      FROM LAB.SALES s JOIN LAB.PRODUCTS p ON p.prod_id=s.prod_id
      JOIN LAB.CUSTOMERS c ON c.cust_id=s.cust_id
      JOIN LAB.COUNTRIES n ON n.country_id=c.country_id
      WHERE n.country_name='United States of America' AND c.cust_gender='F'
        AND p.prod_category='Baseball';
    ELSE
      SELECT SUM(s.amount_sold) INTO v FROM LAB.SALES s
      JOIN LAB.CHANNELS c ON c.channel_id=s.channel_id
      WHERE UPPER(TRIM(c.channel_desc))='INTERNET';
    END IF;
    RETURN v;
  END;

  PROCEDURE assert_run(p_case VARCHAR2, p_question VARCHAR2, p_mode VARCHAR2,
                       p_expected_reason VARCHAR2 DEFAULT NULL, p_existing_cid VARCHAR2 DEFAULT NULL) IS
    reference NUMBER;
  BEGIN
    IF p_existing_cid IS NULL THEN
      dnl2sql_run(p_question,p_mode,answer,cid);
    ELSE
      cid := p_existing_cid;
      SELECT t.result INTO answer
      FROM user_ai_agent_task_history t JOIN user_ai_agent_team_history h
        ON h.team_exec_id=t.team_exec_id AND h.team_name=t.team_name
      WHERE h.conversation_id=cid AND h.team_name='DNL2SQL_TEAM'
        AND h.state='SUCCEEDED' AND t.task_name='DNL2SQL_QUERY_TASK';
    END IF;
    DBMS_OUTPUT.PUT_LINE('CASE ' || p_case || ' / ' || p_mode || ' / ' || cid);

    IF p_expected_reason IS NOT NULL THEN
      SELECT COUNT(*) INTO team_count FROM user_ai_agent_team_history
      WHERE conversation_id=cid AND team_name='DNL2SQL_TEAM';
      IF team_count = 0 THEN
        graph_context := JSON_OBJECT_T.parse(dnl2sql_graph.context_for(p_question,p_mode));
        SELECT COUNT(*) INTO run_count FROM user_cloud_ai_conversation_prompts
        WHERE conversation_id=cid AND prompt_action='RUNSQL';
        IF run_count <> 0 OR NVL(graph_context.get_string('reason'),'?') <> p_expected_reason
          OR NVL(graph_context.get_string('status'),'?') <> 'NEEDS_CLARIFICATION'
          OR answer IS NULL THEN
          RAISE_APPLICATION_ERROR(-20831,'The Graph gate must return an answer and run no SQL');
        END IF;
        DBMS_OUTPUT.PUT_LINE('GRAPH ' || graph_context.to_string());
        DBMS_OUTPUT.PUT_LINE('PASS / graph gate / no Agent run / no RUNSQL / ' || p_expected_reason);
        DBMS_OUTPUT.PUT_LINE('ANSWER ' || DBMS_LOB.SUBSTR(answer,4000,1));
        RETURN;
      END IF;
    END IF;

    SELECT t.task_order, JSON_VALUE(COALESCE(t.tool_output,t.output),'$.result' RETURNING CLOB)
    INTO first_order, lookup_payload
    FROM user_ai_agent_tool_history t JOIN user_ai_agent_team_history h
      ON h.team_exec_id=t.team_exec_id
    WHERE h.conversation_id=cid AND h.team_name='DNL2SQL_TEAM'
      AND t.tool_name='DNL2SQL_LOOKUP_TOOL';

    IF lookup_payload IS NULL THEN
      RAISE_APPLICATION_ERROR(-20830,'Expected one observed graph lookup');
    END IF;
    graph_context := JSON_OBJECT_T.parse(lookup_payload);
    DBMS_OUTPUT.PUT_LINE('GRAPH ' || DBMS_LOB.SUBSTR(lookup_payload,5000,1));

    IF p_expected_reason IS NOT NULL THEN
      SELECT COUNT(*) INTO run_count FROM user_cloud_ai_conversation_prompts
      WHERE conversation_id=cid AND prompt_action='RUNSQL';
      IF run_count <> 0 OR NVL(graph_context.get_string('reason'),'?') <> p_expected_reason
        OR NVL(graph_context.get_string('status'),'?') <> 'NEEDS_CLARIFICATION'
        OR answer IS NULL THEN
        RAISE_APPLICATION_ERROR(-20831,'The rejected question should have an answer and no RUNSQL');
      END IF;
      DBMS_OUTPUT.PUT_LINE('PASS / no RUNSQL / ' || p_expected_reason);
      DBMS_OUTPUT.PUT_LINE('ANSWER ' || DBMS_LOB.SUBSTR(answer,4000,1));
      RETURN;
    END IF;

    SELECT t.task_order, JSON_VALUE(COALESCE(t.tool_output,t.output),'$.result' RETURNING CLOB)
    INTO second_order, tool_payload
    FROM user_ai_agent_tool_history t JOIN user_ai_agent_team_history h
      ON h.team_exec_id=t.team_exec_id
    WHERE h.conversation_id=cid AND h.team_name='DNL2SQL_TEAM'
      AND t.tool_name='DNL2SQL_QUERY_TOOL';

    IF first_order >= second_order OR tool_payload IS NULL THEN
      RAISE_APPLICATION_ERROR(-20830,'Graph and SQL tool were not observed in the required order');
    END IF;
    evidence := JSON_OBJECT_T.parse(tool_payload);
    IF NVL(graph_context.get_string('status'),'?') <> 'READY' THEN
      RAISE_APPLICATION_ERROR(-20832,'Context not ready');
    END IF;
    sql_input := evidence.get_object('native_input').get_clob('QUERY');
    IF sql_input IS NULL OR DBMS_LOB.INSTR(sql_input,DBMS_LOB.SUBSTR(lookup_payload,4000,1)) = 0 THEN
      RAISE_APPLICATION_ERROR(-20833,'Actual native SQL input did not include the graph context');
    END IF;
    started_at := TO_TIMESTAMP_TZ(evidence.get_string('started_at'),'YYYY-MM-DD HH24:MI:SS.FF6 TZH:TZM');
    ended_at := TO_TIMESTAMP_TZ(evidence.get_string('ended_at'),'YYYY-MM-DD HH24:MI:SS.FF6 TZH:TZM');
    SELECT prompt_response INTO executed_sql
    FROM user_cloud_ai_conversation_prompts
    WHERE conversation_id=cid AND prompt_action='RUNSQL' AND profile_name='POC_N3_SALES_PROFILE'
      AND created BETWEEN started_at AND ended_at
      AND DBMS_LOB.COMPARE(prompt,sql_input)=0;

    DBMS_OUTPUT.PUT_LINE('SQL ' || DBMS_LOB.SUBSTR(executed_sql,6000,1));
    native_result := evidence.get_object('native_result');
    rows_found := JSON_ARRAY_T.parse(native_result.get_clob('result'));
    IF rows_found.get_size() <> 1 THEN
      RAISE_APPLICATION_ERROR(-20834,'Expected one aggregate row');
    END IF;
    result_row := TREAT(rows_found.get(0) AS JSON_OBJECT_T);
    metric := result_row.get_number('METRIC_VALUE');
    reference := reference_total(p_case);
    IF metric IS NULL OR reference IS NULL OR metric <> reference THEN
      RAISE_APPLICATION_ERROR(-20835,'Native result and independent LAB baseline differ');
    END IF;
    DBMS_OUTPUT.PUT_LINE('PASS / metric_value = ' || TO_CHAR(metric,'TM9'));
    DBMS_OUTPUT.PUT_LINE('ANSWER ' || DBMS_LOB.SUBSTR(answer,4000,1));
  END;
BEGIN
  assert_run('DICTIONARY','미국 여자 고객의 야구용품 매상 총액을 알려줘.','RDFS');
  assert_run('CHANNEL','비대면 채널의 매출액 합계를 알려줘.','ASSERTED','CHANNEL_MEMBERS_NOT_RESOLVED');
  assert_run('CHANNEL','비대면 채널의 매출액 합계를 알려줘.','RDFS');
  assert_run('CHANNEL','전자상거래 채널의 매출액 합계를 알려줘.','OWL');
  assert_run('NONDOMAIN','내일 서울의 날씨를 알려줘.','RDFS','REQUEST_OUTSIDE_SUPPORTED_TOTALS');
  assert_run('NONDOMAIN','경쟁사의 매출액 합계를 알려줘.','RDFS','DATASET_SCOPE_UNRESOLVED');
END;
/