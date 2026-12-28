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

const common = @import("hal_mocks_api");
const ra8_tz = @import("ra8_tz_secure_boot");
const hal_part1_api = @import("hal_part1_api");
const soc = @import("ra8_regs");

// ---- Common re-exports (hal_mocks_api) ---------------------------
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
pub const Ra8DmaCompleteFn = common.Ra8DmaCompleteFn;
pub const ra8_dma_init = common.ra8_dma_init;
pub const ra8_dma_release = common.ra8_dma_release;
pub const Ra8Err = common.Ra8Err;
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
pub const Ra8Level = common.Ra8Level;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;
pub const Ra8Mstp = common.Ra8Mstp;
pub const ra8_now_ms = common.ra8_now_ms;
pub const Ra8Pin = common.Ra8Pin;
pub const Ra8Port = common.Ra8Port;
pub const ra8_sleep_ms = common.ra8_sleep_ms;
pub const ra8_time_init = common.ra8_time_init;
pub const ra8_time_ms = common.ra8_time_ms;
pub const ra8_time_on_tick = common.ra8_time_on_tick;

// ---- SoC peripheral register re-exports (ra8_regs) --------------------------

// soc.acmphs
pub const k_ra8_acmphs0_base_addr = soc.acmphs.k_ra8_acmphs0_base_addr;
pub const RAcmphsRegs = soc.acmphs.r_acmphs_regs_t;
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
pub const RGptChannelRegs = soc.gpt.r_gpt_channel_regs_t;

// soc.i2c
pub const k_ra8_i2c0_base_addr = soc.i2c.k_ra8_i2c0_base_addr;
pub const RI2cRegs = soc.i2c.r_i2c_regs_t;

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
pub const RMipiDsiRegs = soc.mipi_dsi.r_mipi_dsi_regs_t;
pub const ra8_mipi_dsi = soc.mipi_dsi.ra8_mipi_dsi;
pub const Ra8MipiDsiBta = soc.mipi_dsi.ra8_mipi_dsi_bta_t;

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
pub const Ra8MipiPhyBlockOff = soc.mipi_phy.ra8_mipi_phy_block_off_t;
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
pub const RMstpRegs = soc.mstp.r_mstp_regs_t;
pub const ra8_mstp = soc.mstp.ra8_mstp;
pub const Ra8MstpReg = soc.mstp.ra8_mstp_reg_t;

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
pub const RXspiRegs = soc.ospi.r_xspi_regs_t;
pub const Ra8XspiLioMode = soc.ospi.ra8_xspi_lio_mode_t;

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
pub const RPdgRegs = soc.pdg.r_pdg_regs_t;
pub const ra8_pdg = soc.pdg.ra8_pdg;
pub const Ra8PdgFrange = soc.pdg.ra8_pdg_frange_t;

// soc.pdm
pub const k_ra8_pdm_pddrcr_datre = soc.pdm.k_ra8_pdm_pddrcr_datre;
pub const k_ra8_pdm_pdicr_idre = soc.pdm.k_ra8_pdm_pdicr_idre;
pub const RPdmRegs = soc.pdm.r_pdm_regs_t;
pub const ra8_pdm = soc.pdm.ra8_pdm;
pub const ra8_pdm_ch = soc.pdm.ra8_pdm_ch;

// soc.poeg
pub const RPoegRegs = soc.poeg.r_poeg_regs_t;

// soc.port
pub const k_ra8_pcntr_high_half_shift = soc.port.k_ra8_pcntr_high_half_shift;
pub const RPortRegs = soc.port.r_port_regs_t;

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
pub const RRtcRegs = soc.rtc.r_rtc_regs_t;
pub const ra8_rtc = soc.rtc.ra8_rtc;

// soc.sau
pub const k_ra8_sau_ctrl_allns = soc.sau.k_ra8_sau_ctrl_allns;
pub const k_ra8_sau_ctrl_enable = soc.sau.k_ra8_sau_ctrl_enable;
pub const k_ra8_sau_rlar_enable = soc.sau.k_ra8_sau_rlar_enable;
pub const k_ra8_sau_rlar_nsc = soc.sau.k_ra8_sau_rlar_nsc;
pub const RSauRegs = soc.sau.r_sau_regs_t;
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
pub const RSciRegs = soc.sci.r_sci_regs_t;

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
pub const RSdhiRegs = soc.sdhi.r_sdhi_regs_t;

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
pub const RSpiRegs = soc.spi.r_spi_regs_t;

// soc.sram
pub const RSramCpscuRegs = soc.sram.r_sram_cpscu_regs_t;
pub const ra8_sram_cpscu_regs = soc.sram.ra8_sram_cpscu_regs;

// soc.ssie
pub const k_ra8_ssie0_base_addr = soc.ssie.k_ra8_ssie0_base_addr;
pub const k_ra8_ssie1_base_addr = soc.ssie.k_ra8_ssie1_base_addr;
pub const RSsieRegs = soc.ssie.r_ssie_regs_t;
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
pub const RUlptRegs = soc.ulpt.r_ulpt_regs_t;
pub const ra8_ulpt = soc.ulpt.ra8_ulpt;

// soc.usb
pub const k_ra8_syscfg_bit_dcfm = soc.usb.k_ra8_syscfg_bit_dcfm;
pub const k_ra8_syscfg_bit_dprpu = soc.usb.k_ra8_syscfg_bit_dprpu;
pub const k_ra8_syscfg_bit_drpd = soc.usb.k_ra8_syscfg_bit_drpd;
pub const k_ra8_syscfg_bit_hse = soc.usb.k_ra8_syscfg_bit_hse;
pub const RUsbRegs = soc.usb.r_usb_regs_t;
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
pub const RWdtRegs = soc.wdt.r_wdt_regs_t;
pub const ra8_wdt = soc.wdt.ra8_wdt;
pub const ra8_wdt_for = soc.wdt.ra8_wdt_for;
pub const Ra8WdtInstance = soc.wdt.ra8_wdt_instance_t;
pub const ra8_wdt_refresh_instance = soc.wdt.ra8_wdt_refresh_instance;

// C-pointer wrappers for indexed SoC register accessors whose tests dereference
// directly (`reg.*.FIELD`) as well as testing `== null` / `!= null`.
pub inline fn ra8_gpt(channel: u8) ?*volatile RGptChannelRegs {
    return if (soc.gpt.ra8_gpt(channel)) |p| @ptrCast(p) else null;
}

pub inline fn ra8_poeg(group: u8) ?*volatile RPoegRegs {
    return if (soc.poeg.ra8_poeg(group)) |p| @ptrCast(p) else null;
}

pub inline fn ra8_port(port: Ra8Port) ?*volatile RPortRegs {
    return if (soc.port.ra8_port(port)) |p| @ptrCast(p) else null;
}

pub inline fn ra8_sci(channel: u8) ?*volatile RSciRegs {
    return if (soc.sci.ra8_sci(channel)) |p| @ptrCast(p) else null;
}

pub inline fn ra8_sdhi(instance: u8) ?*volatile RSdhiRegs {
    return if (soc.sdhi.ra8_sdhi(instance)) |p| @ptrCast(p) else null;
}

pub inline fn ra8_spi(channel: u8) ?*volatile RSpiRegs {
    return if (soc.spi.ra8_spi(channel)) |p| @ptrCast(p) else null;
}

pub inline fn ra8_xspi(instance: u8) ?*volatile RXspiRegs {
    return if (soc.ospi.ra8_xspi(instance)) |p| @ptrCast(p) else null;
}

// ---- fw_audio.h ------------------------------------------------------------
pub const FwAudioSourceIface = opaque {};

pub const FwAudioFormat = u8;
pub const k_ra8_audio_format_pcm_s16le: FwAudioFormat = 0;
pub const k_ra8_audio_format_pcm_s32le: FwAudioFormat = 1;

pub const FwAudioBuffer = extern struct {
    data: ?*anyopaque = null,
    capacity: u32 = 0,
};

pub const FwAudioFrame = extern struct {
    data: ?*const anyopaque = null,
    bytes: u32 = 0,
    sample_count: u32 = 0,
    sample_rate_hz: u32 = 0,
    timestamp_ms: u32 = 0,
    channels: u8 = 0,
    valid_bits: u8 = 0,
    format: FwAudioFormat = 0,
};

pub const FwAudioSourceInfo = extern struct {
    frame_bytes: u32 = 0,
    samples_per_frame: u32 = 0,
    sample_rate_hz: u32 = 0,
    channels: u8 = 0,
    valid_bits: u8 = 0,
    format: FwAudioFormat = 0,
};

pub const FwAudioSource = extern struct {
    iface: ?*const FwAudioSourceIface = null,
    ctx: ?*anyopaque = null,
};

pub const FwAudioFrameCallback = ?*const fn (?*anyopaque, ?*const FwAudioFrame) callconv(.c) void;

