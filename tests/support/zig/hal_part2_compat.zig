// FILE-SIZE-OK: pure-Zig test ABI compatibility definitions migrated from deleted C headers
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for HAL part-2 test suites
//! (`ra8_mipi_dsi*`, `ra8_mipi_phy*`, `ra8_mstp`, `ra8_pcntr`, `ra8_pdg*`,
//! `ra8_pdm`, `ra8_poeg`, `ra8_pwr`, `ra8_register_*`, `ra8_regs_*`,
//! `ra8_reset`, `ra8_rtc`, `ra8_sau`, `ra8_sbrk_trap_cov`, `ra8_scb`,
//! `ra8_sci*`, `ra8_sdhi*`, `ra8_spi*`, `ra8_systick`, `ra8_time*`,
//! `ra8_tz_*`, `ra8_usb_hcdc*`, `ra8_wdt*`, `ra8_xspi*`).

const common = @import("hal_mocks_common_compat");
const soc = @import("soc_ra8");

// ---- Common re-exports (hal_mocks_common_compat) ---------------------------
pub const k_ra8_board_mram_base = common.k_ra8_board_mram_base;
pub const k_ra8_board_noinit_base = common.k_ra8_board_noinit_base;
pub const k_ra8_board_noinit_size = common.k_ra8_board_noinit_size;
pub const k_ra8_board_sram_base = common.k_ra8_board_sram_base;
pub const k_ra8_err_busy = common.k_ra8_err_busy;
pub const k_ra8_err_exists = common.k_ra8_err_exists;
pub const k_ra8_err_gpio_invalid_pin = common.k_ra8_err_gpio_invalid_pin;
pub const k_ra8_err_gpio_invalid_port = common.k_ra8_err_gpio_invalid_port;
pub const k_ra8_err_hw_error = common.k_ra8_err_hw_error;
pub const k_ra8_err_hw_init_failed = common.k_ra8_err_hw_init_failed;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_hw_unmapped = common.k_ra8_err_hw_unmapped;
pub const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_size = common.k_ra8_err_invalid_size;
pub const k_ra8_err_invalid_state = common.k_ra8_err_invalid_state;
pub const k_ra8_err_no_data = common.k_ra8_err_no_data;
pub const k_ra8_err_no_mem = common.k_ra8_err_no_mem;
pub const k_ra8_err_not_found = common.k_ra8_err_not_found;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_not_supported = common.k_ra8_err_not_supported;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;
pub const k_ra8_err_out_of_range = common.k_ra8_err_out_of_range;
pub const k_ra8_err_timeout = common.k_ra8_err_timeout;
pub const k_ra8_fake_xspi_flash_busy_forever = common.k_ra8_fake_xspi_flash_busy_forever;
pub const k_ra8_level_high = common.k_ra8_level_high;
pub const k_ra8_level_low = common.k_ra8_level_low;
pub const k_ra8_ok = common.k_ra8_ok;
pub const k_ra8_pin_max = common.k_ra8_pin_max;
pub const k_ra8_port_0 = common.k_ra8_port_0;
pub const k_ra8_port_max = common.k_ra8_port_max;
pub const k_ra8_pscu_psarb_addr = common.k_ra8_pscu_psarb_addr;
pub const ra8_dma_complete_fn_t = common.ra8_dma_complete_fn_t;
pub const ra8_dma_init = common.ra8_dma_init;
pub const ra8_dma_release = common.ra8_dma_release;
pub const ra8_err_t = common.ra8_err_t;
pub const ra8_fake_irq_fire = common.ra8_fake_irq_fire;
pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;
pub const ra8_fake_time_advance_ms = common.ra8_fake_time_advance_ms;
pub const ra8_fake_time_reset = common.ra8_fake_time_reset;
pub const ra8_fake_xspi_flash_install = common.ra8_fake_xspi_flash_install;
pub const ra8_fake_xspi_flash_set_busy_polls = common.ra8_fake_xspi_flash_set_busy_polls;
pub const ra8_isr_init = common.ra8_isr_init;
pub const ra8_level_t = common.ra8_level_t;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;
pub const ra8_mstp_t = common.ra8_mstp_t;
pub const ra8_now_ms = common.ra8_now_ms;
pub const ra8_pin_t = common.ra8_pin_t;
pub const ra8_port_t = common.ra8_port_t;
pub const ra8_sleep_ms = common.ra8_sleep_ms;
pub const ra8_time_init = common.ra8_time_init;
pub const ra8_time_ms = common.ra8_time_ms;
pub const ra8_time_on_tick = common.ra8_time_on_tick;

// ---- SoC peripheral register re-exports (soc_ra8) --------------------------

// soc.acmphs
pub const k_ra8_acmphs0_base_addr = soc.acmphs.k_ra8_acmphs0_base_addr;
pub const r_acmphs_regs_t = soc.acmphs.r_acmphs_regs_t;
pub const ra8_acmphs = soc.acmphs.ra8_acmphs;

// soc.cnecc
pub const ra8_cnecc = soc.cnecc.ra8_cnecc;

// soc.dotf
pub const ra8_dotf_regs = soc.dotf.ra8_dotf_regs;

// soc.drw
pub const k_ra8_drw_base_addr = soc.drw.k_ra8_drw_base_addr;
pub const k_ra8_drw_ns_base_addr = soc.drw.k_ra8_drw_ns_base_addr;

// soc.elc
pub const k_ra8_elc_event_pdm_dat2 = soc.elc.k_ra8_elc_event_pdm_dat2;

// soc.gpt
pub const r_gpt_channel_regs_t = soc.gpt.r_gpt_channel_regs_t;

// soc.i2c
pub const k_ra8_i2c0_base_addr = soc.i2c.k_ra8_i2c0_base_addr;
pub const r_i2c_regs_t = soc.i2c.r_i2c_regs_t;

// soc.lpm
pub const k_ra8_lpm_wupen0_off = soc.lpm.k_ra8_lpm_wupen0_off;
pub const k_ra8_lpm_wupen1_off = soc.lpm.k_ra8_lpm_wupen1_off;

// soc.mipi_dsi
pub const k_ra8_mipi_dsi_bta_none = soc.mipi_dsi.k_ra8_mipi_dsi_bta_none;
pub const k_ra8_mipi_dsi_hsclk_start = soc.mipi_dsi.k_ra8_mipi_dsi_hsclk_start;
pub const k_ra8_mipi_dsi_link_hsbusy = soc.mipi_dsi.k_ra8_mipi_dsi_link_hsbusy;
pub const k_ra8_mipi_dsi_link_sq0run = soc.mipi_dsi.k_ra8_mipi_dsi_link_sq0run;
pub const k_ra8_mipi_dsi_link_vrun = soc.mipi_dsi.k_ra8_mipi_dsi_link_vrun;
pub const k_ra8_mipi_dsi_payload_max = soc.mipi_dsi.k_ra8_mipi_dsi_payload_max;
pub const k_ra8_mipi_dsi_plsr_clhs2lp = soc.mipi_dsi.k_ra8_mipi_dsi_plsr_clhs2lp;
pub const k_ra8_mipi_dsi_plsr_cllp2hs = soc.mipi_dsi.k_ra8_mipi_dsi_plsr_cllp2hs;
pub const k_ra8_mipi_dsi_rxrss_rxsuc = soc.mipi_dsi.k_ra8_mipi_dsi_rxrss_rxsuc;
pub const k_ra8_mipi_dsi_rxrssr_slt0vld = soc.mipi_dsi.k_ra8_mipi_dsi_rxrssr_slt0vld;
pub const k_ra8_mipi_dsi_rxsr_rxresp = soc.mipi_dsi.k_ra8_mipi_dsi_rxsr_rxresp;
pub const k_ra8_mipi_dsi_rxsr_rxte = soc.mipi_dsi.k_ra8_mipi_dsi_rxsr_rxte;
pub const k_ra8_mipi_dsi_sqch_aactfin = soc.mipi_dsi.k_ra8_mipi_dsi_sqch_aactfin;
pub const k_ra8_mipi_dsi_sqch_start = soc.mipi_dsi.k_ra8_mipi_dsi_sqch_start;
pub const k_ra8_mipi_dsi_ulpscr_clent = soc.mipi_dsi.k_ra8_mipi_dsi_ulpscr_clent;
pub const k_ra8_mipi_dsi_ulpscr_clexit = soc.mipi_dsi.k_ra8_mipi_dsi_ulpscr_clexit;
pub const k_ra8_mipi_dsi_ulpscr_dlent = soc.mipi_dsi.k_ra8_mipi_dsi_ulpscr_dlent;
pub const k_ra8_mipi_dsi_ulpscr_dlexit = soc.mipi_dsi.k_ra8_mipi_dsi_ulpscr_dlexit;
pub const k_ra8_mipi_dsi_vmpp_txesync = soc.mipi_dsi.k_ra8_mipi_dsi_vmpp_txesync;
pub const k_ra8_mipi_dsi_vmset0_hsanolp = soc.mipi_dsi.k_ra8_mipi_dsi_vmset0_hsanolp;
pub const k_ra8_mipi_dsi_vmset0_vstart = soc.mipi_dsi.k_ra8_mipi_dsi_vmset0_vstart;
pub const k_ra8_mipi_dsi_vmsr_stop = soc.mipi_dsi.k_ra8_mipi_dsi_vmsr_stop;
pub const k_ra8_mipi_dsi_vmsr_virdy = soc.mipi_dsi.k_ra8_mipi_dsi_vmsr_virdy;
pub const r_mipi_dsi_regs_t = soc.mipi_dsi.r_mipi_dsi_regs_t;
pub const ra8_mipi_dsi = soc.mipi_dsi.ra8_mipi_dsi;
pub const ra8_mipi_dsi_bta_t = soc.mipi_dsi.ra8_mipi_dsi_bta_t;

// soc.mipi_phy
pub const k_ra8_mipi_phy_mdc_hosten = soc.mipi_phy.k_ra8_mipi_phy_mdc_hosten;
pub const k_ra8_mipi_phy_ocr_dphyen = soc.mipi_phy.k_ra8_mipi_phy_ocr_dphyen;
pub const k_ra8_mipi_phy_off_esccr = soc.mipi_phy.k_ra8_mipi_phy_off_esccr;
pub const k_ra8_mipi_phy_off_mdc = soc.mipi_phy.k_ra8_mipi_phy_off_mdc;
pub const k_ra8_mipi_phy_off_ocr = soc.mipi_phy.k_ra8_mipi_phy_off_ocr;
pub const k_ra8_mipi_phy_off_plfcr = soc.mipi_phy.k_ra8_mipi_phy_off_plfcr;
pub const k_ra8_mipi_phy_off_plocr = soc.mipi_phy.k_ra8_mipi_phy_off_plocr;
pub const k_ra8_mipi_phy_off_pwrcr = soc.mipi_phy.k_ra8_mipi_phy_off_pwrcr;
pub const k_ra8_mipi_phy_off_refcr = soc.mipi_phy.k_ra8_mipi_phy_off_refcr;
pub const k_ra8_mipi_phy_off_sfr = soc.mipi_phy.k_ra8_mipi_phy_off_sfr;
pub const k_ra8_mipi_phy_off_tim1 = soc.mipi_phy.k_ra8_mipi_phy_off_tim1;
pub const k_ra8_mipi_phy_off_tim2 = soc.mipi_phy.k_ra8_mipi_phy_off_tim2;
pub const k_ra8_mipi_phy_off_tim3 = soc.mipi_phy.k_ra8_mipi_phy_off_tim3;
pub const k_ra8_mipi_phy_off_tim4 = soc.mipi_phy.k_ra8_mipi_phy_off_tim4;
pub const k_ra8_mipi_phy_off_tim5 = soc.mipi_phy.k_ra8_mipi_phy_off_tim5;
pub const k_ra8_mipi_phy_off_tim6 = soc.mipi_phy.k_ra8_mipi_phy_off_tim6;
pub const k_ra8_mipi_phy_plfcr_mask_nmul = soc.mipi_phy.k_ra8_mipi_phy_plfcr_mask_nmul;
pub const k_ra8_mipi_phy_plfcr_shift_nmul = soc.mipi_phy.k_ra8_mipi_phy_plfcr_shift_nmul;
pub const k_ra8_mipi_phy_plocr_pllstp = soc.mipi_phy.k_ra8_mipi_phy_plocr_pllstp;
pub const k_ra8_mipi_phy_pwrcr_pwrsen = soc.mipi_phy.k_ra8_mipi_phy_pwrcr_pwrsen;
pub const k_ra8_mipi_phy_refcr_rfreq_bias = soc.mipi_phy.k_ra8_mipi_phy_refcr_rfreq_bias;
pub const k_ra8_mipi_phy_sfr_pllsf = soc.mipi_phy.k_ra8_mipi_phy_sfr_pllsf;
pub const k_ra8_mipi_phy_sfr_pwrsf = soc.mipi_phy.k_ra8_mipi_phy_sfr_pwrsf;
pub const k_ra8_mipi_phy_sfr_ready_mask = soc.mipi_phy.k_ra8_mipi_phy_sfr_ready_mask;
pub const ra8_mipi_phy_block_off_t = soc.mipi_phy.ra8_mipi_phy_block_off_t;
pub const ra8_mipi_phy_reg32 = soc.mipi_phy.ra8_mipi_phy_reg32;

// soc.mstp
pub const k_ra8_mstp_adc16h = soc.mstp.k_ra8_mstp_adc16h;
pub const k_ra8_mstp_base_addr = soc.mstp.k_ra8_mstp_base_addr;
pub const k_ra8_mstp_crc = soc.mstp.k_ra8_mstp_crc;
pub const k_ra8_mstp_dmac0_dtc0 = soc.mstp.k_ra8_mstp_dmac0_dtc0;
pub const k_ra8_mstp_gpt0 = soc.mstp.k_ra8_mstp_gpt0;
pub const k_ra8_mstp_iic0 = soc.mstp.k_ra8_mstp_iic0;
pub const k_ra8_mstp_reg_a = soc.mstp.k_ra8_mstp_reg_a;
pub const k_ra8_mstp_reg_b = soc.mstp.k_ra8_mstp_reg_b;
pub const k_ra8_mstp_sci0 = soc.mstp.k_ra8_mstp_sci0;
pub const k_ra8_mstp_sci3 = soc.mstp.k_ra8_mstp_sci3;
pub const k_ra8_mstp_sci5 = soc.mstp.k_ra8_mstp_sci5;
pub const k_ra8_mstp_sci8 = soc.mstp.k_ra8_mstp_sci8;
pub const k_ra8_mstp_sci9 = soc.mstp.k_ra8_mstp_sci9;
pub const k_ra8_mstp_spi0 = soc.mstp.k_ra8_mstp_spi0;
pub const k_ra8_mstp_spi1 = soc.mstp.k_ra8_mstp_spi1;
pub const k_ra8_mstp_sram0 = soc.mstp.k_ra8_mstp_sram0;
pub const r_mstp_regs_t = soc.mstp.r_mstp_regs_t;
pub const ra8_mstp = soc.mstp.ra8_mstp;
pub const ra8_mstp_reg_t = soc.mstp.ra8_mstp_reg_t;

