// -----------------------------------------------------------------------------
// pcie_lp_pkt.svh
// One packet on the PHY byte stream, in either direction. The link partner
// driver sends these to the DUT; the monitor publishes them for both directions.
// The content is raw bytes; pcie_dllp_item / pcie_tlp_item interpret them.
// -----------------------------------------------------------------------------
class pcie_lp_pkt extends uvm_sequence_item;
  `uvm_object_utils(pcie_lp_pkt)

  bit              is_dllp;
  byte_q_t         bytes;

  // Driver controls (partner -> DUT)
  bit              rx_err;          // assert Receiver Error on byte err_pos
  int unsigned     err_pos;
  bit              nullified;       // end with EDB
  int unsigned     idle_before;     // idle cycles before sop

  // Filled in by the monitor
  bit              dut_to_lp;       // 1: DUT transmitted it, 0: partner transmitted it
  longint unsigned sop_cyc;
  longint unsigned eop_cyc;

  function new(string name = "pcie_lp_pkt");
    super.new(name);
  endfunction

  virtual function string convert2string();
    pcie_dllp_item d;
    string         msg, body;
    bit            bad;
    if (is_dllp) begin
      d = new("d");
      if (d.from_bytes(bytes, msg, bad)) body = d.convert2string();
      else                                body = msg;
    end else begin
      body = $sformatf("TLP %0d bytes", bytes.size());
    end
    return $sformatf("%s @%0d-%0d %s%s%s", dut_to_lp ? "DUT->LP" : "LP->DUT", sop_cyc, eop_cyc,
                     body, rx_err ? " [RX_ERR]" : "", nullified ? " [NULLIFIED]" : "");
  endfunction
endclass
