//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig facade module for `ra8_nsc` (zero `export fn`, zero `extern fn`).
//! Calls the `ra8_nsc_*` veneer bodies directly in Zig.

const types = @import("internal/types.zig");
const ra8_nsc_cgc = @import("ra8_nsc_cgc.zig");
const ra8_nsc_comms = @import("ra8_nsc_comms.zig");
const ra8_nsc_drw = @import("ra8_nsc_drw.zig");
const ra8_nsc_dualcore = @import("ra8_nsc_dualcore.zig");
const ra8_nsc_eth = @import("ra8_nsc_eth.zig");
const ra8_nsc_io = @import("ra8_nsc_io.zig");
const ra8_nsc_key_vault = @import("ra8_nsc_key_vault.zig");
const ra8_nsc_log = @import("ra8_nsc_log.zig");
const ra8_nsc_lpm = @import("ra8_nsc_lpm.zig");
const ra8_nsc_ota = @import("ra8_nsc_ota.zig");
const ra8_nsc_panel = @import("ra8_nsc_panel.zig");
const mod_periph_init = @import("ra8_nsc_periph_init.zig");
const ra8_nsc_wdt = @import("ra8_nsc_wdt.zig");
const ra8_nsc_xspi = @import("ra8_nsc_xspi.zig");

pub const eth = ra8_nsc_eth;
pub const Err = types.Err;
pub const SciCfg = types.SciCfg;
pub const I3cCfg = types.I3cCfg;
pub const SpiCfg = types.SpiCfg;
pub const GptCfg = types.GptCfg;
pub const GlcdcConfig = types.GlcdcConfig;
pub const DrwConfig = types.DrwConfig;
pub const DrwRect = types.DrwRect;
pub const LpmConfig = types.LpmConfig;
pub const IpcConfig = types.IpcConfig;
pub const WdtCfg = types.WdtCfg;
pub const BacklightCaps = types.BacklightCaps;
pub const TouchCfg = types.TouchCfg;
pub const TouchPoint = types.TouchPoint;

inline fn coerceArg(comptime Dst: type, val: anytype) Dst {
    const Src = @TypeOf(val);
    if (Src == Dst) return val;
    if (@typeInfo(Dst) == .optional and @typeInfo(Src) == .optional) {
        if (val) |v| return @ptrCast(@alignCast(v));
        return null;
    }
    return @ptrCast(@alignCast(val));
}

