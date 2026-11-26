#!/usr/bin/env python3
"""Check spec-derived requirements, acceptance references, links and SVG labels."""
import json
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
errors = []

def require(condition, message):
    """Accumulate a consistency failure while allowing the remaining checks to run."""
    if not condition:
        errors.append(message)

def norm(text):
    """Normalize layout whitespace before comparing diagram labels."""
    return ' '.join(text.split())

items = json.loads((ROOT / 'docs/requirements.json').read_text())
ids = [r['id'] for r in items]
require(len(ids) == len(set(ids)), 'Duplicate requirement IDs')
require(all(isinstance(r['weight'], (int, float)) and not isinstance(r['weight'], bool) and r['weight'] > 0 for r in items), 'Weights must be positive numbers')
weight = sum(r['weight'] for r in items)
spec = (ROOT / 'docs/SPEC.md').read_text()
require(f'{len(items)} requirements; total weight **{weight:g}**' in spec, 'SPEC count/weight disagrees with canonical requirements')
register = (ROOT / 'docs/requirements-and-tests.md').read_text()
require(f'{len(items)} requirements; total weight {weight:g}.' in register, 'Register count/weight disagrees')
require('Acceptance check | Evidence' in register, 'Register must separate planned checks and actual evidence')
for r in items:
    table_row = f"| {r['id']} | {r['title']} | {r['weight']} | {r['verification']} |"
    require(table_row in spec, f"SPEC row differs: {r['id']}")
    table_row = '| ' + ' | '.join(str(r[k]).replace('|', '\\|').replace('\n', ' ') for k in ('id','title','weight','status','verification','evidence')) + ' |'
    require(table_row in register, f"Register row differs: {r['id']}")
    require(r['status'] in ('planned','in_progress','implemented','verified'), f"Invalid status: {r['id']}")
    if r['status'] == 'verified':
        require(bool(r['evidence']) and not r['evidence'].startswith('Not run'), f"Missing actual evidence: {r['id']}")
require(set(re.findall(r'^\| (R-\d+) \|', spec, re.M)) == set(ids), 'SPEC requirement ID set differs')
require(set(re.findall(r'^\| (R-\d+) \|', register, re.M)) == set(ids), 'Register requirement ID set differs')

case_text = '\n'.join((ROOT / p).read_text() for p in ('docs/testing/acceptance.md','docs/testing/privacy.md'))
cases = set(re.findall(r'^\| ([A-Z]+-\d+) \|', case_text, re.M))
for r in items:
    expanded = re.sub(r'([A-Z]+)-(\d+)\.\.(\d+)', lambda m: ' '.join(f'{m[1]}-{i:02}' for i in range(int(m[2]),int(m[3])+1)), r['verification'])
    for case in re.findall(r'\b[A-Z]+-\d+\b', expanded):
        require(case in cases, f"Undefined acceptance case {case} for {r['id']}")

ns = {'s':'http://www.w3.org/2000/svg'}
for source in sorted((ROOT / 'docs/diagrams').glob('*.diagram.json')):
    data = json.loads(source.read_text())
    target = source.with_name(source.name.replace('.diagram.json','.svg'))
    svg = ET.parse(target).getroot()
    node_ids = [n['id'] for n in data['nodes']]
    require(len(node_ids) == len(set(node_ids)), f'Duplicate diagram node in {source.name}')
    for edge in data['edges']:
        require(edge['from'] in node_ids and edge['to'] in node_ids, f'Unknown edge endpoint in {source.name}')
    groups = {g.get('data-node'):g for g in svg.findall('s:g', ns)}
    require(set(groups) == set(node_ids), f'SVG/source node set differs: {target.name}')
    boxes = []
    vw,vh = map(float,svg.get('viewBox').split()[2:])
    for node in data['nodes']:
        if node['id'] not in groups:
            continue
        group = groups[node['id']]
        lines = [e.text or '' for e in group.findall('s:text/s:tspan', ns)]
        require(norm(' '.join(lines)) == norm(node['label']), f'Visible label lost/truncated: {target.name}/{node["id"]}')
        box = group.find('s:rect',ns)
        x,y,w,h = [float(box.get(a)) for a in ('x','y','width','height')]
        require(x >= 0 and y >= 0 and x+w <= vw and y+h <= vh, f'Box outside SVG: {target.name}')
        for ox,oy,ow,oh in boxes:
            require(x+w <= ox or ox+ow <= x or y+h <= oy or oy+oh <= y, f'Overlapping node boxes: {target.name}')
        boxes.append((x,y,w,h))

