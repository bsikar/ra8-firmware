/**
 * @file ra8_adc_b_regs.h
 * @brief ADC16H (16-bit SAR) register layout for the Renesas RA8D2 / RA8P1
 * @ingroup grp_hal_analog
 *
 * @par Tag
 * [Ring 3 / HAL] {World: NS}
 *
 * @details
 * The RA8 ADC_B block is the ADC16H: a 16-bit SAR converter with two
 * independent units (ADC0/ADC1) sharing one 0x2224-byte register
 * window at 0x40338000. Conversion precision (10/12/14/16-bit) is a
 * per-channel ADDOPCRCn.ADPRC data-format selection, not a unit-wide
 * mode. The register window is byte-identical on the RA8D2 and RA8P1;
 * the 16-bit range is the headline RA8P1 capability. The layout was
 * re-derived against FSP
 * ``R_ADC_B0_Type`` in
 * ``ra/fsp/src/bsp/cmsis/Device/RENESAS/Include/R7KA8D2KF_core0.h``
 * lines 20460-24938. The pre-RA8 ``ADCSR / ADANSA / ADCER / ADDRn``
 * layout does not exist on this part; the previous version of this
 * header carried an invented bit map (CVEN, RESSEL, ADTRGMD,
 * ADSCANMD, ADBUSY) that does not match silicon. All such fields
 * have been removed.
 *
 * Register subset modelled by this header (the ones the driver
 * actually touches):
 *
 *   | Offset | Name        | Width | Purpose                              |
 *   |-------:|-------------|------:|--------------------------------------|
 *   | 0x0000 | ADCLKENR    |  32   | ADCLK enable (CLKEN[0])              |
 *   | 0x0004 | ADCLKSR     |  32   | ADCLK status (CLKSR[0], RO)          |
 *   | 0x0008 | ADCLKCR     |  32   | ADCLK source / divider               |
 *   | 0x000C | ADSYCR      |  32   | Synchronous-op control               |
 *   | 0x0020 | ADERINTCR   |  32   | Conversion-error IE                  |
 *   | 0x0040 | ADMDR       |  32   | Per-unit mode (ADMD0[3:0],ADMD1[11:8]) |
 *   | 0x0048 | ADSGER      |  32   | Scan-group enable (SGREn[8:0])       |
 *   | 0x005C | ADINTCR     |  32   | Per-group scan-end IE                |
 *   | 0x0400 | ADCMPENR    |  32   | Compare-match enable (CMPENn[7:0])   |
 *   | 0x0404 | ADCMPINTCR  |  32   | Compare-match IE (CMPIEn[3:0])       |
 *   | 0x0448 | ADCMPMDR0   |  32   | CMPMD0..3 mode select (2b each)      |
 *   | 0x044C | ADCMPMDR1   |  32   | CMPMD4..7 mode select (2b each)      |
 *   | 0x0458 | ADCMPTBR[8] |  32   | (low,high) compare table, stride 4   |
 *   | 0x0600 | ADCHCR[24]  |  32   | Per-channel config (stride 0x10)     |
 *   | 0x0608 | ADDOPCRB[24]|  32   | Per-channel AVEMD/CMPTBLEm (stride 0x10)|
 *   | 0x0C08 | ADTRGENR    |  32   | Trigger enable (STTRGENn[8:0])       |
 *   | 0x0C10 | ADSYSTR     |  32   | Synchronous SW start (ADSYSTn[8:0])  |
 *   | 0x0C20 | ADSTR[9]    |  32   | Per-group SW start (ADST[0])         |
 *   | 0x0C60 | ADSTOPR     |  32   | Force stop (ADSTOP0[0],ADSTOP1[8])   |
 *   | 0x0C80 | ADSR        |  32   | Status (ADACT0[0], ADACT1[1], RO)    |
 *   | 0x2000 | ADDR[23]    |  32   | Conversion result (DATA[15:0],ERR[31])|
 *
 * The full FSP struct exposes ~200 registers (FIFO, calibration,
 * compare, user gain/offset tables, sample-and-hold, etc.). They
 * land here as new consumers ask for them.
 *
 * On the host unit-test build the FW build maps these MMIO offsets
 * onto an anonymous ``ra8_fake_mmap`` window so the same accessors
 * work in tests as on silicon.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#pragma once

#ifdef __cplusplus
extern "C" {
#endif

#include <stdint.h>

#include "ra8_attributes.h"

/**
 * @enum ra8_adc_b_addr_t
 * @brief Memory-mapped base address of the ADC_B register window.
 */
typedef enum : uintptr_t {
  k_ra8_adc_b_base_addr = 0x40338000UL, /**< FSP R_ADC_B0_BASE. */
} ra8_adc_b_addr_t;

/**
 * @enum ra8_adc_b_limits_t
 * @brief Channel counts, register strides, and array sizes.
 *
 * @details
 * The widest value is 0x10 (ADCHCR stride) so a uint8_t backing
 * suffices. Loop variables driven by these limits should also be
 * uint8_t to satisfy clang-tidy's bugprone-too-small-loop-variable.
 */
typedef enum : uint8_t {
  k_ra8_adc_b_unit_count     = 2U,    /**< Two independent ADC units (ADC0/ADC1).      */
  k_ra8_adc_b_max_channels   = 24U,   /**< ADCHCR0..23 virtual-channel config slots.   */
  k_ra8_adc_b_result_regs    = 23U,   /**< ADDR[0..22] result slots.                   */
  k_ra8_adc_b_scan_groups    = 9U,    /**< ADSGER / ADTRGENR / ADSYSTR width [8:0].    */
  k_ra8_adc_b_cmp_tables     = 8U,    /**< ADCMPTBR0..7 / CMPMD0..7 / CMPENn[7:0].     */
  k_ra8_adc_b_adchcr_stride  = 0x10U, /**< ADCHCRn occupies 16 bytes per slot.         */
  k_ra8_adc_b_addr_stride    = 0x4U,  /**< ADDR[n] is 4 bytes per slot.                */
  k_ra8_adc_b_adstr_stride   = 0x4U,  /**< ADSTR[n] is 4 bytes per slot.               */
  k_ra8_adc_b_cmptbr_stride  = 0x4U,  /**< ADCMPTBRn is 4 bytes per slot.              */
  k_ra8_adc_b_adsgdcr_stride = 0x4U,  /**< ADSGDCRn is 4 bytes per slot.               */
  k_ra8_adc_b_adexdr_stride  = 0x4U,  /**< ADEXDRn is 4 bytes per slot.                */
  k_ra8_adc_b_ext_data_regs  = 23U,   /**< ADEXDR[0..22] extended-analog result slots. */
} ra8_adc_b_limits_t;

