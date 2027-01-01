import contextlib
import io
import json
import pathlib
import stat
import subprocess
import sys
import tempfile
import time
import types
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import phone  # noqa: E402


class ClockTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.run_dir = pathlib.Path(folder.name) / 'run-01'
        self.run_dir.mkdir()

    def write(self, name, value):
        (self.run_dir / name).write_text(
            value if isinstance(value, str) else json.dumps(value))

    def test_speeds_are_matched_to_the_frames_drawn_then(self):
        # 40 frames, 10 ms apart, from second 100; the clock goes up at 100.2.
        self.write('starts_all_orvo.json',
                   [100_000_000 + i * 10_000 for i in range(40)])
        self.write('builds_all_orvo.json', [12_000] * 20 + [8_000] * 20)
        self.write('clock.txt', '99.9 500000 9000000\n100.05 500000 1000000\n'
                                '100.15 500000 1400000\n100.25 500000 2800000\n'
                                '100.3 5000')
        self.assertEqual(phone.clock_blocks(self.run_dir),
                         {'all_orvo': [(12.0, 1200), (8.0, 2800)]})
        self.assertIn('12.0 @ 1200, 8.0 @ 2800',
                      phone.clock_report([self.run_dir]))

    def test_the_last_build_of_a_block_belongs_to_it(self):
        self.write('starts_all_orvo.json',
                   [100_000_000 + i * 10_000 for i in range(20)])
        self.write('builds_all_orvo.json', [8_000] * 20)
        # During the last build, and after it.
        self.write('clock.txt', '100.195 1000000\n100.199 3000000\n101.0 1\n')
        self.assertEqual(phone.clock_blocks(self.run_dir),
                         {'all_orvo': [(8.0, 1000)]})

    def test_a_block_without_a_sample_says_so(self):
        self.write('starts_all_orvo.json', [1_000_000] * 20)
        self.write('builds_all_orvo.json', [1_000] * 20)
        self.write('clock.txt', '50.0 1000000\n51.0 1000000\n')
        self.assertIn('1.0 @ ?', phone.clock_report([self.run_dir]))

    def test_no_speeds_is_an_error(self):
        for text in ('', 'sh: permission denied\n', '1.0\n1.1\n'):
            with self.assertRaises((SystemExit, ValueError)):
                phone.clock_samples(text)

    def adb(self, script):
        file = self.run_dir / 'adb'
        file.write_text('#!/bin/sh\n' + script)
        file.chmod(file.stat().st_mode | stat.S_IXUSR)
        return types.SimpleNamespace(adb=str(file), serial='x')

    def test_recording_stops_with_the_measurement(self):
        clock = self.run_dir / 'clock.txt'
        with phone.recorded_clock(
                self.adb('while :; do echo 1.0 1000; sleep 0.02; done'), clock):
            deadline = time.monotonic() + 10
            while not clock.stat().st_size and time.monotonic() < deadline:
                time.sleep(0.02)
        size = clock.stat().st_size
        self.assertGreater(size, 0)
        time.sleep(0.1)
        self.assertEqual(clock.stat().st_size, size)

    def test_recording_that_ends_early_is_an_error(self):
        with self.assertRaises(SystemExit):
            with phone.recorded_clock(self.adb('exit 1'),
                                      self.run_dir / 'clock.txt'):
                time.sleep(2)


class ResumeTest(unittest.TestCase):
    def test_finished_runs_are_kept_and_one_cut_off_is_removed(self):
        with tempfile.TemporaryDirectory() as folder:
            folder = pathlib.Path(folder)
            for name in ('run-01', 'run-02', 'run-10'):
                (folder / name).mkdir()
                (folder / name / 'clock.txt').write_text('')
            for name in ('run-01', 'run-10'):
                (folder / name / 'temperature.txt').write_text('28.0')
            self.assertEqual(phone.finished_runs(folder), {1, 10})
            self.assertEqual(sorted(f.name for f in folder.iterdir()),
                             ['run-01', 'run-10'])
            self.assertEqual(phone.finished_runs(folder / 'none'), set())

    def test_finished_runs_of_another_session_are_not_mixed(self):
        with tempfile.TemporaryDirectory() as folder:
            out = pathlib.Path(folder)
            a = {'commit': 'a', 'flutter': '3', 'clock': False}
            phone.check_session(out, {**a, 'commit': 'none finished yet'})
            phone.check_session(out, a)
            (out / 'runs' / 'run-01').mkdir(parents=True)
            (out / 'runs' / 'run-01' / 'temperature.txt').write_text('28.0')
            phone.check_session(out, a)
            for other in ({**a, 'commit': 'b'}, {**a, 'clock': True}):
                with self.assertRaises(SystemExit):
                    phone.check_session(out, other)
            (out / 'session.json').unlink()
            with self.assertRaises(SystemExit):
                phone.check_session(out, a)

    def test_the_setting_of_the_phone_survives_a_lost_connection(self):
        class Fake:
            adb, serial, value, connected = 'true', 'x', '0', True

            def shell(self, *command):
                if not self.connected:
                    raise subprocess.CalledProcessError(1, command, stderr='gone')
                if command[:2] == ('settings', 'put'):
                    self.value = command[-1]
                return self.value if command[0] == 'settings' else ''

        with tempfile.TemporaryDirectory() as folder, \
                contextlib.redirect_stderr(io.StringIO()):
            saved = pathlib.Path(folder) / 'stay_on.txt'
            fake = Fake()
            phone.stay_on_setting(fake, saved)
            fake.value = '7'  # svc power stayon true
            fake.connected = False
            phone.restore(fake, saved)
            fake.connected = True
            self.assertEqual(phone.stay_on_setting(fake, saved), '0')
            phone.restore(fake, saved)
            self.assertEqual(fake.value, '0')
            self.assertFalse(saved.exists())


if __name__ == '__main__':
    unittest.main()
