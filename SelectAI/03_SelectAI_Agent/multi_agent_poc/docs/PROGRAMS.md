# Oracle Select AI Agent 프로그램

[고객 구현 가이드](./IMPLEMENTATION_GUIDE.md) · [POC 소개](../README.md) · [실행 가이드](./RUNBOOK.md) · [전체 SQL](./NATIVE_SQL.md)

`multi_agent_poc` 폴더의 [설치 스크립트](../install.sql)와 [질문 예시](../05_examples.sql)는 `hybrid/` 아래의 파일을 호출한다. 선행 사전과 함수, 업무 메타정보, 상품 Annotation은 [별도 준비 SQL 6개](../reference_data/README.md)로 관리한다. 아래 표의 번호는 [SQL 원문](./NATIVE_SQL.md)의 절 번호다. 처음 설치할 때는 [공유 Profile 준비 여부](./RUNBOOK.md#4-다른-실습-환경에서-처음-설치하기)부터 확인한다.

| 문서 절 | 소스 | SQL 보기 | 역할 |
|---:|---|---|---|
| 1 | [install.sql](../hybrid/install.sql) | [신규 환경에 설치하기](./NATIVE_SQL.md#installsql) | 선행 조건을 검사하고 사전에 표현을 추가한다. PL/SQL 컴파일 상태를 확인한 다음 Tool, Agent, Task, Team을 등록한다. 기존 LAB에는 재실행하지 않는다. |
| 2 | [00_precheck.sql](../hybrid/00_precheck.sql) | [기존 데이터와 선행 객체 점검](./NATIVE_SQL.md#00_prechecksql) | SH와 사전, 메타정보, Profile 및 필수 API를 확인한다. 같은 이름의 H3 객체가 있으면 중단한다. |
| 3 | [01_profiles.sql](../hybrid/01_profiles.sql) | [Profile (모델과 조회 범위) 준비](./NATIVE_SQL.md#01_profilessql) | 선택 단계다. 세 Profile이 모두 없는 별도 환경에서 기존 POC_AI_PROFILE과 모델 연결을 확인한 뒤 설치 전에 실행한다. |
| 3a | [01a_metric_terms.sql](../hybrid/01a_metric_terms.sql) | [사전에 판매 지표 표현 등록](./NATIVE_SQL.md#01a_metric_termssql) | 기존 사전의 키와 뜻을 유지하고 누락된 표현만 추가한 뒤 커밋한다. 신규 설치와 기존 H3 업데이트가 함께 사용한다. |
| 4 | [02_context_tools.sql](../hybrid/02_context_tools.sql) | [표준화, SQL Tool 호출 및 결과 검토 구현](./NATIVE_SQL.md#02_context_toolssql) | POC_H3_CTX의 패키지 명세와 본문, Function Tool에 연결할 PL/SQL 함수 네 개를 생성한다. |
| 5 | [03_agents.sql](../hybrid/03_agents.sql) | [Tool, Agent, Task 등록](./NATIVE_SQL.md#03_agentssql) | Function Tool 네 개와 SQL Tool 두 개를 등록한다. Agent 세 개가 각각 한 Task를 맡는다. |
| 6 | [07_sequential_diagnostic.sql](../hybrid/07_sequential_diagnostic.sql) | [Team (순차 실행 단위) 등록](./NATIVE_SQL.md#07_sequential_diagnosticsql) | 표준화 → 조회 → 검토 순서로 세 Task를 연결한다. |
| 7 | [04_set_session.sql](../hybrid/04_set_session.sql) | [현재 세션에서 Team 선택](./NATIVE_SQL.md#04_set_sessionsql) | Agent용 Profile과 POC_H3_CHAIN_TEAM을 사용한다. |
| 8 | [05_examples.sql](../hybrid/05_examples.sql) | [사용자 질문 실행](./NATIVE_SQL.md#05_examplessql) | 한 번에 한 문장씩 선택해 주석을 해제한다. 상품 선택은 실제 후보 목록과 같은 대화가 필요하다. |
| 9 | [06_inspect.sql](../hybrid/06_inspect.sql) | [실행 이력과 기준 SQL 대조](./NATIVE_SQL.md#06_inspectsql) | 대상 실행 ID로 세 Task와 Tool 행을 조회한다. 상품과 매출의 독립 기준 SQL도 포함한다. |
| 10 | [08_product_lookup.sql](../hybrid/08_product_lookup.sql) | [한글 상품명과 판매 기준값 확인](./NATIVE_SQL.md#08_product_lookupsql) | 기존 상품 사전의 한글 표현, 상품 후보 수, ID와 정가, 독립 매출 기준값을 확인한다. 기존 데이터를 읽으며 Agent는 호출하지 않는다. |
| 별도 | [upgrade_metrics.sql](../hybrid/upgrade_metrics.sql) | [기존 H3에 지표 검토 추가](./NATIVE_SQL.md#upgrade_metricssql) | 기존 H3 설치에서 한 번 실행한다. 사전 표현을 등록하고 PL/SQL 패키지와 함수만 교체한다. |

## PL/SQL 함수와 Oracle 기능의 연결

| Function Tool | 연결 함수 | POC_H3_CTX 내부 처리 |
|---|---|---|
| `POC_H3_STANDARD_TOOL` | `POC_H3_STANDARD_FN` | `active_request`로 원문을 확인한다. `standardize`가 질문·조건·지표·메타정보를 저장하고 `control_receipt`가 문맥 ID와 SHA-256 확인값을 반환한다. 단일 지표는 `metric_plan`에 열과 집계, 상품 순위의 정렬 기준과 개수를 담는다. |
| `POC_H3_CONFIRM_TOOL` | `POC_H3_CONFIRM_FN` | `confirm_product`가 사용자 선택을 실제 후보 ID와 대조한 뒤 문맥 버전을 올린다. |
| `POC_H3_EXECUTE_TOOL` | `POC_H3_EXEC_FN` | `execute_sql`이 문맥을 대조하고 `native_query`로 자연어 입력을 만들어 `DBMS_CLOUD_AI_AGENT.RUN_TOOL`을 호출한다. |
| `POC_H3_REVIEW_TOOL` | `POC_H3_REVIEW_FN` | `active_request`로 같은 실행인지 확인한다. `review_observation`이 저장된 요청과 결과를 대조한다. 단일 지표의 `RUNSQL`은 `verify_metric`으로 대화 이력을 연결하고 `metric_error`로 SQL을 확인한다. 상품 순위는 `ranked_rows`에서 반환 행을 정렬한다. |

`DBMS_CLOUD_AI_AGENT.CREATE_TOOL`로 등록한 두 SQL Tool은 Oracle Select AI에 SQL 생성과 실행을 맡긴다. `POC_H3_PRODUCT_SQL`은 상품, `POC_H3_SALES_SQL`은 판매·고객 조건이 있는 질문을 담당한다. [객체 연결과 호출 이유](./ARCHITECTURE.md)에서 Task별 경계를 설명한다.

상품 별칭이 있으면 `POC_STANDARD.scan_question`과 `POC_PRODUCT_RESOLVE`를 차례로 사용한다. `build_guide`는 실제 상품 ID를 전달하고 `native_query`는 해당 ID를 조회 조건으로 지정한다. [상품 한글명·동의어 검색](./PRODUCT_SYNONYM_GUIDE.md)을 참고한다.

## 재검증 프로그램

| 파일 | 검증 범위 |
|---|---|
| [run.cjs](../hybrid/tests/run.cjs) | 새 세션에서 함수 시험, SHOWSQL 비교 또는 SELECT AI AGENT 실행을 선택한다. |
| [product-lookup.cjs](../hybrid/tests/product-lookup.cjs) | 보존된 한글 표현 144개와 현행 사전을 대조하고 검색 함수 및 복합 질문의 표준화 결과를 검사한다. |
| [contracts.cjs](../hybrid/tests/contracts.cjs) | 실제 사전과 PL/SQL을 호출한다. 검토 단계의 예외와 경계값은 합성한 SQL Tool 출력으로 재현한다. |
| [evidence.cjs](../hybrid/tests/evidence.cjs) | 실행별 Task와 Tool, 요청·응답, 기준 행, 표시 문자열과 최종 답변을 대조한다. |

[함수 시험 및 전체 Agent 실행 결과](./VALIDATION.md)와 [동일 질문 및 표현별 측정](./EVALUATION.md)을 함께 확인한다.
