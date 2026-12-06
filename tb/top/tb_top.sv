// -----------------------------------------------------------------------------
// tb_top.sv
// DUT + interfaces + SVA bind. Test chosen with +UVM_TESTNAME.
// 1 clock = 1 Symbol Time (x1 link abstraction, see docs/architecture.md).
// The clock period is 1 ns so cycle counts are easy to read in logs/waves;
// real Gen5 Symbol Time is ~0.25 ns, which doesn't matter for function.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_top;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import pcie_tb_pkg::*;
  import pcie_test_pkg::*;

  logic clk = 0;
  logic rst_n;
  always #0.5 clk = ~clk;

  initial begin
    rst_n = 0;
    repeat (10) @(posedge clk);
    rst_n <= 1;
  end

  pcie_phy_if  phy_if  (clk, rst_n);
  pcie_ctrl_if ctrl_if (clk, rst_n);
  pcie_tl_if   tl_if   (clk, rst_n);

  // TL side idle until the TL agents exist (M2/M3)
  assign tl_if.tx_valid        = 1'b0;
  assign tl_if.tx_sop          = 1'b0;
  assign tl_if.tx_eop          = 1'b0;
  assign tl_if.tx_data         = '0;
  assign tl_if.rx_credit_valid = 1'b0;
  assign tl_if.rx_credit_class = '0;
  assign tl_if.rx_credit_hdr   = '0;
  assign tl_if.rx_credit_data  = '0;

  pcie_dll_top #(
    .RESEND_GAP     (DUT_RESEND_GAP),
    .ADV_HDR_SCALE  (DUT_ADV_HDR_SCALE),
    .ADV_DATA_SCALE (DUT_ADV_DATA_SCALE),
    .ADV_PH  (DUT_ADV_PH),   .ADV_PD  (DUT_ADV_PD),
    .ADV_NPH (DUT_ADV_NPH),  .ADV_NPD (DUT_ADV_NPD),
    .ADV_CPLH(DUT_ADV_CPLH), .ADV_CPLD(DUT_ADV_CPLD)
  ) dut (
    .clk, .rst_n,
    .cfg_dl_feature_en     (ctrl_if.cfg_dl_feature_en),
    .cfg_local_feature_sup (ctrl_if.cfg_local_feature_sup),
    .cfg_ext_synch         (ctrl_if.cfg_ext_synch),
    .cfg_link_disable      (ctrl_if.cfg_link_disable),

    .phy_link_up           (phy_if.link_up),
    .phy_in_recovery       (phy_if.in_recovery),
    .phy_retrain_req       (phy_if.retrain_req),

    .tl_tx_valid           (tl_if.tx_valid),
    .tl_tx_ready           (tl_if.tx_ready),
    .tl_tx_sop             (tl_if.tx_sop),
    .tl_tx_eop             (tl_if.tx_eop),
    .tl_tx_data            (tl_if.tx_data),
    .tl_rx_valid           (tl_if.rx_valid),
    .tl_rx_sop             (tl_if.rx_sop),
    .tl_rx_eop             (tl_if.rx_eop),
    .tl_rx_data            (tl_if.rx_data),
    .tl_rx_credit_valid    (tl_if.rx_credit_valid),
    .tl_rx_credit_class    (tl_if.rx_credit_class),
    .tl_rx_credit_hdr      (tl_if.rx_credit_hdr),
    .tl_rx_credit_data     (tl_if.rx_credit_data),

    .phy_tx_valid          (phy_if.tx_valid),
    .phy_tx_ready          (phy_if.tx_ready),
    .phy_tx_sop            (phy_if.tx_sop),
    .phy_tx_eop            (phy_if.tx_eop),
    .phy_tx_data           (phy_if.tx_data),
    .phy_tx_is_dllp        (phy_if.tx_is_dllp),
    .phy_tx_nullify        (phy_if.tx_nullify),

    .phy_rx_valid          (phy_if.rx_valid),
    .phy_rx_sop            (phy_if.rx_sop),
    .phy_rx_eop            (phy_if.rx_eop),
    .phy_rx_data           (phy_if.rx_data),
    .phy_rx_is_dllp        (phy_if.rx_is_dllp),
    .phy_rx_err            (phy_if.rx_err),
    .phy_rx_nullified      (phy_if.rx_nullified),

    .dl_up                 (ctrl_if.dl_up),
    .dl_state              (ctrl_if.dl_state),
    .err_bad_tlp           (ctrl_if.err_bad_tlp),
    .err_bad_dllp          (ctrl_if.err_bad_dllp),
    .err_replay_timeout    (ctrl_if.err_replay_timeout),
    .err_replay_rollover   (ctrl_if.err_replay_rollover),
    .err_dl_protocol       (ctrl_if.err_dl_protocol)
  );

  bind pcie_dll_top pcie_dll_sva u_sva (.*);

  initial begin
    uvm_config_db#(virtual pcie_phy_if)::set(null, "uvm_test_top", "phy_vif", phy_if);
    uvm_config_db#(virtual pcie_ctrl_if)::set(null, "uvm_test_top", "ctrl_vif", ctrl_if);
    run_test("pcie_link_up_test");
  end

  // Waves: +WAVES dumps a VCD (EDA Playground: tick "Open EPWave after run")
  initial begin
    if ($test$plusargs("WAVES")) begin
      $dumpfile("dump.vcd");
      $dumpvars(0, tb_top);
    end
  end
endmodule
