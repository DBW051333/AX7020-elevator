# Explicit user-run programming, volatile FPGA configuration (no flash write).
set root [file normalize [file join [file dirname [info script]] ..]]
exec python3 [file join $root scripts check_simulation.py]
exec python3 [file join $root scripts artifact_manifest.py]
if {![file exists [file join $root artifacts build_pass.txt]]} {error "No verified build"}
open_hw_manager
connect_hw_server
open_hw_target
set devices [get_hw_devices -filter {PART =~ xc7z020*}]
if {[llength $devices]!=1} {error "Expected exactly one XC7Z020; check JTAG connection"}
set device [lindex $devices 0]
current_hw_device $device
set_property PROGRAM.FILE [file join $root artifacts elevator_top.bit] $device
set_property PROBES.FILE [file join $root artifacts elevator_top.ltx] $device
program_hw_devices $device
refresh_hw_device $device
puts "Programmed elevator_top.bit and loaded its matching VIO probes"
