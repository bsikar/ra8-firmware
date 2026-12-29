//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig interface facade for `fw_uart`: the `fw_uart` facade exported to C.
//!
//! Everything chip-specific lives behind `fw_uart_iface`, so what is left
//! here is small on purpose: reject a malformed request, refuse an unbound
//! handle, and call the binding. UART indexes are a board fact, so the
//! membrane does not range-check them; the binding owns that and answers
//! `err_not_found` for one it does not carry. The line description is
//! the one thing the membrane refuses on its own account: a zero baud is not
//! a baud rate, and a zeroed `fw_uart_config` is the shape a caller gets by
//! forgetting to fill one in.

const std = @import("std");
const core = @import("root.zig");

const Err = core.Err;

/// `fw_uart_data_bits`, `u8`-backed as the header declares it.
pub const DataBits = struct {
    pub const none: u8 = 0;
    pub const seven: u8 = 1;
    pub const eight: u8 = 2;
    pub const count: u8 = 3;
};

/// `fw_uart_parity`, `u8`-backed as the header declares it.
pub const Parity = struct {
    pub const none: u8 = 0;
    pub const even: u8 = 1;
    pub const odd: u8 = 2;
    pub const count: u8 = 3;
};

/// `fw_uart_stop_bits`, `u8`-backed as the header declares it.
pub const StopBits = struct {
    pub const none: u8 = 0;
    pub const one: u8 = 1;
    pub const two: u8 = 2;
    pub const count: u8 = 3;
};

/// Baud, width, parity and stop bits.
pub const Config = extern struct {
    baud: u32 = 0,
    data_bits: u8 = 0,
    parity: u8 = 0,
    stop_bits: u8 = 0,
};

/// The narrow ops struct a chip-and-board binding fills.
pub const Iface = extern struct {
    configure: ?*const fn (?*anyopaque, u8, Config) Err,
    write: ?*const fn (?*anyopaque, u8, ?[*]const u8, usize) Err,
    read: ?*const fn (?*anyopaque, u8, ?[*]u8, usize, ?*usize) Err,
};

/// The caller-owned binding handle.
pub const Uart = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
    bound: bool = false,
};

// The header pins the config's numeric width and the handle's flag to plain C
// u32/u8 and C bool; both are load-bearing for the layouts above.
comptime {
    std.debug.assert(@sizeOf(Config) == 8);
    std.debug.assert(@sizeOf(bool) == 1);
}

/// Whether a line description names fields this contract enumerates. A zero
/// baud is refused along with anything past the last enumerator of each
/// field; parity's `none` is a real answer and is not a rejection.
fn cfgValid(cfg: Config) bool {
    const baud_ok = cfg.baud != 0;
    const width_ok = cfg.data_bits != DataBits.none and cfg.data_bits < DataBits.count;
    const parity_ok = cfg.parity < Parity.count;
    const stop_ok = cfg.stop_bits != StopBits.none and cfg.stop_bits < StopBits.count;
    return baud_ok and width_ok and parity_ok and stop_ok;
}

const Resolved = union(enum) {
    ok: struct { handle: *const Uart, ops: *const Iface },
    err: Err,
};

/// Common entry guard: bound handle and intact vtable.
fn resolve(uart: ?*const Uart) Resolved {
    const handle = uart orelse return .{ .err = core.err_invalid_arg };
    if (!handle.bound) return .{ .err = core.err_not_initialized };
    const ops = handle.iface orelse return .{ .err = core.err_invalid_state };
    return .{ .ok = .{ .handle = handle, .ops = ops } };
}

pub fn bind(uart: ?*Uart, iface: ?*const Iface, ctx: ?*anyopaque) Err {
    const handle = uart orelse return core.err_invalid_arg;
    const ops = iface orelse return core.err_invalid_arg;
    // A NULL op is a malformed binding, not a declined capability: a binding
    // that cannot receive says so from read, not by leaving it unset.
    if (ops.configure == null or ops.write == null or ops.read == null) {
        return core.err_invalid_arg;
    }
    handle.iface = ops;
    handle.ctx = ctx;
    handle.bound = true;
    return core.ok;
}

