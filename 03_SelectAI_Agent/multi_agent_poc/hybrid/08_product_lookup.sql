-- ==========================================================
-- 상품 표준명, 동의어와 판매 이력 연결 점검
-- 기존 상품 사전을 읽기만 한다. Team을 실행하거나 데이터를 추가하지 않는다.
-- ==========================================================
SET SQLBLANKLINES ON
SET LONG 100000
SET PAGESIZE 100

-- 1. 한글 별칭이 연결된 상품 수와 한글 표현 수를 확인한다.
SELECT COUNT(DISTINCT a.value_key) AS products_with_korean_terms,
       COUNT(*) AS korean_terms
  FROM poc_std_alias a
 WHERE a.domain_key = 'product' AND a.language = 'KO';

-- 2. 같은 상품의 표준명과 동의어가 가리키는 실제 ID와 정가를 비교한다.
SELECT p.prod_id, p.prod_name, p.prod_list_price, v.ko_name, a.alias_text,
       CASE WHEN a.alias_text = v.ko_name THEN 'STANDARD' ELSE 'SYNONYM' END AS term_type
  FROM poc_std_alias a
  JOIN poc_std_value v ON v.domain_key = a.domain_key AND v.value_key = a.value_key
  JOIN products p ON TO_CHAR(p.prod_id) = v.value_key
 WHERE a.domain_key = 'product' AND a.language = 'KO'
   AND p.prod_id IN (41,129)
 ORDER BY p.prod_id, term_type;

-- 3. 동명이거나 등록되지 않은 상품은 ID를 임의로 확정하지 않는다.
-- 전체 후보 수와 이번에 표시한 후보 수가 다를 수 있다.
WITH terms AS (
  SELECT column_value AS term
    FROM TABLE(SYS.ODCIVARCHAR2LIST('프로 메이플 배트','프로 단풍나무 야구방망이',
                '남아공 크리켓 팀 유니폼','Team shirt','존재하지않는테스트상품XYZ'))
)
SELECT t.term, r.status, r.match_count, r.returned_count, r.truncated,
       CASE WHEN r.status = 'MATCH' THEN r.first_id END AS confirmed_id
  FROM terms t,
       JSON_TABLE(POC_PRODUCT_RESOLVE(t.term), '$' COLUMNS (
         status         VARCHAR2(30) PATH '$.status',
         match_count    NUMBER PATH '$.match_count',
         returned_count NUMBER PATH '$.returned_count',
         truncated      VARCHAR2(5) PATH '$.truncated',
         first_id       NUMBER PATH '$.matches[0].prod_id'
       )) r
 ORDER BY t.term;

-- 4. 상위 Task의 검색 결과와 독립적으로 정답을 계산한다.
-- 별칭을 판매 행에 조인하지 않는다. 상품 ID 한 개당 판매 행을 한 번씩 더한다.
SELECT COUNT(*) AS sales_rows, SUM(s.amount_sold) AS revenue
  FROM sales s
  JOIN customers c ON c.cust_id = s.cust_id
  JOIN countries n ON n.country_id = c.country_id
 WHERE s.prod_id = 129
   AND s.time_id >= DATE '2021-01-01' AND s.time_id < DATE '2022-01-01'
   AND n.country_name = 'United States of America'
   AND c.cust_gender = 'F';

-- 5. 같은 영문명을 쓰는 여섯 상품 중 동의어가 가리킨 상품을 확인한다.
SELECT prod_id, prod_name, prod_list_price FROM products WHERE prod_id = 41;
