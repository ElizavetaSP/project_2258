/*
 * Аппаратный тест USB CDC для SCR1.
 *
 * Назначение:
 *   1. Проверить доступность регистров USB по AXI Lite.
 *   2. Выполнить программный сброс и включить контроллер.
 *   3. Дождаться перечисления устройства ведущим USB.
 *   4. Передать строку готовности и возвращать каждый принятый байт.
 *
 * Программа не использует libc и работает в режиме опроса. События USB
 * читаются из IRQ_STATUS, но выход прерывания оставлен замаскированным,
 * поэтому отдельный обработчик прерываний SCR1 не требуется.
 */

#include <stdint.h>

#include "scr1_usb_cdc_regs.h"


#define USB_EXPECTED_VERSION       0x00010000u
#define USB_FIFO_CAPACITY          128u

#define USB_ALL_EVENTS (SCR1_USB_IRQ_RX_DATA    | \
                        SCR1_USB_IRQ_TX_EMPTY   | \
                        SCR1_USB_IRQ_RESET      | \
                        SCR1_USB_IRQ_CONFIGURED | \
                        SCR1_USB_IRQ_SETUP)

/* Отладочный UART из scr1_soc_top. Его отсутствие не останавливает тест. */
#define UART_BASE                  0x40000000u
#define UART_FIFO                  (*(volatile uint32_t *)(UART_BASE + 0x04u))
#define UART_TX_DATA               (*(volatile uint32_t *)(UART_BASE + 0x0Cu))
#define UART_TX_SPACE              (1u << 16)
#define UART_WAIT_LIMIT            100000u


static volatile uint32_t g_usb_rx_bytes;
static volatile uint32_t g_usb_tx_bytes;
static volatile uint32_t g_usb_resets;
static volatile uint32_t g_usb_setups;
static volatile uint32_t g_usb_errors;


static inline void io_fence(void)
{
    __asm__ volatile ("fence iorw, iorw" ::: "memory");
}


static void short_delay(uint32_t cycles)
{
    while (cycles-- != 0u) {
        __asm__ volatile ("nop");
    }
}


static void debug_putc(char value)
{
    uint32_t timeout = UART_WAIT_LIMIT;

    while (timeout-- != 0u) {
        if ((UART_FIFO & UART_TX_SPACE) != 0u) {
            UART_TX_DATA = (uint32_t)(uint8_t)value;
            return;
        }
    }
}


static void debug_puts(const char *text)
{
    while (*text != '\0') {
        debug_putc(*text++);
    }
}


static void debug_put_hex32(uint32_t value)
{
    static const char digits[] = "0123456789ABCDEF";
    int shift;

    debug_puts("0x");
    for (shift = 28; shift >= 0; shift -= 4) {
        debug_putc(digits[(value >> (uint32_t)shift) & 0x0fu]);
    }
}


static int usb_putc_nonblocking(uint8_t value)
{
    if ((SCR1_USB_STATUS & SCR1_USB_STATUS_TX_FULL) != 0u) {
        return 0;
    }

    SCR1_USB_TX_DATA = (uint32_t)value;
    io_fence();
    ++g_usb_tx_bytes;
    return 1;
}


static void usb_putc_blocking(uint8_t value)
{
    while (usb_putc_nonblocking(value) == 0) {
        /* Ведущий USB освободит FIFO очередным запросом IN. */
    }
}


static void usb_puts(const char *text)
{
    while (*text != '\0') {
        usb_putc_blocking((uint8_t)*text++);
    }
}


