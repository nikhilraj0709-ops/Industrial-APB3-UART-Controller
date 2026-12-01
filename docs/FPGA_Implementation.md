# FPGA Implementation and PPA Analysis

## Implementation Configuration

| Parameter | Configuration |
|---|---|
| FPGA | Spartan-7 xc7s50csga324-1 |
| Board | Boolean Board |
| Tool | Vivado 2025.1 |
| Software build | 6140274 |
| System clock | 100 MHz |
| IP top | uart_apb_irq_prog |
| Board top | uart_boolean_demo |
| Revision | Corrected gapless TX |
| TX FIFO depth | 16 |
| RX FIFO depth | 16 |
| Implementation date | 2026-11-30 |

## Post-route Timing

| Metric | Result |
|---|---:|
| Setup WNS | +1.808 ns |
| Hold WHS | +0.024 ns |
| Setup TNS | 0.000 ns |
| Hold THS | 0.000 ns |
| Pulse width slack | +3.750 ns |
| Setup failing endpoints | 0/914 |
| Hold failing endpoints | 0/914 |
| Unrouted nets | 0 |

All user-specified timing constraints were met.
The critical setup data path delay is 8.194 ns.
Logic delay is 2.746 ns and routing delay is 5.448 ns.

## Resource Utilization

| Resource | Post-synthesis | Post-route |
|---|---:|---:|
| Slice LUTs | 429 | 411 |
| Logic LUTs | 413 | 397 |
| Memory LUTs | 16 | 14 |
| Flip-flops | 289 | 293 |
| BRAM | 0 | 0 |
| DSP | 0 | 0 |
| Latches | 0 | 0 |

Post-route LUT utilization: 1.26%.
Post-route flip-flop utilization: 0.45%.

Resource figures include the UART controller and board demonstration wrapper.

## Estimated Power

| Component | Estimate |
|---|---:|
| Total on-chip power | 77 mW |
| Static power | 72 mW |
| Dynamic power | 5 mW |

Vectorless Vivado estimation; overall confidence level is Low.
No simulation activity file was supplied.
These figures are not measured board power.

## Physical Hardware Validation

Corrected revision at 115200 baud, 8N1.

| TX bytes | RX bytes | Missing | Result |
|---:|---:|---:|---|
| 512 | 512 | 0 | PASS |
| 4096 | 4096 | 0 | PASS |
| 32768 | 32749 | 19 | FAIL |

The 512-byte and 4096-byte transfers were byte-exact.
The sustained 32 KiB transfer exhibited a remaining overrun limitation.
Its root cause is unresolved.

## Engineering Qualifications

- Post-route DRC violations: 0.
- Methodology warnings: 36 TIMING-18 warnings.
- Missing input delay constraints: 7 ports.
- Missing output delay constraints: 27 ports in check_timing.
- Unconstrained internal endpoints: 0.
- External unconstrained inputs are skipped by report_cdc.
- Complete external-interface timing and CDC sign-off are not claimed.
- Formal proof and merged native coverage closure are not established.
- Independent portable FPGA build validation is pending.

## Reference Bitstream SHA256

207C81ADDC3318588EE7B46BBE9462984DCF213B5319EEDACBDBEE332AF96E85

This hash identifies the original physically tested corrected bitstream.
Independent builds may produce different placement, routing, slack and bitstream hashes.

## Original Evidence

- [Timing report](../results/implementation/postroute_timing.rpt)
- [Utilization report](../results/implementation/postroute_utilization.rpt)
- [Power report](../results/implementation/postroute_power.rpt)
- [DRC report](../results/implementation/postroute_drc.rpt)
- [Methodology report](../results/implementation/postroute_methodology.rpt)
- [CDC report](../results/implementation/postroute_cdc.rpt)
- [Timing constraints](../results/implementation/postroute_check_timing.rpt)
- [Implementation log](../results/implementation/final_build_fixed.log)
- [PPA metrics](../results/implementation/Final_PPA_Metrics.csv)

This is an industrial-oriented engineering prototype, not commercially certified IP.
