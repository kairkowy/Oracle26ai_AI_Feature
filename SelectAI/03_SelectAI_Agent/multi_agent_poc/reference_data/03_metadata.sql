-- 데이터셋, 조회 필드, 허용 집계와 조인 경로 등을 등록한다.
-- POC_SETTING과 POC_PROMPT는 공통 패키지의 참조 데이터다.
-- H3는 통화 단위를 추정하지 않으며 Agent 지시는 hybrid/03_agents.sql에서 따로 설정한다.
WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON

-- 이미 사용 중인 테이블에 예제 데이터를 덧붙이지 않는다.
DECLARE
  n NUMBER;
BEGIN
  SELECT (SELECT COUNT(*) FROM POC_AI_DATASET) +
         (SELECT COUNT(*) FROM POC_AI_FIELD) +
         (SELECT COUNT(*) FROM POC_AI_DATASET_FIELD) +
         (SELECT COUNT(*) FROM POC_AI_JOIN) +
         (SELECT COUNT(*) FROM POC_AI_OPERATOR) +
         (SELECT COUNT(*) FROM POC_AI_AGGREGATE) +
         (SELECT COUNT(*) FROM POC_AI_POLICY) +
         (SELECT COUNT(*) FROM POC_SETTING) +
         (SELECT COUNT(*) FROM POC_PROMPT)
    INTO n FROM dual;
  IF n <> 0 THEN
    RAISE_APPLICATION_ERROR(-20603, 'Reference rows already exist.');
  END IF;
END;
/

-- POC_AI_DATASET · 조회 가능한 데이터셋과 기본 FROM 정의 (2행)
INSERT INTO POC_AI_DATASET (DATASET_KEY, BASE_FROM, DESCRIPTION, UNIQUE_KEY_FIELD)
VALUES ('products', 'PRODUCTS P', '상품 기준정보. 상품당 한 행. 판매실적이 없는 상품도 포함한다.', 'product_id');
INSERT INTO POC_AI_DATASET (DATASET_KEY, BASE_FROM, DESCRIPTION, UNIQUE_KEY_FIELD)
VALUES ('sales', 'SALES S JOIN PRODUCTS P ON P.PROD_ID = S.PROD_ID', '판매실적. 매출액과 판매수량 집계에 사용한다.', NULL);

