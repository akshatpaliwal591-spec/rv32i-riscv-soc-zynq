#!/usr/bin/env python3
"""
make_project_guide.py - builds docs/RISCV_SoC_Project_Guide.pdf

    python docs/tools/make_project_guide.py [output.pdf]

Needs reportlab (pip install reportlab). All diagrams are vector drawings made
with reportlab.graphics, so they stay sharp at any zoom level.
"""
import math
import os
import sys

from reportlab.graphics.shapes import Drawing, Group, Line, Polygon, Rect, String
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import mm
from reportlab.platypus import (KeepTogether, PageBreak, Paragraph, Preformatted,
                                SimpleDocTemplate, Spacer, Table, TableStyle)

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "RISCV_SoC_Project_Guide.pdf")
REPO = "github.com/akshatpaliwal591-spec/rv32i-riscv-soc-zynq"

# ---------------------------------------------------------------- palette
HC = colors.HexColor
ACC = HC("#1f4e79")
INK = HC("#1d2733")
EDGE = HC("#5a6b7d")
GREY = HC("#6b7785")
CPU = HC("#d6e6f7")
BUS = HC("#e6e8ef")
MEM = HC("#d9f0d9")
PER = HC("#fde5c8")
IRQ = HC("#f7d4d8")
PSC = HC("#e4dbf5")
SWC = HC("#fff1bf")
WHITE = colors.white
DONE = HC("#2e7d32")
NEXT = HC("#b26a00")
PLAN = HC("#8a8f98")
RED = HC("#c0392b")
BLUE = HC("#1565c0")

# ---------------------------------------------------------------- text styles
ss = getSampleStyleSheet()
H1 = ParagraphStyle("H1", parent=ss["Heading1"], textColor=ACC, fontSize=17, leading=21, spaceBefore=4, spaceAfter=8)
H2 = ParagraphStyle("H2", parent=ss["Heading2"], textColor=ACC, fontSize=12.5, leading=16, spaceBefore=9, spaceAfter=4)
B = ParagraphStyle("B", parent=ss["BodyText"], fontSize=9.6, leading=13.4, spaceAfter=5)
BUL = ParagraphStyle("BUL", parent=B, leftIndent=14, bulletIndent=4, spaceAfter=2.5)
CAP = ParagraphStyle("CAP", parent=B, fontSize=8.4, leading=11, textColor=GREY, alignment=1, spaceBefore=3, spaceAfter=12)
CODE = ParagraphStyle("CODE", fontName="Courier", fontSize=7.8, leading=9.8,
                      backColor=HC("#f3f4f6"), borderColor=HC("#d0d4da"), borderWidth=0.5,
                      borderPadding=5, leftIndent=4, rightIndent=4, spaceBefore=4, spaceAfter=9)
CELL = ParagraphStyle("CELL", parent=B, fontSize=8.4, leading=10.8, spaceAfter=0)
CELLB = ParagraphStyle("CELLB", parent=CELL, fontName="Helvetica-Bold", textColor=WHITE)
NOTE = ParagraphStyle("NOTE", parent=B, backColor=HC("#eef4fb"), borderColor=HC("#9fbbe0"),
                      borderWidth=0.5, borderPadding=7, spaceBefore=5, spaceAfter=11)
Q = ParagraphStyle("Q", parent=B, fontName="Helvetica-Bold", spaceBefore=6, spaceAfter=1.5)

story = []


def h1(t): story.append(Paragraph(t, H1))
def h2(t): story.append(Paragraph(t, H2))
def p(t): story.append(Paragraph(t, B))
def note(t): story.append(Paragraph(t, NOTE))
def code(t): story.append(Preformatted(t.strip("\n"), CODE))
def c(t): return "<font face='Courier'>" + t + "</font>"


def bullets(items):
    for it in items:
        story.append(Paragraph(it, BUL, bulletText="•"))
    story.append(Spacer(1, 4))


def table(rows, widths, head=ACC):
    data = [[Paragraph(x, CELLB) for x in rows[0]]] + [[Paragraph(x, CELL) for x in r] for r in rows[1:]]
    t = Table(data, colWidths=[w * mm for w in widths], repeatRows=1)
    t.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), head),
        ("GRID", (0, 0), (-1, -1), 0.4, HC("#b8c0cc")),
        ("ROWBACKGROUNDS", (0, 1), (-1, -1), [WHITE, HC("#f5f7fa")]),
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("LEFTPADDING", (0, 0), (-1, -1), 4), ("RIGHTPADDING", (0, 0), (-1, -1), 4),
    ]))
    story.append(t)
    story.append(Spacer(1, 8))


def qa(q, a):
    story.append(Paragraph("Q. " + q, Q))
    story.append(Paragraph(a, B))


fig_no = [0]


def fig(d, caption):
    fig_no[0] += 1
    story.append(KeepTogether([d, Paragraph(f"<b>Figure {fig_no[0]}.</b> {caption}", CAP)]))


# ---------------------------------------------------------------- drawing helpers
def text(d, x, y, s, fs=7.2, anchor="middle", color=INK, bold=False):
    for i, line in enumerate(s.split("\n")):
        d.add(String(x, y - i * (fs + 1.6), line, fontName="Helvetica-Bold" if bold else "Helvetica",
                     fontSize=fs, fillColor=color, textAnchor=anchor))


def vtext(d, x, y, s, fs=7.5, color=INK, bold=True):
    """text rotated 90 degrees, centred on (x, y), reading bottom to top"""
    g = Group(String(0, 0, s, fontName="Helvetica-Bold" if bold else "Helvetica", fontSize=fs,
                     fillColor=color, textAnchor="middle"))
    g.transform = (0, 1, -1, 0, x + fs * 0.35, y)
    d.add(g)


def box(d, x, y, w, h, s, fill, fs=7.6, stroke=EDGE, dash=None, tc=INK, bold_first=True, r=4, sw=0.8):
    d.add(Rect(x, y, w, h, rx=r, ry=r, fillColor=fill, strokeColor=stroke, strokeWidth=sw,
               strokeDashArray=dash))
    if not s:
        return
    lines = s.split("\n")
    lh = fs + 2.0
    top = y + h / 2 + len(lines) * lh / 2
    for i, line in enumerate(lines):
        first = i == 0
        f = fs if first else fs - 0.8
        d.add(String(x + w / 2, top - (i + 1) * lh + 2.6, line,
                     fontName="Helvetica-Bold" if (first and bold_first) else "Helvetica",
                     fontSize=f, fillColor=tc, textAnchor="middle"))


def arrow(d, pts, color=INK, w=0.9, dash=None, head=5.0, both=False):
    for (x1, y1), (x2, y2) in zip(pts, pts[1:]):
        d.add(Line(x1, y1, x2, y2, strokeColor=color, strokeWidth=w, strokeDashArray=dash))

    def tip(a, b):
        (x1, y1), (x2, y2) = a, b
        ang = math.atan2(y2 - y1, x2 - x1)
        p1 = (x2 - head * math.cos(ang - 0.42), y2 - head * math.sin(ang - 0.42))
        p2 = (x2 - head * math.cos(ang + 0.42), y2 - head * math.sin(ang + 0.42))
        d.add(Polygon([x2, y2, p1[0], p1[1], p2[0], p2[1]], fillColor=color, strokeColor=color,
                      strokeWidth=0.3))
    tip(pts[-2], pts[-1])
    if both:
        tip(pts[1], pts[0])


def pill(d, x, y, w, s, fill):
    d.add(Rect(x, y, w, 13, rx=6.5, ry=6.5, fillColor=fill, strokeColor=fill))
    d.add(String(x + w / 2, y + 3.8, s, fontName="Helvetica-Bold", fontSize=6.8, fillColor=WHITE,
                 textAnchor="middle"))


W = 480

# ================================================================ diagrams