# Check existing local Markdown targets; planned commands are plain code, not links.
# Skip append-only historical log/progress links, which may reference older artifacts.
excluded_roots = {'.git', '.build', 'build', 'release'}
files = [p for p in ROOT.rglob('*.md')
         if p.relative_to(ROOT).parts[0] not in excluded_roots
         and not p.is_relative_to(ROOT / 'docs/usage')
         and p.name not in ('DEVLOG.md', 'PROGRESS.md')]
for path in files:
    text = path.read_text()
    for dest in re.findall(r'\[[^\]]*\]\(([^)]+)\)', text):
        dest = dest.strip('<>')
        if re.match(r'[a-zA-Z][a-zA-Z0-9+.-]*:',dest) or dest.startswith('#'):
            continue
        relative = dest.split('#')[0]
        require(bool(relative) and (path.parent / relative).exists(), f'Broken local link in {path.relative_to(ROOT)}: {dest}')
        if relative:
            target = (path.parent / relative).resolve()
            require(not target.is_relative_to(ROOT / 'docs/usage'),
                    f'Public documentation links local usage detail in {path.relative_to(ROOT)}: {dest}')
    require(not re.search(r'/(?:Users|home)/[^/\s]+/', text), f'Personal home path in {path.relative_to(ROOT)}')

# The public usage contract is the README table. Detailed exports stay local,
# so documentation and clean-source validation must not depend on those files.
readme = (ROOT / 'README.md').read_text()
usage_section = readme.split('## Development token usage', 1)
require(len(usage_section) == 2, 'Missing public usage summary')
if len(usage_section) == 2:
    usage_text = usage_section[1].split('\n## ', 1)[0]
    usage_rows = []
    for line in usage_text.splitlines():
        if not line.startswith('|'):
            continue
        cells = [cell.strip().strip('*') for cell in line.strip('|').split('|')]
        if len(cells) != 4 or not all(re.fullmatch(r'\d+(?:,\d{3})*', cell) for cell in cells[1:]):
            continue
        values = [int(cell.replace(',', '')) for cell in cells[1:]]
        require(values[0] + values[1] == values[2], 'Usage row input/output arithmetic differs')
        usage_rows.append((cells[0], values))
    require(len(usage_rows) >= 2, 'Usage summary must contain sources and a subtotal')
    if len(usage_rows) >= 2:
        require(usage_rows[-1][0] == 'Observed subtotal', 'Usage summary must end with an observed subtotal')
        expected = [sum(row[1][i] for row in usage_rows[:-1]) for i in range(3)]
        require(usage_rows[-1][1] == expected, 'Usage subtotal differs from non-overlapping sources')
    require('partial' in usage_text.lower() and 'subsets' in usage_text.lower(),
            'Usage summary must disclose partial coverage and included subsets')
require('docs/usage/' not in readme, 'README must not link local detailed usage exports')

require('Codex' in (ROOT/'README.md').read_text() and 'GPT-6.1 Sol' in (ROOT/'README.md').read_text(), 'Missing requested spec credits')
if errors:
    print('\n'.join('FAIL: '+e for e in errors))
    sys.exit(1)
print(f'PASS: {len(items)} requirements, weight {weight:g}, {len(cases)} acceptance cases, four full-label diagram pairs, local documentation links and public usage-summary arithmetic.')
print('Documentation consistency only; no app behavior or privacy verification is implied.')
