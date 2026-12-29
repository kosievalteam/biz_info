"""2026년 전부처 예산 사업설명서(옛 서식) 파서.
출력: 문서 하나당 사업 목록(dict). budget_doc 와 하위 표 구조에 맞춘 키를 씁니다.
"""
import re, sys, os, json, hashlib
sys.path.insert(0, os.path.dirname(__file__))
import hwpblocks as H
import perfparse as P

Y = 2026
SP = re.compile(r'\s+')


def norm(s):
    return SP.sub(' ', (s or '').replace('\u00a0', ' ').replace('\u3000', ' ')).strip()


def nz(s):
    return re.sub(r'\s', '', s or '')


NA = re.compile(r'^[:：\s\-]*(해당\s*(사항\s*)?(없음|없|無)|없음|-|N/?A|미해당)[\s\.。]*$')


def is_na(t):
    t = norm(t)
    return (not t) or bool(NA.match(t)) or (len(t) < 30 and re.search(r'해당\s*(사항\s*)?없', t) is not None)


NUM = re.compile(r'^[△▽\-−–]?\s*\d[\d,]*(\.\d+)?')


def num(s):
    if s is None:
        return None
    t = str(s).split('\n')[0]
    t = t.split('[')[0].split('/')[0]
    t = t.replace(' ', '').replace('\u00a0', '')
    t = t.replace('(', '').replace(')', '')
    if not t or t in ('-', '–', '−', '‐', '△', '0-'):
        return None
    m = NUM.match(t)
    if not m:
        return None
    g = m.group(0)
    neg = g[0] in '△▽-−–'
    g = re.sub(r'[^\d\.]', '', g)
    if not g or g == '.':
        return None
    try:
        v = float(g)
    except ValueError:
        return None
    if neg:
        v = -v
    return int(v) if v == int(v) and abs(v) < 1e15 else round(v, 4)


def bracket_num(s):
    m = re.search(r'\[\s*([△▽\-]?[\d,\.]+)\s*\]', s or '')
    return num(m.group(1)) if m else None


def year_in(s):
    s = s or ''
    m = re.search(r'(20\d{2})', s)
    if m:
        return int(m.group(1))
    m = re.search(r"[’'‘`](\d{2})(?!\d)", s)
    if m:
        return 2000 + int(m.group(1))
    return None


def cell_lines(tb):
    out = []
    for r in tb:
        cs = [c for c in r if c and c.strip()]
        # 병합칸 반복 제거
        seen = []
        for c in cs:
            if c not in seen:
                seen.append(c)
        if len(seen) == 1:
            out += [l for l in seen[0].split('\n')]
        elif seen:
            out.append(' | '.join(norm(c) for c in seen))
    return out


def blocks_lines(bl):
    out = []
    for k, v in bl:
        if k == 'p':
            out += v.split('\n')
        else:
            out += cell_lines(v)
    return [norm(l) for l in out if norm(l)]


def text_of(bl):
    return '\n'.join(blocks_lines(bl)) or None


MARKS = {'O', '○', '◯', 'o', '0', '●', '◎', 'V', 'v', '√', '✓', '✔', 'Y', 'y', '예', '해당', 'Ｏ', 'ㅇ', '〇', '⃝'}


def is_mark(c):
    return nz(c) in MARKS


BUL = r'[\-–−·ㆍ․•◦○●□■▪▶▷◆◇ㅇ\*※･∙‧・⋅▸►◈◎❍❏➢➤✓√①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳\s]'


def strip_bul(s):
    s = norm(s)
    s = re.sub(r'^(' + BUL + r'|\d{1,2}[\)\.]|[가-하][\)\.]|\(\d{1,2}\)|\[\d{1,2}\])+', '', s)
    return s.strip()


# ---------------- 섹션 나누기 ----------------
KEYS = [
    # 간이 서식(번호. 제목) — 짧은 줄만
    (r'^\d{1,2}\s*\.\s*(예산|예산안|지출|지출계획|사업비|계획)\s*(안)?\s*총괄.{0,20}$', 'total'),
    (r'^\d{1,2}\s*\.\s*사업\s*목적.{0,20}$', 'purpose'),
    (r'^\d{1,2}\s*\.\s*사업\s*근거.{0,20}$', 'law'),
    (r'^\d{1,2}\s*\.\s*주요\s*내용.{0,20}$', 'main'),
    (r'^\d{1,2}\s*\.\s*사업\s*(집행|진행)\s*절차.{0,40}$', 'proc'),
    (r'^[ㅇo○◦]\s*추진\s*경위\s*[:：]?\s*$', 'hist'),
    (r'^(가\s*\.|□)\s*(예산|예산안|지출|지출계획|사업비|계획)?\s*(안)?\s*총괄', 'total'),
    (r'^□\s*(기능별|내역사업별|목별|비목별|세부사업별)', 'amount'),
    (r'^나\s*\.\s*사업\s*설명', 'desc'),
    (r'^1\s*\)\s*사업\s*목적', 'purpose'),
    (r'^2\s*\)\s*사업\s*개요', 'overview'),
    (r'^□\s*사업\s*근거', 'law'),
    (r'^①\s*(법령|법적|근거|사업\s*근거)', 'law'),
    (r'^②\s*추진\s*경위', 'hist'),
    (r'^□\s*주요\s*내용', 'main'),
    (r'^①\s*사업\s*규모', 'scale'),
    (r'^②\s*사업\s*추진\s*체계', 'system'),
    (r'^3\s*\)\s*.{0,20}산출\s*(근거|내역)', 'calc'),
    (r'^4\s*\)\s*사업\s*효과', 'effect'),
    (r'^①.{0,30}성과\s*지표', 'perf'),
    (r'^②\s*성과\s*지표\s*이외', 'result'),
    (r'^③\s*향후', 'expect'),
    (r'^5\s*\)\s*(타당성|예비\s*타당성)', 'yeta'),
    (r'^6\s*\)\s*총사업비', 'tpc'),
    (r'^7\s*\)\s*사업\s*집행\s*절차', 'proc'),
    (r'^8\s*\)\s*각종\s*평가', 'eval'),
    (r'^8\s*\)\s*중기\s*재정', 'mid'),
    (r'^9\s*\)\s*.{0,12}(외부\s*지적|지적\s*사항|평가)', 'eval'),
    (r'^10\s*\)\s*향후', 'plan'),
    (r'^11\s*\)\s*.{0,20}평가', 'eval2'),
    (r'^12\s*\)\s*.{0,20}자체\s*평가', 'eval3'),
    (r'^1[234]\s*\)\s*부처\s*건의', 'sugg'),
    (r'^다\s*\.\s*.{0,20}결산', 'settle0'),
    (r'^1\s*\)\s*결산표', 'settle'),
    (r'^□\s*부처\s*결산', 'settle'),
    (r'^□\s*(출연|보조|출연\s*[·ㆍ]\s*보조).{0,20}실집행', 'realexec'),
    (r'^2\s*\)\s*주요\s*결산', 'snote'),
    (r'^□\s*20\d{2}\s*~?\s*(20\d{2})?\s*년?\s*결산\s*주요\s*지적', 'snote'),
    (r'^□\s*20\d{2}\s*년?\s*이\s*[․·ㆍ.]?\s*전용', 'snote_x'),
    (r'^□\s*20\d{2}\s*년?\s*예비비', 'snote_x'),
    (r'^[라마바]\s*\.', 'etc'),
]
KEYS = [(re.compile(p), k) for p, k in KEYS]


