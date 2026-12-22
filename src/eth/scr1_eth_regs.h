#ifndef SCR1_ETH_REGS_H
#define SCR1_ETH_REGS_H

#define SCR1_ETH_BASE            0x40003000u

#define ETH_REG_CTRL             0x00u
#define ETH_REG_STATUS           0x04u
#define ETH_REG_IRQ_STATUS       0x08u
#define ETH_REG_IRQ_ENABLE       0x0Cu
#define ETH_REG_TX_DATA          0x30u
#define ETH_REG_RX_DATA          0x38u
#define ETH_REG_VERSION          0x44u

#define ETH_CTRL_ENABLE          (1u << 0)
#define ETH_CTRL_SOFT_RESET      (1u << 1)

#define ETH_STATUS_ENABLE        (1u << 0)
#define ETH_STATUS_RX_VALID      (1u << 1)
#define ETH_STATUS_TX_READY      (1u << 2)
#define ETH_STATUS_RX_LAST       (1u << 3)

#define ETH_IRQ_RX_READY         (1u << 0)
#define ETH_IRQ_TX_DONE          (1u << 1)
#define ETH_IRQ_TX_ERR           (1u << 2)

#define ETH_DATA_MASK            0x000000FFu
#define ETH_DATA_TLAST           (1u << 8)
#define ETH_RX_TUSER_ERR         (1u << 9)

#endif