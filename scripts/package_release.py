#!/usr/bin/env python3
"""Build a signed app and ZIP only the approved release payloads.

This module owns release staging, literal ZIP-member validation, Unix mode and
streamed payload verification and the archive digest. It never
archives the repository root or publishes artifacts.
"""
import argparse
import base64
import json
import hashlib
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import shutil
import stat
import subprocess
import tempfile
from typing import Dict, List, Optional, Sequence, Tuple
import zipfile


APP_BUNDLE_NAME = 'ForgetfulChat.app'
ZIP_STAGE_FILE_ALLOWLIST = frozenset({
    'README.html',
    'provider-configuration-skill.md',
    'settings.example.json',
    'LICENSE',
})
ZIP_STAGE_DIRECTORY_ALLOWLIST = frozenset()
FORBIDDEN_PATH_COMPONENTS = frozenset({
    '.DS_Store', '__MACOSX', '.AppleDouble', '.git', '.hg', '.svn', '.bzr',
    '__pycache__', '.cache', 'cache', 'caches', 'tmp', 'temp',
})
COPY_BUFFER_BYTES = 1024 * 1024


StageEntry = Tuple[Path, PurePosixPath, str, int]


def run(argv: Sequence[str], root: Path) -> str:
    """Run a required build/signing command and return its trimmed stdout."""
    completed = subprocess.run(
        list(argv), cwd=str(root), check=True, text=True, capture_output=True
    )
    return completed.stdout.strip()


def _stage_entries(stage: Path) -> List[StageEntry]:
    """Enumerate a staging tree without following symlinks or accepting special files."""
    if stage.is_symlink() or not stage.is_dir():
        raise ValueError('Staging root must be a real directory.')
    entries: List[StageEntry] = []
    pending: List[Tuple[Path, PurePosixPath]] = [(stage, PurePosixPath())]
    while pending:
        directory, parent = pending.pop()
        with os.scandir(str(directory)) as children:
            child_entries = sorted(children, key=lambda item: item.name)
        for child in child_entries:
            relative = parent / child.name
            if any(part in {'', '.', '..'} or '\n' in part or '\r' in part for part in relative.parts):
                raise ValueError('Staging contains an unsafe archive path.')
            metadata = child.stat(follow_symlinks=False)
            mode = metadata.st_mode
            if stat.S_ISDIR(mode):
                kind = 'directory'
                pending.append((Path(child.path), relative))
            elif stat.S_ISREG(mode):
                kind = 'file'
            elif stat.S_ISLNK(mode):
                kind = 'symlink'
            else:
                raise ValueError('Staging contains a non-regular, non-symlink item: ' + relative.as_posix())
            entries.append((Path(child.path), relative, kind, mode))
    return sorted(entries, key=lambda entry: entry[1].as_posix())


def validate_stage(stage: Path) -> List[StageEntry]:
    """Require the literal release allowlist and reject every other staged item."""
    entries = _stage_entries(stage)
    by_name = {relative.as_posix(): (path, kind) for path, relative, kind, _ in entries}
    app_root = stage / APP_BUNDLE_NAME
    if app_root.is_symlink() or not app_root.is_dir():
        raise ValueError('Staging must contain a real ' + APP_BUNDLE_NAME + ' directory.')
    for name in (
        APP_BUNDLE_NAME + '/Contents/Info.plist',
        APP_BUNDLE_NAME + '/Contents/MacOS/ForgetfulChatApp',
        APP_BUNDLE_NAME + '/Contents/Resources/ForgetfulChat.icns',
    ):
        found = by_name.get(name)
        if found is None or found[1] != 'file':
            raise ValueError('Required app bundle file is missing: ' + name)
    for name in ZIP_STAGE_FILE_ALLOWLIST:
        found = by_name.get(name)
        if found is None or found[1] != 'file':
            raise ValueError('Required allowlisted regular file is missing: ' + name)

    for _, relative, kind, _ in entries:
        components = relative.parts
        if any(
            part in FORBIDDEN_PATH_COMPONENTS
            or part.startswith('.')
            for part in components
        ):
            raise ValueError('Staging contains excluded metadata or private material: ' + relative.as_posix())
        name = relative.as_posix()
        if kind == 'symlink':
            raise ValueError('Symlinks are not part of this release: ' + name)
        if components[0] == APP_BUNDLE_NAME:
            continue
        if name in ZIP_STAGE_FILE_ALLOWLIST and kind == 'file':
            continue
        if name in ZIP_STAGE_DIRECTORY_ALLOWLIST and kind == 'directory':
            continue
        raise ValueError('Unexpected staging item is not allowlisted: ' + name)
    return entries


