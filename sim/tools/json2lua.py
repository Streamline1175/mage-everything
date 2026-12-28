"""Turns the simulator's JSON data into one Lua file the engine loads:
SIMGAME (spells, items), SIMDOCS (trimmed API docs), SIMATLAS (atlas sizes).

usage: python3 json2lua.py <sim dir> <out.lua>
"""
import json, sys, os, re

sim, out = sys.argv[1], sys.argv[2]
IDENT = re.compile(r'^[A-Za-z_][A-Za-z0-9_]*$')
KEYWORDS = set('and break do else elseif end false for function if in local nil not or repeat return then true until while goto'.split())


def lua(v):
    if v is None:
        return 'nil'
    if v is True:
        return 'true'
    if v is False:
        return 'false'
    if isinstance(v, (int, float)):
        return repr(v) if isinstance(v, float) else str(v)
    if isinstance(v, str):
        return '"' + v.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n').replace('\r', '') + '"'
    if isinstance(v, list):
        return '{' + ','.join(lua(x) for x in v) + '}'
    parts = []
    for k, x in v.items():
        if isinstance(k, str) and k.lstrip('-').isdigit():
            parts.append('[%s]=%s' % (k, lua(x)))
        elif isinstance(k, str) and IDENT.match(k) and k not in KEYWORDS:
            parts.append('%s=%s' % (k, lua(x)))
        else:
            parts.append('[%s]=%s' % (lua(k), lua(x)))
    return '{' + ','.join(parts) + '}'


game = json.load(open(os.path.join(sim, 'data/game.json')))
docs = json.load(open(os.path.join(sim, 'data/apidocs.json')))
# Trim the docs to what the simulator reads.
api = {}
for k, f in docs['api'].items():
    f = f if isinstance(f, dict) else {}
    o = {}
    if f.get('f'):
        o['f'] = f['f']
    if f.get('sa'):
        o['sa'] = f['sa']
    if f.get('r'):
        o['r'] = [[r[0], r[1]] for r in f['r']]
    api[k] = o
events = {k: ({'s': 1} if e.get('s') else {}) for k, e in docs['events'].items()}
objects = {}
for k, m in docs['objects'].items():
    m = m if isinstance(m, dict) else {}
    objects[k] = {name: ({'sa': f['sa']} if f.get('sa') else {}) for name, f in m.items()}
structs = {k: v for k, v in docs.get('structs', {}).items() if v}
atlas = {}
ap = os.path.join(sim, 'data/atlas.json')
if os.path.exists(ap):
    atlas = json.load(open(ap))
with open(out, 'w') as f:
    f.write('SIMGAME=' + lua(game) + '\n')
    f.write('SIMDOCS=' + lua({'api': api, 'events': events, 'objects': objects, 'structs': structs}) + '\n')
    f.write('SIMATLAS=' + lua(atlas) + '\n')
    f.write('SIMCLASSES=' + lua(json.load(open(os.path.join(sim, 'data/classes.json')))) + '\n')
    mp = os.path.join(sim, 'data/mapart.json')
    f.write('SIMMAPART=' + lua(json.load(open(mp)) if os.path.exists(mp) else {}) + '\n')
print('wrote', out, os.path.getsize(out), 'bytes')
