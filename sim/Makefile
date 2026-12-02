# -----------------------------------------------------------------------------
# PCIe Gen5 DLL verification -- simulation Makefile
#
#   make SIM=vcs    TEST=pcie_m0_codec_test SEED=1
#   make SIM=xrun   TEST=...
#   make SIM=questa TEST=...
#   make vectors          # regenerate CRC golden vectors
#   make clean
# -----------------------------------------------------------------------------
SIM   ?= vcs
TEST  ?= pcie_m0_codec_test
SEED  ?= 1
VERB  ?= UVM_LOW
ARGS  ?=

PLUSARGS = +UVM_TESTNAME=$(TEST) +UVM_VERBOSITY=$(VERB) +VECTORS=vectors/crc_vectors.txt $(ARGS)

.PHONY: run vcs xrun questa vectors clean

run: $(SIM)

vcs:
	vcs -full64 -sverilog -ntb_opts uvm-1.2 -timescale=1ns/1ps \
	    -f filelist.f -top tb_top -l comp.log
	./simv $(PLUSARGS) +ntb_random_seed=$(SEED) -l sim_$(TEST)_$(SEED).log

xrun:
	xrun -64bit -sv -uvm -uvmhome CDNS-1.2 -timescale 1ns/1ps \
	    -f filelist.f -top tb_top -svseed $(SEED) $(PLUSARGS) \
	    -l sim_$(TEST)_$(SEED).log

questa:
	vlib work
	vlog -sv -timescale 1ns/1ps -f filelist.f -l comp.log
	vsim -c tb_top -sv_seed $(SEED) $(PLUSARGS) -do "run -all; quit -f" \
	    -l sim_$(TEST)_$(SEED).log

vectors:
	python3 ../scripts/pcie_crc.py --selftest --gen vectors/crc_vectors.txt --count 200

clean:
	rm -rf simv* csrc *.log *.key ucli.key vc_hdrs.h DVEfiles work transcript \
	       xcelium.d xrun.history *.vpd *.fsdb *.wlf *.shm *.vdb