def d_stack():
    d = Drawing(W, 262)
    rows = [
        ("Applications", ["C test programs\nhello / ctest / irqc", "UART bootloader\nCRC-32, 920 bytes",
                          "FreeRTOS\n(next)"], SWC, ("Done + next", NEXT)),
        ("C runtime", ["crt0.S\nstart-up", "link.ld\nmemory layout", "lib.c\nprintf, memcpy", "soc.h\nregister map"],
         SWC, ("Done", DONE)),
        ("CPU core", ["RV32I 5-stage pipeline\nforwarding, hazard unit", "Zicsr + M-mode\nprecise traps, IRQs"],
         CPU, ("Done", DONE)),
        ("SoC", ["AXI4-Lite crossbar\n11 slaves", "UART GPIO Timer\nPWM SPI I2C", "CLINT + PLIC\ninterrupts",
                 "SRAM 16 KB\nIMEM 16 KB"], PER, ("Done", DONE)),
        ("IP core", ["riscv_soc_axi: AXI4-Lite control registers, IMEM load window, done_irq\n"
                     "packaged as a Vivado IP (component.xml)"], BUS, ("Done", DONE)),
        ("FPGA board", ["Zynq UltraScale+ PL\nblock design + bitstream", "Cortex-A53 PS\nloads + checks programs"],
         PSC, ("Scripts ready", NEXT)),
    ]
    rh, gap, top = 34, 7.5, 258
    for i, (name, items, fill, (st, scol)) in enumerate(rows):
        y = top - (i + 1) * rh - i * gap
        box(d, 0, y, 92, rh, name, ACC, fs=8.6, tc=WHITE, stroke=ACC)
        x0, x1 = 99, 398
        n = len(items)
        g = 6
        bw = (x1 - x0 - g * (n - 1)) / n
        for k, it in enumerate(items):
            dash = (3, 2) if "next" in it else None
            box(d, x0 + k * (bw + g), y, bw, rh, it, fill if not dash else WHITE, fs=7.4, dash=dash)
        pill(d, 406, y + rh / 2 - 6.5, 74, st, scol)
    return d


def d_roadmap():
    d = Drawing(W, 182)
    phases = [
        ("1", "Base 5-stage\npipeline, RV32I", "done"), ("2", "Datapath\nclean-up", "done"),
        ("3", "First GCC flow\n(startup.S)", "done"), ("4", "AXI4-Lite bus\nSoC, UART, GPIO", "done"),
        ("5", "CSRs, Zicsr\nM-mode traps", "done"), ("6", "FPGA IP core\nZynq wrapper", "done"),
        ("7", "CLINT + PLIC\n6 peripherals", "done"), ("8", "C runtime +\nUART bootloader", "now"),
        ("9", "FreeRTOS\nport", "plan"), ("10", "RV32M, RV32C\ncustom instr.", "plan"),
        ("11", "riscv-tests\ncocotb, formal", "plan"), ("12", "On board: Fmax\nLUT/FF, CoreMark", "plan"),
    ]
    bw, bh, g = 70, 50, 12
    for i, (n, s, st) in enumerate(phases):
        row, col = divmod(i, 6)
        x = col * (bw + g)
        y = 118 - row * 92
        fill = {"done": HC("#e3f1e3"), "now": HC("#d6e6f7"), "plan": WHITE}[st]
        stroke = {"done": DONE, "now": BLUE, "plan": PLAN}[st]
        dash = (3, 2) if st == "plan" else None
        box(d, x, y, bw, bh, f"Phase {n}\n" + s, fill, fs=7.6, stroke=stroke, dash=dash,
            sw=1.6 if st == "now" else 0.9)
        if col < 5:
            arrow(d, [(x + bw + 1, y + bh / 2), (x + bw + g - 1, y + bh / 2)], color=EDGE, head=4)
    # row 1 end -> row 2 start
    arrow(d, [(5 * (bw + g) + bw / 2, 118), (5 * (bw + g) + bw / 2, 96), (bw / 2, 96), (bw / 2, 26 + bh + 1)],
          color=EDGE, head=4)
    # legend
    for k, (lab, f, s, dsh) in enumerate([("done", HC("#e3f1e3"), DONE, None), ("today", HC("#d6e6f7"), BLUE, None),
                                          ("planned", WHITE, PLAN, (3, 2))]):
        x = 300 + k * 62
        d.add(Rect(x, 4, 12, 9, fillColor=f, strokeColor=s, strokeDashArray=dsh))
        text(d, x + 16, 6, lab, fs=7, anchor="start", color=GREY)
    return d


def d_soc():
    d = Drawing(W, 318)
    # PS
    box(d, 0, 246, 92, 52, "Zynq PS\nCortex-A53\nVitis test app", PSC, fs=8)
    # IP boundary
    d.add(Rect(116, 4, 362, 310, rx=6, ry=6, fillColor=None, strokeColor=ACC, strokeWidth=1,
               strokeDashArray=(5, 3)))
    text(d, 124, 304, "riscv_soc_axi  (packaged Vivado IP)   >   top_soc", fs=7.6, anchor="start", color=ACC,
         bold=True)
    box(d, 140, 246, 172, 46, "AXI4-Lite slave (control)\nCTRL  STATUS  DBG_PC  CYCLES\nTOHOST  ID  +  IMEM window 0x8000",
        BUS, fs=7.6)
    arrow(d, [(92, 278), (140, 278)], color=INK, w=1.1)
    text(d, 104, 282, "S_AXI", fs=6.4, color=GREY)
    arrow(d, [(140, 256), (92, 256)], color=RED, w=1.0, dash=(3, 2))
    text(d, 106, 246, "done_irq", fs=6.4, color=RED)
    # CPU + IMEM
    box(d, 148, 140, 104, 86, "RV32I CPU core\nIF  ID  EX  MEM  WB\nforwarding + hazards\nCSR file, traps\nmip.MSIP/MTIP/MEIP",
        CPU, fs=8)
    box(d, 148, 70, 104, 44, "IMEM 16 KB\nLUTRAM, async read\nfetch port + data port", MEM, fs=7.8)
    arrow(d, [(200, 114), (200, 140)], color=INK, w=1.1)
    text(d, 204, 124, "instructions", fs=6.4, anchor="start", color=GREY)
    # load path from wrapper to IMEM (left margin)
    arrow(d, [(146, 246), (134, 246), (134, 92), (148, 92)], color=PLAN, w=1.0, dash=(3, 2))
    vtext(d, 128, 170, "PS program load", fs=6.4, color=GREY, bold=False)
    # AXI master
    box(d, 266, 162, 56, 42, "AXI-Lite\nmaster\n(MEM stage)", BUS, fs=7.4)
    arrow(d, [(252, 183), (266, 183)], color=INK, w=1.1)
    # crossbar
    d.add(Rect(334, 30, 24, 196, rx=3, ry=3, fillColor=HC("#c9cfdb"), strokeColor=EDGE))
    vtext(d, 346, 128, "AXI4-Lite crossbar  (base/mask, DECERR)", fs=7.2)
    arrow(d, [(322, 183), (334, 183)], color=INK, w=1.1)
    # slaves
    slaves = [("SRAM 16 KB", "0x0000_0000", MEM), ("UART", "0x0001_0000", PER), ("GPIO", "0x0002_0000", PER),
              ("Mailbox", "0x0003_0000", BUS), ("Timer", "0x0004_0000", PER), ("PWM x4", "0x0005_0000", PER),
              ("SPI master", "0x0006_0000", PER), ("I2C master", "0x0007_0000", PER), ("CLINT", "0x0200_0000", IRQ),
              ("PLIC", "0x0C00_0000", IRQ), ("IMEM data port", "0x0800_0000", MEM)]
    sy = 236
    ys = {}
    for name, addr, fill in slaves:
        sy -= 20.5
        box(d, 370, sy, 96, 17, "", fill, r=3)
        text(d, 374, sy + 5.6, name, fs=6.9, anchor="start", bold=True)
        text(d, 462, sy + 5.6, addr, fs=6.2, anchor="end", color=GREY)
        arrow(d, [(358, sy + 8.5), (370, sy + 8.5)], color=EDGE, w=0.7, head=3.5)
        ys[name] = sy
    # IMEM data port back to IMEM
    yi = ys["IMEM data port"] + 8.5
    arrow(d, [(370, yi), (364, yi), (364, 18), (200, 18), (200, 70)], color=DONE, w=1.1, dash=(4, 2))
    text(d, 268, 22, "Phase 8: loads read constants, bootloader writes code", fs=6.6, color=DONE)
    # interrupts back to CPU
    yc, yp = ys["CLINT"] + 8.5, ys["PLIC"] + 8.5
    d.add(Line(466, yc, 472, yc, strokeColor=RED, strokeWidth=0.9))
    d.add(Line(466, yp, 472, yp, strokeColor=RED, strokeWidth=0.9))
    arrow(d, [(472, yc), (472, 234), (200, 234), (200, 226)], color=RED, w=0.9, dash=(3, 2))
    text(d, 336, 238, "msip / mtip / meip  (interrupt lines)", fs=6.6, color=RED)
    text(d, 124, 7, "pins: uart_tx/rx, gpio[7:0], pwm[3:0], spi, i2c, ext_irq", fs=6.2, color=GREY, anchor="start")
    return d


