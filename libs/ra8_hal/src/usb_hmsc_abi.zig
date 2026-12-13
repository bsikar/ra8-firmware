//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for USB host Mass Storage Class driver (was ra8_usb_hmsc.c).

const common = @import("abi_common.zig");
const hmsc = @import("internal/usb_hmsc.zig");

const tag = "USBHMSC";

extern fn ra8_usb_host_init(speed: u8) u16;
extern fn ra8_usb_host_deinit(speed: u8) u16;
extern fn ra8_usb_host_set_uact(speed: u8, enable: bool) u16;
extern fn ra8_usb_host_bulk_out(speed: u8, pipe: u8, data: ?[*]const u8, len: u16) u16;
extern fn ra8_usb_host_bulk_in(speed: u8, pipe: u8, buf: ?[*]u8, max_len: u16, out_rx: ?*u16) u16;

export var g_usb_hmsc_state: hmsc.HmscState = .{};

const Ops = struct {
    pub fn hostInit(_: Ops, speed: u8) u16 {
        return ra8_usb_host_init(speed);
    }
    pub fn hostDeinit(_: Ops, speed: u8) u16 {
        return ra8_usb_host_deinit(speed);
    }
    pub fn hostSetUact(_: Ops, speed: u8, en: bool) u16 {
        return ra8_usb_host_set_uact(speed, en);
    }
    pub fn bulkOut(_: Ops, speed: u8, pipe: u8, data: ?[*]const u8, len: u16) u16 {
        return ra8_usb_host_bulk_out(speed, pipe, data, len);
    }
    pub fn bulkIn(_: Ops, speed: u8, pipe: u8, buf: ?[*]u8, max_len: u16, out_rx: ?*u16) u16 {
        return ra8_usb_host_bulk_in(speed, pipe, buf, max_len, out_rx);
    }
    pub fn infoVal(_: Ops, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_info_val(tag, msg, val);
    }
    pub fn err(_: Ops, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn errVal(_: Ops, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_error_val(tag, msg, val);
    }
};

export fn ra8_usb_hmsc_build_cbw(
    target_lun: u8,
    data_transfer_length: u32,
    data_in: bool,
    cdb: ?[*]const u8,
    cdb_len: u8,
    out_cbw: ?[*]u8,
) u16 {
    return hmsc.buildCbw(Ops{}, &g_usb_hmsc_state, target_lun, data_transfer_length, data_in, cdb, cdb_len, out_cbw);
}
export fn ra8_usb_hmsc_decode_csw(csw: ?[*]const u8, expected_tag: u32, out_status: ?*u8) u16 {
    return hmsc.decodeCsw(Ops{}, csw, expected_tag, out_status);
}
export fn ra8_usb_hmsc_init(speed: u8) u16 {
    return hmsc.init(Ops{}, &g_usb_hmsc_state, speed);
}
export fn ra8_usb_hmsc_close() u16 {
    return hmsc.close(Ops{}, &g_usb_hmsc_state);
}
export fn ra8_usb_hmsc_attach_callback(on_attach: ?hmsc.AttachFn, ctx: ?*anyopaque) u16 {
    return hmsc.attachCallback(&g_usb_hmsc_state, on_attach, ctx);
}
export fn ra8_usb_hmsc_inquiry(target_lun: u8, response: ?*hmsc.InquiryResponse) u16 {
    return hmsc.inquiry(Ops{}, &g_usb_hmsc_state, target_lun, response);
}
export fn ra8_usb_hmsc_read_capacity(target_lun: u8, block_count: ?*u32, block_size: ?*u32) u16 {
    return hmsc.readCapacity(Ops{}, &g_usb_hmsc_state, target_lun, block_count, block_size);
}
export fn ra8_usb_hmsc_read10(target_lun: u8, lba: u32, block_count: u16, out_buf: ?[*]u8) u16 {
    return hmsc.read10(Ops{}, &g_usb_hmsc_state, target_lun, lba, block_count, out_buf);
}
export fn ra8_usb_hmsc_write10(target_lun: u8, lba: u32, block_count: u16, in_buf: ?[*]const u8) u16 {
    return hmsc.write10(Ops{}, &g_usb_hmsc_state, target_lun, lba, block_count, in_buf);
}
