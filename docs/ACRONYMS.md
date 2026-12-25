# RA8D2 Acronym Glossary

Glossary of the chip-, board-, and Cortex-M85-specific acronyms used in
this codebase. Each entry gives a one-line expansion and the HAL driver
under `libs/hal/ra8_hal/src/` that implements the peripheral (when
applicable). Entries are grouped by category for browsing.

Acronym scope: only acronyms that actually appear in
`libs/hal/ra8_hal/src/regs/`, `libs/hal/ra8_hal/src/`, or `examples/` source. Where an
acronym means different things in different vendors' docs, the
expansion below is the one Renesas uses in HUM R01UH1065EJ.

## 1. Clocks, power, reset

| Acronym | Expansion | HAL driver |
|---------|-----------|------------|
| CGC   | Clock Generation Circuit                                | `internal/cgc.zig`, `cgc.zig` |
| CAC   | Clock-frequency Accuracy-measurement Circuit            | `cac.zig`   |
| LPM   | Low Power Mode controller                               | `lpm.zig` |
| LVD   | Low-Voltage Detection                                   | `internal/lvd.zig` |
| MSTP  | Module-Stop control (clock-gating)                      | `libs/hal/ra8_hal/src/internal/mstp.zig` |
| OFS   | Option-Function Select (boot configuration words)       | `ofs_words.zig` |
| PWR   | Power-management glue                                   | `pwr.zig`   |
| RESET | Reset controller (RSTSR1/2 + cold/warm flags)           | `reset.zig` |
| SYSC  | SYSTEM Controller (R_SYSTEM register block)             | (used by `pwr.zig`, `reset.zig`, `vreg.zig`, `lpm.zig`) |
| VBATT | Battery-backup domain (VBATT pin / VBTBKR registers)    | `internal/bkup.zig` |
| VREG  | Internal voltage regulator                              | `vreg.zig` |
| BKUP  | Battery-backup function (alias for VBATT block)         | `internal/bkup.zig` |

## 2. IO and pin-mux

| Acronym | Expansion | HAL driver |
|---------|-----------|------------|
| GPIO  | General-Purpose Input / Output                            | `gpio.zig`, `gpio_pins.zig` |
| PORT  | Parallel I/O port (PORT0..PORT14 register banks)          | `gpio.zig`, `gpio_pins.zig` |
| PFS   | Pin Function Select (per-pin alternate-function register) | `gpio.zig`, `gpio_pins.zig` |
| PSEL  | Pin Select (PFS bitfield choosing the alternate function) | `gpio.zig`, `gpio_pins.zig` |
| PMR   | Port Mode Register (digital vs peripheral)                | `gpio.zig`, `gpio_pins.zig` |
| PDR   | Port Direction Register                                   | `gpio.zig`, `gpio_pins.zig` |
| PODR  | Port Output Data Register                                 | `gpio.zig`, `gpio_pins.zig` |
| PIDR  | Port Input Data Register                                  | `gpio.zig`, `gpio_pins.zig` |
| PWPR  | Pin Write-Protect Register (PFS unlock)                   | `gpio.zig`, `gpio_pins.zig` |
| PWPRS | Secure Pin Write-Protect Register                         | `gpio.zig`, `gpio_pins.zig` |
| PMISC | Pin Miscellaneous (contains PWPR/PWPRS)                   | `gpio.zig`, `gpio_pins.zig` |
| MPC   | Multi-function Pin Controller                             | `internal/mpc.zig` |
| ELC   | Event Link Controller (peripheral-to-peripheral events)   | `elc.zig` |
| ICU   | Interrupt Controller Unit                                 | `internal/icu.zig` |
| ISR   | Interrupt Service Routine (HAL ISR-table glue)            | `isr.zig` |
| IRQ   | Interrupt Request line (NVIC vector entry)                | `internal/icu.zig` |
| WUPEN | Wake-Up Enable register                                   | `lpm.zig` |

