"""Tests of ios_e2e.py, with small processes instead of a simulator."""
import contextlib
import io
import os
import signal
import subprocess
import sys
import time
import unittest
from unittest import mock

import ios_e2e


class Quiet(unittest.TestCase):
    def setUp(self):
        out = contextlib.redirect_stdout(io.StringIO())
        out.__enter__()
        self.addCleanup(out.__exit__, None, None, None)


class Run(Quiet):
    def test_returns_the_exit_code(self):
        self.assertEqual(ios_e2e.run(['sh', '-c', 'exit 3'], 10), 3)

    def test_a_hang_is_stopped_with_its_children(self):
        # The pipe closes only when every process holding it has ended.
        read, write = os.pipe()
        os.set_inheritable(write, True)
        real = subprocess.Popen
        with mock.patch.object(ios_e2e.subprocess, 'Popen',
                               lambda *a, **k: real(*a, pass_fds=[write], **k)
                               if k.get('start_new_session') else real(*a, **k)):
            result = ios_e2e.run(['sh', '-c', 'sleep 60 & sleep 60'], 0.3)
        os.close(write)
        self.assertIsNone(result)
        started = time.monotonic()
        self.assertEqual(os.read(read, 1), b'')
        self.assertLess(time.monotonic() - started, 10)
        os.close(read)

    def test_a_process_that_ignores_sigterm_is_killed(self):
        process = subprocess.Popen(
            [sys.executable, '-c',
             'import signal, time; signal.signal(signal.SIGTERM, '
             'signal.SIG_IGN); print(1, flush=True); time.sleep(60)'],
            start_new_session=True, stdout=subprocess.PIPE)
        process.stdout.readline()
        ios_e2e.stop_group(process)
        process.stdout.close()
        self.assertEqual(process.returncode, -signal.SIGKILL)

    def test_a_group_that_is_already_gone(self):
        for error in (ProcessLookupError, PermissionError):
            process = mock.Mock(pid=1)
            with mock.patch.object(ios_e2e.os, 'killpg', side_effect=error):
                ios_e2e.stop_group(process)
            process.wait.assert_called_once_with()


class Attempts(Quiet):
    def exit_of(self, *results):
        """main()'s exit, and the commands it ran, given their results."""
        commands, results = [], list(results)

        def run(command, limit, cwd=None):
            commands.append(command[2] if command[0] == 'xcrun' else 'test')
            return results.pop(0)
        with mock.patch.object(ios_e2e, 'run', run), \
                mock.patch.object(ios_e2e, 'find_iphone', lambda: 'udid'), \
                mock.patch.object(sys, 'argv', ['ios_e2e.py', 'app']), \
                self.assertRaises(SystemExit) as caught:
            ios_e2e.main()
        return caught.exception.code, commands

    def test_a_result_is_final(self):
        for code in (0, 1):
            self.assertEqual(self.exit_of(0, code),
                             (code, ['bootstatus', 'test']))

    def test_a_hang_is_retried_on_an_erased_simulator(self):
        self.assertEqual(
            self.exit_of(0, None, 1, 0, 0, 0),
            (0, ['bootstatus', 'test', 'shutdown', 'erase', 'bootstatus',
                 'test']))

    def test_no_retry_without_an_erase(self):
        for failed in (1, None):
            code, commands = self.exit_of(0, None, 0, failed)
            self.assertIn('could not be erased', code)
            self.assertEqual(commands[-1], 'erase')

    def test_two_hangs_fail(self):
        code, _ = self.exit_of(0, None, 0, 0, 0, None)
        self.assertIn('hung in every attempt', code)


if __name__ == '__main__':
    unittest.main()
