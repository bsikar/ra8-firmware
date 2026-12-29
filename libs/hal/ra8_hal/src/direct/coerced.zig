//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coercing inline wrappers re-exported by `src/direct.zig`.

const adc = @import("adc.zig");
const canfd = @import("canfd.zig");
const canfd_afl = @import("canfd_afl.zig");
const canfd_events = @import("canfd_events.zig");
const canfd_frame = @import("canfd_frame.zig");
const cgc = @import("cgc.zig");
const dac_b = @import("dac_b.zig");
const dmac = @import("dmac.zig");
const ether_phy = @import("ether_phy.zig");
const fuelgauge = @import("fuelgauge.zig");
const glcdc = @import("glcdc.zig");
const glcdc_gamma = @import("glcdc_gamma.zig");
const glcdc_layer = @import("glcdc_layer.zig");
const gpt = @import("gpt.zig");
const i3c_ccc = @import("i3c_ccc.zig");
const i3c_i2c_control = @import("i3c_i2c_control.zig");
const i3c_i2c_mode = @import("i3c_i2c_mode.zig");
const i3c_i2c_peripheral = @import("i3c_i2c_peripheral.zig");
const i3c_ibi = @import("i3c_ibi.zig");
const i3c_life = @import("i3c_life.zig");
const icu = @import("icu.zig");
const ipc = @import("ipc.zig");
const ipc_sem_ring = @import("ipc_sem_ring.zig");
const iwdt = @import("iwdt.zig");
const lpm = @import("lpm.zig");
const mipi_csi_info = @import("mipi_csi_info.zig");
const mipi_csi_irq = @import("mipi_csi_irq.zig");
const mipi_csi_lifecycle = @import("mipi_csi_lifecycle.zig");
const mipi_csi_status = @import("mipi_csi_status.zig");
const mipi_dsi_cmd = @import("mipi_dsi_cmd.zig");
const mipi_dsi_command = @import("mipi_dsi_command.zig");
const mipi_dsi_lifecycle = @import("mipi_dsi_lifecycle.zig");
const mipi_dsi_status = @import("mipi_dsi_status.zig");
const mipi_dsi_video = @import("mipi_dsi_video.zig");
const mipi_phy = @import("mipi_phy.zig");
const mipi_phy_ops = @import("mipi_phy_ops.zig");
const mipi_phy_timing = @import("mipi_phy_timing.zig");
const pdg = @import("pdg.zig");
const poeg = @import("poeg.zig");
const reset = @import("reset.zig");
const sau = @import("sau.zig");
const sci_ctl = @import("sci_ctl.zig");
const sci_dma_isr = @import("sci_dma_isr.zig");
const sci_lin = @import("sci_lin.zig");
const sdhi = @import("sdhi.zig");
const spi_b_dma = @import("spi_b_dma.zig");
const spi_b_events = @import("spi_b_events.zig");
const spi_b_setup = @import("spi_b_setup.zig");
const spi_b_target = @import("spi_b_target.zig");
const usb_hcdc = @import("usb_hcdc.zig");
const wdt_ctrl = @import("wdt_ctrl.zig");
const wdt_ofs = @import("wdt_ofs.zig");
const wdt_subs = @import("wdt_subs.zig");
const xspi_events = @import("xspi_events.zig");
const drw_mve = @import("drw_mve.zig");
const drw_mve_blit = @import("drw_mve_blit.zig");
const epaper_geom = @import("epaper_geom.zig");
const eth_gwca_recv = @import("eth_gwca_recv.zig");
const eth_gwca_rx = @import("eth_gwca_rx.zig");
const eth_gwca_send = @import("eth_gwca_send.zig");
const etha_cbs = @import("etha_cbs.zig");
const etha_tas = @import("etha_tas.zig");
const gpio = @import("gpio.zig");
const lpm_ulpt = @import("lpm_ulpt.zig");
const rtc_calendar = @import("rtc_calendar.zig");
const sci_spi = @import("sci_spi.zig");
const spi_b_xfer = @import("spi_b_xfer.zig");
const hal_abi = @import("../ra8_hal.zig").abi;

inline fn castPtr(comptime Child: type, v: anytype) Child {
    if (@typeInfo(@TypeOf(v)) == .@"fn") {
        return @ptrCast(&v);
    }
    return @ptrCast(@alignCast(v));
}

inline fn coerceArg(comptime T: type, val: anytype) T {
    const V = @TypeOf(val);
    if (V == T) return val;
    if (V == @TypeOf(null)) return null;
    if (@typeInfo(T) == .optional) {
        const Inner = @typeInfo(T).optional.child;
        if (@typeInfo(V) == .optional) {
            return if (val) |v| castPtr(Inner, v) else null;
        }
        return castPtr(Inner, val);
    }
    return castPtr(T, val);
}

