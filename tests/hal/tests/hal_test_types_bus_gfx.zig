//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig HAL ABI types for bus, clock, timer, display, and MIPI-CSI families
//! (split from `hal_test_types.zig`).

const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const ext_ic = @import("ra8_ext_ic");
const core = @import("hal_test_types_core.zig");

const Ra8Err = fw_core.err.Err;
const Ra8PinPull = core.Ra8PinPull;

pub const Ra8CanfdFrame = extern struct {
    id: u32 = 0,
    dlc: u8 = 0,
    is_extended: u8 = 0,
    is_fd: u8 = 0,
    is_brs: u8 = 0,
    data: [soc.canfd.ra8_canfd_data_bytes_max]u8 = @splat(0),
};
pub const Ra8CanfdAflCapacity = u8;
pub const ra8_canfd_afl_rule_capacity: Ra8CanfdAflCapacity = 16;
pub const Ra8CanfdAflRule = extern struct {
    id: u32 = 0,
    mask: u32 = 0,
    extended: bool = false,
    rtr: bool = false,
    target_rx: u8 = 0,
};
pub const Ra8CanfdTdcCfg = extern struct {
    enable: bool = false,
    manual: bool = false,
    offset: u8 = 0,
};
pub const Ra8ClockId = u8;
pub const ra8_clock_id_cpuclk0: Ra8ClockId = 0;
pub const ra8_clock_id_cpuclk1: Ra8ClockId = 1;
pub const ra8_clock_id_iclk: Ra8ClockId = 2;
pub const ra8_clock_id_pclka: Ra8ClockId = 3;
pub const ra8_clock_id_pclkb: Ra8ClockId = 4;
pub const ra8_clock_id_pclkc: Ra8ClockId = 5;
pub const ra8_clock_id_pclkd: Ra8ClockId = 6;
pub const ra8_clock_id_pclke: Ra8ClockId = 7;
pub const ra8_clock_id_fclk: Ra8ClockId = 8;
pub const ra8_clock_id_mriclk: Ra8ClockId = 9;
pub const Ra8DacBVref = u8;
pub const ra8_dac_b_vref_normal: Ra8DacBVref = 0;
pub const ra8_dac_b_vref_low: Ra8DacBVref = 1;
pub const Ra8DacBDataFormat = u8;
pub const ra8_dac_b_format_right: Ra8DacBDataFormat = 0;
pub const ra8_dac_b_format_left: Ra8DacBDataFormat = 1;
pub const Ra8DacBCfg = extern struct {
    vref: Ra8DacBVref = 0,
    data_format: Ra8DacBDataFormat = 0,
    internal_output_enabled: bool = false,
    enable_channel0: bool = false,
    enable_channel1: bool = false,
};
pub const Ra8DmacMode = u8;
pub const ra8_dmac_mode_normal: Ra8DmacMode = 0;
pub const ra8_dmac_mode_repeat: Ra8DmacMode = 1;
pub const ra8_dmac_mode_repeat_block: Ra8DmacMode = 3;
pub const Ra8DmacRepeatArea = u8;
pub const ra8_dmac_repeat_area_dest: Ra8DmacRepeatArea = 0;
pub const ra8_dmac_repeat_area_src: Ra8DmacRepeatArea = 1;
pub const Ra8DmacAddrMode = u8;
pub const ra8_dmac_addr_fixed: Ra8DmacAddrMode = 0;
pub const ra8_dmac_addr_offset: Ra8DmacAddrMode = 1;
pub const ra8_dmac_addr_decrement: Ra8DmacAddrMode = 3;
pub const Ra8EtherPhySpeed = u8;
pub const ra8_ether_phy_speed_no_link: Ra8EtherPhySpeed = 0;
pub const ra8_ether_phy_speed_10h: Ra8EtherPhySpeed = 1;
pub const ra8_ether_phy_speed_10f: Ra8EtherPhySpeed = 2;
pub const ra8_ether_phy_speed_100h: Ra8EtherPhySpeed = 3;
pub const ra8_ether_phy_speed_100f: Ra8EtherPhySpeed = 4;
pub const Ra8EtherPhyMii = u8;
pub const ra8_ether_phy_rmii: Ra8EtherPhyMii = 1;
pub const Ra8EtherPhyIo = extern struct {
    read: ?*const fn (?*anyopaque, u8, u8, ?*u16) Ra8Err = null,
    write: ?*const fn (?*anyopaque, u8, u8, u16) Ra8Err = null,
    ctx: ?*anyopaque = null,
};
pub const Ra8EtherPhyLink = extern struct {
    link_up: u8 = 0,
    auto_neg_done: u8 = 0,
    speed: Ra8EtherPhySpeed = 0,
    bmsr: u16 = 0,
};
pub const Ra8EtherPhyCfg = extern struct {
    io: Ra8EtherPhyIo = .{},
    phy_address: u8 = 0,
    mii_type: Ra8EtherPhyMii = 0,
    reset_wait_us: u16 = 0,
};
pub const Ra8I2cBusOps = extern struct {
    write: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, bool) Ra8Err = null,
    read: ?*const fn (?*anyopaque, u8, ?[*]u8, u32) Ra8Err = null,
    transfer: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, ?[*]u8, u32) Ra8Err = null,
    ctx: ?*anyopaque = null,
};
pub const Ra8FuelgaugeAddr = u8;
pub const ra8_fuelgauge_default_addr_7b: Ra8FuelgaugeAddr = @intCast(ext_ic.regs.fuelgauge_max17048.ra8_fuelgauge_max17048_addr_7b);
pub const Ra8FuelgaugeCfg = extern struct {
    bus: Ra8I2cBusOps = .{},
    target_7b: u8 = 0,
};
pub const Ra8FuelgaugeState = extern struct {
    vcell_mv: u16 = 0,
    crate_raw: i16 = 0,
    soc_pct: u8 = 0,
    charging: bool = false,
};
pub const Ra8Fuelgauge = extern struct {
    bus: Ra8I2cBusOps = .{},
    target_7b: u8 = 0,
    opened: bool = false,
};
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
pub const Ra8GlcdcConfig = extern struct {
    framebuffer_addr: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    format: soc.glcdc.Ra8GlcdcPixelFmt = 0,
    timing: Ra8GlcdcTiming = .{},
};
pub const Ra8GlcdcLayer2Cfg = extern struct {
    framebuffer_addr: u32 = 0,
    line_stride_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pos_x: u16 = 0,
    pos_y: u16 = 0,
    format: soc.glcdc.Ra8GlcdcPixelFmt = 0,
    alpha: u8 = 0,
};
pub const Ra8GlcdcBlendMode = u8;
pub const ra8_blend_overwrite: Ra8GlcdcBlendMode = 0;
pub const ra8_blend_normal: Ra8GlcdcBlendMode = 1;
pub const ra8_blend_alpha: Ra8GlcdcBlendMode = 2;
pub const Ra8GlcdcDitherMode = u8;
pub const ra8_dither_off: Ra8GlcdcDitherMode = 0;
pub const ra8_dither_truncate: Ra8GlcdcDitherMode = 1;
pub const ra8_dither_2x2: Ra8GlcdcDitherMode = 2;
pub const Ra8GlcdcColorChannel = u8;
pub const ra8_glcdc_ch_r: Ra8GlcdcColorChannel = 0;
pub const ra8_glcdc_ch_g: Ra8GlcdcColorChannel = 1;
pub const ra8_glcdc_ch_b: Ra8GlcdcColorChannel = 2;
pub const Ra8Psel = u8;
pub const ra8_psel_sci_async: Ra8Psel = 0x04;
pub const Ra8GpioIrqCfg = extern struct {
    pull: Ra8PinPull = 0,
    sense: soc.icu.Ra8IcuIrqmd = 0,
    filter_div: soc.icu.Ra8IcuFclksel = 0,
    filter_en: bool = false,
    priority: u8 = 0,
};
pub const Ra8GptMode = u8;
pub const ra8_gpt_mode_saw_pwm: Ra8GptMode = 0;
pub const ra8_gpt_mode_triangle_pwm: Ra8GptMode = 4;
pub const Ra8GptPrescaler = u8;
pub const ra8_gpt_ps_div_1: Ra8GptPrescaler = 0;
pub const ra8_gpt_ps_div_4: Ra8GptPrescaler = 1;
pub const Ra8GptCfg = extern struct {
    mode: Ra8GptMode = 0,
    prescaler: Ra8GptPrescaler = 0,
    period: u32 = 0,
    duty_a: u32 = 0,
    duty_b: u32 = 0,
    auto_start: bool = false,
};
pub const Ra8GptStatusMask = u32;
pub const ra8_gpt_status_ccra: Ra8GptStatusMask = 0x0000_0001;
pub const ra8_gpt_status_overflow: Ra8GptStatusMask = 0x0000_0040;
pub const Ra8GptCcrSel = u8;
pub const ra8_gpt_ccr_a: Ra8GptCcrSel = 0;
pub const ra8_gpt_ccr_b: Ra8GptCcrSel = 1;
pub const Ra8GptPwmPin = u8;
pub const ra8_gpt_pin_a: Ra8GptPwmPin = 0;
pub const ra8_gpt_pin_b: Ra8GptPwmPin = 1;
pub const Ra8GptPwmPolarity = u8;
pub const ra8_gpt_pol_active_high: Ra8GptPwmPolarity = 0;
pub const ra8_gpt_pol_active_low: Ra8GptPwmPolarity = 1;
pub const Ra8GptPwmStopLevel = u8;
pub const ra8_gpt_stop_low: Ra8GptPwmStopLevel = 0;
pub const ra8_gpt_stop_high: Ra8GptPwmStopLevel = 1;
pub const Ra8GptPwmDisable = u8;
pub const ra8_gpt_disable_none: Ra8GptPwmDisable = 0;
pub const ra8_gpt_disable_drive_low: Ra8GptPwmDisable = 2;
pub const Ra8GptPwmPinCfg = extern struct {
    output_enable: bool = false,
    polarity: Ra8GptPwmPolarity = 0,
    stop_level: Ra8GptPwmStopLevel = 0,
    disable_on_fault: Ra8GptPwmDisable = 0,
};
pub const Ra8GptThreePhaseIdx = u8;
pub const ra8_gpt_three_phase_count: Ra8GptThreePhaseIdx = 3;
pub const Ra8GptThreePhaseCfg = extern struct {
    channels: [ra8_gpt_three_phase_count]u8 = @splat(0),
    mode: Ra8GptMode = 0,
    prescaler: Ra8GptPrescaler = 0,
    period_counts: u32 = 0,
    initial_duty_u: u32 = 0,
    initial_duty_v: u32 = 0,
    initial_duty_w: u32 = 0,
};
pub const Ra8GptCaptureSource = u32;
pub const ra8_gpt_cap_src_none: Ra8GptCaptureSource = 0x0000_0000;
pub const ra8_gpt_cap_src_ioca_rising: Ra8GptCaptureSource = 0x0000_0300;
pub const ra8_gpt_cap_src_iocb_falling: Ra8GptCaptureSource = 0x0000_C000;
pub const ra8_gpt_cap_src_elc_a: Ra8GptCaptureSource = 0x0001_0000;
pub const Ra8GptCountSource = u32;
pub const ra8_gpt_cnt_src_none: Ra8GptCountSource = 0x0000_0000;
pub const ra8_gpt_cnt_src_gtetrga_rising: Ra8GptCountSource = 0x0000_0001;
pub const ra8_gpt_cnt_src_gtetrgb_falling: Ra8GptCountSource = 0x0000_0008;
pub const ra8_gpt_cnt_src_ioca_rising: Ra8GptCountSource = 0x0000_0300;
pub const ra8_gpt_cnt_src_ioca_falling: Ra8GptCountSource = 0x0000_0C00;
pub const Ra8I2cSpeed = u32;
pub const ra8_i2c_speed_standard: Ra8I2cSpeed = 100_000;
pub const ra8_i2c_speed_fast: Ra8I2cSpeed = 400_000;
pub const ra8_i2c_speed_fast_plus: Ra8I2cSpeed = 1_000_000;
pub const Ra8I2cCfg = extern struct {
    bus_hz: u32 = 0,
    pclkb_hz: u32 = 0,
};
pub const Ra8I2cErrMask = u8;
pub const ra8_i2c_err_none: Ra8I2cErrMask = 0x00;
pub const ra8_i2c_err_arb_lost: Ra8I2cErrMask = 0x01;
pub const ra8_i2c_err_nack: Ra8I2cErrMask = 0x02;
pub const Ra8I3cMode = u8;
pub const ra8_i3c_mode_native: Ra8I3cMode = 0;
pub const ra8_i3c_mode_i2c: Ra8I3cMode = 1;
pub const Ra8I3cCfg = extern struct {
    mode: Ra8I3cMode = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};
