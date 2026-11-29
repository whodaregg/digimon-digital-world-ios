"""Add supplied characters and attributed community metadata to general care."""
import copy
import json
import re
from pathlib import Path


def extend_archive(database):
    data = Path(__file__).parent / 'Data'
    roster = json.loads((data / 'archive-roster.json').read_text())['entries']
    metadata = json.loads((data / 'archive-metadata.json').read_text())['entries']
    device_id = 'character-archive'
    template = next(s for s in database['species'] if s['id'] == 'agumon')
    by_name = {entry['name']: entry['id'] for entry in roster}
    stages = ['baby1', 'baby2', 'rookie', 'champion', 'ultimate', 'mega']
    growth_minutes = [60, 360, 1440, 2160, 2880, 0]
    original_names = {re.sub('[^a-z0-9]', '', s['name'].lower()): s for s in database['species']}
    for entry in roster:
        info = metadata[entry['name']]
        stage = info['stage']
        rank = stages.index(stage) if stage in stages else 2
        species = copy.deepcopy(template)
        species.update(id=entry['id'], spriteID=entry['id'], name=entry['name'],
                       nameSC=entry['name'], nameTC=entry['name'], nameJP=entry['name'],
                       stage=stage, attribute='unknown', type='数码兽',
                       devices=[device_id], generation='user-supplied-dmall',
                       specialMove='通用攻击', effect='bubble', rarity='archive',
                       referenceURL=info['source'], verifiedFields=[], evolutions=[],
                       balanceProvenance='original-balance; community stage and target references; game-designed growth, training thresholds and battle values')
        matching = original_names.get(re.sub('[^a-z0-9]', '', entry['name'].lower()))
        if matching:
            for key in ['nameSC', 'nameTC', 'nameJP']:
                species[key] = matching[key]
        species['stats'].update(hp=35 + rank * 30, attack=8 + rank * 8,
                                defense=5 + rank * 6, speed=5 + rank * 3)
        for target in dict.fromkeys(info['targets']):
            target_stage = metadata[target]['stage']
            if stage not in stages or target_stage not in stages or stages.index(target_stage) <= rank:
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
    database['version'] = 6
