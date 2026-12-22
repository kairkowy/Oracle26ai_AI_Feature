-- PRODUCTS 소유자로 실행한다. 두 Annotation의 기존 값을 먼저 확인하고 별도로 저장한다.
-- 이 파일은 이름이 같은 두 값을 덮어쓴다. DDL이므로 별도 세션에서 실행한다.
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF

-- 상품군과 하위 분류를 구분한다. 아래 다섯 값은 SH 실습 데이터의 전체 상품군이다.
-- 데이터셋이 다르면 먼저 SELECT DISTINCT prod_category FROM products로 실제 값을 확인한다.
ALTER TABLE PRODUCTS ANNOTATIONS (ADD OR REPLACE AI_TERM_SEARCH '상품 기준정보. category(상품군)는 PRODUCTS.PROD_CATEGORY이다. PROD_CATEGORY의 값은 Baseball, Cricket, Golf, Soccer / Football, Tennis이다. subcategory(하위 분류)는 PRODUCTS.PROD_SUBCATEGORY이다. 기본키는 PROD_ID이며 SALES.PROD_ID와 연결한다. 한글 상품명과 동의어는 표준화 단계에서 처리한다. 특정 상품이 확정된 경우에만 전달받은 PROD_ID로 조회한다. 동의어 행을 판매 이력에 조인하지 않는다.');

-- 같은 영문명을 공유하는 상품을 이름으로 합치지 않는다.
ALTER TABLE PRODUCTS MODIFY PROD_NAME ANNOTATIONS (ADD OR REPLACE AI_TERM_LOOKUP 'PROD_NAME은 영문 상품명이다. 저장된 대소문자를 그대로 표시한다. 같은 영문명을 가진 상품이 여러 개일 수 있으므로 상품 식별과 조인에는 PROD_ID를 사용한다. 한글명이나 동의어를 영문명으로 임의 번역하지 않는다.');

-- 실제 DB에 등록된 테이블과 열의 설명을 확인한다.
SELECT object_name, column_name, annotation_name, annotation_value
  FROM user_annotations_usage
 WHERE object_name = 'PRODUCTS'
   AND ((column_name IS NULL AND annotation_name = 'AI_TERM_SEARCH')
     OR (column_name = 'PROD_NAME' AND annotation_name = 'AI_TERM_LOOKUP'))
 ORDER BY annotation_name DESC;
