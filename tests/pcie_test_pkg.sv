// -----------------------------------------------------------------------------
// pcie_test_pkg.sv  --  all tests
// -----------------------------------------------------------------------------
package pcie_test_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import pcie_tb_pkg::*;

  `include "pcie_m0_codec_test.svh"     // M0: DUT-independent self-check
  `include "pcie_base_test.svh"
  `include "pcie_link_tests.svh"        // M1: link bring-up
endpackage
