'use strict';
// 전용 실습 연결을 사용한다. 명령 인자로 임의 SQL이나 자연어를 받지 않는다.
const db = require('oracledb');
const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const { contracts } = require('./contracts.cjs');
const { dictionary } = require('./product-lookup.cjs');
const { check, inspect, negativeChecks } = require('./evidence.cjs');
const sha = s => createHash('sha256').update(s, 'utf8').digest('hex').toUpperCase();
const sales = `SELECT SUM(s.amount_sold) revenue_sum FROM sales s
  JOIN products p ON p.prod_id = s.prod_id
  JOIN customers c ON c.cust_id = s.cust_id
  JOIN countries n ON n.country_id = c.country_id
 WHERE c.cust_gender = 'F' AND n.country_name = 'United States of America'
   AND p.prod_category = 'Baseball'`;
const product = 'SELECT prod_id, prod_name, prod_list_price FROM products WHERE prod_id = 129';
// 상품 사전과 조인하지 않고 원천의 상품 ID로 기준값을 구한다.
const batSales = `SELECT SUM(s.amount_sold) AS revenue FROM sales s
  JOIN customers c ON c.cust_id = s.cust_id
  JOIN countries n ON n.country_id = c.country_id
 WHERE s.prod_id = 129 AND s.time_id >= DATE '2021-01-01' AND s.time_id < DATE '2022-01-01'
   AND n.country_name = 'United States of America' AND c.cust_gender = 'F'`;
// 기준 SQL의 열과 기간은 이 파일의 고정 시험만 사용한다.
const rankSQL = (column, year) => `SELECT p.prod_id, p.prod_name, SUM(s.${column}) AS metric_value
  FROM sales s JOIN products p ON p.prod_id=s.prod_id
 WHERE s.time_id>=DATE '${year}-01-01' AND s.time_id<DATE '${year+1}-01-01'
 GROUP BY p.prod_id,p.prod_name ORDER BY metric_value DESC,p.prod_id FETCH FIRST 5 ROWS ONLY`;
