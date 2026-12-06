// -----------------------------------------------------------------------------
// pcie_tlp_item.svh
// Transaction Layer Packet sequence item (no Seq#/LCRC -- that is DLL framing).
//
// Spec references (PCIe Base Spec 5.0):
//   Common header fields ........ Sec 2.2.1, Fig 2-5, Tables 2-2/2-3/2-4
//   Data payload rules .......... Sec 2.2.2
//   TLP Digest (ECRC) ........... Sec 2.2.3, 2.7.1
//   Address / ID routing ........ Sec 2.2.4
//   Byte Enable rules ........... Sec 2.2.5
//   Transaction ID / 10-bit Tag . Sec 2.2.6.2
//   Mem/IO/Cfg request rules .... Sec 2.2.7
//   Message rules ............... Sec 2.2.8
//   Completion rules ............ Sec 2.2.9
//
// Not modelled yet: AtomicOps, TLP Prefixes, TPH (TH/PH/ST), LN, AT, locked.
// -----------------------------------------------------------------------------
class pcie_tlp_item extends uvm_sequence_item;

  // ---------------- Common header ----------------
  rand tlp_kind_e   kind;
  rand bit          addr64;          // 4DW header (memory requests only)
  rand bit [2:0]    tc;
  rand bit [2:0]    attr;            // [2]=IDO, [1]=RO, [0]=No Snoop
  rand bit          td;              // TLP Digest (ECRC) present
  rand bit          ep;              // poisoned
  rand bit [10:0]   len_dw;          // 1..1024 (encoded as 0 for 1024)

  // ---------------- Requests ----------------
  rand bit [15:0]   requester_id;
  rand bit [9:0]    tag;
  rand tag_mode_e   tag_mode;
  rand bit [3:0]    first_be;
  rand bit [3:0]    last_be;
  rand bit [63:0]   addr;            // byte address; [1:0] always 0 in header

  // Configuration requests
  rand bit [15:0]   cfg_target_id;   // {bus[7:0], dev[4:0], fn[2:0]}
  rand bit [9:0]    cfg_reg_num;     // {ext_reg[3:0], reg[5:0]} (DW index)

  // Messages
  rand msg_route_e  msg_route;
  rand bit [7:0]    msg_code;
  rand bit [15:0]   msg_target_id;   // used when msg_route == MSG_RT_BY_ID

  // ---------------- Completions ----------------
  rand bit [15:0]   completer_id;
  rand cpl_status_e cpl_status;
  rand bit [12:0]   byte_count;      // 1..4096 (encoded as 0 for 4096)
  rand bit [6:0]    lower_addr;

  // ---------------- Payload ----------------
  rand bit [31:0]   payload[$];

  // ---------------- Digest ----------------
  bit [31:0]        ecrc;            // filled by to_bytes() when td=1
  rand bit          corrupt_ecrc;    // error injection: flip one ECRC bit

  // ---------------- Config knobs (not randomized) ----------------
  int unsigned      max_payload_bytes  = 256;   // Max_Payload_Size
  int unsigned      max_read_req_bytes = 512;   // Max_Read_Request_Size

  `uvm_object_utils(pcie_tlp_item)

  function new(string name = "pcie_tlp_item");
    super.new(name);
  endfunction

  // =========================== Constraints ===================================

  // Pick the TLP kind first, evenly, then derive every other field from it.
  // Without this, the solver's distribution over kind follows the shape of the
  // whole solution space (and solver internals), and tightly constrained kinds
  // like IORd/IOWr were almost never generated. Tests can override the weights
  // with an inline `with {kind == ...;}` or by disabling this block.
  constraint c_kind_dist {
    kind dist { [TLP_MRD:TLP_CPLD] := 1 };
    solve kind before len_dw, addr64, addr, first_be, last_be, tag_mode,
                      byte_count, cpl_status, msg_route;
  }

  constraint c_len_range { len_dw inside {[1:1024]}; }

  constraint c_payload_size {
    if (kind inside {TLP_MWR, TLP_IOWR, TLP_CFGWR0, TLP_CFGWR1, TLP_MSGD, TLP_CPLD})
      payload.size() == len_dw;
    else
      payload.size() == 0;
  }

  // Sec 2.2.2: payload must not exceed Max_Payload_Size.
  // Sec 2.2.7: MRd length must not exceed Max_Read_Request_Size.
  constraint c_size_limits {
    if (kind inside {TLP_MWR, TLP_MSGD, TLP_CPLD}) int'(len_dw) * 4 <= max_payload_bytes;
    if (kind == TLP_MRD)                          int'(len_dw) * 4 <= max_read_req_bytes;
  }

  // Sec 2.2.7: I/O and Config requests: Length=1, TC=0, Attr=0, Last BE=0.
  constraint c_io_cfg {
    if (kind inside {TLP_IORD, TLP_IOWR, TLP_CFGRD0, TLP_CFGWR0, TLP_CFGRD1, TLP_CFGWR1}) {
      len_dw  == 1;
      tc      == 0;
      attr    == 0;
      last_be == 0;
    }
  }

  // Sec 2.2.4.1: below 4 GB must use 32-bit format; I/O is always 32-bit.
  constraint c_addr_fmt {
    addr[1:0] == 2'b00;
    if (kind inside {TLP_MRD, TLP_MWR}) {
      addr64 dist {0 := 1, 1 := 1};
      addr64 == (addr[63:32] != 0);
    } else if (kind inside {TLP_IORD, TLP_IOWR}) {
      addr64 == 0;
      addr[63:32] == 0;
    } else {
      addr64 == 0;
      addr    == 0;
    }
  }

  // Sec 2.2.7: memory request must not cross a 4 KB boundary.
  constraint c_4kb {
    if (kind inside {TLP_MRD, TLP_MWR})
      int'(addr[11:0]) + int'(len_dw) * 4 <= 4096;
  }

  // Sec 2.2.5: First/Last DW Byte Enables.
  constraint c_be {
    if (kind inside {TLP_MRD, TLP_MWR, TLP_IORD, TLP_IOWR,
                     TLP_CFGRD0, TLP_CFGWR0, TLP_CFGRD1, TLP_CFGWR1}) {
      if (len_dw == 1) {
        last_be == 4'b0000;
      } else {
        first_be != 4'b0000;
        last_be  != 4'b0000;
      }
      // Contiguity required unless 1 DW, or QW-aligned 2 DW
      if (len_dw > 2 || (len_dw == 2 && addr[2] == 1'b1)) {
        first_be inside {4'b1111, 4'b1110, 4'b1100, 4'b1000};
        last_be  inside {4'b0001, 4'b0011, 4'b0111, 4'b1111};
      }
    } else {
      first_be == 0;
      last_be  == 0;
    }
  }

  // Sec 2.2.6.2: Tag width depends on Requester enables.
  constraint c_tag {
    tag_mode == TAG_5BIT  -> tag[9:5] == 0;
    tag_mode == TAG_8BIT  -> tag[9:8] == 0;
    tag_mode == TAG_10BIT -> tag[9:8] != 0;   // 00b is illegal for a 10-bit Tag
  }

  // Sec 2.2.9: Completions. CplD is only used for successful completions.
  constraint c_cpl {
    if (kind inside {TLP_CPL, TLP_CPLD}) {
      byte_count inside {[1:4096]};
      if (kind == TLP_CPLD) cpl_status == CPL_SC;
    } else {
      completer_id == 0;
      byte_count   == 0;
      lower_addr   == 0;
      cpl_status   == CPL_SC;
    }
    // TODO(M3): tie byte_count/lower_addr/len_dw together per Sec 2.3.1.1
  }

  // Sec 2.2.8: Messages. Address-routed messages not modelled.
  constraint c_msg {
    if (kind inside {TLP_MSG, TLP_MSGD}) {
      msg_route inside {MSG_RT_TO_RC, MSG_RT_BY_ID, MSG_RT_BCAST,
                        MSG_RT_LOCAL, MSG_RT_GATHER_RC};
      msg_route != MSG_RT_BY_ID -> msg_target_id == 0;
    } else {
      msg_route     == MSG_RT_TO_RC;
      msg_code      == 0;
      msg_target_id == 0;
    }
  }

  // Unused fields zeroed so compare() is meaningful.
  constraint c_unused {
    if (!(kind inside {TLP_CFGRD0, TLP_CFGWR0, TLP_CFGRD1, TLP_CFGWR1})) {
      cfg_target_id == 0;
      cfg_reg_num   == 0;
    }
    if (kind inside {TLP_CPL, TLP_MSG}) len_dw == 1;   // Length is Reserved
  }

  // EP only meaningful with a payload.
  constraint c_ep {
    if (!(kind inside {TLP_MWR, TLP_IOWR, TLP_CFGWR0, TLP_CFGWR1, TLP_MSGD, TLP_CPLD}))
      ep == 0;
    ep dist {0 := 95, 1 := 5};
  }

  // Error injection off by default; tests disable this block to inject.
  constraint c_no_err { corrupt_ecrc == 0; }

  // =========================== Helpers ======================================

  function bit has_data();
    return kind inside {TLP_MWR, TLP_IOWR, TLP_CFGWR0, TLP_CFGWR1, TLP_MSGD, TLP_CPLD};
  endfunction

  function bit is_4dw();
    return (kind inside {TLP_MRD, TLP_MWR} && addr64) || kind inside {TLP_MSG, TLP_MSGD};
  endfunction

  function bit is_posted();
    return kind inside {TLP_MWR, TLP_MSG, TLP_MSGD};
  endfunction

  function bit is_completion();
    return kind inside {TLP_CPL, TLP_CPLD};
  endfunction

  function fc_class_e fc_class();
    if (is_posted())     return FC_P;
    if (is_completion()) return FC_CPL;
    return FC_NP;
  endfunction

  function int unsigned hdr_dw();
    return is_4dw() ? 4 : 3;
  endfunction

  // Total TLP size in bytes (header + payload + digest)
  function int unsigned size_bytes();
    return 4 * (hdr_dw() + payload.size() + (td ? 1 : 0));
  endfunction

  function bit [2:0] fmt_field();
    return {1'b0, has_data(), is_4dw()};
  endfunction

  function bit [4:0] type_field();
    case (kind)
      TLP_MRD, TLP_MWR:       return 5'b0_0000;
      TLP_IORD, TLP_IOWR:     return 5'b0_0010;
      TLP_CFGRD0, TLP_CFGWR0: return 5'b0_0100;
      TLP_CFGRD1, TLP_CFGWR1: return 5'b0_0101;
      TLP_MSG, TLP_MSGD:      return {2'b10, msg_route};
      TLP_CPL, TLP_CPLD:      return 5'b0_1010;
      default:                return 5'b1_1111;
    endcase
  endfunction

  // ======================== Pack (item -> bytes) ============================
  // Byte 0 is transmitted first. Returns header + payload (+ ECRC if td).
  function byte_q_t to_bytes();
    byte_q_t   b;
    bit [9:0]  len_field;
    bit [11:0] bc_field;

    len_field = (kind inside {TLP_CPL, TLP_MSG}) ? 10'd0 : len_dw[9:0];  // 1024 -> 0
    bc_field  = byte_count[11:0];                                        // 4096 -> 0

    // DW0 (Fig 2-5)
    b.push_back({fmt_field(), type_field()});
    b.push_back({tag[9], tc, tag[8], attr[2], 1'b0 /*LN*/, 1'b0 /*TH*/});
    b.push_back({td, ep, attr[1:0], 2'b00 /*AT*/, len_field[9:8]});
    b.push_back(len_field[7:0]);

    if (is_completion()) begin
      // Fig 2-38
      b.push_back(completer_id[15:8]);
      b.push_back(completer_id[7:0]);
      b.push_back({cpl_status, 1'b0 /*BCM*/, bc_field[11:8]});
      b.push_back(bc_field[7:0]);
      b.push_back(requester_id[15:8]);
      b.push_back(requester_id[7:0]);
      b.push_back(tag[7:0]);
      b.push_back({1'b0, lower_addr});
    end else begin
      // DW1 of all requests
      b.push_back(requester_id[15:8]);
      b.push_back(requester_id[7:0]);
      b.push_back(tag[7:0]);
      b.push_back(kind inside {TLP_MSG, TLP_MSGD} ? msg_code : {last_be, first_be});

      case (kind)
        TLP_MRD, TLP_MWR, TLP_IORD, TLP_IOWR: begin
          if (addr64) begin
            b.push_back(addr[63:56]); b.push_back(addr[55:48]);
            b.push_back(addr[47:40]); b.push_back(addr[39:32]);
          end
          b.push_back(addr[31:24]); b.push_back(addr[23:16]);
          b.push_back(addr[15:8]);  b.push_back({addr[7:2], 2'b00 /*PH*/});
        end
        TLP_CFGRD0, TLP_CFGWR0, TLP_CFGRD1, TLP_CFGWR1: begin
          b.push_back(cfg_target_id[15:8]);
          b.push_back(cfg_target_id[7:0]);
          b.push_back({4'b0, cfg_reg_num[9:6]});
          b.push_back({cfg_reg_num[5:0], 2'b00});
        end
        TLP_MSG, TLP_MSGD: begin
          b.push_back(msg_route == MSG_RT_BY_ID ? msg_target_id[15:8] : 8'h00);
          b.push_back(msg_route == MSG_RT_BY_ID ? msg_target_id[7:0]  : 8'h00);
          repeat (6) b.push_back(8'h00);
        end
        default: ;
      endcase
    end

    foreach (payload[i]) begin
      // First byte after the header is the lowest-addressed byte (Sec 2.2.2).
      // payload[i][7:0] is the lowest-addressed byte of DW i.
      b.push_back(payload[i][7:0]);
      b.push_back(payload[i][15:8]);
      b.push_back(payload[i][23:16]);
      b.push_back(payload[i][31:24]);
    end

    if (td) begin
      ecrc = pcie_ecrc(b);
      if (corrupt_ecrc) ecrc[$urandom_range(31, 0)] ^= 1'b1;
      b.push_back(ecrc[31:24]); b.push_back(ecrc[23:16]);
      b.push_back(ecrc[15:8]);  b.push_back(ecrc[7:0]);
    end
    return b;
  endfunction

  // ======================= Unpack (bytes -> item) ===========================
  // Returns 1 if well-formed for the supported subset. err_msg explains failures.
  // A Receiver would call failures here "Malformed TLP" (Sec 2.3).
  function bit from_bytes(byte_q_t b, output string err_msg);
    bit [2:0]    fmt;
    bit [4:0]    typ;
    bit [9:0]    len_field;
    int unsigned hdr_bytes, exp_bytes, p;

    err_msg = "";
    if (b.size() < 12) begin err_msg = "shorter than 3DW header"; return 0; end

    fmt = b[0][7:5];
    typ = b[0][4:0];

    case ({fmt[1], typ}) inside   // fmt[1] = with data
      6'b0_0_0000: kind = TLP_MRD;
      6'b1_0_0000: kind = TLP_MWR;
      6'b0_0_0010: kind = TLP_IORD;
      6'b1_0_0010: kind = TLP_IOWR;
      6'b0_0_0100: kind = TLP_CFGRD0;
      6'b1_0_0100: kind = TLP_CFGWR0;
      6'b0_0_0101: kind = TLP_CFGRD1;
      6'b1_0_0101: kind = TLP_CFGWR1;
      6'b0_1_0???: kind = TLP_MSG;
      6'b1_1_0???: kind = TLP_MSGD;
      6'b0_0_1010: kind = TLP_CPL;
      6'b1_0_1010: kind = TLP_CPLD;
      default: begin
        err_msg = $sformatf("unsupported Fmt/Type %03b/%05b", fmt, typ);
        return 0;
      end
    endcase
    if (fmt[2]) begin err_msg = "TLP Prefix not supported"; return 0; end

    addr64 = fmt[0] && (kind inside {TLP_MRD, TLP_MWR});
    if (fmt[0] != is_4dw()) begin
      err_msg = $sformatf("Fmt 3DW/4DW (%0b) illegal for %s", fmt[0], kind.name());
      return 0;
    end

    tag[9]    = b[1][7];
    tc        = b[1][6:4];
    tag[8]    = b[1][3];
    attr[2]   = b[1][2];
    td        = b[2][7];
    ep        = b[2][6];
    attr[1:0] = b[2][5:4];
    len_field = {b[2][1:0], b[3]};
    len_dw    = (kind inside {TLP_CPL, TLP_MSG}) ? 11'd1 :
                (len_field == 0) ? 11'd1024 : {1'b0, len_field};

    hdr_bytes = 4 * hdr_dw();
    exp_bytes = hdr_bytes + (has_data() ? 4 * len_dw : 0) + (td ? 4 : 0);
    if (b.size() != exp_bytes) begin
      err_msg = $sformatf("size %0d B != expected %0d B (Length/TD mismatch)", b.size(), exp_bytes);
      return 0;
    end

    // Clear fields not carried by this kind
    first_be = 0; last_be = 0; addr = 0; cfg_target_id = 0; cfg_reg_num = 0;
    msg_route = MSG_RT_TO_RC; msg_code = 0; msg_target_id = 0;
    completer_id = 0; cpl_status = CPL_SC; byte_count = 0; lower_addr = 0;

    if (is_completion()) begin
      completer_id     = {b[4], b[5]};
      cpl_status       = cpl_status_e'(b[6][7:5]);
      byte_count       = (b[6][3:0] == 0 && b[7] == 0) ? 13'd4096 : {1'b0, b[6][3:0], b[7]};
      requester_id     = {b[8], b[9]};
      tag[7:0]         = b[10];
      lower_addr       = b[11][6:0];
    end else begin
      requester_id = {b[4], b[5]};
      tag[7:0]     = b[6];
      if (kind inside {TLP_MSG, TLP_MSGD}) msg_code = b[7];
      else {last_be, first_be} = b[7];

      case (kind)
        TLP_MRD, TLP_MWR, TLP_IORD, TLP_IOWR: begin
          if (addr64) addr = {b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15][7:2], 2'b00};
          else        addr = {32'h0, b[8], b[9], b[10], b[11][7:2], 2'b00};
        end
        TLP_CFGRD0, TLP_CFGWR0, TLP_CFGRD1, TLP_CFGWR1: begin
          cfg_target_id = {b[8], b[9]};
          cfg_reg_num   = {b[10][3:0], b[11][7:2]};
        end
        TLP_MSG, TLP_MSGD: begin
          msg_route = msg_route_e'(typ[2:0]);
          if (msg_route == MSG_RT_BY_ID) msg_target_id = {b[8], b[9]};
        end
        default: ;
      endcase
    end

    tag_mode = (tag[9:8] != 0) ? TAG_10BIT : (tag[7:5] != 0) ? TAG_8BIT : TAG_5BIT;

    payload.delete();
    p = hdr_bytes;
    if (has_data()) begin
      for (int i = 0; i < len_dw; i++) begin
        payload.push_back({b[p+3], b[p+2], b[p+1], b[p]});
        p += 4;
      end
    end

    if (td) begin
      byte_q_t no_digest = b[0 : p-1];
      ecrc = {b[p], b[p+1], b[p+2], b[p+3]};
      if (ecrc != pcie_ecrc(no_digest)) begin
        err_msg = $sformatf("ECRC mismatch: got %08h exp %08h", ecrc, pcie_ecrc(no_digest));
        return 0;
      end
    end
    return 1;
  endfunction

  // =========================== UVM hooks ====================================

  virtual function void do_copy(uvm_object rhs);
    pcie_tlp_item r;
    super.do_copy(rhs);
    if (!$cast(r, rhs)) `uvm_fatal("CAST", "do_copy: wrong type")
    kind = r.kind; addr64 = r.addr64; tc = r.tc; attr = r.attr; td = r.td; ep = r.ep;
    len_dw = r.len_dw; requester_id = r.requester_id; tag = r.tag; tag_mode = r.tag_mode;
    first_be = r.first_be; last_be = r.last_be; addr = r.addr;
    cfg_target_id = r.cfg_target_id; cfg_reg_num = r.cfg_reg_num;
    msg_route = r.msg_route; msg_code = r.msg_code; msg_target_id = r.msg_target_id;
    completer_id = r.completer_id; cpl_status = r.cpl_status;
    byte_count = r.byte_count; lower_addr = r.lower_addr;
    payload = r.payload; ecrc = r.ecrc; corrupt_ecrc = r.corrupt_ecrc;
    max_payload_bytes = r.max_payload_bytes; max_read_req_bytes = r.max_read_req_bytes;
  endfunction

  // Compares wire-visible fields only (knobs and tag_mode are ignored).
  virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    pcie_tlp_item r;
    if (!$cast(r, rhs)) return 0;
    return super.do_compare(rhs, comparer) &&
      kind == r.kind && addr64 == r.addr64 && tc == r.tc && attr == r.attr &&
      td == r.td && ep == r.ep && len_dw == r.len_dw &&
      requester_id == r.requester_id && tag == r.tag &&
      first_be == r.first_be && last_be == r.last_be && addr == r.addr &&
      cfg_target_id == r.cfg_target_id && cfg_reg_num == r.cfg_reg_num &&
      msg_route == r.msg_route && msg_code == r.msg_code && msg_target_id == r.msg_target_id &&
      completer_id == r.completer_id && cpl_status == r.cpl_status &&
      byte_count == r.byte_count && lower_addr == r.lower_addr &&
      payload == r.payload;
  endfunction

  virtual function string convert2string();
    string s;
    s = $sformatf("%-6s len=%0dDW tc=%0d attr=%03b td=%0b ep=%0b rid=%04h tag=%03h",
                  kind.name().substr(4, kind.name().len() - 1), len_dw, tc, attr, td, ep,
                  requester_id, tag);
    case (kind)
      TLP_MRD, TLP_MWR, TLP_IORD, TLP_IOWR:
        s = {s, $sformatf(" addr=%016h fbe=%04b lbe=%04b%s", addr, first_be, last_be, addr64 ? " (4DW)" : "")};
      TLP_CFGRD0, TLP_CFGWR0, TLP_CFGRD1, TLP_CFGWR1:
        s = {s, $sformatf(" target=%04h reg=%03h fbe=%04b", cfg_target_id, cfg_reg_num, first_be)};
      TLP_MSG, TLP_MSGD:
        s = {s, $sformatf(" route=%s code=%02h", msg_route.name(), msg_code)};
      TLP_CPL, TLP_CPLD:
        s = {s, $sformatf(" cid=%04h st=%s bc=%0d la=%02h", completer_id, cpl_status.name(), byte_count, lower_addr)};
      default: ;
    endcase
    return s;
  endfunction

endclass
