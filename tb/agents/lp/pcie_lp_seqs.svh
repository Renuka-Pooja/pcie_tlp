// -----------------------------------------------------------------------------
// pcie_lp_seqs.svh  --  link partner sequences
// -----------------------------------------------------------------------------

// Base: helpers to send a DLLP with optional error injection.
class pcie_lp_base_seq extends uvm_sequence #(pcie_lp_pkt);
  `uvm_object_utils(pcie_lp_base_seq)
  `uvm_declare_p_sequencer(pcie_lp_sequencer)

  pcie_env_cfg cfg;
  bit          stop_req;            // set by the test; seq ends after the current packet

  function new(string name = "pcie_lp_base_seq");
    super.new(name);
  endfunction

  task pre_body();
    cfg = p_sequencer.cfg;
  endtask

  // allow_err = 0 forces a clean DLLP regardless of the cfg error knobs
  task send_dllp(pcie_dllp_item d, bit allow_err = 1, int unsigned extra_idle = 0);
    pcie_lp_pkt p = pcie_lp_pkt::type_id::create("p");
    if (allow_err) d.corrupt_crc = ($urandom_range(99, 0) < cfg.lp_dllp_crc_err_pct);
    p.is_dllp     = 1;
    p.bytes       = d.to_bytes();
    p.idle_before = $urandom_range(cfg.lp_gap_max, cfg.lp_gap_min) + extra_idle;
    if (allow_err && $urandom_range(99, 0) < cfg.lp_rx_err_pct) begin
      p.rx_err  = 1;
      p.err_pos = $urandom_range(5, 0);
    end
    start_item(p);
    finish_item(p);
    `uvm_info("LP", $sformatf("sent %s%s%s", d.convert2string(),
              d.corrupt_crc ? " [BAD CRC]" : "", p.rx_err ? " [RX_ERR]" : ""), UVM_HIGH)
  endtask
endclass


// -----------------------------------------------------------------------------
// pcie_lp_link_up_seq
// The partner's side of link bring-up, written straight from the spec:
//   [DL_Feature]  Sec 3.3   send Feature DLLPs (Ack = "remote valid"), exit on
//                           InitFC1 or a Feature DLLP with Ack set
//   [FC_INIT1]    Sec 3.4.1 send InitFC1 P,NP,Cpl; FI1 once all 3 recorded
//   [FC_INIT2]              send InitFC2 P,NP,Cpl; FI2 on InitFC2 / UpdateFC
//   [DL_Active]             send UpdateFCs (gives the DUT its FI2 too)
// It reacts to what the DUT transmits, read from p_sequencer.dut_tx_fifo.
// -----------------------------------------------------------------------------
class pcie_lp_link_up_seq extends pcie_lp_base_seq;
  `uvm_object_utils(pcie_lp_link_up_seq)

  typedef enum {LP_FEATURE, LP_INIT1, LP_INIT2, LP_ACTIVE} lp_state_e;

  lp_state_e   st;
  bit          rmt_valid;           // got the DUT's Feature Supported
  bit [22:0]   rmt_sup;
  bit [2:0]    fc_rec;              // FI1 tracking
  int unsigned idx;                 // position in the current InitFC set
  fc_class_e   set_order[3];
  int unsigned post_active_sets = 4;
  int unsigned n_feat_sent;         // Feature DLLPs sent in this bring-up

  function new(string name = "pcie_lp_link_up_seq");
    super.new(name);
  endfunction

  task body();
    p_sequencer.dut_tx_fifo.flush();          // ignore anything from a previous link-up
    goto(cfg.lp_feature_en ? LP_FEATURE : LP_INIT1);

    while (st != LP_ACTIVE && !stop_req) begin
      drain();
      if (st == LP_ACTIVE) break;
      send_next();
    end

    // Active: UpdateFC sets, kept clean so the DUT reliably sees its FI2
    for (int n = 0; n < post_active_sets && !stop_req; n++)
      for (int c = 0; c < 3 && !stop_req; c++)
        send_dllp(make_fc(DLLP_UPDATEFC, fc_class_e'(c)), 0);
  endtask

  function void goto(lp_state_e s);
    if (s != st) `uvm_info("LP", $sformatf("partner -> %s", s.name()), UVM_MEDIUM)
    st  = s;
    idx = 0;
    new_set_order();
  endfunction

  function void new_set_order();
    set_order = '{FC_P, FC_NP, FC_CPL};
    if (cfg.lp_fc_shuffle) set_order.shuffle();
  endfunction

  // Process every DLLP the DUT has sent since the last call
  task drain();
    pcie_lp_pkt    p;
    pcie_dllp_item d;
    string         msg;
    bit            bad;
    while (p_sequencer.dut_tx_fifo.try_get(p)) begin
      if (!p.is_dllp) continue;
      d = pcie_dllp_item::type_id::create("d");
      if (!d.from_bytes(p.bytes, msg, bad)) continue;   // checker reports bad CRCs
      case (st)
        LP_FEATURE: begin
          if (d.kind == DLLP_DL_FEATURE) begin
            if (!rmt_valid) begin rmt_valid = 1; rmt_sup = d.feature_sup; end
            if (d.feature_ack) goto(LP_INIT1);
          end else if (d.kind == DLLP_INITFC1 && d.vc == 0) begin
            goto(LP_INIT1);
          end
        end
        LP_INIT1: begin
          if (d.kind inside {DLLP_INITFC1, DLLP_INITFC2} && d.vc == 0) begin
            fc_rec[d.fc_class] = 1;
            if (fc_rec == 3'b111) goto(LP_INIT2);
          end
        end
        LP_INIT2: begin
          if (d.kind inside {DLLP_INITFC2, DLLP_UPDATEFC} && d.vc == 0) goto(LP_ACTIVE);
        end
        default: ;
      endcase
    end
  endtask

  function bit scaled_fc();
    return cfg.lp_feature_en && cfg.lp_feature_sup[0] && rmt_valid && rmt_sup[0];
  endfunction

  function pcie_dllp_item make_fc(dllp_kind_e k, fc_class_e c);
    pcie_dllp_item d = pcie_dllp_item::type_id::create("d");
    d.kind       = k;
    d.fc_class   = c;
    d.vc         = 0;
    d.hdr_scale  = scaled_fc() ? cfg.lp_hdr_scale  : 2'b00;
    d.data_scale = scaled_fc() ? cfg.lp_data_scale : 2'b00;
    d.hdr_fc     = cfg.lp_hdr_fc[c];
    d.data_fc    = cfg.lp_data_fc[c];
    return d;
  endfunction

  task send_next();
    pcie_dllp_item d;
    int unsigned   extra = 0;
    case (st)
      LP_FEATURE: begin
        d = pcie_dllp_item::type_id::create("d");
        d.kind        = DLLP_DL_FEATURE;
        d.feature_ack = rmt_valid;
        d.feature_sup = cfg.lp_feature_sup;
        // Slow partner: the first Feature DLLP (Ack=0) goes out at once, the
        // rest wait lp_feature_gap. The DUT then has to resend its own Feature
        // DLLP, now with Ack=1, before the partner's Ack lets it leave.
        if (n_feat_sent++ > 0) extra = cfg.lp_feature_gap;
      end
      LP_INIT1, LP_INIT2: begin
        d = make_fc(st == LP_INIT1 ? DLLP_INITFC1 : DLLP_INITFC2, set_order[idx]);
        if (++idx == 3) begin idx = 0; new_set_order(); end
      end
      default: return;
    endcase
    send_dllp(d, 1, extra);
  endtask
endclass
