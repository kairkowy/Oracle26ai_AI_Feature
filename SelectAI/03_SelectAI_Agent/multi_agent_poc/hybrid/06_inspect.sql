-- ==========================================================
-- 9. 실행 이력과 기준 SQL 확인
-- 06_inspect.sql
-- ==========================================================

-- Oracle이 제공하는 실행 이력으로 실제 위임·도구·action·표준화 전달을 확인한다.
-- 자체 요청/승인 테이블이나 Gate의 성공 문자열을 검증 근거로 사용하지 않는다.
-- 위아래 세부 이력은 같은 Team 실행 ID를 사용한다. 동시 실행 시 원하는 ID를 직접 지정한다.
SET LONG 200000
SET LONGCHUNKSIZE 200000

SELECT team_exec_id, team_name, conversation_id, state, start_date, end_date
  FROM user_ai_agent_team_history
 WHERE team_name = 'POC_H3_CHAIN_TEAM'
     AND conversation_id = DBMS_CLOUD_AI.GET_CONVERSATION_ID()
 ORDER BY start_date DESC
 FETCH FIRST 20 ROWS ONLY;

-- 기본값은 현재 대화의 최신 H3 실행이다. 사용자와 질문이 일치하는지 확인한다.
VARIABLE team_exec_id VARCHAR2(128)
BEGIN
  :team_exec_id := NULL;
  SELECT team_exec_id INTO :team_exec_id
    FROM user_ai_agent_team_history
   WHERE team_name = 'POC_H3_CHAIN_TEAM'
     AND conversation_id = DBMS_CLOUD_AI.GET_CONVERSATION_ID()
   ORDER BY start_date DESC, team_exec_id DESC
   FETCH FIRST 1 ROW ONLY;
EXCEPTION
  WHEN NO_DATA_FOUND THEN
    :team_exec_id := NULL;
    RAISE_APPLICATION_ERROR(-20504, 'No H3 execution for the current conversation.');
END;
/
-- 특정 실행을 확인하려면 다음 EXEC의 주석을 풀고 실제 ID를 지정한다.
-- EXEC :team_exec_id := '<Team 실행 ID>';
PRINT team_exec_id

SELECT task_order, agent_name, task_name, state, input, result
  FROM user_ai_agent_task_history
 WHERE team_exec_id = :team_exec_id
 ORDER BY task_order;

SELECT invocation_id, agent_name, task_name, tool_name, input, output, tool_output
  FROM user_ai_agent_tool_history
 WHERE team_exec_id = :team_exec_id
 ORDER BY invocation_id;

-- STANDARD_TOOL 또는 CONFIRM_TOOL의 문맥 ID, 버전과 해시를 확인한다.
-- 같은 실행의 REVIEW_TOOL 출력에서 원문과 확정값이 QUERY에 반영됐는지 확인한다.
-- EXECUTE_TOOL의 실행 확인값과 REVIEW_TOOL의 native_sql_input/native_output_json을 대조한다.
-- 내부 RUN_TOOL 호출은 별도 SQL Tool 이력 행으로 기록되지 않을 수 있다.
-- 실제 ACTION과 자연어 QUERY, 확정값, 원시 결과 SHA-256을 확인한다.
-- 읽기에 성공했다는 사실만으로 SQL에 반영됐다고 판단하지 않는다.