pub const Ra8I3cDaaTarget = extern struct {
    pid: [6]u8 = @splat(0),
    bcr: u8 = 0,
    dcr: u8 = 0,
    dynamic_address: u8 = 0,
};
pub const Ra8I3cIbiType = u8;
pub const ra8_i3c_ibi_type_interrupt: Ra8I3cIbiType = 0;
pub const ra8_i3c_ibi_type_hot_join: Ra8I3cIbiType = 1;
pub const ra8_i3c_ibi_type_main_request: Ra8I3cIbiType = 2;
pub const Ra8I3cIbi = extern struct {
    address: u8 = 0,
    type: Ra8I3cIbiType = 0,
    payload_len: u8 = 0,
    payload: [8]u8 = @splat(0),
    last: u8 = 0,
};
pub const Ra8I3cHdrMode = u8;
pub const ra8_i3c_hdr_mode_sdr: Ra8I3cHdrMode = 0;
pub const ra8_i3c_hdr_mode_ddr: Ra8I3cHdrMode = 1;
pub const ra8_i3c_hdr_mode_ts: Ra8I3cHdrMode = 2;
pub const Ra8I3cI2cSpeed = u32;
pub const ra8_i3c_i2c_speed_standard: Ra8I3cI2cSpeed = 100_000;
pub const ra8_i3c_i2c_speed_fast: Ra8I3cI2cSpeed = 400_000;
pub const Ra8I3cI2cCfg = extern struct {
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};
pub const Ra8I3cI2cPeripheralCfg = extern struct {
    peripheral_addr_7b: u8 = 0,
    general_call: u8 = 0,
};
pub const Ra8I3cI2cPeripheralStatus = u8;
pub const ra8_i3c_i2c_peripheral_status_rx_full: Ra8I3cI2cPeripheralStatus = 0x02;
pub const ra8_i3c_i2c_peripheral_status_tx_empty: Ra8I3cI2cPeripheralStatus = 0x04;
pub const ra8_i3c_i2c_peripheral_status_stop: Ra8I3cI2cPeripheralStatus = 0x08;
pub const ra8_i3c_i2c_peripheral_status_nack: Ra8I3cI2cPeripheralStatus = 0x10;
pub const Ra8IcuIrqCfg = extern struct {
    sense: soc.icu.Ra8IcuIrqmd = 0,
    filter_div: soc.icu.Ra8IcuFclksel = 0,
    filter_en: bool = false,
};
pub const Ra8IpcEvent = u32;
pub const ra8_ipc_event_irq0: Ra8IpcEvent = 0x0000_0001;
pub const ra8_ipc_event_irq2: Ra8IpcEvent = 0x0000_0004;
pub const ra8_ipc_event_irq_all: Ra8IpcEvent = 0x0000_00FF;
pub const ra8_ipc_event_msg_ready: Ra8IpcEvent = 0x0001_0000;
pub const ra8_ipc_event_err_empty: Ra8IpcEvent = 0x0100_0000;
pub const ra8_ipc_event_err_full: Ra8IpcEvent = 0x0200_0000;
pub const Ra8IpcIrqEventId = u8;
pub const ra8_ipc_irq_event_0: Ra8IpcIrqEventId = 0;
pub const ra8_ipc_irq_event_2: Ra8IpcIrqEventId = 2;
pub const ra8_ipc_irq_event_3: Ra8IpcIrqEventId = 3;
pub const ra8_ipc_irq_event_5: Ra8IpcIrqEventId = 5;
pub const Ra8IpcWorld = u8;
pub const ra8_ipc_world_secure: Ra8IpcWorld = 0;
pub const ra8_ipc_world_non_secure: Ra8IpcWorld = 1;
pub const Ra8IpcAccess = u8;
pub const ra8_ipc_access_privileged: Ra8IpcAccess = 0;
pub const ra8_ipc_access_unprivileged: Ra8IpcAccess = 1;
pub const Ra8IpcAttr = extern struct {
    world: Ra8IpcWorld = 0,
    access: Ra8IpcAccess = 0,
};
pub const Ra8IpcConfig = extern struct {
    channel: u8 = 0,
    reset_fifo: bool = false,
    clear_status: bool = false,
    event_mask: u32 = 0,
};
pub const Ra8IpcRing = extern struct {
    slots: ?[*]volatile u32 = null,
    head: ?*volatile u32 = null,
    tail: ?*volatile u32 = null,
    capacity: u32 = 0,
    channel: u8 = 0,
    sem_id: u8 = 0,
    notify_id: Ra8IpcIrqEventId = 0,
};
pub const Ra8IwdtStatusMask = u16;
pub const ra8_iwdt_status_underflow: Ra8IwdtStatusMask = 0x4000;
pub const ra8_iwdt_status_refresh: Ra8IwdtStatusMask = 0x8000;
pub const Ra8LpmConfig = extern struct {
    io_port_keep: bool = false,
    opa_bus_keep: bool = false,
    sscr_fast_return: bool = false,
    dcdc_softstart: soc.lpm.Ra8LpmDcssmode = 0,
    sscr_low_power: soc.lpm.Ra8LpmSscr1Ss2lp = 0,
};
pub const Ra8LpmLdoCfg = extern struct {
    pll1: soc.lpm.Ra8LpmLdoState = 0,
    pll2: soc.lpm.Ra8LpmLdoState = 0,
    hoco: soc.lpm.Ra8LpmLdoState = 0,
};
pub const Ra8LpmRamRetention = extern struct {
    pdramscr0_bits: u16 = 0,
    cpu0_tcm_keep: bool = false,
    cpu1_tcm_keep: bool = false,
};
pub const Ra8LpmClock = u8;
pub const ra8_lpm_clock_moco: Ra8LpmClock = 0;
pub const ra8_lpm_clock_hoco: Ra8LpmClock = 1;
pub const ra8_lpm_clock_loco: Ra8LpmClock = 2;
pub const ra8_lpm_clock_main: Ra8LpmClock = 3;
pub const ra8_lpm_clock_sub: Ra8LpmClock = 4;
pub const ra8_lpm_clock_count: Ra8LpmClock = 5;
pub const Ra8LpmUlptConst = u32;
pub const ra8_lpm_ulpt_default_isr_prio: Ra8LpmUlptConst = 4;
pub const Ra8MipiCsiLanes = u8;
pub const ra8_mipi_csi_lanes_1: Ra8MipiCsiLanes = 1;
pub const ra8_mipi_csi_lanes_2: Ra8MipiCsiLanes = 2;
pub const Ra8MipiCsiConfig = extern struct {
    lanes: Ra8MipiCsiLanes = 0,
    generic_rule: bool = false,
    eccv13: bool = false,
    lfsren: bool = false,
    zlmd: bool = false,
    edmd: bool = false,
    rvmd: bool = false,
    frrclk: u16 = 0,
    frrskw: u16 = 0,
    epd_enable: bool = false,
    epd_option_2: bool = false,
    epd_long_spacer: u16 = 0,
    epd_short_spacer: u16 = 0,
    vlsien: soc.mipi_csi.Ra8MipiCsiVlsien = 0,
    eotp_enable: bool = false,
    dt_low_mask: u32 = 0,
    dt_high_mask: u32 = 0,
    rx_irq_mask: u32 = 0,
    dl_irq_mask: [2]u32 = @splat(0),
    vc_irq_mask: [16]u32 = @splat(0),
    pm_irq_mask: u32 = 0,
    short_irq_mask: u32 = 0,
    short_threshold: u8 = 0,
    short_store_enable: bool = false,
};
pub const Ra8MipiCsiShortPacket = extern struct {
    payload: u16 = 0,
    data_type: u8 = 0,
    vc: u8 = 0,
    raw: u32 = 0,
};
pub const Ra8MipiCsiModuleInfo = extern struct {
    version: u8 = 0,
    lanes_max: u8 = 0,
    fifo_stages: u8 = 0,
    raw: u32 = 0,
};
pub const Ra8MipiCsiDataFormat = u8;
pub const ra8_mipi_csi_format_off: Ra8MipiCsiDataFormat = 0;
pub const ra8_mipi_csi_format_yuv422_8: Ra8MipiCsiDataFormat = 0x1E;
pub const ra8_mipi_csi_format_rgb888: Ra8MipiCsiDataFormat = 0x24;
pub const ra8_mipi_csi_format_raw10: Ra8MipiCsiDataFormat = 0x2B;
pub const Ra8MipiCsiErrorReport = extern struct {
    vc: u8 = 0,
    ecc_corrected: bool = false,
    ecc_two_bit_error: bool = false,
    crc_error: bool = false,
    raw_vcst: u32 = 0,
};
