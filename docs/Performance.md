# Performance Analysis

> **Disclaimer:** This analysis is derived by inspection of the RTL source code. No synthesis, place-and-route, or gate-level simulation has been performed. All area and timing figures are estimates. Assumptions are stated explicitly.

---

## 1. CPI (Cycles Per Instruction)

### Ideal CPI
In a stall-free, hazard-free execution, the pipeline issues one instruction per cycle:

```
Ideal CPI = 1.0
```

### Penalties

| Event | Cycles Added | Frequency (estimated) |
|-------|-------------|----------------------|
| Data hazard (EX→EX, MEM→EX) | 0 (forwarding) | ~30% of instructions in typical code |
| Load-use stall | +1 | ~10% of instructions (1 in 10 is LW followed by dependent) |
| Branch/Jump taken | +2 | ~15% of instructions (typical branch rate) |
| AXI memory transaction | +4 (read or write) | On every LW/SW |

### CPI Formula (simplified)

```
CPI ≈ 1.0 + (0.10 × 1) + (0.15 × 2) + (f_mem × 4)
```

Where `f_mem` is the fraction of instructions that are memory-mapped LW/SW.

### Test Program CPI

From the 22-instruction test program:

| Instructions | Count |
|--------------|-------|
| Total instructions | 22 |
| Load-use stall penalties | 1 (lw x6 → add x7) |
| AXI stalls (SW/LW) | 6 × ~4 cycles = 24 |
| Branch/jump penalties | 1 (jal x0,0 at end; halts in infinite loop) |

```
Effective cycles ≈ 22 (pipeline) + 1 (load-use) + 24 (AXI) + 2 (branch/halt)
                 ≈ 49 cycles to dispatch all instructions
Effective CPI ≈ 49 / 22 ≈ 2.2
```

> The dominant penalty is the AXI bus latency. Each memory-mapped store or load adds ~4 cycles of stall. This is expected for an educational AXI-Lite implementation without caching.

---

## 2. Pipeline Latency

### First-Instruction Latency (Reset to First WB)

```
After reset de-asserts:
Cycle 1: First instruction enters IF
Cycle 2: ID
Cycle 3: EX
Cycle 4: MEM
Cycle 5: WB (first register written)
```
**Latency = 5 cycles** (one full pipeline fill-time).

### Branch Misprediction Recovery

The design uses an **always-flush** strategy — no branch prediction. On a taken branch:

```
Branch in EX → flush IF and ID stages
Next instruction from branch target enters IF on cycle N+1
Result reaches WB on cycle N+5
```
**Recovery latency: 2 cycles penalty on every taken branch.**

### Trap Entry Latency

```
ECALL/IRQ detected in EX (cycle N)
→ All 4 pipeline stages flushed
→ First handler instruction enters IF at cycle N+1
→ Handler instruction reaches EX at cycle N+3
```
**Trap entry latency: 4 cycles** (4 flushed pipeline stages + 1 cycle for new PC to take effect).

### MRET Return Latency

Identical to trap entry: MRET is detected in WB, flushes all 4 stages, and redirects to `mepc`.

---

## 3. Throughput

### Peak Throughput (Ideal)

With no stalls and no branches:
```
Peak throughput = 1 instruction / clock cycle
```

At 50 MHz (as implied by `uart_tx` CLKS_PER_BIT = 5208 and 9600 baud default):
```
Peak throughput = 50 × 10⁶ instructions/second = 50 MIPS (ideal)
```

### Effective Throughput (Test Program)

```
Effective throughput ≈ 50 MHz / 2.2 CPI ≈ 22.7 MIPS
```

This drops significantly if the program is memory-intensive (many AXI transactions).

---

## 4. Critical Path Analysis (Estimated)

**Assumption:** Synthesis to a generic 7-series FPGA technology (e.g., Artix-7) or 28 nm ASIC standard cell library. No actual synthesis has been run.

### Likely Critical Path Candidates

| Path | Logic Depth (estimated) |
|------|------------------------|
| IF → PC mux (trap/branch/normal) → IFU → IMEM | 1 MUX + ROM read |
| ID → imm_gen + register read → ID/EX FF | Combinational; short |
| EX → forwarding mux → ALU → branch compare → branch_taken | **Likely critical path** |
| EX → CSR wdata mux (SET/CLEAR involves 2 levels of logic) | Moderate |
| MEM → AXI master FSM transitions | Sequential; pipelined |
| WB → write_data mux (3-way) → register file write | Short |

