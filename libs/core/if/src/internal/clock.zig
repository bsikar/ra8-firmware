//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig interface facade for `fw_clock`: the `fw_clock` facade exported to C.
//!
//! Everything chip-specific lives behind `fw_clock_iface`, so what is left
//! here is small on purpose: reject a malformed request, refuse an unbound
//! handle, call the binding, and refuse a binding answer that cannot be true.
//!
//! That last one is why this file exists rather than the header being the
//! whole port. A rate of zero is not a rate; a binding that answers ok with
//! `*out_hz == 0` has a bug, and a driver that divides by it gets undefined
//! behaviour several frames later in code that is not the buggy code.
//! Catching it at the seam names the call that caused it instead.
//!
//! `fw_clock_require` is the port's only policy, and it is deliberately a
//! comparison rather than a search: raising a shared bus clock is not a
//! portable driver's decision to make.

const std = @import("std");
const core = @import("root.zig");

const Err = core.Err;

/// `fw_clock_module_kind`, `u8`-backed as the header declares it.
pub const ModuleKind = struct {
    pub const none: u8 = 0;
    pub const count: u8 = 20;
};

/// Which block a request is about.
pub const Module = extern struct {
    kind: u8 = 0,
    index: u8 = 0,
};

/// The narrow ops struct a chip-and-board binding fills.
pub const Iface = extern struct {
    rate_for: ?*const fn (?*anyopaque, Module, ?*u32) Err,
    set_gate: ?*const fn (?*anyopaque, Module, bool) Err,
    has_module: ?*const fn (?*anyopaque, Module, ?*bool) Err,
};

/// The caller-owned binding handle.
pub const Clock = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
    bound: bool = false,
};

// The header pins the enum to u8 and the handle to a plain C bool; both
// are load-bearing for the layouts above.
comptime {
    std.debug.assert(@sizeOf(Module) == 2);
    std.debug.assert(@sizeOf(bool) == 1);
}

/// Whether a module names a kind this contract enumerates.
///
/// `module_none` is rejected along with anything past the last
/// enumerator: a zeroed `fw_clock_module` is the shape a caller gets by
/// forgetting to fill one in, and answering it would hide that mistake. The
/// index is not range-checked here: how many instances exist is a board fact,
/// so `has_module` owns it.
fn kindValid(module: Module) bool {
    return module.kind != ModuleKind.none and module.kind < ModuleKind.count;
}

const Resolved = union(enum) {
    ok: struct { handle: *const Clock, ops: *const Iface },
    err: Err,
};

/// Common entry guard: bound handle, enumerated kind, and intact vtable.
fn resolve(clk: ?*const Clock, module: Module) Resolved {
    const handle = clk orelse return .{ .err = core.err_invalid_arg };
    if (!handle.bound) return .{ .err = core.err_not_initialized };
    if (!kindValid(module)) return .{ .err = core.err_invalid_arg };
    const ops = handle.iface orelse return .{ .err = core.err_invalid_state };
    return .{ .ok = .{ .handle = handle, .ops = ops } };
}

pub fn bind(clk: ?*Clock, iface: ?*const Iface, ctx: ?*anyopaque) Err {
    const handle = clk orelse return core.err_invalid_arg;
    const ops = iface orelse return core.err_invalid_arg;
    // A NULL op is a malformed binding, not a declined capability: a binding
    // that cannot gate a module says so from set_gate.
    if (ops.rate_for == null or ops.set_gate == null or ops.has_module == null) {
        return core.err_invalid_arg;
    }
    handle.iface = ops;
    handle.ctx = ctx;
    handle.bound = true;
    return core.ok;
}

