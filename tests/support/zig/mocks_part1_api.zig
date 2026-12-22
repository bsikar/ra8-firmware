//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for the first 43
//! `tests/mocks/tests/app_*_test.zig` integration test files (`RA8FW-1851`).
//!
//! Re-exports common error codes and host fake seams from
//! `hal_mocks_api`, peripheral register types/constants/accessors
//! directly from `ra8_regs`, and verified C ABI declarations matching both
//! `libs/*/inc/*.h` and the production Zig `export fn` implementations.

const common = @import("hal_mocks_api");
const soc = @import("ra8_regs");

// ---- Re-exports from hal_mocks_api -------------------------------
pub const ra8_err_t = common.ra8_err_t;
pub const k_ra8_ok = common.k_ra8_ok;
pub const k_ra8_fail = common.k_ra8_fail;
pub const k_ra8_err_no_mem = common.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = common.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = common.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = common.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = common.k_ra8_err_not_supported;
pub const k_ra8_err_timeout = common.k_ra8_err_timeout;
pub const k_ra8_err_busy = common.k_ra8_err_busy;
pub const k_ra8_err_no_data = common.k_ra8_err_no_data;
pub const k_ra8_err_would_block = common.k_ra8_err_would_block;
pub const k_ra8_err_exists = common.k_ra8_err_exists;
pub const k_ra8_err_empty = common.k_ra8_err_empty;
pub const k_ra8_err_cancelled = common.k_ra8_err_cancelled;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_hw_init_failed = common.k_ra8_err_hw_init_failed;
pub const k_ra8_err_hw_not_ready = common.k_ra8_err_hw_not_ready;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_hw_error = common.k_ra8_err_hw_error;
pub const k_ra8_err_out_of_range = common.k_ra8_err_out_of_range;
pub const k_ra8_err_crc_mismatch = common.k_ra8_err_crc_mismatch;
pub const k_ra8_err_nack = common.k_ra8_err_nack;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;

pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_time_reset = common.ra8_fake_time_reset;
pub const ra8_fake_time_advance_ms = common.ra8_fake_time_advance_ms;
pub const ra8_fake_irq_fire = common.ra8_fake_irq_fire;
pub const ra8_fake_xspi_flash_install = common.ra8_fake_xspi_flash_install;
pub const ra8_fake_xspi_flash_set_busy_polls = common.ra8_fake_xspi_flash_set_busy_polls;

pub const ra8_time_init = common.ra8_time_init;
pub const ra8_time_ms = common.ra8_time_ms;
pub const ra8_delay_ms = common.ra8_delay_ms;

pub const ra8_mstp_t = common.ra8_mstp_t;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;

pub const ra8_elc_event_t = common.ra8_elc_event_t;
pub const ra8_isr_handler_t = common.ra8_isr_handler_t;
pub const ra8_isr_init = common.ra8_isr_init;
pub const ra8_isr_register = common.ra8_isr_register;
pub const ra8_isr_unregister = common.ra8_isr_unregister;
pub const ra8_isr_dispatch = common.ra8_isr_dispatch;
pub const ra8_isr_set_dtc = common.ra8_isr_set_dtc;

pub const ra8_dmac_width_t = common.ra8_dmac_width_t;
pub const k_ra8_dmac_width_byte = common.k_ra8_dmac_width_byte;
pub const k_ra8_dmac_width_half = common.k_ra8_dmac_width_half;
pub const k_ra8_dmac_width_word = common.k_ra8_dmac_width_word;

pub const ra8_port_t = common.ra8_port_t;
pub const k_ra8_port_0 = common.k_ra8_port_0;
pub const k_ra8_port_1 = common.k_ra8_port_1;
pub const k_ra8_port_2 = common.k_ra8_port_2;
pub const k_ra8_port_3 = common.k_ra8_port_3;
pub const k_ra8_port_4 = common.k_ra8_port_4;
pub const k_ra8_port_5 = common.k_ra8_port_5;
pub const k_ra8_port_6 = common.k_ra8_port_6;
pub const k_ra8_port_7 = common.k_ra8_port_7;
pub const k_ra8_port_8 = common.k_ra8_port_8;
pub const k_ra8_port_9 = common.k_ra8_port_9;
pub const k_ra8_port_10 = common.k_ra8_port_10;
pub const k_ra8_port_11 = common.k_ra8_port_11;
pub const k_ra8_port_12 = common.k_ra8_port_12;
pub const k_ra8_port_13 = common.k_ra8_port_13;
pub const k_ra8_port_14 = common.k_ra8_port_14;

pub const ra8_pin_t = common.ra8_pin_t;
pub const k_ra8_pin_0 = common.k_ra8_pin_0;
pub const k_ra8_pin_1 = common.k_ra8_pin_1;
pub const k_ra8_pin_2 = common.k_ra8_pin_2;
pub const k_ra8_pin_3 = common.k_ra8_pin_3;
pub const k_ra8_pin_4 = common.k_ra8_pin_4;
pub const k_ra8_pin_5 = common.k_ra8_pin_5;
pub const k_ra8_pin_6 = common.k_ra8_pin_6;
pub const k_ra8_pin_7 = common.k_ra8_pin_7;
pub const k_ra8_pin_8 = common.k_ra8_pin_8;
pub const k_ra8_pin_9 = common.k_ra8_pin_9;
pub const k_ra8_pin_10 = common.k_ra8_pin_10;
pub const k_ra8_pin_11 = common.k_ra8_pin_11;
pub const k_ra8_pin_12 = common.k_ra8_pin_12;
pub const k_ra8_pin_13 = common.k_ra8_pin_13;
pub const k_ra8_pin_14 = common.k_ra8_pin_14;
pub const k_ra8_pin_15 = common.k_ra8_pin_15;

