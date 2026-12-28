//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the PMSC SCSI handlers (RA8FW-594), kept for the C coverage
//! suite. g_usb_pmsc_state is defined in usb_pmsc.zig (RA8FW-756); the logic
//! is in internal/usb_pmsc_scsi.zig.

const scsi = @import("internal/usb_pmsc_scsi.zig");

inline fn g_usb_pmsc_state_ptr() *scsi.State {
    return @ptrCast(@alignCast(@import("usb_pmsc.zig").g_usb_pmsc_state_slot.ptr()));
}

comptime {
    const host = @sizeOf(usize) == 8;
    if (host and @sizeOf(scsi.State) != 80) @compileError("ra8_usb_pmsc_state_data_t is 80 bytes on host");
    if (host and @offsetOf(scsi.State, "cbw_cdb") != 58) @compileError("cbw_cdb sits at +58 on host");
    if (host and @offsetOf(scsi.Storage, "ctx") != 32) @compileError("storage.ctx sits at +32 on host");
}

pub fn handleInquiry(buf: [*]u8, capacity: u32, out_len: *u32) u16 {
    return scsi.inquiry(&g_usb_pmsc_state_ptr().*.storage, buf, capacity, out_len);
}

pub fn handleReadCapacity(buf: [*]u8, capacity: u32, out_len: *u32) u16 {
    return scsi.readCapacity(&g_usb_pmsc_state_ptr().*.storage, buf, capacity, out_len);
}

pub fn handleRequestSense(buf: [*]u8, capacity: u32, out_len: *u32) u16 {
    return scsi.requestSense(buf, capacity, out_len);
}

pub fn handleModeSense(buf: [*]u8, capacity: u32, out_len: *u32) u16 {
    return scsi.modeSense(buf, capacity, out_len);
}

pub fn handleRead10(buf: [*]u8, capacity: u32, out_len: *u32) u16 {
    return scsi.read10(&g_usb_pmsc_state_ptr().*.storage, &g_usb_pmsc_state_ptr().*.cbw_cdb, buf, capacity, out_len);
}

pub fn handleWrite10(buf: ?[*]const u8, out_len: *u32) u16 {
    // Legacy 2-arg seam kept for tests/usb caller; overflow check still enforced.
    var empty: [1]u8 = .{0};
    return scsi.write10(&g_usb_pmsc_state_ptr().*.storage, &g_usb_pmsc_state_ptr().*.cbw_cdb, buf orelse &empty, if (buf == null) 0 else @import("std").math.maxInt(u32), out_len);
}
