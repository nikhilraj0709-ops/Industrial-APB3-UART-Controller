open_hw_manager
connect_hw_server

set targets {}

for {set i 0} {$i < 5} {incr i} {
    set targets [get_hw_targets -quiet]

    if {[llength $targets] > 0} {
        break
    }

    after 2000
}

puts "DETECTED_TARGETS=$targets"

if {[llength $targets] == 0} {
    error "NO JTAG TARGET DETECTED. CHECK BOARD POWER AND USB CONNECTION."
}

if {[llength $targets] != 1} {
    error "MULTIPLE JTAG TARGETS DETECTED"
}

set target [lindex $targets 0]

current_hw_target $target
open_hw_target $target

puts "JTAG_TARGET_CONNECTION=PASS"

set devices [get_hw_devices -quiet xc7s50_0]

if {[llength $devices] != 1} {
    error "EXPECTED SPARTAN-7 DEVICE NOT FOUND"
}

set dev [lindex $devices 0]

current_hw_device $dev
refresh_hw_device -update_hw_probes false $dev

set_property PROGRAM.FILE [file normalize uart_boolean_gapless_final.bit] $dev

program_hw_devices $dev
refresh_hw_device -update_hw_probes false $dev

puts "FINAL_FPGA_PROGRAMMING=PASS"

close_hw_target
close_hw_manager
exit
