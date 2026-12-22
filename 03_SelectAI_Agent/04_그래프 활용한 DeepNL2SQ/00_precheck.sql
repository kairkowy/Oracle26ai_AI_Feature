-- Execute as LAB. The existing POC and the SH copies are prerequisites.
DECLARE
  n NUMBER;
BEGIN
  IF USER <> 'LAB' THEN
    RAISE_APPLICATION_ERROR(-20800, 'Connect as LAB');
  END IF;
  SELECT COUNT(*) INTO n FROM user_tables WHERE table_name IN (
    'SALES','PRODUCTS','CUSTOMERS','COUNTRIES','TIMES','CHANNELS',
    'POC_STD_VALUE','POC_STD_ALIAS','POC_QUESTION_TERM','POC_AI_FIELD','POC_AI_JOIN','POC_AI_DATASET'
  );
  IF n <> 12 THEN
    RAISE_APPLICATION_ERROR(-20801, 'Missing LAB source or reference table; see README');
  END IF;
  SELECT COUNT(DISTINCT profile_name) INTO n FROM user_cloud_ai_profile_attributes
  WHERE profile_name IN ('POC_N3_AGENT_PROFILE','POC_N3_SALES_PROFILE');
  IF n <> 2 THEN
    RAISE_APPLICATION_ERROR(-20802, 'Prepare the existing POC_N3 profiles first');
  END IF;
  SELECT COUNT(*) INTO n FROM user_cloud_ai_profile_attributes
  WHERE profile_name = 'POC_N3_SALES_PROFILE'
    AND LOWER(attribute_name) = 'enforce_object_list' AND LOWER(DBMS_LOB.SUBSTR(attribute_value, 16, 1)) = 'true';
  IF n <> 1 THEN
    RAISE_APPLICATION_ERROR(-20805, 'Enable enforce_object_list on the LAB SH-source profile');
  END IF;
  SELECT COUNT(*) INTO n FROM channels WHERE UPPER(TRIM(channel_desc)) = 'INTERNET';
  IF n <> 1 THEN
    RAISE_APPLICATION_ERROR(-20803, 'Expected exactly one LAB.CHANNELS Internet row');
  END IF;
  SELECT COUNT(*) INTO n FROM poc_ai_field
    WHERE field_key = 'revenue' AND sql_expression = 'S.AMOUNT_SOLD' AND default_agg = 'SUM';
  IF n <> 1 THEN
    RAISE_APPLICATION_ERROR(-20804, 'Review the revenue-to-SALES mapping');
  END IF;
END;
/