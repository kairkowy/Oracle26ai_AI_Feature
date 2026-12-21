# 직접 실행하기

[고객 구현 가이드](./IMPLEMENTATION_GUIDE.md) · [POC 소개](../README.md) · [전체 소스](./NATIVE_SQL.md) · [평가 지표](./EVALUATION.md) · [실제 실행 기록](./VALIDATION.md)

## 1. 기존 LAB에서 질문하기

이전 H3 설치에는 다음 변경을 **한 번만** 적용한다. 12월 21일 지표 검토 기능을 반영한 LAB은 이 단계를 건너뛴다. 기존 소스와 사전을 백업하고, 실행 중인 요청이 없는 별도 설치 세션을 사용한다. 사전에 없는 표현을 추가해 커밋하고 패키지와 함수 4개를 교체한다. Team, Task, Tool과 Profile은 재등록하지 않는다.

```sql
-- 이전 H3에서만 실행
@hybrid/upgrade_metrics.sql
```

컴파일 오류가 발생하면 `USER_ERRORS`를 확인한다. 이전 코드를 복구해야 할 때는 백업한 패키지와 함수를 재적용한다. 이미 커밋한 사전 변경은 별도로 확인한다.

기존 LAB에는 Hybrid 구성의 `POC_H3_CHAIN_TEAM`이 등록되어 있다. SQLcl 또는 SQL*Plus에서 같은 세션으로 아래 블록과 질문을 실행한다. PL/SQL 패키지를 다시 만들거나 데이터를 적재할 필요가 없다.

```sql
-- ==========================================================
-- 1. 새 대화에서 Profile과 Team 지정
-- POC_H3_CHAIN_TEAM
-- ==========================================================
DECLARE
  v_cid VARCHAR2(4000);
BEGIN
  DBMS_CLOUD_AI.SET_PROFILE('POC_N3_AGENT_PROFILE');
  -- 이미 활성화된 Team에 ENABLE_TEAM을 다시 호출하면 ORA-20053이 나므로 상태를 확인한다.
  FOR r IN (
    SELECT status
      FROM user_ai_agent_teams
     WHERE agent_team_name = 'POC_H3_CHAIN_TEAM'
  ) LOOP
    IF r.status <> 'ENABLED' THEN
      DBMS_CLOUD_AI_AGENT.ENABLE_TEAM(
        team_name => 'POC_H3_CHAIN_TEAM'
      );
    END IF;
  END LOOP;

  -- 새 실습 대화를 시작한다. 상품 선택으로 대기 중일 때는 이 스크립트를 재실행하지 않는다.
  v_cid := DBMS_CLOUD_AI.CREATE_CONVERSATION(
    attributes => '{"title":"Hybrid sales","conversation_length":30}'
  );
  DBMS_CLOUD_AI.SET_CONVERSATION_ID(v_cid);
  DBMS_CLOUD_AI_AGENT.SET_TEAM(
    team_name => 'POC_H3_CHAIN_TEAM',
    params    => JSON_OBJECT('conversation_id' VALUE v_cid)
  );
END;
/

SELECT DBMS_CLOUD_AI_AGENT.GET_TEAM() AS current_team FROM dual;

SELECT AI AGENT 야구용품을 구매한 미국 여성 고객의 총 구매금액은?;
```

선택한 Team 이름에 스키마가 함께 표시될 수 있다. 위 질문의 LAB 기준값은 `6063776.96`이다. 프로젝트 폴더에서 `@hybrid/04_set_session.sql`을 실행해도 된다. 독립 시험마다 새 대화를 연다. `CURRENT`는 프로그램 내부에서 사용하므로 사용자가 직접 전달할 필요가 없다.

## 2. 사용자 질문 5개

1. 남아공 크리켓 팀 유니폼의 상품 ID와 영문 상품명과 정가를 보여줘.
2. 2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은?
3. 야구용품을 구매한 미국 여성 고객의 총 구매금액은?
4. 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL만 작성해줘. 실행하지 말아줘.
5. 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL을 설명해줘. 실행하지 말아줘.

1번부터 3번까지는 `RUNSQL`, 4는 `SHOWSQL`, 5는 `EXPLAINSQL`의 사용 예다. 아래는 실행할 문장의 형식이다. SQL 작성·설명 요청은 실행 이력에서 실제 `ACTION`을 확인한다. 이번 전체 Agent 판정 대상은 조회 질문이다.

