//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for USB host Mass Storage Class driver.

const common = @import("hal_common.zig");
const hw_bulk = @import("hw_usb_host_bulk.zig");
const hmsc = @import("internal/usb_hmsc.zig");

const tag = "USBHMSC";

inline fn ra8_usb_host_init(_p0: u8) u16 {
    const target = @import("usb_irq.zig").ra8_usb_host_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_usb_host_deinit(_p0: u8) u16 {
    const target = @import("usb_irq.zig").ra8_usb_host_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_usb_host_set_uact(_p0: u8, _p1: bool) u16 {
    const target = @import("usb_irq.zig").ra8_usb_host_set_uact;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}

pub const g_usb_hmsc_state_slot = common.SharedExternVar(hmsc.HmscState, "g_usb_hmsc_state", .{});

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
        return hw_bulk.bulkOut(speed, pipe, data, len);
    }
    pub fn bulkIn(_: Ops, speed: u8, pipe: u8, buf: ?[*]u8, max_len: u16, out_rx: ?*u16) u16 {
        return hw_bulk.bulkIn(speed, pipe, buf, max_len, out_rx);
    }
    pub const infoVal = common.Log(tag).infoVal;
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
};

pub fn ra8_usb_hmsc_build_cbw(
    target_lun: u8,
    data_transfer_length: u32,
    data_in: bool,
    cdb: ?[*]const u8,
    cdb_len: u8,
    out_cbw: ?[*]u8,
) u16 {
    return hmsc.buildCbw(Ops{}, &g_usb_hmsc_state_slot.ptr().*, target_lun, data_transfer_length, data_in, cdb, cdb_len, out_cbw);
}
pub fn ra8_usb_hmsc_decode_csw(csw: ?[*]const u8, expected_tag: u32, out_status: ?*u8) u16 {
    return hmsc.decodeCsw(Ops{}, csw, expected_tag, out_status);
}
pub fn ra8_usb_hmsc_init(speed: u8) u16 {
    return hmsc.init(Ops{}, &g_usb_hmsc_state_slot.ptr().*, speed);
}
pub fn ra8_usb_hmsc_close() u16 {
    return hmsc.close(Ops{}, &g_usb_hmsc_state_slot.ptr().*);
}
pub fn ra8_usb_hmsc_attach_callback(on_attach: ?hmsc.AttachFn, ctx: ?*anyopaque) u16 {
    return hmsc.attachCallback(&g_usb_hmsc_state_slot.ptr().*, on_attach, ctx);
}
pub fn ra8_usb_hmsc_inquiry(target_lun: u8, response: ?*hmsc.InquiryResponse) u16 {
    return hmsc.inquiry(Ops{}, &g_usb_hmsc_state_slot.ptr().*, target_lun, response);
}
pub fn ra8_usb_hmsc_read_capacity(target_lun: u8, block_count: ?*u32, block_size: ?*u32) u16 {
    return hmsc.readCapacity(Ops{}, &g_usb_hmsc_state_slot.ptr().*, target_lun, block_count, block_size);
}
pub fn ra8_usb_hmsc_read10(target_lun: u8, lba: u32, block_count: u16, out_buf: ?[*]u8) u16 {
    return hmsc.read10(Ops{}, &g_usb_hmsc_state_slot.ptr().*, target_lun, lba, block_count, out_buf);
}
pub fn ra8_usb_hmsc_write10(target_lun: u8, lba: u32, block_count: u16, in_buf: ?[*]const u8) u16 {
    return hmsc.write10(Ops{}, &g_usb_hmsc_state_slot.ptr().*, target_lun, lba, block_count, in_buf);
}
