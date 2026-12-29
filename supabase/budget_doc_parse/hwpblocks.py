"""HWP(5.0 바이너리)·HWPX 문서를 블록 목록으로 변환합니다.
블록: ('p', 텍스트) 또는 ('t', [[셀텍스트, ...], ...])  (행×열, 병합 셀은 왼쪽 위 칸에만 값이 있음)
표 안의 표는 셀 텍스트로 펼칩니다.
"""
import zlib, struct, zipfile, re, html
import olefile
from lxml import etree

# ---------------- HWP 5.0 ----------------
TAG_PARA_HEADER, TAG_PARA_TEXT, TAG_CTRL_HEADER, TAG_LIST_HEADER, TAG_TABLE = 66, 67, 71, 72, 77


def _records(data):
    i, n = 0, len(data)
    while i + 4 <= n:
        h = struct.unpack_from('<I', data, i)[0]; i += 4
        tag, level, size = h & 0x3FF, (h >> 10) & 0x3FF, (h >> 20) & 0xFFF
        if size == 0xFFF:
            size = struct.unpack_from('<I', data, i)[0]; i += 4
        yield tag, level, data[i:i + size]
        i += size


def _para_text(b):
    out, i, n = [], 0, len(b) // 2
    while i < n:
        c = struct.unpack_from('<H', b, i * 2)[0]
        if c in (0, 13):
            i += 1
        elif c == 10:
            out.append('\n'); i += 1
        elif 24 <= c <= 31:
            out.append(' ' if c in (24, 25, 30, 31) else ''); i += 1
        elif c < 32:
            if c == 9:
                out.append('\t')
            i += 8
        else:
            out.append(chr(c)); i += 1
    return ''.join(out)


def hwp5_blocks(path):
    ole = olefile.OleFileIO(path)
    hdr = ole.openstream('FileHeader').read()
    flags = struct.unpack_from('<I', hdr, 36)[0]
    compressed = bool(flags & 1)
    if flags & 2:
        raise ValueError('암호 문서')
    secs = sorted((e for e in ole.listdir() if len(e) == 2 and e[0] == 'BodyText'),
                  key=lambda e: int(re.sub(r'\D', '', e[1]) or 0))
    blocks = []
    for e in secs:
        d = ole.openstream(e).read()
        if compressed:
            d = zlib.decompress(d, -15)
        recs = list(_records(d))
        _walk(recs, blocks)
    return blocks


def _walk(recs, blocks):
    """recs를 순회하며 최상위 문단과 표를 blocks에 추가합니다."""
    i, n = 0, len(recs)
    base = recs[0][1] if recs else 0
    while i < n:
        tag, lv, b = recs[i]
        if tag == TAG_PARA_HEADER and lv == base:
            # 문단: 텍스트 + 그 안의 컨트롤(표)
            j = i + 1; txt = ''
            while j < n and recs[j][1] > lv:
                t2, l2, b2 = recs[j]
                if t2 == TAG_PARA_TEXT and l2 == lv + 1:
                    txt += _para_text(b2)
                    j += 1
                elif t2 == TAG_CTRL_HEADER and l2 == lv + 1 and b2[:4] == b' lbt':
                    k = j + 1
                    while k < n and recs[k][1] > l2:
                        k += 1
                    tb = _table(recs[j:k])
                    if txt.strip():
                        blocks.append(('p', txt.strip())); txt = ''
                    if isinstance(tb, tuple):
                        blocks.extend(tb[1])
                    elif tb:
                        blocks.append(('t', tb))
                    j = k
                else:
                    j += 1
            if txt.strip():
                blocks.append(('p', txt.strip()))
            i = j
        else:
            i += 1


def _flat_text(recs):
    sub = []
    if recs:
        _walk(recs, sub)
    parts = []
    for k, v in sub:
        if k == 'p':
            parts.append(v)
        else:
            parts.append('\n'.join(' | '.join(c for c in r) for r in v))
    return '\n'.join(parts)


