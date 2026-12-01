set script_dir [file dirname [file normalize [info script]]]
set root [file normalize [file join $script_dir ../..]]

set rtl_names {
    uart_baud_programmable
    uart_tx_configurable
    uart_rx_configurable
    uart_sync_fifo
    uart_irq_controller
    uart_full_duplex_prog
    uart_buffered_prog
    uart_apb_irq_prog
}

foreach name $rtl_names {
    set src [file join $root rtl ${name}.sv]
    read_verilog -sv [list $src]
}

read_verilog -sv [list [file join $root hardware final_board uart_boolean_demo.sv]]

read_xdc [list [file join $root hardware final_board uart_boolean_demo.xdc]]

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
