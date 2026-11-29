"""Add supplied characters and attributed community metadata to general care."""
import copy
import json
import re
from pathlib import Path


def extend_archive(database):
    data = Path(__file__).parent / 'Data'
    roster = json.loads((data / 'archive-roster.json').read_text())['entries']
    metadata = json.loads((data / 'archive-metadata.json').read_text())['entries']
    facts = json.loads((data / 'archive-facts.json').read_text())['entries']
    device_id = 'character-archive'
    template = next(s for s in database['species'] if s['id'] == 'agumon')
    by_name = {entry['name']: entry['id'] for entry in roster}
    stages = ['baby1', 'baby2', 'rookie', 'champion', 'ultimate', 'mega']
    growth_minutes = [60, 360, 1440, 2160, 2880, 0]
    stage_by_name = {name: facts[name].get('stage') or info['stage'] for name, info in metadata.items()}
    stage_order = {stage: rank for rank, stage in enumerate(stages)} | {'armor': 3, 'hybrid': 3, 'ultra': 6}
    original_names = {re.sub('[^a-z0-9]', '', s['name'].lower()): s for s in database['species']}
    for entry in roster:
        info = metadata[entry['name']]
        stage = stage_by_name[entry['name']]
        rank = min(5, stage_order.get(stage, 2))
        reference = copy.deepcopy(facts[entry['name']])
        reference.pop('stage', None)
        species = copy.deepcopy(template)
        species.update(id=entry['id'], spriteID=entry['id'], name=entry['name'],
                       nameSC=entry['name'], nameTC=entry['name'], nameJP=entry['name'],
                       stage=stage, attribute=reference['attributes'][0] if reference['attributes'] else 'unknown',
                       type=' / '.join(reference['types']) or '资料未记载',
                       devices=[device_id], generation='user-supplied-dmall',
                       specialMove=reference['moves'][0] if reference['moves'] else '普通攻击（养成规则）',
                       effect='bubble', rarity='archive', reference=reference,
                       referenceURL=reference['source'], verifiedFields=[], evolutions=[],
                       balanceProvenance='original-balance; attributed character facts; game-designed growth, training thresholds, damage and effects')
        for field, values in [('attribute', reference['attributes']), ('type', reference['types']), ('specialMove', reference['moves'])]:
            source_key = 'moves' if field == 'specialMove' else field
            if values and reference['sourceKind'] in ['official', 'mixed'] and reference['fieldSources'][source_key] == reference['source']:
                species['verifiedFields'].append(field)
        matching = original_names.get(re.sub('[^a-z0-9]', '', entry['name'].lower()))
        if matching:
            for key in ['nameSC', 'nameTC', 'nameJP']:
                species[key] = matching[key]
        species['stats'].update(hp=35 + rank * 30, attack=8 + rank * 8,
                                defense=5 + rank * 6, speed=5 + rank * 3)
        for target in dict.fromkeys(info['targets']):
            target_stage = stage_by_name[target]
            if stage not in stage_order or target_stage not in stage_order or stage_order[target_stage] <= rank or growth_minutes[rank] == 0:
                continue
            branch = len(species['evolutions'])
            species['evolutions'].append(dict(
                id='archive-to-' + by_name[target], target=by_name[target], priority=branch,
                stageMinutes=growth_minutes[rank], minimumTraining=branch * 3,
                minimumBattles=0, minimumWinRate=0, maximumMistakes=None,
                minimumMistakes=0, minimumHealth=25, minimumWeight=1,
                maximumWeight=999, minimumBond=0, requiredItem=None,
                provenance='original-balance'))
        database['species'].append(species)
    device = copy.deepcopy(next(d for d in database['devices'] if d['id'] == 'ultimate-lab'))
    device.update(id=device_id, name='数码兽图集养成',
                  notes='844份角色可选择、养成、训练和对战；阶段及进化目标引用社区资料，成长条件与战斗数值采用本游戏规则。',
                  eggs=['founder'])
    database['devices'].append(device)
    database['version'] = 7
