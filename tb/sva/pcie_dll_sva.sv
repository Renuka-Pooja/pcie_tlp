`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// pcie_dll_sva.sv
// Port-level assertions, bound to pcie_dll_top in tb_top:
//   bind pcie_dll_top pcie_dll_sva u_sva (.*);
// Port names match the DUT's, so .* connects them.
// Failures are reported through UVM so they count toward the test result.
// -----------------------------------------------------------------------------
module pcie_dll_sva
  import uvm_pkg::*;
(
  input logic        clk,
  input logic        rst_n,
  input logic        phy_link_up,
  input logic        cfg_link_disable,
  input logic        dl_up,
  input logic [1:0]  dl_state,
  input logic        tl_tx_ready,
  input logic        phy_tx_valid,
  input logic        phy_tx_ready,
  input logic        phy_tx_sop,
  input logic        phy_tx_eop,
  input logic [7:0]  phy_tx_data,
  input logic        phy_tx_is_dllp,
  input logic        err_bad_dllp
);
  `include "uvm_macros.svh"

  localparam logic [1:0] INACTIVE = 2'd0, FEATURE = 2'd1, INIT = 2'd2, ACTIVE = 2'd3;

  default clocking cb @(posedge clk); endclocking
  default disable iff (!rst_n);

  // Sec 3.2: only the arcs in Fig 3-2
  a_state_arcs: assert property (
    $changed(dl_state) |->
      ($past(dl_state) == INACTIVE && dl_state inside {FEATURE, INIT}) ||
      ($past(dl_state) == FEATURE  && dl_state inside {INACTIVE, INIT}) ||
      ($past(dl_state) == INIT     && dl_state inside {INACTIVE, ACTIVE}) ||
      ($past(dl_state) == ACTIVE   && dl_state == INACTIVE))
    else `uvm_error("SVA", $sformatf("illegal DLCMSM arc into state %0d", dl_state))

  // Physical LinkUp = 0 forces DL_Inactive (next cycle)
  a_link_down: assert property (!phy_link_up |=> dl_state == INACTIVE)
    else `uvm_error("SVA", "LinkUp=0 but DUT not in DL_Inactive")

  // DL_Up only in DL_Init (FC_INIT2) or DL_Active; always in DL_Active
  a_dlup_state:  assert property (dl_up |-> dl_state inside {INIT, ACTIVE})
    else `uvm_error("SVA", "dl_up=1 outside DL_Init/DL_Active")
  a_active_dlup: assert property (dl_state == ACTIVE |-> dl_up)
    else `uvm_error("SVA", "DL_Active with dl_up=0")

  // TLPs may only be accepted in DL_Active (Sec 3.2.1, 3.3, 3.4.1)
  a_tl_blocked: assert property (tl_tx_ready |-> dl_state == ACTIVE)
    else `uvm_error("SVA", "TL transmit accepted outside DL_Active")

  // PHY transmit stream: hold everything stable while stalled
  a_tx_hold: assert property (
    phy_tx_valid && !phy_tx_ready |=>
      phy_tx_valid && $stable(phy_tx_data) && $stable(phy_tx_sop) &&
      $stable(phy_tx_eop) && $stable(phy_tx_is_dllp))
    else `uvm_error("SVA", "PHY TX changed while stalled (valid && !ready)")

  a_no_x: assert property (!$isunknown({dl_state, dl_up, phy_tx_valid, err_bad_dllp}))
    else `uvm_error("SVA", "X/Z on DUT status outputs")

  // Coverage of the bring-up paths
  c_path_feature: cover property (dl_state == INACTIVE ##1 dl_state == FEATURE ##[1:$] dl_state == ACTIVE);
  c_path_direct:  cover property (dl_state == INACTIVE ##1 dl_state == INIT    ##[1:$] dl_state == ACTIVE);
  c_down_feature: cover property (dl_state == FEATURE ##1 dl_state == INACTIVE);
  c_down_init:    cover property (dl_state == INIT    ##1 dl_state == INACTIVE);
  c_down_active:  cover property (dl_state == ACTIVE  ##1 dl_state == INACTIVE);
  c_bad_dllp:     cover property (err_bad_dllp);
  c_tx_stall:     cover property (phy_tx_valid && !phy_tx_ready);
endmodule
