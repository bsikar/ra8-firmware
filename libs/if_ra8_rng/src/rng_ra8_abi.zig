//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for `fw_if_rng_ra8.h`: binds the neutral `fw_if_rng` vtable
//! to `ra8_hal`'s RSIP TRNG functions (`ra8_rsip_get_backend`,
//! `ra8_rsip_trng_read`).

const adapter = @import("rng_adapter");
const fw_rng = @import("fw_if_api").rng;
const hal = @import("ra8_hal").abi;

pub const Iface = fw_rng.Iface;

pub const Rng = fw_rng.Rng;


const Hal = struct {
    pub fn getBackend(_: Hal, op: u8) u8 {
        return hal.ra8_rsip_get_backend(op);
    }
    pub fn trngRead(_: Hal, buf: [*]u8, len: u32) u16 {
        return hal.ra8_rsip_trng_read(buf, len);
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
    return fw_rng.bind(rng, &iface, null);
}
