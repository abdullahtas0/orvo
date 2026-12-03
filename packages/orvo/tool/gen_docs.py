"""Fills {{region}} placeholders in documentation templates with code.

Usage:
  python3 tool/gen_docs.py tool/skill_templates  # -> skills/<name>/SKILL.md
  python3 tool/gen_docs.py tool/doc_templates    # -> README.md, doc/guide/*.md

Regions come from example/lib/snippets/*.dart and example/test/*.dart
(`// #region name` ... `// #endregion name`), and from the search feature
written with three libraries in ../orvo_benchmarks/lib/simplicity/, where a
region is named after its file (`orvo_search_feature`). Every region is code
that compiles; test/docs_snippets_test.dart checks the generated documents
stay in sync with it.

Doc templates mirror their path: tool/doc_templates/README.md becomes
README.md, tool/doc_templates/doc/guide/x.md becomes doc/guide/x.md.
"""
import glob, os, re, sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
region = re.compile(r'// #region (\w+)\n(.*?)// #endregion \1', re.S)
regions = {}
for path in glob.glob(f'{root}/example/lib/snippets/*.dart') + glob.glob(f'{root}/example/test/*.dart'):
    for m in region.finditer(open(path).read()):
        regions[m.group(1)] = m.group(2).rstrip('\n')
for path in glob.glob(f'{root}/../orvo_benchmarks/lib/simplicity/*_search.dart'):
    stem = os.path.basename(path)[:-len('.dart')]
    for m in region.finditer(open(path).read()):
        regions[f'{stem}_{m.group(1)}'] = m.group(2).rstrip('\n')


def fill(text):
    # {{include:path}} inserts a generated file (relative to the package),
    # such as the benchmark summary written by
    # ../orvo_benchmarks/tool/bench_page.py.
    text = re.sub(r'\{\{include:([\w/.\-]+)\}\}',
                  lambda m: open(f'{root}/{m.group(1)}').read().rstrip('\n'), text)

    def code(m):
        name = m.group(1)
        if name not in regions:
            sys.exit(f'unknown region {{{{{name}}}}}')
        return f'```dart\n{regions[name]}\n```'
    return re.sub(r'\{\{(\w+)\}\}', code, text)


templates = sys.argv[1].rstrip('/')
if os.path.basename(templates) == 'skill_templates':
    for tpl in sorted(glob.glob(f'{templates}/*.md')):
        name = os.path.basename(tpl)[:-3]
        os.makedirs(f'{root}/skills/{name}', exist_ok=True)
        open(f'{root}/skills/{name}/SKILL.md', 'w').write(fill(open(tpl).read()))
        print(f'skills/{name}/SKILL.md')
else:
    for tpl in sorted(glob.glob(f'{templates}/**/*.md', recursive=True)):
        rel = os.path.relpath(tpl, templates)
        if os.path.basename(rel).startswith('_'):
            continue  # partials
        out = f'{root}/{rel}'
        os.makedirs(os.path.dirname(out), exist_ok=True)
        open(out, 'w').write(fill(open(tpl).read()))
        print(rel)
        if rel == 'README.md':
            # The repository's front page: the same README, with links that
            # are relative to the package rewritten from the repository root,
            # and a map of the repository.
            def relink(m):
                target = m.group(2)
                if re.match(r'[a-z]+:|#', target):
                    return m.group(0)
                return f'{m.group(1)}packages/orvo/{target})'
            text = re.sub(r'(\]\()([^)]+)\)', relink, fill(open(tpl).read()))
            partial = open(f'{templates}/_repository.md').read()
            text = text.replace('\n## Contributing', partial + '\n## Contributing')
            open(f'{root}/../../README.md', 'w').write(text)
            print('../../README.md (repository front page)')

# llms.txt (https://llmstxt.org) for AI coding agents, at the repository
# root: an index of the documents, and llms-full.txt with all of them in
# one file. Generated from the docs just written, so they never drift.
if os.path.basename(templates) == 'doc_templates':
    raw = 'https://raw.githubusercontent.com/abdullahtas0/orvo/main'
    guides = sorted(glob.glob(f'{root}/doc/guide/*.md'))

    def title(path):
        first = open(path).readline().strip()
        return first.lstrip('# ').strip()

    index = [
        '# orvo',
        '',
        '> orvo is a state management package for Flutter and Dart: values '
        '(`state`, `derived`, `asyncDerived`, `query`, `paged`, `persisted`), '
        'actions with concurrency policies, subtree scopes, undo/redo, and '
        'DevTools with time travel. No code generation, no BuildContext to '
        'read state, web and Wasm ready.',
        '',
        'To use orvo in a project: add `orvo` to pubspec.yaml, wrap the app in '
        '`OrvoScope`, define values at the top level, read them in '
        '`OrvoWidget.build` with `ref.watch`. To migrate from bloc, riverpod '
        'or provider, follow the migration guide below one feature at a time; '
        'orvo runs next to them. Everything in one file: '
        f'{raw}/llms-full.txt',
        '',
        '## Start here',
        '',
        f'- [README]({raw}/packages/orvo/README.md): the whole API with examples',
        f'- [Migration from provider, riverpod and bloc]({raw}/docs/migration.md): '
        'every concept mapped',
        '',
        '## Guides',
        '',
    ]
    for g in guides:
        index.append(f'- [{title(g)}]({raw}/packages/orvo/doc/guide/{os.path.basename(g)})')
    index += ['', '## Rules for agents', '']
    for s in sorted(glob.glob(f'{root}/skills/*/SKILL.md')):
        name = os.path.basename(os.path.dirname(s))
        index.append(f'- [{name}]({raw}/packages/orvo/skills/{name}/SKILL.md)')
    index += [
        '',
        '## Optional',
        '',
        f'- [Error reference]({raw}/docs/errors.md): every OV code, cause and fix',
        f'- [Benchmarks]({raw}/packages/orvo/benchmark/RESULTS.md)',
        f'- [Changelog]({raw}/packages/orvo/CHANGELOG.md)',
        '',
    ]
    open(f'{root}/../../llms.txt', 'w').write('\n'.join(index))

    parts = ['# orvo: everything in one file', '',
             'Generated from the README, the guides, the migration guide, '
             'the agent skills and the error reference.', '']
    def add(label, path):
        parts.extend([f'\n---\n\n<!-- {label} -->\n', open(path).read().strip(), ''])
    add('packages/orvo/README.md', f'{root}/README.md')
    add('docs/migration.md', f'{root}/../../docs/migration.md')
    for g in guides:
        add(f'packages/orvo/doc/guide/{os.path.basename(g)}', g)
    for s in sorted(glob.glob(f'{root}/skills/*/SKILL.md')):
        add(os.path.relpath(s, root), s)
    add('docs/errors.md', f'{root}/../../docs/errors.md')
    open(f'{root}/../../llms-full.txt', 'w').write('\n'.join(parts))
    print('../../llms.txt, ../../llms-full.txt')
