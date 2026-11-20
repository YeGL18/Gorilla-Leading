#!/usr/bin/env python3
"""Regressions for contextual review taking priority and rejecting unreviewed drafts."""
import contextlib
import importlib.util
import io
import json
import sys
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('catalog_import', root / 'Tools/Localization/ImportCatalog.py')
catalog = importlib.util.module_from_spec(spec)
spec.loader.exec_module(catalog)

def write_strings(path, values):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(''.join(json.dumps(k, ensure_ascii=False) + ' = ' + json.dumps(v, ensure_ascii=False) + ';\n'
                            for k, v in values.items()))

with tempfile.TemporaryDirectory(prefix='gorilla-copy-review-') as directory:
    fixture = Path(directory)
    catalog.ROOT = fixture
    catalog.BASE = fixture / 'Resources'
    metadata = fixture / 'Tools/Localization'
    metadata.mkdir(parents=True)
    (metadata / 'CoreTerms.json').write_text(json.dumps({'fr': {'Done': 'Terminé'}}))
    (metadata / 'ReviewedTranslations.json').write_text(json.dumps({'fr': {'Done': 'Valider', '已完成': 'Terminé'}}))
    cache = fixture / 'drafts'
    cache.mkdir()
    for lang in catalog.LANGUAGES:
        values = {'Done': 'Done', '已完成': 'Done'} if lang == 'en' else {'Done': 'Old button', '已完成': 'Old status'}
        write_strings(catalog.BASE / f'{lang}.lproj/Localizable.strings', values)
        write_strings(catalog.BASE / f'{lang}.lproj/InfoPlist.strings', {'Permission': 'Permission'})
    sys.argv = ['ImportCatalog.py', str(cache), '--write']
    with contextlib.redirect_stdout(io.StringIO()):
        catalog.main()
    french = catalog.load(catalog.BASE / 'fr.lproj/Localizable.strings')
    assert french['Done'] == 'Valider', 'A general glossary must not overwrite a contextual button review'
    assert french['已完成'] == 'Terminé', 'The completion status must keep its own context'
    print('PASS: reviewed button and status retain different wording despite the same English source')

    en = catalog.BASE / 'en.lproj/Localizable.strings'
    write_strings(en, {'Done': 'Done', '已完成': 'Done', '車牌': 'Number plate'})
    for lang in catalog.LANGUAGES:
        (cache / f'{lang}.json').write_text(json.dumps({'車牌': 'Unreviewed machine draft'}))
    snapshots = {p: p.read_bytes() for p in catalog.BASE.glob('*.lproj/*.strings')}
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            catalog.main()
    except SystemExit:
        pass
    else:
        raise AssertionError('Machine draft was imported without contextual review')
    assert all(p.read_bytes() == data for p, data in snapshots.items()), 'Rejected import must be atomic'
    report = json.loads((fixture / 'outputs/localization/review.json').read_text())
    assert any(row['reason'] == 'requires contextual review' for row in report['fr'])
    print('PASS: unreviewed drafts are reported and cannot change any bundled catalog')
