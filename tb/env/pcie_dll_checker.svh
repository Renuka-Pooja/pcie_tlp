// -----------------------------------------------------------------------------
// pcie_dll_checker.svh
// Reference checker for link bring-up (M1): DLCMSM, Feature Exchange, FC init.
//
// How it works
//   * Every clock it records the DUT state (dl_state, dl_up), LinkUp and config
//     in a cycle-indexed history.
//   * Packets the partner sent (ap_dut_rx) become "events". A DLLP whose last
//     byte is in cycle e is processed by the DUT in cycle e+1 (registered RX
//     check). The checker interprets it with the DUT state of that cycle, the
//     same way the spec rules do, and records which exit conditions are now true.
//   * When the DUT changes state, the checker asks: was this transition allowed
//     by the spec, given the events so far?  (safety)
//   * When an exit condition has been true for MAX_LAT cycles and the DUT still
//     hasn't moved, it reports that too.  (liveness)
//   * Every DLLP the DUT transmits (ap_dut_tx) is checked for CRC, type vs the
//     state it was sent in, InitFC order, Feature Ack, scale fields and values.
//
// Spec: Sec 3.2.1 (DLCMSM), 3.3 (Feature Exchange), 3.4.1/3.4.2 (FC init),
//       3.5 (DLLP formats), 3.6.2.2 (Bad DLLP)
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_dut_tx)
`uvm_analysis_imp_decl(_dut_rx)

class pcie_dll_checker extends uvm_component;
  `uvm_component_utils(pcie_dll_checker)

  uvm_analysis_imp_dut_tx #(pcie_lp_pkt, pcie_dll_checker) dut_tx_imp;
  uvm_analysis_imp_dut_rx #(pcie_lp_pkt, pcie_dll_checker) dut_rx_imp;

  pcie_env_cfg cfg;

  localparam int unsigned MAX_LAT  = 4;     // allowed reaction latency (cycles)
  localparam int unsigned HIST_LEN = 2000;  // cycles of history kept

  // ---------------- Cycle history ----------------
  dl_state_e   st_h [longint unsigned];
  bit          up_h [longint unsigned];
  bit          lu_h [longint unsigned];     // phy LinkUp
  bit          fen_h[longint unsigned];     // cfg_dl_feature_en
  bit          dis_h[longint unsigned];     // cfg_link_disable
  longint unsigned last_cyc;
  bit          have_prev;

  pcie_lp_pkt  rx_q[$];                     // partner -> DUT, pending
  pcie_lp_pkt  tx_q[$];                     // DUT -> partner, pending

  // ---------------- Reference model of what the DUT has seen ----------------
  bit              m_rmt_valid;             // Remote Data Link Feature Supported Valid
  bit [22:0]       m_rmt_sup;
  longint unsigned m_rmt_cyc;
  bit              feat_exit;               // Feature exit condition seen
  longint unsigned feat_exit_cyc;
  bit [2:0]        fi1_rec;
  bit              fi1;                     // FI1 flag
  longint unsigned fi1_cyc;
  bit              fi2;                     // FI2 flag
  longint unsigned fi2_cyc;
  longint unsigned inactive_ready_cyc;      // first cycle Inactive could have been left
  bit              inactive_ready;

  // DUT transmit ordering
  int              tx_phase;                // 1 Feature, 2 FC_INIT1, 3 FC_INIT2
  int unsigned     tx_next_cls;
  longint unsigned tx_epoch;                // DL_Init entry cycle of the last checked InitFC
  longint unsigned init_entry_q[$];         // recent DL_Init entry cycles

  // ---------------- Statistics ----------------
  int unsigned exp_bad_dllp, act_bad_dllp;
  int unsigned n_dut_dllp, n_lp_dllp, n_transitions, n_active;
  int unsigned n_dut_feat_ack;            // DUT Feature DLLPs sent with Ack=1
  int unsigned n_scaled_active, n_scaled_inactive;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    dut_tx_imp = new("dut_tx_imp", this);
    dut_rx_imp = new("dut_rx_imp", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(pcie_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("CFG", "no cfg")
  endfunction

  function void write_dut_rx(pcie_lp_pkt p); rx_q.push_back(p); endfunction
  function void write_dut_tx(pcie_lp_pkt p); tx_q.push_back(p); endfunction

  // ===========================================================================
  task run_phase(uvm_phase phase);
    longint unsigned c;
    forever begin
      @(cfg.phy_vif.mon_cb);
      if (!cfg.phy_vif.rst_n) begin have_prev = 0; continue; end

      c        = cfg.phy_vif.mon_cb.cyc;
      st_h[c]  = dl_state_e'(cfg.ctrl_vif.mon_cb.dl_state);
      up_h[c]  = cfg.ctrl_vif.mon_cb.dl_up;
      lu_h[c]  = cfg.phy_vif.mon_cb.link_up;
      fen_h[c] = cfg.ctrl_vif.mon_cb.cfg_dl_feature_en;
      dis_h[c] = cfg.ctrl_vif.mon_cb.cfg_link_disable;
      if (cfg.ctrl_vif.mon_cb.err_bad_dllp) act_bad_dllp++;

      if (have_prev) begin
        process_rx_events(c - 1);
        process_tx_pkts();
        check_transition(c);
        check_liveness(c);
      end
      have_prev = 1;
      last_cyc  = c;
      if (c >= HIST_LEN) begin
        st_h.delete(c - HIST_LEN); up_h.delete(c - HIST_LEN); lu_h.delete(c - HIST_LEN);
        fen_h.delete(c - HIST_LEN); dis_h.delete(c - HIST_LEN);
      end
    end
  endtask

  // ===========================================================================
  // Partner -> DUT DLLPs whose processing cycle (eop+1) is <= upto
  function void process_rx_events(longint unsigned upto);
    while (rx_q.size() > 0 && rx_q[0].eop_cyc + 1 <= upto)
      apply_rx(rx_q.pop_front());
  endfunction

  function void apply_rx(pcie_lp_pkt p);
    pcie_dllp_item   d;
    string           msg;
    bit              bad_crc, ok;
    longint unsigned e = p.eop_cyc + 1;          // cycle the DUT FSM sees it
    dl_state_e       s;

    if (!p.is_dllp) return;
    if (!st_h.exists(p.eop_cyc) || !st_h.exists(e)) return;   // during reset
    n_lp_dllp++;
    // Discarded without a DLL error: Receiver Error, bad framing, or DL_Inactive
    if (p.rx_err || p.bytes.size() != 6 || st_h[p.eop_cyc] == ST_INACTIVE) return;

    d  = pcie_dllp_item::type_id::create("d");
    ok = d.from_bytes(p.bytes, msg, bad_crc);
    if (bad_crc) begin exp_bad_dllp++; return; end
    if (!ok || !lu_h[e]) return;                 // unsupported type / link dropping

    s = st_h[e];
    case (s)
      ST_FEATURE: begin
        if (d.kind == DLLP_DL_FEATURE) begin
          if (!m_rmt_valid) begin
            m_rmt_valid = 1; m_rmt_sup = d.feature_sup; m_rmt_cyc = e;
          end
          if (d.feature_ack) set_flag(feat_exit, feat_exit_cyc, e);
        end else if (d.kind == DLLP_INITFC1 && d.vc == 0) begin
          set_flag(feat_exit, feat_exit_cyc, e);
        end
      end
      ST_INIT: begin
        if (!up_h[e]) begin
          if (d.kind inside {DLLP_INITFC1, DLLP_INITFC2} && d.vc == 0) begin
            fi1_rec[d.fc_class] = 1;
            if (fi1_rec == 3'b111) set_flag(fi1, fi1_cyc, e);
          end
        end else if (d.kind inside {DLLP_INITFC2, DLLP_UPDATEFC} && d.vc == 0) begin
          set_flag(fi2, fi2_cyc, e);
        end
      end
      default: ;
    endcase
  endfunction

  function void set_flag(ref bit f, ref longint unsigned fc, input longint unsigned e);
    if (!f) begin f = 1; fc = e; end
  endfunction

  // ===========================================================================
  // State transitions (safety)
  function void check_transition(longint unsigned c);
    dl_state_e p = st_h[c-1], s = st_h[c];
    bit        pu = up_h[c-1], u = up_h[c];

    // Invariants (Sec 3.2): DL_Down in Inactive/Feature/FC_INIT1, DL_Up in FC_INIT2/Active
    if (s inside {ST_INACTIVE, ST_FEATURE} && u)
      `uvm_error("DLUP", $sformatf("dl_up=1 in %s", s.name()))
    if (s == ST_ACTIVE && !u)
      `uvm_error("DLUP", "dl_up=0 in DL_Active")

    if (p != s) begin
      n_transitions++;
      `uvm_info("CHK", $sformatf("@%0d DUT %s -> %s", c, p.name(), s.name()), UVM_MEDIUM)
      if (s == ST_INACTIVE) begin
        if (lu_h[c-1]) `uvm_error("DLCMSM", $sformatf("%s -> DL_Inactive while LinkUp=1", p.name()))
      end else if (!lu_h[c-1]) begin
        `uvm_error("DLCMSM", $sformatf("%s -> %s while LinkUp=0", p.name(), s.name()))
      end else begin
        case (p)
          ST_INACTIVE: begin
            if (dis_h[c-1])
              `uvm_error("DLCMSM", "left DL_Inactive while Link Disable is set")
            if (s != (fen_h[c-1] ? ST_FEATURE : ST_INIT))
              `uvm_error("DLCMSM", $sformatf("DL_Inactive -> %s but Feature Exchange Enable=%0b",
                                              s.name(), fen_h[c-1]))
          end
          ST_FEATURE: begin
            if (s != ST_INIT)
              `uvm_error("DLCMSM", $sformatf("illegal DL_Feature -> %s", s.name()))
            else if (!feat_exit)
              `uvm_error("FEATURE", "left DL_Feature without InitFC1 / MRInit / Feature DLLP with Ack")
          end
          ST_INIT: begin
            if (s != ST_ACTIVE)
              `uvm_error("DLCMSM", $sformatf("illegal DL_Init -> %s", s.name()))
            else if (!fi2)
              `uvm_error("FCINIT", "DL_Init -> DL_Active without FI2 (no InitFC2/UpdateFC/TLP received)")
          end
          default:
            `uvm_error("DLCMSM", $sformatf("illegal %s -> %s", p.name(), s.name()))
        endcase
      end

      // Entering a state resets the bookkeeping for it
      if (p == ST_INACTIVE) begin m_rmt_valid = 0; m_rmt_sup = 0; end   // cleared in Inactive
      if (s == ST_FEATURE) feat_exit = 0;
      if (s == ST_INIT) begin fi1_rec = 0; fi1 = 0; fi2 = 0; end
      // Remember when each DL_Init period started; check_tx uses it to restart
      // the P, NP, Cpl order (see init_epoch()).
      if (s == ST_INIT && p != ST_INIT) begin
        init_entry_q.push_back(c);
        if (init_entry_q.size() > 32) void'(init_entry_q.pop_front());
      end
      if (s == ST_ACTIVE) begin
        n_active++;
        if (scaled_expected()) n_scaled_active++; else n_scaled_inactive++;
        `uvm_info("CHK", $sformatf("@%0d link up: DL_Active (Scaled FC %s)", c,
                  scaled_expected() ? "active" : "not active"), UVM_LOW)
      end
      if (s == ST_INACTIVE) inactive_ready = 0;
    end

    // DL_Init starts in FC_INIT1, which reports DL_Down
    if (s == ST_INIT && p != ST_INIT && u)
      `uvm_error("DLUP", "dl_up=1 on entry to DL_Init (FC_INIT1 must report DL_Down)")

    // FC_INIT1 -> FC_INIT2 shows up as dl_up rising inside DL_Init
    if (s == ST_INIT && p == ST_INIT && u && !pu) begin
      if (!fi1)
        `uvm_error("FCINIT", $sformatf("FC_INIT1 -> FC_INIT2 before InitFC values recorded for all of P/NP/Cpl (have %03b)", fi1_rec))
    end
  endfunction

  // ===========================================================================
  // Exit conditions that were true for too long (liveness)
  function void check_liveness(longint unsigned c);
    dl_state_e s = st_h[c];
    case (s)
      ST_INACTIVE: begin
        if (lu_h[c] && !dis_h[c]) begin
          if (!inactive_ready) begin inactive_ready = 1; inactive_ready_cyc = c; end
          else if (c > inactive_ready_cyc + MAX_LAT) begin
            `uvm_error("DLCMSM", "stuck in DL_Inactive with LinkUp=1 and link enabled")
            inactive_ready_cyc = c;
          end
        end else inactive_ready = 0;
      end
      ST_FEATURE: if (feat_exit && c > feat_exit_cyc + MAX_LAT) begin
        `uvm_error("FEATURE", "Feature exit condition met but DUT stayed in DL_Feature")
        feat_exit_cyc = c;
      end
      ST_INIT: begin
        if (!up_h[c] && fi1 && c > fi1_cyc + MAX_LAT) begin
          `uvm_error("FCINIT", "FI1 set but DUT stayed in FC_INIT1")
          fi1_cyc = c;
        end
        if (up_h[c] && fi2 && c > fi2_cyc + MAX_LAT) begin
          `uvm_error("FCINIT", "FI2 set but DUT stayed in FC_INIT2")
          fi2_cyc = c;
        end
      end
      default: ;
    endcase
  endfunction

  function bit scaled_expected();
    return cfg.dut_feature_sup[0] && m_rmt_valid && m_rmt_sup[0];
  endfunction

  // ===========================================================================
  // DLLPs the DUT transmitted
  function void process_tx_pkts();
    while (tx_q.size() > 0) check_tx(tx_q.pop_front());
  endfunction

  // Entry cycle of the DL_Init period that contains cycle a
  function longint unsigned init_epoch(longint unsigned a);
    for (int i = init_entry_q.size() - 1; i >= 0; i--)
      if (init_entry_q[i] <= a) return init_entry_q[i];
    return 0;
  endfunction

  function void check_tx(pcie_lp_pkt p);
    pcie_dllp_item   d;
    string           msg;
    bit              bad_crc;
    longint unsigned a = p.sop_cyc - 1;          // cycle the DUT committed to it
    dl_state_e       s;
    bit              u;
    int              phase;
    bit [1:0]        exp_hs, exp_ds;
    bit [7:0]        exp_h;
    bit [11:0]       exp_d;
    fc_class_e       exp_cls;

    if (!p.is_dllp) begin
      `uvm_error("TX", "DUT transmitted a TLP, but TLP transmit is not implemented yet (M1)")
      return;
    end
    n_dut_dllp++;
    d = pcie_dllp_item::type_id::create("d");
    if (!d.from_bytes(p.bytes, msg, bad_crc)) begin
      `uvm_error("TX", $sformatf("DUT sent an invalid DLLP: %s", msg))
      return;
    end
    if (!st_h.exists(a)) return;
    s = st_h[a];
    u = up_h[a];

    case (d.kind)
      DLLP_DL_FEATURE: begin
        phase = 1;
        if (d.feature_ack) n_dut_feat_ack++;
        if (s != ST_FEATURE)
          `uvm_error("TX", $sformatf("Feature DLLP sent in %s", s.name()))
        if (d.feature_sup != cfg.dut_feature_sup)
          `uvm_error("FEATURE", $sformatf("Feature Supported %06h != local %06h", d.feature_sup, cfg.dut_feature_sup))
        // Feature Ack must equal Remote Feature Supported Valid (Sec 3.3)
        if (d.feature_ack && !(m_rmt_valid && m_rmt_cyc < a))
          `uvm_error("FEATURE", "Feature Ack=1 before any Feature DLLP was received")
        if (!d.feature_ack && m_rmt_valid && a > m_rmt_cyc)
          `uvm_error("FEATURE", $sformatf("Feature Ack=0 although remote Feature DLLP was received @%0d", m_rmt_cyc))
      end
      DLLP_INITFC1, DLLP_INITFC2: begin
        phase = (d.kind == DLLP_INITFC1) ? 2 : 3;
        if (!(s == ST_INIT && u == (phase == 3)))
          `uvm_error("TX", $sformatf("%s sent in %s/dl_up=%0b", d.kind.name(), s.name(), u))
        if (d.vc != 0) `uvm_error("FCINIT", $sformatf("%s for VC%0d", d.kind.name(), d.vc))
        // Order within a set: P, NP, Cpl (Sec 3.4.1). A new set starts on every
        // FC_INIT1 -> FC_INIT2 change and every new DL_Init period. Cutting a
        // set short is legal: Sec 3.4.1 exits FC_INIT1/FC_INIT2 on FI1/FI2
        // alone, so a partial set from the previous period must not carry
        // over. The period is taken from the DLLP's commit cycle `a`, not from
        // "now": a DLLP committed in DL_Init can still be on the wire after
        // the link has dropped.
        if (phase != tx_phase || init_epoch(a) != tx_epoch) tx_next_cls = 0;
        tx_epoch = init_epoch(a);
        exp_cls = fc_class_e'(tx_next_cls);
        if (d.fc_class != exp_cls)
          `uvm_error("FCINIT", $sformatf("%s-%s sent, expected %s (order must be P, NP, Cpl)",
                     d.kind.name(), d.fc_class.name(), exp_cls.name()))
        tx_next_cls = (d.fc_class + 1) % 3;
        // Scale fields (Sec 3.4.2) and advertised values
        exp_hs = scaled_expected() ? DUT_ADV_HDR_SCALE  : 2'b00;
        exp_ds = scaled_expected() ? DUT_ADV_DATA_SCALE : 2'b00;
        case (d.fc_class)
          FC_P:    begin exp_h = DUT_ADV_PH;   exp_d = DUT_ADV_PD;   end
          FC_NP:   begin exp_h = DUT_ADV_NPH;  exp_d = DUT_ADV_NPD;  end
          default: begin exp_h = DUT_ADV_CPLH; exp_d = DUT_ADV_CPLD; end
        endcase
        if (d.hdr_scale != exp_hs || d.data_scale != exp_ds)
          `uvm_error("SCALEDFC", $sformatf("%s scales h/d=%0d/%0d, expected %0d/%0d (Scaled FC %s)",
                     d.convert2string(), d.hdr_scale, d.data_scale, exp_hs, exp_ds,
                     scaled_expected() ? "active" : "not active"))
        if (d.hdr_fc != exp_h || d.data_fc != exp_d)
          `uvm_error("FCINIT", $sformatf("%s advertises hdr=%0d data=%0d, expected %0d/%0d",
                     d.convert2string(), d.hdr_fc, d.data_fc, exp_h, exp_d))
      end
      default: begin
        phase = 0;
        `uvm_error("TX", $sformatf("unexpected DLLP from DUT during bring-up: %s", d.convert2string()))
      end
    endcase
    tx_phase = phase;
  endfunction

  // ===========================================================================
  function void check_phase(uvm_phase phase);
    if (exp_bad_dllp != act_bad_dllp)
      `uvm_error("BADDLLP", $sformatf("Bad DLLP errors: expected %0d, DUT reported %0d",
                 exp_bad_dllp, act_bad_dllp))
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("CHK", $sformatf({"summary: %0d link-ups (%0d with Scaled FC, %0d without), ",
              "%0d state transitions, DLLPs DUT->LP %0d (Feature Ack=1: %0d), LP->DUT %0d, Bad DLLP %0d"},
              n_active, n_scaled_active, n_scaled_inactive, n_transitions,
              n_dut_dllp, n_dut_feat_ack, n_lp_dllp, act_bad_dllp), UVM_LOW)
  endfunction
endclass
