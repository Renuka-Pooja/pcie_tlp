// -----------------------------------------------------------------------------
// pcie_base_test.svh
// Builds the env, randomizes the cfg, and provides link-control helpers:
//   apply_dut_cfg()  drive the DUT config pins (only while the link is down)
//   bring_up()       start the partner model, raise LinkUp, wait for DL_Active
//   link_down()      stop the partner, drop LinkUp, wait for DL_Inactive
// Tests override configure() and scenario().
// -----------------------------------------------------------------------------
class pcie_base_test extends uvm_test;
  `uvm_component_utils(pcie_base_test)

  pcie_env            env;
  pcie_env_cfg        cfg;
  pcie_lp_link_up_seq lp_seq;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    cfg = pcie_env_cfg::type_id::create("cfg");
    if (!uvm_config_db#(virtual pcie_phy_if)::get(this, "", "phy_vif", cfg.phy_vif))
      `uvm_fatal("VIF", "phy_vif not set")
    if (!uvm_config_db#(virtual pcie_ctrl_if)::get(this, "", "ctrl_vif", cfg.ctrl_vif))
      `uvm_fatal("VIF", "ctrl_vif not set")
    if (!cfg.randomize()) `uvm_fatal("RAND", "cfg randomize failed")
    configure();
    `uvm_info("CFG", cfg.convert2string(), UVM_LOW)
    uvm_config_db#(pcie_env_cfg)::set(this, "env", "cfg", cfg);
    env = pcie_env::type_id::create("env", this);
    uvm_top.set_timeout(10ms, 0);
  endfunction

  // Hook: tests adjust cfg here (after randomize)
  virtual function void configure();
  endfunction

  // Hook: test stimulus
  virtual task scenario();
    bring_up();
  endtask

  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    cfg.phy_vif.link_up     = 1'b0;
    cfg.phy_vif.in_recovery = 1'b0;
    apply_dut_cfg();
    wait (cfg.phy_vif.rst_n === 1'b1);
    repeat (5) @(posedge cfg.phy_vif.clk);
    scenario();
    repeat (200) @(posedge cfg.phy_vif.clk);      // drain
    phase.drop_objection(this);
  endtask

  // ---------------------------------------------------------------------------
  task apply_dut_cfg();
    if (cfg.phy_vif.link_up === 1'b1)
      `uvm_warning("CFG", "changing DUT config while LinkUp=1")
    cfg.ctrl_vif.cfg_dl_feature_en     = cfg.dut_feature_en;
    cfg.ctrl_vif.cfg_local_feature_sup = cfg.dut_feature_sup;
    cfg.ctrl_vif.cfg_ext_synch         = 1'b0;
    cfg.ctrl_vif.cfg_link_disable      = cfg.dut_link_disable;
  endtask

  task set_link(bit up);
    @(posedge cfg.phy_vif.clk);
    cfg.phy_vif.link_up <= up;
  endtask

  // Start the partner and raise LinkUp. With wait_active=1, fail if the DUT
  // doesn't reach DL_Active within cfg.bringup_timeout cycles.
  task bring_up(bit wait_active = 1);
    lp_seq = pcie_lp_link_up_seq::type_id::create("lp_seq");
    fork
      lp_seq.start(env.lp.sqr);
    join_none
    set_link(1);
    if (wait_active) wait_state(ST_ACTIVE, cfg.bringup_timeout);
  endtask

  task link_down(int unsigned hold_cycles = 20);
    if (lp_seq != null) begin
      lp_seq.stop_req = 1;
      lp_seq.wait_for_sequence_state(UVM_FINISHED);
    end
    set_link(0);
    wait_state(ST_INACTIVE, 10);
    repeat (hold_cycles) @(posedge cfg.phy_vif.clk);
  endtask

  task wait_state(dl_state_e s, int unsigned timeout);
    for (int i = 0; i < timeout; i++) begin
      @(posedge cfg.phy_vif.clk);
      if (cfg.ctrl_vif.dl_state === s) return;
    end
    begin
      dl_state_e now = dl_state_e'(cfg.ctrl_vif.dl_state);
      `uvm_error("TIMEOUT", $sformatf("DUT did not reach %s within %0d cycles (now %s) | %s",
                 s.name(), timeout, now.name(), cfg.convert2string()))
    end
  endtask

  // ---------------------------------------------------------------------------
  function void report_phase(uvm_phase phase);
    uvm_report_server rs = uvm_report_server::get_server();
    if (rs.get_severity_count(UVM_ERROR) + rs.get_severity_count(UVM_FATAL) == 0)
      `uvm_info("RESULT", "*** TEST PASSED ***", UVM_NONE)
    else
      `uvm_info("RESULT", "*** TEST FAILED ***", UVM_NONE)
  endfunction
endclass
