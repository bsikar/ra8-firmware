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

const abi_self = @This();

test {
    std.testing.refAllDecls(abi_tests);
}

const abi_tests = struct {
    const abi = abi_self;

    // -- log sink -------------------------------------------------------------

    var log_count: u32 = 0;
    var last_message: [64]u8 = @splat(0);

    fn testLogError(log_tag: [:0]const u8, message: [:0]const u8) void {
        _ = log_tag;
        log_count += 1;
        const n = @min(message.len, last_message.len - 1);
        @memcpy(last_message[0..n], message[0..n]);
        last_message[n] = 0;
    }

    fn lastMessage() []const u8 {
        return std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&last_message)), 0);
    }

    // -- scripted transport ---------------------------------------------------

    const Fifo = struct {
        rx: []const u8 = &.{},
        rx_pos: usize = 0,
        tx: [128]u8 = @splat(0),
        tx_len: usize = 0,
        now: u32 = 0,
        tick_per_rx: u32 = 0,
        tx_fail_at: ?usize = null,
        tx_fail_code: u16 = 0x407,
    };

    var fifo: Fifo = .{};

    fn txByte(ctx: ?*anyopaque, byte: u8) u16 {
        _ = ctx;
        if (fifo.tx_fail_at) |at| {
            if (fifo.tx_len == at) return fifo.tx_fail_code;
        }
        if (fifo.tx_len < fifo.tx.len) {
            fifo.tx[fifo.tx_len] = byte;
            fifo.tx_len += 1;
        }
        return 0;
    }

    fn rxByte(ctx: ?*anyopaque, out_byte: *u8) u16 {
        _ = ctx;
        fifo.now += fifo.tick_per_rx;
        if (fifo.rx_pos >= fifo.rx.len) return 0x10A; // k_ra8_err_no_data
        out_byte.* = fifo.rx[fifo.rx_pos];
        fifo.rx_pos += 1;
        return 0;
    }

    fn fifoNowMs(ctx: ?*anyopaque) u32 {
        _ = ctx;
        return fifo.now;
    }

    var line_buf: [64]u8 = @splat(0);

    fn freshCfg() abi.Cfg {
        abi.setLogErrorHook(testLogError);
        return .{
            .io = .{ .tx_byte = &txByte, .rx_byte = &rxByte, .now_ms = &fifoNowMs, .ctx = null },
            .line_buf = &line_buf,
            .default_timeout_ms = 0,
        };
    }

    fn setup(script: []const u8) void {
        abi.setLogErrorHook(testLogError);
        abi.testResetModule();
        log_count = 0;
        last_message[0] = 0;
        urc_calls = 0;
        urc_last[0] = 0;
        fifo = .{ .rx = script, .tick_per_rx = 1 };
        var cfg = freshCfg();
        std.debug.assert(abi.init(&cfg) == 0);
    }

    fn txSlice() []const u8 {
        return fifo.tx[0..fifo.tx_len];
    }

    // -- URC handler ----------------------------------------------------------

    var urc_calls: u32 = 0;
    var urc_last: [64]u8 = @splat(0);
    var urc_ctx_seen: ?*anyopaque = null;

    fn urcHandler(line: [:0]const u8, ctx: ?*anyopaque) void {
        urc_calls += 1;
        urc_ctx_seen = ctx;
        const msg = std.mem.sliceTo(line, 0);
        const n = @min(msg.len, urc_last.len - 1);
        @memcpy(urc_last[0..n], msg[0..n]);
        urc_last[n] = 0;
    }

    fn urcLast() []const u8 {
        return std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&urc_last)), 0);
    }

    // -- layouts --------------------------------------------------------------

    // -- init guards ----------------------------------------------------------

    test "init rejects a NULL cfg" {
        abi.setLogErrorHook(testLogError);
        abi.testResetModule();
        log_count = 0;
        try std.testing.expectEqual(@as(u16, 0x504), abi.init(null));
        try std.testing.expectEqual(@as(u32, 1), log_count);
        try std.testing.expectEqualStrings("cfg", lastMessage());
    }

    test "init checks line_buf then the three io hooks then the size" {
        abi.testResetModule();
        var cfg = freshCfg();

        cfg.line_buf = null;
        log_count = 0;
        try std.testing.expectEqual(@as(u16, 0x504), abi.init(&cfg));
        try std.testing.expectEqualStrings("cfg.line_buf", lastMessage());

        cfg = freshCfg();
        cfg.io.tx_byte = null;
        try std.testing.expectEqual(@as(u16, 0x504), abi.init(&cfg));
        try std.testing.expectEqualStrings("cfg.io.tx_byte", lastMessage());

        cfg = freshCfg();
        cfg.io.rx_byte = null;
        try std.testing.expectEqual(@as(u16, 0x504), abi.init(&cfg));
        try std.testing.expectEqualStrings("cfg.io.rx_byte", lastMessage());

        cfg = freshCfg();
        cfg.io.now_ms = null;
        try std.testing.expectEqual(@as(u16, 0x504), abi.init(&cfg));
        try std.testing.expectEqualStrings("cfg.io.now_ms", lastMessage());

        cfg = freshCfg();
        cfg.line_buf = line_buf[0..15];
        try std.testing.expectEqual(@as(u16, 0x105), abi.init(&cfg));
        try std.testing.expectEqualStrings("line_buf too small", lastMessage());
    }

    test "init accepts the minimum buffer length and clears the URC table" {
        abi.testResetModule();
        var cfg = freshCfg();
        cfg.line_buf = line_buf[0..16];
        try std.testing.expectEqual(@as(u16, 0), abi.init(&cfg));
        try std.testing.expectEqual(
            @as(u16, 0),
            abi.registerUnsolicitedHandler("+CMTI:", &urcHandler, null),
        );
        try std.testing.expectEqual(@as(u8, 1), abi.testState().urcs.used());
        cfg = freshCfg();
        try std.testing.expectEqual(@as(u16, 0), abi.init(&cfg));
        try std.testing.expectEqual(@as(u8, 0), abi.testState().urcs.used());
    }

    // -- not-initialized ordering --------------------------------------------

    test "every entry point answers not_initialized before its NULL guard" {
        abi.testResetModule();
        log_count = 0;
        try std.testing.expectEqual(@as(u16, 0x10F), abi.sendCmd(null, null, 0));
        try std.testing.expectEqual(@as(u16, 0x10F), abi.sendCmdCapture(null, null, 0));
        try std.testing.expectEqual(
            @as(u16, 0x10F),
            abi.registerUnsolicitedHandler(null, null, null),
        );
        try std.testing.expectEqual(@as(u16, 0x10F), abi.poll());
        try std.testing.expectEqual(@as(u32, 0), log_count);
    }

    // -- send_cmd -------------------------------------------------------------

    test "send_cmd transmits the command and a trailing CR" {
        setup("AT\r\nOK\r\n");
        try std.testing.expectEqual(@as(u16, 0), abi.sendCmd("AT", null, 100));
        try std.testing.expectEqualStrings("AT\r", txSlice());
    }

    test "send_cmd rejects a NULL command after init" {
        setup("");
        log_count = 0;
        try std.testing.expectEqual(@as(u16, 0x504), abi.sendCmd(null, null, 10));
        try std.testing.expectEqualStrings("cmd", lastMessage());
    }

    test "send_cmd returns the transport code when a byte fails to go out" {
        setup("OK\r\n");
        fifo.tx_fail_at = 1;
        try std.testing.expectEqual(@as(u16, 0x407), abi.sendCmd("AT", null, 100));
    }

    test "send_cmd maps ERROR and the CME and CMS variants to hw_error" {
        const cases = [_][]const u8{ "AT\r\nERROR\r\n", "AT\r\n+CME ERROR: 10\r\n", "AT\r\n+CMS ERROR: 321\r\n", "AT\r\nBUSY\r\n", "AT\r\nNO CARRIER\r\n" };
        for (cases) |script| {
            setup(script);
            try std.testing.expectEqual(@as(u16, 0x204), abi.sendCmd("AT", null, 200));
            try std.testing.expectEqual(@as(u8, 3), @backingInt(abi.testState().state));
        }
    }

    test "send_cmd times out when no final result code arrives" {
        setup("AT\r\n+CSQ: 20,99\r\n");
        try std.testing.expectEqual(@as(u16, 0x203), abi.sendCmd("AT", null, 5));
        try std.testing.expectEqual(@as(u8, 0), @backingInt(abi.testState().state));
        try std.testing.expectEqual(@as(u16, 0), abi.testState().accum.len);
    }

    test "send_cmd waiting on a prefix fails when OK arrives without it" {
        setup("AT+CSQ\r\nOK\r\n");
        log_count = 0;
        try std.testing.expectEqual(@as(u16, 0x204), abi.sendCmd("AT+CSQ", "+CSQ:", 200));
        try std.testing.expectEqualStrings("OK without expected prefix", lastMessage());
    }

    test "send_cmd waiting on a prefix succeeds when the prefix precedes OK" {
        setup("AT+CSQ\r\n+CSQ: 20,99\r\nOK\r\n");
        try std.testing.expectEqual(@as(u16, 0), abi.sendCmd("AT+CSQ", "+CSQ:", 200));
    }

    test "send_cmd tolerates a modem with echo disabled" {
        setup("+CSQ: 20,99\r\nOK\r\n");
        try std.testing.expectEqual(@as(u16, 0), abi.sendCmd("AT+CSQ", "+CSQ:", 200));
    }

    test "send_cmd with an empty expected prefix only needs OK" {
        setup("AT\r\nOK\r\n");
        try std.testing.expectEqual(@as(u16, 0), abi.sendCmd("AT", "", 200));
    }

    test "send_cmd uses the configured default timeout when the caller passes zero" {
        abi.testResetModule();
        fifo = .{ .rx = "", .tick_per_rx = 1 };
        var cfg = freshCfg();
        cfg.default_timeout_ms = 7;
        try std.testing.expectEqual(@as(u16, 0), abi.init(&cfg));
        try std.testing.expectEqual(@as(u16, 0x203), abi.sendCmd("AT", null, 0));
        try std.testing.expect(fifo.now >= 7);
        try std.testing.expect(fifo.now < 1000);
    }

    // -- capture --------------------------------------------------------------

    test "send_cmd_capture collects payload lines newline separated" {
        setup("AT+CGMR\r\nline one\r\nline two\r\nOK\r\n");
        var out: [64]u8 = @splat(0xAA);
        try std.testing.expectEqual(
            @as(u16, 0),
            abi.sendCmdCapture("AT+CGMR", &out, 200),
        );
        try std.testing.expectEqualStrings("line one\nline two", std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&out)), 0));
    }

    test "send_cmd_capture guards cmd then out_buf then buf_len" {
        setup("OK\r\n");
        var out: [8]u8 = @splat(0);
        log_count = 0;
        try std.testing.expectEqual(@as(u16, 0x504), abi.sendCmdCapture(null, &out, 10));
        try std.testing.expectEqualStrings("cmd", lastMessage());
        try std.testing.expectEqual(@as(u16, 0x504), abi.sendCmdCapture("AT", null, 10));
        try std.testing.expectEqualStrings("out_buf", lastMessage());
        try std.testing.expectEqual(@as(u16, 0x105), abi.sendCmdCapture("AT", out[0..0], 10));
    }

    test "send_cmd_capture empties the caller buffer before transmitting" {
        setup("");
        var out = [_]u8{ 'j', 'u', 'n', 'k', 0 };
        fifo.tx_fail_at = 0;
        try std.testing.expectEqual(@as(u16, 0x407), abi.sendCmdCapture("AT", &out, 10));
        try std.testing.expectEqual(@as(u8, 0), out[0]);
    }

    test "send_cmd_capture truncates silently and stays NUL terminated" {
        setup("AT\r\nabcdefghij\r\nOK\r\n");
        var out: [5]u8 = @splat(0xAA);
        try std.testing.expectEqual(
            @as(u16, 0),
            abi.sendCmdCapture("AT", &out, 200),
        );
        try std.testing.expectEqualStrings("abcd", std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&out)), 0));
    }

    // -- URC registration and dispatch ---------------------------------------

    test "register guards prefix then fn then the length window" {
        setup("");
        log_count = 0;
        try std.testing.expectEqual(
            @as(u16, 0x504),
            abi.registerUnsolicitedHandler(null, &urcHandler, null),
        );
        try std.testing.expectEqualStrings("prefix", lastMessage());
        try std.testing.expectEqual(
            @as(u16, 0x504),
            abi.registerUnsolicitedHandler("+CMTI:", null, null),
        );
        try std.testing.expectEqualStrings("fn", lastMessage());
        try std.testing.expectEqual(
            @as(u16, 0x105),
            abi.registerUnsolicitedHandler("", &urcHandler, null),
        );
        try std.testing.expectEqual(
            @as(u16, 0x105),
            abi.registerUnsolicitedHandler("0123456789ABCDEF", &urcHandler, null),
        );
        try std.testing.expectEqual(
            @as(u16, 0),
            abi.registerUnsolicitedHandler("0123456789ABCDE", &urcHandler, null),
        );
    }

    test "register replaces a duplicate prefix instead of taking a slot" {
        setup("");
        var ctx_a: u8 = 1;
        var ctx_b: u8 = 2;
        try std.testing.expectEqual(
            @as(u16, 0),
            abi.registerUnsolicitedHandler("+CMTI:", &urcHandler, &ctx_a),
        );
        try std.testing.expectEqual(
            @as(u16, 0),
            abi.registerUnsolicitedHandler("+CMTI:", &urcHandler, &ctx_b),
        );
        try std.testing.expectEqual(@as(u8, 1), abi.testState().urcs.used());
    }

    test "register reports no_mem once all eight slots are taken" {
        setup("");
        var i: u8 = 0;
        while (i < 8) : (i += 1) {
            const prefix = [_:0]u8{ '+', 'A' + i, ':' };
            try std.testing.expectEqual(
                @as(u16, 0),
                abi.registerUnsolicitedHandler(&prefix, &urcHandler, null),
            );
        }
        try std.testing.expectEqual(
            @as(u16, 0x102),
            abi.registerUnsolicitedHandler("+ZZ:", &urcHandler, null),
        );
    }

    test "a URC arriving mid command is dispatched and does not end the wait" {
        setup("AT\r\n+CMTI: \"SM\",3\r\nOK\r\n");
        var ctx: u8 = 42;
        try std.testing.expectEqual(
            @as(u16, 0),
            abi.registerUnsolicitedHandler("+CMTI:", &urcHandler, &ctx),
        );
        try std.testing.expectEqual(@as(u16, 0), abi.sendCmd("AT", null, 200));
        try std.testing.expectEqual(@as(u32, 1), urc_calls);
        try std.testing.expectEqualStrings("+CMTI: \"SM\",3", urcLast());
        try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&ctx)), urc_ctx_seen);
    }

    test "the expected prefix wins over a registered handler for the same line" {
        setup("AT+CSQ\r\n+CSQ: 20,99\r\nOK\r\n");
        _ = abi.registerUnsolicitedHandler("+CSQ:", &urcHandler, null);
        try std.testing.expectEqual(@as(u16, 0), abi.sendCmd("AT+CSQ", "+CSQ:", 200));
        try std.testing.expectEqual(@as(u32, 0), urc_calls);
    }

    test "poll drains the FIFO and dispatches URC handlers" {
        setup("+CREG: 1\r\n+CMTI: \"SM\",1\r\n");
        _ = abi.registerUnsolicitedHandler("+CREG:", &urcHandler, null);
        _ = abi.registerUnsolicitedHandler("+CMTI:", &urcHandler, null);
        try std.testing.expectEqual(@as(u16, 0), abi.poll());
        try std.testing.expectEqual(@as(u32, 2), urc_calls);
        try std.testing.expectEqualStrings("+CMTI: \"SM\",1", urcLast());
    }

    test "poll leaves a partial line in the accumulator for the next pass" {
        setup("+CREG");
        try std.testing.expectEqual(@as(u16, 0), abi.poll());
        try std.testing.expectEqual(@as(u16, 5), abi.testState().accum.len);
        try std.testing.expectEqual(@as(u32, 0), urc_calls);
    }

    // -- core helper unit tests (pure Zig) -----------------------------------

    test "modem string helpers match contract" {
        try std.testing.expectEqual(@as(u16, 5), abi.core.strLen("+CSQ:"));
        try std.testing.expect(abi.core.startsWith("+CSQ: 1", "+CSQ:"));
        try std.testing.expect(!abi.core.startsWith("+CREG: 1", "+CSQ:"));
        try std.testing.expect(abi.core.strEq("OK", "OK"));
        try std.testing.expect(!abi.core.strEq("OK", "OKAY"));
    }

    test "classify returns every kind directly" {
        setup("");
        _ = abi.registerUnsolicitedHandler("+CMTI:", &urcHandler, null);
        try std.testing.expectEqual(abi.core.LineKind.empty, abi.classify("", null, null));
        try std.testing.expectEqual(abi.core.LineKind.echo, abi.classify("AT", "AT", null));
        try std.testing.expectEqual(abi.core.LineKind.final_ok, abi.classify("OK", null, null));
        try std.testing.expectEqual(abi.core.LineKind.final_err, abi.classify("ERROR", null, null));
        try std.testing.expectEqual(abi.core.LineKind.urc, abi.classify("+CMTI: 1", null, null));
        try std.testing.expectEqual(abi.core.LineKind.payload, abi.classify("+CSQ: 20", null, null));
        try std.testing.expectEqual(abi.core.LineKind.payload, abi.classify("+CMTI: 1", null, "+CMTI:"));
    }

    test "classify short-circuits echo when null" {
        setup("");
        try std.testing.expectEqual(abi.core.LineKind.payload, abi.classify("AT", null, null));
        try std.testing.expectEqual(abi.core.LineKind.payload, abi.classify("AT", "ATZ", null));
    }

    test "core helper predicates are pure" {
        var byte: u8 = 0;
        try std.testing.expect(abi.core.resetLineShouldClear(&byte, 16));
        try std.testing.expect(!abi.core.resetLineShouldClear(null, 16));
        try std.testing.expect(!abi.core.resetLineShouldClear(&byte, 0));
        try std.testing.expect(abi.core.payloadPrefixMatches("+CSQ: 1", "+CSQ:"));
        try std.testing.expect(!abi.core.payloadPrefixMatches("+CSQ: 1", ""));
        try std.testing.expect(!abi.core.payloadPrefixMatches("+CSQ: 1", null));
        try std.testing.expect(abi.core.captureShouldClear(&byte, 1));
        try std.testing.expect(!abi.core.captureShouldClear(&byte, 0));
        try std.testing.expect(!abi.core.captureShouldClear(null, 1));
    }

    test "captureLine appends directly" {
        var out: [16]u8 = @splat(0);
        var used: usize = 0;
        abi.core.captureLine("one", &out, &used);
        abi.core.captureLine("two", &out, &used);
        try std.testing.expectEqualStrings("one\ntwo", out[0..used]);
        abi.core.captureLine("x", null, &used);
        try std.testing.expectEqual(@as(usize, 7), used);
    }

    // -- accumulator behaviour through the public API ------------------------

    test "an overlong modem line is split rather than overflowing the buffer" {
        abi.testResetModule();
        log_count = 0;
        fifo = .{ .rx = "AT\r\n0123456789abcdefOK\r\n", .tick_per_rx = 0 };
        var cfg = freshCfg();
        cfg.line_buf = line_buf[0..16];
        try std.testing.expectEqual(@as(u16, 0), abi.init(&cfg));
        try std.testing.expectEqual(@as(u16, 0), abi.sendCmd("AT", null, 50));
    }
};
