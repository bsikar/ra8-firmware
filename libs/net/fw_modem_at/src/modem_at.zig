//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig entry points for `fw_modem_at`: AT-command transport hooks,
//! line accumulator, classifier table, URC dispatch, and module state.

const std = @import("std");
const builtin = @import("builtin");
const fw_core = @import("fw_core");
pub const core = @import("internal/root.zig");

pub const Err = struct {
    pub const ok = fw_core.err.ok;
    pub const no_mem = fw_core.err.no_mem;
    pub const invalid_size = fw_core.err.invalid_size;
    pub const not_initialized = fw_core.err.not_initialized;
    pub const hw_timeout = fw_core.err.hw_timeout;
    pub const hw_error = fw_core.err.hw_error;
    pub const null_ptr = fw_core.err.null_ptr;
};

const tag: [:0]const u8 = "MODEM_AT";
pub const LogErrorFn = *const fn ([:0]const u8, [:0]const u8) void;
var log_error_hook: ?LogErrorFn = null;

pub fn setLogErrorHook(hook: ?LogErrorFn) void {
    log_error_hook = hook;
}

fn logError(log_tag: [:0]const u8, message: [:0]const u8) void {
    if (log_error_hook) |cb| {
        cb(log_tag, message);
        return;
    }
    if (comptime builtin.is_test) return;
    fw_core.log.emitError(log_tag, message);
}

/// Unsolicited result code handler callback.
pub const UrcFn = *const fn (line: [:0]const u8, ctx: ?*anyopaque) void;

/// Three injected transport hooks plus their caller context.
pub const Io = struct {
    tx_byte: ?*const fn (ctx: ?*anyopaque, byte: u8) u16 = null,
    rx_byte: ?*const fn (ctx: ?*anyopaque, out_byte: *u8) u16 = null,
    now_ms: ?*const fn (ctx: ?*anyopaque) u32 = null,
    ctx: ?*anyopaque = null,
};

/// Modem AT configuration: transport hooks, caller-owned line buffer, and timeout.
pub const Cfg = struct {
    io: Io = .{},
    line_buf: ?[]u8 = null,
    default_timeout_ms: u16 = 0,
};

const Table = core.UrcTable(UrcFn);

pub const Module = struct {
    initialized: bool = false,
    cfg: Cfg = .{},
    accum: core.Accumulator = .{},
    state: core.State = .idle,
    urcs: Table = .{},
};

var mod: Module = .{};

const WaitCtx = struct {
    cmd: ?[]const u8,
    expected_response: ?[]const u8,
    capture: ?[]u8,
    used: *usize,
    seen_exp: *bool,
};

fn io() *Io {
    return &mod.cfg.io;
}

fn txCommand(s: []const u8) u16 {
    const tx = io().tx_byte orelse {
        logError(tag, "cfg.io.tx_byte");
        return Err.null_ptr;
    };
    for (s) |ch| {
        const err = tx(io().ctx, ch);
        if (err != Err.ok) return err;
    }
    return tx(io().ctx, '\r');
}

fn nowMs() u32 {
    const now = io().now_ms orelse return 0;
    return now(io().ctx);
}

fn dispatchUrc(line: [:0]const u8) bool {
    const slot = mod.urcs.match(line) orelse return false;
    const handler = slot.handler orelse return false;
    handler(line, slot.ctx);
    return true;
}

pub fn classify(line: [:0]const u8, cmd_echo: ?[]const u8, expected_response: ?[]const u8) core.LineKind {
    if (line.len == 0) return .empty;
    if (cmd_echo) |echo| {
        if (core.strEq(line, echo)) return .echo;
    }
    switch (core.classifyFinal(line)) {
        .ok => return .final_ok,
        .err => return .final_err,
        .none => {},
    }
    if (!core.payloadPrefixMatches(line, expected_response)) {
        if (dispatchUrc(line)) return .urc;
    }
    return .payload;
}

fn handleLine(line: []const u8, kind: core.LineKind, wc: *const WaitCtx) core.LineAction {
    switch (kind) {
        .empty, .urc => return .cont,
        .echo => {
            mod.state = .await_resp;
            return .cont;
        },
        .final_ok => {
            mod.state = .done;
            if (!wc.seen_exp.*) {
                logError(tag, "OK without expected prefix");
                return .done_err;
            }
            return .done_ok;
        },
        .final_err => {
            mod.state = .done;
            return .done_err;
        },
        .payload => {
            if (core.payloadPrefixMatches(line, wc.expected_response)) {
                wc.seen_exp.* = true;
            }
            core.captureLine(line, wc.capture, wc.used);
            if (mod.state == .await_echo) mod.state = .await_resp;
            return .cont;
        },
    }
}