## 3. Communication

| Acronym | Expansion | HAL driver |
|---------|-----------|------------|
| SCI   | Serial Communications Interface (UART/I2C/SPI super-mode) | `internal/sci.zig`, `sci.zig` |
| UART  | Universal Asynchronous Receiver/Transmitter               | `internal/sci.zig`, `sci.zig` |
| SPI   | Serial Peripheral Interface (controller/peripheral)       | `spi_b_*.zig` |
| IIC_B | I2C bus controller, version B (RIIC)                     | `i2c_xfer.zig`, `i2c_target.zig` |
| I3C   | Improved Inter-Integrated Circuit (MIPI I3C)              | `i3c_*.zig` |
| SMBUS | System Management Bus (I2C-compatible)                    | `internal/smbus.zig`, `smbus.zig` |
| CANFD | Controller Area Network with Flexible Data-rate           | `canfd_*.zig` |
| CNECC | CAN Message-RAM ECC controller                            | `cnecc.zig` |
| USB FS| USB Full-Speed (12 Mbps)                                  | `internal/usb_*.zig`, `usb_*.zig` |
| USB HS| USB High-Speed (480 Mbps)                                 | `internal/usb_*.zig`, `usb_*.zig` |
| CDC   | USB Communications Device Class (virtual COM)             | `usb_cdc.zig`, `usb_hcdc.zig`, `usb_hcdc_ecm.zig` |
| HID   | USB Human Interface Device                                | `usb_phid.zig`, `usb_hhid.zig` |
| MSC   | USB Mass Storage Class                                    | `usb_pmsc.zig`, `usb_hmsc.zig` |
| HHUB  | USB Host Hub class driver                                 | `usb_hhub.zig` |
| PVND  | USB Peripheral Vendor-class                               | `usb_pvnd.zig` |
| PAUD/HAUD | USB Peripheral / Host Audio class                     | `internal/usb_paud.zig`, `usb_haud.zig` |
| PPRN  | USB Peripheral Printer class                              | `usb_pprn.zig`   |
| ETHA  | Ethernet adapter (gigabit MAC top-level)                  | `etha_*.zig`, `eth.zig` |
| RMAC  | Reduced Media Access Controller (per-port MAC)            | `rmac.zig`, `rmac_phy_drv.zig` |
| GWCA  | GateWay CPU Agent (Ethernet DMA gateway)                  | `eth_gwca_*.zig` |
| MFWD  | MAC ForWarDing engine                                     | `eth_mfwd.zig`|
| ESWM  | Ethernet SWitch Management                                | `internal/layer3_switch.zig` |
| GPTP  | Generic Precision Time Protocol timer (HUM Ch 35; a timer, not a 1588 message engine) | `eth_gptp.zig`   |
| TSN   | Time-Sensitive Networking                                 | `internal/tsn.zig` |
| PHY   | Physical-layer transceiver (Ethernet PHY)                 | `internal/ether_phy.zig`, `internal/rmac_phy_drv.zig` |
| BLE   | Bluetooth Low Energy (HCI transport seam; controller on the ESP32-C6 companion) | `ble.zig`, `libs/net/ra8_ble_host/` |
| IPC   | Inter-Processor Communication (M85 <-> M33 mailbox)       | `internal/ipc.zig`, `ipc.zig` |

## 4. Crypto and secure-storage

| Acronym | Expansion | HAL driver |
|---------|-----------|------------|
| RSIP  | Renesas Secure IP (HW crypto + key vault, RSIP-E50D)     | `rsip.zig`, `rsip_protected.zig`, `rsip_key_injection.zig` |
| DOTF  | Decryption-On-The-Fly (XIP-decrypt for xSPI)             | `dotf_*.zig` |
| CRC   | Cyclic-Redundancy-Check engine                           | `internal/crc.zig` |
| DOC   | Data Operation Circuit (compare/add for tamper checks)   | `internal/doc.zig` |
| MMPU  | Bus-initiator Memory Protection Unit                     | (HAL init only) |
| CPSCU | Security Control Unit (per-peripheral S/NS attribution)   | `lvd_events.zig`, `internal/sram.zig` |
| BBFSAR| Battery-Backup Full Security Attribute Register          | `internal/bkup.zig` |

