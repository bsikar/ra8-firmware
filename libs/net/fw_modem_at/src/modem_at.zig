//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported entry points for `fw_modem_at`: the five public functions,
//! the eight test-access helpers, the caller-owned `fw_modem_at_io_t` /
//! `fw_modem_at_cfg_t` layouts, and the singleton module state the C held in
//! `s_mod`. Guard order, log messages and `ra8_err_t` codes are preserved
//! verbatim.

const std = @import("std");
const builtin = @import("builtin");
const build_options = @import("build_options");
const core = @import("internal/root.zig");

/// Subset of `ra8_err_t` this library returns on its own behalf. Transport
/// codes from `io.tx_byte` / `io.rx_byte` pass through untouched.
const Err = struct {
    const ok: u16 = 0;
    const no_mem: u16 = 0x102;
    const invalid_size: u16 = 0x105;
    const not_initialized: u16 = 0x10F;
    const hw_timeout: u16 = 0x203;
    const hw_error: u16 = 0x204;
    const null_ptr: u16 = 0x504;
};

/// `RA8_MODEM_AT_TAG` in the C.
const tag: [*:0]const u8 = "MODEM_AT";

const ra8_log_emit_error = @import("fw_core").log.emitError;

/// `fw_modem_at_urc_fn_t`.
pub const UrcFn = *const fn (line: [*:0]const u8, ctx: ?*anyopaque) callconv(.c) void;

/// `fw_modem_at_io_t`: three injected transport hooks plus their context.
pub const Io = extern struct {
    tx_byte: ?*const fn (ctx: ?*anyopaque, byte: u8) callconv(.c) u16 = null,
    rx_byte: ?*const fn (ctx: ?*anyopaque, out_byte: *u8) callconv(.c) u16 = null,
    now_ms: ?*const fn (ctx: ?*anyopaque) callconv(.c) u32 = null,
    ctx: ?*anyopaque = null,
};

/// `fw_modem_at_cfg_t`: the transport, the caller-owned line buffer and the
/// timeout policy.
pub const Cfg = extern struct {
    io: Io = .{},
    line_buf: ?[*]u8 = null,
    line_buf_len: u16 = 0,
    default_timeout_ms: u16 = 0,
};

comptime {
    const ptr = @sizeOf(usize);
    std.debug.assert(@sizeOf(Io) == ptr * 4);
    std.debug.assert(@offsetOf(Io, "tx_byte") == 0);
    std.debug.assert(@offsetOf(Io, "rx_byte") == ptr);
    std.debug.assert(@offsetOf(Io, "now_ms") == ptr * 2);
    std.debug.assert(@offsetOf(Io, "ctx") == ptr * 3);

    std.debug.assert(@sizeOf(Cfg) == ptr * 6);
    std.debug.assert(@offsetOf(Cfg, "io") == 0);
    std.debug.assert(@offsetOf(Cfg, "line_buf") == ptr * 4);
    std.debug.assert(@offsetOf(Cfg, "line_buf_len") == ptr * 5);
    std.debug.assert(@offsetOf(Cfg, "default_timeout_ms") == ptr * 5 + 2);
}

const Table = core.UrcTable(UrcFn);

/// `s_mod`: the singleton the C kept at file scope.
const Module = struct {
    initialized: u8 = 0,
    cfg: Cfg = .{},
    accum: core.Accumulator = .{},
    state: core.State = .idle,
    urcs: Table = .{},
};

var s_mod: Module = .{};

/// Per-command wait context (`ra8_modem_wait_ctx_t`).
const WaitCtx = struct {
    cmd: ?[*]const u8,
    expected_response: ?[*]const u8,
    capture: ?[*]u8,
    capture_len: usize,
    used: *usize,
    seen_exp: *u8,
};

fn io() *Io {
    return &s_mod.cfg.io;
}

/// `internal_tx_command`: the command bytes then the terminating CR.
fn txCommand(s: [*]const u8) u16 {
    const tx = io().tx_byte orelse {
        ra8_log_emit_error(tag, "cfg->io.tx_byte");
        return Err.null_ptr;
    };
    var i: usize = 0;
    while (s[i] != 0) : (i += 1) {
        const err = tx(io().ctx, s[i]);
        if (err != Err.ok) return err;
    }
    return tx(io().ctx, '\r');
}