// soc.ospi
pub const k_ra8_xspi_bmctl0_read_only = soc.ospi.k_ra8_xspi_bmctl0_read_only;
pub const k_ra8_xspi_bmctl0_read_write = soc.ospi.k_ra8_xspi_bmctl0_read_write;
pub const k_ra8_xspi_ccctl0_mask_caen = soc.ospi.k_ra8_xspi_ccctl0_mask_caen;
pub const k_ra8_xspi_cmctlch_xipen_mask = soc.ospi.k_ra8_xspi_cmctlch_xipen_mask;
pub const k_ra8_xspi_cmctlch_xipencode_pos = soc.ospi.k_ra8_xspi_cmctlch_xipencode_pos;
pub const k_ra8_xspi_cmctlch_xipexcode_pos = soc.ospi.k_ra8_xspi_cmctlch_xipexcode_pos;
pub const k_ra8_xspi_lio_1s1s1s = soc.ospi.k_ra8_xspi_lio_1s1s1s;
pub const k_ra8_xspi_lio_1s8s8s = soc.ospi.k_ra8_xspi_lio_1s8s8s;
pub const k_ra8_xspi_lio_8d8d8d = soc.ospi.k_ra8_xspi_lio_8d8d8d;
pub const k_ra8_xspi_liocfgcs_mask_ddren = soc.ospi.k_ra8_xspi_liocfgcs_mask_ddren;
pub const r_xspi_regs_t = soc.ospi.r_xspi_regs_t;
pub const ra8_xspi_lio_mode_t = soc.ospi.ra8_xspi_lio_mode_t;

// soc.pdg
pub const k_ra8_pdg_channel_count = soc.pdg.k_ra8_pdg_channel_count;
pub const k_ra8_pdg_dly_mask = soc.pdg.k_ra8_pdg_dly_mask;
pub const k_ra8_pdg_frange_155_300_mhz = soc.pdg.k_ra8_pdg_frange_155_300_mhz;
pub const k_ra8_pdg_frange_80_160_mhz = soc.pdg.k_ra8_pdg_frange_80_160_mhz;
pub const k_ra8_pdg_gtdlycr2_mask_dlybs = soc.pdg.k_ra8_pdg_gtdlycr2_mask_dlybs;
pub const k_ra8_pdg_gtdlycr2_shift_dlybs = soc.pdg.k_ra8_pdg_gtdlycr2_shift_dlybs;
pub const k_ra8_pdg_gtdlycr2_shift_dlyen = soc.pdg.k_ra8_pdg_gtdlycr2_shift_dlyen;
pub const k_ra8_pdg_gtdlycr_mask_dllen = soc.pdg.k_ra8_pdg_gtdlycr_mask_dllen;
pub const k_ra8_pdg_gtdlycr_mask_dlyrst = soc.pdg.k_ra8_pdg_gtdlycr_mask_dlyrst;
pub const k_ra8_pdg_gtdlycr_mask_frange = soc.pdg.k_ra8_pdg_gtdlycr_mask_frange;
pub const k_ra8_pdg_gtdlycr_shift_frange = soc.pdg.k_ra8_pdg_gtdlycr_shift_frange;
pub const k_ra8_pdg_slot_count = soc.pdg.k_ra8_pdg_slot_count;
pub const r_pdg_regs_t = soc.pdg.r_pdg_regs_t;
pub const ra8_pdg = soc.pdg.ra8_pdg;
pub const ra8_pdg_frange_t = soc.pdg.ra8_pdg_frange_t;

// soc.pdm
pub const k_ra8_pdm_pddrcr_datre = soc.pdm.k_ra8_pdm_pddrcr_datre;
pub const k_ra8_pdm_pdicr_idre = soc.pdm.k_ra8_pdm_pdicr_idre;
pub const r_pdm_regs_t = soc.pdm.r_pdm_regs_t;
pub const ra8_pdm = soc.pdm.ra8_pdm;
pub const ra8_pdm_ch = soc.pdm.ra8_pdm_ch;

// soc.poeg
pub const r_poeg_regs_t = soc.poeg.r_poeg_regs_t;

// soc.port
pub const k_ra8_pcntr_high_half_shift = soc.port.k_ra8_pcntr_high_half_shift;
pub const r_port_regs_t = soc.port.r_port_regs_t;

// soc.reset
pub const k_ra8_reset_aircr_sysresetreq_msk = soc.reset.k_ra8_reset_aircr_sysresetreq_msk;
pub const k_ra8_reset_aircr_vectkey_pos = soc.reset.k_ra8_reset_aircr_vectkey_pos;
pub const k_ra8_reset_aircr_vectkey_value = soc.reset.k_ra8_reset_aircr_vectkey_value;
pub const k_ra8_reset_prcr_prc5_msk = soc.reset.k_ra8_reset_prcr_prc5_msk;
pub const k_ra8_reset_rstsr0_dpsrstf_msk = soc.reset.k_ra8_reset_rstsr0_dpsrstf_msk;
pub const k_ra8_reset_rstsr0_lvd0rf_msk = soc.reset.k_ra8_reset_rstsr0_lvd0rf_msk;
pub const k_ra8_reset_rstsr0_lvd1rf_msk = soc.reset.k_ra8_reset_rstsr0_lvd1rf_msk;
pub const k_ra8_reset_rstsr0_lvd2rf_msk = soc.reset.k_ra8_reset_rstsr0_lvd2rf_msk;
pub const k_ra8_reset_rstsr0_lvd4rf_msk = soc.reset.k_ra8_reset_rstsr0_lvd4rf_msk;
pub const k_ra8_reset_rstsr0_lvd5rf_msk = soc.reset.k_ra8_reset_rstsr0_lvd5rf_msk;
pub const k_ra8_reset_rstsr0_porf_msk = soc.reset.k_ra8_reset_rstsr0_porf_msk;
pub const k_ra8_reset_rstsr1_bussrf_msk = soc.reset.k_ra8_reset_rstsr1_bussrf_msk;
pub const k_ra8_reset_rstsr1_clu1rf_msk = soc.reset.k_ra8_reset_rstsr1_clu1rf_msk;
pub const k_ra8_reset_rstsr1_clurf_msk = soc.reset.k_ra8_reset_rstsr1_clurf_msk;
pub const k_ra8_reset_rstsr1_cmrf_msk = soc.reset.k_ra8_reset_rstsr1_cmrf_msk;
pub const k_ra8_reset_rstsr1_iwdtrf_msk = soc.reset.k_ra8_reset_rstsr1_iwdtrf_msk;
pub const k_ra8_reset_rstsr1_lm0rf_msk = soc.reset.k_ra8_reset_rstsr1_lm0rf_msk;
pub const k_ra8_reset_rstsr1_lm1rf_msk = soc.reset.k_ra8_reset_rstsr1_lm1rf_msk;
pub const k_ra8_reset_rstsr1_nwrf_msk = soc.reset.k_ra8_reset_rstsr1_nwrf_msk;
pub const k_ra8_reset_rstsr1_swrf_msk = soc.reset.k_ra8_reset_rstsr1_swrf_msk;
pub const k_ra8_reset_rstsr1_wdt1rf_msk = soc.reset.k_ra8_reset_rstsr1_wdt1rf_msk;
pub const k_ra8_reset_rstsr1_wdtrf_msk = soc.reset.k_ra8_reset_rstsr1_wdtrf_msk;
pub const k_ra8_reset_rstsr2_cwsf_msk = soc.reset.k_ra8_reset_rstsr2_cwsf_msk;
pub const k_ra8_reset_rstsr3_cvmrf_msk = soc.reset.k_ra8_reset_rstsr3_cvmrf_msk;
pub const k_ra8_reset_rstsr3_ocprf_msk = soc.reset.k_ra8_reset_rstsr3_ocprf_msk;
pub const k_ra8_reset_rstsr3_temprf_msk = soc.reset.k_ra8_reset_rstsr3_temprf_msk;
pub const k_ra8_reset_syrstmsk0_bus_msk = soc.reset.k_ra8_reset_syrstmsk0_bus_msk;
pub const k_ra8_reset_syrstmsk0_clu0_msk = soc.reset.k_ra8_reset_syrstmsk0_clu0_msk;
pub const k_ra8_reset_syrstmsk0_cm_msk = soc.reset.k_ra8_reset_syrstmsk0_cm_msk;
pub const k_ra8_reset_syrstmsk0_iwdt_msk = soc.reset.k_ra8_reset_syrstmsk0_iwdt_msk;
pub const k_ra8_reset_syrstmsk0_lm0_msk = soc.reset.k_ra8_reset_syrstmsk0_lm0_msk;
pub const k_ra8_reset_syrstmsk0_sw_msk = soc.reset.k_ra8_reset_syrstmsk0_sw_msk;
pub const k_ra8_reset_syrstmsk0_wdt0_msk = soc.reset.k_ra8_reset_syrstmsk0_wdt0_msk;
pub const k_ra8_reset_syrstmsk1_clu1_msk = soc.reset.k_ra8_reset_syrstmsk1_clu1_msk;
pub const k_ra8_reset_syrstmsk1_lm1_msk = soc.reset.k_ra8_reset_syrstmsk1_lm1_msk;
pub const k_ra8_reset_syrstmsk1_wdt1_msk = soc.reset.k_ra8_reset_syrstmsk1_wdt1_msk;
pub const k_ra8_reset_syrstmsk2_pvd1_msk = soc.reset.k_ra8_reset_syrstmsk2_pvd1_msk;
pub const k_ra8_reset_syrstmsk2_pvd2_msk = soc.reset.k_ra8_reset_syrstmsk2_pvd2_msk;
pub const ra8_reset_aircr = soc.reset.ra8_reset_aircr;
pub const ra8_reset_prcr = soc.reset.ra8_reset_prcr;
pub const ra8_reset_rstsar = soc.reset.ra8_reset_rstsar;
pub const ra8_reset_rstsr0 = soc.reset.ra8_reset_rstsr0;
pub const ra8_reset_rstsr1 = soc.reset.ra8_reset_rstsr1;
pub const ra8_reset_rstsr2 = soc.reset.ra8_reset_rstsr2;
pub const ra8_reset_rstsr3 = soc.reset.ra8_reset_rstsr3;
pub const ra8_reset_syrstmsk0 = soc.reset.ra8_reset_syrstmsk0;
pub const ra8_reset_syrstmsk1 = soc.reset.ra8_reset_syrstmsk1;
pub const ra8_reset_syrstmsk2 = soc.reset.ra8_reset_syrstmsk2;

// soc.rtc
pub const r_rtc_regs_t = soc.rtc.r_rtc_regs_t;
pub const ra8_rtc = soc.rtc.ra8_rtc;

// soc.sau
pub const k_ra8_sau_ctrl_allns = soc.sau.k_ra8_sau_ctrl_allns;
pub const k_ra8_sau_ctrl_enable = soc.sau.k_ra8_sau_ctrl_enable;
pub const k_ra8_sau_rlar_enable = soc.sau.k_ra8_sau_rlar_enable;
pub const k_ra8_sau_rlar_nsc = soc.sau.k_ra8_sau_rlar_nsc;
pub const r_sau_regs_t = soc.sau.r_sau_regs_t;
pub const ra8_sau_regs = soc.sau.ra8_sau_regs;

// soc.sci
pub const k_ra8_sci_ccr0_bit_re = soc.sci.k_ra8_sci_ccr0_bit_re;
pub const k_ra8_sci_ccr0_bit_rie = soc.sci.k_ra8_sci_ccr0_bit_rie;
pub const k_ra8_sci_ccr0_bit_te = soc.sci.k_ra8_sci_ccr0_bit_te;
pub const k_ra8_sci_ccr0_bit_tie = soc.sci.k_ra8_sci_ccr0_bit_tie;
pub const k_ra8_sci_ccr2_mask_brr_field = soc.sci.k_ra8_sci_ccr2_mask_brr_field;
pub const k_ra8_sci_ccr2_shift_brr = soc.sci.k_ra8_sci_ccr2_shift_brr;
pub const k_ra8_sci_ccr3_bit_bpen = soc.sci.k_ra8_sci_ccr3_bit_bpen;
pub const k_ra8_sci_ccr3_bit_cpha = soc.sci.k_ra8_sci_ccr3_bit_cpha;
pub const k_ra8_sci_ccr3_bit_cpol = soc.sci.k_ra8_sci_ccr3_bit_cpol;
pub const k_ra8_sci_ccr3_bit_lsbf = soc.sci.k_ra8_sci_ccr3_bit_lsbf;
pub const k_ra8_sci_ccr3_mask_mod = soc.sci.k_ra8_sci_ccr3_mask_mod;
pub const k_ra8_sci_ccr3_mod_simple_lin = soc.sci.k_ra8_sci_ccr3_mod_simple_lin;
pub const k_ra8_sci_ccr3_mod_simple_spi = soc.sci.k_ra8_sci_ccr3_mod_simple_spi;
pub const k_ra8_sci_ccr3_shift_mod = soc.sci.k_ra8_sci_ccr3_shift_mod;
pub const k_ra8_sci_csr_bit_fer = soc.sci.k_ra8_sci_csr_bit_fer;
pub const k_ra8_sci_csr_bit_orer = soc.sci.k_ra8_sci_csr_bit_orer;
pub const k_ra8_sci_csr_bit_per = soc.sci.k_ra8_sci_csr_bit_per;
pub const k_ra8_sci_csr_bit_rdrf = soc.sci.k_ra8_sci_csr_bit_rdrf;
pub const k_ra8_sci_csr_bit_tdre = soc.sci.k_ra8_sci_csr_bit_tdre;
pub const k_ra8_sci_tdr_mask_data8 = soc.sci.k_ra8_sci_tdr_mask_data8;
pub const k_ra8_sci_xcr0_bit_bfe = soc.sci.k_ra8_sci_xcr0_bit_bfe;
pub const k_ra8_sci_xcr0_shift_tcss = soc.sci.k_ra8_sci_xcr0_shift_tcss;
pub const k_ra8_sci_xcr0_tcss_div64 = soc.sci.k_ra8_sci_xcr0_tcss_div64;
pub const k_ra8_sci_xcr1_bit_bmen = soc.sci.k_ra8_sci_xcr1_bit_bmen;
pub const k_ra8_sci_xcr1_bit_sdst = soc.sci.k_ra8_sci_xcr1_bit_sdst;
pub const k_ra8_sci_xcr1_bit_tcst = soc.sci.k_ra8_sci_xcr1_bit_tcst;
pub const k_ra8_sci_xfclr_default = soc.sci.k_ra8_sci_xfclr_default;
pub const k_ra8_sci_xsr0_bit_bfdf = soc.sci.k_ra8_sci_xsr0_bit_bfdf;
pub const r_sci_regs_t = soc.sci.r_sci_regs_t;