## 5. Display, video, graphics

| Acronym | Expansion | HAL driver |
|---------|-----------|------------|
| GLCDC   | Graphics LCD Controller (parallel-RGB output)           | `internal/glcdc.zig`, `glcdc.zig` |
| DRW     | 2D DRaWing engine (DAVE-2D core)                        | `internal/drw.zig`, `drw.zig` |
| MIPI DSI| MIPI Display Serial Interface                           | `mipi_dsi_*.zig` |
| MIPI CSI| MIPI Camera Serial Interface                            | `mipi_csi_*.zig` |
| MIPI PHY| Shared MIPI D-PHY                                       | `mipi_phy.zig` |
| CEU     | Capture Engine Unit (parallel-camera input)             | `internal/ceu.zig`, `ceu.zig` |
| VIN     | Video INput module                                      | `internal/vin.zig`, `vin.zig` |
| JPEG_SW | Software JPEG codec (no JPEG HW IP on RA8D2)            | `libs/codecs/fw_jpeg/src/fw_jpeg.zig` |
| EPAPER  | E-Paper / EPD framebuffer driver                        | `internal/epaper.zig`, `epaper.zig` |
| TCON    | Timing CONtroller (GLCDC TCON0..3 outputs)              | `internal/glcdc.zig`, `glcdc.zig` |

## 6. Audio

| Acronym | Expansion | HAL driver |
|---------|-----------|------------|
| SSIE  | Serial Sound Interface Enhanced (I2S/TDM)                 | `internal/ssie.zig`, `ssie.zig` |
| PDM   | Pulse-Density Modulation microphone interface             | `internal/pdm.zig` |
| DAI   | Digital Audio Interface (CODEC-side I2S signals)          | (used in board pin-mux) |

## 7. Analog

| Acronym | Expansion | HAL driver |
|---------|-----------|------------|
| ADC_B | Analog-to-Digital Converter, version B                    | `internal/adc.zig`, `adc.zig` |
| DAC_B | Digital-to-Analog Converter, version B                    | `dac_b.zig`   |
| ACMPHS| High-Speed Analog Comparator                              | `internal/acmphs.zig` |

## 8. Timers, motor / power

| Acronym | Expansion | HAL driver |
|---------|-----------|------------|
| GPT   | General PWM Timer (32-bit, motor / general-purpose)       | `internal/gpt.zig`, `gpt.zig` |
| GTIOC | GPT IO Channel pin (GTIOCnA/B output)                     | `internal/gpt.zig` |
| AGT   | Asynchronous General-purpose Timer (16-bit)               | `agt.zig` |
| ULPT  | Ultra-Low-Power Timer                                     | `internal/ulpt.zig` |
| POEG  | Port Output Enable for GPT (motor-fault shut-off)         | `internal/poeg.zig` |
| PDG   | Phase Delay Generator (multi-channel motor sync)          | `pdg.zig` |
| WDT   | Watchdog Timer                                            | `wdt_*.zig` |
| IWDT  | Independent Watchdog Timer                                | `internal/iwdt.zig` |
| RTC   | Real-Time Clock                                           | `rtc_*.zig` |

## 9. Memory / storage

