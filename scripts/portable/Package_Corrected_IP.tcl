set script_dir [file dirname [file normalize [info script]]]
set root [file normalize [file join $script_dir ../..]]

set repo [file join $root ip_repo corrected_gapless]
set component [file join $repo uart_apb3_controller component.xml]

if {![file exists $component]} {
    error "IP component.xml missing"
}

create_project -in_memory -part xc7s50csga324-1

puts "STAGE=LOAD_COMPLETE_CORE_HANDLE"

set core [ipx::open_core -set_current false $component]

puts "CORE_HANDLE=$core"

set old_version [get_property VERSION $core]
set vendor [get_property VENDOR $core]
set library [get_property LIBRARY $core]
set name [get_property NAME $core]

puts "EXISTING_VERSION=$old_version"
puts "CORE_IDENTITY=$vendor:$library:$name"

if {$vendor ne "user.org" ||
    $library ne "peripheral" ||
    $name ne "uart_apb3_controller"} {
    error "Unexpected IP identity"
}

puts "CORE_SELECTION=PASS"

puts "STAGE=UPDATE_METADATA"

set_property version 1.1 $core
set_property core_revision 1 $core

set_property display_name \
    {Industrial APB3 UART Controller} $core

set_property description \
    {Programmable full-duplex APB3 UART with gapless transmission, configurable framing, FIFOs and interrupts.} $core

ipx::create_xgui_files $core
ipx::update_checksums $core
ipx::save_core $core
ipx::check_integrity $core

puts "IP_METADATA_SAVED=YES"

ipx::unload_core $component

close_project

puts "STAGE=CATALOG_VALIDATION"

create_project uart_ip_validation \
    [file join [pwd] catalog_validation] \
    -part xc7s50csga324-1

set_property ip_repo_paths [list $repo] [current_fileset]

update_ip_catalog -rebuild

set expected user.org:peripheral:uart_apb3_controller:1.1

set defs [get_ipdefs -all $expected]

if {[llength $defs] != 1} {
    error "Corrected IP definition not found"
}

puts "IP_CATALOG_RECOGNITION=PASS"

puts "STAGE=IP_INSTANTIATION"

create_ip \
    -vlnv $expected \
    -module_name uart_validation_0

set instance [get_ips uart_validation_0]

if {[llength $instance] != 1} {
    error "IP instantiation failed"
}

puts "IP_INSTANTIATION=PASS"

puts "STAGE=OUTPUT_PRODUCT_GENERATION"

generate_target all $instance

puts "IP_OUTPUT_PRODUCTS=PASS"
puts "IP_VLNV=$expected"

close_project

puts "IP_PACKAGING_FLOW=PASS"

exit