fn nowMs() u32 {
    const now = io().now_ms orelse return 0;
    return now(io().ctx);
}

/// `internal_dispatch_urc`: call the first matching handler, if any.
fn dispatchUrc(line: [*]const u8) u8 {
    const slot = s_mod.urcs.match(line) orelse return 0;
    const handler = slot.handler orelse return 0;
    handler(@ptrCast(line), slot.ctx);
    return 1;
}

/// `priv_modem_classify`, module-state half included: the URC table is only
/// consulted when the line is not the prefix the caller is waiting for.
fn classify(line: [*]const u8, cmd_echo: ?[*]const u8, expected_response: ?[*]const u8) core.LineKind {
    if (line[0] == 0) return .empty;
    if (cmd_echo) |echo| {
        if (core.strEq(line, echo) != 0) return .echo;
    }
    var is_err: u8 = 0;
    if (core.classifyFinal(line, &is_err) != 0) {
        return if (is_err != 0) .final_err else .final_ok;
    }
    if (core.payloadPrefixMatches(line, expected_response) == 0) {
        if (dispatchUrc(line) != 0) return .urc;
    }
    return .payload;
}

/// `internal_handle_line`.
fn handleLine(line: [*]const u8, kind: core.LineKind, wc: *const WaitCtx) core.LineAction {
    switch (kind) {
        .empty, .urc => return .cont,
        .echo => {
            s_mod.state = .await_resp;
            return .cont;
        },
        .final_ok => {
            s_mod.state = .done;
            if (wc.seen_exp.* == 0) {
                ra8_log_emit_error(tag, "OK without expected prefix");
                return .done_err;
            }
            return .done_ok;
        },
        .final_err => {
            s_mod.state = .done;
            return .done_err;
        },
        .payload => {
            if (core.payloadPrefixMatches(line, wc.expected_response) != 0) {
                wc.seen_exp.* = 1;
            }
            core.captureLine(line, wc.capture, wc.capture_len, wc.used);
            if (s_mod.state == .await_echo) s_mod.state = .await_resp;
            return .cont;
        },
    }
}

/// `internal_pump_one`: one RX attempt, one accumulated byte, at most one line.
fn pumpOne(wc: *const WaitCtx) core.LineAction {
    const rx = io().rx_byte orelse return .cont;
    var byte: u8 = 0;
    if (rx(io().ctx, &byte) != Err.ok) return .cont;
    const line = s_mod.accum.push(byte) orelse return .cont;
    return handleLine(line, classify(line, wc.cmd, wc.expected_response), wc);
}

/// `internal_wait_response`: drive the accumulator until a final result code
/// or the timeout budget.
fn waitResponse(
    cmd: ?[*]const u8,
    expected_response: ?[*]const u8,
    timeout_ms: u16,
    capture: ?[*]u8,
    capture_len: usize,
) u16 {
    const start = nowMs();
    var used: usize = 0;
    var seen_exp: u8 = core.seenExpSeed(expected_response);
    if (core.captureShouldClear(capture, capture_len) != 0) {
        capture.?[0] = 0;
    }
    s_mod.state = .await_echo;
    const wc = WaitCtx{
        .cmd = cmd,
        .expected_response = expected_response,
        .capture = capture,
        .capture_len = capture_len,
        .used = &used,
        .seen_exp = &seen_exp,
    };
    while (true) {
        switch (pumpOne(&wc)) {
            .done_ok => {
                s_mod.accum.reset();
                return Err.ok;
            },
            .done_err => {
                s_mod.accum.reset();
                return Err.hw_error;
            },
            .cont => {},
        }
        const elapsed = nowMs() -% start;
        if (elapsed >= @as(u32, timeout_ms)) {
            s_mod.state = .idle;
            s_mod.accum.reset();
            return Err.hw_timeout;
        }
    }
}