def _table(recs):
    ctrl_lv = recs[0][1]
    rows = cols = 0
    for t, l, b in recs:
        if t == TAG_TABLE and l == ctrl_lv + 1:
            rows, cols = struct.unpack_from('<HH', b, 4)
            break
    if not rows or not cols:
        return None
    grid = [['' for _ in range(cols)] for _ in range(rows)]
    subs = []
    i, n = 1, len(recs)
    while i < n:
        t, l, b = recs[i]
        if t == TAG_LIST_HEADER and l == ctrl_lv + 1 and len(b) >= 16:
            c, r = struct.unpack_from('<HH', b, 8)
            j = i + 1
            while j < n and not (recs[j][0] == TAG_LIST_HEADER and recs[j][1] == ctrl_lv + 1):
                j += 1
            sub = []
            if recs[i + 1:j]:
                _walk(recs[i + 1:j], sub)
            txt = _flat_text(recs[i + 1:j])
            if r < rows and c < cols:
                grid[r][c] = txt.strip()
                subs.append((r, c, sub))
            i = j
        else:
            i += 1
    # 바깥 틀 표(칸 3개 이하, 안에 표가 있음)는 풀어서 안의 블록을 돌려줍니다
    if rows * cols <= 3 and any(k == 't' for _, _, sb in subs for k, _ in sb):
        out = []
        for _, _, sb in sorted(subs):
            out += sb
        return ('unwrap', out)
    return grid


# ---------------- HWPX ----------------
NS = {'hp': 'http://www.hancom.co.kr/hwpml/2011/paragraph'}
HP = '{%s}' % NS['hp']


def _x_text(el):
    """요소 안의 텍스트(표 안의 표 포함)를 줄 단위로 반환합니다."""
    out = []
    for p in el.iter(HP + 'p'):
        # 이 문단에 직접 속한 run의 t만 읽습니다(하위 표의 문단은 iter에서 따로 처리)
        s = ''
        for run in p.findall(HP + 'run'):
            for ch in run:
                if ch.tag == HP + 't':
                    s += ''.join(ch.itertext())
                elif ch.tag == HP + 'tab':
                    s += '\t'
        if s.strip():
            out.append(s.strip())
    return '\n'.join(out)


def _x_table(tbl):
    rows = int(tbl.get('rowCnt') or 0); cols = int(tbl.get('colCnt') or 0)
    cells = []
    for tr in tbl.findall(HP + 'tr'):
        for tc in tr.findall(HP + 'tc'):
            a = tc.find(HP + 'cellAddr')
            r = int(a.get('rowAddr')); c = int(a.get('colAddr'))
            sl = tc.find(HP + 'subList')
            cells.append((r, c, _x_text(sl) if sl is not None else ''))
    rows = max(rows, max((r for r, _, _ in cells), default=-1) + 1)
    cols = max(cols, max((c for _, c, _ in cells), default=-1) + 1)
    grid = [['' for _ in range(cols)] for _ in range(rows)]
    for r, c, t in cells:
        grid[r][c] = t
    return grid


def _x_walk(container, blocks):
    for p in container.findall(HP + 'p'):
        txt = ''
        for run in p.findall(HP + 'run'):
            for ch in run:
                if ch.tag == HP + 't':
                    txt += ''.join(ch.itertext())
                elif ch.tag == HP + 'tab':
                    txt += '\t'
                elif ch.tag == HP + 'tbl':
                    if txt.strip():
                        blocks.append(('p', txt.strip())); txt = ''
                    tcs = ch.findall(HP + 'tr/' + HP + 'tc')
                    if len(tcs) <= 3 and ch.find('.//' + HP + 'tbl') is not None:
                        for tc in tcs:
                            sl = tc.find(HP + 'subList')
                            if sl is not None:
                                _x_walk(sl, blocks)
                    else:
                        blocks.append(('t', _x_table(ch)))
        if txt.strip():
            blocks.append(('p', txt.strip()))


def hwpx_blocks(path):
    z = zipfile.ZipFile(path)
    blocks = []
    for name in sorted((x for x in z.namelist() if re.match(r'Contents/section\d+\.xml$', x)),
                       key=lambda x: int(re.sub(r'\D', '', x))):
        root = etree.fromstring(z.read(name), parser=etree.XMLParser(huge_tree=True, resolve_entities=False, no_network=True))
        _x_walk(root, blocks)
    return blocks


def blocks(path):
    with open(path, 'rb') as f:
        sig = f.read(8)
    if sig.startswith(b'PK'):
        return hwpx_blocks(path)
    if sig.startswith(b'\xd0\xcf\x11\xe0'):
        return hwp5_blocks(path)
    raise ValueError('알 수 없는 형식')


def render(bl):
    out = []
    for k, v in bl:
        if k == 'p':
            out.append(v)
        else:
            out.append('[표]\n' + '\n'.join(' | '.join(c.replace('\n', ' / ') for c in r) for r in v) + '\n[/표]')
    return '\n'.join(out)
