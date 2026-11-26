#!/usr/bin/env python3
"""Audit publication candidates and reachable Git history without printing matched values.

This read-only repository utility reports paths, categories and content identities.
It does not prove absence of every secret, inspect ignored private inputs, rewrite
history, or treat an ignore rule as removal from an existing Git commit.
"""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys


PATTERNS = {
    'personal-home-path': rb'/(?:Users|home)/[^/\s"\x27<>]+/',
    'private-network-address': rb'\b(?:192\.168\.\d+\.\d+|10\.\d+\.\d+\.\d+|172\.(?:1[6-9]|2\d|3[01])\.\d+\.\d+)\b',
    'private-key-material': rb'-----BEGIN (?:RSA |EC |DSA |OPENSSH |ENCRYPTED )?PRIVATE KEY-----',
    'credential-signature': rb'\b(?:sk-(?:proj-)?[A-Za-z0-9_-]{20,}|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|AKIA[A-Z0-9]{16})\b',
    'url-userinfo': rb'https?://[^\s/"\x27:]+:[^\s/"\x27@]+@',
}
REVIEW_PATTERNS = {
    'credential-assignment-review': rb'(?i)(?:api[_-]?key|authorization|bearer|password|secret|token)["\x27]?\s*[:=]\s*["\x27][^"\x27\r\n]{8,}["\x27]',
    'email-review': rb'\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b',
    'local-hostname-review': rb'\b[A-Za-z0-9-]+\.local\b',
}


def git(root, *arguments):
    """Run a read-only Git command and propagate its failure instead of masking it."""
    return subprocess.check_output(['git', '-C', str(root), *arguments])


def inspect_bytes(data, scope, path, identity):
    """Return redacted findings for a payload, preserving category and match count only."""
    findings = []
    for severity, patterns in (('finding', PATTERNS), ('review', REVIEW_PATTERNS)):
        for category, pattern in patterns.items():
            matches = list(re.finditer(pattern, data))
            if not matches:
                continue
            # Preserve useful negative transport fixtures and sanitizer patterns;
            # classify the exact known values as review items, never suppress them.
            actual_severity = severity
            if category == 'url-userinfo' and all(
                    data[match.end():].startswith(b'example.com') and
                    match.group().endswith(b'user:secret@') for match in matches):
                actual_severity = 'review'
            if category == 'personal-home-path' and all(
                    match.group().startswith(b'/Users/[^') for match in matches):
                actual_severity = 'review'
            findings.append({'scope': scope, 'path': path, 'identity': identity,
                             'category': category, 'severity': actual_severity,
                             'matches': len(matches)})
    return findings


def working_tree(root):
    """Scan tracked files plus untracked nonignored publication candidates without following links."""
    names = git(root, 'ls-files', '--cached', '--others', '--exclude-standard', '-z').split(b'\0')
    findings = []
    count = 0
    for raw_name in sorted(set(names)):
        if not raw_name:
            continue
        name = raw_name.decode('utf-8', errors='surrogateescape')
        path = root / name
        if path.is_symlink():
            data = path.readlink().as_posix().encode()
        elif path.is_file():
            data = path.read_bytes()
        else:
            continue
        count += 1
        findings.extend(inspect_bytes(data, 'working-tree', name, hashlib.sha256(data).hexdigest()))
    return count, findings


def reachable_history(root):
    """Inspect every unique reachable blob and commit metadata through one bounded-at-a-time Git reader."""
    objects = git(root, 'rev-list', '--objects', '--all').splitlines()
    findings = []
    blobs = 0
    commits = 0
    process = subprocess.Popen(['git', '-C', str(root), 'cat-file', '--batch'],
                               stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    try:
        for entry in objects:
            identity, _, raw_path = entry.partition(b' ')
            process.stdin.write(identity + b'\n')
            process.stdin.flush()
            header = process.stdout.readline().split()
            if len(header) != 3:
                raise RuntimeError('Git object reader returned an invalid header.')
            length = int(header[2])
            data = process.stdout.read(length)
            if len(data) != length or process.stdout.read(1) != b'\n':
                raise RuntimeError('Git object reader returned a truncated object.')
            if header[1] == b'blob':
                blobs += 1
                findings.extend(inspect_bytes(data, 'history', raw_path.decode('utf-8', errors='replace'), identity.decode()))
            elif header[1] == b'commit':
                commits += 1
                findings.extend(inspect_bytes(data, 'commit-metadata', '(commit)', identity.decode()))
    finally:
        process.stdin.close()
        process.stdout.close()
        return_code = process.wait()
    if return_code:
        raise RuntimeError('Git object reader failed.')
    return blobs, commits, findings


def main():
    """Write an optional redacted JSON report and return failure for unresolved high-signal findings."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--scope', choices=('all', 'working', 'history'), default='all')
    parser.add_argument('--json', type=Path, help='Optional redacted finding report; no matched values are written.')
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    result = {'method': 'pattern audit; manual review remains necessary', 'findings': []}
    if args.scope in ('all', 'working'):
        count, findings = working_tree(root)
        result['working_files'] = count
        result['findings'].extend(findings)
    if args.scope in ('all', 'history'):
        blobs, commits, findings = reachable_history(root)
        result.update({'reachable_blobs': blobs, 'reachable_commits': commits})
        result['findings'].extend(findings)
    result['summary'] = dict(Counter(item['severity'] + ':' + item['category'] for item in result['findings']))
    if args.json:
        args.json.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({key: value for key, value in result.items() if key != 'findings'}, indent=2))
    return int(any(item['severity'] == 'finding' for item in result['findings']))


if __name__ == '__main__':
    sys.exit(main())
