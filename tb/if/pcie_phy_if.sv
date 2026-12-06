`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// pcie_phy_if.sv
// Physical-Layer-side interface of the DUT. The TB's link partner sits here.
//   tx_* : DUT -> link partner     rx_* : link partner -> DUT
// `cyc` counts clock cycles; monitors stamp packets with it so the checker can
// line events up with DUT state cycle by cycle.
// -----------------------------------------------------------------------------
interface pcie_phy_if (input logic clk, input logic rst_n);

  // DUT -> partner
  logic        tx_valid;
  logic        tx_ready;
  logic        tx_sop;
  logic        tx_eop;
  logic [7:0]  tx_data;
  logic        tx_is_dllp;
  logic        tx_nullify;

  // partner -> DUT
  logic        rx_valid;
  logic        rx_sop;
  logic        rx_eop;
  logic [7:0]  rx_data;
  logic        rx_is_dllp;
  logic        rx_err;
  logic        rx_nullified;

  // PHY status
  logic        link_up;
  logic        in_recovery;
  logic        retrain_req;

  longint unsigned cyc;
  always @(posedge clk or negedge rst_n)
    if (!rst_n) cyc <= 0;
    else        cyc <= cyc + 1;

  // Driver: drives what the partner sends, and the backpressure toward the DUT
  clocking drv_cb @(posedge clk);
    default input #1step output #0;
    output rx_valid, rx_sop, rx_eop, rx_data, rx_is_dllp, rx_err, rx_nullified;
    output tx_ready;
    input  tx_valid;
  endclocking

  // Monitor: samples everything
  clocking mon_cb @(posedge clk);
    default input #1step;
    input tx_valid, tx_ready, tx_sop, tx_eop, tx_data, tx_is_dllp, tx_nullify;
    input rx_valid, rx_sop, rx_eop, rx_data, rx_is_dllp, rx_err, rx_nullified;
    input link_up, in_recovery, retrain_req, cyc;
  endclocking

  modport drv (clocking drv_cb, input rst_n, output link_up, output in_recovery);
  modport mon (clocking mon_cb, input rst_n);

endinterface
