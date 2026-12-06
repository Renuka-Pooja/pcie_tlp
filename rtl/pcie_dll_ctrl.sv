`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// pcie_dll_ctrl.sv
// Data Link Control and Management State Machine (Sec 3.2) with
//   * Data Link Feature Exchange   (Sec 3.3)
//   * VC0 Flow Control init        (Sec 3.4.1)  FC_INIT1 -> FC_INIT2
//   * Scaled Flow Control select   (Sec 3.4.2)
//
// Injectable bugs (for proving the testbench catches them):
//   BUG_FEATURE_ACK   Feature Ack bit always 0
//   BUG_FC_ORDER      InitFC sent in order P, Cpl, NP
//   BUG_FI1_EARLY     FC_INIT1 -> FC_INIT2 without the Cpl values recorded
//   BUG_DLUP_EARLY    DL_Up reported during FC_INIT1
//   BUG_NO_CLEAR      remote feature info not cleared in DL_Inactive
// -----------------------------------------------------------------------------
module pcie_dll_ctrl
  import pcie_dll_pkg::*;
#(
  parameter int unsigned RESEND_GAP     = 64,     // idle Symbol Times between DLLP sets
  parameter logic [1:0]  ADV_HDR_SCALE  = 2'b01,
  parameter logic [1:0]  ADV_DATA_SCALE = 2'b01,
  parameter logic [7:0]  ADV_PH   = 8'd32,  parameter logic [11:0] ADV_PD   = 12'd256,
  parameter logic [7:0]  ADV_NPH  = 8'd32,  parameter logic [11:0] ADV_NPD  = 12'd16,
  parameter logic [7:0]  ADV_CPLH = 8'd0,   parameter logic [11:0] ADV_CPLD = 12'd0
) (
  input  logic        clk,
  input  logic        rst_n,

  input  logic        cfg_dl_feature_en,
  input  logic [22:0] cfg_local_feature_sup,
  input  logic        cfg_link_disable,
  input  logic        phy_link_up,

  // Received good DLLPs (from pcie_dll_dllp_rx)
  input  logic        rx_dllp_valid,
  input  logic [31:0] rx_dllp_data,
  // Good TLP forwarded to the TL (sets FI2). Tied off until the RX path (M3).
  input  logic        rx_tlp_good,

  // DLLP transmit request (to pcie_dll_dllp_tx)
  output logic        tx_req_valid,
  output logic [31:0] tx_req_data,
  input  logic        tx_req_ready,

  output dl_state_e   dl_state,
  output logic        dl_up,
  output logic        scaled_fc_active,

  // Link partner's advertised credits, recorded in FC_INIT1 (used from M4)
  output logic [7:0]  rmt_hdr_fc   [3],
  output logic [11:0] rmt_data_fc  [3],
  output logic [1:0]  rmt_hdr_scale[3],
  output logic [1:0]  rmt_data_scale[3]
);

  dl_state_e   state;
  logic        fc_init2;            // 0 = FC_INIT1, 1 = FC_INIT2 (while in DL_Init)
  logic [2:0]  fc_rec;              // FI1 tracking: values recorded for {Cpl,NP,P}
  logic        rmt_feat_valid;
  logic [22:0] rmt_feat_sup;

  // ---------------- Received DLLP decode ----------------
  logic [7:0]  rx_type;
  logic        rx_is_feature, rx_is_mrinit, rx_is_initfc1, rx_is_initfc2, rx_is_updfc;
  logic [1:0]  rx_cls;

  assign rx_type       = rx_dllp_data[31:24];
  assign rx_cls        = rx_type[5:4];
  assign rx_is_feature = rx_dllp_valid && rx_type == DLLP_FEATURE;
  assign rx_is_mrinit  = rx_dllp_valid && rx_type == DLLP_MRINIT;
  // FC DLLPs for VC0 only; class 11b is not an FC type (Table 3-3)
  wire   rx_is_fc_vc0  = rx_dllp_valid && rx_type[3:0] == 4'b0000 && rx_cls != 2'b11;
  assign rx_is_initfc1 = rx_is_fc_vc0 && rx_type[7:6] == FCT_INITFC1;
  assign rx_is_initfc2 = rx_is_fc_vc0 && rx_type[7:6] == FCT_INITFC2;
  assign rx_is_updfc   = rx_is_fc_vc0 && rx_type[7:6] == FCT_UPDATE;

  // ---------------- State machine ----------------
`ifdef BUG_FI1_EARLY
  wire fi1 = fc_rec[0] && fc_rec[1];
`else
  wire fi1 = &fc_rec;
`endif

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state          <= DL_INACTIVE;
      fc_init2       <= 1'b0;
      fc_rec         <= '0;
      rmt_feat_valid <= 1'b0;
      rmt_feat_sup   <= '0;
      for (int i = 0; i < 3; i++) begin
        rmt_hdr_fc[i] <= '0; rmt_data_fc[i] <= '0;
        rmt_hdr_scale[i] <= '0; rmt_data_scale[i] <= '0;
      end
    end else if (!phy_link_up) begin
      state <= DL_INACTIVE;                      // from any state (Sec 3.2.1)
    end else begin
      case (state)
        // ---------------------------------------------------------------
        DL_INACTIVE: begin
          // Reset DLL state on entry/while here (Sec 3.2.1, 3.3)
          fc_init2 <= 1'b0;
          fc_rec   <= '0;
