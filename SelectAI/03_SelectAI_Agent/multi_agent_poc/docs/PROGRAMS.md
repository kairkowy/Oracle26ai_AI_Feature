# Oracle 기능과 POC 프로그램

[POC 소개](../README.md) · [실행](./RUNBOOK.md)

## SQL 파일별 역할

[SQL 설계 예시](./NATIVE_SQL.md)는 Agent 3개가 표준화, 조회, 검토를 한 단계씩 수행하도록 구성했다. 기존 LAB과 동일한 환경을 재현할 때는 [검증 당시 스크립트](https://github.com/kairkowy/Oracle26ai_AI_Feature/blob/13c6dfb40c05715b3e7945304d7e52182c658ab2/SelectAI/03_SelectAI_Agent/multi_agent_poc/docs/NATIVE_SQL.md)를 사용한다.

| 파일 | 설명 |
|---|---|
| [native/install.sql](./NATIVE_SQL.md#installsql) | 최초 설치 00→01→02→03→07. 설치 뒤 Team 비활성화 |
| [00_precheck.sql](./NATIVE_SQL.md#00_prechecksql) | 기존 데이터·사전·메타·기준 프로파일 및 Oracle 변수 API 사전 확인 |
| [01_profiles.sql](./NATIVE_SQL.md#01_profilessql) | 기존 연결 구성을 복제하고 새 Agent/SQL 프로파일 4개 생성 |
| [02_context_tools.sql](./NATIVE_SQL.md#02_context_toolssql) | POC_N3_CTX 패키지와 Tool 함수. 사전·문맥·후보·기본 SQL Tool 어댑터·실제 결과 연결 |
| [03_agents.sql](./NATIVE_SQL.md#03_agentssql) | Tool 6개, Agent 3개, 기본 Task 3개 생성. 비교·진단용으로 Supervisor Agent 1개, Task 1개, Team 2개 추가 |
| [04_set_session.sql](./NATIVE_SQL.md#04_set_sessionsql) | POC_N3_CHAIN_TEAM 활성화 및 현재 세션 선택 |
| [05_examples.sql](./NATIVE_SQL.md#05_examplessql) | 사용자 질문 5개, SQL Tool 단독 진단 예. 자동 일괄 실행하지 않음 |
| [06_inspect.sql](./NATIVE_SQL.md#06_inspectsql) | 실제 Team/Task/Tool 이력과 독립 상품·판매 기준 SQL |
| [07_sequential_diagnostic.sql](./NATIVE_SQL.md#07_sequential_diagnosticsql) | 표준화 → 조회 → 검토 순으로 기본 Team 생성 |

SQL별 목적과 처리 주석을 소스에 포함했다. 최초 설치 스크립트이며 기존 동명 객체를 삭제/교체하는 마이그레이션은 아니다.

## Tool과 PL/SQL 함수

| Tool | 함수 또는 Oracle 기능 | 역할 |
|---|---|---|
| POC_N3_STANDARD_TOOL | STANDARD_FN → CTX.standardize/control_receipt | 기존 사전 조회, 전체 문맥 저장, ID/revision/SHA-256 반환 |
| POC_N3_CONFIRM_TOOL | CONFIRM_FN → CTX.confirm_product | 제시한 실제 후보 ID 검사, 현재 후보 축소, revision 증가 |
| POC_N3_EXECUTE_TOOL | EXEC_FN → CTX.execute_sql | 저장된 문맥의 상태와 해시 검증, 자연어 QUERY 구성, Oracle RUN_TOOL 호출, 실제 결과 보존 |
| POC_N3_REVIEW_TOOL | REVIEW_FN → CTX.review_observation | 같은 문맥에 속한 실제 SQL Tool 입력·출력 읽기와 제한적 검토 |
| POC_N3_PRODUCT_SQL | CREATE_TOOL(tool_type=SQL) | 상품 기준정보용 Select AI actions |
| POC_N3_SALES_SQL | CREATE_TOOL(tool_type=SQL) | 판매·고객·국가·날짜 분석용 Select AI actions |

기본 SQL Tool의 함수는 DBMS_CLOUD_AI_AGENT.sql_tool이다. 기본 SQL Tool의 인수는 TOOL_NAME, 자연어 QUERY, ACTION이다. 사용자 정의 어댑터 인수는 P_ACTION만이다. RUN_TOOL은 기존 Oracle Tool을 호출하는 공식 API이며 RUN_TEAM을 반복하는 외부 Agent 제어기가 아니다.

## 프로파일

새 프로파일 4개 AGENT_PROFILE, SUP_PROFILE, PRODUCT_PROFILE, SALES_PROFILE의 모델은 모두 service-ollama의 **granite4.1:8b**다. POC_N3_ 접두어를 사용한다. 기존 POC_AI_PROFILE의 모델과 원천 데이터는 변경하지 않는다. SQL 객체 범위는 상품 PRODUCTS, 판매 PRODUCTS/SALES/CUSTOMERS/COUNTRIES/TIMES다.

SQL 프로파일은 case_sensitive_values=true와 constraints/comments/annotations/enforce_object_list를 사용한다. 실제 DB 값 대소문자, 국가·성별·상품분류 컬럼, 매출액 컬럼을 안내한다. 이전 생성문에서 UPPER(국가명)과 혼합 대소문자 리터럴 비교가 일치하지 않는 현상을 확인해 보완했다. 이것은 SHOWSQL 진단 결과이며 당시 RUNSQL 실행문과 동일하다고 단정하지 않는다. object_list는 DB 권한 통제 전체를 대신하지 않는다.

conversation=false, Agent short_term_memory_length=30, Team long_term_memory_length=1을 사용한다. 임시 16K 별칭과 다른 모델 비교는 기본 구성에 채택하지 않았다.

## 시험 프로그램과 한계

아래는 [LAB 검증본](https://github.com/kairkowy/Oracle26ai_AI_Feature/blob/13c6dfb40c05715b3e7945304d7e52182c658ab2/SelectAI/03_SelectAI_Agent/multi_agent_poc/docs/NATIVE_SQL.md)에 사용한 시험 프로그램이다. 설계 예시를 시험할 때는 해당 구성의 Task와 Tool 목록에 맞춰 판정 조건을 갱신해야 한다. [실행별 결과](../native/tests/results/native-chain-20261218.json)와 [평가 지표](./EVALUATION.md)에서 판정 범위를 확인할 수 있다.

- `context-contracts.cjs`는 실제 사전, 문맥, 후보 선택과 문맥의 무결성에 대한 DB 함수 검사 20건을 수행한다.
- `observation-contracts.cjs`는 LAB 세션 변수에 합성한 SQL Tool 응답을 넣어 검토와 재호출 처리 26건을 검사한다. 모델을 호출하지 않는다.
- `direct-agent.cjs`는 실제 SELECT AI AGENT를 실행한다. 전체 문맥과 결과 해시, SQL Tool 입력 및 반환 행을 확인하고 기준 SQL과 대조한다.
- `evidence.cjs`는 같은 실행의 Task와 필수 Tool의 소속, 실제 완료 여부, 사용자 답변에 포함된 값과 상품명을 검사한다. 문장 전체의 의미나 모든 행의 상호 관계까지 판정하지 않는다. `evidence.test.cjs`는 이 판정기의 오프라인 회귀 검사다.

검토 함수는 새로운 SQL을 생성/실행하지 않는다. 기본 RUNSQL 앞에 SHOWSQL을 강제하지 않는다. 전체 SQL 의미 검증이나 모든 질문에 대한 정확성을 보장하지 않는다.

공식 참조: [Agent 패키지와 RUN_TOOL](https://docs.oracle.com/en-us/iaas/autonomous-database-serverless/doc/dbms-cloud-ai-agent-package.html), [Select AI 프로파일](https://docs.oracle.com/en-us/iaas/autonomous-database-serverless/doc/dbms-cloud-ai-package.html), [런타임 변수](https://docs.oracle.com/en-us/iaas/autonomous-database-serverless/doc/runtime-configuration-teams.html).
