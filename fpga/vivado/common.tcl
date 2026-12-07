# =============================================================================
# common.tcl - shared settings for the RISC-V IP Vivado scripts
# -----------------------------------------------------------------------------
# Sourced by synth_check.tcl, package_ip.tcl and build_bd.tcl.
#
# Options are passed after -tclargs as key=value pairs, e.g.
#   vivado -mode batch -source build_bd.tcl -tclargs board=zcu104 freq=100
#
#   board  = keyword of the board files (zcu102, zcu104, zcu106,
#            ultra96v2, kv260_som, kr260_som ...)          default zcu104
#   part   = explicit FPGA part; used if board files are not
#            installed or for synth_check.tcl              default from board
#   freq   = PL clock pl_clk0 in MHz                       default 100
#   baud   = UART baud rate                                default 115200
#   jobs   = parallel Vivado jobs                          default 4
#   gpio_in= value driven on the IP's gpio_in pins         default 0x5A
#            (programs/selftest expects 0x5A)
#   ila    = 1: add a System ILA on uart_tx/gpio_out/done   default 1
#   impl   = 1: run synthesis, implementation, bitstream   default 1
#            0: only create the block design
# =============================================================================

set SCRIPT_DIR [file dirname [file normalize [info script]]]
set ROOT_DIR   [file normalize [file join $SCRIPT_DIR .. ..]]
set BUILD_DIR  [file join $ROOT_DIR fpga build]
set IP_REPO    [file join $ROOT_DIR fpga ip_repo]
set IP_NAME    riscv_soc_axi
set IP_DIR     [file join $IP_REPO $IP_NAME]

# RTL files that make up the IP (relative to the project root).
# NOT included: data_memory.v, data_path.v, top_tb.v (legacy) and testbenches.
set RTL_FILES {
    riscv_soc_axi.v
    top_soc.v
    top_riscv.v
    alu.v
    control_unit.v
    pipeline_regs.v
    forwarding_unit.v
    hazard_detection.v
    register_file.v
    csr_file.v
    imm_gen.v
    instruction_fetch_unit.v
    INSTRUCTION_MEMORY.v
    axi_lite_master.v
    imem_bridge.v
    axil_regif.v
    axi_lite_xbar.v
    axi_lite_sram.v
    uart.v
    gpio.v
    timer.v
    pwm.v
    spi_master.v
    i2c_master.v
    clint.v
    plic.v
    mailbox.v
}

# ---------------------------------------------------------------- arguments
array set OPT {
    board    zcu104
    part     ""
    freq     100
    baud     115200
    jobs     4
    gpio_in  0x5A
    ila      1
    impl     1
}
foreach a $argv {
    if {[regexp {^([A-Za-z_]+)=(.*)$} $a -> k v]} {
        if {![info exists OPT($k)]} {
            puts "WARNING: unknown option '$k' ignored (known: [array names OPT])"
        } else {
            set OPT($k) $v
        }
    } else {
        puts "WARNING: argument '$a' ignored (expected key=value)"
    }
}

# UART divider = round(freq / baud)
proc uart_divider {freq_mhz baud} {
    return [expr {int(round($freq_mhz * 1.0e6 / $baud))}]
}

# Latest available VLNV of an IP (e.g. xilinx.com:ip:system_ila)
proc latest_vlnv {pattern} {
    set defs [lsort -dictionary [get_ipdefs -all -quiet "${pattern}:*"]]
    if {[llength $defs] == 0} {
        error "IP '$pattern' not found in the catalog"
    }
    return [lindex $defs end]
}

# Resolve board part + FPGA part from the 'board' / 'part' options.
# Returns a list {board_part part}; board_part may be "" (part-only flow).
proc resolve_board {board part} {
    set bp ""
    if {$board ne "" && $board ne "none"} {
        set bp [lindex [get_board_parts -quiet -latest_file_version "*${board}*"] 0]
        if {$bp eq ""} {
            puts "WARNING: no board files match '*${board}*'."
            puts "         Install them (Vivado: Tools > Vivado Store > Boards) or pass part=<fpga part>."
        }
    }
    if {$part eq "" && $bp ne ""} {
        set part [get_property PART_NAME [get_board_parts $bp]]
    }
    if {$part eq ""} {
        error "cannot determine the FPGA part: install board files for '$board' or pass part=..."
    }
    return [list $bp $part]
}

# End the script: exit Vivado in batch mode, but only stop the script when it
# was sourced from the GUI Tcl console (a plain 'exit' would close the GUI).
proc finish {rc} {
    if {[info exists ::rdi::mode] && $::rdi::mode eq "gui"} {
        puts "(script finished with code $rc - GUI mode, Vivado stays open)"
        return -code return
    }
    exit $rc
}

proc banner {msg} {
    puts ""
    puts "==================================================================="
    puts "  $msg"
    puts "==================================================================="
}

file mkdir $BUILD_DIR
