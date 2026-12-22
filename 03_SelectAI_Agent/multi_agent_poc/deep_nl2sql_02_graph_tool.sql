CREATE OR REPLACE PACKAGE dnl2sql_graph AUTHID CURRENT_USER AS
  FUNCTION context_for(p_question VARCHAR2, p_mode VARCHAR2 DEFAULT 'RDFS') RETURN CLOB;
END;
/
SHOW ERRORS
CREATE OR REPLACE PACKAGE BODY dnl2sql_graph AS
  FUNCTION context_for(p_question VARCHAR2, p_mode VARCHAR2 DEFAULT 'RDFS') RETURN CLOB IS
    rule_sql VARCHAR2(40);
    members SYS_REFCURSOR;
    member_iri VARCHAR2(4000);
    member_id VARCHAR2(4000);
    member_label VARCHAR2(4000);
    member_source VARCHAR2(4000);
    out_ctx JSON_OBJECT_T := JSON_OBJECT_T();
    metric JSON_OBJECT_T := JSON_OBJECT_T();
    filters JSON_OBJECT_T := JSON_OBJECT_T();
    channel_ids JSON_ARRAY_T := JSON_ARRAY_T();
    channels JSON_ARRAY_T := JSON_ARRAY_T();
    joins JSON_ARRAY_T := JSON_ARRAY_T();
    item JSON_OBJECT_T;
    wanted_class VARCHAR2(4000);
    mode_name VARCHAR2(20) := UPPER(p_mode);
    q VARCHAR2(2000);
    class_count PLS_INTEGER;
  BEGIN
    IF TRIM(p_question) IS NULL OR LENGTH(p_question) > 1000
       OR mode_name IS NULL OR mode_name NOT IN ('ASSERTED','RDFS','OWL') THEN
      RAISE_APPLICATION_ERROR(-20810, 'Supply a question and ASSERTED, RDFS or OWL');
    END IF;
    q := LOWER(TRIM(p_question));
    -- SEM_MATCH resolves the rulebase during SQL cursor description.
    rule_sql := CASE mode_name
      WHEN 'RDFS' THEN 'SEM_RULEBASES(''RDFS'')'
      WHEN 'OWL' THEN 'SEM_RULEBASES(''OWLPRIME'')'
      ELSE 'NULL'
    END;
    out_ctx.put('mode', mode_name);
    out_ctx.put('status', 'NEEDS_CLARIFICATION');

    FOR r IN (
      SELECT DISTINCT aggregation, source_col, definition
      FROM TABLE(SEM_MATCH(q'~
        PREFIX biz: <https://example.org/lab/deep-nl2sql/>
        PREFIX skos: <http://www.w3.org/2004/02/skos/core#>
        SELECT ?aggregation ?source_col ?definition ?term WHERE {
          <https://example.org/lab/deep-nl2sql/metric/revenue> skos:altLabel ?term .
          <https://example.org/lab/deep-nl2sql/metric/revenue> biz:aggregation ?aggregation ;
                             biz:column ?source_col ; biz:definition ?definition .
        }~', SEM_MODELS('DNL2SQL_BIZ'), NULL, NULL, NULL,
        network_owner=>'LAB', network_name=>'DNL2SQL_NET'))
      WHERE INSTR(q, LOWER(term)) > 0
    ) LOOP
      metric.put('iri', 'https://example.org/lab/deep-nl2sql/metric/revenue');
      metric.put('aggregate', r.aggregation);
      metric.put('column', r.source_col);
      metric.put('definition', r.definition);
      metric.put('source', 'POC_AI_FIELD:revenue / POC_QUESTION_TERM');
    END LOOP;
    IF NOT metric.has('column') OR REGEXP_LIKE(q, '평균|순매출|최대|최소|상위|하위|제외|빼고|[^ ]별|average|top[[:space:]]') THEN
      out_ctx.put('reason', 'REQUEST_OUTSIDE_SUPPORTED_TOTALS');
      RETURN out_ctx.to_clob();
    END IF;
    out_ctx.put('metric', metric);

    SELECT MIN(resource_iri), COUNT(DISTINCT resource_iri) INTO wanted_class, class_count
    FROM TABLE(SEM_MATCH(q'~
      PREFIX owl: <http://www.w3.org/2002/07/owl#>
      PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
      SELECT ?resource_iri ?term WHERE {
        ?resource_iri a owl:Class ; rdfs:label ?term .
      }~', SEM_MODELS('DNL2SQL_BIZ'), NULL, NULL, NULL,
      network_owner=>'LAB', network_name=>'DNL2SQL_NET'))
    WHERE INSTR(q, LOWER(term)) > 0;
    IF class_count > 1 THEN
      out_ctx.put('reason', 'MULTIPLE_CHANNEL_CLASSES');
      RETURN out_ctx.to_clob();
    END IF;

    IF wanted_class IS NOT NULL THEN
      OPEN members FOR q'!
        SELECT DISTINCT channel, channel_id, channel_label, source_row
        FROM TABLE(SEM_MATCH(q'~
          PREFIX biz: <https://example.org/lab/deep-nl2sql/>
          PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
          SELECT ?channel ?channel_type ?channel_id ?channel_label ?source_row WHERE {
            ?channel a ?channel_type ; biz:channelId ?channel_id ;
              rdfs:label ?channel_label ; biz:source ?source_row .
          }~', SEM_MODELS('DNL2SQL_BIZ'), !' || rule_sql || q'!,
          NULL, NULL, network_owner=>'LAB', network_name=>'DNL2SQL_NET'))
        WHERE channel_type = :wanted_class ORDER BY channel_id!'
        USING wanted_class;
      LOOP
        FETCH members INTO member_iri, member_id, member_label, member_source;
        EXIT WHEN members%NOTFOUND;
        channel_ids.append(TO_NUMBER(member_id));
        item := JSON_OBJECT_T();
        item.put('iri', member_iri);
        item.put('label', member_label);
        item.put('source', member_source);
        channels.append(item);
      END LOOP;
      CLOSE members;
      out_ctx.put('channel_class', wanted_class);
      out_ctx.put('channel_ids', channel_ids);
      out_ctx.put('channel_members', channels);
      IF channel_ids.get_size() = 0 THEN
        out_ctx.put('reason', 'CHANNEL_MEMBERS_NOT_RESOLVED');
        RETURN out_ctx.to_clob();
      END IF;
      out_ctx.put('channel_column', 'LAB.SALES.CHANNEL_ID');
    END IF;

    FOR r IN (
      SELECT DISTINCT resource_iri, domain, source_col, db_value
      FROM TABLE(SEM_MATCH(q'~
        PREFIX biz: <https://example.org/lab/deep-nl2sql/>
        PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
        PREFIX skos: <http://www.w3.org/2004/02/skos/core#>
        SELECT ?resource_iri ?domain ?source_col ?db_value ?term WHERE {
          ?resource_iri a biz:StandardValue ; biz:domain ?domain ;
            biz:column ?source_col ; biz:dbValue ?db_value .
          { ?resource_iri rdfs:label ?term } UNION { ?resource_iri skos:altLabel ?term }
        }~', SEM_MODELS('DNL2SQL_BIZ'), NULL, NULL, NULL,
        network_owner=>'LAB', network_name=>'DNL2SQL_NET'))
      WHERE INSTR(q, LOWER(term)) > 0
        AND (REGEXP_LIKE(term, '[^ -~]') OR
          INSTR(' ' || REGEXP_REPLACE(q, '[^a-z0-9]+', ' ') || ' ',
                ' ' || REGEXP_REPLACE(LOWER(term), '[^a-z0-9]+', ' ') || ' ') > 0)
      ORDER BY domain, resource_iri
    ) LOOP
      IF filters.has(r.domain) THEN
        out_ctx.put('reason', 'MULTIPLE_VALUES_' || UPPER(r.domain));
        RETURN out_ctx.to_clob();
      END IF;
      item := JSON_OBJECT_T();
      item.put('iri', r.resource_iri);
      item.put('column', r.source_col);
      item.put('value', r.db_value);
      filters.put(r.domain, item);
    END LOOP;
    out_ctx.put('filters', filters);
    IF wanted_class IS NULL AND filters.get_size() = 0
       AND NOT REGEXP_LIKE(q, '판매[[:space:]]*이력|sales[[:space:]]+history') THEN
      out_ctx.put('reason', 'DATASET_SCOPE_UNRESOLVED');
      RETURN out_ctx.to_clob();
    END IF;

    FOR r IN (
      SELECT path, definition, source_row
      FROM TABLE(SEM_MATCH(q'~
        PREFIX biz: <https://example.org/lab/deep-nl2sql/>
        SELECT ?path ?definition ?source_row WHERE {
          ?path biz:joinDefinition ?definition ; biz:source ?source_row .
        }~', SEM_MODELS('DNL2SQL_BIZ'), NULL, NULL, NULL,
        network_owner=>'LAB', network_name=>'DNL2SQL_NET'))
      ORDER BY path
    ) LOOP
      IF (r.path LIKE '%/product' AND filters.has('category'))
         OR (r.path LIKE '%/country' AND (filters.has('country') OR filters.has('gender')))
      THEN
        item := JSON_OBJECT_T();
        item.put('definition', r.definition);
        item.put('source', r.source_row);
        joins.append(item);
      END IF;
    END LOOP;
    out_ctx.put('joins', joins);
    out_ctx.put('status', 'READY');
    RETURN out_ctx.to_clob();
  END;
