#!/usr/bin/env python3
"""Independently verify the staged 0.1.0-dev.20261110 release candidate."""

from __future__ import annotations

import hashlib
import os
import platform
import plistlib
import re
import shutil
import stat
import subprocess
import tempfile
import zipfile
from pathlib import Path, PurePosixPath


VERSION = "0.1.0-dev.20261110"
APP_NAME = "ForgetfulChat.app"
ARCHIVE_NAME = f"ForgetfulChat-{VERSION}-{platform.machine()}.zip"
MANIFEST_NAME = "CONTENT_SHA256SUMS"
RELEASE_INPUTS = {
    "README.md",
    "LICENSE",
    "THIRD_PARTY_NOTICES.md",
    "RELEASE_NOTES.md",
    "docs/usage/usage.csv",
    "docs/usage/usage.xlsx",
}
PREEXISTING_VERSION_DIRS = {
    "0.1.0-dev.20261102",
    "0.1.0-dev.20261107",
    "0.1.0-dev.20261108",
}
FORBIDDEN_COMPONENTS = {
    ".DS_Store",
    "__MACOSX",
    ".AppleDouble",
    ".git",
    ".hg",
    ".svn",
    ".bzr",
    "__pycache__",
    ".cache",
    "cache",
    "caches",
    "tmp",
    "temp",
}
SECRET_PATTERNS = (
    re.compile(rb"(?i)\bsk-(?:proj-)?[A-Za-z0-9_-]{24,}\b"),
    re.compile(rb"\bAIza[0-9A-Za-z_-]{35}\b"),
    re.compile(rb"\bAKIA[0-9A-Z]{16}\b"),
    re.compile(rb"\b(?:ghp|gho|ghu|ghs|github_pat)_[A-Za-z0-9_]{20,}\b"),
    re.compile(rb"(?i)\bBearer\s+[A-Za-z0-9._~-]{24,}"),
)


def require(condition: bool, message: str) -> None:
    """Raise a concise validation failure when an artifact invariant is false."""
    if not condition:
        raise RuntimeError(message)


def sha256_bytes(data: bytes) -> str:
    """Return the lowercase SHA-256 digest for an exact byte sequence."""
    return hashlib.sha256(data).hexdigest()


def run_logged(name: str, argv: list[str], cwd: Path) -> None:
    """Run one system verification command and print its actual exit code only."""
    try:
        completed = subprocess.run(
            argv,
            cwd=cwd,
            check=False,
            capture_output=True,
            text=True,
        )
    except OSError:
        print(f"{name}_exit=execution-error")
        raise RuntimeError(f"{name} could not be executed; diagnostic paths omitted") from None
    print(f"{name}_exit={completed.returncode}")
    if completed.returncode != 0:
        raise RuntimeError(f"{name} failed; diagnostic output omitted to protect paths")


def validate_archive_name(name: str) -> None:
    """Reject unsafe, private, or unexpected metadata path components."""
    require("\\" not in name, "ZIP contains a backslash path")
    require("\n" not in name and "\r" not in name, "ZIP contains a control character in a path")
    parts = name.rstrip("/").split("/")
    require(all(part not in {"", ".", ".."} for part in parts), "ZIP contains an unsafe path")
    require(not name.startswith("/"), "ZIP contains an absolute path")
    require(
        not any(
            part in FORBIDDEN_COMPONENTS
            or part.startswith("._")
            or part == ".env"
            or part.startswith(".env.")
            for part in parts
        ),
        "ZIP contains excluded metadata or private material",
    )


def parse_checksum_line(path: Path, archive_name: str) -> str:
    """Read a one-line SHA-256 sidecar and require the exact archive filename."""
    require(path.is_file() and not path.is_symlink(), f"Missing regular checksum file: {path.name}")
    lines = path.read_text(encoding="utf-8").splitlines()
    require(len(lines) == 1, f"Unexpected checksum line count in {path.name}")
    fields = lines[0].split()
    require(len(fields) == 2 and fields[1] == archive_name, f"Invalid checksum row in {path.name}")
    digest = fields[0]
    require(re.fullmatch(r"[0-9a-f]{64}", digest) is not None, f"Invalid digest in {path.name}")
    return digest


