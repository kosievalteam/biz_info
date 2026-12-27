# 예산사업설명서 성과지표 파서

`supabase/budget_perf.sql` 의 `budget_perf_doc` · `budget_perf_indicator` 를 채우는 스크립트입니다.

| 파일 | 하는 일 |
|---|---|
| `hwpblocks.py` | HWP 5.0(바이너리)·HWPX 문서를 문단/표 블록으로 바꿉니다. 확장자가 `.hwpx` 여도 실제로는 HWP 5.0 인 예산서가 많아 파일 앞머리로 형식을 가립니다. |
| `perfparse.py` | '4) 사업효과'의 성과지표 영역을 찾아 지표명·단위·연도별 목표/실적/달성도·측정산식·목표치 근거·자료수집방법을 뽑습니다. 서식 A(2023~2026, 넓은 표)·B(2027, 지표별 작은 표) 모두 처리합니다. |
| `run_all.py` | 폴더 안 예산서 전부를 파싱해 JSON Lines 로 씁니다: `python3 run_all.py <예산서폴더> parsed.jsonl` |
| `load.py` | `parsed.jsonl` 을 DB에 넣습니다. 일회용 적재 함수 `tmp_load_budget_perf` 와 `private.load_token` 토큰을 잠깐 만들어 쓰고 바로 지웁니다(저장소에는 토큰·함수 없음). |

필요 패키지: `olefile`, `lxml`.

예산서 파일은 Storage `docs` 버킷(`sme_budget/<연도>/…`, `all_budget/<연도>/…`, 2026-12-27 전에는 `budget/`·`allbiz/`)에 있고, 파일 이름은 `<앞머리>_<연도>_<해시>.hwpx` 꼴로 내려받습니다(`run_all.py` 가 뒤에서 두 `_` 를 `/` 로 바꿔 예산서키를 만듭니다).

**잠금(2026-12-22, `supabase/data_lock_ext.sql`)**: 두 테이블의 기존 행은 고치거나 지울 수 없습니다. 같은 예산서키로 다시 적재하면 막히므로, 파서를 고친 뒤 다시 넣으려면 새 예산서(새 키) 행만 추가하거나 잠금을 먼저 풀어야 합니다.
