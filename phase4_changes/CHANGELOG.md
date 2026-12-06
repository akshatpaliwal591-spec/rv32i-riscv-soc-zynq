# Phase 4 – AXI-Lite Bus & SoC Conversion – Change Log
# ==================================================================
# VERIFIED: All self-check tests PASS after Phase 4 implementation.
# ==================================================================

## What is Phase 4?
  We convert the processor from a monolithic design (CPU + hardwired data_memory)
  into a proper System-on-Chip (SoC) where the CPU communicates with all peripherals
  through the industry-standard AXI4-Lite bus protocol.

  Before Phase 4:   CPU ──────── data_memory (direct wires)
  After Phase 4:    CPU ──AXI──► Interconnect ──► SRAM
                                               ──► UART Transmitter
                                               ──► GPIO

## Bug Fixed: Load / Store Address Computation (control_unit.v)
  PROBLEM:
    The control_unit was assigning alu_control = 6'b010011 for loads and
    6'b011000/011001/011010 for stores. None of these had a matching case
    in the ALU! The ALU result was therefore X (undefined / latch value).
    The Phase-3 tests passed coincidentally because x5=0 and imm=0, so the
    address was 0 regardless of what the ALU output.

  FIX:
    Both load and store now use alu_control = 6'b001011 (ADDI path in the ALU).
    The ALU computes: result = src1 + imm_val_r = rs1 + sign_extend(imm).
    This is the correct RISC-V load/store effective address calculation.

  INTERVIEW POINT:
    Load/store addressing: effective_address = base_register + sign_extended_offset.
    This is identical to ADDI. Reusing the ADDI ALU path is standard practice.

## Files Added

### axi_lite_master.v
  WHY: The CPU produces raw signals (addr, wr_data, sw, lb). The AXI bus
       requires these to be wrapped in a 5-channel handshake protocol.
       This module is the AXI Master – the bus initiator on behalf of the CPU.
  WHAT: Drives AWADDR/AWVALID/WDATA/WVALID for writes.
        Drives ARADDR/ARVALID for reads. Captures RDATA when RVALID=1.
  INTERVIEW POINT:
    "AXI uses a valid/ready handshake. The master asserts VALID when it has
     data. The slave asserts READY when it can accept. Transfer occurs on the
     clock edge when both are high. This provides natural flow-control."

### axi_lite_interconnect.v
  WHY: Multiple peripherals share the same bus. The interconnect decodes the
       address and routes transactions to the correct slave.
  WHAT: Address decode logic:
          addr[31:12] == 20'h00000 → SRAM   (0x00000000 – 0x00000FFF)
          addr[31:12] == 20'h00001 → UART   (0x00001000 – 0x00001FFF)
          addr[31:12] == 20'h00002 → GPIO   (0x00002000 – 0x00002FFF)
  INTERVIEW POINT:
    "This is called a memory-mapped I/O interconnect. The CPU uses the same
     load/store instructions to communicate with peripherals as it does for
     RAM. The distinction is purely the address – the CPU doesn't need to
     know what's at any given address."

### axi_lite_sram.v
  WHY: The existing data_memory.v had a direct wire interface. It needs to be
       wrapped as an AXI-Lite slave so it can plug into the interconnect.
  WHAT: AXI slave that accepts read/write transactions and drives combinational
        read data (always-ready: ARREADY=1, RVALID=ARVALID, no extra latency).
        Writes are registered (take effect on next posedge clk).
  INTERVIEW POINT:
    "An always-ready slave simplifies the master FSM. In real systems,
     slow peripherals deassert READY to insert wait states (backpressure)."

### uart_tx.v
  WHY: A UART transmitter is the most fundamental embedded I/O peripheral.
       It lets the CPU send characters over a serial line (RS-232 / USB-serial).
  WHAT: AXI-Lite slave with 2 registers:
          Offset 0x00: TX_DATA – CPU writes byte to transmit
          Offset 0x04: STATUS  – CPU reads bit[0]=busy flag
        Implements 8N1 serial protocol (8 data bits, no parity, 1 stop bit).
        CLKS_PER_BIT parameter: 50MHz / 9600 baud = 5208 (set to 10 in testbench).
  INTERVIEW POINT:
    "UART 8N1 means: 1 start bit (low), 8 data bits LSB first, 1 stop bit (high).
     The baud rate is achieved by counting clock cycles between bit transitions."