def d_memmap():
    d = Drawing(W, 262)
    segs = [  # (label, addr, y, h, fill)
        ("SRAM  16 KB", "0x0000_0000", 14, 46, MEM),
        ("UART, GPIO, Mailbox, Timer,\nPWM, SPI, I2C (64 KB each)", "0x0001_0000", 74, 38, PER),
        ("CLINT  msip / mtimecmp / mtime", "0x0200_0000", 126, 26, IRQ),
        ("IMEM data port  16 KB", "0x0800_0000", 166, 34, MEM),
        ("PLIC  64 MB window", "0x0C00_0000", 214, 26, IRQ),
    ]
    x0, bw = 92, 150
    # unmapped background
    d.add(Rect(x0, 10, bw, 240, fillColor=HC("#f2f2f2"), strokeColor=EDGE, strokeWidth=0.6))
    for yy in range(14, 250, 8):
        d.add(Line(x0, yy, x0 + 8, yy + 8, strokeColor=HC("#d9d9d9"), strokeWidth=0.5))
    for lab, addr, y, h, fill in segs:
        box(d, x0, y, bw, h, lab, fill, fs=7.4, r=0)
        text(d, x0 - 6, y + 2, addr, fs=7, anchor="end", color=INK)
    text(d, x0 + bw / 2, 253, "32-bit address space seen by loads/stores (not to scale)", fs=7, color=GREY)
    text(d, x0 - 6, 115, "gaps: DECERR\nreads 0xDEADBEEF", fs=6.4, anchor="end", color=GREY)
    # C usage annotations
    box(d, 270, 166, 104, 34, "C 'ROM'\n.text .rodata .data image", SWC, fs=7.4)
    arrow(d, [(270, 183), (243, 183)], color=EDGE, head=4)
    box(d, 270, 14, 104, 46, "C 'RAM' (from 0x10)\n.data .bss heap\nstack top 0x4000, grows down", SWC, fs=7.4)
    arrow(d, [(270, 37), (243, 37)], color=EDGE, head=4)
    # physical IMEM with two views
    box(d, 392, 96, 86, 54, "Physical IMEM\n16 KB LUTRAM\n(one memory)", MEM, fs=7.6, sw=1.3)
    arrow(d, [(374, 183), (435, 183), (435, 150)], color=DONE, w=1.0)
    text(d, 438, 188, "data bus view", fs=6.5, color=DONE, anchor="middle")
    arrow(d, [(435, 74), (435, 96)], color=BLUE, w=1.0)
    box(d, 392, 52, 86, 22, "fetch: PC 0x0000_0000\nupper PC bits ignored", CPU, fs=6.8)
    text(d, 435, 40, "reset starts here; crt0\njumps to 0x0800_0000", fs=6.4, color=GREY)
    return d


def d_pipeline():
    d = Drawing(W, 236)
    stages = [("IF", "fetch from IMEM\nPC + 4 / redirect", CPU), ("ID", "decode, regfile\nCSR read, imm", CPU),
              ("EX", "ALU, branch resolve\ntrap / IRQ / MRET", HC("#ffe2b8")),
              ("MEM", "AXI-Lite load/store\n(stalls on the bus)", BUS), ("WB", "regfile + CSR write\nminstret++", CPU)]
    sw_, reg, y, h = 80, 9, 92, 64
    xs = []
    x = 0
    for i, (n, s, fill) in enumerate(stages):
        box(d, x, y, sw_, h, n + "\n" + s, fill, fs=8.6)
        xs.append(x)
        x += sw_
        if i < 4:
            d.add(Rect(x + 4, y - 6, reg, h + 12, fillColor=HC("#9aa5b4"), strokeColor=EDGE, strokeWidth=0.5))
            x += reg + 8
    labels = ["IF/ID", "ID/EX", "EX/MEM", "MEM/WB"]
    for i, lab in enumerate(labels):
        xr = xs[i] + sw_ + 4 + reg / 2
        text(d, xr, y - 15, lab, fs=6.2, color=GREY)
    ex_c = xs[2] + sw_ / 2
    # forwarding
    arrow(d, [(xs[3] + sw_ / 2 - 8, y), (xs[3] + sw_ / 2 - 8, 62), (ex_c + 10, 62), (ex_c + 10, y)], color=BLUE, w=1.1)
    text(d, (xs[3] + ex_c) / 2 + 2, 54, "MEM -> EX forward", fs=6.8, color=BLUE)
    arrow(d, [(xs[4] + sw_ / 2, y), (xs[4] + sw_ / 2, 44), (ex_c - 10, 44), (ex_c - 10, y)], color=BLUE, w=1.1)
    text(d, (xs[4] + ex_c) / 2 + 30, 35, "WB -> EX forward (incl. load data, CSR results)", fs=6.8, color=BLUE)
    # hazard unit
    box(d, xs[1] - 2, 172, sw_ + 30, 22, "Hazard detection\nload-use: stall 1 cycle", HC("#f1f3f6"), fs=7.4)
    arrow(d, [(xs[1] + 10, 172), (xs[1] - 12 + 4, 158)], color=GREY, w=0.8, head=4)
    # redirect / flush
    arrow(d, [(ex_c, y + h), (ex_c, 214), (xs[0] + sw_ / 2, 214), (xs[0] + sw_ / 2, y + h)], color=RED, w=1.2)
    text(d, (ex_c + xs[0] + sw_ / 2) / 2 + 40, 218, "redirect PC + flush IF/ID, ID/EX  (branch taken = 2-cycle penalty; trap -> mtvec, MRET -> mepc)",
         fs=6.8, color=RED)
    # mem stall
    arrow(d, [(xs[3] + sw_ / 2 + 14, y + h), (xs[3] + sw_ / 2 + 14, 196), (xs[3] + sw_ + 60, 196)], color=GREY,
          w=0.8, dash=(3, 2), head=4)
    text(d, xs[3] + sw_ + 22, 186, "mem_stall freezes\nall stages", fs=6.6, color=GREY, anchor="start")
    text(d, 0, 16, "Valid bits travel with each instruction (valid_ID/EX/MEM/WB): interrupts are taken only on real instructions,",
         fs=6.9, anchor="start", color=GREY)
    text(d, 0, 6, "and minstret counts only retired ones. Instructions in MEM and WB always complete; EX is the commit point.",
         fs=6.9, anchor="start", color=GREY)
    return d


