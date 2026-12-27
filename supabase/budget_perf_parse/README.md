# 예산사업설명서 성과지표 파서

`supabase/budget_perf.sql`의 `budget_perf_doc`·`budget_perf_indicator` 표를 채우는 스크립트입니다.

| 파일 | 기능 |
|---|---|
| `hwpblocks.py` | HWP 5.0(바이너리)·HWPX 문서를 문단·표 블록으로 변환합니다. 확장자가 `.hwpx`여도 실제로는 HWP 5.0인 예산서가 많아, 파일 머리 부분으로 형식을 판별합니다. |
| `perfparse.py` | '4) 사업효과'의 성과지표 영역에서 지표명·단위·연도별 목표/실적/달성도·측정산식·목표치 근거·자료수집방법을 추출합니다. 서식 A(2023~2026년, 넓은 표 1개)와 서식 B(2027년, 지표별 작은 표)를 모두 처리합니다. |
| `run_all.py` | 폴더 안의 예산서를 모두 파싱해 JSON Lines로 저장합니다: `python3 run_all.py <예산서폴더> parsed.jsonl` |
| `load.py` | `parsed.jsonl`을 DB에 적재합니다. 일회용 적재 함수 `tmp_load_budget_perf`와 `private.load_token` 토큰을 임시로 만들어 쓰고 바로 삭제합니다(저장소에는 토큰·함수 없음). |

필요 패키지: `olefile`, `lxml`

## 예산서 파일

- 위치: Storage `docs` 버킷의 `sme_budget/<연도>/…`, `all_budget/<연도>/…` (2026-12-27 이전에는 `budget/`·`allbiz/`)
- 내려받은 파일 이름: `<접두어>_<연도>_<해시>.hwpx`
- `run_all.py`는 이름의 뒤쪽 `_` 두 개를 `/`로 바꿔 예산서키를 만듭니다.

## 잠금

2026-12-22부터 두 표의 기존 행은 수정·삭제할 수 없습니다(`supabase/data_lock_ext.sql`). 같은 예산서키로 다시 적재하면 거부됩니다. 파서를 고쳐 다시 적재하려면 새 예산서(새 키) 행만 추가하거나, 잠금을 먼저 해제해야 합니다.