pub fn configure(uart: ?*const Uart, uart_index: u8, cfg: Config) Err {
    if (!cfgValid(cfg)) return core.err_invalid_arg;

    const r = switch (resolve(uart)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.configure orelse return core.err_invalid_state;
    return op(r.handle.ctx, uart_index, cfg);
}

pub fn write(uart: ?*const Uart, uart_index: u8, bytes: ?[*]const u8, len: usize) Err {
    // A zero-byte write asks for nothing; it is satisfied without waking the
    // peripheral, and `bytes` may be NULL because nothing is read.
    if (len == 0) return core.ok;
    const buffer = bytes orelse return core.err_invalid_arg;

    const r = switch (resolve(uart)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.write orelse return core.err_invalid_state;
    return op(r.handle.ctx, uart_index, buffer, len);
}

pub fn read(uart: ?*const Uart, uart_index: u8, out: ?[*]u8, len: usize, out_count: ?*usize) Err {
    const count_out = out_count orelse return core.err_invalid_arg;
    count_out.* = 0;
    // A zero-capacity poll asks for nothing; ok with a zero count.
    if (len == 0) return core.ok;
    const buffer = out orelse return core.err_invalid_arg;

    const r = switch (resolve(uart)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.read orelse return core.err_invalid_state;

    var count: usize = 0;
    const err = op(r.handle.ctx, uart_index, buffer, len, &count);
    if (err != core.ok) return err;
    // A count above the capacity is a lying binding, not a big read.
    if (count > len) return core.err_invalid_state;
    count_out.* = count;
    return core.ok;
}

test "bind rejects a null handle, a null ops struct or an incomplete ops struct" {
    var uart: Uart = .{};
    try std.testing.expectEqual(err_invalid_arg, abi.bind(null, &fake_ops, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&uart, null, null));
    try std.testing.expect(!uart.bound);

    const no_configure = Iface{ .configure = null, .write = fakeWrite, .read = fakeRead };
    const no_write = Iface{ .configure = fakeConfigure, .write = null, .read = fakeRead };
    const no_read = Iface{ .configure = fakeConfigure, .write = fakeWrite, .read = null };
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&uart, &no_configure, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&uart, &no_write, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&uart, &no_read, null));
    try std.testing.expect(!uart.bound);
}

test "an unbound handle refuses configure, write and read" {
    const uart: Uart = .{};
    try std.testing.expectEqual(err_not_initialized, abi.configure(&uart, 0, line_115200));
    var byte: u8 = 0;
    try std.testing.expectEqual(
        err_not_initialized,
        abi.write(&uart, 0, @as([*]const u8, @ptrCast(&byte)), 1),
    );
    var buffer: [8]u8 = @splat(0);
    var count: usize = 9;
    try std.testing.expectEqual(err_not_initialized, abi.read(&uart, 0, &buffer, 8, &count));
    try std.testing.expectEqual(@as(usize, 0), count);

    // A zero-capacity poll is the same no-op a zero-length write is: ok with
    // a zero count, unbound handle or not, because it wakes nothing.
    count = 9;
    try std.testing.expectEqual(ok, abi.read(&uart, 0, null, 0, &count));
    try std.testing.expectEqual(@as(usize, 0), count);
}

test "configure refuses a zero baud, a zeroed cfg and an out-of-range field" {
    var uart = bound();
    var bad = line_115200;
    bad.baud = 0;
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&uart, 0, bad));

    const zeroed = Config{ .baud = 0, .data_bits = 0, .parity = 0, .stop_bits = 0 };
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&uart, 0, zeroed));

    var bad_width = line_115200;
    bad_width.data_bits = 9;
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&uart, 0, bad_width));

    var bad_parity = line_115200;
    bad_parity.parity = 9;
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&uart, 0, bad_parity));

    var bad_stop = line_115200;
    bad_stop.stop_bits = 9;
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&uart, 0, bad_stop));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "configure carries the instance and the line through to the binding" {
    var uart = bound();
    try std.testing.expectEqual(ok, abi.configure(&uart, 1, line_115200));
    try std.testing.expectEqual(@as(u8, 1), fake.last_uart);
    try std.testing.expectEqual(@as(u32, 115_200), fake.last_cfg.baud);
    try std.testing.expectEqual(@as(u8, abi.DataBits.eight), fake.last_cfg.data_bits);
    try std.testing.expectEqual(@as(u8, abi.Parity.none), fake.last_cfg.parity);
    try std.testing.expectEqual(@as(u8, abi.StopBits.one), fake.last_cfg.stop_bits);

    fake.configure_err = err_not_found;
    try std.testing.expectEqual(err_not_found, abi.configure(&uart, 9, line_115200));
}

