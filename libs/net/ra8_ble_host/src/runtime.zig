//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Apache NimBLE C-ABI compatibility layer backed by first-party `ra8_ble_host`.
//! Zero heap allocation; runs on both host NPL shims and Cortex-M85 `fw_rtos`.

const builtin = @import("builtin");
const std = @import("std");
pub const abi = @import("nimble_abi_types.zig");
pub const alloc = @import("nimble_port_alloc.zig");
pub const npl = @import("nimble_npl_threadx.zig");
const hci_ra8_ble = @import("ble_hci_ra8_ble.zig");
const types = @import("types.zig");
const gap = @import("gap.zig");
const host = @import("host.zig");
const gatt = @import("gatt.zig");
const hci = @import("hci.zig");

const is_64 = @sizeOf(usize) == 8;

const mbuf_count: usize = 16;
const mbuf_cap: usize = 288;
const evt_buf_count: usize = 16;
const evt_buf_cap: usize = 260;
const rx_slots: usize = 16;
const h4_cmd: u8 = 0x01;
const h4_acl: u8 = 0x02;
const h4_evt: u8 = 0x04;

const OsMbufPkthdr = abi.OsMbufPkthdr;
const OsMbuf = abi.OsMbuf;

const RxSlot = struct {
    in_use: bool = false,
    len: u16 = 0,
    pkt: [evt_buf_cap]u8 = @splat(0),
    ev: [32]u8 align(8) = @splat(0),
};

pub const GapEventFn = *const fn (*BleGapEvent, ?*anyopaque) i32;
const SyncCb = *const fn () void;

pub const BleGapConnDesc = extern struct {
    bytes: [44]u8 align(2) = @splat(0),
};

pub const BleGapEvent = extern struct {
    type: u8 = 0,
    rest: [if (is_64) 55 else 51]u8 = @splat(0),
};

pub const BleGapAdvParams = extern struct {
    conn_mode: u8 = 0,
    disc_mode: u8 = 0,
    itvl_min: u16 = 0,
    itvl_max: u16 = 0,
    channel_map: u8 = 0,
    filter_policy: u8 = 0,
    high_duty_cycle: u8 = 0,
    _pad: u8 = 0,
};

pub const BleUuid16 = extern struct {
    uuid_type: u8 = 16,
    value: u16 = 0,
};

pub const LlOps = struct {
    ll_init: *const fn () void = hci_ra8_ble.ble_transport_ll_init,
    to_ll_cmd: *const fn (?*anyopaque) i32 = hci_ra8_ble.ble_transport_to_ll_cmd_impl,
    to_ll_acl: *const fn (?*OsMbuf) i32 = hci_ra8_ble.ble_transport_to_ll_acl_impl,
};

var ll_ops: LlOps = .{};

pub fn setLlOps(ops: LlOps) void {
    ll_ops = ops;
}

pub fn resetLlOps() void {
    ll_ops = .{};
}

fn ble_npl_eventq_init(evq: ?*anyopaque) void {
    npl.eventqInit(evq);
}
fn ble_npl_eventq_put(evq: ?*anyopaque, ev: ?*anyopaque) void {
    npl.eventqPut(evq, ev);
}
fn ble_npl_eventq_get(evq: ?*anyopaque, tmo: u32) ?*anyopaque {
    return npl.eventqGet(evq, tmo);
}
fn ble_npl_event_init(ev: ?*anyopaque, fn_cb: ?*const anyopaque, arg: ?*anyopaque) void {
    npl.eventInit(ev, fn_cb, arg);
}
fn ble_npl_event_run(ev: ?*anyopaque) void {
    npl.eventRun(ev);
}
fn ble_npl_time_get() u32 {
    return npl.timeGet();
}
fn ble_npl_hw_enter_critical() u32 {
    return npl.enterCritical();
}
fn ble_npl_hw_exit_critical(ctx: u32) void {
    npl.exitCritical(ctx);
}
fn ble_transport_ll_init() void {
    ll_ops.ll_init();
}
fn ble_transport_to_ll_cmd_impl(buf: ?*anyopaque) i32 {
    return ll_ops.to_ll_cmd(buf);
}
fn ble_transport_to_ll_acl_impl(om: ?*OsMbuf) i32 {
    return ll_ops.to_ll_acl(om);
}

