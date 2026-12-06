`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// pcie_tl_if.sv  --  Transaction-Layer-side interface of the DUT
// M1: tied idle by tb_top. TL agents that drive/collect TLPs arrive in M2/M3.
// -----------------------------------------------------------------------------
interface pcie_tl_if (input logic clk, input logic rst_n);

  // TL -> DLL
  logic        tx_valid;
  logic        tx_ready;
  logic        tx_sop;
  logic        tx_eop;
  logic [31:0] tx_data;

  // DLL -> TL
  logic        rx_valid;
  logic        rx_sop;
  logic        rx_eop;
  logic [31:0] rx_data;

  // Receive credits released by the TL
  logic        rx_credit_valid;
  logic [1:0]  rx_credit_class;
  logic [11:0] rx_credit_hdr;
  logic [15:0] rx_credit_data;

endinterface
