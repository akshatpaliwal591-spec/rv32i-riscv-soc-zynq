# =============================================================================
# synth_check.tcl - out-of-context synthesis of riscv_soc_axi (step 1)
# -----------------------------------------------------------------------------
# Fast sanity check BEFORE packaging: does the RTL synthesise cleanly for the
# Zynq UltraScale+ part, how big is it, and does it meet the clock?
#
#   vivado -mode batch -source fpga/vivado/synth_check.tcl -tclargs board=zcu104
#   vivado -mode batch -source fpga/vivado/synth_check.tcl -tclargs part=xczu7ev-ffvc1156-2-e
#
# Output: fpga/build/synth_check/{utilization,timing,drc}.rpt, summary.txt
# Exit code 1 if latches are inferred or the post-synthesis timing estimate
# fails at the requested frequency.
# =============================================================================

source [file join [file dirname [file normalize [info script]]] common.tcl]

lassign [resolve_board $OPT(board) $OPT(part)] board_part part
set out_dir [file join $BUILD_DIR synth_check]
file mkdir $out_dir
set div [uart_divider $OPT(freq) $OPT(baud)]
set period [format %.3f [expr {1000.0 / $OPT(freq)}]]

banner "Synthesis check: $IP_NAME on $part @ $OPT(freq) MHz (UART divider $div)"

foreach f $RTL_FILES {
    read_verilog [file join $ROOT_DIR $f]
}

# Clock constraint for the out-of-context run
set xdc [file join $out_dir ooc_clock.xdc]
set fh [open $xdc w]
puts $fh "create_clock -name aclk -period $period \[get_ports aclk\]"
close $fh
read_xdc -mode out_of_context $xdc

synth_design -top $IP_NAME -part $part -mode out_of_context \
             -generic UART_CLKS_PER_BIT=$div

report_utilization    -file [file join $out_dir utilization.rpt]
report_timing_summary -file [file join $out_dir timing.rpt] -max_paths 10
report_drc            -file [file join $out_dir drc.rpt]

# ---------------------------------------------------------------- checks
# Counts by primitive name (exact numbers are in utilization.rpt)
set latches [get_cells -hierarchical -quiet -filter {REF_NAME == LDCE || REF_NAME == LDPE}]
set n_latch [llength $latches]
set luts    [llength [get_cells -hierarchical -quiet -filter {REF_NAME =~ LUT*}]]
set lutram  [llength [get_cells -hierarchical -quiet -filter {REF_NAME =~ RAM16* || REF_NAME =~ RAM32* || REF_NAME =~ RAM64* || REF_NAME =~ RAM128* || REF_NAME =~ RAM256*}]]
set ffs     [llength [get_cells -hierarchical -quiet -filter {REF_NAME =~ FD*}]]
set path    [lindex [get_timing_paths -quiet -setup -max_paths 1 -nworst 1] 0]
set wns     [expr {$path eq "" ? "n/a" : [get_property SLACK $path]}]

set summary [file join $out_dir summary.txt]
set fh [open $summary w]
foreach line [list \
    "part            : $part" \
    "clock           : $OPT(freq) MHz (period $period ns)" \
    "LUT cells       : $luts" \
    "LUTRAM cells    : $lutram" \
    "flip-flops      : $ffs" \
    "latches         : $n_latch" \
    "WNS (estimate)  : $wns ns" \
    "critical path   : [expr {$path eq "" ? "n/a" : "[get_property STARTPOINT_PIN $path] -> [get_property ENDPOINT_PIN $path]"}]" ] {
    puts $line
    puts $fh $line
}
close $fh

set rc 0
if {$n_latch > 0} {
    puts "ERROR: $n_latch latch(es) inferred:"
    foreach l [lrange $latches 0 19] { puts "   $l" }
    set rc 1
}
if {$wns ne "n/a" && $wns < 0} {
    puts "WARNING: timing estimate fails at $OPT(freq) MHz (WNS $wns ns)."
    puts "         Try freq=50, or look at the critical path in timing.rpt."
    set rc 1
}
puts "Reports written to $out_dir"
puts [expr {$rc == 0 ? "SYNTH CHECK: OK" : "SYNTH CHECK: PROBLEMS FOUND"}]
finish $rc
