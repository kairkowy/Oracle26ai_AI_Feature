WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET SERVEROUTPUT ON
SET DEFINE OFF
SET SQLBLANKLINES ON

-- Test inference independently of the LLM and verify physical LAB references.
DECLARE
  internet_id NUMBER;
  ctx JSON_OBJECT_T;
  ids JSON_ARRAY_T;
  filters JSON_OBJECT_T;
  PROCEDURE check_channel(p_label VARCHAR2, p_mode VARCHAR2, p_expected BOOLEAN) IS
  BEGIN
    ctx := JSON_OBJECT_T.parse(dnl2sql_graph.context_for(p_label || ' 매출액 합계', p_mode));
    ids := ctx.get_array('channel_ids');
    IF ids IS NULL THEN
      RAISE_APPLICATION_ERROR(-20820, 'No channel mapping for ' || p_label);
    END IF;
    IF p_expected THEN
      IF ctx.get_string('status') <> 'READY' OR ids.get_size() <> 1
         OR NVL(ids.get_number(0), -1) <> internet_id THEN
        RAISE_APPLICATION_ERROR(-20821, 'Incorrect inferred channel: '||p_label||' / '||p_mode);
      END IF;
    ELSIF ctx.get_string('reason') <> 'CHANNEL_MEMBERS_NOT_RESOLVED' OR ids.get_size() <> 0 THEN
      RAISE_APPLICATION_ERROR(-20822, 'Unexpected asserted or inferred member');
    END IF;
    DBMS_OUTPUT.PUT_LINE(p_label || ' / ' || p_mode || ' / ' || ids.to_string());
  END;
BEGIN
  SELECT channel_id INTO internet_id FROM LAB.CHANNELS WHERE UPPER(TRIM(channel_desc))='INTERNET';
  check_channel('온라인 채널','ASSERTED',TRUE);
  check_channel('비대면 채널','ASSERTED',FALSE);
  check_channel('비대면 채널','RDFS',TRUE);
  check_channel('전자상거래 채널','RDFS',FALSE);
  check_channel('전자상거래 채널','OWL',TRUE);
  ctx := JSON_OBJECT_T.parse(dnl2sql_graph.context_for('미국 여자 고객의 야구용품 매상 총액', 'RDFS'));
  filters := ctx.get_object('filters');
  IF NVL(ctx.get_string('status'),'?') <> 'READY' OR
     NVL(filters.get_object('country').get_string('value'),'?') <> 'United States of America' OR
     NVL(filters.get_object('gender').get_string('value'),'?') <> 'F' OR
     NVL(filters.get_object('category').get_string('value'),'?') <> 'Baseball' THEN
    RAISE_APPLICATION_ERROR(-20823, 'Dictionary values do not match the LAB reference case');
  END IF;
  DBMS_OUTPUT.PUT_LINE('Dictionary / ' || filters.to_string());
END;
/