#!/usr/bin/env python3
"""Exercise the shipped configuration CLI using only disposable synthetic settings."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile


def main() -> int:
    """Prove complete replacement, validation failures and private modes without touching host settings."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, required=True)
    args = parser.parse_args()
    binary = args.binary.resolve(strict=True)
    checks = []
    with tempfile.TemporaryDirectory(prefix="forgetfulchat-config-smoke-") as temporary:
        root = Path(temporary)
        os.chmod(root, 0o700)
        config_dir = root / "config"
        source = root / "settings.json"
        exported = root / "export.json"

        def run(command, file=None, succeeds=True):
            """Run one bounded CLI command and assert its real exit without recording settings or paths."""
            argv = [str(binary), "--config-dir", str(config_dir), command]
            if file is not None:
                argv.append(str(file))
            result = subprocess.run(argv, capture_output=True, timeout=15, check=False)
            assert (result.returncode == 0) == succeeds, (command, result.returncode)
            checks.append({"command": command, "expected_success": succeeds, "exit_code": result.returncode})

        run("help")
        run("template", source)
        run("validate", source)
        settings = json.loads(source.read_text())
        settings["providers"][0]["auth"] = {"mode": "bearer", "headerName": "Authorization", "secret": "synthetic-config-secret"}
        settings["completionBeepEnabled"] = False
        settings["completionBeepAfterSeconds"] = 90
        source.write_text(json.dumps(settings))
        run("import", source)
        run("export", exported)
        assert json.loads(exported.read_text()) == settings
        saved = config_dir / "config.json"
        baseline = saved.read_bytes()
        assert saved.stat().st_mode & 0o777 == 0o600
        assert exported.stat().st_mode & 0o777 == 0o600
        assert config_dir.stat().st_mode & 0o777 == 0o700
        for mutate in (
            lambda value: value.update(schemaVersion=999),
            lambda value: value.update(completionBeepAfterSeconds=0),
            lambda value: value.update(defaultChatProviderID="00000000-0000-0000-0000-000000000000"),
        ):
            invalid = json.loads(json.dumps(settings))
            mutate(invalid)
            source.write_text(json.dumps(invalid))
            run("import", source, succeeds=False)
            assert saved.read_bytes() == baseline
        source.write_text("{")
        run("import", source, succeeds=False)
        assert saved.read_bytes() == baseline
        link = root / "linked.json"
        link.symlink_to(exported)
        run("validate", link, succeeds=False)
        fifo = root / "pipe.json"
        os.mkfifo(fifo)
        run("validate", fifo, succeeds=False)
        replacement = json.loads(exported.read_text())
        replacement.update(providers=[], imageProvider=None, additionalImageProviders=[], audioProviders=[])
        for key in ("defaultChatProviderID", "defaultImageProviderID", "defaultTTSProviderID", "defaultSTTProviderID"):
            replacement.pop(key, None)
        source.write_text(json.dumps(replacement))
        run("import", source)
        run("export", exported)
        loaded = json.loads(exported.read_text())
        assert loaded["providers"] == [] and loaded["additionalImageProviders"] == [] and not loaded.get("imageProvider")
    print(json.dumps({"status": "passed", "binary_sha256": hashlib.sha256(binary.read_bytes()).hexdigest(),
                      "checks": checks, "round_trip_exact": True, "invalid_import_preserved_config": True,
                      "empty_replacement_preserved": True, "private_modes": True, "synthetic_only": True}, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
