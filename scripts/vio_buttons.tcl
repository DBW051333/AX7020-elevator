# Source in Vivado Hardware Manager Tcl console AFTER programming.
# press_hall up 3 short ; press_hall down 8 long
proc press_halls {up_floors down_floors gesture} {
    if {$gesture eq "short"} {set ms 150} elseif {$gesture eq "long"} {set ms 3500} else {error "Use short/long"}
    set masks [dict create]
    foreach direction {up down} floors [list $up_floors $down_floors] first {1 2} last {7 8} {
        set mask 0
        foreach floor $floors {
            if {![string is integer -strict $floor] || $floor<$first || $floor>$last} {
                error "Legal hall inputs: up 1..7, down 2..8"
            }
            set mask [expr {$mask | (1 << ($floor-$first))}]
        }
        dict set masks $direction $mask
    }
    if {([dict get $masks up] | [dict get $masks down])==0} {error "Select at least one hall input"}
    set vio [get_hw_vios -of_objects [current_hw_device]]
    if {[llength $vio]!=1} {error "Cannot uniquely identify VIO"}
    set probes [dict create]
    foreach direction {up down} {
        set probe [get_hw_probes -of_objects $vio -filter "NAME =~ *hall_${direction}*"]
        if {[llength $probe]!=1} {error "Cannot uniquely identify VIO button probe"}
        dict set probes $direction $probe
    }
    refresh_hw_vio $vio
    foreach direction {up down} {
        if {![regexp {^(0[xX])?0+$} [get_property OUTPUT_VALUE [dict get $probes $direction]]]} {
            error "Set both complete hall probes to 0 and release for at least 50 ms before using this helper"
        }
    }
    try {
        foreach direction {up down} {
            set_property OUTPUT_VALUE [format %02x [dict get $masks $direction]] [dict get $probes $direction]
        }
        commit_hw_vio $vio
        after $ms
    } finally {
        foreach direction {up down} {
            set_property OUTPUT_VALUE 00 [dict get $probes $direction]
        }
        commit_hw_vio $vio
    }
    after 50
    refresh_hw_vio $vio
}
proc press_hall {direction floor gesture} {
    if {$direction eq "up"} {
        press_halls [list $floor] {} $gesture
    } elseif {$direction eq "down"} {
        press_halls {} [list $floor] $gesture
    } else {error "Legal hall inputs: up 1..7, down 2..8"}
}
