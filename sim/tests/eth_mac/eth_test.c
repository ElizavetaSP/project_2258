/*
- Аппаратный тест Ethernet MAC 100 Мбит/с (MII) для SCR1
- Назначение:
-   1. Проверить доступность регистров Ethernet по AXI4-Lite
-   2. Выполнить программный сброс, проверить маску прерываний и включить MAC
-   3. Отправить тестовый кадр, принять его обратно
-      и побайтово сверить данные и флаг ошибки CRC
 */

#include <stdint.h>
#include "scr1_eth_regs.h"

#define ETH_EXPECTED_VERSION  0x00010000u
#define ETH_TEST_FRAME_LEN    60u
#define ETH_WAIT_LIMIT        200000u

#define ETH_ALL_EVENTS (ETH_IRQ_RX_READY | ETH_IRQ_TX_DONE | ETH_IRQ_TX_ERR)

/* Отладочный UART из scr1_soc_top. Его отсутствие не останавливает тест. */
#define UART_BASE             0x40000000u
#define UART_FIFO             (*(volatile uint32_t *)(UART_BASE + 0x04u))
#define UART_TX_DATA          (*(volatile uint32_t *)(UART_BASE + 0x0Cu))
#define UART_TX_SPACE         (1u << 16)
#define UART_WAIT_LIMIT       100000u

static volatile uint32_t g_eth_tx_frames;
static volatile uint32_t g_eth_rx_frames;
static volatile uint32_t g_eth_tx_bytes;
static volatile uint32_t g_eth_rx_bytes;
static volatile uint32_t g_eth_errors;
static volatile uint32_t g_eth_passed;

static inline void io_fence(void)
{
    __asm__ volatile ("fence iorw, iorw" ::: "memory");
}

static inline void eth_write(uint32_t offset, uint32_t value)
{
    *(volatile uint32_t *)(SCR1_ETH_BASE + offset) = value;
}

static inline uint32_t eth_read(uint32_t offset)
{
    return *(volatile uint32_t *)(SCR1_ETH_BASE + offset);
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
        debug_putc(digits[(value >> (uint32_t)shift) & 0x0Fu]);
    }
}

static int eth_register_selftest(void)
{
    uint32_t version = eth_read(ETH_REG_VERSION);

    debug_puts("[ETH] version=");
    debug_put_hex32(version);
    debug_puts("\r\n");
    if (version != ETH_EXPECTED_VERSION) {
        debug_puts("[ETH] FAIL: wrong VERSION register\r\n");
        return 0;
    }

    /* Программный сброс очищает FIFO и состояние MAC. */
    eth_write(ETH_REG_CTRL, ETH_CTRL_SOFT_RESET);
    io_fence();
    short_delay(32u);
    eth_write(ETH_REG_CTRL, 0u);
    eth_write(ETH_REG_IRQ_STATUS, ETH_ALL_EVENTS);
    eth_write(ETH_REG_IRQ_ENABLE, 0u);
    io_fence();

    if ((eth_read(ETH_REG_STATUS) & ETH_STATUS_ENABLE) != 0u) {
        debug_puts("[ETH] FAIL: controller stayed enabled after reset\r\n");
        return 0;
    }

    /* Проверка записи/чтения маски прерываний, затем polling-режим. */
    eth_write(ETH_REG_IRQ_ENABLE, ETH_ALL_EVENTS);
    io_fence();
    if ((eth_read(ETH_REG_IRQ_ENABLE) & ETH_ALL_EVENTS) != ETH_ALL_EVENTS) {
        debug_puts("[ETH] FAIL: IRQ_ENABLE readback\r\n");
        return 0;
    }
    eth_write(ETH_REG_IRQ_ENABLE, 0u);

    eth_write(ETH_REG_CTRL, ETH_CTRL_ENABLE);
    io_fence();
    if ((eth_read(ETH_REG_STATUS) & ETH_STATUS_ENABLE) == 0u) {
        debug_puts("[ETH] FAIL: controller did not enable\r\n");
        return 0;
    }

    debug_puts("[ETH] register self-test PASS\r\n");
    return 1;
}

