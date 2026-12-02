// -----------------------------------------------------------------------------
// pcie_crc_ref.svh
// Testbench reference CRC functions (included inside pcie_tb_pkg).
//
// PCIe Base Spec 5.0:
//   LCRC     : Sec 3.6.2.1, Fig 3-16, Table 3-6
//   DLLP CRC : Sec 3.5.1,   Fig 3-13, Table 3-5
//   ECRC     : Sec 2.7.1,   Table 2-49
//
// These are deliberately simple bit-serial models. The DUT will use a parallel
// implementation; the scoreboard must NOT reuse the DUT's CRC logic, otherwise
// a shared bug would go undetected. Both are cross-checked against the
// independent Python model (scripts/pcie_crc.py) via sim/vectors/crc_vectors.txt.
// -----------------------------------------------------------------------------

typedef bit [7:0] byte_q_t[$];

// Bit-serial CRC: seed all 1s, bit 0 of each byte first, result complemented.
function automatic bit [31:0] pcie_crc32_raw(byte_q_t data);
  bit [31:0] c = 32'hFFFF_FFFF;
  bit        fb;
  foreach (data[i]) begin
    for (int b = 0; b < 8; b++) begin
      fb = c[31] ^ data[i][b];
      c  = {c[30:0], 1'b0};
      if (fb) c ^= 32'h04C1_1DB7;
    end
  end
  return ~c;
endfunction

function automatic bit [15:0] pcie_crc16_raw(byte_q_t data);
  bit [15:0] c = 16'hFFFF;
  bit        fb;
  foreach (data[i]) begin
    for (int b = 0; b < 8; b++) begin
      fb = c[15] ^ data[i][b];
      c  = {c[14:0], 1'b0};
      if (fb) c ^= 16'h100B;
    end
  end
  return ~c;
endfunction

// Result bit 8k+j maps to field bit 8k+(7-j) (bit-reverse within each byte).
function automatic bit [31:0] pcie_crc_map32(bit [31:0] r);
  bit [31:0] f;
  for (int k = 0; k < 4; k++)
    for (int j = 0; j < 8; j++)
      f[8*k + 7 - j] = r[8*k + j];
  return f;
endfunction

function automatic bit [15:0] pcie_crc_map16(bit [15:0] r);
  bit [15:0] f;
  for (int k = 0; k < 2; k++)
    for (int j = 0; j < 8; j++)
      f[8*k + 7 - j] = r[8*k + j];
  return f;
endfunction

// LCRC over {4'b0, seq[11:0]} followed by all TLP bytes.
// Returned value is the LCRC field; field[31:24] is transmitted first.
function automatic bit [31:0] pcie_lcrc(byte_q_t seq_and_tlp);
  return pcie_crc_map32(pcie_crc32_raw(seq_and_tlp));
endfunction

// 16-bit DLLP CRC over DLLP bytes 0..3. field[15:8] is DLLP byte 4.
function automatic bit [15:0] pcie_dllp_crc(byte_q_t dllp4);
  return pcie_crc_map16(pcie_crc16_raw(dllp4));
endfunction

// ECRC over header + payload, with Variant bits (Type[0], EP) forced to 1.
function automatic bit [31:0] pcie_ecrc(byte_q_t tlp_no_digest);
  byte_q_t d = tlp_no_digest;
  d[0] |= 8'h01;   // Type[0]
  d[2] |= 8'h40;   // EP
  return pcie_crc_map32(pcie_crc32_raw(d));
endfunction