def _zip_info(member_name: str, kind: str, mode: int) -> zipfile.ZipInfo:
    """Create Unix-aware ZIP metadata for one file, directory, or symlink member."""
    name = member_name + '/' if kind == 'directory' else member_name
    info = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
    info.create_system = 3
    info.compress_type = zipfile.ZIP_DEFLATED
    if kind == 'directory':
        unix_mode = stat.S_IFDIR | stat.S_IMODE(mode)
        info.external_attr = (unix_mode << 16) | 0x10
    elif kind == 'symlink':
        unix_mode = stat.S_IFLNK | stat.S_IMODE(mode)
        info.external_attr = unix_mode << 16
    else:
        unix_mode = stat.S_IFREG | stat.S_IMODE(mode)
        info.external_attr = unix_mode << 16
    return info


def _write_file_member(output: zipfile.ZipFile, info: zipfile.ZipInfo, source: Path, kind: str) -> str:
    """Stream one staged file or symlink payload into ZIP and return its SHA-256."""
    digest = hashlib.sha256()
    with output.open(info, mode='w') as member:
        if kind == 'symlink':
            payload = os.fsencode(os.readlink(str(source)))
            member.write(payload)
            digest.update(payload)
        else:
            with source.open('rb') as original:
                while True:
                    chunk = original.read(COPY_BUFFER_BYTES)
                    if not chunk:
                        break
                    member.write(chunk)
                    digest.update(chunk)
    return digest.hexdigest()


def create_archive(stage: Path, archive_path: Path) -> List[str]:
    """Write an allowlisted ZIP and verify payload digests without adding manifest files and return its member names."""
    entries = validate_stage(stage)
    archive_path.parent.mkdir(parents=True, exist_ok=True)
    content_hashes: Dict[str, str] = {}
    archive_created = False
    try:
        with zipfile.ZipFile(archive_path, mode='x', compression=zipfile.ZIP_DEFLATED) as output:
            archive_created = True
            for source, relative, kind, mode in entries:
                name = relative.as_posix()
                info = _zip_info(name, kind, mode)
                if kind == 'directory':
                    output.writestr(info, b'')
                else:
                    content_hashes[name] = _write_file_member(output, info, source, kind)
        with zipfile.ZipFile(archive_path, mode='r') as check:
            if check.testzip() is not None:
                raise ValueError('ZIP CRC validation failed.')
            for name, digest in content_hashes.items():
                if hashlib.sha256(check.read(name)).hexdigest() != digest:
                    raise ValueError('ZIP member mismatch: ' + name)
            return check.namelist()
    except Exception:
        if archive_created and archive_path.exists():
            archive_path.unlink()
        raise


def _copy_release_inputs(root: Path, stage: Path) -> None:
    """Copy the offline README, license and portable setup files."""
    release_inputs = {
        'README.html': root / 'README.html',
        'provider-configuration-skill.md': root / 'docs' / 'configuration.md',
        'settings.example.json': root / 'docs' / 'settings.example.json',
        'LICENSE': root / 'LICENSE',
    }
    digest = hashlib.sha256((root / 'README.md').read_bytes()).hexdigest()
    if ('name="readme-source-sha256" content="' + digest + '"') not in (root / 'README.html').read_text(encoding='utf-8'):
        raise ValueError('README.html is stale; run scripts/render_readme.py with Markdown==3.7.')
    manifest = re.search(r'<meta name="readme-inputs" content="([A-Za-z0-9+/=]+)">',
                         (root / 'README.html').read_text(encoding='utf-8'))
    if manifest is None:
        raise ValueError('README.html lacks its offline input manifest.')
    for name, expected in json.loads(base64.b64decode(manifest.group(1), validate=True)).items():
        source = (root / name).resolve(strict=True)
        source.relative_to(root.resolve())
        if hashlib.sha256(source.read_bytes()).hexdigest() != expected:
            raise ValueError('README.html has stale offline references; render it again.')
    run([str(root / '.build' / 'release' / 'ForgetfulChatConfig'), 'validate',
         str(root / 'docs' / 'settings.example.json')], root)
    for name, source in release_inputs.items():
        if source.is_symlink() or not source.is_file():
            raise ValueError('Required release input is missing or not a regular file: ' + str(source.relative_to(root)))
        shutil.copy2(str(source), str(stage / name))


