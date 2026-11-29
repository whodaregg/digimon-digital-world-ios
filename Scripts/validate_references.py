"""Validate attributed character facts and their connection to generated game data."""
import json
import re
from pathlib import Path
from urllib.parse import urlparse

root = Path(__file__).resolve().parents[1]
data = root / 'Scripts/Data'
facts = json.loads((data / 'archive-facts.json').read_text())['entries']
roster = json.loads((data / 'archive-roster.json').read_text())['entries']
database = json.loads((root / 'Sources/DigitalWorldCore/Resources/database.json').read_text())
species = {s['id']: s for s in database['species']}
assert set(facts) == {r['name'] for r in roster}
attributes = {'vaccine', 'data', 'virus', 'free', 'unknown', 'variable', 'none', 'noData'}
for entry in roster:
    record = facts[entry['name']]
    result = species[entry['id']]
    reference = result['reference']
    assert reference == {k: v for k, v in record.items() if k != 'stage'}, entry['name']
    assert record['sourceKind'] in ['official', 'mixed', 'community']
    assert record['matchType'] in ['exact', 'variant', 'card-edition']
    assert record['sourceName']
    for url in [record['source'], *record['fieldSources'].values()]:
        assert urlparse(url).scheme == 'https' and urlparse(url).netloc, url
    digest = record['sourceSHA256']
    assert digest is None or re.fullmatch('[0-9a-f]{64}', digest)
    if record['sourceKind'] in ['official', 'mixed']:
        assert urlparse(record['source']).netloc == 'digimon.net' and digest
    for key in ['attributes', 'types', 'moves']:
        values = record[key]
        assert len(values) == len(set(values))
        assert all(value.strip() == value and value and '<' not in value and value != '???' for value in values)
    assert set(record['attributes']) <= attributes
    assert result['attribute'] == next(iter(record['attributes']), 'unknown')
    assert result['specialMove'] == next(iter(record['moves']), '普通攻击（养成规则）')
    assert result['type'] == (' / '.join(record['types']) or '资料未记载')
    if not all(record[key] for key in ['attributes', 'types', 'moves']):
        assert '资料未记载' in record['note']
print(f'Validated {len(facts)} attributed character references, explicit gaps and actual combat fields.')