```sql
-- ==========================================================
-- 2. 상품과 매출 조회 예시
-- 아래 SELECT AI AGENT 문장을 하나씩 실행
-- ==========================================================
SELECT AI AGENT 남아공 크리켓 팀 유니폼의 상품 ID와 영문 상품명과 정가를 보여줘.;

SELECT AI AGENT 2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은?;

SELECT AI AGENT 야구용품을 구매한 미국 여성 고객의 총 구매금액은?;

SELECT AI AGENT 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL만 작성해줘. 실행하지 말아줘;

SELECT AI AGENT 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL을 설명해줘. 실행하지 말아줘;
```

[추가 질문 예시](../hybrid/05_examples.sql)에 동명 상품 `Team shirt`가 있다. 후보가 여러 건이면 제시된 상품 ID에서 하나를 선택해야 한다. 후보 검증 함수와 실제 대화 재개는 시험 범위가 다르다.

### 상품 표준명과 동의어 비교

현재 H3에 `DATA_STANDARD` 테이블이나 이전 검색 전용 Team을 추가하지 않는다. 이전 H3에서 상품 ID 전달 변경을 적용하려면 1절의 `upgrade_metrics.sql`이 최신 `02_context_tools.sql`을 포함하는지 확인하고 업데이트한다. 이미 변경된 LAB에서는 아래 점검부터 시작한다.

```sql
-- 표준명과 동의어 검사, 상품과 매출 기준값 조회
@hybrid/08_product_lookup.sql

-- 다음 질문마다 새 대화에서 실행 이력을 확인한다.
@hybrid/04_set_session.sql
SELECT AI AGENT 2021년에 미국 여성 고객이 구매한 프로 단풍나무 야구방망이의 총매출액은?;
@hybrid/06_inspect.sql
```

표준명으로 바꾼 질문과 동명 상품은 [상품 한글명·동의어 검색](./PRODUCT_SYNONYM_GUIDE.md)의 세 질문을 참고한다. 기존 상품 사전으로 이어지는 코드와 별도 검색 전용 Team은 함께 설치할 필요가 없다.

## 3. 실행 이력 확인

