//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig `ra8_net_pal` implementation over `ra8_eth` with injectable
//! `Hooks` DI seam (zero internal `extern fn`s).

const std = @import("std");
const builtin = @import("builtin");
const build_config = @import("build_config");

pub const implementation = @import("internal/root.zig");

pub const Mac = implementation.Mac;
pub const LinkState = implementation.LinkState;
const fw_err = @import("fw_core").err;
pub const NetPalError = enum(u16) {
    ok = fw_err.ok,
    no_mem = fw_err.no_mem,
    invalid_arg = fw_err.invalid_arg,
    invalid_state = fw_err.invalid_state,
    no_data = fw_err.no_data,
    hw_init_failed = fw_err.hw_init_failed,
    null_ptr = fw_err.null_ptr,
};

const tag: [:0]const u8 = "NET_PAL";
const fw_core_log = @import("fw_core").log;
const ra8_hal = @import("ra8_hal");
const hooks_only = @hasDecl(build_config, "hooks_only") and build_config.hooks_only;

/// Stack-facing event callback.
pub const EventFn = *const fn (ctx: ?*anyopaque, event_mask: u32) void;

pub const EthLink = ra8_hal.eth.Link;
pub const EthHandler = ?*const fn (ctx: ?*anyopaque, status_mask: u32) void;

/// Pure-Zig DI hooks replacing link-time `ra8_eth_*` / `ra8_log_*` interposition.
pub const Hooks = struct {
    eth_init: ?*const fn () u16 = null,
    eth_deinit: ?*const fn () u16 = null,
    eth_attach_handler: ?*const fn (EthHandler, ?*anyopaque) void = null,
    eth_link_status: ?*const fn (*EthLink) u16 = null,
    log_error: ?*const fn ([:0]const u8, [:0]const u8) void = null,
    log_error_val: ?*const fn ([:0]const u8, [:0]const u8, u32) void = null,
    log_info: ?*const fn ([:0]const u8, [:0]const u8) void = null,
};

var active_hooks: Hooks = .{};

pub fn setHooks(next: Hooks) void {
    active_hooks = next;
}

pub fn getHooks() Hooks {
    return active_hooks;
}

pub fn resetHooks() void {
    active_hooks = .{};
}

fn callEthInit() u16 {
    if (active_hooks.eth_init) |f| return f();
    if (comptime hooks_only) return ok;
    return ra8_hal.abi.ra8_eth_init();
}

fn callEthDeinit() u16 {
    if (active_hooks.eth_deinit) |f| return f();
    if (comptime hooks_only) return ok;
    return ra8_hal.abi.ra8_eth_deinit();
}

fn callEthAttachHandler(handler: EthHandler, ctx: ?*anyopaque) void {
    if (active_hooks.eth_attach_handler) |f| {
        f(handler, ctx);
        return;
    }
    if (comptime hooks_only) return;
    ra8_hal.abi.ra8_eth_attach_handler(handler, ctx);
}

fn callEthLinkStatus(out_link: *EthLink) u16 {
    if (active_hooks.eth_link_status) |f| return f(out_link);
    if (comptime hooks_only) return ok;
    return ra8_hal.abi.ra8_eth_link_status(out_link);
}

fn logError(log_tag: [:0]const u8, message: [:0]const u8) void {
    if (active_hooks.log_error) |f| {
        f(log_tag, message);
        return;
    }
    if (comptime hooks_only) return;
    fw_core_log.emitError(log_tag, message);
}

fn logErrorVal(log_tag: [:0]const u8, message: [:0]const u8, value: u32) void {
    if (active_hooks.log_error_val) |f| {
        f(log_tag, message, value);
        return;
    }
    if (comptime hooks_only) return;
    fw_core_log.emitErrorVal(log_tag, message, value);
}

fn logInfo(log_tag: [:0]const u8, message: [:0]const u8) void {
    if (active_hooks.log_info) |f| {
        f(log_tag, message);
        return;
    }
    if (comptime hooks_only) return;
    fw_core_log.emitInfo(log_tag, message);
}

/// Singleton PAL state: one ESWM block per chip.
pub const State = struct {
    mac: Mac = Mac.zero,
    link_state: LinkState = .down,
    event_fn: ?EventFn = null,
    event_ctx: ?*anyopaque = null,
    initialized: bool = false,
    ring: implementation.Ring = .{},
};

pub var local_state: State = .{};

fn getState() *State {
    return &local_state;
}

const ok = @backingInt(NetPalError.ok);
const is_thumb = (builtin.cpu.arch == .thumb);