-- 선택한 실행에서 필수 Tool의 호출과 검토 결과를 확인한다.
-- MATCH는 검토 Task의 결과와 Tool 표시값이 일치했다는 뜻이다.
-- SQL 의미와 최종 클라이언트 응답은 별도 기준 SQL 및 실행 시험에서 대조한다.
WITH calls AS (
  SELECT task_order, tool_name,
         JSON_VALUE(COALESCE(tool_output, output), '$.result'
                    RETURNING CLOB NULL ON ERROR) AS payload
    FROM user_ai_agent_tool_history
   WHERE team_exec_id = :team_exec_id
),
counts AS (
  SELECT COUNT(CASE WHEN task_order = 0 AND tool_name = 'POC_H3_STANDARD_TOOL' THEN 1 END) AS std_calls,
         COUNT(CASE WHEN task_order = 1 AND tool_name = 'POC_H3_EXECUTE_TOOL' THEN 1 END) AS sql_calls,
         COUNT(CASE WHEN task_order = 2 AND tool_name = 'POC_H3_REVIEW_TOOL' THEN 1 END) AS rev_calls
    FROM calls
),
checked AS (
  SELECT JSON_VALUE(c.payload, '$.status') AS review_status,
         JSON_VALUE(c.payload, '$.answer_text' RETURNING CLOB NULL ON ERROR) AS answer_text,
         t.result AS task_result
    FROM calls c
    JOIN user_ai_agent_task_history t
      ON t.team_exec_id = :team_exec_id AND t.task_order = c.task_order
   WHERE c.task_order = 2
     AND c.tool_name = 'POC_H3_REVIEW_TOOL'
     AND t.task_name = 'POC_H3_REVIEW_TASK'
     AND t.state = 'SUCCEEDED'
)
SELECT n.std_calls, n.sql_calls, n.rev_calls,
       CASE
         WHEN n.std_calls <> 1 OR n.sql_calls <> 1 OR n.rev_calls <> 1 THEN 'CHECK_TOOL_CALLS'
         WHEN EXISTS (
           SELECT 1 FROM checked r
            WHERE r.review_status = 'OBSERVED_NATIVE_SQL_RESULT'
              AND DBMS_LOB.COMPARE(r.answer_text, TRIM(r.task_result)) = 0
         ) THEN 'MATCH'
         ELSE 'CHECK_REVIEW'
       END AS review_check
  FROM counts n;

-- 선택한 실행에서 검토한 지표와 SQL 해시, 실패 시 오류 코드를 확인한다.
-- METRIC_CHECK는 단일 지표 검토가 적용된 RUNSQL에서만 MATCH로 표시된다.
WITH reviewed AS (
  SELECT JSON_VALUE(COALESCE(tool_output,output), '$.result' RETURNING CLOB) AS payload
    FROM user_ai_agent_tool_history
   WHERE team_exec_id = :team_exec_id AND tool_name = 'POC_H3_REVIEW_TOOL'
)
SELECT JSON_VALUE(payload,'$.status') AS review_status,
       JSON_VALUE(payload,'$.metric_check') AS metric_check,
       JSON_VALUE(payload,'$.sql_sha256') AS sql_sha256,
       JSON_VALUE(payload,'$.error_code') AS error_code,
       JSON_VALUE(payload,'$.native_sql_input.QUERY' RETURNING CLOB) AS query_text
  FROM reviewed;

-- 현재 대화의 실행 구간에 기록된 SQL과 입력을 함께 살펴본다.
SELECT p.created, p.prompt, p.prompt_response
  FROM user_cloud_ai_conversation_prompts p
  JOIN user_ai_agent_team_history h ON h.conversation_id = p.conversation_id
 WHERE h.team_exec_id = :team_exec_id AND p.prompt_action = 'RUNSQL'
   AND p.created BETWEEN h.start_date AND h.end_date
 ORDER BY p.created;

-- 모델 응답과 독립적인 상품·판매 기준 SQL.
SELECT prod_id, prod_name, prod_list_price
  FROM products
 WHERE prod_id = 129;

SELECT SUM(s.amount_sold) revenue_sum
  FROM sales s
  JOIN products p ON p.prod_id = s.prod_id
  JOIN customers c ON c.cust_id = s.cust_id
  JOIN countries n ON n.country_id = c.country_id
 WHERE c.cust_gender = 'F'
   AND n.country_name = 'United States of America'
   AND p.prod_category = 'Baseball';

-- 상품 이름이 같아도 ID가 다르면 별도 상품이다. 동률은 ID로 정렬한다.
SELECT p.prod_id, p.prod_name, SUM(s.quantity_sold) AS metric_value
  FROM sales s JOIN products p ON p.prod_id = s.prod_id
 WHERE s.time_id >= DATE '2021-01-01' AND s.time_id < DATE '2022-01-01'
 GROUP BY p.prod_id, p.prod_name
 ORDER BY metric_value DESC, p.prod_id
 FETCH FIRST 5 ROWS ONLY;
