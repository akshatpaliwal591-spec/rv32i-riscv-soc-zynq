#!/usr/bin/env python3
"""
rvasm.py - tiny RV32I + Zicsr assembler (no GCC needed)
=======================================================
Produces a $readmemh file with ONE 32-bit word per line, the format used by
instruction_memory (Phase 6) and by tools/hex2header.py.

USAGE:
    python rvasm.py <input.S> <output.hex> [--listing]

SUPPORTED:
    R : add sub sll slt sltu xor srl sra or and
    I : addi slti sltiu xori ori andi slli srli srai jalr
        lb lh lw lbu lhu
    S : sb sh sw
    B : beq bne blt bge bltu bgeu
    U : lui auipc        J : jal
    CSR: csrrw csrrs csrrc csrrwi csrrsi csrrci (CSR by number or name)
    SYS: ecall ebreak mret wfi fence
    Pseudo: nop, li rd,imm (12-bit or lui+addi), la rd,label, mv, not, neg,
            j label, jr rs, call label, ret, beqz/bnez/bltz/bgez/blez/bgtz,
            bgt/ble/bgtu/bleu, seqz, snez, csrr rd,csr, csrw/csrs/csrc csr,rs,
            csrwi/csrsi/csrci csr,zimm
    Directives: .word value, .equ NAME, value (constants usable anywhere a
            number is), labels "name:", comments "#" or "//"
    Registers: x0-x31 or ABI names (zero ra sp gp tp t0-t6 s0-s11 a0-a7 fp)
"""
import re
import sys

ABI = {"zero": 0, "ra": 1, "sp": 2, "gp": 3, "tp": 4, "t0": 5, "t1": 6, "t2": 7,
       "s0": 8, "fp": 8, "s1": 9, "a0": 10, "a1": 11, "a2": 12, "a3": 13, "a4": 14,
       "a5": 15, "a6": 16, "a7": 17, "s2": 18, "s3": 19, "s4": 20, "s5": 21,
       "s6": 22, "s7": 23, "s8": 24, "s9": 25, "s10": 26, "s11": 27, "t3": 28,
       "t4": 29, "t5": 30, "t6": 31}
CSRS = {"mstatus": 0x300, "misa": 0x301, "mie": 0x304, "mtvec": 0x305,
        "mscratch": 0x340, "mepc": 0x341, "mcause": 0x342, "mtval": 0x343,
        "mip": 0x344, "mcycle": 0xB00, "mcycleh": 0xB80, "minstret": 0xB02,
        "minstreth": 0xB82, "cycle": 0xC00, "cycleh": 0xC80, "instret": 0xC02,
        "instreth": 0xC82, "mvendorid": 0xF11, "marchid": 0xF12,
        "mimpid": 0xF13, "mhartid": 0xF14}
CONSTS = {}                                # filled by .equ

R_OPS = {"add": (0, 0x00), "sub": (0, 0x20), "sll": (1, 0x00), "slt": (2, 0x00),
         "sltu": (3, 0x00), "xor": (4, 0x00), "srl": (5, 0x00), "sra": (5, 0x20),
         "or": (6, 0x00), "and": (7, 0x00)}
I_ALU = {"addi": 0, "slti": 2, "sltiu": 3, "xori": 4, "ori": 6, "andi": 7}
SHIFT_I = {"slli": (1, 0x00), "srli": (5, 0x00), "srai": (5, 0x20)}
LOADS = {"lb": 0, "lh": 1, "lw": 2, "lbu": 4, "lhu": 5}
STORES = {"sb": 0, "sh": 1, "sw": 2}
BRANCH = {"beq": 0, "bne": 1, "blt": 4, "bge": 5, "bltu": 6, "bgeu": 7}
CSR_OPS = {"csrrw": 1, "csrrs": 2, "csrrc": 3, "csrrwi": 5, "csrrsi": 6, "csrrci": 7}


class AsmError(Exception):
    pass


def reg(t):
    t = t.strip().lower()
    if t in ABI:
        return ABI[t]
    m = re.fullmatch(r"x(\d+)", t)
    if m and int(m.group(1)) < 32:
        return int(m.group(1))
    raise AsmError(f"bad register '{t}'")


def num(t, labels=None, pc=None, rel=False):
    t = t.strip()
    if labels is not None and t in labels:
        return labels[t] - pc if rel else labels[t]
    if t in CONSTS:
        return CONSTS[t]
    neg = t.startswith("-") and t[1:].strip() in CONSTS
    if neg:
        return -CONSTS[t[1:].strip()]
    try:
        return int(t, 0)
    except ValueError:
        raise AsmError(f"bad number/label '{t}'")


def csr_num(t):
    t = t.strip().lower()
    return CSRS[t] if t in CSRS else num(t)


def check_range(v, bits, signed=True, what="immediate"):
    lo, hi = (-(1 << (bits - 1)), (1 << (bits - 1)) - 1) if signed else (0, (1 << bits) - 1)
    if not lo <= v <= hi:
        raise AsmError(f"{what} {v} out of range [{lo}, {hi}]")