// soc.sdhi
pub const k_ra8_sdhi0_base_addr = soc.sdhi.k_ra8_sdhi0_base_addr;
pub const k_ra8_sdhi1_base_addr = soc.sdhi.k_ra8_sdhi1_base_addr;
pub const k_ra8_sdhi_acmd6_arg_4bit = soc.sdhi.k_ra8_sdhi_acmd6_arg_4bit;
pub const k_ra8_sdhi_block_bytes = soc.sdhi.k_ra8_sdhi_block_bytes;
pub const k_ra8_sdhi_cmd6_arg_8bit = soc.sdhi.k_ra8_sdhi_cmd6_arg_8bit;
pub const k_ra8_sdhi_cmd_emmc_switch = soc.sdhi.k_ra8_sdhi_cmd_emmc_switch;
pub const k_ra8_sdhi_cmd_read_single_block = soc.sdhi.k_ra8_sdhi_cmd_read_single_block;
pub const k_ra8_sdhi_cmd_set_bus_width = soc.sdhi.k_ra8_sdhi_cmd_set_bus_width;
pub const k_ra8_sdhi_cmd_stop_transmission = soc.sdhi.k_ra8_sdhi_cmd_stop_transmission;
pub const k_ra8_sdhi_cmd_write_single_block = soc.sdhi.k_ra8_sdhi_cmd_write_single_block;
pub const k_ra8_sdhi_dmaen_set = soc.sdhi.k_ra8_sdhi_dmaen_set;
pub const k_ra8_sdhi_info2_brem_bwem = soc.sdhi.k_ra8_sdhi_info2_brem_bwem;
pub const k_ra8_sdhi_option_bus_1bit = soc.sdhi.k_ra8_sdhi_option_bus_1bit;
pub const k_ra8_sdhi_option_bus_4bit = soc.sdhi.k_ra8_sdhi_option_bus_4bit;
pub const k_ra8_sdhi_option_bus_8bit = soc.sdhi.k_ra8_sdhi_option_bus_8bit;
pub const k_ra8_sdhi_option_width8_bit = soc.sdhi.k_ra8_sdhi_option_width8_bit;
pub const k_ra8_sdhi_option_width_bit = soc.sdhi.k_ra8_sdhi_option_width_bit;
pub const k_ra8_sdhi_option_width_mask = soc.sdhi.k_ra8_sdhi_option_width_mask;
pub const k_ra8_sdhi_r1_app_cmd_mask = soc.sdhi.k_ra8_sdhi_r1_app_cmd_mask;
pub const k_ra8_sdhi_r1_illegal_command = soc.sdhi.k_ra8_sdhi_r1_illegal_command;
pub const k_ra8_sdhi_stop_seccnt_en = soc.sdhi.k_ra8_sdhi_stop_seccnt_en;
pub const r_sdhi_regs_t = soc.sdhi.r_sdhi_regs_t;

// soc.spi
pub const k_ra8_spcmd_bit_spb_lo = soc.spi.k_ra8_spcmd_bit_spb_lo;
pub const k_ra8_spcmd_mask_cpha = soc.spi.k_ra8_spcmd_mask_cpha;
pub const k_ra8_spcmd_mask_cpol = soc.spi.k_ra8_spcmd_mask_cpol;
pub const k_ra8_spcmd_mask_lsbf = soc.spi.k_ra8_spcmd_mask_lsbf;
pub const k_ra8_spcmd_mask_spb = soc.spi.k_ra8_spcmd_mask_spb;
pub const k_ra8_spcmd_spb_16bit = soc.spi.k_ra8_spcmd_spb_16bit;
pub const k_ra8_spcmd_spb_32bit = soc.spi.k_ra8_spcmd_spb_32bit;
pub const k_ra8_spcmd_spb_8bit = soc.spi.k_ra8_spcmd_spb_8bit;
pub const k_ra8_spcr3_mask_spbr = soc.spi.k_ra8_spcr3_mask_spbr;
pub const k_ra8_spcr_mask_modfen = soc.spi.k_ra8_spcr_mask_modfen;
pub const k_ra8_spcr_mask_mstr = soc.spi.k_ra8_spcr_mask_mstr;
pub const k_ra8_spcr_mask_sckase = soc.spi.k_ra8_spcr_mask_sckase;
pub const k_ra8_spcr_mask_spe = soc.spi.k_ra8_spcr_mask_spe;
pub const k_ra8_spsr_mask_errs = soc.spi.k_ra8_spsr_mask_errs;
pub const k_ra8_spsr_mask_modf = soc.spi.k_ra8_spsr_mask_modf;
pub const k_ra8_spsr_mask_ovrf = soc.spi.k_ra8_spsr_mask_ovrf;
pub const k_ra8_spsr_mask_sprf = soc.spi.k_ra8_spsr_mask_sprf;
pub const k_ra8_spsr_mask_sptef = soc.spi.k_ra8_spsr_mask_sptef;
pub const r_spi_regs_t = soc.spi.r_spi_regs_t;

// soc.sram
pub const r_sram_cpscu_regs_t = soc.sram.r_sram_cpscu_regs_t;
pub const ra8_sram_cpscu_regs = soc.sram.ra8_sram_cpscu_regs;

// soc.ssie
pub const k_ra8_ssie0_base_addr = soc.ssie.k_ra8_ssie0_base_addr;
pub const k_ra8_ssie1_base_addr = soc.ssie.k_ra8_ssie1_base_addr;
pub const r_ssie_regs_t = soc.ssie.r_ssie_regs_t;
pub const ra8_ssie = soc.ssie.ra8_ssie;

// soc.system
pub const k_ra8_lococr_lcstp_mask = soc.system.k_ra8_lococr_lcstp_mask;
pub const k_ra8_prcr_grp0_cgc = soc.system.k_ra8_prcr_grp0_cgc;
pub const k_ra8_prcr_grp1_lpm = soc.system.k_ra8_prcr_grp1_lpm;
pub const k_ra8_prcr_lock_all = soc.system.k_ra8_prcr_lock_all;
pub const k_ra8_prcr_unlock_cgc = soc.system.k_ra8_prcr_unlock_cgc;
pub const k_ra8_sosccr_sostp_mask = soc.system.k_ra8_sosccr_sostp_mask;
pub const k_ra8_system_base_addr = soc.system.k_ra8_system_base_addr;
pub const ra8_sys_lococr = soc.system.ra8_sys_lococr;
pub const ra8_sys_octackcr = soc.system.ra8_sys_octackcr;
pub const ra8_sys_prcr = soc.system.ra8_sys_prcr;
pub const ra8_sys_prcr_lock_all = soc.system.ra8_sys_prcr_lock_all;
pub const ra8_sys_prcr_unlock_cgc = soc.system.ra8_sys_prcr_unlock_cgc;
pub const ra8_sys_sosccr = soc.system.ra8_sys_sosccr;

// soc.ulpt
pub const k_ra8_ulpt0_base_addr = soc.ulpt.k_ra8_ulpt0_base_addr;
pub const k_ra8_ulpt1_base_addr = soc.ulpt.k_ra8_ulpt1_base_addr;
pub const r_ulpt_regs_t = soc.ulpt.r_ulpt_regs_t;
pub const ra8_ulpt = soc.ulpt.ra8_ulpt;

// soc.usb
pub const k_ra8_syscfg_bit_dcfm = soc.usb.k_ra8_syscfg_bit_dcfm;
pub const k_ra8_syscfg_bit_dprpu = soc.usb.k_ra8_syscfg_bit_dprpu;
pub const k_ra8_syscfg_bit_drpd = soc.usb.k_ra8_syscfg_bit_drpd;
pub const k_ra8_syscfg_bit_hse = soc.usb.k_ra8_syscfg_bit_hse;
pub const r_usb_regs_t = soc.usb.r_usb_regs_t;
pub const ra8_usb_fs = soc.usb.ra8_usb_fs;
pub const ra8_usb_hs = soc.usb.ra8_usb_hs;

// soc.vreg
pub const k_ra8_vreg_sysc_base_addr = soc.vreg.k_ra8_vreg_sysc_base_addr;

// soc.wdt
pub const k_ra8_wdt0 = soc.wdt.k_ra8_wdt0;
pub const k_ra8_wdt0_base_addr = soc.wdt.k_ra8_wdt0_base_addr;
pub const k_ra8_wdt1 = soc.wdt.k_ra8_wdt1;
pub const k_ra8_wdt1_base_addr = soc.wdt.k_ra8_wdt1_base_addr;
pub const k_ra8_wdt_cstpr_slcstp = soc.wdt.k_ra8_wdt_cstpr_slcstp;
pub const k_ra8_wdt_cycles_1024 = soc.wdt.k_ra8_wdt_cycles_1024;
pub const k_ra8_wdt_cycles_16384 = soc.wdt.k_ra8_wdt_cycles_16384;
pub const k_ra8_wdt_cycles_4096 = soc.wdt.k_ra8_wdt_cycles_4096;
pub const k_ra8_wdt_cycles_8192 = soc.wdt.k_ra8_wdt_cycles_8192;
pub const k_ra8_wdt_div_value_128 = soc.wdt.k_ra8_wdt_div_value_128;
pub const k_ra8_wdt_div_value_2048 = soc.wdt.k_ra8_wdt_div_value_2048;
pub const k_ra8_wdt_div_value_4 = soc.wdt.k_ra8_wdt_div_value_4;
pub const k_ra8_wdt_div_value_512 = soc.wdt.k_ra8_wdt_div_value_512;
pub const k_ra8_wdt_div_value_64 = soc.wdt.k_ra8_wdt_div_value_64;
pub const k_ra8_wdt_div_value_8192 = soc.wdt.k_ra8_wdt_div_value_8192;
pub const k_ra8_wdt_instance_count = soc.wdt.k_ra8_wdt_instance_count;
pub const k_ra8_wdt_ofs_field_mask = soc.wdt.k_ra8_wdt_ofs_field_mask;
pub const k_ra8_wdt_ofs_mask_cks = soc.wdt.k_ra8_wdt_ofs_mask_cks;
pub const k_ra8_wdt_ofs_mask_rpes = soc.wdt.k_ra8_wdt_ofs_mask_rpes;
pub const k_ra8_wdt_ofs_mask_rpss = soc.wdt.k_ra8_wdt_ofs_mask_rpss;
pub const k_ra8_wdt_ofs_mask_strt = soc.wdt.k_ra8_wdt_ofs_mask_strt;
pub const k_ra8_wdt_ofs_mask_tops = soc.wdt.k_ra8_wdt_ofs_mask_tops;
pub const k_ra8_wdt_ofs_shift_cks = soc.wdt.k_ra8_wdt_ofs_shift_cks;
pub const k_ra8_wdt_ofs_shift_rpes = soc.wdt.k_ra8_wdt_ofs_shift_rpes;
pub const k_ra8_wdt_ofs_shift_rpss = soc.wdt.k_ra8_wdt_ofs_shift_rpss;
pub const k_ra8_wdt_ofs_shift_strt = soc.wdt.k_ra8_wdt_ofs_shift_strt;
pub const k_ra8_wdt_ofs_shift_tops = soc.wdt.k_ra8_wdt_ofs_shift_tops;
pub const k_ra8_wdt_refresh_b = soc.wdt.k_ra8_wdt_refresh_b;
pub const k_ra8_wdt_sr_cnt_mask = soc.wdt.k_ra8_wdt_sr_cnt_mask;
pub const k_ra8_wdt_sr_refef = soc.wdt.k_ra8_wdt_sr_refef;
pub const k_ra8_wdt_sr_undff = soc.wdt.k_ra8_wdt_sr_undff;
pub const r_wdt_regs_t = soc.wdt.r_wdt_regs_t;
pub const ra8_wdt = soc.wdt.ra8_wdt;
pub const ra8_wdt_for = soc.wdt.ra8_wdt_for;
pub const ra8_wdt_instance_t = soc.wdt.ra8_wdt_instance_t;
pub const ra8_wdt_refresh_instance = soc.wdt.ra8_wdt_refresh_instance;

// C-pointer wrappers for indexed SoC register accessors whose tests dereference
// directly (`reg.*.FIELD`) as well as testing `== null` / `!= null`.
pub inline fn ra8_gpt(channel: u8) [*c]volatile r_gpt_channel_regs_t {
    return if (soc.gpt.ra8_gpt(channel)) |p| @ptrCast(p) else null;
}

pub inline fn ra8_poeg(group: u8) [*c]volatile r_poeg_regs_t {
    return if (soc.poeg.ra8_poeg(group)) |p| @ptrCast(p) else null;
}

pub inline fn ra8_port(port: ra8_port_t) [*c]volatile r_port_regs_t {
    return if (soc.port.ra8_port(port)) |p| @ptrCast(p) else null;
}

pub inline fn ra8_sci(channel: u8) [*c]volatile r_sci_regs_t {
    return if (soc.sci.ra8_sci(channel)) |p| @ptrCast(p) else null;
}

pub inline fn ra8_sdhi(instance: u8) [*c]volatile r_sdhi_regs_t {
    return if (soc.sdhi.ra8_sdhi(instance)) |p| @ptrCast(p) else null;
}

pub inline fn ra8_spi(channel: u8) [*c]volatile r_spi_regs_t {
    return if (soc.spi.ra8_spi(channel)) |p| @ptrCast(p) else null;
}

pub inline fn ra8_xspi(instance: u8) [*c]volatile r_xspi_regs_t {
    return if (soc.ospi.ra8_xspi(instance)) |p| @ptrCast(p) else null;
}

// ---- fw_audio.h ------------------------------------------------------------
pub const fw_audio_source_iface_t = opaque {};

pub const fw_audio_format_t = u8;
pub const k_ra8_audio_format_pcm_s16le: fw_audio_format_t = 0;
pub const k_ra8_audio_format_pcm_s32le: fw_audio_format_t = 1;

pub const fw_audio_buffer_t = extern struct {
    data: ?*anyopaque = null,
    capacity: u32 = 0,
};

pub const fw_audio_frame_t = extern struct {
    data: ?*const anyopaque = null,
    bytes: u32 = 0,
    sample_count: u32 = 0,
    sample_rate_hz: u32 = 0,
    timestamp_ms: u32 = 0,
    channels: u8 = 0,
    valid_bits: u8 = 0,
    format: fw_audio_format_t = 0,
};

