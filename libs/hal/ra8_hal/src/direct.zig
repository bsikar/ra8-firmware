//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Direct pure-Zig HAL peripheral functions exposed on `ra8_hal` without
//! C-ABI `export fn` / `extern fn` mirrors.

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

pub const adc = @import("direct/adc.zig");
pub const canfd = @import("direct/canfd.zig");
pub const canfd_afl = @import("direct/canfd_afl.zig");
pub const canfd_ctrl = @import("direct/canfd_ctrl.zig");
pub const canfd_events = @import("direct/canfd_events.zig");
pub const canfd_frame = @import("direct/canfd_frame.zig");
pub const canfd_timing = @import("direct/canfd_timing.zig");
pub const cgc = @import("direct/cgc.zig");
pub const dac_b = @import("direct/dac_b.zig");
pub const dmac = @import("direct/dmac.zig");
pub const ether_phy = @import("direct/ether_phy.zig");
pub const exit_stop = @import("direct/exit_stop.zig");
pub const forwarders = @import("direct/forwarders.zig");
pub const fuelgauge = @import("direct/fuelgauge.zig");
pub const glcdc = @import("direct/glcdc.zig");
pub const glcdc_gamma = @import("direct/glcdc_gamma.zig");
pub const glcdc_layer = @import("direct/glcdc_layer.zig");
pub const gpt = @import("direct/gpt.zig");
pub const i2c_clock = @import("direct/i2c_clock.zig");
pub const i2c_status = @import("direct/i2c_status.zig");
pub const i3c_ccc = @import("direct/i3c_ccc.zig");
pub const i3c_ctl = @import("direct/i3c_ctl.zig");
pub const i3c_i2c_control = @import("direct/i3c_i2c_control.zig");
pub const i3c_i2c_mode = @import("direct/i3c_i2c_mode.zig");
pub const i3c_i2c_peripheral = @import("direct/i3c_i2c_peripheral.zig");
pub const i3c_ibi = @import("direct/i3c_ibi.zig");
pub const i3c_life = @import("direct/i3c_life.zig");
pub const icu = @import("direct/icu.zig");
pub const ipc = @import("direct/ipc.zig");
pub const ipc_sem_ring = @import("direct/ipc_sem_ring.zig");
pub const iwdt = @import("direct/iwdt.zig");
pub const lpm = @import("direct/lpm.zig");
pub const lpm_graphics = @import("direct/lpm_graphics.zig");
pub const mipi_csi_config = @import("direct/mipi_csi_config.zig");
pub const mipi_csi_info = @import("direct/mipi_csi_info.zig");
pub const mipi_csi_irq = @import("direct/mipi_csi_irq.zig");
pub const mipi_csi_lifecycle = @import("direct/mipi_csi_lifecycle.zig");
pub const mipi_csi_status = @import("direct/mipi_csi_status.zig");
pub const mipi_dsi_cmd = @import("direct/mipi_dsi_cmd.zig");
pub const mipi_dsi_command = @import("direct/mipi_dsi_command.zig");
pub const mipi_dsi_dispatch = @import("direct/mipi_dsi_dispatch.zig");
pub const mipi_dsi_lanes = @import("direct/mipi_dsi_lanes.zig");
pub const mipi_dsi_lifecycle = @import("direct/mipi_dsi_lifecycle.zig");
pub const mipi_dsi_status = @import("direct/mipi_dsi_status.zig");
pub const mipi_dsi_video = @import("direct/mipi_dsi_video.zig");
pub const mipi_phy = @import("direct/mipi_phy.zig");
pub const mipi_phy_ops = @import("direct/mipi_phy_ops.zig");
pub const mipi_phy_timing = @import("direct/mipi_phy_timing.zig");
pub const mstp_ids = @import("direct/mstp_ids.zig");
pub const pdg = @import("direct/pdg.zig");
pub const poeg = @import("direct/poeg.zig");
pub const pwr = @import("direct/pwr.zig");
pub const reset = @import("direct/reset.zig");
pub const sau = @import("direct/sau.zig");
pub const sci = @import("direct/sci.zig");
pub const sci_cfg = @import("direct/sci_cfg.zig");
pub const sci_ctl = @import("direct/sci_ctl.zig");
pub const sci_dma_isr = @import("direct/sci_dma_isr.zig");
pub const sci_lin = @import("direct/sci_lin.zig");
pub const sdhi = @import("direct/sdhi.zig");
pub const spi_b_clock = @import("direct/spi_b_clock.zig");
pub const spi_b_dma = @import("direct/spi_b_dma.zig");
pub const spi_b_events = @import("direct/spi_b_events.zig");
pub const spi_b_setup = @import("direct/spi_b_setup.zig");
pub const spi_b_target = @import("direct/spi_b_target.zig");
pub const usb_hcdc = @import("direct/usb_hcdc.zig");
pub const wdt_ctrl = @import("direct/wdt_ctrl.zig");
pub const wdt_ofs = @import("direct/wdt_ofs.zig");
pub const wdt_subs = @import("direct/wdt_subs.zig");
pub const wdt_timing = @import("direct/wdt_timing.zig");
pub const xspi_cmd = @import("direct/xspi_cmd.zig");
pub const xspi_events = @import("direct/xspi_events.zig");
pub const xspi_init = @import("direct/xspi_init.zig");
pub const xspi_reset = @import("direct/xspi_reset.zig");
pub const xspi_xip = @import("direct/xspi_xip.zig");