def d_timing():
    d = Drawing(W, 168)
    sc = {"IF": HC("#d6e6f7"), "ID": HC("#d9f0d9"), "EX": HC("#ffe2b8"), "MEM": HC("#e4dbf5"), "WB": HC("#fff1bf"),
          "stall": HC("#d5d8dd"), "flush": HC("#f7c6cc")}
    rows = [
        ("lw   x5, 0(x1)", {1: "IF", 2: "ID", 3: "EX", 4: "MEM", 5: "WB"}),
        ("add  x6, x5, x2", {2: "IF", 3: "ID", 4: "stall", 5: "EX", 6: "MEM", 7: "WB"}),
        ("beq  x6, x0, L", {3: "IF", 4: "stall", 5: "ID", 6: "EX", 7: "MEM", 8: "WB"}),
        ("(next, wrong path)", {5: "IF", 6: "ID", 7: "flush"}),
        ("(next+1, wrong path)", {6: "IF", 7: "flush"}),
        ("L: target", {7: "IF", 8: "ID", 9: "EX"}),
    ]
    lw_, cw, rh, top = 104, 41, 19, 146
    for cyc in range(1, 10):
        text(d, lw_ + (cyc - 0.5) * cw, top + 6, f"c{cyc}", fs=7.2, color=GREY, bold=True)
    for r, (ins, cells) in enumerate(rows):
        y = top - (r + 1) * rh
        d.add(String(0, y + 6, ins, fontName="Courier", fontSize=7.4, fillColor=INK))
        for cyc in range(1, 10):
            x = lw_ + (cyc - 1) * cw
            st = cells.get(cyc)
            d.add(Rect(x, y, cw, rh, fillColor=sc.get(st, WHITE), strokeColor=HC("#c3c9d2"), strokeWidth=0.5))
            if st:
                lab = {"stall": "stall", "flush": "flushed"}.get(st, st)
                text(d, x + cw / 2, y + 6, lab, fs=6.9, bold=st not in ("stall", "flush"),
                     color=RED if st == "flush" else INK)
    # annotations
    text(d, 0, 10, "c4: load-use hazard, add waits one cycle in ID (bubble into EX).  c5: WB->EX forwarding hands it the loaded x5.",
         fs=6.9, anchor="start", color=GREY)
    text(d, 0, 0, "c6: beq resolves in EX, taken: the two younger instructions are flushed and fetch restarts at L in c7.",
         fs=6.9, anchor="start", color=GREY)
    return d


def d_trap():
    d = Drawing(W, 292)
    # sources
    src = [("CLINT msip", "software interrupt", IRQ), ("CLINT mtime >= mtimecmp", "timer interrupt", IRQ),
           ("PLIC", "UART GPIO Timer SPI I2C ext", IRQ), ("Exceptions", "ECALL EBREAK illegal", PER)]
    ys = [244, 200, 156, 92]
    for (a, b, f), y in zip(src, ys):
        box(d, 0, y, 118, 34, a + "\n" + b, f, fs=7.4)
    box(d, 146, 196, 96, 46, "mip\nMSIP(3) MTIP(7)\nMEIP(11)", BUS, fs=7.6)
    for y in ys[:3]:
        arrow(d, [(118, y + 17), (132, y + 17), (132, 219), (146, 219)], color=RED, w=0.8, head=4)
    box(d, 146, 92, 96, 76, "EX-stage decision\nmstatus.MIE & mie bit\n& valid instruction\n& no older CSR write\npriority MEI>MSI>MTI",
        HC("#ffe2b8"), fs=7.6)
    arrow(d, [(194, 196), (194, 168)], color=INK, w=1)
    arrow(d, [(118, 109), (146, 109)], color=INK, w=1)
    # chain on the right
    chain = [
        (226, 52, "Trap entry (precise)\nkill the EX instruction\nmepc = its PC, mcause, mtval\nMPIE = MIE, MIE = 0", IRQ),
        (166, 40, "Jump to mtvec\ndirect: BASE\nvectored: BASE + 4*cause", BUS),
        (110, 40, "Handler\nC: __attribute__((interrupt(\"machine\")))\nPLIC: claim -> service -> complete", SWC),
        (54, 40, "MRET\nPC = mepc, MIE = MPIE\n(also decided in EX)", BUS),
    ]
    for y, h, s, f in chain:
        box(d, 288, y, 190, h, s, f, fs=7.6)
    arrow(d, [(242, 140), (264, 140), (264, 252), (288, 252)], color=INK, w=1)
    for (y1, h1_, *_), (y2, h2_, *_) in zip(chain, chain[1:]):
        arrow(d, [(383, y1), (383, y2 + h2_)], color=INK, w=1)
    box(d, 146, 14, 96, 34, "Interrupted program\nresumes at mepc", CPU, fs=7.6)
    arrow(d, [(288, 74), (264, 74), (264, 31), (242, 31)], color=INK, w=1)
    text(d, 383, 36, "Older instructions (MEM, WB) finish first;\nyounger ones (IF, ID) are flushed.", fs=6.8,
         color=GREY)
    return d


def d_swflow():
    d = Drawing(W, 214)
    top = [("Sources", "main.c, lib.c\ncrt0.S, link.ld"), ("riscv-none-elf-gcc", "-march=rv32i_zicsr\n-mabi=ilp32 -Os"),
           ("app.elf", "+ app.lst, app.map\n(debug, layout)"), ("objcopy -O binary", "app.bin\nraw ROM image"),
           ("build.py", "app.hex\n1 word per line")]
    bw, g, y = 82, 17, 154
    for i, (a, b) in enumerate(top):
        x = i * (bw + g)
        box(d, x, y, bw, 48, a + "\n" + b, SWC, fs=7.6)
        if i < 4:
            arrow(d, [(x + bw + 1, y + 24), (x + bw + g - 1, y + 24)], color=INK, head=4)
    targets = [("Simulation", "tb_soc.sv\n$readmemh +prog=", CPU),
               ("Zynq PS (Cortex-A53)", "hex2header.py -> program.h\nAXI writes, window 0x8000", PSC),
               ("UART bootloader", "build.py --boot, uart_boot.py\n\"RVBL\" | len | CRC-32 | image", PER)]
    tw, tg, ty = 148, 18, 70
    hx = 4 * (bw + g) + bw / 2
    for i, (a, b, f) in enumerate(targets):
        x = i * (tw + tg)
        box(d, x, ty, tw, 46, a + "\n" + b, f, fs=7.6)
        arrow(d, [(hx, y), (hx, 132), (x + tw / 2, 132), (x + tw / 2, ty + 46)], color=EDGE, head=4)
    box(d, 90, 6, 300, 38, "IMEM 16 KB  ->  CPU runs  ->  program writes TOHOST\n1 = PASS,  (n << 1) | 1 = FAIL in test n", MEM,
        fs=7.8)
    for i in range(3):
        x = i * (tw + tg) + tw / 2
        arrow(d, [(x, ty), (x, 56), (240, 56), (240, 44)], color=EDGE, head=4)
    return d


def d_boot():
    d = Drawing(W, 262)
    steps = [("1", "Reset: PC = 0x0000_0000", "fetch alias of IMEM"), ("2", "lui + jalr to 0x0800_xxxx", "now AUIPC addresses are right"),
             ("3", "gp = __global_pointer$, sp = 0x4000", "gp set with relaxation off"),
             ("4", "mtvec = _trap_default", "unexpected traps report themselves"),
             ("5", "copy .data  ROM -> RAM", "initialised globals"), ("6", "zero .bss", "C promises 0"),
             ("7", "main()  ->  _exit(ret)", "wait UART idle, write TOHOST")]
    sh, sg = 28, 7
    for i, (n, a, b) in enumerate(steps):
        y = 252 - (i + 1) * sh - i * sg
        d.add(Rect(0, y, 22, sh, rx=4, ry=4, fillColor=ACC, strokeColor=ACC))
        text(d, 11, y + sh / 2 - 3, n, fs=9, color=WHITE, bold=True)
        box(d, 26, y, 190, sh, a + "\n" + b, SWC, fs=7.6)
        if i < 6:
            arrow(d, [(121, y), (121, y - sg)], color=EDGE, head=3.5)
    # memory columns
    rx, rw = 262, 92
    text(d, rx + rw / 2, 246, "ROM (IMEM data port)", fs=7.6, bold=True)
    box(d, rx, 20, rw, 96, ".text\ncode (crt0 first)", CPU, fs=7.6, r=0)
    box(d, rx, 116, rw, 32, ".rodata\nstrings, tables", MEM, fs=7.4, r=0)
    box(d, rx, 148, rw, 26, ".data image (LMA)", PER, fs=7.4, r=0)
    d.add(Rect(rx, 174, rw, 64, fillColor=HC("#f2f2f2"), strokeColor=EDGE, strokeWidth=0.6))
    text(d, rx + rw / 2, 204, "free", fs=7, color=GREY)
    text(d, rx + rw / 2, 9, "0x0800_0000 (low)", fs=6.8, color=GREY)
    ax, aw = 386, 92
    text(d, ax + aw / 2, 246, "RAM (SRAM)", fs=7.6, bold=True)
    text(d, ax + aw / 2, 9, "0x0000_0010 (low)", fs=6.8, color=GREY)
    box(d, ax, 20, aw, 26, ".data (VMA)", PER, fs=7.4, r=0)
    box(d, ax, 46, aw, 24, ".bss  (zeroed)", MEM, fs=7.4, r=0)
    d.add(Rect(ax, 70, aw, 110, fillColor=HC("#f2f2f2"), strokeColor=EDGE, strokeWidth=0.6))
    text(d, ax + aw / 2, 128, "heap / free", fs=7, color=GREY)
    box(d, ax, 180, aw, 58, "stack\ngrows down from\n0x4000", CPU, fs=7.4, r=0)
    arrow(d, [(ax + aw / 2, 186), (ax + aw / 2, 172)], color=BLUE, w=1, head=4)
    arrow(d, [(rx + rw, 161), (370, 161), (370, 33), (ax, 33)], color=RED, w=1.2)
    text(d, 371, 166, "step 5", fs=6.8, color=RED, anchor="middle")
    return d


