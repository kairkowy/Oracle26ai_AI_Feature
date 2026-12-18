# 직접 실행하기

[POC 소개](../README.md) · [검증 결과](./VALIDATION.md)

## 1. 준비와 설치

LAB 검증 DB는 23.26.4.0.0이다. DBMS_CLOUD_AI/DBMS_CLOUD_AI_AGENT, SQL Tool, RUN_TOOL, sequential Team, 런타임 변수 API와 필요한 권한/ACL이 있어야 한다. [공통 환경 구성](../../OnPremises_Setup.md)을 따른다.

기존 SH 5개 테이블, 표준화·메타 테이블 13개, POC_STANDARD, POC_PRODUCT_RESOLVE, POC_AI_PROFILE이 필요하다. 일반 SH만으로 사전이 준비되지는 않는다. 사전 seed는 이 폴더에 포함하지 않는다. 기존 프로파일의 연결 구성을 재사용하고 새 프로파일 4개의 모델은 service-ollama의 granite4.1:8b로 지정한다. DB 암호는 Git에 저장하지 않는다.

**기존 LAB**에서는 이미 설치된 `POC_N3_CHAIN_TEAM`을 사용한다. [04_set_session.sql](./NATIVE_SQL.md#04_set_sessionsql)로 Team 상태를 확인하고 현재 세션에서 선택한다. 설치를 반복하지 않는다.

**최초 설치** 시 [SQL 스크립트](./NATIVE_SQL.md)의 9개 파일을 독립된 `native` 폴더에 준비한다. 프로파일의 모델과 엔드포인트를 확인한 후 그 폴더를 작업 디렉터리로 지정해 아래 명령을 실행한다.

```sql
-- ==========================================================
-- 1. 최초 설치와 컴파일 오류 확인
-- 기존 LAB에서는 @04_set_session.sql만 실행한다.
-- ==========================================================
@install.sql

SELECT name, type, line, position, text
  FROM user_errors
 WHERE name LIKE 'POC_N3%'
 ORDER BY name, sequence;

@04_set_session.sql
```

설치는 기존 원천·사전 데이터를 재적재하거나 수정하지 않는다. 설치 후 Team은 비활성화되고 04가 검증된 POC_N3_CHAIN_TEAM을 활성화/선택한다. 기존 LAB에 동명 객체가 있으면 install을 다시 실행하지 않는다. 이번 LAB에는 변경 패키지·Task와 새 CHAIN_TEAM을 적용했다. 최초 설치 스크립트는 중복 실행 가능한 업그레이더가 아니다. 특히 Team의 Task 수만 SET_ATTRIBUTES로 늘렸을 때 필요한 Scheduler 작업이 생기지 않은 사례가 있어 새 이름 Team으로 생성했다.

## 2. 사용자 질문 5개

SQL*Plus에서 한 문장씩 실행한다. 각 질문마다 Gate/요청 ID 함수를 호출할 필요가 없다.

```sql
-- ==========================================================
-- 2. SELECT AI AGENT 실행 예시
-- 질문을 한 문장씩 실행한다.
-- ==========================================================
-- 1. 상품 조회
SELECT AI AGENT 프로 메이플 배트의 상품 ID와 상품명과 정가를 조회해줘;

-- 2. 매출 합계
SELECT AI AGENT 미국 여자 고객이 구매한 야구용품의 매상 합계를 조회해줘;

-- 3. Human Tool (상품 후보 선택)
SELECT AI AGENT Team shirt의 상품 ID와 상품명과 정가를 조회해줘;

-- 4. SHOWSQL (SQL 작성)
SELECT AI AGENT 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL만 작성해줘. 실행하지 말아줘;

-- 5. EXPLAINSQL (SQL 설명)
SELECT AI AGENT 미국 여자 고객이 구매한 야구용품의 매상 합계 SQL을 설명해줘. 실행하지 말아줘;
```

1·2는 상품/집계 예, 3은 Human 후보 확인 예, 4·5는 actions 예다. 다섯 문장 모두 현재 기본 경로에서 통과했다고 해석하지 않는다. 실제 통과 질문과 근거는 검증 결과에 있다. Human 대기·재개는 미검증이며 실제 응답에 제시된 후보 ID를 같은 대화에서 답해야 한다. 예제 후보를 고정 정답으로 사용하지 않는다.

## 3. 실제 실행을 확인하기

[06_inspect.sql](./NATIVE_SQL.md#06_inspectsql)의 SELECT로 현재 대화의 새 Team 이력, 완료된 Task 4개, STANDARD→READ→EXECUTE→REVIEW Tool 호출을 확인한다. 내부 RUN_TOOL이 별도 SQL Tool 이력 행으로 남지 않을 수 있다. 이 경우 EXECUTE 확인값과 REVIEW 출력의 native_sql_input/native_output_json을 연결한다. 자연어 QUERY, 실제 ACTION, 확정값과 원시 결과를 확인한다.

기준 SQL은 상품 ID 129의 ID/명칭/정가, 전체 판매기간 미국 여성 고객의 Baseball 매출 합계다. 실제 Tool 반환 행과 최종 답변 모두 비교한다. 최종 답변에 정답 숫자가 보이는 것만으로 통과시키지 않는다.

생성 SQL을 비교할 때는 [평가 기준](./EVALUATION.md)에 따라 `SHOWSQL` 원문을 별도로 수집한다. `RUNSQL` 응답이 같다는 사실만으로 SQL 원문 일치를 판정할 수 없다.

## 4. 기본 SQL Tool 단독 진단

```sql
-- ==========================================================
-- 4. SQL Tool (단독 진단) 선택
-- POC_N3_SQL_TEAM
-- ==========================================================
BEGIN
  FOR r IN (
    SELECT status
      FROM user_ai_agent_teams
     WHERE agent_team_name = 'POC_N3_SQL_TEAM'
  ) LOOP
    IF r.status <> 'ENABLED' THEN
      DBMS_CLOUD_AI_AGENT.ENABLE_TEAM(
        team_name => 'POC_N3_SQL_TEAM'
      );
    END IF;
  END LOOP;

  DBMS_CLOUD_AI_AGENT.SET_TEAM(
    team_name => 'POC_N3_SQL_TEAM'
  );
END;
/

SELECT AI AGENT 상품 ID 129의 상품 ID, 상품명, 정가를 조회해줘;
```

Tool 실행 이력에서 `INPUT`의 `ACTION` 값으로 `RUNSQL`, `SHOWSQL`, `EXPLAINSQL`을 구분한다. `QUERY`에는 자연어 질문이 들어간다. 기본 Team으로 돌아갈 때는 `@04_set_session.sql`을 실행한다. `POC_N3_TEAM` (위임 비교)과 `POC_N3_HANDOFF_TEAM` (문맥 전달 진단)은 별도 실험이며 기본 경로 통과를 이들 통과로 보고하지 않는다.

## 5. 같은 질문과 표현 변경 시험 재현하기

[평가에 사용한 다섯 문장](./EVALUATION.md) 중 첫 번째 예다. LAB에서 배치한 어댑터를 직접 호출해 SQL Tool의 `SHOWSQL` 원문을 수집한다. 전체 Agent를 실행하는 2절과 별개의 시험이다.

```sql
-- ==========================================================
-- 5. SHOWSQL (생성 SQL 확인) 실행
-- 질문마다 새 DB 세션을 사용한다.
-- ==========================================================
SET LONG 200000
VARIABLE question VARCHAR2(1000)
EXEC :question := '미국 여성 고객의 야구용품 매출액 합계를 알려줘.';

SELECT POC_N3_CTX.standardize(:question) AS written_context
  FROM dual;

SELECT POC_N3_CTX.read_context(:question) AS read_context
  FROM dual;

SELECT POC_N3_CTX.execute_sql('SHOWSQL') AS receipt
  FROM dual;

SELECT POC_N3_CTX.review_observation(:question) AS observation
  FROM dual;
```

1. 호출마다 **새 DB 세션**을 사용한다. 한 세션에서 같은 문맥과 action으로 재호출하면 어댑터가 보존한 결과를 돌려줄 수 있다. 표준화와 읽기 결과가 `READY`인지 확인하고 오류나 후보 확인 요청이 있으면 중단한다.
2. `observation`의 `native_sql_input.QUERY`, `actual_result_text`, `sql_observation_id`를 구분해 수집한다. 원문 비교에는 SQL 문자열을 사용한다. SQL*Plus 화면 줄바꿈이나 공백이 섞이지 않도록 원본 CLOB의 JSON 문자열을 추출한다.
3. 첫 문장 10회에서 입력의 동일성을 확인한 뒤 최초 SQL과 나머지 9개를 비교한다. 처음 얻은 SQL과 다른 네 표현의 SQL을 모아 조인 키, 필터, 합계와 집계 단위를 검토한다.
4. 검토가 끝난 조회문 5개와 [독립 기준 SQL](./EVALUATION.md)을 동일한 읽기 전용 트랜잭션에서 실행해 반환 행과 금액을 대조한다. 이때 실행한 SQL은 `SHOWSQL`의 출력이다.

## 6. LAB 시험과 오류 처리

아래 표는 LAB에서 수행한 검사와 사용한 파일명이다. 실제 사용자 질문은 앞의 SQL만으로 실행한다.

| 검사 | 실행 경로 | 통과 조건 |
|---|---|---|
| 판정기 | `evidence.test.cjs` | 필수 Task·Tool 누락, 잘못된 숫자 또는 누락된 상품명을 검출 |
| DB 문맥 | `context-contracts.cjs` | 실제 사전·메타정보, 후보 선택과 문맥 저장·전달 조건 충족 |
| DB 결과 검토 | `observation-contracts.cjs` | 새 세션의 합성 관찰값으로 오류 차단, 재호출, 결과 유형을 검사 |
| 전체 Agent | `direct-agent.cjs` | 같은 실행에서 Task 4개와 필수 Tool 확인, 실제 조회 행 및 최종 답변을 기준 SQL과 대조 |

DB 결과 검토에서는 모델을 호출하지 않는다. 전체 시험에서 클라이언트가 답변을 받기 전에 연결이 끊기면 Tool `POC_N3_REVIEW_TOOL`까지 정확해도 전체 통과로 세지 않는다.

같은 문장을 다른 대화에서 실행했을 때 새 이력이 없었던 요청은 SQL 생성 표본에 넣지 않는다. DB 내부의 커서·결과 재사용 여부는 별도 진단 항목이다. 사용자에게 전달된 값과 단위는 이력과 무관하게 채점한다.

SQL/연결 오류를 빈 데이터로 바꾸지 않는다. SQL Tool의 바깥 status=success 안쪽에 오류 문자열/객체가 있을 수 있다. 실제 0행, COUNT=0, SUM=NULL을 구분한다. 현재 기본 구성의 이 경우별 전체 회귀는 남아 있다.

시험 환경, 실패 사례와 대상별 분모는 [검증 기록](./VALIDATION.md)과 [평가 지표와 결과](./EVALUATION.md)에 있다.
