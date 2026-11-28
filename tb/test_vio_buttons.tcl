source [file join [file dirname [info script]] .. scripts vio_buttons.tcl]

proc current_hw_device {} {return device}
proc get_hw_vios {args} {return $::vios}
proc get_hw_probes {args} {
    if {[string match *hall_up* [lindex $args end]]} {return up}
    return down
}
proc refresh_hw_vio {args} {}
proc get_property {property probe} {return [dict get $::values $probe]}
proc set_property {property value probe} {dict set ::values $probe $value}
proc commit_hw_vio {args} {lappend ::commits [list [dict get $::values up] [dict get $::values down]]}
rename after actual_after
proc after {milliseconds} {
    lappend ::delays $milliseconds
    if {$::fail_wait} {error "Simulated interrupted hold"}
}
proc reset_case {} {
    set ::vios vio
    set ::values [dict create up 00 down 00]
    set ::commits {}
    set ::delays {}
    set ::fail_wait 0
}
proc check {condition message} {
    if {![uplevel 1 [list expr $condition]]} {error $message}
}

reset_case
press_halls {3 5} {4 8} short
check {$commits eq {{14 44} {00 00}}} "Multi-input masks or atomic commits"
check {$delays eq {150 50}} "Short press/release durations"

reset_case
press_halls {1 2 3 4 5 6 7} {2 3 4 5 6 7 8} long
check {$commits eq {{7f 7f} {00 00}}} "All 14 inputs"
check {$delays eq {3500 50}} "Long press/release durations"

reset_case
press_halls {} {4 4 8} short
check {$commits eq {{00 44} {00 00}}} "Empty group and duplicate floors"

reset_case
press_hall up 3 short
check {$commits eq {{04 00} {00 00}}} "Legacy single upward call"
reset_case
press_hall down 8 long
check {$commits eq {{00 40} {00 00}}} "Legacy single downward call"

foreach command {
    {press_halls {} {} short}
    {press_halls {8} {} short}
    {press_halls {} {1} short}
    {press_halls {3 bad} {} short}
    {press_halls {3} {} invalid}
    {press_hall sideways 3 short}
} {
    reset_case
    check {[catch {eval $command}]} "Invalid command was accepted"
    check {$commits eq {}} "Invalid command touched hardware"
}

reset_case
dict set values down 04
check {[catch {press_halls {3} {} short}]} "Existing held input was overwritten"
check {$commits eq {} && [dict get $values down] eq "04"} "Held input changed on rejection"

reset_case
set vios {first second}
check {[catch {press_halls {3} {} short}]} "Ambiguous VIO was accepted"
check {$commits eq {}} "Ambiguous VIO was committed"

reset_case
set fail_wait 1
check {[catch {press_halls {3 5} {4 8} short}]} "Interrupted hold did not propagate"
check {$commits eq {{14 44} {00 00}}} "Interrupted hold left inputs pressed"

puts "PASS test_vio_buttons: batch masks, atomic commit/release, 14 inputs, timing, legacy calls, validation and interrupted-hold cleanup"
