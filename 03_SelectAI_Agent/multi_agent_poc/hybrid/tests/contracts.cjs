'use strict';
// 새 세션 전용. SH와 사전은 읽기만 한다. 검토 검사는 SQL Tool의 관찰값을 합성한다.
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const hash = s => crypto.createHash('sha256').update(s, 'utf8').digest('hex').toUpperCase();
const inputs = [
  ['미국 여성 고객의 야구용품 매출액 합계를 알려줘.', ['SUM','revenue']],
  ['미국 여자 고객이 구매한 야구용품의 매상 총액은?', ['SUM','revenue']],
  ['USA 여성 고객의 Baseball 매출 합계는?', ['SUM','revenue']],
  ['야구용품을 구매한 미국 여성 고객의 총 구매금액은?', ['SUM','revenue']],
  ['미국 여성 야구용품 총매출', ['SUM','revenue']],
  ['여자 고객의 총 구매 금액을 집계해줘.', ['SUM','revenue']],
  ['미국 여성 고객이 구매한 야구용품의 총구매금액은?', ['SUM','revenue']],
  ['미국 남성의 구매금액 합계는?', ['SUM','revenue']],
  ['구매금액 평균을 알려줘.', ['AVG','revenue']],
  ['구매금액을 보여줘.', ['revenue']]
];
async function contracts(c) {
  const out = [];
  const scalar = async (sql,b={})=>Object.values((await c.execute(sql,b)).rows[0])[0];
  const call = async (fn,v)=>JSON.parse(await scalar('select POC_H3_CTX.'+fn+'(:v) from dual',{v}));
  const set = async (n,v)=>c.execute("begin DBMS_CLOUD_AI_AGENT.SET_VARIABLE(namespace=>'state_variables',name=>:n,value=>:v);end;",
    {n,v:v===null?null:JSON.stringify(v)});
  const contextKey='poc_h3_standard_context', written='poc_h3_context_written', obs='poc_h3_sql_observation';
  const test = async (name,fn)=>{
    try {await fn();out.push({name,pass:true});}
    catch(e){out.push({name,pass:false,reason:e.message.slice(0,160)});}
  };
  const fails = async (fn,v,code)=>assert.equal((await call(fn,v)).error_code,code);
  // 새 연결에는 실행 중인 Team이 없다. 잘못된 입력과 다른 실행의 이력 사용을 막는다.
  for (const role of ['STANDARD','REVIEW']) {
    const tool = async marker => JSON.parse(await scalar(
      'SELECT POC_H3_' + role + '_FN(:marker) FROM dual', {marker}));
    await test(role+' rejects free text', async () => {
      const x=await tool('untrusted request');
      assert.equal(x.error_code,'INVALID_REQUEST_MARKER');
    });
    await test(role+' requires active task', async () => {
      const x=await tool('CURRENT');
      assert.ok(['CONVERSATION_REQUIRED','ACTIVE_REQUEST_MISSING'].includes(x.error_code));
    });
  }
  await test('missing context',async()=>fails('execute_sql','RUNSQL','STANDARD_CONTEXT_MISSING'));
  await test('unsupported action',async()=>fails('execute_sql','DML','INVALID_SELECT_AI_ACTION'));
  for(const [i,[text,targets]] of inputs.entries()){
    await test('hints '+(i+1),async()=>{
      const x=await call('standardize',text);
      assert.equal(x.status,'READY');
      assert.equal(x.original_question,text);
      assert.deepEqual([...new Set(x.question_hints.map(h=>h.target))].sort(),targets);
      if(i<5)assert.deepEqual(Object.fromEntries(x.bindings.map(b=>[b.field,b.db_value])),
        {country:'United States of America',category:'Baseball',gender:'F'});
    });
  }
  await test('quantity is not an amount',async()=>{
    const ctx=await call('standardize','총 구매수량을 알려줘.');
    assert.ok(!ctx.question_hints.some(h=>h.target==='revenue'));
  });
  const ambiguous='Team shirt의 상품 ID와 상품명과 정가를 조회해줘.';
  const choices=await call('standardize',ambiguous);
  assert.equal(choices.status,'NEEDS_CLARIFICATION');
  assert.ok(choices.product_resolution.matches.length>1);
  await test('ambiguous product blocked',()=>fails('execute_sql','RUNSQL','CLARIFICATION_REQUIRED'));
  await test('unoffered ID blocked',()=>fails('confirm_product','99999999','CANDIDATE_NOT_OFFERED'));
  await test('offered ID advances revision',async()=>{
    const id=choices.product_resolution.matches[1].prod_id;
    const c=await call('confirm_product',String(id));
    assert.equal(c.confirmed_product_id,id);assert.equal(c.revision,choices.revision+1);
    assert.equal(c.product_resolution.matches.length,1);
    assert.equal(c.status,'READY');
  });
  const text='상품번호 129의 상품명과 정가를 확인해줘.';
  const rawContext=await scalar('select POC_H3_CTX.standardize(:v) from dual',{v:text});
  const ctx=JSON.parse(rawContext);
  const proof=JSON.parse(await scalar("select DBMS_CLOUD_AI_AGENT.GET_VARIABLE(namespace=>'state_variables',name=>'poc_h3_context_written') from dual"));
  await test('receipt SHA256',async()=>assert.equal(proof.context_sha256,hash(rawContext)));
  await test('missing observation',()=>fails('review_observation',text,'SQL_OBSERVATION_MISSING'));
  await test('changed original question',()=>fails('review_observation',text+'a','ORIGINAL_QUESTION_MISMATCH'));
  const guide={original_question:text,canonical_values:ctx.bindings.map(b=>({field:b.field,value:b.db_value})),
    question_hints:ctx.question_hints,datasets:ctx.metadata.datasets,currency_note:ctx.currency_note,
    date_policy:'An omitted date means all available dates; do not request optional filters.'};
  if(ctx.confirmed_product_id)guide.confirmed_product_id=ctx.confirmed_product_id;
  const query='Answer this natural-language request using the exact canonical database values below. Do not translate canonical values, add product IDs, or invent optional date filters. Original request: '+text+'\n'+JSON.stringify(guide);
  const fixture=(result,action='RUNSQL',status='success')=>{
    const raw=JSON.stringify({status,result});
    return {sql_observation_version:1,sql_observation_id:'SESSION_FIXTURE',context_id:ctx.context_id,
      revision:ctx.revision,context_sha256:proof.context_sha256,native_sql_tool:'POC_H3_PRODUCT_SQL',action,
      native_input:{TOOL_NAME:'POC_H3_PRODUCT_SQL',ACTION:action,QUERY:query},native_output_json:raw,native_result_sha256:hash(raw)};
  };
  const review=async m=>{await set(obs,m);return call('review_observation',text);};
  const none='조회 조건에 해당하는 데이터가 없습니다. 요청하신 정보가 현재 허용된 조회 범위에 없을 수도 있습니다.';
  for(const [label,result,answer,kind,action='RUNSQL'] of [
    ['price','[{"ID":129,"NAME":"Pro Maple Bat","PRICE":192.99}]','129 Pro Maple Bat 192.99','ROWS'],
    ['amount','[{"SUM":6063776.96}]','6063776.96','ROWS'],
    ['no data','No data found for the prompt.',none,'NO_ROWS'],['empty','[]',none,'NO_ROWS'],
    ['count zero','[{"N":0}]','0','ROWS'],['null aggregate','[{"S":null}]','NULL','ROWS'],
    ['multiple rows','[{"A":1},{"A":2}]','[{"A":1},{"A":2}]','ROWS'],
    ['sql text','SELECT prod_id FROM products','SELECT prod_id FROM products','SQL_TEXT','SHOWSQL'],
    ['explain','The statement returns product IDs.','The statement returns product IDs.','EXPLANATION','EXPLAINSQL']
  ])await test(label,async()=>{
    const r=await review(fixture(result,action));
    assert.equal(r.status,'OBSERVED_NATIVE_SQL_RESULT',r.error_code);
    assert.equal(r.result_kind,kind);assert.equal(r.answer_text,answer);
    assert.deepEqual(r.context_receipt,proof);
  });
  const good=fixture('[{"ID":129}]');
  for(const [label,bad,code] of [
    ['outer error',fixture('[]','RUNSQL','error'),'NATIVE_SQL_TOOL_ERROR'],
    ['nested error',fixture('{"status":"error"}'),'NATIVE_SQL_TOOL_ERROR'],
    ['invalid rows',fixture('[123]'),'NATIVE_SQL_TOOL_ERROR'],
    ['SQL error',fixture('ORA-00942: missing table'),'NATIVE_SQL_TOOL_ERROR'],
    ['false result',fixture('Final Answer: 1234567890'),'NATIVE_SQL_TOOL_ERROR'],
    ['altered result',{...good,native_output_json:fixture('[]').native_output_json},'NATIVE_SQL_RESULT_HASH_MISMATCH'],
    ['missing hash',{...good,context_sha256:null},'SQL_OBSERVATION_CONTEXT_MISMATCH'],
    ['wrong action',{...good,action:'SHOWSQL'},'INVALID_NATIVE_SQL_TOOL_INPUT'],
    ['wrong query',{...good,native_input:{...good.native_input,QUERY:'substitute 129'}},'INVALID_NATIVE_SQL_TOOL_INPUT'],
    ['wrong tool',{...good,native_sql_tool:'POC_H3_SALES_SQL'},'INVALID_NATIVE_SQL_TOOL_INPUT']
  ])await test(label,async()=>{
    const v=await review(bad);assert.equal(v.error_code,code);
    await fails('execute_sql','RUNSQL',code);
  });
  await set(obs,good);
  await test('reuse checked observation',async()=>assert.equal((await call('execute_sql','RUNSQL')).sql_observation_id,'SESSION_FIXTURE'));
  for(const [label,replacement] of [['empty receipt',{}],['partial receipt',{context_id:ctx.context_id}],['incorrect version',{...proof,revision:99}]]){
    await test(label,async()=>{
      await set(written,replacement);
      try{await fails('execute_sql','RUNSQL','CONTEXT_WRITE_STAMP_MISMATCH');}
      finally{await set(written,proof);}
    });
  }
  for(const instruction of ['실행 없이 SQL을 보여줘.','SQL을 설명해줘.','쿼리문만 작성해줘.','Show SQL only.']){
    await test(instruction,async()=>{
      await call('standardize','상품번호 129의 상품명 '+instruction);
      await set(obs,good);
      await fails('execute_sql','RUNSQL','ACTION_CONFLICT_WITH_NO_EXECUTION');
    });
  }
  await test('new context invalidates prior observation',async()=>{
    await call('standardize',text);
    await fails('review_observation',text,'SQL_OBSERVATION_MISSING');
  });
  await test('altered context blocked',async()=>{
    await set(contextKey,{...ctx,currency_note:'altered'});
    await fails('execute_sql','RUNSQL','CONTEXT_WRITE_STAMP_MISMATCH');
  });
  // 상품 별칭으로 ID를 찾은 뒤 일반 조건과 혼동하지 않는지 확인한다.
  for (const term of ['프로 메이플 배트','프로 단풍나무 야구방망이','프로메이플배트']) {
    await test('product term '+term,async()=>{
      const ctx=await call('standardize','2021년에 미국 여성 고객이 구매한 '+term+'의 총매출액은?');
      assert.equal(ctx.status,'READY');
      assert.equal(ctx.confirmed_product_id,129);
      assert.deepEqual(Object.fromEntries(ctx.bindings.map(b=>[b.domain,b.value_key])),
        {product:'129',country:'United States of America',gender:'F'});
      assert.equal(ctx.metric_plan.column,'AMOUNT_SOLD');
      assert.equal(ctx.metric_plan.aggregate,'SUM');
    });
  }
  await test('one product by its specific Korean alias',async()=>{
    const x=await call('standardize','남아공 크리켓 팀 유니폼의 상품 ID와 영문 상품명과 정가를 보여줘.');
    assert.equal(x.confirmed_product_id,41);
    assert.equal(x.product_resolution.matches[0].prod_name,'Team shirt');
    assert.equal(x.bindings.length,1);
  });
  await test('distinct product requests cannot silently use the first product',async()=>{
    await fails('standardize','프로 메이플 배트와 남아공 크리켓 팀 유니폼의 매출 합계는?','SINGLE_PRODUCT_REQUIRED');
    await fails('execute_sql','RUNSQL','STANDARD_CONTEXT_MISSING');
  });
  await test('unregistered standalone lookup',async()=>{
    const r=JSON.parse(await scalar('SELECT POC_PRODUCT_RESOLVE(:v) FROM dual',{v:'존재하지않는테스트상품XYZ'}));
    assert.equal(r.status,'NOT_FOUND');
  });
  // 사전, 메타정보, 검토 함수의 경계를 확인한다. 아래 SQL 문자열은 실행하지 않는다.
  const qty = {metric:'quantity',column:'QUANTITY_SOLD',aggregate:'SUM',
    group_by:'PROD_ID',direction:'DESC',top_n:5,tie_breaker:'PROD_ID ASC'};
  const rev = {...qty,metric:'revenue',column:'AMOUNT_SOLD'};
  for (const [q,plan] of [
    ['2001년에 가장 많이 판매된 상품 5개는?',qty],
    ['2021년 가장 많이 팔린 제품 5개',qty],
    ['판매 개수 상위 상품 3개',{...qty,top_n:3}],
    ['판매량 상위 7개 상품',{...qty,top_n:7}],
    ['2021년 매출액 상위 상품 5개',rev],
    ['판매 대금 상위 5개 상품',rev],
    ['국가별 평균 구매금액을 알려줘.',{metric:'revenue',column:'AMOUNT_SOLD',aggregate:'AVG'}]
  ]) await test(q,async()=>{
    const x=await call('standardize',q);
    assert.equal(x.status,'READY');
    assert.deepEqual(x.metric_plan,plan);
  });
  await test('growth is not a simple sum',async()=>{
    const x=await call('standardize','2020년과 2021년의 상품 분류별 매출 증가율은?');
    assert.equal(x.metric_plan,undefined);
  });
  for(const q of ['인기 상품 5개','매출과 판매량 상위 상품 5개']) {
    await test(q,async()=>{
      await fails('standardize',q,'RANK_METRIC_CLARIFICATION_REQUIRED');
      await fails('execute_sql','RUNSQL','STANDARD_CONTEXT_MISSING');
    });
  }
  await test('missing limit',()=>fails('standardize','판매량 상위 상품을 보여줘.','RANK_LIMIT_CLARIFICATION_REQUIRED'));
  const rank = 'SELECT p.prod_id, p.prod_name, SUM(s.quantity_sold) AS metric_value '+
    'FROM sales s JOIN products p ON p.prod_id = s.prod_id GROUP BY p.prod_id, p.prod_name '+
    'ORDER BY metric_value DESC, p.prod_id ASC FETCH FIRST 5 ROWS ONLY';
  const audit = (s,p)=>scalar('select POC_H3_CTX.metric_error(:s,:p) from dual',{s,p:JSON.stringify(p)});
  for(const [name,sql,p,error] of [
    ['quantity rank',rank,qty,null],
    ['revenue rank',rank.replace('quantity_sold','amount_sold'),rev,null],
    ['opposite measure',rank,rev,'METRIC_AGGREGATE_MISMATCH'],
    ['wrong aggregate',rank.replace('SUM','AVG'),qty,'METRIC_AGGREGATE_MISMATCH'],
    ['wrong N',rank.replace('5 ROWS','7 ROWS'),qty,'RANK_SQL_MISMATCH'],
    ['wrong direction',rank.replace('DESC','ASC'),qty,'RANK_SQL_MISMATCH'],
    ['name only',rank.replace('GROUP BY p.prod_id, ','GROUP BY '),qty,'RANK_SQL_MISMATCH'],
    ['fake expression in comment',rank+' -- SUM(s.amount_sold)',rev,'METRIC_SQL_UNSUPPORTED'],
    ['cannot verify missing SQL',null,qty,'METRIC_PLAN_UNSUPPORTED'],
    ['wrong quantity on empty data',rank.replace('quantity_sold','amount_sold').replace('GROUP BY','WHERE 1=0 GROUP BY'),qty,'METRIC_AGGREGATE_MISMATCH']
  ]) await test(name,async()=>assert.equal(await audit(sql,p),error));
  return out;
}
module.exports={contracts,inputs};