def enc_r(f7, rs2, rs1, f3, rd, op):
    return (f7 << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op


def enc_i(imm, rs1, f3, rd, op):
    check_range(imm, 12)
    return ((imm & 0xFFF) << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op


def enc_s(imm, rs2, rs1, f3, op=0x23):
    check_range(imm, 12)
    imm &= 0xFFF
    return ((imm >> 5) << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | ((imm & 0x1F) << 7) | op


def enc_b(off, rs2, rs1, f3):
    check_range(off, 13, what="branch offset")
    if off & 1:
        raise AsmError("branch offset must be even")
    o = off & 0x1FFF
    return (((o >> 12) & 1) << 31) | (((o >> 5) & 0x3F) << 25) | (rs2 << 20) | (rs1 << 15) | \
           (f3 << 12) | (((o >> 1) & 0xF) << 8) | (((o >> 11) & 1) << 7) | 0x63


def enc_u(imm20, rd, op):
    check_range(imm20, 20, signed=False, what="upper immediate")
    return (imm20 << 12) | (rd << 7) | op


def enc_j(off, rd):
    check_range(off, 21, what="jump offset")
    o = off & 0x1FFFFF
    return (((o >> 20) & 1) << 31) | (((o >> 1) & 0x3FF) << 21) | (((o >> 11) & 1) << 20) | \
           (((o >> 12) & 0xFF) << 12) | (rd << 7) | 0x6F


def mem_operand(t):
    m = re.fullmatch(r"\s*(-?\w*)\s*\(\s*(\w+)\s*\)\s*", t)
    if not m:
        raise AsmError(f"bad memory operand '{t}' (expected imm(reg))")
    return (num(m.group(1)) if m.group(1) else 0), reg(m.group(2))


def is_number(t):
    if t.strip() in CONSTS:
        return True
    try:
        int(t.strip(), 0)
        return True
    except ValueError:
        return False


def li_size(args):
    if not is_number(args[1]):            # li rd, label -> always lui+addi
        return 2
    v = num(args[1]) & 0xFFFFFFFF
    sv = v - (1 << 32) if v & 0x80000000 else v
    return 1 if -2048 <= sv <= 2047 else 2


def parse(src):
    """Return list of (line_no, pc, mnemonic, args) and label table."""
    items, labels, pc = [], {}, 0
    for ln, raw in enumerate(src.splitlines(), 1):
        line = re.split(r"#|//", raw, maxsplit=1)[0].strip()
        while True:
            m = re.match(r"^([A-Za-z_.][\w.]*)\s*:\s*(.*)$", line)
            if not m:
                break
            labels[m.group(1)] = pc
            line = m.group(2).strip()
        if not line:
            continue
        parts = line.split(None, 1)
        mn = parts[0].lower()
        args = [a.strip() for a in parts[1].split(",")] if len(parts) > 1 else []
        if mn in (".equ", ".set"):
            CONSTS[args[0]] = num(args[1])
            continue
        size = li_size(args) if mn == "li" else 2 if mn == "la" else 1
        items.append((ln, pc, mn, args))
        pc += 4 * size
    return items, labels


def assemble_one(mn, a, pc, L):
    if mn == "nop":
        return [enc_i(0, 0, 0, 0, 0x13)]
    if mn == ".word":
        return [num(a[0], L) & 0xFFFFFFFF]
    if mn in ("li", "la"):
        v = num(a[1], L) & 0xFFFFFFFF
        sv = v - (1 << 32) if v & 0x80000000 else v
        rd = reg(a[0])
        if mn == "li" and is_number(a[1]) and -2048 <= sv <= 2047:
            return [enc_i(sv, 0, 0, rd, 0x13)]
        lo = v & 0xFFF
        if lo & 0x800:
            lo -= 0x1000
        hi = ((v - lo) >> 12) & 0xFFFFF
        return [enc_u(hi, rd, 0x37), enc_i(lo, rd, 0, rd, 0x13)]
    if mn == "mv":
        return [enc_i(0, reg(a[1]), 0, reg(a[0]), 0x13)]
    if mn == "j":
        return [enc_j(num(a[0], L, pc, True), 0)]
    if mn == "jr":
        return [enc_i(0, reg(a[0]), 0, 0, 0x67)]
    if mn == "ret":
        return [enc_i(0, 1, 0, 0, 0x67)]
    if mn in ("beqz", "bnez"):
        return [enc_b(num(a[1], L, pc, True), 0, reg(a[0]), 0 if mn == "beqz" else 1)]
    if mn == "csrr":
        return [(csr_num(a[1]) << 20) | (0 << 15) | (2 << 12) | (reg(a[0]) << 7) | 0x73]
    if mn in ("csrw", "csrs", "csrc"):
        f3 = {"csrw": 1, "csrs": 2, "csrc": 3}[mn]
        return [(csr_num(a[0]) << 20) | (reg(a[1]) << 15) | (f3 << 12) | 0x73]
    if mn in ("csrwi", "csrsi", "csrci"):
        f3 = {"csrwi": 5, "csrsi": 6, "csrci": 7}[mn]
        z = num(a[1])
        check_range(z, 5, signed=False, what="zimm")
        return [(csr_num(a[0]) << 20) | (z << 15) | (f3 << 12) | 0x73]
    if mn == "not":
        return [enc_i(-1, reg(a[1]), 4, reg(a[0]), 0x13)]
    if mn == "neg":
        return [enc_r(0x20, reg(a[1]), 0, 0, reg(a[0]), 0x33)]
    if mn == "seqz":
        return [enc_i(1, reg(a[1]), 3, reg(a[0]), 0x13)]
    if mn == "snez":
        return [enc_r(0, reg(a[1]), 0, 3, reg(a[0]), 0x33)]
    if mn == "call":
        return [enc_j(num(a[0], L, pc, True), 1)]
    if mn in ("bltz", "bgez"):
        return [enc_b(num(a[1], L, pc, True), 0, reg(a[0]), 4 if mn == "bltz" else 5)]
    if mn in ("bgtz", "blez"):            # bgtz rs -> blt x0,rs ; blez rs -> bge x0,rs
        return [enc_b(num(a[1], L, pc, True), reg(a[0]), 0, 4 if mn == "bgtz" else 5)]
    if mn in ("bgt", "ble", "bgtu", "bleu"):  # swap operands
        f3 = {"bgt": 4, "ble": 5, "bgtu": 6, "bleu": 7}[mn]
        return [enc_b(num(a[2], L, pc, True), reg(a[0]), reg(a[1]), f3)]
    if mn in R_OPS:
        f3, f7 = R_OPS[mn]
        return [enc_r(f7, reg(a[2]), reg(a[1]), f3, reg(a[0]), 0x33)]
    if mn in I_ALU:
        return [enc_i(num(a[2]), reg(a[1]), I_ALU[mn], reg(a[0]), 0x13)]
    if mn in SHIFT_I:
        f3, f7 = SHIFT_I[mn]
        sh = num(a[2])
        check_range(sh, 5, signed=False, what="shift amount")
        return [enc_r(f7, sh, reg(a[1]), f3, reg(a[0]), 0x13)]
    if mn in LOADS:
        imm, rs1 = mem_operand(a[1])
        return [enc_i(imm, rs1, LOADS[mn], reg(a[0]), 0x03)]
    if mn in STORES:
        imm, rs1 = mem_operand(a[1])
        return [enc_s(imm, reg(a[0]), rs1, STORES[mn])]
    if mn in BRANCH:
        return [enc_b(num(a[2], L, pc, True), reg(a[1]), reg(a[0]), BRANCH[mn])]
    if mn == "lui":
        return [enc_u(num(a[1]), reg(a[0]), 0x37)]
    if mn == "auipc":
        return [enc_u(num(a[1]), reg(a[0]), 0x17)]
    if mn == "jal":
        if len(a) == 1:
            return [enc_j(num(a[0], L, pc, True), 1)]
        return [enc_j(num(a[1], L, pc, True), reg(a[0]))]
    if mn == "jalr":
        if len(a) == 2:                       # jalr rd, imm(rs1)
            imm, rs1 = mem_operand(a[1])
            return [enc_i(imm, rs1, 0, reg(a[0]), 0x67)]
        return [enc_i(num(a[2]), reg(a[1]), 0, reg(a[0]), 0x67)]
    if mn in CSR_OPS:
        f3 = CSR_OPS[mn]
        src = num(a[2]) if f3 >= 5 else reg(a[2])
        if f3 >= 5:
            check_range(src, 5, signed=False, what="zimm")
        return [(csr_num(a[1]) << 20) | (src << 15) | (f3 << 12) | (reg(a[0]) << 7) | 0x73]
    if mn == "ecall":
        return [0x00000073]
    if mn == "ebreak":
        return [0x00100073]
    if mn == "mret":
        return [0x30200073]
    if mn == "wfi":
        return [0x10500073]
    if mn == "fence":
        return [0x0FF0000F]
    raise AsmError(f"unknown instruction '{mn}'")


def assemble(src):
    items, labels = parse(src)
    out = []
    for ln, pc, mn, args in items:
        try:
            words = assemble_one(mn, args, pc, labels)
        except (AsmError, IndexError) as e:
            raise SystemExit(f"line {ln}: {mn} {', '.join(args)}: {e}")
        for i, w in enumerate(words):
            out.append((pc + 4 * i, w, f"{mn} {', '.join(args)}" if i == 0 else ""))
    return out


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(1)
    prog = assemble(open(sys.argv[1]).read())
    with open(sys.argv[2], "w") as f:
        f.write(f"// generated by tools/rvasm.py from {sys.argv[1]}\n")
        f.write("// one 32-bit little-endian instruction word per line (word address = PC/4)\n")
        for pc, w, txt in prog:
            f.write(f"{w:08x}  // {pc:04x}: {txt}\n")
    if "--listing" in sys.argv:
        for pc, w, txt in prog:
            print(f"{pc:04x}: {w:08x}  {txt}")
    print(f"[OK] {len(prog)} words -> {sys.argv[2]}")


if __name__ == "__main__":
    main()
