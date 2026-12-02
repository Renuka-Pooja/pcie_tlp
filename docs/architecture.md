# Architecture: DUT and Testbench

Spec: *PCI Express Base Specification Revision 5.0 Version 1.0*. Section numbers below refer to it.

## 1. What the DUT is

`pcie_dll_top` is a **PCIe Gen5 Data Link Layer** for one Port, with VC0 only.

```
             Transaction Layer side                          Physical Layer side
             (TLPs, 32-bit DW)                               (symbols, 8-bit, 1 clk = 1 Symbol Time)
                    │                                                      │
  tl_tx_* ────────► ┌────────────────────────────────────────────────────┐ ────────► phy_tx_*
                    │  TX: Seq# assign ─► LCRC ─► Retry Buffer ─► Arbiter │
                    │        ▲              REPLAY_TIMER / REPLAY_NUM    │
                    │        │ Ack/Nak                    ▲ DLLP gen     │
                    │  RX DLLP: CRC16 check ─► Ack/Nak proc, FC update    │
  tl_rx_* ◄──────── │  RX TLP : err/nullify ─► LCRC ─► Seq# check ─► fwd │ ◄──────── phy_rx_*
                    │           NEXT_RCV_SEQ, NAK_SCHEDULED, AckNak timer │
                    │  DLCMSM: Inactive ─► Feature ─► Init(FC1/FC2) ─► Active
                    └────────────────────────────────────────────────────┘
```

### Features in scope (with spec sections)

| Block | What it does | Spec |
|---|---|---|
| DLCMSM | DL_Inactive / DL_Feature / DL_Init / DL_Active, DL_Up/DL_Down | §3.2 |
| Data Link Feature Exchange | Feature DLLP, Feature Ack, Remote Feature Valid | §3.3, Table 3-1 |
| FC Init | InitFC1 / InitFC2 for P, NP, Cpl in order; FI1/FI2 flags | §3.4.1 |
| **Scaled Flow Control** (mandatory at 16 GT/s and up) | HdrScale/DataScale, 8/10/12-bit Hdr and 12/14/16-bit Data counters | §3.4.2, Tables 3-2, 3-4 |
| TX seq/LCRC | NEXT_TRANSMIT_SEQ, ACKD_SEQ, stall when ≥ 2048 outstanding | §3.6.2.1, Eq 3-1/3-2 |
| Retry buffer | Store, purge on Ack, replay oldest-first on Nak/timeout | §3.6.2.1 |
| REPLAY_TIMER | **Simplified limits** (24000 to 31000 Symbol Times, mandatory at 16 GT/s and up), hold in Recovery | §3.6.2.1 |
| REPLAY_NUM | 2-bit; rollover → retrain request + error | §3.6.2.1 |
| Nullified TLPs | Inverted LCRC, no seq increment, not stored | §3.6.2.1 |
| RX DLLP | CRC16 check, Bad DLLP, Ack/Nak flowchart, DL Protocol Error | §3.6.2.2, Fig 3-18 |
| RX TLP | Receiver error, nullified, LCRC, duplicate vs out-of-sequence, Nak scheduling | §3.6.3.1, Fig 3-19 |
| Ack scheduling | AckNak_LATENCY_TIMER vs Ack Latency Limit | §3.6.3.1, Table 3-9 |
| TX priority | Nak > Ack > FC > Replay > new TLP > other DLLPs | Impl. note in §3.6.2.2 |
| FC credits (TX gate, UpdateFC) | CREDITS_CONSUMED/LIMIT gate, UpdateFC on credit release | §2.6.1.1/2 |

### Explicitly out of scope (good to say this in an interview)
- Physical Layer: 128b/130b, framing tokens (STP/SDP/END/EDB), scrambling, equalization, LTSSM. A **PHY BFM** in the TB stands in for it.
- Flit mode (that's Gen6), VC1 to VC7, PM DLLP handshakes (they're only decoded), MR-IOV.
- Transaction Layer ordering, completion handling, ECRC checking. These belong to the TL above the DUT. The TB's TLP model still generates legal TLPs with ECRC.

## 2. Interface conventions

- **Clocking:** 1 clk = 1 Symbol Time on an x1 link. Timer limits from the spec (in Symbol Times) are used as cycle counts directly. At 32 GT/s with 128b/130b encoding, 1 Symbol Time is about 0.25 ns.
- **TL side (DW-wide):** `valid/ready/sop/eop/data[31:0]`. TLP byte 0 is `data[31:24]`. A TLP is always a whole number of DWs.
- **PHY side (byte-wide):** `valid/ready/sop/eop/data[7:0]`. `is_dllp` qualifies the packet at `sop`.
  - A transmitted TLP is: `{4'b0, seq[11:8]}`, `seq[7:0]`, TLP bytes, `LCRC[31:24]` … `LCRC[7:0]`.
  - A transmitted DLLP is 6 bytes: 4 content bytes, then `CRC[15:8]`, `CRC[7:0]`.
  - `phy_tx_nullify` at `eop` asks the PHY to end the packet with EDB.
  - `phy_rx_err` marks a Receiver Error anywhere in the packet. `phy_rx_nullified` at `eop` means the packet ended in EDB.
- **Error outputs** are 1-clock pulses: Bad TLP, Bad DLLP, Replay Timer Timeout, REPLAY_NUM Rollover, Data Link Protocol Error (§6.2 names).

## 3. Testbench (UVM)

```
                         ┌──────────────── pcie_env ────────────────────┐
                         │                                              │
 tl_tx_if ◄── tl_tx_agent (active: drives TLPs) ───┐                    │
                         │                         ▼                    │
                         │                  ┌──────────────┐            │
                         │                  │  DLL ref     │            │
                         │                  │  model +     │◄── link_agent mon
                         │                  │  scoreboard  │            │
 tl_rx_if ◄── tl_rx_agent (passive: collects) ─►└──────────────┘          │
                         │                                              │
 phy_if   ◄── link_agent (active: "link partner" BFM) ───────────────── │
                         │   - receives DUT TLPs, checks Seq#/LCRC      │
                         │   - sends Ack/Nak/UpdateFC, InitFC, Feature  │
                         │   - sends TLPs to the DUT with error injection
                         │   - error knobs: bad LCRC, bad CRC16, seq gap,
                         │     duplicate, drop Ack, nullify, rx_err     │
                         │                                              │
                         │  coverage collector,  SVA bound to DUT ports │
                         └──────────────────────────────────────────────┘
```

Key design choices:
- **Independent reference CRCs.** The TB CRCs (`tb/pkg/pcie_crc_ref.svh`) are bit-serial and checked against a separate Python model (`scripts/pcie_crc.py`). They never share code with the DUT.
- **Link partner BFM, not a second DUT.** The TB plays the far end of the link. That gives full control over Acks (delay, drop, collapse) and error injection.
- **End-to-end check:** every TLP accepted on `tl_tx` must appear exactly once, in order, at the link partner. Every good TLP the link partner sends must appear exactly once, in order, on `tl_rx`. Replays and duplicates must be invisible to the Transaction Layer.
