-- Create a schema-private network for this POC using LAB's default tablespace.
DECLARE
  default_ts user_users.default_tablespace%TYPE;
BEGIN
  SELECT default_tablespace INTO default_ts FROM user_users;
  SEM_APIS.CREATE_RDF_NETWORK(default_ts, network_owner=>'LAB', network_name=>'DNL2SQL_NET');
  SEM_APIS.CREATE_RDF_GRAPH('DNL2SQL_BIZ', NULL, NULL,
    network_owner=>'LAB', network_name=>'DNL2SQL_NET');
END;
/

CREATE TABLE dnl2sql_rdf_stage (
  rdf$stc_sub  VARCHAR2(4000) NOT NULL,
  rdf$stc_pred VARCHAR2(4000) NOT NULL,
  rdf$stc_obj  VARCHAR2(4000) NOT NULL
);

-- Explicit ontology, physical mappings and source rows become N-Triples terms.
DECLARE
  base CONSTANT VARCHAR2(100) := 'https://example.org/lab/deep-nl2sql/';
  rdf_type CONSTANT VARCHAR2(100) := 'http://www.w3.org/1999/02/22-rdf-syntax-ns#type';
  owl_class CONSTANT VARCHAR2(100) := 'http://www.w3.org/2002/07/owl#Class';
  subclass CONSTANT VARCHAR2(100) := 'http://www.w3.org/2000/01/rdf-schema#subClassOf';
  alt_label CONSTANT VARCHAR2(100) := 'http://www.w3.org/2004/02/skos/core#altLabel';
  label CONSTANT VARCHAR2(100) := 'http://www.w3.org/2000/01/rdf-schema#label';

  node VARCHAR2(4000);

  FUNCTION iri(p_value VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN '<' || p_value || '>';
  END;

  FUNCTION literal(p_value VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN '"' || REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(p_value,
      '\', '\\'), '"', '\"'), CHR(13), '\r'), CHR(10), '\n'), CHR(9), '\t') || '"';
  END;

  PROCEDURE triple(p_sub VARCHAR2, p_pred VARCHAR2, p_obj VARCHAR2) IS
    subject_term VARCHAR2(4000) := iri(base || p_sub);
    predicate_term VARCHAR2(4000) := iri(p_pred);
    object_term VARCHAR2(4000) := SEM_APIS.ESCAPE_RDF_TERM(p_obj, options=>'UNI_ONLY=T');
  BEGIN
    INSERT INTO dnl2sql_rdf_stage VALUES (subject_term, predicate_term, object_term);
  END;

  PROCEDURE text_value(p_sub VARCHAR2, p_property VARCHAR2, p_value VARCHAR2) IS
  BEGIN
    IF p_value IS NOT NULL THEN
      triple(p_sub, base || p_property, literal(p_value));
    END IF;
  END;

  FUNCTION value_key(p_domain VARCHAR2, p_key VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN 'value/' || p_domain || '/' || RAWTOHEX(UTL_I18N.STRING_TO_RAW(p_key, 'AL32UTF8'));
  END;

BEGIN
  triple('ontology', rdf_type, iri('http://www.w3.org/2002/07/owl#Ontology'));
  FOR c IN (SELECT column_value AS class_key FROM TABLE(SYS.ODCIVARCHAR2LIST(
    'Metric','StandardValue','Channel','OnlineChannel','RemoteChannel','ECommerceChannel'
  ))) LOOP
    triple(c.class_key, rdf_type, iri(owl_class));
  END LOOP;
  triple('OnlineChannel', subclass, iri(base || 'RemoteChannel'));
  triple('RemoteChannel', subclass, iri(base || 'Channel'));
  triple('ECommerceChannel', 'http://www.w3.org/2002/07/owl#equivalentClass',
    iri(base || 'OnlineChannel'));
  triple('OnlineChannel', label, literal('온라인 채널') || '@ko');
  triple('RemoteChannel', label, literal('비대면 채널') || '@ko');
  triple('ECommerceChannel', label, literal('전자상거래 채널') || '@ko');

  -- Only the reviewed Internet mapping is assigned to a subclass.
  FOR c IN (
    SELECT channel_id, channel_desc FROM channels WHERE UPPER(TRIM(channel_desc)) = 'INTERNET'
  ) LOOP
    node := 'channel/' || TO_CHAR(c.channel_id, 'TM9');
    triple(node, rdf_type, iri(base || 'OnlineChannel'));
    triple(node, label, literal(c.channel_desc));
    triple(node, base || 'channelId', literal(TO_CHAR(c.channel_id, 'TM9')) ||
      '^^<http://www.w3.org/2001/XMLSchema#integer>');
    text_value(node, 'source', 'LAB.CHANNELS.CHANNEL_ID=' || TO_CHAR(c.channel_id, 'TM9'));
  END LOOP;

  FOR m IN (SELECT * FROM poc_ai_field WHERE field_key = 'revenue') LOOP
    triple('metric/revenue', rdf_type, iri(base || 'Metric'));
    triple('metric/revenue', label, literal(m.label_ko) || '@ko');
    text_value('metric/revenue', 'aggregation', m.default_agg);
    text_value('metric/revenue', 'column', 'LAB.SALES.AMOUNT_SOLD');
    text_value('metric/revenue', 'definition', m.description);
    text_value('metric/revenue', 'source', 'POC_AI_FIELD:revenue');
  END LOOP;
  FOR t IN (
    SELECT term_key, term_text FROM poc_question_term
    WHERE term_kind = 'FIELD' AND target_key = 'revenue'
  ) LOOP
    triple('metric/revenue', alt_label, literal(t.term_text));
    text_value('metric/revenue', 'source', 'POC_QUESTION_TERM:' || TO_CHAR(t.term_key, 'TM9'));
  END LOOP;
  FOR d IN (
    SELECT v.*, CASE domain_key
      WHEN 'country' THEN 'LAB.COUNTRIES.COUNTRY_NAME'
      WHEN 'gender' THEN 'LAB.CUSTOMERS.CUST_GENDER'
      WHEN 'category' THEN 'LAB.PRODUCTS.PROD_CATEGORY'
    END AS source_column
    FROM poc_std_value v WHERE domain_key IN ('country','gender','category')
  ) LOOP
    node := value_key(d.domain_key, d.value_key);
    triple(node, rdf_type, iri(base || 'StandardValue'));
    IF d.ko_name IS NOT NULL THEN
      triple(node, label, literal(d.ko_name) || '@ko');
    END IF;
    text_value(node, 'domain', d.domain_key);
    text_value(node, 'column', d.source_column);
    text_value(node, 'dbValue', d.db_value);
    text_value(node, 'source', 'POC_STD_VALUE:' || d.domain_key || '/' || d.value_key);
  END LOOP;
  FOR a IN (
    SELECT domain_key, value_key, alias_text FROM poc_std_alias
    WHERE domain_key IN ('country','gender','category')
  ) LOOP
    node := value_key(a.domain_key, a.value_key);
    triple(node, alt_label, literal(a.alias_text));
    text_value(node, 'source', 'POC_STD_ALIAS:' || a.domain_key || '/' ||
      a.value_key || '/' || a.alias_text);
  END LOOP;

  FOR j IN (SELECT join_key, join_sql FROM poc_ai_join
            WHERE dataset_key = 'sales' AND join_key = 'country') LOOP
    text_value('join/' || j.join_key, 'joinDefinition', j.join_sql);
    text_value('join/' || j.join_key, 'source', 'POC_AI_JOIN:sales/' || j.join_key);
  END LOOP;
  FOR d IN (SELECT base_from FROM poc_ai_dataset WHERE dataset_key = 'sales') LOOP
    text_value('join/product', 'joinDefinition', d.base_from);
    text_value('join/product', 'source', 'POC_AI_DATASET:sales');
  END LOOP;
  COMMIT;
END;
/

SELECT COUNT(*) AS staged_triples FROM dnl2sql_rdf_stage;
SELECT rdf$stc_sub, rdf$stc_pred, rdf$stc_obj FROM dnl2sql_rdf_stage
WHERE rdf$stc_pred LIKE '%subClassOf%' OR rdf$stc_pred LIKE '%equivalentClass%'
ORDER BY rdf$stc_sub;

BEGIN
  SEM_APIS.BULK_LOAD_RDF_GRAPH('DNL2SQL_BIZ', USER, 'DNL2SQL_RDF_STAGE', flags=>'PARSE',
    network_owner=>'LAB', network_name=>'DNL2SQL_NET');
  SEM_APIS.CREATE_INFERRED_GRAPH('DNL2SQL_RDFS', SEM_MODELS('DNL2SQL_BIZ'), SEM_RULEBASES('RDFS'),
    network_owner=>'LAB', network_name=>'DNL2SQL_NET');
  SEM_APIS.CREATE_INFERRED_GRAPH('DNL2SQL_OWL', SEM_MODELS('DNL2SQL_BIZ'), SEM_RULEBASES('OWLPRIME'),
    network_owner=>'LAB', network_name=>'DNL2SQL_NET');
END;
/