static int usb_register_selftest(void)
{
    uint32_t version;

    version = SCR1_USB_VERSION;
    debug_puts("[USB] version=");
    debug_put_hex32(version);
    debug_puts("\r\n");
    if (version != USB_EXPECTED_VERSION) {
        debug_puts("[USB] FAIL: wrong VERSION register\r\n");
        return 0;
    }

    /* Сброс очищает FIFO и состояние USB устройства. */
    SCR1_USB_CTRL = SCR1_USB_CTRL_SOFT_RESET;
    io_fence();
    short_delay(32u);
    SCR1_USB_CTRL = 0u;
    SCR1_USB_IRQ_STATUS = USB_ALL_EVENTS;
    SCR1_USB_IRQ_ENABLE = 0u;
    io_fence();

    if ((SCR1_USB_STATUS & SCR1_USB_STATUS_ENABLED) != 0u) {
        debug_puts("[USB] FAIL: controller stayed enabled after reset\r\n");
        return 0;
    }

    /* Проверяем хранение маски, затем отключаем линию IRQ для polling-теста. */
    SCR1_USB_IRQ_ENABLE = USB_ALL_EVENTS;
    io_fence();
    if ((SCR1_USB_IRQ_ENABLE & USB_ALL_EVENTS) != USB_ALL_EVENTS) {
        debug_puts("[USB] FAIL: IRQ_ENABLE readback\r\n");
        return 0;
    }
    SCR1_USB_IRQ_ENABLE = 0u;

    scr1_usb_enable();
    io_fence();
    if ((SCR1_USB_STATUS & SCR1_USB_STATUS_ENABLED) == 0u) {
        debug_puts("[USB] FAIL: controller did not enable\r\n");
        return 0;
    }

    if (SCR1_USB_TX_LEVEL > USB_FIFO_CAPACITY ||
        SCR1_USB_RX_LEVEL > USB_FIFO_CAPACITY) {
        debug_puts("[USB] FAIL: invalid FIFO level\r\n");
        return 0;
    }

    debug_puts("[USB] register self-test PASS\r\n");
    return 1;
}


static void usb_process_events(void)
{
    uint32_t events = SCR1_USB_IRQ_STATUS & USB_ALL_EVENTS;

    if (events == 0u) {
        return;
    }

    if ((events & SCR1_USB_IRQ_RESET) != 0u) {
        ++g_usb_resets;
        debug_puts("[USB] bus reset\r\n");
    }
    if ((events & SCR1_USB_IRQ_CONFIGURED) != 0u) {
        debug_puts("[USB] configured\r\n");
    }
    if ((events & SCR1_USB_IRQ_SETUP) != 0u) {
        ++g_usb_setups;
    }

    /* IRQ_STATUS очищается записью единицы в установленные биты. */
    SCR1_USB_IRQ_STATUS = events;
    io_fence();
}


static void usb_wait_until_configured(void)
{
    debug_puts("[USB] waiting for host enumeration\r\n");

    while ((SCR1_USB_STATUS & SCR1_USB_STATUS_CONFIGURED) == 0u) {
        usb_process_events();
    }

    usb_process_events();
}


static void usb_echo_forever(void)
{
    uint8_t value;

    usb_puts("SCR1 USB CDC READY\r\n");
    debug_puts("[USB] echo test started\r\n");

    for (;;) {
        uint32_t status;

        usb_process_events();
        status = SCR1_USB_STATUS;

        if ((status & SCR1_USB_STATUS_CONFIGURED) == 0u) {
            debug_puts("[USB] disconnected; waiting for enumeration\r\n");
            usb_wait_until_configured();
            usb_puts("SCR1 USB CDC READY\r\n");
            continue;
        }

        /*
         * Сначала проверяем место в TX FIFO, затем извлекаем байт из RX FIFO.
         * Поэтому байт не теряется, даже если ведущий временно не делает IN.
         */
        if ((status & SCR1_USB_STATUS_TX_FULL) == 0u &&
            (status & SCR1_USB_STATUS_RX_READY) != 0u) {
            value = (uint8_t)SCR1_USB_RX_DATA;
            io_fence();
            ++g_usb_rx_bytes;

            if (usb_putc_nonblocking(value) == 0) {
                /* Между двумя обращениями FIFO неожиданно стал полным. */
                ++g_usb_errors;
                debug_puts("[USB] FAIL: TX FIFO race\r\n");
            }
        }
    }
}


int main(void)
{
    g_usb_rx_bytes = 0u;
    g_usb_tx_bytes = 0u;
    g_usb_resets = 0u;
    g_usb_setups = 0u;
    g_usb_errors = 0u;

    debug_puts("\r\nSCR1 USB CDC hardware test\r\n");

    if (usb_register_selftest() == 0) {
        ++g_usb_errors;
        for (;;) {
            /* Останов с сохранением счетчиков для отладчика. */
        }
    }

    usb_wait_until_configured();
    usb_echo_forever();
    return 0;
}