fn irqSave() u32 {
    if (comptime is_thumb) {
        const primask = asm volatile ("mrs %[out], primask"
            : [out] "=r" (-> u32),
        );
        asm volatile ("cpsid i" ::: .{ .memory = true });
        return primask;
    }
    return 0;
}

fn irqRestore(primask: u32) void {
    if (comptime is_thumb) {
        if ((primask & 1) == 0) {
            asm volatile ("cpsie i" ::: .{ .memory = true });
        }
    }
}

fn rejectNull(message: [:0]const u8) u16 {
    logError(tag, message);
    return @backingInt(NetPalError.null_ptr);
}

fn raise(st: *State, event_mask: u32) void {
    const handler = st.event_fn orelse return;
    handler(st.event_ctx, event_mask);
}

fn refreshLink(st: *State) u32 {
    var link: EthLink = .{};
    if (callEthLinkStatus(&link) != ok) {
        return implementation.event_none;
    }
    const observed: LinkState = if (link.link_up != 0) .up else .down;
    const edge = implementation.linkEdge(observed, st.link_state);
    st.link_state = observed;
    return edge;
}

fn ethEvent(ctx: ?*anyopaque, status_mask: u32) void {
    _ = ctx;
    const st = getState();
    const saved = irqSave();
    if (!st.initialized) {
        irqRestore(saved);
        return;
    }
    const pal_mask = implementation.translateEvent(status_mask) |
        implementation.ringEvent(st.ring.count);
    const handler = st.event_fn;
    const handler_ctx = st.event_ctx;
    irqRestore(saved);
    if (handler) |cb| {
        if (pal_mask != implementation.event_none) {
            cb(handler_ctx, pal_mask);
        }
    }
}

/// Bring up the PAL singleton over `ra8_eth`.
pub fn init(mac: ?*const Mac) u16 {
    const eth_err = callEthInit();
    if (eth_err != ok) {
        logErrorVal(tag, "ra8_eth_init failed", @as(u32, eth_err));
        return @backingInt(NetPalError.hw_init_failed);
    }

    const st = getState();
    const saved = irqSave();
    st.mac = Mac.zero;
    st.link_state = .down;
    st.event_fn = null;
    st.event_ctx = null;
    st.ring.reset();

    if (mac) |supplied| {
        st.mac = supplied.*;
    }
    st.initialized = true;
    irqRestore(saved);

    callEthAttachHandler(ethEvent, null);
    logInfo(tag, "PAL ready");
    return ok;
}

/// Tear the PAL singleton down and release `ra8_eth`.
pub fn deinit() u16 {
    const st = getState();
    if (!st.initialized) {
        return @backingInt(NetPalError.invalid_state);
    }
    callEthAttachHandler(null, null);
    const err = callEthDeinit();
    const saved = irqSave();
    st.initialized = false;
    st.event_fn = null;
    st.event_ctx = null;
    st.link_state = .down;
    st.ring.reset();
    irqRestore(saved);
    return err;
}

/// Programme the stored MAC address.
pub fn setMacAddr(mac: ?*const Mac) u16 {
    const supplied = mac orelse return rejectNull("set_mac_addr: mac");
    const st = getState();
    if (!st.initialized) {
        return @backingInt(NetPalError.invalid_state);
    }
    st.mac = supplied.*;
    return ok;
}

/// Read the currently programmed MAC address.
pub fn getMacAddr(out_mac: ?*Mac) u16 {
    const out = out_mac orelse return rejectNull("get_mac_addr: out_mac");
    const st = getState();
    if (!st.initialized) {
        return @backingInt(NetPalError.invalid_state);
    }
    out.* = st.mac;
    return ok;
}

/// Queue a complete Ethernet frame for transmit.
pub fn sendFrame(frame: ?[*]const u8, len: u16) u16 {
    const bytes = frame orelse return rejectNull("send_frame: frame");
    const st = getState();
    if (!st.initialized) {
        return @backingInt(NetPalError.invalid_state);
    }
    if (!implementation.sendLenValid(len)) {
        return @backingInt(NetPalError.invalid_arg);
    }
    const saved = irqSave();
    if (st.ring.isFull()) {
        irqRestore(saved);
        return @backingInt(NetPalError.no_mem);
    }
    const pushed = st.ring.push(bytes[0..len]);
    const handler = st.event_fn;
    const handler_ctx = st.event_ctx;
    irqRestore(saved);
    std.debug.assert(pushed);
    if (handler) |cb| cb(handler_ctx, implementation.event_tx_done);
    return ok;
}

