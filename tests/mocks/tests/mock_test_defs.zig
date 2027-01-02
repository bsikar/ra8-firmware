// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig shared constants and ABI-mirror struct definitions for
//! `tests/mocks/tests/*` (zero `extern fn`, zero `export fn`, zero `priv_*`).
//! Holds only HAL/board/protocol constants and config structs not yet
//! re-exported directly on `ra8_hal` / `ra8_board_ek_ra8d2`.

const hal = @import("ra8_hal");
const soc = @import("ra8_regs");

pub const FwPowerProfileRegionId = u8;

pub const FwPsaAlg = u8;

pub const FwPsaKeyAttr = extern struct {
    type: FwPsaKeyType = 0,
    alg: FwPsaAlg = 0,
    usage: FwPsaKeyUsage = 0,
};

pub const FwPsaKeyType = u8;

pub const FwPsaKeyUsage = u32;

pub const FwPsaLimits = u8;

pub const FwTouchCalLimits = u8;

pub const Ra8AcmphsCfg = hal.acmphs.Cfg;

pub const Ra8AcmphsEdge = u8;

pub const Ra8AdcCfg = hal.adc.Cfg;

pub const Ra8AdcResolution = u8;

pub const Ra8AdcTrigger = u8;

pub const Ra8BoardLedId = u8;

pub const Ra8BoardMemmapBase = usize;

pub const Ra8BoardMemmapSize = u32;

pub const Ra8BoardSwId = u8;

pub const Ra8BoardSwState = u8;

pub const Ra8BoardUartSciChannel = u8;

pub const Ra8CanfdFrame = hal.canfd.Frame;

pub const Ra8ClockId = u8;

pub const Ra8DacBCfg = hal.dac_b.Cfg;

pub const Ra8DacBDataFormat = u8;

pub const Ra8DacBVref = u8;

pub const Ra8DmacConfig = hal.dmac.Config;

pub const Ra8DmacMode = u8;

pub const Ra8DmacRepeatArea = u8;

pub const Ra8DmacWidth = u8;

pub const Ra8EthCfg = hal.eth.Cfg;

pub const Ra8EthMiiPort = u8;

pub const Ra8EthStats = hal.eth.Stats;

pub const Ra8GlcdcBlendMode = u8;

pub const Ra8GlcdcConfig = hal.glcdc.Config;

pub const Ra8GlcdcLayer2Cfg = hal.glcdc.Layer2Cfg;

pub const Ra8GlcdcPixelFmt = soc.glcdc.Ra8GlcdcPixelFmt;

pub const Ra8GlcdcTiming = hal.glcdc.Timing;

pub const Ra8GptCaptureSource = u32;

pub const Ra8GptCcrSel = u8;

pub const Ra8GptCfg = hal.gpt.Cfg;

pub const Ra8GptCountSource = u32;

pub const Ra8GptMode = u8;

pub const Ra8GptPrescaler = u8;

pub const Ra8I2cCfg = hal.i2c.Cfg;

pub const Ra8I3cCfg = hal.i3c.Cfg;

pub const Ra8I3cMode = u8;

pub const Ra8I3cPeripheralCfg = hal.i3c.PeripheralCfg;

pub const Ra8I3cPeripheralStatus = u8;

pub const Ra8IcuFclksel = soc.icu.Ra8IcuFclksel;

pub const Ra8IcuIrqCfg = hal.icu.Cfg;

pub const Ra8IcuIrqmd = soc.icu.Ra8IcuIrqmd;

pub const Ra8IpcConfig = hal.ipc.Config;

pub const Ra8IpcEvent = u32;

pub const Ra8Level = u8;

pub const Ra8LpmConfig = hal.lpm.Config;

pub const Ra8LpmDcssmode = soc.lpm.Ra8LpmDcssmode;

pub const Ra8LpmSscr1Ss2lp = soc.lpm.Ra8LpmSscr1Ss2lp;

pub const Ra8LpmUlptConst = u32;

pub const Ra8MpuAttrIdx = u8;

pub const Ra8MpuPerm = u8;

pub const Ra8MpuShare = u8;

pub const Ra8Pin = u8;

pub const Ra8PoegCfg = hal.poeg.Cfg;

pub const Ra8PoegEnableMask = u32;

pub const Ra8PoegStatusMask = u32;

pub const Ra8Port = u8;

pub const Ra8PortPin = u16;

pub const Ra8Psel = u8;

pub const Ra8ResetCause = u8;

pub const Ra8RsipSha256Ctx = hal.rsip.Sha256Ctx;

pub const Ra8RsipShaBuf = u16;

pub const Ra8RtcDatetime = hal.rtc.Datetime;

pub const Ra8RtcIrqMask = u8;

pub const Ra8SciCfg = hal.sci.Cfg;

pub const Ra8SciDataBits = u8;

pub const Ra8SciParity = u8;

pub const Ra8SciStopBits = u8;

pub const Ra8SpiCfg = hal.spi.Cfg;

