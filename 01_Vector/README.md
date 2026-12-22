# Oracle AI Vector Search 실습

벡터 검색 예제와 실습용 데이터를 모았습니다. Python으로 문서와 이미지를 검색하려면 [Jupyter 환경 구성](./similarity_search/notebook/README.md)과 [공통 환경 및 데이터 준비](./similarity_search/00.Setup.md)부터 진행합니다.

| 폴더 | 내용 | 실습 자료 |
|---|---|---|
| [similarity_search](./similarity_search/) | 문서와 이미지 유사도 검색, 문서와 테이블을 이용한 RAG, 하이브리드 검색 | [실습 순서와 노트북](./similarity_search/readme.md) |
| [HybridSearch](./HybridSearch/) | Oracle Text와 벡터 검색을 결합하는 하이브리드 인덱스 구성 | [인덱스 생성과 검색](./HybridSearch/hybrid%20indexing%20사용%20방법.md) |
| [sample_data](./sample_data/) | 제주 관광객 카드 이용 이력과 테이블 및 열의 Annotation 예제 | [데이터 적재](./sample_data/data_loader.md) · [테이블 SQL](./sample_data/sample_table.sql) · [Annotation 예제](./sample_data/annotation_sample.md) |

문서와 이미지 검색에 쓰는 파일은 [similarity_search/data](./similarity_search/data/)에 있습니다. [제주 관광 데이터](./sample_data/jeju_tour_hist_bc_20170216-utf8.txt) 적재 예제는 `TOUR_HIST`를 생성합니다. [관광 데이터 분석 Agent 예제](../03_SelectAI_Agent/SAIAgent-analytic-agent-example.md)에 활용하려면 먼저 `TOUR_HIST_TBL` 또는 `TOUR_HIST_TBL_ENG`의 테이블명과 열 구성을 확인합니다.

[전체 실습 안내](../README.md) · [LLM 환경 준비](../00_LLM%20환경%20준비/Readme.md) · [DB 내 임베딩](../04_INDB-EMBEDDING환경/README.md)
