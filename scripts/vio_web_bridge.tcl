if {[info exists ::elevator_web::listener] && $::elevator_web::listener ne ""} {
    puts "Elevator VIO bridge is already running"
    return
}

namespace eval ::elevator_web {
    variable listener ""
    variable timer ""
    variable busy 0
    variable deadline 0
    variable failure ""
    variable buffers
    array set buffers {}
}

proc ::elevator_web::probe {name} {
    set vios [get_hw_vios -of_objects [current_hw_device]]
    if {[llength $vios]!=1} {error "Expected one VIO; open the programmed device in Hardware Manager"}
    set matches {}
    foreach candidate [get_hw_probes -of_objects $vios -filter "NAME =~ *${name}*"] {
        if {[regexp [format {(^|/)%s(\[[0-9:]+\])?$} $name] [get_property NAME $candidate]]} {
            lappend matches $candidate
        }
    }
    if {[llength $matches]!=1} {error "Cannot identify $name; load the matching elevator_top.ltx"}
    return [lindex $matches 0]
}

proc ::elevator_web::value {name property} {
    set text [get_property $property [probe $name]]
    if {![regexp {^(0[xX])?[0-9a-fA-F]+$} $text]} {error "Invalid VIO value for $name"}
    scan $text %x number
    return $number
}

proc ::elevator_web::refresh {} {
    set vio [get_hw_vios -of_objects [current_hw_device]]
    if {[llength $vio]!=1} {error "Expected one connected elevator VIO"}
    refresh_hw_vio $vio
}

proc ::elevator_web::write_hall {up down} {
    set up_probe [probe hall_up]
    set down_probe [probe hall_down]
    set_property OUTPUT_VALUE [format %02x $up] $up_probe
    set_property OUTPUT_VALUE [format %02x $down] $down_probe
    commit_hw_vio [get_hw_vios -of_objects [current_hw_device]]
}

proc ::elevator_web::ready {} {
    variable busy
    variable deadline
    variable timer
    set busy 0
    set deadline 0
    set timer ""
}

proc ::elevator_web::release {} {
    variable timer
    variable busy
    variable deadline
    variable failure
    if {$timer ne ""} {after cancel $timer;set timer ""}
    if {[catch {write_hall 0 0} message]} {
        set failure $message
        error $message
    }
    set failure ""
    set busy 1
    set deadline [expr {[clock milliseconds]+50}]
    set timer [after 50 ::elevator_web::ready]
}

proc ::elevator_web::finish {} {
    variable failure
    if {[catch {release} message]} {set failure $message}
}

proc ::elevator_web::snapshot {} {
    variable busy
    variable deadline
    variable failure
    refresh
    set fields {}
    foreach name {alarm ghost floors directions states cars ups downs stable_keys} {
        lappend fields [value $name INPUT_VALUE]
    }
    foreach name {hall_up hall_down vio_alarm} {
        lappend fields [value $name OUTPUT_VALUE]
    }
    lappend fields $busy [expr {max(0,$deadline-[clock milliseconds])}]
    if {$failure eq ""} {lappend fields -} else {
        lappend fields [binary encode hex [encoding convertto utf-8 $failure]]
    }
    return [join $fields " "]
}

proc ::elevator_web::dispatch {line} {
    variable busy
    variable timer
    variable deadline
    set operation [lindex $line 0]
    switch -- $operation {
        status {
            if {[llength $line]!=1} {error "Invalid status request"}
        }
        press {
            if {[llength $line]!=4} {error "Expected press up_mask down_mask duration"}
            lassign [lrange $line 1 end] up down duration
            foreach mask [list $up $down] {
                if {![string is integer -strict $mask] || $mask<0 || $mask>127} {error "Invalid hall mask"}
            }
            if {$duration ni {150 3500} || ($up|$down)==0} {error "Invalid press duration or empty selection"}
            if {$busy} {error "A button gesture is still active"}
            refresh
            if {[value alarm INPUT_VALUE] || [value vio_alarm OUTPUT_VALUE]} {error "Alarm active; clear the latch with K2+K1 first"}
            if {[value hall_up OUTPUT_VALUE] || [value hall_down OUTPUT_VALUE]} {error "Release existing VIO hall inputs first"}
            if {[catch {write_hall $up $down} message]} {
                catch {release}
                error $message
            }
            set busy 1
            set deadline [expr {[clock milliseconds]+$duration}]
            set timer [after $duration ::elevator_web::finish]
        }
        release {
            if {[llength $line]!=1} {error "Invalid release request"}
            release
        }
        alarm {
            if {[llength $line]!=2 || [lindex $line 1] ni {0 1}} {error "Expected alarm 0 or alarm 1"}
            set alarm_probe [probe vio_alarm]
            set_property OUTPUT_VALUE [lindex $line 1] $alarm_probe
            commit_hw_vio [get_hw_vios -of_objects [current_hw_device]]
        }
        default {error "Unsupported bridge operation"}
    }
    return [snapshot]
}

proc ::elevator_web::close_client {channel} {
    variable buffers
    catch {fileevent $channel readable {}}
    catch {close $channel}
    unset -nocomplain buffers($channel)
}

proc ::elevator_web::read_client {channel} {
    variable buffers
    if {[catch {read $channel 4096} data]} {close_client $channel;return}
    append buffers($channel) $data
    if {[string length $buffers($channel)]>4096} {close_client $channel;return}
    set end [string first "\n" $buffers($channel)]
    if {$end<0} {
        if {[eof $channel]} {close_client $channel}
        return
    }
    set line [string trim [string range $buffers($channel) 0 $end]]
    if {[catch {dispatch $line} result]} {
        set response "ERR [binary encode hex [encoding convertto utf-8 $result]]"
    } else {set response "OK $result"}
    catch {puts $channel $response;flush $channel}
    close_client $channel
}

proc ::elevator_web::accept {channel address port} {
    variable buffers
    fconfigure $channel -blocking 0 -buffering line -encoding utf-8 -translation lf
    set buffers($channel) ""
    fileevent $channel readable [list ::elevator_web::read_client $channel]
}

proc ::elevator_web::start {{port 8766}} {
    variable listener
    if {$listener ne ""} {return [lindex [fconfigure $listener -sockname] end]}
    set listener [socket -server ::elevator_web::accept -myaddr 127.0.0.1 $port]
    set actual_port [lindex [fconfigure $listener -sockname] end]
    puts "Elevator VIO bridge listening on 127.0.0.1:$actual_port"
    return $actual_port
}

if {[info exists ::env(ELEVATOR_VIO_PORT)]} {
    ::elevator_web::start $::env(ELEVATOR_VIO_PORT)
} else {::elevator_web::start}
