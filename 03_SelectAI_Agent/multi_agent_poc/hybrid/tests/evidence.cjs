'use strict';
// SELECT AI AGENT로 실행한 한 건의 Team·Task·Tool 이력과 독립 기준 행을 검사한다.
// 상품, 전체 매출액, 판매 순위 질문에 각각 독립적인 기대 조건을 사용한다.
const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const sha = s => createHash('sha256').update(s, 'utf8').digest('hex').toUpperCase();
const parse = s => typeof s === 'string' ? JSON.parse(s) : s;
const steps = [
  ['STANDARD', 'STANDARD'], ['QUERY', 'EXECUTE'], ['REVIEW', 'REVIEW']
];
// 답변과 호출 횟수를 따로 기록한다. 추가 요청이 차단된 경우에도 전체 시험은 실패다.
function inspect(out) {
  assert.ok(!out.error, 'Client execution failed');
  assert.equal(out.teamHistory?.length, 1, 'Expected one new Team run in this conversation');
  const team = out.teamHistory[0];
  assert.equal(team.TEAM_NAME, 'POC_H3_CHAIN_TEAM');
  assert.ok(team.TEAM_EXEC_ID && team.STATE === 'SUCCEEDED' && team.START_DATE && team.END_DATE);
  assert.equal(out.history.length, 3, 'Three completed tasks required');
  const blocked = [];
  const calls = steps.map(([role, tool], order) => {
    const task = out.history[order];
    const agent = 'POC_H3_' + role;
    assert.equal(task.TEAM_EXEC_ID, team.TEAM_EXEC_ID);
    assert.equal(task.AGENT_NAME, agent);
    assert.equal(task.TASK_NAME, agent + '_TASK');
    assert.equal(task.TASK_ORDER, order);
    assert.ok(task.STATE === 'SUCCEEDED' && task.START_DATE && task.END_DATE, agent);
    const rows = out.toolHistory.filter(t => t.TOOL_NAME === 'POC_H3_' + tool + '_TOOL');
    assert.ok(rows.length, 'Missing call to '+tool);
    if (order === 1 && (out.expressionId || out.resolvedProductId)) {
      // 최초 RUNSQL 뒤에 들어온 다른 요청이 실제로 거부됐는지 원본 이력으로 확인한다.
      for (const extra of rows.slice(1)) {
        assert.equal(extra.TEAM_EXEC_ID, team.TEAM_EXEC_ID);
        assert.equal(extra.TASK_ORDER, order);
        assert.equal(extra.AGENT_NAME, agent);
        assert.equal(extra.TASK_NAME, task.TASK_NAME);
        assert.ok(extra.START_DATE && extra.END_DATE);
        assert.ok(extra.INVOCATION_ID > rows[0].INVOCATION_ID);
        const action = parse(extra.INPUT).P_ACTION;
        assert.ok(['SHOWSQL', 'EXPLAINSQL'].includes(action));
        const output = parse(extra.TOOL_OUTPUT || extra.OUTPUT);
        assert.equal(output.status, 'success');
        const error = parse(output.result);
        assert.equal(error.status, 'ERROR');
        assert.equal(error.error_code, 'SQL_ACTION_ALREADY_OBSERVED');
        blocked.push({ action, errorCode: error.error_code });
      }
    } else assert.equal(rows.length, 1, 'Expected one call to '+tool);
    const row = rows[0];
    assert.equal(row.TEAM_EXEC_ID, team.TEAM_EXEC_ID);
    assert.equal(row.TASK_ORDER, order);
    assert.equal(row.AGENT_NAME, agent);
    assert.equal(row.TASK_NAME, task.TASK_NAME);
    assert.ok(row.START_DATE && row.END_DATE);
    const input = parse(row.INPUT);
    if (order === 1) assert.equal(input.P_ACTION, 'RUNSQL');
    else {
      assert.equal(input.P_QUESTION, 'CURRENT', 'Tool must use current request');
      assert.equal(task.INPUT, out.question, 'Task input differs from original');
    }
    const result = parse(row.TOOL_OUTPUT || row.OUTPUT);
    assert.equal(result.status, 'success');
    return { id: row.INVOCATION_ID, value: parse(result.result) };
  });
  assert.equal(out.toolHistory.length, steps.length + blocked.length);
  assert.ok(out.toolHistory.every((t, i, rows) => !i || t.INVOCATION_ID > rows[i-1].INVOCATION_ID));
  assert.equal(out.toolHistory[0].INVOCATION_ID, calls[0].id);
  assert.equal(out.toolHistory.at(-1).INVOCATION_ID, calls[2].id);
  assert.ok(calls[0].id < calls[1].id && calls[1].id < calls[2].id);
  const [standard, exec, review] = calls.map(x => x.value);
  assert.equal(standard.status, 'READY');
  assert.equal(standard.needs_human, false);
  assert.match(standard.context_sha256, /^[A-F0-9]{64}$/);
  assert.equal(exec.status, 'NATIVE_SQL_OBSERVED');
  assert.equal(exec.context_id, standard.context_id);
  assert.equal(exec.revision, standard.revision);
  assert.equal(review.status, 'OBSERVED_NATIVE_SQL_RESULT');
  assert.equal(review.result_kind, out.ranking && !out.reference.length ? 'NO_ROWS' : 'ROWS');
  assert.deepEqual(review.context_receipt, standard, 'Saved context receipt changed');
  assert.ok(exec.sql_observation_id && exec.sql_observation_id === review.sql_observation_id);
  assert.equal(exec.native_result_sha256, sha(review.native_output_json));
  assert.equal(review.native_result_sha256, exec.native_result_sha256);
  const q = review.native_sql_input;
  const isProduct = !out.ranking && out.reference[0].PROD_ID !== undefined;
  const expectedTool = isProduct ? 'POC_H3_PRODUCT_SQL' : 'POC_H3_SALES_SQL';
  assert.ok([q.TOOL_NAME, exec.native_sql_tool, review.sql_tool].every(n => n === expectedTool));
  assert.ok([q.ACTION, exec.action, review.action].every(v => v === 'RUNSQL'));
  const guide = JSON.parse(q.QUERY.slice(q.QUERY.indexOf('\n') + 1));
  assert.equal(guide.original_question, out.question);
  assert.ok(q.QUERY.includes('Original request: ' + out.question + '\n'));
  const values = Object.fromEntries(guide.canonical_values.map(x => [x.field, x.value]));
  const targets = [...new Set(guide.question_hints.map(x => x.target))];
  if (out.ranking) {
    // 0행일 때도 잘못된 지표와 과거 이력을 허용하지 않는다.
    const {column,year}=out.ranking;
    const metric=column==='QUANTITY_SOLD'?'quantity':'revenue';
    assert.deepEqual(guide.metric_plan,{metric,column,aggregate:'SUM',group_by:'PROD_ID',
      direction:'DESC',top_n:5,tie_breaker:'PROD_ID ASC'});
    assert.equal(review.metric_check,'MATCH');
    assert.equal(out.prompts.length,1);
    const {PROMPT,PROMPT_RESPONSE:sql}=out.prompts[0];
    assert.equal(PROMPT,q.QUERY);
    assert.equal(sha(sql),review.sql_sha256);
    assert.match(sql,new RegExp('\\b'+year+'\\b'));
    const native=parse(review.native_output_json);
    assert.equal(native.status,'success');
    assert.deepEqual(out.referenceAfter,out.reference);
    assert.equal(out.responseRows.length,1);
    const answer=out.responseRows[0].RESPONSE.trim();
    if (!out.reference.length) {
      assert.match(native.result,/^\s*(No data found for the prompt[.]?|\[\s*\])\s*$/i);
      assert.equal(review.answer_text,'조회 조건에 해당하는 데이터가 없습니다. 요청하신 정보가 현재 허용된 조회 범위에 없을 수도 있습니다.');
      assert.equal(answer,review.answer_text);
    } else {
      const rows=parse(native.result);
      rows.sort((a,b)=>b.METRIC_VALUE-a.METRIC_VALUE||a.PROD_ID-b.PROD_ID);
      assert.deepEqual(rows,out.reference);
      for (const value of [review.answer_text,answer]) {
        assert.doesNotThrow(()=>JSON.parse(value),'Ranked answer must be valid JSON');
        assert.deepEqual(parse(value),out.reference);
      }
    }
    return {question:out.question,metricPlan:guide.metric_plan,sql,reference:out.reference,answer,pass:true};
  }
  // 아래 조건 검사는 정해진 시험 문장에만 적용한다. 생성 SQL은 다시 실행하지 않는다.
  if (out.resolvedProductId) {
    const id=out.resolvedProductId;
    assert.equal(guide.confirmed_product_id,id);
    assert.equal(guide.canonical_values.filter(x=>x.field==='product_id').length,1);
    assert.equal(values.product_id,id);
    assert.equal(out.prompts.length,1);
    const {PROMPT,PROMPT_RESPONSE:sql}=out.prompts[0];
    assert.equal(PROMPT,q.QUERY);
    const normalized=sql.replaceAll('"','').replace(/\s+/g,' ');
    assert.match(normalized,new RegExp('\\bPROD_ID\\s*=\\s*'+id+'\\b','i'));
    assert.doesNotMatch(normalized,/\bPROD_NAME\s*(=|LIKE|IN\s*\()/i);
    if (isProduct) assert.equal(out.reference[0].PROD_ID,id);
    else {
      assert.deepEqual(values,{product_id:id,country:'United States of America',gender:'F'});
      assert.equal(review.metric_check,'MATCH');
      assert.equal(review.sql_sha256,sha(sql));
      assert.match(normalized,/\b2021\b/);
      assert.match(normalized,/COUNTRY_NAME\s*=\s*'United States of America'/i);
      assert.match(normalized,/CUST_GENDER\s*=\s*'F'/i);
    }
  } else if (isProduct) assert.ok(guide.original_question.includes(String(out.reference[0].PROD_ID)));
  else {
    assert.deepEqual(values, { country: 'United States of America', gender: 'F', category: 'Baseball' });
    assert.ok(targets.includes('revenue') && targets.includes('SUM'));
    if (out.expressionId) {
      // 이 다섯 문장에 한해 상품군 전체의 매출 합계와 현재 대화의 RUNSQL 원문을 확인한다.
      assert.equal(out.prompts.length, 1);
      const {PROMPT, PROMPT_RESPONSE: sql} = out.prompts[0];
      assert.equal(PROMPT, q.QUERY);
      assert.equal(review.metric_check, 'MATCH');
      assert.equal(review.sql_sha256, sha(sql));
      const normalized = sql.replaceAll('"', '').replace(/\s+/g, ' ');
      assert.match(normalized, /\bSUM\s*\(\s*(?:\w+\.)?AMOUNT_SOLD\s*\)/i);
      assert.match(normalized, /\bPROD_CATEGORY\s*=\s*'Baseball'/i);
      assert.match(normalized, /\bCOUNTRY_NAME\s*=\s*'United States of America'/i);
      assert.match(normalized, /\bCUST_GENDER\s*=\s*'F'/i);
      assert.doesNotMatch(normalized, /\bPROD_ID\s*=\s*'?\d|\bGROUP BY\b|\b(?:POC_STD_\w+|DATA_STANDARD)\b/i);
    }
  }
  const native = parse(review.native_output_json);
  assert.equal(native.status, 'success');
  const rows = parse(native.result);
  assert.deepEqual(out.referenceAfter, out.reference);
  assert.equal(rows.length, 1);
  assert.equal(out.reference.length, 1);
  assert.deepEqual(Object.values(rows[0]), Object.values(out.reference[0]), 'Returned row differs');
  // 숫자 포함 여부로 통과시키지 않는다. PL/SQL 표시 문자열과 사용자 응답도 각각 확인한다.
  const expected = Object.values(out.reference[0]).join(' ');
  assert.equal(review.answer_text, expected, 'PL/SQL display differs');
  assert.equal(out.responseRows.length, 1);
  assert.equal(out.responseRows[0].RESPONSE.trim(), expected, 'Final answer differs');
  const expression = out.expressionId ?
    { id: out.expressionId, sql: out.prompts[0].PROMPT_RESPONSE, metricCheck: review.metric_check } : {};
  return { ...expression, question: out.question, elapsedMs: out.elapsedMs, taskCount: out.history.length,
    tools: out.toolHistory.map(t => t.TOOL_NAME), sqlTool: q.TOOL_NAME, action: q.ACTION,
    conditionValues: values, hintTargets: targets, querySha256: sha(q.QUERY),
    rawResultSha256: exec.native_result_sha256, reference: out.reference, observedRows: rows,
    display: review.answer_text, answer: out.responseRows[0].RESPONSE.trim(),
    answerMatches: true, singleToolCalls: !blocked.length, blocked, pass: !blocked.length };
}
function check(out) {
  const result = inspect(out);
  assert.ok(result.pass, 'Expected one call per Tool');
  return result;
}
// 성공한 실행을 복사한 다음 한 군데씩 바꾼다. DB 호출이나 저장된 이력 변경은 없다.
function negativeChecks(record) {
  assert.ok(check(record).pass);
  const results = [];
  function reject(name, mutate) {
    const r = structuredClone(record);
    mutate(r);
    assert.throws(() => check(r), { name: 'AssertionError' }, name);
    results.push({name, rejected:true});
  }
  function alterReview(r, modify) {
    const tool = r.toolHistory.find(t => t.TOOL_NAME === 'POC_H3_REVIEW_TOOL');
    const field = tool.TOOL_OUTPUT ? 'TOOL_OUTPUT' : 'OUTPUT';
    const data = parse(tool[field]);
    const obs = parse(data.result);
    modify(obs);
    data.result = JSON.stringify(obs);
    tool[field] = JSON.stringify(data);
  }
  reject('추가 통화 단위', r => {r.responseRows[0].RESPONSE += '원';});
  reject('근거 없는 금액', r => {r.responseRows[0].RESPONSE = '잘못된 금액';});
  reject('검토 Tool 누락', r => {r.toolHistory = r.toolHistory.filter(x => x.TOOL_NAME !== 'POC_H3_REVIEW_TOOL');});
  reject('새 Team 실행 이력 없음', r => {r.teamHistory = [];});
  reject('다른 실행의 Tool', r => {r.toolHistory.find(t => t.TOOL_NAME === 'POC_H3_EXECUTE_TOOL').TEAM_EXEC_ID = 'prior';});
  reject('Task의 원문 변경', r => {r.history[0].INPUT += '변경';});
  reject('SQL Tool의 자연어 요청 변경', r => alterReview(r, o => {
    o.native_sql_input.QUERY = o.native_sql_input.QUERY.replace('Original request: ', 'Original request: altered ');
  }));
  reject('원시 결과 변경', r => alterReview(r, o => {o.native_output_json += ' ';}));
  if (record.resolvedProductId) {
    reject('영문명으로 ID 대체',r=>alterReview(r,o=>{
      const q=o.native_sql_input, [text,payload]=q.QUERY.split('\n');
      const g=parse(payload);
      g.canonical_values.find(t=>t.field==='product_id').value='Team shirt';
      q.QUERY=text+'\n'+JSON.stringify(g);
      r.prompts[0].PROMPT=q.QUERY;
    }));
    reject('상품 ID 조건 변경',r=>{
      r.prompts[0].PROMPT_RESPONSE=r.prompts[0].PROMPT_RESPONSE.replace(/\bPROD_ID"?\s*=\s*\d+/i,'PROD_ID = 9999');
    });
  }
  if (record.ranking || record.expressionId) {
    reject('지표 확인값 누락',r=>alterReview(r,o=>{delete o.metric_check;}));
    reject('다른 SQL 이력',r=>{r.prompts[0].PROMPT_RESPONSE+=' ';});
  }
  if (record.expressionId) {
    // 집계식과 SQL 확인값이 일치해도 잘못된 분류 열을 쓰면 통과시키지 않는다.
    reject('상품군을 하위 분류로 대체',r=>{
      const prompt=r.prompts[0];
      prompt.PROMPT_RESPONSE=prompt.PROMPT_RESPONSE.replace(/\bPROD_CATEGORY\b/i,'PROD_SUBCATEGORY');
      alterReview(r,o=>{o.sql_sha256=sha(prompt.PROMPT_RESPONSE);});
    });
  }
  if (record.ranking) {
    reject('조회 지표 변경',r=>{r.ranking.column=r.ranking.column==='QUANTITY_SOLD'?'AMOUNT_SOLD':'QUANTITY_SOLD';});
  }
  reject('표시할 금액 변경', r => alterReview(r, o => {
    o.answer_text += '.00';
  }));
  return results;
}
module.exports = { check, inspect, negativeChecks };
