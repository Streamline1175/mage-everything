"""Collects the client art the simulator needs and packs it into sheets.

Finds every texture path ("Interface\\..."), atlas name and icon file ID that
the add-on and the simulator use, downloads the real files of this client
build from wago.tools (cached), converts them to PNG and packs them into a
few large sheets, so the page needs only a handful of image files.

usage: python3 art.py <scratch dir for the downloads> <repo root>
Run it again after adding icons or for a new client build (set BUILD).
writes: sim/art/sheet*.png (not committed), sim/data/art.json,
        sim/data/atlas.json (sizes and coords of the atlases used),
        sim/data/atlasnames.txt (every atlas in the client, for existence checks)
"""
import csv, glob, hashlib, io, json, os, re, struct, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from PIL import Image

BUILD = '1.60.1.71619'
S, ROOT = sys.argv[1], sys.argv[2]
SIM = os.path.join(ROOT, 'sim')
CACHE = os.path.join(S, 'blpcache')
os.makedirs(CACHE, exist_ok=True)
os.makedirs(os.path.join(SIM, 'art'), exist_ok=True)

# The client's own lists, fetched once: the two atlas tables and the file
# list (file ID <-> path).
os.makedirs(os.path.join(S, 'ui_atlas'), exist_ok=True)
for name, url in (('UiTextureAtlas.csv', 'https://wago.tools/db2/UiTextureAtlas/csv?build=' + BUILD),
                  ('UiTextureAtlasMember.csv', 'https://wago.tools/db2/UiTextureAtlasMember/csv?build=' + BUILD),
                  ('files.json', 'https://wago.tools/api/files?version=' + BUILD)):
    p = os.path.join(S, 'ui_atlas', name)
    if not os.path.exists(p):
        subprocess.run(['curl', '-sSf', '-m', '600', '-o', p + '.part', url], check=True)
        os.replace(p + '.part', p)
LF = {}
for fid, p in json.load(open(os.path.join(S, 'ui_atlas', 'files.json'))).items():
    p = p.lower().replace('\\', '/')
    if p.startswith('interface/'):
        LF[fid] = p
        LF.setdefault(p, fid)

def rows(name):
    with open(os.path.join(S, 'ui_atlas', name), newline='', encoding='utf-8') as f:
        return list(csv.DictReader(f))

# Atlases: name -> sheet file ID, pixel rect, size.
sheets = {r['ID']: r for r in rows('UiTextureAtlas.csv')}
ATLAS = {}
for m in rows('UiTextureAtlasMember.csv'):
    sh = sheets.get(m['UiTextureAtlasID'])
    if not sh:
        continue
    ATLAS[m['CommittedName'].lower()] = {
        'name': m['CommittedName'], 'fid': sh['FileDataID'],
        'sw': int(sh['AtlasWidth']), 'sh': int(sh['AtlasHeight']),
        'l': int(m['CommittedLeft']), 'r': int(m['CommittedRight']),
        't': int(m['CommittedTop']), 'b': int(m['CommittedBottom']),
        'w': int(m['OverrideWidth']) or int(m['Width']), 'h': int(m['OverrideHeight']) or int(m['Height']),
    }

# What the code uses.
lua_files = glob.glob(os.path.join(ROOT, 'ClassEverything*', '*.lua')) + glob.glob(os.path.join(SIM, 'lua', '*.lua'))
paths, atlases, fids = set(), set(), set()
STR = re.compile(r'"((?:[^"\\\n]|\\.)*)"|\'((?:[^\'\\\n]|\\.)*)\'')
for f in lua_files:
    src = open(f, encoding='utf-8', errors='replace').read()
    for m in STR.finditer(src):
        s = (m.group(1) if m.group(1) is not None else m.group(2)).replace('\\\\', '\\')
        low = s.lower().replace('\\', '/')
        if low.startswith('interface/'):
            paths.add(re.sub(r'\.(blp|tga|png)$', '', low))
        elif low in ATLAS:
            atlases.add(low)
        for t in re.findall(r'\|T([^:|]+)', s):
            tl = t.lower().replace('\\', '/')
            if tl.startswith('interface/'):
                paths.add(re.sub(r'\.(blp|tga|png)$', '', tl))
        for a in re.findall(r'\|a:([^:|]+):', s, re.I):
            if a.lower() in ATLAS:
                atlases.add(a.lower())
    for n in re.findall(r'(?<![\w.])(\d{6,7})(?![\w.])', src):
        p = LF.get(n)
        if p and p.startswith('interface/icons/'):
            fids.add(n)
