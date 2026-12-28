//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_usb_pmsc (RA8FW-756). The BOT
//! logic is in internal/usb_pmsc.zig; the USB controller calls stay C.

const common = @import("hal_common.zig");
const pmsc = @import("internal/usb_pmsc.zig");
const scsi = @import("internal/usb_pmsc_scsi.zig");

const tag = "USBPMSC";
const err_hw_init_failed: u16 = 0x201;

const pipe_bulk_in: u8 = 3;
const pipe_bulk_out: u8 = 4;
const ep_bulk_in: u8 = 1;
const ep_bulk_out: u8 = 2;
const ep_dir_out: u8 = 0;
const ep_dir_in: u8 = 1;
const ep_type_bulk: u8 = 0;

inline fn ra8_usb_device_init(_p0: u8) u16 {
    const target = @import("usb_device.zig").ra8_usb_device_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_usb_device_deinit(_p0: u8) u16 {
    const target = @import("usb_device.zig").ra8_usb_device_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_usb_device_attach(_p0: u8, _p1: bool) u16 {
    const target = @import("usb_device.zig").ra8_usb_device_attach;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_usb_configure_endpoint(_p0: u8, _p1: u8, _p2: u8, _p3: u8, _p4: u8, _p5: u16) u16 {
    const target = @import("usb_device.zig").ra8_usb_configure_endpoint;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3), common.coerceArg(P[4].?, _p4), common.coerceArg(P[5].?, _p5)));
}

/// `ra8_usb_pmsc_state_data_t g_usb_pmsc_state`, shared with usb_pmsc_scsi.zig
/// and read by the C tests through ra8_usb_pmsc_internal.
pub const g_usb_pmsc_state_slot = common.SharedExternVar(scsi.State, "g_usb_pmsc_state", .{});

comptime {
    const host = @sizeOf(usize) == 8;
    const size: usize = if (host) 80 else 56;
    const cdb: usize = if (host) 58 else 34;
    if (@sizeOf(scsi.State) != size) @compileError("ra8_usb_pmsc_state_data_t size drifted");
    if (@offsetOf(scsi.State, "cbw_cdb") != cdb) @compileError("cbw_cdb offset drifted");
    if (@offsetOf(scsi.State, "last_data_len") != size - 4) @compileError("last_data_len offset drifted");
}

pub fn ra8_usb_pmsc_feed_cbw(cbw: ?[*]const u8) u16 {
    const c = cbw orelse return common.nullPtr(tag, "feed_cbw: cbw");
    return pmsc.feedCbw(&g_usb_pmsc_state_slot.ptr().*, c);
}

pub fn ra8_usb_pmsc_dispatch_command(data_buf: ?[*]u8, data_buf_capacity: u32, data_len: ?*u32, csw_status: ?*u8) u16 {
    const buf = data_buf orelse return common.nullPtr(tag, "dispatch: data_buf");
    const len = data_len orelse return common.nullPtr(tag, "dispatch: data_len");
    const csw = csw_status orelse return common.nullPtr(tag, "dispatch: csw_status");
    return pmsc.dispatch(&g_usb_pmsc_state_slot.ptr().*, buf, data_buf_capacity, len, csw);
}

pub fn ra8_usb_pmsc_build_csw(csw_status: u8, residue: u32, out_csw: ?[*]u8) u16 {
    const out = out_csw orelse return common.nullPtr(tag, "build_csw: out_csw");
    return pmsc.buildCsw(&g_usb_pmsc_state_slot.ptr().*, csw_status, residue, out);
}

pub fn ra8_usb_pmsc_step() u16 {
    return pmsc.step(&g_usb_pmsc_state_slot.ptr().*);
}

pub fn ra8_usb_pmsc_attach_storage(storage: ?*const scsi.Storage) u16 {
    if (!g_usb_pmsc_state_slot.ptr().*.initialized) return common.err_invalid_state;
    const s = storage orelse return common.nullPtr(tag, "attach_storage: storage");
    if (s.read_block == null) return common.nullPtr(tag, "attach_storage: read_block");
    if (s.write_block == null) return common.nullPtr(tag, "attach_storage: write_block");
    if (s.get_capacity == null) return common.nullPtr(tag, "attach_storage: get_capacity");
    if (s.get_inquiry == null) return common.nullPtr(tag, "attach_storage: get_inquiry");
    pmsc.attach(&g_usb_pmsc_state_slot.ptr().*, s);
    common.logInfo(tag, "storage attached");
    return common.ok;
}

pub fn ra8_usb_pmsc_init(speed: u8) u16 {
    if (speed != pmsc.speed_fs and speed != pmsc.speed_hs) return common.err_invalid_arg;
    const usb_err = ra8_usb_device_init(speed);
    if (usb_err != common.ok) {
        common.logErrorVal(tag, "ra8_usb_device_init failed", usb_err);
        return err_hw_init_failed;
    }
    pmsc.resetForInit(&g_usb_pmsc_state_slot.ptr().*, speed);
    const mp = pmsc.bulkMaxPacket(speed);
    _ = ra8_usb_configure_endpoint(speed, pipe_bulk_in, ep_bulk_in, ep_dir_in, ep_type_bulk, mp);
    _ = ra8_usb_configure_endpoint(speed, pipe_bulk_out, ep_bulk_out, ep_dir_out, ep_type_bulk, mp);
    common.logInfoVal(tag, "device-MSC ready", speed);
    return common.ok;
}

pub fn ra8_usb_pmsc_close() u16 {
    if (!g_usb_pmsc_state_slot.ptr().*.initialized) return common.err_invalid_state;
    const speed = g_usb_pmsc_state_slot.ptr().*.speed;
    _ = ra8_usb_device_attach(speed, false);
    const err = ra8_usb_device_deinit(speed);
    pmsc.markClosed(&g_usb_pmsc_state_slot.ptr().*);
    return err;
}
