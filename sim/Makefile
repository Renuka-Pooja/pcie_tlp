# -----------------------------------------------------------------------------
# PCIe Gen5 DLL verification -- simulation Makefile
#
#   make SIM=vcs    TEST=pcie_link_up_test SEED=1
#   make SIM=xrun   TEST=...
#   make SIM=questa TEST=...
#   make TEST=pcie_link_up_test DEFINES="BUG_FC_ORDER"   # inject a DUT bug
#   make regress_m1       # all M1 tests, a few seeds each
#   make vectors          # regenerate CRC golden vectors
#   make clean
# -----------------------------------------------------------------------------
SIM   ?= vcs
TEST  ?= pcie_link_up_test
SEED  ?= 1
VERB  ?= UVM_LOW
ARGS  ?=
DEFINES ?=
DEFS     = $(addprefix +define+,$(DEFINES))

PLUSARGS = +UVM_TESTNAME=$(TEST) +UVM_VERBOSITY=$(VERB) +VECTORS=vectors/crc_vectors.txt $(ARGS)

.PHONY: run vcs xrun questa vectors clean regress_m1

M1_TESTS = pcie_m0_codec_test pcie_link_up_test pcie_feature_matrix_test pcie_dllp_err_test pcie_link_flap_test
M1_SEEDS = 1 2 3

run: $(SIM)

vcs:
	vcs -full64 -sverilog -ntb_opts uvm-1.2 -timescale=1ns/1ps \
	    $(DEFS) -f filelist.f -top tb_top -l comp.log
	./simv $(PLUSARGS) +ntb_random_seed=$(SEED) -l sim_$(TEST)_$(SEED).log

xrun:
	xrun -64bit -sv -uvm -uvmhome CDNS-1.2 -timescale 1ns/1ps $(DEFS) \
	    -f filelist.f -top tb_top -svseed $(SEED) $(PLUSARGS) \
	    -l sim_$(TEST)_$(SEED).log

questa:
	vlib work
	vlog -sv -timescale 1ns/1ps $(DEFS) -f filelist.f -l comp.log
	vsim -c tb_top -sv_seed $(SEED) $(PLUSARGS) -do "run -all; quit -f" \
	    -l sim_$(TEST)_$(SEED).log

regress_m1:
	@for t in $(M1_TESTS); do for s in $(M1_SEEDS); do \
	  $(MAKE) --no-print-directory $(SIM) TEST=$$t SEED=$$s > /dev/null 2>&1; \
	  if grep -q "TEST PASSED" sim_$${t}_$${s}.log; then echo "PASS $$t seed=$$s"; \
	  else echo "FAIL $$t seed=$$s  (see sim_$${t}_$${s}.log)"; fi; \
	done; done

vectors:
	python3 ../scripts/pcie_crc.py --selftest --gen vectors/crc_vectors.txt --count 100

clean:
	rm -rf simv* csrc *.log *.key ucli.key vc_hdrs.h DVEfiles work transcript \
	       xcelium.d xrun.history *.vpd *.fsdb *.wlf *.shm *.vdb
