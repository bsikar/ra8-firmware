//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package surface for `libs/core/if`: exposes all peripheral facades
//! and shared filesystem ABI types without exporting ABI symbols.

pub const err = @import("internal/root.zig");
pub const err_mod = @import("error.zig");
pub const Error = err_mod.Error;
pub const vfs = @import("vfs.zig");
pub const Vfs = vfs.Vfs;
pub const path = @import("internal/path.zig");
pub const clock = @import("internal/clock.zig");
pub const dma = @import("internal/dma.zig");
pub const gpio = @import("internal/gpio.zig");
pub const i2c = @import("internal/i2c.zig");
pub const pwm = @import("internal/pwm.zig");
pub const rng = @import("internal/rng.zig");
pub const spi = @import("internal/spi.zig");
pub const timer = @import("internal/timer.zig");
pub const uart = @import("internal/uart.zig");

pub const fs = struct {
    pub const core = @import("internal/root.zig");
    pub const Err = core.Err;

    pub const NamespaceIface = extern struct {
        stat: ?*const fn (?*anyopaque, [*:0]const u8, *core.Stat) callconv(.c) Err = null,
        listdir: ?*const fn (?*anyopaque, [*:0]const u8, u32, core.ListFn, ?*anyopaque, *u32, *bool) callconv(.c) Err = null,
        dir_open: ?*const fn (?*anyopaque, [*:0]const u8, ?*anyopaque, u32) callconv(.c) Err = null,
        dir_next: ?*const fn (?*anyopaque, ?*anyopaque, *core.DirentValue, *bool) callconv(.c) Err = null,
        dir_close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Err = null,
        mkdir: ?*const fn (?*anyopaque, [*:0]const u8) callconv(.c) Err = null,
        unlink: ?*const fn (?*anyopaque, [*:0]const u8) callconv(.c) Err = null,
        rmdir: ?*const fn (?*anyopaque, [*:0]const u8) callconv(.c) Err = null,
        rename: ?*const fn (?*anyopaque, [*:0]const u8, [*:0]const u8, bool) callconv(.c) Err = null,
        space: ?*const fn (?*anyopaque, *core.Space) callconv(.c) Err = null,
    };

    pub const StreamIface = extern struct {
        open: ?*const fn (?*anyopaque, [*:0]const u8, u8, ?*anyopaque, u32) callconv(.c) Err = null,
        read: ?*const fn (?*anyopaque, ?*anyopaque, [*]u8, u32, *u32) callconv(.c) Err = null,
        write: ?*const fn (?*anyopaque, ?*anyopaque, [*]const u8, u32, *u32) callconv(.c) Err = null,
        seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) callconv(.c) Err = null,
        tell: ?*const fn (?*anyopaque, ?*anyopaque, *u64) callconv(.c) Err = null,
        size: ?*const fn (?*anyopaque, ?*anyopaque, *u64) callconv(.c) Err = null,
        sync: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Err = null,
        close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Err = null,
    };

    pub const ValidateFn = ?*const fn (?*anyopaque, *File) callconv(.c) Err;

    pub const TransactionIface = extern struct {
        begin: ?*const fn (?*anyopaque, ?*anyopaque, u32, [*:0]const u8, u8) callconv(.c) Err = null,
        write: ?*const fn (?*anyopaque, ?*anyopaque, [*]const u8, u32, *u32) callconv(.c) Err = null,
        seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) callconv(.c) Err = null,
        validate: ?*const fn (?*anyopaque, ?*anyopaque, ValidateFn, ?*anyopaque) callconv(.c) Err = null,
        commit: ?*const fn (?*anyopaque, ?*anyopaque, *bool) callconv(.c) Err = null,
        abort: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Err = null,
    };

    pub const Namespace = extern struct {
        iface: ?*const NamespaceIface = null,
        ctx: ?*anyopaque = null,
        caps: core.Caps = .{},
    };
    pub const StreamPort = extern struct {
        iface: ?*const StreamIface = null,
        ctx: ?*anyopaque = null,
        caps: core.Caps = .{},
    };
    pub const TransactionPort = extern struct {
        iface: ?*const TransactionIface = null,
        ctx: ?*anyopaque = null,
        caps: core.Caps = .{},
    };

    pub const Fs = extern struct {
        names: Namespace = .{},
        streams: StreamPort = .{},
        transactions: TransactionPort = .{},
        caps: core.Caps = .{},
    };

    pub const File = extern struct {
        iface: ?*const StreamIface = null,
        ctx: ?*anyopaque = null,
        state: ?*anyopaque = null,
        state_bytes: u32 = 0,
        is_open: bool = false,
    };

    pub const Dir = extern struct {
        iface: ?*const NamespaceIface = null,
        ctx: ?*anyopaque = null,
        state: ?*anyopaque = null,
        state_bytes: u32 = 0,
        caps: core.Caps = .{},
        is_open: bool = false,
    };

    pub const Transaction = extern struct {
        iface: ?*const TransactionIface = null,
        ctx: ?*anyopaque = null,
        state: ?*anyopaque = null,
        state_bytes: u32 = 0,
        active: bool = false,
        validated: bool = false,
    };

    pub const abi = struct {
        pub extern fn fw_fs_bind(
            out: ?*Fs,
            namespace_iface: ?*const NamespaceIface,
            stream_iface: ?*const StreamIface,
            transaction_iface: ?*const TransactionIface,
            ctx: ?*anyopaque,
            caps: ?*const core.Caps,
        ) callconv(.c) Err;
        pub extern fn fw_fs_close(file: ?*File) callconv(.c) Err;
    };
};

pub const abi = struct {
    pub extern fn fw_clock_bind(clk: ?*anyopaque, iface: ?*const anyopaque, ctx: ?*anyopaque) callconv(.c) u16;
    pub extern fn fw_timer_bind(tmr: ?*anyopaque, iface: ?*const anyopaque, ctx: ?*anyopaque) callconv(.c) u16;
    pub extern fn fw_pwm_bind(pwm: ?*anyopaque, iface: ?*const anyopaque, ctx: ?*anyopaque) callconv(.c) u16;
};

test "fw_if_api default filesystem vtables initialize all function pointers to null" {
    const testing = @import("std").testing;
    const ns: fs.NamespaceIface = .{};
    const st: fs.StreamIface = .{};
    const tx: fs.TransactionIface = .{};
    try testing.expect(ns.stat == null and ns.mkdir == null);
    try testing.expect(st.open == null and st.read == null and st.close == null);
    try testing.expect(tx.begin == null and tx.commit == null and tx.abort == null);
}
