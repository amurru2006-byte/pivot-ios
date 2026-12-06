"""Require every new recovery/income case exactly once, in addition to old gates."""
import argparse
import json
from pathlib import Path
import re
import runpy

ROOT = Path(__file__).resolve().parents[1]

def expected(kind, shard=None):
    plan=json.loads((ROOT/'Scripts/recovery-income-test-plan.json').read_text(encoding='utf-8'))
    if kind=='core':
        cases=[]
        for suite in ['IncomeSettlementTests','TrainingEffortTimingTests']:
            methods=re.findall(r'func (test\w+)\(', (ROOT/'Tests/PivotCoreTests'/f'{suite}.swift').read_text(encoding='utf-8'))
            if methods!=plan[suite] or len(set(methods))!=len(methods):raise ValueError('recovery_income_source_drift')
            cases.extend((suite,m) for m in methods)
        return cases
    methods=re.findall(r'func (test\w+)\(', (ROOT/'UITests/RecoveryIncomeInteractionTests.swift').read_text(encoding='utf-8'))
    if methods!=plan['ui']:raise ValueError('recovery_income_ui_source_drift')
    return [('RecoveryIncomeInteractionTests',m) for m in methods if shard is None or ('Widget' in m)==(shard=='workout') and shard in ['finance','workout']]

def verify(log, kind, shard=None):
    cases=expected(kind,shard)
    count=runpy.run_path(str(ROOT/'Scripts/document_test_gates.py'))['verify'](log,cases,native=kind=='ui')
    total=json.loads((ROOT/'Scripts/workout-v2-test-plan.json').read_text(encoding='utf-8'))['core_total']
    if kind=='core' and not re.search(rf'Executed {total} tests, with 0 failures',log):raise ValueError('recovery_income_core_total')
    return count

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('kind',choices=['core','ui']);p.add_argument('log',type=Path);p.add_argument('--shard');a=p.parse_args()
    print('Verified',verify(a.log.read_text(encoding='utf-8'),a.kind,a.shard),'exact new recovery/income cases')