pub const ra8_port_pin_t = common.ra8_port_pin_t;
pub const k_ra8_pin_none = common.k_ra8_pin_none;
pub const k_ra8_pin_led1 = common.k_ra8_pin_led1;
pub const k_ra8_pin_led2 = common.k_ra8_pin_led2;
pub const k_ra8_pin_led3 = common.k_ra8_pin_led3;
pub const RA8_PIN = common.RA8_PIN;
pub const RA8_PIN_PORT = common.RA8_PIN_PORT;
pub const RA8_PIN_PIN = common.RA8_PIN_PIN;

pub const ra8_level_t = common.ra8_level_t;
pub const k_ra8_level_low = common.k_ra8_level_low;
pub const k_ra8_level_high = common.k_ra8_level_high;

pub const k_ra8_board_sdram_base = common.k_ra8_board_sdram_base;

// ---- Re-exports from ra8_regs -----------------------------------------------
pub const ra8_canfd = soc.canfd.ra8_canfd;
pub const ra8_ctms_mode_t = soc.canfd.ra8_ctms_mode_t;
pub const k_ra8_ctms_self_test_1 = soc.canfd.k_ra8_ctms_self_test_1;
pub const k_ra8_canfd_data_bytes_max = soc.canfd.k_ra8_canfd_data_bytes_max;

pub const ra8_crc_poly_t = soc.crc.ra8_crc_poly_t;
pub const k_ra8_crc_poly_32_ieee802_3 = soc.crc.k_ra8_crc_poly_32_ieee802_3;

pub const ra8_dmac = soc.dmac.ra8_dmac;
pub const k_ra8_dmreq_swreq_mask = soc.dmac.k_ra8_dmreq_swreq_mask;
pub const k_ra8_dmsts_act_mask = soc.dmac.k_ra8_dmsts_act_mask;

pub const ra8_doc = soc.doc.ra8_doc;
pub const k_ra8_doc_mode_add = soc.doc.k_ra8_doc_mode_add;
pub const k_ra8_doc_mask_oms = soc.doc.k_ra8_doc_mask_oms;

pub const r_dtc_xfer_info_t = soc.dtc.r_dtc_xfer_info_t;

pub const k_ra8_elc_event_icu_irq0 = soc.elc.k_ra8_elc_event_icu_irq0;

pub const k_ra8_etha_port_0 = soc.etha.k_ra8_etha_port_0;
pub const k_ra8_etha_port_count = soc.etha.k_ra8_etha_port_count;
pub const k_ra8_etha_opc_reset = soc.etha.k_ra8_etha_opc_reset;
pub const k_ra8_etha_opc_config = soc.etha.k_ra8_etha_opc_config;
pub const k_ra8_etha_opc_operation = soc.etha.k_ra8_etha_opc_operation;

pub const ra8_coma_rcec = soc.ether.ra8_coma_rcec;
pub const ra8_coma_cabpirm = soc.ether.ra8_coma_cabpirm;
pub const k_ra8_coma_rcec_rce = soc.ether.k_ra8_coma_rcec_rce;
pub const k_ra8_coma_rcec_ace_mask = soc.ether.k_ra8_coma_rcec_ace_mask;
pub const k_ra8_coma_cabpirm_bpiog = soc.ether.k_ra8_coma_cabpirm_bpiog;
pub const ra8_eswm_miirr = soc.ether.ra8_eswm_miirr;
pub const ra8_eswm_miicr0 = soc.ether.ra8_eswm_miicr0;
pub const ra8_eswm_miicr1 = soc.ether.ra8_eswm_miicr1;
pub const k_ra8_eswm_miirr_rgrst1 = soc.ether.k_ra8_eswm_miirr_rgrst1;
pub const k_ra8_eswm_miicr_miisel_rgmii = soc.ether.k_ra8_eswm_miicr_miisel_rgmii;
pub const k_ra8_eswm_miicr_txcide = soc.ether.k_ra8_eswm_miicr_txcide;

pub const ra8_glcdc_pixel_fmt_t = soc.glcdc.ra8_glcdc_pixel_fmt_t;
pub const k_ra8_glcdc_fmt_rgb565 = soc.glcdc.k_ra8_glcdc_fmt_rgb565;

pub const ra8_gpt = soc.gpt.ra8_gpt;

pub const i3c_i2c_regs = soc.i3c_i2c.i3c_i2c_regs;
pub const k_ra8_i3c_i2c_msk_ntst_tdbef0 = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_tdbef0;
pub const k_ra8_i3c_i2c_msk_ntst_rdbff0 = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_rdbff0;
pub const k_ra8_i3c_i2c_msk_bcst_bfref = soc.i3c_i2c.k_ra8_i3c_i2c_msk_bcst_bfref;

pub const ra8_icu_irqmd_t = soc.icu.ra8_icu_irqmd_t;
pub const ra8_icu_fclksel_t = soc.icu.ra8_icu_fclksel_t;
pub const k_ra8_icu_irqmd_falling = soc.icu.k_ra8_icu_irqmd_falling;
pub const k_ra8_icu_fclksel_pclkb_64 = soc.icu.k_ra8_icu_fclksel_pclkb_64;
pub const ra8_icu_ielsr = soc.icu.ra8_icu_ielsr;
pub const k_ra8_ielsr_iels_mask = soc.icu.k_ra8_ielsr_iels_mask;
pub const k_ra8_ielsr_ir_mask = soc.icu.k_ra8_ielsr_ir_mask;
pub const k_ra8_ielsr_dtce_mask = soc.icu.k_ra8_ielsr_dtce_mask;

