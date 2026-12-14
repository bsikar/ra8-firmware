//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package surface for `libs/if`: exposes all peripheral facades
//! and shared filesystem ABI types without exporting C ABI symbols.

pub const err = @import("internal/root.zig");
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
        stat: ?*const fn (?*anyopaque, [*:0]const u8, *core.Stat) callconv(.c) Err,
        listdir: ?*const fn (?*anyopaque, [*:0]const u8, u32, core.ListFn, ?*anyopaque, *u32, *bool) callconv(.c) Err,
        dir_open: ?*const fn (?*anyopaque, [*:0]const u8, ?*anyopaque, u32) callconv(.c) Err,
        dir_next: ?*const fn (?*anyopaque, ?*anyopaque, *core.DirentValue, *bool) callconv(.c) Err,
        dir_close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Err,
        mkdir: ?*const fn (?*anyopaque, [*:0]const u8) callconv(.c) Err,
        unlink: ?*const fn (?*anyopaque, [*:0]const u8) callconv(.c) Err,
        rmdir: ?*const fn (?*anyopaque, [*:0]const u8) callconv(.c) Err,
        rename: ?*const fn (?*anyopaque, [*:0]const u8, [*:0]const u8, bool) callconv(.c) Err,
        space: ?*const fn (?*anyopaque, *core.Space) callconv(.c) Err,
    };

    pub const StreamIface = extern struct {
        open: ?*const fn (?*anyopaque, [*:0]const u8, u8, ?*anyopaque, u32) callconv(.c) Err,
        read: ?*const fn (?*anyopaque, ?*anyopaque, [*]u8, u32, *u32) callconv(.c) Err,
        write: ?*const fn (?*anyopaque, ?*anyopaque, [*]const u8, u32, *u32) callconv(.c) Err,
        seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) callconv(.c) Err,
        tell: ?*const fn (?*anyopaque, ?*anyopaque, *u64) callconv(.c) Err,
        size: ?*const fn (?*anyopaque, ?*anyopaque, *u64) callconv(.c) Err,
        sync: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Err,
        close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Err,
    };

    pub const ValidateFn = ?*const fn (?*anyopaque, *File) callconv(.c) Err;

    pub const TransactionIface = extern struct {
        begin: ?*const fn (?*anyopaque, ?*anyopaque, u32, [*:0]const u8, u8) callconv(.c) Err,
        commit: ?*const fn (?*anyopaque, ?*anyopaque, ValidateFn, ?*anyopaque) callconv(.c) Err,
        abort: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Err,
    };

    pub const Namespace = extern struct { iface: ?*const NamespaceIface, ctx: ?*anyopaque };
    pub const StreamPort = extern struct { iface: ?*const StreamIface, ctx: ?*anyopaque };
    pub const TransactionPort = extern struct { iface: ?*const TransactionIface, ctx: ?*anyopaque };

    pub const Fs = extern struct {
        caps: core.Caps,
        ns: Namespace,
        stream: StreamPort,
        txn: TransactionPort,
        bound: bool,
    };

    pub const File = extern struct {
        fs: ?*const Fs,
        state: ?*anyopaque,
        flags: u8,
        dirty: bool,
        open: bool,
    };

    pub const Dir = extern struct {
        fs: ?*const Fs,
        state: ?*anyopaque,
        open: bool,
    };

    pub const Transaction = extern struct {
        fs: ?*const Fs,
        state: ?*anyopaque,
        policy: u8,
        active: bool,
        file: File,
    };

    pub const abi = struct {
        pub extern fn fw_fs_bind(
            out: *Fs,
            namespace_iface: *const NamespaceIface,
            stream_iface: *const StreamIface,
            transaction_iface: *const TransactionIface,
            ctx: ?*anyopaque,
            caps: *const core.Caps,
        ) callconv(.c) Err;
        pub extern fn fw_fs_close(file: *File) callconv(.c) Err;
    };
};

pub const abi = struct {
    pub extern fn fw_clock_bind(clk: ?*anyopaque, iface: ?*const anyopaque, ctx: ?*anyopaque) callconv(.c) u16;
    pub extern fn fw_timer_bind(tmr: ?*anyopaque, iface: ?*const anyopaque, ctx: ?*anyopaque) callconv(.c) u16;
    pub extern fn fw_pwm_bind(pwm: ?*anyopaque, iface: ?*const anyopaque, ctx: ?*anyopaque) callconv(.c) u16;
};
