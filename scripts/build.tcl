# Run from any directory: vivado -mode batch -source scripts/build.tcl
set root [file normalize [file join [file dirname [info script]] ..]]
exec python3 [file join $root scripts check_simulation.py]
file delete -force [file join $root artifacts build_pass.txt] [file join $root artifacts manifest.json]
exec python3 [file join $root scripts artifact_manifest.py] --capture
set_param general.maxThreads 2
set project_dir [file join $root build vivado]
create_project elevator $project_dir -part xc7z020clg400-2 -force
set_property target_language Verilog [current_project]
set_property simulator_language Mixed [current_project]
add_files [glob [file join $root rtl *.sv]]
add_files -fileset constrs_1 [file join $root constraints ax7020.xdc]
set_property top elevator_top [current_fileset]
create_ip -name vio -vendor xilinx.com -library ip -version 3.0 -module_name lift_vio
set_property -dict [list \
    CONFIG.C_NUM_PROBE_IN {8} CONFIG.C_NUM_PROBE_OUT {3} \
    CONFIG.C_PROBE_IN0_WIDTH {2} CONFIG.C_PROBE_IN1_WIDTH {6} \
    CONFIG.C_PROBE_IN2_WIDTH {4} CONFIG.C_PROBE_IN3_WIDTH {6} \
    CONFIG.C_PROBE_IN4_WIDTH {16} CONFIG.C_PROBE_IN5_WIDTH {16} \
    CONFIG.C_PROBE_IN6_WIDTH {16} CONFIG.C_PROBE_IN7_WIDTH {16} \
    CONFIG.C_PROBE_OUT0_WIDTH {7} CONFIG.C_PROBE_OUT1_WIDTH {7} \
    CONFIG.C_PROBE_OUT2_WIDTH {1} \
    CONFIG.C_PROBE_OUT0_INIT_VAL {0x00} CONFIG.C_PROBE_OUT1_INIT_VAL {0x00} \
    CONFIG.C_PROBE_OUT2_INIT_VAL {0x0}] [get_ips lift_vio]
generate_target all [get_ips lift_vio]
update_compile_order -fileset sources_1
launch_runs synth_1 -jobs 2
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {error "Synthesis failed"}
launch_runs impl_1 -to_step write_bitstream -jobs 2
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {error "Implementation/bitstream failed"}
open_run impl_1
set out [file join $root artifacts]
file mkdir $out
report_timing_summary -delay_type min_max -report_unconstrained -file [file join $out timing.rpt]
report_utilization -file [file join $out utilization.rpt]
report_drc -file [file join $out drc.rpt]
report_route_status -file [file join $out routing.rpt]
set setup [get_timing_paths -delay_type max -max_paths 1]
set hold [get_timing_paths -delay_type min -max_paths 1]
if {[llength $setup]==0 || [llength $hold]==0} {error "Missing timing paths"}
if {[get_property SLACK $setup]<0 || [get_property SLACK $hold]<0} {error "Timing failed"}
if {[llength [get_drc_violations -filter {SEVERITY == Error}]]>0} {error "DRC errors"}
write_debug_probes -force [file join $out elevator_top.ltx]
file copy -force [file join $project_dir elevator.runs impl_1 elevator_top.bit] [file join $out elevator_top.bit]
file copy -force [file join $root build simulation_pass.json] [file join $out simulation_pass.json]
set f [open [file join $out build_pass.txt] w]
puts $f "PART=xc7z020clg400-2"
puts $f "WNS=[get_property SLACK $setup]"
puts $f "WHS=[get_property SLACK $hold]"
puts $f "VIVADO=[version -short]"
close $f
if {[catch {exec python3 [file join $root scripts artifact_manifest.py] --create} err]} {
    file delete -force [file join $out build_pass.txt]
    error $err
}
puts "BUILD PASSED: $out"
close_project