-- POC_AI_FIELD · 허용 필드와 자료형·SQL 표현·집계·조인·표준화 도메인 정의 (13행)
INSERT INTO POC_AI_FIELD (FIELD_KEY, SQL_EXPRESSION, DATA_TYPE, FIELD_KIND, ALLOWED_AGGS, DEFAULT_AGG, REQUIRED_JOIN, DESCRIPTION, DICTIONARY_MANAGED, STANDARD_DOMAIN, LABEL_KO)
VALUES ('category', 'P.PROD_CATEGORY', 'TEXT', 'DIMENSION', NULL, NULL, NULL, '상품 카테고리 영문명', 'N', 'category', '상품분류');
INSERT INTO POC_AI_FIELD (FIELD_KEY, SQL_EXPRESSION, DATA_TYPE, FIELD_KIND, ALLOWED_AGGS, DEFAULT_AGG, REQUIRED_JOIN, DESCRIPTION, DICTIONARY_MANAGED, STANDARD_DOMAIN, LABEL_KO)
VALUES ('country', 'N.COUNTRY_NAME', 'TEXT', 'DIMENSION', NULL, NULL, 'country', '구매 고객의 국가 영문명. 국가별 매출 집계에 사용한다.', 'N', 'country', '국가');
INSERT INTO POC_AI_FIELD (FIELD_KEY, SQL_EXPRESSION, DATA_TYPE, FIELD_KIND, ALLOWED_AGGS, DEFAULT_AGG, REQUIRED_JOIN, DESCRIPTION, DICTIONARY_MANAGED, STANDARD_DOMAIN, LABEL_KO)
VALUES ('currency', 'K.CURRENCY_CODE', 'TEXT', 'DIMENSION', NULL, NULL, 'currency', 'POC 기준 통화 코드. 원본에 통화 컬럼이 없으므로 USD 가정임을 표시하고 환산하지 않는다.', 'N', 'currency', '통화');
INSERT INTO POC_AI_FIELD (FIELD_KEY, SQL_EXPRESSION, DATA_TYPE, FIELD_KIND, ALLOWED_AGGS, DEFAULT_AGG, REQUIRED_JOIN, DESCRIPTION, DICTIONARY_MANAGED, STANDARD_DOMAIN, LABEL_KO)
VALUES ('gender', 'C.CUST_GENDER', 'TEXT', 'DIMENSION', NULL, NULL, 'country', '고객 성별. 원본 코드 M/F를 표준화 사전으로 해소한다.', 'N', 'gender', '성별');
INSERT INTO POC_AI_FIELD (FIELD_KEY, SQL_EXPRESSION, DATA_TYPE, FIELD_KIND, ALLOWED_AGGS, DEFAULT_AGG, REQUIRED_JOIN, DESCRIPTION, DICTIONARY_MANAGED, STANDARD_DOMAIN, LABEL_KO)
VALUES ('list_price', 'P.PROD_LIST_PRICE', 'NUMBER', 'DIMENSION', 'AVG,MIN,MAX', NULL, NULL, '상품 정가. 상품 평균 정가는 products 데이터셋에서 AVG 집계한다.', 'N', NULL, '정가');
INSERT INTO POC_AI_FIELD (FIELD_KEY, SQL_EXPRESSION, DATA_TYPE, FIELD_KIND, ALLOWED_AGGS, DEFAULT_AGG, REQUIRED_JOIN, DESCRIPTION, DICTIONARY_MANAGED, STANDARD_DOMAIN, LABEL_KO)
VALUES ('month', 'TO_CHAR(T.TIME_ID, ''YYYY-MM'')', 'TEXT', 'DIMENSION', NULL, NULL, 'time', '연월. 월별 집계는 연도를 포함한 YYYY-MM로 구분한다.', 'N', NULL, '연월');
INSERT INTO POC_AI_FIELD (FIELD_KEY, SQL_EXPRESSION, DATA_TYPE, FIELD_KIND, ALLOWED_AGGS, DEFAULT_AGG, REQUIRED_JOIN, DESCRIPTION, DICTIONARY_MANAGED, STANDARD_DOMAIN, LABEL_KO)
VALUES ('product_id', 'P.PROD_ID', 'NUMBER', 'DIMENSION', 'COUNT_DISTINCT', NULL, NULL, '상품 ID. 상품 수는 products에서 COUNT_DISTINCT 집계한다.', 'Y', NULL, '상품 ID');
INSERT INTO POC_AI_FIELD (FIELD_KEY, SQL_EXPRESSION, DATA_TYPE, FIELD_KIND, ALLOWED_AGGS, DEFAULT_AGG, REQUIRED_JOIN, DESCRIPTION, DICTIONARY_MANAGED, STANDARD_DOMAIN, LABEL_KO)
VALUES ('product_name', 'P.PROD_NAME', 'TEXT', 'DIMENSION', NULL, NULL, NULL, '영문 상품명 원문', 'Y', 'product', '상품명');
INSERT INTO POC_AI_FIELD (FIELD_KEY, SQL_EXPRESSION, DATA_TYPE, FIELD_KIND, ALLOWED_AGGS, DEFAULT_AGG, REQUIRED_JOIN, DESCRIPTION, DICTIONARY_MANAGED, STANDARD_DOMAIN, LABEL_KO)
VALUES ('quantity', 'S.QUANTITY_SOLD', 'NUMBER', 'MEASURE', 'SUM,AVG,MIN,MAX', 'SUM', NULL, '판매수량. 전체 수량은 SUM, 판매행당 평균 수량은 AVG', 'N', NULL, '판매수량');
INSERT INTO POC_AI_FIELD (FIELD_KEY, SQL_EXPRESSION, DATA_TYPE, FIELD_KIND, ALLOWED_AGGS, DEFAULT_AGG, REQUIRED_JOIN, DESCRIPTION, DICTIONARY_MANAGED, STANDARD_DOMAIN, LABEL_KO)
VALUES ('revenue', 'S.AMOUNT_SOLD', 'NUMBER', 'MEASURE', 'SUM,AVG,MIN,MAX', 'SUM', NULL, '매출액. 총매출은 SUM, 판매행당 평균 매출은 AVG. 정가와 다르다. 통화를 추정하지 않는다.', 'N', NULL, '매출액');
INSERT INTO POC_AI_FIELD (FIELD_KEY, SQL_EXPRESSION, DATA_TYPE, FIELD_KIND, ALLOWED_AGGS, DEFAULT_AGG, REQUIRED_JOIN, DESCRIPTION, DICTIONARY_MANAGED, STANDARD_DOMAIN, LABEL_KO)
VALUES ('sale_date', 'S.TIME_ID', 'DATE', 'DIMENSION', NULL, NULL, NULL, '판매일. 날짜값은 YYYY-MM-DD 문자열', 'N', NULL, '판매일');
INSERT INTO POC_AI_FIELD (FIELD_KEY, SQL_EXPRESSION, DATA_TYPE, FIELD_KIND, ALLOWED_AGGS, DEFAULT_AGG, REQUIRED_JOIN, DESCRIPTION, DICTIONARY_MANAGED, STANDARD_DOMAIN, LABEL_KO)
VALUES ('subcategory', 'P.PROD_SUBCATEGORY', 'TEXT', 'DIMENSION', NULL, NULL, NULL, '상품 하위 카테고리 영문명', 'N', NULL, '하위분류');
INSERT INTO POC_AI_FIELD (FIELD_KEY, SQL_EXPRESSION, DATA_TYPE, FIELD_KIND, ALLOWED_AGGS, DEFAULT_AGG, REQUIRED_JOIN, DESCRIPTION, DICTIONARY_MANAGED, STANDARD_DOMAIN, LABEL_KO)
VALUES ('year', 'T.CALENDAR_YEAR', 'NUMBER', 'DIMENSION', NULL, NULL, 'time', '달력 연도. 연도 조건은 숫자로 지정한다.', 'N', NULL, '연도');

