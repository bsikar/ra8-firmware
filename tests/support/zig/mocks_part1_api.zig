//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for the first 43
//! `tests/mocks/tests/app_*.zig` integration test files (`RA8FW-1851`).
//!
//! Re-exports common error codes and host fake seams from
//! `hal_mocks_api`, peripheral register types/constants/accessors
//! directly from `ra8_regs`, and verified C ABI declarations matching both
//! `libs/*/inc/*.h` and the production Zig `export fn` implementations.

const common = @import("hal_mocks_api");
const fw_crypto = @import("fw_crypto");
const soc = @import("ra8_regs");
const ra8_display_pal = @import("ra8_display_pal");

// ---- Re-exports from hal_mocks_api -------------------------------
pub const Ra8Err = common.Ra8Err;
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

pub const Ra8Mstp = common.Ra8Mstp;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;

pub const Ra8ElcEvent = common.Ra8ElcEvent;
pub const Ra8IsrHandler = common.Ra8IsrHandler;
pub const ra8_isr_init = common.ra8_isr_init;
pub const ra8_isr_register = common.ra8_isr_register;
pub const ra8_isr_unregister = common.ra8_isr_unregister;
pub const ra8_isr_dispatch = common.ra8_isr_dispatch;
pub const ra8_isr_set_dtc = common.ra8_isr_set_dtc;

pub const Ra8DmacWidth = common.Ra8DmacWidth;
pub const k_ra8_dmac_width_byte = common.k_ra8_dmac_width_byte;
pub const k_ra8_dmac_width_half = common.k_ra8_dmac_width_half;
pub const k_ra8_dmac_width_word = common.k_ra8_dmac_width_word;

pub const Ra8Port = common.Ra8Port;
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

pub const Ra8Pin = common.Ra8Pin;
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

pub const Ra8PortPin = common.Ra8PortPin;
pub const k_ra8_pin_none = common.k_ra8_pin_none;
pub const k_ra8_pin_led1 = common.k_ra8_pin_led1;
pub const k_ra8_pin_led2 = common.k_ra8_pin_led2;
pub const k_ra8_pin_led3 = common.k_ra8_pin_led3;
pub const RA8_PIN = common.RA8_PIN;
pub const RA8_PIN_PORT = common.RA8_PIN_PORT;
pub const RA8_PIN_PIN = common.RA8_PIN_PIN;

pub const Ra8Level = common.Ra8Level;
pub const k_ra8_level_low = common.k_ra8_level_low;
pub const k_ra8_level_high = common.k_ra8_level_high;

pub const k_ra8_board_sdram_base = common.k_ra8_board_sdram_base;

// ---- Re-exports from ra8_regs -----------------------------------------------
pub const ra8_canfd = soc.canfd.ra8_canfd;
pub const Ra8CtmsMode = soc.canfd.ra8_ctms_mode_t;
pub const k_ra8_ctms_self_test_1 = soc.canfd.k_ra8_ctms_self_test_1;
pub const k_ra8_canfd_data_bytes_max = soc.canfd.k_ra8_canfd_data_bytes_max;

pub const Ra8CrcPoly = soc.crc.ra8_crc_poly_t;
pub const k_ra8_crc_poly_32_ieee802_3 = soc.crc.k_ra8_crc_poly_32_ieee802_3;

pub const ra8_dmac = soc.dmac.ra8_dmac;
pub const k_ra8_dmreq_swreq_mask = soc.dmac.k_ra8_dmreq_swreq_mask;
pub const k_ra8_dmsts_act_mask = soc.dmac.k_ra8_dmsts_act_mask;

pub const ra8_doc = soc.doc.ra8_doc;
pub const k_ra8_doc_mode_add = soc.doc.k_ra8_doc_mode_add;
pub const k_ra8_doc_mask_oms = soc.doc.k_ra8_doc_mask_oms;

pub const RDtcXferInfo = soc.dtc.r_dtc_xfer_info_t;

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

pub const Ra8GlcdcPixelFmt = soc.glcdc.ra8_glcdc_pixel_fmt_t;
pub const k_ra8_glcdc_fmt_rgb565 = soc.glcdc.k_ra8_glcdc_fmt_rgb565;

pub const ra8_gpt = soc.gpt.ra8_gpt;

pub const i3c_i2c_regs = soc.i3c_i2c.i3c_i2c_regs;
pub const k_ra8_i3c_i2c_msk_ntst_tdbef0 = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_tdbef0;
pub const k_ra8_i3c_i2c_msk_ntst_rdbff0 = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_rdbff0;
pub const k_ra8_i3c_i2c_msk_bcst_bfref = soc.i3c_i2c.k_ra8_i3c_i2c_msk_bcst_bfref;