def package(
    root: Path,
    version: str,
    skip_build: bool = False,
    out_root: Optional[Path] = None,
) -> Path:
    """Build, sign, package and checksum one version without overwriting a release folder."""
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9.-]+)?', version):
        raise ValueError('Use a semantic version, optionally with a prerelease suffix.')
    root = root.resolve()
    if out_root is None:
        output_root = root / 'release'
    else:
        output_root = Path(out_root)
        if not output_root.is_absolute():
            output_root = root / output_root
    output_root = output_root.resolve()
    destination = output_root / version
    if destination.exists() or destination.is_symlink():
        raise ValueError('Version folder exists; choose a new version or review it explicitly.')
    if not skip_build:
        run(['sh', 'scripts/build.sh', '-c', 'release'], root)
    binary = root / '.build' / 'release' / 'ForgetfulChatApp'
    if binary.is_symlink() or not binary.is_file():
        raise ValueError('Release executable is missing; build it first.')
    run(['sh', 'scripts/build-icon.sh'], root)
    icon = root / 'img' / 'ForgetfulChat.icns'
    if icon.is_symlink() or not icon.is_file():
        raise ValueError('Required app icon is missing or not a regular file: img/ForgetfulChat.icns')

    output_root.mkdir(parents=True, exist_ok=True)
    architecture = os.uname().machine
    with tempfile.TemporaryDirectory(prefix='.package-', dir=str(output_root)) as temporary:
        work = Path(temporary)
        stage = work / 'staging'
        bundle = stage / APP_BUNDLE_NAME
        contents = bundle / 'Contents'
        executable = contents / 'MacOS' / 'ForgetfulChatApp'
        executable.parent.mkdir(parents=True)
        shutil.copyfile(str(binary), str(executable))
        executable.chmod(0o755)
        config_binary = root / '.build' / 'release' / 'ForgetfulChatConfig'
        if config_binary.is_symlink() or not config_binary.is_file():
            raise ValueError('Settings CLI is missing; build it first.')
        config_executable = executable.parent / 'ForgetfulChatConfig'
        shutil.copyfile(str(config_binary), str(config_executable))
        config_executable.chmod(0o755)
        run(['strip', '-S', str(config_executable)], root)
        if str(Path.home()).encode() in config_executable.read_bytes():
            raise ValueError('Settings CLI retains a personal build path.')
        resources = contents / 'Resources'
        resources.mkdir()
        shutil.copyfile(str(icon), str(resources / 'ForgetfulChat.icns'))
        # Release builds may retain DWARF source paths; strip debug symbols before checking for home paths.
        run(['strip', '-S', str(executable)], root)
        if str(Path.home()).encode() in executable.read_bytes():
            raise ValueError('Executable retains a personal build path; rebuild with source-prefix mapping before packaging.')
        shutil.copyfile(str(root / 'docs' / 'configuration.md'), str(resources / 'configuration.md'))
        info = {
            'CFBundleIdentifier': 'fm.sergey.ForgetfulChat',
            'CFBundleName': 'ForgetfulChat',
            'CFBundleDisplayName': 'ForgetfulChat',
            'CFBundleExecutable': 'ForgetfulChatApp',
            'CFBundleIconFile': 'ForgetfulChat.icns',
            'CFBundlePackageType': 'APPL',
            'CFBundleShortVersionString': version.split('-')[0],
            'CFBundleVersion': version.split('-')[0],
            'FCBuildLabel': version,
            'LSMinimumSystemVersion': '14.0',
            'NSHighResolutionCapable': True,
            'NSMicrophoneUsageDescription': 'ForgetfulChat uses the microphone only when you start Dictate or Voice Mode to transcribe your speech.',
            'NSPrincipalClass': 'NSApplication',
            'NSQuitAlwaysKeepsWindows': False,
            'NSHumanReadableCopyright': 'Copyright © 2026 SergeyFM. MIT License.',
        }
        # This API client accepts user-configured HTTP endpoints. ATS must not add
        # a second hidden HTTP gate; URLSession still performs normal HTTPS trust validation.
        info['NSAppTransportSecurity'] = {'NSAllowsArbitraryLoads': True}
        (contents / 'Info.plist').write_bytes(plistlib.dumps(info))
        _copy_release_inputs(root, stage)
        run(['codesign', '--force', '--sign', '-', '--timestamp=none', str(config_executable)], root)
        run(['codesign', '--force', '--sign', '-', '--timestamp=none', str(bundle)], root)
        run(['codesign', '--verify', '--deep', '--strict', str(bundle)], root)

        archive_name = 'ForgetfulChat-' + version + '-' + architecture + '.zip'
        package_dir = work / 'package'
        package_dir.mkdir()
        archive = package_dir / archive_name
        create_archive(stage, archive)
        print('SHA-256', hashlib.sha256(archive.read_bytes()).hexdigest())
        if destination.exists() or destination.is_symlink():
            raise ValueError('Version folder appeared during packaging; refusing to overwrite it.')
        os.rename(str(package_dir), str(destination))
    result = destination / archive_name
    print(result)
    return result


def main(argv: Optional[Sequence[str]] = None) -> None:
    """Parse the release CLI, keeping the normal output root at repository release/."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version', required=True)
    parser.add_argument('--skip-build', action='store_true')
    parser.add_argument(
        '--out-root', type=Path, default=None,
        help='Write under DIR instead of repository release/ (used for scratch trials).',
    )
    args = parser.parse_args(argv)
    package(
        Path(__file__).resolve().parents[1], args.version,
        skip_build=args.skip_build, out_root=args.out_root,
    )


if __name__ == '__main__':
    main()
