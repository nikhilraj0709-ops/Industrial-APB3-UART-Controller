open_hw_manager
connect_hw_server
open_hw_target

set devices [get_hw_devices xc7s50_0]

if {[llength $devices] != 1} {
    error "SPARTAN-7 DEVICE NOT FOUND"
}

set dev [lindex $devices 0]

current_hw_device $dev
refresh_hw_device -update_hw_probes false $dev

set_property PROGRAM.FILE [file normalize uart_boolean_gapless_final.bit] $dev

program_hw_devices $dev

refresh_hw_device -update_hw_probes false $dev

puts "FINAL_FPGA_PROGRAMMING=PASS"

close_hw_manager
exit
