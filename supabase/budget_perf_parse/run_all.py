import sys, os, glob, json, traceback
from concurrent.futures import ProcessPoolExecutor
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import perfparse as P
D = sys.argv[1]; OUT = sys.argv[2]
def one(f):
    #  <앞머리>_<연도>_<해시>.hwpx → 앞머리/연도/해시.hwpx. 앞머리에 '_' 가 있어(all_budget · sme_budget) 뒤에서 둘을 나눕니다.
    key = '/'.join(os.path.basename(f).rsplit('_', 2))
    try:
        r = P.parse(f)
    except Exception as e:
        r = {'상태': '읽기실패', '지표': [], '원문': '', '사유': repr(e)[:300]}
    r['key'] = key
    return r
fs = sorted(glob.glob(D + '/*'))
with ProcessPoolExecutor(8) as ex, open(OUT, 'w') as o:
    for r in ex.map(one, fs, chunksize=8):
        o.write(json.dumps(r, ensure_ascii=False) + '\n')
