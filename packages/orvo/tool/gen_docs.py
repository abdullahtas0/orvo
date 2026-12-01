"""Fills {{region}} placeholders in skill templates with snippet regions.

Usage: python3 tool/gen_docs.py tool/skill_templates
Regions come from example/lib/snippets/*.dart and example/test/*.dart
(`// #region name` ... `// #endregion name`). Output: skills/<name>/SKILL.md.
test/docs_snippets_test.dart checks the result stays in sync with the code.
"""
import glob, os, re, sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
regions = {}
for path in glob.glob(f'{root}/example/lib/snippets/*.dart') + glob.glob(f'{root}/example/test/*.dart'):
    for m in re.finditer(r'// #region (\w+)\n(.*?)// #endregion \1', open(path).read(), re.S):
        regions[m.group(1)] = m.group(2).rstrip('\n')

for tpl in sorted(glob.glob(f'{sys.argv[1]}/*.md')):
    name = os.path.basename(tpl)[:-3]
    text = re.sub(r'\{\{(\w+)\}\}', lambda m: f'```dart\n{regions[m.group(1)]}\n```', open(tpl).read())
    os.makedirs(f'{root}/skills/{name}', exist_ok=True)
    open(f'{root}/skills/{name}/SKILL.md', 'w').write(text)
    print(f'skills/{name}/SKILL.md')
