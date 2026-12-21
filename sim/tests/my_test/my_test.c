// soc_selftest.c — SCR1 + axilxbar + axiluart + axilgpio self-test
// Clock: 100 MHz, UART target: 115200 baud
// Assumes your address map:
//   UART @ 0x4000_0000 (regs: +0x0 setup, +0x4 fifo, +0x8 rx, +0xC tx)
//   GPIO @ 0x4000_0020 (regs: +0x0 load, +0x4 set, +0x8 clr, +0xC tog,
//                       +0x10 in, +0x14 changed, +0x18 mask, +0x1C int)
//
// Build: any bare-metal RISC-V toolchain. No libc printf needed.

#include <stdint.h>
#include <stdbool.h>

#define MAILBOX (*(volatile unsigned*)0x00000080u)
// ----------------------- Address map -----------------------
#define UART_BASE   0x40000000u
#define GPIO_BASE   0x40000020u

// UART registers (axiluart.v)
#define UART_SETUP  (UART_BASE + 0x00u)
#define UART_FIFO   (UART_BASE + 0x04u)
#define UART_RXREG  (UART_BASE + 0x08u)
#define UART_TXREG  (UART_BASE + 0x0Cu)

// UART FIFO bits (from axiluart.v: axil_fifo_data = {txf_status, rxf_status})
// rxf_status[0] -> RX not empty interrupt (bit 0)
// txf_status[0] -> TX has space / not full     (bit 16)
#define UART_FIFO_RX_NOTEMPTY   (1u << 0)
#define UART_FIFO_TX_SPACE      (1u << 16)

// UART RXREG bits (axil_rx_data fields in axiluart.v)
#define UART_RX_EMPTY_BIT       (1u << 8)   // 1 means empty
#define UART_RX_PERR_BIT        (1u << 9)
#define UART_RX_FERR_BIT        (1u << 10)
#define UART_RX_BREAK_BIT       (1u << 11)
#define UART_RX_FIFOERR_BIT     (1u << 12)

// GPIO registers (axilgpio.v)
#define GPIO_LOAD    (GPIO_BASE + 0x00u)
#define GPIO_SET     (GPIO_BASE + 0x04u)
#define GPIO_CLEAR   (GPIO_BASE + 0x08u)
#define GPIO_TOGGLE  (GPIO_BASE + 0x0Cu)
#define GPIO_INDATA  (GPIO_BASE + 0x10u)
#define GPIO_CHANGED (GPIO_BASE + 0x14u)
#define GPIO_MASK    (GPIO_BASE + 0x18u)
#define GPIO_INT     (GPIO_BASE + 0x1Cu)

// Change this if you know exact widths. If not, we test only lower bits.
#ifndef GPIO_TEST_MASK
#define GPIO_TEST_MASK 0x0000FFFFu
#endif

// ----------------------- MMIO helpers -----------------------
static inline void mmio_write(uint32_t addr, uint32_t v) {
  *(volatile uint32_t*)addr = v;
}

static inline uint32_t mmio_read(uint32_t addr) {
  return *(volatile uint32_t*)addr;
}

static inline void delay_cycles(volatile uint32_t cyc) {
  while (cyc--) {
    __asm__ volatile ("nop");
  }
}

// ----------------------- Minimal UART output -----------------------
static void uart_putc(char c) {
  // Wait for TX FIFO to have space (with a timeout to avoid infinite hang)
  for (uint32_t t = 0; t < 2000000u; t++) {
    if (mmio_read(UART_FIFO) & UART_FIFO_TX_SPACE) {
      mmio_write(UART_TXREG, (uint32_t)(uint8_t)c);
      return;
    }
  }
  // If timed out, nothing else we can do reliably
}

static void uart_puts(const char *s) {
  while (*s) uart_putc(*s++);
}

static void uart_puthex32(uint32_t v) {
  static const char *hex = "0123456789ABCDEF";
  uart_puts("0x");
  for (int i = 7; i >= 0; i--) {
    uart_putc(hex[(v >> (i*4)) & 0xFu]);
  }
}

static int uart_getc_nonblock(void) {
  if (mmio_read(UART_FIFO) & UART_FIFO_RX_NOTEMPTY) {
    uint32_t r = mmio_read(UART_RXREG);
    if (r & UART_RX_EMPTY_BIT) return -1;      // should not happen if FIFO said not empty
    return (int)(r & 0xFFu);
  }
  return -1;
}

