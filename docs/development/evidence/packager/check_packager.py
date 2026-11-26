#!/usr/bin/env python3
"""Exercise the release ZIP contract with synthetic files and no Swift build.

This self-contained fixture checks the product packager's literal staging
allowlist, content manifest, checksums, and macOS ZIP extraction behavior.
"""
import hashlib
import importlib.util
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile


sys.dont_write_bytecode = True
PROJECT_ROOT = Path(__file__).resolve().parents[4]
PACKAGER_PATH = PROJECT_ROOT / 'scripts' / 'package_release.py'
EXPECTED_MEMBERS = {
    'CONTENT_SHA256SUMS',
    'ForgetfulChat.app/',
    'ForgetfulChat.app/Contents/',
    'ForgetfulChat.app/Contents/Info.plist',
    'ForgetfulChat.app/Contents/MacOS/',
    'ForgetfulChat.app/Contents/MacOS/ForgetfulChatApp',
    'ForgetfulChat.app/Contents/Resources/',
    'ForgetfulChat.app/Contents/Resources/Assets/',
    'ForgetfulChat.app/Contents/Resources/Assets/current.txt',
    'ForgetfulChat.app/Contents/Resources/Assets/target.txt',
    'LICENSE',
    'README.md',
    'RELEASE_NOTES.md',
    'THIRD_PARTY_NOTICES.md',
    'docs/',
    'docs/usage/',
    'docs/usage/usage.csv',
    'docs/usage/usage.xlsx',
}


def load_packager():
    """Load the in-scope product module without writing bytecode beside scripts/."""
    spec = importlib.util.spec_from_file_location('forgetfulchat_packager_fixture', PACKAGER_PATH)
    if spec is None or spec.loader is None:
        raise RuntimeError('Could not load scripts/package_release.py.')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def make_stage(stage: Path):
    """Create an app fixture with a relative symlink, executable, and fixed docs."""
    app = stage / 'ForgetfulChat.app'
    executable = app / 'Contents' / 'MacOS' / 'ForgetfulChatApp'
    assets = app / 'Contents' / 'Resources' / 'Assets'
    executable.parent.mkdir(parents=True)
    assets.mkdir(parents=True)
    executable.write_bytes(b'synthetic executable fixture\n')
    executable.chmod(0o755)
    (app / 'Contents' / 'Info.plist').write_bytes(b'synthetic bundle metadata fixture\n')
    target = assets / 'target.txt'
    target.write_bytes(b'synthetic symlink target\n')
    (assets / 'current.txt').symlink_to(target.name)
    for name, content in {
        'README.md': b'# Synthetic release README\n',
        'LICENSE': b'Synthetic license fixture\n',
        'THIRD_PARTY_NOTICES.md': b'Synthetic notices fixture\n',
        'RELEASE_NOTES.md': b'Synthetic release notes fixture\n',
        'docs/usage/usage.csv': b'Model,Calls\nfixture,1\n',
        'docs/usage/usage.xlsx': b'synthetic sanitized spreadsheet fixture\n',
    }.items():
        destination = stage / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(content)


def verify_manifest(archive: zipfile.ZipFile, packager):
    """Recompute every manifest row from the actual decompressed ZIP member bytes."""
    manifest_name = packager.CONTENT_MANIFEST_NAME
    rows = {}
    for line in archive.read(manifest_name).decode('utf-8').splitlines():
        digest, name = line.split('  ', 1)
        if name in rows:
            raise AssertionError('Duplicate content manifest path: ' + name)
        rows[name] = digest
    payload_names = {
        info.filename for info in archive.infolist()
        if not info.is_dir() and info.filename != manifest_name
    }
    assert set(rows) == payload_names, (set(rows), payload_names)
    for name, recorded in rows.items():
        actual = hashlib.sha256(archive.read(name)).hexdigest()
        assert recorded == actual, (name, recorded, actual)
    return rows


