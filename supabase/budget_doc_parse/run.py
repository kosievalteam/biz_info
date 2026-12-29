import sys, os, json, traceback, multiprocessing as mp
sys.path.insert(0, os.path.dirname(__file__))
import parse26 as PZ
PZ.Y = int(os.environ.get('YEAR', '2026'))
def work(f):
    try:
        us = PZ.parse_file(f)
        for u in us:
            u['_nae'] = [[a, b, c] for a, b, c, _ in u.get('_nae', [])]
        return {'file': os.path.basename(f), 'units': us}
    except Exception as e:
        return {'file': os.path.basename(f), 'error': repr(e)[:300], 'tb': traceback.format_exc()[-800:]}
if __name__ == '__main__':
    d, outp = sys.argv[1], sys.argv[2]
    fs = sorted(os.path.join(d, x) for x in os.listdir(d) if x.endswith('.hwpx'))
    if len(sys.argv) > 3: fs = fs[:int(sys.argv[3])]
    with mp.Pool(4) as p, open(outp, 'w') as o:
        for r in p.imap(work, fs, chunksize=8):
            o.write(json.dumps(r, ensure_ascii=False, default=str) + '\n')