pub inline fn ra8_canfd_set_tdc(channel: u8, cfg: anytype) u16 {
    return canfd.ra8_canfd_set_tdc(channel, coerceArg(@typeInfo(@TypeOf(canfd.ra8_canfd_set_tdc)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_canfd_set_accept_filter(channel: u8, rules: anytype, count: u8) u16 {
    return canfd_afl.ra8_canfd_set_accept_filter(channel, coerceArg(@typeInfo(@TypeOf(canfd_afl.ra8_canfd_set_accept_filter)).@"fn".param_types[1].?, rules), count);
}
pub inline fn ra8_canfd_attach_handler(func: anytype, ctx: ?*anyopaque) u16 {
    return canfd_events.ra8_canfd_attach_handler(coerceArg(@typeInfo(@TypeOf(canfd_events.ra8_canfd_attach_handler)).@"fn".param_types[0].?, func), ctx);
}
pub inline fn ra8_glcdc_set_gamma(channel: u8, gain: anytype, threshold: anytype, count: u8) u16 {
    return glcdc_gamma.ra8_glcdc_set_gamma(channel, coerceArg(@typeInfo(@TypeOf(glcdc_gamma.ra8_glcdc_set_gamma)).@"fn".param_types[1].?, gain), coerceArg(@typeInfo(@TypeOf(glcdc_gamma.ra8_glcdc_set_gamma)).@"fn".param_types[2].?, threshold), count);
}
pub inline fn ra8_i3c_dynamic_address_assign(targets: anytype, count: u8) u16 {
    return i3c_ccc.ra8_i3c_dynamic_address_assign(coerceArg(@typeInfo(@TypeOf(i3c_ccc.ra8_i3c_dynamic_address_assign)).@"fn".param_types[0].?, targets), count);
}
pub inline fn ra8_i3c_i2c_attach_handler(channel: u8, cb: anytype, ctx: ?*anyopaque) u16 {
    return i3c_i2c_control.ra8_i3c_i2c_attach_handler(channel, coerceArg(@typeInfo(@TypeOf(i3c_i2c_control.ra8_i3c_i2c_attach_handler)).@"fn".param_types[1].?, cb), ctx);
}
pub inline fn ra8_i3c_i2c_peripheral_open(channel: u8, cfg: anytype) u16 {
    return i3c_i2c_peripheral.ra8_i3c_i2c_peripheral_open(channel, coerceArg(@typeInfo(@TypeOf(i3c_i2c_peripheral.ra8_i3c_i2c_peripheral_open)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_i3c_ibi_read(out_ibi: anytype) u16 {
    return i3c_ibi.ra8_i3c_ibi_read(coerceArg(@typeInfo(@TypeOf(i3c_ibi.ra8_i3c_ibi_read)).@"fn".param_types[0].?, out_ibi));
}
pub inline fn ra8_ipc_attach_nmi_handler(func: anytype, ctx: ?*anyopaque) u16 {
    return ipc_sem_ring.ra8_ipc_attach_nmi_handler(coerceArg(@typeInfo(@TypeOf(ipc_sem_ring.ra8_ipc_attach_nmi_handler)).@"fn".param_types[0].?, func), ctx);
}
pub inline fn ra8_ipc_ring_init(ring: anytype) u16 {
    return ipc_sem_ring.ra8_ipc_ring_init(coerceArg(@typeInfo(@TypeOf(ipc_sem_ring.ra8_ipc_ring_init)).@"fn".param_types[0].?, ring));
}
pub inline fn ra8_ipc_ring_produce(ring: anytype, payload: u32) u16 {
    return ipc_sem_ring.ra8_ipc_ring_produce(coerceArg(@typeInfo(@TypeOf(ipc_sem_ring.ra8_ipc_ring_produce)).@"fn".param_types[0].?, ring), payload);
}
pub inline fn ra8_ipc_ring_consume(ring: anytype, out_payload: ?*u32) u16 {
    return ipc_sem_ring.ra8_ipc_ring_consume(coerceArg(@typeInfo(@TypeOf(ipc_sem_ring.ra8_ipc_ring_consume)).@"fn".param_types[0].?, ring), out_payload);
}
pub inline fn ra8_ipc_ring_is_empty(ring: anytype, out_empty: ?*bool) u16 {
    return ipc_sem_ring.ra8_ipc_ring_is_empty(coerceArg(@typeInfo(@TypeOf(ipc_sem_ring.ra8_ipc_ring_is_empty)).@"fn".param_types[0].?, ring), out_empty);
}
pub inline fn ra8_ipc_ring_is_full(ring: anytype, out_full: ?*bool) u16 {
    return ipc_sem_ring.ra8_ipc_ring_is_full(coerceArg(@typeInfo(@TypeOf(ipc_sem_ring.ra8_ipc_ring_is_full)).@"fn".param_types[0].?, ring), out_full);
}
pub inline fn ra8_mipi_csi_get_module_info(out: anytype) u16 {
    return mipi_csi_info.ra8_mipi_csi_get_module_info(coerceArg(@typeInfo(@TypeOf(mipi_csi_info.ra8_mipi_csi_get_module_info)).@"fn".param_types[0].?, out));
}
pub inline fn ra8_mipi_csi_attach_handler(f: anytype, ctx: ?*anyopaque) u16 {
    return mipi_csi_irq.ra8_mipi_csi_attach_handler(coerceArg(@typeInfo(@TypeOf(mipi_csi_irq.ra8_mipi_csi_attach_handler)).@"fn".param_types[0].?, f), ctx);
}
pub inline fn ra8_mipi_csi_attach_dl_handler(f: anytype, ctx: ?*anyopaque) u16 {
    return mipi_csi_irq.ra8_mipi_csi_attach_dl_handler(coerceArg(@typeInfo(@TypeOf(mipi_csi_irq.ra8_mipi_csi_attach_dl_handler)).@"fn".param_types[0].?, f), ctx);
}
pub inline fn ra8_mipi_csi_attach_vc_handler(f: anytype, ctx: ?*anyopaque) u16 {
    return mipi_csi_irq.ra8_mipi_csi_attach_vc_handler(coerceArg(@typeInfo(@TypeOf(mipi_csi_irq.ra8_mipi_csi_attach_vc_handler)).@"fn".param_types[0].?, f), ctx);
}
pub inline fn ra8_mipi_csi_attach_pm_handler(f: anytype, ctx: ?*anyopaque) u16 {
    return mipi_csi_irq.ra8_mipi_csi_attach_pm_handler(coerceArg(@typeInfo(@TypeOf(mipi_csi_irq.ra8_mipi_csi_attach_pm_handler)).@"fn".param_types[0].?, f), ctx);
}
pub inline fn ra8_mipi_csi_attach_short_packet_handler(f: anytype, ctx: ?*anyopaque) u16 {
    return mipi_csi_irq.ra8_mipi_csi_attach_short_packet_handler(coerceArg(@typeInfo(@TypeOf(mipi_csi_irq.ra8_mipi_csi_attach_short_packet_handler)).@"fn".param_types[0].?, f), ctx);
}
pub inline fn ra8_mipi_csi_attach_error_handler(f: anytype, ctx: ?*anyopaque) u16 {
    return mipi_csi_irq.ra8_mipi_csi_attach_error_handler(coerceArg(@typeInfo(@TypeOf(mipi_csi_irq.ra8_mipi_csi_attach_error_handler)).@"fn".param_types[0].?, f), ctx);
}
pub inline fn ra8_mipi_csi_read_short_packet(out: anytype) u16 {
    return mipi_csi_status.ra8_mipi_csi_read_short_packet(coerceArg(@typeInfo(@TypeOf(mipi_csi_status.ra8_mipi_csi_read_short_packet)).@"fn".param_types[0].?, out));
}
pub inline fn ra8_mipi_dsi_send_command(c: anytype) u16 {
    return mipi_dsi_cmd.ra8_mipi_dsi_send_command(coerceArg(@typeInfo(@TypeOf(mipi_dsi_cmd.ra8_mipi_dsi_send_command)).@"fn".param_types[0].?, c));
}
pub inline fn ra8_mipi_dsi_send_command_short(dt: u8, params: anytype) u16 {
    return mipi_dsi_command.ra8_mipi_dsi_send_command_short(dt, coerceArg(@typeInfo(@TypeOf(mipi_dsi_command.ra8_mipi_dsi_send_command_short)).@"fn".param_types[1].?, params));
}
pub inline fn ra8_mipi_dsi_get_link_status(out: anytype) u16 {
    return mipi_dsi_command.ra8_mipi_dsi_get_link_status(coerceArg(@typeInfo(@TypeOf(mipi_dsi_command.ra8_mipi_dsi_get_link_status)).@"fn".param_types[0].?, out));
}
pub inline fn ra8_mipi_dsi_link_status_get(out_status: anytype) u16 {
    return mipi_dsi_status.ra8_mipi_dsi_link_status_get(coerceArg(@typeInfo(@TypeOf(mipi_dsi_status.ra8_mipi_dsi_link_status_get)).@"fn".param_types[0].?, out_status));
}
pub inline fn ra8_mipi_dsi_ack_error_get(out_err: anytype) u16 {
    return mipi_dsi_status.ra8_mipi_dsi_ack_error_get(coerceArg(@typeInfo(@TypeOf(mipi_dsi_status.ra8_mipi_dsi_ack_error_get)).@"fn".param_types[0].?, out_err));
}
pub inline fn ra8_mipi_dsi_rx_result_get(slot: u8, out_result: anytype) u16 {
    return mipi_dsi_status.ra8_mipi_dsi_rx_result_get(slot, coerceArg(@typeInfo(@TypeOf(mipi_dsi_status.ra8_mipi_dsi_rx_result_get)).@"fn".param_types[1].?, out_result));
}
pub inline fn ra8_mipi_dsi_video_configure(vcfg: anytype) u16 {
    return mipi_dsi_video.ra8_mipi_dsi_video_configure(coerceArg(@typeInfo(@TypeOf(mipi_dsi_video.ra8_mipi_dsi_video_configure)).@"fn".param_types[0].?, vcfg));
}
pub inline fn ra8_mipi_dsi_video_start(vcfg: anytype) u16 {
    return mipi_dsi_video.ra8_mipi_dsi_video_start(coerceArg(@typeInfo(@TypeOf(mipi_dsi_video.ra8_mipi_dsi_video_start)).@"fn".param_types[0].?, vcfg));
}
pub inline fn ra8_mipi_dsi_set_video_timing(timing: anytype) u16 {
    return mipi_dsi_video.ra8_mipi_dsi_set_video_timing(coerceArg(@typeInfo(@TypeOf(mipi_dsi_video.ra8_mipi_dsi_set_video_timing)).@"fn".param_types[0].?, timing));
}
pub inline fn ra8_mipi_phy_get_status_decoded(out: anytype) u16 {
    return mipi_phy_ops.ra8_mipi_phy_get_status_decoded(coerceArg(@typeInfo(@TypeOf(mipi_phy_ops.ra8_mipi_phy_get_status_decoded)).@"fn".param_types[0].?, out));
}
pub inline fn ra8_mipi_phy_select_timing(mode: u8, pclka_mhz: u8, rate_mbps: u16, out_timing: anytype) u16 {
    return mipi_phy_timing.ra8_mipi_phy_select_timing(mode, pclka_mhz, rate_mbps, coerceArg(@typeInfo(@TypeOf(mipi_phy_timing.ra8_mipi_phy_select_timing)).@"fn".param_types[3].?, out_timing));
}
pub inline fn ra8_spi_write_dma(channel: u8, data: ?[*]const u8, len: u16, on_complete: anytype, ctx: ?*anyopaque, out_dma_channel: ?*u8) u16 {
    return spi_b_dma.ra8_spi_write_dma(channel, data, len, coerceArg(@typeInfo(@TypeOf(spi_b_dma.ra8_spi_write_dma)).@"fn".param_types[3].?, on_complete), ctx, out_dma_channel);
}
pub inline fn ra8_spi_read_dma(channel: u8, out_buf: ?[*]u8, len: u16, on_complete: anytype, ctx: ?*anyopaque, out_dma_channel: ?*u8) u16 {
    return spi_b_dma.ra8_spi_read_dma(channel, out_buf, len, coerceArg(@typeInfo(@TypeOf(spi_b_dma.ra8_spi_read_dma)).@"fn".param_types[3].?, on_complete), ctx, out_dma_channel);
}
pub inline fn ra8_spi_attach_transfer_handler(channel: u8, cb: anytype, ctx: ?*anyopaque) u16 {
    return spi_b_events.ra8_spi_attach_transfer_handler(channel, coerceArg(@typeInfo(@TypeOf(spi_b_events.ra8_spi_attach_transfer_handler)).@"fn".param_types[1].?, cb), ctx);
}
pub inline fn ra8_spi_b_target_init(channel: u8, cfg: anytype) u16 {
    return spi_b_target.ra8_spi_b_target_init(channel, coerceArg(@typeInfo(@TypeOf(spi_b_target.ra8_spi_b_target_init)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_usb_hcdc_attach_callback(on_attach: anytype, ctx: ?*anyopaque) u16 {
    return usb_hcdc.ra8_usb_hcdc_attach_callback(coerceArg(@typeInfo(@TypeOf(usb_hcdc.ra8_usb_hcdc_attach_callback)).@"fn".param_types[0].?, on_attach), ctx);
}
pub inline fn ra8_wdt_ofs_reader_set(hook: anytype) u16 {
    return wdt_ofs.ra8_wdt_ofs_reader_set(coerceArg(@typeInfo(@TypeOf(wdt_ofs.ra8_wdt_ofs_reader_set)).@"fn".param_types[0].?, hook));
}
pub inline fn ra8_wdt_ofs_get(which: u8, out: anytype) u16 {
    return wdt_ofs.ra8_wdt_ofs_get(which, coerceArg(@typeInfo(@TypeOf(wdt_ofs.ra8_wdt_ofs_get)).@"fn".param_types[1].?, out));
}
pub inline fn ra8_wdt_attach_handler(func: anytype, ctx: ?*anyopaque) u16 {
    return wdt_subs.ra8_wdt_attach_handler(coerceArg(@typeInfo(@TypeOf(wdt_subs.ra8_wdt_attach_handler)).@"fn".param_types[0].?, func), ctx);
}
pub inline fn ra8_wdt_subscribe(func: anytype, ctx: ?*anyopaque, out_slot: ?*u8) u16 {
    return wdt_subs.ra8_wdt_subscribe(coerceArg(@typeInfo(@TypeOf(wdt_subs.ra8_wdt_subscribe)).@"fn".param_types[0].?, func), ctx, out_slot);
}
pub inline fn ra8_canfd_transmit(channel: u8, f: anytype) u16 {
    return canfd_frame.ra8_canfd_transmit(channel, coerceArg(@typeInfo(@TypeOf(canfd_frame.ra8_canfd_transmit)).@"fn".param_types[1].?, f));
}
pub inline fn ra8_canfd_receive(channel: u8, out: anytype) u16 {
    return canfd_frame.ra8_canfd_receive(channel, coerceArg(@typeInfo(@TypeOf(canfd_frame.ra8_canfd_receive)).@"fn".param_types[1].?, out));
}
pub inline fn ra8_fuelgauge_open(handle: anytype, cfg: anytype) u16 {
    return fuelgauge.ra8_fuelgauge_open(coerceArg(@typeInfo(@TypeOf(fuelgauge.ra8_fuelgauge_open)).@"fn".param_types[0].?, handle), coerceArg(@typeInfo(@TypeOf(fuelgauge.ra8_fuelgauge_open)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_fuelgauge_read(handle: anytype, out: anytype) u16 {
    return fuelgauge.ra8_fuelgauge_read(coerceArg(@typeInfo(@TypeOf(fuelgauge.ra8_fuelgauge_read)).@"fn".param_types[0].?, handle), coerceArg(@typeInfo(@TypeOf(fuelgauge.ra8_fuelgauge_read)).@"fn".param_types[1].?, out));
}
pub inline fn ra8_fuelgauge_close(handle: anytype) u16 {
    return fuelgauge.ra8_fuelgauge_close(coerceArg(@typeInfo(@TypeOf(fuelgauge.ra8_fuelgauge_close)).@"fn".param_types[0].?, handle));
}
pub inline fn ra8_glcdc_set_layer2(cfg: anytype) u16 {
    return glcdc_layer.ra8_glcdc_set_layer2(coerceArg(@typeInfo(@TypeOf(glcdc_layer.ra8_glcdc_set_layer2)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_i3c_peripheral_open(channel: u8, cfg: anytype) u16 {
    return i3c_i2c_mode.ra8_i3c_peripheral_open(channel, coerceArg(@typeInfo(@TypeOf(i3c_i2c_mode.ra8_i3c_peripheral_open)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: anytype) u16 {
    return icu.ra8_icu_configure_irq_pin(irq_num, coerceArg(@typeInfo(@TypeOf(icu.ra8_icu_configure_irq_pin)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_lpm_init(cfg: anytype) u16 {
    return lpm.ra8_lpm_init(coerceArg(@typeInfo(@TypeOf(lpm.ra8_lpm_init)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_lpm_set_ram_retention(cfg: anytype) u16 {
    return lpm.ra8_lpm_set_ram_retention(coerceArg(@typeInfo(@TypeOf(lpm.ra8_lpm_set_ram_retention)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_lpm_set_ldo_standby(cfg: anytype) u16 {
    return lpm.ra8_lpm_set_ldo_standby(coerceArg(@typeInfo(@TypeOf(lpm.ra8_lpm_set_ldo_standby)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_lpm_get_dpsi_state(enables: anytype, flags: anytype, edges: anytype) u16 {
    return lpm.ra8_lpm_get_dpsi_state(coerceArg(@typeInfo(@TypeOf(lpm.ra8_lpm_get_dpsi_state)).@"fn".param_types[0].?, enables), coerceArg(@typeInfo(@TypeOf(lpm.ra8_lpm_get_dpsi_state)).@"fn".param_types[1].?, flags), coerceArg(@typeInfo(@TypeOf(lpm.ra8_lpm_get_dpsi_state)).@"fn".param_types[2].?, edges));
}
pub inline fn ra8_mipi_csi_init(cfg: anytype) u16 {
    return mipi_csi_lifecycle.ra8_mipi_csi_init(coerceArg(@typeInfo(@TypeOf(mipi_csi_lifecycle.ra8_mipi_csi_init)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_sau_configure(cfg: anytype) u16 {
    return sau.ra8_sau_configure(coerceArg(@typeInfo(@TypeOf(sau.ra8_sau_configure)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_sau_set_region(region: u8, region_cfg: anytype) u16 {
    return sau.ra8_sau_set_region(region, coerceArg(@typeInfo(@TypeOf(sau.ra8_sau_set_region)).@"fn".param_types[1].?, region_cfg));
}
pub inline fn ra8_sci_attach_rx_handler(channel: u8, f: anytype, ctx: ?*anyopaque) u16 {
    return sci_ctl.ra8_sci_attach_rx_handler(channel, coerceArg(@typeInfo(@TypeOf(sci_ctl.ra8_sci_attach_rx_handler)).@"fn".param_types[1].?, f), ctx);
}
pub inline fn ra8_sci_attach_tx_handler(channel: u8, f: anytype, ctx: ?*anyopaque) u16 {
    return sci_ctl.ra8_sci_attach_tx_handler(channel, coerceArg(@typeInfo(@TypeOf(sci_ctl.ra8_sci_attach_tx_handler)).@"fn".param_types[1].?, f), ctx);
}
pub inline fn ra8_sci_write_dma(channel: u8, data: ?[*]const u8, len: u16, done: anytype, ctx: ?*anyopaque, out: ?*u8) u16 {
    return sci_dma_isr.ra8_sci_write_dma(channel, data, len, coerceArg(@typeInfo(@TypeOf(sci_dma_isr.ra8_sci_write_dma)).@"fn".param_types[3].?, done), ctx, out);
}
pub inline fn ra8_sci_read_dma(channel: u8, out_buf: ?[*]u8, len: u16, done: anytype, ctx: ?*anyopaque, out: ?*u8) u16 {
    return sci_dma_isr.ra8_sci_read_dma(channel, out_buf, len, coerceArg(@typeInfo(@TypeOf(sci_dma_isr.ra8_sci_read_dma)).@"fn".param_types[3].?, done), ctx, out);
}
pub inline fn ra8_sci_lin_init(channel: u8, cfg: anytype) u16 {
    return sci_lin.ra8_sci_lin_init(channel, coerceArg(@typeInfo(@TypeOf(sci_lin.ra8_sci_lin_init)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_spi_init(channel: u8, cfg: anytype) u16 {
    return spi_b_setup.ra8_spi_init(channel, coerceArg(@typeInfo(@TypeOf(spi_b_setup.ra8_spi_init)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_wdt_init(cfg_ptr: anytype) u16 {
    return wdt_ctrl.ra8_wdt_init(coerceArg(@typeInfo(@TypeOf(wdt_ctrl.ra8_wdt_init)).@"fn".param_types[0].?, cfg_ptr));
}
pub inline fn ra8_adc_init_configured(cfg: anytype) u16 {
    return adc.ra8_adc_init_configured(coerceArg(@typeInfo(@TypeOf(adc.ra8_adc_init_configured)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_adc_attach_handler(fn_cb: anytype, ctx: ?*anyopaque) u16 {
    return adc.ra8_adc_attach_handler(coerceArg(@typeInfo(@TypeOf(adc.ra8_adc_attach_handler)).@"fn".param_types[0].?, fn_cb), ctx);
}
pub inline fn ra8_adc_configure_scan_group(group: u8, cfg: anytype) u16 {
    return adc.ra8_adc_configure_scan_group(group, coerceArg(@typeInfo(@TypeOf(adc.ra8_adc_configure_scan_group)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_cgc_enable_stop_detection(handler: anytype, ctx: ?*anyopaque) u16 {
    return cgc.ra8_cgc_enable_stop_detection(coerceArg(@typeInfo(@TypeOf(cgc.ra8_cgc_enable_stop_detection)).@"fn".param_types[0].?, handler), ctx);
}
pub inline fn ra8_dac_b_init_configured(cfg: anytype) u16 {
    return dac_b.ra8_dac_b_init_configured(coerceArg(@typeInfo(@TypeOf(dac_b.ra8_dac_b_init_configured)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_dac_b_attach_handler(fn_ptr: anytype, ctx: ?*anyopaque) u16 {
    return dac_b.ra8_dac_b_attach_handler(coerceArg(@typeInfo(@TypeOf(dac_b.ra8_dac_b_attach_handler)).@"fn".param_types[0].?, fn_ptr), ctx);
}
pub inline fn ra8_dmac_start(channel: u8, cfg: anytype) u16 {
    return dmac.ra8_dmac_start(channel, coerceArg(@typeInfo(@TypeOf(dmac.ra8_dmac_start)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_dmac_start_repeat(channel: u8, cfg: anytype) u16 {
    return dmac.ra8_dmac_start_repeat(channel, coerceArg(@typeInfo(@TypeOf(dmac.ra8_dmac_start_repeat)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_dmac_start_block(channel: u8, cfg: anytype) u16 {
    return dmac.ra8_dmac_start_block(channel, coerceArg(@typeInfo(@TypeOf(dmac.ra8_dmac_start_block)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_dmac_attach_half_complete_handler(channel: u8, f: anytype, ctx: ?*anyopaque) u16 {
    return dmac.ra8_dmac_attach_half_complete_handler(channel, coerceArg(@typeInfo(@TypeOf(dmac.ra8_dmac_attach_half_complete_handler)).@"fn".param_types[1].?, f), ctx);
}
pub inline fn ra8_dmac_attach_callback(channel: u8, f: anytype, ctx: ?*anyopaque) u16 {
    return dmac.ra8_dmac_attach_callback(channel, coerceArg(@typeInfo(@TypeOf(dmac.ra8_dmac_attach_callback)).@"fn".param_types[1].?, f), ctx);
}
pub inline fn ra8_ether_phy_open(cfg: anytype) u16 {
    return ether_phy.ra8_ether_phy_open(coerceArg(@typeInfo(@TypeOf(ether_phy.ra8_ether_phy_open)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_ether_phy_link_status_get(out: anytype) u16 {
    return ether_phy.ra8_ether_phy_link_status_get(coerceArg(@typeInfo(@TypeOf(ether_phy.ra8_ether_phy_link_status_get)).@"fn".param_types[0].?, out));
}
pub inline fn ra8_glcdc_init(cfg: anytype) u16 {
    return glcdc.ra8_glcdc_init(coerceArg(@typeInfo(@TypeOf(glcdc.ra8_glcdc_init)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_glcdc_attach_handler(fn_cb: anytype, ctx: ?*anyopaque) u16 {
    return glcdc.ra8_glcdc_attach_handler(coerceArg(@typeInfo(@TypeOf(glcdc.ra8_glcdc_attach_handler)).@"fn".param_types[0].?, fn_cb), ctx);
}
pub inline fn ra8_gpt_init(channel: u8, cfg: anytype) u16 {
    return gpt.ra8_gpt_init(channel, coerceArg(@typeInfo(@TypeOf(gpt.ra8_gpt_init)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_gpt_attach_handler(channel: u8, func: anytype, ctx: ?*anyopaque) u16 {
    return gpt.ra8_gpt_attach_handler(channel, coerceArg(@typeInfo(@TypeOf(gpt.ra8_gpt_attach_handler)).@"fn".param_types[1].?, func), ctx);
}
pub inline fn ra8_gpt_write_dma(channel: u8, periods: ?[*]const u32, count: u16, done: anytype, ctx: ?*anyopaque, out_dma_channel: ?*u8) u16 {
    return gpt.ra8_gpt_write_dma(channel, periods, count, coerceArg(@typeInfo(@TypeOf(gpt.ra8_gpt_write_dma)).@"fn".param_types[3].?, done), ctx, out_dma_channel);
}
pub inline fn ra8_gpt_read_dma(channel: u8, out_counts: ?[*]u32, count: u16, done: anytype, ctx: ?*anyopaque, out_dma_channel: ?*u8) u16 {
    return gpt.ra8_gpt_read_dma(channel, out_counts, count, coerceArg(@typeInfo(@TypeOf(gpt.ra8_gpt_read_dma)).@"fn".param_types[3].?, done), ctx, out_dma_channel);
}
pub inline fn ra8_gpt_pwm_pin_configure(channel: u8, pin: u8, cfg: anytype) u16 {
    return gpt.ra8_gpt_pwm_pin_configure(channel, pin, coerceArg(@typeInfo(@TypeOf(gpt.ra8_gpt_pwm_pin_configure)).@"fn".param_types[2].?, cfg));
}
pub inline fn ra8_gpt_three_phase_open(cfg: anytype) u16 {
    return gpt.ra8_gpt_three_phase_open(coerceArg(@typeInfo(@TypeOf(gpt.ra8_gpt_three_phase_open)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_i3c_init(channel: u8, cfg: anytype) u16 {
    return i3c_life.ra8_i3c_init(channel, coerceArg(@typeInfo(@TypeOf(i3c_life.ra8_i3c_init)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_i3c_attach_handler(channel: u8, f: anytype, ctx: ?*anyopaque) u16 {
    return i3c_life.ra8_i3c_attach_handler(channel, coerceArg(@typeInfo(@TypeOf(i3c_life.ra8_i3c_attach_handler)).@"fn".param_types[1].?, f), ctx);
}
pub inline fn ra8_ipc_init(cfg: anytype) u16 {
    return ipc.ra8_ipc_init(coerceArg(@typeInfo(@TypeOf(ipc.ra8_ipc_init)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_ipc_get_attribution(channel: u8, out_attr: anytype) u16 {
    return ipc.ra8_ipc_get_attribution(channel, coerceArg(@typeInfo(@TypeOf(ipc.ra8_ipc_get_attribution)).@"fn".param_types[1].?, out_attr));
}
pub inline fn ra8_ipc_get_nmi_attribution(unit: u8, out_attr: anytype) u16 {
    return ipc.ra8_ipc_get_nmi_attribution(unit, coerceArg(@typeInfo(@TypeOf(ipc.ra8_ipc_get_nmi_attribution)).@"fn".param_types[1].?, out_attr));
}
pub inline fn ra8_ipc_get_sem_attribution(group: u8, out_attr: anytype) u16 {
    return ipc.ra8_ipc_get_sem_attribution(group, coerceArg(@typeInfo(@TypeOf(ipc.ra8_ipc_get_sem_attribution)).@"fn".param_types[1].?, out_attr));
}
pub inline fn ra8_ipc_can_access(channel: u8, required: anytype, out_can_access: ?*bool) u16 {
    return ipc.ra8_ipc_can_access(channel, coerceArg(@typeInfo(@TypeOf(ipc.ra8_ipc_can_access)).@"fn".param_types[1].?, required), out_can_access);
}
pub inline fn ra8_ipc_attach_handler(func: anytype, ctx: ?*anyopaque) u16 {
    return ipc.ra8_ipc_attach_handler(coerceArg(@typeInfo(@TypeOf(ipc.ra8_ipc_attach_handler)).@"fn".param_types[0].?, func), ctx);
}
pub inline fn ra8_ipc_attach_event_handler(channel: u8, event_id: u8, func: anytype, ctx: ?*anyopaque) u16 {
    return ipc.ra8_ipc_attach_event_handler(channel, event_id, coerceArg(@typeInfo(@TypeOf(ipc.ra8_ipc_attach_event_handler)).@"fn".param_types[2].?, func), ctx);
}
pub inline fn ra8_iwdt_attach_handler(func: anytype, ctx: ?*anyopaque) u16 {
    return iwdt.ra8_iwdt_attach_handler(coerceArg(@typeInfo(@TypeOf(iwdt.ra8_iwdt_attach_handler)).@"fn".param_types[0].?, func), ctx);
}
pub inline fn ra8_mipi_dsi_init(cfg: anytype) u16 {
    return mipi_dsi_lifecycle.ra8_mipi_dsi_init(coerceArg(@typeInfo(@TypeOf(mipi_dsi_lifecycle.ra8_mipi_dsi_init)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_mipi_phy_init(cfg: anytype) u16 {
    return mipi_phy.ra8_mipi_phy_init(coerceArg(@typeInfo(@TypeOf(mipi_phy.ra8_mipi_phy_init)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_mipi_phy_recover_from_error(cfg: anytype) u16 {
    return mipi_phy.ra8_mipi_phy_recover_from_error(coerceArg(@typeInfo(@TypeOf(mipi_phy.ra8_mipi_phy_recover_from_error)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_mipi_phy_attach_handler(fn_cb: anytype, ctx: ?*anyopaque) u16 {
    return mipi_phy.ra8_mipi_phy_attach_handler(coerceArg(@typeInfo(@TypeOf(mipi_phy.ra8_mipi_phy_attach_handler)).@"fn".param_types[0].?, fn_cb), ctx);
}
pub inline fn ra8_mipi_phy_set_lane_speed(pll: anytype) u16 {
    return mipi_phy.ra8_mipi_phy_set_lane_speed(coerceArg(@typeInfo(@TypeOf(mipi_phy.ra8_mipi_phy_set_lane_speed)).@"fn".param_types[0].?, pll));
}
pub inline fn ra8_mipi_phy_validate_pll_band(pll: anytype, mosc_mhz: u8) u16 {
    return mipi_phy.ra8_mipi_phy_validate_pll_band(coerceArg(@typeInfo(@TypeOf(mipi_phy.ra8_mipi_phy_validate_pll_band)).@"fn".param_types[0].?, pll), mosc_mhz);
}
pub inline fn ra8_pdg_init(cfg: anytype) u16 {
    return pdg.ra8_pdg_init(coerceArg(@typeInfo(@TypeOf(pdg.ra8_pdg_init)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_pdg_set_delay_batch(entries: anytype, count: u8) u16 {
    return pdg.ra8_pdg_set_delay_batch(coerceArg(@typeInfo(@TypeOf(pdg.ra8_pdg_set_delay_batch)).@"fn".param_types[0].?, entries), count);
}
pub inline fn ra8_pdg_get_status_full(out: anytype) u16 {
    return pdg.ra8_pdg_get_status_full(coerceArg(@typeInfo(@TypeOf(pdg.ra8_pdg_get_status_full)).@"fn".param_types[0].?, out));
}
pub inline fn ra8_pdg_attach_handler(f: anytype, ctx: ?*anyopaque) u16 {
    return pdg.ra8_pdg_attach_handler(coerceArg(@typeInfo(@TypeOf(pdg.ra8_pdg_attach_handler)).@"fn".param_types[0].?, f), ctx);
}
pub inline fn ra8_pdg_capture_start(buf: anytype, len: u8) u16 {
    return pdg.ra8_pdg_capture_start(coerceArg(@typeInfo(@TypeOf(pdg.ra8_pdg_capture_start)).@"fn".param_types[0].?, buf), len);
}
pub inline fn ra8_poeg_init(group: u8, cfg: anytype) u16 {
    return poeg.ra8_poeg_init(group, coerceArg(@typeInfo(@TypeOf(poeg.ra8_poeg_init)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_poeg_attach_handler(group: u8, handler: anytype, ctx: ?*anyopaque) u16 {
    return poeg.ra8_poeg_attach_handler(group, coerceArg(@typeInfo(@TypeOf(poeg.ra8_poeg_attach_handler)).@"fn".param_types[1].?, handler), ctx);
}
pub inline fn ra8_reset_get_raw(out: anytype) u16 {
    return reset.ra8_reset_get_raw(coerceArg(@typeInfo(@TypeOf(reset.ra8_reset_get_raw)).@"fn".param_types[0].?, out));
}
pub inline fn ra8_sdhi_attach_handler(fn_ptr: anytype, ctx: ?*anyopaque) u16 {
    return sdhi.ra8_sdhi_attach_handler(coerceArg(@typeInfo(@TypeOf(sdhi.ra8_sdhi_attach_handler)).@"fn".param_types[0].?, fn_ptr), ctx);
}
pub inline fn ra8_xspi_attach_handler(instance: u8, func: anytype, ctx: ?*anyopaque) u16 {
    return xspi_events.ra8_xspi_attach_handler(instance, coerceArg(@typeInfo(@TypeOf(xspi_events.ra8_xspi_attach_handler)).@"fn".param_types[1].?, func), ctx);
}
pub inline fn ra8_drw_mve_convert_rect_to_rgb565(conv: anytype) u16 {
    return drw_mve.ra8_drw_mve_convert_rect_to_rgb565(coerceArg(@typeInfo(@TypeOf(drw_mve.ra8_drw_mve_convert_rect_to_rgb565)).@"fn".param_types[0].?, conv));
}
pub inline fn ra8_drw_mve_blit_band(blit: anytype) u16 {
    return drw_mve_blit.ra8_drw_mve_blit_band(coerceArg(@typeInfo(@TypeOf(drw_mve_blit.ra8_drw_mve_blit_band)).@"fn".param_types[0].?, blit));
}
pub inline fn ra8_epaper_image_bytes(area: anytype, pf: u8, out_bytes: ?*usize) u16 {
    return epaper_geom.ra8_epaper_image_bytes(coerceArg(@typeInfo(@TypeOf(epaper_geom.ra8_epaper_image_bytes)).@"fn".param_types[0].?, area), pf, out_bytes);
}
pub inline fn ra8_epaper_area_is_aligned(area: anytype, pf: u8) bool {
    return epaper_geom.ra8_epaper_area_is_aligned(coerceArg(@typeInfo(@TypeOf(epaper_geom.ra8_epaper_area_is_aligned)).@"fn".param_types[0].?, area), pf);
}
pub inline fn ra8_epaper_align_area(area: anytype, pf: u8, panel_width: u16) u16 {
    return epaper_geom.ra8_epaper_align_area(coerceArg(@typeInfo(@TypeOf(epaper_geom.ra8_epaper_align_area)).@"fn".param_types[0].?, area), pf, panel_width);
}
pub inline fn ra8_epaper_waveform_cfg_for_lut(lut_version: anytype, out_cfg: anytype) u16 {
    return epaper_geom.ra8_epaper_waveform_cfg_for_lut(coerceArg(@typeInfo(@TypeOf(epaper_geom.ra8_epaper_waveform_cfg_for_lut)).@"fn".param_types[0].?, lut_version), coerceArg(@typeInfo(@TypeOf(epaper_geom.ra8_epaper_waveform_cfg_for_lut)).@"fn".param_types[1].?, out_cfg));
}
pub inline fn ra8_epaper_validate_cfg(cfg: anytype) u16 {
    return epaper_geom.ra8_epaper_validate_cfg(coerceArg(@typeInfo(@TypeOf(epaper_geom.ra8_epaper_validate_cfg)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_epaper_geometry_agrees(info: anytype, cfg: anytype) bool {
    return epaper_geom.ra8_epaper_geometry_agrees(coerceArg(@typeInfo(@TypeOf(epaper_geom.ra8_epaper_geometry_agrees)).@"fn".param_types[0].?, info), coerceArg(@typeInfo(@TypeOf(epaper_geom.ra8_epaper_geometry_agrees)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_eth_gwca_default_recv(state: anytype, out_frame: ?[*]u8, out_capacity: u32, out_len: ?*u32) u16 {
    return eth_gwca_recv.ra8_eth_gwca_default_recv(coerceArg(@typeInfo(@TypeOf(eth_gwca_recv.ra8_eth_gwca_default_recv)).@"fn".param_types[0].?, state), out_frame, out_capacity, out_len);
}
pub inline fn ra8_eth_gwca_rx_frame(chain: anytype, ring_depth: u32, head_idx: ?*u32, out_frame: ?[*]u8, out_capacity: u32, slot_bytes: u32, out_len: ?*u32) u16 {
    return eth_gwca_rx.ra8_eth_gwca_rx_frame(coerceArg(@typeInfo(@TypeOf(eth_gwca_rx.ra8_eth_gwca_rx_frame)).@"fn".param_types[0].?, chain), ring_depth, head_idx, out_frame, out_capacity, slot_bytes, out_len);
}
pub inline fn ra8_eth_gwca_default_send(state: anytype, frame: ?[*]const u8, len: u32) u16 {
    return eth_gwca_send.ra8_eth_gwca_default_send(coerceArg(@typeInfo(@TypeOf(eth_gwca_send.ra8_eth_gwca_default_send)).@"fn".param_types[0].?, state), frame, len);
}
pub inline fn ra8_etha_configure_cbs(p: u8, tc: u8, enable: u8, param: anytype) u16 {
    return etha_cbs.ra8_etha_configure_cbs(p, tc, enable, coerceArg(@typeInfo(@TypeOf(etha_cbs.ra8_etha_configure_cbs)).@"fn".param_types[3].?, param));
}
pub inline fn ra8_etha_get_cbs_state(p: u8, tc: u8, enabled: ?*u8, gate_open: ?*u8, oper_param: anytype) u16 {
    return etha_cbs.ra8_etha_get_cbs_state(p, tc, enabled, gate_open, coerceArg(@typeInfo(@TypeOf(etha_cbs.ra8_etha_get_cbs_state)).@"fn".param_types[4].?, oper_param));
}
pub inline fn ra8_etha_read_stats(p: u8, out: anytype) u16 {
    return etha_cbs.ra8_etha_read_stats(p, coerceArg(@typeInfo(@TypeOf(etha_cbs.ra8_etha_read_stats)).@"fn".param_types[1].?, out));
}
pub inline fn ra8_etha_set_tas_schedule(p: u8, queues: anytype, igs: u8, cycle_ns: u32, start: u64) u16 {
    return etha_tas.ra8_etha_set_tas_schedule(p, coerceArg(@typeInfo(@TypeOf(etha_tas.ra8_etha_set_tas_schedule)).@"fn".param_types[1].?, queues), igs, cycle_ns, start);
}
pub inline fn ra8_etha_read_tas_entry(p: u8, address: u8, out: anytype) u16 {
    return etha_tas.ra8_etha_read_tas_entry(p, address, coerceArg(@typeInfo(@TypeOf(etha_tas.ra8_etha_read_tas_entry)).@"fn".param_types[2].?, out));
}
pub inline fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: anytype) u16 {
    return gpio.ra8_pfs_route_peripheral(pin, psel, coerceArg(@typeInfo(@TypeOf(gpio.ra8_pfs_route_peripheral)).@"fn".param_types[2].?, owner));
}
pub inline fn ra8_gpio_attach_irq(pin: u16, irq_num: u8, cfg: anytype, handler: anytype, ctx: ?*anyopaque) u16 {
    return gpio.ra8_gpio_attach_irq(pin, irq_num, coerceArg(@typeInfo(@TypeOf(gpio.ra8_gpio_attach_irq)).@"fn".param_types[2].?, cfg), coerceArg(@typeInfo(@TypeOf(gpio.ra8_gpio_attach_irq)).@"fn".param_types[3].?, handler), ctx);
}
pub inline fn ra8_lpm_ulpt_wake_prepare(isr_cb: anytype, isr_ctx: ?*anyopaque, priority: u8) u16 {
    return lpm_ulpt.ra8_lpm_ulpt_wake_prepare(coerceArg(@typeInfo(@TypeOf(lpm_ulpt.ra8_lpm_ulpt_wake_prepare)).@"fn".param_types[0].?, isr_cb), isr_ctx, priority);
}
pub inline fn ra8_rtc_set(dt: anytype) u16 {
    return rtc_calendar.ra8_rtc_set(coerceArg(@typeInfo(@TypeOf(rtc_calendar.ra8_rtc_set)).@"fn".param_types[0].?, dt));
}
pub inline fn ra8_rtc_get(out: anytype) u16 {
    return rtc_calendar.ra8_rtc_get(coerceArg(@typeInfo(@TypeOf(rtc_calendar.ra8_rtc_get)).@"fn".param_types[0].?, out));
}
pub inline fn ra8_rtc_set_alarm(alarm: anytype) u16 {
    return rtc_calendar.ra8_rtc_set_alarm(coerceArg(@typeInfo(@TypeOf(rtc_calendar.ra8_rtc_set_alarm)).@"fn".param_types[0].?, alarm));
}
pub inline fn ra8_sci_spi_init(channel: u8, cfg: anytype) u16 {
    return sci_spi.ra8_sci_spi_init(channel, coerceArg(@typeInfo(@TypeOf(sci_spi.ra8_sci_spi_init)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_spi_write(channel: u8, tx: anytype, len: u32, width: u8) u16 {
    return spi_b_xfer.ra8_spi_write(channel, coerceArg(?[*]const u8, tx), len, width);
}
pub inline fn ra8_spi_read(channel: u8, rx: anytype, len: u32, width: u8) u16 {
    return spi_b_xfer.ra8_spi_read(channel, coerceArg(?[*]u8, rx), len, width);
}
pub inline fn ra8_spi_write_read(channel: u8, tx: anytype, rx: anytype, len: u32, width: u8) u16 {
    return spi_b_xfer.ra8_spi_write_read(channel, coerceArg(?[*]const u8, tx), coerceArg(?[*]u8, rx), len, width);
}
pub inline fn ra8_dma_request(req: anytype, out_channel: ?*u8) u16 {
    return hal_abi.ra8_dma_request(coerceArg(?*const anyopaque, req), out_channel);
}
