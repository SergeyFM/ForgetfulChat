#!/usr/bin/env python3
"""Build a signed app and ZIP only the approved release payloads.

This module owns release staging, literal ZIP-member validation, Unix mode and
symlink encoding, a content manifest, and external archive checksums. It never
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
# CONTENT_SHA256SUMS hashes every non-directory payload member as its exact
# uncompressed ZIP member bytes, including symlink target bytes; it omits itself.
CONTENT_MANIFEST_NAME = 'CONTENT_SHA256SUMS'
ZIP_STAGE_FILE_ALLOWLIST = frozenset({
    'README.md',
    'README.html',
    'provider-configuration-skill.md',
    'settings.example.json',
    'LICENSE',
    'THIRD_PARTY_NOTICES.md',
    'RELEASE_NOTES.md',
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
            or part.startswith('._')
            or part == '.env'
            or part.startswith('.env.')
            for part in components
        ):
            raise ValueError('Staging contains excluded metadata or private material: ' + relative.as_posix())
        name = relative.as_posix()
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
    """Write an allowlisted ZIP with a payload manifest and return its member names."""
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
            manifest = ''.join(
                content_hashes[name] + '  ' + name + '\n'
                for name in sorted(content_hashes)
            ).encode('utf-8')
            manifest_info = _zip_info(CONTENT_MANIFEST_NAME, 'file', 0o644)
            with output.open(manifest_info, mode='w') as member:
                member.write(manifest)
        with zipfile.ZipFile(archive_path, mode='r') as check:
            if check.testzip() is not None:
                raise ValueError('ZIP CRC validation failed.')
            return check.namelist()
    except Exception:
        if archive_created and archive_path.exists():
            archive_path.unlink()
        raise


def write_archive_checksums(archive_path: Path) -> str:
    """Write the external ZIP digest and matching SHA256SUMS entry."""
    digest = hashlib.sha256()
    with archive_path.open('rb') as archive:
        while True:
            chunk = archive.read(COPY_BUFFER_BYTES)
            if not chunk:
                break
            digest.update(chunk)
    checksum = digest.hexdigest()
    line = checksum + '  ' + archive_path.name + '\n'
    (archive_path.parent / (archive_path.name + '.sha256')).write_text(line, encoding='utf-8')
    (archive_path.parent / 'SHA256SUMS').write_text(line, encoding='utf-8')
    return checksum


def _copy_release_inputs(root: Path, stage: Path) -> None:
    """Copy the fixed public license, notices and notes; keep detailed usage local."""
    release_inputs = {
        'README.html': root / 'README.html',
        'provider-configuration-skill.md': root / 'docs' / 'configuration.md',
        'settings.example.json': root / 'docs' / 'settings.example.json',
        'LICENSE': root / 'LICENSE',
        'THIRD_PARTY_NOTICES.md': root / 'docs' / 'release' / 'THIRD_PARTY_NOTICES.md',
        'RELEASE_NOTES.md': root / 'docs' / 'release' / 'RELEASE_NOTES.md',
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


def _write_release_readme(stage: Path, version: str, architecture: str) -> None:
    """Create the concise release README without copying development-only repository docs."""
    text = (
        '# ForgetfulChat ' + version + '\n\n'
        'A self-contained macOS chat interface with no automatic conversation storage.\n'
        'Chats, thoughts, attachments and audio stay in memory; explicit saves and exports persist.\n'
        'Settings persist separately. Providers and macOS have their own retention boundaries.\n\n'
        '## Install and configure\n\n'
        'Move ForgetfulChat.app to Applications. This build targets macOS 14+ on ' + architecture + '.\n'
        'The app is ad-hoc signed and not notarized; platform/privacy acceptance limits remain in the release notes.\n'
        'For a trusted download, use the macOS Privacy & Security approval workflow if required.\n\n'
        'The simplest setup is to ask your agent to read the bundled configuration guide, inspect your services, '
        'and use `ForgetfulChat.app/Contents/MacOS/ForgetfulChatConfig --help`. The guide is '
        '`ForgetfulChat.app/Contents/Resources/configuration.md`. CLI import requires the GUI to be closed.\n'
        'Alternatively open Settings and add LLM, Image, TTS and STT providers as needed. '
        'Enter your endpoint, model and authentication; services and credentials are not bundled. '
        'Clear and Import change only the draft until Save; Cancel discards changes. '
        'Settings exports include credentials and must remain private. Provider tests may incur charges.\n\n'
        'Open README.html for the offline illustrated README. The adjacent provider-configuration-skill.md '
        'and settings.example.json supply setup instructions and a credential-free developer example. '
        'Fetch Models opens a searchable catalog; choose models with Add/Selected, then Save Settings. '
        'Use each model gear for overrides and the native light/dark switch beside Settings for an immediately saved theme.\n\n'
        'mfluxible users should select the native image API so Steps is effective; Z-Image Turbo has no adjustable guidance. '
        'Press Return in chat image controls to save their defaults for future requests.\n\n'
        '## Use\n\n'
        'Create a chat, select a model and send a prompt. Add attachments when supported by your provider. '
        'Use Generate Image or `/imagine <prompt>`; contextual requests can generate sequential batches '
        'up to the configured maximum of 99 images, subject to memory limits. '
        'Reply Speak supports Pause/Resume/Stop. Dictate fills the composer; Voice Mode sends '
        'recognized utterances and speaks replies. Microphone access starts only on explicit activation.\n\n'
        'Export Chat explicitly saves offline HTML. Right-click text or an image for other explicit saves. '
        'Closing the main window or quitting ends the in-memory session. '
        'The source README and USER_GUIDE contain illustrated instructions.\n\n'
        'Author: SergeyFM. MIT License. Development assistance: Hermes, Codex and GPT-6 Sol; '
        'specification preparation: Codex and GPT-6.1 Sol.\n'
    )
    (stage / 'README.md').write_text(text, encoding='utf-8')


def _write_validation_template(destination: Path) -> None:
    """Record package-only checks while leaving candidate runtime acceptance open."""
    text = (
        '# Package validation\n\n'
        'The package was generated from the current source tree for the native host architecture.\n'
        'The app was ad-hoc signed and signature-verified; ZIP CRC was verified and SHA-256 files were generated.\n'
        'Fresh-extract signature/LaunchServices, quarantine, privacy, minimum-OS and full acceptance\n'
        'checks must be recorded separately before this is called a release-ready distribution.\n'
        'No notarization or publication is performed by the packager.\n'
    )
    (destination / 'VALIDATION.md').write_text(text, encoding='utf-8')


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
        _write_release_readme(stage, version, architecture)
        run(['codesign', '--force', '--sign', '-', '--timestamp=none', str(config_executable)], root)
        run(['codesign', '--force', '--sign', '-', '--timestamp=none', str(bundle)], root)
        run(['codesign', '--verify', '--deep', '--strict', str(bundle)], root)

        archive_name = 'ForgetfulChat-' + version + '-' + architecture + '.zip'
        package_dir = work / 'package'
        package_dir.mkdir()
        shutil.copytree(
            str(bundle), str(package_dir / APP_BUNDLE_NAME),
            symlinks=True, copy_function=shutil.copy2,
        )
        for name in ZIP_STAGE_FILE_ALLOWLIST:
            shutil.copy2(str(stage / name), str(package_dir / name))
        archive = package_dir / archive_name
        create_archive(stage, archive)
        write_archive_checksums(archive)
        _write_validation_template(package_dir)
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