/**
 * @enum ra8_adc_b_off_t
 * @brief Register offsets inside the ADC_B block (subset modelled).
 *
 * @details
 * Offsets follow FSP ``R_ADC_B0_Type``. The full struct is 0x2224
 * bytes; only the registers exercised by the driver are listed.
 */
typedef enum : uint16_t {
  k_ra8_adc_b_off_adclkenr     = 0x0000U, /**< ADCLK Enable.                           */
  k_ra8_adc_b_off_adclksr      = 0x0004U, /**< ADCLK Status (RO).                      */
  k_ra8_adc_b_off_adclkcr      = 0x0008U, /**< ADCLK Control.                          */
  k_ra8_adc_b_off_adsycr       = 0x000CU, /**< Synchronous Operation Control.          */
  k_ra8_adc_b_off_aderintcr    = 0x0020U, /**< Conversion Error IE.                    */
  k_ra8_adc_b_off_admdr        = 0x0040U, /**< Per-unit Mode Selection.                */
  k_ra8_adc_b_off_adsger       = 0x0048U, /**< Scan-Group Enable.                      */
  k_ra8_adc_b_off_adsgcr0      = 0x004CU, /**< Scan-Group 0..3 Unit Select.            */
  k_ra8_adc_b_off_adsgcr1      = 0x0050U, /**< Scan-Group 4..7 Unit Select.            */
  k_ra8_adc_b_off_adsgcr2      = 0x0054U, /**< Scan-Group 8 Unit Select.               */
  k_ra8_adc_b_off_adintcr      = 0x005CU, /**< Per-group Scan-End IE.                  */
  k_ra8_adc_b_off_adsgdcr0     = 0x0200U, /**< ADSGDCR[0] scan-group self-diag.        */
  k_ra8_adc_b_off_adsstr0      = 0x0240U, /**< Sampling State Table 0 (SST0 / SST1).   */
  k_ra8_adc_b_off_adcnvstr     = 0x0260U, /**< Successive Approximation State Control. */
  k_ra8_adc_b_off_adcalstcr    = 0x0264U, /**< Self-Calibration State Control.         */
  k_ra8_adc_b_off_adrefcr      = 0x0320U, /**< Internal Reference Voltage Monitor En.  */
  k_ra8_adc_b_off_adcmpenr     = 0x0400U, /**< Compare-Match Enable (CMPENn[7:0]).     */
  k_ra8_adc_b_off_adcmpintcr   = 0x0404U, /**< Compare-Match Interrupt Enable.         */
  k_ra8_adc_b_off_adcmpmdr0    = 0x0448U, /**< Compare-Match Mode CMPMD0..3.           */
  k_ra8_adc_b_off_adcmpmdr1    = 0x044CU, /**< Compare-Match Mode CMPMD4..7.           */
  k_ra8_adc_b_off_adcmptbr0    = 0x0458U, /**< ADCMPTBR[0] (low/high pair).            */
  k_ra8_adc_b_off_adchcr0      = 0x0600U, /**< ADCHCR[0] -- per-channel config.        */
  k_ra8_adc_b_off_addopcrb0    = 0x0608U, /**< ADDOPCRB[0] -- AVEMD/ADC/CMPTBLEm.      */
  k_ra8_adc_b_off_addopcrc0    = 0x060CU, /**< ADDOPCRC[0] -- ADPRC/SIGNSEL.           */
  k_ra8_adc_b_off_adcalstr     = 0x0C00U, /**< Self-Calibration Start (WO).            */
  k_ra8_adc_b_off_adtrgenr     = 0x0C08U, /**< Trigger Enable per group.               */
  k_ra8_adc_b_off_adsystr      = 0x0C10U, /**< Synchronous SW Start.                   */
  k_ra8_adc_b_off_adstr0       = 0x0C20U, /**< ADSTR[0] per-group SW start.            */
  k_ra8_adc_b_off_adstopr      = 0x0C60U, /**< Force Stop.                             */
  k_ra8_adc_b_off_adsr         = 0x0C80U, /**< Conversion Status (RO).                 */
  k_ra8_adc_b_off_aderscr      = 0x0C8CU, /**< Conversion Error Status Clear (WO).     */
  k_ra8_adc_b_off_adcalendsr   = 0x0C98U, /**< Self-Calibration End Status (RO).       */
  k_ra8_adc_b_off_adcalendscr  = 0x0C9CU, /**< Self-Calibration End Status Clear (WO). */
  k_ra8_adc_b_off_adscanendsr  = 0x0D50U, /**< Scan End Status (RO).                   */
  k_ra8_adc_b_off_adscanendscr = 0x0D54U, /**< Scan End Status Clear (WO).             */
  k_ra8_adc_b_off_addr0        = 0x2000U, /**< ADDR[0] -- conversion results.          */
  k_ra8_adc_b_off_adexdr0      = 0x2180U, /**< ADEXDR[0] -- extended-analog result.    */
} ra8_adc_b_off_t;

/**
 * @enum ra8_adclkenr_bit_t
 * @brief ADCLKENR bit positions.
 */
typedef enum : uint8_t {
  k_ra8_adclkenr_bit_clken = 0U, /**< ADCLK enable. */
} ra8_adclkenr_bit_t;

/**
 * @enum ra8_adclkenr_mask_t
 * @brief ADCLKENR bit masks.
 */
typedef enum : uint32_t {
  k_ra8_adclkenr_mask_clken = 0x00000001UL, /**< RA8 adclkenr mask clken. */
} ra8_adclkenr_mask_t;

/**
 * @enum ra8_adclksr_mask_t
 * @brief ADCLKSR bit masks (RO clock-running flag).
 */