pub var ble_hs_cfg: [if (is_64) 88 else 44]u8 align(@alignOf(usize)) = @splat(0);

var s_dflt_eventq: [560]u8 align(8) = @splat(0);
var s_sync_ev: [32]u8 align(8) = @splat(0);
var s_rx_slots: [rx_slots]RxSlot = @splat(.{});
var s_mbufs: [mbuf_count]OsMbuf = @splat(.{});
var s_mbuf_hdrs: [mbuf_count]OsMbufPkthdr = @splat(.{});
var s_mbuf_bufs: [mbuf_count][mbuf_cap]u8 = @splat(@splat(0));
var s_mbuf_used: [mbuf_count]bool = @splat(false);
var s_evt_bufs: [evt_buf_count][evt_buf_cap]u8 = @splat(@splat(0));
var s_evt_used: [evt_buf_count]bool = @splat(false);

pub const CsPrngFn = *const fn (out: [*]u8, len: usize) bool;
var s_csprng_fn: ?CsPrngFn = null;
var s_test_rng_fn: ?CsPrngFn = null;

/// Install a hardware TRNG / CSPRNG fill callback for BLE LESC keys, nonces, and RPAs.
pub fn setCsprngFn(cb: ?CsPrngFn) void {
    @atomicStore(?CsPrngFn, &s_csprng_fn, cb, .release);
}

/// Host-test-only RNG injection seam (no-op outside host unit tests).
pub fn setTestRngFn(cb: ?CsPrngFn) void {
    if (comptime builtin.is_test and builtin.os.tag != .freestanding) {
        @atomicStore(?CsPrngFn, &s_test_rng_fn, cb, .release);
    }
}

/// True when a production CSPRNG callback is installed.
pub fn hasCsprng() bool {
    return @atomicLoad(?CsPrngFn, &s_csprng_fn, .acquire) != null;
}
var s_gap_cb: ?GapEventFn = null;
var s_gap_arg: ?*anyopaque = null;
var s_dev_name: [32]u8 = init_name: {
    var b: [32]u8 = @splat(0);
    @memcpy(b[0..8], "EK-RA8D2");
    break :init_name b;
};
var s_dev_name_len: u8 = 8;
var s_battery_pct: u8 = 85;
var s_services_inited: bool = false;

/// Fill `out` from the installed CSPRNG callback. Fails closed (zeroing `out`
/// and returning `false`) whenever no CSPRNG is installed or the callback fails.
pub fn tryFillRandom(out: []u8) bool {
    if (out.len == 0) return true;
    if (@atomicLoad(?CsPrngFn, &s_csprng_fn, .acquire)) |cb| {
        if (cb(out.ptr, out.len)) return true;
        std.crypto.secureZero(u8, out);
        return false;
    }
    if (comptime builtin.is_test and builtin.os.tag != .freestanding) {
        if (@atomicLoad(?CsPrngFn, &s_test_rng_fn, .acquire)) |test_cb| {
            if (test_cb(out.ptr, out.len)) return true;
            std.crypto.secureZero(u8, out);
            return false;
        }
    }
    std.crypto.secureZero(u8, out);
    return false;
}

fn rngFill(_: ?*anyopaque, out: []u8) void {
    if (tryFillRandom(out)) return;
    std.crypto.secureZero(u8, out);
    @panic("ra8_ble_host: CSPRNG unavailable (fail-closed; call setCsprngFn)");
}

fn llTransportSend(_: ?*anyopaque, h4_pkt: []const u8) types.BleError!void {
    if (h4_pkt.len < 2) return error.InvalidLength;
    switch (h4_pkt[0]) {
        h4_cmd => {
            const payload = h4_pkt[1..];
            if (payload.len > evt_buf_cap) return error.BufferTooSmall;
            const buf = ble_transport_alloc_evt(0) orelse return error.OutOfResources;
            const dst: [*]u8 = @ptrCast(buf);
            @memcpy(dst[0..payload.len], payload);
            if (ble_transport_to_ll_cmd_impl(buf) != abi.nimble_ok) return error.TransportFailed;
        },
        h4_acl => {
            const payload = h4_pkt[1..];
            const om = ble_transport_alloc_acl_from_ll() orelse return error.OutOfResources;
            mbufAppend(om, payload.ptr, @intCast(payload.len)) catch {
                _ = os_mbuf_free_chain(om);
                return error.BufferTooSmall;
            };
            if (ble_transport_to_ll_acl_impl(om) != abi.nimble_ok) return error.TransportFailed;
        },
        else => return error.InvalidPacketType,
    }
}