pub const Ra8SpiMode = u8;

pub const Ra8SsieBclkDiv = u8;

pub const Ra8SsieCfg = hal.ssie.Cfg;

pub const Ra8SsieDataWord = u8;

pub const Ra8SsieDir = u8;

pub const Ra8SsieFormat = u8;

pub const Ra8SsieRole = u8;

pub const Ra8SsieSystemWord = u8;

pub const Ra8TargetModelBus = usize;

pub const Ra8UsbCdcLineCoding = hal.usb.CdcLineCoding;

pub const Ra8UsbCdcLineState = u16;

pub const Ra8UsbCdcRequest = u8;

pub const Ra8UsbHmscDevice = hal.usb.HmscDevice;

pub const Ra8UsbHmscInquiryResponse = hal.usb.HmscInquiryResponse;

pub const Ra8UsbPalState = u8;

pub const Ra8UsbSetup = hal.usb.Setup;

pub const Ra8UsbSpeed = u8;

pub const ra8_acmphs_edge_none: Ra8AcmphsEdge = 0;

pub const ra8_adc_res_12bit: Ra8AdcResolution = 2;

pub const ra8_adc_trig_software: Ra8AdcTrigger = 0;

pub const ra8_blend_alpha: Ra8GlcdcBlendMode = 2;

pub const ra8_board_led1: Ra8BoardLedId = 0;

pub const ra8_board_led2: Ra8BoardLedId = 1;

pub const ra8_board_led3: Ra8BoardLedId = 2;

pub const ra8_board_led_count: Ra8BoardLedId = 3;

pub const ra8_board_mram_base: Ra8BoardMemmapBase = 0x0200_0000;

pub const ra8_board_mram_size: Ra8BoardMemmapSize = 0x0010_0000;

pub const ra8_board_noinit_size: Ra8BoardMemmapSize = 0x0000_0100;

pub const ra8_board_sdram_base: Ra8BoardMemmapBase = 0x6800_0000;

pub const ra8_board_sram_base: Ra8BoardMemmapBase = 0x2200_0000;

pub const ra8_board_sram_size: Ra8BoardMemmapSize = 0x000F_FF00;

pub const ra8_board_sw1: Ra8BoardSwId = 0;

pub const ra8_board_sw_pressed: Ra8BoardSwState = 1;

pub const ra8_board_sw_released: Ra8BoardSwState = 0;

pub const ra8_board_uart_console_sci_channel: Ra8BoardUartSciChannel = 8;

pub const ra8_canfd_data_bytes_max = soc.canfd.ra8_canfd_data_bytes_max;

pub const ra8_cdc_line_state_dtr: Ra8UsbCdcLineState = 0x0001;

pub const ra8_cdc_line_state_rts: Ra8UsbCdcLineState = 0x0002;

pub const ra8_cdc_req_get_line_coding: Ra8UsbCdcRequest = 0x21;

pub const ra8_cdc_req_set_control_line_state: Ra8UsbCdcRequest = 0x22;

pub const ra8_clock_id_cpuclk0: Ra8ClockId = 0;

pub const ra8_clock_id_pclka: Ra8ClockId = 3;

pub const ra8_dac_b_format_right: Ra8DacBDataFormat = 0;

pub const ra8_dac_b_vref_normal: Ra8DacBVref = 0;

pub const ra8_dmac_width_word: Ra8DmacWidth = 2;

pub const ra8_eth_mii_port_1: Ra8EthMiiPort = 1;

pub const ra8_gpt_cap_src_ioca_rising: Ra8GptCaptureSource = 0x0000_0300;

pub const ra8_gpt_ccr_a: Ra8GptCcrSel = 0;

pub const ra8_gpt_cnt_src_ioca_rising: Ra8GptCountSource = 0x0000_0300;

pub const ra8_gpt_cnt_src_none: Ra8GptCountSource = 0x0000_0000;

pub const ra8_gpt_mode_saw_pwm: Ra8GptMode = 0;

pub const ra8_gpt_ps_div_4: Ra8GptPrescaler = 1;

pub const ra8_gpt_ps_div_64: Ra8GptPrescaler = 3;

pub const ra8_i3c_mode_i2c: Ra8I3cMode = 1;

pub const ra8_i3c_peripheral_status_idle: Ra8I3cPeripheralStatus = 0x00;

pub const ra8_i3c_peripheral_status_rx_full: Ra8I3cPeripheralStatus = 0x02;

pub const ra8_i3c_peripheral_status_tx_empty: Ra8I3cPeripheralStatus = 0x04;

pub const ra8_ipc_event_msg_ready: Ra8IpcEvent = 0x0001_0000;

pub const ra8_level_high: Ra8Level = 1;

pub const ra8_level_low: Ra8Level = 0;

pub const ra8_lpm_ulpt_default_isr_prio: Ra8LpmUlptConst = 4;

pub const ra8_mpu_attr_idx_0: Ra8MpuAttrIdx = 0;

