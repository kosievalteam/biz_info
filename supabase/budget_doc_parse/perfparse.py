"""예산사업설명서 '4) 사업효과'의 성과지표 영역을 추출합니다.
형식 A (2023~2026 예산서): 성과지표 | 구분 | 연도… | 목표치 산출근거 | 측정산식 | 자료수집방법 열로 된 넓은 표 1개
형식 B (2027 예산서): '○ 성과지표: 지표명' 문단 + 구분/연도 표(목표·실적·달성도) + '- 측정산식 :' 등의 문단
"""
import re
import hwpblocks as H

SP = re.compile(r'\s+')


def norm(s):
    return SP.sub(' ', (s or '').replace('\u00a0', ' ')).strip()


def year_of(cell):
    s = re.sub(r'[\s()]', '', cell or '')
    s = s.replace('년도', '').replace('년', '').replace('(목표)', '')
    m = re.fullmatch(r"[’'‘`´ʼ′]?(\d{2}|\d{4})", s)
    if not m:
        return None
    y = int(m.group(1))
    if y < 100:
        y += 2000
    return y if 2000 <= y <= 2035 else None


def label_of(cell):
    s = re.sub(r'\s', '', cell or '')
    if not s:
        return None
    if s.startswith('목표') or re.match(r'^목.?표', s):
        return '목표'
    if s.startswith('실적'):
        return '실적'
    if s.startswith('달성'):
        return '달성도'
    return None


def split_unit(name):
    n = norm(name.replace('\n', ' '))
    unit = None
    m = re.search(r'[\(（]\s*단위\s*[:：]?\s*([^)）]+)[\)）]', n)
    if m:
        unit = norm(m.group(1)); n = norm(n[:m.start()] + n[m.end():])
    else:
        m = re.search(r'[\(（]([^()（）]{1,12})[\)）]\s*$', n)
        if m and not re.search(r'R\s*&\s*D|정보화|융자|지원|사업', m.group(1)):
            unit = norm(m.group(1)); n = norm(n[:m.start()])
    n = re.sub(r'^[○◦ㅇ·•\-\s]+', '', n)
    return n, unit


END_RE = re.compile(r'^(②|\(4-2\)|\(4-3\)|③|\d{1,2}\)\s|\(\d{1,2}\)\s|\d{1,2}\.\s|□\s*향후)')
FIELD_RE = re.compile(r'^[\-–·ㅇ○◦\s]*[\(\[]?\s*(측정\s*산식|측정\s*방법\s*및\s*목표치\s*설정\s*근거|목표치\s*설정\s*근거|측정\s*방법|자료\s*수집\s*방법[^:：)\]]*|자료\s*출처)\s*[\)\]]?\s*[:：]?\s*(.*)$')
NA_RE = re.compile(r'해당\s*(사항\s*)?없|비대상|신규\s*(사업|과제)|설정할\s*예정|수립\s*예정|추후')


def find_section(bl):
    """성과지표 영역의 (시작, 끝, 사유)를 반환합니다."""
    eff = None
    for i, (k, v) in enumerate(bl):
        if k == 'p' and re.match(r'^\(?\d{1,2}\s*[\.\)]\s*사업\s*효과', norm(v)):
            eff = i
            break
    if eff is None:
        return None, None, '사업효과 항목 없음'
    start = None
    for i in range(eff + 1, min(len(bl), eff + 15)):
        k, v = bl[i]
        if k != 'p':
            continue
        t = norm(v)
        if '성과지표' in t and not re.search(r'성과지표\s*이외|사업영향', t):
            start = i
            break
        if END_RE.match(t) or re.search(r'성과지표\s*이외', t):
            break
    if start is None:
        for i in range(eff + 1, min(len(bl), eff + 4)):
            if bl[i][0] == 't' and parse_table_A(bl[i][1]):
                start = i
                break
    if start is None:
        return None, None, '성과지표 항목 없음'
    end = len(bl)
    for i in range(start + 1, len(bl)):
        k, v = bl[i]
        if k == 'p':
            t = norm(v)
            if END_RE.match(t) or re.search(r'성과지표\s*이외', t):
                end = i
                break
    return start, end, None