pub const fw_audio_source_info_t = extern struct {
    frame_bytes: u32 = 0,
    samples_per_frame: u32 = 0,
    sample_rate_hz: u32 = 0,
    channels: u8 = 0,
    valid_bits: u8 = 0,
    format: fw_audio_format_t = 0,
};

pub const fw_audio_source_t = extern struct {
    iface: ?*const fw_audio_source_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub const fw_audio_frame_callback_t = ?*const fn (?*anyopaque, [*c]const fw_audio_frame_t) callconv(.c) void;

pub extern fn fw_audio_frame_validate(frame: [*c]const fw_audio_frame_t) callconv(.c) ra8_err_t;
pub extern fn fw_audio_source_get_info(source: [*c]fw_audio_source_t, out_info: [*c]fw_audio_source_info_t) callconv(.c) ra8_err_t;
pub extern fn fw_audio_source_capture(source: [*c]fw_audio_source_t, buffer: [*c]const fw_audio_buffer_t, out_frame: [*c]fw_audio_frame_t) callconv(.c) ra8_err_t;
pub extern fn fw_audio_source_stream_start(source: [*c]fw_audio_source_t, buffer: [*c]const fw_audio_buffer_t, callback: fw_audio_frame_callback_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn fw_audio_source_stop(source: [*c]fw_audio_source_t) callconv(.c) ra8_err_t;

// ---- ra8_cgc.h -------------------------------------------------------------
pub const ra8_clock_id_t = u8;
pub const k_ra8_clock_id_cpuclk0: ra8_clock_id_t = 0;
pub const k_ra8_clock_id_cpuclk1: ra8_clock_id_t = 1;
pub const k_ra8_clock_id_iclk: ra8_clock_id_t = 2;
pub const k_ra8_clock_id_pclka: ra8_clock_id_t = 3;
pub const k_ra8_clock_id_pclkb: ra8_clock_id_t = 4;
pub const k_ra8_clock_id_pclkc: ra8_clock_id_t = 5;
pub const k_ra8_clock_id_pclkd: ra8_clock_id_t = 6;
pub const k_ra8_clock_id_pclke: ra8_clock_id_t = 7;
pub const k_ra8_clock_id_fclk: ra8_clock_id_t = 8;
pub const k_ra8_clock_id_mriclk: ra8_clock_id_t = 9;

// ---- ra8_mipi_dsi_types.h & ra8_mipi_dsi_api.h -----------------------------
pub const ra8_mipi_dsi_lane_count_t = u8;
pub const k_ra8_mipi_dsi_lanes_1: ra8_mipi_dsi_lane_count_t = 1;
pub const k_ra8_mipi_dsi_lanes_2: ra8_mipi_dsi_lane_count_t = 2;

pub const ra8_mipi_dsi_clock_mode_t = u8;
pub const k_ra8_mipi_dsi_clock_non_continuous: ra8_mipi_dsi_clock_mode_t = 0;
pub const k_ra8_mipi_dsi_clock_continuous: ra8_mipi_dsi_clock_mode_t = 1;

pub const ra8_mipi_dsi_vc_t = u8;
pub const k_ra8_mipi_dsi_vc0: ra8_mipi_dsi_vc_t = 0;
pub const k_ra8_mipi_dsi_vc1: ra8_mipi_dsi_vc_t = 1;
pub const k_ra8_mipi_dsi_vc2: ra8_mipi_dsi_vc_t = 2;
pub const k_ra8_mipi_dsi_vc3: ra8_mipi_dsi_vc_t = 3;

pub const ra8_mipi_dsi_dt_t = u8;
pub const k_ra8_mipi_dsi_dt_v_sync_start: ra8_mipi_dsi_dt_t = 0x01;
pub const k_ra8_mipi_dsi_dt_v_sync_end: ra8_mipi_dsi_dt_t = 0x11;
pub const k_ra8_mipi_dsi_dt_h_sync_start: ra8_mipi_dsi_dt_t = 0x21;
pub const k_ra8_mipi_dsi_dt_h_sync_end: ra8_mipi_dsi_dt_t = 0x31;
pub const k_ra8_mipi_dsi_dt_none: ra8_mipi_dsi_dt_t = 0x00;
pub const k_ra8_mipi_dsi_dt_color_mode_off: ra8_mipi_dsi_dt_t = 0x02;
pub const k_ra8_mipi_dsi_dt_color_mode_on: ra8_mipi_dsi_dt_t = 0x12;
pub const k_ra8_mipi_dsi_dt_shutdown_peripheral: ra8_mipi_dsi_dt_t = 0x22;
pub const k_ra8_mipi_dsi_dt_turn_on_peripheral: ra8_mipi_dsi_dt_t = 0x32;
pub const k_ra8_mipi_dsi_dt_compression_mode: ra8_mipi_dsi_dt_t = 0x07;
pub const k_ra8_mipi_dsi_dt_end_of_transmission: ra8_mipi_dsi_dt_t = 0x08;
pub const k_ra8_mipi_dsi_dt_dcs_short_write_0: ra8_mipi_dsi_dt_t = 0x05;
pub const k_ra8_mipi_dsi_dt_dcs_short_write_1: ra8_mipi_dsi_dt_t = 0x15;
pub const k_ra8_mipi_dsi_dt_gen_short_write_0: ra8_mipi_dsi_dt_t = 0x03;
pub const k_ra8_mipi_dsi_dt_gen_short_write_1: ra8_mipi_dsi_dt_t = 0x13;
pub const k_ra8_mipi_dsi_dt_gen_short_write_2: ra8_mipi_dsi_dt_t = 0x23;
pub const k_ra8_mipi_dsi_dt_gen_read_0: ra8_mipi_dsi_dt_t = 0x04;
pub const k_ra8_mipi_dsi_dt_gen_read_1: ra8_mipi_dsi_dt_t = 0x14;
pub const k_ra8_mipi_dsi_dt_gen_read_2: ra8_mipi_dsi_dt_t = 0x24;
pub const k_ra8_mipi_dsi_dt_dcs_read: ra8_mipi_dsi_dt_t = 0x06;
pub const k_ra8_mipi_dsi_dt_execute_queue: ra8_mipi_dsi_dt_t = 0x16;
pub const k_ra8_mipi_dsi_dt_set_max_return_pkt: ra8_mipi_dsi_dt_t = 0x37;
pub const k_ra8_mipi_dsi_dt_null_packet: ra8_mipi_dsi_dt_t = 0x09;
pub const k_ra8_mipi_dsi_dt_blanking_packet: ra8_mipi_dsi_dt_t = 0x19;
pub const k_ra8_mipi_dsi_dt_gen_long_write: ra8_mipi_dsi_dt_t = 0x29;
pub const k_ra8_mipi_dsi_dt_dcs_long_write: ra8_mipi_dsi_dt_t = 0x39;
pub const k_ra8_mipi_dsi_dt_pixel_rgb565: ra8_mipi_dsi_dt_t = 0x0E;
pub const k_ra8_mipi_dsi_dt_pixel_rgb666: ra8_mipi_dsi_dt_t = 0x1E;
pub const k_ra8_mipi_dsi_dt_pixel_rgb666_loose: ra8_mipi_dsi_dt_t = 0x2E;
pub const k_ra8_mipi_dsi_dt_pixel_rgb888: ra8_mipi_dsi_dt_t = 0x3E;

pub const ra8_mipi_dsi_lane_sel_t = u8;
pub const k_ra8_mipi_dsi_lane_none: ra8_mipi_dsi_lane_sel_t = 0;
pub const k_ra8_mipi_dsi_lane_clock: ra8_mipi_dsi_lane_sel_t = 1 << 0;
pub const k_ra8_mipi_dsi_lane_data: ra8_mipi_dsi_lane_sel_t = 1 << 1;
pub const k_ra8_mipi_dsi_lane_all: ra8_mipi_dsi_lane_sel_t = (1 << 0) | (1 << 1);

pub const ra8_mipi_dsi_event_t = u8;
pub const k_ra8_mipi_dsi_event_seq0: ra8_mipi_dsi_event_t = 0;
pub const k_ra8_mipi_dsi_event_seq1: ra8_mipi_dsi_event_t = 1;
pub const k_ra8_mipi_dsi_event_video: ra8_mipi_dsi_event_t = 2;
pub const k_ra8_mipi_dsi_event_receive: ra8_mipi_dsi_event_t = 3;
pub const k_ra8_mipi_dsi_event_fatal: ra8_mipi_dsi_event_t = 4;
pub const k_ra8_mipi_dsi_event_phy: ra8_mipi_dsi_event_t = 5;

pub const ra8_mipi_dsi_timing_t = extern struct {
    clock_stop_time: u16 = 0,
    clock_beforehand_time: u8 = 0,
    clock_keep_time: u8 = 0,
    go_lp_and_back: u16 = 0,
};

pub const ra8_mipi_dsi_timeouts_t = extern struct {
    hs_tx_timeout: u32 = 0,
    lp_rx_host_timeout: u32 = 0,
    turnaround_timeout: u32 = 0,
    bta_timeout: u32 = 0,
    lp_rw_timeout: u32 = 0,
    hs_rw_timeout: u32 = 0,
};

pub const ra8_mipi_dsi_video_cfg_t = extern struct {
    pixel_format: ra8_mipi_dsi_dt_t = 0,
    virtual_channel: ra8_mipi_dsi_vc_t = 0,
    sync_pulse: bool = false,
    hsa_no_lp: bool = false,
    hbp_no_lp: bool = false,
    hfp_no_lp: bool = false,
    vsync_active_high: bool = false,
    hsync_active_high: bool = false,
    vertical_sync_lines: u16 = 0,
    vertical_active_lines: u16 = 0,
    vertical_back_porch: u16 = 0,
    vertical_front_porch: u16 = 0,
    horizontal_sync_lines: u16 = 0,
    horizontal_active_pixels: u16 = 0,
    horizontal_back_porch: u16 = 0,
    horizontal_front_porch: u16 = 0,
    video_mode_delay: u16 = 0,
};

pub const ra8_mipi_dsi_command_t = extern struct {
    cmd_id: ra8_mipi_dsi_dt_t = 0,
    virtual_channel: ra8_mipi_dsi_vc_t = 0,
    bta: ra8_mipi_dsi_bta_t = 0,
    low_power: bool = false,
    ack_request: bool = false,
    aux_operation: bool = false,
    action_code: u8 = 0,
    tx_len: u16 = 0,
    p_tx_buffer: [*c]const u8 = null,
    p_rx_buffer: [*c]u8 = null,
};

pub const ra8_mipi_dsi_rx_result_t = extern struct {
    data: [2]u8 = @splat(0),
    cmd_id: ra8_mipi_dsi_dt_t = 0,
    virtual_channel: ra8_mipi_dsi_vc_t = 0,
    long_packet: bool = false,
    rx_success: bool = false,
    rx_fatal_error: bool = false,
    rx_fail: bool = false,
    rx_packet_data_fail: bool = false,
    rx_correctable_error: bool = false,
    rx_ack_and_error: bool = false,
    info_overwritten: bool = false,
};

pub const ra8_mipi_dsi_link_status_t = extern struct {
    sequence_ch0_running: bool = false,
    sequence_ch1_running: bool = false,
    video_running: bool = false,
    hs_busy: bool = false,
    lp_busy: bool = false,
};

pub const ra8_mipi_dsi_ack_error_t = extern struct {
    error_report: u16 = 0,
    virtual_channel: ra8_mipi_dsi_vc_t = 0,
};

pub const ra8_mipi_dsi_config_t = extern struct {
    lane_count: ra8_mipi_dsi_lane_count_t = 0,
    clock_mode: ra8_mipi_dsi_clock_mode_t = 0,
    max_return_packet_size: u16 = 0,
    ulps_wakeup_period: u8 = 0,
    ecc_check_enable: bool = false,
    eotp_enable: bool = false,
    scramble_enable: bool = false,
    tearing_detect_enable: bool = false,
    crc_check_vc_mask: u8 = 0,
    timing: ra8_mipi_dsi_timing_t = .{},
    timeouts: ra8_mipi_dsi_timeouts_t = .{},
};

pub const ra8_mipi_dsi_video_timing_t = extern struct {
    horizontal_sync: u16 = 0,
    horizontal_back_porch: u16 = 0,
    horizontal_active: u16 = 0,
    horizontal_front_porch: u16 = 0,
    vertical_sync: u16 = 0,
    vertical_back_porch: u16 = 0,
    vertical_active: u16 = 0,
    vertical_front_porch: u16 = 0,
};

pub const ra8_mipi_dsi_event_fn_t = ?*const fn (?*anyopaque, ra8_mipi_dsi_event_t, u32) callconv(.c) void;

pub extern fn ra8_mipi_dsi_init(cfg: [*c]const ra8_mipi_dsi_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_exit_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_soft_reset() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_hs_clock_start() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_hs_clock_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_send_short_packet(cmd_id: ra8_mipi_dsi_dt_t, vc: ra8_mipi_dsi_vc_t, param0: u8, param1: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_send_long_packet(cmd_id: ra8_mipi_dsi_dt_t, vc: ra8_mipi_dsi_vc_t, data: [*c]const u8, tx_len: u16, low_power: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_send_command(cmd: [*c]const ra8_mipi_dsi_command_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_read_packet(cmd_id: ra8_mipi_dsi_dt_t, vc: ra8_mipi_dsi_vc_t, param0: u8, param1: u8, p_rx_buffer: [*c]u8, rx_len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_ulps_enter(lanes: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_ulps_exit(lanes: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_video_configure(vcfg: [*c]const ra8_mipi_dsi_video_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_video_start(vcfg: [*c]const ra8_mipi_dsi_video_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_video_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_get_status(out_mask: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_link_status_get(out_status: [*c]ra8_mipi_dsi_link_status_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_clear_status(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_ack_error_get(out_err: [*c]ra8_mipi_dsi_ack_error_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_rx_result_get(slot: u8, out_result: [*c]ra8_mipi_dsi_rx_result_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_rx_payload_read(dest: [*c]u8, max_len: u16, out_len: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_te_event_pending(out_pending: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_te_event_clear() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_irq_enable(event: ra8_mipi_dsi_event_t, mask: u32, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_attach_handler(fn_cb: ra8_mipi_dsi_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_dispatch() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_seq0() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_seq1() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_video() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_receive() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_fatal() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_phy() callconv(.c) void;
pub extern fn ra8_mipi_dsi_set_video_timing(timing: [*c]const ra8_mipi_dsi_video_timing_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_send_command_short(dt: ra8_mipi_dsi_dt_t, params: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_send_command_long(dt: ra8_mipi_dsi_dt_t, payload: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_send_command_payload(packet_type: ra8_mipi_dsi_dt_t, payload: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_enter_ulps() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_exit_ulps() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_get_link_status(out: [*c]ra8_mipi_dsi_link_status_t) callconv(.c) ra8_err_t;

// ---- ra8_mipi_phy_types.h, ra8_mipi_phy_api.h, ra8_mipi_phy_ops.h ----------
pub const ra8_mipi_phy_mode_t = u8;
pub const k_ra8_mipi_phy_mode_csi_device: ra8_mipi_phy_mode_t = 0;
pub const k_ra8_mipi_phy_mode_dsi_host: ra8_mipi_phy_mode_t = 1;

pub const ra8_mipi_phy_lane_count_t = u8;
pub const k_ra8_mipi_phy_lane_count_1: ra8_mipi_phy_lane_count_t = 1;
pub const k_ra8_mipi_phy_lane_count_2: ra8_mipi_phy_lane_count_t = 2;
pub const k_ra8_mipi_phy_lane_count_3: ra8_mipi_phy_lane_count_t = 3;
pub const k_ra8_mipi_phy_lane_count_4: ra8_mipi_phy_lane_count_t = 4;

pub const ra8_mipi_phy_lane_id_t = u8;
pub const k_ra8_mipi_phy_lane_clk: ra8_mipi_phy_lane_id_t = 0;
pub const k_ra8_mipi_phy_lane_d0: ra8_mipi_phy_lane_id_t = 1;
pub const k_ra8_mipi_phy_lane_d1: ra8_mipi_phy_lane_id_t = 2;
pub const k_ra8_mipi_phy_lane_d2: ra8_mipi_phy_lane_id_t = 3;
pub const k_ra8_mipi_phy_lane_d3: ra8_mipi_phy_lane_id_t = 4;

pub const ra8_mipi_phy_clk_mode_t = u8;
pub const k_ra8_mipi_phy_clk_noncontinuous: ra8_mipi_phy_clk_mode_t = 0;
pub const k_ra8_mipi_phy_clk_continuous: ra8_mipi_phy_clk_mode_t = 1;

pub const ra8_mipi_phy_eotp_t = u8;
pub const k_ra8_mipi_phy_eotp_disabled: ra8_mipi_phy_eotp_t = 0;
pub const k_ra8_mipi_phy_eotp_enabled: ra8_mipi_phy_eotp_t = 1;

pub const ra8_mipi_phy_pll_idiv_t = u8;
pub const k_ra8_mipi_phy_idiv_1: ra8_mipi_phy_pll_idiv_t = 0;
pub const k_ra8_mipi_phy_idiv_2: ra8_mipi_phy_pll_idiv_t = 1;
pub const k_ra8_mipi_phy_idiv_3: ra8_mipi_phy_pll_idiv_t = 2;
pub const k_ra8_mipi_phy_idiv_4: ra8_mipi_phy_pll_idiv_t = 3;

pub const ra8_mipi_phy_pll_pmul_t = u8;
pub const k_ra8_mipi_phy_pmul_1: ra8_mipi_phy_pll_pmul_t = 0;
pub const k_ra8_mipi_phy_pmul_2: ra8_mipi_phy_pll_pmul_t = 1;
pub const k_ra8_mipi_phy_pmul_4: ra8_mipi_phy_pll_pmul_t = 2;
pub const k_ra8_mipi_phy_pmul_8: ra8_mipi_phy_pll_pmul_t = 3;

pub const ra8_mipi_phy_pll_nfmul_t = u8;
pub const k_ra8_mipi_phy_nfmul_0_00: ra8_mipi_phy_pll_nfmul_t = 0;
pub const k_ra8_mipi_phy_nfmul_0_33: ra8_mipi_phy_pll_nfmul_t = 1;
pub const k_ra8_mipi_phy_nfmul_0_66: ra8_mipi_phy_pll_nfmul_t = 2;
pub const k_ra8_mipi_phy_nfmul_0_50: ra8_mipi_phy_pll_nfmul_t = 3;

pub const ra8_mipi_phy_event_t = u8;
pub const k_ra8_mipi_phy_event_ldo_ready: ra8_mipi_phy_event_t = 0;
pub const k_ra8_mipi_phy_event_ldo_lost: ra8_mipi_phy_event_t = 1;
pub const k_ra8_mipi_phy_event_pll_locked: ra8_mipi_phy_event_t = 2;
pub const k_ra8_mipi_phy_event_pll_lost: ra8_mipi_phy_event_t = 3;
pub const k_ra8_mipi_phy_event_status_chg: ra8_mipi_phy_event_t = 4;

pub const ra8_mipi_phy_state_t = u8;
pub const k_ra8_mipi_phy_state_off: ra8_mipi_phy_state_t = 0;
pub const k_ra8_mipi_phy_state_idle: ra8_mipi_phy_state_t = 1;
pub const k_ra8_mipi_phy_state_ldo_up: ra8_mipi_phy_state_t = 2;
pub const k_ra8_mipi_phy_state_pll_run: ra8_mipi_phy_state_t = 3;
pub const k_ra8_mipi_phy_state_run: ra8_mipi_phy_state_t = 4;
pub const k_ra8_mipi_phy_state_error: ra8_mipi_phy_state_t = 5;

pub const ra8_mipi_phy_dual_mode_t = u8;
pub const k_ra8_mipi_phy_dual_off: ra8_mipi_phy_dual_mode_t = 0;
pub const k_ra8_mipi_phy_dual_alternate: ra8_mipi_phy_dual_mode_t = 1;
pub const k_ra8_mipi_phy_dual_dsi_priority: ra8_mipi_phy_dual_mode_t = 2;
pub const k_ra8_mipi_phy_dual_csi_priority: ra8_mipi_phy_dual_mode_t = 3;

pub const ra8_mipi_phy_status_decoded_t = extern struct {
    ldo_ready: bool = false,
    pll_locked: bool = false,
    phy_ready: bool = false,
    raw: u32 = 0,
};

pub const ra8_mipi_phy_pll_t = extern struct {
    idiv: ra8_mipi_phy_pll_idiv_t = 0,
    pmul: ra8_mipi_phy_pll_pmul_t = 0,
    nfmul: ra8_mipi_phy_pll_nfmul_t = 0,
    nmul_int: u16 = 0,
};

pub const ra8_mipi_phy_timing_t = extern struct {
    tinit: u32 = 0,
    tclkprep: u8 = 0,
    tclksett: u8 = 0,
    tclkmiss: u8 = 0,
    thsprep: u8 = 0,
    thssett: u8 = 0,
    tclkzero: u8 = 0,
    tclkpre: u8 = 0,
    tclkpost: u8 = 0,
    tclktrl: u8 = 0,
    thszero: u8 = 0,
    thstrl: u8 = 0,
    thsexit: u8 = 0,
    tlpx: u8 = 0,
};

pub const ra8_mipi_phy_config_t = extern struct {
    mode: ra8_mipi_phy_mode_t = 0,
    pclka_mhz: u8 = 0,
    line_rate_mbps: u16 = 0,
    lane_count: ra8_mipi_phy_lane_count_t = 0,
    clk_mode: ra8_mipi_phy_clk_mode_t = 0,
    eotp: ra8_mipi_phy_eotp_t = 0,
    pll: ra8_mipi_phy_pll_t = .{},
    escdiv: u8 = 0,
    p_timing: [*c]const ra8_mipi_phy_timing_t = null,
};

pub const ra8_mipi_phy_event_fn_t = ?*const fn (?*anyopaque, ra8_mipi_phy_event_t, u32) callconv(.c) void;

pub extern fn ra8_mipi_phy_init(cfg: [*c]const ra8_mipi_phy_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_reset() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_recover_from_error(cfg: [*c]const ra8_mipi_phy_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_get_status(out_mask: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_is_ldo_stable() callconv(.c) bool;
pub extern fn ra8_mipi_phy_is_pll_locked() callconv(.c) bool;
pub extern fn ra8_mipi_phy_wait_ready() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_attach_handler(fn_cb: ra8_mipi_phy_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_dispatch() callconv(.c) void;
pub extern fn ra8_mipi_phy_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_exit_stop(cfg: [*c]const ra8_mipi_phy_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_ldo_enable() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_ldo_disable() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_pll_start() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_pll_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_set_lane_speed(pll: [*c]const ra8_mipi_phy_pll_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_switch_mode(mode: ra8_mipi_phy_mode_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_set_lane_count(count: ra8_mipi_phy_lane_count_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_get_lane_count() callconv(.c) ra8_mipi_phy_lane_count_t;
pub extern fn ra8_mipi_phy_set_lane_enable(lane: ra8_mipi_phy_lane_id_t, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_is_lane_enabled(lane: ra8_mipi_phy_lane_id_t) callconv(.c) bool;
pub extern fn ra8_mipi_phy_set_clock_mode(mode: ra8_mipi_phy_clk_mode_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_get_clock_mode() callconv(.c) ra8_mipi_phy_clk_mode_t;
pub extern fn ra8_mipi_phy_set_eotp(eotp: ra8_mipi_phy_eotp_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_get_eotp() callconv(.c) ra8_mipi_phy_eotp_t;
pub extern fn ra8_mipi_phy_set_pclka_freq(mhz: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_set_escape_divisor(escdiv: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_select_timing(mode: ra8_mipi_phy_mode_t, pclka_mhz: u8, rate_mbps: u16, out_timing: [*c]ra8_mipi_phy_timing_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_validate_pll_band(pll: [*c]const ra8_mipi_phy_pll_t, mosc_mhz: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_compute_pll_freq(pll: [*c]const ra8_mipi_phy_pll_t, mosc_mhz: u8, out_mhz: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_lookup_timing(mode: ra8_mipi_phy_mode_t, pclka_mhz: u8, rate_mbps: u16, out_timing: [*c]ra8_mipi_phy_timing_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_get_status_decoded(out: [*c]ra8_mipi_phy_status_decoded_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_get_state() callconv(.c) ra8_mipi_phy_state_t;
pub extern fn ra8_mipi_phy_get_active_mode() callconv(.c) ra8_mipi_phy_mode_t;
pub extern fn ra8_mipi_phy_set_dual_mode(mode: ra8_mipi_phy_dual_mode_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_get_dual_mode() callconv(.c) ra8_mipi_phy_dual_mode_t;
pub extern fn ra8_mipi_phy_dual_mode_can_acquire(requestor: ra8_mipi_phy_mode_t) callconv(.c) bool;
pub extern fn ra8_mipi_phy_set_pclka_freq_hz(hz: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_phy_compute_lane_rate_mbps(pll: [*c]const ra8_mipi_phy_pll_t, mosc_mhz: u8, out_mbps: [*c]u32) callconv(.c) ra8_err_t;

// ---- ra8_mstp_regs.h & ra8_mstp_internal.h ---------------------------------
pub extern fn ra8_mstp_id_reg(id: ra8_mstp_t) callconv(.c) ra8_mstp_reg_t;
pub extern fn ra8_mstp_id_bit(id: ra8_mstp_t) callconv(.c) u8;
pub extern fn priv_ra8_mstp_ns_mask_internal(reg: u8) callconv(.c) u32;

// ---- ra8_ofs.h -------------------------------------------------------------
pub const ra8_ofs_word_t = u8;
pub const k_ra8_ofs_word_ofs0: ra8_ofs_word_t = 0;
pub const k_ra8_ofs_word_ofs1: ra8_ofs_word_t = 1;
pub const k_ra8_ofs_word_ofs2: ra8_ofs_word_t = 2;
pub const k_ra8_ofs_word_ofs3: ra8_ofs_word_t = 3;
pub const k_ra8_ofs_word_count: ra8_ofs_word_t = 4;

pub const ra8_ofs_addr_t = usize;
pub const k_ra8_ofs0_addr: ra8_ofs_addr_t = 0x02C9_F040;
pub const k_ra8_ofs3_addr: ra8_ofs_addr_t = 0x12C9_F4C4;
pub const k_ra8_ofs3_sec_addr: ra8_ofs_addr_t = 0x02C9_F0C4;
pub const k_ra8_ofs3_sel_addr: ra8_ofs_addr_t = 0x02C9_F124;

// ---- ra8_pcntr.h -----------------------------------------------------------
pub inline fn ra8_pcntr_set_output(port: ra8_port_t, pin: ra8_pin_t, level: ra8_level_t) ra8_err_t {
    if (port > k_ra8_port_max) return k_ra8_err_gpio_invalid_port;
    if (pin > k_ra8_pin_max) return k_ra8_err_gpio_invalid_pin;
    const port_regs = soc.port.ra8_port(port) orelse return k_ra8_err_hw_unmapped;
    const pdr_mask: u32 = @as(u32, 1) << @as(u5, @intCast(pin));
    const podr_mask: u32 = pdr_mask << @as(u5, @intCast(soc.port.k_ra8_pcntr_high_half_shift));
    var pcntr1: u32 = port_regs.PCNTR1;
    pcntr1 |= pdr_mask;
    if (level == k_ra8_level_high) {
        pcntr1 |= podr_mask;
    } else {
        pcntr1 &= ~podr_mask;
    }
    port_regs.PCNTR1 = pcntr1;
    return k_ra8_ok;
}

pub inline fn ra8_pcntr_read(port: ra8_port_t, pin: ra8_pin_t, out_level: ?*ra8_level_t) ra8_err_t {
    const dst = out_level orelse return k_ra8_err_null_ptr;
    if (port > k_ra8_port_max) return k_ra8_err_gpio_invalid_port;
    if (pin > k_ra8_pin_max) return k_ra8_err_gpio_invalid_pin;
    const port_regs = soc.port.ra8_port(port) orelse return k_ra8_err_hw_unmapped;
    const pidr: u32 = port_regs.PCNTR2;
    const pin_mask: u32 = @as(u32, 1) << @as(u5, @intCast(pin));
    dst.* = if ((pidr & pin_mask) != 0) k_ra8_level_high else k_ra8_level_low;
    return k_ra8_ok;
}

// ---- ra8_pdg.h -------------------------------------------------------------
pub const ra8_pdg_edge_t = u8;
pub const k_ra8_pdg_edge_rising: ra8_pdg_edge_t = 0;
pub const k_ra8_pdg_edge_falling: ra8_pdg_edge_t = 1;

pub const ra8_pdg_pin_t = u8;
pub const k_ra8_pdg_pin_a: ra8_pdg_pin_t = 0;
pub const k_ra8_pdg_pin_b: ra8_pdg_pin_t = 1;

pub const ra8_pdg_status_t = u16;
pub const k_ra8_pdg_status_dll_locked: ra8_pdg_status_t = 0x0001;
pub const k_ra8_pdg_status_in_reset: ra8_pdg_status_t = 0x0002;
pub const k_ra8_pdg_status_frange_msk: ra8_pdg_status_t = 0x0300;

pub const ra8_pdg_count_dir_t = u8;
pub const k_ra8_pdg_dir_up: ra8_pdg_count_dir_t = 0;
pub const k_ra8_pdg_dir_down: ra8_pdg_count_dir_t = 1;

pub const ra8_pdg_wave_mode_t = u8;
pub const k_ra8_pdg_wave_saw: ra8_pdg_wave_mode_t = 0;
pub const k_ra8_pdg_wave_triangle: ra8_pdg_wave_mode_t = 1;

pub const ra8_pdg_config_t = extern struct {
    frange: ra8_pdg_frange_t = 0,
    channel_mask: u8 = 0,
    auto_tune: u8 = 0,
    gptclk_hz: u32 = 0,
};

pub const ra8_pdg_status_full_t = extern struct {
    dll_enabled: u8 = 0,
    in_reset: u8 = 0,
    frange: ra8_pdg_frange_t = 0,
    per_channel_bypass_off: [k_ra8_pdg_channel_count]u8 = @splat(0),
    per_channel_powered: [k_ra8_pdg_channel_count]u8 = @splat(0),
    raw_gtdlycr: u16 = 0,
    raw_gtdlycr2: u16 = 0,
};

pub const ra8_pdg_delay_entry_t = extern struct {
    channel: u8 = 0,
    pin: ra8_pdg_pin_t = 0,
    edge: ra8_pdg_edge_t = 0,
    code: u8 = 0,
};

pub const ra8_pdg_event_fn_t = ?*const fn (?*anyopaque) callconv(.c) void;

pub extern fn ra8_pdg_init(cfg: [*c]const ra8_pdg_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_set_delay(channel: u8, pin: ra8_pdg_pin_t, edge: ra8_pdg_edge_t, code: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_get_delay(channel: u8, pin: ra8_pdg_pin_t, edge: ra8_pdg_edge_t, out_code: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_set_delay_batch(entries: [*c]const ra8_pdg_delay_entry_t, count: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_delay_ns_to_code(delay_ns: u32, gptclk_hz: u32, frange: ra8_pdg_frange_t, out_code: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_exit_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_enter_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_channel_bypass_set(channel: u8, bypass: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_pin_disable(channel: u8, pin: ra8_pdg_pin_t) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_get_status(out: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_get_status_full(out: [*c]ra8_pdg_status_full_t) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_clear_status(mask: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_attach_handler(fn_cb: ra8_pdg_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_dispatch() callconv(.c) void;
pub extern fn ra8_pdg_pick_frange(gptclk_hz: u32, out: [*c]ra8_pdg_frange_t) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_set_frange(new_frange: ra8_pdg_frange_t) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_bind_gpt_channel(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_unbind_gpt_channel(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_check_constraints(mode: ra8_pdg_wave_mode_t, dir: ra8_pdg_count_dir_t, compare_match: u32, gtpr: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_required_write_ns(pclka_hz: u32, gptclk_hz: u32, out_ns: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_capture_start(buf: [*c]const ra8_pdg_delay_entry_t, len: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pdg_capture_stop() callconv(.c) ra8_err_t;

// ---- ra8_pdm.h -------------------------------------------------------------
pub const ra8_pdm_channel_t = u8;
pub const k_ra8_pdm_ch0: ra8_pdm_channel_t = 0;
pub const k_ra8_pdm_ch1: ra8_pdm_channel_t = 1;
pub const k_ra8_pdm_ch2: ra8_pdm_channel_t = 2;
pub const k_ra8_pdm_ch_count: ra8_pdm_channel_t = 3;

pub const ra8_pdm_coeff_count_t = u8;
pub const k_ra8_pdm_hpf_h_count: ra8_pdm_coeff_count_t = 2;
pub const k_ra8_pdm_comp_h_count: ra8_pdm_coeff_count_t = 11;
pub const k_ra8_pdm_lpf_h1_count: ra8_pdm_coeff_count_t = 20;

pub const ra8_pdm_channel_cfg_t = extern struct {
    sinc_order: u8 = 0,
    clock_div: u8 = 0,
    sinc_dec: u8 = 0,
    sinc_range: u8 = 0,
    data_shift: u8 = 0,
    edge: u8 = 0,
    hpf_shift: u8 = 0,
    cf_shift: u8 = 0,
    lpf_shift: u8 = 0,
    rx_threshold: u8 = 0,
    hpf_s0: u16 = 0,
    hpf_k1: u16 = 0,
    hpf_h: [k_ra8_pdm_hpf_h_count]u16 = @splat(0),
    comp_h: [k_ra8_pdm_comp_h_count]u16 = @splat(0),
    lpf_h0: u16 = 0,
    lpf_h1: [k_ra8_pdm_lpf_h1_count]u16 = @splat(0),
};

pub const ra8_pdm_data_callback_t = ?*const fn (?*anyopaque, [*c]const i32, u32) callconv(.c) void;

pub extern fn ra8_pdm_init() callconv(.c) ra8_err_t;
pub extern fn ra8_pdm_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_pdm_configure(ch: u8, cfg: [*c]const ra8_pdm_channel_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_pdm_start(ch: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pdm_read_enable(ch: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pdm_read(ch: u8, out: [*c]i32, max: u32, out_count: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_pdm_stream_enable(ch: u8, callback: ra8_pdm_data_callback_t, ctx: ?*anyopaque, priority: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pdm_stream_disable(ch: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pdm_stop(ch: u8) callconv(.c) ra8_err_t;

pub const fw_audio_source_pdm_cfg_t = extern struct {
    pdm: ra8_pdm_channel_cfg_t = .{},
    sample_rate_hz: u32 = 0,
    samples_per_frame: u32 = 0,
    settle_ms: u32 = 0,
    discard_samples: u32 = 0,
    poll_attempts: u32 = 0,
    channel: u8 = 0,
    valid_bits: u8 = 0,
    irq_priority: u8 = 0,
};

pub const fw_audio_source_pdm_state_t = extern struct {
    info: fw_audio_source_info_t = .{},
    poll_attempts: u32 = 0,
    stream_data: ?*anyopaque = null,
    stream_callback: fw_audio_frame_callback_t = null,
    stream_ctx: ?*anyopaque = null,
    stream_filled: u32 = 0,
    stream_timestamp_ms: u32 = 0,
    channel: u8 = 0,
    irq_priority: u8 = 0,
    initialized: bool = false,
    streaming: bool = false,
};

pub extern fn fw_audio_source_pdm_init(source: [*c]fw_audio_source_t, state: [*c]fw_audio_source_pdm_state_t, cfg: [*c]const fw_audio_source_pdm_cfg_t) callconv(.c) ra8_err_t;

// ---- ra8_poeg.h ------------------------------------------------------------
pub const ra8_poeg_status_mask_t = u32;
pub const k_ra8_poeg_status_none: ra8_poeg_status_mask_t = 0x0000_0000;
pub const k_ra8_poeg_status_pidf: ra8_poeg_status_mask_t = 0x0000_0001;
pub const k_ra8_poeg_status_iocf: ra8_poeg_status_mask_t = 0x0000_0002;
pub const k_ra8_poeg_status_ovrf: ra8_poeg_status_mask_t = 0x0000_0004;
pub const k_ra8_poeg_status_ssf: ra8_poeg_status_mask_t = 0x0000_0008;
pub const k_ra8_poeg_status_st: ra8_poeg_status_mask_t = 0x0001_0000;

pub const ra8_poeg_enable_mask_t = u32;
pub const k_ra8_poeg_en_pide: ra8_poeg_enable_mask_t = 0x0000_0010;
pub const k_ra8_poeg_en_iocen: ra8_poeg_enable_mask_t = 0x0000_0020;
pub const k_ra8_poeg_en_osten: ra8_poeg_enable_mask_t = 0x0000_0040;
pub const k_ra8_poeg_en_inv: ra8_poeg_enable_mask_t = 0x1000_0000;

pub const ra8_poeg_cfg_t = extern struct {
    enable_pin: bool = false,
    enable_ioc: bool = false,
    enable_osc_stop: bool = false,
    invert_input: bool = false,
};

pub const ra8_poeg_event_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub extern fn ra8_poeg_init(group: u8, cfg: [*c]const ra8_poeg_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_poeg_deinit(group: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_poeg_trigger_stop(group: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_poeg_get_status(group: u8, out_mask: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_poeg_clear_status(group: u8, mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_poeg_attach_handler(group: u8, fn_cb: ra8_poeg_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_poeg_enter_stop(group: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_poeg_exit_stop(group: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_poeg_dispatch(group: u8) callconv(.c) void;

// ---- ra8_pwr.h -------------------------------------------------------------
pub const ra8_pwr_wupen_reg_t = u8;
pub const k_ra8_pwr_wupen_reg_0: ra8_pwr_wupen_reg_t = 0;
pub const k_ra8_pwr_wupen_reg_1: ra8_pwr_wupen_reg_t = 1;

pub const ra8_pwr_wake_t = u16;
pub const k_ra8_pwr_wake_irq0: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8);
pub const k_ra8_pwr_wake_irq1: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 1;
pub const k_ra8_pwr_wake_irq2: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 2;
pub const k_ra8_pwr_wake_irq3: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 3;
pub const k_ra8_pwr_wake_irq4: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 4;
pub const k_ra8_pwr_wake_irq5: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 5;
pub const k_ra8_pwr_wake_irq6: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 6;
pub const k_ra8_pwr_wake_irq7: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 7;
pub const k_ra8_pwr_wake_iwdt: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 16;
pub const k_ra8_pwr_wake_lvd1: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 18;
pub const k_ra8_pwr_wake_lvd2: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 19;
pub const k_ra8_pwr_wake_rtc_alarm: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 24;
pub const k_ra8_pwr_wake_rtc_period: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 25;
pub const k_ra8_pwr_wake_usbhs_resume: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 26;
pub const k_ra8_pwr_wake_usbfs_resume: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 27;
pub const k_ra8_pwr_wake_agt0: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_1) << 8);
pub const k_ra8_pwr_wake_agt1: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_1) << 8) | 1;
pub const k_ra8_pwr_wake_ulpt0: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_1) << 8) | 2;
pub const k_ra8_pwr_wake_ulpt1: ra8_pwr_wake_t = (@as(u16, k_ra8_pwr_wupen_reg_1) << 8) | 3;

pub extern fn ra8_pwr_init() callconv(.c) ra8_err_t;
pub extern fn ra8_pwr_module_request(id: ra8_mstp_t) callconv(.c) ra8_err_t;
pub extern fn ra8_pwr_module_release(id: ra8_mstp_t) callconv(.c) ra8_err_t;
pub extern fn ra8_pwr_set_wake_source(source: ra8_pwr_wake_t) callconv(.c) ra8_err_t;
pub extern fn ra8_pwr_clear_wake_source(source: ra8_pwr_wake_t) callconv(.c) ra8_err_t;
pub extern fn ra8_pwr_wake_source_is_enabled(source: ra8_pwr_wake_t, out_enabled: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn ra8_pwr_enter_sleep() callconv(.c) void;
pub extern fn ra8_pwr_enter_software_standby() callconv(.c) ra8_err_t;
pub extern fn ra8_pwr_get_clock_hz(id: ra8_clock_id_t, out_hz: [*c]u32) callconv(.c) ra8_err_t;

// ---- ra8_register_guard.h --------------------------------------------------
pub const ra8_register_guard_t = extern struct {
    saved_primask: u32 = 0,
};

pub inline fn ra8_register_guard_enter(guard: *ra8_register_guard_t) void {
    guard.saved_primask = 0;
}

pub inline fn ra8_register_guard_exit(guard: *const ra8_register_guard_t) void {
    _ = guard;
}

// ---- ra8_register_protection.h ---------------------------------------------
pub inline fn ra8_prot_scope_begin(unlock_val: u16) u32 {
    soc.system.ra8_sys_prcr().* = unlock_val;
    return 1;
}

pub inline fn ra8_prot_scope_end() u32 {
    soc.system.ra8_sys_prcr_lock_all();
    return 0;
}

// ---- ra8_reset.h -----------------------------------------------------------
pub const ra8_reset_cause_t = u8;
pub const k_ra8_reset_cause_unknown: ra8_reset_cause_t = 0;
pub const k_ra8_reset_cause_power_on: ra8_reset_cause_t = 1;
pub const k_ra8_reset_cause_lvd0: ra8_reset_cause_t = 2;
pub const k_ra8_reset_cause_lvd1: ra8_reset_cause_t = 3;
pub const k_ra8_reset_cause_lvd2: ra8_reset_cause_t = 4;
pub const k_ra8_reset_cause_lvd4: ra8_reset_cause_t = 5;
pub const k_ra8_reset_cause_lvd5: ra8_reset_cause_t = 6;
pub const k_ra8_reset_cause_deep_sw_standby: ra8_reset_cause_t = 7;
pub const k_ra8_reset_cause_core_voltage: ra8_reset_cause_t = 8;
pub const k_ra8_reset_cause_overcurrent: ra8_reset_cause_t = 9;
pub const k_ra8_reset_cause_temperature: ra8_reset_cause_t = 10;
pub const k_ra8_reset_cause_iwdt: ra8_reset_cause_t = 11;
pub const k_ra8_reset_cause_wdt0: ra8_reset_cause_t = 12;
pub const k_ra8_reset_cause_software: ra8_reset_cause_t = 13;
pub const k_ra8_reset_cause_lockup0: ra8_reset_cause_t = 14;
pub const k_ra8_reset_cause_local_memory0: ra8_reset_cause_t = 15;
pub const k_ra8_reset_cause_bus_peripheral_mpu: ra8_reset_cause_t = 16;
pub const k_ra8_reset_cause_common_memory: ra8_reset_cause_t = 17;
pub const k_ra8_reset_cause_wdt1: ra8_reset_cause_t = 18;
pub const k_ra8_reset_cause_lockup1: ra8_reset_cause_t = 19;
pub const k_ra8_reset_cause_local_memory1: ra8_reset_cause_t = 20;
pub const k_ra8_reset_cause_network: ra8_reset_cause_t = 21;
pub const k_ra8_reset_cause_warm_start: ra8_reset_cause_t = 22;

pub const ra8_reset_raw_t = extern struct {
    rstsr0: u8 = 0,
    rstsr1: u32 = 0,
    rstsr2: u8 = 0,
    rstsr3: u8 = 0,
};

pub const ra8_reset_source_t = u8;
pub const k_ra8_reset_source_iwdt: ra8_reset_source_t = 0;
pub const k_ra8_reset_source_wdt0: ra8_reset_source_t = 1;
pub const k_ra8_reset_source_sw: ra8_reset_source_t = 2;
pub const k_ra8_reset_source_clu0: ra8_reset_source_t = 3;
pub const k_ra8_reset_source_lm0: ra8_reset_source_t = 4;
pub const k_ra8_reset_source_cm: ra8_reset_source_t = 5;
pub const k_ra8_reset_source_bus: ra8_reset_source_t = 6;
pub const k_ra8_reset_source_wdt1: ra8_reset_source_t = 7;
pub const k_ra8_reset_source_clu1: ra8_reset_source_t = 8;
pub const k_ra8_reset_source_lm1: ra8_reset_source_t = 9;
pub const k_ra8_reset_source_pvd1: ra8_reset_source_t = 10;
pub const k_ra8_reset_source_pvd2: ra8_reset_source_t = 11;
pub const k_ra8_reset_source_count: ra8_reset_source_t = 12;

pub extern fn ra8_reset_init() callconv(.c) ra8_err_t;
pub extern fn ra8_reset_test_only_reset_state() callconv(.c) void;
pub extern fn ra8_reset_get_cause(out: [*c]ra8_reset_cause_t) callconv(.c) ra8_err_t;
pub extern fn ra8_reset_get_raw(out: [*c]ra8_reset_raw_t) callconv(.c) ra8_err_t;
pub extern fn ra8_reset_clear_cause(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_reset_get_attribution(out: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_reset_software_reset() callconv(.c) void;
pub extern fn ra8_reset_set_source_mask(source: ra8_reset_source_t, disable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_reset_get_source_mask(source: ra8_reset_source_t, disabled: [*c]bool) callconv(.c) ra8_err_t;

// ---- ra8_sau.h -------------------------------------------------------------
pub const ra8_sau_attr_t = u8;
pub const k_ra8_sau_attr_ns: ra8_sau_attr_t = 0;
pub const k_ra8_sau_attr_nsc: ra8_sau_attr_t = 1;

pub const ra8_sau_size_limits_t = u32;
pub const k_ra8_sau_region_granule: ra8_sau_size_limits_t = 32;

pub const ra8_sau_region_t = extern struct {
    base: usize = 0,
    size: u32 = 0,
    attr: ra8_sau_attr_t = 0,
};

pub const ra8_sau_cfg_t = extern struct {
    regions: [*c]const ra8_sau_region_t = null,
    region_count: u8 = 0,
    all_ns: bool = false,
};

pub const ra8_sau_boot_layout_t = u8;
pub const k_ra8_sau_boot_region_count: ra8_sau_boot_layout_t = 4;

pub extern fn ra8_sau_configure(cfg: [*c]const ra8_sau_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sau_set_region(region: u8, region_cfg: [*c]const ra8_sau_region_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sau_enable() callconv(.c) ra8_err_t;
pub extern fn ra8_sau_disable() callconv(.c) ra8_err_t;
pub extern fn ra8_sau_is_enabled() callconv(.c) bool;
pub extern fn ra8_sau_region_count() callconv(.c) u8;
pub extern fn ra8_sau_boot_map() callconv(.c) [*c]const ra8_sau_cfg_t;
pub extern fn ra8_sau_apply_boot_map() callconv(.c) ra8_err_t;

// ---- ra8_scb.h -------------------------------------------------------------
pub const ra8_scb_fault_status_t = extern struct {
    cfsr: u32 = 0,
    hfsr: u32 = 0,
    dfsr: u32 = 0,
    mmfar: u32 = 0,
    bfar: u32 = 0,
    afsr: u32 = 0,
    sfsr: u32 = 0,
    sfar: u32 = 0,
};

pub extern fn ra8_scb_read_fault_status(out: [*c]ra8_scb_fault_status_t) callconv(.c) ra8_err_t;
pub extern fn ra8_scb_set_vtor(base: usize) callconv(.c) void;
pub extern fn ra8_scb_get_vtor() callconv(.c) usize;
pub extern fn ra8_scb_trace_enabled() callconv(.c) bool;
pub extern fn ra8_scb_trace_enable() callconv(.c) void;

// ---- ra8_sci.h -------------------------------------------------------------
pub const ra8_sci_parity_t = u8;
pub const k_ra8_sci_parity_none: ra8_sci_parity_t = 0;
pub const k_ra8_sci_parity_even: ra8_sci_parity_t = 1;
pub const k_ra8_sci_parity_odd: ra8_sci_parity_t = 2;

pub const ra8_sci_stop_bits_t = u8;
pub const k_ra8_sci_stop_1: ra8_sci_stop_bits_t = 0;
pub const k_ra8_sci_stop_2: ra8_sci_stop_bits_t = 1;

pub const ra8_sci_data_bits_t = u8;
pub const k_ra8_sci_data_7: ra8_sci_data_bits_t = 7;
pub const k_ra8_sci_data_8: ra8_sci_data_bits_t = 8;

pub const ra8_sci_cfg_t = extern struct {
    baud: u32 = 0,
    data_bits: ra8_sci_data_bits_t = 0,
    parity: ra8_sci_parity_t = 0,
    stop_bits: ra8_sci_stop_bits_t = 0,
    pclk_hz: u32 = 0,
};

pub const ra8_sci_err_mask_t = u8;
pub const k_ra8_sci_err_none: ra8_sci_err_mask_t = 0x00;
pub const k_ra8_sci_err_overrun: ra8_sci_err_mask_t = 0x01;
pub const k_ra8_sci_err_framing: ra8_sci_err_mask_t = 0x02;
pub const k_ra8_sci_err_parity: ra8_sci_err_mask_t = 0x04;

pub const ra8_sci_rx_fn_t = ?*const fn (?*anyopaque, u8) callconv(.c) void;
pub const ra8_sci_tx_fn_t = ?*const fn (?*anyopaque, [*c]u8) callconv(.c) bool;

pub const ra8_sci_dir_t = u8;
pub const k_ra8_sci_dir_tx: ra8_sci_dir_t = 0x01;
pub const k_ra8_sci_dir_rx: ra8_sci_dir_t = 0x02;
pub const k_ra8_sci_dir_both: ra8_sci_dir_t = 0x03;

pub extern fn ra8_sci_init(channel: u8, cfg: [*c]const ra8_sci_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_putc_polling(channel: u8, byte: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_getc_polling(channel: u8, out_byte: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_write_polling(channel: u8, data: [*c]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_flush(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_attach_rx_handler(channel: u8, fn_cb: ra8_sci_rx_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_attach_tx_handler(channel: u8, fn_cb: ra8_sci_tx_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_get_errors(channel: u8, out_mask: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_clear_errors(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_set_baud(channel: u8, baud: u32, pclk_hz: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_enter_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_exit_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_write(channel: u8, data: [*c]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_read(channel: u8, buf: [*c]u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_abort(channel: u8, direction: ra8_sci_dir_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_read_stop(channel: u8, remaining: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_baud_calculate(baud: u32, pclk_hz: u32, brr_out: [*c]u16, clk_div_out: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_receive_suspend(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_receive_resume(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_write_dma(channel: u8, data: [*c]const u8, len: u16, on_complete: ra8_dma_complete_fn_t, ctx: ?*anyopaque, out_dma_channel: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_read_dma(channel: u8, out_buf: [*c]u8, len: u16, on_complete: ra8_dma_complete_fn_t, ctx: ?*anyopaque, out_dma_channel: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_dispatch_txi(channel: u8) callconv(.c) void;
pub extern fn ra8_sci_dispatch_rxi(channel: u8) callconv(.c) void;
pub extern fn ra8_sci_dispatch_eri(channel: u8) callconv(.c) void;

// ---- ra8_sci_lin.h ---------------------------------------------------------
pub const ra8_sci_lin_limits_t = u8;
pub const k_ra8_sci_lin_id_max: ra8_sci_lin_limits_t = 0x3F;

pub const ra8_sci_lin_timer_clk_t = u8;
pub const k_ra8_sci_lin_clk_div4: ra8_sci_lin_timer_clk_t = 1;
pub const k_ra8_sci_lin_clk_div16: ra8_sci_lin_timer_clk_t = 2;
pub const k_ra8_sci_lin_clk_div64: ra8_sci_lin_timer_clk_t = 3;

pub const ra8_sci_lin_role_t = u8;
pub const k_ra8_sci_lin_role_commander: ra8_sci_lin_role_t = 0;
pub const k_ra8_sci_lin_role_responder: ra8_sci_lin_role_t = 1;

pub const ra8_sci_lin_checksum_mode_t = u8;
pub const k_ra8_sci_lin_checksum_classic: ra8_sci_lin_checksum_mode_t = 0;
pub const k_ra8_sci_lin_checksum_enhanced: ra8_sci_lin_checksum_mode_t = 1;

pub const ra8_sci_lin_cfg_t = extern struct {
    uart: ra8_sci_cfg_t = .{},
    role: ra8_sci_lin_role_t = 0,
    timer_clk: ra8_sci_lin_timer_clk_t = 0,
    break_field_len: u16 = 0,
};

pub extern fn ra8_sci_lin_init(channel: u8, cfg: [*c]const ra8_sci_lin_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_lin_send_break(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_lin_send_header(channel: u8, id: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_lin_break_detected(channel: u8, out_detected: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_lin_wait_break(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_lin_clear_status(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_lin_send_response(channel: u8, mode: ra8_sci_lin_checksum_mode_t, pid: u8, data: [*c]const u8, len: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_lin_read_response(channel: u8, out_data: [*c]u8, len: u8, out_checksum: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_lin_check_header(sync: u8, pid: u8, out_id: [*c]u8, out_valid: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_lin_check_response(mode: ra8_sci_lin_checksum_mode_t, pid: u8, data: [*c]const u8, len: u8, received: u8, out_valid: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_lin_pid(id: u8) callconv(.c) u8;
pub extern fn ra8_sci_lin_checksum(mode: ra8_sci_lin_checksum_mode_t, pid: u8, data: [*c]const u8, len: u8, out_checksum: [*c]u8) callconv(.c) ra8_err_t;

// ---- ra8_spi.h & ra8_sci_spi.h ---------------------------------------------
pub const ra8_spi_mode_t = u8;
pub const k_ra8_spi_mode_0: ra8_spi_mode_t = 0;
pub const k_ra8_spi_mode_1: ra8_spi_mode_t = 1;
pub const k_ra8_spi_mode_2: ra8_spi_mode_t = 2;
pub const k_ra8_spi_mode_3: ra8_spi_mode_t = 3;

pub const ra8_spi_bit_width_t = u8;
pub const k_ra8_spi_width_8: ra8_spi_bit_width_t = 7;
pub const k_ra8_spi_width_16: ra8_spi_bit_width_t = 15;
pub const k_ra8_spi_width_32: ra8_spi_bit_width_t = 31;

pub const ra8_spi_cfg_t = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: ra8_spi_mode_t = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

pub const ra8_spi_err_mask_t = u8;
pub const k_ra8_spi_err_none: ra8_spi_err_mask_t = 0x00;
pub const k_ra8_spi_err_overrun: ra8_spi_err_mask_t = 0x01;
pub const k_ra8_spi_err_mode: ra8_spi_err_mask_t = 0x02;
pub const k_ra8_spi_err_parity: ra8_spi_err_mask_t = 0x04;
pub const k_ra8_spi_err_underrun: ra8_spi_err_mask_t = 0x08;

pub const ra8_spi_complete_fn_t = ?*const fn (?*anyopaque, u8) callconv(.c) void;

pub extern fn ra8_spi_init(channel: u8, cfg: [*c]const ra8_spi_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_controller_init(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_xfer8(channel: u8, tx: u8, rx: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_write(channel: u8, tx: ?*const anyopaque, len: u32, bit_width: ra8_spi_bit_width_t) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_read(channel: u8, rx: ?*anyopaque, len: u32, bit_width: ra8_spi_bit_width_t) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_write_read(channel: u8, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, bit_width: ra8_spi_bit_width_t) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_set_clock(channel: u8, baud_hz: u32, pclka_hz: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_get_errors(channel: u8, out_mask: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_clear_errors(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_attach_transfer_handler(channel: u8, fn_cb: ra8_spi_complete_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_enter_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_exit_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_b_target_init(channel: u8, cfg: [*c]const ra8_spi_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_b_target_xfer(channel: u8, tx: u8, rx: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_write_dma(channel: u8, data: [*c]const u8, len: u16, on_complete: ra8_dma_complete_fn_t, ctx: ?*anyopaque, out_dma_channel: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_read_dma(channel: u8, out_buf: [*c]u8, len: u16, on_complete: ra8_dma_complete_fn_t, ctx: ?*anyopaque, out_dma_channel: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_dispatch_spti(channel: u8) callconv(.c) void;
pub extern fn ra8_spi_dispatch_spri(channel: u8) callconv(.c) void;
pub extern fn ra8_spi_dispatch_spei(channel: u8) callconv(.c) void;

pub const ra8_sci_spi_cfg_t = extern struct {
    baud_hz: u32 = 0,
    pclk_hz: u32 = 0,
    mode: ra8_spi_mode_t = 0,
    lsb_first: bool = false,
};

pub extern fn ra8_sci_spi_init(channel: u8, cfg: [*c]const ra8_sci_spi_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_spi_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_spi_set_clock(channel: u8, baud_hz: u32, pclk_hz: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_spi_xfer8(channel: u8, tx: u8, rx: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_spi_xfer(channel: u8, tx: [*c]const u8, rx: [*c]u8, len: u32) callconv(.c) ra8_err_t;

// ---- ra8_sdhi.h ------------------------------------------------------------
pub const ra8_sdhi_event_fn_t = ?*const fn (?*anyopaque, u8, u32) callconv(.c) void;

pub const ra8_sdhi_bus_width_t = u8;
pub const k_ra8_sdhi_bus_width_unset: ra8_sdhi_bus_width_t = 0;
pub const k_ra8_sdhi_bus_width_1bit: ra8_sdhi_bus_width_t = 1;
pub const k_ra8_sdhi_bus_width_4bit: ra8_sdhi_bus_width_t = 4;
pub const k_ra8_sdhi_bus_width_8bit: ra8_sdhi_bus_width_t = 8;

pub extern fn ra8_sdhi_init(instance: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sdhi_send_command(instance: u8, cmd: u32, arg: u32, out_rsp: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sdhi_set_clock(instance: u8, divider: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sdhi_set_bus_width(instance: u8, width: ra8_sdhi_bus_width_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sdhi_set_bus_width_4bit(instance: u8, rca: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_sdhi_set_bus_width_8bit(instance: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sdhi_deinit(instance: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sdhi_get_status(instance: u8, out_mask: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sdhi_clear_status(instance: u8, mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sdhi_attach_handler(fn_cb: ra8_sdhi_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_sdhi_dispatch(instance: u8) callconv(.c) void;
pub extern fn ra8_sdhi_enter_stop(instance: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sdhi_exit_stop(instance: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sdhi_read_block(instance: u8, lba: u32, buf: [*c]u8, block_count: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sdhi_write_block(instance: u8, lba: u32, buf: [*c]const u8, block_count: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sdhi_attach_dma(instance: u8, enable: u8) callconv(.c) ra8_err_t;

// ---- ra8_systick.h ---------------------------------------------------------
pub const ra8_systick_limit_t = u32;
pub const k_ra8_systick_rvr_max: ra8_systick_limit_t = 0x00FF_FFFF;

pub const ra8_systick_clock_source_t = u8;
pub const k_ra8_systick_clk_external: ra8_systick_clock_source_t = 0;
pub const k_ra8_systick_clk_cpu: ra8_systick_clock_source_t = 1;

pub extern fn ra8_systick_reload_for(cpu_hz: u32, tick_hz: u32, out_reload: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_systick_configure(reload: u32, src: ra8_systick_clock_source_t, tick_irq: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_systick_set_reload(reload: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_systick_current_value() callconv(.c) u32;
pub extern fn ra8_dwt_cyccnt_enable() callconv(.c) void;
pub extern fn ra8_dwt_cyccnt_reset() callconv(.c) void;
pub extern fn ra8_dwt_cyccnt_read() callconv(.c) u32;

// ---- ra8_tz_partition.h & ra8_tz_psar.h ------------------------------------
pub const ra8_tz_partition_limits_t = u32;
pub const k_ra8_tz_partition_sram_bank_count: ra8_tz_partition_limits_t = 4;
pub const k_ra8_tz_partition_sram_granule: ra8_tz_partition_limits_t = 0x2000;

pub const ra8_tz_partition_t = extern struct {
    sau_regions: [*c]const ra8_sau_region_t = null,
    sram_boundary: [*c]const u32 = null,
    sau_region_count: u8 = 0,
    sau_all_ns: bool = false,
};

pub extern fn ra8_tz_partition_validate(partition: [*c]const ra8_tz_partition_t) callconv(.c) ra8_err_t;
pub extern fn ra8_tz_partition_apply(partition: [*c]const ra8_tz_partition_t) callconv(.c) ra8_err_t;
pub extern fn ra8_tz_partition_board_map() callconv(.c) [*c]const ra8_tz_partition_t;

pub const ra8_tz_psar_limits_t = u32;
pub const k_ra8_tz_psar_readback_spins: ra8_tz_psar_limits_t = 1000;

pub extern fn ra8_tz_psar_set_ns(psar_addr: usize, ns_mask: u32, out_seen: [*c]u32) callconv(.c) ra8_err_t;

// ---- ra8_usb_device.h, ra8_usb_host.h, ra8_usb_hcdc.h ----------------------
pub const ra8_usb_speed_t = u8;
pub const k_ra8_usb_speed_fs: ra8_usb_speed_t = 0;
pub const k_ra8_usb_speed_hs: ra8_usb_speed_t = 1;

pub const ra8_usb_setup_t = extern struct {
    bm_request_type: u8 = 0,
    b_request: u8 = 0,
    w_value: u16 = 0,
    w_index: u16 = 0,
    w_length: u16 = 0,
};

pub extern fn ra8_usb_host_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_host_deinit(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_host_bus_reset(speed: ra8_usb_speed_t, assert_reset: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_host_set_uact(speed: ra8_usb_speed_t, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_host_setup_request(speed: ra8_usb_speed_t, setup: [*c]const ra8_usb_setup_t) callconv(.c) ra8_err_t;

pub const ra8_usb_hcdc_pipe_t = u8;
pub const k_ra8_hcdc_pipe_bulk_in: ra8_usb_hcdc_pipe_t = 1;
pub const k_ra8_hcdc_pipe_bulk_out: ra8_usb_hcdc_pipe_t = 2;
pub const k_ra8_hcdc_pipe_intr_in: ra8_usb_hcdc_pipe_t = 6;

pub const ra8_usb_hcdc_packet_t = u16;
pub const k_ra8_hcdc_bulk_max_packet_fs: ra8_usb_hcdc_packet_t = 64;
pub const k_ra8_hcdc_bulk_max_packet_hs: ra8_usb_hcdc_packet_t = 512;
pub const k_ra8_hcdc_intr_max_packet: ra8_usb_hcdc_packet_t = 8;

pub const ra8_usb_hcdc_class_t = u8;
pub const k_ra8_hcdc_class_comms: ra8_usb_hcdc_class_t = 0x02;
pub const k_ra8_hcdc_subclass_acm: ra8_usb_hcdc_class_t = 0x02;
pub const k_ra8_hcdc_protocol_at_v25: ra8_usb_hcdc_class_t = 0x01;
pub const k_ra8_hcdc_class_data: ra8_usb_hcdc_class_t = 0x0A;
pub const k_ra8_hcdc_subclass_zero: ra8_usb_hcdc_class_t = 0x00;
pub const k_ra8_hcdc_protocol_zero: ra8_usb_hcdc_class_t = 0x00;

pub const ra8_usb_hcdc_request_t = u8;
pub const k_ra8_hcdc_req_set_line_coding: ra8_usb_hcdc_request_t = 0x20;
pub const k_ra8_hcdc_req_get_line_coding: ra8_usb_hcdc_request_t = 0x21;
pub const k_ra8_hcdc_req_set_control_line_state: ra8_usb_hcdc_request_t = 0x22;

pub const ra8_usb_hcdc_parity_t = u8;
pub const k_ra8_hcdc_parity_none: ra8_usb_hcdc_parity_t = 0;
pub const k_ra8_hcdc_parity_odd: ra8_usb_hcdc_parity_t = 1;
pub const k_ra8_hcdc_parity_even: ra8_usb_hcdc_parity_t = 2;
pub const k_ra8_hcdc_parity_mark: ra8_usb_hcdc_parity_t = 3;
pub const k_ra8_hcdc_parity_space: ra8_usb_hcdc_parity_t = 4;

pub const ra8_usb_hcdc_stop_bits_t = u8;
pub const k_ra8_hcdc_stop_1: ra8_usb_hcdc_stop_bits_t = 0;
pub const k_ra8_hcdc_stop_1_5: ra8_usb_hcdc_stop_bits_t = 1;
pub const k_ra8_hcdc_stop_2: ra8_usb_hcdc_stop_bits_t = 2;

pub const ra8_usb_hcdc_device_t = extern struct {
    device_address: u8 = 0,
    bulk_in_ep: u8 = 0,
    bulk_out_ep: u8 = 0,
    intr_in_ep: u8 = 0,
    bulk_in_max_packet: u16 = 0,
    bulk_out_max_packet: u16 = 0,
    vendor_id: u16 = 0,
    product_id: u16 = 0,
};

pub const ra8_usb_hcdc_attach_fn_t = ?*const fn (?*anyopaque, [*c]const ra8_usb_hcdc_device_t) callconv(.c) void;

pub extern fn ra8_usb_hcdc_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hcdc_close() callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hcdc_attach_callback(on_attach: ra8_usb_hcdc_attach_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hcdc_send(data: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hcdc_recv(out_buf: [*c]u8, max_len: u16, got_len: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hcdc_set_line_coding(baud: u32, parity: ra8_usb_hcdc_parity_t, stop_bits: ra8_usb_hcdc_stop_bits_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hcdc_step() callconv(.c) ra8_err_t;

// ---- ra8_wdt.h -------------------------------------------------------------
pub const ra8_wdt_clock_div_t = u8;
pub const k_ra8_wdt_clkdiv_4: ra8_wdt_clock_div_t = 0x1;
pub const k_ra8_wdt_clkdiv_64: ra8_wdt_clock_div_t = 0x4;
pub const k_ra8_wdt_clkdiv_128: ra8_wdt_clock_div_t = 0xF;
pub const k_ra8_wdt_clkdiv_512: ra8_wdt_clock_div_t = 0x6;
pub const k_ra8_wdt_clkdiv_2048: ra8_wdt_clock_div_t = 0x7;
pub const k_ra8_wdt_clkdiv_8192: ra8_wdt_clock_div_t = 0x8;

pub const ra8_wdt_timeout_sel_t = u8;
pub const k_ra8_wdt_timeout_1024: ra8_wdt_timeout_sel_t = 0x0;
pub const k_ra8_wdt_timeout_4096: ra8_wdt_timeout_sel_t = 0x1;
pub const k_ra8_wdt_timeout_8192: ra8_wdt_timeout_sel_t = 0x2;
pub const k_ra8_wdt_timeout_16384: ra8_wdt_timeout_sel_t = 0x3;

pub const ra8_wdt_window_start_t = u8;
pub const k_ra8_wdt_window_start_25: ra8_wdt_window_start_t = 0x0;
pub const k_ra8_wdt_window_start_50: ra8_wdt_window_start_t = 0x1;
pub const k_ra8_wdt_window_start_75: ra8_wdt_window_start_t = 0x2;
pub const k_ra8_wdt_window_start_100: ra8_wdt_window_start_t = 0x3;

pub const ra8_wdt_window_end_t = u8;
pub const k_ra8_wdt_window_end_75: ra8_wdt_window_end_t = 0x0;
pub const k_ra8_wdt_window_end_50: ra8_wdt_window_end_t = 0x1;
pub const k_ra8_wdt_window_end_25: ra8_wdt_window_end_t = 0x2;
pub const k_ra8_wdt_window_end_0: ra8_wdt_window_end_t = 0x3;

pub const ra8_wdt_reset_ctrl_t = u8;
pub const k_ra8_wdt_on_expiry_nmi: ra8_wdt_reset_ctrl_t = 0;
pub const k_ra8_wdt_on_expiry_reset: ra8_wdt_reset_ctrl_t = 1;

pub const ra8_wdt_stop_ctrl_t = u8;
pub const k_ra8_wdt_sleep_keep_count: ra8_wdt_stop_ctrl_t = 0;
pub const k_ra8_wdt_sleep_stop_count: ra8_wdt_stop_ctrl_t = 1;

pub const ra8_wdt_ofs_strt_t = u8;
pub const k_ra8_wdt_ofs_strt_auto: ra8_wdt_ofs_strt_t = 0;
pub const k_ra8_wdt_ofs_strt_register: ra8_wdt_ofs_strt_t = 1;

pub const ra8_wdt_status_mask_t = u16;
pub const k_ra8_wdt_status_none: ra8_wdt_status_mask_t = 0x0000;
pub const k_ra8_wdt_status_underflow: ra8_wdt_status_mask_t = k_ra8_wdt_sr_undff;
pub const k_ra8_wdt_status_refresh: ra8_wdt_status_mask_t = k_ra8_wdt_sr_refef;

pub const ra8_wdt_subs_count_t = u8;
pub const k_ra8_wdt_max_subs: ra8_wdt_subs_count_t = 6;

pub const ra8_wdt_clear_timeout_t = u32;
pub const k_ra8_wdt_clear_max_polls: ra8_wdt_clear_timeout_t = 0x4000;

pub const ra8_wdt_cfg_t = extern struct {
    timeout: ra8_wdt_timeout_sel_t = 0,
    clock_div: ra8_wdt_clock_div_t = 0,
    window_start: ra8_wdt_window_start_t = 0,
    window_end: ra8_wdt_window_end_t = 0,
    on_expiry: ra8_wdt_reset_ctrl_t = 0,
    stop_in_sleep: ra8_wdt_stop_ctrl_t = 0,
};

pub const ra8_wdt_ofs_decoded_t = extern struct {
    cfg: ra8_wdt_cfg_t = .{},
    start_mode: ra8_wdt_ofs_strt_t = 0,
    auto_start: bool = false,
};

pub const ra8_wdt_event_fn_t = ?*const fn (?*anyopaque, u16) callconv(.c) void;
pub const ra8_wdt_ofs_reader_fn_t = ?*const fn (usize, [*c]u32) callconv(.c) ra8_err_t;

pub extern fn ra8_wdt_init(cfg: [*c]const ra8_wdt_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_refresh_deferred() callconv(.c) void;
pub extern fn ra8_wdt_refresh_for(which: ra8_wdt_instance_t) callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_get_status(out_mask: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_clear_status() callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_clear_status_blocking(mask: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_get_counter(out_count: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_timeout_cycles_get(sel: ra8_wdt_timeout_sel_t, out_cycles: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_pclkb_divisor(div: ra8_wdt_clock_div_t, out_divisor: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_total_pclkb_cycles(sel: ra8_wdt_timeout_sel_t, div: ra8_wdt_clock_div_t, out_pclkb_cycles: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_attach_handler(fn_cb: ra8_wdt_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_subscribe(fn_cb: ra8_wdt_event_fn_t, ctx: ?*anyopaque, out_slot: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_unsubscribe(slot: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_subscriber_count() callconv(.c) u8;
pub extern fn ra8_wdt_dispatch() callconv(.c) void;
pub extern fn ra8_wdt_install_nmi() callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_uninstall_nmi() callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_exit_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_ofs_reader_set(reader: ra8_wdt_ofs_reader_fn_t) callconv(.c) ra8_err_t;
pub extern fn ra8_wdt_ofs_get(which: ra8_wdt_instance_t, out: [*c]ra8_wdt_ofs_decoded_t) callconv(.c) ra8_err_t;

// ---- ra8_xspi.h ------------------------------------------------------------
pub const ra8_xspi_event_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub extern fn ra8_xspi_init(instance: u8, mode: ra8_xspi_lio_mode_t) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_direct_command(instance: u8, cmd_buf: [*c]const u8, len: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_flash_read(instance: u8, flash_addr: u32, buf: [*c]u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_flash_program(instance: u8, flash_addr: u32, data: [*c]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_flash_erase_sector(instance: u8, flash_addr: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_flash_read_status(instance: u8, out_status: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_flash_read_id(instance: u8, out_id: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_deinit(instance: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_get_status(instance: u8, out_mask: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_clear_status(instance: u8, mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_attach_handler(instance: u8, fn_cb: ra8_xspi_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_dispatch(instance: u8) callconv(.c) void;
pub extern fn ra8_xspi_enter_stop(instance: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_exit_stop(instance: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_xip_enter(instance: u8, enter_code: u8, exit_code: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_xip_exit(instance: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_set_xip_mode(instance: u8, enable: bool, read_cmd: u8, addr_bytes: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_set_dtr_mode(instance: u8, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_calibrate_dqs(instance: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_suspend(instance: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_resume(instance: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_software_reset(instance: u8, cmd_bytes: u8) callconv(.c) ra8_err_t;