pub const ra8_ipc_core_id_t = soc.ipc.ra8_ipc_core_id_t;
pub const k_ra8_ipc_core_cpu0 = soc.ipc.k_ra8_ipc_core_cpu0;
pub const k_ra8_ipc_core_cpu1 = soc.ipc.k_ra8_ipc_core_cpu1;
pub const k_ra8_ipc_sta_mask_rdy = soc.ipc.k_ra8_ipc_sta_mask_rdy;
pub const ra8_ipc_channel = soc.ipc.ra8_ipc_channel;

pub const ra8_sleep_mode_t = soc.lpm.ra8_sleep_mode_t;
pub const ra8_lpm_dcssmode_t = soc.lpm.ra8_lpm_dcssmode_t;
pub const ra8_lpm_sscr1_ss2lp_t = soc.lpm.ra8_lpm_sscr1_ss2lp_t;
pub const ra8_lpm_dpsier_idx_t = soc.lpm.ra8_lpm_dpsier_idx_t;
pub const k_ra8_lpm_lpscr_off = soc.lpm.k_ra8_lpm_lpscr_off;
pub const k_ra8_lpm_prcr_off = soc.lpm.k_ra8_lpm_prcr_off;
pub const k_ra8_lpm_dpsier2_off = soc.lpm.k_ra8_lpm_dpsier2_off;
pub const k_ra8_sleep_mode_deep_sleep = soc.lpm.k_ra8_sleep_mode_deep_sleep;
pub const k_ra8_sleep_mode_deep_standby_1 = soc.lpm.k_ra8_sleep_mode_deep_standby_1;
pub const k_ra8_sleep_mode_deep_standby_2 = soc.lpm.k_ra8_sleep_mode_deep_standby_2;
pub const k_ra8_lpm_dcssmode_128us = soc.lpm.k_ra8_lpm_dcssmode_128us;
pub const k_ra8_lpm_ss2lp_default = soc.lpm.k_ra8_lpm_ss2lp_default;
pub const k_ra8_lpm_prcr_prc1_msk = soc.lpm.k_ra8_lpm_prcr_prc1_msk;
pub const k_ra8_lpm_dpsier_idx_2 = soc.lpm.k_ra8_lpm_dpsier_idx_2;
pub const k_ra8_lpm_dpsier2_drtcaie_mask = soc.lpm.k_ra8_lpm_dpsier2_drtcaie_mask;
pub const k_ra8_lpm_wupen0_rtcalm = soc.lpm.k_ra8_lpm_wupen0_rtcalm;
pub const ra8_lpm_sysc_reg8 = soc.lpm.ra8_lpm_sysc_reg8;
pub const ra8_lpm_sysc_reg16 = soc.lpm.ra8_lpm_sysc_reg16;

pub const k_ra8_mstp_eswm = soc.mstp.k_ra8_mstp_eswm;

pub const ra8_xspi_lio_mode_t = soc.ospi.ra8_xspi_lio_mode_t;
pub const k_ra8_xspi_lio_1s1s1s = soc.ospi.k_ra8_xspi_lio_1s1s1s;

pub const ra8_port = soc.port.ra8_port;
pub const k_ra8_pcntr_high_half_shift = soc.port.k_ra8_pcntr_high_half_shift;

pub const ra8_sys_oscsf = soc.system.ra8_sys_oscsf;

// ---- fw_crypto.h -------------------------------------------------------
pub const fw_psa_limits_t = u8;
pub const k_ra8_psa_max_keys: fw_psa_limits_t = 16;
pub const k_ra8_psa_max_key_bytes: fw_psa_limits_t = 96;
pub const k_ra8_psa_sha256_len: fw_psa_limits_t = 32;
pub const k_ra8_psa_gcm_nonce_len: fw_psa_limits_t = 12;
pub const k_ra8_psa_gcm_tag_len: fw_psa_limits_t = 16;
pub const k_ra8_psa_max_sig_bytes: fw_psa_limits_t = 96;

pub const fw_psa_key_type_t = u8;
pub const k_ra8_psa_key_type_raw: fw_psa_key_type_t = 0;
pub const k_ra8_psa_key_type_aes: fw_psa_key_type_t = 1;
pub const k_ra8_psa_key_type_hmac: fw_psa_key_type_t = 2;
pub const k_ra8_psa_key_type_ecc_p256_priv: fw_psa_key_type_t = 3;
pub const k_ra8_psa_key_type_ecc_p256_pub: fw_psa_key_type_t = 4;

pub const fw_psa_alg_t = u8;
pub const k_ra8_psa_alg_none: fw_psa_alg_t = 0;
pub const k_ra8_psa_alg_sha_256: fw_psa_alg_t = 1;
pub const k_ra8_psa_alg_aes_gcm: fw_psa_alg_t = 2;
pub const k_ra8_psa_alg_ecdsa_sha_256: fw_psa_alg_t = 3;

