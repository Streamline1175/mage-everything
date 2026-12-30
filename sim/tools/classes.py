"""The spells and talents of the eight classes besides the mage, from the
client tables: writes ClassEverything_<Class>/Catalogue.lua and
sim/data/classes.json (what the simulated player can learn and cast).

usage: python3 -I classes.py <db2 dir> <class tables dir> <repo root>
  <db2 dir>           Spell*.csv, SkillLine*.csv
  <class tables dir>  Trait*.csv, SpellShapeshift*.csv
"""
import collections, csv, json, os, re, sys

D, T, ROOT = sys.argv[1:4]
CLASSES = {'WARRIOR': (1, '1117'), 'PALADIN': (2, '1100'), 'HUNTER': (4, '1091'), 'ROGUE': (8, '1111'), 'PRIEST': (16, '1114'),
           'SHAMAN': (64, '1082'), 'WARLOCK': (256, '1116'), 'DRUID': (1024, '1089')}


def rows(p):
    return csv.DictReader(open(p, newline='', encoding='utf-8'))


def one(p, k='SpellID'):
    return {r[k]: r for r in rows(p) if r.get('DifficultyID', '0') == '0'}


name = {r['ID']: r['Name_lang'] for r in rows(f'{D}/SpellName.csv')}
spell, misc, cds = one(f'{D}/Spell.csv', 'ID'), one(f'{D}/SpellMisc.csv'), one(f'{D}/SpellCooldowns.csv')
lev, res, opt = one(f'{D}/SpellLevels.csv'), one(f'{D}/SpellAuraRestrictions.csv'), one(f'{D}/SpellAuraOptions.csv')
cast, dur, rng = one(f'{D}/SpellCastTimes.csv', 'ID'), one(f'{D}/SpellDuration.csv', 'ID'), one(f'{D}/SpellRange.csv', 'ID')
shape, form = one(f'{T}/SpellShapeshift.csv'), {r['ID']: r['Name_lang'] for r in rows(f'{T}/SpellShapeshiftForm.csv')}
lines = {r['ID']: r.get('DisplayName_lang', '') for r in rows(f'{D}/SkillLine.csv')}
power = collections.defaultdict(list)
for r in rows(f'{D}/SpellPower.csv'):
    power[r['SpellID']].append([int(r['PowerType']), int(r['ManaCost']), float(r['PowerCostPct'])])
abil = list(rows(f'{D}/SkillLineAbility.csv'))
SKIP = ('Engraving', 'Runes', 'Beast Training', 'Pet - Generic')

# Talents: tree (1-3) and the points it takes, from their place in the frame.
defs, entries, nodes = one(f'{T}/TraitDefinition.csv', 'ID'), one(f'{T}/TraitNodeEntry.csv', 'ID'), one(f'{T}/TraitNode.csv', 'ID')
talents = collections.defaultdict(dict)
for x in rows(f'{T}/TraitNodeXTraitNodeEntry.csv'):
    n, e = nodes.get(x['TraitNodeID']), entries.get(x['TraitNodeEntryID'])
    d = defs.get(e['TraitDefinitionID']) if n and e else None
    if d:
        px, py = int(n['PosX']), int(n['PosY'])
        talents[n['TraitTreeID']][d['SpellID']] = (1 + (px > 4000) + (px > 8000), max(0, round((py - 2100) / 600)) * 5)


def info(s):
    m, c, lv = misc.get(s, {}), cds.get(s, {}), lev.get(s, {})
    d, r = dur.get(m.get('DurationIndex'), {}), rng.get(m.get('RangeIndex'), {})
    a0, a1 = int(m.get('Attributes_0') or 0), int(m.get('Attributes_1') or 0)
    mask = int(shape.get(s, {}).get('ShapeshiftMask_0') or 0)
    q = res.get(s, {})
    o = {'name': name[s], 'icon': int(m.get('SpellIconFileDataID') or 0), 'level': int(lv.get('SpellLevel') or 0),
         'cast': int(cast.get(m.get('CastingTimeIndex'), {}).get('Base') or 0), 'dur': int(d.get('Duration') or 0),
         'range': float(r.get('RangeMax_0') or 0), 'gcd': int(c.get('StartRecoveryTime') or 0),
         'cd': max(int(c.get('RecoveryTime') or 0), int(c.get('CategoryRecoveryTime') or 0)),
         'power': [p for p in power.get(s, []) if p[1] or p[2]], 'chan': bool(a1 & 0x44),
         'forms': [form.get(str(i + 1), '') for i in range(32) if mask >> i & 1],
         'stacks': int(opt.get(s, {}).get('CumulativeAura') or 0),
         'targetState': int(q.get('TargetAuraState') or 0), 'casterState': int(q.get('CasterAuraState') or 0)}
    rank = re.search(r'\d+', spell.get(s, {}).get('NameSubtext_lang') or '')
    if rank:
        o['rank'] = int(rank.group())
    o['dead'] = bool(a0 & 0x40) or bool(a0 & 0x80)
    return {k: v for k, v in o.items() if v not in (0, 0.0, [], False, '')}