typedef enum : uint32_t {
  k_ra8_adclksr_mask_clksr = 0x00000001UL, /**< RA8 adclksr mask clksr. */
} ra8_adclksr_mask_t;

/**
 * @enum ra8_adclkcr_t
 * @brief ADCLKCR clock-source and divider encodings (HUM Ch 53.2.1.3 p 3318).
 *
 * @details
 * ADCLK must operate within 25..60 MHz with PCLKA >= ADCLK (HUM Table 53.1
 * p 3308, Table 69.99 p 4214). With the EK-RA8D2 125 MHz PCLKA tree,
 * CLKSEL = 10b (PCLKA) and DIVR = 010b (/3) produce 41.67 MHz without
 * needing a separate CGC ADCCLK switch.
 */
typedef enum : uint32_t {
  k_ra8_adclkcr_clksel_adcclk = 0x00000000UL, /**< CLKSEL=00b: ADCCLK.             */
  k_ra8_adclkcr_clksel_gptclk = 0x00000001UL, /**< CLKSEL=01b: GPTCLK.             */
  k_ra8_adclkcr_clksel_pclka  = 0x00000002UL, /**< CLKSEL=10b: PCLKA.              */
  k_ra8_adclkcr_divr_div1     = 0x00000000UL, /**< DIVR=000b: 1/1.                 */
  k_ra8_adclkcr_divr_div2     = 0x00010000UL, /**< DIVR=001b: 1/2.                 */
  k_ra8_adclkcr_divr_div3     = 0x00020000UL, /**< DIVR=010b: 1/3.                 */
  k_ra8_adclkcr_pclka_div3    = 0x00020002UL, /**< PCLKA / 3 (41.67 MHz @ 125MHz). */
} ra8_adclkcr_t;

/**
 * @enum ra8_admdr_bit_t
 * @brief ADMDR bit positions (per-unit mode).
 *
 * @details
 * ADMDR holds two 4-bit per-unit "mode" fields: ADMD0[3:0] for
 * ADC0 and ADMD1[11:8] for ADC1. The encoding is silicon-defined
 * by the HUM and selects between single-scan, continuous-scan,
 * oversampling, and hybrid modes.
 */
typedef enum : uint8_t {
  k_ra8_admdr_bit_admd0 = 0U, /**< ADC0 mode select [3:0].  */
  k_ra8_admdr_bit_admd1 = 8U, /**< ADC1 mode select [11:8]. */
} ra8_admdr_bit_t;

/**
 * @enum ra8_admdr_mask_t
 * @brief ADMDR bit masks.
 */
typedef enum : uint32_t {
  k_ra8_admdr_mask_admd0 = 0x0000000FUL, /**< ADMD0 [3:0].  */
  k_ra8_admdr_mask_admd1 = 0x00000F00UL, /**< ADMD1 [11:8]. */
} ra8_admdr_mask_t;

/**
 * @enum ra8_admdr_mode_t
 * @brief ADMDR per-unit mode codes (HUM Ch 53.2.1.10 p 3322).
 *
 * @details
 * SAR Single scan mode is 0x0 and SAR Continuous scan mode is 0x1
 * (0x2 is setting prohibited in HUM Ch 53.2.1.10 p 3322).
 */
typedef enum : uint8_t {
  k_ra8_admdr_mode_single_scan = 0x0U, /**< SAR mode - Single scan mode.     */
  k_ra8_admdr_mode_continuous  = 0x1U, /**< SAR mode - Continuous scan mode. */
} ra8_admdr_mode_t;

/**
 * @enum ra8_adchcr_bit_t
 * @brief ADCHCRn bit positions (per virtual-channel config).
 *
 * @details
 * Each ADCHCRn (one per virtual channel 0..23) selects:
 *   - SGSEL[4:0]    scan-group membership (1-based: 0=none, 1..9=group 0..8)
 *   - CNVCS[14:8]   physical analog channel number
 *   - AINMD[15]     differential vs single-ended
 *   - SSTSEL[19:16] sampling-state-table selection
 */
typedef enum : uint8_t {
  k_ra8_adchcr_bit_sgsel  = 0U,  /**< Scan group selection (1-based).  */
  k_ra8_adchcr_bit_cnvcs  = 8U,  /**< Physical channel selection.      */
  k_ra8_adchcr_bit_ainmd  = 15U, /**< Analog input mode (single/diff). */
  k_ra8_adchcr_bit_sstsel = 16U, /**< Sampling-state table selection.  */
} ra8_adchcr_bit_t;

/**
 * @enum ra8_adchcr_sgsel_t
 * @brief ADCHCRn.SGSEL[4:0] encoding constants (HUM Ch 53.2.3.1 p 3335).
 *
 * @details
 * SGSEL = 0x00 excludes the virtual channel from all scan groups;
 * SGSEL = 0x01..0x09 selects scan groups 0..8 (group + 1).
 */
typedef enum : uint8_t {
  k_ra8_adchcr_sgsel_none = 0U, /**< Not assigned to any scan group. */
  k_ra8_adchcr_sgsel_base = 1U, /**< Offset added to 0-based group.  */
} ra8_adchcr_sgsel_t;

/**
 * @enum ra8_adchcr_mask_t
 * @brief ADCHCRn bit masks.
 */
typedef enum : uint32_t {
  k_ra8_adchcr_mask_sgsel  = 0x0000001FUL, /**< [4:0]   */
  k_ra8_adchcr_mask_cnvcs  = 0x00007F00UL, /**< [14:8]  */
  k_ra8_adchcr_mask_ainmd  = 0x00008000UL, /**< [15]    */
  k_ra8_adchcr_mask_sstsel = 0x000F0000UL, /**< [19:16] */
} ra8_adchcr_mask_t;

/**
 * @enum ra8_adchcr_ainmd_t
 * @brief ADCHCRn.AINMD analog-input-mode codes (HUM Ch 53.2.3.1 p 3336).
 *
 * @details
 * Selects single-ended vs differential conversion for the virtual
 * channel. The self-diagnosis channel (CNVCS = 0x60 / 0x61) MUST use
 * differential input (HUM Ch 53.2.3.1 p 3336 Note 1, p 3335).
 */
