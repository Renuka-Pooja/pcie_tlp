`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// pcie_dll_pkg.sv  --  RTL package for the PCIe Gen5 Data Link Layer DUT
//
// The testbench never imports this package: the TB keeps its own encodings and
// CRC model so that a mistake here cannot hide in shared code.
// -----------------------------------------------------------------------------
package pcie_dll_pkg;

  // DLCMSM states (Sec 3.2). Encoding is also the dl_state output.
  typedef enum logic [1:0] {
    DL_INACTIVE = 2'd0,
    DL_FEATURE  = 2'd1,
    DL_INIT     = 2'd2,
    DL_ACTIVE   = 2'd3
  } dl_state_e;

  // DLLP Type byte (Table 3-3)
  localparam logic [7:0] DLLP_ACK     = 8'h00;
  localparam logic [7:0] DLLP_MRINIT  = 8'h01;
  localparam logic [7:0] DLLP_FEATURE = 8'h02;
  localparam logic [7:0] DLLP_NAK     = 8'h10;

  // FC DLLP Type[7:4]; Type[3]=0, Type[2:0]=VC ID
  localparam logic [1:0] FCT_INITFC1 = 2'b01;   // Type[7:6]
  localparam logic [1:0] FCT_INITFC2 = 2'b11;
  localparam logic [1:0] FCT_UPDATE  = 2'b10;
  // Type[5:4] = credit class: 00 P, 01 NP, 10 Cpl

  // ---------------------------------------------------------------------------
  // 16-bit DLLP CRC (Sec 3.5.1): poly 100Bh, seed FFFFh, bit 0 of byte 0 first,
  // complemented, bit-reversed within each byte (Table 3-5).
  // d[31:24] is DLLP byte 0. The loops unroll into an XOR tree in synthesis.
  // ---------------------------------------------------------------------------
  function automatic logic [15:0] dllp_crc16(input logic [31:0] d);
    logic [15:0] c;
    logic [15:0] f;
    logic        fb;
`ifdef BUG_DLLP_CRC
    c = 16'hFFFE;                       // BUG: wrong seed
`else
    c = 16'hFFFF;
`endif
    for (int i = 0; i < 4; i++) begin
      for (int b = 0; b < 8; b++) begin
        fb = c[15] ^ d[24 - 8*i + b];
        c  = {c[14:0], 1'b0};
        if (fb) c = c ^ 16'h100B;
      end
    end
    c = ~c;
    for (int k = 0; k < 2; k++)
      for (int j = 0; j < 8; j++)
        f[8*k + 7 - j] = c[8*k + j];
    return f;
  endfunction

endpackage
