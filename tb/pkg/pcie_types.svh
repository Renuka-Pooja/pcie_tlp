// -----------------------------------------------------------------------------
// pcie_types.svh  --  shared TB enums/constants (included inside pcie_tb_pkg)
// Spec references: PCIe Base Spec 5.0, Chapter 2 and Chapter 3.
// -----------------------------------------------------------------------------

// ---- DUT parameter values used by tb_top (single source of truth) -----------
// tb_top passes these to pcie_dll_top; the checker uses them as expected values.
localparam int unsigned DUT_RESEND_GAP     = 64;
localparam bit [1:0]    DUT_ADV_HDR_SCALE  = 2'b10;
localparam bit [1:0]    DUT_ADV_DATA_SCALE = 2'b01;
localparam bit [7:0]    DUT_ADV_PH   = 8'd32;   localparam bit [11:0] DUT_ADV_PD   = 12'd256;
localparam bit [7:0]    DUT_ADV_NPH  = 8'd16;   localparam bit [11:0] DUT_ADV_NPD  = 12'd2;
localparam bit [7:0]    DUT_ADV_CPLH = 8'd0;    localparam bit [11:0] DUT_ADV_CPLD = 12'd0;  // infinite

// DLCMSM state encoding as seen on the dl_state port
typedef enum bit [1:0] {
  ST_INACTIVE = 2'd0, ST_FEATURE = 2'd1, ST_INIT = 2'd2, ST_ACTIVE = 2'd3
} dl_state_e;

// ---- Sequence-number arithmetic (Sec 3.6.2.1 / 3.6.3.1) ----------------------
localparam int unsigned SEQ_MOD  = 4096;
localparam int unsigned SEQ_HALF = 2048;

function automatic bit [11:0] seq_add(bit [11:0] a, int unsigned n);
  return 12'((a + n) % SEQ_MOD);
endfunction

// (a - b) mod 4096
function automatic bit [11:0] seq_diff(bit [11:0] a, bit [11:0] b);
  return 12'(a - b);
endfunction

// ---- TLP kinds supported by pcie_tlp_item (Table 2-3 subset) ----------------
// Out of scope for now: AtomicOps, TLP Prefixes, TPH, LN, locked transactions.
typedef enum {
  TLP_MRD, TLP_MWR,
  TLP_IORD, TLP_IOWR,
  TLP_CFGRD0, TLP_CFGWR0, TLP_CFGRD1, TLP_CFGWR1,
  TLP_MSG, TLP_MSGD,
  TLP_CPL, TLP_CPLD
} tlp_kind_e;

// Completion Status (Table 2-35)
typedef enum bit [2:0] {
  CPL_SC  = 3'b000,
  CPL_UR  = 3'b001,
  CPL_CRS = 3'b010,
  CPL_CA  = 3'b100
} cpl_status_e;

// Message routing r[2:0] (Table 2-17)
typedef enum bit [2:0] {
  MSG_RT_TO_RC     = 3'b000,
  MSG_RT_BY_ADDR   = 3'b001,
  MSG_RT_BY_ID     = 3'b010,
  MSG_RT_BCAST     = 3'b011,
  MSG_RT_LOCAL     = 3'b100,
  MSG_RT_GATHER_RC = 3'b101
} msg_route_e;

// Tag usage mode (Sec 2.2.6.2)
typedef enum {
  TAG_5BIT,   // Extended Tag Field Enable = 0, 10-Bit Tag Req Enable = 0
  TAG_8BIT,   // Extended Tag Field Enable = 1
  TAG_10BIT   // 10-Bit Tag Requester Enable = 1 -> Tag[9:8] != 00b
} tag_mode_e;

// Flow-control credit class (Table 2-42)
typedef enum bit [1:0] { FC_P = 2'd0, FC_NP = 2'd1, FC_CPL = 2'd2 } fc_class_e;

// ---- DLLP kinds and Type encodings (Table 3-3) ------------------------------
typedef enum {
  DLLP_ACK, DLLP_NAK,
  DLLP_INITFC1, DLLP_INITFC2, DLLP_UPDATEFC,
  DLLP_DL_FEATURE,
  DLLP_PM_ENTER_L1, DLLP_PM_ENTER_L23, DLLP_PM_AS_REQ_L1, DLLP_PM_REQ_ACK,
  DLLP_VENDOR, DLLP_NOP
} dllp_kind_e;

localparam bit [7:0] DLLP_T_ACK         = 8'b0000_0000;
localparam bit [7:0] DLLP_T_MRINIT      = 8'b0000_0001;
localparam bit [7:0] DLLP_T_DL_FEATURE  = 8'b0000_0010;
localparam bit [7:0] DLLP_T_NAK         = 8'b0001_0000;
localparam bit [7:0] DLLP_T_PM_L1       = 8'b0010_0000;
localparam bit [7:0] DLLP_T_PM_L23      = 8'b0010_0001;
localparam bit [7:0] DLLP_T_PM_AS_L1    = 8'b0010_0011;
localparam bit [7:0] DLLP_T_PM_REQ_ACK  = 8'b0010_0100;
localparam bit [7:0] DLLP_T_VENDOR      = 8'b0011_0000;
localparam bit [7:0] DLLP_T_NOP         = 8'b0011_0001;
// FC DLLPs: Type[7:4] below, Type[3] = 0, Type[2:0] = VC ID
localparam bit [3:0] DLLP_T_INITFC1_P   = 4'b0100;
localparam bit [3:0] DLLP_T_INITFC1_NP  = 4'b0101;
localparam bit [3:0] DLLP_T_INITFC1_CPL = 4'b0110;
localparam bit [3:0] DLLP_T_INITFC2_P   = 4'b1100;
localparam bit [3:0] DLLP_T_INITFC2_NP  = 4'b1101;
localparam bit [3:0] DLLP_T_INITFC2_CPL = 4'b1110;
localparam bit [3:0] DLLP_T_UPDFC_P     = 4'b1000;
localparam bit [3:0] DLLP_T_UPDFC_NP    = 4'b1001;
localparam bit [3:0] DLLP_T_UPDFC_CPL   = 4'b1010;