/// Pop the next queued frame into a caller buffer.
pub fn recvFrame(out_buf: ?[*]u8, inout_len: ?*u16) u16 {
    const buffer = out_buf orelse return rejectNull("recv_frame: out_buf");
    const length = inout_len orelse return rejectNull("recv_frame: inout_len");
    const st = getState();
    if (!st.initialized) {
        return @backingInt(NetPalError.invalid_state);
    }
    if (!implementation.recvCapacityValid(length.*)) {
        return @backingInt(NetPalError.invalid_arg);
    }
    const saved = irqSave();
    const written = st.ring.pop(buffer[0..implementation.frame_max]) orelse {
        irqRestore(saved);
        return @backingInt(NetPalError.no_data);
    };
    irqRestore(saved);
    length.* = written;
    return ok;
}

/// Read the link state, refreshing it from the PHY first.
pub fn linkStatus(out_state: ?*LinkState) u16 {
    const out = out_state orelse return rejectNull("link_status: out_state");
    const st = getState();
    if (!st.initialized) {
        return @backingInt(NetPalError.invalid_state);
    }
    const edge = refreshLink(st);
    if (edge != implementation.event_none) {
        raise(st, edge);
    }
    out.* = st.link_state;
    return ok;
}

/// Install (or with null, detach) the single event callback.
pub fn setEventHandler(handler: ?EventFn, ctx: ?*anyopaque) u16 {
    const st = getState();
    if (!st.initialized) {
        return @backingInt(NetPalError.invalid_state);
    }
    st.event_fn = handler;
    st.event_ctx = ctx;
    return ok;
}

comptime {
    std.debug.assert(@sizeOf(Mac) == implementation.mac_addr_len);
    std.debug.assert(@sizeOf(LinkState) == 1);
    std.debug.assert(@offsetOf(EthLink, "link_up") == 0);
    std.debug.assert(@sizeOf(EthLink) == 8);
}

test "net_pal uninitialized guards reject invalid operations before init" {
    const testing = std.testing;
    local_state = .{};
    var frame: [64]u8 = @splat(0);
    var frame_len: u16 = frame.len;
    var link: LinkState = .up;
    var mac_out: Mac = Mac.zero;

    try testing.expectEqual(@backingInt(NetPalError.invalid_state), sendFrame(&frame, 60));
    try testing.expectEqual(@backingInt(NetPalError.invalid_state), recvFrame(&frame, &frame_len));
    try testing.expectEqual(@backingInt(NetPalError.invalid_state), linkStatus(&link));
    try testing.expectEqual(@backingInt(NetPalError.null_ptr), getMacAddr(null));
    try testing.expectEqual(@backingInt(NetPalError.invalid_state), getMacAddr(&mac_out));
}

const abi_self = @This();

test {
    std.testing.refAllDecls(abi_tests);
}

