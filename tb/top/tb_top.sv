// -----------------------------------------------------------------------------
// tb_top.sv
// M0: no DUT yet -- only runs DUT-independent tests (pcie_m0_codec_test).
// M1: instantiate pcie_dll_top + interfaces, publish vifs via uvm_config_db.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_top;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import pcie_test_pkg::*;

  // 1 clock = 1 Symbol Time (x1 link, 8-bit PHY datapath -- see docs/architecture.md)
  logic clk = 0;
  always #0.125 clk = ~clk;   // 4 GHz -> 0.25 ns Symbol Time at 32.0 GT/s (cosmetic only)

  initial begin
    run_test("pcie_m0_codec_test");
  end
endmodule
