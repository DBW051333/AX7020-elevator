set ::values [dict create alarm 0 ghost 0 floors 50 directions 9 states 1 cars 4224 ups 4 downs 32768 stable_keys 0 hall_up 0 hall_down 0 vio_alarm 0]
proc current_hw_device {} {return device}
proc get_hw_vios {args} {return vio}
proc refresh_hw_vio {args} {}
proc get_hw_probes {args} {
    set matches {}
    foreach name [dict keys $::values] {
        if {[string match [lindex [lindex $args end] end] "top/$name"]} {lappend matches $name}
    }
    return $matches
}
proc get_property {property probe} {
    if {$property eq "NAME"} {return "top/$probe"}
    return [format %x [dict get $::values $probe]]
}
proc set_property {property value probe} {
    scan $value %x number
    dict set ::values $probe $number
}
proc commit_hw_vio {args} {
    if {[dict get $::values vio_alarm]} {dict set ::values alarm 1}
}
set ::env(ELEVATOR_VIO_PORT) 0
source [file join [file dirname [info script]] .. scripts vio_web_bridge.tcl]
source [file join [file dirname [info script]] .. scripts vio_web_bridge.tcl]
puts "READY [::elevator_web::start]"
flush stdout
vwait forever