const abi_tests = struct {
    const abi = abi_self;

    const link_not_ready: u16 = 0x010F;

    var eth_init_result: u16 = 0;
    var eth_deinit_result: u16 = 0;
    var eth_init_calls: u32 = 0;
    var eth_deinit_calls: u32 = 0;
    var eth_attach_calls: u32 = 0;
    var attached_handler: EthHandler = null;
    var eth_link_result: u16 = 0;
    var eth_link_up: u8 = 0;
    var eth_link_calls: u32 = 0;
    var log_error_calls: u32 = 0;
    var log_info_calls: u32 = 0;
    var log_error_val_calls: u32 = 0;
    var log_last_error_message: [:0]const u8 = "";
    var log_last_error_value: u32 = 0;

    fn ethInit() u16 {
        eth_init_calls += 1;
        return eth_init_result;
    }

    fn ethDeinit() u16 {
        eth_deinit_calls += 1;
        return eth_deinit_result;
    }

    fn ethAttachHandler(handler: EthHandler, ctx: ?*anyopaque) void {
        _ = ctx;
        eth_attach_calls += 1;
        attached_handler = handler;
    }

    fn ethLinkStatus(out_status: *EthLink) u16 {
        eth_link_calls += 1;
        if (eth_link_result != 0) return eth_link_result;
        out_status.* = .{ .link_up = eth_link_up, .speed_mbps = 0, .full_duplex = 0, .bmsr = 0 };
        return 0;
    }

    fn logEmitError(log_tag: [:0]const u8, message: [:0]const u8) void {
        _ = log_tag;
        log_error_calls += 1;
        log_last_error_message = message;
    }

    fn logEmitInfo(log_tag: [:0]const u8, message: [:0]const u8) void {
        _ = log_tag;
        _ = message;
        log_info_calls += 1;
    }

    fn logEmitErrorVal(log_tag: [:0]const u8, message: [:0]const u8, value: u32) void {
        _ = log_tag;
        log_error_val_calls += 1;
        log_last_error_message = message;
        log_last_error_value = value;
    }

    fn fix_hooks() abi.Hooks {
        return .{
            .eth_init = ethInit,
            .eth_deinit = ethDeinit,
            .eth_attach_handler = ethAttachHandler,
            .eth_link_status = ethLinkStatus,
            .log_error = logEmitError,
            .log_error_val = logEmitErrorVal,
            .log_info = logEmitInfo,
        };
    }

    fn fix_reset() void {
        eth_init_result = 0;
        eth_deinit_result = 0;
        eth_init_calls = 0;
        eth_deinit_calls = 0;
        eth_attach_calls = 0;
        attached_handler = null;
        eth_link_result = link_not_ready;
        eth_link_up = 0;
        eth_link_calls = 0;
        log_error_calls = 0;
        log_info_calls = 0;
        log_error_val_calls = 0;
        log_last_error_message = "";
        log_last_error_value = 0;
    }

    fn fix_setEthInitResult(result: u16) void {
        eth_init_result = result;
    }

    fn fix_setEthDeinitResult(result: u16) void {
        eth_deinit_result = result;
    }

    fn fix_setEthLinkResult(result: u16) void {
        eth_link_result = result;
    }

    fn fix_setEthLinkUp(link_up: u8) void {
        eth_link_up = link_up;
    }

    fn fix_ethInitCalls() u32 {
        return eth_init_calls;
    }

    fn fix_ethDeinitCalls() u32 {
        return eth_deinit_calls;
    }

    fn fix_ethAttachCalls() u32 {
        return eth_attach_calls;
    }

    fn fix_ethLinkCalls() u32 {
        return eth_link_calls;
    }

    fn fix_attachedHandler() EthHandler {
        return attached_handler;
    }

    fn fix_logErrorCalls() u32 {
        return log_error_calls;
    }

    fn fix_logInfoCalls() u32 {
        return log_info_calls;
    }

    fn fix_logErrorValCalls() u32 {
        return log_error_val_calls;
    }

    fn fix_logLastErrorMessage() []const u8 {
        return log_last_error_message;
    }

    fn fix_logLastErrorValue() u32 {
        return log_last_error_value;
    }

    const impl = abi.implementation;

    const no_mem: u16 = 0x102;
    const invalid_arg: u16 = 0x103;
    const invalid_state: u16 = 0x104;
    const no_data: u16 = 0x10A;
    const hw_init_failed: u16 = 0x201;
    const null_ptr: u16 = 0x504;

    const frame_max: u16 = 1518;

    var event_calls: u32 = 0;
    var last_event_mask: u32 = 0;
    var last_event_ctx: ?*anyopaque = null;

    fn countingEvent(ctx: ?*anyopaque, mask: u32) void {
        event_calls += 1;
        last_event_mask = mask;
        last_event_ctx = ctx;
    }

    const test_mac: impl.Mac = .{ .bytes = .{ 0x02, 0x11, 0x22, 0x33, 0x44, 0x55 } };

    /// Force the singleton back to its pre-init state, as the C suite's
    /// `internal_prep` does, and clear every observation counter.
    fn prep() void {
        abi.setHooks(fix_hooks());
        fix_setEthInitResult(ok);
        fix_setEthDeinitResult(ok);
        _ = abi.deinit();
        fix_reset();
        event_calls = 0;
        last_event_mask = 0;
        last_event_ctx = null;
    }

    fn messageEquals(expected: []const u8) bool {
        return std.mem.eql(u8, fix_logLastErrorMessage(), expected);
    }

    test "init stores the supplied mac and starts the link down" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));

        var got: impl.Mac = impl.Mac.zero;
        try std.testing.expectEqual(ok, abi.getMacAddr(&got));
        try std.testing.expectEqualSlices(u8, &test_mac.bytes, &got.bytes);

        var link: impl.LinkState = .up;
        try std.testing.expectEqual(ok, abi.linkStatus(&link));
        try std.testing.expectEqual(impl.LinkState.down, link);
    }

    test "init with a null mac keeps the all-zero default" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        var got: impl.Mac = test_mac;
        try std.testing.expectEqual(ok, abi.getMacAddr(&got));
        try std.testing.expectEqualSlices(u8, &impl.Mac.zero.bytes, &got.bytes);
    }

    test "init attaches the driver handler and logs the ready line" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        try std.testing.expectEqual(@as(u32, 1), fix_ethInitCalls());
        try std.testing.expectEqual(@as(u32, 1), fix_ethAttachCalls());
        try std.testing.expect(fix_attachedHandler() != null);
        try std.testing.expectEqual(@as(u32, 1), fix_logInfoCalls());
    }

    test "init reports hw_init_failed with the driver code when the driver fails" {
        prep();
        fix_setEthInitResult(0x0207);
        try std.testing.expectEqual(hw_init_failed, abi.init(&test_mac));
        try std.testing.expectEqual(@as(u32, 1), fix_logErrorValCalls());
        try std.testing.expectEqual(@as(u32, 0x0207), fix_logLastErrorValue());
        try std.testing.expect(messageEquals("ra8_eth_init failed"));
    }

    test "a failed init leaves the PAL uninitialized and attaches nothing" {
        prep();
        fix_setEthInitResult(0x0207);
        try std.testing.expectEqual(hw_init_failed, abi.init(null));
        try std.testing.expectEqual(@as(u32, 0), fix_ethAttachCalls());
        var got: impl.Mac = impl.Mac.zero;
        try std.testing.expectEqual(invalid_state, abi.getMacAddr(&got));
    }

    test "deinit before init reports invalid_state and does not call the driver" {
        prep();
        try std.testing.expectEqual(invalid_state, abi.deinit());
        try std.testing.expectEqual(@as(u32, 0), fix_ethDeinitCalls());
    }

    test "deinit detaches the driver handler" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        try std.testing.expectEqual(ok, abi.deinit());
        try std.testing.expectEqual(@as(u32, 1), fix_ethDeinitCalls());
        try std.testing.expect(fix_attachedHandler() == null);
    }

    test "deinit passes the driver's own error code back" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        fix_setEthDeinitResult(0x0204);
        try std.testing.expectEqual(@as(u16, 0x0204), abi.deinit());
        var link: impl.LinkState = .up;
        try std.testing.expectEqual(invalid_state, abi.linkStatus(&link));
    }

    test "set_mac_addr rejects a null descriptor with its own log line" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        try std.testing.expectEqual(null_ptr, abi.setMacAddr(null));
        try std.testing.expectEqual(@as(u32, 1), fix_logErrorCalls());
        try std.testing.expect(messageEquals("set_mac_addr: mac"));
    }

    test "set_mac_addr checks the null guard before the init guard" {
        prep();
        try std.testing.expectEqual(null_ptr, abi.setMacAddr(null));
    }

    test "set_mac_addr before init reports invalid_state" {
        prep();
        try std.testing.expectEqual(invalid_state, abi.setMacAddr(&test_mac));
    }

    test "set then get round-trips a new mac" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        const other: impl.Mac = .{ .bytes = .{ 0x06, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE } };
        try std.testing.expectEqual(ok, abi.setMacAddr(&other));
        var got: impl.Mac = impl.Mac.zero;
        try std.testing.expectEqual(ok, abi.getMacAddr(&got));
        try std.testing.expectEqualSlices(u8, &other.bytes, &got.bytes);
    }

    test "get_mac_addr rejects a null output with its own log line" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        try std.testing.expectEqual(null_ptr, abi.getMacAddr(null));
        try std.testing.expect(messageEquals("get_mac_addr: out_mac"));
    }

    test "get_mac_addr before init reports invalid_state" {
        prep();
        var got: impl.Mac = impl.Mac.zero;
        try std.testing.expectEqual(invalid_state, abi.getMacAddr(&got));
    }

    test "send_frame rejects a null frame with its own log line" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        try std.testing.expectEqual(null_ptr, abi.sendFrame(null, 64));
        try std.testing.expect(messageEquals("send_frame: frame"));
    }

    test "send_frame checks the null guard before the init guard" {
        prep();
        try std.testing.expectEqual(null_ptr, abi.sendFrame(null, 64));
    }

    test "send_frame before init reports invalid_state" {
        prep();
        var buf: [64]u8 = @splat(0);
        try std.testing.expectEqual(invalid_state, abi.sendFrame(&buf, 64));
    }

    test "mcdc: send_frame length decision (len == 0 or len > frame_max)" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        var buf: [frame_max]u8 = @splat(0);
        // V1: both conditions false, the frame is accepted.
        try std.testing.expectEqual(ok, abi.sendFrame(&buf, 64));
        // V2: first condition true, short-circuits.
        try std.testing.expectEqual(invalid_arg, abi.sendFrame(&buf, 0));
        // V3: first false, second true.
        try std.testing.expectEqual(invalid_arg, abi.sendFrame(&buf, frame_max + 1));
        // The boundary itself stays valid.
        try std.testing.expectEqual(ok, abi.sendFrame(&buf, frame_max));
    }

    test "send_frame reports no_mem once the ring is full" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        var buf: [64]u8 = @splat(0x5A);
        var i: u16 = 0;
        while (i < 4) : (i += 1) {
            try std.testing.expectEqual(ok, abi.sendFrame(&buf, 64));
        }
        try std.testing.expectEqual(no_mem, abi.sendFrame(&buf, 64));
    }

    test "recv_frame rejects a null buffer before a null length" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        var len: u16 = frame_max;
        try std.testing.expectEqual(null_ptr, abi.recvFrame(null, &len));
        try std.testing.expect(messageEquals("recv_frame: out_buf"));
    }

    test "recv_frame rejects a null length with its own log line" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        var buf: [frame_max]u8 = @splat(0);
        try std.testing.expectEqual(null_ptr, abi.recvFrame(&buf, null));
        try std.testing.expect(messageEquals("recv_frame: inout_len"));
    }

    test "recv_frame before init reports invalid_state" {
        prep();
        var buf: [frame_max]u8 = @splat(0);
        var len: u16 = frame_max;
        try std.testing.expectEqual(invalid_state, abi.recvFrame(&buf, &len));
    }

    test "recv_frame demands full frame capacity" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        var buf: [frame_max]u8 = @splat(0);
        var short_len: u16 = 64;
        try std.testing.expectEqual(invalid_arg, abi.recvFrame(&buf, &short_len));
        var edge_len: u16 = frame_max - 1;
        try std.testing.expectEqual(invalid_arg, abi.recvFrame(&buf, &edge_len));
    }

    test "recv_frame on an empty ring reports no_data" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        var buf: [frame_max]u8 = @splat(0);
        var len: u16 = frame_max;
        try std.testing.expectEqual(no_data, abi.recvFrame(&buf, &len));
    }

    test "send then recv loops a frame back with its length" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        var frame: [64]u8 = undefined;
        for (&frame, 0..) |*byte, i| byte.* = @intCast(0xA0 +% i);
        try std.testing.expectEqual(ok, abi.sendFrame(&frame, frame.len));

        var buf: [frame_max]u8 = @splat(0);
        var len: u16 = frame_max;
        try std.testing.expectEqual(ok, abi.recvFrame(&buf, &len));
        try std.testing.expectEqual(@as(u16, 64), len);
        try std.testing.expectEqualSlices(u8, &frame, buf[0..64]);

        len = frame_max;
        try std.testing.expectEqual(no_data, abi.recvFrame(&buf, &len));
    }

    test "init resets a ring left full by the previous session" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        var buf: [64]u8 = @splat(0x11);
        var i: u16 = 0;
        while (i < 4) : (i += 1) {
            try std.testing.expectEqual(ok, abi.sendFrame(&buf, 64));
        }
        try std.testing.expectEqual(ok, abi.init(null));
        var out: [frame_max]u8 = @splat(0);
        var len: u16 = frame_max;
        try std.testing.expectEqual(no_data, abi.recvFrame(&out, &len));
    }

    test "link_status rejects a null output with its own log line" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        try std.testing.expectEqual(null_ptr, abi.linkStatus(null));
        try std.testing.expect(messageEquals("link_status: out_state"));
    }

    test "link_status before init reports invalid_state" {
        prep();
        var link: impl.LinkState = .up;
        try std.testing.expectEqual(invalid_state, abi.linkStatus(&link));
    }

    test "set_event_handler before init reports invalid_state" {
        prep();
        try std.testing.expectEqual(invalid_state, abi.setEventHandler(countingEvent, null));
    }

    test "a successful send fans out tx_done to the attached handler" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        var ctx_marker: u32 = 0xC0FFEE;
        try std.testing.expectEqual(ok, abi.setEventHandler(countingEvent, &ctx_marker));
        var buf: [64]u8 = @splat(0);
        try std.testing.expectEqual(ok, abi.sendFrame(&buf, 64));
        try std.testing.expectEqual(@as(u32, 1), event_calls);
        try std.testing.expectEqual(@as(u32, 0x08), last_event_mask);
        try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&ctx_marker)), last_event_ctx);
    }

    test "detaching the handler stops the send fan-out" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        try std.testing.expectEqual(ok, abi.setEventHandler(countingEvent, null));
        try std.testing.expectEqual(ok, abi.setEventHandler(null, null));
        event_calls = 0;
        var buf: [64]u8 = @splat(0);
        try std.testing.expectEqual(ok, abi.sendFrame(&buf, 64));
        try std.testing.expectEqual(@as(u32, 0), event_calls);
    }

    test "a failed send does not fan out an event" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        try std.testing.expectEqual(ok, abi.setEventHandler(countingEvent, null));
        var buf: [64]u8 = @splat(0);
        try std.testing.expectEqual(invalid_arg, abi.sendFrame(&buf, 0));
        try std.testing.expectEqual(@as(u32, 0), event_calls);
    }

    test "mcdc: driver dispatch guard, handler attached and status non-zero" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        try std.testing.expectEqual(ok, abi.setEventHandler(countingEvent, null));
        const handler = fix_attachedHandler() orelse return error.TestUnexpectedResult;
        event_calls = 0;
        handler(null, 0x0000_0004);
        try std.testing.expectEqual(@as(u32, 1), event_calls);
        try std.testing.expectEqual(@as(u32, 0x10), last_event_mask);
    }

    test "mcdc: driver dispatch guard, handler attached and status clear" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        try std.testing.expectEqual(ok, abi.setEventHandler(countingEvent, null));
        const handler = fix_attachedHandler() orelse return error.TestUnexpectedResult;
        event_calls = 0;
        handler(null, 0);
        try std.testing.expectEqual(@as(u32, 0), event_calls);
    }

    test "mcdc: driver dispatch guard, no handler and status non-zero" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        const handler = fix_attachedHandler() orelse return error.TestUnexpectedResult;
        event_calls = 0;
        handler(null, 0xFFFF_FFFF);
        try std.testing.expectEqual(@as(u32, 0), event_calls);
    }

    test "driver dispatch after deinit reaches nobody" {
        prep();
        try std.testing.expectEqual(ok, abi.init(null));
        try std.testing.expectEqual(ok, abi.setEventHandler(countingEvent, null));
        const handler = fix_attachedHandler() orelse return error.TestUnexpectedResult;
        try std.testing.expectEqual(ok, abi.deinit());
        event_calls = 0;
        handler(null, 0xFFFF_FFFF);
        try std.testing.expectEqual(@as(u32, 0), event_calls);
    }

    test "every pre-init entry point reports invalid_state" {
        prep();
        var mac: impl.Mac = impl.Mac.zero;
        var link: impl.LinkState = .up;
        var buf: [frame_max]u8 = @splat(0);
        var len: u16 = frame_max;

        try std.testing.expectEqual(invalid_state, abi.setMacAddr(&test_mac));
        try std.testing.expectEqual(invalid_state, abi.getMacAddr(&mac));
        try std.testing.expectEqual(invalid_state, abi.linkStatus(&link));
        try std.testing.expectEqual(invalid_state, abi.sendFrame(&buf, 64));
        try std.testing.expectEqual(invalid_state, abi.recvFrame(&buf, &len));
        try std.testing.expectEqual(invalid_state, abi.setEventHandler(countingEvent, null));
        try std.testing.expectEqual(invalid_state, abi.deinit());
    }

    test "dispatch with an empty ring reports the controller half alone" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        try std.testing.expectEqual(ok, abi.setEventHandler(countingEvent, null));
        const handler = fix_attachedHandler() orelse return error.TestUnexpectedResult;

        event_calls = 0;
        handler(null, 0x0000_0002);
        try std.testing.expectEqual(@as(u32, 1), event_calls);
        try std.testing.expectEqual(@as(u32, 0x10), last_event_mask);
    }

    test "dispatch with a queued frame ORs rx_ready into the reported mask" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        try std.testing.expectEqual(ok, abi.setEventHandler(countingEvent, null));
        const handler = fix_attachedHandler() orelse return error.TestUnexpectedResult;

        var frame: [64]u8 = @splat(0xA5);
        try std.testing.expectEqual(ok, abi.sendFrame(&frame, frame.len));

        event_calls = 0;
        handler(null, 0x0000_0002);
        try std.testing.expectEqual(@as(u32, 1), event_calls);
        try std.testing.expectEqual(@as(u32, 0x10 | 0x04), last_event_mask);
    }

    test "a queued frame alone is enough to dispatch on a clear status word" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        try std.testing.expectEqual(ok, abi.setEventHandler(countingEvent, null));
        const handler = fix_attachedHandler() orelse return error.TestUnexpectedResult;

        var frame: [64]u8 = @splat(0x5A);
        try std.testing.expectEqual(ok, abi.sendFrame(&frame, frame.len));

        event_calls = 0;
        handler(null, 0);
        try std.testing.expectEqual(@as(u32, 1), event_calls);
        try std.testing.expectEqual(@as(u32, 0x04), last_event_mask);
    }

    test "draining the ring takes rx_ready back out of the dispatched mask" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        try std.testing.expectEqual(ok, abi.setEventHandler(countingEvent, null));
        const handler = fix_attachedHandler() orelse return error.TestUnexpectedResult;

        var frame: [64]u8 = @splat(0x11);
        try std.testing.expectEqual(ok, abi.sendFrame(&frame, frame.len));
        var buf: [frame_max]u8 = @splat(0);
        var len: u16 = frame_max;
        try std.testing.expectEqual(ok, abi.recvFrame(&buf, &len));

        event_calls = 0;
        handler(null, 0x0000_0002);
        try std.testing.expectEqual(@as(u32, 1), event_calls);
        try std.testing.expectEqual(@as(u32, 0x10), last_event_mask);
    }

    test "link_status with an unreadable PHY keeps the cached state and is silent" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        try std.testing.expectEqual(ok, abi.setEventHandler(countingEvent, null));

        event_calls = 0;
        var link: impl.LinkState = .up;
        try std.testing.expectEqual(ok, abi.linkStatus(&link));
        try std.testing.expectEqual(impl.LinkState.down, link);
        try std.testing.expectEqual(@as(u32, 0), event_calls);
    }

    test "link_status with a readable PHY that agrees raises nothing" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        try std.testing.expectEqual(ok, abi.setEventHandler(countingEvent, null));
        fix_setEthLinkResult(ok);
        fix_setEthLinkUp(0);

        event_calls = 0;
        var link: impl.LinkState = .up;
        try std.testing.expectEqual(ok, abi.linkStatus(&link));
        try std.testing.expectEqual(impl.LinkState.down, link);
        try std.testing.expectEqual(@as(u32, 0), event_calls);
    }

    test "link_status raises link_up once when the PHY comes up" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        try std.testing.expectEqual(ok, abi.setEventHandler(countingEvent, null));
        fix_setEthLinkResult(ok);
        fix_setEthLinkUp(1);

        event_calls = 0;
        var link: impl.LinkState = .down;
        try std.testing.expectEqual(ok, abi.linkStatus(&link));
        try std.testing.expectEqual(impl.LinkState.up, link);
        try std.testing.expectEqual(@as(u32, 1), event_calls);
        try std.testing.expectEqual(@as(u32, 0x01), last_event_mask);

        // The edge is a transition, not a level: polling again is silent.
        event_calls = 0;
        try std.testing.expectEqual(ok, abi.linkStatus(&link));
        try std.testing.expectEqual(impl.LinkState.up, link);
        try std.testing.expectEqual(@as(u32, 0), event_calls);
    }

    test "link_status raises link_down when the PHY drops again" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        try std.testing.expectEqual(ok, abi.setEventHandler(countingEvent, null));
        fix_setEthLinkResult(ok);
        fix_setEthLinkUp(1);
        var link: impl.LinkState = .down;
        try std.testing.expectEqual(ok, abi.linkStatus(&link));

        fix_setEthLinkUp(0);
        event_calls = 0;
        try std.testing.expectEqual(ok, abi.linkStatus(&link));
        try std.testing.expectEqual(impl.LinkState.down, link);
        try std.testing.expectEqual(@as(u32, 1), event_calls);
        try std.testing.expectEqual(@as(u32, 0x02), last_event_mask);
    }

    test "a link edge with no handler attached updates the cache anyway" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        fix_setEthLinkResult(ok);
        fix_setEthLinkUp(1);

        event_calls = 0;
        var link: impl.LinkState = .down;
        try std.testing.expectEqual(ok, abi.linkStatus(&link));
        try std.testing.expectEqual(impl.LinkState.up, link);
        try std.testing.expectEqual(@as(u32, 0), event_calls);
    }

    test "link_status rejects a null output before it touches the PHY" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        fix_setEthLinkResult(ok);
        fix_setEthLinkUp(1);

        const before = fix_ethLinkCalls();
        try std.testing.expectEqual(null_ptr, abi.linkStatus(null));
        try std.testing.expectEqual(before, fix_ethLinkCalls());
    }

    test "a pre-init link_status never reads the PHY" {
        prep();
        fix_setEthLinkResult(ok);
        fix_setEthLinkUp(1);

        const before = fix_ethLinkCalls();
        var link: impl.LinkState = .up;
        try std.testing.expectEqual(invalid_state, abi.linkStatus(&link));
        try std.testing.expectEqual(before, fix_ethLinkCalls());
    }

    test "deinit forgets a link the PHY had brought up" {
        prep();
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        fix_setEthLinkResult(ok);
        fix_setEthLinkUp(1);
        var link: impl.LinkState = .down;
        try std.testing.expectEqual(ok, abi.linkStatus(&link));
        try std.testing.expectEqual(impl.LinkState.up, link);

        try std.testing.expectEqual(ok, abi.deinit());
        try std.testing.expectEqual(ok, abi.init(&test_mac));
        fix_setEthLinkResult(0x010F);

        link = .up;
        try std.testing.expectEqual(ok, abi.linkStatus(&link));
        try std.testing.expectEqual(impl.LinkState.down, link);
    }
};
