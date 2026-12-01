# Verification and engineering evidence

## Corrected UVM regression

Eight test categories at seed 20261129 plus random, serial and TX stress at seeds 13579 and 98765 give 14 runs. The final regression audit reports 14/14 PASS, zero UVM_ERROR and UVM_FATAL. See [regression index](../results/uvm_regression/Regression_Evidence_Index.csv) and [summary](../results/uvm_regression/final_uvm_summary.txt).

| Category | Evidence focus |
|---|---|
| Smoke | Basic register transactions; 16 scoreboard checks |
| Random | 6,000 checks across three seeds; scenario and baud bins |
| Serial | 324 TX/RX checks across three seeds; 18 configurations per run |
| Stress | RX errors, FIFO preservation, interrupt and recovery scenarios |
| TX stress | 768 frames across three seeds; 666 stalled APB transactions |
| Reset | Active, queued and stalled cases with recovery |
| RAL | 256 register-model checks |
| Integrated | 22 integrated checks |

The UVM sources are under [tb/uvm](../tb/uvm/). Testbenches exercise APB transactions, serial stimulus, monitoring, scoreboards and selected functional coverage. The shared common package is used by the integrated test. See the actual sources for each environment; the tests are not asserted to share an identical agent topology.

## FIFO recovery regression

The recovered existing snapshot was rerun with waveform logging on 2026-12-01. All six parameter configurations passed, including 60,000 random cycles and 60,979 total checked cycles. All 72 occupancy bins and 288 occupancy-operation cross bins were hit across these six configurations. This is FIFO-specific functional coverage, not overall IP coverage.

| Width | Depth | Checked cycles | Functional coverage |
|---:|---:|---:|---:|
| 8 | 2 | 10,043 | 100% |
| 8 | 3 | 10,058 | 100% |
| 16 | 5 | 10,084 | 100% |
| 8 | 8 | 10,125 | 100% |
| 8 | 16 | 10,235 | 100% |
| 8 | 32 | 10,434 | 100% |

[Recovered FIFO log](../results/engineering/fifo_full_waveform_20261201_220047.log) · [FIFO testbench](../tb/uart_sync_fifo_final_tb.sv) · [RTL gallery](RTL_Waveform_Gallery.md)

## Assertions and coverage

The historical consolidated checks recorded 24/24 procedural checkers and 227,212 successful evaluations; this is historical evidence. The corrected targeted closure includes 8 APB and 16 internal procedural checkers, and 10/10 active APB SVA antecedents without observed failures in that test. Selected reset/stress bins were exercised by the separate closure patch. [Patch results](../results/assertion_closure/Patch_Results.csv) · [APB SVA log](../results/assertion_closure/apb_sva/simulate.log) · [Activation detail](../results/engineering/final_assertion_closure_fixed_20261130_194908/evidence/SVA_Activation_Detail.csv).

Native code coverage is per recorded run. The reproduced smoke values are line 60.5611%, branch 38.6667%, condition 49.0566%, toggle 13.92%. These are not aggregate coverage or design sign-off. [Coverage summary](../results/portable_validation/smoke_20261129/Coverage_Summary.csv). The native merge attempt failed; [merge log](../results/engineering/native_merge_fixed_20261130_195952/merged_coverage.log). Formal harnesses exist but successful proofs are not established.

## Gapless transmitter correction

A historical extra idle bit between queued frames was reproduced. At 1 Mbaud, a deterministic 1,024-frame A/B simulation compared the original TX and corrected TX with the same stimulus.

| Metric | Original | Corrected |
|---|---:|---:|
| Received frames | 965 | 1,024 |
| Missing frames | 59 | 0 |
| Positional mismatches | 587 | 0 |
| Overrun events | 59 | 0 |
| Peak FIFO occupancy | 16 | 1 |

The corrected standalone regression checked 5,704 frames, 1,536 exhaustive payload/format combinations, 36 format transitions, 63,673 serial bits and 5,703 inter-frame gaps. A further reset/idle regression checked 67 reset positions and 128 sparse frames. The correction changes only the configurable TX relative to the preserved baseline. [A/B summary](../results/engineering/gapless_tx_candidate_20261130_182926/ab_validation_summary.txt) · [Functional summary](../results/engineering/gapless_functional_regression_20261130_183308/final_candidate_summary.txt) · [Integration summary](../results/engineering/gapless_production_integration_20261130_184323/production_integration_summary.txt).

![Gapless TX result summary (derived graphic, not a waveform)](../media/gapless_tx_verification.svg)

The nine portable functional tests reproduced expected outcomes: two historical defect demonstrations and seven corrected test passes. [Reproduction summary](../results/portable_validation/functional/Final_Reproduction_Summary.txt). The dedicated corrected TX screenshot is not established; use the logs and reproduction scripts rather than relabeling historical waveforms.

## Visual evidence and further inspection

[UVM gallery](UVM_Waveform_Gallery.md) · [RTL gallery](RTL_Waveform_Gallery.md) · [Waveform Explorer](Waveform_Explorer.md). Screenshots illustrate behavior; simulation logs establish the recorded test outcomes. Individual WDB recordings contain only logged signals.
