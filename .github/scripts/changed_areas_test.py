"""Tests of changed_areas.py: python3 .github/scripts/changed_areas_test.py"""
import unittest

from changed_areas import EXAMPLE, NEWS, outputs


def ci(*paths):
    return {job for job, runs in outputs(list(paths), 'ci').items() if runs}


def e2e(*paths):
    return outputs(list(paths), 'e2e')['apps']


ALL = set(outputs(None, 'ci'))


class ChangedAreas(unittest.TestCase):
    def test_documents_run_no_optional_job(self):
        paths = ['docs/adr/0001-adr-sureci.md', 'llms-full.txt', 'CLAUDE.md',
                 'packages/orvo/skills/orvo-async/SKILL.md',
                 'packages/orvo_lint/README.md', '.github/dependabot.yml']
        self.assertEqual(ci(*paths), set())
        self.assertEqual(e2e(*paths), [])

    def test_the_package_page_is_scored(self):
        self.assertEqual(ci('packages/orvo/README.md'), {'pana'})
        self.assertEqual(ci('packages/orvo/doc/guide/09-query.md'), {'pana'})

    def test_the_library_runs_all_but_the_lint_tests(self):
        path = 'packages/orvo/lib/src/api/defs.dart'
        self.assertEqual(ci(path), ALL - {'vm_lint'})
        self.assertEqual(e2e(path), [EXAMPLE, NEWS])

    def test_each_package_runs_its_own(self):
        self.assertEqual(ci('packages/orvo_lint/lib/src/rules.dart'),
                         {'vm_lint'})
        self.assertEqual(ci('packages/orvo/test/api/async_test.dart'), {'web'})
        self.assertEqual(ci('apps/orvo_news/lib/main.dart'),
                         {'vm_news', 'build'})
        self.assertEqual(e2e('apps/orvo_news/lib/main.dart'), [NEWS])
        self.assertEqual(e2e('packages/orvo/example/lib/main.dart'), [EXAMPLE])
        self.assertEqual(ci('packages/orvo_benchmarks/bin/correctness.dart'),
                         {'bench', 'timing'})

    def test_everything_when_in_doubt(self):
        for path in ['pubspec.yaml', 'pubspec.lock', 'new_folder/file.dart',
                     '.github/scripts/changed_areas.py']:
            self.assertEqual(ci(path), ALL, path)
            self.assertEqual(e2e(path), [EXAMPLE, NEWS], path)

    def test_a_workflow_concerns_only_itself(self):
        self.assertEqual(ci('.github/workflows/ci.yml'), ALL)
        self.assertEqual(ci('.github/workflows/e2e.yml'), set())
        self.assertEqual(e2e('.github/workflows/e2e.yml'), [EXAMPLE, NEWS])
        self.assertEqual(e2e('.github/workflows/ci.yml'), [])

    def test_areas_add_up(self):
        self.assertEqual(ci('README.md', 'packages/orvo_lint/pubspec.yaml',
                            'packages/orvo/CHANGELOG.md'),
                         {'vm_lint', 'pana'})
        self.assertEqual(ci(), set())


unittest.main()
