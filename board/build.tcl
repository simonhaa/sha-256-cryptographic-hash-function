# Run with vivado -mode batch -source board/build.tcl
set root [file normalize [file join [file dirname [info script]] ..]]
set out [file join $root build nexys_a7]
file mkdir $out
cd $out
create_project -in_memory -part xc7a100tcsg324-1
read_verilog [glob [file join $root src round_functions *.v]]
read_verilog [glob [file join $root src *.v]]
read_verilog [list [file join $root board nexys_a7_hash.v]]
read_xdc [list [file join $root board nexys_a7_hash.xdc]]
synth_design -top nexys_a7_hash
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
write_bitstream -force nexys_a7_hash.bit