pub const fw_psa_key_usage_t = u32;
pub const k_ra8_psa_usage_none: fw_psa_key_usage_t = 0x00;
pub const k_ra8_psa_usage_sign: fw_psa_key_usage_t = 0x01;
pub const k_ra8_psa_usage_verify: fw_psa_key_usage_t = 0x02;
pub const k_ra8_psa_usage_encrypt: fw_psa_key_usage_t = 0x04;
pub const k_ra8_psa_usage_decrypt: fw_psa_key_usage_t = 0x08;
pub const k_ra8_psa_usage_derive: fw_psa_key_usage_t = 0x10;

pub const fw_psa_key_handle = opaque {};
pub const fw_psa_key_t = ?*fw_psa_key_handle;

pub const fw_psa_key_attr_t = extern struct {
    type: fw_psa_key_type_t = 0,
    alg: fw_psa_alg_t = 0,
    usage: fw_psa_key_usage_t = 0,
};

pub extern fn fw_crypto_init() callconv(.c) ra8_err_t;
pub extern fn fw_crypto_deinit() callconv(.c) ra8_err_t;
pub extern fn fw_psa_key_import(
    out_handle: ?*fw_psa_key_t,
    attr: ?*const fw_psa_key_attr_t,
    data: ?[*]const u8,
    data_len: usize,
) callconv(.c) ra8_err_t;
pub extern fn fw_psa_key_destroy(handle: fw_psa_key_t) callconv(.c) ra8_err_t;
pub extern fn fw_psa_aead_encrypt(
    handle: fw_psa_key_t,
    alg: fw_psa_alg_t,
    nonce: ?[*]const u8,
    nonce_len: usize,
    aad: ?[*]const u8,
    aad_len: usize,
    plain: ?[*]const u8,
    plain_len: usize,
    out: ?[*]u8,
    out_cap: usize,
    out_len: ?*usize,
) callconv(.c) ra8_err_t;
pub extern fn fw_psa_aead_decrypt(
    handle: fw_psa_key_t,
    alg: fw_psa_alg_t,
    nonce: ?[*]const u8,
    nonce_len: usize,
    aad: ?[*]const u8,
    aad_len: usize,
    cipher: ?[*]const u8,
    cipher_len: usize,
    out: ?[*]u8,
    out_cap: usize,
    out_len: ?*usize,
) callconv(.c) ra8_err_t;

// ---- ra8_acmphs.h ----------------------------------------------------------
pub const ra8_acmphs_edge_t = u8;
pub const k_ra8_acmphs_edge_none: ra8_acmphs_edge_t = 0;
pub const k_ra8_acmphs_edge_rise: ra8_acmphs_edge_t = 1;
pub const k_ra8_acmphs_edge_fall: ra8_acmphs_edge_t = 2;
pub const k_ra8_acmphs_edge_both: ra8_acmphs_edge_t = 3;

pub const ra8_acmphs_cfg_t = extern struct {
    ivpsel: u8 = 0,
    ivrefsel: u8 = 0,
    edge: ra8_acmphs_edge_t = 0,
    filter_en: bool = false,
    invert_out: bool = false,
};

