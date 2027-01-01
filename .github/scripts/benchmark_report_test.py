"""Tests of benchmark_report.py: python3 .github/scripts/benchmark_report_test.py"""
import json
import pathlib
import tempfile
import unittest

import benchmark_report as report

LOCK = '''packages:
  flutter_bloc:
    dependency: transitive
    source: hosted
    version: "9.1.4"
  flutter_riverpod:
    dependency: transitive
    source: hosted
    version: "3.5.0"
'''


# Ten runs. The machine is twice as slow in half of them.
SPEED = [1, 2] * 5
TIMES = {lib: [ms * s for s in SPEED] for lib, ms in {
    'plain': 4, 'orvo': 5, 'blocPerCell': 6, 'riverpodNotifier': 7,
    'bloc': 15}.items()}


class BenchmarkReport(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)

    def write(self, times, frames=120):
        """[times]: library -> frame build ms per run, for every workload.
        Every frame also has 1 ms of writes."""
        for lib, builds in times.items():
            for run, build in enumerate(builds):
                d = self.root / f'run-{run:02}'
                d.mkdir(exist_ok=True)
                for workload in report.WORKLOADS:
                    name = f'{workload}_{lib}'
                    (d / f'builds_{name}.json').write_text(
                        json.dumps([build * 1000] * frames))
                    (d / f'writes_{name}.json').write_text(
                        json.dumps([1000] * frames))
                    (d / f'rebuild_{name}.timeline_summary.json').write_text(
                        json.dumps({'new_gen_gc_count': 7}))

    def runs(self):
        return sorted(self.root.glob('run-*'))

    def rows(self, times):
        self.write(times)
        return {lib: (over, note) for lib, _, over, note
                in report.rows(report.collect(self.runs())['burst'])}

    def test_a_run_is_the_mean_of_writes_plus_build(self):
        self.write(TIMES)
        cell = report.collect(self.runs())['burst']['orvo']
        self.assertEqual(cell['runs'], [6, 11] * 5)
        self.assertEqual((cell['median'], cell['min'], cell['max']),
                         (8.5, 6, 11))
        self.assertEqual(cell['collections'], 7)

    def test_p90_is_of_whole_frames(self):
        self.write(TIMES)
        for run in self.runs():
            (run / 'builds_burst_orvo.json').write_text(
                json.dumps([1000] * 100 + [9000] * 20))
        cell = report.collect(self.runs())['burst']['orvo']
        self.assertEqual(cell['p90'], 10)

    def test_the_fastest_is_first(self):
        self.assertEqual(list(self.rows(TIMES)),
                         ['plain', 'orvo', 'blocPerCell', 'riverpodNotifier',
                          'bloc'])

    def test_runs_are_compared_in_pairs(self):
        # The ranges overlap (the machine changed), yet orvo won every run.
        over, note = self.rows(TIMES)['blocPerCell']
        self.assertEqual(note, '1.17× (slower in 10 of 10)')
        self.assertEqual(over, '+3.00 ms')  # median of 2 and 4

    def test_a_library_that_is_faster_than_orvo_is_shown_so(self):
        times = dict(TIMES, riverpodNotifier=[3 * s for s in SPEED])
        self.assertEqual(self.rows(times)['riverpodNotifier'][1],
                         '0.65× (faster in 10 of 10)')

    def test_one_run_the_other_way_is_no_clear_difference(self):
        times = dict(TIMES,
                     blocPerCell=[1] + TIMES['blocPerCell'][1:])
        self.assertEqual(self.rows(times)['blocPerCell'][1],
                         'no clear difference (slower in 9 of 10)')

    def test_a_difference_below_the_shown_digits_counts(self):
        times = dict(TIMES, blocPerCell=[t + 0.00001 for t in TIMES['orvo']])
        self.assertEqual(self.rows(times)['blocPerCell'][1],
                         '1.00× (slower in 10 of 10)')

    def test_few_runs_never_give_a_clear_difference(self):
        times = {lib: t[:report.MIN_RUNS - 1]
                 for lib, t in TIMES.items()}
        self.assertTrue(self.rows(times)['bloc'][1]
                        .startswith('no clear difference'))

    def test_a_missing_result_is_an_error(self):
        self.write(TIMES)
        (self.root / 'run-01' / 'writes_one_bloc.json').unlink()
        with self.assertRaises(FileNotFoundError):
            report.collect(self.runs())

    def test_no_runs_or_a_lost_frame_is_an_error(self):
        with self.assertRaises(SystemExit):
            report.collect([])
        self.write(TIMES)
        (self.root / 'run-01' / 'builds_one_bloc.json').write_text('[1000]')
        with self.assertRaises(SystemExit):
            report.collect(self.runs())

    def test_versions_come_from_the_lock_file(self):
        self.assertEqual(report.locked(LOCK, 'flutter_bloc'), '9.1.4')
        with self.assertRaises(SystemExit):
            report.locked(LOCK, 'missing')

    def test_the_page_names_versions_limits_and_the_run(self):
        page = report.page(self.data())
        self.assertLess(page.index('| Offline | ❌ |'),
                        page.index('## Frame cost'))
        for text in ['9.1.4', '3.5.0', 'riverpod 3.5.1', 'bloc 9.2.3',
                     '1.13.0', 'CPU X, Linux desktop', 'abc1234',
                     'https://example.com/run/1', 'github.com/me/fork',
                     '| 6.00 to 11.00 ms |',
                     "written by orvo's author", 'not a phone']:
            self.assertIn(text, page)

    def test_a_phone_is_named_and_not_called_github_s_machine(self):
        data = dict(self.data(), machine='Phone Y (chip Z)',
                    platform='Android 10', by_hand=True)
        del data['behavior']
        page = report.page(data)
        for text in ['Phone Y (chip Z), Android 10, profile mode',
                     '## Frame cost', '| 6.00 to 11.00 ms |', '1.13.0',
                     'tool/phone.py', 'one phone', 'keeps the UI thread busy']:
            self.assertIn(text, page)
        for text in ["GitHub's machine", 'Linux', 'not a phone',
                     'One feature', 'Run workflow', 'runs/']:
            self.assertNotIn(text, page)

    def data(self):
        self.write(TIMES)
        return {
            'date': '2026-12-31', 'commit': 'abc1234def', 'machine': 'CPU X',
            'flutter': '3.50.4', 'run_url': 'https://example.com/run/1',
            'repository': 'me/fork', 'run_count': 10,
            'versions': {'orvo': '1.13.0', 'flutter_riverpod': '3.5.0',
                         'flutter_bloc': '9.1.4', 'riverpod': '3.5.1',
                         'bloc': '9.2.3'},
            'behavior': {
                'libraries': {'orvo': {'lines': 57, 'types': 0,
                                       'packages': []}},
                'scenarios': {'offline': {'orvo': {'passed': False,
                                                   'by_hand': None}}},
                'checks': {mode: {'libraries': [], 'checks': {}}
                           for mode in ['release', 'debug']}},
            'platform': 'Linux desktop',
            'results': report.collect(self.runs())}


if __name__ == '__main__':
    unittest.main()
