param([string]$Project='C:\UART Project\Industrial_UART_Controller',[string]$Vivado='C:\2025.1\Vivado')
$ErrorActionPreference='Stop'
$env:XILINX_VIVADO=$Vivado
$bin=Join-Path $Vivado 'bin'
$inc=Join-Path $Vivado 'data\system_verilog\uvm_1.2'
function Check-RTL {
 $rows=@(Import-Csv (Join-Path $PSScriptRoot 'RTL_SHA256.csv'))
 if($rows.Count -ne 15){throw 'Invalid RTL manifest'}
 foreach($r in $rows){if((Get-FileHash (Join-Path $Project ('rtl\'+$r.File)) -Algorithm SHA256).Hash -ne $r.SHA256){throw "RTL changed: $($r.File)"}}
}
Check-RTL
$rtl=@('uart_sync_fifo','uart_baud_programmable','uart_tx_configurable','uart_rx_configurable','uart_full_duplex_prog','uart_buffered_prog','uart_irq_controller','uart_apb_irq_prog') | ForEach-Object {Join-Path $Project "rtl\$_.sv"}
$out=Join-Path $Project ('results\verification_closure\release_patch_'+(Get-Date -Format yyyyMMdd_HHmmss))
New-Item -ItemType Directory -Path $out -Force | Out-Null
$results=@()
foreach($name in @('reset','stress','apb_sva')){
 $dir=Join-Path $out $name; New-Item -ItemType Directory -Path $dir -Force | Out-Null
 Push-Location $dir
 try {
  $uvm=$name -ne 'apb_sva'
  if($uvm){$top="uart_uvm_${name}_tb"; $sources=@($rtl)+@(Join-Path $PSScriptRoot "tb\$top.sv");$argsC=@('-sv','-L','uvm','-i',$inc)}
  else {$top='uart_release_apb_sva_tb';$sources=@($rtl)+@(Get-ChildItem (Join-Path $PSScriptRoot 'tb') -Filter 'uart_cov_*.sv' | ForEach-Object FullName)+@(Join-Path $PSScriptRoot "tb\$top.sv");$argsC=@('-sv')}
  & "$bin\xvlog.bat" @argsC @sources -log compile.log
  if($LASTEXITCODE -ne 0){throw 'Compile failed'}
  $argsE=@("work.$top",'-s','release_test','-debug','typical','-mt','off','-timescale','1ns/1ps','-override_timeunit','-override_timeprecision','-log','elaborate.log')
  if($uvm){$argsE+=@('-L','uvm')}
  & "$bin\xelab.bat" @argsE
  if($LASTEXITCODE -ne 0){throw 'Elaboration failed'}
  & "$bin\xsim.bat" release_test -sv_seed 20261129 -runall -log simulate.log
  if($LASTEXITCODE -ne 0){throw 'Simulation failed'}
  $log=Get-Content simulate.log -Raw
  if($log -match '(?im)^\s*(Fatal|Error)\s*:' -or !$log.Contains('$finish called')){throw 'Simulation failure or incomplete run'}
  if($uvm){
   $n=if($name -eq 'reset'){3}else{6}
   if($log -notmatch "PATCH_FUNCTIONAL $name BINS=$n/$n COVERAGE=100\.00" -or $log -notmatch '(?m)UVM_ERROR\s*:\s*0\s*$' -or $log -notmatch '(?m)UVM_FATAL\s*:\s*0\s*$' -or $log -match 'Functional Coverage Database has not been updated'){throw 'Functional coverage gate failed'}
   $detail="$n/$n checked scenario bins; UVM errors/fatals zero"
  }else{
   if($log -notmatch 'PATCH_APB_SVA: 10/10 ACTIVE' -or $log -notmatch 'UNIFIED NATIVE REGRESSION: PASS'){throw 'APB SVA gate failed'}
   $detail='10/10 APB SVA antecedents active; no observed assertion failures'
  }
  $results+=[pscustomobject]@{Suite=$name;Status='PASS';Detail=$detail;Log=(Join-Path $dir 'simulate.log')}
 }catch{
  $results+=[pscustomobject]@{Suite=$name;Status='FAIL';Detail=$_.Exception.Message;Log=(Join-Path $dir 'simulate.log')}
 }finally{Pop-Location}
 $results|Export-Csv (Join-Path $out 'Patch_Results.csv') -NoTypeInformation
}
Check-RTL
$results|Format-Table -AutoSize
Write-Host "RESULT DIRECTORY: $out"
if(@($results|Where-Object Status -ne 'PASS').Count){throw 'One or more closure tests failed; see logs'}
Write-Host 'PATCH GATES PASS; full-project coverage signoff remains separate.'
