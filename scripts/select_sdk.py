#!/usr/bin/env python3
"""Select an installed SwiftUI-capable SDK without changing the developer toolchain."""
from pathlib import Path
import os
import subprocess
import sys


def requires_missing_plugin(sdk,plugins):
    """Detect the installed SDK's SwiftUI State macro when CLT lacks its plugin."""
    frameworks=sdk/'System/Library/Frameworks'
    interfaces=[p for name in ('SwiftUI.framework','SwiftUICore.framework')
                for p in (frameworks/name).glob('**/*-apple-macos.swiftinterface')]
    needs=any('type: "StateMacro"' in p.read_text() for p in interfaces)
    return needs and not any(plugins.glob('*SwiftUIMacros*'))


def main():
    """Prefer the selected SDK; use an installed compatible fallback for incomplete CLT bundles."""
    preferred = os.environ.get('SDKROOT') or 'macosx'
    sdk_path = Path(preferred)
    if not sdk_path.is_absolute():
        sdk_path = Path(subprocess.check_output(
            ['xcrun', '--sdk', preferred, '--show-sdk-path'], text=True).strip())
    selected = sdk_path.resolve(strict=True)
    compiler=Path(subprocess.check_output(['xcrun','--find','swiftc'],text=True).strip())
    plugins=compiler.parent.parent/'lib/swift/host/plugins'
    if requires_missing_plugin(selected,plugins):
        candidates=sorted({p.resolve() for p in selected.parent.glob('MacOSX*.sdk')},reverse=True)
        fallback=next((p for p in candidates if p!=selected and not requires_missing_plugin(p,plugins)),None)
        if fallback is None:raise SystemExit('Selected SDK needs SwiftUIMacros missing from CLT; install a complete compatible toolchain or set SDKROOT explicitly.')
        print('Using '+fallback.name+': selected '+selected.name+' needs a SwiftUI macro plugin absent from CLT.',file=sys.stderr)
        selected=fallback
    print(selected)


if __name__=='__main__':main()