def validate_manifest(archive: zipfile.ZipFile, infos: list[zipfile.ZipInfo]) -> list[str]:
    """Recompute each content-manifest digest from exact archived member bytes."""
    matches = [info for info in infos if info.filename == MANIFEST_NAME and not info.is_dir()]
    require(len(matches) == 1, "ZIP must contain exactly one root content manifest")
    manifest_bytes = archive.read(matches[0])
    text = manifest_bytes.decode("utf-8")
    rows: dict[str, str] = {}
    for line in text.splitlines():
        require("  " in line, "Malformed content-manifest row")
        digest, member = line.split("  ", 1)
        require(re.fullmatch(r"[0-9a-f]{64}", digest) is not None, "Malformed content-manifest digest")
        require(member not in rows, "Duplicate content-manifest member")
        rows[member] = digest

    payload_infos = [
        info for info in infos if not info.is_dir() and info.filename != MANIFEST_NAME
    ]
    payload_names = {info.filename for info in payload_infos}
    require(len(payload_names) == len(payload_infos), "ZIP contains duplicate payload names")
    require(set(rows) == payload_names, "Content manifest does not cover exactly every non-directory payload")
    require(MANIFEST_NAME not in rows, "Content manifest must not hash itself")
    for info in payload_infos:
        actual = sha256_bytes(archive.read(info))
        require(rows[info.filename] == actual, f"Content digest mismatch for {info.filename}")
    return sorted(rows)


def validate_member_allowlist(infos: list[zipfile.ZipInfo]) -> None:
    """Require the fixed non-app release inputs and reject unexpected ZIP members."""
    app_directories = [info for info in infos if info.is_dir() and info.filename.rstrip("/") == APP_NAME]
    require(len(app_directories) == 1, "ZIP must contain the app-bundle directory")
    non_app_files: set[str] = set()
    non_app_directories: set[str] = set()
    for info in infos:
        validate_archive_name(info.filename)
        normalized = info.filename.rstrip("/")
        first = PurePosixPath(normalized).parts[0]
        if first == APP_NAME:
            continue
        if info.is_dir():
            non_app_directories.add(normalized)
        else:
            non_app_files.add(info.filename)
    expected_files = RELEASE_INPUTS | {MANIFEST_NAME}
    require(non_app_files == expected_files, "ZIP non-app file allowlist differs from the release contract")
    require(non_app_directories == {"docs", "docs/usage"}, "ZIP non-app directory allowlist differs from the release contract")


def scan_private_material(payloads: list[tuple[str, bytes]]) -> int:
    """Reject personal home paths and common credential forms without displaying matches."""
    home = os.fsencode(str(Path.home()))
    home_pattern = re.compile(rb"HOSTHOME/\x00\r\n ]+|HOSTHOME/\x00\r\n ]+")
    scanned = 0
    for _, data in payloads:
        scanned += 1
        require(home not in data, "Packaged bytes contain the active account home path")
        require(home_pattern.search(data) is None, "Packaged bytes contain a personal home-path pattern")
        require(
            not any(pattern.search(data) for pattern in SECRET_PATTERNS),
            "Packaged bytes contain a credential-shaped string",
        )
    return scanned


def compare_candidate_app(candidate: Path, archive: zipfile.ZipFile, infos: list[zipfile.ZipInfo]) -> None:
    """Require archived app entries to match the staged app's exact bytes and link targets."""
    for info in infos:
        if not info.filename.startswith(APP_NAME + "/") or info.is_dir():
            continue
        relative = PurePosixPath(info.filename)
        staged_path = candidate.joinpath(*relative.parts)
        mode = (info.external_attr >> 16) & 0xFFFF
        if stat.S_ISLNK(mode):
            require(staged_path.is_symlink(), f"Staged symlink is missing: {relative.as_posix()}")
            staged_bytes = os.fsencode(os.readlink(staged_path))
        else:
            require(staged_path.is_file() and not staged_path.is_symlink(), f"Staged app file is missing: {relative.as_posix()}")
            staged_bytes = staged_path.read_bytes()
        require(archive.read(info) == staged_bytes, f"Staged app bytes differ from ZIP: {relative.as_posix()}")


