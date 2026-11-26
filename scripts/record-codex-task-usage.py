#!/usr/bin/env python3
"""Export only measured token counters for one current Codex task; never copy conversation text or private paths."""
import argparse
import csv
import json
from pathlib import Path


def read_record(line):
    """Ignore interrupted JSONL writes while reading the native metadata trace."""
    try:
        return json.loads(line)
    except ValueError:
        return {}


def measure(path, task_match=None):
    """Read cumulative token counters and unique response counts, optionally cutting at one user request."""
    latest = None
    baseline = None
    start = None
    cutoff = None
    responses = set()
    model = 'not exposed'
    metadata = {}
    for line in path.open(encoding='utf-8'):
        record = read_record(line)
        value = record.get('payload', {})
        if record.get('type') == 'session_meta':
            metadata = value
        if record.get('type') == 'turn_context' and value.get('model'):
            model = value['model']
        if task_match and record.get('type') == 'response_item' and value.get('role') == 'user' and task_match in str(value.get('content', '')):
            baseline = latest
            start = record.get('timestamp')
            responses.clear()
        if record.get('type') == 'event_msg' and value.get('type') == 'token_count' and value.get('info'):
            latest = value['info'].get('total_token_usage')
            cutoff = record.get('timestamp')
        if record.get('type') == 'token_usage_record' and (not task_match or start) and value.get('response_id'):
            responses.add(value['response_id'])
    if not latest or (task_match and (not baseline or not start)):
        raise ValueError('No complete task-scoped native usage counters are available.')
    counts = {key: number - (baseline or {}).get(key, 0) for key, number in latest.items() if isinstance(number, int)}
    if any(number < 0 for number in counts.values()):
        raise ValueError('Native counters reset across this task; do not invent a delta.')
    counts['uncached_input_tokens'] = counts['input_tokens'] - counts.get('cached_input_tokens', 0)
    return {'model': model, 'start_utc': start or metadata.get('timestamp'), 'measured_at_utc': cutoff,
            'response_count': len(responses), 'tokens': counts}, metadata


def main():
    """Write reproducible JSON/CSV checkpoint totals without changing historical project usage exports."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--session', type=Path, required=True)
    parser.add_argument('--children-dir', type=Path, required=True)
    parser.add_argument('--task-match', required=True)
    parser.add_argument('--out-prefix', type=Path, required=True)
    args = parser.parse_args()
    root, metadata = measure(args.session, args.task_match)
    root['scope'] = 'coordinator task delta'
    entries = [root]
    parent_id = metadata.get('id')
    for path in sorted(args.children_dir.glob('*.jsonl')):
        with path.open(encoding='utf-8') as stream:
            first = read_record(next(stream, ''))
        child = first.get('payload', {})
        if first.get('timestamp', '') < root['start_utc'] or not parent_id or parent_id not in json.dumps(child.get('source', {})):
            continue
        entry, _ = measure(path)
        entry['start_utc'] = first.get('timestamp')
        entry['scope'] = 'direct worker ' + str(len(entries))
        entries.append(entry)
    keys = list(root['tokens'])
    total = {key: sum(entry['tokens'].get(key, 0) for entry in entries) for key in keys}
    result = {'measurement': 'native Codex cumulative token counters; task delta plus newly spawned direct workers',
              'boundary': 'checkpoint; subsequent coordinator calls and final reply are excluded',
              'subsets': 'cached input and reasoning output are subsets, not extra tokens',
              'api_seconds': 'unavailable', 'local_model_token_usage': 'not reported by observation relay',
              'entries': entries, 'total': total}
    args.out_prefix.parent.mkdir(parents=True, exist_ok=True)
    args.out_prefix.with_suffix('.json').write_text(json.dumps(result, indent=2) + '\n')
    with args.out_prefix.with_suffix('.csv').open('w', newline='') as output:
        writer = csv.writer(output)
        writer.writerow(['scope', 'model', 'responses', 'measured_at_utc'] + keys)
        for entry in entries:
            writer.writerow([entry['scope'], entry['model'], entry['response_count'], entry['measured_at_utc']] + [entry['tokens'].get(key, 0) for key in keys])
        writer.writerow(['TOTAL', '', '', root['measured_at_utc']] + [total[key] for key in keys])
    print(json.dumps({'scopes': len(entries), 'measured_at_utc': root['measured_at_utc'], 'total': total}))


if __name__ == '__main__':
    main()