pub fn rateFor(clk: ?*const Clock, module: Module, out_hz: ?*u32) Err {
    const out = out_hz orelse return core.err_invalid_arg;
    out.* = 0;

    const r = switch (resolve(clk, module)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.rate_for orelse return core.err_invalid_state;

    var hz: u32 = 0;
    const err = op(r.handle.ctx, module, &hz);
    if (err != core.ok) return err;
    // Zero is not a rate. Refusing here names the buggy binding instead of
    // leaving a division by zero in whichever driver asked.
    if (hz == 0) return core.err_invalid_state;
    out.* = hz;
    return core.ok;
}

pub fn require(
    clk: ?*const Clock,
    module: Module,
    min_hz: u32,
    out_hz: ?*u32,
) Err {
    if (min_hz == 0) {
        // A floor of zero asks nothing; the caller wanted fw_clock_rate_for.
        if (out_hz) |out| out.* = 0;
        return core.err_invalid_arg;
    }
    const out = out_hz orelse return core.err_invalid_arg;

    const err = rateFor(clk, module, out);
    if (err != core.ok) return err;
    // The rate stays written: a driver reports what it found rather than
    // guessing, and the board decides whether to reprogram the tree.
    if (out.* < min_hz) return core.err_not_supported;
    return core.ok;
}

pub fn enable(clk: ?*const Clock, module: Module) Err {
    const r = switch (resolve(clk, module)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.set_gate orelse return core.err_invalid_state;
    return op(r.handle.ctx, module, true);
}

pub fn disable(clk: ?*const Clock, module: Module) Err {
    const r = switch (resolve(clk, module)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.set_gate orelse return core.err_invalid_state;
    return op(r.handle.ctx, module, false);
}

pub fn hasModule(
    clk: ?*const Clock,
    module: Module,
    out_present: ?*bool,
) Err {
    const out = out_present orelse return core.err_invalid_arg;
    out.* = false;

    const r = switch (resolve(clk, module)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.has_module orelse return core.err_invalid_state;

    var present = false;
    const err = op(r.handle.ctx, module, &present);
    if (err != core.ok) return err;
    out.* = present;
    return core.ok;
}

test "bind rejects a null handle or a null ops struct" {
    var clk: Clock = .{};
    try std.testing.expectEqual(err_invalid_arg, abi.bind(null, &fake_ops, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&clk, null, null));
    try std.testing.expect(!clk.bound);
}

test "bind rejects a malformed binding: a NULL op is not a declined capability" {
    var clk: Clock = .{};
    inline for (.{ "rate_for", "set_gate", "has_module" }) |field| {
        var ops = fake_ops;
        @field(ops, field) = null;
        try std.testing.expectEqual(err_invalid_arg, abi.bind(&clk, &ops, null));
        try std.testing.expect(!clk.bound);
    }
}

test "an unbound handle is not-initialized, not a jump through a null pointer" {
    var clk: Clock = .{};
    var hz: u32 = 7;
    try std.testing.expectEqual(err_not_initialized, abi.rateFor(&clk, uart0, &hz));
    try std.testing.expectEqual(@as(u32, 0), hz);
    try std.testing.expectEqual(err_not_initialized, abi.enable(&clk, uart0));
    try std.testing.expectEqual(err_not_initialized, abi.disable(&clk, uart0));
}

test "a zeroed module kind is rejected, and so is one past the last enumerator" {
    var clk = bound();
    var hz: u32 = 0;
    const none = Module{ .kind = 0, .index = 0 };
    const past = Module{ .kind = 20, .index = 0 };
    try std.testing.expectEqual(err_invalid_arg, abi.rateFor(&clk, none, &hz));
    try std.testing.expectEqual(err_invalid_arg, abi.rateFor(&clk, past, &hz));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "rate_for reports the binding's rate and zeroes the out-parameter first" {
    var clk = bound();
    var hz: u32 = 123;
    try std.testing.expectEqual(ok, abi.rateFor(&clk, uart0, &hz));
    try std.testing.expectEqual(@as(u32, 48_000_000), hz);
    try std.testing.expectEqual(@as(u8, 2), fake.last_module.kind);

    fake.rate_err = err_busy;
    hz = 123;
    try std.testing.expectEqual(err_busy, abi.rateFor(&clk, uart0, &hz));
    try std.testing.expectEqual(@as(u32, 0), hz);
}

test "a zero rate from a binding is a bug at the seam, not a division later" {
    var clk = bound();
    fake.rate_hz = 0;
    var hz: u32 = 9;
    try std.testing.expectEqual(err_invalid_state, abi.rateFor(&clk, uart0, &hz));
    try std.testing.expectEqual(@as(u32, 0), hz);
}

test "rate_for rejects a null out-parameter before it touches the handle" {
    var clk = bound();
    try std.testing.expectEqual(err_invalid_arg, abi.rateFor(&clk, uart0, null));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "require compares, and a floor of zero asks nothing" {
    var clk = bound();
    var hz: u32 = 5;
    try std.testing.expectEqual(err_invalid_arg, abi.require(&clk, uart0, 0, &hz));
    try std.testing.expectEqual(@as(u32, 0), hz);

    try std.testing.expectEqual(ok, abi.require(&clk, uart0, 1_000_000, &hz));
    try std.testing.expectEqual(@as(u32, 48_000_000), hz);
}

test "require leaves the rate written when the floor is not met" {
    var clk = bound();
    var hz: u32 = 0;
    const err = abi.require(&clk, uart0, 96_000_000, &hz);
    try std.testing.expectEqual(err_not_supported, err);
    try std.testing.expectEqual(@as(u32, 48_000_000), hz);
}

test "enable and disable carry the on flag through to the binding" {
    var clk = bound();
    try std.testing.expectEqual(ok, abi.enable(&clk, uart0));
    try std.testing.expect(fake.last_on);
    try std.testing.expectEqual(ok, abi.disable(&clk, uart0));
    try std.testing.expect(!fake.last_on);

    fake.gate_err = err_not_supported;
    try std.testing.expectEqual(err_not_supported, abi.enable(&clk, uart0));
}

test "has_module reports the binding's answer and clears out_present first" {
    var clk = bound();
    var present = true;
    fake.present = false;
    try std.testing.expectEqual(ok, abi.hasModule(&clk, uart0, &present));
    try std.testing.expect(!present);
    try std.testing.expectEqual(err_invalid_arg, abi.hasModule(&clk, uart0, null));
}

const abi = @This();

const ok = core.ok;
const err_invalid_arg = core.err_invalid_arg;
const err_invalid_state = core.err_invalid_state;
const err_not_supported = core.err_not_supported;
const err_not_initialized = core.err_not_initialized;
const err_busy = core.err_busy;

const uart0 = Module{ .kind = 2, .index = 0 };

/// What the fake binding was asked, so a vector can assert on it.
const Fake = struct {
    rate_hz: u32 = 48_000_000,
    rate_err: u16 = ok,
    gate_err: u16 = ok,
    present: bool = true,
    last_on: bool = false,
    last_module: Module = .{ .kind = 0, .index = 0 },
    calls: u32 = 0,
};

var fake: Fake = .{};

fn fakeRateFor(ctx: ?*anyopaque, module: Module, out_hz: ?*u32) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_module = module;
    if (state.rate_err != ok) return state.rate_err;
    out_hz.?.* = state.rate_hz;
    return ok;
}

fn fakeSetGate(ctx: ?*anyopaque, module: Module, on: bool) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_module = module;
    state.last_on = on;
    return state.gate_err;
}

fn fakeHasModule(ctx: ?*anyopaque, module: Module, out_present: ?*bool) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_module = module;
    out_present.?.* = state.present;
    return ok;
}

const fake_ops = Iface{
    .rate_for = fakeRateFor,
    .set_gate = fakeSetGate,
    .has_module = fakeHasModule,
};

fn bound() Clock {
    fake = .{};
    var clk: Clock = .{};
    std.debug.assert(abi.bind(&clk, &fake_ops, &fake) == ok);
    return clk;
}