pub const ra8_mpu_attr_idx_1: Ra8MpuAttrIdx = 1;

pub const ra8_mpu_perm_none: Ra8MpuPerm = 0;

pub const ra8_mpu_perm_ro: Ra8MpuPerm = 1;

pub const ra8_mpu_perm_rw: Ra8MpuPerm = 2;

pub const ra8_mpu_share_inner: Ra8MpuShare = 3;

pub const ra8_mpu_share_non: Ra8MpuShare = 0;

pub const ra8_mpu_share_outer: Ra8MpuShare = 2;

pub const ra8_periph_bus_base_addr: Ra8TargetModelBus = 0x4000_0000;

pub const ra8_pin_0: Ra8Pin = 0;

pub const ra8_pin_1: Ra8Pin = 1;

pub const ra8_pin_14: Ra8Pin = 14;

pub const ra8_pin_15: Ra8Pin = 15;

pub const ra8_pin_2: Ra8Pin = 2;

pub const ra8_pin_3: Ra8Pin = 3;

pub const ra8_pin_7: Ra8Pin = 7;

pub const ra8_pin_8: Ra8Pin = 8;

pub const ra8_pin_led1: Ra8PortPin = 0x0600;

pub const ra8_poeg_en_pide: Ra8PoegEnableMask = 0x0000_0010;

pub const ra8_poeg_status_iocf: Ra8PoegStatusMask = 0x0000_0002;

pub const ra8_poeg_status_ovrf: Ra8PoegStatusMask = 0x0000_0004;

pub const ra8_poeg_status_pidf: Ra8PoegStatusMask = 0x0000_0001;

pub const ra8_poeg_status_ssf: Ra8PoegStatusMask = 0x0000_0008;

pub const ra8_poeg_status_st: Ra8PoegStatusMask = 0x0001_0000;

pub const ra8_port_13: Ra8Port = 13;

pub const ra8_port_4: Ra8Port = 4;

pub const ra8_port_5: Ra8Port = 5;

pub const ra8_port_8: Ra8Port = 8;

pub const ra8_power_profile_region_active: FwPowerProfileRegionId = 0;

pub const ra8_power_profile_region_sleep: FwPowerProfileRegionId = 1;

pub const ra8_power_profile_region_software_standby: FwPowerProfileRegionId = 2;

pub const ra8_psa_alg_aes_gcm: FwPsaAlg = 2;

pub const ra8_psa_gcm_nonce_len: FwPsaLimits = 12;

pub const ra8_psa_gcm_tag_len: FwPsaLimits = 16;

pub const ra8_psa_key_type_aes: FwPsaKeyType = 1;

pub const ra8_psa_usage_decrypt: FwPsaKeyUsage = 0x08;

pub const ra8_psa_usage_encrypt: FwPsaKeyUsage = 0x04;

pub const ra8_psel_iic: Ra8Psel = 0x07;

pub const ra8_psel_sci_async: Ra8Psel = 0x04;

pub const ra8_psel_usb_fs: Ra8Psel = 0x13;

pub const ra8_reset_cause_iwdt: Ra8ResetCause = 11;

pub const ra8_reset_cause_power_on: Ra8ResetCause = 1;

pub const ra8_reset_cause_software: Ra8ResetCause = 13;

pub const ra8_reset_cause_unknown: Ra8ResetCause = 0;

pub const ra8_rsip_sha256_block: Ra8RsipShaBuf = 64;

pub const ra8_rsip_sha256_state_words: Ra8RsipShaBuf = 8;

pub const ra8_rtc_irq_alarm: Ra8RtcIrqMask = 0x01;

pub const ra8_sci_data_8: Ra8SciDataBits = 8;

pub const ra8_sci_parity_none: Ra8SciParity = 0;

pub const ra8_sci_stop_1: Ra8SciStopBits = 0;

pub const ra8_spi_mode_0: Ra8SpiMode = 0;

pub const ra8_ssie_bclk_div_32: Ra8SsieBclkDiv = 0x5;

pub const ra8_ssie_dir_tx_rx: Ra8SsieDir = 3;

pub const ra8_ssie_dwl_16: Ra8SsieDataWord = 1;

pub const ra8_ssie_format_i2s: Ra8SsieFormat = 0;

pub const ra8_ssie_role_controller: Ra8SsieRole = 1;

pub const ra8_ssie_swl_32: Ra8SsieSystemWord = 3;

pub const ra8_touch_cal_blob_size: FwTouchCalLimits = 36;

pub const ra8_usb_pal_state_attached: Ra8UsbPalState = 1;

pub const ra8_usb_pal_state_detached: Ra8UsbPalState = 0;

pub const panel_ek_ra8d2_timing: Ra8GlcdcTiming = .{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

pub const Ra8UsbHhidProto = u8;
pub const ra8_hhid_proto_boot: Ra8UsbHhidProto = 0;

pub const Ra8UsbHhidDevice = hal.usb.HhidDevice;