def d_bootloader():
    d = Drawing(W, 262)
    hx, bx = 70, 410
    box(d, hx - 66, 232, 132, 26, "Host PC\ntools/uart_boot.py", PSC, fs=7.8)
    box(d, bx - 66, 232, 132, 26, "RISC-V bootloader\nsw/apps/boot (IMEM 0-4 KB)", PER, fs=7.8)
    for x in (hx, bx):
        d.add(Line(x, 232, x, 10, strokeColor=GREY, strokeWidth=0.8, strokeDashArray=(3, 3)))
    msgs = [
        (214, "b2h", "\"RVBOOT: waiting for image\"", INK),
        (192, "h2b", "\"RVBL\" magic (hunted with a 32-bit shift register)", INK),
        (172, "h2b", "length (4 B) + CRC-32 (4 B), little-endian", INK),
        (150, "h2b", "image bytes  ->  words stored to IMEM at 0x0800_1000", INK),
    ]
    for y, dirn, s, col in msgs:
        pts = [(hx, y), (bx, y)] if dirn == "h2b" else [(bx, y), (hx, y)]
        arrow(d, pts, color=col, w=1)
        text(d, (hx + bx) / 2, y + 3.5, s, fs=7.2, color=col)
    box(d, bx - 92, 98, 140, 38, "check RX_OVERRUN flag\nCRC-32 over the bytes read\nback from IMEM", HC("#fff8e1"), fs=7.3)
    arrow(d, [(bx, 84), (hx, 84)], color=DONE, w=1.1)
    text(d, (hx + bx) / 2, 88, "\"OK\"   (or \"ERR crc / overrun / len\" and wait again)", fs=7.2, color=DONE)
    box(d, bx - 92, 40, 140, 30, "jalr 0x0800_1000\n(flushes the pipeline)", CPU, fs=7.4)
    arrow(d, [(bx, 28), (hx, 28)], color=BLUE, w=1, dash=(3, 2))
    text(d, (hx + bx) / 2, 32, "application runs; its printf output appears on the host", fs=7.2, color=BLUE)
    return d


def d_zynq():
    d = Drawing(W, 228)
    d.add(Rect(0, 40, 140, 184, rx=6, ry=6, fillColor=HC("#f6f2fd"), strokeColor=HC("#8e7cc3"), strokeDashArray=(5, 3)))
    text(d, 8, 214, "PS (processing system)", fs=7.8, anchor="start", color=HC("#5e4a99"), bold=True)
    box(d, 12, 140, 116, 56, "Cortex-A53\nriscv_test_app.c\nload, run, poll, report", PSC, fs=7.8)
    box(d, 12, 96, 116, 30, "M_AXI_HPM0_FPD\nmaster port", PSC, fs=7.4)
    box(d, 12, 52, 116, 30, "pl_clk0 (100 MHz)\npl_ps_irq0", PSC, fs=7.4)
    arrow(d, [(70, 140), (70, 126)], color=INK, w=1, head=4)
    d.add(Rect(156, 40, 322, 184, rx=6, ry=6, fillColor=HC("#f4f8fc"), strokeColor=ACC, strokeDashArray=(5, 3)))
    text(d, 164, 214, "PL (programmable logic): block design \"system\"", fs=7.8, anchor="start", color=ACC, bold=True)
    box(d, 168, 100, 70, 46, "AXI\nSmartConnect", BUS, fs=7.8)
    arrow(d, [(128, 111), (168, 111)], color=INK, w=1.1)
    box(d, 256, 62, 138, 140, "riscv_soc_axi_0\n@ 0xA000_0000, 64 KB\n\nCTRL.HOLD, STATUS\nDBG_PC, CYCLES, TOHOST\nIMEM window 0x8000\n\ninside: top_soc\n(CPU + bus + peripherals)",
        CPU, fs=7.8, sw=1.3)
    arrow(d, [(238, 123), (256, 123)], color=INK, w=1.1)
    arrow(d, [(256, 74), (150, 74), (150, 64), (128, 64)], color=RED, w=1, dash=(3, 2))
    text(d, 200, 78, "done_irq", fs=6.8, color=RED)
    box(d, 406, 150, 66, 52, "loopbacks\nuart_tx -> rx\nmosi -> miso\nI2C released", BUS, fs=7)
    box(d, 406, 82, 66, 52, "System ILA\nuart_tx, gpio\npwm, spi_sck\ndone_irq", HC("#fff1bf"), fs=7)
    arrow(d, [(394, 176), (406, 176)], color=EDGE, head=3.5, both=True)
    arrow(d, [(394, 108), (406, 108)], color=EDGE, head=3.5)
    box(d, 406, 50, 66, 24, "gpio_in const\n0x5A", BUS, fs=6.8)
    arrow(d, [(406, 62), (394, 62)], color=EDGE, head=3.5)
    flow = ["package_ip.tcl", "build_bd.tcl", "bitstream + .xsa", "Vitis app", "run on board"]
    fw, fg = 86, 12.5
    for i, s in enumerate(flow):
        x = i * (fw + fg)
        box(d, x, 4, fw, 22, s, HC("#e3f1e3") if i < 3 else WHITE, fs=7.4, stroke=DONE if i < 3 else PLAN,
            dash=None if i < 3 else (3, 2))
        if i < 4:
            arrow(d, [(x + fw + 1, 15), (x + fw + fg - 1, 15)], color=EDGE, head=3.5)
    return d


def d_verif():
    d = Drawing(W, 200)
    layers = [
        ("tb_top: core pipeline", "21 checks: ALU, forwarding, load-use, branches, CSRs, traps", 21, CPU),
        ("tb_axi_wrapper: IP core", "20 checks: load over AXI, run, TOHOST, done_irq, both IMEM windows", 20, BUS),
        ("tb_soc: assembly programs", "6 programs: IRQ stress, PLIC, UART, SPI, I2C, PWM/timer", 6, PER),
        ("tb_soc: C programs", "3 programs: hello, ctest (13 checks), irqc", 3, SWC),
        ("tb_soc: via UART bootloader", "the same 3 C programs, framed + CRC-checked", 3, MEM),
        ("mutation tests (Phase 7)", "5 old trap bugs re-inserted: every one caught", 5, IRQ),
    ]
    for i, (a, b, n, f) in enumerate(layers):
        y = 170 - i * 31
        box(d, 0, y, 150, 26, a, f, fs=7.6)
        d.add(Rect(158, y + 14, n * 12, 11, fillColor=f, strokeColor=EDGE, strokeWidth=0.6))
        text(d, 162 + n * 12, y + 16, str(n), fs=8, anchor="start", bold=True)
        text(d, 158, y + 3, b, fs=7, anchor="start", color=GREY)
    text(d, 0, 2, "All results are from Icarus Verilog simulation; every program checks itself and reports through TOHOST.",
         fs=7, anchor="start", color=GREY)
    return d