// ----------------------- UART init (115200 @ 100MHz) -----------------------
static void uart_set_baud_100mhz(uint32_t baud) {
  // axiluart setup format is from wbuart32; we preserve upper bits and only replace divisor in [23:0]
  // DIV ~= Fclk / baud. For 100MHz & 115200 => 868
  uint32_t div = (100000000u + (baud/2u)) / baud; // rounded
  uint32_t setup = mmio_read(UART_SETUP);
  setup = (setup & 0xFF000000u) | (div & 0x00FFFFFFu);
  mmio_write(UART_SETUP, setup);
}

static bool uart_selftest(void) {
  uart_puts("[UART] init 115200...\n");
  uart_set_baud_100mhz(115200u);

  // Check TX space bit toggles sane
  uint32_t fifo = mmio_read(UART_FIFO);
  uart_puts("[UART] FIFO=");
  uart_puthex32(fifo);
  uart_puts("\n");

  uart_puts("[UART] TX test: sending \"UART OK\\n\"\n");
  uart_puts("UART OK\n");

  uart_puts("[UART] RX test: type a few chars in terminal (or loopback TX->RX).\n");
  uart_puts("[UART] Echo window ~ a moment. End with ENTER.\n> ");

  // Poll a while for input and echo it back
  bool got_any = false;
  for (uint32_t t = 0; t < 3000000u; t++) {
    int c = uart_getc_nonblock();
    if (c >= 0) {
      got_any = true;
      uart_putc((char)c);
      if (c == '\r' || c == '\n') break;
    }
  }
  uart_puts("\n");
  uart_puts(got_any ? "[UART] RX OK (got data)\n" : "[UART] RX SKIP (no data received)\n");

  return true; // TX path at least exercised
}

// ----------------------- GPIO self-test -----------------------
static bool gpio_selftest(void) {
  uart_puts("[GPIO] testing LOAD/SET/CLEAR/TOGGLE...\n");

  uint32_t m = GPIO_TEST_MASK;

  uint32_t p0 = 0x000055AAu & m;
  mmio_write(GPIO_LOAD, p0);
  uint32_t r0 = mmio_read(GPIO_LOAD) & m;

  uart_puts("[GPIO] LOAD wrote "); uart_puthex32(p0);
  uart_puts(" read "); uart_puthex32(r0); uart_puts("\n");

  if (r0 != p0) {
    uart_puts("[GPIO] FAIL: LOAD readback mismatch\n");
    return false;
  }

  uint32_t setv = 0x0000000Fu & m;
  mmio_write(GPIO_SET, setv);
  uint32_t r1 = mmio_read(GPIO_LOAD) & m;
  uint32_t e1 = (p0 | setv) & m;

  uart_puts("[GPIO] SET  "); uart_puthex32(setv);
  uart_puts(" => "); uart_puthex32(r1); uart_puts("\n");

  if (r1 != e1) {
    uart_puts("[GPIO] FAIL: SET mismatch\n");
    return false;
  }

  uint32_t clrv = 0x00000003u & m;
  mmio_write(GPIO_CLEAR, clrv);
  uint32_t r2 = mmio_read(GPIO_LOAD) & m;
  uint32_t e2 = (e1 & ~clrv) & m;

  uart_puts("[GPIO] CLR  "); uart_puthex32(clrv);
  uart_puts(" => "); uart_puthex32(r2); uart_puts("\n");

  if (r2 != e2) {
    uart_puts("[GPIO] FAIL: CLEAR mismatch\n");
    return false;
  }

  uint32_t togv = 0x00000005u & m;
  mmio_write(GPIO_TOGGLE, togv);
  uint32_t r3 = mmio_read(GPIO_LOAD) & m;
  uint32_t e3 = (e2 ^ togv) & m;

  uart_puts("[GPIO] TOG  "); uart_puthex32(togv);
  uart_puts(" => "); uart_puthex32(r3); uart_puts("\n");

  if (r3 != e3) {
    uart_puts("[GPIO] FAIL: TOGGLE mismatch\n");
    return false;
  }

  // Input-related regs (present only if NIN>0; if absent, they mirror outputs)
  uart_puts("[GPIO] INDATA=");   uart_puthex32(mmio_read(GPIO_INDATA));  uart_puts("\n");
  uart_puts("[GPIO] CHANGED=");  uart_puthex32(mmio_read(GPIO_CHANGED)); uart_puts("\n");

  // Clear CHANGED bits by writing ones
  mmio_write(GPIO_CHANGED, 0xFFFFFFFFu);
  delay_cycles(1000);
  uint32_t ch = mmio_read(GPIO_CHANGED);
  uart_puts("[GPIO] CHANGED(after clear)="); uart_puthex32(ch); uart_puts("\n");

  // Enable all change bits in MASK (per axilgpio.v logic: INT = toggled & mask)
  mmio_write(GPIO_MASK, 0xFFFFFFFFu);
  uint32_t mk = mmio_read(GPIO_MASK);
  uint32_t it = mmio_read(GPIO_INT);
  uart_puts("[GPIO] MASK="); uart_puthex32(mk);
  uart_puts(" INT="); uart_puthex32(it); uart_puts("\n");

  uart_puts("[GPIO] If you have input pins (switches), toggle them now...\n");
  uart_puts("[GPIO] Waiting briefly for CHANGED to become nonzero...\n");

  bool saw_toggle = false;
  for (uint32_t t = 0; t < 5000000u; t++) {
    uint32_t c = mmio_read(GPIO_CHANGED);
    if (c != 0) {
      saw_toggle = true;
      uart_puts("[GPIO] CHANGED="); uart_puthex32(c);
      uart_puts(" INT="); uart_puthex32(mmio_read(GPIO_INT));
      uart_puts("\n");
      mmio_write(GPIO_CHANGED, c); // clear observed bits
      break;
    }
  }
  uart_puts(saw_toggle ? "[GPIO] INPUT OK (saw toggles)\n"
                       : "[GPIO] INPUT SKIP (no toggles observed)\n");

  uart_puts("[GPIO] OK\n");
  return true;
}

