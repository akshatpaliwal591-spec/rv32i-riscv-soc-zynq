# =============================================================================
# build_bd.tcl - Zynq UltraScale+ block design + bitstream + XSA (step 3)
# -----------------------------------------------------------------------------
#   vivado -mode batch -source fpga/vivado/build_bd.tcl -tclargs board=zcu104
#   vivado -mode batch -source fpga/vivado/build_bd.tcl -tclargs board=kv260_som freq=100 jobs=8
#   vivado -mode batch -source fpga/vivado/build_bd.tcl -tclargs board=zcu102 impl=0
#                                                  (block design only, open it in the GUI)
#
# Run package_ip.tcl first.
#
# Block design "system":
#
#   zynq_ultra_ps_e_0 (board preset)
#     M_AXI_HPM0_FPD --> AXI SmartConnect --> riscv_soc_axi_0/S_AXI  @ 0xA000_0000, 64 KB
#     pl_clk0 (freq MHz) --> every aclk ;  proc_sys_reset --> aresetn
#     pl_ps_irq0 <-- riscv_soc_axi_0/done_irq
#   gpio_in_const (xlconstant, gpio_in value) --> riscv_soc_axi_0/gpio_in
#   Phase 7 loopbacks inside the PL (no FPGA pins needed):
#     uart_tx --> uart_rx        spi_mosi --> spi_miso
#     i2c_scl_t --> i2c_scl_i    i2c_sda_t --> i2c_sda_i   (pulled-up, idle bus)
#   system_ila_0 probes: uart_tx, gpio_out[7:0], done_irq, pwm_out[3:0],
#                        spi_sck                                    (ila=1)
#
# No FPGA pin is used, so no XDC file is needed and the same script works on
# every Zynq UltraScale+ board. To drive real pins instead, make the ports
# external (make_bd_pins_external) and add an XDC for your board; for I2C
# use one IOBUF per line (O = *_o, T = *_t, I -> *_i).
#
# Outputs (fpga/build/):
#   vivado_<board>/riscv_zynq.xpr     Vivado project (open it in the GUI)
#   riscv_zynq_<board>.xsa            hardware platform for Vitis (with bitstream)
#   reports_<board>/                  timing + utilization after implementation
# =============================================================================

source [file join [file dirname [file normalize [info script]]] common.tcl]

lassign [resolve_board $OPT(board) $OPT(part)] board_part part
set tag      [expr {$OPT(board) ne "" && $OPT(board) ne "none" ? $OPT(board) : $part}]
set proj_dir [file join $BUILD_DIR vivado_$tag]
set rpt_dir  [file join $BUILD_DIR reports_$tag]
set xsa      [file join $BUILD_DIR riscv_zynq_$tag.xsa]
set div      [uart_divider $OPT(freq) $OPT(baud)]

if {![file exists [file join $IP_DIR component.xml]]} {
    error "IP not packaged yet: run fpga/vivado/package_ip.tcl first ($IP_DIR)"
}

banner "Block design for $tag ($part), pl_clk0 = $OPT(freq) MHz, UART divider = $div"

# ---------------------------------------------------------------- project
create_project -force riscv_zynq $proj_dir -part $part
if {$board_part ne ""} {
    set_property board_part $board_part [current_project]
} else {
    puts "WARNING: no board part: the PS gets default settings. DDR/MIO presets may be wrong."
}
set_property target_language Verilog [current_project]
set_property ip_repo_paths [list $IP_REPO] [current_project]
update_ip_catalog -rebuild

create_bd_design system

