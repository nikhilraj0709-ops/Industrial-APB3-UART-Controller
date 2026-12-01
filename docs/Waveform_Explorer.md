# Waveform Explorer

## Recorded simulation evidence

This repository provides downloadable Xilinx Simulation
Waveform Database (WDB) files generated using Vivado 2025.1.

The waveform library contains 27 selected databases:

- 14 UVM regression recordings across eight test categories.
- 12 module-level and integrated RTL recordings.
- 1 recovered FIFO recording (preferred for detailed FIFO inspection).

## Download the waveform archives

The following files are intended for the GitHub Releases section:

| Release asset | Contents |
|---|---|
| UART_UVM_Waveform_Evidence.zip | 14 WDB files, 14 logs and a SHA256 manifest |
| UART_RTL_Waveform_Evidence.zip | 12 WDB files and a SHA256 manifest |
| UART_FIFO_Complete_Waveform.zip | Recovered FIFO WDB, log, Tcl and SHA256 manifest |

Matching SHA256 checksum files are provided for integrity checking.

Release downloads will become available after publication. Check the ZIP SHA256 against its matching repository checksum: [RTL](../results/UART_RTL_Waveform_Evidence.sha256), [UVM](../results/UART_UVM_Waveform_Evidence.sha256), [FIFO](../results/UART_FIFO_Complete_Waveform.sha256).

On Windows, use `Get-FileHash -Algorithm SHA256 -LiteralPath <downloaded ZIP path>` (replace the placeholder with the quoted actual path). Extract each archive into a separate directory and use that archive root as your Tcl working directory.

## Opening a recorded waveform

1. Download the required waveform archive.
2. Verify its SHA256 checksum.
3. Extract the archive.
4. Launch AMD Vivado 2025.1.
5. Open the Vivado Tcl Console.
6. Change the working directory to the extracted archive root.
7. Execute the command corresponding to the desired test.
8. Select signals from Scopes and Objects and use Add to Wave.
9. Use Zoom Fit, Zoom In and measurement cursors.

Example of changing the Tcl working directory:

```tcl
cd {C:/path/to/extracted/archive}
```

No synthesis, implementation or simulation rerun is required
to inspect the recorded signal history.

## UVM waveform index

All 14 selected UVM recordings passed the log and file
integrity audit. Representative waveforms from all eight
primary test categories were visually inspected.

Additional seed recordings were qualified through their
simulation logs and SHA256 audit.

### smoke - Seed 20261129

Regression result: **PASS**

Simulation log: `results/engineering/logged_uvm_smoke_20261129.log`

```tcl
open_wave_database {results/engineering/logged_uvm_smoke_20261129.wdb}

foreach sig {
    PCLK PRESETn PSEL PENABLE PWRITE
    PADDR PWDATA PRDATA PREADY PSLVERR
    tx_serial rx_serial irq
} {
    add_wave /uart_uvm_smoke_tb/dut/$sig
}
```

### random - Seed 20261129

Regression result: **PASS**

Simulation log: `results/engineering/logged_uvm_random_20261129.log`

```tcl
open_wave_database {results/engineering/logged_uvm_random_20261129.wdb}

foreach sig {
    PCLK PRESETn PSEL PENABLE PWRITE
    PADDR PWDATA PRDATA PREADY PSLVERR
    tx_serial rx_serial irq
} {
    add_wave /uart_uvm_random_tb/dut/$sig
}
```

### serial - Seed 20261129

Regression result: **PASS**

Simulation log: `results/engineering/clean_uvm_serial_20261129_20261201_192942.log`

```tcl
open_wave_database {results/engineering/clean_uvm_serial_20261129_20261201_192942.wdb}

foreach sig {
    PCLK PRESETn PSEL PENABLE PWRITE
    PADDR PWDATA PRDATA PREADY PSLVERR
    tx_serial rx_serial irq
} {
    add_wave /uart_uvm_serial_tb/dut/$sig
}
```

### stress - Seed 20261129

Regression result: **PASS**

Simulation log: `results/engineering/clean_uvm_stress_20261129_20261201_192942.log`

```tcl
open_wave_database {results/engineering/clean_uvm_stress_20261129_20261201_192942.wdb}

foreach sig {
    PCLK PRESETn PSEL PENABLE PWRITE
    PADDR PWDATA PRDATA PREADY PSLVERR
    tx_serial rx_serial irq
} {
    add_wave /uart_uvm_stress_tb/dut/$sig
}
```

### tx_stress - Seed 20261129

Regression result: **PASS**

Simulation log: `results/engineering/logged_uvm_tx_stress_20261129.log`

