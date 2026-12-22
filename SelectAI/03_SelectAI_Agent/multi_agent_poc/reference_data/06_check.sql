-- SH와 POC 사전 준비 후 실행하는 조회 전용 점검. SQLcl 또는 SQL*Plus에서 실행한다.
-- DDL과 업무 데이터 변경, LLM 호출은 없다.
SET DEFINE OFF
SET LONG 20000
SET LONGCHUNKSIZE 20000
SET LINESIZE 220

-- 1. 현재 접속한 계정과 사전 객체를 확인한다.
SELECT USER AS session_user_name, SYS_CONTEXT('USERENV','CON_NAME') AS pdb_name
  FROM dual;

SELECT object_name, object_type, status
  FROM user_objects
 WHERE object_name IN ('POC_STANDARD','POC_PRODUCT_RESOLVE')
 ORDER BY object_name, object_type;

SELECT table_name
  FROM user_tables
 WHERE table_name IN ('DATA_STANDARD','POC_STD_DOMAIN','POC_STD_VALUE',
                      'POC_STD_ALIAS','POC_QUESTION_TERM')
 ORDER BY table_name;

-- 사전 4개와 업무 정의 및 공통 설정 9개를 중복 없이 센다.
SELECT 'POC_STD_DOMAIN' AS table_name, COUNT(*) AS row_count FROM POC_STD_DOMAIN
UNION ALL
SELECT 'POC_STD_VALUE' AS table_name, COUNT(*) AS row_count FROM POC_STD_VALUE
UNION ALL
SELECT 'POC_STD_ALIAS' AS table_name, COUNT(*) AS row_count FROM POC_STD_ALIAS
UNION ALL
SELECT 'POC_QUESTION_TERM' AS table_name, COUNT(*) AS row_count FROM POC_QUESTION_TERM
UNION ALL
SELECT 'POC_AI_DATASET' AS table_name, COUNT(*) AS row_count FROM POC_AI_DATASET
UNION ALL
SELECT 'POC_AI_FIELD' AS table_name, COUNT(*) AS row_count FROM POC_AI_FIELD
UNION ALL
SELECT 'POC_AI_DATASET_FIELD' AS table_name, COUNT(*) AS row_count FROM POC_AI_DATASET_FIELD
UNION ALL
SELECT 'POC_AI_JOIN' AS table_name, COUNT(*) AS row_count FROM POC_AI_JOIN
UNION ALL
SELECT 'POC_AI_OPERATOR' AS table_name, COUNT(*) AS row_count FROM POC_AI_OPERATOR
UNION ALL
SELECT 'POC_AI_AGGREGATE' AS table_name, COUNT(*) AS row_count FROM POC_AI_AGGREGATE
UNION ALL
SELECT 'POC_AI_POLICY' AS table_name, COUNT(*) AS row_count FROM POC_AI_POLICY
UNION ALL
SELECT 'POC_SETTING' AS table_name, COUNT(*) AS row_count FROM POC_SETTING
UNION ALL
SELECT 'POC_PROMPT' AS table_name, COUNT(*) AS row_count FROM POC_PROMPT
ORDER BY 1;

-- 2. 영역별 기준값과 별칭의 수를 별도로 집계한다.
WITH v AS (
  SELECT domain_key, COUNT(*) AS value_count
    FROM poc_std_value GROUP BY domain_key
), a AS (
  SELECT domain_key, COUNT(*) AS alias_count,
         COUNT(CASE WHEN language = 'KO' THEN 1 END) AS ko_count
    FROM poc_std_alias GROUP BY domain_key
)
SELECT d.domain_key, d.field_key, v.value_count, a.alias_count, a.ko_count
  FROM poc_std_domain d
  LEFT JOIN v ON v.domain_key = d.domain_key
  LEFT JOIN a ON a.domain_key = d.domain_key
 ORDER BY d.domain_key;

-- 3. 서로 다른 표현이 같은 조건으로 해석되는지 확인한다.
SELECT a.domain_key, a.alias_text, v.value_key, v.db_value, v.ko_name
  FROM poc_std_alias a
  JOIN poc_std_value v ON v.domain_key = a.domain_key AND v.value_key = a.value_key
 WHERE a.alias_text IN ('미국','USA','여자','여성','야구용품','Baseball',
                        '프로 메이플 배트','프로 단풍나무 야구방망이')
 ORDER BY a.domain_key, a.alias_text;

-- 4. 지표와 집계 용어를 확인한다. 총 구매금액은 SH의 business_hints에서 보완한다.
SELECT term_text, term_kind, target_key
  FROM poc_question_term
 WHERE term_text IN ('매출액','매상','매출','합계','총액','총매출','총 구매금액','구매금액')
 ORDER BY target_key, term_text;

