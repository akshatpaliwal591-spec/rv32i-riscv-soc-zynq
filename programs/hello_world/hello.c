void print_char(char c) {
    // UART is mapped at 0x00010000 on the AXI bus
    volatile int* uart = (volatile int*)0x00010000;
    *uart = c;
}

void main() {
    // We avoid using a string literal like "Hello World" here because 
    // the .rodata section would normally be stored in the instruction memory ROM,
    // which this specific processor's AXI bus cannot read from.
    // By passing characters directly, they are embedded as immediate values in the code.
    print_char('H');
    print_char('e');
    print_char('l');
    print_char('l');
    print_char('o');
    print_char(' ');
    print_char('W');
    print_char('o');
    print_char('r');
    print_char('l');
    print_char('d');
    print_char('!');
    print_char('\n');
}