# The add-on's own media, always.
for f in glob.glob(os.path.join(ROOT, 'ClassEverything', 'Media', '*')):
    paths.add('interface/addons/classeverything/media/' + os.path.splitext(os.path.basename(f))[0].lower())
game = json.load(open(os.path.join(SIM, 'data', 'game.json')))
for s in game['spells'].values():
    if s.get('icon'):
        fids.add(str(s['icon']))
for cl in json.load(open(os.path.join(SIM, 'data', 'classes.json'))).values():
    for s in cl['spells'].values():
        if s.get('icon'):
            fids.add(str(s['icon']))
    for s in cl['talents'].values():
        if len(s) > 3 and s[3]:
            fids.add(str(s[3]))
for it in game['items'].values():
    if it.get('icon'):
        fids.add(str(it['icon']))
for extra in ['134400', '136243', '136246', '133784', '134414', '132369']:
    fids.add(extra)
# Zone map tiles (C_Map.GetMapArtLayerTextures) for the zones the scenarios use.
MAP_ZONES = ['1424', '1418']
map_tiles = set()
mp = os.path.join(SIM, 'data', 'mapart.json')
if os.path.exists(mp):
    for z in MAP_ZONES:
        for t in json.load(open(mp)).get(z, {}).get('tiles', []):
            map_tiles.add(str(t))
fids |= map_tiles

def fid_of(path):
    for ext in ('.blp', '.tga', '.png', ''):
        if path + ext in LF:
            return LF[path + ext]
    return None

def fetch(fid):
    out = os.path.join(CACHE, fid + '.blp')
    if os.path.exists(out) and os.path.getsize(out) > 40:
        return out
    url = 'https://wago.tools/api/casc/%s?version=%s' % (fid, BUILD)
    for attempt in range(3):
        r = subprocess.run(['curl', '-sS', '-f', '-m', '60', url], capture_output=True)
        if r.returncode == 0 and len(r.stdout) > 40:
            open(out, 'wb').write(r.stdout)
            return out
    return None

def blp_raw(path):
    # BLP2 with encoding 3 (plain BGRA), which PIL cannot read.
    b = open(path, 'rb').read()
    if b[:4] != b'BLP2' or b[8] != 3:
        return None
    w, h = struct.unpack('<II', b[12:20])
    off = struct.unpack('<I', b[20:24])[0]
    data = b[off:off + w * h * 4]
    return Image.frombuffer('RGBA', (w, h), data, 'raw', 'BGRA', 0, 1).copy()

def load(fid=None, local=None):
    try:
        if local:
            return Image.open(local).convert('RGBA')
        p = fetch(fid)
        if not p:
            return None
        try:
            return Image.open(p).convert('RGBA')
        except Exception:
            im = blp_raw(p)
            if im is None:
                raise
            return im
    except Exception as e:
        print('  cannot read', fid or local, e)
        return None

# key -> image
want = {}   # key -> ('fid', id) | ('local', path) | ('atlas', name)
missing = []
media = os.path.join(ROOT, 'ClassEverything', 'Media')
for p in sorted(paths):
    if p.startswith('interface/addons/classeverything/'):
        rel = p.split('/', 3)[3]
        loc = None
        # Case-insensitive, as the client is.
        base = os.path.join(ROOT, 'ClassEverything')
        for part in rel.split('/'):
            hit = next((n for n in (os.listdir(base) if os.path.isdir(base) else []) if os.path.splitext(n)[0].lower() == part or n.lower() == part), None)
            if not hit:
                base = None
                break
            base = os.path.join(base, hit)
        if base and os.path.isfile(base):
            loc = base
        if loc:
            want[p] = ('local', loc)
        else:
            missing.append(p)
        continue
    fid = fid_of(p)
    if fid:
        want[p] = ('fid', fid)
    else:
        missing.append(p)
for fid in sorted(fids):
    want['fid:' + fid] = ('fid', fid)
for a in sorted(atlases):
    want['atlas:' + a] = ('atlas', a)