const transport = types.Transport{ .ctx = null, .send_h4 = llTransportSend };
const rng = types.Rng{ .ctx = null, .fill_bytes = rngFill };

var s_host: host.Host = host.Host.init(transport, rng);

fn readUsizeAt(bytes: []const u8, off: usize) usize {
    return std.mem.readInt(usize, bytes[off..][0..@sizeOf(usize)], .little);
}

fn writeIntAt(comptime T: type, dst: []u8, off: usize, val: T) void {
    std.mem.writeInt(T, dst[off..][0..@sizeOf(T)], val, .little);
}

fn emitGapEvent(ev: *BleGapEvent) void {
    if (s_gap_cb) |cb| {
        _ = cb(ev, s_gap_arg);
    }
}

fn onHostEvent(_: ?*anyopaque, ev: host.Event) void {
    switch (ev) {
        .gap => |gev| switch (gev) {
            .synced => {
                const ptr = readUsizeAt(&ble_hs_cfg, if (is_64) 32 else 16);
                if (ptr != 0) {
                    const cb: SyncCb = @ptrFromInt(ptr);
                    cb();
                }
            },
            .connected => |c_ev| {
                var gev_c = BleGapEvent{ .type = 0 };
                const raw = std.mem.asBytes(&gev_c);
                writeIntAt(i32, raw, if (is_64) 8 else 4, 0);
                writeIntAt(u16, raw, if (is_64) 12 else 8, c_ev.conn_handle);
                emitGapEvent(&gev_c);
            },
            .connect_failed => |st| {
                var gev_c = BleGapEvent{ .type = 0 };
                const raw = std.mem.asBytes(&gev_c);
                writeIntAt(i32, raw, if (is_64) 8 else 4, @intCast(st));
                emitGapEvent(&gev_c);
            },
            .disconnected => |d_ev| {
                var gev_c = BleGapEvent{ .type = 1 };
                const raw = std.mem.asBytes(&gev_c);
                writeIntAt(i32, raw, if (is_64) 8 else 4, @intCast(d_ev.reason));
                writeIntAt(u16, raw, if (is_64) 44 else 40, d_ev.conn_handle);
                emitGapEvent(&gev_c);
            },
            .adv_failed => |st| {
                var gev_c = BleGapEvent{ .type = 9 };
                const raw = std.mem.asBytes(&gev_c);
                writeIntAt(i32, raw, if (is_64) 8 else 4, @intCast(st));
                emitGapEvent(&gev_c);
            },
            else => {},
        },
        .gatt_server => |sev| switch (sev) {
            .mtu_changed => |m| {
                var gev_c = BleGapEvent{ .type = 15 };
                const raw = std.mem.asBytes(&gev_c);
                writeIntAt(u16, raw, if (is_64) 8 else 4, m.conn_handle);
                writeIntAt(u16, raw, if (is_64) 12 else 8, m.mtu);
                emitGapEvent(&gev_c);
            },
            .subscribe => |sub| {
                var gev_c = BleGapEvent{ .type = 14 };
                const raw = std.mem.asBytes(&gev_c);
                writeIntAt(u16, raw, if (is_64) 8 else 4, sub.conn_handle);
                writeIntAt(u16, raw, if (is_64) 10 else 6, sub.value_handle);
                emitGapEvent(&gev_c);
            },
            else => {},
        },
        else => {},
    }
}

fn syncEventCb(_: ?*anyopaque) void {
    s_host.startSync() catch {};
}

