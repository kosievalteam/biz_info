"""공고정보를 Supabase 의 load_gonggo 로 보내는 예시 (supabase/load_gonggo.sql).

PC 의 공고 수집 프로그램에서 이 함수(send_gonggo)를 불러 쓰면 됩니다.
토큰·키는 코드에 적지 말고 환경 변수로 넘깁니다.
    set GONGGO_LOAD_TOKEN=gg_...                       (적재 토큰)
    set SUPABASE_URL=https://ryrhtvaeutqejdekpari.supabase.co
    set SUPABASE_KEY=sb_publishable_...                (공개 키, 웹앱 config.js 와 같은 값)
"""
import json
import os
import urllib.request

URL = os.environ.get("SUPABASE_URL", "https://ryrhtvaeutqejdekpari.supabase.co") + "/rest/v1/rpc/load_gonggo"
KEY = os.environ["SUPABASE_KEY"]
TOKEN = os.environ["GONGGO_LOAD_TOKEN"]
BATCH = 500  # 한 번에 2,000행까지 받지만 500행씩 나눠 보냅니다


def send_gonggo(rows):
    """rows: gonggo 열 이름을 키로 하는 dict 목록. 필수: 공고ID, 공고명, 공고출처(기업마당|IRIS), year 또는 공고일(YYYY-MM-DD).

    예) {"공고ID": "PBLN_000000000128369", "공고명": "...", "공고출처": "기업마당", "공고일": "2026-12-24",
         "year": 2026, "소관": "중소벤처기업부", "세부사업명": "...", "내역사업명": "...", "매핑출처": "자동(높음)",
         "수행기관": "...", "신청기간": "...", "지원내용": "...", "공고문": "...", "공고문키": "gonggo/2026/....pdf"}
    사업 연결이 없으면 세부사업명·내역사업명을 비우면 됩니다(매핑출처는 '미매핑'으로 들어감).
    """
    total = {"received": 0, "inserted": 0, "skipped_dup": 0, "skipped_unlinked": 0, "name_unmatched": 0}
    for i in range(0, len(rows), BATCH):
        body = json.dumps({"p_token": TOKEN, "p_rows": rows[i:i + BATCH]}, ensure_ascii=False).encode("utf-8")
        req = urllib.request.Request(URL, data=body, method="POST", headers={
            "apikey": KEY, "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=120) as res:
                out = json.loads(res.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            # 형식이 틀린 행이 있으면 묶음 전체가 거부되고, 몇 번째 행인지 message 에 나옵니다.
            raise RuntimeError(f"load_gonggo 실패({i + 1}행부터 묶음): {e.read().decode('utf-8', 'replace')}") from None
        for k in total:
            total[k] += out.get(k) or 0
    return total


if __name__ == "__main__":
    print(send_gonggo([]))  # 연결 확인용: {'received': 0, 'inserted': 0, ...}