def key(n):
    return ''.join(w[:1].upper() + w[1:] for w in re.sub(r"[^A-Za-z0-9 ]", '', n.replace('-', ' ')).split())


sim = {}
for cl, (mask, treeID) in CLASSES.items():
    tree = talents[treeID]
    tnames = {name[s]: v for s, v in tree.items() if s in name}
    mine = {r['SkillLine'] for r in abil if int(r['ClassMask']) == mask}
    count = collections.Counter(r['SkillLine'] for r in abil if int(r['ClassMask']) == mask)
    skipped = {r['Spell'] for r in abil if lines.get(r['SkillLine'], '') in SKIP}
    groups = collections.defaultdict(dict)
    ids = {r['Spell'] for r in abil if (int(r['ClassMask']) == mask or (r['SkillLine'] in mine and int(r['ClassMask']) == 0 and count[r['SkillLine']] > 5))}
    for s in ids | {s for s in tree}:
        if s not in name or s not in misc or s in skipped:
            continue
        o = info(s)
        if o.pop('dead', False) or not (o.get('gcd') or o.get('cd') or o.get('power')):
            continue
        t = tnames.get(o['name'])
        # Season leftovers: one spell, level 1, a late ID, not a talent.
        if not t and int(s) > 400000 and o.get('level', 0) <= 1:
            continue
        groups[o['name']][s] = o
    out, cat = {}, []
    for n in sorted(groups):
        g = groups[n]
        ranked = {s: o for s, o in g.items() if o.get('rank')}
        best = {}
        for s, o in sorted((ranked or g).items(), key=lambda x: (x[1].get('level', 0), int(x[0]))):
            r = o.get('rank', 0)
            cur = best.get(r)
            # Of two spells of one rank the one with a cost and a level.
            if not cur or (bool(o.get('power')), bool(o.get('level'))) > (bool(cur[1].get('power')), bool(cur[1].get('level'))):
                best[r] = (s, o)
        ids = []
        for r in sorted(best):
            s, o = best[r]
            if n in tnames:
                o['tree'], o['need'] = tnames[n]
            out[s] = o
            ids.append(s)
        cat.append((key(n), n, ids[0]))
    # Passive talents (for ME.TalentRank in the simulator).
    sim[cl] = {'spells': out, 'talents': {s: [name[s], v[0], v[1], int((misc.get(s) or {}).get('SpellIconFileDataID') or 0)] for s, v in tree.items() if s in name}}
    folder = f'{ROOT}/ClassEverything_{cl[0] + cl[1:].lower()}'
    os.makedirs(folder, exist_ok=True)
    w = max(len(k) for k, _, _ in cat)
    with open(f'{folder}/Catalogue.lua', 'w') as f:
        f.write(f'-- Class Everything, {cl[0] + cl[1:].lower()}: the spells the add-on may name, by the ID of the first\n'
                '-- rank. Made from the client tables (1.60.1.71619) by sim/tools/classes.py.\n'
                'local DEFS = ClassEverything.Spells.DEFS\nfor key, def in pairs({\n')
        for k, n, i in cat:
            f.write(f'\t{k.ljust(w)} = {{ "{n}", {i} }},\n')
        f.write('}) do DEFS[key] = def end\n')
    print(cl, len(cat), 'spells', len(out), 'ranks', len(tree), 'talents')
json.dump(sim, open(f'{ROOT}/sim/data/classes.json', 'w'), separators=(',', ':'), sort_keys=True)