fn rxEventCb(ev_opt: ?*anyopaque) void {
    const ev = ev_opt orelse return;
    const base = @intFromPtr(&s_rx_slots[0].ev);
    const cur = @intFromPtr(ev);
    if (cur < base) return;
    const idx = (cur - base) / @sizeOf(RxSlot);
    if (idx >= rx_slots) return;

    var local: [evt_buf_cap]u8 = undefined;
    var n: usize = 0;
    const crit = ble_npl_hw_enter_critical();
    if (s_rx_slots[idx].in_use) {
        n = @min(s_rx_slots[idx].len, evt_buf_cap);
        @memcpy(local[0..n], s_rx_slots[idx].pkt[0..n]);
        s_rx_slots[idx].in_use = false;
        s_rx_slots[idx].len = 0;
    }
    ble_npl_hw_exit_critical(crit);
    if (n > 0) {
        s_host.onH4Rx(local[0..n]) catch {};
    }
}

fn pushRxPacket(h4_pkt: []const u8) types.BleError!void {
    if (h4_pkt.len == 0 or h4_pkt.len > evt_buf_cap) return error.InvalidLength;
    const crit = ble_npl_hw_enter_critical();
    var found: ?usize = null;
    for (&s_rx_slots, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.in_use = true;
            slot.len = @intCast(h4_pkt.len);
            @memcpy(slot.pkt[0..h4_pkt.len], h4_pkt);
            found = i;
            break;
        }
    }
    ble_npl_hw_exit_critical(crit);
    const idx = found orelse return error.OutOfResources;
    ble_npl_event_init(&s_rx_slots[idx].ev, @ptrCast(&rxEventCb), null);
    ble_npl_eventq_put(&s_dflt_eventq, &s_rx_slots[idx].ev);
}

pub fn ble_transport_alloc_evt(_: i32) ?*anyopaque {
    const crit = ble_npl_hw_enter_critical();
    defer ble_npl_hw_exit_critical(crit);
    for (&s_evt_used, 0..) |*used, i| {
        if (!used.*) {
            used.* = true;
            s_evt_bufs[i] = @splat(0);
            return @ptrCast(&s_evt_bufs[i][0]);
        }
    }
    return null;
}

pub fn ble_transport_free(buf_opt: ?*anyopaque) void {
    const buf = buf_opt orelse return;
    const addr = @intFromPtr(buf);
    const crit = ble_npl_hw_enter_critical();
    defer ble_npl_hw_exit_critical(crit);
    for (&s_evt_bufs, 0..) |*arr, i| {
        if (addr == @intFromPtr(&arr.*[0])) {
            s_evt_used[i] = false;
            return;
        }
    }
}

pub fn os_msys_get_pkthdr(_: u16, _: u16) ?*OsMbuf {
    const crit = ble_npl_hw_enter_critical();
    defer ble_npl_hw_exit_critical(crit);
    for (&s_mbuf_used, 0..) |*used, i| {
        if (!used.*) {
            used.* = true;
            s_mbuf_hdrs[i] = .{};
            s_mbufs[i] = .{
                .om_data = &s_mbuf_bufs[i],
                .om_flags = 0,
                .om_pkthdr_len = 0,
                .om_len = 0,
                .om_omp = &s_mbuf_hdrs[i],
                .om_next = null,
                .om_databuf = &s_mbuf_bufs[i],
            };
            return &s_mbufs[i];
        }
    }
    return null;
}

pub fn ble_transport_alloc_acl_from_ll() ?*OsMbuf {
    return os_msys_get_pkthdr(0, 0);
}

pub fn os_mbuf_len(om_opt: ?*const OsMbuf) u16 {
    const om = om_opt orelse return 0;
    return om.om_len;
}

fn mbufAppend(om_opt: ?*OsMbuf, data_opt: ?*const anyopaque, len: u16) types.BleError!void {
    const om = om_opt orelse return error.InvalidParameter;
    if (len == 0) return;
    const data: [*]const u8 = @ptrCast(data_opt orelse return error.InvalidParameter);
    const buf = om.om_data orelse return error.InvalidParameter;
    if (@as(usize, om.om_len) + @as(usize, len) > mbuf_cap) return error.BufferTooSmall;
    @memcpy(buf[om.om_len .. om.om_len + len], data[0..len]);
    om.om_len += len;
    if (om.om_omp) |hdr| hdr.omp_len = om.om_len;
}