/// `internal_validate_init_cfg`: NULL checks in the C's order, then the
/// minimum buffer size.
fn validateInitCfg(cfg: ?*const Cfg) u16 {
    const c = cfg orelse {
        ra8_log_emit_error(tag, "cfg");
        return Err.null_ptr;
    };
    if (c.line_buf == null) {
        ra8_log_emit_error(tag, "cfg->line_buf");
        return Err.null_ptr;
    }
    if (c.io.tx_byte == null) {
        ra8_log_emit_error(tag, "cfg->io.tx_byte");
        return Err.null_ptr;
    }
    if (c.io.rx_byte == null) {
        ra8_log_emit_error(tag, "cfg->io.rx_byte");
        return Err.null_ptr;
    }
    if (c.io.now_ms == null) {
        ra8_log_emit_error(tag, "cfg->io.now_ms");
        return Err.null_ptr;
    }
    if (c.line_buf_len < core.min_line_buf_bytes) {
        ra8_log_emit_error(tag, "line_buf too small");
        return Err.invalid_size;
    }
    return Err.ok;
}

pub export fn fw_modem_at_init(cfg: ?*const Cfg) callconv(.c) u16 {
    const verr = validateInitCfg(cfg);
    if (verr != Err.ok) return verr;
    s_mod.cfg = cfg.?.*;
    s_mod.accum = .{ .buf = s_mod.cfg.line_buf, .cap = s_mod.cfg.line_buf_len, .len = 0 };
    s_mod.state = .idle;
    s_mod.initialized = 1;
    s_mod.urcs.clear();
    s_mod.accum.reset();
    return Err.ok;
}

pub export fn fw_modem_at_send_cmd(
    cmd: ?[*:0]const u8,
    expected_response: ?[*:0]const u8,
    timeout_ms: u16,
) callconv(.c) u16 {
    if (s_mod.initialized == 0) return Err.not_initialized;
    const command = cmd orelse {
        ra8_log_emit_error(tag, "cmd");
        return Err.null_ptr;
    };
    s_mod.accum.reset();
    const tx_err = txCommand(command);
    if (tx_err != Err.ok) return tx_err;
    return waitResponse(
        command,
        expected_response,
        core.effectiveTimeout(timeout_ms, s_mod.cfg.default_timeout_ms),
        null,
        0,
    );
}

pub export fn fw_modem_at_send_cmd_capture(
    cmd: ?[*:0]const u8,
    out_buf: ?[*]u8,
    buf_len: usize,
    timeout_ms: u16,
) callconv(.c) u16 {
    if (s_mod.initialized == 0) return Err.not_initialized;
    const command = cmd orelse {
        ra8_log_emit_error(tag, "cmd");
        return Err.null_ptr;
    };
    const out = out_buf orelse {
        ra8_log_emit_error(tag, "out_buf");
        return Err.null_ptr;
    };
    if (buf_len == 0) return Err.invalid_size;
    out[0] = 0;
    s_mod.accum.reset();
    const tx_err = txCommand(command);
    if (tx_err != Err.ok) return tx_err;
    return waitResponse(
        command,
        null,
        core.effectiveTimeout(timeout_ms, s_mod.cfg.default_timeout_ms),
        out,
        buf_len,
    );
}

pub export fn fw_modem_at_register_unsolicited_handler(
    prefix: ?[*:0]const u8,
    handler: ?UrcFn,
    ctx: ?*anyopaque,
) callconv(.c) u16 {
    if (s_mod.initialized == 0) return Err.not_initialized;
    const pfx = prefix orelse {
        ra8_log_emit_error(tag, "prefix");
        return Err.null_ptr;
    };
    const func = handler orelse {
        ra8_log_emit_error(tag, "fn");
        return Err.null_ptr;
    };
    const plen = core.strLen(pfx);
    if (plen == 0 or plen >= @as(u16, core.max_prefix_len)) return Err.invalid_size;
    if (s_mod.urcs.replace(pfx, func, ctx) != 0) return Err.ok;
    if (s_mod.urcs.insert(pfx, plen, func, ctx) != 0) return Err.ok;
    return Err.no_mem;
}

pub export fn fw_modem_at_poll() callconv(.c) u16 {
    if (s_mod.initialized == 0) return Err.not_initialized;
    const rx = io().rx_byte orelse return Err.ok;
    while (true) {
        var byte: u8 = 0;
        if (rx(io().ctx, &byte) != Err.ok) break;
        if (s_mod.accum.push(byte)) |line| {
            _ = classify(line, null, null);
        }
    }
    return Err.ok;
}