# ================================================================ document
def on_page(cv, doc):
    cv.saveState()
    cv.setFont("Helvetica", 7.5)
    cv.setFillColor(GREY)
    if doc.page > 1:
        cv.drawString(18 * mm, 10 * mm, "RV32I RISC-V SoC and IP core: project guide")
        cv.drawRightString(A4[0] - 18 * mm, 10 * mm, f"page {doc.page}")
        cv.setStrokeColor(HC("#d0d4da"))
        cv.line(18 * mm, A4[1] - 12 * mm, A4[0] - 18 * mm, A4[1] - 12 * mm)
    cv.restoreState()


# ---------------------------------------------------------------- cover
story.append(Spacer(1, 26))
story.append(Paragraph("RV32I RISC-V SoC and FPGA IP Core",
                       ParagraphStyle("T", parent=H1, fontSize=27, leading=32, textColor=ACC)))
story.append(Paragraph("Complete project guide: goal, architecture, software, FPGA flow and verification",
                       ParagraphStyle("ST", parent=B, fontSize=13, leading=17, textColor=INK)))
story.append(Spacer(1, 6))
story.append(Paragraph(f"Repository: <font color='#1565c0'>{REPO}</font>  |  status as of Phase 8 (December 2026)",
                       ParagraphStyle("R", parent=B, fontSize=9, textColor=GREY)))
story.append(Spacer(1, 12))
note("<b>The goal in one sentence.</b> Design a 32-bit RISC-V processor from scratch in Verilog, grow it into a "
     "small system-on-chip with a standard bus, interrupts and peripherals, run real C software on it, verify all "
     "of it, and package it as a reusable IP core that a Zynq UltraScale+ FPGA can load, run and check, the same "
     "path a commercial CPU IP takes from RTL to silicon bring-up.")
table([
    ["Item", "What the project has today"],
    ["ISA", "RV32I base integer + Zicsr, machine mode (ECALL, EBREAK, MRET, WFI, FENCE). Illegal encodings trap."],
    ["CPU", "5-stage in-order pipeline (IF ID EX MEM WB). Full forwarding, 1-cycle load-use stall, branches in EX. "
            "Precise traps and interrupts decided in EX."],
    ["Interrupts", "CLINT (software + 64-bit timer) and PLIC (6 sources, priorities, claim/complete); standard "
                   "RISC-V layout, as FreeRTOS and Zephyr expect."],
    ["Bus", "AXI4-Lite master in the MEM stage, 1-to-11 crossbar with a DECERR default slave."],
    ["Peripherals", "16 KB SRAM, UART (TX+RX, FIFOs), GPIO with edge IRQs, timer, 4-channel PWM, SPI master, "
                    "I2C master, TOHOST mailbox."],
    ["Memories", "16 KB instruction memory, also visible on the data bus at 0x0800_0000; 16 KB SRAM."],
    ["Software", "GCC 13 C runtime (crt0, linker script, printf), interrupt handlers in C, UART bootloader with CRC-32."],
    ["FPGA", "riscv_soc_axi IP (AXI4-Lite control + load window + done_irq), Vivado Tcl for IP packaging and a "
             "Zynq UltraScale+ block design, Cortex-A53 test application."],
    ["Verification", "Core 21/21, IP wrapper 20/20, SoC 12/12 programs (assembly, C, bootloader). "
                     "Mutation-tested interrupt stress test."],
], [30, 144])
p("<b>How to read this guide.</b> Sections 1-2 explain what the project is for and how it grew. Sections 3-5 "
  "explain the hardware, from the whole system down to the pipeline and the trap logic. Section 6 covers the "
  "software, 7 the FPGA IP core, 8 verification and 9 the commands to run everything. Section 10 is an "
  "interview cheat-sheet and 11 lists the next steps.")

# ---------------------------------------------------------------- 1
story.append(PageBreak())
h1("1. The goal and the big picture")
p("Most student CPUs stop at 'it adds numbers in a simulator'. This project goes the whole way a real CPU IP goes:")
bullets([
    "<b>Correct microarchitecture:</b> a pipelined core that handles data and control hazards and takes precise "
    "exceptions and interrupts.",
    "<b>A system, not just a core:</b> an industry-standard bus (AMBA AXI4-Lite), the standard RISC-V interrupt "
    "controllers and real peripherals.",
    "<b>Real software:</b> GCC-compiled C with a proper start-up file and linker script, interrupt handlers in C, "
    "and a bootloader.",
    "<b>Reusable IP:</b> wrapped and packaged so that Vivado can drop it into any Zynq UltraScale+ design, and the "
    "ARM processor next to it can load and test programs.",
    "<b>Evidence:</b> self-checking testbenches and test programs, with every bug fix backed by a test.",
])
fig(d_stack(), "The project as a stack of layers. Each layer is built on and verified with the one below it. "
               "Green = done and verified in simulation, amber = in progress or next.")
p("<b>Why this is a good portfolio project:</b> it touches every skill a CPU, SoC or FPGA role asks about: "
  "pipelining and hazards, the RISC-V privileged spec, bus protocols, interrupt controllers, linker scripts and "
  "bare-metal C, FPGA IP packaging, and verification methodology.")

h1("2. Roadmap: how the project grew")
fig(d_roadmap(), "Phases 1-8 are done (Phase 8 today). Phases 9-12 are the planned next steps.")
table([
    ["Phase", "Main result", "Key lesson"],
    ["1-2", "Working 5-stage RV32I pipeline", "Hazards are where pipelines break: forwarding and stalls must be exact."],
    ["3", "First GCC flow (startup.S, linker.ld)", "A Harvard core cannot read constants from its instruction memory."],
    ["4", "AXI4-Lite bus, SRAM, UART, GPIO", "Bus waits stall the whole pipeline; a flush must not beat a stall wrongly."],
    ["5", "CSRs, Zicsr, M-mode traps", "CSRs are read in ID but written in WB: hazards there too."],
    ["6", "FPGA IP core for Zynq", "The PS needs control, load and result registers; LUTRAM keeps fetch asynchronous."],
    ["7", "CLINT, PLIC, 6 peripherals, precise traps", "Five trap bugs found; fixed by deciding everything in EX."],
    ["8", "C runtime, IMEM data port, bootloader", "X-propagation exposed undefined UART data; fixed in RTL."],
], [14, 66, 94])

# ---------------------------------------------------------------- 3
story.append(PageBreak())
h1("3. System architecture (SoC)")
fig(d_soc(), "Block diagram. The CPU fetches from its own instruction memory (IMEM) and does every load and store "
             "over AXI4-Lite. The crossbar routes by address to 11 slaves. CLINT and PLIC raise the three "
             "interrupt lines. The wrapper lets the Zynq PS hold the CPU in reset, load a program and read the result.")
h2("Why these choices")
bullets([
    "<b>Harvard fetch + AXI data:</b> instruction fetch must deliver one instruction every cycle, so it reads a "
    "local memory with an asynchronous read. Data accesses are rarer and go over a standard bus, so any AXI "
    "peripheral can be attached.",
    "<b>AXI4-Lite:</b> the AMBA protocol used across Xilinx/AMD devices. Five channels (AW, W, B, AR, R), each with "
    "a valid/ready handshake; a transfer happens on a clock edge where both are high.",
    "<b>Crossbar with base/mask:</b> adding a peripheral is one line in two parameter lists. Unmapped addresses "
    "return DECERR and read 0xDEADBEEF, so software bugs are visible instead of silent.",
    "<b>Standard CLINT and PLIC layout:</b> RTOS ports (FreeRTOS, Zephyr) already know these registers.",
])
h2("Address map")
fig(d_memmap(), "Address map seen by loads and stores, and how C uses it. The same physical IMEM appears at "
                "0x0000_0000 for instruction fetch and at 0x0800_0000 on the data bus.")
