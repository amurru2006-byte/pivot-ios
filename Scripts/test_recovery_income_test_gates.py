"""Synthetic verifier fixtures, not Swift/iOS execution evidence."""
import unittest
from recovery_income_test_gates import expected,verify

class RecoveryIncomeGateTests(unittest.TestCase):
    def log(self,kind):
        return '\n'.join(f"Test Case '-[{s} {m}]' passed (0.001 seconds)." for s,m in expected(kind))+ ('\nExecuted 1162 tests, with 0 failures' if kind=='core' else '\n** TEST SUCCEEDED **')
    def test_exact_cases(self):
        self.assertEqual(verify(self.log('core'),'core'),20)
        self.assertEqual(verify(self.log('ui'),'ui','finance'),3)
        self.assertEqual(verify(self.log('ui'),'ui','workout'),1)
    def test_missing_duplicated_failed_and_skipped_rejected(self):
        log=self.log('core');first=log.splitlines()[0]
        for bad in [log.replace(first,''),log+first,log.replace(' passed ',' failed ',1),log.replace(' passed ',' skipped ',1)]:
            with self.assertRaises(ValueError):verify(bad,'core')
    def test_old_total_rejected(self):
        with self.assertRaises(ValueError):verify(self.log('core').replace('1162','1127'),'core')
