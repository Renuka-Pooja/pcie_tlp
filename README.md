# PCIe Gen5 Data Link Layer: UVM Verification Project

A self-directed project to verify a **PCI Express 5.0 Data Link Layer** (TLP sequence numbering, LCRC, retry buffer, Ack/Nak, DLLPs, Data Link Feature Exchange, Scaled Flow Control) with a constrained-random **SystemVerilog/UVM** testbench.

Reference: *PCI Express Base Specification Revision 5.0, Version 1.0* (PCI-SIG), mainly Chapter 2 (Transaction Layer) and Chapter 3 (Data Link Layer). The spec itself is licensed by PCI-SIG and is **not** in this repo. Code comments cite section and table numbers.

## Why the Data Link Layer?
The DLL is where PCIe guarantees reliable, in-order delivery over a lossy link. It's dense with corner cases that make good verification problems: 12-bit sequence wraparound, duplicate vs out-of-sequence detection, replay timing, Nak suppression, REPLAY_NUM rollover, and credit counter modulo arithmetic. Gen5-relevant features covered:
- **Data Link Feature Exchange** (DL_Feature state) and **Scaled Flow Control**, which is mandatory for 16 GT/s and above (§3.3, §3.4.2)
- **Simplified REPLAY_TIMER limits**, mandatory for 16 GT/s and above (§3.6.2.1)
- Ack latency limits for 8 GT/s and above (Table 3-9)
- 10-bit Tags in the TLP model (§2.2.6.2)

## Repository layout
```
docs/
  architecture.md          DUT block diagram, interfaces, TB architecture
  verification_plan.md     features → checks → coverage → tests (with spec refs)
rtl/
  pcie_dll_top.sv          DUT top
  pcie_dll_ctrl.sv         DLCMSM + Data Link Feature Exchange + FC init
  pcie_dll_dllp_tx.sv      DLLP serializer (+ CRC16)
  pcie_dll_dllp_rx.sv      DLLP receive + CRC16 check (Bad DLLP)
  pcie_dll_pkg.sv          RTL types and CRC (never imported by the TB)
tb/
  if/                      pcie_phy_if (PHY side), pcie_ctrl_if (cfg/status), pcie_tl_if
  pkg/                     TB package, types, reference CRCs
  seq_items/               pcie_tlp_item (Ch.2 rules as constraints), pcie_dllp_item
  agents/lp/               link partner agent: pkt, driver, monitor, sequencer, reactive seqs
  env/                     env cfg, bring-up reference checker, env
  sva/pcie_dll_sva.sv      port-level assertions + cover properties (bound to the DUT)
  top/tb_top.sv
tests/                     base test + M0/M1 tests
scripts/
  pcie_crc.py              independent Python golden CRC model + vector generator
  edaplayground_bundle.sh  builds the EDA Playground upload files
sim/
  Makefile, filelist.f, vectors/crc_vectors.txt
```

## Running

**Option A: EDA Playground (free, in the browser, full UVM)**
```
./scripts/edaplayground_bundle.sh                         # clean DUT
DEFINES="BUG_FC_ORDER" ./scripts/edaplayground_bundle.sh  # DUT with an injected bug
```
This writes 5 files to `build/edaplayground/`. On edaplayground.com: paste `testbench.sv` into the left pane and `design.sv` into the right pane, and add `pcie_tb_pkg.sv`, `pcie_test_pkg.sv` and `crc_vectors.txt` with "+". Select **UVM 1.2** and **Synopsys VCS**, set compile options to `-timescale=1ns/1ps`, and set run options to `+UVM_TESTNAME=<test>`.

**Option B: licensed simulator**
```
cd sim
make SIM=vcs     TEST=pcie_link_up_test SEED=1
make SIM=xrun    TEST=pcie_feature_matrix_test
make SIM=questa  TEST=pcie_dllp_err_test
make TEST=pcie_link_up_test DEFINES="BUG_FC_ORDER"
make regress_m1
```

## Tests
| Test | What it does |
|---|---|
| `pcie_m0_codec_test` | No DUT. CRC references vs Python vectors, TLP/DLLP pack/unpack, error detection. Needs `+VECTORS=crc_vectors.txt` |
| `pcie_link_up_test` | Random DUT/partner config, one bring-up to DL_Active |
| `pcie_feature_matrix_test` | All 16 combinations of Feature Exchange enable × Scaled FC support on both sides, each with a fast and a slow partner (32 bring-ups); Link Disable |
| `pcie_dllp_err_test` | 25% bad DLLP CRCs, 10% Receiver Errors, TX backpressure; Bad DLLP count must match |
| `pcie_link_flap_test` | LinkUp drops at random points during bring-up, then a clean bring-up |

## Injected DUT bugs (prove the TB catches them)
Each bug is a compile-time define in the RTL. The TB must report it: the test ends with `*** TEST FAILED ***`, raised by the check listed below. If a test fails because of a different check, the bug was caught by accident. If it passes, the TB has a hole.

**Running:** on EDA Playground, add the define to the compile options, e.g. `-timescale=1ns/1ps +define+BUG_FC_ORDER`. Locally, use `make TEST=<test> DEFINES="BUG_FC_ORDER"`. Inject one bug at a time.