table([
    ["Peripheral", "Main registers (offset)", "Interrupt"],
    ["UART", "DATA 0x00, STATUS 0x04, IE 0x08, BAUD 0x0C; 16-byte TX/RX FIFOs", "PLIC 1"],
    ["GPIO", "OUT 0x00, IN 0x04, IRQ_EN 0x08, IRQ_PEND 0x0C (W1C), IRQ_EDGE 0x10", "PLIC 2"],
    ["Timer", "CTRL 0x00, LOAD 0x04, COUNT 0x08, PRESCALE 0x0C, STATUS 0x10", "PLIC 3"],
    ["PWM", "CTRL 0x00, PERIOD 0x04, PRESCALE 0x08, DUTY0-3 0x10-0x1C (shadowed)", "-"],
    ["SPI", "DATA 0x00, STATUS 0x04, CTRL 0x08 (CPOL/CPHA/IE), CLKDIV 0x0C, CS 0x10", "PLIC 4"],
    ["I2C", "CLKDIV, TXDATA, CMD (START/WRITE/READ/STOP/NACK), RXDATA, STATUS, CTRL", "PLIC 5"],
    ["CLINT", "msip 0x0000, mtimecmp 0x4000, mtime 0xBFF8", "MSI, MTI"],
    ["PLIC", "priority 4*id, pending 0x1000, enable 0x2000, threshold 0x200000, claim 0x200004", "MEI"],
], [22, 128, 24])

# ---------------------------------------------------------------- 4
story.append(PageBreak())
h1("4. The CPU core: 5-stage pipeline")
fig(d_pipeline(), "Pipeline stages with their pipeline registers. Blue: forwarding paths. Red: redirect and flush "
                  "for branches, traps and MRET, all decided in EX. The hazard unit inserts one bubble for a load-use.")
table([
    ["Stage", "Modules", "Work done"],
    ["IF", "instruction_fetch_unit, instruction_memory", "PC register; next PC = trap > MRET > branch > PC+4; fetch"],
    ["ID", "control_unit, register_file, imm_gen, csr_file", "decode (including illegal detection), read registers and CSRs"],
    ["EX", "alu, forwarding_unit, hazard_detection, trap logic", "ALU, branch compare, CSR new value, trap/interrupt/MRET decision"],
    ["MEM", "axi_lite_master", "AXI load or store; holds the whole pipeline until the response"],
    ["WB", "register_file, csr_file", "write rd and CSRs, count minstret"],
], [14, 70, 90])
h2("Hazards, shown cycle by cycle")
fig(d_timing(), "A load-use stall followed by a taken branch (ideal 1-cycle memory; a real AXI access adds about "
                "4 cycles in MEM, during which every stage is frozen).")
bullets([
    "<b>Data hazards</b> are solved by <b>forwarding</b>: a result still in EX/MEM or MEM/WB is sent straight to "
    "the ALU inputs instead of waiting for write-back. CSR results are forwarded too.",
    "<b>Load-use</b> cannot be forwarded in time (the data arrives at the end of MEM), so the hazard unit stalls one cycle.",
    "<b>Control hazards:</b> branches resolve in EX. The core predicts 'not taken'; a taken branch flushes two "
    "instructions (2-cycle penalty).",
    "<b>CSR hazards:</b> CSRs are read in ID and written in WB, so CSR values are forwarded from MEM/WB to EX "
    "and bypassed from WB to ID.",
])

# ---------------------------------------------------------------- 5
h1("5. Traps and interrupts")
fig(d_trap(), "From an interrupt source to the handler and back. Everything is decided in EX, which makes traps "
              "precise: older instructions complete, the EX instruction and younger ones are cancelled.")
p("<b>Precise</b> means the program can be restarted exactly: every instruction before mepc has completed, and none "
  "after it has changed anything. Phase 7 found five ways the old design broke this rule (a killed instruction still "
  "writing a register, MRET in the wrong stage, a CSR write lost just before a trap, a stall beating a flush, "
  "interrupts taken on pipeline bubbles). It fixed all of them by making EX the single decision point, with valid "
  "bits and a short wait for older CSR writes.")
table([
    ["mcause", "Meaning", "Source"],
    ["0x8000_000B", "machine external interrupt", "PLIC (UART, GPIO, timer, SPI, I2C, ext_irq)"],
    ["0x8000_0003", "machine software interrupt", "CLINT msip"],
    ["0x8000_0007", "machine timer interrupt", "CLINT mtime >= mtimecmp"],
    ["2 / 3 / 11", "illegal instruction / breakpoint / ECALL from M-mode", "instruction in EX"],
], [28, 66, 80])

# ---------------------------------------------------------------- 6/7 software
story.append(PageBreak())
h1("6. Software: from C source to a running program")
fig(d_swflow(), "Build flow and the three ways a program reaches the instruction memory.")
p("The toolchain is xPack " + c("riscv-none-elf-gcc") + " 13.4 with the " + c("rv32i/ilp32") + " multilib. "
  + c("-march=rv32i_zicsr") + " stops GCC from using multiply or compressed instructions the core does not have; "
  "multiply and divide become calls to libgcc. " + c("-nostdlib -nostartfiles") + " replaces newlib and GCC's "
  "start-up code with the project's own small runtime in " + c("sw/common") + ".")
h2("What happens before main()")
fig(d_boot(), "crt0.S steps (left) and the memory layout they prepare (right). .data is stored in ROM and copied to RAM.")
bullets([
    "<b>Step 2 is special to this SoC:</b> the CPU starts at the fetch alias 0x0, but the program is linked for "
    "0x0800_0000, where loads can reach it. An absolute jump moves the PC into the linked alias, so PC-relative "
    "addresses (AUIPC) point at the right place.",
    "<b>RAM starts at 0x10</b> so that no variable has address 0, which C treats as NULL.",
    "<b>_exit</b> waits for the UART to finish, then writes TOHOST: 1 for success, (n<<1)|1 for 'failed in test n'.",
])
h2("UART bootloader")
fig(d_bootloader(), "Bootloader protocol. A bad frame is rejected and never executed.")
p("The bootloader lives in the first 4 KB of IMEM and loads applications at 0x0800_1000. It receives first and "
  "checks later: the receive loop only assembles words and stores them, so it keeps up with back-to-back bytes, "
  "and the CRC is computed once over the data read back from IMEM. This also proves the IMEM writes landed. "
  "Entering the new code through " + c("jalr") + " flushes the pipeline, so no instruction fetched before the "
  "writes can run. On a core with an instruction cache this is FENCE.I's job.")

# ---------------------------------------------------------------- 8 FPGA
story.append(PageBreak())
h1("7. The FPGA IP core on Zynq UltraScale+")
fig(d_zynq(), "Block design built by the Tcl scripts. The ARM core loads RISC-V programs through the IP's AXI "
              "slave and gets an interrupt when the program reports its result. Bottom: the flow (green = scripted, "
              "dashed = still to run on a board).")
table([
    ["Offset", "Register", "Use"],
    ["0x0000", "CTRL (RW)", "bit0 HOLD: 1 keeps the RISC-V in reset (reset value). bit1 EXT_IRQ -> PLIC source 6."],
    ["0x0004", "STATUS (RO)", "bit0 RUNNING, bit1 DONE (program wrote TOHOST)"],
    ["0x0008", "DBG_PC (RO)", "current fetch PC: where is the program?"],
    ["0x000C", "CYCLES (RO)", "clock cycles since HOLD was released, frozen at DONE"],
    ["0x0010 / 0x0014", "GPIO_OUT / TOHOST", "pin state and the program's result word"],
    ["0x0018", "ID (RO)", "0x52563332 'RV32': the first read on hardware proves the bus works"],
    ["0x8000-0xBFFF", "IMEM window (WO)", "program word i at 0x8000 + 4*i (16 KB). 0x1000-0x1FFF is the older 4 KB window."],
], [28, 30, 116])
p("<b>Test sequence run by the A53:</b> write CTRL = 1 (hold), write the program into the IMEM window, write "
  "CTRL = 0 (run), wait for DONE or done_irq, read TOHOST and CYCLES, print PASS/FAIL. The Phase 7 block design "
  "loops uart_tx to uart_rx and MOSI to MISO inside the PL, so the peripheral tests run with no wiring.")
