# Oracle Select AI Agent로 판매 이력 조회하기

[평가 지표와 결과](./docs/EVALUATION.md) · [구조도와 객체명](./docs/ARCHITECTURE.md) · [실행 가이드](./docs/RUNBOOK.md) · [시험 기록](./docs/VALIDATION.md)

사용자가 한국어로 질문하면 Oracle Select AI Agent가 기존 표준화 사전과 메타정보를 읽고, Oracle 기본 SQL Tool이 판매 이력을 조회한다. 이번 POC에서 실행한 질문이다.

~~~sql
SELECT AI AGENT 미국 여성 고객의 야구용품 매출액 합계를 전체 판매기간 기준으로 알려줘;
~~~

**반환값은 6,063,776.96이다.** Oracle의 `RUNSQL`이 반환한 매출액과 최종 답변이 독립 기준 SQL의 결과와 일치했다. 상품번호 129도 상품명 `Pro Maple Bat`과 정가 `192.99`까지 확인했다. SH 원천에 통화 컬럼이 없어 임의로 단위를 붙이지 않는다.

2026년 12월 18일 LAB에서 Oracle AI Database 23.26.4.0.0과 `granite4.1:8b`를 사용했다. 이 문서의 기준은 `POC_N3_CHAIN_TEAM`이다. 루트의 `POC_V2_*` 객체와 [이전 Gate 시험](./docs/VALIDATION_GATE_V2.md)은 별도 구성이다.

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

Oracle 기본 기능을 먼저 사용하고 표준화 사전·상품 후보 조회처럼 업무에 필요한 부분만 사용자 정의 PL/SQL Tool로 보완한다. 사용자 정의 어댑터는 저장한 표준 문맥을 자연어 QUERY로 구성해 Oracle RUN_TOOL로 기본 SQL Tool을 호출한다. SQL 생성·실행과 Team 순서는 Oracle 기능이 맡는다.

조회 범위는 SH의 상품, 판매, 고객, 국가, 날짜와 기존 업무 메타정보다. 원천에 없는 정보와 환율 변환은 포함하지 않는다. 문서의 질문 5개는 실행 예시이며, 지원 범위 안의 다른 표현과 조회 조건도 질문할 수 있다. 실제 정확성은 질문 유형별 기준 SQL로 확인한다.

## 2. 질문이 답변이 되는 과정

> 미국 여자 고객이 구매한 야구용품의 매상 합계를 조회해줘.

표준화 Tool은 “미국”을 실제 국가값 United States of America, “여자”를 F, “야구용품”을 Baseball에 연결한다. “매상”은 매출액 지표라는 질문 용어 정보도 읽는다. 원문과 확정 기준값, 상품 후보와 업무 메타정보를 하나의 JSON으로 저장한다.

전체 JSON은 Oracle 상태 변수에 보존하고, 표준화 Worker에는 상태·문맥 ID·revision·전체 UTF-8 문맥의 SHA-256 확인값만 반환한다. 사용자 확인이 필요한 경우에는 실제 상품 후보도 반환한다. 다음 Worker가 읽은 전체 JSON과 확인값을 실행 이력에서 대조한다. 이 검사는 SQL Tool 입력에 실제 기준값을 사용했는지 확인하는 검사와 별개다.

조회 Worker의 문맥 조회 Tool은 Oracle GET_VARIABLE로 이 JSON을 읽는다. 다음 Task는 EXECUTE_TOOL에 **P_ACTION=RUNSQL**만 전달한다. 어댑터가 저장 문맥과 읽기 확인값을 검증하고 기본 SQL Tool에 **자연어 QUERY와 ACTION=RUNSQL**을 전달한다. 모델이 확정값을 다시 적는 과정의 누락을 줄인다. QUERY 인수에 SELECT AI RUNSQL 문장이나 Agent가 직접 작성한 SQL을 넣는 구조가 아니다.

![질문 처리 흐름](./diagrams/question-flow.svg)

RUNSQL은 Oracle Select AI가 SQL을 생성하고 실행해 결과를 돌려주는 action이다. SHOWSQL은 SQL 작성, EXPLAINSQL은 SQL 설명에 사용한다. SHOWSQL을 먼저 호출하는 절차나 별도의 승인 SQL 실행 절차를 기본 Task에 추가하지 않았다.

자세한 입력·출력과 검증 지점은 [질문 하나 따라가기](./docs/QUESTION_TO_ANSWER.md)에 있다.

## 3. 누가 어떤 일을 하는가

![Oracle Agent 구조](./diagrams/architecture.svg)

검증된 기본 경로는 **Oracle sequential Team, 고유 Worker 3개, Task 4개**다. 조회 Worker의 문맥 읽기와 SQL 호출을 별도 Task로 나눈다. 표준화 Worker는 사전과 실제 상품을 확인하고, 조회 Worker는 문맥을 읽어 기본 SQL Tool을 호출한다. 검토 Worker는 전달된 실제 결과와 요청을 대조하고 안내 범위를 명시한다. 실행 순서는 Oracle Select AI Agent가 담당한다. Supervisor 1개를 추가한 동적 위임 경로는 비교용으로 남기며 미통과 상태다.

| Oracle 기능 | 현재 구현 |
|---|---|
| 사용자 진입 | SELECT AI AGENT 사용자 질문 |
| 세션 Team 선택 | DBMS_CLOUD_AI_AGENT.SET_TEAM |
| Agent·Task·Team 정의 | CREATE_AGENT / CREATE_TASK / CREATE_TEAM |
| 기본 SQL Tool | CREATE_TOOL, tool_type=SQL |
| 사전/문맥 Tool | CREATE_TOOL, function=사용자 정의 PL/SQL 함수 |
| Worker 간 상태 전달 | SET_VARIABLE / GET_VARIABLE의 state_variables |
| 실제 호출 확인 | USER_AI_AGENT_TEAM/TASK/TOOL_HISTORY |

