# LAB 표준화 데이터에서 RDF/OWL 업무 지식 그래프 만들기

[DB → RDF 변환·적재와 RDFS·OWL 추론 코드 전문](DEEP_NL2SQL_SQL_SOURCE.md#표준화-데이터의-rdf-변환과-rdfsowl-추론)

## DB 데이터와 RDF 관계 매핑

[01_graph.sql](../deep_nl2sql_01_graph.sql)은 표준화 테이블에서 매출액 지표, 국가·성별·상품군 표준값과 동의어를 읽는다. SH 기본 테이블은 LAB에 있으며, 이 단계에서 `LAB.CHANNELS`의 Internet 코드와 업무 분류를 연결한다.

| 원본 | 그래프에 등록되는 내용 |
|---|---|
| `POC_AI_FIELD`의 `revenue` | 지표 이름, 기본 집계 `SUM`, 설명, 물리 컬럼 `LAB.SALES.AMOUNT_SOLD` |
| `POC_QUESTION_TERM`의 `FIELD/revenue` | “매상”, “판매금액” 등의 표현을 `skos:altLabel`로 연결 |
| `POC_STD_VALUE` | 국가·성별·상품군의 한글 이름과 실제 DB 리터럴. 표준값 IRI는 도메인과 원본 키에서 생성 |
| `POC_STD_ALIAS` | 표준값 IRI에 질문 표현을 연결. 표준값과 별칭에 원본 식별 정보 기록 |
| `POC_AI_JOIN`, `POC_AI_DATASET` | 고객·국가 및 상품을 연결하는 기존 조회 정의 |
| `LAB.CHANNELS` | 실제 Internet 채널 행에서 `CHANNEL_ID`와 표시명 추출 |
| 이번 POC용 업무 정의 | 온라인 채널은 비대면 채널에 포함된다. 전자상거래 채널과 온라인 채널은 이 실습에서 같은 범위로 정의한다. |

추가 채널 분류는 이번 실습에서 선언한 업무 정의다. 실제 고객의 채널 분류를 재현하려면 대상 조직에서 승인한 계층과 코드 매핑으로 바꾼다. LAB의 SH 거래 행은 SQL 실행 단계에서 읽는다.

## 명시적 주장과 추론 결과

IRI 접두사는 `https://example.org/lab/deep-nl2sql/`이다. 아래 Turtle은 SQL이 적재하는 주요 관계를 읽기 쉽게 옮긴 예다. 실제 채널 리소스의 IRI와 숫자 값은 LAB에서 조회한 코드로 생성한다.

```turtle
@prefix biz:  <https://example.org/lab/deep-nl2sql/> .
@prefix owl:  <http://www.w3.org/2002/07/owl#> .
@prefix rdfs: <http://www.w3.org/2000/01/rdf-schema#> .

biz:Channel a owl:Class .
biz:RemoteChannel a owl:Class ;
    rdfs:label "비대면 채널"@ko ;
    rdfs:subClassOf biz:Channel .
biz:OnlineChannel a owl:Class ;
    rdfs:label "온라인 채널"@ko ;
    rdfs:subClassOf biz:RemoteChannel .
biz:ECommerceChannel a owl:Class ;
    rdfs:label "전자상거래 채널"@ko ;
    owl:equivalentClass biz:OnlineChannel .
```

1. **DB → RDF**. SQL이 원본 행을 읽어 IRI와 리터럴을 생성한다. 정수 채널 ID는 `xsd:integer`, 한글 표준명은 언어 태그가 있는 리터럴로 기록한다. `DNL2SQL_RDF_STAGE`에서 주어·술어·목적어를 검토할 수 있다.
2. **RDF → Oracle 그래프**. LAB 소유 네트워크 `DNL2SQL_NET`에 `DNL2SQL_BIZ`를 만든다. `SEM_APIS.BULK_LOAD_RDF_GRAPH`의 `PARSE` 옵션으로 스테이징 트리플을 적재한다. [Oracle RDF 적재 가이드](https://docs.oracle.com/en/database/oracle/oracle-database/26/rdfrm/loading-and-exporting-rdf-data.html)
3. **RDFS**. `SEM_APIS.CREATE_INFERRED_GRAPH`가 `RDFS` 규칙으로 `DNL2SQL_RDFS`를 만든다. Internet 인스턴스가 온라인 채널의 구성원이고, 온라인 채널이 비대면 채널의 하위 클래스이므로 Internet은 비대면 채널의 구성원이다.
4. **OWL**. 같은 명시적 그래프에 `OWLPRIME` 규칙을 적용해 `DNL2SQL_OWL`을 만든다. 전자상거래 채널과 온라인 채널의 `owl:equivalentClass` 관계에 따라 Internet은 전자상거래 채널의 구성원으로도 조회된다. [Oracle 추론 및 OWL 어휘](https://docs.oracle.com/en/database/oracle/oracle-database/26/rdfrm/ontologies.html)
5. **업무 맥락 → SQL**. `SEM_MATCH`가 채널 클래스의 구성원과 물리 코드를 찾는다. PL/SQL은 `LAB.SALES.CHANNEL_ID`, 추론된 ID, 지표 정의를 JSON으로 Agent에 넘긴다. 판매 Agent 도구는 이 JSON과 원 질문을 함께 Select AI SQL Tool에 전달한다. [Oracle SEM_MATCH](https://docs.oracle.com/en/database/oracle/oracle-database/26/rdfrm/using-sem_match-table-function-query-rdf-data.html) · [Select AI Agent 도구와 실행 상태](https://docs.oracle.com/en-us/iaas/autonomous-database-serverless/doc/dbms-cloud-ai-agent-package.html)

## 적재 내역 확인

```sql
SELECT channel_id, channel_desc
FROM LAB.CHANNELS
WHERE UPPER(TRIM(channel_desc)) = 'INTERNET';

SELECT field_key, sql_expression, default_agg
FROM LAB.POC_AI_FIELD
WHERE field_key = 'revenue';

SELECT rdf$stc_sub, rdf$stc_pred, rdf$stc_obj
FROM LAB.DNL2SQL_RDF_STAGE
WHERE rdf$stc_sub LIKE '%/channel/%' OR rdf$stc_sub LIKE '%/metric/revenue%'
ORDER BY rdf$stc_sub, rdf$stc_pred, rdf$stc_obj;
```

예를 들어 `DNL2SQL_GRAPH.CONTEXT_FOR`를 직접 호출하면 아래와 같이 같은 질문에 대해 명시적 그래프와 RDFS 결과를 분리해 볼 수 있다.

```sql
SET LONG 10000
SELECT DNL2SQL_GRAPH.CONTEXT_FOR('비대면 채널의 매출액 합계', 'ASSERTED') AS context_json FROM dual;
SELECT DNL2SQL_GRAPH.CONTEXT_FOR('비대면 채널의 매출액 합계', 'RDFS') AS context_json FROM dual;
```

첫 결과에는 `CHANNEL_MEMBERS_NOT_RESOLVED`가, 두 번째 결과에는 `READY`와 LAB에서 확인한 `channel_ids`가 있어야 한다. 이 값이 최종 SQL의 채널 필터에 들어갔는지는 [Agent 검증 SQL](../deep_nl2sql_05_verify_agent.sql)이 출력하는 실행 SQL과 기준 집계로 확인한다.

## LAB 실행 결과

Oracle AI Database 26ai LAB(`23.26.4.0.0`)에서 스테이징 트리플 **613건**을 생성하고 명시적 RDF 그래프, RDFS 추론 그래프, OWLPrime 추론 그래프를 구축했다. [그래프 검증 SQL](../deep_nl2sql_04_verify_graph.sql)은 아래 결과를 확인했다.

| 조회한 업무 분류 | 추론 모드 | 반환된 LAB 채널 ID |
|---|---|---|
| 온라인 채널 | 명시적 사실 | `[4]` |
| 비대면 채널 | 명시적 사실 | `[]` |
| 비대면 채널 | RDFS | `[4]` |
| 전자상거래 채널 | RDFS | `[]` |
| 전자상거래 채널 | OWLPrime | `[4]` |

코드 `4`는 `LAB.CHANNELS`의 Internet 행이다. 기존 표준화 사전에서 가져온 표현도 각각 `Baseball`, `United States of America`, `F`로 해소됐다. 그래프 조회 결과는 [Agent 검증 SQL](../deep_nl2sql_05_verify_agent.sql)에서 실제 Select AI 입력 및 실행 SQL과 대조한다.

## 업무 용어 추가

기존 지표의 표현을 추가할 때는 `POC_QUESTION_TERM`에 승인된 업무 용어를 등록한다. 기존 국가·성별·상품군의 동의어는 `POC_STD_ALIAS`에서 관리한다. 새 채널 분류를 추가할 때는 실제 `LAB.CHANNELS` 행을 확인하고 분류 관계와 코드 매핑을 [변환 SQL](../deep_nl2sql_01_graph.sql)에 함께 반영한다. 원본이 변경되면 명시적 트리플을 다시 생성하고 RDFS·OWL 추론 그래프를 새로 계산한 뒤, 그래프 검증과 기준 비교를 다시 실행한다. 이번 설치는 한 시점의 스냅샷을 생성한다.