// -----------------------------------------------------------------------------
// pcie_lp_monitor.svh
// Watches both PHY byte streams and rebuilds whole packets.
//   ap_dut_tx : packets the DUT transmitted   (sampled when tx_valid && tx_ready)
//   ap_dut_rx : packets the partner sent to the DUT (sampled when rx_valid)
// Also flags framing violations (sop/eop) on the DUT transmit side.
// -----------------------------------------------------------------------------
class pcie_lp_monitor extends uvm_monitor;
  `uvm_component_utils(pcie_lp_monitor)

  uvm_analysis_port #(pcie_lp_pkt) ap_dut_tx;
  uvm_analysis_port #(pcie_lp_pkt) ap_dut_rx;

  pcie_env_cfg        cfg;
  virtual pcie_phy_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap_dut_tx = new("ap_dut_tx", this);
    ap_dut_rx = new("ap_dut_rx", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(pcie_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("CFG", "no cfg")
    vif = cfg.phy_vif;
  endfunction

  task run_phase(uvm_phase phase);
    fork
      collect_dut_tx();
      collect_dut_rx();
    join
  endtask

  // sop_cyc is the cycle the sop byte was first *presented* (valid), even if
  // the partner held tx_ready low; that is when the DUT committed to the packet.
  task collect_dut_tx();
    pcie_lp_pkt      p;
    bit              in_pkt, sop_pending;
    longint unsigned sop_first;
    forever begin
      @(vif.mon_cb);
      if (!vif.rst_n) begin in_pkt = 0; sop_pending = 0; continue; end
      if (vif.mon_cb.tx_valid && vif.mon_cb.tx_sop && !in_pkt && !sop_pending) begin
        sop_pending = 1;
        sop_first   = vif.mon_cb.cyc;
      end
      if (!(vif.mon_cb.tx_valid && vif.mon_cb.tx_ready)) continue;

      if (vif.mon_cb.tx_sop) begin
        if (in_pkt) `uvm_error("FRAMING", "DUT TX: sop before previous packet's eop")
        p           = pcie_lp_pkt::type_id::create("dut_tx_pkt");
        p.dut_to_lp = 1;
        p.is_dllp   = vif.mon_cb.tx_is_dllp;
        p.sop_cyc   = sop_first;
        sop_pending = 0;
        in_pkt      = 1;
      end else if (!in_pkt) begin
        `uvm_error("FRAMING", "DUT TX: data byte outside a packet")
        continue;
      end

      p.bytes.push_back(vif.mon_cb.tx_data);

      if (vif.mon_cb.tx_eop) begin
        p.nullified = vif.mon_cb.tx_nullify;
        p.eop_cyc   = vif.mon_cb.cyc;
        in_pkt      = 0;
        `uvm_info("MON", p.convert2string(), UVM_HIGH)
        ap_dut_tx.write(p);
      end
    end
  endtask

  task collect_dut_rx();
    pcie_lp_pkt p;
    bit         in_pkt;
    forever begin
      @(vif.mon_cb);
      if (!vif.rst_n) begin in_pkt = 0; continue; end
      if (!vif.mon_cb.rx_valid) continue;

      if (vif.mon_cb.rx_sop) begin
        p           = pcie_lp_pkt::type_id::create("dut_rx_pkt");
        p.dut_to_lp = 0;
        p.is_dllp   = vif.mon_cb.rx_is_dllp;
        p.sop_cyc   = vif.mon_cb.cyc;
        in_pkt      = 1;
      end else if (!in_pkt) continue;

      p.bytes.push_back(vif.mon_cb.rx_data);
      if (vif.mon_cb.rx_err) begin
        p.rx_err  = 1;
        p.err_pos = p.bytes.size() - 1;
      end

      if (vif.mon_cb.rx_eop) begin
        p.nullified = vif.mon_cb.rx_nullified;
        p.eop_cyc   = vif.mon_cb.cyc;
        in_pkt      = 0;
        `uvm_info("MON", p.convert2string(), UVM_HIGH)
        ap_dut_rx.write(p);
      end
    end
  endtask
endclass
