"""Synthetic logs test the verifier only, never evidence of Swift/iOS success."""
import unittest
from workout_v2_test_gates import expected, verify


class WorkoutV2GateTests(unittest.TestCase):
    def log(self, kind):
        return '\n'.join(f"Test Case '-[{suite} {method}]' passed (0.001 seconds)." for suite, method in expected(kind)) + (
            '\nExecuted 1190 tests, with 0 failures\n' if kind == 'core' else
            '\nExecuted 33 tests, with 0 failures\n** TEST SUCCEEDED **\n' if kind == 'native' else '\n** TEST SUCCEEDED **\n')

    def test_accepts_complete_exact_synthetic_lists(self):
        for kind, count in [('core', 81), ('native', 5), ('ui', 8)]:
            self.assertEqual(verify(self.log(kind), kind), count)

    def test_rejects_missing_renamed_duplicate_failed_and_skipped(self):
        for kind in ['core', 'native', 'ui']:
            log = self.log(kind)
            first = log.splitlines()[0]
            for changed in [log.replace(first, ''), log.replace(first, first.replace('test', 'renamed', 1)),
                            log + first, log.replace(' passed ', ' failed ', 1), log.replace(' passed ', ' skipped ', 1)]:
                with self.assertRaises(ValueError): verify(changed, kind)

    def test_rejects_missing_full_total_or_native_success(self):
        with self.assertRaises(ValueError): verify(self.log('core').replace('Executed 1190', 'Executed 1089'), 'core')
        with self.assertRaises(ValueError): verify(self.log('native').replace('** TEST SUCCEEDED **', ''), 'native')
        with self.assertRaises(ValueError): verify(self.log('native').replace('Executed 33', 'Executed 31'), 'native')


if __name__ == '__main__':
    unittest.main()