pub fn os_mbuf_append(om_opt: ?*OsMbuf, data_opt: ?*const anyopaque, len: u16) i32 {
    return abi.toNimbleStatus(mbufAppend(om_opt, data_opt, len));
}

fn mbufCopydata(om_opt: ?*const OsMbuf, off: i32, len: i32, dst_opt: ?*anyopaque) types.BleError!void {
    const om = om_opt orelse return error.InvalidParameter;
    if (off < 0 or len < 0) return error.InvalidParameter;
    const uoff: usize = @intCast(off);
    const ulen: usize = @intCast(len);
    if (ulen == 0) return;
    if (uoff + ulen > om.om_len) return error.InvalidLength;
    const src = om.om_data orelse return error.InvalidParameter;
    const dst: [*]u8 = @ptrCast(dst_opt orelse return error.InvalidParameter);
    @memcpy(dst[0..ulen], src[uoff .. uoff + ulen]);
}

pub fn os_mbuf_copydata(om_opt: ?*const OsMbuf, off: i32, len: i32, dst_opt: ?*anyopaque) i32 {
    return abi.toNimbleStatus(mbufCopydata(om_opt, off, len, dst_opt));
}

pub fn os_mbuf_free_chain(om_opt: ?*OsMbuf) i32 {
    const om = om_opt orelse return abi.nimble_ok;
    const addr = @intFromPtr(om);
    const crit = ble_npl_hw_enter_critical();
    defer ble_npl_hw_exit_critical(crit);
    for (&s_mbufs, 0..) |*slot, i| {
        if (addr == @intFromPtr(slot)) {
            s_mbuf_used[i] = false;
            return abi.nimble_ok;
        }
    }
    return abi.nimble_ok;
}

fn toHsEvt(buf_opt: ?*anyopaque) types.BleError!void {
    const buf = buf_opt orelse return error.InvalidParameter;
    defer ble_transport_free(buf);
    const src: [*]const u8 = @ptrCast(buf);
    const params_len: usize = src[1];
    if (2 + params_len >= evt_buf_cap) return error.BufferTooSmall;
    var pkt: [evt_buf_cap]u8 = undefined;
    pkt[0] = h4_evt;
    @memcpy(pkt[1 .. 3 + params_len], src[0 .. 2 + params_len]);
    try pushRxPacket(pkt[0 .. 3 + params_len]);
}

pub fn ble_transport_to_hs_evt(buf_opt: ?*anyopaque) i32 {
    return abi.toNimbleStatus(toHsEvt(buf_opt));
}

fn toHsAcl(om_opt: ?*OsMbuf) types.BleError!void {
    const om = om_opt orelse return error.InvalidParameter;
    defer _ = os_mbuf_free_chain(om);
    const total: usize = om.om_len;
    if (1 + total > evt_buf_cap) return error.BufferTooSmall;
    var pkt: [evt_buf_cap]u8 = undefined;
    pkt[0] = h4_acl;
    if (total > 0) {
        try mbufCopydata(om, 0, @intCast(total), &pkt[1]);
    }
    try pushRxPacket(pkt[0 .. 1 + total]);
}

pub fn ble_transport_to_hs_acl(om_opt: ?*OsMbuf) i32 {
    return abi.toNimbleStatus(toHsAcl(om_opt));
}

pub fn nimble_port_get_dflt_eventq() ?*anyopaque {
    return @ptrCast(&s_dflt_eventq);
}

pub fn nimble_port_init() void {
    s_rx_slots = @splat(.{});
    s_mbuf_used = @splat(false);
    s_evt_used = @splat(false);
    s_gap_cb = null;
    s_gap_arg = null;
    s_services_inited = false;
    s_host = host.Host.init(transport, rng);
    s_host.setEventCallback(onHostEvent, null);
    ble_npl_eventq_init(&s_dflt_eventq);
    ble_transport_ll_init();
    ble_npl_event_init(&s_sync_ev, @ptrCast(&syncEventCb), null);
    ble_npl_eventq_put(&s_dflt_eventq, &s_sync_ev);
}

pub fn nimble_port_run() void {
    const evq = nimble_port_get_dflt_eventq();
    while (true) {
        if (ble_npl_eventq_get(evq, 0xFFFF_FFFF)) |ev| {
            ble_npl_event_run(ev);
        }
    }
}