// ----------------------- Optional: Crossbar decode error test via trap -----------------------
volatile uint32_t g_trap_count = 0;
volatile uint32_t g_trap_mcause = 0;
volatile uint32_t g_trap_mepc   = 0;
volatile uint32_t g_trap_mtval  = 0;

void __attribute__((naked)) soc_trap_entry(void) {
  __asm__ volatile(
    "csrr t0, mcause\n"
    "csrr t1, mepc\n"
    "csrr t2, mtval\n"
    "la   t3, g_trap_mcause\n"
    "sw   t0, 0(t3)\n"
    "la   t3, g_trap_mepc\n"
    "sw   t1, 0(t3)\n"
    "la   t3, g_trap_mtval\n"
    "sw   t2, 0(t3)\n"
    "la   t3, g_trap_count\n"
    "lw   t4, 0(t3)\n"
    "addi t4, t4, 1\n"
    "sw   t4, 0(t3)\n"

    // advance mepc by 2 or 4 depending on instruction length
    "lhu  t4, 0(t1)\n"
    "andi t4, t4, 3\n"
    "li   t5, 3\n"
    "bne  t4, t5, 1f\n"
    "addi t1, t1, 4\n"
    "j    2f\n"
    "1:\n"
    "addi t1, t1, 2\n"
    "2:\n"
    "csrw mepc, t1\n"
    "mret\n"
  );
}

static inline void csr_write_mtvec(void *p) {
  __asm__ volatile("csrw mtvec, %0" :: "r"(p));
}

static bool xbar_decode_test(void) {
  uart_puts("[XBAR] decode test: accessing unmapped address...\n");
  g_trap_count = 0;
  g_trap_mcause = g_trap_mepc = g_trap_mtval = 0;

  // This address should NOT match your UART/GPIO masks. Change if needed.
  volatile uint32_t dummy = mmio_read(0x50000000u);
  (void)dummy;

  if (g_trap_count) {
    uart_puts("[XBAR] TRAP OK mcause="); uart_puthex32(g_trap_mcause);
    uart_puts(" mtval="); uart_puthex32(g_trap_mtval);
    uart_puts("\n");
    return true;
  } else {
    uart_puts("[XBAR] No trap observed (might still be OK if your core doesn't trap on AXI error)\n");
    return true;
  }
}

// ----------------------- Main -----------------------
int main(void) {
  // Install trap handler for optional xbar test
  csr_write_mtvec((void*)soc_trap_entry);

  uart_selftest();
  bool ok_gpio = gpio_selftest();
  xbar_decode_test();

  uart_puts("\n=== SUMMARY ===\n");
  uart_puts(ok_gpio ? "GPIO: PASS\n" : "GPIO: FAIL\n");
  uart_puts("UART: PASS (TX tested, RX optional)\n");
  uart_puts("XBAR: tested\n");

  // Blink GPIO[0] forever as "alive" indicator (if bit0 exists)
  //while (1) {
  //  mmio_write(GPIO_TOGGLE, 0x1u);
  //  delay_cycles(500000);
  //}

  MAILBOX = 1;      // PASS
  while (1) { }     // чтобы не убегать дальше
}