```tcl
open_wave_database {results/engineering/logged_uvm_tx_stress_20261129.wdb}

foreach sig {
    PCLK PRESETn PSEL PENABLE PWRITE
    PADDR PWDATA PRDATA PREADY PSLVERR
    tx_serial rx_serial irq
} {
    add_wave /uart_uvm_tx_stress_tb/dut/$sig
}
```

### reset - Seed 20261129

Regression result: **PASS**

Simulation log: `results/engineering/clean_uvm_reset_20261129_20261201_192942.log`

```tcl
open_wave_database {results/engineering/clean_uvm_reset_20261129_20261201_192942.wdb}

foreach sig {
    PCLK PRESETn PSEL PENABLE PWRITE
    PADDR PWDATA PRDATA PREADY PSLVERR
    tx_serial rx_serial irq
} {
    add_wave /uart_uvm_reset_tb/dut/$sig
}
```

### ral - Seed 20261129

Regression result: **PASS**

Simulation log: `results/engineering/clean_uvm_ral_20261129_20261201_192942.log`

```tcl
open_wave_database {results/engineering/clean_uvm_ral_20261129_20261201_192942.wdb}

foreach sig {
    PCLK PRESETn PSEL PENABLE PWRITE
    PADDR PWDATA PRDATA PREADY PSLVERR
    tx_serial rx_serial irq
} {
    add_wave /uart_uvm_ral_tb/dut/$sig
}
```

### integrated - Seed 20261129

Regression result: **PASS**

Simulation log: `results/engineering/uvm_integrated_logged.log`

```tcl
open_wave_database {results/engineering/uvm_integrated_logged.wdb}

foreach sig {
    PCLK PRESETn PSEL PENABLE PWRITE
    PADDR PWDATA PRDATA PREADY PSLVERR
    tx_serial rx_serial irq
} {
    add_wave /uart_uvm_integrated_tb/dut/$sig
}
```

### random - Seed 13579

Regression result: **PASS**

Simulation log: `results/engineering/logged_uvm_random_13579.log`

```tcl
open_wave_database {results/engineering/logged_uvm_random_13579.wdb}

foreach sig {
    PCLK PRESETn PSEL PENABLE PWRITE
    PADDR PWDATA PRDATA PREADY PSLVERR
    tx_serial rx_serial irq
} {
    add_wave /uart_uvm_random_tb/dut/$sig
}
```

### random - Seed 98765

Regression result: **PASS**

Simulation log: `results/engineering/logged_uvm_random_98765.log`

```tcl
open_wave_database {results/engineering/logged_uvm_random_98765.wdb}

foreach sig {
    PCLK PRESETn PSEL PENABLE PWRITE
    PADDR PWDATA PRDATA PREADY PSLVERR
    tx_serial rx_serial irq
} {
    add_wave /uart_uvm_random_tb/dut/$sig
}
```

### serial - Seed 13579

Regression result: **PASS**

Simulation log: `results/engineering/logged_uvm_serial_13579.log`

```tcl
open_wave_database {results/engineering/logged_uvm_serial_13579.wdb}

foreach sig {
    PCLK PRESETn PSEL PENABLE PWRITE
    PADDR PWDATA PRDATA PREADY PSLVERR
    tx_serial rx_serial irq
} {
    add_wave /uart_uvm_serial_tb/dut/$sig
}
```

### serial - Seed 98765

Regression result: **PASS**

Simulation log: `results/engineering/clean_uvm_serial_98765_20261201_192942.log`

```tcl
open_wave_database {results/engineering/clean_uvm_serial_98765_20261201_192942.wdb}

foreach sig {
    PCLK PRESETn PSEL PENABLE PWRITE
    PADDR PWDATA PRDATA PREADY PSLVERR
    tx_serial rx_serial irq
} {
    add_wave /uart_uvm_serial_tb/dut/$sig
}
```

### tx_stress - Seed 13579

Regression result: **PASS**

Simulation log: `results/engineering/logged_uvm_tx_stress_13579.log`

```tcl
open_wave_database {results/engineering/logged_uvm_tx_stress_13579.wdb}

foreach sig {
    PCLK PRESETn PSEL PENABLE PWRITE
    PADDR PWDATA PRDATA PREADY PSLVERR
    tx_serial rx_serial irq
} {
    add_wave /uart_uvm_tx_stress_tb/dut/$sig
}
```

### tx_stress - Seed 98765

Regression result: **PASS**

Simulation log: `results/engineering/logged_uvm_tx_stress_98765.log`

```tcl
open_wave_database {results/engineering/logged_uvm_tx_stress_98765.wdb}

foreach sig {
    PCLK PRESETn PSEL PENABLE PWRITE
    PADDR PWDATA PRDATA PREADY PSLVERR
    tx_serial rx_serial irq
} {
    add_wave /uart_uvm_tx_stress_tb/dut/$sig
}
```