def _add(cur, key, text):
    t = norm((text or '').replace('\n', ' '))
    if t and t not in cur[key]:
        cur[key] = (cur[key] + ' ' + t).strip()


def new_ind(name, fmt):
    return {'원지표명': name, '값': {}, '목표치근거': '', '측정산식': '', '자료수집': '', '가중치': '', '성과분야': '', '형식': fmt}


def parse_table_A(tb):
    """넓은 표(성과지표·구분·연도 열)를 읽어 지표 목록 또는 None을 반환합니다."""
    if len(tb) < 2:
        return None
    hdr_r = None
    for r in range(min(3, len(tb))):
        cells = [re.sub(r'\s', '', c) for c in tb[r]]
        if any('지표' in c for c in cells):
            hdr_r = r
            break
    if hdr_r is None:
        return None
    rows2 = tb[hdr_r:hdr_r + 2]
    ncol = max(len(x) for x in tb)
    hn = []
    for j in range(ncol):
        hn.append(''.join(re.sub(r'\s|/', '', x[j]) for x in rows2 if j < len(x)))
    ycols = {}
    data_start = hdr_r + 1
    for rr, row in enumerate(rows2):
        yc = {j: year_of(c) for j, c in enumerate(row) if year_of(c)}
        if len(yc) >= 2:
            ycols = yc; data_start = hdr_r + rr + 1
            break
    c_lab = next((j for j, c in enumerate(hn) if '구분' in c), None)
    if not ycols or c_lab is None:
        return None
    yl = sorted(ycols)
    span2 = len(yl) >= 2 and all(b - a == 2 for a, b in zip(yl, yl[1:])) and all(not hn[j + 1] for j in yl if j + 1 < ncol)
    c_w = next((j for j, c in enumerate(hn) if j not in ycols and '가중치' in c), None)
    c_f = next((j for j, c in enumerate(hn) if j not in ycols and '성과분야' in c), None)
    c_basis = next((j for j, c in enumerate(hn) if j not in ycols and ('산출근거' in c or '목표치' in c) and '실적및목표치' not in c), None)
    c_formula = next((j for j, c in enumerate(hn) if j not in ycols and '측정' in c), None)
    c_source = next((j for j, c in enumerate(hn) if j not in ycols and ('자료' in c or '출처' in c)), None)
    name_cols = [j for j in range(min([c for c in (c_lab, c_w, c_f) if c is not None]))]
    fields = (('목표치근거', c_basis), ('측정산식', c_formula), ('자료수집', c_source), ('가중치', c_w), ('성과분야', c_f))
    out, cur, pend = [], None, []
    for row in tb[data_start:]:
        row = row + [''] * (ncol - len(row))
        lab = label_of(row[c_lab])
        name = ' '.join(row[j].strip() for j in name_cols if row[j].strip())
        if not name and lab is None:
            pend.append(row)          # 병합 셀의 윗줄이면 다음 지표로 넘어갑니다
            continue
        if name and (cur is None or name != cur['원지표명']):
            cur = new_ind(name, 'A'); out.append(cur)
        if cur is None:
            continue
        for prow in pend + [row]:
            for key, cj in fields:
                if cj is not None:
                    _add(cur, key, prow[cj])
        pend = []
        if lab:
            for j, y in ycols.items():
                v = norm(row[j])
                if not v and span2 and j + 1 < ncol:
                    v = norm(row[j + 1])
                if v:
                    cur['값'].setdefault(str(y), {})[lab] = v
    if cur is not None:
        for prow in pend:
            for key, cj in fields:
                if cj is not None:
                    _add(cur, key, prow[cj])
    keep = []
    for x in out:
        body = re.sub(r'^\s*지표명\s*[:：]?\s*', '', x['원지표명'])
        body_nu = re.sub(r'[\(（]\s*단위[^)）]*[\)）]', '', body).strip(' /\n')
        has_val = any(v for d in x['값'].values() for v in d.values() if v.strip() not in ('', '-'))
        if re.fullmatch(r'(합계|소계|계)', re.sub(r'\s', '', body_nu)) and not has_val:
            continue
        if not body_nu and not has_val:
            continue                       # 빈 서식 견본은 건너뜁니다
        x['원지표명'] = body
        keep.append(x)
    return keep or None