def run_fixture_checks() -> None:
    """Build, extract, verify, and challenge the synthetic release staging tree."""
    packager = load_packager()
    evidence_dir = Path(__file__).resolve().parent
    with tempfile.TemporaryDirectory(prefix='packager-fixture-', dir=str(evidence_dir)) as temp:
        work = Path(temp)
        stage = work / 'staging'
        stage.mkdir()
        make_stage(stage)
        archive_path = work / 'output' / 'ForgetfulChat-fixture-arm64.zip'
        archive_path.parent.mkdir()
        members = packager.create_archive(stage, archive_path)
        with zipfile.ZipFile(archive_path, 'r') as archive:
            assert len(members) == len(set(members)), 'ZIP contains duplicate member names.'
            assert set(members) == EXPECTED_MEMBERS, (set(members), EXPECTED_MEMBERS)
            rows = verify_manifest(archive, packager)
            executable_info = archive.getinfo('ForgetfulChat.app/Contents/MacOS/ForgetfulChatApp')
            executable_mode = (executable_info.external_attr >> 16) & 0xFFFF
            assert stat.S_ISREG(executable_mode)
            assert stat.S_IMODE(executable_mode) == 0o755, oct(executable_mode)
            symlink_info = archive.getinfo('ForgetfulChat.app/Contents/Resources/Assets/current.txt')
            symlink_mode = (symlink_info.external_attr >> 16) & 0xFFFF
            assert stat.S_ISLNK(symlink_mode), oct(symlink_mode)

        checksum = packager.write_archive_checksums(archive_path)
        expected_line = checksum + '  ' + archive_path.name + '\n'
        assert (archive_path.parent / (archive_path.name + '.sha256')).read_text(encoding='utf-8') == expected_line
        assert (archive_path.parent / 'SHA256SUMS').read_text(encoding='utf-8') == expected_line
        assert hashlib.sha256(archive_path.read_bytes()).hexdigest() == checksum

        extracted = work / 'fresh-extract'
        extracted.mkdir()
        command = ['ditto', '-x', '-k', str(archive_path), str(extracted)]
        completed = subprocess.run(command, text=True, capture_output=True)
        print('fresh_extract_command=' + ' '.join(command))
        print('fresh_extract_exit=' + str(completed.returncode))
        if completed.stdout:
            print('fresh_extract_stdout=' + completed.stdout.strip())
        if completed.stderr:
            print('fresh_extract_stderr=' + completed.stderr.strip())
        assert completed.returncode == 0, completed.stderr
        extracted_app = extracted / 'ForgetfulChat.app'
        executable = extracted_app / 'Contents' / 'MacOS' / 'ForgetfulChatApp'
        alias = extracted_app / 'Contents' / 'Resources' / 'Assets' / 'current.txt'
        target = extracted_app / 'Contents' / 'Resources' / 'Assets' / 'target.txt'
        assert executable.stat().st_mode & 0o777 == 0o755, oct(executable.stat().st_mode)
        assert alias.is_symlink(), 'Fresh extraction did not restore the symlink.'
        assert os.readlink(str(alias)) == 'target.txt'
        assert alias.read_text(encoding='utf-8') == target.read_text(encoding='utf-8')

        injected_stage = work / 'injected-staging'
        shutil.copytree(str(stage), str(injected_stage), symlinks=True)
        (injected_stage / 'unexpected.txt').write_text('must not ship\n', encoding='utf-8')
        rejected_archive = work / 'output' / 'unexpected.zip'
        try:
            packager.create_archive(injected_stage, rejected_archive)
        except ValueError as error:
            assert 'Unexpected staging item is not allowlisted: unexpected.txt' in str(error), str(error)
        else:
            raise AssertionError('Unexpected staging file was accepted.')
        assert not rejected_archive.exists(), 'Rejected pack left a ZIP artifact.'

        print('fixture_member_count=' + str(len(members)))
        for member in sorted(members):
            print('fixture_member=' + member)
        print('manifest_member=' + packager.CONTENT_MANIFEST_NAME)
        print('manifest_payload_rows=' + str(len(rows)))
        print('manifest_recomputed=PASS')
        print('zip_sha256_and_external_files=PASS')
        print('extracted_executable_mode=0755')
        print('extracted_symlink_target=target.txt')
        print('unexpected_file_rejected=PASS')


def main() -> None:
    """Run the fixture and return nonzero on the first violated contract assertion."""
    run_fixture_checks()


if __name__ == '__main__':
    main()
