// Paths are relative to sim/
+incdir+../tb/pkg
+incdir+../tb/seq_items
+incdir+../tb/agents/lp
+incdir+../tb/env
+incdir+../tests

// ---- DUT ----
../rtl/pcie_dll_pkg.sv
../rtl/pcie_dll_dllp_tx.sv
../rtl/pcie_dll_dllp_rx.sv
../rtl/pcie_dll_ctrl.sv
../rtl/pcie_dll_top.sv

// ---- Interfaces (before the packages that use virtual interfaces) ----
../tb/if/pcie_phy_if.sv
../tb/if/pcie_ctrl_if.sv
../tb/if/pcie_tl_if.sv

// ---- TB ----
../tb/pkg/pcie_tb_pkg.sv
../tests/pcie_test_pkg.sv
../tb/sva/pcie_dll_sva.sv
../tb/top/tb_top.sv
