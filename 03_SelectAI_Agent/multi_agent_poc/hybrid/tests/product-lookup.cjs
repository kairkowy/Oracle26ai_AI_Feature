'use strict';
// 이전 실습의 INSERT 자료만 읽는다. DATA_STANDARD 테이블 생성이나 데이터 복사는 하지 않는다.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

function readTerms() {
  const src = fs.readFileSync(path.resolve(__dirname,
    '../../legacy/annotation_info_table/scripts/prepare_data_standard.sql'), 'utf8');
  const calls = /^\s*seed_product\((\d+), '((?:''|[^'])*)', '((?:''|[^'])*)', '((?:''|[^'])*)'\);/gm;
  const records = [];
  for (const [,id,name,standard,synonym] of src.matchAll(calls)) {
    const text = x => x.replaceAll("''","'");
    for (const alias of [standard,synonym]) records.push({
      id:Number(id), name:text(name), ko:text(standard), term:text(alias)
    });
  }
  assert.equal(records.length,144);
  assert.equal(new Set(records.map(r=>r.id)).size,72);
  assert.equal(new Set(records.map(r=>[r.id,r.term].join('/'))).size,144);
  return records;
}

async function dictionary(c) {
  const records = readTerms();
  // 상품 ID, 한글 표준명, 한글 별칭 및 PRODUCTS의 실제 상품명이 함께 맞아야 한다.
  const {rows} = await c.execute(`SELECT p.prod_id, p.prod_name, v.db_value, v.ko_name,
         a.alias_text, POC_PRODUCT_RESOLVE(a.alias_text) AS resolution
    FROM poc_std_alias a
    JOIN poc_std_value v ON v.domain_key=a.domain_key AND v.value_key=a.value_key
    JOIN products p ON v.value_key=TO_CHAR(p.prod_id)
   WHERE a.domain_key='product' AND a.language='KO'`);
  for (const r of records) {
    const hits = rows.filter(t => t.PROD_ID===r.id && t.ALIAS_TEXT===r.term);
    assert.equal(hits.length,1,r.term);
    const [item] = hits;
    assert.equal(item.KO_NAME,r.ko,r.term);
    assert.equal(item.DB_VALUE,item.PROD_NAME,r.term);
    assert.equal(item.PROD_NAME,r.name,r.term);
    const result = JSON.parse(item.RESOLUTION);
    assert.equal(result.status,'MATCH',r.term);
    assert.deepEqual(result.matches.map(m=>m.prod_id),[r.id],r.term);
  }
  // 같은 질문에서 상품 표현만 교체한다. 별도 시험 세션의 상태 변수만 사용한다.
  const samples=records.map(r=>r.term);
  const questions=await c.execute(`SELECT x.term,
      POC_H3_CTX.standardize('2021년에 미국 여성 고객이 구매한 '||x.term||'의 총매출액은?') AS ctx
    FROM JSON_TABLE(:terms,'$[*]' COLUMNS(term VARCHAR2(400) PATH '$')) x`,
    {terms:JSON.stringify(samples)});
  assert.equal(questions.rows.length,records.length);
  const byTerm=new Map(questions.rows.map(x=>[x.TERM,JSON.parse(x.CTX)]));
  for(const {id,term} of records) {
    const ctx=byTerm.get(term);
    assert.equal(ctx.status,'READY',term);
    assert.equal(ctx.confirmed_product_id,id,term);
    assert.deepEqual(Object.fromEntries(ctx.bindings.map(b=>[b.domain,b.value_key])),
      {product:String(id),country:'United States of America',gender:'F'},term);
    assert.deepEqual(ctx.metric_plan,{metric:'revenue',column:'AMOUNT_SOLD',aggregate:'SUM'},term);
  }
  return {products:new Set(records.map(r=>r.id)).size, checkedTerms:records.length,
    standardizedQuestions:questions.rows.length};
}
module.exports = {readTerms,dictionary};