fn pumpOne(wc: *const WaitCtx) core.LineAction {
    const rx = io().rx_byte orelse return .cont;
    var byte: u8 = 0;
    if (rx(io().ctx, &byte) != Err.ok) return .cont;
    const line = mod.accum.push(byte) orelse return .cont;
    return handleLine(line, classify(line, wc.cmd, wc.expected_response), wc);
}

fn waitResponse(
    cmd: ?[]const u8,
    expected_response: ?[]const u8,
    timeout_ms: u16,
    capture: ?[]u8,
) u16 {
    const start = nowMs();
    var used: usize = 0;
    var seen_exp: bool = core.seenExpSeed(expected_response);
    if (capture) |buf| {
        if (buf.len > 0) buf[0] = 0;
    }
    mod.state = .await_echo;
    const wc = WaitCtx{
        .cmd = cmd,
        .expected_response = expected_response,
        .capture = capture,
        .used = &used,
        .seen_exp = &seen_exp,
    };
    while (true) {
        switch (pumpOne(&wc)) {
            .done_ok => {
                mod.accum.reset();
                return Err.ok;
            },
            .done_err => {
                mod.accum.reset();
                return Err.hw_error;
            },
            .cont => {},
        }
        const elapsed = nowMs() -% start;
        if (elapsed >= @as(u32, timeout_ms)) {
            mod.state = .idle;
            mod.accum.reset();
            return Err.hw_timeout;
        }
    }
}

fn validateInitCfg(cfg: ?*const Cfg) u16 {
    const c = cfg orelse {
        logError(tag, "cfg");
        return Err.null_ptr;
    };
    const buf = c.line_buf orelse {
        logError(tag, "cfg.line_buf");
        return Err.null_ptr;
    };
    if (c.io.tx_byte == null) {
        logError(tag, "cfg.io.tx_byte");
        return Err.null_ptr;
    }
    if (c.io.rx_byte == null) {
        logError(tag, "cfg.io.rx_byte");
        return Err.null_ptr;
    }
    if (c.io.now_ms == null) {
        logError(tag, "cfg.io.now_ms");
        return Err.null_ptr;
    }
    if (buf.len < core.min_line_buf_bytes) {
        logError(tag, "line_buf too small");
        return Err.invalid_size;
    }
    return Err.ok;
}

pub fn init(cfg: ?*const Cfg) u16 {
    const verr = validateInitCfg(cfg);
    if (verr != Err.ok) return verr;
    mod.cfg = cfg.?.*;
    mod.accum = .{ .buf = mod.cfg.line_buf.?, .len = 0 };
    mod.state = .idle;
    mod.initialized = true;
    mod.urcs.clear();
    mod.accum.reset();
    return Err.ok;
}

pub fn sendCmd(
    cmd: ?[]const u8,
    expected_response: ?[]const u8,
    timeout_ms: u16,
) u16 {
    if (!mod.initialized) return Err.not_initialized;
    const command = cmd orelse {
        logError(tag, "cmd");
        return Err.null_ptr;
    };
    mod.accum.reset();
    const tx_err = txCommand(command);
    if (tx_err != Err.ok) return tx_err;
    return waitResponse(
        command,
        expected_response,
        core.effectiveTimeout(timeout_ms, mod.cfg.default_timeout_ms),
        null,
    );
}

pub fn sendCmdCapture(
    cmd: ?[]const u8,
    out_buf: ?[]u8,
    timeout_ms: u16,
) u16 {
    if (!mod.initialized) return Err.not_initialized;
    const command = cmd orelse {
        logError(tag, "cmd");
        return Err.null_ptr;
    };
    const out = out_buf orelse {
        logError(tag, "out_buf");
        return Err.null_ptr;
    };
    if (out.len == 0) return Err.invalid_size;
    out[0] = 0;
    mod.accum.reset();
    const tx_err = txCommand(command);
    if (tx_err != Err.ok) return tx_err;
    return waitResponse(
        command,
        null,
        core.effectiveTimeout(timeout_ms, mod.cfg.default_timeout_ms),
        out,
    );
}