pub fn ble_hs_util_ensure_addr(_: i32) i32 {
    return 0;
}

pub fn ble_hs_id_infer_auto(_: i32, out_addr_type_opt: ?*u8) i32 {
    if (out_addr_type_opt) |p| p.* = 0;
    return 0;
}

fn copyIdAddr(out_id_addr_opt: ?[*]u8, out_is_nrpa_opt: ?*i32) types.BleError!void {
    const dst = out_id_addr_opt orelse return error.InvalidParameter;
    const addr = s_host.gap_sm.ownAddr();
    @memcpy(dst[0..6], &addr.bytes);
    if (out_is_nrpa_opt) |nrpa| nrpa.* = 0;
}

pub fn ble_hs_id_copy_addr(_: u8, out_id_addr_opt: ?[*]u8, out_is_nrpa_opt: ?*i32) i32 {
    return abi.toNimbleStatus(copyIdAddr(out_id_addr_opt, out_is_nrpa_opt));
}

fn setAdvFields(fields_opt: ?[*]const u8) types.BleError!void {
    const f = fields_opt orelse return error.InvalidParameter;
    var b = gap.AdBuilder{};
    const flags = f[0];
    if (flags != 0) try b.addFlags(flags);

    const uuids_ptr = readUsizeAt(f[0..if (is_64) 200 else 104], if (is_64) 8 else 4);
    const num_uuids16 = f[if (is_64) 16 else 8];
    const uuids_complete = (f[if (is_64) 17 else 9] & 1) != 0;
    if (uuids_ptr != 0 and num_uuids16 > 0) {
        const arr: [*]const BleUuid16 = @ptrFromInt(uuids_ptr);
        var vals: [12]u16 = undefined;
        const n: usize = @min(num_uuids16, vals.len);
        for (0..n) |i| vals[i] = arr[i].value;
        try b.addUuid16List(vals[0..n], uuids_complete);
    }

    const name_ptr = readUsizeAt(f[0..if (is_64) 200 else 104], if (is_64) 56 else 28);
    const name_len = f[if (is_64) 64 else 32];
    const name_complete = (f[if (is_64) 65 else 33] & 1) != 0;
    if (name_ptr != 0 and name_len > 0) {
        const ns: [*]const u8 = @ptrFromInt(name_ptr);
        try b.addName(ns[0..name_len], name_complete);
    }

    try s_host.gap_sm.setAdvertisingData(b.slice());
}

pub fn ble_gap_adv_set_fields(fields_opt: ?[*]const u8) i32 {
    return abi.toNimbleStatus(setAdvFields(fields_opt));
}

fn startAdv(
    adv_params_opt: ?*const BleGapAdvParams,
    cb_opt: ?GapEventFn,
    cb_arg: ?*anyopaque,
) types.BleError!void {
    s_gap_cb = cb_opt;
    s_gap_arg = cb_arg;
    var p = hci.AdvParams{};
    if (adv_params_opt) |ap| {
        if (ap.itvl_min != 0) p.interval_min = ap.itvl_min;
        if (ap.itvl_max != 0) p.interval_max = ap.itvl_max;
        if (ap.channel_map != 0) p.channel_map = ap.channel_map;
        p.filter_policy = ap.filter_policy;
    }
    try s_host.gap_sm.startAdvertising(p, &s_host.flow);
    _ = try s_host.pumpTx();
}

pub fn ble_gap_adv_start(
    _: u8,
    _: ?*const anyopaque,
    _: i32,
    adv_params_opt: ?*const BleGapAdvParams,
    cb_opt: ?GapEventFn,
    cb_arg: ?*anyopaque,
) i32 {
    return abi.toNimbleStatus(startAdv(adv_params_opt, cb_opt, cb_arg));
}

fn stopAdv() types.BleError!void {
    try s_host.gap_sm.stopAdvertising(&s_host.flow);
    _ = try s_host.pumpTx();
}

pub fn ble_gap_adv_stop() i32 {
    return abi.toNimbleStatus(stopAdv());
}

