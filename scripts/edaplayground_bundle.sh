#!/usr/bin/env bash
# Flattens the project into build/edaplayground/ for upload to edaplayground.com
#   - testbench.sv : top-level that `includes everything (paste into the left pane)
#   - design.sv    : the DUT (paste into the right pane)
#   - every other file: add with the "+" button as extra files
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/edaplayground"
rm -rf "$OUT" && mkdir -p "$OUT"

cp "$ROOT"/tb/pkg/*.sv* "$ROOT"/tb/seq_items/*.svh "$ROOT"/tests/*.sv* "$ROOT"/tb/top/tb_top.sv "$OUT"/
cp "$ROOT"/sim/vectors/crc_vectors.txt "$OUT"/
cp "$ROOT"/rtl/pcie_dll_top.sv "$OUT"/design.sv

cat > "$OUT/testbench.sv" <<'EOF'
// EDA Playground top file. Settings:
//   Testbench + Design: SystemVerilog/Verilog
//   UVM / OVM:          UVM 1.2
//   Tools & Simulators: Synopsys VCS (or Aldec Riviera-PRO / Cadence Xcelium)
//   Run options:        +UVM_TESTNAME=pcie_m0_codec_test +VECTORS=crc_vectors.txt
`include "pcie_tb_pkg.sv"
`include "pcie_test_pkg.sv"
`include "tb_top.sv"
EOF

echo "Bundle ready in $OUT:"
ls -1 "$OUT"