def validate_version_directories(release_root: Path) -> None:
    """Confirm staging added only its assigned version folder and left no temp folder."""
    directory_names = {entry.name for entry in release_root.iterdir() if entry.is_dir()}
    expected = PREEXISTING_VERSION_DIRS | {VERSION}
    require(directory_names == expected, "Release version directory set changed unexpectedly")
    require(
        not any(entry.name.startswith(".package-") for entry in release_root.iterdir()),
        "Temporary packaging directory remains under release/",
    )


def verify_candidate() -> None:
    """Validate checksums, contents, signatures, extraction and privacy for the candidate."""
    root = Path(__file__).resolve().parents[4]
    release_root = root / "release"
    candidate = release_root / VERSION
    archive_path = candidate / ARCHIVE_NAME
    app_path = candidate / APP_NAME
    require(candidate.is_dir() and not candidate.is_symlink(), "Candidate folder is missing or not a real directory")
    require(app_path.is_dir() and not app_path.is_symlink(), "Packaged app bundle is missing or not a real directory")
    expected_candidate_entries = {
        APP_NAME,
        ARCHIVE_NAME,
        ARCHIVE_NAME + ".sha256",
        "SHA256SUMS",
        "RELEASE_NOTES.md",
        "VALIDATION.md",
    }
    actual_candidate_entries = {entry.name for entry in candidate.iterdir()}
    require(actual_candidate_entries == expected_candidate_entries, "Candidate top-level files differ from the staging allowlist")
    for item in candidate.rglob("*"):
        require(
            item.name not in FORBIDDEN_COMPONENTS
            and not item.name.startswith("._")
            and item.name != ".env"
            and not item.name.startswith(".env."),
            "Candidate tree contains excluded metadata or private material",
        )
    require((candidate / "RELEASE_NOTES.md").is_file(), "Candidate release notes are missing")
    require((candidate / "VALIDATION.md").is_file(), "Candidate validation record is missing")
    validate_version_directories(release_root)

    archive_bytes = archive_path.read_bytes()
    actual_zip_digest = sha256_bytes(archive_bytes)
    sidecar_digest = parse_checksum_line(candidate / (ARCHIVE_NAME + ".sha256"), ARCHIVE_NAME)
    sums_digest = parse_checksum_line(candidate / "SHA256SUMS", ARCHIVE_NAME)
    require(actual_zip_digest == sidecar_digest == sums_digest, "ZIP SHA-256 differs from its checksum records")
    print(f"zip_sha256={actual_zip_digest}")

    with zipfile.ZipFile(archive_path, "r") as archive:
        require(archive.testzip() is None, "ZIP CRC validation failed")
        infos = archive.infolist()
        names = [info.filename for info in infos]
        require(len(names) == len(set(names)), "ZIP contains duplicate member names")
        validate_member_allowlist(infos)
        release_notes = archive.read("RELEASE_NOTES.md").decode("utf-8")
        require(
            bool(release_notes.splitlines()) and release_notes.splitlines()[0] == f"# ForgetfulChat {VERSION}",
            "Packaged release notes version does not match the candidate tag",
        )
        content_members = validate_manifest(archive, infos)
        compare_candidate_app(candidate, archive, infos)
        app_member = f"{APP_NAME}/Contents/MacOS/ForgetfulChatApp"
        executable_info = next((info for info in infos if info.filename == app_member), None)
        if executable_info is None:
            raise RuntimeError("ZIP app executable is missing")
        executable_mode = (executable_info.external_attr >> 16) & 0o777
        require(executable_mode == 0o755, "ZIP app executable mode is not 0755")

        for usage_name in ("docs/usage/usage.csv", "docs/usage/usage.xlsx"):
            source_bytes = (root / usage_name).read_bytes()
            archived_bytes = archive.read(usage_name)
            require(source_bytes == archived_bytes, f"Packaged usage export is stale: {usage_name}")
            print(f"usage_export={usage_name} sha256={sha256_bytes(archived_bytes)} source_match=yes")

        readme = archive.read("README.md").decode("utf-8")
        require(VERSION in readme and platform.machine() in readme, "Staged README lacks candidate version or architecture")
        archived_payloads = [(info.filename, archive.read(info)) for info in infos if not info.is_dir()]

    print("zip_members_begin")
    for name in names:
        print(name)
    print("zip_members_end")
    print(f"manifest_rows={len(content_members)} manifest_self_excluded=yes")
    print(f"zip_executable_mode={executable_mode:04o}")

    packaged_plist_path = app_path / "Contents" / "Info.plist"
    require(packaged_plist_path.is_file(), "Packaged Info.plist is missing")
    packaged_info = plistlib.loads(packaged_plist_path.read_bytes())
    executable_name = packaged_info.get("CFBundleExecutable")
    require(executable_name == "ForgetfulChatApp", "Unexpected CFBundleExecutable")
    require(packaged_info.get("CFBundleShortVersionString") == "0.1.0", "Unexpected CFBundleShortVersionString")
    require(packaged_info.get("CFBundleVersion") == "0.1.0", "Unexpected CFBundleVersion")
    require(packaged_info.get("LSMinimumSystemVersion") == "14.0", "Unexpected minimum OS metadata")
    packaged_executable = app_path / "Contents" / "MacOS" / executable_name
    require(packaged_executable.is_file(), "Packaged app executable is missing")
    require(stat.S_IMODE(packaged_executable.stat().st_mode) == 0o755, "Packaged app executable mode is not 0755")
    run_logged("codesign_packaged", ["codesign", "--verify", "--deep", "--strict", str(app_path)], root)

    home = os.fsencode(str(Path.home()))
    candidate_payloads: list[tuple[str, bytes]] = []
    for item in sorted(candidate.rglob("*")):
        if item.is_symlink():
            candidate_payloads.append((item.relative_to(candidate).as_posix(), os.fsencode(os.readlink(item))))
        elif item.is_file():
            candidate_payloads.append((item.relative_to(candidate).as_posix(), item.read_bytes()))
    scan_count = scan_private_material(candidate_payloads + archived_payloads)
    require(home not in b"".join(data for _, data in archived_payloads), "Packaged archive contains the active account home path")
    print(f"privacy_scan=passed payloads_scanned={scan_count}")

    temp_parent = Path(os.environ.get("TMPDIR") or tempfile.gettempdir()).resolve()
    require(not temp_parent.is_relative_to(root), "Fresh-extract scratch location must be outside the repository")
    scratch = Path(tempfile.mkdtemp(prefix="forgetfulchat-staging-verify-", dir=temp_parent))
    extraction = scratch / "extract"
    extraction.mkdir()
    try:
        run_logged("ditto_extract", ["ditto", "-x", "-k", str(archive_path), str(extraction)], root)
        extracted_app = extraction / APP_NAME
        extracted_info_path = extracted_app / "Contents" / "Info.plist"
        require(extracted_app.is_dir() and not extracted_app.is_symlink(), "Fresh-extracted app bundle is missing")
        require(extracted_info_path.is_file(), "Fresh-extracted Info.plist is missing")
        extracted_info = plistlib.loads(extracted_info_path.read_bytes())
        require(extracted_info == packaged_info, "Fresh-extracted Info.plist differs from the packaged app")
        extracted_executable = extracted_app / "Contents" / "MacOS" / executable_name
        require(extracted_executable.is_file(), "Fresh-extracted app executable is missing")
        require(stat.S_IMODE(extracted_executable.stat().st_mode) == 0o755, "Fresh-extracted app executable mode is not 0755")
        probe = scratch / "write-probe"
        probe.write_bytes(b"staging-write-check")
        require(probe.read_bytes() == b"staging-write-check", "Fresh-extract scratch writable check failed")
        probe.unlink()
        require(not probe.exists(), "Fresh-extract writable probe was not removed")
        print(f"fresh_extract_bundle=passed version={VERSION} executable_mode=0755 writable_probe=passed")
        run_logged("codesign_extracted", ["codesign", "--verify", "--deep", "--strict", str(extracted_app)], root)
    finally:
        shutil.rmtree(scratch, ignore_errors=False)
    require(not scratch.exists(), "Fresh-extract scratch directory was not deleted")
    print("fresh_extract_cleanup=deleted")
    print("launch_test=not_run_by_scope")


def main() -> None:
    """Run the independent candidate validation and return a failing exit on any mismatch."""
    verify_candidate()


if __name__ == "__main__":
    main()
