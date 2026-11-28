# Additional implementation check for the vendor VIO/debug-hub bus constraints.
set root [file normalize [file join [file dirname [info script]] ..]]
exec python3 [file join $root scripts artifact_manifest.py]
open_checkpoint [file join $root build vivado elevator.runs impl_1 elevator_top_routed.dcp]
report_bus_skew -warn_on_violation -file [file join $root artifacts bus_skew.rpt]
puts "BUS SKEW REPORT GENERATED"
close_design
