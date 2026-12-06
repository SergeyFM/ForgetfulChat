#!/usr/bin/env python3
"""Render the public README into a portable offline HTML file with embedded images.

Authoring dependency: Markdown==3.7. Releases copy the checked-in output, so
packaging itself requires only the standard library. The source digest prevents
shipping an outdated README. No scripts, remote assets or personal paths are added.
"""
import base64
import hashlib
import json
import mimetypes
from pathlib import Path
import re
from urllib.parse import quote
import markdown

ROOT = Path(__file__).resolve().parent.parent


def render() -> None:
    """Convert repository Markdown, embedding images and resolving bundled setup links."""
    source = (ROOT / 'README.md').read_bytes()
    inputs = {'README.md': hashlib.sha256(source).hexdigest()}
    body = markdown.markdown(source.decode(), extensions=['tables', 'fenced_code', 'toc'])

    def image(match: re.Match) -> str:
        """Embed a trusted repository image so the delivered HTML needs no network or asset directory."""
        name = match.group(1)
        path = (ROOT / name).resolve(strict=True)
        path.relative_to(ROOT / 'img')
        inputs[name] = hashlib.sha256(path.read_bytes()).hexdigest()
        mime = mimetypes.guess_type(name)[0]
        if mime not in {'image/png', 'image/jpeg'}:
            raise ValueError('Unsupported README image')
        return 'src="data:' + mime + ';base64,' + base64.b64encode(path.read_bytes()).decode() + '"'

    body = re.sub(r'src="(img/[^"<>]+)"', image, body)
    replacements = {'docs/configuration.md': 'provider-configuration-skill.md',
                    'docs/settings.example.json': 'settings.example.json',
                    'docs/release/RELEASE_NOTES.md': 'RELEASE_NOTES.md'}
    for original, target in replacements.items():
        body = body.replace('href="' + original + '"', 'href="' + target + '"')
    # Include every directly linked text document as an offline appendix, avoiding invented remote URLs.
    appendices = []
    targets = {}
    for match in re.finditer(r'href="([^"<>]+)"', body):
        name = match.group(1)
        path = ROOT / name
        if name.startswith(('http:', 'https:', '#', 'data:')) or name in replacements.values():
            continue
        if name in targets:
            continue
        if path.is_file() and (path.suffix == '.md' or name == 'LICENSE'):
            inputs[name] = hashlib.sha256(path.read_bytes()).hexdigest()
            anchor = 'document-' + hashlib.sha256(name.encode()).hexdigest()[:12]
            targets[name] = '#' + anchor
            appendix = markdown.markdown(path.read_text(), extensions=['tables', 'fenced_code'])
            appendix = re.sub(r'src="(img/[^"<>]+)"', image, appendix)
            appendices.append((name, '<details id="' + anchor + '"><summary>' + name + '</summary>' + appendix + '</details>'))
        elif path.suffix.lower() in {'.png', '.jpg', '.jpeg', '.svg'} and path.is_file():
            inputs[name] = hashlib.sha256(path.read_bytes()).hexdigest()
            targets[name] = 'data:' + (mimetypes.guess_type(name)[0] or 'application/octet-stream') + ';base64,' + base64.b64encode(path.read_bytes()).decode()
    for original, target in targets.items():
        body = body.replace('href="' + original + '"', 'href="' + target + '"')
    def portable_link(match: re.Match, document: str) -> str:
        """Resolve appendix links against their source document, using bundled files/anchors before explicit online references."""
        href = match.group(1)
        if href.startswith(('http:', 'https:', '#', 'data:', 'mailto:')):
            return match.group(0)
        path = (ROOT / document).parent / href.split('#', 1)[0]
        try:
            canonical = path.resolve().relative_to(ROOT.resolve()).as_posix()
        except ValueError:
            raise ValueError('Documentation link escapes the repository')
        target = replacements.get(canonical) or targets.get(canonical)
        if target is None:
            # Supporting development references remain explicit web links; the primary guide/spec are embedded above.
            target = 'https://github.com/SergeyFM/ForgetfulChat/blob/main/' + quote(canonical)
        return 'href="' + target + '"'

    portable_appendices = [re.sub(r'href="([^"<>]+)"', lambda match: portable_link(match, name), html)
                          for name, html in appendices]
    body += '<hr><h2>Offline reference documents</h2>' + ''.join(portable_appendices)
    digest = hashlib.sha256(source).hexdigest()
    html = '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="readme-source-sha256" content="DIGEST">
<meta name="readme-inputs" content="INPUTS">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<title>ForgetfulChat — README</title><style>
:root {color-scheme:light dark} body {font:17px/1.6 system-ui,sans-serif;max-width:980px;margin:40px auto;padding:0 24px}
img {max-width:100%;height:auto;border-radius:10px} a {color:light-dark(#1455ab,#91beff)}
pre {padding:16px;overflow:auto;background:light-dark(#f0f2f5,#24262b);border-radius:8px} code {font-size:.9em}
table {border-collapse:collapse;display:block;overflow:auto} th,td {padding:8px 12px;border:1px solid #8886;text-align:left}
h1,h2,h3 {line-height:1.25} blockquote {border-left:3px solid #888;padding-left:16px;margin-left:0}
</style></head><body>BODY</body></html>'''.replace('DIGEST', digest).replace('INPUTS', base64.b64encode(json.dumps(inputs, sort_keys=True).encode()).decode()).replace('BODY', body)
    (ROOT / 'README.html').write_text(html, encoding='utf-8')


if __name__ == '__main__':
    render()
