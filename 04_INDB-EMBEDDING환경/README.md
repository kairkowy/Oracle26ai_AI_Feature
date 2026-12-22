# Oracle Database에서 ONNX 모델로 임베딩 생성하기

[ONNX 모델 환경 준비](./ONNX%20모델%20환경%20준비.md)에서 모델을 ONNX 파일로 내보내고 Oracle Database에 등록하는 방법과 임베딩 생성 SQL을 확인합니다.

| 순서 | 노트북 | 실습 내용 |
|---|---|---|
| 1 | [모델을 ONNX로 내보내기](./4.1_export_ONNX.ipynb) | 임베딩 모델을 선택하고 DB에 등록할 ONNX 파일을 준비합니다. |
| 2 | [문서의 텍스트 추출과 임베딩](./4.2_hwp_utl2embedding.ipynb) | 문서에서 텍스트를 추출하고 작은 단위로 나눈 뒤 DB에 등록한 모델로 벡터를 생성합니다. |
| 3 | [HWPX 문서 기반 RAG](./4.3_RAG_hwpx.ipynb) | 문서에서 질문과 관련된 내용을 찾아 Ollama를 이용해 답변을 생성합니다. |

[전체 실습 안내](../README.md) · [벡터 검색 실습](../01_Vector/README.md) · [LLM 환경 준비](../00_LLM%20환경%20준비/Readme.md)