def head_rest(t):
    m = re.search(r'[:：]\s*(.*)$', t)
    return m.group(1).strip() if m else ''


def sections(bl):
    sec = {'head': []}
    cur = 'head'
    heads = {}
    for k, v in bl:
        if k == 'p':
            t = norm(v)
            hit = None
            for rx, key in KEYS:
                if rx.match(t):
                    hit = key
                    break
            if hit:
                # 성과지표 key 는 효과 섹션 안에서만
                if hit in ('perf', 'result', 'expect') and cur not in ('effect', 'perf', 'result', 'expect'):
                    hit = None
                if hit in ('scale', 'system') and cur not in ('main', 'scale', 'system', 'hist', 'law', 'overview'):
                    hit = None
                if hit == 'law' and t.startswith('①') and cur not in ('law', 'overview'):
                    hit = None
                if hit == 'hist' and cur not in ('law', 'overview', 'hist'):
                    hit = None
            if hit:
                cur = hit
                sec.setdefault(cur, [])
                heads.setdefault(cur, t)
                r = head_rest(t)
                if r:
                    sec[cur].append(('p', r))
                continue
        sec.setdefault(cur, []).append((k, v))
    return sec, heads


# ---------------- 머리 표 ----------------
def parse_head(tbs, out):
    rows = []
    for tb in tbs:
        rows += tb
    W = max((len(r) for r in rows), default=0)
    rows = [list(r) + [''] * (W - len(r)) for r in rows]
    # 제목
    for r in rows[:4]:
        for c in r:
            t = norm(c)
            if t and nz(t) != '사업명' and re.search(r'\(\s*\d', t):
                out['제목원문'] = t
                break
        if out.get('제목원문'):
            break
    tt = out.get('제목원문') or ''
    nm = re.sub(r'^\s*\(\s*\d+\s*\)\s*', '', tt)
    nm = re.sub(r'\s*\(\s*[\d\s~,\-/·ㆍ]+\s*\)\s*$', '', nm)
    out['세부사업명'] = nm.strip() or None
    lab = {}
    for i, r in enumerate(rows):
        if nz(r[0]) == '구분' and i + 1 < len(rows) and nz(rows[i + 1][0]) == '코드':
            code, name = rows[i + 1], (rows[i + 2] if i + 2 < len(rows) and nz(rows[i + 2][0]) == '명칭' else [''] * W)
            for j in range(1, W):
                L = nz(r[j])
                if L:
                    lab[L] = (norm(code[j]), norm(name[j]))
    def get(*names):
        for n in names:
            for L, v in lab.items():
                if L.startswith(n):
                    return v
        return ('', '')
    def split_cn(v):
        c, n = v
        m = re.match(r'^(\d+)\s*/\s*(.+)$', c)
        if m:
            return m.group(1), m.group(2).strip()
        if c and not re.search(r'\d', c) and not n:
            return None, c
        return (c or None), (n or None)
    c, n = split_cn(get('회계', '기금'))
    out['회계'] = n or c
    c, n = split_cn(get('소관'))
    out['소관_원문'] = n or c
    v = get('실국', '실·국', '실ㆍ국')
    out['실국'] = v[0] or v[1] or None
    v = get('계정')
    out['계정'] = (v[0] or v[1] or None)
    for key, lb in (('분야', '분야'), ('부문', '부문'), ('프로그램', '프로그램'), ('단위사업', '단위사업'), ('세부사업', '세부사업')):
        c, n = get(lb)
        if key == '세부사업':
            out['세부사업코드'] = c or None
            continue
        out[key + '코드'] = c or None
        out[key] = n or None
    if out.get('회계'):
        out['재원구분'] = '기금' if '기금' in out['회계'] else '회계'
    # 사업 성격, 지원형태
    def flags(labels, keymap):
        for i, r in enumerate(rows):
            cells = [nz(x) for x in r]
            if all(any(c.startswith(l) for c in cells) for l in labels[:2]):
                cols = [(j, cells[j]) for j in range(W) if cells[j]]
                spans = []
                for idx, (j, L) in enumerate(cols):
                    j2 = cols[idx + 1][0] if idx + 1 < len(cols) else W
                    spans.append((L, j, j2))
                for r2 in rows[i + 1:i + 5]:
                    if norm(r2[0]).startswith('□'):
                        break
                    vals = {}
                    anyv = False
                    for L, j, j2 in spans:
                        cs = [norm(x) for x in r2[j:j2] if norm(x)]
                        vals[L] = cs
                        if cs:
                            anyv = True
                    if anyv and not any(any(nz(c) in ('2025예산시소관', '2026예산시소관') or '소관' in c for c in cs) for cs in vals.values()):
                        res = {}
                        for L, cs in vals.items():
                            for pref, key, kind in keymap:
                                if L.startswith(pref):
                                    if kind == 'flag':
                                        res[key] = any(is_mark(c) for c in cs)
                                    else:
                                        t = ' '.join(c for c in cs if not is_mark(c))
                                        res[key] = t if t and t not in ('-', '–') else None
                        return res
                return {}
        return {}
    f = flags(['신규', '계속'], [('신규', '신규', 'flag'), ('계속', '계속', 'flag'), ('완료', '완료', 'flag'),
                               ('예비타당성', '예비타당성', 'flag'), ('총사업비', '총사업비관리', 'flag'), ('총액계상', '총액계상', 'flag')])
    for k in ('신규', '계속', '완료'):
        if k in f:
            out[k] = f[k]
    for k in ('예비타당성', '총사업비관리', '총액계상'):
        if k in f:
            out[k] = 'Y' if f[k] else 'N'
    f = flags(['직접', '출자'], [('직접', '직접', 'flag'), ('출자', '출자', 'flag'), ('출연', '출연', 'flag'), ('보조', '보조', 'flag'),
                               ('융자율', '융자율', 'text'), ('융자', '융자', 'flag'), ('국고보조율', '국고보조율', 'text')])
    for k, v in f.items():
        out[k] = v
    # 소관부처·시행주체
    ag = []
    start = None
    for i, r in enumerate(rows):
        t = norm(r[0])
        if t.startswith('□') and ('시행주체' in t or '담당자' in t or '소관부처' in t):
            start = i
            break
    if start is not None and start + 1 < len(rows):
        hdr = rows[start + 1]
        gcol = next((j for j in range(W) if nz(hdr[j]) == '구분'), None)
        if gcol is not None:
            data = rows[start + 2:]
            vcol = None
            for j in range(gcol + 1, W):
                if any(norm(d[j]) for d in data):
                    vcol = j
                    break
            name = gub = None
            acc = {}
            order = []
            for d in data:
                if norm(d[0]).startswith('□'):
                    break
                if norm(d[0]):
                    name = norm(d[0])
                if norm(d[gcol]):
                    gub = norm(d[gcol])
                v = norm(d[vcol]) if vcol is not None else ''
                v = v.replace(' / ', '').replace('\n', '')
                if not v or not name or not gub:
                    continue
                if re.search(r'실\s*[·ㆍ]?\s*국|과\s*\(?팀\)?\s*명|성명|연락처|전화|부서명|담당자|직위|직급', v) and len(v) < 20:
                    continue
                kk = (name, gub)
                if kk not in acc:
                    acc[kk] = []
                    order.append(kk)
                if v not in acc[kk]:
                    acc[kk].append(v)
            for (name, gub) in order:
                gk = '소관부처' if '소관' in gub else ('사업시행주체' if '시행' in gub else gub)
                ag.append({'내역사업명': name, '구분': gk, '기관명': ','.join(acc[(name, gub)])})
    out['agency'] = ag


