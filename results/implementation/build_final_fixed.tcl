read_verilog -sv [list {C:/UART Project/Industrial_UART_Controller/rtl/uart_baud_programmable.sv}]
read_verilog -sv [list {C:/UART Project/Industrial_UART_Controller/rtl/uart_tx_configurable.sv}]
read_verilog -sv [list {C:/UART Project/Industrial_UART_Controller/rtl/uart_rx_configurable.sv}]
read_verilog -sv [list {C:/UART Project/Industrial_UART_Controller/rtl/uart_sync_fifo.sv}]
read_verilog -sv [list {C:/UART Project/Industrial_UART_Controller/rtl/uart_irq_controller.sv}]
read_verilog -sv [list {C:/UART Project/Industrial_UART_Controller/rtl/uart_full_duplex_prog.sv}]
read_verilog -sv [list {C:/UART Project/Industrial_UART_Controller/rtl/uart_buffered_prog.sv}]
read_verilog -sv [list {C:/UART Project/Industrial_UART_Controller/rtl/uart_apb_irq_prog.sv}]
read_verilog -sv [list {C:/UART Project/Industrial_UART_Controller/results/industry_release/cdc_closure_20261129_235629/display_upgrade_20261130_140422/uart_boolean_demo.sv}]
read_xdc [list {C:/UART Project/Industrial_UART_Controller/results/industry_release/cdc_closure_20261129_235629/display_upgrade_20261130_140422/uart_boolean_demo.xdc}]
synth_design -top uart_boolean_demo -part xc7s50csga324-1
write_checkpoint -force post_synth.dcp
report_utilization -file post_synth_utilization.rpt

opt_design
place_design
phys_opt_design
route_design

write_checkpoint -force post_route.dcp

report_timing_summary -file postroute_timing.rpt
report_utilization -file postroute_utilization.rpt
report_power -file postroute_power.rpt
report_drc -file postroute_drc.rpt
report_methodology -file postroute_methodology.rpt
report_cdc -file postroute_cdc.rpt
check_timing -verbose -file postroute_check_timing.rpt

set setup_paths [get_timing_paths -delay_type max -max_paths 1]
set hold_paths [get_timing_paths -delay_type min -max_paths 1]

if {[llength $setup_paths] == 0 || [llength $hold_paths] == 0} {
    error "TIMING PATHS NOT FOUND"
}

set wns [get_property SLACK [lindex $setup_paths 0]]
set whs [get_property SLACK [lindex $hold_paths 0]]

puts "FINAL_SETUP_SLACK=$wns"
puts "FINAL_HOLD_SLACK=$whs"

if {$wns < 0 || $whs < 0} {
    error "TIMING CLOSURE FAILED"
}

write_bitstream -force uart_boolean_gapless_final.bit

puts "FINAL_BITSTREAM_GENERATION=PASS"
exit

