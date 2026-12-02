// -----------------------------------------------------------------------------
// pcie_tb_pkg.sv  --  PCIe Gen5 DLL verification testbench package
// -----------------------------------------------------------------------------
package pcie_tb_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  `include "pcie_types.svh"
  `include "pcie_crc_ref.svh"
  `include "pcie_tlp_item.svh"
  `include "pcie_dllp_item.svh"

  // M1+: agents, env, scoreboard, coverage are added here.
endpackage