pub extern fn fw_audio_frame_validate(frame: ?*const FwAudioFrame) callconv(.c) Ra8Err;
pub extern fn fw_audio_source_get_info(source: ?*FwAudioSource, out_info: ?*FwAudioSourceInfo) callconv(.c) Ra8Err;
pub extern fn fw_audio_source_capture(source: ?*FwAudioSource, buffer: ?*const FwAudioBuffer, out_frame: ?*FwAudioFrame) callconv(.c) Ra8Err;
pub extern fn fw_audio_source_stream_start(source: ?*FwAudioSource, buffer: ?*const FwAudioBuffer, callback: FwAudioFrameCallback, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn fw_audio_source_stop(source: ?*FwAudioSource) callconv(.c) Ra8Err;

// ---- ra8_cgc.h -------------------------------------------------------------
pub const Ra8ClockId = u8;
pub const k_ra8_clock_id_cpuclk0: Ra8ClockId = 0;
pub const k_ra8_clock_id_cpuclk1: Ra8ClockId = 1;
pub const k_ra8_clock_id_iclk: Ra8ClockId = 2;
pub const k_ra8_clock_id_pclka: Ra8ClockId = 3;
pub const k_ra8_clock_id_pclkb: Ra8ClockId = 4;
pub const k_ra8_clock_id_pclkc: Ra8ClockId = 5;
pub const k_ra8_clock_id_pclkd: Ra8ClockId = 6;
pub const k_ra8_clock_id_pclke: Ra8ClockId = 7;
pub const k_ra8_clock_id_fclk: Ra8ClockId = 8;
pub const k_ra8_clock_id_mriclk: Ra8ClockId = 9;

// ---- ra8_mipi_dsi (re-exported from hal_part1_api) ------------------------
pub const Ra8MipiDsiLaneCount = hal_part1_api.Ra8MipiDsiLaneCount;
pub const k_ra8_mipi_dsi_lanes_1 = hal_part1_api.k_ra8_mipi_dsi_lanes_1;
pub const k_ra8_mipi_dsi_lanes_2 = hal_part1_api.k_ra8_mipi_dsi_lanes_2;
pub const Ra8MipiDsiClockMode = hal_part1_api.Ra8MipiDsiClockMode;
pub const k_ra8_mipi_dsi_clock_non_continuous = hal_part1_api.k_ra8_mipi_dsi_clock_non_continuous;
pub const k_ra8_mipi_dsi_clock_continuous = hal_part1_api.k_ra8_mipi_dsi_clock_continuous;
pub const Ra8MipiDsiVc = hal_part1_api.Ra8MipiDsiVc;
pub const k_ra8_mipi_dsi_vc0 = hal_part1_api.k_ra8_mipi_dsi_vc0;
pub const k_ra8_mipi_dsi_vc1 = hal_part1_api.k_ra8_mipi_dsi_vc1;
pub const k_ra8_mipi_dsi_vc2 = hal_part1_api.k_ra8_mipi_dsi_vc2;
pub const k_ra8_mipi_dsi_vc3 = hal_part1_api.k_ra8_mipi_dsi_vc3;
pub const Ra8MipiDsiDt = hal_part1_api.Ra8MipiDsiDt;
pub const k_ra8_mipi_dsi_dt_v_sync_start = hal_part1_api.k_ra8_mipi_dsi_dt_v_sync_start;
pub const k_ra8_mipi_dsi_dt_v_sync_end = hal_part1_api.k_ra8_mipi_dsi_dt_v_sync_end;
pub const k_ra8_mipi_dsi_dt_h_sync_start = hal_part1_api.k_ra8_mipi_dsi_dt_h_sync_start;
pub const k_ra8_mipi_dsi_dt_h_sync_end = hal_part1_api.k_ra8_mipi_dsi_dt_h_sync_end;
pub const k_ra8_mipi_dsi_dt_none = hal_part1_api.k_ra8_mipi_dsi_dt_none;
pub const k_ra8_mipi_dsi_dt_color_mode_off = hal_part1_api.k_ra8_mipi_dsi_dt_color_mode_off;
pub const k_ra8_mipi_dsi_dt_color_mode_on = hal_part1_api.k_ra8_mipi_dsi_dt_color_mode_on;
pub const k_ra8_mipi_dsi_dt_shutdown_peripheral = hal_part1_api.k_ra8_mipi_dsi_dt_shutdown_peripheral;
pub const k_ra8_mipi_dsi_dt_turn_on_peripheral = hal_part1_api.k_ra8_mipi_dsi_dt_turn_on_peripheral;
pub const k_ra8_mipi_dsi_dt_compression_mode = hal_part1_api.k_ra8_mipi_dsi_dt_compression_mode;
pub const k_ra8_mipi_dsi_dt_end_of_transmission = hal_part1_api.k_ra8_mipi_dsi_dt_end_of_transmission;
pub const k_ra8_mipi_dsi_dt_dcs_short_write_0 = hal_part1_api.k_ra8_mipi_dsi_dt_dcs_short_write_0;
pub const k_ra8_mipi_dsi_dt_dcs_short_write_1 = hal_part1_api.k_ra8_mipi_dsi_dt_dcs_short_write_1;
pub const k_ra8_mipi_dsi_dt_gen_short_write_0 = hal_part1_api.k_ra8_mipi_dsi_dt_gen_short_write_0;
pub const k_ra8_mipi_dsi_dt_gen_short_write_1 = hal_part1_api.k_ra8_mipi_dsi_dt_gen_short_write_1;
pub const k_ra8_mipi_dsi_dt_gen_short_write_2 = hal_part1_api.k_ra8_mipi_dsi_dt_gen_short_write_2;
pub const k_ra8_mipi_dsi_dt_gen_read_0 = hal_part1_api.k_ra8_mipi_dsi_dt_gen_read_0;
pub const k_ra8_mipi_dsi_dt_gen_read_1 = hal_part1_api.k_ra8_mipi_dsi_dt_gen_read_1;
pub const k_ra8_mipi_dsi_dt_gen_read_2 = hal_part1_api.k_ra8_mipi_dsi_dt_gen_read_2;
pub const k_ra8_mipi_dsi_dt_dcs_read = hal_part1_api.k_ra8_mipi_dsi_dt_dcs_read;
pub const k_ra8_mipi_dsi_dt_execute_queue = hal_part1_api.k_ra8_mipi_dsi_dt_execute_queue;
pub const k_ra8_mipi_dsi_dt_set_max_return_pkt = hal_part1_api.k_ra8_mipi_dsi_dt_set_max_return_pkt;
pub const k_ra8_mipi_dsi_dt_null_packet = hal_part1_api.k_ra8_mipi_dsi_dt_null_packet;
pub const k_ra8_mipi_dsi_dt_blanking_packet = hal_part1_api.k_ra8_mipi_dsi_dt_blanking_packet;
pub const k_ra8_mipi_dsi_dt_gen_long_write = hal_part1_api.k_ra8_mipi_dsi_dt_gen_long_write;
pub const k_ra8_mipi_dsi_dt_dcs_long_write = hal_part1_api.k_ra8_mipi_dsi_dt_dcs_long_write;
pub const k_ra8_mipi_dsi_dt_pixel_rgb565 = hal_part1_api.k_ra8_mipi_dsi_dt_pixel_rgb565;
pub const k_ra8_mipi_dsi_dt_pixel_rgb666 = hal_part1_api.k_ra8_mipi_dsi_dt_pixel_rgb666;
pub const k_ra8_mipi_dsi_dt_pixel_rgb666_loose = hal_part1_api.k_ra8_mipi_dsi_dt_pixel_rgb666_loose;
pub const k_ra8_mipi_dsi_dt_pixel_rgb888 = hal_part1_api.k_ra8_mipi_dsi_dt_pixel_rgb888;
pub const Ra8MipiDsiLaneSel = hal_part1_api.Ra8MipiDsiLaneSel;
pub const k_ra8_mipi_dsi_lane_none = hal_part1_api.k_ra8_mipi_dsi_lane_none;
pub const k_ra8_mipi_dsi_lane_clock = hal_part1_api.k_ra8_mipi_dsi_lane_clock;
pub const k_ra8_mipi_dsi_lane_data = hal_part1_api.k_ra8_mipi_dsi_lane_data;
pub const k_ra8_mipi_dsi_lane_all = hal_part1_api.k_ra8_mipi_dsi_lane_all;
pub const Ra8MipiDsiEvent = hal_part1_api.Ra8MipiDsiEvent;
pub const k_ra8_mipi_dsi_event_seq0 = hal_part1_api.k_ra8_mipi_dsi_event_seq0;
pub const k_ra8_mipi_dsi_event_seq1 = hal_part1_api.k_ra8_mipi_dsi_event_seq1;
pub const k_ra8_mipi_dsi_event_video = hal_part1_api.k_ra8_mipi_dsi_event_video;
pub const k_ra8_mipi_dsi_event_receive = hal_part1_api.k_ra8_mipi_dsi_event_receive;
pub const k_ra8_mipi_dsi_event_fatal = hal_part1_api.k_ra8_mipi_dsi_event_fatal;
pub const k_ra8_mipi_dsi_event_phy = hal_part1_api.k_ra8_mipi_dsi_event_phy;
pub const Ra8MipiDsiTiming = hal_part1_api.Ra8MipiDsiTiming;
pub const Ra8MipiDsiTimeouts = hal_part1_api.Ra8MipiDsiTimeouts;
pub const Ra8MipiDsiVideoCfg = hal_part1_api.Ra8MipiDsiVideoCfg;
pub const Ra8MipiDsiCommand = hal_part1_api.Ra8MipiDsiCommand;
pub const Ra8MipiDsiRxResult = hal_part1_api.Ra8MipiDsiRxResult;
pub const Ra8MipiDsiLinkStatus = hal_part1_api.Ra8MipiDsiLinkStatus;
pub const Ra8MipiDsiAckError = hal_part1_api.Ra8MipiDsiAckError;
pub const Ra8MipiDsiConfig = hal_part1_api.Ra8MipiDsiConfig;
pub const Ra8MipiDsiVideoTiming = hal_part1_api.Ra8MipiDsiVideoTiming;
pub const Ra8MipiDsiEventFn = hal_part1_api.Ra8MipiDsiEventFn;
pub const ra8_mipi_dsi_init = hal_part1_api.ra8_mipi_dsi_init;
pub const ra8_mipi_dsi_deinit = hal_part1_api.ra8_mipi_dsi_deinit;
pub const ra8_mipi_dsi_enter_stop = hal_part1_api.ra8_mipi_dsi_enter_stop;
pub const ra8_mipi_dsi_exit_stop = hal_part1_api.ra8_mipi_dsi_exit_stop;
pub const ra8_mipi_dsi_soft_reset = hal_part1_api.ra8_mipi_dsi_soft_reset;
pub const ra8_mipi_dsi_hs_clock_start = hal_part1_api.ra8_mipi_dsi_hs_clock_start;
pub const ra8_mipi_dsi_hs_clock_stop = hal_part1_api.ra8_mipi_dsi_hs_clock_stop;
pub const ra8_mipi_dsi_send_short_packet = hal_part1_api.ra8_mipi_dsi_send_short_packet;
pub const ra8_mipi_dsi_send_long_packet = hal_part1_api.ra8_mipi_dsi_send_long_packet;
pub const ra8_mipi_dsi_send_command = hal_part1_api.ra8_mipi_dsi_send_command;
pub const ra8_mipi_dsi_read_packet = hal_part1_api.ra8_mipi_dsi_read_packet;
pub const ra8_mipi_dsi_ulps_enter = hal_part1_api.ra8_mipi_dsi_ulps_enter;
pub const ra8_mipi_dsi_ulps_exit = hal_part1_api.ra8_mipi_dsi_ulps_exit;
pub const ra8_mipi_dsi_video_configure = hal_part1_api.ra8_mipi_dsi_video_configure;
pub const ra8_mipi_dsi_video_start = hal_part1_api.ra8_mipi_dsi_video_start;
pub const ra8_mipi_dsi_video_stop = hal_part1_api.ra8_mipi_dsi_video_stop;
pub const ra8_mipi_dsi_get_status = hal_part1_api.ra8_mipi_dsi_get_status;
pub const ra8_mipi_dsi_link_status_get = hal_part1_api.ra8_mipi_dsi_link_status_get;
pub const ra8_mipi_dsi_clear_status = hal_part1_api.ra8_mipi_dsi_clear_status;
pub const ra8_mipi_dsi_ack_error_get = hal_part1_api.ra8_mipi_dsi_ack_error_get;
pub const ra8_mipi_dsi_rx_result_get = hal_part1_api.ra8_mipi_dsi_rx_result_get;
pub const ra8_mipi_dsi_rx_payload_read = hal_part1_api.ra8_mipi_dsi_rx_payload_read;
pub const ra8_mipi_dsi_te_event_pending = hal_part1_api.ra8_mipi_dsi_te_event_pending;
pub const ra8_mipi_dsi_te_event_clear = hal_part1_api.ra8_mipi_dsi_te_event_clear;
pub const ra8_mipi_dsi_irq_enable = hal_part1_api.ra8_mipi_dsi_irq_enable;
pub const ra8_mipi_dsi_attach_handler = hal_part1_api.ra8_mipi_dsi_attach_handler;
pub const ra8_mipi_dsi_dispatch = hal_part1_api.ra8_mipi_dsi_dispatch;
pub const ra8_mipi_dsi_dispatch_seq0 = hal_part1_api.ra8_mipi_dsi_dispatch_seq0;
pub const ra8_mipi_dsi_dispatch_seq1 = hal_part1_api.ra8_mipi_dsi_dispatch_seq1;
pub const ra8_mipi_dsi_dispatch_video = hal_part1_api.ra8_mipi_dsi_dispatch_video;
pub const ra8_mipi_dsi_dispatch_receive = hal_part1_api.ra8_mipi_dsi_dispatch_receive;
pub const ra8_mipi_dsi_dispatch_fatal = hal_part1_api.ra8_mipi_dsi_dispatch_fatal;
pub const ra8_mipi_dsi_dispatch_phy = hal_part1_api.ra8_mipi_dsi_dispatch_phy;
pub const ra8_mipi_dsi_set_video_timing = hal_part1_api.ra8_mipi_dsi_set_video_timing;
pub const ra8_mipi_dsi_send_command_short = hal_part1_api.ra8_mipi_dsi_send_command_short;
pub const ra8_mipi_dsi_send_command_long = hal_part1_api.ra8_mipi_dsi_send_command_long;
pub const ra8_mipi_dsi_send_command_payload = hal_part1_api.ra8_mipi_dsi_send_command_payload;
pub const ra8_mipi_dsi_enter_ulps = hal_part1_api.ra8_mipi_dsi_enter_ulps;
pub const ra8_mipi_dsi_exit_ulps = hal_part1_api.ra8_mipi_dsi_exit_ulps;
pub const ra8_mipi_dsi_get_link_status = hal_part1_api.ra8_mipi_dsi_get_link_status;

// ---- ra8_mipi_phy_types.h, ra8_mipi_phy_api.h, ra8_mipi_phy_ops.h ----------
pub const Ra8MipiPhyMode = u8;
pub const k_ra8_mipi_phy_mode_csi_device: Ra8MipiPhyMode = 0;
pub const k_ra8_mipi_phy_mode_dsi_host: Ra8MipiPhyMode = 1;

pub const Ra8MipiPhyLaneCount = u8;
pub const k_ra8_mipi_phy_lane_count_1: Ra8MipiPhyLaneCount = 1;
pub const k_ra8_mipi_phy_lane_count_2: Ra8MipiPhyLaneCount = 2;
pub const k_ra8_mipi_phy_lane_count_3: Ra8MipiPhyLaneCount = 3;
pub const k_ra8_mipi_phy_lane_count_4: Ra8MipiPhyLaneCount = 4;

pub const Ra8MipiPhyLaneId = u8;
pub const k_ra8_mipi_phy_lane_clk: Ra8MipiPhyLaneId = 0;
pub const k_ra8_mipi_phy_lane_d0: Ra8MipiPhyLaneId = 1;
pub const k_ra8_mipi_phy_lane_d1: Ra8MipiPhyLaneId = 2;
pub const k_ra8_mipi_phy_lane_d2: Ra8MipiPhyLaneId = 3;
pub const k_ra8_mipi_phy_lane_d3: Ra8MipiPhyLaneId = 4;

pub const Ra8MipiPhyClkMode = u8;
pub const k_ra8_mipi_phy_clk_noncontinuous: Ra8MipiPhyClkMode = 0;
pub const k_ra8_mipi_phy_clk_continuous: Ra8MipiPhyClkMode = 1;

pub const Ra8MipiPhyEotp = u8;
pub const k_ra8_mipi_phy_eotp_disabled: Ra8MipiPhyEotp = 0;
pub const k_ra8_mipi_phy_eotp_enabled: Ra8MipiPhyEotp = 1;

pub const Ra8MipiPhyPllIdiv = u8;
pub const k_ra8_mipi_phy_idiv_1: Ra8MipiPhyPllIdiv = 0;
pub const k_ra8_mipi_phy_idiv_2: Ra8MipiPhyPllIdiv = 1;
pub const k_ra8_mipi_phy_idiv_3: Ra8MipiPhyPllIdiv = 2;
pub const k_ra8_mipi_phy_idiv_4: Ra8MipiPhyPllIdiv = 3;

pub const Ra8MipiPhyPllPmul = u8;
pub const k_ra8_mipi_phy_pmul_1: Ra8MipiPhyPllPmul = 0;
pub const k_ra8_mipi_phy_pmul_2: Ra8MipiPhyPllPmul = 1;
pub const k_ra8_mipi_phy_pmul_4: Ra8MipiPhyPllPmul = 2;
pub const k_ra8_mipi_phy_pmul_8: Ra8MipiPhyPllPmul = 3;

pub const Ra8MipiPhyPllNfmul = u8;
pub const k_ra8_mipi_phy_nfmul_0_00: Ra8MipiPhyPllNfmul = 0;
pub const k_ra8_mipi_phy_nfmul_0_33: Ra8MipiPhyPllNfmul = 1;
pub const k_ra8_mipi_phy_nfmul_0_66: Ra8MipiPhyPllNfmul = 2;
pub const k_ra8_mipi_phy_nfmul_0_50: Ra8MipiPhyPllNfmul = 3;

pub const Ra8MipiPhyEvent = u8;
pub const k_ra8_mipi_phy_event_ldo_ready: Ra8MipiPhyEvent = 0;
pub const k_ra8_mipi_phy_event_ldo_lost: Ra8MipiPhyEvent = 1;
pub const k_ra8_mipi_phy_event_pll_locked: Ra8MipiPhyEvent = 2;
pub const k_ra8_mipi_phy_event_pll_lost: Ra8MipiPhyEvent = 3;
pub const k_ra8_mipi_phy_event_status_chg: Ra8MipiPhyEvent = 4;

pub const Ra8MipiPhyState = u8;
pub const k_ra8_mipi_phy_state_off: Ra8MipiPhyState = 0;
pub const k_ra8_mipi_phy_state_idle: Ra8MipiPhyState = 1;
pub const k_ra8_mipi_phy_state_ldo_up: Ra8MipiPhyState = 2;
pub const k_ra8_mipi_phy_state_pll_run: Ra8MipiPhyState = 3;
pub const k_ra8_mipi_phy_state_run: Ra8MipiPhyState = 4;
pub const k_ra8_mipi_phy_state_error: Ra8MipiPhyState = 5;

pub const Ra8MipiPhyDualMode = u8;
pub const k_ra8_mipi_phy_dual_off: Ra8MipiPhyDualMode = 0;
pub const k_ra8_mipi_phy_dual_alternate: Ra8MipiPhyDualMode = 1;
pub const k_ra8_mipi_phy_dual_dsi_priority: Ra8MipiPhyDualMode = 2;
pub const k_ra8_mipi_phy_dual_csi_priority: Ra8MipiPhyDualMode = 3;

pub const Ra8MipiPhyStatusDecoded = extern struct {
    ldo_ready: bool = false,
    pll_locked: bool = false,
    phy_ready: bool = false,
    raw: u32 = 0,
};

pub const Ra8MipiPhyPll = extern struct {
    idiv: Ra8MipiPhyPllIdiv = 0,
    pmul: Ra8MipiPhyPllPmul = 0,
    nfmul: Ra8MipiPhyPllNfmul = 0,
    nmul_int: u16 = 0,
};

pub const Ra8MipiPhyTiming = extern struct {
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

pub const Ra8MipiPhyConfig = extern struct {
    mode: Ra8MipiPhyMode = 0,
    pclka_mhz: u8 = 0,
    line_rate_mbps: u16 = 0,
    lane_count: Ra8MipiPhyLaneCount = 0,
    clk_mode: Ra8MipiPhyClkMode = 0,
    eotp: Ra8MipiPhyEotp = 0,
    pll: Ra8MipiPhyPll = .{},
    escdiv: u8 = 0,
    p_timing: ?*const Ra8MipiPhyTiming = null,
};

pub const Ra8MipiPhyEventFn = ?*const fn (?*anyopaque, Ra8MipiPhyEvent, u32) callconv(.c) void;

pub extern fn ra8_mipi_phy_init(cfg: ?*const Ra8MipiPhyConfig) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_reset() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_recover_from_error(cfg: ?*const Ra8MipiPhyConfig) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_get_status(out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_is_ldo_stable() callconv(.c) bool;
pub extern fn ra8_mipi_phy_is_pll_locked() callconv(.c) bool;
pub extern fn ra8_mipi_phy_wait_ready() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_attach_handler(fn_cb: Ra8MipiPhyEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_dispatch() callconv(.c) void;
pub extern fn ra8_mipi_phy_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_exit_stop(cfg: ?*const Ra8MipiPhyConfig) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_ldo_enable() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_ldo_disable() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_pll_start() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_pll_stop() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_set_lane_speed(pll: ?*const Ra8MipiPhyPll) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_switch_mode(mode: Ra8MipiPhyMode) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_set_lane_count(count: Ra8MipiPhyLaneCount) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_get_lane_count() callconv(.c) Ra8MipiPhyLaneCount;
pub extern fn ra8_mipi_phy_set_lane_enable(lane: Ra8MipiPhyLaneId, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_is_lane_enabled(lane: Ra8MipiPhyLaneId) callconv(.c) bool;
pub extern fn ra8_mipi_phy_set_clock_mode(mode: Ra8MipiPhyClkMode) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_get_clock_mode() callconv(.c) Ra8MipiPhyClkMode;
pub extern fn ra8_mipi_phy_set_eotp(eotp: Ra8MipiPhyEotp) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_get_eotp() callconv(.c) Ra8MipiPhyEotp;
pub extern fn ra8_mipi_phy_set_pclka_freq(mhz: u8) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_set_escape_divisor(escdiv: u8) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_select_timing(mode: Ra8MipiPhyMode, pclka_mhz: u8, rate_mbps: u16, out_timing: ?*Ra8MipiPhyTiming) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_validate_pll_band(pll: ?*const Ra8MipiPhyPll, mosc_mhz: u8) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_compute_pll_freq(pll: ?*const Ra8MipiPhyPll, mosc_mhz: u8, out_mhz: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_lookup_timing(mode: Ra8MipiPhyMode, pclka_mhz: u8, rate_mbps: u16, out_timing: ?*Ra8MipiPhyTiming) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_get_status_decoded(out: ?*Ra8MipiPhyStatusDecoded) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_get_state() callconv(.c) Ra8MipiPhyState;
pub extern fn ra8_mipi_phy_get_active_mode() callconv(.c) Ra8MipiPhyMode;
pub extern fn ra8_mipi_phy_set_dual_mode(mode: Ra8MipiPhyDualMode) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_get_dual_mode() callconv(.c) Ra8MipiPhyDualMode;
pub extern fn ra8_mipi_phy_dual_mode_can_acquire(requestor: Ra8MipiPhyMode) callconv(.c) bool;
pub extern fn ra8_mipi_phy_set_pclka_freq_hz(hz: u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_phy_compute_lane_rate_mbps(pll: ?*const Ra8MipiPhyPll, mosc_mhz: u8, out_mbps: ?*u32) callconv(.c) Ra8Err;

// ---- ra8_mstp_regs.h & ra8_mstp_internal.h ---------------------------------
pub extern fn ra8_mstp_id_reg(id: Ra8Mstp) callconv(.c) Ra8MstpReg;
pub extern fn ra8_mstp_id_bit(id: Ra8Mstp) callconv(.c) u8;
pub extern fn priv_ra8_mstp_ns_mask_internal(reg: u8) callconv(.c) u32;

// ---- ra8_ofs.h -------------------------------------------------------------
pub const Ra8OfsWord = u8;
pub const k_ra8_ofs_word_ofs0: Ra8OfsWord = 0;
pub const k_ra8_ofs_word_ofs1: Ra8OfsWord = 1;
pub const k_ra8_ofs_word_ofs2: Ra8OfsWord = 2;
pub const k_ra8_ofs_word_ofs3: Ra8OfsWord = 3;
pub const k_ra8_ofs_word_count: Ra8OfsWord = 4;

pub const Ra8OfsAddr = usize;
pub const k_ra8_ofs0_addr: Ra8OfsAddr = 0x02C9_F040;
pub const k_ra8_ofs3_addr: Ra8OfsAddr = 0x12C9_F4C4;
pub const k_ra8_ofs3_sec_addr: Ra8OfsAddr = 0x02C9_F0C4;
pub const k_ra8_ofs3_sel_addr: Ra8OfsAddr = 0x02C9_F124;

// ---- ra8_pcntr.h -----------------------------------------------------------
pub inline fn ra8_pcntr_set_output(port: Ra8Port, pin: Ra8Pin, level: Ra8Level) Ra8Err {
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

pub inline fn ra8_pcntr_read(port: Ra8Port, pin: Ra8Pin, out_level: ?*Ra8Level) Ra8Err {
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
pub const Ra8PdgEdge = u8;
pub const k_ra8_pdg_edge_rising: Ra8PdgEdge = 0;
pub const k_ra8_pdg_edge_falling: Ra8PdgEdge = 1;

pub const Ra8PdgPin = u8;
pub const k_ra8_pdg_pin_a: Ra8PdgPin = 0;
pub const k_ra8_pdg_pin_b: Ra8PdgPin = 1;

pub const Ra8PdgStatus = u16;
pub const k_ra8_pdg_status_dll_locked: Ra8PdgStatus = 0x0001;
pub const k_ra8_pdg_status_in_reset: Ra8PdgStatus = 0x0002;
pub const k_ra8_pdg_status_frange_msk: Ra8PdgStatus = 0x0300;

pub const Ra8PdgCountDir = u8;
pub const k_ra8_pdg_dir_up: Ra8PdgCountDir = 0;
pub const k_ra8_pdg_dir_down: Ra8PdgCountDir = 1;

pub const Ra8PdgWaveMode = u8;
pub const k_ra8_pdg_wave_saw: Ra8PdgWaveMode = 0;
pub const k_ra8_pdg_wave_triangle: Ra8PdgWaveMode = 1;

pub const Ra8PdgConfig = extern struct {
    frange: Ra8PdgFrange = 0,
    channel_mask: u8 = 0,
    auto_tune: u8 = 0,
    gptclk_hz: u32 = 0,
};

pub const Ra8PdgStatusFull = extern struct {
    dll_enabled: u8 = 0,
    in_reset: u8 = 0,
    frange: Ra8PdgFrange = 0,
    per_channel_bypass_off: [k_ra8_pdg_channel_count]u8 = @splat(0),
    per_channel_powered: [k_ra8_pdg_channel_count]u8 = @splat(0),
    raw_gtdlycr: u16 = 0,
    raw_gtdlycr2: u16 = 0,
};

pub const Ra8PdgDelayEntry = extern struct {
    channel: u8 = 0,
    pin: Ra8PdgPin = 0,
    edge: Ra8PdgEdge = 0,
    code: u8 = 0,
};

pub const Ra8PdgEventFn = ?*const fn (?*anyopaque) callconv(.c) void;

pub extern fn ra8_pdg_init(cfg: ?*const Ra8PdgConfig) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_pdg_set_delay(channel: u8, pin: Ra8PdgPin, edge: Ra8PdgEdge, code: u8) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_get_delay(channel: u8, pin: Ra8PdgPin, edge: Ra8PdgEdge, out_code: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_set_delay_batch(entries: ?[*]const Ra8PdgDelayEntry, count: u8) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_delay_ns_to_code(delay_ns: u32, gptclk_hz: u32, frange: Ra8PdgFrange, out_code: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_exit_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_enter_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_channel_bypass_set(channel: u8, bypass: u8) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_pin_disable(channel: u8, pin: Ra8PdgPin) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_get_status(out: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_get_status_full(out: ?*Ra8PdgStatusFull) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_clear_status(mask: u16) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_attach_handler(fn_cb: Ra8PdgEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_dispatch() callconv(.c) void;
pub extern fn ra8_pdg_pick_frange(gptclk_hz: u32, out: ?*Ra8PdgFrange) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_set_frange(new_frange: Ra8PdgFrange) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_bind_gpt_channel(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_unbind_gpt_channel(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_check_constraints(mode: Ra8PdgWaveMode, dir: Ra8PdgCountDir, compare_match: u32, gtpr: u32) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_required_write_ns(pclka_hz: u32, gptclk_hz: u32, out_ns: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_capture_start(buf: ?[*]const Ra8PdgDelayEntry, len: u8) callconv(.c) Ra8Err;
pub extern fn ra8_pdg_capture_stop() callconv(.c) Ra8Err;

// ---- ra8_pdm.h -------------------------------------------------------------
pub const Ra8PdmChannel = u8;
pub const k_ra8_pdm_ch0: Ra8PdmChannel = 0;
pub const k_ra8_pdm_ch1: Ra8PdmChannel = 1;
pub const k_ra8_pdm_ch2: Ra8PdmChannel = 2;
pub const k_ra8_pdm_ch_count: Ra8PdmChannel = 3;

pub const Ra8PdmCoeffCount = u8;
pub const k_ra8_pdm_hpf_h_count: Ra8PdmCoeffCount = 2;
pub const k_ra8_pdm_comp_h_count: Ra8PdmCoeffCount = 11;
pub const k_ra8_pdm_lpf_h1_count: Ra8PdmCoeffCount = 20;

pub const Ra8PdmChannelCfg = extern struct {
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

pub const Ra8PdmDataCallback = ?*const fn (?*anyopaque, ?[*]const i32, u32) callconv(.c) void;

pub extern fn ra8_pdm_init() callconv(.c) Ra8Err;
pub extern fn ra8_pdm_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_pdm_configure(ch: u8, cfg: ?*const Ra8PdmChannelCfg) callconv(.c) Ra8Err;
pub extern fn ra8_pdm_start(ch: u8) callconv(.c) Ra8Err;
pub extern fn ra8_pdm_read_enable(ch: u8) callconv(.c) Ra8Err;
pub extern fn ra8_pdm_read(ch: u8, out: ?[*]i32, max: u32, out_count: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_pdm_stream_enable(ch: u8, callback: Ra8PdmDataCallback, ctx: ?*anyopaque, priority: u8) callconv(.c) Ra8Err;
pub extern fn ra8_pdm_stream_disable(ch: u8) callconv(.c) Ra8Err;
pub extern fn ra8_pdm_stop(ch: u8) callconv(.c) Ra8Err;

pub const FwAudioSourcePdmCfg = extern struct {
    pdm: Ra8PdmChannelCfg = .{},
    sample_rate_hz: u32 = 0,
    samples_per_frame: u32 = 0,
    settle_ms: u32 = 0,
    discard_samples: u32 = 0,
    poll_attempts: u32 = 0,
    channel: u8 = 0,
    valid_bits: u8 = 0,
    irq_priority: u8 = 0,
};

pub const FwAudioSourcePdmState = extern struct {
    info: FwAudioSourceInfo = .{},
    poll_attempts: u32 = 0,
    stream_data: ?*anyopaque = null,
    stream_callback: FwAudioFrameCallback = null,
    stream_ctx: ?*anyopaque = null,
    stream_filled: u32 = 0,
    stream_timestamp_ms: u32 = 0,
    channel: u8 = 0,
    irq_priority: u8 = 0,
    initialized: bool = false,
    streaming: bool = false,
};

pub extern fn fw_audio_source_pdm_init(source: ?*FwAudioSource, state: ?*FwAudioSourcePdmState, cfg: ?*const FwAudioSourcePdmCfg) callconv(.c) Ra8Err;

// ---- ra8_poeg.h ------------------------------------------------------------
pub const Ra8PoegStatusMask = u32;
pub const k_ra8_poeg_status_none: Ra8PoegStatusMask = 0x0000_0000;
pub const k_ra8_poeg_status_pidf: Ra8PoegStatusMask = 0x0000_0001;
pub const k_ra8_poeg_status_iocf: Ra8PoegStatusMask = 0x0000_0002;
pub const k_ra8_poeg_status_ovrf: Ra8PoegStatusMask = 0x0000_0004;
pub const k_ra8_poeg_status_ssf: Ra8PoegStatusMask = 0x0000_0008;
pub const k_ra8_poeg_status_st: Ra8PoegStatusMask = 0x0001_0000;

pub const Ra8PoegEnableMask = u32;
pub const k_ra8_poeg_en_pide: Ra8PoegEnableMask = 0x0000_0010;
pub const k_ra8_poeg_en_iocen: Ra8PoegEnableMask = 0x0000_0020;
pub const k_ra8_poeg_en_osten: Ra8PoegEnableMask = 0x0000_0040;
pub const k_ra8_poeg_en_inv: Ra8PoegEnableMask = 0x1000_0000;

pub const Ra8PoegCfg = extern struct {
    enable_pin: bool = false,
    enable_ioc: bool = false,
    enable_osc_stop: bool = false,
    invert_input: bool = false,
};

pub const Ra8PoegEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub extern fn ra8_poeg_init(group: u8, cfg: ?*const Ra8PoegCfg) callconv(.c) Ra8Err;
pub extern fn ra8_poeg_deinit(group: u8) callconv(.c) Ra8Err;
pub extern fn ra8_poeg_trigger_stop(group: u8) callconv(.c) Ra8Err;
pub extern fn ra8_poeg_get_status(group: u8, out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_poeg_clear_status(group: u8, mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_poeg_attach_handler(group: u8, fn_cb: Ra8PoegEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_poeg_enter_stop(group: u8) callconv(.c) Ra8Err;
pub extern fn ra8_poeg_exit_stop(group: u8) callconv(.c) Ra8Err;
pub extern fn ra8_poeg_dispatch(group: u8) callconv(.c) void;

// ---- ra8_pwr.h -------------------------------------------------------------
pub const Ra8PwrWupenReg = u8;
pub const k_ra8_pwr_wupen_reg_0: Ra8PwrWupenReg = 0;
pub const k_ra8_pwr_wupen_reg_1: Ra8PwrWupenReg = 1;

pub const Ra8PwrWake = u16;
pub const k_ra8_pwr_wake_irq0: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8);
pub const k_ra8_pwr_wake_irq1: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 1;
pub const k_ra8_pwr_wake_irq2: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 2;
pub const k_ra8_pwr_wake_irq3: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 3;
pub const k_ra8_pwr_wake_irq4: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 4;
pub const k_ra8_pwr_wake_irq5: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 5;
pub const k_ra8_pwr_wake_irq6: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 6;
pub const k_ra8_pwr_wake_irq7: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 7;
pub const k_ra8_pwr_wake_iwdt: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 16;
pub const k_ra8_pwr_wake_lvd1: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 18;
pub const k_ra8_pwr_wake_lvd2: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 19;
pub const k_ra8_pwr_wake_rtc_alarm: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 24;
pub const k_ra8_pwr_wake_rtc_period: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 25;
pub const k_ra8_pwr_wake_usbhs_resume: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 26;
pub const k_ra8_pwr_wake_usbfs_resume: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_0) << 8) | 27;
pub const k_ra8_pwr_wake_agt0: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_1) << 8);
pub const k_ra8_pwr_wake_agt1: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_1) << 8) | 1;
pub const k_ra8_pwr_wake_ulpt0: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_1) << 8) | 2;
pub const k_ra8_pwr_wake_ulpt1: Ra8PwrWake = (@as(u16, k_ra8_pwr_wupen_reg_1) << 8) | 3;

pub extern fn ra8_pwr_init() callconv(.c) Ra8Err;
pub extern fn ra8_pwr_module_request(id: Ra8Mstp) callconv(.c) Ra8Err;
pub extern fn ra8_pwr_module_release(id: Ra8Mstp) callconv(.c) Ra8Err;
pub extern fn ra8_pwr_set_wake_source(source: Ra8PwrWake) callconv(.c) Ra8Err;
pub extern fn ra8_pwr_clear_wake_source(source: Ra8PwrWake) callconv(.c) Ra8Err;
pub extern fn ra8_pwr_wake_source_is_enabled(source: Ra8PwrWake, out_enabled: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_pwr_enter_sleep() callconv(.c) void;
pub extern fn ra8_pwr_enter_software_standby() callconv(.c) Ra8Err;
pub extern fn ra8_pwr_get_clock_hz(id: Ra8ClockId, out_hz: ?*u32) callconv(.c) Ra8Err;

// ---- ra8_register_guard.h --------------------------------------------------
pub const Ra8RegisterGuard = extern struct {
    saved_primask: u32 = 0,
};

pub inline fn ra8_register_guard_enter(guard: *Ra8RegisterGuard) void {
    guard.saved_primask = 0;
}

pub inline fn ra8_register_guard_exit(guard: *const Ra8RegisterGuard) void {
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
pub const Ra8ResetCause = u8;
pub const k_ra8_reset_cause_unknown: Ra8ResetCause = 0;
pub const k_ra8_reset_cause_power_on: Ra8ResetCause = 1;
pub const k_ra8_reset_cause_lvd0: Ra8ResetCause = 2;
pub const k_ra8_reset_cause_lvd1: Ra8ResetCause = 3;
pub const k_ra8_reset_cause_lvd2: Ra8ResetCause = 4;
pub const k_ra8_reset_cause_lvd4: Ra8ResetCause = 5;
pub const k_ra8_reset_cause_lvd5: Ra8ResetCause = 6;
pub const k_ra8_reset_cause_deep_sw_standby: Ra8ResetCause = 7;
pub const k_ra8_reset_cause_core_voltage: Ra8ResetCause = 8;
pub const k_ra8_reset_cause_overcurrent: Ra8ResetCause = 9;
pub const k_ra8_reset_cause_temperature: Ra8ResetCause = 10;
pub const k_ra8_reset_cause_iwdt: Ra8ResetCause = 11;
pub const k_ra8_reset_cause_wdt0: Ra8ResetCause = 12;
pub const k_ra8_reset_cause_software: Ra8ResetCause = 13;
pub const k_ra8_reset_cause_lockup0: Ra8ResetCause = 14;
pub const k_ra8_reset_cause_local_memory0: Ra8ResetCause = 15;
pub const k_ra8_reset_cause_bus_peripheral_mpu: Ra8ResetCause = 16;
pub const k_ra8_reset_cause_common_memory: Ra8ResetCause = 17;
pub const k_ra8_reset_cause_wdt1: Ra8ResetCause = 18;
pub const k_ra8_reset_cause_lockup1: Ra8ResetCause = 19;
pub const k_ra8_reset_cause_local_memory1: Ra8ResetCause = 20;
pub const k_ra8_reset_cause_network: Ra8ResetCause = 21;
pub const k_ra8_reset_cause_warm_start: Ra8ResetCause = 22;

pub const Ra8ResetRaw = extern struct {
    rstsr0: u8 = 0,
    rstsr1: u32 = 0,
    rstsr2: u8 = 0,
    rstsr3: u8 = 0,
};

pub const Ra8ResetSource = u8;
pub const k_ra8_reset_source_iwdt: Ra8ResetSource = 0;
pub const k_ra8_reset_source_wdt0: Ra8ResetSource = 1;
pub const k_ra8_reset_source_sw: Ra8ResetSource = 2;
pub const k_ra8_reset_source_clu0: Ra8ResetSource = 3;
pub const k_ra8_reset_source_lm0: Ra8ResetSource = 4;
pub const k_ra8_reset_source_cm: Ra8ResetSource = 5;
pub const k_ra8_reset_source_bus: Ra8ResetSource = 6;
pub const k_ra8_reset_source_wdt1: Ra8ResetSource = 7;
pub const k_ra8_reset_source_clu1: Ra8ResetSource = 8;
pub const k_ra8_reset_source_lm1: Ra8ResetSource = 9;
pub const k_ra8_reset_source_pvd1: Ra8ResetSource = 10;
pub const k_ra8_reset_source_pvd2: Ra8ResetSource = 11;
pub const k_ra8_reset_source_count: Ra8ResetSource = 12;

pub extern fn ra8_reset_init() callconv(.c) Ra8Err;
pub extern fn ra8_reset_test_only_reset_state() callconv(.c) void;
pub extern fn ra8_reset_get_cause(out: ?*Ra8ResetCause) callconv(.c) Ra8Err;
pub extern fn ra8_reset_get_raw(out: ?*Ra8ResetRaw) callconv(.c) Ra8Err;
pub extern fn ra8_reset_clear_cause(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_reset_get_attribution(out: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_reset_software_reset() callconv(.c) void;
pub extern fn ra8_reset_set_source_mask(source: Ra8ResetSource, disable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_reset_get_source_mask(source: Ra8ResetSource, disabled: ?*bool) callconv(.c) Ra8Err;

// ---- ra8_sau.h -------------------------------------------------------------
pub const Ra8SauAttr = u8;
pub const k_ra8_sau_attr_ns: Ra8SauAttr = 0;
pub const k_ra8_sau_attr_nsc: Ra8SauAttr = 1;

pub const Ra8SauSizeLimits = u32;
pub const k_ra8_sau_region_granule: Ra8SauSizeLimits = 32;

pub const Ra8SauRegion = extern struct {
    base: usize = 0,
    size: u32 = 0,
    attr: Ra8SauAttr = 0,
};

pub const Ra8SauCfg = extern struct {
    regions: ?[*]const Ra8SauRegion = null,
    region_count: u8 = 0,
    all_ns: bool = false,
};

pub const Ra8SauBootLayout = u8;
pub const k_ra8_sau_boot_region_count: Ra8SauBootLayout = 4;

pub extern fn ra8_sau_configure(cfg: ?*const Ra8SauCfg) callconv(.c) Ra8Err;
pub extern fn ra8_sau_set_region(region: u8, region_cfg: ?*const Ra8SauRegion) callconv(.c) Ra8Err;
pub extern fn ra8_sau_enable() callconv(.c) Ra8Err;
pub extern fn ra8_sau_disable() callconv(.c) Ra8Err;
pub extern fn ra8_sau_is_enabled() callconv(.c) bool;
pub extern fn ra8_sau_region_count() callconv(.c) u8;
pub extern fn ra8_sau_boot_map() callconv(.c) *const Ra8SauCfg;
pub extern fn ra8_sau_apply_boot_map() callconv(.c) Ra8Err;

// ---- ra8_scb.h -------------------------------------------------------------
pub const Ra8ScbFaultStatus = extern struct {
    cfsr: u32 = 0,
    hfsr: u32 = 0,
    dfsr: u32 = 0,
    mmfar: u32 = 0,
    bfar: u32 = 0,
    afsr: u32 = 0,
    sfsr: u32 = 0,
    sfar: u32 = 0,
};

pub inline fn ra8_scb_read_fault_status(out: ?*Ra8ScbFaultStatus) Ra8Err {
    const f = @extern(*const fn (out: ?*Ra8ScbFaultStatus) callconv(.c) i32, .{ .name = "ra8_scb_read_fault_status" });
    return @intCast(f(out));
}
pub extern fn ra8_scb_set_vtor(base: usize) callconv(.c) void;
pub extern fn ra8_scb_get_vtor() callconv(.c) usize;
pub extern fn ra8_scb_trace_enabled() callconv(.c) bool;
pub extern fn ra8_scb_trace_enable() callconv(.c) void;

// ---- ra8_sci.h -------------------------------------------------------------
pub const Ra8SciParity = u8;
pub const k_ra8_sci_parity_none: Ra8SciParity = 0;
pub const k_ra8_sci_parity_even: Ra8SciParity = 1;
pub const k_ra8_sci_parity_odd: Ra8SciParity = 2;

pub const Ra8SciStopBits = u8;
pub const k_ra8_sci_stop_1: Ra8SciStopBits = 0;
pub const k_ra8_sci_stop_2: Ra8SciStopBits = 1;

pub const Ra8SciDataBits = u8;
pub const k_ra8_sci_data_7: Ra8SciDataBits = 7;
pub const k_ra8_sci_data_8: Ra8SciDataBits = 8;

pub const Ra8SciCfg = extern struct {
    baud: u32 = 0,
    data_bits: Ra8SciDataBits = 0,
    parity: Ra8SciParity = 0,
    stop_bits: Ra8SciStopBits = 0,
    pclk_hz: u32 = 0,
};

pub const Ra8SciErrMask = u8;
pub const k_ra8_sci_err_none: Ra8SciErrMask = 0x00;
pub const k_ra8_sci_err_overrun: Ra8SciErrMask = 0x01;
pub const k_ra8_sci_err_framing: Ra8SciErrMask = 0x02;
pub const k_ra8_sci_err_parity: Ra8SciErrMask = 0x04;

pub const Ra8SciRxFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;
pub const Ra8SciTxFn = ?*const fn (?*anyopaque, ?*u8) callconv(.c) bool;

pub const Ra8SciDir = u8;
pub const k_ra8_sci_dir_tx: Ra8SciDir = 0x01;
pub const k_ra8_sci_dir_rx: Ra8SciDir = 0x02;
pub const k_ra8_sci_dir_both: Ra8SciDir = 0x03;

pub extern fn ra8_sci_init(channel: u8, cfg: ?*const Ra8SciCfg) callconv(.c) Ra8Err;
pub extern fn ra8_sci_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_putc_polling(channel: u8, byte: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_getc_polling(channel: u8, out_byte: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_write_polling(channel: u8, data: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sci_flush(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_attach_rx_handler(channel: u8, fn_cb: Ra8SciRxFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_sci_attach_tx_handler(channel: u8, fn_cb: Ra8SciTxFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_sci_get_errors(channel: u8, out_mask: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_clear_errors(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_set_baud(channel: u8, baud: u32, pclk_hz: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sci_enter_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_exit_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_write(channel: u8, data: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sci_read(channel: u8, buf: ?[*]u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sci_abort(channel: u8, direction: Ra8SciDir) callconv(.c) Ra8Err;
pub extern fn ra8_sci_read_stop(channel: u8, remaining: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_sci_baud_calculate(baud: u32, pclk_hz: u32, brr_out: ?*u16, clk_div_out: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_receive_suspend(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_receive_resume(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_write_dma(channel: u8, data: ?[*]const u8, len: u16, on_complete: Ra8DmaCompleteFn, ctx: ?*anyopaque, out_dma_channel: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_read_dma(channel: u8, out_buf: ?[*]u8, len: u16, on_complete: Ra8DmaCompleteFn, ctx: ?*anyopaque, out_dma_channel: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_dispatch_txi(channel: u8) callconv(.c) void;
pub extern fn ra8_sci_dispatch_rxi(channel: u8) callconv(.c) void;
pub extern fn ra8_sci_dispatch_eri(channel: u8) callconv(.c) void;

// ---- ra8_sci_lin.h ---------------------------------------------------------
pub const Ra8SciLinLimits = u8;
pub const k_ra8_sci_lin_id_max: Ra8SciLinLimits = 0x3F;

pub const Ra8SciLinTimerClk = u8;
pub const k_ra8_sci_lin_clk_div4: Ra8SciLinTimerClk = 1;
pub const k_ra8_sci_lin_clk_div16: Ra8SciLinTimerClk = 2;
pub const k_ra8_sci_lin_clk_div64: Ra8SciLinTimerClk = 3;

pub const Ra8SciLinRole = u8;
pub const k_ra8_sci_lin_role_commander: Ra8SciLinRole = 0;
pub const k_ra8_sci_lin_role_responder: Ra8SciLinRole = 1;

pub const Ra8SciLinChecksumMode = u8;
pub const k_ra8_sci_lin_checksum_classic: Ra8SciLinChecksumMode = 0;
pub const k_ra8_sci_lin_checksum_enhanced: Ra8SciLinChecksumMode = 1;

pub const Ra8SciLinCfg = extern struct {
    uart: Ra8SciCfg = .{},
    role: Ra8SciLinRole = 0,
    timer_clk: Ra8SciLinTimerClk = 0,
    break_field_len: u16 = 0,
};

pub extern fn ra8_sci_lin_init(channel: u8, cfg: ?*const Ra8SciLinCfg) callconv(.c) Ra8Err;
pub extern fn ra8_sci_lin_send_break(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_lin_send_header(channel: u8, id: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_lin_break_detected(channel: u8, out_detected: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_sci_lin_wait_break(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_lin_clear_status(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_lin_send_response(channel: u8, mode: Ra8SciLinChecksumMode, pid: u8, data: ?[*]const u8, len: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_lin_read_response(channel: u8, out_data: ?[*]u8, len: u8, out_checksum: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_lin_check_header(sync: u8, pid: u8, out_id: ?*u8, out_valid: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_sci_lin_check_response(mode: Ra8SciLinChecksumMode, pid: u8, data: ?[*]const u8, len: u8, received: u8, out_valid: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_sci_lin_pid(id: u8) callconv(.c) u8;
pub extern fn ra8_sci_lin_checksum(mode: Ra8SciLinChecksumMode, pid: u8, data: ?[*]const u8, len: u8, out_checksum: ?*u8) callconv(.c) Ra8Err;

// ---- ra8_spi.h & ra8_sci_spi.h ---------------------------------------------
pub const Ra8SpiMode = u8;
pub const k_ra8_spi_mode_0: Ra8SpiMode = 0;
pub const k_ra8_spi_mode_1: Ra8SpiMode = 1;
pub const k_ra8_spi_mode_2: Ra8SpiMode = 2;
pub const k_ra8_spi_mode_3: Ra8SpiMode = 3;

pub const Ra8SpiBitWidth = u8;
pub const k_ra8_spi_width_8: Ra8SpiBitWidth = 7;
pub const k_ra8_spi_width_16: Ra8SpiBitWidth = 15;
pub const k_ra8_spi_width_32: Ra8SpiBitWidth = 31;

pub const Ra8SpiCfg = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: Ra8SpiMode = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

pub const Ra8SpiErrMask = u8;
pub const k_ra8_spi_err_none: Ra8SpiErrMask = 0x00;
pub const k_ra8_spi_err_overrun: Ra8SpiErrMask = 0x01;
pub const k_ra8_spi_err_mode: Ra8SpiErrMask = 0x02;
pub const k_ra8_spi_err_parity: Ra8SpiErrMask = 0x04;
pub const k_ra8_spi_err_underrun: Ra8SpiErrMask = 0x08;

pub const Ra8SpiCompleteFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;

pub extern fn ra8_spi_init(channel: u8, cfg: ?*const Ra8SpiCfg) callconv(.c) Ra8Err;
pub extern fn ra8_spi_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_spi_controller_init(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_spi_write(channel: u8, tx: ?*const anyopaque, len: u32, bit_width: Ra8SpiBitWidth) callconv(.c) Ra8Err;
pub extern fn ra8_spi_read(channel: u8, rx: ?*anyopaque, len: u32, bit_width: Ra8SpiBitWidth) callconv(.c) Ra8Err;
pub extern fn ra8_spi_write_read(channel: u8, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, bit_width: Ra8SpiBitWidth) callconv(.c) Ra8Err;
pub extern fn ra8_spi_set_clock(channel: u8, baud_hz: u32, pclka_hz: u32) callconv(.c) Ra8Err;
pub extern fn ra8_spi_get_errors(channel: u8, out_mask: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_spi_clear_errors(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_spi_attach_transfer_handler(channel: u8, fn_cb: Ra8SpiCompleteFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_spi_enter_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_spi_exit_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_spi_b_target_init(channel: u8, cfg: ?*const Ra8SpiCfg) callconv(.c) Ra8Err;
pub extern fn ra8_spi_b_target_xfer(channel: u8, tx: u8, rx: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_spi_write_dma(channel: u8, data: ?[*]const u8, len: u16, on_complete: Ra8DmaCompleteFn, ctx: ?*anyopaque, out_dma_channel: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_spi_read_dma(channel: u8, out_buf: ?[*]u8, len: u16, on_complete: Ra8DmaCompleteFn, ctx: ?*anyopaque, out_dma_channel: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_spi_dispatch_spti(channel: u8) callconv(.c) void;
pub extern fn ra8_spi_dispatch_spri(channel: u8) callconv(.c) void;
pub extern fn ra8_spi_dispatch_spei(channel: u8) callconv(.c) void;

pub const Ra8SciSpiCfg = extern struct {
    baud_hz: u32 = 0,
    pclk_hz: u32 = 0,
    mode: Ra8SpiMode = 0,
    lsb_first: bool = false,
};

pub extern fn ra8_sci_spi_init(channel: u8, cfg: ?*const Ra8SciSpiCfg) callconv(.c) Ra8Err;
pub extern fn ra8_sci_spi_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_spi_set_clock(channel: u8, baud_hz: u32, pclk_hz: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sci_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_spi_xfer(channel: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) Ra8Err;

// ---- ra8_sdhi.h ------------------------------------------------------------
pub const Ra8SdhiEventFn = ?*const fn (?*anyopaque, u8, u32) callconv(.c) void;

pub const Ra8SdhiBusWidth = u8;
pub const k_ra8_sdhi_bus_width_unset: Ra8SdhiBusWidth = 0;
pub const k_ra8_sdhi_bus_width_1bit: Ra8SdhiBusWidth = 1;
pub const k_ra8_sdhi_bus_width_4bit: Ra8SdhiBusWidth = 4;
pub const k_ra8_sdhi_bus_width_8bit: Ra8SdhiBusWidth = 8;

pub extern fn ra8_sdhi_init(instance: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sdhi_send_command(instance: u8, cmd: u32, arg: u32, out_rsp: ?[*]u32) callconv(.c) Ra8Err;
pub extern fn ra8_sdhi_set_clock(instance: u8, divider: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sdhi_set_bus_width(instance: u8, width: Ra8SdhiBusWidth) callconv(.c) Ra8Err;
pub extern fn ra8_sdhi_set_bus_width_4bit(instance: u8, rca: u16) callconv(.c) Ra8Err;
pub extern fn ra8_sdhi_set_bus_width_8bit(instance: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sdhi_deinit(instance: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sdhi_get_status(instance: u8, out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_sdhi_clear_status(instance: u8, mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sdhi_attach_handler(fn_cb: Ra8SdhiEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_sdhi_dispatch(instance: u8) callconv(.c) void;
pub extern fn ra8_sdhi_enter_stop(instance: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sdhi_exit_stop(instance: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sdhi_read_block(instance: u8, lba: u32, buf: ?[*]u8, block_count: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sdhi_write_block(instance: u8, lba: u32, buf: ?[*]const u8, block_count: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sdhi_attach_dma(instance: u8, enable: u8) callconv(.c) Ra8Err;

// ---- ra8_systick.h ---------------------------------------------------------
pub const Ra8SystickLimit = u32;
pub const k_ra8_systick_rvr_max: Ra8SystickLimit = 0x00FF_FFFF;

pub const Ra8SystickClockSource = u8;
pub const k_ra8_systick_clk_external: Ra8SystickClockSource = 0;
pub const k_ra8_systick_clk_cpu: Ra8SystickClockSource = 1;

pub inline fn ra8_systick_reload_for(cpu_hz: u32, tick_hz: u32, out_reload: ?*u32) Ra8Err {
    const f = @extern(*const fn (cpu_hz: u32, tick_hz: u32, out_reload: ?*u32) callconv(.c) i32, .{ .name = "ra8_systick_reload_for" });
    return @intCast(f(cpu_hz, tick_hz, out_reload));
}
pub inline fn ra8_systick_configure(reload: u32, src: Ra8SystickClockSource, tick_irq: bool) Ra8Err {
    const f = @extern(*const fn (reload: u32, src: Ra8SystickClockSource, tick_irq: bool) callconv(.c) i32, .{ .name = "ra8_systick_configure" });
    return @intCast(f(reload, src, tick_irq));
}
pub inline fn ra8_systick_set_reload(reload: u32) Ra8Err {
    const f = @extern(*const fn (reload: u32) callconv(.c) i32, .{ .name = "ra8_systick_set_reload" });
    return @intCast(f(reload));
}
pub extern fn ra8_systick_current_value() callconv(.c) u32;
pub extern fn ra8_dwt_cyccnt_enable() callconv(.c) void;
pub extern fn ra8_dwt_cyccnt_reset() callconv(.c) void;
pub extern fn ra8_dwt_cyccnt_read() callconv(.c) u32;

// ---- ra8_tz_partition.h & ra8_tz_psar.h ------------------------------------
pub const Ra8TzPartitionLimits = u32;
pub const k_ra8_tz_partition_sram_bank_count: Ra8TzPartitionLimits = 4;
pub const k_ra8_tz_partition_sram_granule: Ra8TzPartitionLimits = 0x2000;

pub const Ra8TzPartition = extern struct {
    sau_regions: ?[*]const Ra8SauRegion = null,
    sram_boundary: ?[*]const u32 = null,
    sau_region_count: u8 = 0,
    sau_all_ns: bool = false,
};

pub fn ra8_tz_partition_validate(partition: ?*const Ra8TzPartition) Ra8Err {
    return ra8_tz.abi.ra8_tz_partition_validate(@ptrCast(@alignCast(partition)));
}
pub fn ra8_tz_partition_apply(partition: ?*const Ra8TzPartition) Ra8Err {
    return ra8_tz.abi.ra8_tz_partition_apply(@ptrCast(@alignCast(partition)));
}
pub fn ra8_tz_partition_board_map() *const Ra8TzPartition {
    return @ptrCast(@alignCast(ra8_tz.abi.ra8_tz_partition_board_map()));
}

pub const Ra8TzPsarLimits = u32;
pub const k_ra8_tz_psar_readback_spins: Ra8TzPsarLimits = 1000;

pub const ra8_tz_psar_set_ns = ra8_tz.abi.ra8_tz_psar_set_ns;

// ---- ra8_usb_device.h, ra8_usb_host.h, ra8_usb_hcdc.h ----------------------
pub const Ra8UsbSpeed = u8;
pub const k_ra8_usb_speed_fs: Ra8UsbSpeed = 0;
pub const k_ra8_usb_speed_hs: Ra8UsbSpeed = 1;

pub const Ra8UsbSetup = extern struct {
    bm_request_type: u8 = 0,
    b_request: u8 = 0,
    w_value: u16 = 0,
    w_index: u16 = 0,
    w_length: u16 = 0,
};

pub extern fn ra8_usb_host_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_host_deinit(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_host_bus_reset(speed: Ra8UsbSpeed, assert_reset: bool) callconv(.c) Ra8Err;
pub extern fn ra8_usb_host_set_uact(speed: Ra8UsbSpeed, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_usb_host_setup_request(speed: Ra8UsbSpeed, setup: ?*const Ra8UsbSetup) callconv(.c) Ra8Err;

pub const Ra8UsbHcdcPipe = u8;
pub const k_ra8_hcdc_pipe_bulk_in: Ra8UsbHcdcPipe = 1;
pub const k_ra8_hcdc_pipe_bulk_out: Ra8UsbHcdcPipe = 2;
pub const k_ra8_hcdc_pipe_intr_in: Ra8UsbHcdcPipe = 6;

pub const Ra8UsbHcdcPacket = u16;
pub const k_ra8_hcdc_bulk_max_packet_fs: Ra8UsbHcdcPacket = 64;
pub const k_ra8_hcdc_bulk_max_packet_hs: Ra8UsbHcdcPacket = 512;
pub const k_ra8_hcdc_intr_max_packet: Ra8UsbHcdcPacket = 8;

pub const Ra8UsbHcdcClass = u8;
pub const k_ra8_hcdc_class_comms: Ra8UsbHcdcClass = 0x02;
pub const k_ra8_hcdc_subclass_acm: Ra8UsbHcdcClass = 0x02;
pub const k_ra8_hcdc_protocol_at_v25: Ra8UsbHcdcClass = 0x01;
pub const k_ra8_hcdc_class_data: Ra8UsbHcdcClass = 0x0A;
pub const k_ra8_hcdc_subclass_zero: Ra8UsbHcdcClass = 0x00;
pub const k_ra8_hcdc_protocol_zero: Ra8UsbHcdcClass = 0x00;

pub const Ra8UsbHcdcRequest = u8;
pub const k_ra8_hcdc_req_set_line_coding: Ra8UsbHcdcRequest = 0x20;
pub const k_ra8_hcdc_req_get_line_coding: Ra8UsbHcdcRequest = 0x21;
pub const k_ra8_hcdc_req_set_control_line_state: Ra8UsbHcdcRequest = 0x22;

pub const Ra8UsbHcdcParity = u8;
pub const k_ra8_hcdc_parity_none: Ra8UsbHcdcParity = 0;
pub const k_ra8_hcdc_parity_odd: Ra8UsbHcdcParity = 1;
pub const k_ra8_hcdc_parity_even: Ra8UsbHcdcParity = 2;
pub const k_ra8_hcdc_parity_mark: Ra8UsbHcdcParity = 3;
pub const k_ra8_hcdc_parity_space: Ra8UsbHcdcParity = 4;

pub const Ra8UsbHcdcStopBits = u8;
pub const k_ra8_hcdc_stop_1: Ra8UsbHcdcStopBits = 0;
pub const k_ra8_hcdc_stop_1_5: Ra8UsbHcdcStopBits = 1;
pub const k_ra8_hcdc_stop_2: Ra8UsbHcdcStopBits = 2;

pub const Ra8UsbHcdcDevice = extern struct {
    device_address: u8 = 0,
    bulk_in_ep: u8 = 0,
    bulk_out_ep: u8 = 0,
    intr_in_ep: u8 = 0,
    bulk_in_max_packet: u16 = 0,
    bulk_out_max_packet: u16 = 0,
    vendor_id: u16 = 0,
    product_id: u16 = 0,
};

pub const Ra8UsbHcdcAttachFn = ?*const fn (?*anyopaque, ?*const Ra8UsbHcdcDevice) callconv(.c) void;

pub extern fn ra8_usb_hcdc_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hcdc_close() callconv(.c) Ra8Err;
pub extern fn ra8_usb_hcdc_attach_callback(on_attach: Ra8UsbHcdcAttachFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hcdc_send(data: ?[*]const u8, len: u16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hcdc_recv(out_buf: ?[*]u8, max_len: u16, got_len: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hcdc_set_line_coding(baud: u32, parity: Ra8UsbHcdcParity, stop_bits: Ra8UsbHcdcStopBits) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hcdc_step() callconv(.c) Ra8Err;

// ---- ra8_wdt.h -------------------------------------------------------------
pub const Ra8WdtClockDiv = u8;
pub const k_ra8_wdt_clkdiv_4: Ra8WdtClockDiv = 0x1;
pub const k_ra8_wdt_clkdiv_64: Ra8WdtClockDiv = 0x4;
pub const k_ra8_wdt_clkdiv_128: Ra8WdtClockDiv = 0xF;
pub const k_ra8_wdt_clkdiv_512: Ra8WdtClockDiv = 0x6;
pub const k_ra8_wdt_clkdiv_2048: Ra8WdtClockDiv = 0x7;
pub const k_ra8_wdt_clkdiv_8192: Ra8WdtClockDiv = 0x8;

pub const Ra8WdtTimeoutSel = u8;
pub const k_ra8_wdt_timeout_1024: Ra8WdtTimeoutSel = 0x0;
pub const k_ra8_wdt_timeout_4096: Ra8WdtTimeoutSel = 0x1;
pub const k_ra8_wdt_timeout_8192: Ra8WdtTimeoutSel = 0x2;
pub const k_ra8_wdt_timeout_16384: Ra8WdtTimeoutSel = 0x3;

pub const Ra8WdtWindowStart = u8;
pub const k_ra8_wdt_window_start_25: Ra8WdtWindowStart = 0x0;
pub const k_ra8_wdt_window_start_50: Ra8WdtWindowStart = 0x1;
pub const k_ra8_wdt_window_start_75: Ra8WdtWindowStart = 0x2;
pub const k_ra8_wdt_window_start_100: Ra8WdtWindowStart = 0x3;

pub const Ra8WdtWindowEnd = u8;
pub const k_ra8_wdt_window_end_75: Ra8WdtWindowEnd = 0x0;
pub const k_ra8_wdt_window_end_50: Ra8WdtWindowEnd = 0x1;
pub const k_ra8_wdt_window_end_25: Ra8WdtWindowEnd = 0x2;
pub const k_ra8_wdt_window_end_0: Ra8WdtWindowEnd = 0x3;

pub const Ra8WdtResetCtrl = u8;
pub const k_ra8_wdt_on_expiry_nmi: Ra8WdtResetCtrl = 0;
pub const k_ra8_wdt_on_expiry_reset: Ra8WdtResetCtrl = 1;

pub const Ra8WdtStopCtrl = u8;
pub const k_ra8_wdt_sleep_keep_count: Ra8WdtStopCtrl = 0;
pub const k_ra8_wdt_sleep_stop_count: Ra8WdtStopCtrl = 1;

pub const Ra8WdtOfsStrt = u8;
pub const k_ra8_wdt_ofs_strt_auto: Ra8WdtOfsStrt = 0;
pub const k_ra8_wdt_ofs_strt_register: Ra8WdtOfsStrt = 1;

pub const Ra8WdtStatusMask = u16;
pub const k_ra8_wdt_status_none: Ra8WdtStatusMask = 0x0000;
pub const k_ra8_wdt_status_underflow: Ra8WdtStatusMask = k_ra8_wdt_sr_undff;
pub const k_ra8_wdt_status_refresh: Ra8WdtStatusMask = k_ra8_wdt_sr_refef;

pub const Ra8WdtSubsCount = u8;
pub const k_ra8_wdt_max_subs: Ra8WdtSubsCount = 6;

pub const Ra8WdtClearTimeout = u32;
pub const k_ra8_wdt_clear_max_polls: Ra8WdtClearTimeout = 0x4000;

pub const Ra8WdtCfg = extern struct {
    timeout: Ra8WdtTimeoutSel = 0,
    clock_div: Ra8WdtClockDiv = 0,
    window_start: Ra8WdtWindowStart = 0,
    window_end: Ra8WdtWindowEnd = 0,
    on_expiry: Ra8WdtResetCtrl = 0,
    stop_in_sleep: Ra8WdtStopCtrl = 0,
};

pub const Ra8WdtOfsDecoded = extern struct {
    cfg: Ra8WdtCfg = .{},
    start_mode: Ra8WdtOfsStrt = 0,
    auto_start: bool = false,
};

pub const Ra8WdtEventFn = ?*const fn (?*anyopaque, u16) callconv(.c) void;
pub const Ra8WdtOfsReaderFn = ?*const fn (usize, ?*u32) callconv(.c) Ra8Err;

pub extern fn ra8_wdt_init(cfg: ?*const Ra8WdtCfg) callconv(.c) Ra8Err;
pub extern fn ra8_wdt_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_wdt_refresh_deferred() callconv(.c) void;
pub extern fn ra8_wdt_refresh_for(which: Ra8WdtInstance) callconv(.c) Ra8Err;
pub extern fn ra8_wdt_get_status(out_mask: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_wdt_clear_status() callconv(.c) Ra8Err;
pub extern fn ra8_wdt_clear_status_blocking(mask: u16) callconv(.c) Ra8Err;
pub extern fn ra8_wdt_get_counter(out_count: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_wdt_timeout_cycles_get(sel: Ra8WdtTimeoutSel, out_cycles: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_wdt_pclkb_divisor(div: Ra8WdtClockDiv, out_divisor: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_wdt_total_pclkb_cycles(sel: Ra8WdtTimeoutSel, div: Ra8WdtClockDiv, out_pclkb_cycles: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_wdt_attach_handler(fn_cb: Ra8WdtEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_wdt_subscribe(fn_cb: Ra8WdtEventFn, ctx: ?*anyopaque, out_slot: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_wdt_unsubscribe(slot: u8) callconv(.c) Ra8Err;
pub extern fn ra8_wdt_subscriber_count() callconv(.c) u8;
pub extern fn ra8_wdt_dispatch() callconv(.c) void;
pub extern fn ra8_wdt_install_nmi() callconv(.c) Ra8Err;
pub extern fn ra8_wdt_uninstall_nmi() callconv(.c) Ra8Err;
pub extern fn ra8_wdt_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_wdt_exit_stop() callconv(.c) Ra8Err;
pub extern fn ra8_wdt_ofs_reader_set(reader: Ra8WdtOfsReaderFn) callconv(.c) Ra8Err;
pub extern fn ra8_wdt_ofs_get(which: Ra8WdtInstance, out: ?*Ra8WdtOfsDecoded) callconv(.c) Ra8Err;

// ---- ra8_xspi.h ------------------------------------------------------------
pub const Ra8XspiEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub extern fn ra8_xspi_init(instance: u8, mode: Ra8XspiLioMode) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_direct_command(instance: u8, cmd_buf: ?[*]const u8, len: u8) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_flash_read(instance: u8, flash_addr: u32, buf: ?[*]u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_flash_program(instance: u8, flash_addr: u32, data: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_flash_erase_sector(instance: u8, flash_addr: u32) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_flash_read_status(instance: u8, out_status: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_flash_read_id(instance: u8, out_id: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_deinit(instance: u8) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_get_status(instance: u8, out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_clear_status(instance: u8, mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_attach_handler(instance: u8, fn_cb: Ra8XspiEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_dispatch(instance: u8) callconv(.c) void;
pub extern fn ra8_xspi_enter_stop(instance: u8) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_exit_stop(instance: u8) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_xip_enter(instance: u8, enter_code: u8, exit_code: u8) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_xip_exit(instance: u8) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_set_xip_mode(instance: u8, enable: bool, read_cmd: u8, addr_bytes: u8) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_set_dtr_mode(instance: u8, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_calibrate_dqs(instance: u8) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_suspend(instance: u8) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_resume(instance: u8) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_software_reset(instance: u8, cmd_bytes: u8) callconv(.c) Ra8Err;