fn findConn(handle: u16, out_desc_opt: ?*BleGapConnDesc) types.BleError!void {
    const out = out_desc_opt orelse return error.InvalidParameter;
    const conn = s_host.gap_sm.findConnConst(@truncate(handle)) orelse return error.NotFound;
    out.* = .{};
    @memcpy(out.bytes[12..18], &conn.peer_addr.bytes);
    writeIntAt(u16, &out.bytes, 32, conn.handle);
}

pub fn ble_gap_conn_find(handle: u16, out_desc_opt: ?*BleGapConnDesc) i32 {
    return abi.toNimbleStatus(findConn(handle, out_desc_opt));
}

fn ensureServices() void {
    if (!s_services_inited) {
        s_host.db.clear();
        s_host.db.initStandardServices(s_dev_name[0..s_dev_name_len], s_battery_pct) catch {};
        s_services_inited = true;
    }
}

pub fn ble_svc_gap_init() void {
    ensureServices();
}

pub fn ble_svc_gatt_init() void {
    ensureServices();
}

pub fn ble_svc_bas_init() void {
    ensureServices();
}

fn setDeviceName(name_opt: ?[*:0]const u8) types.BleError!void {
    const src = name_opt orelse return error.InvalidParameter;
    var n: usize = 0;
    while (n < s_dev_name.len - 1 and src[n] != 0) : (n += 1) {
        s_dev_name[n] = src[n];
    }
    s_dev_name[n] = 0;
    s_dev_name_len = @intCast(n);
    if (s_services_inited and s_host.db.device_name_handle != 0) {
        try s_host.db.setValue(s_host.db.device_name_handle, s_dev_name[0..s_dev_name_len]);
    }
}

pub fn ble_svc_gap_device_name_set(name_opt: ?[*:0]const u8) i32 {
    return abi.toNimbleStatus(setDeviceName(name_opt));
}

fn setBatteryLevel(level: u8) types.BleError!void {
    s_battery_pct = level;
    if (s_services_inited and s_host.db.battery_level_handle != 0) {
        try s_host.db.setBatteryLevel(level);
    }
}

pub fn ble_svc_bas_battery_level_set(level: u8) i32 {
    return abi.toNimbleStatus(setBatteryLevel(level));
}

pub fn ble_store_config_read(_: i32, _: ?*const anyopaque, _: ?*anyopaque) i32 {
    return abi.toNimbleStatus(error.NotFound);
}

pub fn ble_store_config_write(_: i32, _: ?*const anyopaque) i32 {
    return 0;
}

pub fn ble_store_config_delete(_: i32, _: ?*const anyopaque) i32 {
    return 0;
}

pub fn ble_store_util_status_rr(_: ?*anyopaque, _: ?*anyopaque) i32 {
    return 0;
}

comptime {
    _ = alloc;
}

test {
    std.testing.refAllDecls(runtime_tests);
}

