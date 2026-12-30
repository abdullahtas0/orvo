"""Tests of changed_areas.py: python3 .github/scripts/changed_areas_test.py"""
import datetime
import os
import unittest
from unittest import mock

import changed_areas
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


def run(sha, conclusion='success'):
    return {'head_sha': sha, 'conclusion': conclusion,
            'created_at': '2026-12-30T20:00:00Z'}


class Compared(unittest.TestCase):
    """What a run is compared with; git and GitHub are replaced."""

    def paths(self, event, runs, diffs=None, day=30, **env):
        now = datetime.datetime(2026, 12, day, tzinfo=datetime.timezone.utc)
        clock = mock.Mock(wraps=datetime.datetime, now=lambda _: now)
        env = {'GITHUB_EVENT_NAME': event, 'GITHUB_REF_NAME': 'main',
               'GITHUB_SHA': 'c', 'HEAD_REF': 'topic', 'BASE_REF': 'main',
               **env}

        def runs_of(workflow, event, branch, status):
            return [r for r in runs
                    if status == 'completed' or r['conclusion'] == status]
        with mock.patch.dict(os.environ, env), \
                mock.patch.object(changed_areas, 'runs_of', runs_of), \
                mock.patch.object(changed_areas, 'fetch', lambda c: c), \
                mock.patch.object(changed_areas, 'base_before',
                                  lambda r: 'old-base'), \
                mock.patch.object(changed_areas, 'diff',
                                  lambda a, b: (diffs or {})[a, b]), \
                mock.patch.object(changed_areas.datetime, 'datetime', clock):
            return changed_areas.changed_paths('e2e')[0]

    def test_a_pull_request_counts_its_own_change_and_that_of_its_base(self):
        diffs = {('p', 'HEAD^2'): ['README.md'],
                 ('old-base', 'HEAD^1'): ['packages/orvo/lib/orvo.dart']}
        self.assertEqual(self.paths('pull_request', [run('p')], diffs),
                         ['README.md', 'packages/orvo/lib/orvo.dart'])

    def test_a_failed_run_is_no_starting_point(self):
        diffs = {('HEAD^1', 'HEAD'): ['all of the pull request']}
        self.assertEqual(
            self.paths('pull_request', [run('p', 'failure')], diffs),
            ['all of the pull request'])

    def test_a_push_without_an_earlier_pass_and_a_manual_run_run_all(self):
        self.assertIsNone(self.paths('push', []))
        self.assertIsNone(self.paths('workflow_dispatch', [run('c')]))
        self.assertIsNone(self.paths('pull_request', [run('c')], FULL='true'))

    def test_a_night_is_skipped_only_after_a_pass_on_this_commit(self):
        self.assertEqual(self.paths('schedule', [run('c')]), [])
        self.assertIsNone(self.paths('schedule', [run('older')]))
        self.assertIsNone(self.paths('schedule', []))

    def test_a_night_after_a_failure_runs_despite_an_older_pass(self):
        self.assertIsNone(
            self.paths('schedule', [run('c', 'failure'), run('c')]))

    def test_mondays_always_run(self):
        self.assertIsNone(self.paths('schedule', [run('c')], day=28))


if __name__ == '__main__':
    unittest.main()
