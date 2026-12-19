"""After flutter pub get: python3 tool/generate_open_source.py [--check].

Uses PyYAML, the local package graph and SDK only. Review the separate, curated
third-party credits and Android releaseRuntimeClasspath when changing assets/plugins.
"""
import argparse
import json
from pathlib import Path
from urllib.parse import urljoin, urlsplit
from urllib.request import url2pathname

import yaml

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / 'assets/open_source'
FLUTTER = 'https://github.com/flutter/flutter'
SDK_URLS = {
    'flutter': FLUTTER,
    'flutter_localizations': FLUTTER + '/tree/main/packages/flutter_localizations',
    'flutter_web_plugins': FLUTTER + '/tree/main/packages/flutter_web_plugins',
    'sky_engine': FLUTTER + '/tree/main/engine',
}


def read(path):
    return path.read_text(encoding='utf-8')


def runtime_packages():
    graph = json.loads(read(ROOT / '.dart_tool/package_graph.json'))
    packages = {p['name']: p for p in graph['packages']}
    direct = set(packages['yumehub']['dependencies'])
    if direct != set(yaml.safe_load(read(ROOT / 'pubspec.yaml'))['dependencies']):
        raise ValueError('Stale package graph: run flutter pub get')
    seen, todo = set(), direct.copy()
    while todo:
        name = todo.pop()
        seen.add(name)
        todo.update(set(packages[name]['dependencies']) - seen)
    lock = yaml.safe_load(read(ROOT / 'pubspec.lock'))['packages']
    for name in sorted(seen, key=lambda n: (n not in direct, n)):
        if lock[name]['version'] != packages[name]['version']:
            raise ValueError(f'Stale lock entry for {name}: run flutter pub get')
        yield name, lock[name]['version'], 'direct' if name in direct else 'indirect'


def license_label(name, text):
    # Short display labels only. Always ship the complete corresponding text.
    words = ' '.join(text.lower().split())
    if name == 'vector_math' and 'andrew magill' in words:
        return 'BSD-3-Clause + Zlib'
    if 'apache license version 2.0' in words:
        return 'Apache-2.0'
    if 'permission is hereby granted' in words:
        return 'MIT'
    if 'redistribution and use in source and binary forms' in words:
        return 'BSD-3-Clause' if 'neither the name' in words else 'BSD-2-Clause'
    raise ValueError(f'Review license for {name}')


def generate():
    config = ROOT / '.dart_tool/package_config.json'
    roots = {p['name']: Path(url2pathname(urlsplit(urljoin(config.as_uri(), p['rootUri'])).path))
             for p in json.loads(read(config))['packages']}
    cache = roots['flutter'].parents[1] / 'bin/cache'
    sdk = json.loads(read(cache / 'flutter.version.json'))
    groups = json.loads(read(ROOT / 'tool/credits.json'))
    texts, keys = {}, {}

    def notice(key, path):
        text = read(path).strip()
        if not text:
            raise ValueError(f'Empty notice: {key}')
        # Several packages distribute exactly the same notice.
        identifier = keys.setdefault(text, key)
        texts[identifier] = text
        return identifier

    for group in groups.values():
        for entry in group:
            key = entry['notice']
            if key not in texts:
                notice(key, ROOT / 'tool/licenses' / (key + '.txt'))
    dart = notice('dart-sdk', cache / 'dart-sdk/LICENSE')
    groups['projects'].append(dict(name='Dart SDK', version=sdk['dartSdkVersion'],
        url='https://github.com/dart-lang/sdk', license=license_label('dart', texts[dart]), notice=dart))
    katex = notice('katex', roots['flutter_math_fork'] / 'lib/katex_fonts/LICENSE')
    groups['assets'].append(dict(name='KaTeX', zh='数学字体', en='Math fonts',
        url='https://github.com/KaTeX/KaTeX', license=license_label('katex', texts[katex]), notice=katex))
    material = notice('material-icons', cache / 'artifacts/material_fonts/MaterialIcons_LICENSE.txt')
    if not texts[material].startswith('Attribution 4.0 International'):
        raise ValueError('Review the Material Icons font license')
    groups['assets'].append(dict(name='Material Icons', zh='Google · 图标字体', en='Google · Icon font',
        url='https://github.com/google/material-design-icons', license='CC BY 4.0', notice=material))

    for name, version, section in runtime_packages():
        root = roots[name]
        if name in SDK_URLS:
            url = SDK_URLS[name]
            version = sdk['flutterVersion']
            root = roots['flutter']
        else:
            spec = yaml.safe_load(read(root / 'pubspec.yaml'))
            if spec['name'] != name or str(spec['version']) != version:
                raise ValueError(f'Stale package_config for {name}')
            url = spec.get('repository') or spec['homepage']
            if name in ('dio', 'dio_web_adapter'):
                url = url.replace('/blob/main/', '/tree/main/')
        if name == 'sky_engine':
            # The engine's combined third-party notices already ship in NOTICES.Z.
            key, label = 'registry', None
        else:
            key = notice(name, root / 'LICENSE')
            label = license_label(name, texts[key])
        groups.setdefault(section, []).append(dict(name=name, version=version, url=url,
                                                     license=label, notice=key))
    for entries in groups.values():
        for entry in entries:
            uri = urlsplit(entry['url'])
            if uri.scheme != 'https' or not uri.hostname or uri.username is not None:
                raise ValueError(f'Invalid source for {entry["name"]}')
            if entry['notice'] != 'registry' and entry['notice'] not in texts:
                raise ValueError(f'Missing notice for {entry["name"]}')
    return {'index.json': groups, 'notices.json': texts}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    for filename, data in generate().items():
        path = ASSETS / filename
        content = json.dumps(data, ensure_ascii=False, indent=2) + '\n'
        if args.check:
            if read(path) != content:
                raise SystemExit(f'Out of date: {filename}. Run python3 tool/generate_open_source.py')
        else:
            path.write_text(content, encoding='utf-8')
        print(filename, len(data))