| Define | Bug (RTL) | Test run | Expected errors (UVM ID: message) |
|---|---|---|---|
| `BUG_DLLP_CRC` | CRC16 seed `FFFE` instead of `FFFF` (`pcie_dll_pkg.sv`). Breaks every DLLP the DUT sends and rejects every DLLP it receives | `pcie_link_up_test` | `TX`: DUT sent an invalid DLLP: DLLP CRC mismatch got 3156 exp e929 (Feature DLLP, Ack=0, Supported=000001h)<br>`TIMEOUT`: DUT did not reach ST_ACTIVE<br>`BADDLLP`: Bad DLLP errors: expected 0, DUT reported N |
| `BUG_FEATURE_ACK` | Feature Ack always 0 in transmitted Feature DLLPs (`pcie_dll_ctrl.sv`) | `pcie_feature_matrix_test` | `FEATURE`: Feature Ack=0 although remote Feature DLLP was received @N<br>(slow-partner rows with Feature Exchange on both sides) |
| `BUG_FC_ORDER` | InitFC sets sent as P, Cpl, NP (`pcie_dll_ctrl.sv`) | `pcie_link_up_test` | `FCINIT`: DLLP_INITFC1-FC_CPL sent, expected FC_NP (order must be P, NP, Cpl) |
| `BUG_FI1_EARLY` | FI1 set from P and NP only, so FC_INIT2 starts before the Cpl credits are recorded (`pcie_dll_ctrl.sv`) | `pcie_link_up_test` | `FCINIT`: FC_INIT1 -> FC_INIT2 before InitFC values recorded for all of P/NP/Cpl (have 011) |
| `BUG_DLUP_EARLY` | DL_Up reported for all of DL_Init, including FC_INIT1 (`pcie_dll_ctrl.sv`) | `pcie_link_up_test` | `DLUP`: dl_up=1 on entry to DL_Init (FC_INIT1 must report DL_Down)<br>`TX`: DLLP_INITFC1 sent in ST_INIT/dl_up=1 |
| `BUG_NO_CLEAR` | Remote Feature Supported info not cleared in DL_Inactive, so it survives link-down (`pcie_dll_ctrl.sv`) | `pcie_feature_matrix_test` | `FEATURE`: Feature Ack=1 before any Feature DLLP was received<br>`SCALEDFC`: InitFC scale fields don't match the Scaled FC state, when the partner's support changed between link-ups |

**Which tests can catch each bug:**

| Define | link_up | feature_matrix | dllp_err | link_flap |
|---|---|---|---|---|
| `BUG_DLLP_CRC` | ✅ | ✅ | ✅ | ✅ |
| `BUG_FEATURE_ACK` | ⚠️ needs a slow partner and Feature Exchange on both sides | ✅ | ⚠️ | ⚠️ |
| `BUG_FC_ORDER` | ✅ | ✅ | ✅ | ✅ |
| `BUG_FI1_EARLY` | ✅ | ✅ | ✅ | ✅ |
| `BUG_DLUP_EARLY` | ✅ | ✅ | ✅ | ✅ |
| `BUG_NO_CLEAR` | ❌ only one bring-up | ✅ | ⚠️ needs Feature Exchange on both sides | ⚠️ |

✅ fails every run · ⚠️ fails only when the random config hits it · ❌ cannot catch it

**Lesson from `BUG_FEATURE_ACK`:** with the first partner model, this bug passed every test. The partner answered back-to-back, so the DUT left DL_Feature before it ever had to resend its Feature DLLP, the only DLLP where Ack=1 is required. The checker was correct, but the stimulus never reached the case. Adding a slow-partner mode (`lp_feature_gap`) closed the hole. The checker summary now reports `Feature Ack=1: N` so you can see the case was exercised.

## Milestones
| # | Deliverable | Status |
|---|---|---|
| M0 | Project setup, TLP/DLLP items, reference CRCs + Python golden model, codec self-test | ✅ passing on VCS X-2025.06 (EDA Playground) |
| M1 | DUT: DLCMSM, Feature Exchange, FC init, DLLP TX/RX. TB: interfaces, link-partner agent + reactive partner model, bring-up checker, SVA, 4 tests, 6 injectable bugs | ✅ all tests pass on VCS (EDA Playground) |
| M2 | DUT TX path: Seq#, LCRC, retry buffer, Ack/Nak processing, REPLAY_TIMER/NUM. TL TX agent, scoreboard + replay tests | ⬜ |
| M3 | DUT RX path: LCRC/seq checks, duplicate/out-of-seq, Nak scheduling, Ack latency. Error-injection tests | ⬜ |
| M4 | Flow-control credit gate + UpdateFC, Scaled FC (all scale factors) | ⬜ |
| M5 | Functional coverage, SVA, bug-injection campaign (`+define+BUG_*`), regression script, coverage report | ⬜ |
| M6 (stretch) | Gen6 Flit-mode notes / comparison | ⬜ |

## Verification approach (summary)
- The **link partner BFM** plays the other end of the link: it Acks or Naks the DUT's TLPs, sends TLPs and DLLPs to the DUT, and injects errors (bad LCRC/CRC16, sequence gaps, duplicates, nullified TLPs, receiver errors, dropped or delayed Acks).
- The **scoreboard** checks end-to-end delivery: every TLP arrives exactly once and in order, and replays and duplicates are invisible to the Transaction Layer. It's backed by a reference model of the §3.6 counters (NEXT_TRANSMIT_SEQ, ACKD_SEQ, REPLAY_NUM, NEXT_RCV_SEQ, NAK_SCHEDULED).
- **CRC independence:** the DUT's parallel CRC is checked against a bit-serial SV model, which is itself checked against a separate Python model.
- See [docs/verification_plan.md](docs/verification_plan.md) for the full feature, check and coverage mapping.