pub inline fn ra8_canfd_set_tdc(channel: u8, cfg: anytype) u16 {
    return canfd.ra8_canfd_set_tdc(channel, coerceArg(@typeInfo(@TypeOf(canfd.ra8_canfd_set_tdc)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_canfd_set_accept_filter(channel: u8, rules: anytype, count: u8) u16 {
    return canfd_afl.ra8_canfd_set_accept_filter(channel, coerceArg(@typeInfo(@TypeOf(canfd_afl.ra8_canfd_set_accept_filter)).@"fn".param_types[1].?, rules), count);
}
pub const ra8_canfd_get_status = canfd_events.ra8_canfd_get_status;
pub const ra8_canfd_clear_status = canfd_events.ra8_canfd_clear_status;
pub inline fn ra8_canfd_attach_handler(func: anytype, ctx: ?*anyopaque) u16 {
    return canfd_events.ra8_canfd_attach_handler(coerceArg(@typeInfo(@TypeOf(canfd_events.ra8_canfd_attach_handler)).@"fn".param_types[0].?, func), ctx);
}
pub const ra8_canfd_dispatch = canfd_events.ra8_canfd_dispatch;
pub inline fn ra8_glcdc_set_gamma(channel: u8, gain: anytype, threshold: anytype, count: u8) u16 {
    return glcdc_gamma.ra8_glcdc_set_gamma(channel, coerceArg(@typeInfo(@TypeOf(glcdc_gamma.ra8_glcdc_set_gamma)).@"fn".param_types[1].?, gain), coerceArg(@typeInfo(@TypeOf(glcdc_gamma.ra8_glcdc_set_gamma)).@"fn".param_types[2].?, threshold), count);
}
pub const ra8_glcdc_gamma_enable = glcdc_gamma.ra8_glcdc_gamma_enable;
pub const ra8_i2c_set_clock = i2c_clock.ra8_i2c_set_clock;
pub const ra8_i2c_get_errors = i2c_status.ra8_i2c_get_errors;
pub const ra8_i2c_clear_errors = i2c_status.ra8_i2c_clear_errors;
pub inline fn ra8_i3c_dynamic_address_assign(targets: anytype, count: u8) u16 {
    return i3c_ccc.ra8_i3c_dynamic_address_assign(coerceArg(@typeInfo(@TypeOf(i3c_ccc.ra8_i3c_dynamic_address_assign)).@"fn".param_types[0].?, targets), count);
}
pub const ra8_i3c_set_dynamic_address = i3c_ccc.ra8_i3c_set_dynamic_address;
pub const ra8_i3c_reset_dynamic_addresses = i3c_ccc.ra8_i3c_reset_dynamic_addresses;
pub const ra8_i3c_send_ccc = i3c_ccc.ra8_i3c_send_ccc;
pub const ra8_i3c_recv_ccc = i3c_ccc.ra8_i3c_recv_ccc;
pub const ra8_i3c_set_address = i3c_ctl.ra8_i3c_set_address;
pub const ra8_i3c_bus_enable = i3c_ctl.ra8_i3c_bus_enable;
pub const ra8_i3c_get_status = i3c_ctl.ra8_i3c_get_status;
pub const ra8_i3c_clear_status = i3c_ctl.ra8_i3c_clear_status;
pub const ra8_i3c_enter_stop = i3c_ctl.ra8_i3c_enter_stop;
pub const ra8_i3c_i2c_get_errors = i3c_i2c_control.ra8_i3c_i2c_get_errors;
pub const ra8_i3c_i2c_clear_errors = i3c_i2c_control.ra8_i3c_i2c_clear_errors;
pub const ra8_i3c_i2c_scan = i3c_i2c_control.ra8_i3c_i2c_scan;
pub const ra8_i3c_i2c_abort = i3c_i2c_control.ra8_i3c_i2c_abort;
pub inline fn ra8_i3c_i2c_attach_handler(channel: u8, cb: anytype, ctx: ?*anyopaque) u16 {
    return i3c_i2c_control.ra8_i3c_i2c_attach_handler(channel, coerceArg(@typeInfo(@TypeOf(i3c_i2c_control.ra8_i3c_i2c_attach_handler)).@"fn".param_types[1].?, cb), ctx);
}
pub const ra8_i3c_i2c_dispatch_eri = i3c_i2c_control.ra8_i3c_i2c_dispatch_eri;
pub inline fn ra8_i3c_i2c_peripheral_open(channel: u8, cfg: anytype) u16 {
    return i3c_i2c_peripheral.ra8_i3c_i2c_peripheral_open(channel, coerceArg(@typeInfo(@TypeOf(i3c_i2c_peripheral.ra8_i3c_i2c_peripheral_open)).@"fn".param_types[1].?, cfg));
}
pub const ra8_i3c_i2c_peripheral_close = i3c_i2c_peripheral.ra8_i3c_i2c_peripheral_close;
pub const ra8_i3c_i2c_peripheral_send = i3c_i2c_peripheral.ra8_i3c_i2c_peripheral_send;
pub const ra8_i3c_i2c_peripheral_receive = i3c_i2c_peripheral.ra8_i3c_i2c_peripheral_receive;
pub const ra8_i3c_i2c_peripheral_status = i3c_i2c_peripheral.ra8_i3c_i2c_peripheral_status;
pub const ra8_i3c_set_hdr_mode = i3c_ibi.ra8_i3c_set_hdr_mode;
pub const ra8_i3c_ibi_enable = i3c_ibi.ra8_i3c_ibi_enable;
pub const ra8_i3c_target_open = i3c_ibi.ra8_i3c_target_open;
pub inline fn ra8_i3c_ibi_read(out_ibi: anytype) u16 {
    return i3c_ibi.ra8_i3c_ibi_read(coerceArg(@typeInfo(@TypeOf(i3c_ibi.ra8_i3c_ibi_read)).@"fn".param_types[0].?, out_ibi));
}
pub const ra8_ipc_sem_try_take = ipc_sem_ring.ra8_ipc_sem_try_take;
pub const ra8_ipc_sem_take_timeout = ipc_sem_ring.ra8_ipc_sem_take_timeout;
pub const ra8_ipc_sem_release = ipc_sem_ring.ra8_ipc_sem_release;
pub const ra8_ipc_sem_is_locked = ipc_sem_ring.ra8_ipc_sem_is_locked;
pub const ra8_ipc_nmi_send = ipc_sem_ring.ra8_ipc_nmi_send;
pub const ra8_ipc_nmi_clear = ipc_sem_ring.ra8_ipc_nmi_clear;
pub const ra8_ipc_nmi_get_status = ipc_sem_ring.ra8_ipc_nmi_get_status;
pub inline fn ra8_ipc_attach_nmi_handler(func: anytype, ctx: ?*anyopaque) u16 {
    return ipc_sem_ring.ra8_ipc_attach_nmi_handler(coerceArg(@typeInfo(@TypeOf(ipc_sem_ring.ra8_ipc_attach_nmi_handler)).@"fn".param_types[0].?, func), ctx);
}
pub const ra8_ipc_dispatch_nmi = ipc_sem_ring.ra8_ipc_dispatch_nmi;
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
pub const ra8_lpm_graphics_power_on = lpm_graphics.ra8_lpm_graphics_power_on;
pub const ra8_mipi_csi_set_data_type_filter = mipi_csi_config.ra8_mipi_csi_set_data_type_filter;
pub const ra8_mipi_csi_set_ecc_mode = mipi_csi_config.ra8_mipi_csi_set_ecc_mode;
pub const ra8_mipi_csi_set_frame_error_mode = mipi_csi_config.ra8_mipi_csi_set_frame_error_mode;
pub const ra8_mipi_csi_set_epd = mipi_csi_config.ra8_mipi_csi_set_epd;
pub const ra8_mipi_csi_set_lrte = mipi_csi_config.ra8_mipi_csi_set_lrte;
pub const ra8_mipi_csi_get_status = mipi_csi_info.ra8_mipi_csi_get_status;
pub const ra8_mipi_csi_clear_status = mipi_csi_info.ra8_mipi_csi_clear_status;
pub const ra8_mipi_csi_set_rx_irq_enable = mipi_csi_info.ra8_mipi_csi_set_rx_irq_enable;
pub const ra8_mipi_csi_get_module_irq_status = mipi_csi_info.ra8_mipi_csi_get_module_irq_status;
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
pub const ra8_mipi_csi_dispatch = mipi_csi_irq.ra8_mipi_csi_dispatch;
pub const ra8_mipi_csi_dispatch_dl = mipi_csi_irq.ra8_mipi_csi_dispatch_dl;
pub const ra8_mipi_csi_dispatch_vc = mipi_csi_irq.ra8_mipi_csi_dispatch_vc;
pub const ra8_mipi_csi_dispatch_pm = mipi_csi_irq.ra8_mipi_csi_dispatch_pm;
pub const ra8_mipi_csi_dispatch_short_packet = mipi_csi_irq.ra8_mipi_csi_dispatch_short_packet;
pub const ra8_mipi_csi_detach_all_handlers = mipi_csi_irq.ra8_mipi_csi_detach_all_handlers;
pub const ra8_mipi_csi_set_virtual_channels = mipi_csi_irq.ra8_mipi_csi_set_virtual_channels;
pub const ra8_mipi_csi_set_data_format = mipi_csi_irq.ra8_mipi_csi_set_data_format;
pub const ra8_mipi_csi_dl_get_status = mipi_csi_status.ra8_mipi_csi_dl_get_status;
pub const ra8_mipi_csi_dl_clear_status = mipi_csi_status.ra8_mipi_csi_dl_clear_status;
pub const ra8_mipi_csi_dl_set_irq_enable = mipi_csi_status.ra8_mipi_csi_dl_set_irq_enable;
pub const ra8_mipi_csi_vc_get_status = mipi_csi_status.ra8_mipi_csi_vc_get_status;
pub const ra8_mipi_csi_vc_clear_status = mipi_csi_status.ra8_mipi_csi_vc_clear_status;
pub const ra8_mipi_csi_vc_set_irq_enable = mipi_csi_status.ra8_mipi_csi_vc_set_irq_enable;
pub const ra8_mipi_csi_pm_get_status = mipi_csi_status.ra8_mipi_csi_pm_get_status;
pub const ra8_mipi_csi_pm_clear_status = mipi_csi_status.ra8_mipi_csi_pm_clear_status;
pub const ra8_mipi_csi_pm_set_irq_enable = mipi_csi_status.ra8_mipi_csi_pm_set_irq_enable;
pub const ra8_mipi_csi_short_packet_configure = mipi_csi_status.ra8_mipi_csi_short_packet_configure;
pub const ra8_mipi_csi_short_packet_set_irq_enable = mipi_csi_status.ra8_mipi_csi_short_packet_set_irq_enable;
pub const ra8_mipi_csi_short_packet_get_status = mipi_csi_status.ra8_mipi_csi_short_packet_get_status;
pub const ra8_mipi_csi_short_packet_clear_status = mipi_csi_status.ra8_mipi_csi_short_packet_clear_status;
pub inline fn ra8_mipi_csi_read_short_packet(out: anytype) u16 {
    return mipi_csi_status.ra8_mipi_csi_read_short_packet(coerceArg(@typeInfo(@TypeOf(mipi_csi_status.ra8_mipi_csi_read_short_packet)).@"fn".param_types[0].?, out));
}
pub const ra8_mipi_csi_short_packet_clear_fifo = mipi_csi_status.ra8_mipi_csi_short_packet_clear_fifo;
pub const ra8_mipi_csi_short_packet_re_enable_store = mipi_csi_status.ra8_mipi_csi_short_packet_re_enable_store;
pub const ra8_mipi_csi_enter_stop = mipi_csi_status.ra8_mipi_csi_enter_stop;
pub const ra8_mipi_csi_exit_stop = mipi_csi_status.ra8_mipi_csi_exit_stop;
pub inline fn ra8_mipi_dsi_send_command(c: anytype) u16 {
    return mipi_dsi_cmd.ra8_mipi_dsi_send_command(coerceArg(@typeInfo(@TypeOf(mipi_dsi_cmd.ra8_mipi_dsi_send_command)).@"fn".param_types[0].?, c));
}
pub const ra8_mipi_dsi_send_short_packet = mipi_dsi_cmd.ra8_mipi_dsi_send_short_packet;
pub const ra8_mipi_dsi_send_long_packet = mipi_dsi_cmd.ra8_mipi_dsi_send_long_packet;
pub const ra8_mipi_dsi_read_packet = mipi_dsi_cmd.ra8_mipi_dsi_read_packet;
pub inline fn ra8_mipi_dsi_send_command_short(dt: u8, params: anytype) u16 {
    return mipi_dsi_command.ra8_mipi_dsi_send_command_short(dt, coerceArg(@typeInfo(@TypeOf(mipi_dsi_command.ra8_mipi_dsi_send_command_short)).@"fn".param_types[1].?, params));
}
pub const ra8_mipi_dsi_send_command_long = mipi_dsi_command.ra8_mipi_dsi_send_command_long;
pub const ra8_mipi_dsi_send_command_payload = mipi_dsi_command.ra8_mipi_dsi_send_command_payload;
pub const ra8_mipi_dsi_enter_ulps = mipi_dsi_command.ra8_mipi_dsi_enter_ulps;
pub const ra8_mipi_dsi_exit_ulps = mipi_dsi_command.ra8_mipi_dsi_exit_ulps;
pub inline fn ra8_mipi_dsi_get_link_status(out: anytype) u16 {
    return mipi_dsi_command.ra8_mipi_dsi_get_link_status(coerceArg(@typeInfo(@TypeOf(mipi_dsi_command.ra8_mipi_dsi_get_link_status)).@"fn".param_types[0].?, out));
}
pub const ra8_mipi_dsi_attach_handler = mipi_dsi_dispatch.ra8_mipi_dsi_attach_handler;
pub const ra8_mipi_dsi_dispatch_seq0 = mipi_dsi_dispatch.ra8_mipi_dsi_dispatch_seq0;
pub const ra8_mipi_dsi_dispatch_seq1 = mipi_dsi_dispatch.ra8_mipi_dsi_dispatch_seq1;
pub const ra8_mipi_dsi_dispatch_video = mipi_dsi_dispatch.ra8_mipi_dsi_dispatch_video;
pub const ra8_mipi_dsi_dispatch_receive = mipi_dsi_dispatch.ra8_mipi_dsi_dispatch_receive;
pub const ra8_mipi_dsi_dispatch_fatal = mipi_dsi_dispatch.ra8_mipi_dsi_dispatch_fatal;
pub const ra8_mipi_dsi_dispatch_phy = mipi_dsi_dispatch.ra8_mipi_dsi_dispatch_phy;
pub const ra8_mipi_dsi_dispatch = mipi_dsi_dispatch.ra8_mipi_dsi_dispatch;
pub const ra8_mipi_dsi_get_status = mipi_dsi_status.ra8_mipi_dsi_get_status;
pub inline fn ra8_mipi_dsi_link_status_get(out_status: anytype) u16 {
    return mipi_dsi_status.ra8_mipi_dsi_link_status_get(coerceArg(@typeInfo(@TypeOf(mipi_dsi_status.ra8_mipi_dsi_link_status_get)).@"fn".param_types[0].?, out_status));
}
pub const ra8_mipi_dsi_clear_status = mipi_dsi_status.ra8_mipi_dsi_clear_status;
pub inline fn ra8_mipi_dsi_ack_error_get(out_err: anytype) u16 {
    return mipi_dsi_status.ra8_mipi_dsi_ack_error_get(coerceArg(@typeInfo(@TypeOf(mipi_dsi_status.ra8_mipi_dsi_ack_error_get)).@"fn".param_types[0].?, out_err));
}
pub inline fn ra8_mipi_dsi_rx_result_get(slot: u8, out_result: anytype) u16 {
    return mipi_dsi_status.ra8_mipi_dsi_rx_result_get(slot, coerceArg(@typeInfo(@TypeOf(mipi_dsi_status.ra8_mipi_dsi_rx_result_get)).@"fn".param_types[1].?, out_result));
}
pub const ra8_mipi_dsi_rx_payload_read = mipi_dsi_status.ra8_mipi_dsi_rx_payload_read;
pub const ra8_mipi_dsi_te_event_pending = mipi_dsi_status.ra8_mipi_dsi_te_event_pending;
pub const ra8_mipi_dsi_te_event_clear = mipi_dsi_status.ra8_mipi_dsi_te_event_clear;
pub const ra8_mipi_dsi_irq_enable = mipi_dsi_status.ra8_mipi_dsi_irq_enable;
pub inline fn ra8_mipi_dsi_video_configure(vcfg: anytype) u16 {
    return mipi_dsi_video.ra8_mipi_dsi_video_configure(coerceArg(@typeInfo(@TypeOf(mipi_dsi_video.ra8_mipi_dsi_video_configure)).@"fn".param_types[0].?, vcfg));
}
pub inline fn ra8_mipi_dsi_video_start(vcfg: anytype) u16 {
    return mipi_dsi_video.ra8_mipi_dsi_video_start(coerceArg(@typeInfo(@TypeOf(mipi_dsi_video.ra8_mipi_dsi_video_start)).@"fn".param_types[0].?, vcfg));
}
pub const ra8_mipi_dsi_video_stop = mipi_dsi_video.ra8_mipi_dsi_video_stop;
pub inline fn ra8_mipi_dsi_set_video_timing(timing: anytype) u16 {
    return mipi_dsi_video.ra8_mipi_dsi_set_video_timing(coerceArg(@typeInfo(@TypeOf(mipi_dsi_video.ra8_mipi_dsi_set_video_timing)).@"fn".param_types[0].?, timing));
}
pub const ra8_mipi_phy_compute_pll_freq = mipi_phy_ops.ra8_mipi_phy_compute_pll_freq;
pub const ra8_mipi_phy_compute_lane_rate_mbps = mipi_phy_ops.ra8_mipi_phy_compute_lane_rate_mbps;
pub const ra8_mipi_phy_lookup_timing = mipi_phy_ops.ra8_mipi_phy_lookup_timing;
pub inline fn ra8_mipi_phy_get_status_decoded(out: anytype) u16 {
    return mipi_phy_ops.ra8_mipi_phy_get_status_decoded(coerceArg(@typeInfo(@TypeOf(mipi_phy_ops.ra8_mipi_phy_get_status_decoded)).@"fn".param_types[0].?, out));
}
pub const ra8_mipi_phy_get_state = mipi_phy_ops.ra8_mipi_phy_get_state;
pub const ra8_mipi_phy_get_active_mode = mipi_phy_ops.ra8_mipi_phy_get_active_mode;
pub const ra8_mipi_phy_set_dual_mode = mipi_phy_ops.ra8_mipi_phy_set_dual_mode;
pub const ra8_mipi_phy_get_dual_mode = mipi_phy_ops.ra8_mipi_phy_get_dual_mode;
pub const ra8_mipi_phy_dual_mode_can_acquire = mipi_phy_ops.ra8_mipi_phy_dual_mode_can_acquire;
pub const ra8_mipi_phy_set_pclka_freq_hz = mipi_phy_ops.ra8_mipi_phy_set_pclka_freq_hz;
pub inline fn ra8_mipi_phy_select_timing(mode: u8, pclka_mhz: u8, rate_mbps: u16, out_timing: anytype) u16 {
    return mipi_phy_timing.ra8_mipi_phy_select_timing(mode, pclka_mhz, rate_mbps, coerceArg(@typeInfo(@TypeOf(mipi_phy_timing.ra8_mipi_phy_select_timing)).@"fn".param_types[3].?, out_timing));
}
pub const ra8_mstp_id_reg = mstp_ids.ra8_mstp_id_reg;
pub const ra8_mstp_id_bit = mstp_ids.ra8_mstp_id_bit;
pub const ra8_sci_baud_calculate = sci_cfg.ra8_sci_baud_calculate;
pub inline fn ra8_spi_write_dma(channel: u8, data: ?[*]const u8, len: u16, on_complete: anytype, ctx: ?*anyopaque, out_dma_channel: ?*u8) u16 {
    return spi_b_dma.ra8_spi_write_dma(channel, data, len, coerceArg(@typeInfo(@TypeOf(spi_b_dma.ra8_spi_write_dma)).@"fn".param_types[3].?, on_complete), ctx, out_dma_channel);
}
pub inline fn ra8_spi_read_dma(channel: u8, out_buf: ?[*]u8, len: u16, on_complete: anytype, ctx: ?*anyopaque, out_dma_channel: ?*u8) u16 {
    return spi_b_dma.ra8_spi_read_dma(channel, out_buf, len, coerceArg(@typeInfo(@TypeOf(spi_b_dma.ra8_spi_read_dma)).@"fn".param_types[3].?, on_complete), ctx, out_dma_channel);
}
pub inline fn ra8_spi_attach_transfer_handler(channel: u8, cb: anytype, ctx: ?*anyopaque) u16 {
    return spi_b_events.ra8_spi_attach_transfer_handler(channel, coerceArg(@typeInfo(@TypeOf(spi_b_events.ra8_spi_attach_transfer_handler)).@"fn".param_types[1].?, cb), ctx);
}
pub const ra8_spi_enter_stop = spi_b_events.ra8_spi_enter_stop;
pub const ra8_spi_exit_stop = spi_b_events.ra8_spi_exit_stop;
pub const ra8_spi_dispatch_spti = spi_b_events.ra8_spi_dispatch_spti;
pub const ra8_spi_dispatch_spri = spi_b_events.ra8_spi_dispatch_spri;
pub const ra8_spi_dispatch_spei = spi_b_events.ra8_spi_dispatch_spei;
pub inline fn ra8_spi_b_target_init(channel: u8, cfg: anytype) u16 {
    return spi_b_target.ra8_spi_b_target_init(channel, coerceArg(@typeInfo(@TypeOf(spi_b_target.ra8_spi_b_target_init)).@"fn".param_types[1].?, cfg));
}
pub const ra8_spi_b_target_xfer = spi_b_target.ra8_spi_b_target_xfer;
pub const ra8_usb_hcdc_init = usb_hcdc.ra8_usb_hcdc_init;
pub const ra8_usb_hcdc_close = usb_hcdc.ra8_usb_hcdc_close;
pub inline fn ra8_usb_hcdc_attach_callback(on_attach: anytype, ctx: ?*anyopaque) u16 {
    return usb_hcdc.ra8_usb_hcdc_attach_callback(coerceArg(@typeInfo(@TypeOf(usb_hcdc.ra8_usb_hcdc_attach_callback)).@"fn".param_types[0].?, on_attach), ctx);
}
pub const ra8_usb_hcdc_send = usb_hcdc.ra8_usb_hcdc_send;
pub const ra8_usb_hcdc_recv = usb_hcdc.ra8_usb_hcdc_recv;
pub const ra8_usb_hcdc_set_line_coding = usb_hcdc.ra8_usb_hcdc_set_line_coding;
pub const ra8_usb_hcdc_step = usb_hcdc.ra8_usb_hcdc_step;
pub inline fn ra8_wdt_ofs_reader_set(hook: anytype) u16 {
    return wdt_ofs.ra8_wdt_ofs_reader_set(coerceArg(@typeInfo(@TypeOf(wdt_ofs.ra8_wdt_ofs_reader_set)).@"fn".param_types[0].?, hook));
}
pub inline fn ra8_wdt_ofs_get(which: u8, out: anytype) u16 {
    return wdt_ofs.ra8_wdt_ofs_get(which, coerceArg(@typeInfo(@TypeOf(wdt_ofs.ra8_wdt_ofs_get)).@"fn".param_types[1].?, out));
}
pub const ra8_wdt_timeout_cycles_get = wdt_timing.ra8_wdt_timeout_cycles_get;
pub const ra8_wdt_pclkb_divisor = wdt_timing.ra8_wdt_pclkb_divisor;
pub const ra8_wdt_total_pclkb_cycles = wdt_timing.ra8_wdt_total_pclkb_cycles;
pub inline fn ra8_wdt_attach_handler(func: anytype, ctx: ?*anyopaque) u16 {
    return wdt_subs.ra8_wdt_attach_handler(coerceArg(@typeInfo(@TypeOf(wdt_subs.ra8_wdt_attach_handler)).@"fn".param_types[0].?, func), ctx);
}
pub inline fn ra8_wdt_subscribe(func: anytype, ctx: ?*anyopaque, out_slot: ?*u8) u16 {
    return wdt_subs.ra8_wdt_subscribe(coerceArg(@typeInfo(@TypeOf(wdt_subs.ra8_wdt_subscribe)).@"fn".param_types[0].?, func), ctx, out_slot);
}
pub const ra8_wdt_unsubscribe = wdt_subs.ra8_wdt_unsubscribe;
pub const ra8_wdt_subscriber_count = wdt_subs.ra8_wdt_subscriber_count;
pub const ra8_wdt_dispatch = wdt_subs.ra8_wdt_dispatch;
pub const ra8_wdt_deinit = wdt_subs.ra8_wdt_deinit;
pub const ra8_wdt_install_nmi = wdt_subs.ra8_wdt_install_nmi;
pub const ra8_wdt_uninstall_nmi = wdt_subs.ra8_wdt_uninstall_nmi;
pub const ra8_wdt_enter_stop = wdt_subs.ra8_wdt_enter_stop;
pub const ra8_wdt_exit_stop = wdt_subs.ra8_wdt_exit_stop;
pub const ra8_xspi_xip_enter = xspi_xip.ra8_xspi_xip_enter;
pub const ra8_xspi_xip_exit = xspi_xip.ra8_xspi_xip_exit;
pub const ra8_xspi_set_xip_mode = xspi_xip.ra8_xspi_set_xip_mode;
pub const ra8_xspi_set_dtr_mode = xspi_xip.ra8_xspi_set_dtr_mode;
pub const ra8_xspi_calibrate_dqs = xspi_xip.ra8_xspi_calibrate_dqs;
pub const ra8_canfd_set_test_mode = canfd_ctrl.ra8_canfd_set_test_mode;
pub const ra8_canfd_set_iso_mode = canfd_ctrl.ra8_canfd_set_iso_mode;
pub const ra8_canfd_enter_stop = canfd_ctrl.ra8_canfd_enter_stop;
pub const ra8_canfd_exit_stop = canfd_ctrl.ra8_canfd_exit_stop;
pub inline fn ra8_canfd_transmit(channel: u8, f: anytype) u16 {
    return canfd_frame.ra8_canfd_transmit(channel, coerceArg(@typeInfo(@TypeOf(canfd_frame.ra8_canfd_transmit)).@"fn".param_types[1].?, f));
}
pub inline fn ra8_canfd_receive(channel: u8, out: anytype) u16 {
    return canfd_frame.ra8_canfd_receive(channel, coerceArg(@typeInfo(@TypeOf(canfd_frame.ra8_canfd_receive)).@"fn".param_types[1].?, out));
}
pub const ra8_canfd_get_error_state = canfd_frame.ra8_canfd_get_error_state;
pub const ra8_canfd_set_bitrate = canfd_timing.ra8_canfd_set_bitrate;
pub const ra8_canfd_set_brs = canfd_timing.ra8_canfd_set_brs;
pub const ra8_adc_exit_stop = exit_stop.ra8_adc_exit_stop;
pub const ra8_ceu_exit_stop = exit_stop.ra8_ceu_exit_stop;
pub const ra8_eth_exit_stop = exit_stop.ra8_eth_exit_stop;
pub const ra8_eth_gwca_exit_stop = exit_stop.ra8_eth_gwca_exit_stop;
pub const ra8_glcdc_exit_stop = exit_stop.ra8_glcdc_exit_stop;
pub const ra8_i3c_exit_stop = exit_stop.ra8_i3c_exit_stop;
pub const ra8_ceu_capture_stop = forwarders.ra8_ceu_capture_stop;
pub const ra8_flash_open = forwarders.ra8_flash_open;
pub const ra8_flash_close = forwarders.ra8_flash_close;
pub const ra8_i3c_ibi_drain = forwarders.ra8_i3c_ibi_drain;
pub const ra8_mipi_phy_enter_stop = forwarders.ra8_mipi_phy_enter_stop;
pub const ra8_mipi_phy_exit_stop = forwarders.ra8_mipi_phy_exit_stop;
pub const ra8_ssie_set_fifo_threshold = forwarders.ra8_ssie_set_fifo_threshold;
pub const ra8_gpio_release = forwarders.ra8_gpio_release;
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
pub const ra8_glcdc_set_blend = glcdc_layer.ra8_glcdc_set_blend;
pub const ra8_glcdc_set_background_color = glcdc_layer.ra8_glcdc_set_background_color;
pub const ra8_glcdc_layer1_show = glcdc_layer.ra8_glcdc_layer1_show;
pub const ra8_glcdc_layer2_chroma_key_enable = glcdc_layer.ra8_glcdc_layer2_chroma_key_enable;
pub const ra8_glcdc_layer2_show = glcdc_layer.ra8_glcdc_layer2_show;
pub const ra8_glcdc_set_clut_double_buffered = glcdc_layer.ra8_glcdc_set_clut_double_buffered;
pub const ra8_i3c_set_clock = i3c_i2c_mode.ra8_i3c_set_clock;
pub const ra8_i3c_scan = i3c_i2c_mode.ra8_i3c_scan;
pub const ra8_i3c_get_errors = i3c_i2c_mode.ra8_i3c_get_errors;
pub const ra8_i3c_clear_errors = i3c_i2c_mode.ra8_i3c_clear_errors;
pub const ra8_i3c_abort = i3c_i2c_mode.ra8_i3c_abort;
pub inline fn ra8_i3c_peripheral_open(channel: u8, cfg: anytype) u16 {
    return i3c_i2c_mode.ra8_i3c_peripheral_open(channel, coerceArg(@typeInfo(@TypeOf(i3c_i2c_mode.ra8_i3c_peripheral_open)).@"fn".param_types[1].?, cfg));
}
pub const ra8_i3c_peripheral_close = i3c_i2c_mode.ra8_i3c_peripheral_close;
pub const ra8_i3c_peripheral_send = i3c_i2c_mode.ra8_i3c_peripheral_send;
pub const ra8_i3c_peripheral_receive = i3c_i2c_mode.ra8_i3c_peripheral_receive;
pub const ra8_i3c_peripheral_status = i3c_i2c_mode.ra8_i3c_peripheral_status;
pub const ra8_icu_init = icu.ra8_icu_init;
pub inline fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: anytype) u16 {
    return icu.ra8_icu_configure_irq_pin(irq_num, coerceArg(@typeInfo(@TypeOf(icu.ra8_icu_configure_irq_pin)).@"fn".param_types[1].?, cfg));
}
pub const ra8_icu_read_irqcr = icu.ra8_icu_read_irqcr;
pub const ra8_icu_nmi_enable = icu.ra8_icu_nmi_enable;
pub const ra8_icu_nmi_disable = icu.ra8_icu_nmi_disable;
pub const ra8_icu_nmi_clear = icu.ra8_icu_nmi_clear;
pub const ra8_icu_nmi_status = icu.ra8_icu_nmi_status;
pub inline fn ra8_lpm_init(cfg: anytype) u16 {
    return lpm.ra8_lpm_init(coerceArg(@typeInfo(@TypeOf(lpm.ra8_lpm_init)).@"fn".param_types[0].?, cfg));
}
pub const ra8_lpm_deinit = lpm.ra8_lpm_deinit;
pub const ra8_lpm_prcr_unlock = lpm.ra8_lpm_prcr_unlock;
pub const ra8_lpm_prcr_relock = lpm.ra8_lpm_prcr_relock;
pub const ra8_lpm_set_wakeup_sources = lpm.ra8_lpm_set_wakeup_sources;
pub const ra8_lpm_arm_wupen0_bits = lpm.ra8_lpm_arm_wupen0_bits;
pub const ra8_lpm_clear_wupen0_bits = lpm.ra8_lpm_clear_wupen0_bits;
pub const ra8_lpm_arm_wupen1_bits = lpm.ra8_lpm_arm_wupen1_bits;
pub const ra8_lpm_clear_wupen1_bits = lpm.ra8_lpm_clear_wupen1_bits;
pub const ra8_lpm_arm_dpsier = lpm.ra8_lpm_arm_dpsier;
pub const ra8_lpm_clear_dpsifr = lpm.ra8_lpm_clear_dpsifr;
pub const ra8_lpm_set_dpsiegr = lpm.ra8_lpm_set_dpsiegr;
pub const ra8_lpm_snooze_set_request_sources = lpm.ra8_lpm_snooze_set_request_sources;
pub const ra8_lpm_snooze_set_end_sources = lpm.ra8_lpm_snooze_set_end_sources;
pub inline fn ra8_lpm_set_ram_retention(cfg: anytype) u16 {
    return lpm.ra8_lpm_set_ram_retention(coerceArg(@typeInfo(@TypeOf(lpm.ra8_lpm_set_ram_retention)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_lpm_set_ldo_standby(cfg: anytype) u16 {
    return lpm.ra8_lpm_set_ldo_standby(coerceArg(@typeInfo(@TypeOf(lpm.ra8_lpm_set_ldo_standby)).@"fn".param_types[0].?, cfg));
}
pub const ra8_lpm_set_clock_stop = lpm.ra8_lpm_set_clock_stop;
pub const ra8_lpm_get_clock_stop = lpm.ra8_lpm_get_clock_stop;
pub const ra8_lpm_get_opccr = lpm.ra8_lpm_get_opccr;
pub const ra8_lpm_wait_for_opccr = lpm.ra8_lpm_wait_for_opccr;
pub const ra8_lpm_enter_sleep = lpm.ra8_lpm_enter_sleep;
pub const ra8_lpm_enter_deep_standby = lpm.ra8_lpm_enter_deep_standby;
pub const ra8_lpm_get_status = lpm.ra8_lpm_get_status;
pub const ra8_lpm_get_exit_cause = lpm.ra8_lpm_get_exit_cause;
pub inline fn ra8_lpm_get_dpsi_state(enables: anytype, flags: anytype, edges: anytype) u16 {
    return lpm.ra8_lpm_get_dpsi_state(coerceArg(@typeInfo(@TypeOf(lpm.ra8_lpm_get_dpsi_state)).@"fn".param_types[0].?, enables), coerceArg(@typeInfo(@TypeOf(lpm.ra8_lpm_get_dpsi_state)).@"fn".param_types[1].?, flags), coerceArg(@typeInfo(@TypeOf(lpm.ra8_lpm_get_dpsi_state)).@"fn".param_types[2].?, edges));
}
pub inline fn ra8_mipi_csi_init(cfg: anytype) u16 {
    return mipi_csi_lifecycle.ra8_mipi_csi_init(coerceArg(@typeInfo(@TypeOf(mipi_csi_lifecycle.ra8_mipi_csi_init)).@"fn".param_types[0].?, cfg));
}
pub const ra8_mipi_csi_deinit = mipi_csi_lifecycle.ra8_mipi_csi_deinit;
pub const ra8_mipi_csi_reset = mipi_csi_lifecycle.ra8_mipi_csi_reset;
pub const ra8_mipi_csi_start_receive = mipi_csi_lifecycle.ra8_mipi_csi_start_receive;
pub const ra8_mipi_csi_stop_receive = mipi_csi_lifecycle.ra8_mipi_csi_stop_receive;
pub const ra8_pwr_init = pwr.ra8_pwr_init;
pub const ra8_pwr_module_request = pwr.ra8_pwr_module_request;
pub const ra8_pwr_module_release = pwr.ra8_pwr_module_release;
pub const ra8_pwr_set_wake_source = pwr.ra8_pwr_set_wake_source;
pub const ra8_pwr_clear_wake_source = pwr.ra8_pwr_clear_wake_source;
pub const ra8_pwr_wake_source_is_enabled = pwr.ra8_pwr_wake_source_is_enabled;
pub const ra8_pwr_enter_sleep = pwr.ra8_pwr_enter_sleep;
pub const ra8_pwr_enter_software_standby = pwr.ra8_pwr_enter_software_standby;
pub const ra8_pwr_get_clock_hz = pwr.ra8_pwr_get_clock_hz;
pub inline fn ra8_sau_configure(cfg: anytype) u16 {
    return sau.ra8_sau_configure(coerceArg(@typeInfo(@TypeOf(sau.ra8_sau_configure)).@"fn".param_types[0].?, cfg));
}
pub inline fn ra8_sau_set_region(region: u8, region_cfg: anytype) u16 {
    return sau.ra8_sau_set_region(region, coerceArg(@typeInfo(@TypeOf(sau.ra8_sau_set_region)).@"fn".param_types[1].?, region_cfg));
}
pub const ra8_sau_enable = sau.ra8_sau_enable;
pub const ra8_sau_disable = sau.ra8_sau_disable;
pub const ra8_sau_is_enabled = sau.ra8_sau_is_enabled;
pub const ra8_sau_region_count = sau.ra8_sau_region_count;
pub const ra8_sau_boot_map = sau.ra8_sau_boot_map;
pub const ra8_sau_apply_boot_map = sau.ra8_sau_apply_boot_map;
pub inline fn ra8_sci_attach_rx_handler(channel: u8, f: anytype, ctx: ?*anyopaque) u16 {
    return sci_ctl.ra8_sci_attach_rx_handler(channel, coerceArg(@typeInfo(@TypeOf(sci_ctl.ra8_sci_attach_rx_handler)).@"fn".param_types[1].?, f), ctx);
}
pub inline fn ra8_sci_attach_tx_handler(channel: u8, f: anytype, ctx: ?*anyopaque) u16 {
    return sci_ctl.ra8_sci_attach_tx_handler(channel, coerceArg(@typeInfo(@TypeOf(sci_ctl.ra8_sci_attach_tx_handler)).@"fn".param_types[1].?, f), ctx);
}
pub const ra8_sci_get_errors = sci_ctl.ra8_sci_get_errors;
pub const ra8_sci_clear_errors = sci_ctl.ra8_sci_clear_errors;
pub const ra8_sci_enter_stop = sci_ctl.ra8_sci_enter_stop;
pub const ra8_sci_exit_stop = sci_ctl.ra8_sci_exit_stop;
pub inline fn ra8_sci_write_dma(channel: u8, data: ?[*]const u8, len: u16, done: anytype, ctx: ?*anyopaque, out: ?*u8) u16 {
    return sci_dma_isr.ra8_sci_write_dma(channel, data, len, coerceArg(@typeInfo(@TypeOf(sci_dma_isr.ra8_sci_write_dma)).@"fn".param_types[3].?, done), ctx, out);
}
pub inline fn ra8_sci_read_dma(channel: u8, out_buf: ?[*]u8, len: u16, done: anytype, ctx: ?*anyopaque, out: ?*u8) u16 {
    return sci_dma_isr.ra8_sci_read_dma(channel, out_buf, len, coerceArg(@typeInfo(@TypeOf(sci_dma_isr.ra8_sci_read_dma)).@"fn".param_types[3].?, done), ctx, out);
}
pub const ra8_sci_dispatch_txi = sci_dma_isr.ra8_sci_dispatch_txi;
pub const ra8_sci_dispatch_rxi = sci_dma_isr.ra8_sci_dispatch_rxi;
pub const ra8_sci_dispatch_eri = sci_dma_isr.ra8_sci_dispatch_eri;
pub inline fn ra8_sci_lin_init(channel: u8, cfg: anytype) u16 {
    return sci_lin.ra8_sci_lin_init(channel, coerceArg(@typeInfo(@TypeOf(sci_lin.ra8_sci_lin_init)).@"fn".param_types[1].?, cfg));
}
pub const ra8_sci_lin_send_break = sci_lin.ra8_sci_lin_send_break;
pub const ra8_sci_lin_send_header = sci_lin.ra8_sci_lin_send_header;
pub const ra8_sci_lin_break_detected = sci_lin.ra8_sci_lin_break_detected;
pub const ra8_sci_lin_wait_break = sci_lin.ra8_sci_lin_wait_break;
pub const ra8_sci_lin_clear_status = sci_lin.ra8_sci_lin_clear_status;
pub const ra8_sci_lin_send_response = sci_lin.ra8_sci_lin_send_response;
pub const ra8_sci_lin_read_response = sci_lin.ra8_sci_lin_read_response;
pub const ra8_sci_lin_pid = sci_lin.ra8_sci_lin_pid;
pub const ra8_sci_lin_checksum = sci_lin.ra8_sci_lin_checksum;
pub const ra8_sci_lin_check_header = sci_lin.ra8_sci_lin_check_header;
pub const ra8_sci_lin_check_response = sci_lin.ra8_sci_lin_check_response;
pub const ra8_spi_set_clock = spi_b_clock.ra8_spi_set_clock;
pub const ra8_spi_get_errors = spi_b_clock.ra8_spi_get_errors;
pub const ra8_spi_clear_errors = spi_b_clock.ra8_spi_clear_errors;
pub inline fn ra8_spi_init(channel: u8, cfg: anytype) u16 {
    return spi_b_setup.ra8_spi_init(channel, coerceArg(@typeInfo(@TypeOf(spi_b_setup.ra8_spi_init)).@"fn".param_types[1].?, cfg));
}
pub const ra8_spi_deinit = spi_b_setup.ra8_spi_deinit;
pub const ra8_spi_controller_init = spi_b_setup.ra8_spi_controller_init;
pub inline fn ra8_wdt_init(cfg_ptr: anytype) u16 {
    return wdt_ctrl.ra8_wdt_init(coerceArg(@typeInfo(@TypeOf(wdt_ctrl.ra8_wdt_init)).@"fn".param_types[0].?, cfg_ptr));
}
pub const ra8_wdt_refresh_deferred = wdt_ctrl.ra8_wdt_refresh_deferred;
pub const ra8_wdt_refresh_for = wdt_ctrl.ra8_wdt_refresh_for;
pub const ra8_wdt_get_status = wdt_ctrl.ra8_wdt_get_status;
pub const ra8_wdt_clear_status = wdt_ctrl.ra8_wdt_clear_status;
pub const ra8_wdt_clear_status_blocking = wdt_ctrl.ra8_wdt_clear_status_blocking;
pub const ra8_wdt_get_counter = wdt_ctrl.ra8_wdt_get_counter;
pub const ra8_xspi_flash_read_status = xspi_cmd.ra8_xspi_flash_read_status;
pub const ra8_xspi_flash_read_id = xspi_cmd.ra8_xspi_flash_read_id;
pub const ra8_xspi_suspend = xspi_reset.ra8_xspi_suspend;
pub const ra8_xspi_resume = xspi_reset.ra8_xspi_resume;
pub const ra8_xspi_software_reset = xspi_reset.ra8_xspi_software_reset;
pub const ra8_adc_init = adc.ra8_adc_init;
pub inline fn ra8_adc_init_configured(cfg: anytype) u16 {
    return adc.ra8_adc_init_configured(coerceArg(@typeInfo(@TypeOf(adc.ra8_adc_init_configured)).@"fn".param_types[0].?, cfg));
}
pub const ra8_adc_deinit = adc.ra8_adc_deinit;
pub const ra8_adc_read_channel = adc.ra8_adc_read_channel;
pub const ra8_adc_set_resolution = adc.ra8_adc_set_resolution;
pub const ra8_adc_get_status = adc.ra8_adc_get_status;
pub const ra8_adc_clear_status = adc.ra8_adc_clear_status;
pub inline fn ra8_adc_attach_handler(fn_cb: anytype, ctx: ?*anyopaque) u16 {
    return adc.ra8_adc_attach_handler(coerceArg(@typeInfo(@TypeOf(adc.ra8_adc_attach_handler)).@"fn".param_types[0].?, fn_cb), ctx);
}
pub const ra8_adc_enter_stop = adc.ra8_adc_enter_stop;
pub const ra8_adc_dispatch_cnv_end = adc.ra8_adc_dispatch_cnv_end;
pub inline fn ra8_adc_configure_scan_group(group: u8, cfg: anytype) u16 {
    return adc.ra8_adc_configure_scan_group(group, coerceArg(@typeInfo(@TypeOf(adc.ra8_adc_configure_scan_group)).@"fn".param_types[1].?, cfg));
}
pub const ra8_adc_start_group = adc.ra8_adc_start_group;
pub const ra8_adc_stop_group = adc.ra8_adc_stop_group;
pub const ra8_adc_read_group_results = adc.ra8_adc_read_group_results;
pub const ra8_adc_set_continuous_scan = adc.ra8_adc_set_continuous_scan;
pub const ra8_adc_set_compare_window = adc.ra8_adc_set_compare_window;
pub const ra8_adc_set_oversampling = adc.ra8_adc_set_oversampling;
pub const ra8_cgc_init = cgc.ra8_cgc_init;
pub const ra8_cgc_npuclk_init = cgc.ra8_cgc_npuclk_init;
pub const ra8_cgc_use_hoco = cgc.ra8_cgc_use_hoco;
pub const ra8_cgc_get_clock_hz = cgc.ra8_cgc_get_clock_hz;
pub const ra8_cgc_switch_pll1_target = cgc.ra8_cgc_switch_pll1_target;
pub inline fn ra8_cgc_enable_stop_detection(handler: anytype, ctx: ?*anyopaque) u16 {
    return cgc.ra8_cgc_enable_stop_detection(coerceArg(@typeInfo(@TypeOf(cgc.ra8_cgc_enable_stop_detection)).@"fn".param_types[0].?, handler), ctx);
}
pub const ra8_cgc_disable_stop_detection = cgc.ra8_cgc_disable_stop_detection;
pub const ra8_cgc_fake_trigger_stop_detection = cgc.ra8_cgc_fake_trigger_stop_detection;
pub const ra8_dac_b_init = dac_b.ra8_dac_b_init;
pub const ra8_dac_b_write = dac_b.ra8_dac_b_write;
pub inline fn ra8_dac_b_init_configured(cfg: anytype) u16 {
    return dac_b.ra8_dac_b_init_configured(coerceArg(@typeInfo(@TypeOf(dac_b.ra8_dac_b_init_configured)).@"fn".param_types[0].?, cfg));
}
pub const ra8_dac_b_deinit = dac_b.ra8_dac_b_deinit;
pub const ra8_dac_b_set_vref = dac_b.ra8_dac_b_set_vref;
pub const ra8_dac_b_set_output_enable = dac_b.ra8_dac_b_set_output_enable;
pub const ra8_dac_b_get_status = dac_b.ra8_dac_b_get_status;
pub const ra8_dac_b_clear_status = dac_b.ra8_dac_b_clear_status;
pub inline fn ra8_dac_b_attach_handler(fn_ptr: anytype, ctx: ?*anyopaque) u16 {
    return dac_b.ra8_dac_b_attach_handler(coerceArg(@typeInfo(@TypeOf(dac_b.ra8_dac_b_attach_handler)).@"fn".param_types[0].?, fn_ptr), ctx);
}
pub const ra8_dac_b_enter_stop = dac_b.ra8_dac_b_enter_stop;
pub const ra8_dac_b_exit_stop = dac_b.ra8_dac_b_exit_stop;
pub const ra8_dac_b_dispatch_update = dac_b.ra8_dac_b_dispatch_update;
pub inline fn ra8_dmac_start(channel: u8, cfg: anytype) u16 {
    return dmac.ra8_dmac_start(channel, coerceArg(@typeInfo(@TypeOf(dmac.ra8_dmac_start)).@"fn".param_types[1].?, cfg));
}
pub const ra8_dmac_stop = dmac.ra8_dmac_stop;
pub inline fn ra8_dmac_start_repeat(channel: u8, cfg: anytype) u16 {
    return dmac.ra8_dmac_start_repeat(channel, coerceArg(@typeInfo(@TypeOf(dmac.ra8_dmac_start_repeat)).@"fn".param_types[1].?, cfg));
}
pub inline fn ra8_dmac_start_block(channel: u8, cfg: anytype) u16 {
    return dmac.ra8_dmac_start_block(channel, coerceArg(@typeInfo(@TypeOf(dmac.ra8_dmac_start_block)).@"fn".param_types[1].?, cfg));
}
pub const ra8_dmac_set_address_mode = dmac.ra8_dmac_set_address_mode;
pub inline fn ra8_dmac_attach_half_complete_handler(channel: u8, f: anytype, ctx: ?*anyopaque) u16 {
    return dmac.ra8_dmac_attach_half_complete_handler(channel, coerceArg(@typeInfo(@TypeOf(dmac.ra8_dmac_attach_half_complete_handler)).@"fn".param_types[1].?, f), ctx);
}
pub inline fn ra8_dmac_attach_callback(channel: u8, f: anytype, ctx: ?*anyopaque) u16 {
    return dmac.ra8_dmac_attach_callback(channel, coerceArg(@typeInfo(@TypeOf(dmac.ra8_dmac_attach_callback)).@"fn".param_types[1].?, f), ctx);
}
pub const ra8_dmac_dispatch = dmac.ra8_dmac_dispatch;
pub const ra8_dmac_dispatch_half = dmac.ra8_dmac_dispatch_half;
pub const ra8_dmac_software_trigger = dmac.ra8_dmac_software_trigger;
pub const ra8_dmac_is_active = dmac.ra8_dmac_is_active;
pub const ra8_dmac_wait_idle = dmac.ra8_dmac_wait_idle;
pub inline fn ra8_ether_phy_open(cfg: anytype) u16 {
    return ether_phy.ra8_ether_phy_open(coerceArg(@typeInfo(@TypeOf(ether_phy.ra8_ether_phy_open)).@"fn".param_types[0].?, cfg));
}
pub const ra8_ether_phy_close = ether_phy.ra8_ether_phy_close;
pub const ra8_ether_phy_mdio_read = ether_phy.ra8_ether_phy_mdio_read;
pub const ra8_ether_phy_mdio_write = ether_phy.ra8_ether_phy_mdio_write;
pub const ra8_ether_phy_auto_negotiate_start = ether_phy.ra8_ether_phy_auto_negotiate_start;
pub inline fn ra8_ether_phy_link_status_get(out: anytype) u16 {
    return ether_phy.ra8_ether_phy_link_status_get(coerceArg(@typeInfo(@TypeOf(ether_phy.ra8_ether_phy_link_status_get)).@"fn".param_types[0].?, out));
}
pub inline fn ra8_glcdc_init(cfg: anytype) u16 {
    return glcdc.ra8_glcdc_init(coerceArg(@typeInfo(@TypeOf(glcdc.ra8_glcdc_init)).@"fn".param_types[0].?, cfg));
}
pub const ra8_glcdc_start = glcdc.ra8_glcdc_start;
pub const ra8_glcdc_set_dithering = glcdc.ra8_glcdc_set_dithering;
pub const ra8_glcdc_set_brightness = glcdc.ra8_glcdc_set_brightness;
pub const ra8_glcdc_set_contrast = glcdc.ra8_glcdc_set_contrast;
pub const ra8_glcdc_deinit = glcdc.ra8_glcdc_deinit;
pub const ra8_glcdc_get_status = glcdc.ra8_glcdc_get_status;
pub const ra8_glcdc_clear_status = glcdc.ra8_glcdc_clear_status;
pub inline fn ra8_glcdc_attach_handler(fn_cb: anytype, ctx: ?*anyopaque) u16 {
    return glcdc.ra8_glcdc_attach_handler(coerceArg(@typeInfo(@TypeOf(glcdc.ra8_glcdc_attach_handler)).@"fn".param_types[0].?, fn_cb), ctx);
}
pub const ra8_glcdc_dispatch = glcdc.ra8_glcdc_dispatch;
pub const ra8_glcdc_enter_stop = glcdc.ra8_glcdc_enter_stop;
pub const ra8_gpt_start_free_run = gpt.ra8_gpt_start_free_run;
pub const ra8_gpt_stop = gpt.ra8_gpt_stop;
pub const ra8_gpt_start = gpt.ra8_gpt_start;
pub const ra8_gpt_read = gpt.ra8_gpt_read;
pub inline fn ra8_gpt_init(channel: u8, cfg: anytype) u16 {
    return gpt.ra8_gpt_init(channel, coerceArg(@typeInfo(@TypeOf(gpt.ra8_gpt_init)).@"fn".param_types[1].?, cfg));
}
pub const ra8_gpt_deinit = gpt.ra8_gpt_deinit;
pub const ra8_gpt_set_period = gpt.ra8_gpt_set_period;
pub const ra8_gpt_set_duty = gpt.ra8_gpt_set_duty;
pub const ra8_gpt_get_status = gpt.ra8_gpt_get_status;
pub const ra8_gpt_clear_status = gpt.ra8_gpt_clear_status;
pub inline fn ra8_gpt_attach_handler(channel: u8, func: anytype, ctx: ?*anyopaque) u16 {
    return gpt.ra8_gpt_attach_handler(channel, coerceArg(@typeInfo(@TypeOf(gpt.ra8_gpt_attach_handler)).@"fn".param_types[1].?, func), ctx);
}
pub const ra8_gpt_enter_stop = gpt.ra8_gpt_enter_stop;
pub const ra8_gpt_exit_stop = gpt.ra8_gpt_exit_stop;
pub inline fn ra8_gpt_write_dma(channel: u8, periods: ?[*]const u32, count: u16, done: anytype, ctx: ?*anyopaque, out_dma_channel: ?*u8) u16 {
    return gpt.ra8_gpt_write_dma(channel, periods, count, coerceArg(@typeInfo(@TypeOf(gpt.ra8_gpt_write_dma)).@"fn".param_types[3].?, done), ctx, out_dma_channel);
}
pub inline fn ra8_gpt_read_dma(channel: u8, out_counts: ?[*]u32, count: u16, done: anytype, ctx: ?*anyopaque, out_dma_channel: ?*u8) u16 {
    return gpt.ra8_gpt_read_dma(channel, out_counts, count, coerceArg(@typeInfo(@TypeOf(gpt.ra8_gpt_read_dma)).@"fn".param_types[3].?, done), ctx, out_dma_channel);
}
pub const ra8_gpt_capture_configure = gpt.ra8_gpt_capture_configure;
pub const ra8_gpt_capture_read = gpt.ra8_gpt_capture_read;
pub const ra8_gpt_event_count_configure = gpt.ra8_gpt_event_count_configure;
pub const ra8_gpt_period_set = gpt.ra8_gpt_period_set;
pub const ra8_gpt_duty_cycle_set = gpt.ra8_gpt_duty_cycle_set;
pub const ra8_gpt_counter_set = gpt.ra8_gpt_counter_set;
pub inline fn ra8_gpt_pwm_pin_configure(channel: u8, pin: u8, cfg: anytype) u16 {
    return gpt.ra8_gpt_pwm_pin_configure(channel, pin, coerceArg(@typeInfo(@TypeOf(gpt.ra8_gpt_pwm_pin_configure)).@"fn".param_types[2].?, cfg));
}
pub const ra8_gpt_dead_time_set = gpt.ra8_gpt_dead_time_set;
pub inline fn ra8_gpt_three_phase_open(cfg: anytype) u16 {
    return gpt.ra8_gpt_three_phase_open(coerceArg(@typeInfo(@TypeOf(gpt.ra8_gpt_three_phase_open)).@"fn".param_types[0].?, cfg));
}
pub const ra8_gpt_three_phase_set_duty = gpt.ra8_gpt_three_phase_set_duty;
pub const ra8_gpt_three_phase_close = gpt.ra8_gpt_three_phase_close;
pub const ra8_gpt_dispatch_ovf = gpt.ra8_gpt_dispatch_ovf;
pub const ra8_gpt_dispatch_und = gpt.ra8_gpt_dispatch_und;
pub const ra8_gpt_dispatch_ccra = gpt.ra8_gpt_dispatch_ccra;
pub const ra8_gpt_dispatch_ccrb = gpt.ra8_gpt_dispatch_ccrb;
pub inline fn ra8_i3c_init(channel: u8, cfg: anytype) u16 {
    return i3c_life.ra8_i3c_init(channel, coerceArg(@typeInfo(@TypeOf(i3c_life.ra8_i3c_init)).@"fn".param_types[1].?, cfg));
}
pub const ra8_i3c_deinit = i3c_life.ra8_i3c_deinit;
pub inline fn ra8_i3c_attach_handler(channel: u8, f: anytype, ctx: ?*anyopaque) u16 {
    return i3c_life.ra8_i3c_attach_handler(channel, coerceArg(@typeInfo(@TypeOf(i3c_life.ra8_i3c_attach_handler)).@"fn".param_types[1].?, f), ctx);
}
pub const ra8_i3c_dispatch = i3c_life.ra8_i3c_dispatch;
pub inline fn ra8_ipc_init(cfg: anytype) u16 {
    return ipc.ra8_ipc_init(coerceArg(@typeInfo(@TypeOf(ipc.ra8_ipc_init)).@"fn".param_types[0].?, cfg));
}
pub const ra8_ipc_deinit = ipc.ra8_ipc_deinit;
pub const ra8_ipc_reset_fifo = ipc.ra8_ipc_reset_fifo;
pub const ra8_ipc_set_event_mask = ipc.ra8_ipc_set_event_mask;
pub const ra8_ipc_channel_for_send = ipc.ra8_ipc_channel_for_send;
pub const ra8_ipc_channel_for_recv = ipc.ra8_ipc_channel_for_recv;
pub const ra8_ipc_send_event = ipc.ra8_ipc_send_event;
pub const ra8_ipc_clear_event = ipc.ra8_ipc_clear_event;
pub const ra8_ipc_send_message = ipc.ra8_ipc_send_message;
pub const ra8_ipc_send_message_retry = ipc.ra8_ipc_send_message_retry;
pub const ra8_ipc_send_burst = ipc.ra8_ipc_send_burst;
pub const ra8_ipc_recv_message = ipc.ra8_ipc_recv_message;
pub const ra8_ipc_recv_message_retry = ipc.ra8_ipc_recv_message_retry;
pub const ra8_ipc_recv_burst = ipc.ra8_ipc_recv_burst;
pub const ra8_ipc_get_status = ipc.ra8_ipc_get_status;
pub const ra8_ipc_clear_status = ipc.ra8_ipc_clear_status;
pub const ra8_ipc_clear_errors = ipc.ra8_ipc_clear_errors;
pub const ra8_ipc_can_send = ipc.ra8_ipc_can_send;
pub const ra8_ipc_has_data = ipc.ra8_ipc_has_data;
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
pub const ra8_ipc_dispatch = ipc.ra8_ipc_dispatch;
pub const ra8_ipc_install_isr = ipc.ra8_ipc_install_isr;
pub const ra8_ipc_uninstall_isr = ipc.ra8_ipc_uninstall_isr;
pub const ra8_iwdt_init = iwdt.ra8_iwdt_init;
pub const ra8_iwdt_refresh_deferred = iwdt.ra8_iwdt_refresh_deferred;
pub const ra8_iwdt_get_status = iwdt.ra8_iwdt_get_status;
pub const ra8_iwdt_clear_status = iwdt.ra8_iwdt_clear_status;
pub const ra8_iwdt_get_counter = iwdt.ra8_iwdt_get_counter;
pub inline fn ra8_iwdt_attach_handler(func: anytype, ctx: ?*anyopaque) u16 {
    return iwdt.ra8_iwdt_attach_handler(coerceArg(@typeInfo(@TypeOf(iwdt.ra8_iwdt_attach_handler)).@"fn".param_types[0].?, func), ctx);
}
pub const ra8_iwdt_dispatch = iwdt.ra8_iwdt_dispatch;
pub const ra8_mipi_dsi_soft_reset = mipi_dsi_lanes.ra8_mipi_dsi_soft_reset;
pub const ra8_mipi_dsi_hs_clock_start = mipi_dsi_lanes.ra8_mipi_dsi_hs_clock_start;
pub const ra8_mipi_dsi_hs_clock_stop = mipi_dsi_lanes.ra8_mipi_dsi_hs_clock_stop;
pub const ra8_mipi_dsi_ulps_enter = mipi_dsi_lanes.ra8_mipi_dsi_ulps_enter;
pub const ra8_mipi_dsi_ulps_exit = mipi_dsi_lanes.ra8_mipi_dsi_ulps_exit;
pub inline fn ra8_mipi_dsi_init(cfg: anytype) u16 {
    return mipi_dsi_lifecycle.ra8_mipi_dsi_init(coerceArg(@typeInfo(@TypeOf(mipi_dsi_lifecycle.ra8_mipi_dsi_init)).@"fn".param_types[0].?, cfg));
}
pub const ra8_mipi_dsi_deinit = mipi_dsi_lifecycle.ra8_mipi_dsi_deinit;
pub const ra8_mipi_dsi_enter_stop = mipi_dsi_lifecycle.ra8_mipi_dsi_enter_stop;
pub const ra8_mipi_dsi_exit_stop = mipi_dsi_lifecycle.ra8_mipi_dsi_exit_stop;
pub inline fn ra8_mipi_phy_init(cfg: anytype) u16 {
    return mipi_phy.ra8_mipi_phy_init(coerceArg(@typeInfo(@TypeOf(mipi_phy.ra8_mipi_phy_init)).@"fn".param_types[0].?, cfg));
}
pub const ra8_mipi_phy_deinit = mipi_phy.ra8_mipi_phy_deinit;
pub const ra8_mipi_phy_reset = mipi_phy.ra8_mipi_phy_reset;
pub inline fn ra8_mipi_phy_recover_from_error(cfg: anytype) u16 {
    return mipi_phy.ra8_mipi_phy_recover_from_error(coerceArg(@typeInfo(@TypeOf(mipi_phy.ra8_mipi_phy_recover_from_error)).@"fn".param_types[0].?, cfg));
}
pub const ra8_mipi_phy_get_status = mipi_phy.ra8_mipi_phy_get_status;
pub const ra8_mipi_phy_is_ldo_stable = mipi_phy.ra8_mipi_phy_is_ldo_stable;
pub const ra8_mipi_phy_is_pll_locked = mipi_phy.ra8_mipi_phy_is_pll_locked;
pub const ra8_mipi_phy_wait_ready = mipi_phy.ra8_mipi_phy_wait_ready;
pub inline fn ra8_mipi_phy_attach_handler(fn_cb: anytype, ctx: ?*anyopaque) u16 {
    return mipi_phy.ra8_mipi_phy_attach_handler(coerceArg(@typeInfo(@TypeOf(mipi_phy.ra8_mipi_phy_attach_handler)).@"fn".param_types[0].?, fn_cb), ctx);
}
pub const ra8_mipi_phy_dispatch = mipi_phy.ra8_mipi_phy_dispatch;
pub const ra8_mipi_phy_ldo_enable = mipi_phy.ra8_mipi_phy_ldo_enable;
pub const ra8_mipi_phy_ldo_disable = mipi_phy.ra8_mipi_phy_ldo_disable;
pub const ra8_mipi_phy_pll_start = mipi_phy.ra8_mipi_phy_pll_start;
pub const ra8_mipi_phy_pll_stop = mipi_phy.ra8_mipi_phy_pll_stop;
pub inline fn ra8_mipi_phy_set_lane_speed(pll: anytype) u16 {
    return mipi_phy.ra8_mipi_phy_set_lane_speed(coerceArg(@typeInfo(@TypeOf(mipi_phy.ra8_mipi_phy_set_lane_speed)).@"fn".param_types[0].?, pll));
}
pub const ra8_mipi_phy_switch_mode = mipi_phy.ra8_mipi_phy_switch_mode;
pub const ra8_mipi_phy_set_lane_count = mipi_phy.ra8_mipi_phy_set_lane_count;
pub const ra8_mipi_phy_get_lane_count = mipi_phy.ra8_mipi_phy_get_lane_count;
pub const ra8_mipi_phy_set_lane_enable = mipi_phy.ra8_mipi_phy_set_lane_enable;
pub const ra8_mipi_phy_is_lane_enabled = mipi_phy.ra8_mipi_phy_is_lane_enabled;
pub const ra8_mipi_phy_set_clock_mode = mipi_phy.ra8_mipi_phy_set_clock_mode;
pub const ra8_mipi_phy_get_clock_mode = mipi_phy.ra8_mipi_phy_get_clock_mode;
pub const ra8_mipi_phy_set_eotp = mipi_phy.ra8_mipi_phy_set_eotp;
pub const ra8_mipi_phy_get_eotp = mipi_phy.ra8_mipi_phy_get_eotp;
pub const ra8_mipi_phy_set_pclka_freq = mipi_phy.ra8_mipi_phy_set_pclka_freq;
pub const ra8_mipi_phy_set_escape_divisor = mipi_phy.ra8_mipi_phy_set_escape_divisor;
pub inline fn ra8_mipi_phy_validate_pll_band(pll: anytype, mosc_mhz: u8) u16 {
    return mipi_phy.ra8_mipi_phy_validate_pll_band(coerceArg(@typeInfo(@TypeOf(mipi_phy.ra8_mipi_phy_validate_pll_band)).@"fn".param_types[0].?, pll), mosc_mhz);
}
pub inline fn ra8_pdg_init(cfg: anytype) u16 {
    return pdg.ra8_pdg_init(coerceArg(@typeInfo(@TypeOf(pdg.ra8_pdg_init)).@"fn".param_types[0].?, cfg));
}
pub const ra8_pdg_deinit = pdg.ra8_pdg_deinit;
pub const ra8_pdg_set_delay = pdg.ra8_pdg_set_delay;
pub const ra8_pdg_get_delay = pdg.ra8_pdg_get_delay;
pub inline fn ra8_pdg_set_delay_batch(entries: anytype, count: u8) u16 {
    return pdg.ra8_pdg_set_delay_batch(coerceArg(@typeInfo(@TypeOf(pdg.ra8_pdg_set_delay_batch)).@"fn".param_types[0].?, entries), count);
}
pub const ra8_pdg_delay_ns_to_code = pdg.ra8_pdg_delay_ns_to_code;
pub const ra8_pdg_exit_stop = pdg.ra8_pdg_exit_stop;
pub const ra8_pdg_enter_stop = pdg.ra8_pdg_enter_stop;
pub const ra8_pdg_channel_bypass_set = pdg.ra8_pdg_channel_bypass_set;
pub const ra8_pdg_pin_disable = pdg.ra8_pdg_pin_disable;
pub const ra8_pdg_get_status = pdg.ra8_pdg_get_status;
pub inline fn ra8_pdg_get_status_full(out: anytype) u16 {
    return pdg.ra8_pdg_get_status_full(coerceArg(@typeInfo(@TypeOf(pdg.ra8_pdg_get_status_full)).@"fn".param_types[0].?, out));
}
pub const ra8_pdg_clear_status = pdg.ra8_pdg_clear_status;
pub inline fn ra8_pdg_attach_handler(f: anytype, ctx: ?*anyopaque) u16 {
    return pdg.ra8_pdg_attach_handler(coerceArg(@typeInfo(@TypeOf(pdg.ra8_pdg_attach_handler)).@"fn".param_types[0].?, f), ctx);
}
pub const ra8_pdg_dispatch = pdg.ra8_pdg_dispatch;
pub inline fn ra8_pdg_capture_start(buf: anytype, len: u8) u16 {
    return pdg.ra8_pdg_capture_start(coerceArg(@typeInfo(@TypeOf(pdg.ra8_pdg_capture_start)).@"fn".param_types[0].?, buf), len);
}
pub const ra8_pdg_capture_stop = pdg.ra8_pdg_capture_stop;
pub const ra8_pdg_pick_frange = pdg.ra8_pdg_pick_frange;
pub const ra8_pdg_set_frange = pdg.ra8_pdg_set_frange;
pub const ra8_pdg_bind_gpt_channel = pdg.ra8_pdg_bind_gpt_channel;
pub const ra8_pdg_unbind_gpt_channel = pdg.ra8_pdg_unbind_gpt_channel;
pub const ra8_pdg_check_constraints = pdg.ra8_pdg_check_constraints;
pub const ra8_pdg_required_write_ns = pdg.ra8_pdg_required_write_ns;
pub inline fn ra8_poeg_init(group: u8, cfg: anytype) u16 {
    return poeg.ra8_poeg_init(group, coerceArg(@typeInfo(@TypeOf(poeg.ra8_poeg_init)).@"fn".param_types[1].?, cfg));
}
pub const ra8_poeg_deinit = poeg.ra8_poeg_deinit;
pub const ra8_poeg_trigger_stop = poeg.ra8_poeg_trigger_stop;
pub const ra8_poeg_get_status = poeg.ra8_poeg_get_status;
pub const ra8_poeg_clear_status = poeg.ra8_poeg_clear_status;
pub inline fn ra8_poeg_attach_handler(group: u8, handler: anytype, ctx: ?*anyopaque) u16 {
    return poeg.ra8_poeg_attach_handler(group, coerceArg(@typeInfo(@TypeOf(poeg.ra8_poeg_attach_handler)).@"fn".param_types[1].?, handler), ctx);
}
pub const ra8_poeg_enter_stop = poeg.ra8_poeg_enter_stop;
pub const ra8_poeg_exit_stop = poeg.ra8_poeg_exit_stop;
pub const ra8_poeg_dispatch = poeg.ra8_poeg_dispatch;
pub const ra8_reset_init = reset.ra8_reset_init;
pub const ra8_reset_test_only_reset_state = reset.ra8_reset_test_only_reset_state;
pub const ra8_reset_get_cause = reset.ra8_reset_get_cause;
pub inline fn ra8_reset_get_raw(out: anytype) u16 {
    return reset.ra8_reset_get_raw(coerceArg(@typeInfo(@TypeOf(reset.ra8_reset_get_raw)).@"fn".param_types[0].?, out));
}
pub const ra8_reset_clear_cause = reset.ra8_reset_clear_cause;
pub const ra8_reset_get_attribution = reset.ra8_reset_get_attribution;
pub const ra8_reset_software_reset = reset.ra8_reset_software_reset;
pub const ra8_reset_set_source_mask = reset.ra8_reset_set_source_mask;
pub const ra8_reset_get_source_mask = reset.ra8_reset_get_source_mask;
pub const ra8_sci_init = sci.ra8_sci_init;
pub const ra8_sci_deinit = sci.ra8_sci_deinit;
pub const ra8_sci_putc_polling = sci.ra8_sci_putc_polling;
pub const ra8_sci_getc_polling = sci.ra8_sci_getc_polling;
pub const ra8_sci_write_polling = sci.ra8_sci_write_polling;
pub const ra8_sci_flush = sci.ra8_sci_flush;
pub const ra8_sci_set_baud = sci.ra8_sci_set_baud;
pub const ra8_sci_write = sci.ra8_sci_write;
pub const ra8_sci_read = sci.ra8_sci_read;
pub const ra8_sci_abort = sci.ra8_sci_abort;
pub const ra8_sci_read_stop = sci.ra8_sci_read_stop;
pub const ra8_sci_receive_suspend = sci.ra8_sci_receive_suspend;
pub const ra8_sci_receive_resume = sci.ra8_sci_receive_resume;
pub const ra8_sdhi_init = sdhi.ra8_sdhi_init;
pub const ra8_sdhi_deinit = sdhi.ra8_sdhi_deinit;
pub const ra8_sdhi_send_command = sdhi.ra8_sdhi_send_command;
pub const ra8_sdhi_set_clock = sdhi.ra8_sdhi_set_clock;
pub const ra8_sdhi_set_bus_width = sdhi.ra8_sdhi_set_bus_width;
pub const ra8_sdhi_set_bus_width_4bit = sdhi.ra8_sdhi_set_bus_width_4bit;
pub const ra8_sdhi_set_bus_width_8bit = sdhi.ra8_sdhi_set_bus_width_8bit;
pub const ra8_sdhi_get_status = sdhi.ra8_sdhi_get_status;
pub const ra8_sdhi_clear_status = sdhi.ra8_sdhi_clear_status;
pub inline fn ra8_sdhi_attach_handler(fn_ptr: anytype, ctx: ?*anyopaque) u16 {
    return sdhi.ra8_sdhi_attach_handler(coerceArg(@typeInfo(@TypeOf(sdhi.ra8_sdhi_attach_handler)).@"fn".param_types[0].?, fn_ptr), ctx);
}
pub const ra8_sdhi_dispatch = sdhi.ra8_sdhi_dispatch;
pub const ra8_sdhi_enter_stop = sdhi.ra8_sdhi_enter_stop;
pub const ra8_sdhi_exit_stop = sdhi.ra8_sdhi_exit_stop;
pub const ra8_sdhi_read_block = sdhi.ra8_sdhi_read_block;
pub const ra8_sdhi_write_block = sdhi.ra8_sdhi_write_block;
pub const ra8_sdhi_attach_dma = sdhi.ra8_sdhi_attach_dma;
pub const ra8_xspi_get_status = xspi_events.ra8_xspi_get_status;
pub const ra8_xspi_clear_status = xspi_events.ra8_xspi_clear_status;
pub inline fn ra8_xspi_attach_handler(instance: u8, func: anytype, ctx: ?*anyopaque) u16 {
    return xspi_events.ra8_xspi_attach_handler(instance, coerceArg(@typeInfo(@TypeOf(xspi_events.ra8_xspi_attach_handler)).@"fn".param_types[1].?, func), ctx);
}
pub const ra8_xspi_dispatch = xspi_events.ra8_xspi_dispatch;
pub const ra8_xspi_enter_stop = xspi_events.ra8_xspi_enter_stop;
pub const ra8_xspi_exit_stop = xspi_events.ra8_xspi_exit_stop;
pub const ra8_xspi_init = xspi_init.ra8_xspi_init;
pub const ra8_xspi_direct_command = xspi_init.ra8_xspi_direct_command;
pub const ra8_xspi_deinit = xspi_init.ra8_xspi_deinit;

// Wave C stateless direct units
pub const adc_selfdiag = @import("direct/adc_selfdiag.zig");
pub const cache = @import("direct/cache.zig");
pub const crc = @import("direct/crc.zig");
pub const doc = @import("direct/doc.zig");
pub const dotf_status = @import("direct/dotf_status.zig");
pub const drw_mve = @import("direct/drw_mve.zig");
pub const drw_mve_blit = @import("direct/drw_mve_blit.zig");
pub const elc = @import("direct/elc.zig");
pub const epaper_geom = @import("direct/epaper_geom.zig");
pub const eth_gwca_mode = @import("direct/eth_gwca_mode.zig");
pub const eth_gwca_recv = @import("direct/eth_gwca_recv.zig");
pub const eth_gwca_rx = @import("direct/eth_gwca_rx.zig");
pub const eth_gwca_send = @import("direct/eth_gwca_send.zig");
pub const etha_cbs = @import("direct/etha_cbs.zig");
pub const etha_tas = @import("direct/etha_tas.zig");
pub const gpio = @import("direct/gpio.zig");
pub const gpio_pins = @import("direct/gpio_pins.zig");
pub const lpm_ulpt = @import("direct/lpm_ulpt.zig");
pub const mpc = @import("direct/mpc.zig");
pub const rtc_calendar = @import("direct/rtc_calendar.zig");
pub const rtc_init = @import("direct/rtc_init.zig");
pub const sci_spi = @import("direct/sci_spi.zig");
pub const sdramc = @import("direct/sdramc.zig");
pub const spi_b_xfer = @import("direct/spi_b_xfer.zig");
pub const xspi_program = @import("direct/xspi_program.zig");
pub const xspi_read = @import("direct/xspi_read.zig");
pub const ra8_adc_self_diagnose = adc_selfdiag.ra8_adc_self_diagnose;
pub const ra8_adc_read_internal_channel = adc_selfdiag.ra8_adc_read_internal_channel;
pub const ra8_cache_dcache_line_bytes = cache.ra8_cache_dcache_line_bytes;
pub const ra8_cache_dcache_clean_by_addr = cache.ra8_cache_dcache_clean_by_addr;
pub const ra8_cache_dcache_invalidate_by_addr = cache.ra8_cache_dcache_invalidate_by_addr;
pub const ra8_cache_dcache_clean_invalidate_by_addr = cache.ra8_cache_dcache_clean_invalidate_by_addr;
pub const ra8_cache_dcache_invalidate_all = cache.ra8_cache_dcache_invalidate_all;
pub const ra8_cache_icache_invalidate_all = cache.ra8_cache_icache_invalidate_all;
pub const ra8_cache_icache_enable = cache.ra8_cache_icache_enable;
pub const ra8_cache_icache_disable = cache.ra8_cache_icache_disable;
pub const ra8_cache_dcache_enable = cache.ra8_cache_dcache_enable;
pub const ra8_cache_dcache_disable = cache.ra8_cache_dcache_disable;
pub const ra8_cache_enable = cache.ra8_cache_enable;
pub const ra8_crc_init = crc.ra8_crc_init;
pub const ra8_crc_reset = crc.ra8_crc_reset;
pub const ra8_crc_compute = crc.ra8_crc_compute;
pub const ra8_crc_deinit = crc.ra8_crc_deinit;
pub const ra8_crc_set_poly = crc.ra8_crc_set_poly;
pub const ra8_crc_get_status = crc.ra8_crc_get_status;
pub const ra8_crc_enter_stop = crc.ra8_crc_enter_stop;
pub const ra8_crc_exit_stop = crc.ra8_crc_exit_stop;
pub const ra8_doc_init = doc.ra8_doc_init;
pub const ra8_doc_add16 = doc.ra8_doc_add16;
pub const ra8_doc_sub16 = doc.ra8_doc_sub16;
pub const ra8_doc_set_window = doc.ra8_doc_set_window;
pub const ra8_doc_window_compare = doc.ra8_doc_window_compare;
pub const ra8_dotf_run_self_test = dotf_status.ra8_dotf_run_self_test;
pub const ra8_dotf_get_status = dotf_status.ra8_dotf_get_status;
pub const ra8_drw_mve_rgb888_to_rgb565 = drw_mve.ra8_drw_mve_rgb888_to_rgb565;
pub const ra8_drw_mve_gray8_to_rgb565 = drw_mve.ra8_drw_mve_gray8_to_rgb565;
pub const ra8_drw_mve_rgba8888_to_rgb565 = drw_mve.ra8_drw_mve_rgba8888_to_rgb565;
pub inline fn ra8_drw_mve_convert_rect_to_rgb565(conv: anytype) u16 {
    return drw_mve.ra8_drw_mve_convert_rect_to_rgb565(coerceArg(@typeInfo(@TypeOf(drw_mve.ra8_drw_mve_convert_rect_to_rgb565)).@"fn".param_types[0].?, conv));
}
pub const ra8_drw_mve_is_hardware_enabled = drw_mve.ra8_drw_mve_is_hardware_enabled;
pub inline fn ra8_drw_mve_blit_band(blit: anytype) u16 {
    return drw_mve_blit.ra8_drw_mve_blit_band(coerceArg(@typeInfo(@TypeOf(drw_mve_blit.ra8_drw_mve_blit_band)).@"fn".param_types[0].?, blit));
}
pub const ra8_elc_init = elc.ra8_elc_init;
pub const ra8_elc_deinit = elc.ra8_elc_deinit;
pub const ra8_elc_link = elc.ra8_elc_link;
pub const ra8_elc_unlink = elc.ra8_elc_unlink;
pub const ra8_elc_software_trigger = elc.ra8_elc_software_trigger;
pub const ra8_elc_is_enabled = elc.ra8_elc_is_enabled;
pub const ra8_epaper_bits_per_pixel = epaper_geom.ra8_epaper_bits_per_pixel;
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
pub const ra8_eth_gwca_set_operation_mode = eth_gwca_mode.ra8_eth_gwca_set_operation_mode;
pub const ra8_eth_gwca_axi_init = eth_gwca_mode.ra8_eth_gwca_axi_init;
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
pub const ra8_etha_clear_stats = etha_cbs.ra8_etha_clear_stats;
pub const ra8_etha_tas_ram_reset = etha_tas.ra8_etha_tas_ram_reset;
pub inline fn ra8_etha_set_tas_schedule(p: u8, queues: anytype, igs: u8, cycle_ns: u32, start: u64) u16 {
    return etha_tas.ra8_etha_set_tas_schedule(p, coerceArg(@typeInfo(@TypeOf(etha_tas.ra8_etha_set_tas_schedule)).@"fn".param_types[1].?, queues), igs, cycle_ns, start);
}
pub inline fn ra8_etha_read_tas_entry(p: u8, address: u8, out: anytype) u16 {
    return etha_tas.ra8_etha_read_tas_entry(p, address, coerceArg(@typeInfo(@TypeOf(etha_tas.ra8_etha_read_tas_entry)).@"fn".param_types[2].?, out));
}
pub const ra8_etha_enable_tas = etha_tas.ra8_etha_enable_tas;
pub const ra8_gpio_output_init = gpio.ra8_gpio_output_init;
pub const ra8_gpio_input_init = gpio.ra8_gpio_input_init;
pub inline fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: anytype) u16 {
    return gpio.ra8_pfs_route_peripheral(pin, psel, coerceArg(@typeInfo(@TypeOf(gpio.ra8_pfs_route_peripheral)).@"fn".param_types[2].?, owner));
}
pub inline fn ra8_gpio_attach_irq(pin: u16, irq_num: u8, cfg: anytype, handler: anytype, ctx: ?*anyopaque) u16 {
    return gpio.ra8_gpio_attach_irq(pin, irq_num, coerceArg(@typeInfo(@TypeOf(gpio.ra8_gpio_attach_irq)).@"fn".param_types[2].?, cfg), coerceArg(@typeInfo(@TypeOf(gpio.ra8_gpio_attach_irq)).@"fn".param_types[3].?, handler), ctx);
}
pub const ra8_gpio_detach_irq = gpio.ra8_gpio_detach_irq;
pub const ra8_pin_interface_default = gpio.ra8_pin_interface_default;
pub const ra8_gpio_write = gpio_pins.ra8_gpio_write;
pub const ra8_gpio_toggle = gpio_pins.ra8_gpio_toggle;
pub const ra8_gpio_read = gpio_pins.ra8_gpio_read;
pub const ra8_pfs_set_drive_strength = gpio_pins.ra8_pfs_set_drive_strength;
pub const ra8_lpm_ulpt_ms_to_ticks = lpm_ulpt.ra8_lpm_ulpt_ms_to_ticks;
pub inline fn ra8_lpm_ulpt_wake_prepare(isr_cb: anytype, isr_ctx: ?*anyopaque, priority: u8) u16 {
    return lpm_ulpt.ra8_lpm_ulpt_wake_prepare(coerceArg(@typeInfo(@TypeOf(lpm_ulpt.ra8_lpm_ulpt_wake_prepare)).@"fn".param_types[0].?, isr_cb), isr_ctx, priority);
}
pub const ra8_lpm_ulpt_standby_ticks = lpm_ulpt.ra8_lpm_ulpt_standby_ticks;
pub const ra8_lpm_ulpt_standby_ms = lpm_ulpt.ra8_lpm_ulpt_standby_ms;
pub const ra8_lpm_ulpt_wake_disarm = lpm_ulpt.ra8_lpm_ulpt_wake_disarm;
pub const ra8_mpc_route_peripheral = mpc.ra8_mpc_route_peripheral;
pub const ra8_mpc_set_gpio = mpc.ra8_mpc_set_gpio;
pub const ra8_mpc_set_analog = mpc.ra8_mpc_set_analog;
pub const ra8_mpc_set_irq = mpc.ra8_mpc_set_irq;
pub const ra8_mpc_set_pull = mpc.ra8_mpc_set_pull;
pub const ra8_mpc_set_open_drain = mpc.ra8_mpc_set_open_drain;
pub const ra8_mpc_read_pfs = mpc.ra8_mpc_read_pfs;
pub inline fn ra8_rtc_set(dt: anytype) u16 {
    return rtc_calendar.ra8_rtc_set(coerceArg(@typeInfo(@TypeOf(rtc_calendar.ra8_rtc_set)).@"fn".param_types[0].?, dt));
}
pub inline fn ra8_rtc_get(out: anytype) u16 {
    return rtc_calendar.ra8_rtc_get(coerceArg(@typeInfo(@TypeOf(rtc_calendar.ra8_rtc_get)).@"fn".param_types[0].?, out));
}
pub inline fn ra8_rtc_set_alarm(alarm: anytype) u16 {
    return rtc_calendar.ra8_rtc_set_alarm(coerceArg(@typeInfo(@TypeOf(rtc_calendar.ra8_rtc_set_alarm)).@"fn".param_types[0].?, alarm));
}
pub const ra8_rtc_init = rtc_init.ra8_rtc_init;
pub const ra8_rtc_clock_init = rtc_init.ra8_rtc_clock_init;
pub inline fn ra8_sci_spi_init(channel: u8, cfg: anytype) u16 {
    return sci_spi.ra8_sci_spi_init(channel, coerceArg(@typeInfo(@TypeOf(sci_spi.ra8_sci_spi_init)).@"fn".param_types[1].?, cfg));
}
pub const ra8_sci_spi_deinit = sci_spi.ra8_sci_spi_deinit;
pub const ra8_sci_spi_set_clock = sci_spi.ra8_sci_spi_set_clock;
pub const ra8_sci_spi_xfer8 = sci_spi.ra8_sci_spi_xfer8;
pub const ra8_sci_spi_xfer = sci_spi.ra8_sci_spi_xfer;
pub const ra8_sdramc_init = sdramc.ra8_sdramc_init;
pub const ra8_sdramc_deinit = sdramc.ra8_sdramc_deinit;
pub const ra8_sdramc_set_refresh_interval = sdramc.ra8_sdramc_set_refresh_interval;
pub const ra8_sdramc_get_status = sdramc.ra8_sdramc_get_status;
pub const ra8_sdramc_enter_stop = sdramc.ra8_sdramc_enter_stop;
pub const ra8_sdramc_exit_stop = sdramc.ra8_sdramc_exit_stop;
pub const ra8_sdramc_enter_self_refresh = sdramc.ra8_sdramc_enter_self_refresh;
pub const ra8_sdramc_exit_self_refresh = sdramc.ra8_sdramc_exit_self_refresh;
pub const ra8_spi_xfer8 = spi_b_xfer.ra8_spi_xfer8;
pub inline fn ra8_spi_write(channel: u8, tx: anytype, len: u32, width: u8) u16 {
    return spi_b_xfer.ra8_spi_write(channel, coerceArg(?[*]const u8, tx), len, width);
}
pub inline fn ra8_spi_read(channel: u8, rx: anytype, len: u32, width: u8) u16 {
    return spi_b_xfer.ra8_spi_read(channel, coerceArg(?[*]u8, rx), len, width);
}
pub inline fn ra8_spi_write_read(channel: u8, tx: anytype, rx: anytype, len: u32, width: u8) u16 {
    return spi_b_xfer.ra8_spi_write_read(channel, coerceArg(?[*]const u8, tx), coerceArg(?[*]u8, rx), len, width);
}
pub const ra8_xspi_flash_program = xspi_program.ra8_xspi_flash_program;
pub const ra8_xspi_flash_erase_sector = xspi_program.ra8_xspi_flash_erase_sector;
pub const ra8_xspi_flash_read = xspi_read.ra8_xspi_flash_read;

const hal_abi = @import("ra8_hal.zig").abi;
pub const ra8_dma_init = hal_abi.ra8_dma_init;
pub const ra8_dma_deinit = hal_abi.ra8_dma_deinit;
pub inline fn ra8_dma_request(req: anytype, out_channel: ?*u8) u16 {
    return hal_abi.ra8_dma_request(coerceArg(?*const anyopaque, req), out_channel);
}
pub const ra8_dma_release = hal_abi.ra8_dma_release;
pub const ra8_dma_channel_is_busy = hal_abi.ra8_dma_channel_is_busy;
pub const ra8_dma_dispatch_complete = hal_abi.ra8_dma_dispatch_complete;
