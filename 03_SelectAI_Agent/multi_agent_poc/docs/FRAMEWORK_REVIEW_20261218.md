# Select AI Agent 구조 재검토

> **이전 구성의 시험 기록**
> 현재 Hybrid 구성의 지표는 [평가 결과](./EVALUATION.md)와 [전체 Agent 검증](./VALIDATION.md)을 참조한다. [검증 시점의 문서](https://github.com/kairkowy/Oracle26ai_AI_Feature/blob/0f4bc74df5aab55617c866bb4ea2166261602f4c/SelectAI/03_SelectAI_Agent/multi_agent_poc/docs/FRAMEWORK_REVIEW_20261218.md)에서 그때 사용한 소스와 자료를 확인할 수 있다.

[POC 소개](../README.md) · [구성 객체](./ARCHITECTURE.md) · [검증 결과](./VALIDATION.md)

## 검증할 질문

사용자가 아래 요청을 한 번 보냈을 때 Oracle이 직접 사전과 메타정보를 활용하고 실제 판매 이력을 조회해 정확한 답을 돌려줄 수 있는가?

```sql
SELECT AI AGENT 전체 판매기간 동안 미국 여성 고객의 야구용품 매출액 합계를 알려줘;
```

검증 대상은 `POC_N3_CHAIN_TEAM`이다. [시험 당시 구성](https://github.com/kairkowy/Oracle26ai_AI_Feature/blob/13c6dfb40c05715b3e7945304d7e52182c658ab2/SelectAI/03_SelectAI_Agent/multi_agent_poc/docs/NATIVE_SQL.md)으로 표준화 결과의 전달, 조회 정확성과 최종 답변을 확인했다. 모델은 service-ollama의 `granite4.1:8b`이며 지시문은 영어로 유지했다. 업무 DML, 외부 워크플로 제어, 모델 간 성능 비교와 지시문 번역 비교는 이번 범위에서 제외했다.

## 전후 단계에서 보장해야 하는 것

| 경계 | 기존 실행에서 확인한 문제 | 코드와 시험에서 바꾼 점 |
|---|---|---|
| 질문 → 표준화 | Tool이 READY를 반환하고도 Task 종료가 오래 걸린 사례가 있다. | Tool 입력의 원문을 시험에서 대조한다. 전체 문맥은 Oracle 변수에 보존하고 모델의 중간 응답은 상태값으로 줄인다. |
| 표준화 → 조회 | Task가 성공으로 기록됐는데도 필수 Tool의 호출 이력이 없었다. | 같은 실행 ID의 Task 순서, 실제로 호출한 Tool과 담당 Agent를 검사한다. 필요한 문맥을 확인할 수 없으면 SQL 호출을 중단한다. |
| 문맥 무결성 | 필드가 없는 `{}`에서 속성 비교 결과가 NULL이 돼 검사문을 지나갔다. | 전체 문맥에서 확인값을 다시 계산해 저장 시점의 값과 비교한다. 값이 없거나 불일치하면 중단한다. |
| 조회 → 검토 | Agent `POC_N3_QUERY` (조회 담당)가 실제 매출을 받지 않은 상태에서 중간 답에 `1234567890`을 썼다. SQL Tool의 실제 값은 `6063776.96`이었다. | 조회 Task에는 실행 확인 상태만 응답하도록 지시한다. 검토 함수는 같은 실행의 저장값만 사용한다. 값이 없으면 과거 이력을 검색하지 않고 중단한다. |
| 결과 검증 | 성공 상태 누락, 성공 응답에 포함된 오류, 변경된 결과와 과거 해시의 조합이 검토를 통과했다. | 요청에서 재구성한 QUERY 전체, Tool, action, 결과 SHA-256과 응답 형태를 확인한다. 재호출 때도 검사를 반복한다. |
| 검토 → 사용자 | 정확한 금액 뒤에 근거 없는 원화 단위가 붙었다. 숫자 포함 여부만으로는 발견할 수 없었다. | 금액과 정가의 통화 단위를 임의로 붙이지 않도록 지시한다. 판정기에서 상품명, 숫자 전체와 원화 오표기를 검사한다. |

[Oracle DBMS_CLOUD_AI_AGENT 패키지 문서](https://docs.oracle.com/en-us/iaas/autonomous-database-serverless/doc/dbms-cloud-ai-agent-package.html)는 순차 Team의 Task 수행 순서와 Task가 사용할 수 있는 Tool, 앞선 Task의 출력 전달을 설명한다. 이 LAB에서 순서대로 실행됐다는 사실만으로 필수 Tool 호출까지 입증할 수 없었다. 실제 데이터 전달에는 [Oracle 실행 변수](https://docs.oracle.com/en-us/iaas/autonomous-database-serverless/doc/runtime-configuration-teams.html)를 썼다. 패키지 문서는 Autonomous Database 기준이며 이 POC의 동작 여부는 LAB 이력으로 확인한다.

## 왜 실제 SQL Tool 입력까지 확인하는가

1. 사전이 미국을 `United States of America`, 여성을 `F`, 야구용품을 `Baseball`로 해석한다. 질문 힌트에서 매출액과 합계의 의미를 얻는다.
2. 표준화 함수는 원문, 기준값, 메타정보, 후보 선택 결과를 저장한다. Agent `POC_N3_QUERY` (조회 담당)가 같은 문맥을 읽었는지 ID, revision과 전체 문맥의 SHA-256으로 확인한다.
3. 어댑터가 원문과 기준값, 질문 힌트, 데이터셋 설명, 날짜 및 통화 안내를 포함한 자연어 QUERY를 만든다. 전체 필드 및 조인 메타정보를 모두 강제하는 단계는 없다.
4. `DBMS_CLOUD_AI_AGENT.RUN_TOOL`은 `POC_N3_SALES_SQL`의 `RUNSQL`을 호출한다. 상품 정보만 조회할 때는 `POC_N3_PRODUCT_SQL`을 선택한다. SQL을 먼저 보여 달라는 요청에는 `SHOWSQL`, 설명 요청에는 `EXPLAINSQL`을 쓴다. `RUNSQL` 앞에 다른 action을 자동으로 추가하지 않는다.
5. 검토 함수가 확인할 수 있는 범위는 표준화된 요청이 Tool에 전달됐고 그 응답이 보존됐다는 사실이다. 실제 생성 SQL이 모든 필터와 집계 조건을 정확히 구현했는지는 [독립 기준 SQL](./NATIVE_SQL.md#06_inspectsql)의 행과 비교해 판정한다.
6. 클라이언트가 최종 답변을 받았는지, 값과 단위가 맞는지 별도로 확인한다. Tool `POC_N3_REVIEW_TOOL` 성공 직후 연결이 끊긴 경우는 전체 성공에 포함하지 않는다.

## 평가 기준과 다음 설계 판단

이 문서에서 다룬 Tool 호출과 전달 검증은 [SQL 생성 일관성 및 표현별 결과 평가](./EVALUATION.md)와 별도로 집계한다. SQL을 재사용할지 실제로 다시 실행할지는 DB 처리 영역이다. 최종 답변의 정확도는 사용자가 받은 내용을 기준으로 평가한다.

- **실행 시간**. `POC_N3_STANDARD_TOOL`과 `POC_N3_REVIEW_TOOL` 내부 처리 시간, 해당 Task 전체 시간, 클라이언트 응답 시간을 각각 기록한다. 모델 요청 대기와 스케줄링을 포함하는 Task 시간을 SQL 실행 시간으로 간주할 수 없다. 연결 유지 설정은 시험 클라이언트에만 적용했다. 최초 연결 종료 원인은 확정하지 못했다.
- **문맥 전달**은 실제 SQL Tool의 `QUERY`에 원문과 기준값이 포함됐는지 확인해 평가한다. [세 Task 설계 예시](./ARCHITECTURE.md)는 이 검증에 필요한 문맥을 조회 Tool에서 읽는다. 응답 시간과 정확성은 이 구성으로 다시 측정해야 한다.
- **업무 범위**. 실행 금지 표현은 일부 패턴으로 차단한다. 모든 자연어 의도, 부정 조건, 집계 수준에 대한 판정에는 한계가 있다. Tool의 객체 목록 제한과 DB 권한 설정을 함께 검토해야 한다.
- **정확성**. 최종 문장은 모델이 생성한다. 시험에서 근거 없는 값을 발견해도 일반 클라이언트의 모든 응답을 자동 차단하는 기능은 없다. 해시는 전송 오류를 찾는 용도다. 전체 변수에 대한 쓰기 권한을 가진 사용자의 신원을 확인하지 않는다.
- **추가 시험**. 실제 Human 대기·후보 선택·같은 대화 재개, 순차 Team의 SQL 표시 및 설명, 빈 결과·0·NULL·오류 처리를 사용자 답변까지 확인해야 한다. DB 함수의 합성 응답 검사를 이 시험과 구분한다.