pub fn registerUnsolicitedHandler(
    prefix: ?[]const u8,
    handler: ?UrcFn,
    ctx: ?*anyopaque,
) u16 {
    if (!mod.initialized) return Err.not_initialized;
    const pfx = prefix orelse {
        logError(tag, "prefix");
        return Err.null_ptr;
    };
    const func = handler orelse {
        logError(tag, "fn");
        return Err.null_ptr;
    };
    const plen = core.strLen(pfx);
    if (plen == 0 or plen >= @as(u16, core.max_prefix_len)) return Err.invalid_size;
    if (mod.urcs.replace(pfx, func, ctx)) return Err.ok;
    if (mod.urcs.insert(pfx, func, ctx)) return Err.ok;
    return Err.no_mem;
}

pub fn poll() u16 {
    if (!mod.initialized) return Err.not_initialized;
    const rx = io().rx_byte orelse return Err.ok;
    while (true) {
        var byte: u8 = 0;
        if (rx(io().ctx, &byte) != Err.ok) break;
        if (mod.accum.push(byte)) |line| {
            _ = classify(line, null, null);
        }
    }
    return Err.ok;
}

pub fn testState() *Module {
    if (!builtin.is_test) @compileError("test-only accessor");
    return &mod;
}

pub fn testResetModule() void {
    if (!builtin.is_test) @compileError("test-only accessor");
    mod = .{};
}

test "init validates config pointers and line buffer bounds" {
    testResetModule();
    defer testResetModule();
    try std.testing.expectEqual(Err.null_ptr, init(null));

    const Stub = struct {
        fn tx(_: ?*anyopaque, _: u8) u16 {
            return Err.ok;
        }
        fn rx(_: ?*anyopaque, _: *u8) u16 {
            return Err.hw_timeout;
        }
        fn now(_: ?*anyopaque) u32 {
            return 0;
        }
    };
    var line_buf: [32]u8 = @splat(0);
    var cfg: Cfg = .{
        .io = .{ .tx_byte = Stub.tx, .rx_byte = Stub.rx, .now_ms = Stub.now, .ctx = null },
        .line_buf = line_buf[0..1],
        .default_timeout_ms = 100,
    };
    try std.testing.expectEqual(Err.invalid_size, init(&cfg));
    cfg.line_buf = &line_buf;
    try std.testing.expectEqual(Err.ok, init(&cfg));
    try std.testing.expect(mod.initialized);
}

test "URC registration replaces matching prefix and enforces capacity" {
    const H = struct {
        fn onUrc(_: [:0]const u8, _: ?*anyopaque) void {}
    };
    const Stub = struct {
        fn tx(_: ?*anyopaque, _: u8) u16 {
            return Err.ok;
        }
        fn rx(_: ?*anyopaque, _: *u8) u16 {
            return Err.hw_timeout;
        }
        fn now(_: ?*anyopaque) u32 {
            return 0;
        }
    };
    testResetModule();
    defer testResetModule();
    try std.testing.expectEqual(Err.not_initialized, registerUnsolicitedHandler("+CSQ:", H.onUrc, null));

    var line_buf: [32]u8 = @splat(0);
    const cfg: Cfg = .{
        .io = .{ .tx_byte = Stub.tx, .rx_byte = Stub.rx, .now_ms = Stub.now, .ctx = null },
        .line_buf = &line_buf,
        .default_timeout_ms = 50,
    };
    try std.testing.expectEqual(Err.ok, init(&cfg));
    try std.testing.expectEqual(Err.invalid_size, registerUnsolicitedHandler("", H.onUrc, null));
    for (0..core.max_unsolicited) |i| {
        var prefix: [8]u8 = undefined;
        const p = std.fmt.bufPrint(&prefix, "+U{d}:", .{i}) catch unreachable;
        try std.testing.expectEqual(Err.ok, registerUnsolicitedHandler(p, H.onUrc, null));
    }
    try std.testing.expectEqual(Err.ok, registerUnsolicitedHandler("+U0:", H.onUrc, null));
    try std.testing.expectEqual(Err.no_mem, registerUnsolicitedHandler("+OVER:", H.onUrc, null));
}
