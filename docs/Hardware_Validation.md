# Physical FPGA validation

Target Boolean Board, Spartan-7 xc7s50csga324-1, 100 MHz. Use the [final board wrapper](../hardware/final_board/uart_boolean_demo.sv) and [XDC](../hardware/final_board/uart_boolean_demo.xdc). The original bench used COM6; select the actual USB UART port on another PC.

## Board operation

| Switches | Configuration |
|---|---|
| SW1:0 = 00 / 01 / 10 / 11 | 115200 / 9600 / 230400 / 1000000 baud |
| SW3:2 = 00 / 01 / 10 / 11 | None / even / odd / normalized none parity |
| SW4 | 0: one stop bit; 1: two stop bits |
| BTN0 | Reset and apply selected configuration |

LD0 indicates initialization, LD1 activity, LD2 sticky fault, LD3 IRQ. Startup display shows the selected baud; subsequent display shows last RX/TX data or error code. Use matching host serial settings, 8-bit payload and no hardware flow control. For initial manual checks send isolated bytes and compare returned bytes. Do not assume arbitrary sustained streams are lossless.

## Original revision

The historical audit qualified 6,144 byte tests across 24 configurations (four baud rates × six formats × 256 bytes). Two initial failed rows were retested successfully; their cause was not established. A separate 9600-baud 512-byte continuous stress run received 499 bytes. These results belong to the original revision and do not establish the corrected full matrix.

[Matrix audit](../results/hardware/original_revision/final_matrix_audit_20261130_161133/final_audit_summary.txt) · [Historical stress results](../results/hardware/original_revision/continuous_stress_20261130_161558/stress_results.csv).

## Corrected revision

At 115200 baud, 8N1, the physically programmed corrected bitstream yielded:

| TX bytes | RX bytes | Missing | Result |
|---:|---:|---:|---|
| 512 | 512 | 0 | Byte-exact PASS |
| 4096 | 4096 | 0 | Byte-exact PASS |
| 32768 | 32749 | 19 | FAIL |

The sustained transfer showed overrun; root cause remains unresolved. The corrected full baud/format matrix was not repeated. [Raw results and TX/RX binaries](../results/hardware/corrected_revision/) · [Implementation report](FPGA_Implementation.md).

## Demonstration videos

[Hardware demonstration 1](../media/uart_hardware_demo_01.mp4) · [Hardware demonstration 2](../media/uart_hardware_demo_02.mp4). These are historical demonstration recordings; the exact revision shown has not been independently verified. Use the separately recorded physical-test reports for revision-specific claims.
