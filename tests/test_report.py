from pathlib import Path
import unittest
from scripts.report import parse, evaluate

ROOT = Path(__file__).resolve().parents[1]
LOG = (ROOT / "reference/logs/u85-128.log").read_text()


class TestLog(unittest.TestCase):
    def test_reference(self):
        rows, counters = evaluate(ROOT / "reference", True)
        self.assertEqual([r["FVP_PMU_cycles"] for r in rows], [5834679,3546257,2269162])
        self.assertEqual(counters[128]["er"], 446258)

    def test_reject_bad_inputs(self):
        for old, new in [("Program complete, exiting.", "terminated"),
                         ("num_macs:128", "num_macs:512"),
                         ("ETHOSU_PMU_NPU_IDLE", "UNKNOWN"),
                         ("3470960","1234567"),
                         ("NPU delegations: 1", "NPU delegations: 0"),
                         ("Output[0][23]", "Output[0][24]"),
                         ("5834679 (", "0 (")]:
            with self.subTest(old=old):
                self.assertIn(old, LOG)
                with self.assertRaises(ValueError):
                    parse(LOG.replace(old,new),128,3470960)

    def test_duplicate_run(self):
        with self.assertRaises(ValueError):
            parse(LOG + LOG, 128, 3470960)
