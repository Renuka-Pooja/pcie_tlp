`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// pcie_dll_dllp_rx.sv
// Collects DLLPs from the byte-wide PHY receive stream and checks the CRC
// (Sec 3.6.2.2, Fig 3-17).
//
//   * Receiver Error anywhere in the DLLP  -> discard, no DLL error
//     (the Physical Layer reports it).
//   * Length != 6 bytes                    -> discard (framing is a PHY problem).
//   * CRC mismatch                         -> discard + Bad DLLP pulse.
//   * Good                                 -> dllp_valid pulse with 4 content bytes.
//   * While !enable (DL_Inactive)          -> nothing is accepted or reported.
//
// Timing: the eop byte is sampled in cycle k; dllp_valid/bad_dllp are high in
// cycle k+1. TLP bytes (is_dllp=0 at sop) are ignored here.
// -----------------------------------------------------------------------------
module pcie_dll_dllp_rx
  import pcie_dll_pkg::*;
(
  input  logic        clk,
  input  logic        rst_n,
  input  logic        enable,

  input  logic        phy_rx_valid,
  input  logic        phy_rx_sop,
  input  logic        phy_rx_eop,
  input  logic [7:0]  phy_rx_data,
  input  logic        phy_rx_is_dllp,
  input  logic        phy_rx_err,

  output logic        dllp_valid,
  output logic [31:0] dllp_data,     // [31:24] = DLLP byte 0 (Type)
  output logic        bad_dllp
);

  logic        in_pkt_q;
  logic [47:0] buf_q, buf_n;
  logic [3:0]  cnt_q, cnt_n;
  logic        err_q, err_n;
  logic        active;

  // Is the current byte part of a DLLP?
  assign active = phy_rx_valid && (phy_rx_sop ? phy_rx_is_dllp : in_pkt_q);

  always_comb begin
    buf_n = phy_rx_sop ? {40'h0, phy_rx_data} : {buf_q[39:0], phy_rx_data};
    cnt_n = phy_rx_sop ? 4'd1 : ((cnt_q == 4'hF) ? cnt_q : cnt_q + 4'd1);
    err_n = phy_rx_sop ? phy_rx_err : (err_q | phy_rx_err);
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      in_pkt_q   <= 1'b0;
      buf_q      <= '0;
      cnt_q      <= '0;
      err_q      <= 1'b0;
      dllp_valid <= 1'b0;
      dllp_data  <= '0;
      bad_dllp   <= 1'b0;
    end else begin
      dllp_valid <= 1'b0;
      bad_dllp   <= 1'b0;

      if (phy_rx_valid && phy_rx_sop && !phy_rx_is_dllp)
        in_pkt_q <= 1'b0;                       // a TLP starts: not ours

      if (active) begin
        buf_q    <= buf_n;
        cnt_q    <= cnt_n;
        err_q    <= err_n;
        in_pkt_q <= !phy_rx_eop;

        if (phy_rx_eop && enable && !err_n && cnt_n == 4'd6) begin
          if (buf_n[15:0] == dllp_crc16(buf_n[47:16])) begin
            dllp_valid <= 1'b1;
            dllp_data  <= buf_n[47:16];
          end else begin
            bad_dllp <= 1'b1;
          end
        end
      end
    end
  end

endmodule