| Acronym | Expansion | HAL driver |
|---------|-----------|------------|
| MRAM  | Magnetoresistive RAM (1 MiB on-chip, code memory)         | `internal/flash.zig`, `flash.zig` |
| MRMS  | MRAM Module Sequencer (MRAM controller)                   | `internal/flash.zig`, `flash.zig` |
| SRAM  | Static RAM (1664 KiB on-chip, ECC-protected)              | `internal/sram.zig` |
| ECC   | Error-Correcting Code (SRAM/MRAM single-bit correction)   | `internal/sram.zig`, `cnecc.zig` |
| DTCM  | Data Tightly-Coupled Memory                               | (linker only) |
| ITCM  | Instruction Tightly-Coupled Memory                        | (linker only) |
| TCM   | Tightly-Coupled Memory (umbrella for ITCM + DTCM)         | (linker only) |
| SDRAM | Synchronous Dynamic RAM (external, 64 MiB on EK)          | `internal/sdramc.zig` |
| SDRAMC| SDRAM Controller                                          | `internal/sdramc.zig` |
| OSPI  | Octo-SPI (Renesas register block name)                    | `xspi_*.zig` |
| XSPI  | eXpanded SPI (xSPI = HUM term for the OSPI controller)    | `xspi_*.zig` |
| XIP   | eXecute-In-Place (memory-mapped read of external flash)   | `xspi_*.zig` |
| FLASH | Generic flash controller surface                          | `internal/flash.zig`, `flash.zig` |
| SDHI  | SD Host Interface                                         | `sdhi.zig`, `sdcard.zig` |
| DMA   | Direct Memory Access (top-level umbrella)                 | `dma.zig` |
| DMAC  | Direct Memory Access Controller                           | `dmac.zig` |
| DTC   | Data Transfer Controller (lighter-weight than DMAC)       | `dtc.zig`   |
| DOTF  | Decryption-On-The-Fly (covered under crypto above)        | `dotf_*.zig` |

## 10. Debug, test, NVIC / core

| Acronym | Expansion | HAL driver |
|---------|-----------|------------|
| BSCAN | Boundary Scan controller                                  | `bscan.zig`|
| HW ERR| Hardware-Error reporter                                   | `libs/core/fw_core/src/error_handler.zig` |
| MMIO  | Memory-Mapped I/O (generic term, not a Renesas IP)        | -- |
| NVIC  | Nested Vectored Interrupt Controller (Cortex-M core)      | (used by `internal/icu.zig`) |
| SCB   | System Control Block (Cortex-M core)                      | (used by HAL fault handlers) |
| MPU   | Memory Protection Unit (core MPU at `0xE000ED90`)         | (HAL init) |
| MMPU  | Bus-initiator MPU (chip-level, distinct from core MPU)    | (HAL init) |
| FPU   | Floating-Point Unit (Cortex-M85 single+double precision)  | (toolchain flags) |
| MVE   | M-profile Vector Extension (a.k.a. Helium)                | (toolchain flags) |
| Helium| ARM marketing name for MVE                                | (toolchain flags) |
| SAU   | Security Attribution Unit (TrustZone partitioning)        | `libs/hal/ra8_hal/src/boot/trustzone_init.zig` (or per-app `trustzone_init.zig`) |
| NSC   | Non-Secure Callable (TrustZone veneers)                   | `libs/security/ra8_nsc/` |

## 11. Touch and sensors

| Acronym | Expansion | HAL driver |
|---------|-----------|------------|
| TOUCH | Capacitive-touch driver (GT911 panel, parallel TFT)       | `touch.zig` |

## 12. Vendor / family acronyms

| Acronym | Expansion |
|---------|-----------|
| RA      | Renesas Advanced (32-bit Arm-based MCU family) |
| RA8D2   | RA8 family, "D" = Display-class, group 2 |
| FSP     | Flexible Software Package (Renesas reference SDK; not in this tree) |
| HUM     | Hardware User's Manual (R01UH1065EJ) |
| EK      | Evaluation Kit (EK-RA8D2 v1 board) |
| OB      | On-Board (J-Link OB on the EK) |
| Pmod    | Digilent Peripheral Module connector |
| TFT     | Thin-Film-Transistor LCD panel |