typedef enum : uint8_t {
  k_ra8_adchcr_ainmd_single_ended = 0U, /**< Single-ended input. */
  k_ra8_adchcr_ainmd_differential = 1U, /**< Differential input. */
} ra8_adchcr_ainmd_t;

/**
 * @enum ra8_adc_b_ext_chan_t
 * @brief CNVCS[6:0] codes for the internal / extended-analog channels.
 *
 * @details
 * HUM Ch 53.2.3.1 "ADCHCRn" Table p 3335: in addition to the external
 * pins (AN000..AN022 == CNVCS 0x00..0x16) the converter can sample a
 * set of on-chip "extended analog" sources. Their conversion results
 * are read back from the matching ADEXDRn register (n = CNVCS - 0x60),
 * NOT from the ordinary ADDR[n] result register (HUM Ch 53.2.13.2
 * p 3391).
 *
 * @see ra8_adc_b_adexdr_index_for_chan
 */
typedef enum : uint8_t {
  k_ra8_adc_b_chan_selfdiag_adc0 = 0x60U, /**< Self-diagnosis A/D unit 0.  */
  k_ra8_adc_b_chan_selfdiag_adc1 = 0x61U, /**< Self-diagnosis A/D unit 1.  */
  k_ra8_adc_b_chan_temperature   = 0x64U, /**< On-chip temperature sensor. */
  k_ra8_adc_b_chan_int_ref_volt  = 0x65U, /**< Internal reference voltage. */
  k_ra8_adc_b_chan_vbatt_div6    = 0x66U, /**< VBATT 1/6 voltage monitor.  */
  k_ra8_adc_b_chan_dac0          = 0x68U, /**< D/A converter channel 0.    */
  k_ra8_adc_b_chan_dac1          = 0x69U, /**< D/A converter channel 1.    */
} ra8_adc_b_ext_chan_t;

/**
 * @enum ra8_adc_b_ext_chan_base_t
 * @brief CNVCS base of the extended-analog block (ADEXDR index origin).
 */
typedef enum : uint8_t {
  k_ra8_adc_b_ext_chan_base = 0x60U, /**< ADEXDR index n = CNVCS - this. */
} ra8_adc_b_ext_chan_base_t;

/**
 * @enum ra8_adsgdcr_bit_t
 * @brief ADSGDCRn bit positions (HUM Ch 53.2.4.1 p 3340).
 */
typedef enum : uint8_t {
  k_ra8_adsgdcr_bit_diagval = 0U, /**< Self-diagnosis mode select [2:0]. */
} ra8_adsgdcr_bit_t;

/**
 * @enum ra8_adsgdcr_mask_t
 * @brief ADSGDCRn bit masks (HUM Ch 53.2.4.1 p 3340).
 */
typedef enum : uint32_t {
  k_ra8_adsgdcr_mask_diagval = 0x00000007UL, /**< DIAGVAL[2:0]. */
} ra8_adsgdcr_mask_t;

/**
 * @enum ra8_adsgdcr_diag_t
 * @brief ADSGDCRn.DIAGVAL[2:0] self-diagnosis mode codes.
 *
 * @details
 * HUM Ch 53.2.4.1 p 3340: 000b disables diagnosis on the scan group
 * (prohibited if a virtual channel selects the self-diagnosis channel),
 * 100b/101b/110b request self-diagnosis modes 1/2/3. The expected
 * conversion results are tabulated in HUM Table 53.19 p 3412.
 */
typedef enum : uint8_t {
  k_ra8_adsgdcr_diag_off   = 0x0U, /**< No self-diagnosis channel.          */
  k_ra8_adsgdcr_diag_mode1 = 0x4U, /**< Mode 1: zero differential (0x0000). */
  k_ra8_adsgdcr_diag_mode2 = 0x5U, /**< Mode 2: negative FS (0x8000).       */
  k_ra8_adsgdcr_diag_mode3 = 0x6U, /**< Mode 3: positive FS (0x7FFF).       */
} ra8_adsgdcr_diag_t;

/**
 * @enum ra8_addopcrc_bit_t
 * @brief ADDOPCRCn bit positions (HUM Ch 53.2.3.4 p 3339).
 */
typedef enum : uint8_t {
  k_ra8_addopcrc_bit_adprc   = 16U, /**< Data-format select [17:16].  */
  k_ra8_addopcrc_bit_signsel = 20U, /**< Signed/unsigned select [20]. */
} ra8_addopcrc_bit_t;

/**
 * @enum ra8_addopcrc_mask_t
 * @brief ADDOPCRCn bit masks (HUM Ch 53.2.3.4 p 3339).
 */
typedef enum : uint32_t {
  k_ra8_addopcrc_mask_adprc   = 0x00030000UL, /**< ADPRC[1:0]. */
  k_ra8_addopcrc_mask_signsel = 0x00100000UL, /**< SIGNSEL.    */
} ra8_addopcrc_mask_t;

/**
 * @enum ra8_addopcrc_adprc_t
 * @brief ADDOPCRCn.ADPRC[1:0] data-format codes (HUM Ch 53.2.3.4 p 3339).
 *
 * @details
 * Self-diagnosis REQUIRES the 16-bit data format (HUM Ch 53.3.11.3
 * p 3414 "Notes on data format during self-diagnosis").
 */
typedef enum : uint8_t {
  k_ra8_addopcrc_adprc_16bit = 0x0U, /**< 16-bit data. */
  k_ra8_addopcrc_adprc_14bit = 0x1U, /**< 14-bit data. */
  k_ra8_addopcrc_adprc_12bit = 0x2U, /**< 12-bit data. */
  k_ra8_addopcrc_adprc_10bit = 0x3U, /**< 10-bit data. */
} ra8_addopcrc_adprc_t;

/**
 * @enum ra8_addopcrc_signsel_t
 * @brief ADDOPCRCn.SIGNSEL data-sign codes (HUM Ch 53.2.3.4 p 3340).
 *
 * @details
 * Self-diagnosis REQUIRES the signed data format (SIGNSEL = 0) so the
 * mode-2 / mode-3 expected values (0x8000 / 0x7FFF) read back correctly
 * (HUM Ch 53.2.3.4 p 3340, Table 53.19 p 3412).
 */