### Critical Path Detail: EX Stage

```
[Forwarding mux (2 levels)] → [ALU input]
→ [ALU operation (up to 32-bit adder or comparator)]
→ [branch_taken combinational evaluation]
→ [branch_target computation (PC + imm)]
→ [EX/MEM pipeline register setup time]
```

The 32-bit adder in the ALU (ADD/ADDI/address computation) sets the minimum EX stage cycle time. For an FPGA LUT implementation, a 32-bit ripple-carry adder is typically 5–8 ns; with carry-lookahead (synthesis auto-insertion), 2–3 ns.

**Estimated maximum frequency:**

| Technology | Estimated Fmax |
|------------|---------------|
| Artix-7 FPGA (-1 speed grade) | ~100–150 MHz |
| Zynq-7000 (-1 speed grade) | ~150–200 MHz |
| 28 nm ASIC typical | ~400–600 MHz |

> These are rough estimates. Actual synthesis would be required for accurate figures.

---

## 5. Resource Usage (Estimated)

### FPGA Resource Estimate (Artix-7 equivalent)

**Assumption:** No DSP blocks used (all arithmetic is in fabric). No BRAM used (all memory inferred from registers/LUTs).

| Resource | Estimated Usage |
|----------|----------------|
| LUTs (Logic) | ~1,500 – 2,500 |
| Flip-Flops | ~800 – 1,200 |
| BRAM (36K) | 0 (memory is inferred as distributed RAM) |
| DSP48 | 0 |
| I/O Pins | 20 (clk, reset, uart_tx, gpio_out[7:0], gpio_in[7:0], ext_irq) |

**Breakdown by module (rough LUT estimate):**

| Module | LUTs (approx) |
|--------|--------------|
| ALU (32-bit, ~24 operations) | 300–500 |
| Control unit (combinational decoder) | 100–150 |
| Register file (32 × 32-bit, distributed) | 400–600 |
| Pipeline registers (4 × ~100 bits each) | 150–250 |
| CSR file (11 × 32-bit registers + logic) | 200–350 |
| Forwarding unit | 20–40 |
| Hazard detection | 10–20 |
| AXI master FSM | 30–50 |
| AXI interconnect | 30–50 |
| SRAM (256 × 32-bit, distributed) | 200–300 |
| UART TX | 50–80 |
| GPIO | 20–30 |
| **Total** | **~1,510 – 2,420** |

### ASIC Estimate (28 nm, typical standard cell)

| Metric | Estimate |
|--------|---------|
| Core area | ~0.05 – 0.1 mm² |
| Power @ 100 MHz | ~1 – 5 mW (dynamic, excluding memory) |

---

## 6. Memory Bandwidth

### Instruction Memory
- **Access type:** Combinational (zero-cycle read)
- **Width:** 32 bits / cycle
- **Bandwidth:** 1 instruction word / clock cycle = 4 bytes / cycle = 200 MB/s @ 50 MHz

### Data Memory (AXI SRAM)
- **Read latency:** ~4 cycles per transaction
- **Write latency:** ~4 cycles per transaction
- **Effective bandwidth:** 4 bytes / 4 cycles = 1 byte/cycle = 50 MB/s @ 50 MHz

### CSR File
- **Read:** 1 cycle (combinational)
- **Write:** 1 cycle (registered)
- **Effective bandwidth:** 1 CSR / cycle (no bus overhead)

---

## 7. Pipeline Efficiency

```
Pipeline efficiency = Ideal CPI / Effective CPI
                    = 1.0 / 2.2
                    ≈ 45%
```

The primary efficiency loss is AXI bus latency on every memory-mapped I/O operation. A data cache with hit rate ≥ 90% would push efficiency above 80%.

---

## 8. Comparison to Academic Baseline

| Metric | This Design | RISC-V Textbook (Patterson & Hennessy) |
|--------|-------------|--------------------------------------|
| Pipeline depth | 5 stages | 5 stages |
| Branch strategy | Always flush (2-cycle penalty) | Assume not-taken + flush |
| Forwarding | EX→EX, MEM→EX | EX→EX, MEM→EX |
| Load penalty | 1 cycle stall | 1 cycle stall |
| Memory latency | 4 cycles (AXI) | 1 cycle (ideal) |
| CSR support | Yes (Zicsr + M-mode) | No |
| Peripheral bus | AXI-Lite | No |
