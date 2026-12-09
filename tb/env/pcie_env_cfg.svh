// -----------------------------------------------------------------------------
// pcie_env_cfg.svh
// One object holding the virtual interfaces, the DUT configuration the test
// applies, and the knobs of the link partner model. Randomized per test/seed.
// -----------------------------------------------------------------------------
class pcie_env_cfg extends uvm_object;
  `uvm_object_utils(pcie_env_cfg)

  virtual pcie_phy_if  phy_vif;
  virtual pcie_ctrl_if ctrl_vif;

  // ---------------- DUT configuration ----------------
  rand bit        dut_feature_en;       // Data Link Feature Exchange Enable
  rand bit [22:0] dut_feature_sup;      // Local Data Link Feature Supported
  bit             dut_link_disable = 0;

  // ---------------- Link partner model ----------------
  rand bit        lp_feature_en;        // partner implements/enables Feature Exchange
  rand bit [22:0] lp_feature_sup;
  rand bit [1:0]  lp_hdr_scale;         // used only when Scaled FC is active
  rand bit [1:0]  lp_data_scale;
  rand bit [7:0]  lp_hdr_fc  [3];       // credits the partner advertises (P/NP/Cpl)
  rand bit [11:0] lp_data_fc [3];
  rand bit        lp_fc_shuffle;        // send InitFC classes in random order (robustness)
  // Extra idle cycles before every partner Feature DLLP after the first.
  // 0 = fast partner. A value above DUT_RESEND_GAP + 6 forces the DUT to resend
  // its Feature DLLP after it has recorded the partner's, which is the only
  // place a wrong Feature Ack can be seen (Sec 3.3).
  rand int unsigned lp_feature_gap;

  int unsigned    lp_gap_min          = 1;     // idle cycles between partner DLLPs
  int unsigned    lp_gap_max          = 30;
  int unsigned    lp_dllp_crc_err_pct = 0;     // % of partner DLLPs with a bad CRC
  int unsigned    lp_rx_err_pct       = 0;     // % of partner DLLPs hit by a Receiver Error
  int unsigned    lp_tx_ready_pct     = 100;   // % of cycles the partner accepts DUT bytes

  int unsigned    bringup_timeout     = 20000; // cycles

  constraint c_feature {
    dut_feature_sup[22:1] == 0;               // only bit 0 (Scaled FC) is defined
    lp_feature_sup[22:1]  == 0;
    // Gen5 ports (16 GT/s+) must support Scaled FC; keep "not supported" rarer
    dut_feature_sup[0] dist {1 := 3, 0 := 1};
    lp_feature_sup[0]  dist {1 := 3, 0 := 1};
  }

  constraint c_scale {
    lp_hdr_scale  inside {[1:3]};
    lp_data_scale inside {[1:3]};
  }

  constraint c_credits {
    foreach (lp_hdr_fc[i])  lp_hdr_fc[i]  inside {[0:127]};
    foreach (lp_data_fc[i]) lp_data_fc[i] inside {[0:2047]};
  }

  constraint c_shuffle { lp_fc_shuffle dist {0 := 3, 1 := 1}; }

  constraint c_feature_gap {
    lp_feature_gap dist {0 := 1, [DUT_RESEND_GAP + 16 : 3 * DUT_RESEND_GAP] :/ 1};
  }

  function new(string name = "pcie_env_cfg");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("DUT feature_en=%0b sup=%06h | LP feature_en=%0b sup=%06h scale h/d=%0d/%0d shuffle=%0b feat_gap=%0d | errs crc=%0d%% rx=%0d%% tx_ready=%0d%%",
                     dut_feature_en, dut_feature_sup, lp_feature_en, lp_feature_sup,
                     lp_hdr_scale, lp_data_scale, lp_fc_shuffle, lp_feature_gap,
                     lp_dllp_crc_err_pct, lp_rx_err_pct, lp_tx_ready_pct);
  endfunction
endclass