typedef enum : uint8_t {
  k_ra8_addopcrc_signsel_signed   = 0U, /**< Signed data format.   */
  k_ra8_addopcrc_signsel_unsigned = 1U, /**< Unsigned data format. */
} ra8_addopcrc_signsel_t;

/**
 * @enum ra8_adexdr_bit_t
 * @brief ADEXDRn bit positions (HUM Ch 53.2.13.2 p 3391).
 */
typedef enum : uint8_t {
  k_ra8_adexdr_bit_diagsr = 24U, /**< Self-diagnosis status [26:24]. */
  k_ra8_adexdr_bit_err    = 31U, /**< A/D conversion error status.   */
} ra8_adexdr_bit_t;

/**
 * @enum ra8_adexdr_mask_t
 * @brief ADEXDRn field masks (HUM Ch 53.2.13.2 p 3391).
 */
typedef enum : uint32_t {
  k_ra8_adexdr_mask_data   = 0x0000FFFFUL, /**< DATA[15:0] conversion result. */
  k_ra8_adexdr_mask_diagsr = 0x07000000UL, /**< DIAGSR[2:0] diagnosis status. */
  k_ra8_adexdr_mask_err    = 0x80000000UL, /**< ERR conversion-error flag.    */
} ra8_adexdr_mask_t;

/**
 * @enum ra8_adsger_mask_t
 * @brief ADSGER scan-group-enable mask (SGREn[8:0]).
 */
typedef enum : uint32_t {
  k_ra8_adsger_mask_sgren = 0x000001FFUL, /**< RA8 adsger mask sgren. */
} ra8_adsger_mask_t;

/**
 * @enum ra8_adsystr_mask_t
 * @brief ADSYSTR synchronous SW start mask (ADSYSTn[8:0]).
 */
typedef enum : uint32_t {
  k_ra8_adsystr_mask_adsystn = 0x000001FFUL, /**< RA8 adsystr mask adsystn. */
} ra8_adsystr_mask_t;

/**
 * @enum ra8_adstr_mask_t
 * @brief ADSTR[n] per-group SW start mask (ADST[0]).
 */
typedef enum : uint32_t {
  k_ra8_adstr_mask_adst = 0x00000001UL, /**< RA8 adstr mask adst. */
} ra8_adstr_mask_t;

/**
 * @enum ra8_adsr_bit_t
 * @brief ADSR bit positions (busy / calibration flags, RO).
 */
typedef enum : uint8_t {
  k_ra8_adsr_bit_adact0  = 0U,  /**< ADC0 conversion in progress.  */
  k_ra8_adsr_bit_adact1  = 1U,  /**< ADC1 conversion in progress.  */
  k_ra8_adsr_bit_calact0 = 16U, /**< ADC0 calibration in progress. */
  k_ra8_adsr_bit_calact1 = 17U, /**< ADC1 calibration in progress. */
} ra8_adsr_bit_t;

/**
 * @enum ra8_adsr_mask_t
 * @brief ADSR bit masks.
 */
typedef enum : uint32_t {
  k_ra8_adsr_mask_adact0  = 0x00000001UL, /**< RA8 adsr mask adact0.  */
  k_ra8_adsr_mask_adact1  = 0x00000002UL, /**< RA8 adsr mask adact1.  */
  k_ra8_adsr_mask_adact   = 0x00000003UL, /**< Either unit busy.      */
  k_ra8_adsr_mask_calact0 = 0x00010000UL, /**< RA8 adsr mask calact0. */
  k_ra8_adsr_mask_calact1 = 0x00020000UL, /**< RA8 adsr mask calact1. */
} ra8_adsr_mask_t;

/**
 * @enum ra8_adstopr_mask_t
 * @brief ADSTOPR force-stop bit masks.
 */
typedef enum : uint32_t {
  k_ra8_adstopr_mask_adstop0 = 0x00000001UL, /**< [0] */
  k_ra8_adstopr_mask_adstop1 = 0x00000100UL, /**< [8] */
} ra8_adstopr_mask_t;

/**
 * @enum ra8_addr_mask_t
 * @brief ADDR[n] result-register field masks.
 */
typedef enum : uint32_t {
  k_ra8_addr_mask_data = 0x0000FFFFUL, /**< [15:0]  conversion data.       */
  k_ra8_addr_mask_err  = 0x80000000UL, /**< [31]    conversion error flag. */
} ra8_addr_mask_t;

/**
 * @enum ra8_adtrgenr_mask_t
 * @brief ADTRGENR per-group hardware-trigger enable mask (STTRGENn[8:0]).
 */
typedef enum : uint32_t {
  k_ra8_adtrgenr_mask_sttrgen = 0x000001FFUL, /**< RA8 adtrgenr mask sttrgen. */
} ra8_adtrgenr_mask_t;

/**
 * @enum ra8_adcmpenr_mask_t
 * @brief ADCMPENR compare-table enable mask (CMPENn[7:0]).
 */
typedef enum : uint32_t {
  k_ra8_adcmpenr_mask_cmpen = 0x000000FFUL, /**< RA8 adcmpenr mask cmpen. */
} ra8_adcmpenr_mask_t;

/**
 * @enum ra8_adcmptbr_bit_t
 * @brief ADCMPTBRn (low,high) packed-pair bit positions.
 */
typedef enum : uint8_t {
  k_ra8_adcmptbr_bit_low  = 0U,  /**< Low-side window level [15:0].   */
  k_ra8_adcmptbr_bit_high = 16U, /**< High-side window level [31:16]. */
} ra8_adcmptbr_bit_t;

/**
 * @enum ra8_adcmptbr_mask_t
 * @brief ADCMPTBRn field masks (low + high 16-bit thresholds).
 */
typedef enum : uint32_t {
  k_ra8_adcmptbr_mask_low  = 0x0000FFFFUL, /**< RA8 adcmptbr mask low.  */
  k_ra8_adcmptbr_mask_high = 0xFFFF0000UL, /**< RA8 adcmptbr mask high. */
} ra8_adcmptbr_mask_t;