// Test-access surface (src/fw_modem_at_internal.h). Kept exported under the
// same names so the untouched C MC/DC suites link against this archive.

pub fn priv_modem_str_len(s: [*:0]const u8) callconv(.c) u16 {
    if (!builtin.is_test and !build_options.test_helpers) @compileError("test-only helper");
    return core.strLen(s);
}

pub fn priv_modem_starts_with(hay: [*:0]const u8, needle: [*:0]const u8) callconv(.c) u8 {
    if (!builtin.is_test and !build_options.test_helpers) @compileError("test-only helper");
    return core.startsWith(hay, needle);
}

pub fn priv_modem_str_eq(a: [*:0]const u8, b: [*:0]const u8) callconv(.c) u8 {
    if (!builtin.is_test and !build_options.test_helpers) @compileError("test-only helper");
    return core.strEq(a, b);
}

pub fn priv_modem_classify(
    line: [*:0]const u8,
    cmd_echo: ?[*:0]const u8,
    expected_response: ?[*:0]const u8,
) callconv(.c) u8 {
    if (!builtin.is_test and !build_options.test_helpers) @compileError("test-only helper");
    return @backingInt(classify(line, cmd_echo, expected_response));
}

pub fn priv_modem_capture_line(
    line: [*:0]const u8,
    capture: ?[*]u8,
    capture_len: usize,
    used: ?*usize,
) callconv(.c) void {
    if (!builtin.is_test and !build_options.test_helpers) @compileError("test-only helper");
    core.captureLine(line, capture, capture_len, used);
}

pub fn priv_modem_reset_line_should_clear(
    line_buf: ?*const anyopaque,
    line_buf_len: u16,
) callconv(.c) u8 {
    if (!builtin.is_test and !build_options.test_helpers) @compileError("test-only helper");
    return core.resetLineShouldClear(line_buf, line_buf_len);
}

pub fn priv_modem_payload_prefix_matches(
    line: [*:0]const u8,
    expected_response: ?[*:0]const u8,
) callconv(.c) u8 {
    if (!builtin.is_test and !build_options.test_helpers) @compileError("test-only helper");
    return core.payloadPrefixMatches(line, expected_response);
}

pub fn priv_modem_capture_should_clear(
    capture: ?*const anyopaque,
    capture_len: usize,
) callconv(.c) u8 {
    if (!builtin.is_test and !build_options.test_helpers) @compileError("test-only helper");
    return core.captureShouldClear(capture, capture_len);
}

comptime {
    if (build_options.test_helpers) {
        @export(&priv_modem_str_len, .{ .name = "priv_modem_str_len" });
        @export(&priv_modem_starts_with, .{ .name = "priv_modem_starts_with" });
        @export(&priv_modem_str_eq, .{ .name = "priv_modem_str_eq" });
        @export(&priv_modem_classify, .{ .name = "priv_modem_classify" });
        @export(&priv_modem_capture_line, .{ .name = "priv_modem_capture_line" });
        @export(&priv_modem_reset_line_should_clear, .{ .name = "priv_modem_reset_line_should_clear" });
        @export(&priv_modem_payload_prefix_matches, .{ .name = "priv_modem_payload_prefix_matches" });
        @export(&priv_modem_capture_should_clear, .{ .name = "priv_modem_capture_should_clear" });
    }
}

// Test accessors: the singleton is private, so the Zig ABI test reads it
// through these instead of a second declaration.

pub fn testState() *Module {
    if (!builtin.is_test) @compileError("test-only accessor");
    return &s_mod;
}

pub fn testResetModule() void {
    if (!builtin.is_test) @compileError("test-only accessor");
    s_mod = .{};
}