test "a zero-byte write is a no-op that does not wake the binding" {
    var uart = bound();
    try std.testing.expectEqual(ok, abi.write(&uart, 0, null, 0));
    try std.testing.expectEqual(ok, abi.write(&uart, 0, undefined, 0));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "a null buffer with a nonzero length is refused before the binding" {
    var uart = bound();
    try std.testing.expectEqual(err_invalid_arg, abi.write(&uart, 0, null, 8));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "write carries the bytes through to the binding" {
    var uart = bound();
    const payload = "hello";
    try std.testing.expectEqual(ok, abi.write(&uart, 0, payload, payload.len));
    try std.testing.expectEqual(@as(u32, 1), fake.calls);
    try std.testing.expectEqual(@as(u8, 0), fake.last_uart);
    try std.testing.expectEqual(@as(usize, 5), fake.sent_len);
    try std.testing.expectEqualStrings("hello", fake.sent[0..5]);

    fake.write_err = err_busy;
    try std.testing.expectEqual(err_busy, abi.write(&uart, 0, payload, payload.len));
}

test "read with no out_count is refused before the binding" {
    var uart = bound();
    var buffer: [8]u8 = @splat(0);
    try std.testing.expectEqual(err_invalid_arg, abi.read(&uart, 0, &buffer, 8, null));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "read reports what arrived, including a quiet line" {
    var uart = bound();
    var buffer: [8]u8 = @splat(0);
    var count: usize = 9;
    try std.testing.expectEqual(ok, abi.read(&uart, 0, &buffer, buffer.len, &count));
    try std.testing.expectEqual(@as(usize, 2), count);
    try std.testing.expectEqualStrings("rx", buffer[0..2]);

    fake.rx_len = 0;
    count = 9;
    try std.testing.expectEqual(ok, abi.read(&uart, 0, &buffer, buffer.len, &count));
    try std.testing.expectEqual(@as(usize, 0), count);

    fake.read_err = err_busy;
    try std.testing.expectEqual(err_busy, abi.read(&uart, 0, &buffer, buffer.len, &count));
}

test "a count above the buffer's capacity is a lying binding, refused" {
    var uart = bound();
    var buffer: [8]u8 = @splat(0);
    var count: usize = 0;
    fake.lie_count = true;
    try std.testing.expectEqual(err_invalid_state, abi.read(&uart, 0, &buffer, buffer.len, &count));
    try std.testing.expectEqual(@as(usize, 0), count);
}

const abi = @This();

const ok = core.ok;
const err_invalid_arg = core.err_invalid_arg;
const err_not_found = core.err_not_found;
const err_not_initialized = core.err_not_initialized;
const err_invalid_state = core.err_invalid_state;
const err_busy = core.err_busy;

const line_115200 = Config{
    .baud = 115_200,
    .data_bits = abi.DataBits.eight,
    .parity = abi.Parity.none,
    .stop_bits = abi.StopBits.one,
};

/// What the fake binding was asked, so a vector can assert on it.
const Fake = struct {
    last_uart: u8 = 0,
    last_cfg: Config = .{ .baud = 0, .data_bits = 0, .parity = 0, .stop_bits = 0 },
    sent: [16]u8 = @splat(0),
    sent_len: usize = 0,
    rx: [4]u8 = .{ 'r', 'x', 0, 0 },
    rx_len: usize = 2,
    configure_err: u16 = ok,
    write_err: u16 = ok,
    read_err: u16 = ok,
    lie_count: bool = false,
    calls: u32 = 0,
};

var fake: Fake = .{};

fn fakeConfigure(ctx: ?*anyopaque, uart: u8, cfg: Config) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_uart = uart;
    state.last_cfg = cfg;
    return state.configure_err;
}

fn fakeWrite(ctx: ?*anyopaque, uart: u8, bytes: ?[*]const u8, len: usize) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_uart = uart;
    if (state.write_err != ok) return state.write_err;
    if (bytes) |buf| {
        for (0..len) |i| {
            if (i < state.sent.len) state.sent[i] = buf[i];
        }
        state.sent_len = @min(len, state.sent.len);
    }
    return ok;
}

fn fakeRead(ctx: ?*anyopaque, uart: u8, out: ?[*]u8, len: usize, out_count: ?*usize) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_uart = uart;
    if (state.read_err != ok) return state.read_err;
    const n = @min(len, state.rx_len);
    if (out) |buf| {
        for (0..n) |i| buf[i] = state.rx[i];
    }
    out_count.?.* = if (state.lie_count) len + 1 else n;
    return ok;
}

const fake_ops = Iface{ .configure = fakeConfigure, .write = fakeWrite, .read = fakeRead };

fn bound() Uart {
    fake = .{};
    var uart: Uart = .{};
    std.debug.assert(abi.bind(&uart, &fake_ops, &fake) == ok);
    return uart;
}
