// -----------------------------------------------------------------------------
// pcie_m0_codec_test
// Milestone 0 self-check: needs no DUT. Proves the TB's foundation is correct
// before any DUT is checked against it.
//
//  1. CRC reference functions match the independent Python golden model.
//  2. Random TLPs survive to_bytes() -> from_bytes() unchanged (all kinds).
//  3. ECRC corruption is detected; Length/TD mismatch is flagged as malformed.
//  4. Random DLLPs survive a round trip; corrupted DLLP CRC is detected.
//
// Plusargs: +VECTORS=<path>  (default: crc_vectors.txt)
//           +NUM_ITEMS=<n>   (default: 2000)
// -----------------------------------------------------------------------------
class pcie_m0_codec_test extends uvm_test;
  `uvm_component_utils(pcie_m0_codec_test)

  int unsigned num_items = 2000;
  int unsigned kind_hits[tlp_kind_e];

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    void'($value$plusargs("NUM_ITEMS=%d", num_items));
    check_crc_vectors();
    check_tlp_roundtrip();
    check_tlp_errors();
    check_dllp_roundtrip();
    phase.drop_objection(this);
  endtask

  // ---------------------------------------------------------------------------
  function void check_crc_vectors();
    string       path = "crc_vectors.txt";
    string       kind;
    int          fd, n, nvec, nfail;
    bit [31:0]   exp, got;
    bit [7:0]    v;
    byte_q_t     d;
    string       line;

    void'($value$plusargs("VECTORS=%s", path));
    fd = $fopen(path, "r");
    if (fd == 0) begin
      `uvm_fatal("VEC", $sformatf("cannot open %s (generate with scripts/pcie_crc.py --gen)", path))
    end

    while (!$feof(fd)) begin
      if ($fscanf(fd, "%s", kind) != 1) break;
      if (kind == "#") begin void'($fgets(line, fd)); continue; end
      void'($fscanf(fd, "%d %h", n, exp));
      d.delete();
      repeat (n) begin void'($fscanf(fd, "%h", v)); d.push_back(v); end
      case (kind)
        "LCRC": got = pcie_lcrc(d);
        "DCRC": got = {16'h0, pcie_dllp_crc(d)};
        "ECRC": got = pcie_ecrc(d);
        default: `uvm_fatal("VEC", $sformatf("bad vector kind '%s'", kind))
      endcase
      nvec++;
      if (got != exp) begin
        nfail++;
        if (nfail <= 5) `uvm_error("CRC", $sformatf("%s n=%0d exp %08h got %08h", kind, n, exp, got))
      end
    end
    $fclose(fd);
    if (nvec == 0) `uvm_fatal("VEC", "no vectors read")
    `uvm_info("CRC", $sformatf("CRC vectors: %0d checked, %0d failed", nvec, nfail), UVM_LOW)
  endfunction

  // ---------------------------------------------------------------------------
  function void check_tlp_roundtrip();
    pcie_tlp_item a, b;
    byte_q_t      bytes;
    string        msg;

    a = pcie_tlp_item::type_id::create("a");
    b = pcie_tlp_item::type_id::create("b");
    repeat (num_items) begin
      if (!a.randomize()) `uvm_fatal("RAND", "pcie_tlp_item randomize failed")
      kind_hits[a.kind]++;
      bytes = a.to_bytes();
      if (bytes.size() != a.size_bytes())
        `uvm_error("TLP", $sformatf("size %0d != size_bytes() %0d : %s", bytes.size(), a.size_bytes(), a.convert2string()))
      if (!b.from_bytes(bytes, msg))
        `uvm_error("TLP", $sformatf("decode failed (%s) : %s", msg, a.convert2string()))
      else if (!a.compare(b))
        `uvm_error("TLP", $sformatf("roundtrip mismatch\n  sent: %s\n  got : %s", a.convert2string(), b.convert2string()))
    end
    foreach (kind_hits[k])
      `uvm_info("TLP", $sformatf("  %-11s x %0d", k.name(), kind_hits[k]), UVM_LOW)
    if (kind_hits.size() != 12)
      `uvm_error("TLP", $sformatf("only %0d of 12 TLP kinds generated", kind_hits.size()))
    `uvm_info("TLP", $sformatf("TLP roundtrip: %0d items done", num_items), UVM_LOW)
  endfunction

  // ---------------------------------------------------------------------------
  function void check_tlp_errors();
    pcie_tlp_item a, b;
    byte_q_t      bytes;
    string        msg;

    a = pcie_tlp_item::type_id::create("a");
    b = pcie_tlp_item::type_id::create("b");

    // Corrupted ECRC must be detected
    repeat (100) begin
      a.c_no_err.constraint_mode(0);
      if (!a.randomize() with { td == 1; corrupt_ecrc == 1; })
        `uvm_fatal("RAND", "randomize failed")
      a.c_no_err.constraint_mode(1);
      bytes = a.to_bytes();
      if (b.from_bytes(bytes, msg))
        `uvm_error("ECRC", $sformatf("corrupted ECRC not detected: %s", a.convert2string()))
    end

    // Dropping the last payload DW must be flagged (Length mismatch -> Malformed)
    repeat (100) begin
      if (!a.randomize() with { kind == TLP_MWR; td == 0; })
        `uvm_fatal("RAND", "randomize failed")
      bytes = a.to_bytes();
      repeat (4) void'(bytes.pop_back());
      if (b.from_bytes(bytes, msg))
        `uvm_error("MALF", "truncated MWr not flagged as malformed")
    end
    `uvm_info("TLP", "TLP error-detection checks done", UVM_LOW)
  endfunction

  // ---------------------------------------------------------------------------
  function void check_dllp_roundtrip();
    pcie_dllp_item a, b;
    byte_q_t       bytes;
    string         msg;
    bit            bad_crc;

    a = pcie_dllp_item::type_id::create("a");
    b = pcie_dllp_item::type_id::create("b");
    repeat (num_items) begin
      if (!a.randomize()) `uvm_fatal("RAND", "pcie_dllp_item randomize failed")
      bytes = a.to_bytes();
      if (!b.from_bytes(bytes, msg, bad_crc))
        `uvm_error("DLLP", $sformatf("decode failed (%s) : %s", msg, a.convert2string()))
      else if (!a.compare(b))
        `uvm_error("DLLP", $sformatf("mismatch sent %s got %s", a.convert2string(), b.convert2string()))
    end

    repeat (200) begin
      a.c_no_err.constraint_mode(0);
      if (!a.randomize() with { corrupt_crc == 1; })
        `uvm_fatal("RAND", "randomize failed")
      a.c_no_err.constraint_mode(1);
      bytes = a.to_bytes();
      void'(b.from_bytes(bytes, msg, bad_crc));
      if (!bad_crc) `uvm_error("DLLP", "corrupted DLLP CRC not detected")
    end
    `uvm_info("DLLP", $sformatf("DLLP roundtrip: %0d items done", num_items), UVM_LOW)
  endfunction

  // ---------------------------------------------------------------------------
  function void report_phase(uvm_phase phase);
    uvm_report_server rs = uvm_report_server::get_server();
    if (rs.get_severity_count(UVM_ERROR) + rs.get_severity_count(UVM_FATAL) == 0)
      `uvm_info("RESULT", "*** TEST PASSED ***", UVM_NONE)
    else
      `uvm_info("RESULT", "*** TEST FAILED ***", UVM_NONE)
  endfunction

endclass