const cases = {
  synonym: ['2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은?', batSales, null, 129],
  standard: ['2021년에 미국 여성 고객이 구매한 프로 메이플 배트의 총매출액은?', batSales, null, 129],
  shirt: ['남아공 크리켓 팀 유니폼의 상품 ID와 영문 상품명과 정가를 보여줘.',
    'SELECT prod_id, prod_name, prod_list_price FROM products WHERE prod_id = 41', null, 41],
  quantity: ['2021년에 가장 많이 판매된 상품 5개는?',rankSQL('quantity_sold',2021),{column:'QUANTITY_SOLD',year:2021}],
  revenue: ['2021년 매출액 상위 상품 5개는?',rankSQL('amount_sold',2021),{column:'AMOUNT_SOLD',year:2021}],
  empty: ['2001년에 가장 많이 판매된 상품 5개는?',rankSQL('quantity_sold',2001),{column:'QUANTITY_SOLD',year:2001}],
  sales: ['전체 기간에 미국 여성 고객이 구매한 야구용품의 매출액 합계는?', sales],
  variant: ['전체 기간 미국 여자 고객이 구매한 야구용품의 매상 총액은?', sales],
  purchase: ['야구용품을 구매한 미국 여성 고객의 총 구매금액은?', sales],
  product: ['상품번호 129에 해당하는 상품 ID, 상품명, 정가를 조회해줘.', product],
  repeat: ['미국 여성 고객의 야구용품 매출액 합계를 전체 기간으로 조회해줘.', sales]
};
const questions = [
  '미국 여성 고객의 야구용품 매출액 합계를 알려줘.',
  '미국 여자 고객의 야구용품 매상 총액은?',
  'USA 여성 고객의 Baseball 매출 합계는?',
  cases.purchase[0], '미국 여성 야구용품 총매출'
];
// 조직별 표현 차이를 질문에만 반영한다. SHOWSQL 시험과 같은 다섯 문장을 사용한다.
const expressions = ['A01', 'B', 'C', 'D', 'E'];
for (const [i, id] of expressions.entries()) cases[id] = [questions[i], sales];
async function session(fn) {
  const { POC_USER: user, POC_PASSWORD: password, POC_CONNECT_STRING: connectString } = process.env;
  assert.ok(user && password && connectString, 'Set POC_USER, POC_PASSWORD and POC_CONNECT_STRING');
  const c = await db.getConnection({ user, password, connectString });
  try {
    c.callTimeout = 660000;
    const rows = async (sql, b = {}) => (await c.execute(sql, b)).rows;
    const scalar = async (sql, b) => Object.values((await rows(sql, b))[0])[0];
    return await fn(c, rows, scalar);
  } finally {
    await c.close();
  }
}
// 새 대화 하나를 한 시험에 연결한다. 기준 SQL을 실행 전후에 별도로 확인한다.
async function teamRun(id) {
  const [question, ref, ranking, resolvedProductId] = cases[id];
  return session(async (c, rows, scalar) => {
    const reference = await rows(ref);
    const cid = await scalar(`SELECT DBMS_CLOUD_AI.CREATE_CONVERSATION(
      attributes=>'{"title":"H3 SELECT AI AGENT regression","conversation_length":30}') FROM dual`);
    const team = 'POC_H3_CHAIN_TEAM';
    await c.execute(`BEGIN
      DBMS_CLOUD_AI.SET_PROFILE('POC_N3_AGENT_PROFILE');
      DBMS_CLOUD_AI.SET_CONVERSATION_ID(:cid);
      DBMS_CLOUD_AI_AGENT.SET_TEAM(team_name=>:t,params=>JSON_OBJECT('conversation_id' VALUE :cid));
    END;`, { cid, t: team });
    const start = Date.now();
    const responseRows = await rows('SELECT AI AGENT ' + question);
    const elapsedMs = Date.now() - start;
    const teamHistory = await rows(`SELECT team_exec_id,team_name,state,start_date,end_date
      FROM user_ai_agent_team_history WHERE conversation_id=:cid AND team_name=:t`, { cid, t: team });
    assert.equal(teamHistory.length, 1, 'Fresh Team execution not confirmed');
    const key = { n: teamHistory[0].TEAM_EXEC_ID };
    const history = await rows('SELECT * FROM user_ai_agent_task_history WHERE team_exec_id=:n ORDER BY task_order', key);
    const toolHistory = await rows('SELECT * FROM user_ai_agent_tool_history WHERE team_exec_id=:n ORDER BY invocation_id', key);
    const referenceAfter = await rows(ref);
    const record = { question, reference, referenceAfter, elapsedMs, teamHistory, history, toolHistory, responseRows };
    if (expressions.includes(id)) record.expressionId = id;
    if (ranking || resolvedProductId || record.expressionId) {
      record.ranking = ranking;
      record.resolvedProductId = resolvedProductId;
      const profile = id === 'shirt' ? 'POC_N3_PRODUCT_PROFILE' : 'POC_N3_SALES_PROFILE';
      record.prompts = await rows(`SELECT prompt,prompt_response FROM user_cloud_ai_conversation_prompts
        WHERE conversation_id=:cid AND prompt_action='RUNSQL' AND profile_name=:profile`,{cid,profile});
    }
    if (record.expressionId) {
      const result = inspect(record);
      if (!result.pass) return result;
      return { ...result, offlineResponseChecks: negativeChecks(record) };
    }
    return { ...check(record), offlineResponseChecks: negativeChecks(record) };
  });
}
// SHOWSQL로 생성한 SQL을 출력한다. 생성문 실행은 별도 검토 후에만 한다.
async function show(id, question) {
  return session(async (c, rows, scalar) => {
    const call = async (fn, v) => JSON.parse(await scalar('SELECT POC_H3_CTX.' + fn + '(:v) FROM dual', { v }));
    const ctx = await call('standardize', question);
    assert.equal(ctx.status, 'READY');
    const exec = await call('execute_sql', 'SHOWSQL');
    assert.equal(exec.status, 'NATIVE_SQL_OBSERVED');
    const r = await call('review_observation', question);
    assert.equal(r.status, 'OBSERVED_NATIVE_SQL_RESULT');
    assert.equal(r.action, 'SHOWSQL');
    assert.equal(r.sql_observation_id, exec.sql_observation_id);
    assert.equal(r.context_receipt.context_id, ctx.context_id);
    assert.equal(sha(r.native_output_json), exec.native_result_sha256);
    const q = r.native_sql_input.QUERY;
    const guide = JSON.parse(q.slice(q.indexOf('\n') + 1));
    assert.equal(guide.original_question, question);
    const expected = {country:'United States of America', gender:'F', category:'Baseball'};
    assert.deepEqual(Object.fromEntries(ctx.bindings.map(x => [x.field, x.db_value])), expected);
    assert.deepEqual(Object.fromEntries(guide.canonical_values.map(x => [x.field, x.value])), expected);
    assert.deepEqual([...new Set(guide.question_hints.map(x => x.target))].sort(), ['SUM', 'revenue']);
    const sql = JSON.parse(r.native_output_json).result;
    assert.equal(sql, r.answer_text);
    assert.match(sql.trim(), /^SELECT\s/i);
    return { id, question, querySha256: sha(q), sql, sqlSha256: sha(sql) };
  });
}
async function main(args) {
  db.outFormat = db.OUT_FORMAT_OBJECT;
  db.fetchAsString = [db.CLOB];
  const print = x => console.log(JSON.stringify(x));
  if (args.length === 1 && args[0] === 'dictionary') {
    print(await session(c => dictionary(c)));
  } else if (args.length === 1 && args[0] === 'contracts') {
    const results = await session(c => contracts(c));
    print(results);
    assert.ok(results.length && results.every(x => x.pass));
  } else if (args.length === 1 && args[0] === 'expressions') {
    // 질문마다 세션과 대화를 새로 연다. 검증 실패는 모두 기록하고 마지막에 실패를 반환한다.
    const answers = new Set();
    const failed = [];
    for (const id of expressions) {
      try {
        const result = await teamRun(id);
        print(result);
        if (!result.pass) failed.push(id);
        answers.add(result.answer);
      } catch (err) {
        if (err.code !== 'ERR_ASSERTION') throw err;
        failed.push(id);
        print({ id, question: cases[id][0], pass: false, reason: err.message.split('\n')[0] });
      }
    }
    assert.equal(failed.length, 0, 'Review Team, Task, Tool and SQL history for ' + failed.join(', '));
    assert.equal(answers.size, 1, 'Different totals across equivalent questions');
  } else if (args.length === 1 && args[0] === 'show') {
    const hashes = new Set();
    for (let i = 0; i < 10; i++) {
      const result = await show('A' + String(i + 1).padStart(2,'0'), questions[0]);
      hashes.add(result.sqlSha256);
      print(result);
    }
    for (let i = 1; i < questions.length; i++) print(await show('ABCDE'[i], questions[i]));
    assert.equal(hashes.size, 1, 'Same question produced different SQL text');
  } else {
    assert.ok(args.length && args.every(id => Object.hasOwn(cases, id)),
      'Usage: node run.cjs dictionary | contracts | show | expressions | sales [variant purchase product repeat quantity revenue empty synonym standard shirt A01 B C D E]');
    for (const id of args) {
      const result = await teamRun(id);
      print(result);
      assert.ok(result.pass, 'Review Tool calls for ' + id);
    }
  }
}
if (require.main === module) main(process.argv.slice(2)).catch(e => {
  console.error(e.code || e.name, e.code === 'ERR_ASSERTION' ? e.message : 'Check LAB session and execution history');
  process.exitCode = 1;
});
module.exports = { main, questions, cases, show, teamRun };