note("<b>Status:</b> the IP packaging and block-design scripts and the A53 application are written, and the IP "
     "wrapper is verified in simulation (20/20). Synthesis, timing and the on-board run are the next milestone. "
     "Vivado 2020.2 is installed on the development PC. No Fmax or LUT/FF numbers are quoted in this guide until "
     "they are measured.")

# ---------------------------------------------------------------- 9 verification
h1("8. Verification")
fig(d_verif(), "What is verified, and by how many self-checking tests or programs.")
p("Every test program checks its own results and reports through TOHOST. The testbench never needs to "
  "know the expected values, and the same programs run unchanged on the FPGA. The SoC testbench adds independent "
  "monitors: a wire-level SPI decoder, an I2C slave model with clock stretching, a PWM duty-cycle measurement, a "
  "UART console decoder (prints " + c("UART> ...") + ") and a UART feeder for bootloader tests.")
h2("Bugs found by the tests (the best interview material)")
table([
    ["Phase", "Bug", "How it was found / fixed"],
    ["4", "Load/store address used the wrong ALU operation; a pipeline flush could wipe a stalled valid instruction",
     "self-check failures; route loads/stores through the ADD path, fix stall/flush priority"],
    ["6", "ALU shift/compare/branch errors; CSR read-after-write hazards",
     "new core checks; CSR forwarding MEM/WB->EX and WB->ID bypass"],
    ["7", "Five trap-path bugs (T1-T5): killed instruction still writes, MRET stage, lost CSR write, stall vs flush, IRQ on bubbles",
     "interrupt stress test with a checksum; each bug re-inserted (mutation testing) and caught"],
    ["8", "Empty UART read returned a stale byte (X in simulation), so a C branch went the wrong way",
     "bootloader test + IMEM dump + bus trace; RTL now returns exactly 0x8000_0000"],
], [12, 82, 80])
p("<b>Mutation testing</b> answers 'would my test catch this bug?'. A known bug is put back into the RTL and the "
  "test must fail. All five Phase 7 trap bugs were caught by " + c("irq_test.S") + ".")

# ---------------------------------------------------------------- 10 run
story.append(PageBreak())
h1("9. How to run everything")
code(r"""
:: prerequisites: Icarus Verilog + Python 3 on PATH, a RISC-V GCC for the C tests
compile_and_run.bat          :: core pipeline        -> 21 PASS
run_axi_wrapper_tb.bat       :: FPGA IP wrapper       -> 20 PASS
run_soc_tests.bat            :: SoC: 6 asm + 3 C + 3 via bootloader -> 12 x RESULT: PASS

:: C programs on their own
python sw\build.py --all
vvp simv_soc +prog=sw/build/ctest.hex

:: through the UART bootloader (simulation)
python sw\build.py --boot ctest
vvp simv_soc +prog=sw/build/boot.hex +uart_in=sw/build/ctest_boot.uart.hex +timeout=2000000

:: FPGA (Vivado on PATH)
fpga\vivado\run_all.bat board=zcu104 jobs=8
""")
table([
    ["Folder", "Contents"],
    ["/ (root)", "RTL: top_riscv.v (core), top_soc.v (SoC), riscv_soc_axi.v (IP top), peripherals, regression scripts"],
    ["testbench/", "tb_top.sv, tb_axi_wrapper.sv, tb_soc.sv (+ I2C slave model, UART monitor/feeder)"],
    ["programs/", "assembly test programs (phase7/*.S), selftest, rvasm.py output"],
    ["sw/", "C runtime (common/), applications (apps/), build.py"],
    ["tools/", "rvasm.py (assembler), hex2header.py, uart_boot.py"],
    ["fpga/", "vivado/ Tcl (package IP, block design), vitis/ Cortex-A53 test app"],
    ["docs/", "this guide, the Zynq IP guide, architecture/pipeline/hazard notes"],
    ["phaseN_changes/", "change log, design notes and original files for every phase"],
], [30, 144])

# ---------------------------------------------------------------- 11 interview
h1("10. Interview cheat-sheet")
note("<b>60-second pitch.</b> \"I designed a 5-stage pipelined RV32I RISC-V processor in Verilog and grew it into "
     "a small SoC: an AXI4-Lite crossbar, UART, GPIO, timer, PWM, SPI and I2C, plus the standard CLINT and PLIC "
     "interrupt controllers. The core takes precise traps; I found five trap bugs with an interrupt stress test and "
     "proved the test catches each of them with mutation testing. It runs GCC-compiled C with my own start-up code "
     "and linker script, and a UART bootloader with CRC-32. I packaged it as a Vivado IP for Zynq UltraScale+, "
     "where the ARM core loads programs and checks results over AXI.\"")
qa("How do you handle data hazards?",
   "Forwarding from EX/MEM and MEM/WB to the ALU inputs, so dependent instructions need no stall. The only stall is a "
   "load followed by a user of its result: one bubble, then WB-to-EX forwarding.")
qa("What makes your traps precise?",
   "All exceptions, interrupts and MRET are decided in one stage, EX. Instructions in MEM and WB finish; the EX "
   "instruction is killed (its register write, store and CSR write are gated) and becomes mepc. Younger ones are "
   "flushed. A trap waits up to 2 cycles while an older CSR write is still in flight.")
qa("CLINT vs PLIC?",
   "The CLINT is per-hart: a software-interrupt bit and a 64-bit timer compare. The PLIC collects many device "
   "interrupts, applies priorities and a threshold, and gives the CPU one external interrupt; software claims the "
   "highest-priority ID and writes it back to complete.")
qa("Why is your instruction memory LUTRAM and not BRAM?",
   "The fetch stage reads with the PC combinationally. Block RAM has a registered read, which would need the PC "
   "one cycle earlier (a pipeline change). LUTRAM also gives a cheap second read port, which is how loads reach "
   "the IMEM at 0x0800_0000.")
qa("Walk me through an AXI4-Lite write.",
   "The master drives AWADDR/AWVALID and WDATA/WSTRB/WVALID. Each channel completes when the slave's READY is also "
   "high. The slave then returns BRESP with BVALID, accepted with BREADY. The CPU's MEM stage stalls until the B "
   "response arrives.")
qa("What does crt0 do?",
   "Jumps to the linked address alias, sets gp and sp, installs a trap vector, copies .data from ROM to RAM, zeroes "
   ".bss, calls main, and reports main's return value through TOHOST.")
qa("Hardest bug?",
   "In Phase 8 the bootloader received data that was never sent. A bus trace showed an empty UART FIFO returned "
   "'empty' plus a stale byte that was X in simulation. GCC's bltz compared the whole word, so the X made the "
   "branch fall through. I fixed the RTL to return a defined value, rather than masking the X.")
qa("What would you improve next?",
   "RV32M in hardware (DSP slices), a FreeRTOS port, riscv-arch-test compliance and riscv-formal, block-RAM "
   "memories with a registered fetch, a small data cache to cut the AXI latency, then Fmax and CoreMark/MHz "
   "measured on the board.")

h1("11. Next steps")
table([
    ["Next step", "Why", "Done when"],
    ["Run the FPGA flow", "turns 'should work' into measured numbers", "bitstream, timing met, tests PASS on the A53"],
    ["FreeRTOS port", "shows the interrupt system is complete", "two tasks + a timer tick run on the SoC"],
    ["RV32M, then RV32C", "speed and code size", "riscv-tests for M/C pass; CoreMark improves"],
    ["Compliance + formal", "industry-grade verification", "riscv-arch-test and riscv-formal checks pass"],
    ["Board numbers", "resume metrics", "Fmax, LUT/FF/BRAM, CoreMark/MHz reported"],
], [36, 64, 74])

doc = SimpleDocTemplate(OUT, pagesize=A4, leftMargin=18 * mm, rightMargin=18 * mm, topMargin=16 * mm,
                        bottomMargin=17 * mm, title="RV32I RISC-V SoC and FPGA IP Core - Project Guide",
                        author="RV32I RISC-V SoC project")
doc.build(story, onFirstPage=on_page, onLaterPages=on_page)
print("[OK]", os.path.normpath(OUT))
