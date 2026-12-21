#ifndef SCR1_USB_CDC_REGS_H
#define SCR1_USB_CDC_REGS_H

#include <stdint.h>

#define SCR1_USB_BASE             0x40002000u

#define SCR1_USB_CTRL             (*(volatile uint32_t *)(SCR1_USB_BASE + 0x00u))
#define SCR1_USB_STATUS           (*(volatile uint32_t *)(SCR1_USB_BASE + 0x04u))
#define SCR1_USB_IRQ_STATUS       (*(volatile uint32_t *)(SCR1_USB_BASE + 0x08u))
#define SCR1_USB_IRQ_ENABLE       (*(volatile uint32_t *)(SCR1_USB_BASE + 0x0Cu))
#define SCR1_USB_ADDRESS_CFG      (*(volatile uint32_t *)(SCR1_USB_BASE + 0x10u))
#define SCR1_USB_LINE_RATE        (*(volatile uint32_t *)(SCR1_USB_BASE + 0x18u))
#define SCR1_USB_LINE_FORMAT      (*(volatile uint32_t *)(SCR1_USB_BASE + 0x1Cu))
#define SCR1_USB_FIFO_LEVEL       (*(volatile uint32_t *)(SCR1_USB_BASE + 0x20u))
#define SCR1_USB_TX_DATA          (*(volatile uint32_t *)(SCR1_USB_BASE + 0x30u))
#define SCR1_USB_TX_LEVEL         (*(volatile uint32_t *)(SCR1_USB_BASE + 0x34u))
#define SCR1_USB_RX_DATA          (*(volatile uint32_t *)(SCR1_USB_BASE + 0x38u))
#define SCR1_USB_RX_LEVEL         (*(volatile uint32_t *)(SCR1_USB_BASE + 0x3Cu))
#define SCR1_USB_CDC_CONTROL      (*(volatile uint32_t *)(SCR1_USB_BASE + 0x40u))
#define SCR1_USB_VERSION          (*(volatile uint32_t *)(SCR1_USB_BASE + 0x44u))

#define SCR1_USB_CTRL_ENABLE      (1u << 0)
#define SCR1_USB_CTRL_SOFT_RESET  (1u << 1)

#define SCR1_USB_STATUS_ENABLED   (1u << 0)
#define SCR1_USB_STATUS_CONFIGURED (1u << 1)
#define SCR1_USB_STATUS_RX_READY  (1u << 3)
#define SCR1_USB_STATUS_TX_FULL   (1u << 4)
#define SCR1_USB_STATUS_TX_EMPTY  (1u << 5)
#define SCR1_USB_STATUS_RESPONSE  (1u << 6)

#define SCR1_USB_IRQ_RX_DATA      (1u << 0)
#define SCR1_USB_IRQ_TX_EMPTY     (1u << 1)
#define SCR1_USB_IRQ_RESET        (1u << 2)
#define SCR1_USB_IRQ_CONFIGURED   (1u << 3)
#define SCR1_USB_IRQ_SETUP        (1u << 4)

static inline void scr1_usb_enable(void)
{
    SCR1_USB_CTRL = SCR1_USB_CTRL_ENABLE;
}

static inline int scr1_usb_try_putc(uint8_t value)
{
    if (SCR1_USB_STATUS & SCR1_USB_STATUS_TX_FULL)
        return 0;
    SCR1_USB_TX_DATA = value;
    return 1;
}

static inline int scr1_usb_try_getc(uint8_t *value)
{
    if (!(SCR1_USB_STATUS & SCR1_USB_STATUS_RX_READY))
        return 0;
    *value = (uint8_t)SCR1_USB_RX_DATA;
    return 1;
}

#endif