END;
/
SHOW ERRORS

CREATE OR REPLACE FUNCTION dnl2sql_lookup(p_request VARCHAR2) RETURN CLOB AUTHID CURRENT_USER IS
  question CLOB := DBMS_CLOUD_AI_AGENT.GET_VARIABLE('state_variables','dnl2sql_question');
  mode_value CLOB := DBMS_CLOUD_AI_AGENT.GET_VARIABLE('state_variables','dnl2sql_mode');
  context_json CLOB;
BEGIN
  IF NVL(p_request, '?') <> 'CURRENT' OR question IS NULL OR mode_value IS NULL THEN
    RAISE_APPLICATION_ERROR(-20811, 'Start through DNL2SQL_RUN');
  END IF;
  context_json := dnl2sql_graph.context_for(DBMS_LOB.SUBSTR(question, 1000, 1),
                                           DBMS_LOB.SUBSTR(mode_value, 20, 1));
  DBMS_CLOUD_AI_AGENT.SET_VARIABLE('state_variables','dnl2sql_context',context_json);
  RETURN context_json;
END;
/
SHOW ERRORS

CREATE OR REPLACE FUNCTION dnl2sql_query(p_request VARCHAR2) RETURN CLOB AUTHID CURRENT_USER IS
  context_json CLOB := DBMS_CLOUD_AI_AGENT.GET_VARIABLE('state_variables','dnl2sql_context');
  question CLOB := DBMS_CLOUD_AI_AGENT.GET_VARIABLE('state_variables','dnl2sql_question');
  previous CLOB := DBMS_CLOUD_AI_AGENT.GET_VARIABLE('state_variables','dnl2sql_observation');
  parsed JSON_OBJECT_T;
  payload JSON_OBJECT_T := JSON_OBJECT_T();
  evidence JSON_OBJECT_T := JSON_OBJECT_T();
  msg VARCHAR2(32767);
  native_output CLOB;
