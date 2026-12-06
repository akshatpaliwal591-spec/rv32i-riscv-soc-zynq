bytes_list = [
    # add
    "33", "03", "94", "00",
    # sub
    "b3", "00", "01", "80",
    # sll
    "33", "91", "20", "00",
    # xor
    "b3", "4a", "c5", "00",
    # srl
    "b3", "5a", "c5", "00",
    # all (probably slt or something)
    "33", "5f", "bd", "01",
    # or
    "b3", "7f", "d6", "00",
    # and
    "b3", "68", "f7", "00",
    # addi
    "13", "85", "a0", "00",
    # slli
    "13", "93", "41", "00",
    # xori
    "26", "c7", "f2", "03",
    # slti
    "93", "20", "a1", "00",
    # srli
    "93", "50", "31", "00",
    # ori
    "93", "60", "f1", "00",
    # andi
    "93", "70", "f1", "00",
    # load word
    "83", "02", "43", "00",
    # store word
    "23", "28", "73", "00",
    # beq
    "63", "00", "41", "00",
    # bne
    "63", "94", "20", "00",
    # missing 76-79, wait, memory[79] to [76] were not initialized!
    "00", "00", "00", "00",
    # bge
    "63", "a4", "41", "00",
    # missing 84-87 (blt was commented out in original code)
    "00", "00", "00", "00",
    # lui
    "b7", "52", "34", "12",
    # jal
    "ef", "80", "00", "00"
]

# Phase 6: instruction memory is word-wide -> write one 32-bit word per line.
# NOTE: legacy program. The current regression program is
#       programs/phase5_test/phase5_test.S (build it with tools/rvasm.py).
with open('instruction.hex', 'w') as f:
    for i in range(0, len(bytes_list), 4):
        f.write(''.join(reversed(bytes_list[i:i + 4])) + "\n")