프로젝트 폴더에서 `@hybrid/06_inspect.sql`을 실행한다. 기본값은 현재 대화의 가장 최근 H3 실행이다. 동시 사용 환경에서는 `conversation_id`와 시각으로 대상 `team_exec_id`를 식별한 뒤 [상세 조회](./NATIVE_SQL.md#06_inspectsql)의 바인드 값을 지정한다.

| 점검 위치 | 확인할 내용 |
|---|---|
| `USER_AI_AGENT_TEAM_HISTORY` | 지정한 대화의 새 Team 실행과 종료 상태 |
| `USER_AI_AGENT_TASK_HISTORY` | 첫 Task의 `INPUT` 원문과 표준화, 조회, 검토 순서 및 종료 여부 |
| `USER_AI_AGENT_TOOL_HISTORY` | `P_QUESTION = CURRENT`, `P_ACTION`, 반환 JSON 안쪽의 `status`와 `error_code` |
| 검토 Tool 출력 | `native_sql_input`, `native_output_json`, `native_result_sha256`, `answer_text` |
| 사용자 답변 | 기준 SQL의 값, 행 수, 단위와 일치하는지 확인 |

`review_check`는 조회 이력을 바탕으로 다음 세 가지를 구분한다. 현재 대화에 새 실행이 없으면 이전 대화로 넘어가지 않고 `ORA-20504`로 중단한다.

| 점검 결과 | 해석 |
|---|---|
| `MATCH` | 필수 Tool 세 개가 한 번씩 호출됐고 검토 Tool의 `answer_text`와 검토 Task 결과가 일치했다. |
| `CHECK_TOOL_CALLS` | 필수 Tool의 호출이 빠졌거나 반복됐다. |
| `CHECK_REVIEW` | 검토에 실패했거나 검토 결과와 답변이 달랐다. |

`MATCH`일 때도 생성 SQL의 의미와 사용자가 실제 받은 답변은 따로 대조한다. Team의 `SUCCEEDED`와 외부 응답의 `success`만으로는 통과를 판정할 수 없다. `NATIVE_SQL_TOOL_ERROR`가 있으면 오류로 기록하고 `RUNSQL` 응답과 별도로 `SHOWSQL`을 점검한다. 실행 이력에는 실제 원문과 결과가 남으므로 조회 권한을 제한한다.

지표 검토가 적용된 조회에서는 `METRIC_CHECK`와 `SQL_SHA256`을 확인한다. `REVIEW_CHECK`는 표시 문자열을 비교하므로 줄바꿈이나 공백 차이에도 `CHECK_REVIEW`가 나올 수 있다. 지표 검사 결과가 비어 있으면 대상 범위와 오류를 확인한다. 대화에 질문을 여러 번 보낼 때는 요청 전후의 실행 ID를 비교한다. 새 이력이 없는 응답을 검증에 사용하지 않는다.

## 4. 다른 실습 환경에서 처음 설치하기

1. [원천과 사전 목록](./DATA_AND_MEMORY.md)을 확인한다. SH 테이블 5개와 기존 사전·메타정보, `POC_STANDARD`, `POC_PRODUCT_RESOLVE`가 필요하다. 이 폴더는 기존 객체를 재사용한다. 설치 계정에 `POC_QUESTION_TERM` 등록 권한과 실행 이력 조회 권한이 필요하다. 설치문은 사전 잠금을 즉시 얻지 못하거나 기존 표현의 뜻과 충돌하면 중단한다.
2. LAB과 호환되는 `DBMS_CLOUD_AI` 및 `DBMS_CLOUD_AI_AGENT`와 모델 연결, 객체 생성 및 조회 권한을 점검한다. LAB은 `service-ollama`의 `granite4.1:8b`를 사용했다. 기존 세 Profile의 모델, 조회 대상, 권한을 확인한다. 세 Profile이 모두 없다면 [선택적 생성 스크립트](./NATIVE_SQL.md#01_profilessql)의 원본 `POC_AI_PROFILE`과 엔드포인트를 환경에 맞게 확인한 뒤 먼저 실행한다.
3. `multi_agent_poc` 디렉터리에서 `@install.sql`을 한 번 실행한다. [사전 점검](./NATIVE_SQL.md#00_prechecksql)이 H3 객체 중복을 거부한다. 일부만 생성된 경우 `USER_ERRORS`와 Agent 객체 상태를 확인하고 누락된 단계부터 복구한다. Oracle DDL의 앞 단계가 자동으로 취소되지는 않는다.
4. 1절의 조회와 3절의 이력을 대조한다. [이전 Gate](./LEGACY_GATE_V2.md)와 N3 이력은 독립적으로 보존했다.

## 5. 선택 사항으로 자동 시험하기

`multi_agent_poc`에서 Node.js 18 이상과 [package.json](../package.json)의 `oracledb`를 사용한다. 접속값은 로컬 보안 설정으로 `POC_USER`, `POC_PASSWORD`, `POC_CONNECT_STRING`에 주입한다. 연결할 때마다 실습 전용 세션을 열고 닫는다. 비밀번호와 원시 이력은 저장소에 남기지 않는다.

```sh
npm install --ignore-scripts --no-package-lock
node hybrid/tests/run.cjs dictionary
node hybrid/tests/run.cjs contracts
node hybrid/tests/run.cjs synonym
node hybrid/tests/run.cjs standard
node hybrid/tests/run.cjs shirt
node hybrid/tests/run.cjs show
node hybrid/tests/run.cjs sales
node hybrid/tests/run.cjs purchase
node hybrid/tests/run.cjs product
node hybrid/tests/run.cjs variant
node hybrid/tests/run.cjs repeat
node hybrid/tests/run.cjs quantity
node hybrid/tests/run.cjs revenue
node hybrid/tests/run.cjs empty
```

`contracts`는 표준화·후보·상태·검토 함수 검사를 수행한다. `show`는 같은 문장 10회와 다른 표현 4건의 SQL을 출력한다. 생성한 SQL을 검토한 후 별도 읽기 전용 트랜잭션에서 [기준 SQL](./EVALUATION.md)과 대조한다. 나머지 명령은 새 대화에서 실제 `SELECT AI AGENT`를 실행한다. 실행 이력이 없거나 답변이 다르면 해당 시험이 실패한다. 정상 실행을 확인하면 `negativeChecks`가 메모리의 복사본에 기본 오류 9가지와 순위 시험의 추가 오류 3가지를 넣고 검사한다. DB에 저장된 이력은 수정하지 않는다. CPU 환경에서 수 분 걸릴 수 있어 한 건씩 실행한다.

`quantity`와 `revenue`는 2021년 판매 수량과 매출액 상위 5개 상품을, `empty`는 2001년 판매 수량 조회를 확인한다. 모두 해당 대화의 생성 SQL, 검토 해시, 기준값과 실제 답변을 비교한다. 예전 답변이 반환돼 새 실행이 확인되지 않으면 이 시험은 실패한다.

`dictionary`는 보존한 등록 자료 144개와 LAB 상품 사전을 대조하고 같은 144개 표현의 조건이 포함된 질문을 표준화한다. LLM은 호출하지 않는다. `synonym`, `standard`, `shirt`는 전체 Agent를 실행한다. 실제 상품 ID와 SQL, 정답을 비교하고 실행 기록 복사본에 대한 오류 11가지를 따로 점검한다.
