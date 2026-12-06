`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// pcie_dll_dllp_tx.sv
// Serializes one DLLP (4 content bytes + 16-bit CRC) onto the byte-wide PHY
// transmit stream. Byte 0 first, then CRC[15:8], CRC[7:0] (Fig 3-4).
//
// Handshake: req_valid/req_ready. Content is captured when both are high, and
// the first byte (sop) appears on the next cycle.
// M2 will put a TLP/DLLP arbiter in front of the PHY; for M1 this drives it.
// -----------------------------------------------------------------------------
module pcie_dll_dllp_tx
  import pcie_dll_pkg::*;
(
  input  logic        clk,
  input  logic        rst_n,

  input  logic        req_valid,
  input  logic [31:0] req_data,      // [31:24] = DLLP byte 0 (Type)
  output logic        req_ready,

  output logic        phy_tx_valid,
  input  logic        phy_tx_ready,
  output logic        phy_tx_sop,
  output logic        phy_tx_eop,
  output logic [7:0]  phy_tx_data,
  output logic        phy_tx_is_dllp
);

  logic [47:0] shreg;
  logic [2:0]  cnt;
  logic        busy;

  assign req_ready      = !busy;
  assign phy_tx_valid   = busy;
  assign phy_tx_data    = shreg[47:40];
  assign phy_tx_sop     = busy && (cnt == 3'd0);
  assign phy_tx_eop     = busy && (cnt == 3'd5);
  assign phy_tx_is_dllp = busy;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy  <= 1'b0;
      cnt   <= '0;
      shreg <= '0;
    end else if (!busy) begin
      if (req_valid) begin
        busy  <= 1'b1;
        cnt   <= '0;
        shreg <= {req_data, dllp_crc16(req_data)};
      end
    end else if (phy_tx_ready) begin
      shreg <= {shreg[39:0], 8'h00};
      if (cnt == 3'd5) begin
        busy <= 1'b0;
        cnt  <= '0;
      end else begin
        cnt <= cnt + 3'd1;
      end
    end
  end

endmodule