/**
 * @enum ra8_adcmpmd_t
 * @brief CMPMDn 2-bit window-mode codes (per HUM Ch 53).
 */
typedef enum : uint8_t {
  k_ra8_adcmpmd_disabled   = 0x0U, /**< Compare match disabled.                 */
  k_ra8_adcmpmd_inside     = 0x1U, /**< Match when low <= data <= high.         */
  k_ra8_adcmpmd_outside    = 0x2U, /**< Match when data < low OR data > high.   */
  k_ra8_adcmpmd_greater_eq = 0x3U, /**< Match when data >= high (single-sided). */
} ra8_adcmpmd_t;

/**
 * @enum ra8_adcmpmd_layout_t
 * @brief CMPMDn field layout inside ADCMPMDR0 / ADCMPMDR1.
 *
 * @details
 * Each register packs four 2-bit CMPMD fields at byte boundaries.
 * Bit position for table N is @c (N % 4) * 8.
 */
typedef enum : uint8_t {
  k_ra8_adcmpmd_field_width = 2U, /**< Each CMPMDn occupies 2 bits.  */
  k_ra8_adcmpmd_field_step  = 8U, /**< Stride between CMPMDn fields. */
  k_ra8_adcmpmd_per_reg     = 4U, /**< Four CMPMDn per ADCMPMDR.     */
} ra8_adcmpmd_layout_t;

/**
 * @enum ra8_addopcrb_bit_t
 * @brief ADDOPCRB[ch] bit positions (per-channel oversampling + cmp enable).
 *
 * @details
 *   - AVEMD[1:0]    addition / averaging mode (off / add / avg / mix)
 *   - ADC[11:8]     averaging-times selection (1x / 2x / 4x / 8x / 16x...)
 *   - CMPTBLEm[23:16] per-channel compare-table enable mask
 */
typedef enum : uint8_t {
  k_ra8_addopcrb_bit_avemd    = 0U,  /**< RA8 addopcrb bit avemd.    */
  k_ra8_addopcrb_bit_adc      = 8U,  /**< RA8 addopcrb bit ADC.      */
  k_ra8_addopcrb_bit_cmptblem = 16U, /**< RA8 addopcrb bit cmptblem. */
} ra8_addopcrb_bit_t;

/**
 * @enum ra8_addopcrb_mask_t
 * @brief ADDOPCRB[ch] field masks.
 */
typedef enum : uint32_t {
  k_ra8_addopcrb_mask_avemd    = 0x00000003UL, /**< [1:0]   */
  k_ra8_addopcrb_mask_adc      = 0x00000F00UL, /**< [11:8]  */
  k_ra8_addopcrb_mask_cmptblem = 0x00FF0000UL, /**< [23:16] */
} ra8_addopcrb_mask_t;

/**
 * @enum ra8_addopcrb_avemd_t
 * @brief ADDOPCRB.AVEMD encoding (per HUM Ch 53).
 */
typedef enum : uint8_t {
  k_ra8_avemd_off     = 0x0U, /**< Disabled (single-sample). */
  k_ra8_avemd_add     = 0x1U, /**< Sum N samples.            */
  k_ra8_avemd_average = 0x2U, /**< Sum then divide by N.     */
} ra8_addopcrb_avemd_t;

/**
 * @enum ra8_addopcrb_adc_t
 * @brief ADDOPCRB.ADC averaging-times encoding.
 */
typedef enum : uint8_t {
  k_ra8_adc_avg_1x  = 0x0U, /**< RA8 ADC avg 1x.  */
  k_ra8_adc_avg_2x  = 0x1U, /**< RA8 ADC avg 2x.  */
  k_ra8_adc_avg_4x  = 0x2U, /**< RA8 ADC avg 4x.  */
  k_ra8_adc_avg_8x  = 0x3U, /**< RA8 ADC avg 8x.  */
  k_ra8_adc_avg_16x = 0x4U, /**< RA8 ADC avg 16x. */
  k_ra8_adc_avg_64x = 0x6U, /**< RA8 ADC avg 64x. */
} ra8_addopcrb_adc_t;

/**
 * @enum ra8_adc_timing_cfg_t
 * @brief Silicon-compliant sampling, conversion, and calibration state values.
 *
 * @details
 * Derived for ADCLK = 41.67 MHz (125 MHz PCLKA / 3, tADcyc = 24 ns) per
 * HUM Table 69.99 p 4214-4215, Table 69.112 p 4245, and Table 69.115 p 4245:
 *   - ADCNVSTR: CST0 = CST1 = 5 states (120 ns, within 100..200 ns spec).
 *   - ADCALSTCR: CALADSST = 16 states (384 ns), CALADCST = 5 (matches CST0).
 *   - ADSSTR0: SST0 = 32 states (768 ns for normal/self-diag channels),
 *     SST1 = 250 states (6.0 us for TSN and internal Vref >= 4.15 us min).
 */
typedef enum : uint32_t {
  k_ra8_adsstr0_default   = ((250UL << 16U) | 32UL), /**< SST1=250, SST0=32 states.   */
  k_ra8_adcnvstr_default  = ((5UL << 8U) | 5UL),     /**< CST1=5, CST0=5 ADCLK.       */
  k_ra8_adcalstcr_default = ((5UL << 16U) | 16UL),   /**< CALADCST=5, CALADSST=16.    */
  k_ra8_adrefcr_mask_vde  = 0x00000001UL,            /**< ADREFCR.VDE monitor enable. */
  k_ra8_adcalstr_adc0_cal = 0x00000003UL,            /**< ADC0 internal + gain/off.   */
  k_ra8_aderscr_mask_all  = 0x00000003UL,            /**< Clear ADERF0 and ADERF1.    */
  k_ra8_adcalendsr_adc0   = 0x00000001UL,            /**< CALENDF0 / CALENDC0 bit.    */
  k_ra8_adscanendsr_all   = 0x000001FFUL,            /**< SCENDF0..8 / SCENDC0..8.    */
} ra8_adc_timing_cfg_t;

/** @brief Pointer to a 32-bit ADC_B register at @p off. */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_reg32(ra8_adc_b_off_t off)
{
  return (volatile uint32_t*)((uintptr_t)k_ra8_adc_b_base_addr + (uintptr_t)off);
}