# ---------------------------------------------------------------- Zynq UltraScale+ PS
set ps [create_bd_cell -type ip -vlnv [latest_vlnv xilinx.com:ip:zynq_ultra_ps_e] zynq_ultra_ps_e_0]
if {$board_part ne ""} {
    apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e \
        -config {apply_board_preset "1"} $ps
}
# Only HPM0_FPD as master, PL clock 0, PL->PS interrupt 0
set_property -dict [list \
    CONFIG.PSU__USE__M_AXI_GP0 {1} \
    CONFIG.PSU__USE__M_AXI_GP1 {0} \
    CONFIG.PSU__USE__M_AXI_GP2 {0} \
    CONFIG.PSU__FPGA_PL0_ENABLE {1} \
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ $OPT(freq) \
    CONFIG.PSU__USE__IRQ0 {1} \
] $ps
if {[catch {set_property CONFIG.PSU__MAXIGP0__DATA_WIDTH {32} $ps} err]} {
    puts "INFO: keeping default HPM0 data width ($err)"
}

# ---------------------------------------------------------------- RISC-V IP
set rv_vlnv [latest_vlnv user.org:user:$IP_NAME]
puts "INFO: using $rv_vlnv"
set rv [create_bd_cell -type ip -vlnv $rv_vlnv ${IP_NAME}_0]
set_property CONFIG.UART_CLKS_PER_BIT $div $rv

# gpio_in tied to a constant (programs/selftest expects 0x5A)
set gin [create_bd_cell -type ip -vlnv [latest_vlnv xilinx.com:ip:xlconstant] gpio_in_const]
set_property -dict [list CONFIG.CONST_WIDTH {8} CONFIG.CONST_VAL [expr {$OPT(gpio_in)}]] $gin
connect_bd_net [get_bd_pins gpio_in_const/dout] [get_bd_pins ${IP_NAME}_0/gpio_in]

# Phase 7: loopbacks so the UART / SPI test programs run without wiring
connect_bd_net [get_bd_pins ${IP_NAME}_0/uart_tx]   [get_bd_pins ${IP_NAME}_0/uart_rx]
connect_bd_net [get_bd_pins ${IP_NAME}_0/spi_mosi]  [get_bd_pins ${IP_NAME}_0/spi_miso]
# I2C with nothing attached: a released line (t = 1) reads 1, as with a pull-up
connect_bd_net [get_bd_pins ${IP_NAME}_0/i2c_scl_t] [get_bd_pins ${IP_NAME}_0/i2c_scl_i]
connect_bd_net [get_bd_pins ${IP_NAME}_0/i2c_sda_t] [get_bd_pins ${IP_NAME}_0/i2c_sda_i]

# ---------------------------------------------------------------- AXI + clock + reset
apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config [list \
    Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} \
    Master {/zynq_ultra_ps_e_0/M_AXI_HPM0_FPD} \
    Slave  "/${IP_NAME}_0/S_AXI" \
    ddr_seg {Auto} intc_ip {New AXI SmartConnect} master_apm {0}] \
    [get_bd_intf_pins ${IP_NAME}_0/S_AXI]

# Make sure the HPM0 clock input is driven (automation normally does it)
set hpm_clk [get_bd_pins zynq_ultra_ps_e_0/maxihpm0_fpd_aclk]
if {[llength [get_bd_nets -quiet -of_objects $hpm_clk]] == 0} {
    connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] $hpm_clk
}

# done_irq -> PL-to-PS interrupt 0
connect_bd_net [get_bd_pins ${IP_NAME}_0/done_irq] [get_bd_pins zynq_ultra_ps_e_0/pl_ps_irq0]