`ifndef BUG_NO_CLEAR
          rmt_feat_valid <= 1'b0;
          rmt_feat_sup   <= '0;
`endif
          if (!cfg_link_disable)
            state <= cfg_dl_feature_en ? DL_FEATURE : DL_INIT;
        end
        // ---------------------------------------------------------------
        DL_FEATURE: begin
          if (rx_is_feature && !rmt_feat_valid) begin
            rmt_feat_valid <= 1'b1;
            rmt_feat_sup   <= rx_dllp_data[22:0];
          end
          // Exit on InitFC1, MRInit, or a Feature DLLP with Feature Ack set
          if (rx_is_initfc1 || rx_is_mrinit || (rx_is_feature && rx_dllp_data[23]))
            state <= DL_INIT;
        end
        // ---------------------------------------------------------------
        DL_INIT: begin
          if (!fc_init2) begin
            // FC_INIT1: record values from InitFC1 and InitFC2
            if (rx_is_initfc1 || rx_is_initfc2) begin
              fc_rec[rx_cls]         <= 1'b1;
              rmt_hdr_scale[rx_cls]  <= rx_dllp_data[23:22];
              rmt_hdr_fc[rx_cls]     <= rx_dllp_data[21:14];
              rmt_data_scale[rx_cls] <= rx_dllp_data[13:12];
              rmt_data_fc[rx_cls]    <= rx_dllp_data[11:0];
            end
            if (fi1) fc_init2 <= 1'b1;
          end else begin
            // FC_INIT2: ignore values; FI2 on InitFC2, UpdateFC or a TLP
            if (rx_is_initfc2 || rx_is_updfc || rx_tlp_good)
              state <= DL_ACTIVE;
          end
        end
        // ---------------------------------------------------------------
        DL_ACTIVE: ;   // leaves only when the Physical Layer drops LinkUp
        default: state <= DL_INACTIVE;
      endcase
    end
  end

  assign dl_state         = state;
  assign scaled_fc_active = cfg_local_feature_sup[0] && rmt_feat_valid && rmt_feat_sup[0];

`ifdef BUG_DLUP_EARLY
  assign dl_up = (state == DL_INIT) || (state == DL_ACTIVE);
`else
  assign dl_up = (state == DL_INIT && fc_init2) || (state == DL_ACTIVE);
`endif

  // ---------------- DLLP transmit scheduling ----------------
  // Feature DLLP or a set of three InitFC DLLPs, then RESEND_GAP idle cycles.
  // RESEND_GAP is far below the 34 us repeat limit (~136000 Symbol Times at
  // 32 GT/s), and the spec encourages repeating often.
  logic [1:0]  tx_idx;              // position within the InitFC set: 0,1,2
  logic [15:0] gap_cnt;
  dl_state_e   state_q;
  logic        fc_init2_q;
  logic [1:0]  tx_cls;
  logic [1:0]  hs, ds;
  logic [7:0]  hfc;
  logic [11:0] dfc;

  // Restart a fresh set whenever the phase changes
  wire phase_change = (state != state_q) || (fc_init2 != fc_init2_q);

`ifdef BUG_FC_ORDER
  assign tx_cls = (tx_idx == 2'd0) ? 2'd0 : (tx_idx == 2'd1) ? 2'd2 : 2'd1;   // P, Cpl, NP
`else
  assign tx_cls = tx_idx;                                                    // P, NP, Cpl
`endif

  always_comb begin
    hs = scaled_fc_active ? ADV_HDR_SCALE  : 2'b00;
    ds = scaled_fc_active ? ADV_DATA_SCALE : 2'b00;
    case (tx_cls)
      2'd0:    begin hfc = ADV_PH;   dfc = ADV_PD;   end
      2'd1:    begin hfc = ADV_NPH;  dfc = ADV_NPD;  end
      default: begin hfc = ADV_CPLH; dfc = ADV_CPLD; end
    endcase
  end

  always_comb begin
    tx_req_valid = 1'b0;
    tx_req_data  = '0;
    if (phy_link_up && !phase_change && gap_cnt == 0) begin
      if (state == DL_FEATURE) begin
        tx_req_valid = 1'b1;
`ifdef BUG_FEATURE_ACK
        tx_req_data  = {DLLP_FEATURE, 1'b0, cfg_local_feature_sup};
`else
        tx_req_data  = {DLLP_FEATURE, rmt_feat_valid, cfg_local_feature_sup};
`endif
      end else if (state == DL_INIT) begin
        tx_req_valid = 1'b1;
        tx_req_data  = {(fc_init2 ? FCT_INITFC2 : FCT_INITFC1), tx_cls, 4'b0000 /*VC0*/,
                        hs, hfc, ds, dfc};
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      tx_idx     <= '0;
      gap_cnt    <= '0;
      state_q    <= DL_INACTIVE;
      fc_init2_q <= 1'b0;
    end else begin
      state_q    <= state;
      fc_init2_q <= fc_init2;
      if (phase_change) begin
        tx_idx  <= '0;
        gap_cnt <= '0;
      end else if (gap_cnt != 0) begin
        gap_cnt <= gap_cnt - 16'd1;
      end else if (tx_req_valid && tx_req_ready) begin
        if (state == DL_FEATURE) begin
          gap_cnt <= 16'(RESEND_GAP);
        end else if (tx_idx == 2'd2) begin
          tx_idx  <= '0;
          gap_cnt <= 16'(RESEND_GAP);
        end else begin
          tx_idx  <= tx_idx + 2'd1;
        end
      end
    end
  end

endmodule