const runtime_tests = struct {
    const ble = @import("root.zig");

    const compat = ble.runtime;
    const t_npl = ble.npl;

    var s_tx_cmds: u32 = 0;

    fn mockLlInit() void {}
    fn mockToLlCmd(buf: ?*anyopaque) i32 {
        if (buf) |b| compat.ble_transport_free(b);
        s_tx_cmds += 1;
        return 0;
    }
    fn mockToLlAcl(om: ?*compat.abi.OsMbuf) i32 {
        _ = compat.os_mbuf_free_chain(om);
        return 0;
    }
    fn mockEvqInit(_: ?*anyopaque) void {}
    fn mockEvqPut(_: ?*anyopaque, _: ?*anyopaque) void {}
    fn mockEvqGet(_: ?*anyopaque, _: u32) ?*anyopaque {
        return null;
    }
    fn mockEvInit(_: ?*anyopaque, _: ?*const anyopaque, _: ?*anyopaque) void {}
    fn mockEvRun(_: ?*anyopaque) void {}
    fn mockTimeGet() u32 {
        return 1;
    }
    fn mockEnterCrit() u32 {
        return 0;
    }
    fn mockExitCrit(_: u32) void {}

    test "runtime mbuf lifecycle and adv field encoding" {
        t_npl.setOps(.{
            .eventq_init = mockEvqInit,
            .eventq_put = mockEvqPut,
            .eventq_get = mockEvqGet,
            .event_init = mockEvInit,
            .event_run = mockEvRun,
            .time_get = mockTimeGet,
            .hw_enter_critical = mockEnterCrit,
            .hw_exit_critical = mockExitCrit,
        });
        defer t_npl.resetOps();
        compat.setLlOps(.{
            .ll_init = mockLlInit,
            .to_ll_cmd = mockToLlCmd,
            .to_ll_acl = mockToLlAcl,
        });
        defer compat.resetLlOps();

        const om = compat.ble_transport_alloc_acl_from_ll() orelse return error.OutOfMemory;
        const payload = [_]u8{ 1, 2, 3, 4 };
        try std.testing.expectEqual(@as(i32, 0), compat.os_mbuf_append(om, &payload, payload.len));
        try std.testing.expectEqual(@as(u16, 4), compat.os_mbuf_len(om));
        var out: [4]u8 = @splat(0);
        try std.testing.expectEqual(@as(i32, 0), compat.os_mbuf_copydata(om, 0, 4, &out));
        try std.testing.expectEqualSlices(u8, &payload, &out);
        try std.testing.expectEqual(compat.abi.nimble_ok, compat.os_mbuf_free_chain(om));

        // Verify typed internal errors translate cleanly at NimBLE C-ABI boundary.
        try std.testing.expectEqual(compat.abi.nimble_err, compat.os_mbuf_append(null, &payload, payload.len));
        try std.testing.expectEqual(compat.abi.nimble_err, compat.os_mbuf_copydata(null, 0, 1, &out));
        try std.testing.expectEqual(compat.abi.nimble_err, compat.ble_hs_id_copy_addr(0, null, null));
        try std.testing.expectEqual(compat.abi.nimble_err, compat.ble_gap_adv_set_fields(null));
        try std.testing.expectEqual(compat.abi.nimble_err, compat.ble_gap_conn_find(0x1234, null));
        try std.testing.expectEqual(compat.abi.nimble_err, compat.ble_svc_gap_device_name_set(null));
        try std.testing.expectEqual(compat.abi.nimble_err, compat.ble_store_config_read(0, null, null));
    }

    test "runtime RNG fails closed when CSPRNG unset or failing and honors injected callbacks" {
        const MockRng = struct {
            fn okFill(out: [*]u8, len: usize) bool {
                for (0..len) |i| out[i] = @truncate(0xA0 + i);
                return true;
            }
            fn failFill(out: [*]u8, len: usize) bool {
                for (0..len) |i| out[i] = 0xEE;
                return false;
            }
            fn testFill(out: [*]u8, len: usize) bool {
                for (0..len) |i| out[i] = @truncate(0x50 + i);
                return true;
            }
        };

        compat.setCsprngFn(null);
        compat.setTestRngFn(null);
        defer {
            compat.setCsprngFn(null);
            compat.setTestRngFn(null);
        }

        try std.testing.expect(!compat.hasCsprng());
        var buf: [16]u8 = @splat(0xCC);
        try std.testing.expect(!compat.tryFillRandom(&buf));
        for (buf) |b| try std.testing.expectEqual(@as(u8, 0), b);

        // Failing CSPRNG must fail closed and scrub partial output (no fallback).
        compat.setCsprngFn(MockRng.failFill);
        compat.setTestRngFn(MockRng.testFill);
        @memset(&buf, 0xCC);
        try std.testing.expect(!compat.tryFillRandom(&buf));
        for (buf) |b| try std.testing.expectEqual(@as(u8, 0), b);

        // Working CSPRNG fills output cleanly.
        compat.setCsprngFn(MockRng.okFill);
        try std.testing.expect(compat.hasCsprng());
        try std.testing.expect(compat.tryFillRandom(&buf));
        try std.testing.expectEqual(@as(u8, 0xA0), buf[0]);
        try std.testing.expectEqual(@as(u8, 0xAF), buf[15]);

        // Explicit host-test-only RNG hook works when production CSPRNG is unset.
        compat.setCsprngFn(null);
        try std.testing.expect(compat.tryFillRandom(&buf));
        try std.testing.expectEqual(@as(u8, 0x50), buf[0]);
    }
};
