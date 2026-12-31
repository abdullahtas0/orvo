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


class BenchmarkReport(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)

    def write(self, times, writes_us=(1000, 3000), frames=120):
        """[times]: library -> frame build ms per run, for every workload."""
        for lib, builds in times.items():
            for run, build in enumerate(builds):
                d = self.root / f'run-{run}'
                d.mkdir(exist_ok=True)
                for workload in report.WORKLOADS:
                    name = f'{workload}_{lib}'
                    (d / f'rebuild_{name}.timeline_summary.json').write_text(
                        json.dumps({'average_frame_build_time_millis': build,
                                    'frame_count': frames}))
                    (d / f'writes_{name}.json').write_text(
                        json.dumps(list(writes_us)))

    def runs(self):
        return sorted(self.root.glob('run-*'))

    def rows(self, times, **kwargs):
        self.write(times, **kwargs)
        return report.rows(report.collect(self.runs())['burst'])

    TIMES = {'orvo': [8, 9, 10], 'riverpodNotifier': [11, 12, 13],
             'bloc': [20, 30, 22], 'blocPerCell': [5, 6, 7]}

    def test_a_cell_is_writes_plus_build_as_the_median_of_the_runs(self):
        self.write(self.TIMES)
        cell = report.collect(self.runs())['burst']['bloc']
        self.assertEqual((cell['median'], cell['min'], cell['max']),
                         (24, 22, 32))
        self.assertEqual(cell['runs'], [22, 32, 24])

    def test_the_fastest_is_first_even_when_it_is_not_orvo(self):
        self.assertEqual([lib for lib, *_ in self.rows(self.TIMES)],
                         ['blocPerCell', 'orvo', 'riverpodNotifier', 'bloc'])

    def test_separate_ranges_give_a_ratio(self):
        notes = {lib: note for lib, _, note in self.rows(self.TIMES)}
        self.assertEqual(notes['bloc'], '2.18×')  # 24 / 11
        self.assertEqual(notes['blocPerCell'], '0.73×')  # 8 / 11
        self.assertEqual(notes['orvo'], '1×')

    def test_overlapping_ranges_are_no_clear_difference(self):
        times = dict(self.TIMES, riverpodNotifier=[10, 12, 13])
        notes = {lib: note for lib, _, note in self.rows(times)}
        self.assertEqual(notes['riverpodNotifier'], 'no clear difference')

    def test_one_run_is_never_a_clear_difference(self):
        notes = [n for lib, _, n in self.rows(
            {lib: t[:1] for lib, t in self.TIMES.items()}) if lib != 'orvo']
        self.assertEqual(set(notes), {'no clear difference'})

    def test_a_missing_result_is_an_error(self):
        self.write(self.TIMES)
        (self.root / 'run-1' / 'writes_one_bloc.json').unlink()
        with self.assertRaises(FileNotFoundError):
            report.collect(self.runs())

    def test_no_runs_or_no_frames_is_an_error(self):
        with self.assertRaises(SystemExit):
            report.collect([])
        self.write(self.TIMES, frames=0)
        with self.assertRaises(SystemExit):
            report.collect(self.runs())

    def test_versions_come_from_the_lock_file(self):
        self.assertEqual(report.locked(LOCK, 'flutter_bloc'), '9.1.4')
        with self.assertRaises(SystemExit):
            report.locked(LOCK, 'missing')

    def test_the_page_names_versions_limits_and_the_run(self):
        self.write(self.TIMES)
        page = report.page({
            'date': '2026-12-31', 'commit': 'abc1234def', 'machine': 'CPU X',
            'flutter': '3.50.4', 'run_url': 'https://example.com/run/1',
            'repository': 'me/fork', 'run_count': 3,
            'versions': {'orvo': '1.13.0', 'flutter_riverpod': '3.5.0',
                         'flutter_bloc': '9.1.4'},
            'results': report.collect(self.runs())})
        for text in ['9.1.4', '3.5.0', '1.13.0', 'CPU X', 'abc1234',
                     'https://example.com/run/1', 'github.com/me/fork',
                     "written by orvo's author", 'not a phone']:
            self.assertIn(text, page)


if __name__ == '__main__':
    unittest.main()
