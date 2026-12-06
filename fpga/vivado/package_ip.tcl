# =============================================================================
# package_ip.tcl - package riscv_soc_axi as a Vivado IP (step 2)
# -----------------------------------------------------------------------------
#   vivado -mode batch -source fpga/vivado/package_ip.tcl -tclargs board=zcu104
#
# Result: fpga/ip_repo/riscv_soc_axi/  (component.xml + hdl/ + xgui/)
#   VLNV  : user.org:user:riscv_soc_axi:1.0
#   Ports : S_AXI (AXI4-Lite slave, 16 KB), aclk, aresetn (active low),
#           done_irq (interrupt), uart_tx, gpio_out[7:0], gpio_in[7:0]
#   Param : UART_CLKS_PER_BIT (editable in the block design)
#
# Re-running the script re-packages from the current RTL (the hdl/ copy is
# refreshed) and bumps the core revision, so build_bd.tcl always picks up
# your latest changes.
# =============================================================================

source [file join [file dirname [file normalize [info script]]] common.tcl]

lassign [resolve_board $OPT(board) $OPT(part)] board_part part
banner "Packaging $IP_NAME into $IP_DIR (part $part)"

# Optional settings: warn instead of aborting if a property is not
# available in this Vivado version.
proc try_set {prop value obj} {
    if {[catch {set_property $prop $value $obj} err]} {
        puts "WARNING: could not set $prop: $err"
    }
}

# ---------------------------------------------------------------- fresh copy of the RTL
file delete -force $IP_DIR
file mkdir [file join $IP_DIR hdl]
foreach f $RTL_FILES {
    file copy -force [file join $ROOT_DIR $f] [file join $IP_DIR hdl $f]
}

# ---------------------------------------------------------------- temporary project
set pkg_proj_dir [file join $BUILD_DIR package_ip]
file delete -force $pkg_proj_dir
create_project -force pkg_$IP_NAME $pkg_proj_dir -part $part
foreach f $RTL_FILES {
    add_files -norecurse [file join $IP_DIR hdl $f]
}
set_property top $IP_NAME [current_fileset]
update_compile_order -fileset sources_1

ipx::package_project -root_dir $IP_DIR -vendor user.org -library user \
                     -taxonomy /UserIP -set_current true
set core [ipx::current_core]

# ---------------------------------------------------------------- identification
set_property name           $IP_NAME $core
set_property version        1.0 $core
set_property display_name   "RV32I RISC-V SoC (AXI4-Lite control)" $core
set_property description    "5-stage RV32I + Zicsr RISC-V SoC (SRAM, UART TX, GPIO, TOHOST mailbox). The PS loads programs and reads status over S_AXI." $core
set_property vendor_display_name "user" $core
set_property core_revision  [expr {[clock seconds] / 60 % 1000000}] $core
set_property supported_families {zynquplus Production virtexuplus Production kintexuplus Production} $core

# ---------------------------------------------------------------- interfaces
if {[llength [ipx::get_bus_interfaces S_AXI -of_objects $core]] == 0} {
    puts "INFO: S_AXI not inferred automatically, inferring aximm interfaces"
    ipx::infer_bus_interfaces xilinx.com:interface:aximm_rtl:1.0 $core
}
if {[llength [ipx::get_bus_interfaces S_AXI -of_objects $core]] == 0} {
    error "S_AXI interface could not be inferred - check the s_axi_* port names"
}
foreach busif {aclk aresetn} {
    if {[llength [ipx::get_bus_interfaces $busif -of_objects $core]] == 0} {
        puts "WARNING: interface '$busif' was not inferred"
    }
}
# Phase 7: keep the SPI / I2C pins as plain ports. Vivado may infer IIC or
# SPI bus interfaces from the *_scl_i/_o/_t names; plain ports are simpler
# to loop back or tie off in the block design.
foreach busif [ipx::get_bus_interfaces -of_objects $core] {
    set vlnv [get_property ABSTRACTION_TYPE_VLNV $busif]
    if {[string match "*iic*" $vlnv] || [string match "*spi*" $vlnv]} {
        puts "INFO: removing inferred interface [get_property NAME $busif] ($vlnv)"
        ipx::remove_bus_interface [get_property NAME $busif] $core
    }
}
ipx::associate_bus_interfaces -busif S_AXI -clock aclk $core
ipx::associate_bus_interfaces -clock aclk -reset aresetn $core

set rst_if [ipx::get_bus_interfaces aresetn -of_objects $core]
if {$rst_if ne ""} {
    set pol [ipx::get_bus_parameters POLARITY -of_objects $rst_if]
    if {$pol eq ""} { set pol [ipx::add_bus_parameter POLARITY $rst_if] }
    set_property value ACTIVE_LOW $pol
}

# ---------------------------------------------------------------- memory map (16 KB)
set saxi [ipx::get_bus_interfaces S_AXI -of_objects $core]
set mm [ipx::get_memory_maps S_AXI -of_objects $core]
if {$mm eq ""} {
    set mm [ipx::add_memory_map S_AXI $core]
    set_property slave_memory_map_ref S_AXI $saxi
}
set ab [lindex [ipx::get_address_blocks -of_objects $mm] 0]
if {$ab eq ""} {
    set ab [ipx::add_address_block reg0 $mm]
}
try_set range_dependency {} $ab
set_property range 16384 $ab
set_property width 32 $ab
try_set usage register $ab
puts "INFO: memory map [get_property name $mm] / [get_property name $ab]: range [get_property range $ab]"

# ---------------------------------------------------------------- parameters
set p_uart [ipx::get_user_parameters UART_CLKS_PER_BIT -of_objects $core]
if {$p_uart ne ""} {
    set_property display_name "UART clocks per bit (aclk Hz / baud)" $p_uart
    try_set value_validation_type range_long $p_uart
    try_set value_validation_range_minimum 4 $p_uart
    try_set value_validation_range_maximum 65535 $p_uart
    set_property value [uart_divider $OPT(freq) $OPT(baud)] $p_uart
    set hp [ipx::get_hdl_parameters UART_CLKS_PER_BIT -of_objects $core]
    if {$hp ne ""} { set_property value [uart_divider $OPT(freq) $OPT(baud)] $hp }
}
# The register decode is fixed at 14 address bits: do not let users change it
foreach pname {C_S_AXI_ADDR_WIDTH C_S_AXI_DATA_WIDTH} {
    set p [ipx::get_user_parameters $pname -of_objects $core]
    if {$p ne ""} { try_set enablement_value false $p }
}

# ---------------------------------------------------------------- save
ipx::create_xgui_files $core
ipx::update_checksums $core
set integrity_rc [catch {ipx::check_integrity $core} integrity_msg]
ipx::save_core $core
close_project

if {$integrity_rc} {
    puts "WARNING: ipx::check_integrity reported: $integrity_msg"
}
banner "IP packaged: user.org:user:${IP_NAME}:1.0  ->  $IP_DIR"