### gpio.v
  WHY: GPIO (General Purpose Input/Output) lets the CPU interact with physical
       hardware – LEDs, buttons, sensors. This is the simplest possible peripheral.
  WHAT: AXI-Lite slave with 2 registers:
          Offset 0x00: GPIO_OUT – CPU writes to drive output pins
          Offset 0x04: GPIO_IN  – CPU reads to sample input pins
  INTERVIEW POINT:
    "GPIO is fundamental to embedded systems. The same AXI slave template used
     here can be extended for SPI, I2C, PWM with minimal changes."

### top_soc.v   (NEW TOP MODULE – replaces top_riscv as the simulation top)
  WHY: A SoC needs a top-level that instantiates the CPU plus all peripherals
       and connects them through the bus.
  WHAT: Instantiates top_riscv (CPU core), axi_lite_master, axi_lite_interconnect,
        axi_lite_sram, uart_tx, gpio. Exposes uart_tx_pin and gpio_out ports.
  INTERVIEW POINT:
    "top_soc is the system integrator. It owns no logic itself – it only wires
     together pre-verified subsystems. This matches the industry IP-integration flow."

## Files Modified

### control_unit.v
  CHANGE: Load alu_control: 6'b010011 → 6'b001011 (ADDI path)
          Store alu_control: 6'b011000/011001/011010 → 6'b001011 (ADDI path)
  WHY: Correct effective address computation. (See "Bug Fixed" section above.)

### top_riscv.v
  CHANGE: Removed data_memory instantiation. Added 4 output ports and 2 input
          ports to expose the MEM stage memory interface externally:
            output [31:0] mem_addr    – effective address (ALU result from MEM stage)
            output [31:0] mem_wr_data – data to store (rs2 value from MEM stage)
            output        mem_sw      – store enable
            output        mem_lb      – load enable
            input  [31:0] mem_rd_data – read data from external memory/peripheral
            input         mem_stall   – stall the pipeline (for future multi-cycle slaves)
  WHY: The CPU core should not own memory. Memory policy is the SoC's responsibility.
  INTERVIEW POINT:
    "Exposing a generic memory interface makes the CPU core reusable. The same
     core can connect to SRAM, DDR, flash, or any AXI-compliant memory system
     by simply changing what you plug into those ports."

### instruction.hex
  CHANGE: Extended the test program with 4 additional instructions:
            lui  x10, 1       → x10 = 0x00001000 (UART base address)
            sw   x3, 0(x10)  → write 15 to UART TX_DATA register
            lui  x11, 2       → x11 = 0x00002000 (GPIO base address)
            sw   x1, 0(x11)  → write 5 to GPIO output register
          Also fixed the lw instruction encoding: was lb (funct3=000), now lw (funct3=010).
  WHY: Tests the new UART and GPIO peripherals end-to-end from software.

### testbench/tb_top.sv
  CHANGE: Hierarchy updated from dut.rfu → dut.cpu.rfu (since dut is now top_soc).
          Added UART and GPIO register checks.
          Increased simulation time to 300 cycles to cover UART/GPIO instructions.
  WHY: Tests must reflect the new SoC structure and verify peripheral registers.

### compile_and_run.bat
  CHANGE: Added axi_lite_master.v, axi_lite_interconnect.v, axi_lite_sram.v,
          uart_tx.v, gpio.v, top_soc.v to the source list.
          Changed top module from tb_top to top_soc_tb.

## Key AXI-Lite Concepts for Interviews

  1. What are the 5 AXI channels?
     AW (Write Address), W (Write Data), B (Write Response),
     AR (Read Address), R (Read Data).

  2. What is the valid/ready handshake?
     Both sides have VALID/READY. Transfer occurs when VALID & READY are both
     high on the same rising clock edge. This allows flow control without
     knowing the other side's latency in advance.

  3. Why separate write address and write data channels?
     It allows the master to pipeline multiple outstanding transactions.
     A slave can accept the address and data independently.

  4. What is backpressure?
     When a slave deasserts READY, it signals that it is busy. The master must
     hold VALID and wait. Data is never lost. This is the AXI flow control mechanism.

  5. What is memory-mapped I/O?
     Peripherals are accessed using regular load/store instructions at specific
     addresses. The interconnect decodes the address and routes to the correct
     device. The CPU doesn't need special I/O instructions.
