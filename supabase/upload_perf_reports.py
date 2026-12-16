"""성과평가 보고서(PDF)를 Supabase Storage 에 올리고 perf_doc 에 등록합니다 (2026-12-16).

웹앱의 성과평가 결과 칸에 📄(평가 보고서 내려받기)가 뜨게 하려면 한 번 실행하십시오.
다시 실행해도 됩니다 — 이미 올린 파일은 덮어쓰고 목록은 갱신합니다.

  · 어떤 파일을 올리나: biz."성과평가" 값(예: '경영판로/079_경영판로_중기부_기술·경영지도지원.pdf') 130개.
    --root 로 준 폴더 아래에서 그 상대 경로로 찾습니다(경영판로·금융·기술·소상공인·수출·인력·인프라·창업 폴더가 있는 곳).
  · 어디에 올리나: docs 버킷의 perf/<경로 md5 앞 16자>.pdf
    (Storage 가 한글 키를 받지 않아 예산서·공고문과 같이 해시 키를 씁니다. 내려받을 때는 원래 이름으로 저장됩니다.)
  · 화면에는 perf_doc 에 등록된 파일만 📄 가 그려집니다(supabase/eval_report.sql).

필요한 것: Python 3 (추가 설치 없음), Supabase **secret key**(sb_secret_…) 또는 예전 service_role 키.
  키는 Supabase → Project Settings → API Keys 에서 복사해 **환경변수**로만 넘기십시오. 파일·저장소에 적지 마십시오.

  Windows (명령 프롬프트):
    set SUPABASE_SECRET_KEY=sb_secret_...
    python upload_perf_reports.py --root "D:\\...\\성과평가" --dry-run     ← 먼저 찾기만 해 봅니다
    python upload_perf_reports.py --root "D:\\...\\성과평가"

  PowerShell:  $env:SUPABASE_SECRET_KEY="sb_secret_..."
"""
import argparse
import hashlib
import json
import os
import re
import sys
import unicodedata
import urllib.error
import urllib.parse
import urllib.request

BUCKET = "docs"
PREFIX = "perf/"


def nfc(s):
    return unicodedata.normalize("NFC", s)


def storage_key(path):
    """biz."성과평가" 값 → Storage 키. eval_report.sql 의 설명과 같아야 합니다."""
    return PREFIX + hashlib.md5(nfc(path).encode("utf-8")).hexdigest()[:16] + ".pdf"


def read_url_from_config():
    here = os.path.dirname(os.path.abspath(__file__))
    for cand in (os.path.join(here, "..", "config.js"), os.path.join(here, "config.js")):
        try:
            with open(cand, encoding="utf-8") as f:
                m = re.search(r'url\s*:\s*"([^"]+)"', f.read())
                if m:
                    return m.group(1)
        except OSError:
            pass
    return None


def request(method, url, key, body=None, headers=None):
    #  새 형식 secret key(sb_secret_…)는 apikey 헤더로만 보냅니다(게이트웨이가 service_role 권한으로 바꿔 줍니다).
    #  예전 service_role 키(JWT, eyJ…)는 Authorization 에도 넣어야 합니다.
    h = {"apikey": key}
    if not key.startswith("sb_"):
        h["Authorization"] = "Bearer " + key
    h.update(headers or {})
    req = urllib.request.Request(url, data=body, method=method, headers=h)
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            data = r.read()
            return r.status, data
    except urllib.error.HTTPError as e:
        return e.code, e.read()


def fetch_paths(base, key):
    url = base + "/rest/v1/biz?select=" + urllib.parse.quote("성과평가") + "&" + \
          urllib.parse.quote("성과평가") + "=not.is.null&limit=100000"
    st, data = request("GET", url, key)
    if st != 200:
        sys.exit("성과평가 목록을 받지 못했습니다 (%s): %s" % (st, data[:300].decode("utf-8", "replace")))
    return sorted({nfc(r["성과평가"]) for r in json.loads(data) if r.get("성과평가")})


def index_files(root):
    """root 아래 모든 파일을 'NFC 상대경로(/ 구분)' → 실제 경로 로 모읍니다(macOS 의 NFD 이름도 맞춥니다)."""
    idx = {}
    for d, _, files in os.walk(root):
        for fn in files:
            full = os.path.join(d, fn)
            rel = nfc(os.path.relpath(full, root).replace(os.sep, "/"))
            idx[rel] = full
            idx.setdefault(nfc(fn), full)          # 폴더 없이 파일만 모아 둔 경우도 찾습니다
    return idx


def main():
    ap = argparse.ArgumentParser(description="성과평가 보고서 PDF 를 Supabase 에 올립니다.")
    ap.add_argument("--root", required=True, help="경영판로·금융·… 폴더가 들어 있는 성과평가 폴더")
    ap.add_argument("--url", default=None, help="Supabase 주소(기본: config.js 에서 읽음)")
    ap.add_argument("--dry-run", action="store_true", help="올리지 않고 찾은 파일만 보여 줍니다")
    a = ap.parse_args()

    key = os.environ.get("SUPABASE_SECRET_KEY") or os.environ.get("SUPABASE_SERVICE_KEY")
    if not key:
        sys.exit("환경변수 SUPABASE_SECRET_KEY 에 secret key(sb_secret_…)를 넣고 다시 실행하십시오.")
    if key.startswith("sb_publishable_"):
        sys.exit("publishable 키로는 올릴 수 없습니다. secret key(sb_secret_…)를 쓰십시오.")
    base = (a.url or read_url_from_config() or "").rstrip("/")
    if not base:
        sys.exit("--url 로 Supabase 주소를 주십시오.")

    paths = fetch_paths(base, key)
    idx = index_files(a.root)
    found, missing = [], []
    for p in paths:
        f = idx.get(p) or idx.get(p.split("/")[-1])
        (found if f else missing).append((p, f))
    print("성과평가 보고서 %d개 중 %d개를 찾았습니다." % (len(paths), len(found)))
    for p, _ in missing:
        print("  [없음] " + p)
    if a.dry_run or not found:
        return

    ok = 0
    rows = []
    for i, (p, f) in enumerate(found, 1):
        k = storage_key(p)
        with open(f, "rb") as fh:
            body = fh.read()
        st, data = request("POST", base + "/storage/v1/object/" + BUCKET + "/" + k, key, body,
                           {"Content-Type": "application/pdf", "x-upsert": "true"})
        if st in (200, 201):
            ok += 1
            rows.append({"path": p, "key": k, "size": len(body)})
            print("  [%d/%d] 올림  %s" % (i, len(found), p))
        else:
            print("  [%d/%d] 실패  %s — %s %s" % (i, len(found), p, st, data[:200].decode("utf-8", "replace")))

    if rows:
        st, data = request("POST", base + "/rest/v1/perf_doc?on_conflict=path", key,
                           json.dumps(rows, ensure_ascii=False).encode("utf-8"),
                           {"Content-Type": "application/json",
                            "Prefer": "resolution=merge-duplicates,return=minimal"})
        if st not in (200, 201, 204):
            sys.exit("파일은 올렸지만 perf_doc 등록에 실패했습니다 (%s): %s" % (st, data[:300].decode("utf-8", "replace")))
    print("끝: %d개 올림, %d개 실패, %d개 파일 없음." % (ok, len(found) - ok, len(missing)))


if __name__ == "__main__":
    main()
