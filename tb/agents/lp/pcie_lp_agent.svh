// -----------------------------------------------------------------------------
// pcie_lp_agent.svh  --  link partner agent (sequencer + driver + monitor)
//
// The sequencer owns an analysis FIFO fed by the monitor with everything the
// DUT transmits. Reactive sequences (e.g. pcie_lp_link_up_seq) read it to
// decide what to send next, like a real link partner's Data Link Layer.
// -----------------------------------------------------------------------------
class pcie_lp_sequencer extends uvm_sequencer #(pcie_lp_pkt);
  `uvm_component_utils(pcie_lp_sequencer)

  pcie_env_cfg                         cfg;
  uvm_tlm_analysis_fifo #(pcie_lp_pkt) dut_tx_fifo;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    dut_tx_fifo = new("dut_tx_fifo", this);
    if (!uvm_config_db#(pcie_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("CFG", "no cfg")
  endfunction
endclass


class pcie_lp_agent extends uvm_agent;
  `uvm_component_utils(pcie_lp_agent)

  pcie_lp_sequencer sqr;
  pcie_lp_driver    drv;
  pcie_lp_monitor   mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    mon = pcie_lp_monitor::type_id::create("mon", this);
    sqr = pcie_lp_sequencer::type_id::create("sqr", this);
    drv = pcie_lp_driver::type_id::create("drv", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    drv.seq_item_port.connect(sqr.seq_item_export);
    mon.ap_dut_tx.connect(sqr.dut_tx_fifo.analysis_export);
  endfunction
endclass
