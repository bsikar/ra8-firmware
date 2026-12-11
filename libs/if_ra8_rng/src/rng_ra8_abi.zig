//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for `fw_if_rng_ra8.h`: binds the neutral `fw_if_rng` vtable
//! to `ra8_hal`'s RSIP TRNG functions (`ra8_rsip_get_backend`,
//! `ra8_rsip_trng_read`).

const adapter = @import("rng_adapter");

pub const Iface = extern struct {
    fill: *const fn (ctx: ?*anyopaque, out: ?[*]u8, len: usize) callconv(.c) u16,
    ready: *const fn (ctx: ?*anyopaque, out_ready: ?*bool) callconv(.c) u16,
};

pub const Rng = opaque {};

extern fn ra8_rsip_get_backend(op: u8) callconv(.c) u8;
extern fn ra8_rsip_trng_read(buf: ?[*]u8, len: u32) callconv(.c) u16;
extern fn fw_rng_bind(rng: ?*Rng, iface: ?*const Iface, ctx: ?*anyopaque) callconv(.c) u16;

const Hal = struct {
    pub fn getBackend(_: Hal, op: u8) u8 {
        return ra8_rsip_get_backend(op);
    }
    pub fn trngRead(_: Hal, buf: [*]u8, len: u32) u16 {
        return ra8_rsip_trng_read(buf, len);
    }
};

fn opFill(_: ?*anyopaque, out: ?[*]u8, len: usize) callconv(.c) u16 {
    return adapter.fill(Hal{}, out, len);
}

fn opReady(_: ?*anyopaque, out_ready: ?*bool) callconv(.c) u16 {
    return adapter.ready(Hal{}, out_ready);
}

const iface: Iface = .{
    .fill = &opFill,
    .ready = &opReady,
};

pub export fn fw_rng_ra8_iface() callconv(.c) *const Iface {
    return &iface;
}

pub export fn fw_rng_ra8_bind(rng: ?*Rng) callconv(.c) u16 {
    return fw_rng_bind(rng, &iface, null);
}
