#!/usr/bin/env python3
"""Generate the managed UI and support skill bundles from their editable sources."""

import argparse
import json
from pathlib import Path


TOOL = Path(__file__).resolve().parent
OUTPUT = TOOL.parent / 'assets' / 'skills'


def sync(name: str, files: dict[str, str], source: Path, check: bool) -> bool:
    directory = OUTPUT / name
    assets = {flat: (source / target).read_bytes() for flat, target in files.items()}
    manifest = json.dumps({'name': name, 'files': files}, indent=2, ensure_ascii=False)
    assets['manifest.json'] = (manifest + '\n').encode()
    current = {p.name: p.read_bytes() for p in directory.glob('[!.]*') if p.is_file()}
    stale = current.keys() - assets.keys()
    changed = [key for key, data in assets.items() if current.get(key) != data]
    if check:
        if stale or changed:
            print(f'{name} out of date ({", ".join(sorted(stale) + changed)}). Run python3 app/tool/ui_skill_sync.py')
            return False
    else:
        directory.mkdir(parents=True, exist_ok=True)
        for key in stale:
            (directory / key).unlink()
        for key in changed:
            (directory / key).write_bytes(assets[key])
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='report stale assets without writing')
    args = parser.parse_args()
    source = TOOL / 'ui_skill'
    files = {
        'SKILL.md': 'SKILL.md',
        'schema.json': 'schema.json',
        'check.mjs': 'scripts/check.mjs',
        **{f'example-{p.name}': f'examples/{p.name}' for p in sorted((source / 'examples').glob('[!.]*.json'))},
    }
    ui = sync('dsh-go-ui', files, source, args.check)
    support = sync('dsh-go-support', {'SKILL.md': 'SKILL.md'}, TOOL / 'support_skill', args.check)
    return 0 if ui and support else 1


if __name__ == '__main__':
    raise SystemExit(main())