# ---------------------------------------------------------------- debug (System ILA)
if {$OPT(ila)} {
    set ila [create_bd_cell -type ip -vlnv [latest_vlnv xilinx.com:ip:system_ila] system_ila_0]
    set_property -dict [list \
        CONFIG.C_MON_TYPE {NATIVE} \
        CONFIG.C_NUM_OF_PROBES {5} \
        CONFIG.C_PROBE0_WIDTH {1} \
        CONFIG.C_PROBE1_WIDTH {8} \
        CONFIG.C_PROBE2_WIDTH {1} \
        CONFIG.C_PROBE3_WIDTH {4} \
        CONFIG.C_PROBE4_WIDTH {1} \
        CONFIG.C_DATA_DEPTH {4096} \
    ] $ila
    connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0]  [get_bd_pins system_ila_0/clk]
    connect_bd_net [get_bd_pins ${IP_NAME}_0/uart_tx]       [get_bd_pins system_ila_0/probe0]
    connect_bd_net [get_bd_pins ${IP_NAME}_0/gpio_out]      [get_bd_pins system_ila_0/probe1]
    connect_bd_net [get_bd_pins ${IP_NAME}_0/done_irq]      [get_bd_pins system_ila_0/probe2]
    connect_bd_net [get_bd_pins ${IP_NAME}_0/pwm_out]       [get_bd_pins system_ila_0/probe3]
    connect_bd_net [get_bd_pins ${IP_NAME}_0/spi_sck]       [get_bd_pins system_ila_0/probe4]
} else {
    puts "INFO: ila=0, gpio_out / pwm_out / spi_sck / spi_cs_n are left unconnected"
}

# ---------------------------------------------------------------- address map
assign_bd_address
set seg [lindex [get_bd_addr_segs -quiet "zynq_ultra_ps_e_0/Data/SEG_${IP_NAME}_0_*"] 0]
if {$seg ne ""} {
    if {[catch {
        set_property range  64K        $seg
        set_property offset 0xA0000000 $seg
    } err]} {
        puts "WARNING: kept automatic address: $err"
    }
    puts "INFO: ${IP_NAME}_0 at [get_property offset $seg], range [get_property range $seg]"
} else {
    puts "WARNING: address segment of ${IP_NAME}_0 not found, check the Address Editor"
}

regenerate_bd_layout
validate_bd_design
save_bd_design

# ---------------------------------------------------------------- HDL wrapper
set bd_file [get_files system.bd]
set wrapper [make_wrapper -files $bd_file -top]
add_files -norecurse $wrapper
set_property top system_wrapper [current_fileset]
update_compile_order -fileset sources_1

# Save an address-map note next to the XSA
set fh [open [file join $BUILD_DIR address_map_$tag.txt] w]
foreach s [get_bd_addr_segs -quiet "zynq_ultra_ps_e_0/Data/SEG_*"] {
    puts $fh [format "%-50s offset %s  range %s" $s [get_property offset $s] [get_property range $s]]
}
close $fh

if {!$OPT(impl)} {
    banner "Block design ready (impl=0). Open $proj_dir/riscv_zynq.xpr in Vivado."
    finish 0
}

# ---------------------------------------------------------------- synth + impl + bitstream
banner "Synthesis + implementation + bitstream ($OPT(jobs) jobs)"
launch_runs impl_1 -to_step write_bitstream -jobs $OPT(jobs)
wait_on_run impl_1

set impl_run [get_runs impl_1]
if {[get_property PROGRESS $impl_run] ne "100%"} {
    error "implementation failed: [get_property STATUS $impl_run] - see $proj_dir/riscv_zynq.runs/impl_1/runme.log"
}

file mkdir $rpt_dir
open_run impl_1
report_timing_summary -max_paths 10 -file [file join $rpt_dir timing_summary.rpt]
report_utilization -hierarchical  -file [file join $rpt_dir utilization_hier.rpt]
report_utilization                -file [file join $rpt_dir utilization.rpt]
set wns [get_property STATS.WNS $impl_run]
set whs [get_property STATS.WHS $impl_run]

# ---------------------------------------------------------------- export for Vitis
write_hw_platform -fixed -include_bit -force -file $xsa

banner "DONE"
puts "  XSA (with bitstream) : $xsa"
puts "  WNS / WHS            : $wns ns / $whs ns"
puts "  Reports              : $rpt_dir"
puts "  Project              : $proj_dir/riscv_zynq.xpr"
if {$wns < 0 || $whs < 0} {
    puts "  WARNING: TIMING NOT MET. Re-run with a lower freq= (e.g. freq=50)."
    finish 2
}
finish 0
