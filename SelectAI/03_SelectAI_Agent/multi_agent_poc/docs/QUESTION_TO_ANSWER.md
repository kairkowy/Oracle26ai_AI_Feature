# 질문에서 조회 결과까지

[고객 구현 가이드](./IMPLEMENTATION_GUIDE.md) · [POC 소개](../README.md) · [객체 구조도](./ARCHITECTURE.md) · [실행 이력](./VALIDATION.md)

```sql
-- ==========================================================
-- 1. 사용자가 입력한 질문
-- POC_H3_CHAIN_TEAM
-- ==========================================================
SELECT AI AGENT 야구용품을 구매한 미국 여성 고객의 총 구매금액은?;
```

[![실제 질문의 세 Task와 반환값](../diagrams/question-flow.svg)](../diagrams/question-flow.svg)

## 1. Task (질문 표준화)

`POC_H3_STANDARD_FN`은 모델에서 `CURRENT`를 받고 현재 대화에서 실행 중인 첫 Task의 `INPUT`을 읽는다. [같은 실행을 확인하는 방법](./ARCHITECTURE.md)을 적용한다.

`POC_H3_STANDARD_TOOL`이 기존 사전에서 원문에 대응하는 값을 읽는다. “미국”은 `United States of America`, “여성”은 `F`, “야구용품”은 `Baseball`로 확정한다. “총 구매금액”에서 지표 `revenue`와 집계 `SUM`을 찾는다. 원문과 표준화 결과를 실행 변수에 넣고 문맥 ID와 해시 등 확인값을 반환한다.

## 2. Task (조회)

`POC_H3_EXECUTE_TOOL`이 `P_ACTION = RUNSQL`을 받는다. 저장한 원문과 기준값의 일관성을 검사한 뒤 `POC_H3_SALES_SQL`을 호출한다. 질문에 날짜 범위가 없어 전체 판매 기간을 집계한다. 실제 반환 행의 매출액은 `6063776.96`이었다.

## 3. Task (결과 검토)

`POC_H3_REVIEW_TOOL`이 실제 요청과 원시 결과를 대조한다. 한 행의 값으로 만든 `answer_text`와 사용자에게 반환된 답변은 모두 **6063776.96**이었다. [독립 기준 SQL](./EVALUATION.md)과도 일치했다.

현재 구성은 표준화 Tool이 전달한 `metric_plan`의 `revenue`, `AMOUNT_SOLD`, `SUM`을 같은 대화의 `RUNSQL` 이력과 대조한다. 위 금액은 이 검사를 추가하기 전의 실행 기록이다. [상품 순위의 실제 전달 예시](./IMPLEMENTATION_GUIDE.md#4-표준화-결과를-다음-task에-전달한다)

한글 상품명을 직접 지정하는 경우에는 [상품 한글명·동의어 검색](./PRODUCT_SYNONYM_GUIDE.md)에서 같은 Task 세 개가 상품 ID 129를 어떻게 전달하고 검토하는지 확인한다.

## 4. 조건이나 응답이 달라질 때

- “총 구매금액”은 SH에서만 적용하는 [표준화 보완 규칙](./STANDARDIZATION_GUIDE.md)을 거친다.
- 실제 상품 후보가 여러 개면 Human Tool (사용자 선택 요청)과 `POC_H3_CONFIRM_TOOL`로 확인한다. 후보 검증은 함수 시험을 통과했고 대화 중단·재개 시험은 남아 있다.
- 0행은 안내 문구를 반환한다. 단일 행의 0과 `NULL`은 각각 그대로 표시한다. 오류는 0행으로 해석하지 않는다.
- SQL Tool이 실패하면 결과를 추측하지 않는다. [시험 기록](./VALIDATION.md)에는 Task가 성공 상태여도 업무 결과가 없는 사례를 포함했다.
