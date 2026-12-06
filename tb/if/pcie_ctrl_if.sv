`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// pcie_ctrl_if.sv  --  DUT configuration inputs and status/error outputs
// -----------------------------------------------------------------------------
interface pcie_ctrl_if (input logic clk, input logic rst_n);

  // Configuration (driven by the test; change only while the link is down)
  logic        cfg_dl_feature_en;
  logic [22:0] cfg_local_feature_sup;
  logic        cfg_ext_synch;
  logic        cfg_link_disable;

  // Status
  logic        dl_up;
  logic [1:0]  dl_state;
  logic        err_bad_tlp;
  logic        err_bad_dllp;
  logic        err_replay_timeout;
  logic        err_replay_rollover;
  logic        err_dl_protocol;

  clocking mon_cb @(posedge clk);
    default input #1step;
    input cfg_dl_feature_en, cfg_local_feature_sup, cfg_ext_synch, cfg_link_disable;
    input dl_up, dl_state, err_bad_tlp, err_bad_dllp, err_replay_timeout,
          err_replay_rollover, err_dl_protocol;
  endclocking

endinterface
