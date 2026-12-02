# Verification Plan: PCIe Gen5 Data Link Layer

Spec: PCIe Base Spec 5.0 v1.0. Status: **P** = planned, **I** = in progress, **D** = done.

Each feature has a checker (SB = scoreboard/ref model, SVA = assertion), coverage, and the tests that hit it.

## F1: Data Link Control & Management State Machine (§3.2)

| ID | Requirement | Check | Coverage | Test | St |
|---|---|---|---|---|---|
| F1.1 | Reset → DL_Inactive; Retry buffer discarded; NEXT_TRANSMIT_SEQ=0, ACKD_SEQ=FFFh, NEXT_RCV_SEQ=0 | SB | — | link_up_basic | P |
| F1.2 | Inactive → Feature only if feature supported+enabled, link not disabled, LinkUp=1 | SVA | cfg_dl_feature_en × LinkUp | link_up_basic, feature_disabled | P |
| F1.3 | Inactive → Init when feature exchange not supported/disabled | SVA | ″ | feature_disabled | P |
| F1.4 | Any state → Inactive when LinkUp=0 | SVA | state × LinkUp drop | link_down_random | P |
| F1.5 | DL_Down reported in Inactive/Feature/FC_INIT1; DL_Up in FC_INIT2/Active | SVA | — | all | P |
| F1.6 | No TLP accepted from TL while not DL_Active (blocked in Feature/Init) | SVA | — | link_up_basic | P |
| F1.7 | Received TLPs while DL_Down: may discard, must not Ack | SB | — | early_tlp | P |

## F2: Data Link Feature Exchange (§3.3), new in 4.0/5.0

| ID | Requirement | Check | Coverage | Test | St |
|---|---|---|---|---|---|
| F2.1 | Feature DLLP sends Local Feature Supported; Feature Ack = Remote Valid | SB | ack 0→1 | feature_exchange | P |
| F2.2 | Feature DLLP repeated at least every 34 µs (excluding Recovery) | SVA (timer) | — | feature_slow_partner | P |
| F2.3 | First received Feature DLLP recorded; later ones not overwrite | SB | 1 vs N received | feature_exchange | P |
| F2.4 | Exit on: InitFC1 received / MRInit received / Feature DLLP with Ack=1 | SB | exit reason (3 bins) | feature_exit_* | P |
| F2.5 | Scaled FC active only when bit0 set on both sides | SB | local × remote bit0 | scaled_fc_matrix | P |

## F3: Flow Control Init & Scaled FC (§3.4, §3.4.2)

| ID | Requirement | Check | Coverage | Test | St |
|---|---|---|---|---|---|
| F3.1 | InitFC1 sent in order P, NP, Cpl; repeated at least every 34 µs | SB + SVA | — | fc_init_basic | P |
| F3.2 | FI1 set only after P, NP and Cpl values all recorded → FC_INIT2 | SB | partner order permutations | fc_init_order | P |
| F3.3 | InitFC2 sent in order; FI2 on InitFC2 / any TLP / UpdateFC | SB | FI2 cause (3 bins) | fc_init_fi2_* | P |
| F3.4 | FC_INIT2 ignores received credit values | SB | — | fc_init_values_change | P |
| F3.5 | HdrScale/DataScale = 00 when Scaled FC not active, 01/10/11 when active | SVA | scale × class | scaled_fc_matrix | P |
| F3.6 | Received values with scale 10/11 shifted (<<2, <<4) | SB | scale bins | scaled_fc_matrix | P |

## F4: TX: Sequence Number, LCRC, Retry (§3.6.2.1)

| ID | Requirement | Check | Coverage | Test | St |
|---|---|---|---|---|---|
| F4.1 | Seq# = NEXT_TRANSMIT_SEQ, 4 reserved bits = 0, increments mod 4096 | SB | seq wrap 4095→0 | seq_wrap | P |
| F4.2 | LCRC correct per Table 3-6 mapping | SB (ref CRC) | TLP size bins | all | P |
| F4.3 | Stall TL when (NTS − ACKD_SEQ) mod 4096 ≥ 2048 | SB + SVA | hit stall | ack_starve | P |
| F4.4 | Nullified TLP: inverted LCRC, seq not incremented, not in retry buffer | SB | — | tx_nullify (if DUT supports) | P |
| F4.5 | Replay on Nak: oldest-first, original order, all unacked TLPs | SB | replay length bins | nak_random | P |
| F4.6 | REPLAY_NUM++ per replay; reset on forward-progress Ack/Nak | SB | 0..3 | nak_storm | P |
| F4.7 | REPLAY_NUM 11b→00b: retrain request + error, wait for retrain | SB + SVA | — | replay_rollover | P |
| F4.8 | REPLAY_TIMER: start at end of TLP, restart on forward-progress Ack, hold in Recovery, reset when nothing outstanding | SB (timer model) | — | ack_delay_sweep | P |
| F4.9 | Timeout within 24000 to 31000 Symbol Times (Simplified limits; ext_synch 80000 to 100000) | SB | ext_synch 0/1 | replay_timeout | P |
| F4.10 | Ack/Nak during replay: TLP in flight completes; collapsing allowed | SB | ack-during-replay | ack_during_replay | P |
| F4.11 | Ack/Nak processing per Fig 3-18 (purge, ACKD_SEQ, reset counters) | SB | Ack vs Nak × progress/no-progress | ack_nak_random | P |
| F4.12 | Ack/Nak with seq not outstanding and ≠ ACKD_SEQ → DL Protocol Error, discard | SB | — | bad_acknak_seq | P |
| F4.13 | Ack = ACKD_SEQ with nothing outstanding is **not** an error | SB | — | idle_ack | P |

