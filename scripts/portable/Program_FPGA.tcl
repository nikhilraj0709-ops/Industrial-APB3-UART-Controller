if {[llength $argv] != 1} {
    error "Provide exactly one bitstream path"
}

set bit [file normalize [lindex $argv 0]]

if {![file exists $bit]} {
    error "Bitstream does not exist"
}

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

if {[llength $targets] != 1} {
    error "Expected exactly one connected JTAG target"
}

set target [lindex $targets 0]

current_hw_target $target
open_hw_target $target

set devices [get_hw_devices -quiet xc7s50_0]

if {[llength $devices] != 1} {
    error "Expected Spartan-7 device not found"
}

set dev [lindex $devices 0]

current_hw_device $dev

refresh_hw_device -update_hw_probes false $dev

set_property PROGRAM.FILE $bit $dev

program_hw_devices $dev

refresh_hw_device -update_hw_probes false $dev

puts "FINAL_FPGA_PROGRAMMING=PASS"

close_hw_target
close_hw_manager

exit