pub const Ra8IcuIrqmd = soc.icu.ra8_icu_irqmd_t;
pub const Ra8IcuFclksel = soc.icu.ra8_icu_fclksel_t;
pub const k_ra8_icu_irqmd_falling = soc.icu.k_ra8_icu_irqmd_falling;
pub const k_ra8_icu_fclksel_pclkb_64 = soc.icu.k_ra8_icu_fclksel_pclkb_64;
pub const ra8_icu_ielsr = soc.icu.ra8_icu_ielsr;
pub const k_ra8_ielsr_iels_mask = soc.icu.k_ra8_ielsr_iels_mask;
pub const k_ra8_ielsr_ir_mask = soc.icu.k_ra8_ielsr_ir_mask;
pub const k_ra8_ielsr_dtce_mask = soc.icu.k_ra8_ielsr_dtce_mask;

pub const Ra8IpcCoreId = soc.ipc.ra8_ipc_core_id_t;
pub const k_ra8_ipc_core_cpu0 = soc.ipc.k_ra8_ipc_core_cpu0;
pub const k_ra8_ipc_core_cpu1 = soc.ipc.k_ra8_ipc_core_cpu1;
pub const k_ra8_ipc_sta_mask_rdy = soc.ipc.k_ra8_ipc_sta_mask_rdy;
pub const ra8_ipc_channel = soc.ipc.ra8_ipc_channel;

pub const Ra8SleepMode = soc.lpm.ra8_sleep_mode_t;
pub const Ra8LpmDcssmode = soc.lpm.ra8_lpm_dcssmode_t;
pub const Ra8LpmSscr1Ss2lp = soc.lpm.ra8_lpm_sscr1_ss2lp_t;
pub const Ra8LpmDpsierIdx = soc.lpm.ra8_lpm_dpsier_idx_t;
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

pub const Ra8XspiLioMode = soc.ospi.ra8_xspi_lio_mode_t;
pub const k_ra8_xspi_lio_1s1s1s = soc.ospi.k_ra8_xspi_lio_1s1s1s;

pub const ra8_port = soc.port.ra8_port;
pub const k_ra8_pcntr_high_half_shift = soc.port.k_ra8_pcntr_high_half_shift;

pub const ra8_sys_oscsf = soc.system.ra8_sys_oscsf;

// ---- fw_crypto.h -------------------------------------------------------
pub const FwPsaLimits = u8;
pub const k_ra8_psa_max_keys: FwPsaLimits = 16;
pub const k_ra8_psa_max_key_bytes: FwPsaLimits = 96;
pub const k_ra8_psa_sha256_len: FwPsaLimits = 32;
pub const k_ra8_psa_gcm_nonce_len: FwPsaLimits = 12;
pub const k_ra8_psa_gcm_tag_len: FwPsaLimits = 16;
pub const k_ra8_psa_max_sig_bytes: FwPsaLimits = 96;

pub const FwPsaKeyType = u8;
pub const k_ra8_psa_key_type_raw: FwPsaKeyType = 0;
pub const k_ra8_psa_key_type_aes: FwPsaKeyType = 1;
pub const k_ra8_psa_key_type_hmac: FwPsaKeyType = 2;
pub const k_ra8_psa_key_type_ecc_p256_priv: FwPsaKeyType = 3;
pub const k_ra8_psa_key_type_ecc_p256_pub: FwPsaKeyType = 4;

pub const FwPsaAlg = u8;
pub const k_ra8_psa_alg_none: FwPsaAlg = 0;
pub const k_ra8_psa_alg_sha_256: FwPsaAlg = 1;
pub const k_ra8_psa_alg_aes_gcm: FwPsaAlg = 2;
pub const k_ra8_psa_alg_ecdsa_sha_256: FwPsaAlg = 3;

pub const FwPsaKeyUsage = u32;
pub const k_ra8_psa_usage_none: FwPsaKeyUsage = 0x00;
pub const k_ra8_psa_usage_sign: FwPsaKeyUsage = 0x01;
pub const k_ra8_psa_usage_verify: FwPsaKeyUsage = 0x02;
pub const k_ra8_psa_usage_encrypt: FwPsaKeyUsage = 0x04;
pub const k_ra8_psa_usage_decrypt: FwPsaKeyUsage = 0x08;
pub const k_ra8_psa_usage_derive: FwPsaKeyUsage = 0x10;

pub const fw_psa_key_handle = opaque {};
pub const FwPsaKey = ?*fw_psa_key_handle;

