// -----------------------------------------------------------------------------
// pcie_dllp_item.svh
// Data Link Layer Packet: 4 bytes of content + 16-bit CRC = 6 bytes.
//
// Spec references (PCIe Base Spec 5.0):
//   Type encodings .......... Table 3-3
//   Ack/Nak format .......... Fig 3-5
//   InitFC1/InitFC2/UpdateFC  Fig 3-7, 3-8, 3-9; HdrScale/DataScale Table 3-4
//   PM / Vendor / NOP ....... Fig 3-10, 3-11, 3-6
//   Data Link Feature ....... Fig 3-12, Table 3-1
//   16-bit CRC .............. Sec 3.5.1, Table 3-5
//
// NOTE: the FC field bit placement (HdrScale in byte1[7:6], HdrFC split across
// byte1[5:0]/byte2[7:6], DataScale in byte2[5:4], DataFC in byte2[3:0]/byte3)
// should be double-checked against Fig 3-7 in the spec PDF.
// -----------------------------------------------------------------------------
class pcie_dllp_item extends uvm_sequence_item;

  rand dllp_kind_e  kind;

  // Ack / Nak
  rand bit [11:0]   seq_num;          // AckNak_Seq_Num

  // InitFC1 / InitFC2 / UpdateFC
  rand fc_class_e   fc_class;
  rand bit [2:0]    vc;
  rand bit [1:0]    hdr_scale;
  rand bit [7:0]    hdr_fc;
  rand bit [1:0]    data_scale;
  rand bit [11:0]   data_fc;

  // Data Link Feature
  rand bit          feature_ack;
  rand bit [22:0]   feature_sup;      // bit 0 = Scaled Flow Control

  // Vendor-specific / NOP body (bytes 1..3)
  rand bit [23:0]   misc;

  // CRC
  bit  [15:0]       crc;
  rand bit          corrupt_crc;      // error injection

  `uvm_object_utils(pcie_dllp_item)

  function new(string name = "pcie_dllp_item");
    super.new(name);
  endfunction

  constraint c_fields {
    if (!(kind inside {DLLP_ACK, DLLP_NAK})) seq_num == 0;
    if (!(kind inside {DLLP_INITFC1, DLLP_INITFC2, DLLP_UPDATEFC})) {
      fc_class == FC_P; vc == 0; hdr_scale == 0; hdr_fc == 0; data_scale == 0; data_fc == 0;
    }
    if (kind != DLLP_DL_FEATURE) { feature_ack == 0; feature_sup == 0; }
    else                         feature_sup[22:1] == 0;   // Reserved
    if (!(kind inside {DLLP_VENDOR, DLLP_NOP})) misc == 0;
    fc_class inside {FC_P, FC_NP, FC_CPL};
  }

  // Error injection off by default; tests disable this block to inject.
  constraint c_no_err { corrupt_crc == 0; }

  function bit [7:0] type_byte();
    bit [3:0] fct;
    case (kind)
      DLLP_ACK:          return DLLP_T_ACK;
      DLLP_NAK:          return DLLP_T_NAK;
      DLLP_DL_FEATURE:   return DLLP_T_DL_FEATURE;
      DLLP_PM_ENTER_L1:  return DLLP_T_PM_L1;
      DLLP_PM_ENTER_L23: return DLLP_T_PM_L23;
      DLLP_PM_AS_REQ_L1: return DLLP_T_PM_AS_L1;
      DLLP_PM_REQ_ACK:   return DLLP_T_PM_REQ_ACK;
      DLLP_VENDOR:       return DLLP_T_VENDOR;
      DLLP_NOP:          return DLLP_T_NOP;
      DLLP_INITFC1: fct = (fc_class == FC_P) ? DLLP_T_INITFC1_P :
                          (fc_class == FC_NP) ? DLLP_T_INITFC1_NP : DLLP_T_INITFC1_CPL;
      DLLP_INITFC2: fct = (fc_class == FC_P) ? DLLP_T_INITFC2_P :
                          (fc_class == FC_NP) ? DLLP_T_INITFC2_NP : DLLP_T_INITFC2_CPL;
      DLLP_UPDATEFC: fct = (fc_class == FC_P) ? DLLP_T_UPDFC_P :
                           (fc_class == FC_NP) ? DLLP_T_UPDFC_NP : DLLP_T_UPDFC_CPL;
      default: ;
    endcase
    return {fct, 1'b0, vc};
  endfunction

  // 6 bytes: byte 0 transmitted first; bytes 4,5 = CRC[15:8], CRC[7:0]
  function byte_q_t to_bytes();
    byte_q_t b;
    b.push_back(type_byte());
    case (kind)
      DLLP_ACK, DLLP_NAK: begin
        b.push_back(8'h00);
        b.push_back({4'h0, seq_num[11:8]});
        b.push_back(seq_num[7:0]);
      end
      DLLP_INITFC1, DLLP_INITFC2, DLLP_UPDATEFC: begin
        b.push_back({hdr_scale, hdr_fc[7:2]});
        b.push_back({hdr_fc[1:0], data_scale, data_fc[11:8]});
        b.push_back(data_fc[7:0]);
      end
      DLLP_DL_FEATURE: begin
        b.push_back({feature_ack, feature_sup[22:16]});
        b.push_back(feature_sup[15:8]);
        b.push_back(feature_sup[7:0]);
      end
      DLLP_VENDOR, DLLP_NOP: begin
        b.push_back(misc[23:16]); b.push_back(misc[15:8]); b.push_back(misc[7:0]);
      end
      default: repeat (3) b.push_back(8'h00);   // PM DLLPs: reserved
    endcase
    crc = pcie_dllp_crc(b);
    if (corrupt_crc) crc[$urandom_range(15, 0)] ^= 1'b1;
    b.push_back(crc[15:8]);
    b.push_back(crc[7:0]);
    return b;
  endfunction

  // Returns: 1 = good DLLP decoded; 0 = bad CRC (Bad DLLP, Sec 3.6.2.2) or
  // unsupported type (discarded silently, not an error). err_msg says which.
  function bit from_bytes(byte_q_t b, output string err_msg, output bit bad_crc);
    byte_q_t body;
    err_msg = ""; bad_crc = 0;
    if (b.size() != 6) begin err_msg = $sformatf("DLLP size %0d != 6", b.size()); return 0; end
    body = b[0:3];
    crc  = {b[4], b[5]};
    if (crc != pcie_dllp_crc(body)) begin
      bad_crc = 1;
      err_msg = $sformatf("DLLP CRC mismatch got %04h exp %04h", crc, pcie_dllp_crc(body));
      return 0;
    end
    seq_num = 0; fc_class = FC_P; vc = 0; hdr_scale = 0; hdr_fc = 0;
    data_scale = 0; data_fc = 0; feature_ack = 0; feature_sup = 0; misc = 0;

    case (b[0]) inside
      DLLP_T_ACK, DLLP_T_NAK: begin
        kind    = (b[0] == DLLP_T_ACK) ? DLLP_ACK : DLLP_NAK;
        seq_num = {b[2][3:0], b[3]};
      end
      DLLP_T_DL_FEATURE: begin
        kind        = DLLP_DL_FEATURE;
        feature_ack = b[1][7];
        feature_sup = {b[1][6:0], b[2], b[3]};
      end
      DLLP_T_PM_L1:      kind = DLLP_PM_ENTER_L1;
      DLLP_T_PM_L23:     kind = DLLP_PM_ENTER_L23;
      DLLP_T_PM_AS_L1:   kind = DLLP_PM_AS_REQ_L1;
      DLLP_T_PM_REQ_ACK: kind = DLLP_PM_REQ_ACK;
      DLLP_T_VENDOR, DLLP_T_NOP: begin
        kind = (b[0] == DLLP_T_NOP) ? DLLP_NOP : DLLP_VENDOR;
        misc = {b[1], b[2], b[3]};
      end
      8'b0100_0???, 8'b0101_0???, 8'b0110_0???,     // InitFC1
      8'b1100_0???, 8'b1101_0???, 8'b1110_0???,     // InitFC2
      8'b1000_0???, 8'b1001_0???, 8'b1010_0???: begin // UpdateFC
        case (b[0][7:6])
          2'b01:   kind = DLLP_INITFC1;
          2'b11:   kind = DLLP_INITFC2;
          default: kind = DLLP_UPDATEFC;
        endcase
        fc_class   = fc_class_e'(b[0][5:4]);
        vc         = b[0][2:0];
        hdr_scale  = b[1][7:6];
        hdr_fc     = {b[1][5:0], b[2][7:6]};
        data_scale = b[2][5:4];
        data_fc    = {b[2][3:0], b[3]};
      end
      default: begin
        err_msg = $sformatf("unsupported DLLP type %08b (discard, not an error)", b[0]);
        return 0;
      end
    endcase
    return 1;
  endfunction

  virtual function void do_copy(uvm_object rhs);
    pcie_dllp_item r;
    super.do_copy(rhs);
    if (!$cast(r, rhs)) `uvm_fatal("CAST", "do_copy: wrong type")
    kind = r.kind; seq_num = r.seq_num; fc_class = r.fc_class; vc = r.vc;
    hdr_scale = r.hdr_scale; hdr_fc = r.hdr_fc; data_scale = r.data_scale; data_fc = r.data_fc;
    feature_ack = r.feature_ack; feature_sup = r.feature_sup; misc = r.misc;
    crc = r.crc; corrupt_crc = r.corrupt_crc;
  endfunction

  virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    pcie_dllp_item r;
    if (!$cast(r, rhs)) return 0;
    return super.do_compare(rhs, comparer) &&
      kind == r.kind && seq_num == r.seq_num && fc_class == r.fc_class && vc == r.vc &&
      hdr_scale == r.hdr_scale && hdr_fc == r.hdr_fc &&
      data_scale == r.data_scale && data_fc == r.data_fc &&
      feature_ack == r.feature_ack && feature_sup == r.feature_sup && misc == r.misc;
  endfunction

  virtual function string convert2string();
    case (kind)
      DLLP_ACK, DLLP_NAK:
        return $sformatf("%s seq=%03h", kind.name(), seq_num);
      DLLP_INITFC1, DLLP_INITFC2, DLLP_UPDATEFC:
        return $sformatf("%s-%s vc=%0d hdr=%0d(s%0d) data=%0d(s%0d)", kind.name(),
                         fc_class.name(), vc, hdr_fc, hdr_scale, data_fc, data_scale);
      DLLP_DL_FEATURE:
        return $sformatf("%s ack=%0b sup=%06h", kind.name(), feature_ack, feature_sup);
      default:
        return kind.name();
    endcase
  endfunction

endclass