pub fn ra8_nsc_acmphs_init() Err {
    return ra8_nsc_io.acmphsInit();
}
pub fn ra8_nsc_acmphs_read_output(channel: u8, out: ?*u8) Err {
    return ra8_nsc_io.acmphsReadOutput(coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.acmphsReadOutput)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.acmphsReadOutput)).@"fn".param_types[1].?, out));
}
pub fn ra8_nsc_adc_init() Err {
    return ra8_nsc_io.adcInit();
}
pub fn ra8_nsc_adc_read_channel(channel: u8, out_raw: ?*u16) Err {
    return ra8_nsc_io.adcReadChannel(coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.adcReadChannel)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.adcReadChannel)).@"fn".param_types[1].?, out_raw));
}
pub fn ra8_nsc_backlight_get_caps(out_caps: ?*BacklightCaps) Err {
    return ra8_nsc_panel.backlightGetCaps(coerceArg(@typeInfo(@TypeOf(ra8_nsc_panel.backlightGetCaps)).@"fn".param_types[0].?, out_caps));
}
pub fn ra8_nsc_backlight_init(initial_on: bool) Err {
    return ra8_nsc_panel.backlightInit(coerceArg(@typeInfo(@TypeOf(ra8_nsc_panel.backlightInit)).@"fn".param_types[0].?, initial_on));
}
pub fn ra8_nsc_backlight_set(on: bool) Err {
    return ra8_nsc_panel.backlightSet(coerceArg(@typeInfo(@TypeOf(ra8_nsc_panel.backlightSet)).@"fn".param_types[0].?, on));
}
pub fn ra8_nsc_backlight_set_brightness(percent: u8) Err {
    return ra8_nsc_panel.backlightSetBrightness(coerceArg(@typeInfo(@TypeOf(ra8_nsc_panel.backlightSetBrightness)).@"fn".param_types[0].?, percent));
}
pub fn ra8_nsc_board_glcdc_init(fmt: u8) Err {
    return ra8_nsc_panel.boardGlcdcInit(coerceArg(@typeInfo(@TypeOf(ra8_nsc_panel.boardGlcdcInit)).@"fn".param_types[0].?, fmt));
}
pub fn ra8_nsc_board_touch_open(cfg: ?*const anyopaque) Err {
    return ra8_nsc_panel.boardTouchOpen(coerceArg(@typeInfo(@TypeOf(ra8_nsc_panel.boardTouchOpen)).@"fn".param_types[0].?, cfg));
}
pub fn ra8_nsc_cgc_get_clock_hz(id: u8, hz_out: ?*u32) Err {
    return ra8_nsc_cgc.getClockHz(coerceArg(@typeInfo(@TypeOf(ra8_nsc_cgc.getClockHz)).@"fn".param_types[0].?, id), coerceArg(@typeInfo(@TypeOf(ra8_nsc_cgc.getClockHz)).@"fn".param_types[1].?, hz_out));
}
pub fn ra8_nsc_cgc_pll2_enable(mul_int: u8, mul_quarters: u8, p_div_code: u8) Err {
    return ra8_nsc_cgc.pll2Enable(coerceArg(@typeInfo(@TypeOf(ra8_nsc_cgc.pll2Enable)).@"fn".param_types[0].?, mul_int), coerceArg(@typeInfo(@TypeOf(ra8_nsc_cgc.pll2Enable)).@"fn".param_types[1].?, mul_quarters), coerceArg(@typeInfo(@TypeOf(ra8_nsc_cgc.pll2Enable)).@"fn".param_types[2].?, p_div_code));
}
pub fn ra8_nsc_cgc_usbfs_clock_enable() Err {
    return ra8_nsc_cgc.usbfsClockEnable();
}
pub fn ra8_nsc_crc_compute(data: ?*const anyopaque, len: u32, out_crc: ?*u32) Err {
    return ra8_nsc_io.crcCompute(coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.crcCompute)).@"fn".param_types[0].?, data), coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.crcCompute)).@"fn".param_types[1].?, len), coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.crcCompute)).@"fn".param_types[2].?, out_crc));
}
pub fn ra8_nsc_crc_init(poly: u8) Err {
    return ra8_nsc_io.crcInit(coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.crcInit)).@"fn".param_types[0].?, poly));
}
pub fn ra8_nsc_dac_b_init() Err {
    return ra8_nsc_io.dacBInit();
}
pub fn ra8_nsc_dac_b_write(channel: u8, value: u16) Err {
    return ra8_nsc_io.dacBWrite(coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.dacBWrite)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.dacBWrite)).@"fn".param_types[1].?, value));
}
pub fn ra8_nsc_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) Err {
    return ra8_nsc_io.dcacheCleanByAddr(coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.dcacheCleanByAddr)).@"fn".param_types[0].?, addr), coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.dcacheCleanByAddr)).@"fn".param_types[1].?, size));
}
pub fn ra8_nsc_drw_deinit() Err {
    return ra8_nsc_drw.drwDeinit();
}
pub fn ra8_nsc_drw_fill_rect(rect: ?*const DrwRect) Err {
    return ra8_nsc_drw.drwFillRect(coerceArg(@typeInfo(@TypeOf(ra8_nsc_drw.drwFillRect)).@"fn".param_types[0].?, rect));
}
pub fn ra8_nsc_drw_init(cfg: ?*const DrwConfig, height_px: u16) Err {
    return ra8_nsc_drw.drwInit(coerceArg(@typeInfo(@TypeOf(ra8_nsc_drw.drwInit)).@"fn".param_types[0].?, cfg), coerceArg(@typeInfo(@TypeOf(ra8_nsc_drw.drwInit)).@"fn".param_types[1].?, height_px));
}
pub fn ra8_nsc_dualcore_notify_cpu1() Err {
    return ra8_nsc_dualcore.notifyCpu1();
}
pub fn ra8_nsc_dualcore_park_m85(max_wake_iters: u32, out_woken: ?*u32) Err {
    return ra8_nsc_dualcore.parkM85(coerceArg(@typeInfo(@TypeOf(ra8_nsc_dualcore.parkM85)).@"fn".param_types[0].?, max_wake_iters), coerceArg(@typeInfo(@TypeOf(ra8_nsc_dualcore.parkM85)).@"fn".param_types[1].?, out_woken));
}
pub fn ra8_nsc_dualcore_start_m33(cpu1_mram_base: usize, cpu1_stack_top: usize) Err {
    return ra8_nsc_dualcore.startM33(coerceArg(@typeInfo(@TypeOf(ra8_nsc_dualcore.startM33)).@"fn".param_types[0].?, cpu1_mram_base), coerceArg(@typeInfo(@TypeOf(ra8_nsc_dualcore.startM33)).@"fn".param_types[1].?, cpu1_stack_top));
}
pub fn ra8_nsc_eth_bind(netif: ?*const anyopaque) Err {
    return ra8_nsc_eth.bindLegacyNetif(netif);
}
pub fn ra8_nsc_eth_init() Err {
    return ra8_nsc_io.ethInit();
}
pub fn ra8_nsc_eth_recv(ns_buf: ?*anyopaque, inout_len: ?*u16) Err {
    return ra8_nsc_eth.ethRecv(coerceArg(@typeInfo(@TypeOf(ra8_nsc_eth.ethRecv)).@"fn".param_types[0].?, ns_buf), coerceArg(@typeInfo(@TypeOf(ra8_nsc_eth.ethRecv)).@"fn".param_types[1].?, inout_len));
}
pub fn ra8_nsc_eth_send(ns_frame: ?*const anyopaque, len: u16) Err {
    return ra8_nsc_eth.ethSend(coerceArg(@typeInfo(@TypeOf(ra8_nsc_eth.ethSend)).@"fn".param_types[0].?, ns_frame), coerceArg(@typeInfo(@TypeOf(ra8_nsc_eth.ethSend)).@"fn".param_types[1].?, len));
}
pub fn ra8_nsc_flash_bank_config(raw_value: u32) Err {
    return ra8_nsc_ota.flashBankConfig(coerceArg(@typeInfo(@TypeOf(ra8_nsc_ota.flashBankConfig)).@"fn".param_types[0].?, raw_value));
}
pub fn ra8_nsc_glcdc_deinit() Err {
    return ra8_nsc_io.glcdcDeinit();
}
pub fn ra8_nsc_glcdc_init(cfg: ?*const anyopaque) Err {
    return ra8_nsc_io.glcdcInit(coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.glcdcInit)).@"fn".param_types[0].?, cfg));
}
pub fn ra8_nsc_glcdc_layer1_show(fb_addr: usize) Err {
    return ra8_nsc_io.glcdcLayer1Show(coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.glcdcLayer1Show)).@"fn".param_types[0].?, fb_addr));
}
pub fn ra8_nsc_glcdc_set_background_color(argb: u32) Err {
    return ra8_nsc_io.glcdcSetBackgroundColor(coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.glcdcSetBackgroundColor)).@"fn".param_types[0].?, argb));
}
pub fn ra8_nsc_glcdc_start(enable: bool) Err {
    return ra8_nsc_io.glcdcStart(coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.glcdcStart)).@"fn".param_types[0].?, enable));
}
pub fn ra8_nsc_gpt_init(channel: u8, cfg: ?*const anyopaque) Err {
    return ra8_nsc_io.gptInit(coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.gptInit)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.gptInit)).@"fn".param_types[1].?, cfg));
}
pub fn ra8_nsc_gpt_read(channel: u8, out: ?*u32) Err {
    return ra8_nsc_io.gptRead(coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.gptRead)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_io.gptRead)).@"fn".param_types[1].?, out));
}
pub fn ra8_nsc_iic_init(channel: u8, cfg: ?*const anyopaque) Err {
    return ra8_nsc_comms.iicInit(coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.iicInit)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.iicInit)).@"fn".param_types[1].?, cfg));
}
pub fn ra8_nsc_iic_read(channel: u8, target_7b: u8, out_buf: ?*anyopaque, len: u32) Err {
    return ra8_nsc_comms.iicRead(coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.iicRead)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.iicRead)).@"fn".param_types[1].?, target_7b), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.iicRead)).@"fn".param_types[2].?, out_buf), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.iicRead)).@"fn".param_types[3].?, len));
}
pub fn ra8_nsc_iic_write(channel: u8, target_7b: u8, data: ?*const anyopaque, len: u32) Err {
    return ra8_nsc_comms.iicWrite(coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.iicWrite)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.iicWrite)).@"fn".param_types[1].?, target_7b), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.iicWrite)).@"fn".param_types[2].?, data), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.iicWrite)).@"fn".param_types[3].?, len));
}
pub fn ra8_nsc_key_vault_challenge(slot: u16, ns_chal: ?*const anyopaque, ns_digest: ?*anyopaque) Err {
    return ra8_nsc_key_vault.challenge(coerceArg(@typeInfo(@TypeOf(ra8_nsc_key_vault.challenge)).@"fn".param_types[0].?, slot), coerceArg(@typeInfo(@TypeOf(ra8_nsc_key_vault.challenge)).@"fn".param_types[1].?, ns_chal), coerceArg(@typeInfo(@TypeOf(ra8_nsc_key_vault.challenge)).@"fn".param_types[2].?, ns_digest));
}
pub fn ra8_nsc_lcd_panel_power_on() Err {
    return ra8_nsc_panel.lcdPanelPowerOn();
}
pub fn ra8_nsc_lcd_panel_reset_init(high: bool) Err {
    return ra8_nsc_panel.lcdPanelResetInit(coerceArg(@typeInfo(@TypeOf(ra8_nsc_panel.lcdPanelResetInit)).@"fn".param_types[0].?, high));
}
pub fn ra8_nsc_lcd_panel_reset_write(high: bool) Err {
    return ra8_nsc_panel.lcdPanelResetWrite(coerceArg(@typeInfo(@TypeOf(ra8_nsc_panel.lcdPanelResetWrite)).@"fn".param_types[0].?, high));
}
pub fn ra8_nsc_log_emit(tag: ?[*:0]const u8, message: ?[*:0]const u8) Err {
    return ra8_nsc_log.logEmit(coerceArg(@typeInfo(@TypeOf(ra8_nsc_log.logEmit)).@"fn".param_types[0].?, tag), coerceArg(@typeInfo(@TypeOf(ra8_nsc_log.logEmit)).@"fn".param_types[1].?, message));
}
pub fn ra8_nsc_lpm_get_wake_count(out_count: ?*u32) Err {
    return ra8_nsc_lpm.getWakeCount(coerceArg(@typeInfo(@TypeOf(ra8_nsc_lpm.getWakeCount)).@"fn".param_types[0].?, out_count));
}
pub fn ra8_nsc_lpm_idle_disarm() Err {
    return ra8_nsc_lpm.idleDisarm();
}
pub fn ra8_nsc_lpm_idle_prepare() Err {
    return ra8_nsc_lpm.idlePrepare();
}
pub fn ra8_nsc_lpm_standby_ms(period_ms: u32) Err {
    return ra8_nsc_lpm.standbyMs(coerceArg(@typeInfo(@TypeOf(ra8_nsc_lpm.standbyMs)).@"fn".param_types[0].?, period_ms));
}
pub fn ra8_nsc_ota_commit(target_bank: u8) Err {
    return ra8_nsc_ota.otaCommit(coerceArg(@typeInfo(@TypeOf(ra8_nsc_ota.otaCommit)).@"fn".param_types[0].?, target_bank));
}
pub fn ra8_nsc_pdm_init() Err {
    return ra8_nsc_io.pdmInit();
}
pub fn ra8_nsc_periph_init() Err {
    return mod_periph_init.periphInit();
}
pub fn ra8_nsc_sci_getc(channel: u8, out_byte: ?*u8) Err {
    return ra8_nsc_comms.sciGetc(coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.sciGetc)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.sciGetc)).@"fn".param_types[1].?, out_byte));
}
pub fn ra8_nsc_sci_init(channel: u8, cfg: ?*const anyopaque) Err {
    return ra8_nsc_comms.sciInit(coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.sciInit)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.sciInit)).@"fn".param_types[1].?, cfg));
}
pub fn ra8_nsc_sci_putc(channel: u8, byte: u8) Err {
    return ra8_nsc_comms.sciPutc(coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.sciPutc)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.sciPutc)).@"fn".param_types[1].?, byte));
}
pub fn ra8_nsc_sdramc_init() Err {
    return ra8_nsc_io.sdramcInit();
}
pub fn ra8_nsc_spi_init(channel: u8, cfg: ?*const anyopaque) Err {
    return ra8_nsc_comms.spiInit(coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiInit)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiInit)).@"fn".param_types[1].?, cfg));
}
pub fn ra8_nsc_spi_read(channel: u8, rx: ?*anyopaque, len: u32, bit_width: u8) Err {
    return ra8_nsc_comms.spiRead(coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiRead)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiRead)).@"fn".param_types[1].?, rx), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiRead)).@"fn".param_types[2].?, len), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiRead)).@"fn".param_types[3].?, bit_width));
}
pub fn ra8_nsc_spi_write(channel: u8, tx: ?*const anyopaque, len: u32, bit_width: u8) Err {
    return ra8_nsc_comms.spiWrite(coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiWrite)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiWrite)).@"fn".param_types[1].?, tx), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiWrite)).@"fn".param_types[2].?, len), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiWrite)).@"fn".param_types[3].?, bit_width));
}
pub fn ra8_nsc_spi_write_read(ch_bw: u32, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32) Err {
    return ra8_nsc_comms.spiWriteRead(coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiWriteRead)).@"fn".param_types[0].?, ch_bw), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiWriteRead)).@"fn".param_types[1].?, tx), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiWriteRead)).@"fn".param_types[2].?, rx), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiWriteRead)).@"fn".param_types[3].?, len));
}
pub fn ra8_nsc_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) Err {
    return ra8_nsc_comms.spiXfer8(coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiXfer8)).@"fn".param_types[0].?, channel), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiXfer8)).@"fn".param_types[1].?, tx), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.spiXfer8)).@"fn".param_types[2].?, rx));
}
pub fn ra8_nsc_sw_init(sw_id: u8) Err {
    return ra8_nsc_panel.swInit(coerceArg(@typeInfo(@TypeOf(ra8_nsc_panel.swInit)).@"fn".param_types[0].?, sw_id));
}
pub fn ra8_nsc_sw_read(sw_id: u8, out_pressed: ?*bool) Err {
    return ra8_nsc_panel.swRead(coerceArg(@typeInfo(@TypeOf(ra8_nsc_panel.swRead)).@"fn".param_types[0].?, sw_id), coerceArg(@typeInfo(@TypeOf(ra8_nsc_panel.swRead)).@"fn".param_types[1].?, out_pressed));
}
pub fn ra8_nsc_touch_read(out_points: ?*anyopaque, max_count: u8, out_got_count: ?*u8) Err {
    return ra8_nsc_panel.touchRead(coerceArg(@typeInfo(@TypeOf(ra8_nsc_panel.touchRead)).@"fn".param_types[0].?, out_points), coerceArg(@typeInfo(@TypeOf(ra8_nsc_panel.touchRead)).@"fn".param_types[1].?, max_count), coerceArg(@typeInfo(@TypeOf(ra8_nsc_panel.touchRead)).@"fn".param_types[2].?, out_got_count));
}
pub fn ra8_nsc_usb_attach(speed: u8, attached: bool) Err {
    return ra8_nsc_comms.usbAttach(coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.usbAttach)).@"fn".param_types[0].?, speed), coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.usbAttach)).@"fn".param_types[1].?, attached));
}
pub fn ra8_nsc_usb_init(speed: u8) Err {
    return ra8_nsc_comms.usbInit(coerceArg(@typeInfo(@TypeOf(ra8_nsc_comms.usbInit)).@"fn".param_types[0].?, speed));
}
pub fn ra8_nsc_wdt_refresh() void {
    ra8_nsc_wdt.wdtRefresh();
}
pub fn ra8_nsc_wdt_start() Err {
    return ra8_nsc_wdt.wdtStart();
}
pub fn ra8_nsc_xspi_read(flash_off: u32, ns_dst: ?*anyopaque, len: u32) Err {
    return ra8_nsc_xspi.xspiRead(coerceArg(@typeInfo(@TypeOf(ra8_nsc_xspi.xspiRead)).@"fn".param_types[0].?, flash_off), coerceArg(@typeInfo(@TypeOf(ra8_nsc_xspi.xspiRead)).@"fn".param_types[1].?, ns_dst), coerceArg(@typeInfo(@TypeOf(ra8_nsc_xspi.xspiRead)).@"fn".param_types[2].?, len));
}
pub fn ra8_nsc_xspi_status(instance: u8, out_mask: ?*u32) Err {
    return ra8_nsc_xspi.xspiStatus(coerceArg(@typeInfo(@TypeOf(ra8_nsc_xspi.xspiStatus)).@"fn".param_types[0].?, instance), coerceArg(@typeInfo(@TypeOf(ra8_nsc_xspi.xspiStatus)).@"fn".param_types[1].?, out_mask));
}
