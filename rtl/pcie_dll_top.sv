// -----------------------------------------------------------------------------
// pcie_dll_top.sv  --  PCIe Gen5 Data Link Layer (DUT)
//
// STATUS: interface definition only (M0). Implementation lands in M1-M4.
// See docs/architecture.md for interface timing and conventions.
//
// Conventions:
//   * 1 clk = 1 Symbol Time. PHY side is a byte stream (x1 link abstraction),
//     so spec timer limits (in Symbol Times) map 1:1 to clock cycles.
//   * TL side is DW-wide. Byte 0 of a TLP DW is data[31:24] (matches the
//     "+0 +1 +2 +3" left-to-right layout used in spec figures).
//   * 128b/130b encoding, framing tokens, LTSSM are NOT modelled; the TB's PHY
//     BFM stands in for the Physical Layer.
// -----------------------------------------------------------------------------
module pcie_dll_top #(
  // Retry buffer capacity in bytes (Seq# + TLP + LCRC stored per entry)
  parameter int unsigned RETRY_BUF_BYTES   = 8192,
  // Sec 3.6.2.1: Simplified REPLAY_TIMER limit, 24000..31000 Symbol Times
  parameter int unsigned REPLAY_TIMER_LIMIT = 24000,
  // Sec 3.6.3.1, Table 3-9 (>= 8.0 GT/s), x1, Max_Payload_Size 256 B
  parameter int unsigned ACK_LATENCY_LIMIT  = 512,
  // Sec 3.4.2 / 2.6.1: credits this Receiver advertises in InitFC (VC0)
  parameter bit   [1:0]  ADV_HDR_SCALE  = 2'b01,
  parameter bit   [1:0]  ADV_DATA_SCALE = 2'b01,
  parameter bit   [7:0]  ADV_PH   = 8'd32,   parameter bit [11:0] ADV_PD   = 12'd256,
  parameter bit   [7:0]  ADV_NPH  = 8'd32,   parameter bit [11:0] ADV_NPD  = 12'd16,
  parameter bit   [7:0]  ADV_CPLH = 8'd0,    parameter bit [11:0] ADV_CPLD = 12'd0  // 0 = infinite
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
  input  logic [1:0]  tl_rx_credit_class,       // fc_class: 0=P 1=NP 2=Cpl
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

  // TODO(M1): DLCMSM + FC init, TX seq/LCRC, retry buffer, RX checks, Ack/Nak
  // Tie-offs so the stub elaborates.
  assign phy_retrain_req     = 1'b0;
  assign tl_tx_ready         = 1'b0;
  assign tl_rx_valid         = 1'b0;
  assign tl_rx_sop           = 1'b0;
  assign tl_rx_eop           = 1'b0;
  assign tl_rx_data          = '0;
  assign phy_tx_valid        = 1'b0;
  assign phy_tx_sop          = 1'b0;
  assign phy_tx_eop          = 1'b0;
  assign phy_tx_data         = '0;
  assign phy_tx_is_dllp      = 1'b0;
  assign phy_tx_nullify      = 1'b0;
  assign dl_up               = 1'b0;
  assign dl_state            = 2'd0;
  assign err_bad_tlp         = 1'b0;
  assign err_bad_dllp        = 1'b0;
  assign err_replay_timeout  = 1'b0;
  assign err_replay_rollover = 1'b0;
  assign err_dl_protocol     = 1'b0;

endmodule
