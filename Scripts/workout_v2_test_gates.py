"""Require the frozen V2 test list exactly once; keep the existing CI gates too."""
import argparse
import json
from pathlib import Path
import re
import runpy

ROOT = Path(__file__).resolve().parents[1]


def expected(kind):
    plan = json.loads((ROOT / 'Scripts/workout-v2-test-plan.json').read_text(encoding='utf-8'))
    folders = {'core': 'Tests/PivotCoreTests', 'native': 'IOSTests', 'ui': 'UITests'}
    cases = plan[kind]
    for suite in {row[0] for row in cases}:
        source = (ROOT / folders[kind] / (suite + '.swift')).read_text(encoding='utf-8')
        methods = re.findall(r'func (test\w+)\s*\(', source)
        if methods != [row[1] for row in cases if row[0] == suite] or len(set(methods)) != len(methods):
            raise ValueError('workout_v2_test_source_drift:' + suite)
    return [tuple(row) for row in cases]


def verify(log, kind):
    checks = runpy.run_path(str(ROOT / 'Scripts/document_test_gates.py'))
    count = checks['verify'](log, expected(kind), native=kind != 'core')
    total = json.loads((ROOT / 'Scripts/workout-v2-test-plan.json').read_text(encoding='utf-8'))['core_total']
    if kind == 'core' and not re.search(rf'Executed {total} tests, with 0 failures', log):
        raise ValueError('workout_v2_full_core_total_not_verified')
    if kind == 'native' and not re.search(r'Executed 33 tests, with 0 failures', log):
        raise ValueError('workout_v2_full_native_total_not_verified')
    return count


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('kind', choices=['core', 'native', 'ui'])
    parser.add_argument('log', type=Path)
    args = parser.parse_args()
    print(f'Verified {verify(args.log.read_text(encoding="utf-8"), args.kind)} exact new V2 {args.kind} cases')