pub const FwPsaKeyAttr = extern struct {
    type: FwPsaKeyType = 0,
    alg: FwPsaAlg = 0,
    usage: FwPsaKeyUsage = 0,
};

pub const fw_crypto_init = fw_crypto.abi.fw_crypto_init;
pub const fw_crypto_deinit = fw_crypto.abi.fw_crypto_deinit;
pub fn fw_psa_key_import(
    out_handle: ?*FwPsaKey,
    attr: ?*const FwPsaKeyAttr,
    data: ?[*]const u8,
    data_len: usize,
) Ra8Err {
    return fw_crypto.abi.fw_psa_key_import(@ptrCast(@alignCast(out_handle)), @ptrCast(@alignCast(attr)), data, data_len);
}
pub fn fw_psa_key_destroy(handle: FwPsaKey) Ra8Err {
    return fw_crypto.abi.fw_psa_key_destroy(@ptrCast(@alignCast(handle)));
}
pub fn fw_psa_aead_encrypt(
    handle: FwPsaKey,
    alg: FwPsaAlg,
    nonce: ?[*]const u8,
    nonce_len: usize,
    aad: ?[*]const u8,
    aad_len: usize,
    plain: ?[*]const u8,
    plain_len: usize,
    out: ?[*]u8,
    out_cap: usize,
    out_len: ?*usize,
) Ra8Err {
    return fw_crypto.abi.fw_psa_aead_encrypt(@ptrCast(@alignCast(handle)), alg, nonce, nonce_len, aad, aad_len, plain, plain_len, out, out_cap, out_len);
}
pub fn fw_psa_aead_decrypt(
    handle: FwPsaKey,
    alg: FwPsaAlg,
    nonce: ?[*]const u8,
    nonce_len: usize,
    aad: ?[*]const u8,
    aad_len: usize,
    cipher: ?[*]const u8,
    cipher_len: usize,
    out: ?[*]u8,
    out_cap: usize,
    out_len: ?*usize,
) Ra8Err {
    return fw_crypto.abi.fw_psa_aead_decrypt(@ptrCast(@alignCast(handle)), alg, nonce, nonce_len, aad, aad_len, cipher, cipher_len, out, out_cap, out_len);
}

// ---- ra8_acmphs.h ----------------------------------------------------------
pub const Ra8AcmphsEdge = u8;
pub const k_ra8_acmphs_edge_none: Ra8AcmphsEdge = 0;
pub const k_ra8_acmphs_edge_rise: Ra8AcmphsEdge = 1;
pub const k_ra8_acmphs_edge_fall: Ra8AcmphsEdge = 2;
pub const k_ra8_acmphs_edge_both: Ra8AcmphsEdge = 3;

pub const Ra8AcmphsCfg = extern struct {
    ivpsel: u8 = 0,
    ivrefsel: u8 = 0,
    edge: Ra8AcmphsEdge = 0,
    filter_en: bool = false,
    invert_out: bool = false,
};

pub extern fn ra8_acmphs_init() callconv(.c) Ra8Err;
pub extern fn ra8_acmphs_channel_init(channel: u8, cfg: ?*const Ra8AcmphsCfg) callconv(.c) Ra8Err;
pub extern fn ra8_acmphs_read_output(channel: u8, out: ?*Ra8Level) callconv(.c) Ra8Err;

// ---- ra8_adc.h -------------------------------------------------------------
pub const Ra8AdcResolution = u8;
pub const k_ra8_adc_res_16bit: Ra8AdcResolution = 0;
pub const k_ra8_adc_res_14bit: Ra8AdcResolution = 1;
pub const k_ra8_adc_res_12bit: Ra8AdcResolution = 2;
pub const k_ra8_adc_res_10bit: Ra8AdcResolution = 3;

pub const Ra8AdcTrigger = u8;
pub const k_ra8_adc_trig_software: Ra8AdcTrigger = 0;
pub const k_ra8_adc_trig_external: Ra8AdcTrigger = 1;
pub const k_ra8_adc_trig_elc: Ra8AdcTrigger = 2;

pub const Ra8AdcCfg = extern struct {
    resolution: Ra8AdcResolution = 0,
    trigger: Ra8AdcTrigger = 0,
    right_aligned: bool = false,
    scan_mode: bool = false,
};

pub extern fn ra8_adc_init_configured(cfg: ?*const Ra8AdcCfg) callconv(.c) Ra8Err;
pub extern fn ra8_adc_read_channel(channel: u8, out_raw: ?*u16) callconv(.c) Ra8Err;

