// -----------------------------------------------------------------------------
// pcie_tb_pkg.sv  --  PCIe Gen5 DLL verification testbench package
// -----------------------------------------------------------------------------
package pcie_tb_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  // Common types, reference models, transactions
  `include "pcie_types.svh"
  `include "pcie_crc_ref.svh"
  `include "pcie_tlp_item.svh"
  `include "pcie_dllp_item.svh"

  // Config
  `include "pcie_env_cfg.svh"

  // Link partner agent (PHY side)
  `include "pcie_lp_pkt.svh"
  `include "pcie_lp_driver.svh"
  `include "pcie_lp_monitor.svh"
  `include "pcie_lp_agent.svh"
  `include "pcie_lp_seqs.svh"

  // Checkers and env
  `include "pcie_dll_checker.svh"
  `include "pcie_env.svh"
endpackage
