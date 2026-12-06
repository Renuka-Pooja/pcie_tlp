// -----------------------------------------------------------------------------
// pcie_env.svh
//   lp  : link partner agent (active) on the PHY side
//   chk : bring-up reference checker
// M2+: TL agents and the end-to-end TLP scoreboard are added here.
// -----------------------------------------------------------------------------
class pcie_env extends uvm_env;
  `uvm_component_utils(pcie_env)

  pcie_env_cfg     cfg;
  pcie_lp_agent    lp;
  pcie_dll_checker chk;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(pcie_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("CFG", "no cfg")
    uvm_config_db#(pcie_env_cfg)::set(this, "*", "cfg", cfg);
    lp  = pcie_lp_agent::type_id::create("lp", this);
    chk = pcie_dll_checker::type_id::create("chk", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    lp.mon.ap_dut_tx.connect(chk.dut_tx_imp);
    lp.mon.ap_dut_rx.connect(chk.dut_rx_imp);
  endfunction
endclass
