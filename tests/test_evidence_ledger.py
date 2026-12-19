from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase, mock

from scripts import require_ci_evidence as gate


def complete_log():
    yield from gate.REQUIRED_UNIT_MARKERS
    for rate in (0, 1):
        yield f"PASS tb_css_phy_protocol rate={rate} samples=64"
        for length in (0, 1, 3, 25, 127):
            yield f"PASS tb_css_tx_controller rate={rate} plen={length} chips=64"
            yield f"PASS tb_css_phy_tx_top rate={rate} plen={length} samples=64"
    yield "PASS: complete RTL regression"


class EvidenceLedgerTests(TestCase):
    def validate(self, lines):
        with TemporaryDirectory() as root:
            rtl = Path(root) / "rtl_regression.log"
            lint = Path(root) / "verilator_lint.log"
            rtl.write_text("\n".join(lines) + "\n", encoding="ascii")
            lint.write_text("No warnings from Verilator\n", encoding="ascii")
            with mock.patch.multiple(gate, RTL_LOG=rtl, LINT_LOG=lint):
                return gate.validate_logs()

    def test_exact_actual_output_grammar_passes(self):
        self.assertEqual(self.validate(complete_log()), [])

    def test_length_127_does_not_impersonate_length_1(self):
        lines = list(complete_log())
        for name, counter in (("tb_css_tx_controller", "chips"), ("tb_css_phy_tx_top", "samples")):
            with self.subTest(name=name):
                missing = f"PASS {name} rate=0 plen=1"
                altered = [line for line in lines if line != f"{missing} {counter}=64"]
                self.assertEqual(len(altered), len(lines) - 1)
                self.assertTrue(any(missing in error for error in self.validate(altered)))

    def test_diagnostic_containing_pass_text_is_not_evidence(self):
        expected = "PASS tb_payload_ram"
        lines = [f"diagnostic: expected {line}" if line == expected else line
                 for line in complete_log()]
        self.assertTrue(any(expected in error for error in self.validate(lines)))

    def test_protocol_marker_has_a_real_counter(self):
        expected = "PASS tb_css_phy_protocol rate=1"
        lines = [expected + " samples=unknown" if line.startswith(expected) else line
                 for line in complete_log()]
        self.assertTrue(any(expected in error for error in self.validate(lines)))
