-- ==========================================================
-- 판매 수량과 매출액을 구분하는 사전 표현 추가
-- 기존 키와 고객의 뜻을 보존한다. 별도 설치 세션에서 실행한다.
-- ==========================================================
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF
SET SQLBLANKLINES ON
DECLARE
  PROCEDURE add_field(phrase VARCHAR2, metric VARCHAR2, meaning VARCHAR2) IS
    n NUMBER;
    correct NUMBER;
  BEGIN
    -- POC_STANDARD의 공백 및 문장 부호 처리와 같은 방식으로 비교한다.
    SELECT COUNT(*), COUNT(CASE WHEN target_key = metric AND match_mode = 'PHRASE' THEN 1 END)
      INTO n, correct
      FROM poc_question_term
     WHERE term_kind = 'FIELD' AND language = 'KO'
       AND REGEXP_REPLACE(UPPER(term_text), '[[:space:][:punct:]]+', '') =
           REGEXP_REPLACE(UPPER(phrase), '[[:space:][:punct:]]+', '');
    IF n <> correct THEN
      RAISE_APPLICATION_ERROR(-20511, 'Conflicting dictionary entry: ' || phrase);
    ELSIF n = 0 THEN
      INSERT INTO poc_question_term
        (term_key, term_text, term_kind, target_key, language, match_mode, description)
      SELECT NVL(MAX(term_key), 0) + 1, phrase, 'FIELD', metric, 'KO', 'PHRASE', meaning
        FROM poc_question_term;
    END IF;
  END;
BEGIN
  -- 이 실습의 TERM_KEY는 숫자 기본 키다. 동시에 두 설치가 같은 번호를 잡지 않게 한다.
  LOCK TABLE poc_question_term IN EXCLUSIVE MODE NOWAIT;
  add_field('많이 판매된', 'quantity', '판매 수량의 합계로 순위를 구한다.');
  add_field('많이 팔린',   'quantity', '판매 수량의 합계로 순위를 구한다.');
  add_field('판매 개수',   'quantity', '판매 수량을 뜻한다.');
  add_field('판매 대금',   'revenue',  '판매 금액을 뜻한다.');
END;
/
COMMIT;
