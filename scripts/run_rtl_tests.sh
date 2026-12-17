#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v iverilog >/dev/null 2>&1 || ! command -v vvp >/dev/null 2>&1; then
  echo "BLOCKED: Icarus Verilog (iverilog + vvp) is not installed." >&2
  exit 2
fi
mkdir -p results/sim
RTL=(
  rtl/css_phy_pkg.sv rtl/payload_ram.sv rtl/phr_generator.sv rtl/zero_pad_framer.sv rtl/iq_demux.sv
  rtl/symbol_mapper_1m.sv rtl/symbol_mapper_250k.sv rtl/bit_interleaver.sv rtl/preamble_sfd_rom.sv
  rtl/qpsk_mapper.sv rtl/dqpsk_encoder.sv rtl/chirp_rom.sv rtl/csk_modulator.sv rtl/css_tx_controller.sv rtl/css_phy_tx_top.sv
)
run_tb() {
  local tb=$1; shift
  echo "== $tb =="
  iverilog -g2012 -Wall -s "$tb" -o "results/sim/$tb.vvp" "${RTL[@]}" "tb/$tb.sv" "$@"
  vvp "results/sim/$tb.vvp"
}
run_tb tb_payload_ram
run_tb tb_phr_generator
run_tb tb_zero_pad_framer
run_tb tb_iq_demux
run_tb tb_preamble_sfd_rom
run_tb tb_symbol_mapper_1m
run_tb tb_symbol_mapper_250k
run_tb tb_interleaver
run_tb tb_qpsk_mapper
run_tb tb_dqpsk_encoder
run_tb tb_chirp_rom
run_tb tb_csk_modulator

for rate in 1m 250k; do
  defs=()
  [[ $rate == 250k ]] && defs=(-DRATE250)
  iverilog -g2012 -Wall "${defs[@]}" -s tb_css_tx_controller -o "results/sim/controller_${rate}.vvp" "${RTL[@]}" tb/tb_css_tx_controller.sv
  iverilog -g2012 -Wall "${defs[@]}" -s tb_css_phy_tx_top -o "results/sim/top_${rate}.vvp" "${RTL[@]}" tb/tb_css_phy_tx_top.sv
  iverilog -g2012 -Wall "${defs[@]}" -s tb_css_phy_protocol -o "results/sim/protocol_${rate}.vvp" "${RTL[@]}" tb/tb_css_phy_protocol.sv
  vvp "results/sim/protocol_${rate}.vvp"
  for len in 0 1 3 25 127; do
    vvp "results/sim/controller_${rate}.vvp" "+PLEN=$len" "+PAYLOAD=vectors/full_${rate}_len${len}_payload.hex" "+CHIPS=vectors/full_${rate}_len${len}_chips.txt"
    vvp "results/sim/top_${rate}.vvp" "+PLEN=$len" "+PAYLOAD=vectors/full_${rate}_len${len}_payload.hex" "+SAMPLES=vectors/full_${rate}_len${len}_samples.hex"
  done
  # Non-default clock enables: compare actual output to the same golden
  # samples and require every consecutive sample to be SAMPLE_DIV clocks apart.
  for div in 2 3 5; do
    out="results/sim/top_${rate}_div${div}.vvp"
    iverilog -g2012 -Wall "${defs[@]}" -s tb_css_phy_tx_top \
      -P "tb_css_phy_tx_top.SAMPLE_DIV=$div" -o "$out" "${RTL[@]}" tb/tb_css_phy_tx_top.sv
    for len in 0 3; do
      vvp "$out" "+PLEN=$len" "+PAYLOAD=vectors/full_${rate}_len${len}_payload.hex" \
        "+SAMPLES=vectors/full_${rate}_len${len}_samples.hex"
    done
  done
done

echo "PASS: complete RTL regression"
