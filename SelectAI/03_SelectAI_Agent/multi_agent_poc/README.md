# Oracle Select AI Agent로 판매 이력 조회하기

[평가 지표와 결과](./docs/EVALUATION.md) · [구조도와 객체명](./docs/ARCHITECTURE.md) · [실행 가이드](./docs/RUNBOOK.md) · [시험 기록](./docs/VALIDATION.md)

사용자가 한국어로 질문하면 Oracle Select AI Agent가 기존 표준화 사전과 메타정보를 읽고, SQL Tool (내장 조회 도구)이 판매 이력을 조회한다. 이번 POC에서 실행한 질문이다.

```sql
SELECT AI AGENT 미국 여성 고객의 야구용품 매출액 합계를 전체 판매기간 기준으로 알려줘;
```

**반환값은 6,063,776.96이다.** Oracle의 `RUNSQL`이 반환한 매출액과 최종 답변이 독립 기준 SQL의 결과와 일치했다. 상품번호 129도 상품명 `Pro Maple Bat`과 정가 `192.99`까지 확인했다. SH 원천에 통화 컬럼이 없어 임의로 단위를 붙이지 않는다.

2026년 12월 18일 LAB에서 Oracle AI Database 23.26.4.0.0과 `granite4.1:8b`를 사용했다. 아래 수치와 [검증 기록](./docs/VALIDATION.md)은 [시험 당시 구성](https://github.com/kairkowy/Oracle26ai_AI_Feature/blob/13c6dfb40c05715b3e7945304d7e52182c658ab2/SelectAI/03_SelectAI_Agent/multi_agent_poc/docs/NATIVE_SQL.md)에서 얻었다. 2~4절은 **표준화 → 조회 → 검토**로 정리한 설계 예시이며, 이 구성의 전체 실행은 아직 검증하지 않았다.

## 1. 무엇을 증명하려는가

핵심 질문은 두 가지다. **똑같이 물으면 같은 SQL이 나오는가?** 그리고 **용어나 어순이 달라도 같은 뜻이라면 같은 데이터를 돌려주는가?** SQL 원문과 업무 조건, 반환 행, 사용자 답변을 나눠 평가한다.

| 평가 항목 | 목표 | 12월 18일 결과 |
|---|---:|---|
| 동일 질문의 SQL 원문 일치율 | 100% | **100%** · `SHOWSQL` 10회 중 첫 원문과 이후 9건 모두 일치 |
| 표현별 표준화 정확도 | 100% | **80%** · 조건값은 5/5, 지표와 집계까지 포함하면 4/5 |
| 생성 SQL의 업무 조건 일치율 | 100% | **100%** · 다섯 표현 모두 조인·필터·집계 일치 |
| 기준 SQL 대비 결과 일치율 | 100% | **100%** · 다섯 SQL 모두 6,063,776.96 반환 |
| 근거 없는 값·단위가 포함된 최종 답변 비율 | 0% | **50%** · 지침 변경 전후 실제 응답 4개 중 2개에 원화 단위 추가 |

“총 구매금액”에서는 사전이 지표와 집계를 찾지 못했지만 SQL Tool은 정확히 합산했다. 반대로 올바른 조회 금액에 모델이 “원”을 붙인 답변도 있었다. 따라서 사전 해석, SQL, 답변을 별도로 평가했다. 마지막 지표는 전체 Agent 요청 5회 중 응답이 없던 1회를 제외한 수치이며, 같은 오류 답변이 두 번 전달된 사례를 포함한다.

쿼리 재사용과 실제 DB 실행 여부는 DB 처리 영역으로 구분한다. 반복 요청에서 새 SQL을 확인할 수 없으면 원문 일치율의 분모에서 제외한다. [산식·문장별 결과·기준 SQL](./docs/EVALUATION.md)과 [전체 Agent 시험](./docs/VALIDATION.md)을 각각 확인할 수 있다.

표준화 사전과 상품 후보는 사용자 정의 Tool (PL/SQL 함수)로 조회한다. `POC_N3_EXEC_FN`은 저장한 원문과 표준화 결과를 `QUERY` (자연어 입력)로 구성하고 `DBMS_CLOUD_AI_AGENT.RUN_TOOL`로 SQL Tool을 호출한다. Oracle Select AI가 SQL을 생성하고 실행하며, Team에 등록한 순서에 따라 Task가 진행된다.

조회 범위는 SH의 상품, 판매, 고객, 국가, 날짜와 기존 업무 메타정보다. 원천에 없는 정보와 환율 변환은 포함하지 않는다. 문서의 질문 5개는 실행 예시이며, 지원 범위 안의 다른 표현과 조회 조건도 질문할 수 있다. 실제 정확성은 질문 유형별 기준 SQL로 확인한다.

## 2. 질문에서 조회 결과까지

> 미국 여성 고객의 야구용품 매출액 합계를 전체 판매기간 기준으로 알려줘.

`SELECT AI AGENT`로 받은 질문을 `POC_N3_CHAIN_TEAM`이 처리한다. 그림의 왼쪽은 **Agent (수행 주체)**, 오른쪽은 **Task (업무)**와 **Tool (사용 도구)**이다. 그림의 금액은 독립 기준 SQL로 확인한 예시다.

[![SELECT AI AGENT 질문부터 표준화, 조회, 검토를 거쳐 최종 답변까지](./diagrams/question-flow.svg)](./diagrams/question-flow.svg)

`POC_N3_STANDARD_TOOL`이 표준화 사전을 조회해 미국·여성·야구용품을 각각 `United States of America`, `F`, `Baseball`로 변환한다. `POC_N3_EXECUTE_TOOL`은 저장된 값이 표준화 시점과 일치하는지 검사한 뒤 원문과 기준값을 `QUERY` (자연어 입력)에 담는다.

`POC_N3_SALES_SQL`은 `RUNSQL` (SQL 생성·실행·결과 반환)을 수행한다. `POC_N3_REVIEW_TOOL`은 같은 실행에서 저장한 입력과 실제 결과를 대조한다. [Task별 입력과 출력](./docs/QUESTION_TO_ANSWER.md)에서 마지막 금액이 어디에서 왔는지 확인할 수 있다.

## 3. 누가 어떤 일을 하는가

**Team (실행 단위) 1개에 Agent (수행 주체) 3개와 Task (업무) 3개를 등록한다.** 각 Agent가 Task를 하나씩 맡는다. 예를 들어 `POC_N3_QUERY`는 조회를 담당하는 Agent이고 `POC_N3_QUERY_TASK`는 이 Agent가 수행하는 Task다.

| 순서 | Agent (수행 주체) | Task (업무) | Tool (사용 도구) |
|---|---|---|---|
| 01 | `POC_N3_STANDARD` (표준화 담당) | `POC_N3_STANDARD_TASK` (질문 표준화) | `POC_N3_STANDARD_TOOL` |
| 02 | `POC_N3_QUERY` (조회 담당) | `POC_N3_QUERY_TASK` (데이터 조회) | `POC_N3_EXECUTE_TOOL` |
| 03 | `POC_N3_REVIEW` (검토 담당) | `POC_N3_REVIEW_TASK` (실제 결과 검토) | `POC_N3_REVIEW_TOOL` |

[![Agent, Task, Tool과 실제 Oracle 객체명](./diagrams/architecture.svg)](./diagrams/architecture.svg)

Team의 `process` 값은 `sequential` (순차 실행)이다. 상품 후보가 여러 개일 때만 Human Tool (사용자 선택 요청)과 `POC_N3_CONFIRM_TOOL` (후보 ID 검사)을 사용하도록 구성했다. 실제 사용자의 응답 후 재개하는 경로는 추가 검증이 필요하다.

[구조와 역할](./docs/ARCHITECTURE.md)에서 `CREATE_AGENT`, `CREATE_TASK`, `CREATE_TOOL`, `CREATE_TEAM`의 역할과 비교용 Supervisor Agent (위임 담당) 구성을 확인할 수 있다.

## 4. 데이터·표준화·메타정보·메모리

원천 데이터와 사전·메타 테이블은 기존 LAB 자산을 읽어 재사용한다. 표준화 사전은 표현과 실제 값을 연결하고, 메타정보는 데이터셋·지표·집계·필드·조인을 설명한다.

`state_variables` (실행 상태 변수)에 원문과 표준화 결과를 보관한다. `SET_VARIABLE` (저장)과 `GET_VARIABLE` (읽기)로 문맥을 전달한다. SQL Tool이 기준값을 받도록 `POC_N3_EXEC_FN`이 직접 `QUERY`를 구성한다. 시험에서는 전달된 문맥과 실제 Tool 입력, 반환 행과 독립 기준 SQL의 결과를 각각 대조한다.

Agent 대화 문맥과 실행 중 상태는 Oracle 기능을 활용한다. 별도의 요청 상태 머신이나 영속 정답 캐시는 만들지 않는다. [데이터와 메모리](./docs/DATA_AND_MEMORY.md)에서 기존 표준화·메타 테이블과 상태 전달을 자세히 설명한다.

### 사용자 정의 표준화 테이블을 참조하는 Agent 구현 시 주의사항

**조회 금액이 맞아도 사전에서 필요한 용어를 모두 찾았는지 확인해야 한다.** LAB에서 “총 구매금액”은 매출액과 합계 힌트가 모두 빠졌지만 SQL Tool이 올바른 합계를 계산했다. 다섯 질문 중 사전에서 조건·지표·집계를 모두 찾은 질문은 4개였고, 기준 SQL과 금액이 일치한 질문은 5개였다.

| 확인할 곳 | 점검할 내용 |
|---|---|
| `POC_N3_STANDARD_TOOL` (표준화) | 국가·성별·상품 분류는 원천 값에, 매출액·합계는 지표와 집계에 연결됐는가? 같은 이름의 상품이 여러 개라면 사용자가 선택했는가? |
| `POC_N3_EXECUTE_TOOL` (조회) | 저장한 문맥을 검증했는가? 실제 `QUERY`에 원문과 확정값이 들어 있고 “제외”, “월별” 같은 조건이 남아 있는가? |
| `POC_N3_REVIEW_TOOL` (검토) 및 결과 시험 | 같은 실행에서 반환한 행으로 답했는가? 독립 기준 SQL과 행 수·금액·집계 단위가 일치하는가? |

[구현 주의사항과 사전 점검 SQL](./docs/STANDARDIZATION_GUIDE.md)에서 별칭 중복, 누락된 조건, 사용자 선택, 조회 권한과 사전 변경 전후의 시험 방법을 확인할 수 있다.

## 5. 직접 실행하기

다음은 `POC_N3_*`가 배치된 LAB에서 새 세션으로 조회하는 예다. 기존 LAB의 실행 절차는 [실행 가이드](./docs/RUNBOOK.md)를 따른다. 아래 명령은 세션에서 사용할 Team을 선택하며, 배포된 Team의 구성을 변경하지 않는다.

```sql
-- ==========================================================
-- Team (실행 단위) 선택
-- POC_N3_CHAIN_TEAM이 이미 배치되고 활성화된 세션에서 실행
-- ==========================================================
BEGIN
  DBMS_CLOUD_AI.SET_PROFILE('POC_N3_AGENT_PROFILE');

  DBMS_CLOUD_AI_AGENT.SET_TEAM(
    team_name => 'POC_N3_CHAIN_TEAM'
  );
END;
/

SELECT DBMS_CLOUD_AI_AGENT.GET_TEAM() AS current_team
  FROM dual;

SELECT AI AGENT 상품번호 129의 상품 ID와 상품명, 정가를 한 행으로 조회해줘;
```

다음 다섯 문장은 기능별 사용 예다. 각 문장의 검증 범위는 [실행 가이드](./docs/RUNBOOK.md)에서 확인할 수 있다.

1. 프로 메이플 배트의 상품 ID와 상품명과 정가를 조회해줘.
2. 미국 여자 고객이 구매한 야구용품의 매상 합계를 조회해줘.
3. Team shirt의 상품 ID와 상품명과 정가를 조회해줘.
4. 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL만 작성해줘. 실행하지 말아줘.
5. 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL을 설명해줘. 실행하지 말아줘.

조회 결과가 0행이면 “조회 조건에 해당하는 데이터가 없습니다. 요청하신 정보가 현재 허용된 조회 범위에 없을 수도 있습니다.”라고 안내한다. COUNT=0은 0으로, SUM=NULL은 유효한 집계값이 없는 경우로 처리한다. SQL·연결 오류는 별도로 보고한다. 이 구분은 DB 함수에서 합성 응답으로 검증했다. 기본 순차 경로의 최종 답변까지 확인하는 시험은 남아 있다.

설치 전제, 단독 Tool 시험, 결과 대조와 사용자 확인은 [실행 가이드](./docs/RUNBOOK.md)를 따른다.

## 6. 프로그램과 검증 결과

[프로그램 설명](./docs/PROGRAMS.md)에 각 SQL과 함수, 기본 기능과 사용자 정의 기능을 구분했다. 모든 새 SQL에는 설명 주석이 있다. [검증 결과](./docs/VALIDATION.md)는 실제 Oracle Tool 입력·action·출력과 기준 SQL을 근거로 작성하며, 이전 Gate 시험을 현재 구조의 통과 근거로 사용하지 않는다.

| 문서 | 내용 |
|---|---|
| [평가 지표와 결과](./docs/EVALUATION.md) | 동일 질문의 SQL 일관성, 다섯 가지 표현의 표준화와 결과 비교 |
| [질문 하나 따라가기](./docs/QUESTION_TO_ANSWER.md) | 표준화 → 조회 → 검토 및 답변 |
| [구조와 역할](./docs/ARCHITECTURE.md) | Team·Agent·Task·Tool과 실제 객체명 |
| [데이터와 메모리](./docs/DATA_AND_MEMORY.md) | 원천, 표준화, 메타정보, Oracle 상태 변수 |
| [표준화 테이블 참조 시 주의사항](./docs/STANDARDIZATION_GUIDE.md) | 별칭·상품 후보 처리, SQL Tool 입력 검증, 사전 점검 SQL |
| [실행 가이드](./docs/RUNBOOK.md) | 준비·설치·직접 실행·단독 시험·결과 확인 |
| [프로그램 설명](./docs/PROGRAMS.md) | SQL별 설명과 함수 역할 |
| [SQL 스크립트](./docs/NATIVE_SQL.md) | Task 3개로 구성한 설계 예시와 LAB 검증본 링크 |
| [검증 결과](./docs/VALIDATION.md) | 현재 시험 결과와 남은 항목 |
| [12월 18일 구조 재검토](./docs/FRAMEWORK_REVIEW_20261218.md) | 표준화 전달과 결과 검토에서 발견한 오류, 조치와 남은 한계 |
| [이전 Gate 구현](./docs/LEGACY_GATE_V2.md) | 보존 소스와 현재 구현의 차이 |

[상위 Select AI Agent 문서](../README.md)