## F5: RX DLLP Handling (§3.6.2.2)

| ID | Requirement | Check | Coverage | Test | St |
|---|---|---|---|---|---|
| F5.1 | Bad CRC16 → discard + Bad DLLP | SB | DLLP type × corrupted | dllp_crc_err | P |
| F5.2 | Receiver error during DLLP → discard, no DLL error | SB | — | phy_rx_err | P |
| F5.3 | Unsupported type → silent discard | SB | reserved encodings | dllp_reserved | P |
| F5.4 | NOP / Vendor discarded; PM passed on | SB | — | dllp_misc | P |

## F6: RX TLP Handling (§3.6.3.1, Fig 3-19)

| ID | Requirement | Check | Coverage | Test | St |
|---|---|---|---|---|---|
| F6.1 | Good TLP: strip Seq#/LCRC, forward, NEXT_RCV_SEQ++, clear NAK_SCHEDULED | SB | — | all | P |
| F6.2 | Receiver error → discard; Nak if not already scheduled | SB | — | phy_rx_err | P |
| F6.3 | Nullified + inverted LCRC → silent discard | SB | — | rx_nullify | P |
| F6.4 | Nullified with non-inverted LCRC → Bad TLP + Nak | SB | — | rx_nullify_bad | P |
| F6.5 | Bad LCRC → Bad TLP + Nak (once) | SB | — | lcrc_err | P |
| F6.6 | Duplicate (NRS − seq mod 4096 ≤ 2048) → discard + Ack | SB | — | rx_duplicate | P |
| F6.7 | Out of sequence → Bad TLP + Nak (once) | SB | gap size bins | rx_seq_gap | P |
| F6.8 | Only one Nak until a good TLP clears NAK_SCHEDULED | SB | consecutive bad TLPs | err_burst | P |
| F6.9 | Ack/Nak carry NEXT_RCV_SEQ − 1 | SB | — | all | P |
| F6.10 | Ack sent within Ack Latency Limit after a forwarded TLP | SVA/SB | — | ack_latency | P |
| F6.11 | No duplicate / out-of-order TLP ever reaches TL | SB | — | all | P |

## F7: Flow Control Credits (§2.6.1)

| ID | Requirement | Check | Coverage | Test | St |
|---|---|---|---|---|---|
| F7.1 | TX gate: (LIMIT − (CONSUMED + req)) mod 2^N ≤ 2^(N−1) | SB | class × hdr/data × blocked | fc_starve | P |
| F7.2 | Infinite credits (advertised 0) never block | SB | — | fc_infinite | P |
| F7.3 | Credit consumption per Table 2-43 | SB | TLP kind | all | P |
| F7.4 | UpdateFC sent when credits released from 0 / below MPS | SB | — | fc_update | P |
| F7.5 | Counter wrap at 2^N for each scale | SB | wrap × scale | fc_wrap | P |

## Error injection matrix (link partner BFM knobs)

| Knob | Direction | Expect |
|---|---|---|
| `corrupt_lcrc` | partner → DUT | Bad TLP, Nak, then replay recovers |
| `seq_gap` / `seq_dup` | partner → DUT | Bad TLP + Nak / silent drop + Ack |
| `rx_err` / `nullify` | partner → DUT | Nak / silent drop |
| `corrupt_dllp_crc` | partner → DUT | Bad DLLP, no state change |
| `drop_ack` / `delay_ack` | partner → DUT | replay timeout, then recovery |
| `nak_always` | partner → DUT | REPLAY_NUM rollover, retrain |
| `bad_acknak_seq` | partner → DUT | DL Protocol Error |
| `link_down` | PHY status | DL_Inactive, buffers flushed |

## Sign-off criteria
- All tests pass over at least 50 seeds each. Zero UVM_ERRORs, zero unexpected SVA failures.
- 100% functional coverage on F1 to F7, with any waivers documented.
- Every row above has at least one test that is shown to fail when a related bug is injected into the DUT (`+define+BUG_*`).