BEGIN
  IF NVL(p_request,'?') <> 'CURRENT' OR context_json IS NULL OR question IS NULL THEN
    RAISE_APPLICATION_ERROR(-20812, 'Graph lookup must run before SQL generation');
  END IF;
  IF previous IS NOT NULL THEN
    RETURN previous;
  END IF;
  parsed := JSON_OBJECT_T.parse(context_json);
  IF NVL(parsed.get_string('status'), '?') <> 'READY' THEN
    RETURN context_json;
  END IF;
  IF DBMS_LOB.GETLENGTH(context_json) > 5000 THEN
    RAISE_APPLICATION_ERROR(-20813, 'Graph context exceeds the POC prompt budget');
  END IF;
  msg := 'Business question: ' || DBMS_LOB.SUBSTR(question,1000,1) || CHR(10) ||
         'Resolved business context from the RDF graph: ' || DBMS_LOB.SUBSTR(context_json,4000,1) ||
         CHR(10) || 'Use the resolved aggregate, exact filter values and channel IDs. ' ||
         'Return actual data. Preserve the requested period and grain. ' ||
         'Use METRIC_VALUE as the aggregate alias.';
  payload.put('TOOL_NAME','DNL2SQL_NATIVE_SQL');
  payload.put('QUERY',msg);
  payload.put('ACTION','RUNSQL');
  evidence.put('started_at',TO_CHAR(SYSTIMESTAMP,'YYYY-MM-DD HH24:MI:SS.FF6 TZH:TZM'));
  native_output := DBMS_CLOUD_AI_AGENT.RUN_TOOL('DNL2SQL_NATIVE_SQL',payload.to_clob());
  IF native_output IS NULL THEN
    RAISE_APPLICATION_ERROR(-20814, 'SQL tool returned no observation');
  END IF;
  evidence.put('ended_at',TO_CHAR(SYSTIMESTAMP,'YYYY-MM-DD HH24:MI:SS.FF6 TZH:TZM'));
  evidence.put('conversation_id',DBMS_CLOUD_AI.GET_CONVERSATION_ID());
  evidence.put('native_input',payload);
  evidence.put('native_result',JSON_ELEMENT_T.parse(native_output));
  native_output := evidence.to_clob();
  DBMS_CLOUD_AI_AGENT.SET_VARIABLE('state_variables','dnl2sql_observation',native_output);
  RETURN native_output;
END;
/
SHOW ERRORS
DECLARE
  n NUMBER;
BEGIN
  SELECT COUNT(*) INTO n FROM user_errors WHERE name IN
    ('DNL2SQL_GRAPH','DNL2SQL_LOOKUP','DNL2SQL_QUERY') AND attribute='ERROR';
  IF n > 0 THEN RAISE_APPLICATION_ERROR(-20815,'Graph tools did not compile'); END IF;
END;
/