// ---- ra8_board_ek_ra8d2_connectors.h ---------------------------------------
pub const Ra8BoardLedId = u8;
pub const k_ra8_board_led1: Ra8BoardLedId = 0;
pub const k_ra8_board_led2: Ra8BoardLedId = 1;
pub const k_ra8_board_led3: Ra8BoardLedId = 2;
pub const k_ra8_board_led_blue: Ra8BoardLedId = k_ra8_board_led1;
pub const k_ra8_board_led_green: Ra8BoardLedId = k_ra8_board_led2;
pub const k_ra8_board_led_red: Ra8BoardLedId = k_ra8_board_led3;
pub const k_ra8_board_led_count: Ra8BoardLedId = 3;

pub const Ra8BoardSwId = u8;
pub const k_ra8_board_sw1: Ra8BoardSwId = 0;
pub const k_ra8_board_sw2: Ra8BoardSwId = 1;
pub const k_ra8_board_sw_count: Ra8BoardSwId = 2;

pub const Ra8BoardSwState = u8;
pub const k_ra8_board_sw_released: Ra8BoardSwState = 0;
pub const k_ra8_board_sw_pressed: Ra8BoardSwState = 1;

pub extern fn ra8_board_led_init(led: Ra8BoardLedId) callconv(.c) Ra8Err;
pub extern fn ra8_board_led_on(led: Ra8BoardLedId) callconv(.c) Ra8Err;
pub extern fn ra8_board_led_off(led: Ra8BoardLedId) callconv(.c) Ra8Err;
pub extern fn ra8_board_led_toggle(led: Ra8BoardLedId) callconv(.c) Ra8Err;
pub extern fn ra8_board_sw_init(sw: Ra8BoardSwId) callconv(.c) Ra8Err;
pub extern fn ra8_board_sw_read(sw: Ra8BoardSwId, out_pressed: ?*Ra8BoardSwState) callconv(.c) Ra8Err;

// ---- ra8_canfd.h -----------------------------------------------------------
pub const Ra8CanfdFrame = extern struct {
    id: u32 = 0,
    dlc: u8 = 0,
    is_extended: u8 = 0,
    is_fd: u8 = 0,
    is_brs: u8 = 0,
    data: [k_ra8_canfd_data_bytes_max]u8 = @splat(0),
};

