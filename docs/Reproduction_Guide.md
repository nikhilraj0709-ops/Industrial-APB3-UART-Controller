# Reproduction guide

## Environment

Windows PowerShell, AMD Vivado 2025.1 (software build 6140274), XSim and bundled UVM 1.2. Install the Spartan-7 device support. Run commands from the cloned repository root; set the Vivado installation path to your actual installation. No original absolute project path is required by the preferred portable scripts.

```powershell
$V = 'C:\2025.1\Vivado'
.\scripts\portable\00_Check_Environment.ps1 -VivadoRoot $V
.\scripts\portable\01_Run_UVM.ps1 -VivadoRoot $V -Only smoke -Coverage
.\scripts\portable\04_Run_Functional.ps1 -VivadoRoot $V -Only all
```

Expected: environment and 15 RTL hashes pass; smoke scoreboard 16 checks with zero UVM errors/fatals; nine functional runs meet expected outcomes. The portable flow uses independent output directories and fixed seeds. Two baseline functional tests intentionally reproduce defects, so their PASS means the expected historical behavior was reproduced, not that the baseline is defect-free.

[Automated smoke evidence](../results/portable_validation/automated_smoke/Automated_Reproduction_Summary.txt) · [Functional evidence](../results/portable_validation/functional/Final_Reproduction_Summary.txt).

## Extended regression and FPGA build

These entry points are included but the full portable UVM suite and portable build/programming have not been independently executed end-to-end in the release copy. Historical runs and the original final board build are separately recorded.

```powershell
.\scripts\portable\01_Run_UVM.ps1 -VivadoRoot $V -Only all -Coverage
.\scripts\portable\02_Build_FPGA.ps1 -VivadoRoot $V
Get-Help .\scripts\portable\03_Program_FPGA.ps1 -Full
```

Inspect the programming script parameters before supplying the generated bitstream. Use the correct board, JTAG target and pin constraints. Do not use the historical wrapper for the corrected build. See [FPGA implementation](FPGA_Implementation.md) and [hardware validation](Hardware_Validation.md). Independent builds can vary in placement, timing, power and bitstream hash.

## Waveform recording

To inspect archived WDBs without running a simulator, follow [Waveform Explorer](Waveform_Explorer.md). To record a new run from a compiled XSim snapshot, create a Tcl file in its simulation working directory containing:

```tcl
log_wave -r /
run all
quit
```

Run XSim from that directory with a relative Tcl filename and fresh output filenames, for example:

```powershell
& "$V\bin\xsim.bat" <snapshot> -tclbatch record.tcl -wdb new_recording.wdb -log new_recording.log -onfinish quit -onerror quit
```

Replace `<snapshot>` with the actual snapshot name (do not type angle brackets). Preserve the test seed where applicable by adding `-sv_seed` with the original seed. Check exit status, test-specific PASS marker, normal single finish, errors/fatals and the recorded signal visibility. Some HDL objects cannot be logged. Do not rerun after `$finish`. The existing portable UVM script does not automatically record all waveforms.

Older scripts and absolute-path logs are preserved for traceability, not preferred entry points. No commercial tool installation or third-party library is bundled intentionally; review generated reports for third-party material before distribution.