이 구현은 기존 POC_V2_GATE.run/resume을 진입점으로 사용하지 않는다. [구조와 역할](./docs/ARCHITECTURE.md)에 각 Tool·Task의 이름과 검토 한계를 설명했다.

## 4. 데이터·표준화·메타정보·메모리

원천 데이터와 사전·메타 테이블은 기존 LAB 자산을 읽어 재사용한다. 표준화 사전은 표현과 실제 값을 연결하고, 메타정보는 데이터셋·지표·집계·필드·조인을 설명한다.

표준화 문맥은 Oracle의 실행 범위 변수에 저장한다. 다음 Worker는 작은 PL/SQL Tool로 이 값을 읽어 모델에 보여 준다. **변수에 저장하는 것만으로 기본 SQL Tool에 자동 주입되지는 않는다.** 어댑터가 확정값을 QUERY에 넣고 실제 입력을 보존한다. 검토 Worker는 모델의 요약 대신 저장된 원시 결과를 읽으며, 시험은 입력·결과 해시와 기준 SQL을 대조한다.

Agent 대화 문맥과 실행 중 상태는 Oracle 기능을 활용한다. 별도의 요청 상태 머신이나 영속 정답 캐시는 만들지 않는다. [데이터와 메모리](./docs/DATA_AND_MEMORY.md)에서 기존 표준화·메타 테이블과 상태 전달을 자세히 설명한다.

## 5. 직접 실행하기

다음은 `POC_N3_*`가 배치된 LAB에서 새 세션으로 조회하는 예다. 처음 구성하는 환경에서는 [실행 가이드](./docs/RUNBOOK.md)의 준비 사항과 [SQL 원문](./docs/NATIVE_SQL.md)을 먼저 확인한다.

~~~sql
BEGIN
  DBMS_CLOUD_AI.SET_PROFILE('POC_N3_AGENT_PROFILE');
  DBMS_CLOUD_AI_AGENT.SET_TEAM(team_name => 'POC_N3_CHAIN_TEAM');
END;
/
SELECT AI AGENT 상품번호 129의 상품 ID와 상품명, 정가를 한 행으로 조회해줘;
~~~

다음 다섯 문장은 기능별 사용 예다. 각 문장의 검증 범위는 [실행 가이드](./docs/RUNBOOK.md)에서 확인할 수 있다.

1. 프로 메이플 배트의 상품 ID와 상품명과 정가를 조회해줘.
2. 미국 여자 고객이 구매한 야구용품의 매상 합계를 조회해줘.
3. Team shirt의 상품 ID와 상품명과 정가를 조회해줘.
4. 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL만 작성해줘. 실행하지 말아줘.
5. 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL을 설명해줘. 실행하지 말아줘.

실제 빈 결과에는 “조회 조건에 해당하는 데이터가 없습니다. 요청하신 정보가 현재 허용된 조회 범위에 없을 수도 있습니다.”라고 안내한다. COUNT=0은 0으로, SUM=NULL은 유효한 집계값이 없는 경우로 처리한다. SQL·연결 오류는 별도로 보고한다. 이 구분은 DB 함수에서 합성 응답으로 검증했다. 기본 순차 경로의 최종 답변까지 확인하는 시험은 남아 있다.

설치 전제, 단독 Tool 시험, 결과 대조와 사용자 확인은 [실행 가이드](./docs/RUNBOOK.md)를 따른다.

## 6. 프로그램과 검증 결과

[프로그램 설명](./docs/PROGRAMS.md)에 각 SQL과 함수, 기본 기능과 사용자 정의 기능을 구분했다. 모든 새 SQL에는 설명 주석이 있다. [검증 결과](./docs/VALIDATION.md)는 실제 Oracle Tool 입력·action·출력과 기준 SQL을 근거로 작성하며, 이전 Gate 시험을 현재 구조의 통과 근거로 사용하지 않는다.

| 문서 | 내용 |
|---|---|
| [평가 지표와 결과](./docs/EVALUATION.md) | 동일 질문의 SQL 일관성, 다섯 가지 표현의 표준화와 결과 비교 |
| [질문 하나 따라가기](./docs/QUESTION_TO_ANSWER.md) | 표준화 → 상태 전달 → 기본 SQL Tool → 답변 |
| [구조와 역할](./docs/ARCHITECTURE.md) | Supervisor·Worker·Task·Tool과 Oracle 기능 매핑 |
| [데이터와 메모리](./docs/DATA_AND_MEMORY.md) | 원천, 표준화, 메타정보, Oracle 상태 변수 |
| [실행 가이드](./docs/RUNBOOK.md) | 준비·설치·직접 실행·단독 시험·결과 확인 |
| [프로그램 설명](./docs/PROGRAMS.md) | SQL별 설명과 함수 역할 |
| [SQL 원문](./docs/NATIVE_SQL.md) | LAB에서 사용한 순차 Team의 SQL 파일 9개와 설명 주석 |
| [검증 결과](./docs/VALIDATION.md) | 현재 시험 결과와 남은 항목 |
| [12월 18일 구조 재검토](./docs/FRAMEWORK_REVIEW_20261218.md) | 표준화 전달과 결과 검토에서 발견한 오류, 조치와 남은 한계 |
| [이전 Gate 구현](./docs/LEGACY_GATE_V2.md) | 보존 소스와 현재 구현의 차이 |

[상위 Select AI Agent 문서](../README.md)
