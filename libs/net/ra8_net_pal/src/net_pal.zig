//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig `ra8_net_pal` implementation over `ra8_eth` with a minimal 3-symbol
//! archive bridge (`ra8_net_pal_send_frame`, `ra8_net_pal_recv_frame`,
//! `ra8_net_pal_state`) for untouched `ra8_io.a` / `ra8_nsc.a` consumers.

const std = @import("std");
const builtin = @import("builtin");
const build_config = @import("build_config");

pub const implementation = @import("internal/root.zig");

pub const Mac = implementation.Mac;
pub const LinkState = implementation.LinkState;
const fw_err = @import("fw_core").err;
pub const NetPalError = enum(u16) {
    ok = fw_err.k_ra8_ok,
    no_mem = fw_err.k_ra8_err_no_mem,
    invalid_arg = fw_err.k_ra8_err_invalid_arg,
    invalid_state = fw_err.k_ra8_err_invalid_state,
    no_data = fw_err.k_ra8_err_no_data,
    hw_init_failed = fw_err.k_ra8_err_hw_init_failed,
    null_ptr = fw_err.k_ra8_err_null_ptr,
};

const tag: [:0]const u8 = "NET_PAL";
const fw_core_log = @import("fw_core").log;
const ra8_hal = @import("ra8_hal");
const logError = fw_core_log.emitError;
const logErrorVal = fw_core_log.emitErrorVal;
const logInfo = fw_core_log.emitInfo;

/// Stack-facing event callback.
pub const EventFn = *const fn (ctx: ?*anyopaque, event_mask: u32) callconv(.c) void;

const EthLink = ra8_hal.eth.Link;
const ra8_eth_init = ra8_hal.abi.ra8_eth_init;
const ra8_eth_deinit = ra8_hal.abi.ra8_eth_deinit;
const ra8_eth_attach_handler = ra8_hal.abi.ra8_eth_attach_handler;
const ra8_eth_link_status = ra8_hal.abi.ra8_eth_link_status;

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
const use_archive_state = @hasDecl(build_config, "use_archive_state") and build_config.use_archive_state;
extern fn ra8_net_pal_state() callconv(.c) *State;

fn getState() *State {
    if (comptime use_archive_state) return ra8_net_pal_state();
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
    if (ra8_eth_link_status(&link) != ok) {
        return implementation.event_none;
    }
    const observed: LinkState = if (link.link_up != 0) .up else .down;
    const edge = implementation.linkEdge(observed, st.link_state);
    st.link_state = observed;
    return edge;
}

fn ethEvent(ctx: ?*anyopaque, status_mask: u32) callconv(.c) void {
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
    const eth_err = ra8_eth_init();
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

    ra8_eth_attach_handler(ethEvent, null);
    logInfo(tag, "PAL ready");
    return ok;
}

/// Tear the PAL singleton down and release `ra8_eth`.
pub fn deinit() u16 {
    const st = getState();
    if (!st.initialized) {
        return @backingInt(NetPalError.invalid_state);
    }
    ra8_eth_attach_handler(null, null);
    const err = ra8_eth_deinit();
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

// Archive-owner bridge symbols for untouched `ra8_io.a` / `ra8_nsc.a`.
fn bridgeSendFrame(frame: ?[*]const u8, len: u16) callconv(.c) u16 {
    return sendFrame(frame, len);
}

fn bridgeRecvFrame(out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) u16 {
    return recvFrame(out_buf, inout_len);
}

fn bridgeState() callconv(.c) *State {
    return &local_state;
}

comptime {
    if (!builtin.is_test) {
        if (use_archive_state) {
            @export(&bridgeState, .{ .name = "ra8_net_pal_state", .linkage = .weak });
        } else {
            @export(&bridgeSendFrame, .{ .name = "ra8_net_pal_send_frame" });
            @export(&bridgeRecvFrame, .{ .name = "ra8_net_pal_recv_frame" });
            @export(&bridgeState, .{ .name = "ra8_net_pal_state" });
        }
    }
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