test "fw_modem_at_init validates config pointers and line buffer bounds" {
    testResetModule();
    defer testResetModule();
    try std.testing.expectEqual(Err.null_ptr, fw_modem_at_init(null));

    const Stub = struct {
        fn tx(_: ?*anyopaque, _: u8) callconv(.c) u16 {
            return Err.ok;
        }
        fn rx(_: ?*anyopaque, _: *u8) callconv(.c) u16 {
            return Err.hw_timeout;
        }
        fn now(_: ?*anyopaque) callconv(.c) u32 {
            return 0;
        }
    };
    var line_buf: [32]u8 = @splat(0);
    var cfg: Cfg = .{
        .io = .{ .tx_byte = Stub.tx, .rx_byte = Stub.rx, .now_ms = Stub.now, .ctx = null },
        .line_buf = &line_buf,
        .line_buf_len = 1,
        .default_timeout_ms = 100,
    };
    try std.testing.expectEqual(Err.invalid_size, fw_modem_at_init(&cfg));
    cfg.line_buf_len = line_buf.len;
    try std.testing.expectEqual(Err.ok, fw_modem_at_init(&cfg));
    try std.testing.expectEqual(@as(u8, 1), s_mod.initialized);
}

test "fw_modem_at URC registration replaces matching prefix and enforces capacity" {
    const H = struct {
        fn onUrc(_: [*:0]const u8, _: ?*anyopaque) callconv(.c) void {}
    };
    const Stub = struct {
        fn tx(_: ?*anyopaque, _: u8) callconv(.c) u16 {
            return Err.ok;
        }
        fn rx(_: ?*anyopaque, _: *u8) callconv(.c) u16 {
            return Err.hw_timeout;
        }
        fn now(_: ?*anyopaque) callconv(.c) u32 {
            return 0;
        }
    };
    testResetModule();
    defer testResetModule();
    try std.testing.expectEqual(Err.not_initialized, fw_modem_at_register_unsolicited_handler("+CSQ:", H.onUrc, null));

    var line_buf: [32]u8 = @splat(0);
    const cfg: Cfg = .{
        .io = .{ .tx_byte = Stub.tx, .rx_byte = Stub.rx, .now_ms = Stub.now, .ctx = null },
        .line_buf = &line_buf,
        .line_buf_len = line_buf.len,
        .default_timeout_ms = 100,
    };
    try std.testing.expectEqual(Err.ok, fw_modem_at_init(&cfg));
    try std.testing.expectEqual(Err.invalid_size, fw_modem_at_register_unsolicited_handler("", H.onUrc, null));
    try std.testing.expectEqual(Err.ok, fw_modem_at_register_unsolicited_handler("+CMTI:", H.onUrc, null));
    try std.testing.expectEqual(@as(u8, 1), s_mod.urcs.used());
    try std.testing.expectEqual(Err.ok, fw_modem_at_register_unsolicited_handler("+CMTI:", H.onUrc, null));
    try std.testing.expectEqual(@as(u8, 1), s_mod.urcs.used());
}

test "fw_modem_at_poll drains rx bytes and dispatches matching URC" {
    const Rx = struct {
        data: []const u8,
        pos: usize = 0,
        hits: usize = 0,

        fn tx(_: ?*anyopaque, _: u8) callconv(.c) u16 {
            return Err.ok;
        }
        fn rx(ctx: ?*anyopaque, out: *u8) callconv(.c) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            if (self.pos >= self.data.len) return Err.hw_timeout;
            out.* = self.data[self.pos];
            self.pos += 1;
            return Err.ok;
        }
        fn now(_: ?*anyopaque) callconv(.c) u32 {
            return 0;
        }
        fn onUrc(_: [*:0]const u8, ctx: ?*anyopaque) callconv(.c) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.hits += 1;
        }
    };
    testResetModule();
    defer testResetModule();
    var rx_state = Rx{ .data = "+CREG: 1\r\n" };
    var line_buf: [32]u8 = @splat(0);
    const cfg: Cfg = .{
        .io = .{ .tx_byte = Rx.tx, .rx_byte = Rx.rx, .now_ms = Rx.now, .ctx = &rx_state },
        .line_buf = &line_buf,
        .line_buf_len = line_buf.len,
        .default_timeout_ms = 100,
    };
    try std.testing.expectEqual(Err.ok, fw_modem_at_init(&cfg));
    try std.testing.expectEqual(Err.ok, fw_modem_at_register_unsolicited_handler("+CREG:", Rx.onUrc, &rx_state));
    try std.testing.expectEqual(Err.ok, fw_modem_at_poll());
    try std.testing.expectEqual(@as(usize, 1), rx_state.hits);
}
