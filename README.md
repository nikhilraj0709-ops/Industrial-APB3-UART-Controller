# Industrial APB3 UART Controller IP

**SystemVerilog · UVM 1.2 · Vivado 2025.1 · Spartan-7 FPGA**

A reusable, programmable full-duplex UART engineering prototype with an APB3 slave interface, independent TX/RX framing, synchronous FIFOs, fractional baud generation, interrupt control and sticky error reporting. The repository retains historical evidence alongside the corrected gapless transmitter revision, so the engineering decisions and their measured outcomes can be reviewed and reproduced.

| Verification / implementation | Recorded result |
|---|---:|
| Corrected UVM regressions | 14/14 PASS |
| FIFO configurations | 6/6 PASS; 60,000 random cycles |
| Gapless TX functional regression | 5,704 frames verified |
| Portable functional reproduction | 9/9 expected outcomes |
| FPGA clock | 100 MHz |
| Post-route setup / hold slack | +1.808 / +0.024 ns |
| Post-route board LUTs / FFs | 411 / 293 |
| Corrected hardware byte-exact tests | 512 and 4,096 bytes |
| Sustained 32 KiB hardware test | FAIL: 19 bytes missing |

## Architecture

![Industrial APB3 UART Controller functional architecture](media/uart_controller_architecture.svg)

*Functional block diagram showing APB3 register access, programmable baud timing, independent TX/RX paths, synchronous FIFOs and interrupt events. This is an architectural representation, not a synthesized netlist schematic.*

[Architecture and active RTL hierarchy](docs/Architecture.md) · [APB3 register map](docs/APB_Register_Map.md)

## Verification highlights

The FIFO waveform below is from the recovered, waveform-enabled six-configuration regression. It illustrates depth-2 occupancy, accepted transactions and boundary events.

![FIFO clock-level data ordering](media/rtl_fifo_data_ordering.png)

The corrected UVM serial recording illustrates TX/RX activity and APB payload writes.

![UVM serial frame detail](media/uvm_serial_frame_detail.png)

APB backpressure is exercised during TX stress testing.

![UVM TX stress](media/uvm_tx_stress_apb_backpressure.png)

[Verification results and evidence](docs/Verification.md) · [24 RTL screenshots](docs/RTL_Waveform_Gallery.md) · [19 UVM screenshots](docs/UVM_Waveform_Gallery.md)

## Engineering correction

An extra idle bit between queued TX frames was reproduced on the historical implementation. The corrected transmitter accepts the next frame at the final stop-bit boundary. In a controlled 1 Mbaud simulation, the historical design received 965 of 1,024 frames and the corrected design received all 1,024. A separate 5,704-frame regression checked the corrected behavior. This improvement does **not** eliminate the unresolved sustained hardware overrun.

[Engineering analysis](docs/Verification.md#gapless-transmitter-correction)

## FPGA implementation

Target: Boolean Board, Spartan-7 `xc7s50csga324-1`, 100 MHz. Resource and timing figures include the board demonstration wrapper.

![Post-route timing summary](media/timing_summary.png)

![Hierarchical resource utilization](media/hierarchical_utilization.png)

The vectorless on-chip power estimate is 77 mW (low confidence); it is not measured board power. External-interface timing and CDC sign-off are not established.

[FPGA implementation and PPA](docs/FPGA_Implementation.md) · [Physical hardware validation](docs/Hardware_Validation.md)

## Download and inspect waveforms

The public [v1.0.0 FPGA Engineering Release](https://github.com/nikhilraj0709-ops/Industrial-APB3-UART-Controller/releases/tag/v1.0.0) provides 27 recorded Vivado WDB files with SHA256-verified release assets.

| Waveform evidence | Databases | Download |
|---|---:|---|
| UVM regressions | 14 | [UVM waveform ZIP](https://github.com/nikhilraj0709-ops/Industrial-APB3-UART-Controller/releases/download/v1.0.0/UART_UVM_Waveform_Evidence.zip) |
| Module-level and integrated RTL | 12 | [Eight RTL archive parts](https://github.com/nikhilraj0709-ops/Industrial-APB3-UART-Controller/releases/tag/v1.0.0) |
| Recovered FIFO regression | 1 | [Complete FIFO waveform ZIP](https://github.com/nikhilraj0709-ops/Industrial-APB3-UART-Controller/releases/download/v1.0.0/UART_FIFO_Complete_Waveform.zip) |

The RTL archive includes historical recordings and a corrected gapless transmitter recording. Its eight binary parts reconstruct the original ZIP without modifying the archive bytes.

The release includes individual SHA256 checksums, a parts manifest and an automatic reconstruction script.

[Complete Waveform Explorer and direct download links](docs/Waveform_Explorer.md)

Recorded signal history can be inspected in Vivado 2025.1 without rerunning synthesis, implementation or simulation. Signal availability depends on the selected recording.

## Reproduce the results

From the repository root, using Windows PowerShell and an installed Vivado 2025.1:

```powershell
$V = 'C:\2025.1\Vivado'
.\scripts\portable\00_Check_Environment.ps1 -VivadoRoot $V
.\scripts\portable\01_Run_UVM.ps1 -VivadoRoot $V -Only smoke -Coverage
.\scripts\portable\04_Run_Functional.ps1 -VivadoRoot $V -Only all
```

The portable smoke flow and nine functional outcomes were independently rerun locally. The full portable UVM suite and portable FPGA build/programming wrappers are not independently qualified. Historical full-regression and physical-board evidence is retained separately.

[Reproduction guide](docs/Reproduction_Guide.md) · [Packaged IP status](ip_repo/README.md)

## Repository navigation

| Directory | Contents |
|---|---|
| [rtl](rtl/) | Current RTL plus historical design variants |
| [tb](tb/) | Module and integration testbenches |
| [tb/uvm](tb/uvm/) | UVM testbench sources |
| [assertions](assertions/) | TX assertions; additional RX and APB checks under tb and engineering evidence |
| [hardware/final_board](hardware/final_board/) | Corrected board wrapper and XDC |
| [scripts/portable](scripts/portable/) | Preferred reproduction entry points |
| [results](results/) | Logs, reports, manifests and engineering evidence |
| [revisions/original](revisions/original/) | Original TX revision for comparison |
| [media](media/) | Actual screenshots, videos and separate result graphics |

## Qualification status

This is an industrial-oriented engineering prototype, not certified production IP. Merged native coverage, formal proof, full external CDC/timing sign-off and sustained lossless hardware operation remain open. See [known limitations](docs/Known_Limitations.md) before reuse. No license has been selected yet; public visibility alone does not grant reuse rights.