static int eth_send_frame(const uint8_t *buf, uint32_t len)
{
    uint32_t i;

    for (i = 0u; i < len; ++i) {
        uint32_t timeout = ETH_WAIT_LIMIT;
        while ((eth_read(ETH_REG_STATUS) & ETH_STATUS_TX_READY) == 0u) {
            if (timeout-- == 0u) {
                ++g_eth_errors;
                debug_puts("[ETH] FAIL: TX timeout\r\n");
                return 0;
            }
        }
        uint32_t word = (uint32_t)buf[i];
        if (i + 1u == len) {
            word |= ETH_DATA_TLAST;
        }
        eth_write(ETH_REG_TX_DATA, word);
        io_fence();
        ++g_eth_tx_bytes;
    }

    ++g_eth_tx_frames;
    return 1;
}

static int eth_recv_frame(uint8_t *buf, uint32_t max_len, uint32_t *out_len)
{
    uint32_t count = 0u;

    for (;;) {
        uint32_t timeout = ETH_WAIT_LIMIT;
        while ((eth_read(ETH_REG_STATUS) & ETH_STATUS_RX_VALID) == 0u) {
            if (timeout-- == 0u) {
                ++g_eth_errors;
                debug_puts("[ETH] FAIL: RX timeout\r\n");
                return 0;
            }
        }

        uint32_t word = eth_read(ETH_REG_RX_DATA);
        io_fence();

        if ((word & ETH_RX_TUSER_ERR) != 0u) {
            ++g_eth_errors;
            debug_puts("[ETH] FAIL: RX CRC/frame error\r\n");
            return 0;
        }

        if (count < max_len) {
            buf[count] = (uint8_t)(word & ETH_DATA_MASK);
        }
        ++count;
        ++g_eth_rx_bytes;

        if ((word & ETH_DATA_TLAST) != 0u) {
            break;
        }
    }

    ++g_eth_rx_frames;
    *out_len = count;
    return 1;
}

static int eth_loopback_selftest(void)
{
    uint8_t tx_buf[ETH_TEST_FRAME_LEN];
    uint8_t rx_buf[ETH_TEST_FRAME_LEN];
    uint32_t rx_len = 0u;
    uint32_t i;

    /* Broadcast dst MAC */
    for (i = 0u; i < 6u; ++i) {
        tx_buf[i] = 0xFFu;
    }
    /* Local src MAC: 02:00:00:00:00:01 */
    tx_buf[6]  = 0x02u;
    tx_buf[7]  = 0x00u;
    tx_buf[8]  = 0x00u;
    tx_buf[9]  = 0x00u;
    tx_buf[10] = 0x00u;
    tx_buf[11] = 0x01u;
    /* Experimental EtherType 0x88B5 */
    tx_buf[12] = 0x88u;
    tx_buf[13] = 0xB5u;
    /* Payload */
    for (i = 14u; i < ETH_TEST_FRAME_LEN; ++i) {
        tx_buf[i] = (uint8_t)(i - 14u);
    }

    if (eth_send_frame(tx_buf, ETH_TEST_FRAME_LEN) == 0) {
        return 0;
    }
    if (eth_recv_frame(rx_buf, ETH_TEST_FRAME_LEN, &rx_len) == 0) {
        return 0;
    }
    if (rx_len != ETH_TEST_FRAME_LEN) {
        ++g_eth_errors;
        debug_puts("[ETH] FAIL: frame length mismatch\r\n");
        return 0;
    }
    for (i = 0u; i < ETH_TEST_FRAME_LEN; ++i) {
        if (rx_buf[i] != tx_buf[i]) {
            ++g_eth_errors;
            debug_puts("[ETH] FAIL: payload mismatch\r\n");
            return 0;
        }
    }

    /* Очистка флагов событий (W1C). */
    eth_write(ETH_REG_IRQ_STATUS, ETH_ALL_EVENTS);
    io_fence();

    debug_puts("[ETH] loopback frame test PASS\r\n");
    return 1;
}

int main(void)
{
    g_eth_tx_frames = 0u;
    g_eth_rx_frames = 0u;
    g_eth_tx_bytes  = 0u;
    g_eth_rx_bytes  = 0u;
    g_eth_errors    = 0u;
    g_eth_passed    = 0u;

    debug_puts("\r\nSCR1 Ethernet MAC 100M hardware test\r\n");

    if (eth_register_selftest() != 0 && eth_loopback_selftest() != 0) {
        g_eth_passed = 1u;
        debug_puts("[ETH] ALL TESTS PASS\r\n");
    } else {
        ++g_eth_errors;
        debug_puts("[ETH] TEST FAILED\r\n");
    }

    for (;;) {
        /* Остановка с сохранением счетчиков для отладчика. */
    }
    return 0;
}