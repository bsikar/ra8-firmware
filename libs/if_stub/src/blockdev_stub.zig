//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Proof/host stub binding for `fw_if.blockdev.{Device, Iface, Caps}`.

const fw_if = @import("fw_if");

pub const bd = fw_if.blockdev;

const err_invalid_arg: u16 = 0x103;
const default_block_count: u32 = 8;

fn stubRead(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) callconv(.c) u16 {
    _ = ctx;
    _ = lba;
    if (count == 0) return bd.err_ok;
    const out = buf orelse return bd.err_null_ptr;
    const bytes: usize = @as(usize, count) * bd.block_bytes;
    @memset(out[0..bytes], bd.erase_value_ones);
    return bd.err_ok;
}

fn stubWrite(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) callconv(.c) u16 {
    _ = ctx;
    _ = lba;
    if (count > 0 and buf == null) return bd.err_null_ptr;
    return bd.err_ok;
}

fn stubErase(ctx: ?*anyopaque, lba: u32, count: u32) callconv(.c) u16 {
    _ = ctx;
    _ = lba;
    _ = count;
    return bd.err_ok;
}

fn stubGetCaps(ctx: ?*const anyopaque, out: ?*bd.Caps) callconv(.c) u16 {
    _ = ctx;
    const caps = out orelse return bd.err_null_ptr;
    caps.* = .{
        .block_count = default_block_count,
        .erase_unit_blocks = 1,
        .program_size_bytes = bd.block_bytes,
        .logical_block_bytes = bd.block_bytes,
        .erase_value = bd.erase_value_ones,
        .must_erase_before_write = false,
        .read_only = false,
    };
    return bd.err_ok;
}

fn stubSync(ctx: ?*anyopaque) callconv(.c) u16 {
    _ = ctx;
    return bd.err_ok;
}

pub const iface: bd.Iface = .{
    .read = &stubRead,
    .write = &stubWrite,
    .erase = &stubErase,
    .get_caps = &stubGetCaps,
    .sync = &stubSync,
};

pub fn device() bd.Device {
    return .{ .iface = &iface, .ctx = null };
}

pub export fn fw_blockdev_stub_iface() callconv(.c) *const bd.Iface {
    return &iface;
}

pub export fn fw_blockdev_stub_bind(out: ?*bd.Device) callconv(.c) u16 {
    const slot = out orelse return err_invalid_arg;
    slot.* = device();
    return bd.err_ok;
}