-- POC_AI_DATASET_FIELD · 데이터셋별 사용 가능한 필드 (19행)
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('products', 'category');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('products', 'currency');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('products', 'list_price');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('products', 'product_id');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('products', 'product_name');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('products', 'subcategory');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('sales', 'category');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('sales', 'country');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('sales', 'currency');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('sales', 'gender');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('sales', 'list_price');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('sales', 'month');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('sales', 'product_id');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('sales', 'product_name');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('sales', 'quantity');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('sales', 'revenue');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('sales', 'sale_date');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('sales', 'subcategory');
INSERT INTO POC_AI_DATASET_FIELD (DATASET_KEY, FIELD_KEY)
VALUES ('sales', 'year');

-- POC_AI_JOIN · 필드가 요구하는 등록된 조인 경로 (4행)
INSERT INTO POC_AI_JOIN (DATASET_KEY, JOIN_KEY, JOIN_SQL)
VALUES ('products', 'currency', 'CROSS JOIN (SELECT setting_value AS currency_code FROM POC_SETTING WHERE setting_key = ''base_currency'') K');
INSERT INTO POC_AI_JOIN (DATASET_KEY, JOIN_KEY, JOIN_SQL)
VALUES ('sales', 'country', 'JOIN CUSTOMERS C ON C.CUST_ID = S.CUST_ID JOIN COUNTRIES N ON N.COUNTRY_ID = C.COUNTRY_ID');
INSERT INTO POC_AI_JOIN (DATASET_KEY, JOIN_KEY, JOIN_SQL)
VALUES ('sales', 'currency', 'CROSS JOIN (SELECT setting_value AS currency_code FROM POC_SETTING WHERE setting_key = ''base_currency'') K');
INSERT INTO POC_AI_JOIN (DATASET_KEY, JOIN_KEY, JOIN_SQL)
VALUES ('sales', 'time', 'JOIN TIMES T ON T.TIME_ID = S.TIME_ID');