/** @brief Pointer to ADSSTR0 (RW, HUM Ch 53.2.4.2 p 3341). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adsstr0(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adsstr0);
}

/** @brief Pointer to ADCNVSTR (RW, HUM Ch 53.2.4.10 p 3344). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adcnvstr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adcnvstr);
}

/** @brief Pointer to ADCALSTCR (RW, HUM Ch 53.2.7.1 p 3356). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adcalstcr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adcalstcr);
}

/** @brief Pointer to ADREFCR (RW, HUM Ch 53.2.5.12 p 3355). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adrefcr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adrefcr);
}

/** @brief Pointer to ADCALSTR (WO, HUM Ch 53.2.10.1 p 3372). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adcalstr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adcalstr);
}

/** @brief Pointer to ADERSCR (WO, HUM Ch 53.2.11.6 p 3377). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_aderscr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_aderscr);
}

/** @brief Pointer to ADCALENDSR (RO, HUM Ch 53.2.11.7 p 3377). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adcalendsr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adcalendsr);
}

/** @brief Pointer to ADCALENDSCR (WO, HUM Ch 53.2.11.8 p 3377). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adcalendscr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adcalendscr);
}

/** @brief Pointer to ADSCANENDSR (RO, HUM Ch 53.2.11.3 p 3375). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adscanendsr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adscanendsr);
}

/** @brief Pointer to ADSCANENDSCR (WO, HUM Ch 53.2.11.4 p 3376). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adscanendscr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adscanendscr);
}

/** @brief Pointer to ADCLKENR (RW). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adclkenr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adclkenr);
}

/** @brief Pointer to ADCLKSR (RO clock-running status). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adclksr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adclksr);
}

/** @brief Pointer to ADCLKCR (RW). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adclkcr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adclkcr);
}

/** @brief Pointer to ADMDR (RW per-unit mode). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_admdr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_admdr);
}

/** @brief Pointer to ADSGER (RW scan-group enable). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adsger(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adsger);
}

/** @brief Pointer to ADINTCR (RW per-group scan-end IE). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adintcr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adintcr);
}

/** @brief Pointer to ADSYSTR (WO synchronous SW start). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adsystr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adsystr);
}

/** @brief Pointer to ADSTOPR (WO force-stop). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adstopr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adstopr);
}

/** @brief Pointer to ADSR (RO conversion status). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adsr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adsr);
}

/**
 * @brief Pointer to the per-virtual-channel ADCHCR register.
 *
 * @param[in] ch Virtual channel index (0..23).
 * @return Volatile pointer, or ``nullptr`` if ``ch`` is out of range.
 */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adchcr(uint8_t ch)
{
  if (ch >= k_ra8_adc_b_max_channels) {
    return nullptr;
  }
  return (volatile uint32_t*)((uintptr_t)k_ra8_adc_b_base_addr +
                              (uintptr_t)k_ra8_adc_b_off_adchcr0 +
                              ((uintptr_t)ch * (uintptr_t)k_ra8_adc_b_adchcr_stride));
}

/**
 * @brief Pointer to the per-scan-group ADSTR[n] register.
 *
 * @param[in] group Scan-group index (0..8).
 * @return Volatile pointer to ADSTR[group], or ``nullptr`` if ``group``
 *         is out of range.
 */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adstr(uint8_t group)
{
  if (group >= k_ra8_adc_b_scan_groups) {
    return nullptr;
  }
  return (volatile uint32_t*)((uintptr_t)k_ra8_adc_b_base_addr + (uintptr_t)k_ra8_adc_b_off_adstr0 +
                              ((uintptr_t)group * (uintptr_t)k_ra8_adc_b_adstr_stride));
}

/** @brief Pointer to ADTRGENR (RW per-group HW trigger enable). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adtrgenr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adtrgenr);
}

/** @brief Pointer to ADCMPENR (RW compare-table enable). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adcmpenr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adcmpenr);
}

/** @brief Pointer to ADCMPINTCR (RW compare-match IE). */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adcmpintcr(void)
{
  return ra8_adc_b_reg32(k_ra8_adc_b_off_adcmpintcr);
}

/**
 * @brief Pointer to ADCMPMDR0 / ADCMPMDR1 (compare-table mode select).
 *
 * @param[in] which 0 -> ADCMPMDR0 (CMPMD0..3), 1 -> ADCMPMDR1 (CMPMD4..7).
 * @return Volatile pointer, or ``nullptr`` if @p which is out of range.
 */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adcmpmdr(uint8_t which)
{
  if (which == 0U) {
    return (volatile uint32_t*)((uintptr_t)k_ra8_adc_b_base_addr +
                                (uintptr_t)k_ra8_adc_b_off_adcmpmdr0);
  }
  if (which == 1U) {
    return (volatile uint32_t*)((uintptr_t)k_ra8_adc_b_base_addr +
                                (uintptr_t)k_ra8_adc_b_off_adcmpmdr1);
  }
  return nullptr;
}

/**
 * @brief Pointer to a per-table ADCMPTBR[n] register (low/high pair).
 *
 * @param[in] table Table index (0..7).
 * @return Volatile pointer or ``nullptr`` if @p table is out of range.
 */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adcmptbr(uint8_t table)
{
  if (table >= k_ra8_adc_b_cmp_tables) {
    return nullptr;
  }
  return (volatile uint32_t*)((uintptr_t)k_ra8_adc_b_base_addr +
                              (uintptr_t)k_ra8_adc_b_off_adcmptbr0 +
                              ((uintptr_t)table * (uintptr_t)k_ra8_adc_b_cmptbr_stride));
}

/**
 * @brief Pointer to the per-virtual-channel ADDOPCRB[n] register.
 *
 * @details
 * ADDOPCRB shares the 16-byte ADCHCR slot stride; channel @p ch maps to
 * @c addopcrb0 + ch*16 (the per-channel data-operation control B register
 * holds AVEMD averaging mode, ADC averaging-times, and CMPTBLEm).
 *
 * @param[in] ch Virtual channel index (0..23).
 * @return Volatile pointer or ``nullptr`` if @p ch is out of range.
 */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_addopcrb(uint8_t ch)
{
  if (ch >= k_ra8_adc_b_max_channels) {
    return nullptr;
  }
  return (volatile uint32_t*)((uintptr_t)k_ra8_adc_b_base_addr +
                              (uintptr_t)k_ra8_adc_b_off_addopcrb0 +
                              ((uintptr_t)ch * (uintptr_t)k_ra8_adc_b_adchcr_stride));
}

