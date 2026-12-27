"""Builds sim/data/game.json from the Forever 1.60.1.70938 client tables.

Covers mage spells (every rank, with level, cast time, cooldown, duration,
range, mana cost and icon), the items the simulator's world uses (name,
quality, vendor price, level, stack size, icon), and an enemy spell or two.

usage: python3 gamedata.py <db2 dir> <db2h dir> <out.json>
"""
import os
import csv, json, sys, collections

db2, db2h, out = sys.argv[1], sys.argv[2], sys.argv[3]


def rows(path):
    with open(path, newline='', encoding='utf-8') as f:
        yield from csv.DictReader(f)


def by(path, key='ID'):
    return {r[key]: r for r in rows(path)}


names = {r['ID']: r['Name_lang'] for r in rows(f'{db2}/SpellName.csv')}
misc = {}
for r in rows(f'{db2}/SpellMisc.csv'):
    if r['DifficultyID'] == '0':
        misc[r['SpellID'] if 'SpellID' in r else r['ID']] = r
cast = by(f'{db2}/SpellCastTimes.csv')
dur = by(f'{db2}/SpellDuration.csv')
rng = by(f'{db2}/SpellRange.csv')
cds = {r['SpellID']: r for r in rows(f'{db2}/SpellCooldowns.csv') if r['DifficultyID'] == '0'}
levels = {r['SpellID']: r for r in rows(f'{db2}/SpellLevels.csv') if r['DifficultyID'] == '0'}
power = {}
for r in rows(f'{db2}/SpellPower.csv'):
    if r['OrderIndex'] == '0':
        power[r['SpellID']] = r

# SpellMisc is keyed by its own ID; find the spell column.
misc_by_spell = {}
for r in rows(f'{db2}/SpellMisc.csv'):
    sid = r.get('SpellID') or r.get('Field_SpellID')
    if sid is None:
        sid = list(r.values())[-1]
    if r.get('DifficultyID', '0') == '0':
        misc_by_spell[sid] = r

MAGE_LINES = {'6', '8', '237'}
spells = {}
for r in rows(f'{db2}/SkillLineAbility.csv'):
    if r['SkillLine'] in MAGE_LINES and (r['ClassMask'] in ('0', '128')):
        spells[r['Spell']] = {'line': int(r['SkillLine']), 'acquire': int(r['AcquireMethod'])}

# Spells the world casts or the addon looks for, outside the trainer lines.
EXTRA = {
    '12536': 'proc', '400589': 'proc', '400669': 'proc', '400625': 'proc', '48108': 'proc',
    '1312002': 'mage', '400640': 'mage', '400574': 'mage', '1326079': 'mage', '401502': 'mage',
    '20577': 'racial', '7744': 'racial', '5019': 'mage', '1302508': 'mage', '1296017': 'mage',
    '6603': 'melee', '9672': 'enemy', '2052': 'enemy', '172': 'enemy', '686': 'enemy', '403': 'enemy', '585': 'enemy',
    '8921': 'enemy', '348': 'enemy', '5782': 'enemy', '1459': 'mage', '11129': 'mage', '12042': 'mage', '12043': 'mage',
    '12472': 'mage', '11426': 'mage', '11958': 'mage', '11113': 'mage', '11366': 'mage', '2948': 'mage', '28270': 'mage',
}
# Every mage talent (the talent guide) and the XP buffs.
for sid in '''6057 11237 28574 11210 29441 11213 400588 11247 11242 400574 11252 11255 18462 1326079
12043 11232 15058 12042 18459 11069 11119 11100 11103 11083 11108 11366 11078 11095
11094 400624 29074 11115 11113 11124 11129 11189 11070 29438 11207 11071 11165 11175
11160 11185 1312002 16757 11958 11170 11190 12472 400647 11180 11426'''.split():
    EXTRA.setdefault(sid, 'talent')
EXTRA.update({'429959': 'buff', '1248421': 'buff', '1249520': 'buff', '1229739': 'buff'})
for sid, kind in EXTRA.items():
    spells.setdefault(sid, {'line': 0, 'kind': kind})

