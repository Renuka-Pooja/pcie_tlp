// -----------------------------------------------------------------------------
// pcie_lp_driver.svh
// Link partner transmit side: drives pcie_lp_pkt bytes into the DUT receive
// stream, one byte per clock (1 Symbol Time). Also drives tx_ready, i.e. the
// partner's backpressure on the DUT's transmit stream.
// -----------------------------------------------------------------------------
class pcie_lp_driver extends uvm_driver #(pcie_lp_pkt);
  `uvm_component_utils(pcie_lp_driver)

  pcie_env_cfg        cfg;
  virtual pcie_phy_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(pcie_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("CFG", "no cfg")
    vif = cfg.phy_vif;
  endfunction

  task run_phase(uvm_phase phase);
    idle();
    vif.drv_cb.tx_ready <= 1'b0;
    fork
      drive_tx_ready();
    join_none
    forever begin
      seq_item_port.get_next_item(req);
      drive_pkt(req);
      seq_item_port.item_done();
    end
  endtask

  // Pattern: wait for the clock, then drive. Each byte is visible for one cycle.
  task drive_pkt(pcie_lp_pkt p);
    int last = p.bytes.size() - 1;
    repeat (p.idle_before) @(vif.drv_cb);
    foreach (p.bytes[i]) begin
      @(vif.drv_cb);
      vif.drv_cb.rx_valid     <= 1'b1;
      vif.drv_cb.rx_sop       <= (i == 0);
      vif.drv_cb.rx_eop       <= (i == last);
      vif.drv_cb.rx_data      <= p.bytes[i];
      vif.drv_cb.rx_is_dllp   <= p.is_dllp;
      vif.drv_cb.rx_err       <= p.rx_err && (i == p.err_pos);
      vif.drv_cb.rx_nullified <= p.nullified && (i == last);
    end
    @(vif.drv_cb);
    idle();
  endtask

  task idle();
    vif.drv_cb.rx_valid     <= 1'b0;
    vif.drv_cb.rx_sop       <= 1'b0;
    vif.drv_cb.rx_eop       <= 1'b0;
    vif.drv_cb.rx_data      <= 8'h00;
    vif.drv_cb.rx_is_dllp   <= 1'b0;
    vif.drv_cb.rx_err       <= 1'b0;
    vif.drv_cb.rx_nullified <= 1'b0;
  endtask

  task drive_tx_ready();
    forever begin
      @(vif.drv_cb);
      vif.drv_cb.tx_ready <= ($urandom_range(99, 0) < cfg.lp_tx_ready_pct);
    end
  endtask
endclass