/**
 * @brief Pointer to the per-virtual-channel ADDR[n] result register.
 *
 * @param[in] ch Virtual channel index (0..22).
 * @return Volatile pointer to the 32-bit result slot, or ``nullptr``
 *         if ``ch`` is out of range. ADDR[23] does not exist on this
 *         silicon -- the FSP struct only declares 23 result slots.
 */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_addr(uint8_t ch)
{
  if (ch >= k_ra8_adc_b_result_regs) {
    return nullptr;
  }
  return (volatile uint32_t*)((uintptr_t)k_ra8_adc_b_base_addr + (uintptr_t)k_ra8_adc_b_off_addr0 +
                              ((uintptr_t)ch * (uintptr_t)k_ra8_adc_b_addr_stride));
}

/**
 * @brief Pointer to the per-scan-group ADSGDCR[n] register (self-diagnosis).
 *
 * @param[in] group Scan-group index (0..8).
 * @return Volatile pointer to ADSGDCR[group], or ``nullptr`` if @p group
 *         is out of range (HUM Ch 53.2.4.1 p 3340).
 */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adsgdcr(uint8_t group)
{
  if (group >= k_ra8_adc_b_scan_groups) {
    return nullptr;
  }
  return (volatile uint32_t*)((uintptr_t)k_ra8_adc_b_base_addr +
                              (uintptr_t)k_ra8_adc_b_off_adsgdcr0 +
                              ((uintptr_t)group * (uintptr_t)k_ra8_adc_b_adsgdcr_stride));
}

/**
 * @brief Pointer to the per-virtual-channel ADDOPCRC[n] register.
 *
 * @details
 * ADDOPCRC shares the 16-byte ADCHCR slot stride; channel @p ch maps to
 * @c addopcrc0 + ch*16 (this register holds ADPRC data-format and SIGNSEL
 * sign-format, HUM Ch 53.2.3.4 p 3339).
 *
 * @param[in] ch Virtual channel index (0..23).
 * @return Volatile pointer, or ``nullptr`` if @p ch is out of range.
 */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_addopcrc(uint8_t ch)
{
  if (ch >= k_ra8_adc_b_max_channels) {
    return nullptr;
  }
  return (volatile uint32_t*)((uintptr_t)k_ra8_adc_b_base_addr +
                              (uintptr_t)k_ra8_adc_b_off_addopcrc0 +
                              ((uintptr_t)ch * (uintptr_t)k_ra8_adc_b_adchcr_stride));
}

/**
 * @brief Pointer to the ADEXDR[n] extended-analog result register.
 *
 * @param[in] n Extended-analog data-register index (0..22). Only a subset
 *              (0,1,4,5,6,8,9,16..18,20..22) is populated by silicon
 *              (HUM Ch 53.2.13.2 p 3391); the others read 0.
 * @return Volatile pointer, or ``nullptr`` if @p n is out of range.
 */
RA8_HW_REGISTER_ACCESS
static inline volatile uint32_t* ra8_adc_b_adexdr(uint8_t n)
{
  if (n >= k_ra8_adc_b_ext_data_regs) {
    return nullptr;
  }
  return (volatile uint32_t*)((uintptr_t)k_ra8_adc_b_base_addr +
                              (uintptr_t)k_ra8_adc_b_off_adexdr0 +
                              ((uintptr_t)n * (uintptr_t)k_ra8_adc_b_adexdr_stride));
}

/**
 * @enum ra8_adc_b_adexdr_sentinel_t
 * @brief Sentinel returned by ``ra8_adc_b_adexdr_index_for_chan`` for a
 *        CNVCS code that has no extended-data (ADEXDR) result slot.
 */
typedef enum : uint8_t {
  k_ra8_adc_b_adexdr_no_index = 0xFFU, /**< CNVCS below the extended-channel
                                           base maps to no ADEXDR slot. */
} ra8_adc_b_adexdr_sentinel_t;

/**
 * @brief Map a CNVCS extended-channel code to its ADEXDR index.
 *
 * @details
 * The ADEXDR result-register index equals @c CNVCS - 0x60 (HUM
 * Ch 53.2.13.2 p 3391): e.g. temperature sensor CNVCS = 0x64 -> ADEXDR4.
 *
 * @param[in] cnvcs CNVCS[6:0] code (must be >= ``k_ra8_adc_b_ext_chan_base``).
 * @return ADEXDR index, or ``k_ra8_adc_b_adexdr_no_index`` if @p cnvcs is
 *         below the extended-channel base (which ``ra8_adc_b_adexdr`` then
 *         rejects).
 * @retval k_ra8_adc_b_adexdr_no_index @p cnvcs is below the extended-channel
 *         base and has no ADEXDR result slot.
 * @retval other The zero-based ADEXDR index (``cnvcs - k_ra8_adc_b_ext_chan_base``)
 *         for a valid extended-channel code.
 *
 * @pre @p cnvcs holds a 7-bit CNVCS code (bits [6:0] meaningful).
 * @pre ``k_ra8_adc_b_ext_chan_base`` is the first extended-channel CNVCS value.
 * @post The result is ``k_ra8_adc_b_adexdr_no_index`` exactly when @p cnvcs is
 *       below the extended-channel base.
 * @post No hardware or module state is read or modified (pure computation).
 *
 * @note Thread-safe: pure function over its argument with no shared state.
 * @since 0.1.0
 */
static inline uint8_t ra8_adc_b_adexdr_index_for_chan(uint8_t cnvcs)
{
  if (cnvcs < (uint8_t)k_ra8_adc_b_ext_chan_base) {
    return (uint8_t)k_ra8_adc_b_adexdr_no_index;
  }
  return (uint8_t)(cnvcs - (uint8_t)k_ra8_adc_b_ext_chan_base);
}

#ifdef __cplusplus
}
#endif
