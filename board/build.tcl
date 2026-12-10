# Run with vivado -mode batch -source board/build.tcl
set root [file normalize [file join [file dirname [info script]] ..]]
set out [file join $root build nexys_a7]
file mkdir $out
cd $out
create_project -in_memory -part xc7a100tcsg324-1
read_verilog [glob [file join $root src round_functions *.v]]
read_verilog [glob [file join $root src *.v]]
read_xdc [list [file join $root constraints Nexys-A7-100T-Master.xdc]]
synth_design -top sha256_top
# Configuration bank settings from the Nexys A7 profile on lmc.
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
opt_design
place_design
route_design
report_timing_summary -file timing.rpt
report_utilization -file utilization.rpt
report_drc -file drc.rpt
foreach delay_type {max min} {
    set path [get_timing_paths -delay_type $delay_type -max_paths 1]
    if {![llength $path] || [get_property SLACK $path] < 0} {
        error "Timing failed for delay type $delay_type"
    }
}
write_bitstream -force sha256_top.bit