## RTL waveform index

### Baud_Generator

Revision: Historical RTL recording

Evidence note: Representative recorded waveform

```tcl
open_wave_database {waveforms/Baud_Generator.wdb}
```

### Configurable_TX_Historical

Revision: Historical RTL recording

Evidence note: Representative recorded waveform

```tcl
open_wave_database {waveforms/Configurable_TX_Historical.wdb}
```

### Configurable_RX

Revision: Historical RTL recording

Evidence note: Representative recorded waveform

```tcl
open_wave_database {waveforms/Configurable_RX.wdb}
```

### Synchronous_FIFO

Revision: Historical RTL recording

Evidence note: Historical recording with limited signal visibility. Prefer the recovered FIFO supplement below.

```tcl
open_wave_database {waveforms/Synchronous_FIFO.wdb}
```

### Full_Duplex

Revision: Historical RTL recording

Evidence note: Representative recorded waveform

```tcl
open_wave_database {waveforms/Full_Duplex.wdb}
```

### Buffered_UART

Revision: Historical RTL recording

Evidence note: Representative recorded waveform

```tcl
open_wave_database {waveforms/Buffered_UART.wdb}
```

### APB_IRQ_Directed

Revision: Historical RTL recording

Evidence note: Representative recorded waveform

```tcl
open_wave_database {waveforms/APB_IRQ_Directed.wdb}
```

### APB_IRQ_Random

Revision: Historical RTL recording

Evidence note: Representative recorded waveform

```tcl
open_wave_database {waveforms/APB_IRQ_Random.wdb}
```

### Interrupt_Controller

Revision: Historical RTL recording

Evidence note: Representative recorded waveform

```tcl
open_wave_database {waveforms/Interrupt_Controller.wdb}
```

### RX_Assertions

Revision: Historical RTL recording

Evidence note: Representative recorded waveform

```tcl
open_wave_database {waveforms/RX_Assertions.wdb}
```

### RX_Functional_Coverage

Revision: Historical RTL recording

Evidence note: Representative recorded waveform

```tcl
open_wave_database {waveforms/RX_Functional_Coverage.wdb}
```

### Corrected_Gapless_TX

Revision: Corrected gapless TX

Evidence note: Signal history completeness not established

```tcl
open_wave_database {waveforms/Corrected_Gapless_TX.wdb}
```


## Recovered FIFO — preferred recording

Extract `UART_FIFO_Complete_Waveform.zip` and change the Vivado Tcl working directory to its extraction root. Then execute:

```tcl
open_wave_database {fifo_full_waveform_20261201_220047.wdb}
set fifo /uart_sync_fifo_final_tb/case_d2/dut
foreach sig {clk rst_n wr_en wr_data wr_fire rd_en rd_data rd_fire count full empty overflow underflow} {
    add_wave $fifo/$sig
}
```

Use Zoom Fit, click the time ruler near 35000 ns, then Zoom In to inspect clock-level activity. Six configurations are present; expand the `case_d2`, `case_d3`, `case_d8`, `case_d16`, `case_d32` or `case_w16_d5` scopes. The six-configuration regression passed 60,000 random cycles. [Recovered log](../results/engineering/fifo_full_waveform_20261201_220047.log) and [manifest](../results/release_audit/FIFO_Waveform_Manifest.csv).

## Inspecting internal signals

Expand the simulation hierarchy in the Scopes window.
Select the relevant module and add recorded signals from
the Objects window.

Depending on the selected database, the hierarchy can
include the APB interface, baud generator, TX and RX engines,
FIFO controllers and interrupt controller.

Signal availability depends on the original recording.

## Evidence limitations

- WDB files contain recorded signal history, not every
  possible simulator or UVM class object.
- Unrecorded signal transitions cannot be recovered from
  an existing waveform database.
- Historical RTL databases are not presented as recordings
  of the corrected RTL revision.
- The original synchronous FIFO database has limited signal visibility; the recovered supplement has visually confirmed selected internal signals.
- Complete signal history for the corrected gapless TX
  database has not been established.
- Some TX stress objects could not be logged because of
  simulator type or size restrictions.
- Stress and reset runs reported native functional coverage
  database update warnings.
- Individual functional coverage results must not be
  interpreted as merged project-wide coverage.
- Original regression logs and reproduction scripts provide
  additional evidence beyond the waveform screenshots.

## Reproducing simulations

Refer to the portable scripts under scripts/portable
and the repository verification documentation.

For newly compiled simulations, enable waveform logging
before running the test:

```tcl
log_wave -r /
run all
```

After successful test completion, close the simulator.
Do not execute run all again after the test has finished.

The original recorded databases remain unchanged.