pub extern fn ra8_canfd_init(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_set_bitrate(channel: u8, bitrate_bps: u32, data_bitrate_bps: u32) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_transmit(channel: u8, frame: ?*const Ra8CanfdFrame) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_receive(channel: u8, out_frame: ?*Ra8CanfdFrame) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_filter_set(filter_id: u16, accept_id: u32, mask: u32, dlc: u8) callconv(.c) Ra8Err;
// Note: `canfd_ctrl_abi.zig` exports `mode: c_uint`; `ra8_ctms_mode_t` (`u8`)
// widens implicitly to `c_uint`, ensuring full 32-bit zero-extension across the ABI.
pub extern fn ra8_canfd_set_test_mode(channel: u8, mode: c_uint) callconv(.c) Ra8Err;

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

pub extern fn ra8_cgc_init() callconv(.c) Ra8Err;
pub extern fn ra8_cgc_get_clock_hz(id: Ra8ClockId, out_hz: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_cgc_eswclk_init() callconv(.c) Ra8Err;

// ---- ra8_crc.h -------------------------------------------------------------
pub extern fn ra8_crc_init(poly: Ra8CrcPoly) callconv(.c) Ra8Err;
pub extern fn ra8_crc_compute(data: ?[*]const u8, len: u32, out_crc: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_crc_reset() callconv(.c) void;

// ---- ra8_dac_b.h -----------------------------------------------------------
pub const Ra8DacBVref = u8;
pub const k_ra8_dac_b_vref_normal: Ra8DacBVref = 0;
pub const k_ra8_dac_b_vref_low: Ra8DacBVref = 1;

pub const Ra8DacBDataFormat = u8;
pub const k_ra8_dac_b_format_right: Ra8DacBDataFormat = 0;
pub const k_ra8_dac_b_format_left: Ra8DacBDataFormat = 1;

pub const Ra8DacBCfg = extern struct {
    vref: Ra8DacBVref = 0,
    data_format: Ra8DacBDataFormat = 0,
    internal_output_enabled: bool = false,
    enable_channel0: bool = false,
    enable_channel1: bool = false,
};

pub extern fn ra8_dac_b_init_configured(cfg: ?*const Ra8DacBCfg) callconv(.c) Ra8Err;
pub extern fn ra8_dac_b_write(channel: u8, value: u16) callconv(.c) Ra8Err;
pub extern fn ra8_dac_b_set_output_enable(channel: u8, enable: bool) callconv(.c) Ra8Err;

// ---- ra8_display_pal.h & ra8_display_pal_lcd.h -----------------------------
pub const DisplayPixfmt = u8;
pub const k_display_pixfmt_rgb565: DisplayPixfmt = 0;
pub const k_display_pixfmt_rgb888: DisplayPixfmt = 1;
pub const k_display_pixfmt_grey4: DisplayPixfmt = 2;
pub const k_display_pixfmt_grey1: DisplayPixfmt = 3;

pub const DisplayRefreshHint = u8;
pub const k_display_refresh_fast: DisplayRefreshHint = 0;
pub const k_display_refresh_quality: DisplayRefreshHint = 1;
pub const k_display_refresh_init: DisplayRefreshHint = 2;

pub const DisplayCaps = extern struct {
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: DisplayPixfmt = 0,
    stride_bytes: u32 = 0,
    refresh_latency_us_typ: u32 = 0,
    supports_partial_update: bool = false,
    continuous_refresh: bool = false,
};

pub const DisplayFb = extern struct {
    pixels: ?*anyopaque = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: DisplayPixfmt = 0,
};

pub const DisplayRect = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
};

pub const DisplayBackendIface = extern struct {
    init: ?*const fn (cfg: ?*const DisplayCfg, out_ctx: ?*?*anyopaque) callconv(.c) Ra8Err = null,
    get_caps: ?*const fn (ctx: ?*const anyopaque, out: ?*DisplayCaps) callconv(.c) Ra8Err = null,
    get_framebuffer: ?*const fn (ctx: ?*const anyopaque, out: ?*DisplayFb) callconv(.c) Ra8Err = null,
    flush: ?*const fn (ctx: ?*anyopaque, rect: DisplayRect, hint: DisplayRefreshHint) callconv(.c) Ra8Err = null,
    clear: ?*const fn (ctx: ?*anyopaque, color: u32) callconv(.c) Ra8Err = null,
    deinit: ?*const fn (ctx: ?*anyopaque) callconv(.c) Ra8Err = null,
};

pub const DisplayHandle = extern struct {
    iface: ?*const DisplayBackendIface = null,
    ctx: ?*anyopaque = null,
};

pub const DisplayCfg = extern struct {
    iface: ?*const DisplayBackendIface = null,
    framebuffer: ?*anyopaque = null,
    framebuffer_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: DisplayPixfmt = 0,
    panel_timing: ?*const anyopaque = null,
};

pub const k_display_backend_lcd_ra8_glcdc: DisplayBackendIface = .{
    .init = @ptrCast(ra8_display_pal.backend_lcd_ra8_glcdc.init),
    .get_caps = @ptrCast(ra8_display_pal.backend_lcd_ra8_glcdc.get_caps),
    .get_framebuffer = @ptrCast(ra8_display_pal.backend_lcd_ra8_glcdc.get_framebuffer),
    .flush = @ptrCast(ra8_display_pal.backend_lcd_ra8_glcdc.flush),
    .clear = @ptrCast(ra8_display_pal.backend_lcd_ra8_glcdc.clear),
    .deinit = @ptrCast(ra8_display_pal.backend_lcd_ra8_glcdc.deinit),
};

pub fn display_init(cfg: ?*const DisplayCfg, out_handle: ?*?*DisplayHandle) Ra8Err {
    return ra8_display_pal.display_init(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out_handle)));
}
pub fn display_get_caps(d: ?*const DisplayHandle, out: ?*DisplayCaps) Ra8Err {
    return ra8_display_pal.display_get_caps(@ptrCast(@alignCast(d)), @ptrCast(@alignCast(out)));
}
pub fn display_get_framebuffer(d: ?*const DisplayHandle, out: ?*DisplayFb) Ra8Err {
    return ra8_display_pal.display_get_framebuffer(@ptrCast(@alignCast(d)), @ptrCast(@alignCast(out)));
}
pub fn display_flush(d: ?*const DisplayHandle, rect: DisplayRect, hint: DisplayRefreshHint) Ra8Err {
    return ra8_display_pal.display_flush(@ptrCast(@alignCast(d)), @as(*const ra8_display_pal.Rect, @ptrCast(&rect)).*, hint);
}
pub fn display_clear(d: ?*const DisplayHandle, color: u32) Ra8Err {
    return ra8_display_pal.display_clear(@ptrCast(@alignCast(d)), color);
}
pub fn display_deinit(d: ?*const DisplayHandle) Ra8Err {
    return ra8_display_pal.display_deinit(@ptrCast(@alignCast(d)));
}
pub fn display_full_rect(d: ?*const DisplayHandle) DisplayRect {
    const r = ra8_display_pal.display_full_rect(@ptrCast(@alignCast(d)));
    return @as(*const DisplayRect, @ptrCast(&r)).*;
}

