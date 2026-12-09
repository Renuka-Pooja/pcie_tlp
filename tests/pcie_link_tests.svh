// -----------------------------------------------------------------------------
// pcie_link_tests.svh  --  M1 tests: link bring-up
// -----------------------------------------------------------------------------

// Random config, one clean bring-up. Run with many seeds.
class pcie_link_up_test extends pcie_base_test;
  `uvm_component_utils(pcie_link_up_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
endclass


// Every combination of {DUT, partner} x {Feature Exchange enabled, Scaled FC
// supported}: 16 bring-ups, each followed by a link-down. Also checks that
// Link Disable holds the DUT in DL_Inactive.
class pcie_feature_matrix_test extends pcie_base_test;
  `uvm_component_utils(pcie_feature_matrix_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  task scenario();
    // Link Disable: LinkUp=1 must not take the DUT out of DL_Inactive
    cfg.dut_link_disable = 1;
    apply_dut_cfg();
    set_link(1);
    repeat (300) @(posedge cfg.phy_vif.clk);
    if (cfg.ctrl_vif.dl_state !== ST_INACTIVE)
      `uvm_error("LINKDIS", "DUT left DL_Inactive while Link Disable was set")
    set_link(0);
    repeat (10) @(posedge cfg.phy_vif.clk);
    cfg.dut_link_disable = 0;

    // 16 feature combinations x {fast, slow} partner. The slow partner makes
    // the DUT resend its Feature DLLP after recording the partner's, so the
    // Feature Ack value is actually exercised (a fast partner hides it).
    for (int i = 0; i < 32; i++) begin
      cfg.dut_feature_en     = i[0];
      cfg.lp_feature_en      = i[1];
      cfg.dut_feature_sup[0] = i[2];
      cfg.lp_feature_sup[0]  = i[3];
      cfg.lp_feature_gap     = i[4] ? 2 * DUT_RESEND_GAP : 0;
      apply_dut_cfg();
      `uvm_info("MATRIX", $sformatf("[%0d/32] %s", i + 1, cfg.convert2string()), UVM_LOW)
      bring_up();
      repeat ($urandom_range(50, 300)) @(posedge cfg.phy_vif.clk);
      link_down();
    end
  endtask
endclass


// Corrupted DLLP CRCs and Receiver Errors from the partner during bring-up.
// The link must still come up, and every bad CRC must raise Bad DLLP.
class pcie_dllp_err_test extends pcie_base_test;
  `uvm_component_utils(pcie_dllp_err_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void configure();
    cfg.lp_dllp_crc_err_pct = 25;
    cfg.lp_rx_err_pct       = 10;
    cfg.lp_tx_ready_pct     = 70;
    cfg.bringup_timeout     = 50000;
  endfunction

  task scenario();
    repeat (6) begin
      void'(cfg.randomize(dut_feature_en, lp_feature_en, dut_feature_sup, lp_feature_sup));
      apply_dut_cfg();
      bring_up();
      repeat (100) @(posedge cfg.phy_vif.clk);
      link_down();
    end
  endtask
endclass


// LinkUp drops at random points during bring-up (any state), then a final
// clean bring-up. Checks DL_Inactive entry and that stale state is cleared.
class pcie_link_flap_test extends pcie_base_test;
  `uvm_component_utils(pcie_link_flap_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void configure();
    cfg.lp_tx_ready_pct = 80;
  endfunction

  task scenario();
    repeat (25) begin
      void'(cfg.randomize(dut_feature_en, lp_feature_en, dut_feature_sup, lp_feature_sup));
      apply_dut_cfg();
      bring_up(0);                                    // don't wait for DL_Active
      repeat ($urandom_range(1, 600)) @(posedge cfg.phy_vif.clk);
      link_down($urandom_range(1, 30));
    end
    bring_up();
  endtask
endclass
