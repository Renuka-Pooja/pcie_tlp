`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// pcie_dll_top.sv  --  PCIe Gen5 Data Link Layer (DUT)
//
// STATUS
//   M1 (done):  DLCMSM, Data Link Feature Exchange, VC0 FC init, DLLP TX/RX+CRC
//   M2 (next):  TLP TX: Seq#, LCRC, retry buffer, Ack/Nak, REPLAY_TIMER/NUM
//   M3:         TLP RX: LCRC/Seq# checks, Ack/Nak scheduling
//   M4:         FC credit gate, UpdateFC
//
// Conventions (see docs/architecture.md):
//   * 1 clk = 1 Symbol Time. PHY side is a byte stream (x1 link abstraction),
//     so spec timer limits (in Symbol Times) map 1:1 to clock cycles.
//   * TL side is DW-wide. Byte 0 of a TLP DW is data[31:24].
//   * 128b/130b, framing tokens and the LTSSM are not modelled; the TB's PHY
//     BFM stands in for the Physical Layer.
//   * phy_rx_err is qualified by phy_rx_valid.
// -----------------------------------------------------------------------------
module pcie_dll_top
  import pcie_dll_pkg::*;
#(
  // Retry buffer capacity in bytes (Seq# + TLP + LCRC stored per entry)
  parameter int unsigned RETRY_BUF_BYTES    = 8192,
  // Sec 3.6.2.1: Simplified REPLAY_TIMER limit, 24000..31000 Symbol Times
  parameter int unsigned REPLAY_TIMER_LIMIT = 24000,
  // Sec 3.6.3.1, Table 3-9 (>= 8.0 GT/s), x1, Max_Payload_Size 256 B
  parameter int unsigned ACK_LATENCY_LIMIT  = 512,
  // Idle Symbol Times between repeated Feature / InitFC DLLP sets
  parameter int unsigned RESEND_GAP         = 64,
  // Sec 3.4.2 / 2.6.1: credits this Receiver advertises in InitFC (VC0).
  // Values are the DLLP field values; scales are used only when Scaled FC is active.
  parameter logic [1:0]  ADV_HDR_SCALE  = 2'b01,
  parameter logic [1:0]  ADV_DATA_SCALE = 2'b01,
  parameter logic [7:0]  ADV_PH   = 8'd32,   parameter logic [11:0] ADV_PD   = 12'd256,
  parameter logic [7:0]  ADV_NPH  = 8'd32,   parameter logic [11:0] ADV_NPD  = 12'd16,
  parameter logic [7:0]  ADV_CPLH = 8'd0,    parameter logic [11:0] ADV_CPLD = 12'd0  // 0 = infinite
) (
  input  logic        clk,
  input  logic        rst_n,

  // ---------------- Configuration ----------------
  input  logic        cfg_dl_feature_en,        // Data Link Feature Exchange Enable
  input  logic [22:0] cfg_local_feature_sup,    // bit0 = Scaled Flow Control
  input  logic        cfg_ext_synch,            // Extended Synch (Link Control)
  input  logic        cfg_link_disable,         // software Link Disable

  // ---------------- Physical Layer status ----------------
  input  logic        phy_link_up,              // Physical LinkUp
  input  logic        phy_in_recovery,          // LTSSM in Recovery/Config (timers hold)
  output logic        phy_retrain_req,          // REPLAY_NUM rollover -> retrain

  // ---------------- Transaction Layer -> DLL (TLP transmit) ----------------
  input  logic        tl_tx_valid,
  output logic        tl_tx_ready,
  input  logic        tl_tx_sop,
  input  logic        tl_tx_eop,
  input  logic [31:0] tl_tx_data,

  // ---------------- DLL -> Transaction Layer (TLP receive) ----------------
  output logic        tl_rx_valid,              // no backpressure (Sec 3.6.3)
  output logic        tl_rx_sop,
  output logic        tl_rx_eop,
  output logic [31:0] tl_rx_data,

  // Receive buffer credits released by the TL (DLL sends UpdateFC)
  input  logic        tl_rx_credit_valid,
  input  logic [1:0]  tl_rx_credit_class,       // 0=P 1=NP 2=Cpl
  input  logic [11:0] tl_rx_credit_hdr,
  input  logic [15:0] tl_rx_credit_data,

  // ---------------- DLL -> PHY (transmit symbol stream) ----------------
  output logic        phy_tx_valid,
  input  logic        phy_tx_ready,
  output logic        phy_tx_sop,
  output logic        phy_tx_eop,
  output logic [7:0]  phy_tx_data,
  output logic        phy_tx_is_dllp,           // qualifies the packet at sop
  output logic        phy_tx_nullify,           // at eop: send as nullified (EDB)

  // ---------------- PHY -> DLL (receive symbol stream) ----------------
  input  logic        phy_rx_valid,
  input  logic        phy_rx_sop,
  input  logic        phy_rx_eop,
  input  logic [7:0]  phy_rx_data,
  input  logic        phy_rx_is_dllp,
  input  logic        phy_rx_err,               // Receiver Error during this packet
  input  logic        phy_rx_nullified,         // at eop: packet ended with EDB

  // ---------------- Status / error reporting (1-clk pulses) ----------------
  output logic        dl_up,
  output logic [1:0]  dl_state,                 // 0 Inactive,1 Feature,2 Init,3 Active
  output logic        err_bad_tlp,
  output logic        err_bad_dllp,
  output logic        err_replay_timeout,
  output logic        err_replay_rollover,
  output logic        err_dl_protocol
);

  // ---------------- Internal wiring ----------------
  dl_state_e   state;
  logic        rx_dllp_valid;
  logic [31:0] rx_dllp_data;
  logic        dllp_req_valid, dllp_req_ready;
  logic [31:0] dllp_req_data;
  logic        scaled_fc_active;
  logic [7:0]  rmt_hdr_fc    [3];
  logic [11:0] rmt_data_fc   [3];
  logic [1:0]  rmt_hdr_scale [3];
  logic [1:0]  rmt_data_scale[3];

  // ---------------- DLLP receive ----------------
  pcie_dll_dllp_rx u_dllp_rx (
    .clk, .rst_n,
    .enable        (state != DL_INACTIVE),   // DL_Inactive: do not accept DLLPs
    .phy_rx_valid, .phy_rx_sop, .phy_rx_eop, .phy_rx_data,
    .phy_rx_is_dllp, .phy_rx_err,
    .dllp_valid    (rx_dllp_valid),
    .dllp_data     (rx_dllp_data),
    .bad_dllp      (err_bad_dllp)
  );

  // ---------------- DLCMSM / Feature Exchange / FC init ----------------
  pcie_dll_ctrl #(
    .RESEND_GAP    (RESEND_GAP),
    .ADV_HDR_SCALE (ADV_HDR_SCALE), .ADV_DATA_SCALE(ADV_DATA_SCALE),
    .ADV_PH (ADV_PH),  .ADV_PD (ADV_PD),
    .ADV_NPH(ADV_NPH), .ADV_NPD(ADV_NPD),
    .ADV_CPLH(ADV_CPLH), .ADV_CPLD(ADV_CPLD)
  ) u_ctrl (
    .clk, .rst_n,
    .cfg_dl_feature_en, .cfg_local_feature_sup, .cfg_link_disable, .phy_link_up,
    .rx_dllp_valid, .rx_dllp_data,
    .rx_tlp_good      (1'b0),                // TODO(M3): from the TLP RX path
    .tx_req_valid     (dllp_req_valid),
    .tx_req_data      (dllp_req_data),
    .tx_req_ready     (dllp_req_ready),
    .dl_state         (state),
    .dl_up,
    .scaled_fc_active,
    .rmt_hdr_fc, .rmt_data_fc, .rmt_hdr_scale, .rmt_data_scale
  );

  // ---------------- DLLP transmit (M2: arbiter with TLPs goes here) -------
  pcie_dll_dllp_tx u_dllp_tx (
    .clk, .rst_n,
    .req_valid (dllp_req_valid),
    .req_data  (dllp_req_data),
    .req_ready (dllp_req_ready),
    .phy_tx_valid, .phy_tx_ready, .phy_tx_sop, .phy_tx_eop,
    .phy_tx_data, .phy_tx_is_dllp
  );

  assign dl_state       = state;
  assign phy_tx_nullify = 1'b0;

  // ---------------- Not yet implemented (M2-M4) ----------------
  assign phy_retrain_req     = 1'b0;
  assign tl_tx_ready         = 1'b0;   // TLPs blocked until the TX path exists
  assign tl_rx_valid         = 1'b0;
  assign tl_rx_sop           = 1'b0;
  assign tl_rx_eop           = 1'b0;
  assign tl_rx_data          = '0;
  assign err_bad_tlp         = 1'b0;
  assign err_replay_timeout  = 1'b0;
  assign err_replay_rollover = 1'b0;
  assign err_dl_protocol     = 1'b0;

endmodule
