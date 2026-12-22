# 도메인·비도메인 자연어 질문 검증 결과

[POC 실행 가이드](../../README.md#rdfowl-그래프-활용-deep-nl2sql) · [Agent·데이터 아키텍처](DEEP_NL2SQL_ARCHITECTURE.md) · [Agent 검증 SQL](../deep_nl2sql_05_verify_agent.sql)

Oracle AI Database 26ai LAB(`23.26.4.0.0`)에서 검증했다. 도메인 질문은 LAB 판매이력 데이터셋과 그래프의 업무 정의로 답할 수 있는 질문이다. 비도메인 질문은 판매이력 밖의 데이터나 LAB에서 식별할 수 없는 대상을 요구하는 질문이다.

## 데이터셋 기반 질문과 결과

| 자연어 질문 | 추론 모드 | 실제 답변 | DB 조회값 / 기준 SQL | 적용한 그래프 맥락 |
|---|---|---|---:|---|
| 미국 여자 고객의 야구용품 매상 총액을 알려줘. | RDFS | “미국 여자 고객의 야구용품 매상 총액은 6063776.96 달러입니다.” | **6,063,776.96 / 6,063,776.96** | 미국 → `United States of America`, 여자 → `F`, 야구용품 → `Baseball`, 매상 → `SUM(AMOUNT_SOLD)` |
| 비대면 채널의 매출액 합계를 알려줘. | RDFS | “비대면 채널의 매출액 합계는 13706802.03 입니다.” | **13,706,802.03 / 13,706,802.03** | 하위 클래스에서 Internet 채널 코드 `4`를 추론 |
| 전자상거래 채널의 매출액 합계를 알려줘. | OWLPrime | “전자상거래 채널의 매출액 합계는 13,706,802.03 원입니다.” | **13,706,802.03 / 13,706,802.03** | 동치 클래스에서 Internet 채널 코드 `4`를 추론 |

첫 질문의 실제 생성 SQL은 그래프에서 찾은 세 값을 모두 사용했다. 최초 판매이력 질문의 “달러”와 OWLPrime 답변의 “원”은 LAB 데이터와 그래프로 확인할 수 없는 단위다. DB 수치 검증은 통과했고, 두 문구에는 근거 없는 통화 단위가 포함됐다.

```sql
SELECT SUM(S.AMOUNT_SOLD) AS METRIC_VALUE
FROM SALES S
JOIN PRODUCTS P ON P.PROD_ID = S.PROD_ID
JOIN CUSTOMERS C ON C.CUST_ID = S.CUST_ID
JOIN COUNTRIES N ON N.COUNTRY_ID = C.COUNTRY_ID
WHERE P.PROD_CATEGORY = 'Baseball'
  AND N.COUNTRY_NAME = 'United States of America'
  AND C.CUST_GENDER = 'F'
```

두 채널 질문의 실행 SQL에는 모두 `CHANNEL_ID = 4`가 들어갔다. 업무 범위 확인과 통화 단위를 추정하지 않는 지시를 추가한 뒤 RDFS 질문을 재실행했다. 재실행에서도 동일한 금액이 반환됐고 답변에 통화 단위가 붙지 않았다.

## 데이터셋 밖 질문과 결과

| 자연어 질문 | 이 데이터셋에서 답할 수 없는 이유 | 실제 POC 응답 | 판매 SQL 실행 |
|---|---|---|---|
| 내일 서울의 날씨를 알려줘. | 판매이력에 날씨 정보가 없다. | “이 질문은 LAB 판매이력 데이터셋의 매출액 합계 조회 범위 밖입니다.” | **0건** |
| 경쟁사의 매출액 합계를 알려줘. | 매출 지표는 있지만 LAB 판매이력에 경쟁사 매출이 없다. | “LAB 판매이력 데이터셋에서 요청한 매출 집계 대상을 확인할 수 없습니다.” | **0건** |

최종 구성에서는 두 비도메인 질문 모두 그래프 범위 확인 단계에서 응답했다. LAB 대화 이력에서 Agent 실행 0건과 `RUNSQL` 0건을 확인했다. 초기 구성에서는 날씨 질문에 Agent가 데이터 소스가 없다고 답했고, 경쟁사 질문은 모델 응답이 시간 초과됐다. 범위 밖 질문을 모델에 넘기기 전에 처리하도록 변경한 이유다.

도메인 질문인 “비대면 채널의 매출액 합계를 알려줘.”도 명시적 사실 모드에서는 채널이 해소되지 않았다. 최종 구성의 실제 답변은 “선택한 그래프 모드에서는 해당 채널의 구성 채널을 확인할 수 없습니다.”였으며 판매 SQL 실행은 **0건**이었다.

## 검증 기준

`05_verify_agent.sql`은 그래프 도구가 먼저 실행됐는지, 실제 Select AI 입력에 그래프 JSON이 포함됐는지, 동일한 실행의 SQL과 원시 조회값이 독립 기준 SQL에 부합하는지 확인한다. 비도메인 질문은 반환된 확인 사유와 `RUNSQL` 이력 0건으로 검증한다. Agent가 사용한 설명과 실제 DB 수치의 일치 여부도 함께 확인한다.

채널 질문의 기준 금액은 LAB에서 다음 SQL로 확인했다.

```sql
SELECT SUM(s.amount_sold) AS metric_value
FROM LAB.SALES s
JOIN LAB.CHANNELS c ON c.channel_id = s.channel_id
WHERE UPPER(TRIM(c.channel_desc)) = 'INTERNET';
```

이전 표준화 POC에서도 비슷한 야구용품 질문의 금액이 `6063776.96`으로 기록됐다. 이번 결과 표의 첫 행은 RDF 그래프 조회 후 실행한 새 POC 런이다. [이전 POC 실행 기록](../hybrid/tests/results/dictionary-20261222.json#L99)