-- POC_AI_OPERATOR · 허용 비교 연산자와 인자 수·자료형 (11행)
INSERT INTO POC_AI_OPERATOR (OPERATOR_KEY, SQL_TOKEN, ARITY, DATA_TYPES)
VALUES ('<', '<', 1, 'NUMBER,TEXT,DATE');
INSERT INTO POC_AI_OPERATOR (OPERATOR_KEY, SQL_TOKEN, ARITY, DATA_TYPES)
VALUES ('<=', '<=', 1, 'NUMBER,TEXT,DATE');
INSERT INTO POC_AI_OPERATOR (OPERATOR_KEY, SQL_TOKEN, ARITY, DATA_TYPES)
VALUES ('<>', '<>', 1, 'NUMBER,TEXT,DATE');
INSERT INTO POC_AI_OPERATOR (OPERATOR_KEY, SQL_TOKEN, ARITY, DATA_TYPES)
VALUES ('=', '=', 1, 'NUMBER,TEXT,DATE');
INSERT INTO POC_AI_OPERATOR (OPERATOR_KEY, SQL_TOKEN, ARITY, DATA_TYPES)
VALUES ('>', '>', 1, 'NUMBER,TEXT,DATE');
INSERT INTO POC_AI_OPERATOR (OPERATOR_KEY, SQL_TOKEN, ARITY, DATA_TYPES)
VALUES ('>=', '>=', 1, 'NUMBER,TEXT,DATE');
INSERT INTO POC_AI_OPERATOR (OPERATOR_KEY, SQL_TOKEN, ARITY, DATA_TYPES)
VALUES ('BETWEEN', 'BETWEEN', 2, 'NUMBER,TEXT,DATE');
INSERT INTO POC_AI_OPERATOR (OPERATOR_KEY, SQL_TOKEN, ARITY, DATA_TYPES)
VALUES ('IN', 'IN', -1, 'NUMBER,TEXT,DATE');
INSERT INTO POC_AI_OPERATOR (OPERATOR_KEY, SQL_TOKEN, ARITY, DATA_TYPES)
VALUES ('IS NOT NULL', 'IS NOT NULL', 0, 'NUMBER,TEXT,DATE');
INSERT INTO POC_AI_OPERATOR (OPERATOR_KEY, SQL_TOKEN, ARITY, DATA_TYPES)
VALUES ('IS NULL', 'IS NULL', 0, 'NUMBER,TEXT,DATE');
INSERT INTO POC_AI_OPERATOR (OPERATOR_KEY, SQL_TOKEN, ARITY, DATA_TYPES)
VALUES ('LIKE', 'LIKE', 1, 'TEXT');

-- POC_AI_AGGREGATE · 허용 집계 함수와 표시용 접두어 (5행)
INSERT INTO POC_AI_AGGREGATE (AGGREGATE_KEY, SQL_TEMPLATE, LABEL_PREFIX)
VALUES ('AVG', 'AVG({expr})', '평균 ');
INSERT INTO POC_AI_AGGREGATE (AGGREGATE_KEY, SQL_TEMPLATE, LABEL_PREFIX)
VALUES ('COUNT_DISTINCT', 'COUNT(DISTINCT {expr})', '고유 개수 ');
INSERT INTO POC_AI_AGGREGATE (AGGREGATE_KEY, SQL_TEMPLATE, LABEL_PREFIX)
VALUES ('MAX', 'MAX({expr})', '최대 ');
INSERT INTO POC_AI_AGGREGATE (AGGREGATE_KEY, SQL_TEMPLATE, LABEL_PREFIX)
VALUES ('MIN', 'MIN({expr})', '최소 ');
INSERT INTO POC_AI_AGGREGATE (AGGREGATE_KEY, SQL_TEMPLATE, LABEL_PREFIX)
VALUES ('SUM', 'SUM({expr})', NULL);

-- POC_AI_POLICY · 행 수·후보 수·유사도·계획 재시도 정책 (9행)
INSERT INTO POC_AI_POLICY (POLICY_KEY, NUMBER_VALUE)
VALUES ('candidate_rows', 5);
INSERT INTO POC_AI_POLICY (POLICY_KEY, NUMBER_VALUE)
VALUES ('default_rows', 20);
INSERT INTO POC_AI_POLICY (POLICY_KEY, NUMBER_VALUE)
VALUES ('match_min_gap', 10);
INSERT INTO POC_AI_POLICY (POLICY_KEY, NUMBER_VALUE)
VALUES ('match_min_length', 6);
INSERT INTO POC_AI_POLICY (POLICY_KEY, NUMBER_VALUE)
VALUES ('match_min_score', 90);
INSERT INTO POC_AI_POLICY (POLICY_KEY, NUMBER_VALUE)
VALUES ('max_entity_attempts', 2);
INSERT INTO POC_AI_POLICY (POLICY_KEY, NUMBER_VALUE)
VALUES ('max_plan_attempts', 2);
INSERT INTO POC_AI_POLICY (POLICY_KEY, NUMBER_VALUE)
VALUES ('max_rows', 100);
INSERT INTO POC_AI_POLICY (POLICY_KEY, NUMBER_VALUE)
VALUES ('report_rows', 10);

