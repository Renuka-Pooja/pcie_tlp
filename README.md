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
  architecture.md        DUT block diagram, interfaces, TB architecture
  verification_plan.md   features → checks → coverage → tests (with spec refs)
rtl/
  pcie_dll_top.sv        DUT (interface defined; implementation from M1)
tb/
  pkg/pcie_tb_pkg.sv     TB package
  pkg/pcie_types.svh     enums, DLLP encodings, seq-number math
  pkg/pcie_crc_ref.svh   reference LCRC / ECRC / DLLP CRC16 (bit-serial)
  seq_items/             pcie_tlp_item (Ch.2 rules as constraints), pcie_dllp_item
  top/tb_top.sv
tests/                   UVM tests
scripts/
  pcie_crc.py            independent Python golden CRC model + vector generator
  edaplayground_bundle.sh
sim/
  Makefile, filelist.f, vectors/crc_vectors.txt
```

## Running

**Option A: EDA Playground (free, in the browser, full UVM)**
```
./scripts/edaplayground_bundle.sh
```
This writes 3 files to `build/edaplayground/`: `testbench.sv` (the whole TB, all files inlined), `design.sv` and `crc_vectors.txt`. On edaplayground.com: paste `testbench.sv` into the left pane and `design.sv` into the right pane, add `crc_vectors.txt` with "+", select **UVM 1.2** and **Synopsys VCS**, and set run options to `+UVM_TESTNAME=pcie_m0_codec_test +VECTORS=crc_vectors.txt`.

**Option B: licensed simulator**
```
cd sim
make SIM=vcs     TEST=pcie_m0_codec_test SEED=1
make SIM=xrun    TEST=pcie_m0_codec_test
make SIM=questa  TEST=pcie_m0_codec_test
```

**Golden model (Python 3, no dependencies)**
```
python3 scripts/pcie_crc.py --selftest    # checks LCRC == Ethernet CRC-32 residue
cd sim && make vectors                     # regenerate vectors
```

## Milestones
| # | Deliverable | Status |
|---|---|---|
| M0 | Project setup, TLP/DLLP items, reference CRCs + Python golden model, codec self-test | ✅ passing on VCS X-2025.06 (EDA Playground) |
| M1 | DUT: DLCMSM, Feature Exchange, FC init. TB: interfaces, PHY link-partner agent, TL agents, env | ⬜ |
| M2 | DUT TX path: Seq#, LCRC, retry buffer, Ack/Nak processing, REPLAY_TIMER/NUM. Scoreboard + replay tests | ⬜ |
| M3 | DUT RX path: LCRC/seq checks, duplicate/out-of-seq, Nak scheduling, Ack latency. Error-injection tests | ⬜ |
| M4 | Flow-control credit gate + UpdateFC, Scaled FC (all scale factors) | ⬜ |
| M5 | Functional coverage, SVA, bug-injection campaign (`+define+BUG_*`), regression script, coverage report | ⬜ |
| M6 (stretch) | Gen6 Flit-mode notes / comparison | ⬜ |

## Verification approach (summary)
- The **link partner BFM** plays the other end of the link: it Acks or Naks the DUT's TLPs, sends TLPs and DLLPs to the DUT, and injects errors (bad LCRC/CRC16, sequence gaps, duplicates, nullified TLPs, receiver errors, dropped or delayed Acks).
- The **scoreboard** checks end-to-end delivery: every TLP arrives exactly once and in order, and replays and duplicates are invisible to the Transaction Layer. It's backed by a reference model of the §3.6 counters (NEXT_TRANSMIT_SEQ, ACKD_SEQ, REPLAY_NUM, NEXT_RCV_SEQ, NAK_SCHEDULED).
- **CRC independence:** the DUT's parallel CRC is checked against a bit-serial SV model, which is itself checked against a separate Python model.
- See [docs/verification_plan.md](docs/verification_plan.md) for the full feature, check and coverage mapping.