def parse_small_table(tb):
    """구분/연도 표를 읽어 {연도:{목표,실적,달성도}} 또는 None을 반환합니다."""
    for r, row in enumerate(tb[:3]):
        ycols = {j: year_of(c) for j, c in enumerate(row) if year_of(c)}
        if len(ycols) >= 2:
            vals, ok = {}, False
            for row2 in tb[r + 1:]:
                lab = next((label_of(c) for c in row2[:2] if label_of(c)), None)
                if not lab:
                    continue
                ok = True
                for j, y in ycols.items():
                    if j < len(row2) and norm(row2[j]):
                        vals.setdefault(str(y), {})[lab] = norm(row2[j])
            return vals if ok else None
    return None


def clean_name(t):
    t = norm(t)
    t = re.sub(r'^\(4-1\).*$', '', t)
    t = re.sub(r'^[○◦ㅇ□▪·•\-–\s]*', '', t)
    t = re.sub(r'^[\(\[]?\s*성과\s*지표\s*[-‐]?\s*\d*\s*[\)\]]?\s*[:：]?\s*', '', t)
    t = re.sub(r'^[①②③④⑤⑥⑦⑧⑨⑩]\s*', '', t)
    return t.strip()


def parse_B(sec):
    inds, cur, cand = [], None, []
    for k, v in sec:
        if k == 'p':
            t = norm(v)
            m = FIELD_RE.match(t)
            if m and cur is not None and cur.get('_tbl'):
                lab = re.sub(r'\s', '', m.group(1))
                key = '측정산식' if lab.startswith('측정산식') else ('자료수집' if lab.startswith('자료') else '목표치근거')
                if lab == '측정방법' and not cur['측정산식']:
                    key = '측정산식'
                _add(cur, key, m.group(2))
                cand = []
                continue
            if re.match(r'^(주\s*[:：]|\*|※)', t):
                continue
            cand.append(t)
        elif k == 't':
            vals = parse_small_table(v)
            if vals is None:
                continue
            name, unit = '', ''
            for c in reversed(cand):
                n = clean_name(c)
                if re.fullmatch(r'[\(（]\s*(단위)?[^()（）]*[\)）]', n):
                    unit = unit or n
                    continue
                if n:
                    name = n
                    break
            if unit and name and '단위' not in name:
                name = name + ' ' + unit
            elif unit and not name:
                name = unit
            cur = new_ind(name, 'B'); cur['_tbl'] = True
            for y, d in vals.items():
                cur['값'].setdefault(y, {}).update(d)
            inds.append(cur); cand = []
    for x in inds:
        x.pop('_tbl', None)
    return inds


def parse(path):
    bl = H.blocks(path)
    s, e, why = find_section(bl)
    res = {'상태': None, '지표': [], '원문': '', '사유': why}
    if s is None:
        res['상태'] = '영역없음' if why == '사업효과 항목 없음' else '해당없음'
        return res
    sec = bl[s:e]
    res['원문'] = H.render(sec)[:20000]
    inds = []
    for k, v in sec:
        if k == 't':
            a = parse_table_A(v)
            if a:
                inds += a
    if not inds:
        inds = parse_B(sec)
    if not inds:
        for k, v in bl[e:e + 3]:
            if k == 't':
                a = parse_table_A(v)
                if a:
                    inds += a
                    res['원문'] += '\n' + H.render([(k, v)])
                    break
    for i, x in enumerate(inds, 1):
        x['순번'] = i
        x['지표명'], x['단위'] = split_unit(x['원지표명']) if x['원지표명'] else ('', None)
    res['지표'] = inds
    if inds:
        res['상태'] = '지표있음'
    elif NA_RE.search(res['원문']) or not any(k == 't' for k, _ in sec):
        res['상태'] = '해당없음'
    else:
        res['상태'] = '파싱실패'
    return res