out_spells = {}
for sid, s in spells.items():
    name = names.get(sid)
    if not name or name.startswith('?'):
        continue
    m = misc_by_spell.get(sid, {})
    o = {'name': name}
    icon = m.get('SpellIconFileDataID')
    if icon and icon != '0':
        o['icon'] = int(icon)
    ct = cast.get(m.get('CastingTimeIndex', ''), {}).get('Base')
    if ct and ct != '0':
        o['cast'] = int(ct)
    d = dur.get(m.get('DurationIndex', ''), {}).get('Duration')
    if d and d not in ('0', '-1'):
        o['dur'] = int(d)
    rr = rng.get(m.get('RangeIndex', ''), {}).get('RangeMax_0')
    if rr:
        try:
            v = float(rr)
            if v > 0:
                o['range'] = v
        except ValueError:
            pass
    c = cds.get(sid)
    if c:
        cd = max(int(c['RecoveryTime'] or 0), int(c['CategoryRecoveryTime'] or 0))
        if cd:
            o['cd'] = cd
        g = int(c['StartRecoveryTime'] or 0)
        if g:
            o['gcd'] = g
    lv = levels.get(sid)
    if lv:
        o['level'] = int(lv['BaseLevel'] or lv['SpellLevel'] or 0)
    p = power.get(sid)
    if p:
        if p['ManaCost'] and p['ManaCost'] != '0':
            o['cost'] = int(p['ManaCost'])
        elif p['PowerCostPct'] and float(p['PowerCostPct']) > 0:
            o['costPct'] = float(p['PowerCostPct'])
    if s.get('kind'):
        o['kind'] = s['kind']
    if s.get('line'):
        o['line'] = s['line']
    out_spells[int(sid)] = o

# Ranks: same name within the trainer lines, ordered by level.
groups = collections.defaultdict(list)
for sid, o in out_spells.items():
    if o.get('line'):
        groups[o['name']].append(sid)
for name, ids in groups.items():
    ids.sort(key=lambda i: (out_spells[i].get('level') or 999, i))
    if len(ids) > 1:
        for n, i in enumerate(ids, 1):
            out_spells[i]['rank'] = n

# Items used by the simulated world.
ITEMS = [
    6948, 5069, 17031, 17032, 17056, 17020, 5514, 5513, 8007, 8008,
    2589, 2592, 4306, 4338, 765, 2447, 785, 2450, 3356, 3820,
    2070, 159, 1179, 4536, 5350, 2288, 2136, 3772, 8079, 8077,
    1205, 1645, 4605, 4604, 117, 2287, 3770,
    # grey vendor items and drops
    2589, 4865, 7074, 4867, 3300, 5784, 1468, 2672, 769, 2318, 2934, 4234, 3173, 3174, 4878, 7073, 7075,
    # equipment drops of each quality
    1366, 2287, 3192, 2763, 4570, 6517, 15925, 9759, 4569, 2911, 6505, 2059, 1974, 4672, 11299, 3363,
    1121, 2264, 6315, 5195, 1974, 6447, 2077, 4317, 9744, 15495, 14574, 2266, 4320,
    # quest items / misc
    5498, 4411, 3712, 2672, 723, 731, 1015, 1274,
    # conjured
    5350, 2288, 2136, 3772, 8077, 8078, 8079, 1113, 1114, 1487, 8075, 8076,
]
want = set(str(i) for i in ITEMS)
# Plus every number in the addon's and scenarios' Lua that is an item ID
# (water/food/gem lists, reagents, quest items): unknown ones are skipped.
import glob, re
here = os.path.dirname(os.path.abspath(__file__))
for f in glob.glob(os.path.join(here, '..', '..', 'ClassEverything*', '*.lua')) + glob.glob(os.path.join(here, '..', 'lua', 'scenarios.lua')):
    for n in re.findall(r'(?<![\w.])(\d{3,6})(?![\w.])', open(f, encoding='utf-8', errors='replace').read()):
        want.add(str(int(n)))
iconmap = {r['ID']: r for r in rows(f'{db2h}/Item.csv') if r['ID'] in want}
items = {}
for r in rows(f'{db2}/ItemSparse.csv'):
    if r['ID'] not in want:
        continue
    it = iconmap.get(r['ID'], {})
    items[int(r['ID'])] = {
        'name': r['Display_lang'],
        'q': int(r['OverallQualityID']),
        'sell': int(r['SellPrice']),
        'buy': int(r['BuyPrice']),
        'ilvl': int(r['ItemLevel']),
        'req': int(r['RequiredLevel']),
        'stack': int(r['Stackable'] or 1),
        'inv': int(r['InventoryType']),
        'icon': int(it.get('IconFileDataID') or 134400),
        'class': int(it.get('ClassID') or 0),
        'sub': int(it.get('SubclassID') or 0),
    }

json.dump({'spells': out_spells, 'items': items, 'build': '1.60.1.70938'}, open(out, 'w'), separators=(',', ':'))
print(len(out_spells), 'spells,', len(items), 'items')