-- POC_SETTING · POC 환경과 기준 통화 가정 (3행)
INSERT INTO POC_SETTING (SETTING_KEY, SETTING_VALUE, DESCRIPTION)
VALUES ('base_currency', 'USD', '원본 SH에 통화 컬럼이 없어 POC 범위에만 적용한 기준 통화 가정');
INSERT INTO POC_SETTING (SETTING_KEY, SETTING_VALUE, DESCRIPTION)
VALUES ('currency_note', '원본 SH에 통화 컬럼이 없어 POC에서 부여한 가정이며 환율 변환을 하지 않음', '답변에 표시할 통화 가정');
INSERT INTO POC_SETTING (SETTING_KEY, SETTING_VALUE, DESCRIPTION)
VALUES ('profile_name', 'POC_AI_PROFILE', 'Agent와 내부 모델 호출이 사용하는 프로파일');

-- POC_PROMPT · 모델에 전달하는 계획 생성 지시 메타데이터 (1행)
INSERT INTO POC_PROMPT (PROMPT_KEY, PROMPT_TEXT, DESCRIPTION)
VALUES ('PLAN', 'Return ONE JSON object only, no SQL, no markdown. You are a Korean business question planner.' || CHR(10) ||
          'Use only dataset and field keys in CATALOG. Preserve ALL requested filters, grouping, aggregation, sort and top-N.' || CHR(10) ||
          'Schema: {"status":"READY","clarification":null,"dataset":"catalog dataset key","product_term":null,"select":[{"field":"key","aggregate":null}],"filters":[],"group_by":[],"having":[],"order_by":[],"limit":20}.' || CHR(10) ||
          'Select item: field, aggregate (null or an allowed aggregate).' || CHR(10) ||
          'Filter item: {"field":"key","operator":"= or <> or > or >= or < or <= or BETWEEN or IN or LIKE or IS NULL or IS NOT NULL","value":scalar or array}.' || CHR(10) ||
          'HAVING item also includes aggregate. Aggregate measure conditions belong in HAVING, other conditions in filters (WHERE).' || CHR(10) ||
          'Order item: {"field":"selected key","aggregate":null or same selected aggregate,"direction":"ASC or DESC"}.' || CHR(10) ||
          'All filters are AND. group_by contains field key strings, not objects. Every selected non-aggregate field must be grouped when aggregating.' || CHR(10) ||
          'Copy product_term from the original question exactly, without particles or translation. Use null for all-products questions.' || CHR(10) ||
          'Use product_term for product identity; other filters should express business constraints. Dictionary-managed equality filters are resolved to actual product IDs by the compiler. Never invent a product ID or use a null placeholder.' || CHR(10) ||
          'Use products for product list/price/category/product count; use sales for revenue/quantity. Revenue and quantity require aggregation.' || CHR(10) ||
          'Select only explicitly requested output fields. For ANY grouped report select exactly the requested group_by dimensions and requested aggregate measures. Never add product_id, product_name or list_price merely because products or product categories are mentioned. Do not change the requested grouping granularity. For monthly revenue select month and SUM(revenue), group by month.' || CHR(10) ||
          'Year filters use field year with a JSON number, dates use YYYY-MM-DD strings. Numeric thresholds and limit must be JSON numbers.' || CHR(10) ||
          'Top-N must include requested sorting. Use STANDARD_BINDINGS as authoritative dictionary evidence for gender, country, category and currency filters. Preserve the original comparison operator. Never invent a raw value.' || CHR(10) ||
          'If ambiguous business meaning, OR conditions, unsupported field/calculation or missing essential information prevents a faithful plan, return {"status":"NEEDS_CLARIFICATION","clarification":"short Korean clarification question"}.' || CHR(10) ||
          'CATALOG:' || CHR(10) ||
          'QUESTION_HINTS maps alternative business terms to field/aggregate/operator keys. STANDARD_BINDINGS provides canonical DB values. Every mentioned non-product standard value must be represented in the appropriate filter. Gender/country requires the sales dataset. For grouping use the exact dimension keys from CATALOG. Currency is a POC scope assumption, not FX conversion.' || CHR(10) ||
          'CATALOG:' || CHR(10), '구조화 계획 생성 지시와 표준화 근거 사용 규칙');

COMMIT;