need = sorted({v[1] for v in want.values() if v[0] == 'fid'} | {ATLAS[v[1]]['fid'] for v in want.values() if v[0] == 'atlas'})
print(len(paths), 'paths,', len(atlases), 'atlases,', len(fids), 'icons ->', len(need), 'files to fetch')
with ThreadPoolExecutor(8) as ex:
    got = dict(zip(need, ex.map(fetch, need)))
bad = [f for f, p in got.items() if not p]
if bad:
    print('could not download:', bad[:20], '...' if len(bad) > 20 else '')

images = {}
cache_img = {}
def img_fid(fid):
    if fid not in cache_img:
        cache_img[fid] = load(fid=fid)
    return cache_img[fid]

for key, (kind, ref) in want.items():
    if kind == 'local':
        im = load(local=ref)
    elif kind == 'fid':
        im = img_fid(ref)
        if im is not None and key[4:] in map_tiles:
            if im.size[0] > 128:
                im = im.resize((128, max(1, im.size[1] * 128 // im.size[0])), Image.LANCZOS)
        elif im is not None and (key.startswith('fid:') or key.startswith('interface/icons/')) and im.size[0] > 64:
            im = im.resize((64, 64), Image.LANCZOS)
    else:
        a = ATLAS[ref]
        sheet = img_fid(a['fid'])
        im = None
        if sheet is not None:
            sx, sy = sheet.size[0] / a['sw'], sheet.size[1] / a['sh']
            im = sheet.crop((round(a['l'] * sx), round(a['t'] * sy), round(a['r'] * sx), round(a['b'] * sy)))
    if im is None:
        missing.append(key)
        continue
    # Big art is halved (the UI rarely draws it at full size).
    while im.size[0] > 1024 or im.size[1] > 1024:
        im = im.resize((max(1, im.size[0] // 2), max(1, im.size[1] // 2)), Image.LANCZOS)
    images[key] = im

# Shelf packing into 2048 x 2048 sheets (1 px gap so filtering does not bleed).
SIZE, PAD = 2048, 1
order = sorted(images, key=lambda k: (-images[k].size[1], -images[k].size[0]))
sheets_out, art = [], {}
cur, x, y, row = None, 0, 0, 0
def new_sheet():
    global cur, x, y, row
    cur = Image.new('RGBA', (SIZE, SIZE), (0, 0, 0, 0))
    sheets_out.append(cur)
    x = y = row = 0
for k in order:
    im = images[k]
    w, h = im.size
    if cur is None:
        new_sheet()
    if x + w > SIZE:
        x, y, row = 0, y + row + PAD, 0
    if y + h > SIZE:
        new_sheet()
    cur.paste(im, (x, y))
    art[k] = [len(sheets_out) - 1, x, y, w, h]
    x += w + PAD
    row = max(row, h)
sums = []
for i, sh in enumerate(sheets_out):
    # Trim unused space at the bottom of the last sheet.
    bbox = sh.getbbox()
    if bbox and i == len(sheets_out) - 1:
        sh = sh.crop((0, 0, SIZE, min(SIZE, bbox[3] + 1)))
    p = os.path.join(SIM, 'art', 'sheet%d.png' % i)
    sh.save(p, optimize=True)
    sums.append(hashlib.sha256(open(p, 'rb').read()).hexdigest())
# The sheets are not committed, the map is: 'sha' lets build.mjs tell whether
# the two belong together.
json.dump({'sheets': len(sheets_out), 'sha': sums, 'map': art}, open(os.path.join(SIM, 'data', 'art.json'), 'w'), separators=(',', ':'))

# Atlas info for the API (used ones in full; every name for existence checks).
used = {}
for a in atlases:
    e = ATLAS[a]
    used[a] = {'w': e['w'], 'h': e['h'], 'file': int(e['fid']),
               'l': round(e['l'] / e['sw'], 5), 'r': round(e['r'] / e['sw'], 5),
               't': round(e['t'] / e['sh'], 5), 'b': round(e['b'] / e['sh'], 5)}
json.dump(used, open(os.path.join(SIM, 'data', 'atlas.json'), 'w'), separators=(',', ':'))
with open(os.path.join(SIM, 'data', 'atlasnames.txt'), 'w') as f:
    f.write('\n'.join('%s|%d|%d' % (k, v['w'], v['h']) for k, v in sorted(ATLAS.items())) + '\n')
print('packed', len(art), 'images into', len(sheets_out), 'sheets;', len(missing), 'missing')
for m in missing[:40]:
    print('  missing:', m)
