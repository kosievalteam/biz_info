import sys, os, glob, json, traceback
from concurrent.futures import ProcessPoolExecutor
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import perfparse as P
D = sys.argv[1]; OUT = sys.argv[2]
def one(f):
    key = os.path.basename(f).replace('_', '/', 2)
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