-- 5. 상품 표준명과 동의어를 초기 DATA_STANDARD와 같은 형태로 조회한다.
-- 한글 별칭 중 표준명과 일치하는 한 건을 STANDARD로 표시한다.
SELECT p.prod_id, p.prod_name AS standard_value, a.alias_text AS term_ko,
       CASE WHEN a.alias_text = v.ko_name THEN 'STANDARD' ELSE 'SYNONYM' END AS term_type
  FROM poc_std_value v
  JOIN poc_std_alias a ON a.domain_key = v.domain_key AND a.value_key = v.value_key
  JOIN products p ON TO_CHAR(p.prod_id) = v.value_key
 WHERE v.domain_key = 'product' AND a.language = 'KO'
 ORDER BY p.prod_id, term_type, term_ko;

-- 6. 업무 정의와 Oracle 객체 메타데이터를 구분해 확인한다.
SELECT f.field_key, f.sql_expression, f.allowed_aggs, f.default_agg, f.label_ko
  FROM poc_ai_field f
 WHERE f.field_key IN ('revenue','quantity')
 ORDER BY f.field_key;

SELECT dataset_key, join_key, join_sql
  FROM poc_ai_join ORDER BY dataset_key, join_key;

SELECT c.table_name, c.column_name, c.data_type, c.nullable, m.comments
  FROM user_tab_columns c
  JOIN user_col_comments m ON m.table_name = c.table_name AND m.column_name = c.column_name
 WHERE c.table_name IN ('PRODUCTS','SALES','CUSTOMERS','COUNTRIES','TIMES')
   AND c.column_name IN ('PROD_ID','PROD_NAME','PROD_CATEGORY','CUST_ID','COUNTRY_ID',
                         'COUNTRY_NAME','CUST_GENDER','TIME_ID','AMOUNT_SOLD','QUANTITY_SOLD')
 ORDER BY c.table_name, c.column_id;

SELECT k.table_name, k.constraint_type, k.constraint_name, col.column_name,
       parent.table_name AS referenced_table, k.status
  FROM user_constraints k
  JOIN user_cons_columns col ON col.constraint_name = k.constraint_name AND col.table_name = k.table_name
  LEFT JOIN user_constraints parent ON parent.constraint_name = k.r_constraint_name AND k.r_owner = USER
 WHERE k.table_name IN ('PRODUCTS','SALES','CUSTOMERS','COUNTRIES','TIMES')
   AND k.constraint_type IN ('P','R')
 ORDER BY k.table_name, k.constraint_name, col.position;

-- PRODUCTS와 PROD_NAME의 설명을 확인한다. 이전 사전 참조가 남아 있으면 CHECK가 표시된다.
SELECT object_name, column_name, annotation_name,
       CASE WHEN INSTR(UPPER(annotation_value),'DATA_STANDARD') > 0 THEN 'CHECK' END AS old_reference,
       annotation_value
  FROM user_annotations_usage
 WHERE object_name IN ('PRODUCTS','SALES','CUSTOMERS','COUNTRIES','TIMES')
 ORDER BY object_name, column_name NULLS FIRST, annotation_name;

-- 상품군과 하위 분류가 같은 열로 해석되지 않도록 실제 값과 업무 정의를 대조한다.
SELECT prod_category, COUNT(*) AS products, COUNT(DISTINCT prod_subcategory) AS subcategories
  FROM products
 GROUP BY prod_category
 ORDER BY prod_category;

SELECT field_key, sql_expression, standard_domain
  FROM poc_ai_field
 WHERE field_key IN ('category','subcategory')
 ORDER BY field_key;

-- 7. SQL Tool용 Profile이 참조하는 객체 메타데이터 설정을 확인한다.
SELECT profile_name, attribute_name, attribute_value
  FROM user_cloud_ai_profile_attributes
 WHERE profile_name IN ('POC_N3_SALES_PROFILE','POC_N3_PRODUCT_PROFILE')
   AND attribute_name IN ('object_list','comments','annotations','constraints','enforce_object_list')
 ORDER BY profile_name, attribute_name;

-- 8. 다섯 가지 표현의 독립 기준값. 별칭 테이블은 판매 행에 직접 조인하지 않는다.
SELECT SUM(s.amount_sold) AS total_revenue
  FROM sales s
  JOIN products p ON p.prod_id = s.prod_id
  JOIN customers c ON c.cust_id = s.cust_id
  JOIN countries co ON co.country_id = c.country_id
 WHERE p.prod_category = 'Baseball'
   AND c.cust_gender = 'F'
   AND co.country_name = 'United States of America';

-- 9. 한글 표준명과 동의어로 지정한 상품 ID 129의 2021년 독립 기준값.
SELECT COUNT(*) AS sales_rows, SUM(s.amount_sold) AS total_revenue
  FROM sales s
  JOIN customers c ON c.cust_id = s.cust_id
  JOIN countries co ON co.country_id = c.country_id
 WHERE s.prod_id = 129
   AND s.time_id >= DATE '2021-01-01' AND s.time_id < DATE '2022-01-01'
   AND c.cust_gender = 'F'
   AND co.country_name = 'United States of America';
