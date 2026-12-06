# Phase 7 – Design notes: interrupts and peripherals

## 1. Problems found in the existing trap path (Phase 5)

The Phase 5 trap path was never exercised end to end. Reading `top_riscv.v` turned up these problems:

| # | Problem | Effect |
|---|---------|--------|
| T1 | On a trap, IF/ID and ID/EX are flushed but **EX/MEM is not**. The instruction in EX still completes, and `mepc` = its PC. | After `mret` the instruction **executes twice**. Non-idempotent code such as `addi x1,x1,1` or stores gives wrong results. |
| T2 | MRET is acted on in **WB**, but only IF/ID and ID/EX are flushed. | The two wrong-path instructions behind `mret` (in EX and MEM) **execute**. |
| T3 | `trap_en` has priority over `csr_en` in `csr_file`. | An **older** CSR write in WB during a trap is **lost**. |
| T4 | During a load-use stall, IF/ID ignores `flush`, because `stall` has priority in `if_id_reg`. | When a trap hits during a load-use stall, a stale instruction survives into the handler. |
| T5 | No valid bit for bubbles. | An interrupt taken while EX holds a bubble saves a meaningless `mepc`. |
| T6 | EBREAK, WFI and unknown SYSTEM encodings all decode as **ECALL**. Unknown opcodes are silently NOPs. | WFI traps. Illegal instructions are not reported. |
| T7 | Timer interrupt from a custom CSR `mtimecmp` (0x321). No MSI/MEI. | Not standard: FreeRTOS and Zephyr expect a memory-mapped CLINT and the `mip`/`mie` bits 3/7/11. |

## 2. New trap architecture

All traps and MRET are resolved **in EX**, the same place as branches:

```
sys_block  = csr_en_MEM | csr_en_WB          older CSR write still in flight
exc_EX     = ecall | ebreak | illegal        (control bits are 0 for bubbles)
irq_take   = irq_pending & mstatus.MIE & valid_EX & !mret_EX & !sys_block & !mem_stall
trap       = (irq_take | exc_EX & !sys_block) & !mem_stall
mret_go    = mret_EX & !sys_block & !mem_stall & !irq_take
sys_wait   = (exc_EX | mret_EX) & sys_block  -> hold PC, IF/ID, ID/EX; bubble into EX/MEM
kill_EX    = trap | sys_wait                 -> EX/MEM receives a bubble
```

What each part fixes:

- **trap:** `mepc = pc_EX`. The EX instruction is **killed**, which fixes T1. IF/ID and ID/EX are flushed, and the flush overrides the load-use stall, which fixes T4. PC goes to `mtvec`: direct mode, or vectored with `BASE + 4*cause` for interrupts. MEM and WB finish normally. `mtval` = PC for EBREAK, 0 otherwise.
- **mret:** redirect to `mepc` and restore MIE from MPIE in the same EX cycle. Younger instructions are flushed like a taken branch, which fixes T2.
- **sys_block:** a trap or MRET waits, at most 2 cycles, until older CSR writes have retired, which fixes T3.
- **valid_ID/EX/MEM/WB:** bubbles are tracked explicitly. Interrupts are only taken on a real instruction, which fixes T5. `minstret` counts retired instructions.
- **Interrupt priority:** MEI (11) > MSI (3) > MTI (7), as in the privileged spec.
- **SYSTEM decode:** ECALL (cause 11), EBREAK (3), MRET, WFI (executes as a NOP). Anything else, and any unknown opcode, raises an illegal instruction (cause 2). This fixes T6.

## 3. CSRs

| CSR | Address | Notes |
|-----|---------|-------|
| mstatus | 0x300 | MIE (3), MPIE (7). MPP (12:11) reads as 3, because the core is M-mode only. |
| misa | 0x301 | Read-only, RV32I |
| mie / mip | 0x304 / 0x344 | MSIE/MSIP (3), MTIE/MTIP (7), MEIE/MEIP (11). `mip` mirrors the SoC lines. |
| mtvec | 0x305 | MODE 0 = direct, 1 = vectored |
| mscratch, mepc, mcause, mtval | 0x340–0x343 | |
| mcycle(h), minstret(h) | 0xB00/0xB80, 0xB02/0xB82 | Writable |
| cycle(h), instret(h) | 0xC00/0xC80, 0xC02/0xC82 | Read-only shadows |
| mvendorid, marchid, mimpid, mhartid | 0xF11–0xF14 | Read as 0 |

The custom CSR 0x321 (`mtimecmp`) is **removed**. Use the CLINT instead.

## 4. SoC address map

| Base | Size | Slave | IRQ |
|------|------|-------|-----|
| 0x0000_0000 | 64 KB window (16 KB RAM) | SRAM (block RAM) | – |
| 0x0001_0000 | 64 KB | UART (TX + RX FIFOs) | PLIC source 1 |
| 0x0002_0000 | 64 KB | GPIO (8 out, 8 in, edge IRQ) | PLIC source 2 |
| 0x0003_0000 | 64 KB | Mailbox / TOHOST | – |
| 0x0004_0000 | 64 KB | Timer (32-bit down counter, prescaler, auto-reload) | PLIC source 3 |
| 0x0005_0000 | 64 KB | PWM (4 channels) | – |
| 0x0006_0000 | 64 KB | SPI master (modes 0–3) | PLIC source 4 |
| 0x0007_0000 | 64 KB | I2C master (open drain, clock stretching) | PLIC source 5 |
| 0x0200_0000 | 64 KB | CLINT (msip, mtimecmp, mtime) | MSI / MTI |
| 0x0C00_0000 | 64 MB | PLIC (7 sources, 1 context) | MEI |
| others | | Default slave: DECERR, reads 0xDEADBEEF | |

PLIC source 6 is the external `ext_irq` pin. In `riscv_soc_axi`, the PS can raise it through CTRL bit 1.

The bus is a parameterised 1-to-N AXI4-Lite crossbar (`axi_lite_xbar.v`, base/mask per slave). New peripherals use a shared `axil_regif.v` front-end. It turns AXI4-Lite into simple `wr_en`/`rd_en` register strobes, so every peripheral only has to describe its registers.

## 5. Verification

`testbench/tb_soc.sv` with `programs/phase7/*.S`. See `CHANGELOG.md` for the results and for the mutation check: bugs T1–T5 put back one at a time each make `irq_test` fail.

The interrupt stress test (irq_test test 9) runs the same loop twice: once with interrupts off and once with about 150 timer interrupts at varying offsets. It compares the checksums. The loop mixes loads, stores, branches and a load-use pair with an **accumulating** consumer (`add s4, s4, t2`). If that consumer executes on a wrong path, the checksum changes, which is how bug T4 becomes visible.
