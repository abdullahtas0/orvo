"""Tests of behavior_report.py: python3 .github/scripts/behavior_report_test.py"""
import json
import pathlib
import tempfile
import unittest

import behavior_report as report

LIBS = ['orvo', 'riverpod', 'bloc']
CODE = {
    'libraries': {
        'orvo': {'lines': 57, 'types': 0, 'packages': []},
        'riverpod': {'lines': 181, 'types': 7, 'packages': []},
        'bloc': {'lines': 223, 'types': 12, 'packages': ['hydrated_bloc']},
    },
    'byHand': {'offline': {'riverpod': 'the queue', 'bloc': 'the queue'}},
}


def checks(**results):
    return {'libraries': list(results), 'checks': {'Cycle': results}}


class BehaviorReport(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = pathlib.Path(tmp.name)
        self.write()

    def write(self, failed=(), missing=(), code=CODE, skipped=(),
              release=None, debug=None):
        """The files of the behavior job. [failed], [missing] and [skipped]
        hold (library, scenario)."""
        events = [{'type': 'start'},
                  {'type': 'testStart', 'test': {'id': 1, 'name': 'loading x'}},
                  {'type': 'testDone', 'testID': 1, 'result': 'success',
                   'hidden': True, 'skipped': False}]
        for lib in LIBS:
            for scenario in ['scroll', 'offline']:
                key = (lib, scenario)
                if key in missing:
                    continue
                number = len(events)
                events += [
                    {'type': 'testStart', 'test': {
                        'id': number, 'name': f'{lib}: the story feed {scenario}'}},
                    {'type': 'testDone', 'testID': number, 'hidden': False,
                     'skipped': key in skipped,
                     'result': 'failure' if key in failed else 'success'}]
        (self.root / 'feed.jsonl').write_text(
            '\n'.join(map(json.dumps, events)) + '\n')
        (self.root / 'feed_code.json').write_text(json.dumps(code))
        for mode, data in [('release', release), ('debug', debug)]:
            (self.root / f'checks_{mode}.json').write_text(json.dumps(
                data or checks(**{'orvo (sync)': '✅', 'riverpod 3.5.0': '✅'})))

    def section(self):
        return '\n'.join(report.section(report.collect(self.root)))

    def test_lines_types_and_packages_are_shown(self):
        text = self.section()
        self.assertIn('| orvo | 2 of 2 | 57 | 0 | none |', text)
        self.assertIn('| bloc | 2 of 2 | 223 | 12 | 1 (`hydrated_bloc`) |', text)

    def test_what_is_written_by_hand_is_marked_and_still_passes(self):
        self.assertIn(
            '| Offline | ✅ | ✅ by hand: the queue | ✅ by hand: the queue |',
            self.section())

    def test_a_scenario_that_only_orvo_fails_is_shown(self):
        self.write(failed=[('orvo', 'scroll')])
        text = self.section()
        self.assertIn('| Scroll | ❌ | ✅ | ✅ |', text)
        self.assertIn('| orvo | 1 of 2 |', text)

    def test_a_failure_by_hand_is_a_failure(self):
        self.write(failed=[('bloc', 'offline')])
        self.assertIn('| ❌ by hand: the queue |', self.section())

    def test_a_missing_or_skipped_scenario_is_an_error(self):
        for case in [{'missing': [('bloc', 'scroll')]},
                     {'skipped': [('orvo', 'scroll')]},
                     {'skipped': [(lib, 'scroll') for lib in LIBS]},
                     {'missing': [(lib, s) for lib in LIBS
                                  for s in ['scroll', 'offline']]}]:
            with self.subTest(case), self.assertRaises(SystemExit):
                self.write(**case)
                report.collect(self.root)

    def test_a_scenario_that_never_finished_is_an_error(self):
        path = self.root / 'feed.jsonl'
        path.write_text(''.join(
            line for line in path.read_text().splitlines(keepends=True)
            if 'testDone' not in line))
        with self.assertRaises(SystemExit):
            report.collect(self.root)

    def test_a_mark_for_an_unknown_scenario_or_library_is_an_error(self):
        for by_hand in [{'renamed': {'bloc': 'x'}}, {'offline': {'blok': 'x'}}]:
            with self.subTest(by_hand), self.assertRaises(SystemExit):
                self.write(code=dict(CODE, byHand=by_hand))
                report.collect(self.root)

    def test_a_check_that_differs_in_debug_shows_both(self):
        self.write(release=checks(orvo='❌ no error', rival='✅ fine'),
                   debug=checks(orvo='❌ no error', rival='❌ crashed: a|b\nc'))
        self.assertIn(
            '| Cycle | ❌ no error | ✅ fine<br>debug: ❌ crashed: a\\|b c |',
            self.section())

    def test_checks_that_do_not_match_between_builds_are_an_error(self):
        self.write(release=checks(orvo='✅'), debug=checks(rival='✅'))
        with self.assertRaises(SystemExit):
            report.collect(self.root)


if __name__ == '__main__':
    unittest.main()