// ---- ra8_dmac.h ------------------------------------------------------------
pub const Ra8DmacMode = u8;
pub const k_ra8_dmac_mode_normal: Ra8DmacMode = 0;
pub const k_ra8_dmac_mode_repeat: Ra8DmacMode = 1;
pub const k_ra8_dmac_mode_block: Ra8DmacMode = 2;
pub const k_ra8_dmac_mode_repeat_block: Ra8DmacMode = 3;

pub const Ra8DmacRepeatArea = u8;
pub const k_ra8_dmac_repeat_area_dest: Ra8DmacRepeatArea = 0;
pub const k_ra8_dmac_repeat_area_src: Ra8DmacRepeatArea = 1;
pub const k_ra8_dmac_repeat_area_none: Ra8DmacRepeatArea = 2;

pub const Ra8DmacConfig = extern struct {
    src: u32 = 0,
    dst: u32 = 0,
    count: u16 = 0,
    width: Ra8DmacWidth = 0,
    src_inc: bool = false,
    dst_inc: bool = false,
    mode: Ra8DmacMode = 0,
    block_count: u16 = 0,
    repeat_area: Ra8DmacRepeatArea = 0,
    irq_each: bool = false,
    enable_dtie: bool = false,
};

pub extern fn ra8_dmac_start(channel: u8, cfg: ?*const Ra8DmacConfig) callconv(.c) Ra8Err;
pub extern fn ra8_dmac_start_block(channel: u8, cfg: ?*const Ra8DmacConfig) callconv(.c) Ra8Err;
pub extern fn ra8_dmac_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_dmac_software_trigger(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_dmac_wait_idle(channel: u8, poll_limit: u32) callconv(.c) Ra8Err;

// ---- ra8_dual_core.h -------------------------------------------------------
pub extern fn ra8_cpu1_release(entry: ?*anyopaque, sp: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_cpu1_halt() callconv(.c) Ra8Err;
pub extern fn ra8_cpu1_is_running() callconv(.c) bool;

// ---- ra8_eth.h -------------------------------------------------------------
pub const Ra8EthMiiPort = u8;
pub const k_ra8_eth_mii_port_0: Ra8EthMiiPort = 0;
pub const k_ra8_eth_mii_port_1: Ra8EthMiiPort = 1;
pub const k_ra8_eth_mii_port_count: Ra8EthMiiPort = 2;

pub extern fn ra8_eth_rgmii_select(port: Ra8EthMiiPort) callconv(.c) Ra8Err;

// ---- ra8_glcdc.h & ra8_panel_timing.h --------------------------------------
pub const Ra8GlcdcTiming = extern struct {
    h_active: u16 = 0,
    h_front: u16 = 0,
    h_back: u16 = 0,
    h_sync: u16 = 0,
    v_active: u16 = 0,
    v_front: u16 = 0,
    v_back: u16 = 0,
    v_sync: u16 = 0,
};

pub const s_ra8_panel_ek_ra8d2_timing: Ra8GlcdcTiming = .{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

pub const Ra8GlcdcConfig = extern struct {
    framebuffer_addr: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    format: Ra8GlcdcPixelFmt = 0,
    timing: Ra8GlcdcTiming = .{},
};

pub const Ra8GlcdcLayer2Cfg = extern struct {
    framebuffer_addr: u32 = 0,
    line_stride_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pos_x: u16 = 0,
    pos_y: u16 = 0,
    format: Ra8GlcdcPixelFmt = 0,
    alpha: u8 = 0,
};

pub const Ra8GlcdcBlendMode = u8;
pub const k_ra8_blend_overwrite: Ra8GlcdcBlendMode = 0;
pub const k_ra8_blend_normal: Ra8GlcdcBlendMode = 1;
pub const k_ra8_blend_alpha: Ra8GlcdcBlendMode = 2;

pub extern fn ra8_glcdc_init(cfg: ?*const Ra8GlcdcConfig) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_start(enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_set_layer2(cfg: ?*const Ra8GlcdcLayer2Cfg) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_set_blend(mode: Ra8GlcdcBlendMode, global_alpha: u8) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_set_background_color(argb: u32) callconv(.c) Ra8Err;

// ---- ra8_gpio_constants.h & ra8_port_utils.h -------------------------------
pub const Ra8Psel = u8;
pub const k_ra8_psel_iic: Ra8Psel = 0x07;

pub extern fn ra8_pfs_route_peripheral(pin: Ra8PortPin, psel: Ra8Psel, owner: ?[*:0]const u8) callconv(.c) Ra8Err;

// ---- ra8_gpt.h & ra8_gpt_capture.h -----------------------------------------
pub const Ra8GptMode = u8;
pub const k_ra8_gpt_mode_saw_pwm: Ra8GptMode = 0;
pub const k_ra8_gpt_mode_saw_one_shot: Ra8GptMode = 1;
pub const k_ra8_gpt_mode_triangle_pwm: Ra8GptMode = 4;
pub const k_ra8_gpt_mode_triangle_pwm2: Ra8GptMode = 5;
pub const k_ra8_gpt_mode_triangle_pwm3: Ra8GptMode = 6;

pub const Ra8GptPrescaler = u8;
pub const k_ra8_gpt_ps_div_1: Ra8GptPrescaler = 0;
pub const k_ra8_gpt_ps_div_4: Ra8GptPrescaler = 1;
pub const k_ra8_gpt_ps_div_16: Ra8GptPrescaler = 2;
pub const k_ra8_gpt_ps_div_64: Ra8GptPrescaler = 3;
pub const k_ra8_gpt_ps_div_256: Ra8GptPrescaler = 4;
pub const k_ra8_gpt_ps_div_1024: Ra8GptPrescaler = 5;

pub const Ra8GptCcrSel = u8;
pub const k_ra8_gpt_ccr_a: Ra8GptCcrSel = 0;
pub const k_ra8_gpt_ccr_b: Ra8GptCcrSel = 1;

pub const Ra8GptCfg = extern struct {
    mode: Ra8GptMode = 0,
    prescaler: Ra8GptPrescaler = 0,
    period: u32 = 0,
    duty_a: u32 = 0,
    duty_b: u32 = 0,
    auto_start: bool = false,
};

pub const Ra8GptCaptureSource = u32;
pub const k_ra8_gpt_cap_src_none: Ra8GptCaptureSource = 0x0000_0000;
pub const k_ra8_gpt_cap_src_ioca_rising: Ra8GptCaptureSource = 0x0000_0300;

pub const Ra8GptCountSource = u32;
pub const k_ra8_gpt_cnt_src_none: Ra8GptCountSource = 0x0000_0000;
pub const k_ra8_gpt_cnt_src_ioca_rising: Ra8GptCountSource = 0x0000_0300;

pub extern fn ra8_gpt_init(channel: u8, cfg: ?*const Ra8GptCfg) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_read(channel: u8, out: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_set_duty(channel: u8, which: Ra8GptCcrSel, value: u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_capture_configure(channel: u8, which: Ra8GptCcrSel, source_mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_capture_read(channel: u8, which: Ra8GptCcrSel, out_value: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_event_count_configure(channel: u8, up_source: u32, down_source: u32) callconv(.c) Ra8Err;

// ---- ra8_i2c.h -------------------------------------------------------------
pub const Ra8I2cCfg = extern struct {
    bus_hz: u32 = 0,
    pclkb_hz: u32 = 0,
};

pub extern fn ra8_i2c_init(channel: u8, cfg: ?*const Ra8I2cCfg) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_scan(channel: u8, peripheral_7b: u8, out_acked: ?*bool) callconv(.c) Ra8Err;

// ---- ra8_i3c.h -------------------------------------------------------------
pub const Ra8I3cMode = u8;
pub const k_ra8_i3c_mode_native: Ra8I3cMode = 0;
pub const k_ra8_i3c_mode_i2c: Ra8I3cMode = 1;

pub const Ra8I3cCfg = extern struct {
    mode: Ra8I3cMode = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const Ra8I3cPeripheralCfg = extern struct {
    peripheral_addr_7b: u8 = 0,
    general_call: u8 = 0,
};

pub const Ra8I3cPeripheralStatus = u8;
pub const k_ra8_i3c_peripheral_status_idle: Ra8I3cPeripheralStatus = 0x00;
pub const k_ra8_i3c_peripheral_status_aas: Ra8I3cPeripheralStatus = 0x01;
pub const k_ra8_i3c_peripheral_status_rx_full: Ra8I3cPeripheralStatus = 0x02;
pub const k_ra8_i3c_peripheral_status_tx_empty: Ra8I3cPeripheralStatus = 0x04;
pub const k_ra8_i3c_peripheral_status_stop: Ra8I3cPeripheralStatus = 0x08;
pub const k_ra8_i3c_peripheral_status_nack: Ra8I3cPeripheralStatus = 0x10;

pub extern fn ra8_i3c_init(channel: u8, cfg: ?*const Ra8I3cCfg) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_scan(channel: u8, addr: u8, out_acked: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_peripheral_open(channel: u8, cfg: ?*const Ra8I3cPeripheralCfg) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_peripheral_status(channel: u8, out_mask: ?*u8) callconv(.c) Ra8Err;

// ---- ra8_icu.h -------------------------------------------------------------
pub const Ra8IcuIrqCfg = extern struct {
    sense: Ra8IcuIrqmd = 0,
    filter_div: Ra8IcuFclksel = 0,
    filter_en: bool = false,
};

pub extern fn ra8_icu_init() callconv(.c) Ra8Err;
pub extern fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: ?*const Ra8IcuIrqCfg) callconv(.c) Ra8Err;
pub extern fn ra8_icu_read_irqcr(irq_num: u8, out_val: ?*u8) callconv(.c) Ra8Err;

// ---- ra8_io_i2c_bus.h ------------------------------------------------------
pub const Ra8IoI2cBusIface = opaque {};

pub const Ra8IoI2cBus = extern struct {
    iface: ?*const Ra8IoI2cBusIface = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_io_i2c_bus_transfer(
    bus: ?*const Ra8IoI2cBus,
    addr: u8,
    wr: ?[*]const u8,
    wr_len: u32,
    rd: ?[*]u8,
    rd_len: u32,
) callconv(.c) Ra8Err;

// ---- ra8_ipc.h / ra8_ipc_types.h / ra8_ipc_xfer.h --------------------------
pub const Ra8IpcEvent = u32;
pub const k_ra8_ipc_event_msg_ready: Ra8IpcEvent = 0x0001_0000;

pub const Ra8IpcConfig = extern struct {
    channel: u8 = 0,
    reset_fifo: bool = false,
    clear_status: bool = false,
    event_mask: u32 = 0,
};

pub extern fn ra8_ipc_init(cfg: ?*const Ra8IpcConfig) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_channel_for_send(core: Ra8IpcCoreId, pair: u8, out_channel: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_channel_for_recv(core: Ra8IpcCoreId, pair: u8, out_channel: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_send_message(channel: u8, message: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_recv_message(channel: u8, out_msg: ?*u32) callconv(.c) Ra8Err;

// ---- ra8_iwdt.h ------------------------------------------------------------
pub extern fn ra8_iwdt_init() callconv(.c) Ra8Err;
pub extern fn ra8_iwdt_refresh_deferred() callconv(.c) void;
pub extern fn ra8_iwdt_clear_status() callconv(.c) Ra8Err;
pub extern fn ra8_iwdt_get_counter(out_counter: ?*u16) callconv(.c) Ra8Err;

// ---- ra8_lpm.h -------------------------------------------------------------
pub const Ra8LpmConfig = extern struct {
    io_port_keep: bool = false,
    opa_bus_keep: bool = false,
    sscr_fast_return: bool = false,
    dcdc_softstart: Ra8LpmDcssmode = 0,
    sscr_low_power: Ra8LpmSscr1Ss2lp = 0,
};

pub extern fn ra8_lpm_init(cfg: ?*const Ra8LpmConfig) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_prcr_unlock() callconv(.c) Ra8Err;
pub extern fn ra8_lpm_prcr_relock() callconv(.c) Ra8Err;
pub extern fn ra8_lpm_arm_wupen0_bits(bits: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_arm_dpsier(idx: Ra8LpmDpsierIdx, value: u8) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_enter_sleep(mode: Ra8SleepMode) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_get_status(out: ?*u32) callconv(.c) Ra8Err;

// ---- ra8_systick.h ---------------------------------------------------------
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
pub extern fn ra8_dwt_cyccnt_enable() callconv(.c) void;
pub extern fn ra8_dwt_cyccnt_reset() callconv(.c) void;
pub extern fn ra8_dwt_cyccnt_read() callconv(.c) u32;

// ---- ra8_xspi.h ------------------------------------------------------------
// Note: `xspi_init_abi.zig` exports `mode: u32`; `ra8_xspi_lio_mode_t` (`u16`)
// widens implicitly to `u32`, ensuring full 32-bit zero-extension across the ABI.
pub extern fn ra8_xspi_init(instance: u8, mode: u32) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_flash_read(instance: u8, flash_addr: u32, buf: ?[*]u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_flash_program(instance: u8, flash_addr: u32, data: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_xspi_flash_erase_sector(instance: u8, flash_addr: u32) callconv(.c) Ra8Err;
