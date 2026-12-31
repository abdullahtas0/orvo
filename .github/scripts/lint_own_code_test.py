import unittest

from lint_own_code import CANARY_RULE, problems

CANARY = '/r/lib/lint_canary.dart'


def line(rule, file):
    return f'WARNING|STATIC_WARNING|{rule}|{file}|9|5|3|A message | with a bar.'


class ProblemsTest(unittest.TestCase):
    def test_only_the_canary_is_fine(self):
        self.assertEqual(problems(line(CANARY_RULE, CANARY), [CANARY]), [])

    def test_a_silent_plugin_fails(self):
        self.assertIn('did not run', problems('', [CANARY])[0])

    def test_another_report_on_the_canary_does_not_prove_the_plugin(self):
        self.assertEqual(
            len(problems(line('UNUSED_IMPORT', CANARY), [CANARY])), 1)

    def test_a_killed_analyzer_fails_even_after_the_canary(self):
        for code in (-9, 255):
            self.assertEqual(
                problems(line(CANARY_RULE, CANARY), [CANARY], code),
                [f'dart analyze ended with exit code {code}'])

    def test_real_code_is_reported(self):
        output = '\n'.join([line(CANARY_RULE, CANARY),
                            line('ORVO_ASYNC_DATA_ONLY_SWITCH', '/r/lib/a.dart')])
        self.assertEqual(problems(output, [CANARY]), [
            '/r/lib/a.dart:9: orvo_async_data_only_switch: '
            'A message | with a bar.'])


if __name__ == '__main__':
    unittest.main()