pub extern fn ra8_acmphs_init() callconv(.c) ra8_err_t;
pub extern fn ra8_acmphs_channel_init(channel: u8, cfg: ?*const ra8_acmphs_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_acmphs_read_output(channel: u8, out: ?*ra8_level_t) callconv(.c) ra8_err_t;

// ---- ra8_adc.h -------------------------------------------------------------
pub const ra8_adc_resolution_t = u8;
pub const k_ra8_adc_res_16bit: ra8_adc_resolution_t = 0;
pub const k_ra8_adc_res_14bit: ra8_adc_resolution_t = 1;
pub const k_ra8_adc_res_12bit: ra8_adc_resolution_t = 2;
pub const k_ra8_adc_res_10bit: ra8_adc_resolution_t = 3;

pub const ra8_adc_trigger_t = u8;
pub const k_ra8_adc_trig_software: ra8_adc_trigger_t = 0;
pub const k_ra8_adc_trig_external: ra8_adc_trigger_t = 1;
pub const k_ra8_adc_trig_elc: ra8_adc_trigger_t = 2;

pub const ra8_adc_cfg_t = extern struct {
    resolution: ra8_adc_resolution_t = 0,
    trigger: ra8_adc_trigger_t = 0,
    right_aligned: bool = false,
    scan_mode: bool = false,
};

pub extern fn ra8_adc_init_configured(cfg: ?*const ra8_adc_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_read_channel(channel: u8, out_raw: ?*u16) callconv(.c) ra8_err_t;

// ---- ra8_board_ek_ra8d2_connectors.h ---------------------------------------
pub const ra8_board_led_id_t = u8;
pub const k_ra8_board_led1: ra8_board_led_id_t = 0;
pub const k_ra8_board_led2: ra8_board_led_id_t = 1;
pub const k_ra8_board_led3: ra8_board_led_id_t = 2;
pub const k_ra8_board_led_blue: ra8_board_led_id_t = k_ra8_board_led1;
pub const k_ra8_board_led_green: ra8_board_led_id_t = k_ra8_board_led2;
pub const k_ra8_board_led_red: ra8_board_led_id_t = k_ra8_board_led3;
pub const k_ra8_board_led_count: ra8_board_led_id_t = 3;

pub const ra8_board_sw_id_t = u8;
pub const k_ra8_board_sw1: ra8_board_sw_id_t = 0;
pub const k_ra8_board_sw2: ra8_board_sw_id_t = 1;
pub const k_ra8_board_sw_count: ra8_board_sw_id_t = 2;

pub const ra8_board_sw_state_t = u8;
pub const k_ra8_board_sw_released: ra8_board_sw_state_t = 0;
pub const k_ra8_board_sw_pressed: ra8_board_sw_state_t = 1;

pub inline fn ra8_board_led_init(led: ra8_board_led_id_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_init(led: ra8_board_led_id_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(led));
}
pub inline fn ra8_board_led_on(led: ra8_board_led_id_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_on(led: ra8_board_led_id_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
pub inline fn ra8_board_led_off(led: ra8_board_led_id_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_off(led: ra8_board_led_id_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_off(led));
}
pub inline fn ra8_board_led_toggle(led: ra8_board_led_id_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: ra8_board_led_id_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
pub inline fn ra8_board_sw_init(sw: ra8_board_sw_id_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_sw_init(sw: ra8_board_sw_id_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_sw_init(sw));
}
pub inline fn ra8_board_sw_read(sw: ra8_board_sw_id_t, out_pressed: ?*ra8_board_sw_state_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_sw_read(sw: ra8_board_sw_id_t, out_pressed: ?*ra8_board_sw_state_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_sw_read(sw, out_pressed));
}

// ---- ra8_canfd.h -----------------------------------------------------------
pub const ra8_canfd_frame_t = extern struct {
    id: u32 = 0,
    dlc: u8 = 0,
    is_extended: u8 = 0,
    is_fd: u8 = 0,
    is_brs: u8 = 0,
    data: [k_ra8_canfd_data_bytes_max]u8 = @splat(0),
};

pub extern fn ra8_canfd_init(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_set_bitrate(channel: u8, bitrate_bps: u32, data_bitrate_bps: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_transmit(channel: u8, frame: ?*const ra8_canfd_frame_t) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_receive(channel: u8, out_frame: ?*ra8_canfd_frame_t) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_filter_set(filter_id: u16, accept_id: u32, mask: u32, dlc: u8) callconv(.c) ra8_err_t;
// Note: `canfd_ctrl_abi.zig` exports `mode: c_uint`; `ra8_ctms_mode_t` (`u8`)
// widens implicitly to `c_uint`, ensuring full 32-bit zero-extension across the ABI.
pub extern fn ra8_canfd_set_test_mode(channel: u8, mode: c_uint) callconv(.c) ra8_err_t;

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

pub extern fn ra8_cgc_init() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_get_clock_hz(id: ra8_clock_id_t, out_hz: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_eswclk_init() callconv(.c) ra8_err_t;

// ---- ra8_crc.h -------------------------------------------------------------
pub extern fn ra8_crc_init(poly: ra8_crc_poly_t) callconv(.c) ra8_err_t;
pub extern fn ra8_crc_compute(data: ?[*]const u8, len: u32, out_crc: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_crc_reset() callconv(.c) void;

// ---- ra8_dac_b.h -----------------------------------------------------------
pub const ra8_dac_b_vref_t = u8;
pub const k_ra8_dac_b_vref_normal: ra8_dac_b_vref_t = 0;
pub const k_ra8_dac_b_vref_low: ra8_dac_b_vref_t = 1;

pub const ra8_dac_b_data_format_t = u8;
pub const k_ra8_dac_b_format_right: ra8_dac_b_data_format_t = 0;
pub const k_ra8_dac_b_format_left: ra8_dac_b_data_format_t = 1;

pub const ra8_dac_b_cfg_t = extern struct {
    vref: ra8_dac_b_vref_t = 0,
    data_format: ra8_dac_b_data_format_t = 0,
    internal_output_enabled: bool = false,
    enable_channel0: bool = false,
    enable_channel1: bool = false,
};

pub extern fn ra8_dac_b_init_configured(cfg: ?*const ra8_dac_b_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dac_b_write(channel: u8, value: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_dac_b_set_output_enable(channel: u8, enable: bool) callconv(.c) ra8_err_t;

// ---- ra8_display_pal.h & ra8_display_pal_lcd.h -----------------------------
pub const display_pixfmt_t = u8;
pub const k_display_pixfmt_rgb565: display_pixfmt_t = 0;
pub const k_display_pixfmt_rgb888: display_pixfmt_t = 1;
pub const k_display_pixfmt_grey4: display_pixfmt_t = 2;
pub const k_display_pixfmt_grey1: display_pixfmt_t = 3;

pub const display_refresh_hint_t = u8;
pub const k_display_refresh_fast: display_refresh_hint_t = 0;
pub const k_display_refresh_quality: display_refresh_hint_t = 1;
pub const k_display_refresh_init: display_refresh_hint_t = 2;

pub const display_caps_t = extern struct {
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: display_pixfmt_t = 0,
    stride_bytes: u32 = 0,
    refresh_latency_us_typ: u32 = 0,
    supports_partial_update: bool = false,
    continuous_refresh: bool = false,
};

pub const display_fb_t = extern struct {
    pixels: ?*anyopaque = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: display_pixfmt_t = 0,
};

pub const display_rect_t = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
};

pub const display_backend_iface_t = extern struct {
    init: ?*const fn (cfg: ?*const display_cfg_t, out_ctx: ?*?*anyopaque) callconv(.c) ra8_err_t = null,
    get_caps: ?*const fn (ctx: ?*const anyopaque, out: ?*display_caps_t) callconv(.c) ra8_err_t = null,
    get_framebuffer: ?*const fn (ctx: ?*const anyopaque, out: ?*display_fb_t) callconv(.c) ra8_err_t = null,
    flush: ?*const fn (ctx: ?*anyopaque, rect: display_rect_t, hint: display_refresh_hint_t) callconv(.c) ra8_err_t = null,
    clear: ?*const fn (ctx: ?*anyopaque, color: u32) callconv(.c) ra8_err_t = null,
    deinit: ?*const fn (ctx: ?*anyopaque) callconv(.c) ra8_err_t = null,
};

pub const display_handle_t = extern struct {
    iface: ?*const display_backend_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub const display_cfg_t = extern struct {
    iface: ?*const display_backend_iface_t = null,
    framebuffer: ?*anyopaque = null,
    framebuffer_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: display_pixfmt_t = 0,
    panel_timing: ?*const anyopaque = null,
};

pub extern const k_display_backend_lcd_ra8_glcdc: display_backend_iface_t;

pub extern fn display_init(cfg: ?*const display_cfg_t, out_handle: ?*?*display_handle_t) callconv(.c) ra8_err_t;
pub extern fn display_get_caps(d: ?*const display_handle_t, out: ?*display_caps_t) callconv(.c) ra8_err_t;
pub extern fn display_get_framebuffer(d: ?*const display_handle_t, out: ?*display_fb_t) callconv(.c) ra8_err_t;
pub extern fn display_flush(d: ?*const display_handle_t, rect: display_rect_t, hint: display_refresh_hint_t) callconv(.c) ra8_err_t;
pub extern fn display_clear(d: ?*const display_handle_t, color: u32) callconv(.c) ra8_err_t;
pub extern fn display_deinit(d: ?*const display_handle_t) callconv(.c) ra8_err_t;
pub extern fn display_full_rect(d: ?*const display_handle_t) callconv(.c) display_rect_t;

// ---- ra8_dmac.h ------------------------------------------------------------
pub const ra8_dmac_mode_t = u8;
pub const k_ra8_dmac_mode_normal: ra8_dmac_mode_t = 0;
pub const k_ra8_dmac_mode_repeat: ra8_dmac_mode_t = 1;
pub const k_ra8_dmac_mode_block: ra8_dmac_mode_t = 2;
pub const k_ra8_dmac_mode_repeat_block: ra8_dmac_mode_t = 3;

pub const ra8_dmac_repeat_area_t = u8;
pub const k_ra8_dmac_repeat_area_dest: ra8_dmac_repeat_area_t = 0;
pub const k_ra8_dmac_repeat_area_src: ra8_dmac_repeat_area_t = 1;
pub const k_ra8_dmac_repeat_area_none: ra8_dmac_repeat_area_t = 2;

pub const ra8_dmac_config_t = extern struct {
    src: u32 = 0,
    dst: u32 = 0,
    count: u16 = 0,
    width: ra8_dmac_width_t = 0,
    src_inc: bool = false,
    dst_inc: bool = false,
    mode: ra8_dmac_mode_t = 0,
    block_count: u16 = 0,
    repeat_area: ra8_dmac_repeat_area_t = 0,
    irq_each: bool = false,
    enable_dtie: bool = false,
};

pub extern fn ra8_dmac_start(channel: u8, cfg: ?*const ra8_dmac_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dmac_start_block(channel: u8, cfg: ?*const ra8_dmac_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dmac_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_dmac_software_trigger(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_dmac_wait_idle(channel: u8, poll_limit: u32) callconv(.c) ra8_err_t;

// ---- ra8_dual_core.h -------------------------------------------------------
pub extern fn ra8_cpu1_release(entry: ?*anyopaque, sp: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_cpu1_halt() callconv(.c) ra8_err_t;
pub extern fn ra8_cpu1_is_running() callconv(.c) bool;

// ---- ra8_eth.h -------------------------------------------------------------
pub const ra8_eth_mii_port_t = u8;
pub const k_ra8_eth_mii_port_0: ra8_eth_mii_port_t = 0;
pub const k_ra8_eth_mii_port_1: ra8_eth_mii_port_t = 1;
pub const k_ra8_eth_mii_port_count: ra8_eth_mii_port_t = 2;

pub extern fn ra8_eth_rgmii_select(port: ra8_eth_mii_port_t) callconv(.c) ra8_err_t;

// ---- ra8_glcdc.h & ra8_panel_timing.h --------------------------------------
pub const ra8_glcdc_timing_t = extern struct {
    h_active: u16 = 0,
    h_front: u16 = 0,
    h_back: u16 = 0,
    h_sync: u16 = 0,
    v_active: u16 = 0,
    v_front: u16 = 0,
    v_back: u16 = 0,
    v_sync: u16 = 0,
};

pub const s_ra8_panel_ek_ra8d2_timing: ra8_glcdc_timing_t = .{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

pub const ra8_glcdc_config_t = extern struct {
    framebuffer_addr: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    format: ra8_glcdc_pixel_fmt_t = 0,
    timing: ra8_glcdc_timing_t = .{},
};

pub const ra8_glcdc_layer2_cfg_t = extern struct {
    framebuffer_addr: u32 = 0,
    line_stride_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pos_x: u16 = 0,
    pos_y: u16 = 0,
    format: ra8_glcdc_pixel_fmt_t = 0,
    alpha: u8 = 0,
};

pub const ra8_glcdc_blend_mode_t = u8;
pub const k_ra8_blend_overwrite: ra8_glcdc_blend_mode_t = 0;
pub const k_ra8_blend_normal: ra8_glcdc_blend_mode_t = 1;
pub const k_ra8_blend_alpha: ra8_glcdc_blend_mode_t = 2;

pub extern fn ra8_glcdc_init(cfg: ?*const ra8_glcdc_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_start(enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_set_layer2(cfg: ?*const ra8_glcdc_layer2_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_set_blend(mode: ra8_glcdc_blend_mode_t, global_alpha: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_set_background_color(argb: u32) callconv(.c) ra8_err_t;

// ---- ra8_gpio_constants.h & ra8_port_utils.h -------------------------------
pub const ra8_psel_t = u8;
pub const k_ra8_psel_iic: ra8_psel_t = 0x07;

pub extern fn ra8_pfs_route_peripheral(pin: ra8_port_pin_t, psel: ra8_psel_t, owner: ?[*:0]const u8) callconv(.c) ra8_err_t;

// ---- ra8_gpt.h & ra8_gpt_capture.h -----------------------------------------
pub const ra8_gpt_mode_t = u8;
pub const k_ra8_gpt_mode_saw_pwm: ra8_gpt_mode_t = 0;
pub const k_ra8_gpt_mode_saw_one_shot: ra8_gpt_mode_t = 1;
pub const k_ra8_gpt_mode_triangle_pwm: ra8_gpt_mode_t = 4;
pub const k_ra8_gpt_mode_triangle_pwm2: ra8_gpt_mode_t = 5;
pub const k_ra8_gpt_mode_triangle_pwm3: ra8_gpt_mode_t = 6;

pub const ra8_gpt_prescaler_t = u8;
pub const k_ra8_gpt_ps_div_1: ra8_gpt_prescaler_t = 0;
pub const k_ra8_gpt_ps_div_4: ra8_gpt_prescaler_t = 1;
pub const k_ra8_gpt_ps_div_16: ra8_gpt_prescaler_t = 2;
pub const k_ra8_gpt_ps_div_64: ra8_gpt_prescaler_t = 3;
pub const k_ra8_gpt_ps_div_256: ra8_gpt_prescaler_t = 4;
pub const k_ra8_gpt_ps_div_1024: ra8_gpt_prescaler_t = 5;

pub const ra8_gpt_ccr_sel_t = u8;
pub const k_ra8_gpt_ccr_a: ra8_gpt_ccr_sel_t = 0;
pub const k_ra8_gpt_ccr_b: ra8_gpt_ccr_sel_t = 1;

pub const ra8_gpt_cfg_t = extern struct {
    mode: ra8_gpt_mode_t = 0,
    prescaler: ra8_gpt_prescaler_t = 0,
    period: u32 = 0,
    duty_a: u32 = 0,
    duty_b: u32 = 0,
    auto_start: bool = false,
};

pub const ra8_gpt_capture_source_t = u32;
pub const k_ra8_gpt_cap_src_none: ra8_gpt_capture_source_t = 0x0000_0000;
pub const k_ra8_gpt_cap_src_ioca_rising: ra8_gpt_capture_source_t = 0x0000_0300;

pub const ra8_gpt_count_source_t = u32;
pub const k_ra8_gpt_cnt_src_none: ra8_gpt_count_source_t = 0x0000_0000;
pub const k_ra8_gpt_cnt_src_ioca_rising: ra8_gpt_count_source_t = 0x0000_0300;

pub extern fn ra8_gpt_init(channel: u8, cfg: ?*const ra8_gpt_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_read(channel: u8, out: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_set_duty(channel: u8, which: ra8_gpt_ccr_sel_t, value: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_capture_configure(channel: u8, which: ra8_gpt_ccr_sel_t, source_mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_capture_read(channel: u8, which: ra8_gpt_ccr_sel_t, out_value: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_event_count_configure(channel: u8, up_source: u32, down_source: u32) callconv(.c) ra8_err_t;

// ---- ra8_i2c.h -------------------------------------------------------------
pub const ra8_i2c_cfg_t = extern struct {
    bus_hz: u32 = 0,
    pclkb_hz: u32 = 0,
};

pub extern fn ra8_i2c_init(channel: u8, cfg: ?*const ra8_i2c_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_scan(channel: u8, peripheral_7b: u8, out_acked: ?*bool) callconv(.c) ra8_err_t;

// ---- ra8_i3c.h -------------------------------------------------------------
pub const ra8_i3c_mode_t = u8;
pub const k_ra8_i3c_mode_native: ra8_i3c_mode_t = 0;
pub const k_ra8_i3c_mode_i2c: ra8_i3c_mode_t = 1;

pub const ra8_i3c_cfg_t = extern struct {
    mode: ra8_i3c_mode_t = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const ra8_i3c_peripheral_cfg_t = extern struct {
    peripheral_addr_7b: u8 = 0,
    general_call: u8 = 0,
};

pub const ra8_i3c_peripheral_status_t = u8;
pub const k_ra8_i3c_peripheral_status_idle: ra8_i3c_peripheral_status_t = 0x00;
pub const k_ra8_i3c_peripheral_status_aas: ra8_i3c_peripheral_status_t = 0x01;
pub const k_ra8_i3c_peripheral_status_rx_full: ra8_i3c_peripheral_status_t = 0x02;
pub const k_ra8_i3c_peripheral_status_tx_empty: ra8_i3c_peripheral_status_t = 0x04;
pub const k_ra8_i3c_peripheral_status_stop: ra8_i3c_peripheral_status_t = 0x08;
pub const k_ra8_i3c_peripheral_status_nack: ra8_i3c_peripheral_status_t = 0x10;

pub extern fn ra8_i3c_init(channel: u8, cfg: ?*const ra8_i3c_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_scan(channel: u8, addr: u8, out_acked: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_peripheral_open(channel: u8, cfg: ?*const ra8_i3c_peripheral_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_peripheral_status(channel: u8, out_mask: ?*u8) callconv(.c) ra8_err_t;

// ---- ra8_icu.h -------------------------------------------------------------
pub const ra8_icu_irq_cfg_t = extern struct {
    sense: ra8_icu_irqmd_t = 0,
    filter_div: ra8_icu_fclksel_t = 0,
    filter_en: bool = false,
};

pub extern fn ra8_icu_init() callconv(.c) ra8_err_t;
pub extern fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: ?*const ra8_icu_irq_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_icu_read_irqcr(irq_num: u8, out_val: ?*u8) callconv(.c) ra8_err_t;

// ---- ra8_io_i2c_bus.h ------------------------------------------------------
pub const ra8_io_i2c_bus_iface_t = opaque {};

pub const ra8_io_i2c_bus_t = extern struct {
    iface: ?*const ra8_io_i2c_bus_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_io_i2c_bus_transfer(
    bus: ?*const ra8_io_i2c_bus_t,
    addr: u8,
    wr: ?[*]const u8,
    wr_len: u32,
    rd: ?[*]u8,
    rd_len: u32,
) callconv(.c) ra8_err_t;

// ---- ra8_ipc.h / ra8_ipc_types.h / ra8_ipc_xfer.h --------------------------
pub const ra8_ipc_event_t = u32;
pub const k_ra8_ipc_event_msg_ready: ra8_ipc_event_t = 0x0001_0000;

pub const ra8_ipc_config_t = extern struct {
    channel: u8 = 0,
    reset_fifo: bool = false,
    clear_status: bool = false,
    event_mask: u32 = 0,
};

pub extern fn ra8_ipc_init(cfg: ?*const ra8_ipc_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_channel_for_send(core: ra8_ipc_core_id_t, pair: u8, out_channel: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_channel_for_recv(core: ra8_ipc_core_id_t, pair: u8, out_channel: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_send_message(channel: u8, message: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_recv_message(channel: u8, out_msg: ?*u32) callconv(.c) ra8_err_t;

// ---- ra8_iwdt.h ------------------------------------------------------------
pub extern fn ra8_iwdt_init() callconv(.c) ra8_err_t;
pub extern fn ra8_iwdt_refresh_deferred() callconv(.c) void;
pub extern fn ra8_iwdt_clear_status() callconv(.c) ra8_err_t;
pub extern fn ra8_iwdt_get_counter(out_counter: ?*u16) callconv(.c) ra8_err_t;

// ---- ra8_lpm.h -------------------------------------------------------------
pub const ra8_lpm_config_t = extern struct {
    io_port_keep: bool = false,
    opa_bus_keep: bool = false,
    sscr_fast_return: bool = false,
    dcdc_softstart: ra8_lpm_dcssmode_t = 0,
    sscr_low_power: ra8_lpm_sscr1_ss2lp_t = 0,
};

pub extern fn ra8_lpm_init(cfg: ?*const ra8_lpm_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_prcr_unlock() callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_prcr_relock() callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_arm_wupen0_bits(bits: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_arm_dpsier(idx: ra8_lpm_dpsier_idx_t, value: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_enter_sleep(mode: ra8_sleep_mode_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_get_status(out: ?*u32) callconv(.c) ra8_err_t;

// ---- ra8_systick.h ---------------------------------------------------------
pub const ra8_systick_clock_source_t = u8;
pub const k_ra8_systick_clk_external: ra8_systick_clock_source_t = 0;
pub const k_ra8_systick_clk_cpu: ra8_systick_clock_source_t = 1;

pub inline fn ra8_systick_reload_for(cpu_hz: u32, tick_hz: u32, out_reload: ?*u32) ra8_err_t {
    const Abi = struct {
        extern fn ra8_systick_reload_for(cpu_hz: u32, tick_hz: u32, out_reload: ?*u32) callconv(.c) i32;
    };
    return @intCast(Abi.ra8_systick_reload_for(cpu_hz, tick_hz, out_reload));
}
pub inline fn ra8_systick_configure(reload: u32, src: ra8_systick_clock_source_t, tick_irq: bool) ra8_err_t {
    const Abi = struct {
        extern fn ra8_systick_configure(reload: u32, src: ra8_systick_clock_source_t, tick_irq: bool) callconv(.c) i32;
    };
    return @intCast(Abi.ra8_systick_configure(reload, src, tick_irq));
}
pub extern fn ra8_dwt_cyccnt_enable() callconv(.c) void;
pub extern fn ra8_dwt_cyccnt_reset() callconv(.c) void;
pub extern fn ra8_dwt_cyccnt_read() callconv(.c) u32;

// ---- ra8_xspi.h ------------------------------------------------------------
// Note: `xspi_init_abi.zig` exports `mode: u32`; `ra8_xspi_lio_mode_t` (`u16`)
// widens implicitly to `u32`, ensuring full 32-bit zero-extension across the ABI.
pub extern fn ra8_xspi_init(instance: u8, mode: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_flash_read(instance: u8, flash_addr: u32, buf: ?[*]u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_flash_program(instance: u8, flash_addr: u32, data: ?[*]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_xspi_flash_erase_sector(instance: u8, flash_addr: u32) callconv(.c) ra8_err_t;