# ---------------- 총괄표 ----------------
def col_labels(tb, nhead):
    W = max(len(r) for r in tb)
    rows = [list(r) + [''] * (W - len(r)) for r in tb[:nhead]]
    labs = []
    carry0 = ''
    carry1 = ''
    for j in range(W):
        a = norm(rows[0][j]) if rows else ''
        if a:
            carry0 = a
            carry1 = ''
        b = norm(rows[1][j]) if nhead > 1 else ''
        c = norm(rows[2][j]) if nhead > 2 else ''
        if b:
            carry1 = b
        elif c:
            b = carry1
        labs.append((carry0 if j > 0 else a, b, c))
    return labs


def is_data_row(r):
    t = norm(r[0]) if r else ''
    if not t:
        return False
    if t[0] in '○ㆍ·․•-◦▪□': 
        return True
    if nz(t) in ('합계', '계', '소계', '총계'):
        return True
    nums = sum(1 for c in r[1:] if num(c) is not None or norm(c) in ('-', '–'))
    return nums >= max(2, (len(r) - 1) // 2)


def drop_unit_rows(tb):
    out = []
    for r in tb:
        cs = [norm(c) for c in r if norm(c)]
        if len(set(cs)) == 1 and re.match(r'^\(?\s*(단위|금액\s*단위)', cs[0]):
            continue
        out.append(r)
    return out


def n_header(tb):
    for i, r in enumerate(tb):
        if i > 0 and is_data_row(r):
            return i
    return min(2, len(tb))


def parse_total(bl, out):
    for k, v in bl:
        if k != 't':
            continue
        v = drop_unit_rows(v)
        if len(v) < 2:
            continue
        nh = n_header(v)
        labs = col_labels(v, nh)
        data = [r for r in v[nh:] if norm(r[0]) or any(num(c) is not None for c in r)]
        if not data:
            continue
        r = data[0]
        res = {}
        for j, (a, b, c) in enumerate(labs):
            if j == 0 or j >= len(r):
                continue
            L = nz(a + b + c)
            sub = nz(b + c)
            y = year_in(a)
            key = None
            if '/A' in L or '%' in sub or '증감률' in L:
                key = '증감률'
            elif '증감' in L:
                key = '증감액'
            elif '결산' in L:
                key = '전전년결산'
            elif '(B)' in sub or '확정' in sub or '조정' in sub:
                key = '확정'
            elif '요구' in sub:
                key = '당년요구안'
            elif '정부안' in sub:
                key = '정부안'
            elif '추경' in sub or '수정' in sub:
                key = '전년추경'
            elif y == Y:
                key = '확정'
            else:
                key = '전년본예산'
            if key and key not in res:
                res[key] = num(r[j])
        if res:
            out.update(res)
            return


# ---------------- 기능별·비목별 예산 ----------------
def mk_class(t):
    c = t[0]
    o = ord(c)
    if c in '①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳❶❷❸❹❺❻❼❽❾❿➀➁➂➃➄➅➆➇➈➉' or o >= 0xF0000 or 0xE000 <= o <= 0xF8FF:
        return 'circ'
    if c in '·ㆍ․•∙･‧・⋅':
        return 'dot'
    if c in '-–−‐':
        return 'dash'
    if re.match(r'^[가-하]\s*[\.\)]', t):
        return 'kor'
    if re.match(r'^\(?\d{1,2}\s*[\.\)]', t):
        return 'num'
    if re.match(r'[0-9A-Za-z가-힣\(\[]', c):
        return ''
    return c


def parse_amount(bl, out):
    rows_out = []
    nae = []
    seq = [0]
    for k, v in bl:
        if k != 't':
            continue
        v = drop_unit_rows(v)
        if len(v) < 2:
            continue
        nh = n_header(v)
        if nh == 0 or nh >= len(v):
            continue
        labs = col_labels(v, nh)
        cmap = {}
        extra = {}
        for j, (a, b, c) in enumerate(labs):
            if j == 0:
                continue
            y = year_in(a) or year_in(b)
            L = nz(b + c)
            key = None
            if y == Y - 2:
                pre = '전전년'
                if '현액' in L: key = pre + '현액'
                elif '집행' in L: key = pre + '집행'
                elif '이월' in L: key = pre + '이월'
                elif '불용' in L: key = pre + '불용'
                elif '예산' in L or '추경' in L or not L: key = pre + '예산'
            elif y == Y - 1:
                if '예상' in L: key = None
                elif '현액' in L: key = '전년현액'
                elif '집행' in L: key = '전년집행'
                elif '이월' in L or '불용' in L: key = None
                elif '예산' in L or '추경' in L or not L: key = '전년예산'
            elif y == Y:
                key = '정부안'
            if key and key not in cmap.values():
                cmap[j] = key
            else:
                extra[j] = ' '.join(x for x in (a, b, c) if x)
        if '정부안' not in cmap.values():
            continue
        gub = '기능별'
        t0 = len(rows_out)
        n0 = len(nae)
        marks = []
        for r in v[nh:]:
            t = norm(r[0])
            if not t:
                continue
            seq[0] += 1
            kind = None
            tz = nz(t)
            if t.startswith('○') or tz in ('합계', '계', '총계') or '(합계)' in tz or tz.endswith('합계'):
                kind = '합계'
                if '기능' in tz and ('비목' in tz or '목별' in tz):
                    gub = '기능·비목별'
                elif '비목' in tz or '목별' in tz:
                    gub = '비목별'
                elif '기능' in tz or '내역' in tz:
                    gub = '기능별'
            if kind == '합계':
                marks = []
            else:
                mk = mk_class(t)
                if mk not in marks:
                    marks.append(mk)
                lvl = marks.index(mk) + 2
                if gub == '비목별':
                    kind = '비목'
                elif gub == '기능·비목별':
                    kind = '내역' if lvl == 2 else '비목'
                else:
                    kind = '내역' if lvl == 2 else '내내역'
            name = strip_bul(t)
            code = None
            m = re.search(r'\(\s*(\d{3}\s*-\s*\d{2})\s*\)\s*$', name)
            if m:
                code = nz(m.group(1))
                name = name[:m.start()].strip()
            if kind == '합계':
                name = '합계'
            row = {'구분': gub, '행순번': seq[0], '행종류': kind if kind != '내내역' else '내역', '항목명': name, '비목코드': code, '_lvl': 3 if kind == '내내역' else 2}
            for j, key in cmap.items():
                row[key] = num(r[j]) if j < len(r) else None
            ex = {}
            for j, lab in extra.items():
                if j < len(r) and norm(r[j]) not in ('', '-', '–'):
                    ex[lab] = norm(r[j])
            for j, key in cmap.items():
                if j < len(r):
                    b = bracket_num(r[j])
                    if b is not None:
                        ex[key + ' 실집행'] = b
            row['기타값'] = ex or None
            rows_out.append(row)
            if gub == '기능별' and kind in ('내역', '내내역'):
                nae.append((2 if kind == '내역' else 3, name, row.get('정부안'), row))
        tb_rows = rows_out[t0:]
        fn = [x for x in tb_rows if x['구분'] == '기능별']
        if fn and not any(x['행종류'] == '합계' for x in fn) and len(fn) >= 3:
            f0 = fn[0]
            rest = [x for x in fn[1:] if x['행종류'] == '내역' and x.get('_lvl') == fn[1].get('_lvl')]
            sm = sum(x.get('정부안') or 0 for x in rest)
            same_name = nz(f0['항목명']) and nz(f0['항목명']) == nz(out.get('세부사업명'))
            if f0.get('정부안') is not None and (abs(sm - f0['정부안']) <= 0.5 or same_name) and sm > 0:
                f0['행종류'] = '합계'
                f0['항목명'] = '합계'
                nae[:] = nae[:n0] + [x for x in nae[n0:] if x[3] is not f0]
    out['amount'] = rows_out
    out['_nae'] = nae


# ---------------- 사업목적·내용 ----------------
def match_name(s, names):
    z = nz(s)
    if not z:
        return None
    best = None
    for n in names:
        nn = nz(n)
        if not nn:
            continue
        if z == nn or (len(nn) >= 3 and (z.startswith(nn) or nn.startswith(z) and len(z) >= 4)):
            if best is None or len(nn) > len(nz(best)):
                best = n
    return best


def parse_purpose(bl, names, out):
    lines = []
    tab = {}
    for k, v in bl:
        if k == 't' and v and all(len([c for c in r if norm(c)]) == 2 for r in v) and any(nz(r[0]).startswith('사업목적') or nz(r[0]).startswith('사업내용') for r in v):
            for r in v:
                cs = [norm(c.replace('\n', ' ')) for c in r if norm(c)]
                if nz(cs[0]).startswith('사업목적'):
                    tab['목적'] = cs[1]
                elif nz(cs[0]).startswith('사업내용'):
                    tab['내용'] = cs[1]
            continue
        lines += blocks_lines([(k, v)])
    items = []
    cur = None
    pre = []
    for l in lines:
        m = re.match(r'^' + BUL + r'*\(([^()]{2,60})\)\s*(.*)$', l)
        nm = match_name(m.group(1), names) if m else None
        if nm:
            cur = {'사업명': nm, 'lines': [l]}
            items.append(cur)
        elif cur:
            cur['lines'].append(l)
        else:
            pre.append(l)
    res = []
    if tab:
        res.append({'사업명': out.get('세부사업명'), '목적': tab.get('목적'), '내용': tab.get('내용') or ('\n'.join(lines) or None)})
    elif items:
        if pre:
            res.append({'사업명': out.get('세부사업명'), '목적': None, '내용': '\n'.join(pre)})
        for it in items:
            res.append({'사업명': it['사업명'], '목적': None, '내용': '\n'.join(it['lines'])})
    elif lines:
        res.append({'사업명': out.get('세부사업명'), '목적': None, '내용': '\n'.join(lines)})
    out['content'] = res


# ---------------- 법령 ----------------
LAW_B = re.compile(r'[「｢『\[]\s*([^」｣』\]]{2,80}?)\s*[」｣』\]]')
ART = re.compile(r'^\s*(?:\([^)]{0,30}\)\s*)?(제\s*\d+\s*조(?:\s*의\s*\d+)?(?:\s*제\s*\d+\s*항)?(?:\s*제\s*\d+\s*호)?)(?:\s*\(([^)]{1,40})\))?')
LAW_U = re.compile(r'([가-힣A-Za-z0-9·ㆍ\s]{2,40}?(?:법률|법|시행령|시행규칙|규칙|규정|조례|협정|조약|훈령|고시|지침))\s*(제\s*\d+\s*조(?:\s*의\s*\d+)?(?:\s*제\s*\d+\s*항)?)(?:\s*\(([^)]{1,40})\))?')


def parse_law(text):
    res = []
    seen = set()
    for line in (text or '').split('\n'):
        found = False
        for m in LAW_B.finditer(line):
            name = norm(m.group(1))
            if not re.search(r'(법|령|규칙|규정|조례|협정|조약|훈령|고시|지침|헌법)', name):
                continue
            a = ART.match(line[m.end():])
            art = nz(a.group(1)) if a else None
            tit = norm(a.group(2)) if a and a.group(2) else None
            k = (name, art)
            if k not in seen:
                seen.add(k)
                res.append({'법령명': name, '조번호': art, '조제목': tit, '원문': line})
            found = True
        if not found:
            for m in LAW_U.finditer(line):
                name = strip_bul(m.group(1))
                name = re.sub(r'^.*[\(（]', '', name).strip()
                if len(name) < 3:
                    continue
                art = nz(m.group(2))
                tit = norm(m.group(3)) if m.group(3) else None
                k = (name, art)
                if k not in seen:
                    seen.add(k)
                    res.append({'법령명': name, '조번호': art, '조제목': tit, '원문': line})
    for i, r in enumerate(res, 1):
        r['순번'] = i
    return res


# ---------------- 추진경위 ----------------
DT = re.compile(r"([’'‘`´ʼ′]\s*(\d{2})\s*(?:\.\s*(\d{1,2}))?|((?:19|20)\d{2})\s*(?:[\.년]\s*(\d{1,2}))?)")


def parse_hist(lines):
    items = []
    for l in lines:
        body = strip_bul(l)
        if not body or is_na(body):
            continue
        sub = norm(l).startswith(('*', '※')) or body.startswith(('*', '※'))
        m = DT.search(body)
        if sub or not m:
            if items:
                items[-1]['내용'] += '\n' + body
            else:
                items.append({'시점': None, '연도': None, '월': None, '내용': body})
            continue
        if m.group(2):
            y = 2000 + int(m.group(2)) if int(m.group(2)) < 50 else 1900 + int(m.group(2))
            mo = m.group(3)
        else:
            y = int(m.group(4))
            mo = m.group(5)
        mo = int(mo) if mo and 1 <= int(mo) <= 12 else None
        at_start = m.start() <= 2
        if at_start:
            rest = body[m.end():]
            # 시점 뒤 남은 날짜 표기(~, 일 등) 포함
            m2 = re.match(r"^[\d\.\s~∼\-’'‘년월일]*", rest)
            tail = m2.group(0) if m2 else ''
            sij = norm(body[:m.end()] + tail).rstrip(' :')
            content = rest[len(tail):].lstrip(' :：-)')
        else:
            sij = norm(m.group(0))
            content = body
        items.append({'시점': sij, '연도': y, '월': mo, '내용': content or body})
    for i, r in enumerate(items, 1):
        r['순번'] = i
    return items


# ---------------- 사업규모·추진체계 ----------------
def after_colon(s):
    m = re.search(r'[:：]\s*(.*)$', s)
    return m.group(1).strip() if m else None


def parse_scale(bl, out):
    lines = blocks_lines([(k, v) for k, v in bl if k == 'p'])
    for i, l in enumerate(lines):
        b = strip_bul(l)
        if b.startswith('총사업비') and '총사업비' not in out:
            v = after_colon(b)
            if v is None:
                v = re.sub(r'^총사업비\s*(\([^)]*\))?', '', b).strip()
            out['총사업비'] = None if is_na(v) else v
        elif b.startswith('사업기간') and not out.get('사업기간'):
            v = after_colon(b)
            if v is None:
                v = re.sub(r'^사업기간', '', b).strip()
            out['사업기간'] = v or None
    pd = out.get('사업기간') or ''
    ys = []
    for m in DT.finditer(pd):
        if m.group(2):
            ys.append(2000 + int(m.group(2)))
        else:
            ys.append(int(m.group(4)))
    if ys:
        out['시작연도'] = ys[0]
        if len(ys) > 1 and ('~' in pd or '∼' in pd or '-' in pd):
            out['종료연도'] = ys[1]
    yearly = []
    for k, v in bl:
        if k != 't' or len(v) < 2:
            continue
        r0 = [norm(c) for c in v[0]]
        if not (nz(r0[0]) in ('연도', '구분', '년도') and sum(1 for c in r0[1:] if year_in(c)) >= 2):
            continue
        for r in v[1:]:
            if '사업비' in nz(r[0]) or '예산' in nz(r[0]) or len(v) == 2:
                for j in range(1, min(len(r0), len(r))):
                    y = year_in(r0[j])
                    if y and not any(x['연도'] == y for x in yearly):
                        yearly.append({'연도': y, '사업비': num(r[j]), '원문': norm(r[j]) or None})
                break
        if yearly:
            break
    out['yearly'] = yearly


def parse_system(bl, names, out):
    lines = blocks_lines([(k, v) for k, v in bl if k == 'p'])
    keys = (('사업시행방법', '시행방법'), ('시행방법', '시행방법'), ('사업시행주체', '시행주체'), ('시행주체', '시행주체'), ('수혜자', '수혜자'))
    for i, l in enumerate(lines):
        b = strip_bul(l)
        bz = nz(b)
        for pre, key in keys:
            if (bz.startswith(nz(pre)) or bz.startswith('사업' + nz(pre))) and not out.get(key):
                v = after_colon(b)
                if not v and i + 1 < len(lines) and not strip_bul(lines[i + 1]).startswith(('사업', '보조')):
                    v = strip_bul(lines[i + 1])
                out[key] = v or None
                break
    sup = []
    for k, v in bl:
        if k != 't' or len(v) < 2:
            continue
        h = [nz(c) for c in v[0]]
        if not (any('기관' in c for c in h) and any('지원' in c or '금액' in c for c in h)):
            continue
        cols = {}
        for j, c in enumerate(h):
            if ('사업명' in c) and 'name' not in cols: cols['name'] = j
            elif c == '구분' and 'gub' not in cols: cols['gub'] = j
            elif '기관' in c and 'org' not in cols: cols['org'] = j
            elif '금액' in c and 'amt' not in cols: cols['amt'] = j
            elif '비율' in c and 'rate' not in cols: cols['rate'] = j
            elif '근거' in c and 'law' not in cols: cols['law'] = j
        start = 1
        if len(v) > 2 and not any(num(c) is not None for c in v[1]) and not norm(v[1][0]):
            start = 2
        carry = {}
        for r in v[start:]:
            vals = {}
            for key, j in cols.items():
                vals[key] = norm(r[j].replace('\n', ' ')) if j < len(r) else ''
            if not any(vals.values()):
                continue
            if all(is_na(x) for x in vals.values() if x):
                continue
            for key in ('name', 'gub', 'org', 'law'):
                if vals.get(key):
                    carry[key] = vals[key]
                else:
                    vals[key] = carry.get(key, '')
            amt = vals.get('amt', '')
            a = num(amt)
            if a is not None and '억' in amt:
                a = a * 100
            elif a is not None and '천원' in amt:
                a = a / 1000
            sup.append({'내역사업명': vals.get('name') or None, '구분': vals.get('gub') or None, '기관명': vals.get('org') or None,
                        '지원금액': a, '지원비율': vals.get('rate') or None, '법적근거': vals.get('law') or None})
        break
    out['support'] = sup


# ---------------- 산출근거 ----------------
ARROW = re.compile(r'([△▽\-]?[\d,]+(?:\.\d+)?)\s*(?:백만원|백만)?\s*(?:\)\s*)?(?:→|⇒|->|➡|⟶)\s*(?:\([^)]{0,20}\)\s*)?([△▽\-]?[\d,]+(?:\.\d+)?)')


def mclass(l):
    t = norm(l)
    c = t[:1]
    if c in '①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳':
        return 'circ'
    if re.match(r'^[가-하]\s*[\.\)]', t):
        return 'kor'
    if re.match(r'^\d{1,2}\s*[\.\)]', t):
        return 'num'
    if re.match(r'^\(\d{1,2}\)', t):
        return 'pnum'
    if c in '□■○◦ㅇ●◎▣<[【-–·ㆍ':
        return c
    return 'none'


def parse_calc(bl, names):
    lines = blocks_lines(bl)
    if not lines or (len(lines) <= 2 and all(is_na(strip_bul(l)) for l in lines)):
        return []
    heads = []
    for i, l in enumerate(lines):
        b = strip_bul(l)
        b2 = re.split(r'[:：(]', b)[0]
        nm = match_name(b2, names) if names else None
        if nm and not re.match(r'^[\-–·ㆍ\*※]', norm(l)):
            heads.append((i, nm))
    if heads:
        mc = mclass(lines[heads[0][0]])
        heads = [h for h in heads if mclass(lines[h[0]]) == mc]
    if not heads:
        top = None
        for i, l in enumerate(lines):
            t = norm(l)
            if t[:1] in '□①②③④⑤⑥⑦⑧⑨⑩○◦ㅇ':
                top = t[:1] if t[:1] not in '①②③④⑤⑥⑦⑧⑨⑩' else '①'
                break
        if top:
            for i, l in enumerate(lines):
                t = norm(l)[:1]
                if (top == '①' and t in '①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮') or t == top:
                    heads.append((i, None))
    res = []
    if not heads:
        res.append({'내역사업명': None, 'lines': lines})
    else:
        if heads[0][0] > 0:
            res.append({'내역사업명': None, 'lines': lines[:heads[0][0]]})
        for n, (i, nm) in enumerate(heads):
            j = heads[n + 1][0] if n + 1 < len(heads) else len(lines)
            res.append({'내역사업명': nm, 'lines': lines[i:j]})
    out = []
    for it in res:
        ls = it['lines']
        head = ls[0]
        nm = it['내역사업명']
        if nm is None and heads:
            b = strip_bul(head)
            nm = norm(re.split(r'[:：]|\(\s*[’\'‘ʼ′]?\d', b)[0]) or None
            if nm and len(nm) > 60:
                nm = nm[:60]
        expl, calc = [], []
        mode = None
        for l in ls[1:]:
            b = strip_bul(l)
            m = re.match(r'^\(\s*(설명|요구|사유|내용|산출|산출근거|산출내역)\s*\)\s*[:：]?\s*(.*)$', b)
            if m:
                mode = 'calc' if m.group(1).startswith('산출') else 'expl'
                (calc if mode == 'calc' else expl).append(m.group(2))
            elif mode:
                (calc if mode == 'calc' else expl).append(b)
        a = ARROW.search(' '.join(ls[:2]))
        prev = num(a.group(1)) if a else None
        cur = num(a.group(2)) if a else None
        out.append({'내역사업명': nm, '전년예산': prev, '정부안': cur,
                    '증감액': (round(cur - prev, 4) if prev is not None and cur is not None else None),
                    '머리줄': head, '설명': '\n'.join(expl) or None, '산출근거': '\n'.join(calc) or None, '원문': '\n'.join(ls)})
    for i, r in enumerate(out, 1):
        r['순번'] = i
    return out


# ---------------- 성과지표 ----------------
def parse_perf(bl):
    inds = []
    for k, v in bl:
        if k == 't':
            a = P.parse_table_A(v)
            if a:
                inds += a
    if not inds:
        inds = P.parse_B(bl) or []
    res = []
    for i, x in enumerate(inds, 1):
        nm, unit = P.split_unit(x['원지표명']) if x.get('원지표명') else ('', None)
        res.append({'순번': i, '지표명': nm or x.get('원지표명'), '단위': unit, '측정산식': x.get('측정산식') or None,
                    '목표치근거': x.get('목표치근거') or None, '자료수집': x.get('자료수집') or None,
                    '비고': x.get('가중치') or None, '값': x.get('값') or {}})
    return res


def parse_result(bl):
    res = []
    for k, v in bl:
        if k == 't':
            for r in v:
                cs = [c for c in r if norm(c)]
                if len(cs) >= 2 and year_in(cs[0]) and len(nz(cs[0])) <= 12:
                    res.append({'연도': year_in(cs[0]), '연도_원문': norm(cs[0]), '내용': '\n'.join(norm(x) for x in '\n'.join(cs[1:]).split('\n') if norm(x))})
            if res:
                continue
            ls = cell_lines(v)
        else:
            ls = v.split('\n')
        for l in ls:
            t = norm(l)
            if not t or is_na(t):
                continue
            m = re.match(r"^[\(\[<]?\s*((?:20\d{2}|[’'‘ʼ′]\d{2})\s*년?(?:도)?)\s*[\)\]>]?\s*[:：]?\s*(.*)$", strip_bul(t))
            if m and m.group(1) and len(m.group(2)) < len(t) and (t.startswith(('(', '[', '<', '□', '○', '◦', 'ㅇ')) or re.match(r'^(20\d{2}|[’\'‘ʼ′]\d{2})', strip_bul(t))) and len(strip_bul(t)) - len(m.group(2)) <= 12:
                res.append({'연도': year_in(m.group(1)), '연도_원문': norm(m.group(1)), '내용': m.group(2) or ''})
            elif res:
                res[-1]['내용'] = (res[-1]['내용'] + '\n' + t).strip()
            else:
                res.append({'연도': None, '연도_원문': None, '내용': t})
    return [r for r in res if r['내용'] and not is_na(r['내용'])]


# ---------------- 평가·지적 ----------------
GRADE = re.compile(r"[\(（'‘’\"“”]\s*(매우\s*우수|우수|양호|보통|미흡|매우\s*미흡|부진|개선\s*필요|탁월)\s*[\)）'‘’\"“”]")


def gub_of(t, default):
    if '후속' in t and '조치' in t:
        return '후속조치'
    if '국회' in t or '예결위' in t or '예정처' in t or '국정감사' in t:
        return '국회지적'
    if '감사원' in t or '총리실' in t or '국무총리' in t or '시민단체' in t or '언론' in t or '민원' in t:
        return '감사원등'
    if '평가' in t:
        return '정부평가'
    return default


def parse_eval(parts):
    res = []
    for default, bl in parts:
        lines = blocks_lines(bl)
        gub = default
        title = None
        ctxy = None
        cur = None
        lvl = None
        for l in lines:
            t = norm(l)
            if not t:
                continue
            b = strip_bul(t)
            m = re.match(r'^(\d{1,2})\s*\)\s*(.*)$', t)
            if m and len(m.group(2)) < 260 and not re.match(r'^\d', m.group(2)):
                gub = gub_of(m.group(2), default)
                title = None
                ctxy = None
                cur = None
                lvl = None
                rest = head_rest(m.group(2))
                if not rest or is_na(rest):
                    continue
                t = rest
                b = strip_bul(rest)
            if is_na(b):
                continue
            my = re.match(r"^[’'‘ʼ′]?(\d{2}|20\d{2})\s*(년|년도|회계연도)?\s*(예산|결산|국정감사|국감)?\s*[:：]?$", b)
            if my or (len(b) <= 25 and re.match(r"^[’'‘ʼ′]?(\d{2}|20\d{2})\s*(년|회계연도)", b)):
                yv = int(re.match(r"^[’'‘ʼ′]?(\d+)", b).group(1))
                ctxy = yv + 2000 if yv < 100 else yv
                title = b
                cur = None
                lvl = None
                continue
            mk = t[:1]
            mt = re.match(r'^\(\s*(지적|평가|의견|결과|조치|조치결과|조치사항|후속조치|대책|조치계획)\s*\)\s*[:：]?\s*(.*)$', b)
            if mt:
                if mt.group(1) in ('지적', '평가', '의견'):
                    cur = {'구분': gub, '평가지적명': title, '연도': year_in(mt.group(2)) or ctxy, '의견_지적': mt.group(2), '결과_조치': None}
                    res.append(cur)
                elif cur:
                    cur['결과_조치'] = ((cur['결과_조치'] or '') + '\n' + mt.group(2)).strip()
                continue
            if t[:1] in '→⇒➡' or b.startswith(('→', '⇒')):
                if cur:
                    cur['결과_조치'] = ((cur['결과_조치'] or '') + '\n' + b.lstrip('→⇒➡ ')).strip()
                continue
            is_bullet = bool(re.match(r'^(' + BUL + r'|[가-하]\)|\(\d+\)|\d+\.)', t)) and t[:1] not in '<[【'
            if not is_bullet or t.startswith(('□',)) and len(b) < 50 and not re.search(r'(필요|요망|바람|권고|지적)', b):
                # 문맥 제목 (보고서명, 연도, 사업명 등)
                if len(b) < 70:
                    title = b
                    y = year_in(b)
                    if y:
                        ctxy = y
                    continue
            if t.startswith(('*', '※')) and cur:
                cur['의견_지적'] += '\n' + b
                continue
            if lvl is None:
                lvl = mk
            if mk != lvl and cur is not None:
                cur['의견_지적'] += '\n' + b
                continue
            yy = re.search(r"[’'‘ʼ′](\d{2})\s*(?:년|\.|\s|예산|결산|국정|국감|,|\))", b)
            y = (2000 + int(yy.group(1))) if yy else (year_in(b) if re.search(r'20\d{2}\s*(년|회계연도)', b) else ctxy)
            g2 = gub if gub != '기타' else gub_of(b + ' ' + (title or ''), '기타')
            cur = {'구분': g2, '평가지적명': title, '연도': y, '의견_지적': b, '결과_조치': None}
            res.append(cur)
    for i, r in enumerate(res, 1):
        r['순번'] = i
        g = GRADE.search(r['의견_지적'] or '') or GRADE.search(r['결과_조치'] or '')
        r['등급'] = re.sub(r'\s', '', g.group(1)) if g and re.search(r'(결과|평가|등급)', (r['의견_지적'] or '') + (r['평가지적명'] or '')) else None
        r['원문'] = '\n'.join(x for x in (r['평가지적명'], r['의견_지적'], r['결과_조치']) if x)
    return res


# ---------------- 결산 ----------------
def parse_settle(bl):
    for k, v in bl:
        if k != 't' or len(v) < 2:
            continue
        if not any(year_in(norm(r[0])) and len(nz(r[0])) <= 8 for r in v):
            continue
        nh = next((i for i, r in enumerate(v) if year_in(norm(r[0])) and len(nz(r[0])) <= 8), 1)
        labs = col_labels(v, nh)
        cmap = {}
        for j, (a, b, c) in enumerate(labs):
            if j == 0:
                continue
            L = nz(a + b + c)
            key = None
            if '추경증감' in L or '증감액' in L:
                key = None
            elif '본예산' in L:
                key = '본예산'
            elif '추경' in L:
                key = '추경'
            elif '전년도이월' in L or '전년이월' in L:
                key = '전년도이월'
            elif '전용' in L:
                key = '이전용등'
            elif '예비비' in L:
                key = '예비비'
            elif '현액' in L:
                key = '예산현액'
            elif '집행률' in L:
                key = '집행률'
            elif '집행' in L:
                key = '집행액'
            elif '다음연도' in L or '차년도' in L:
                key = '다음연도이월'
            elif '불용' in L:
                key = '불용액'
            elif L.startswith('예산') or L == '예산액':
                key = '예산'
            if key and key not in cmap.values():
                cmap[j] = key
        res = []
        for r in v[nh:]:
            y = year_in(norm(r[0]))
            if not y or len(nz(r[0])) > 8 or any(x['연도'] == y for x in res):
                continue
            d = {'연도': y}
            for j, key in cmap.items():
                d[key] = num(r[j]) if j < len(r) else None
            if '예산' in d:
                e = d.pop('예산')
                d.setdefault('본예산', e)
                d.setdefault('추경', e)
            if '예비비' in d:
                e = d.pop('예비비')
                if e is not None:
                    d['이전용등'] = (d.get('이전용등') or 0) + e
            res.append(d)
        if res:
            return res
    return []


def parse_snote(bl):
    res = []
    rows = []
    for k, v in bl:
        if k == 't':
            for r in v:
                cs = [c for c in r if norm(c)]
                if len(cs) >= 2 and year_in(cs[0]) and len(nz(cs[0])) <= 8:
                    rows.append((year_in(cs[0]), '\n'.join(cs[1:])))
                elif len(cs) >= 1 and rows and not year_in(cs[0]):
                    pass
        else:
            pass
    for y, txt in rows:
        for l in txt.split('\n'):
            b = strip_bul(l)
            if not b or is_na(b):
                continue
            lab = b.split(':')[0] if ':' in b else b[:30]
            if '이월' in lab and '불용' in lab:
                typ = '이월·불용'
            elif '이월' in lab:
                typ = '이월'
            elif '불용' in lab or '집행부진' in lab:
                typ = '불용'
            elif '전용' in lab or '이용' in lab:
                typ = '이·전용'
            elif '예비비' in lab:
                typ = '예비비'
            else:
                typ = '기타'
            m = re.search(r'([\d,]+(?:\.\d+)?)\s*백만', b)
            amt = num(m.group(1)) if m else None
            if ':' in b or '：' in b:
                rs = re.split(r'[:：]', b, 1)[1].strip()
                if is_na(rs) or not rs:
                    continue
            else:
                if re.search(r'사유\s*$', b):
                    continue
                rs = b
            if res and res[-1]['연도'] == y and typ == '기타' and amt is None:
                res[-1]['사유'] += '\n' + b
                continue
            res.append({'연도': y, '유형': typ, '금액': amt, '사유': rs})
    return res


def parse_mid(bl):
    for k, v in bl:
        if k != 't' or len(v) < 2:
            continue
        hdr = [year_in(norm(c)) for c in v[0]]
        if sum(1 for x in hdr if x) < 3:
            continue
        d = {}
        for r in v[1:]:
            lab = norm(r[0])
            if not lab:
                continue
            vals = {}
            for j in range(1, min(len(r), len(hdr))):
                if hdr[j] and norm(r[j]):
                    vals[str(hdr[j])] = num(r[j])
            if vals:
                d[lab] = vals
        return d or None
    return None


# ---------------- 확인 규칙 ----------------
def checks(b):
    res = []
    def add(code, rule, tgt, exp, act, note=None):
        res.append({'규칙코드': code, '규칙': rule, '대상': tgt, '기대값': exp, '실제값': act, '비고': note})
    l1 = b.get('확정')
    l2 = [x for x in b.get('_nae', []) if x[0] == 2]
    if l1 is not None and l2 and all(x[2] is not None or True for x in l2):
        s = sum(x[2] or 0 for x in l2)
        if abs(s - l1) > 0.5:
            add('V01', 'Σ(L2 내역 예산액) = L1 세부 예산액', '세부사업', l1, s)
    tot = [r for r in b.get('amount', []) if r['구분'] == '기능별' and r['행종류'] == '합계']
    if l1 is not None and tot and tot[0].get('정부안') is not None and abs(tot[0]['정부안'] - l1) > 0.5:
        add('V02', '기능별 세부 합계 = 예산총괄 당년 확정액', '예산총괄', l1, tot[0]['정부안'])
    if b.get('전년본예산') is not None and b.get('확정') is not None and b.get('증감액') is not None:
        base = b.get('전년추경') if b.get('전년추경') is not None else b['전년본예산']
        d1 = b['확정'] - b['전년본예산']
        d2 = b['확정'] - base
        if abs(d1 - b['증감액']) > 0.5 and abs(d2 - b['증감액']) > 0.5:
            add('V03', '값_B − 값_A = 증감액', '예산총괄', round(d2, 4), b['증감액'])
    st = {s['연도']: s for s in b.get('settle', [])}
    for yv in b.get('yearly', []):
        s = st.get(yv['연도'])
        if s and s.get('추경') is not None and yv['사업비'] is not None and abs(s['추경'] - yv['사업비']) > 0.5:
            add('V04', '연도별사업비(5년표) = 결산.추경', f"{yv['연도']}년", s['추경'], yv['사업비'])
    sup = b.get('support', [])
    if l1 is not None and sup and all(x['지원금액'] is not None for x in sup):
        s = sum(x['지원금액'] for x in sup)
        if abs(s - l1) > 0.5:
            add('V07', 'Σ(지원근거.지원금액) = L1 예산액', '지원근거', l1, s)
    for s in b.get('settle', []):
        if s.get('집행액') is not None and s.get('추경') and s.get('집행률') is not None:
            r = s['집행액'] / s['추경'] * 100
            if abs(r - s['집행률']) > 0.15:
                r2 = s['집행액'] / s['예산현액'] * 100 if s.get('예산현액') else None
                if r2 is None or abs(r2 - s['집행률']) > 0.15:
                    add('V10', '결산.집행액 / 분모(라벨 기준) = 집행률', f"{s['연도']}년", round(r, 1), s['집행률'])
    am = b.get('amount', [])
    i = 0
    while i < len(am):
        if am[i]['행종류'] == '합계':
            g = am[i]['구분']
            kids = []
            j = i + 1
            while j < len(am) and am[j]['행종류'] != '합계' and am[j]['구분'] == g:
                kids.append(am[j])
                j += 1
            want = '내역' if g == '기능·비목별' else None
            ks = [k for k in kids if want is None or k['행종류'] == want]
            if g == '기능별':
                ks = [k for k in kids if k['항목명'] and k['행종류'] == '내역' and k.get('_lvl') == 2]
            if ks and am[i].get('정부안') is not None:
                s = sum(k.get('정부안') or 0 for k in ks)
                if abs(s - am[i]['정부안']) > 0.5:
                    add('V14', '예산_기능별 블록별 합계행 = Σ(하위 행)', g, am[i]['정부안'], round(s, 4))
            i = j
        else:
            i += 1
    return res


# ---------------- 사업 하나 ----------------
def parse_unit(bl):
    sec, heads = sections(bl)
    b = {}
    parse_head([v for k, v in sec.get('head', []) if k == 't'], b)
    parse_total(sec.get('total', []), b)
    parse_amount(sec.get('amount', []) + [x for x in sec.get('total', []) if x[0] == 't'][1:], b)
    names = [x[1] for x in b['_nae'] if x[0] == 2]
    parse_purpose(sec.get('purpose', []), names, b)
    b['사업근거'] = text_of(sec.get('law', []))
    if b['사업근거'] and is_na(b['사업근거']):
        b['사업근거'] = None
    b['law'] = parse_law(b['사업근거'])
    hl = blocks_lines(sec.get('hist', []))
    b['추진경위'] = '\n'.join(hl) or None
    b['history'] = parse_hist(hl)
    parse_scale(sec.get('scale', []) + sec.get('main', []) + [x for x in sec.get('tpc', []) if x[0] == 't'], b)
    parse_system(sec.get('system', []) + sec.get('main', []), names, b)
    b['calc'] = parse_calc(sec.get('calc', []), names)
    b['perf'] = parse_perf(sec.get('perf', []))
    b['result'] = parse_result(sec.get('result', []))
    for key, col in (('expect', '기대효과'), ('yeta', '예타내용'), ('tpc', '총사업비내용'), ('proc', '집행절차'), ('plan', '향후추진방향'), ('sugg', '부처건의')):
        t = text_of(sec.get(key, []))
        if key == 'expect' and t:
            t = re.sub(r'^[:：]\s*', '', t)
        b[col] = None if (not t or is_na(t)) else t
    parts = [('기타', sec.get('eval', [])), ('정부평가', sec.get('eval2', [])), ('정부평가', sec.get('eval3', []))]
    b['eval'] = parse_eval(parts)
    b['중기재정계획'] = parse_mid(sec.get('mid', []))
    b['settle'] = parse_settle(sec.get('settle', []))
    b['settle_note'] = parse_snote(sec.get('snote', []))
    b['check'] = checks(b)
    b['_secs'] = sorted(k for k in sec if sec[k])
    return b


def split_units(bl):
    starts = []
    for i, (k, v) in enumerate(bl):
        if k == 't' and v:
            r0 = {nz(c) for c in v[0] if nz(c)}
            if r0 == {'사업명'} and len(v) >= 2:
                starts.append(i)
    if not starts:
        return [bl]
    if starts[0] > 0:
        starts[0] = 0
    return [bl[s:(starts[n + 1] if n + 1 < len(starts) else len(bl))] for n, s in enumerate(starts)]


_SUR = re.compile('[\ud800-\udfff]')
def _clean(x):
    if isinstance(x, str): return _SUR.sub('', x)
    if isinstance(x, list): return [_clean(y) for y in x]
    if isinstance(x, tuple): return tuple(_clean(y) for y in x)
    return x
def parse_file(path):
    bl = [_clean(x) for x in H.blocks(path)]
    units = split_units(bl)
    res = []
    for n, u in enumerate(units, 1):
        b = parse_unit(u)
        b['파일내순번'] = n
        txt = H.render(u) if hasattr(H, 'render') else json.dumps(u, ensure_ascii=False)
        b['_hash'] = hashlib.md5(re.sub(r'\s', '', txt).encode()).hexdigest()
        b['서식'] = ('간이' if 'desc' not in b['_secs'] and 'amount' not in b['_secs'] else str(Y)) if ('total' in b['_secs'] or b.get('세부사업명')) else '기타'
        res.append(b)
    return res


if __name__ == '__main__':
    import pprint
    for f in sys.argv[1:]:
        for b in parse_file(f):
            b.pop('_nae', None)
            print(json.dumps(b, ensure_ascii=False, indent=1, default=str)[:int(os.environ.get('LIM', '6000'))])
