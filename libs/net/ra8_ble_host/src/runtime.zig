//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig BLE host runtime backed by `ra8_ble_host.host.Host`.
//! Zero heap allocation; uses `fw_rtos` native primitives on freestanding
//! targets and deterministic synchronous draining on host tests.

const builtin = @import("builtin");
const std = @import("std");
const hci_ra8_ble = @import("ble_hci_ra8_ble.zig");
const types = @import("types.zig");
const gap = @import("gap.zig");
const host = @import("host.zig");
const hci = @import("hci.zig");
const ble_opts = @import("ble_host_options");

const use_rtos = ble_opts.has_rtos_runtime and builtin.os.tag == .freestanding;

const rx_queue_cap: usize = 16;
const rx_pkt_max: usize = 260;

pub const TxFn = *const fn (h4_pkt: []const u8) types.BleError!void;
pub const CsPrngFn = *const fn (out: [*]u8, len: usize) bool;

pub const Config = struct {
    device_name: []const u8 = "EK-RA8D2",
    initial_battery_pct: u8 = 85,
    auto_restart_adv: bool = false,
    event_cb: ?host.EventCallback = null,
    event_ctx: ?*anyopaque = null,
};

const RxSlot = struct {
    len: u16 = 0,
    pkt: [rx_pkt_max]u8 = @splat(0),
};

var s_tx_fn: TxFn = hci_ra8_ble.sendH4;
var s_csprng_fn: ?CsPrngFn = null;
var s_test_rng_fn: ?CsPrngFn = null;

var s_rx_ring: [rx_queue_cap]RxSlot = @splat(.{});
var s_rx_head: usize = 0;
var s_rx_tail: usize = 0;
var s_rx_count: usize = 0;
var s_sync_pending: bool = false;

var s_dev_name: [32]u8 = init_name: {
    var b: [32]u8 = @splat(0);
    @memcpy(b[0..8], "EK-RA8D2");
    break :init_name b;
};
var s_dev_name_len: u8 = 8;
var s_battery_pct: u8 = 85;

var s_rx_sem: if (use_rtos) @import("fw_rtos").fw_os_rtos.SemStorage else void =
    if (use_rtos) .{} else {};
var s_rx_sem_ready: if (use_rtos) bool else void = if (use_rtos) false else {};

fn enterCritical() u32 {
    if (comptime !use_rtos) return 0;
    return @import("rtos_runtime").FwOs.irqLock();
}

fn exitCritical(key: u32) void {
    if (comptime !use_rtos) return;
    @import("rtos_runtime").FwOs.irqUnlock(key);
}

fn initRxSem() void {
    if (comptime !use_rtos) return;
    const rt = @import("rtos_runtime");
    rt.ensureInit();
    if (s_rx_sem_ready) {
        _ = rt.FwOs.semDeinit(&s_rx_sem);
        s_rx_sem_ready = false;
    }
    if (rt.FwOs.semInit(&s_rx_sem, 0) == @import("fw_rtos").fw_os_rtos.Err.ok) {
        s_rx_sem_ready = true;
    }
}

fn signalWork() void {
    if (comptime !use_rtos) return;
    if (s_rx_sem_ready) {
        _ = @import("rtos_runtime").FwOs.semGive(&s_rx_sem);
    }
}

fn waitWork() void {
    if (comptime !use_rtos) return;
    if (s_rx_sem_ready) {
        _ = @import("rtos_runtime").FwOs.semTake(&s_rx_sem, @import("fw_rtos").fw_os_rtos.wait_forever);
    } else {
        @import("rtos_runtime").FwOs.threadYield();
    }
}

/// Override outbound H4 TX callback (defaults to `ble_hci_ra8_ble.sendH4`).
pub fn setTxFn(cb: TxFn) void {
    s_tx_fn = cb;
}

/// Restore default outbound H4 TX callback (`ble_hci_ra8_ble.sendH4`).
pub fn resetTxFn() void {
    s_tx_fn = hci_ra8_ble.sendH4;
}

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

fn transportSend(_: ?*anyopaque, h4_pkt: []const u8) types.BleError!void {
    return s_tx_fn(h4_pkt);
}

const transport = types.Transport{ .ctx = null, .send_h4 = transportSend };
const rng = types.Rng{ .ctx = null, .fill_bytes = rngFill };

var s_host: host.Host = host.Host.init(transport, rng);

/// Initialize static BLE host runtime, register GAP/GATT/Battery standard
/// services, and queue initial controller reset/sync handshake.
pub fn init(cfg: Config) types.BleError!void {
    const key = enterCritical();
    s_rx_head = 0;
    s_rx_tail = 0;
    s_rx_count = 0;
    s_sync_pending = true;
    exitCritical(key);

    initRxSem();

    s_host = host.Host.init(transport, rng);
    s_host.setEventCallback(cfg.event_cb, cfg.event_ctx);
    s_host.gap_sm.auto_restart_adv = cfg.auto_restart_adv;

    const n = @min(cfg.device_name.len, s_dev_name.len);
    s_dev_name = @splat(0);
    if (n > 0) {
        @memcpy(s_dev_name[0..n], cfg.device_name[0..n]);
        s_dev_name_len = @intCast(n);
    } else {
        @memcpy(s_dev_name[0..8], "EK-RA8D2");
        s_dev_name_len = 8;
    }
    s_battery_pct = @min(cfg.initial_battery_pct, 100);

    try s_host.db.initStandardServices(s_dev_name[0..s_dev_name_len], s_battery_pct);
    signalWork();
}

/// Reset static BLE host runtime state.
pub fn deinit() void {
    const key = enterCritical();
    s_rx_head = 0;
    s_rx_tail = 0;
    s_rx_count = 0;
    s_sync_pending = false;
    exitCritical(key);
    s_host = host.Host.init(transport, rng);
}

/// Queue an inbound H4 packet (`[type][header][payload]`) for host processing.
pub fn enqueueH4Rx(h4_pkt: []const u8) types.BleError!void {
    if (h4_pkt.len == 0 or h4_pkt.len > rx_pkt_max) return error.InvalidLength;
    const key = enterCritical();
    if (s_rx_count >= rx_queue_cap) {
        exitCritical(key);
        return error.OutOfResources;
    }
    const idx = s_rx_tail;
    s_rx_ring[idx].len = @intCast(h4_pkt.len);
    @memcpy(s_rx_ring[idx].pkt[0..h4_pkt.len], h4_pkt);
    s_rx_tail = (s_rx_tail + 1) % rx_queue_cap;
    s_rx_count += 1;
    exitCritical(key);
    signalWork();
}

/// Return true if sync or inbound H4 packets are queued for host processing.
pub fn hasPendingWork() bool {
    const key = enterCritical();
    defer exitCritical(key);
    return s_sync_pending or s_rx_count > 0;
}

/// Process at most one queued sync request or inbound H4 packet.
pub fn stepOnce() bool {
    var do_sync = false;
    var local: [rx_pkt_max]u8 = undefined;
    var n: usize = 0;

    const key = enterCritical();
    if (s_sync_pending) {
        s_sync_pending = false;
        do_sync = true;
    } else if (s_rx_count > 0) {
        const idx = s_rx_head;
        n = @min(s_rx_ring[idx].len, rx_pkt_max);
        @memcpy(local[0..n], s_rx_ring[idx].pkt[0..n]);
        s_rx_ring[idx].len = 0;
        s_rx_head = (s_rx_head + 1) % rx_queue_cap;
        s_rx_count -= 1;
    }
    exitCritical(key);

    if (do_sync) {
        s_host.startSync() catch {};
        return true;
    }
    if (n > 0) {
        s_host.onH4Rx(local[0..n]) catch {};
        return true;
    }
    return false;
}

/// Drain up to `budget` queued host work items synchronously.
pub fn drain(budget: usize) usize {
    var processed: usize = 0;
    while (processed < budget) : (processed += 1) {
        if (!stepOnce()) break;
    }
    return processed;
}

/// Run the BLE host event loop indefinitely on freestanding targets.
pub fn run() noreturn {
    while (true) {
        while (stepOnce()) {}
        waitWork();
    }
}

/// Set raw GAP advertising data bytes.
pub fn setAdvertisingData(adv_data: []const u8) types.BleError!void {
    try s_host.gap_sm.setAdvertisingData(adv_data);
}

/// Start GAP advertising with the given HCI parameters and pump outbound TX.
pub fn startAdvertising(params: hci.AdvParams) types.BleError!void {
    try s_host.gap_sm.startAdvertising(params, &s_host.flow);
    _ = try s_host.pumpTx();
}

/// Update GAP Device Name characteristic value.
pub fn setDeviceName(name: []const u8) types.BleError!void {
    if (name.len == 0 or name.len > s_dev_name.len) return error.InvalidParameter;
    s_dev_name = @splat(0);
    @memcpy(s_dev_name[0..name.len], name);
    s_dev_name_len = @intCast(name.len);
    if (s_host.db.device_name_handle == 0) return error.NotFound;
    try s_host.db.setValue(s_host.db.device_name_handle, s_dev_name[0..s_dev_name_len]);
}

/// Update Battery Service level characteristic (`0..=100`).
pub fn setBatteryLevel(pct: u8) types.BleError!void {
    if (pct > 100) return error.InvalidParameter;
    s_battery_pct = pct;
    try s_host.db.setBatteryLevel(pct);
}

/// Return the controller's synced public BD_ADDR.
pub fn ownAddr() types.BdAddr {
    return s_host.gap_sm.ownAddr();
}

/// Look up an active GAP connection by handle.
pub fn getConnection(handle: u12) ?gap.Connection {
    if (s_host.gap_sm.findConnConst(handle)) |conn| {
        return conn.*;
    }
    return null;
}

/// Access the underlying `host.Host` instance for advanced inspection/control.
pub fn hostPtr() *host.Host {
    return &s_host;
}

test {
    std.testing.refAllDecls(runtime_tests);
}

const runtime_tests = struct {
    const rt = @import("runtime.zig");

    var s_tx_cmds: u32 = 0;

    fn mockTx(pkt: []const u8) types.BleError!void {
        if (pkt.len < 2) return error.InvalidLength;
        s_tx_cmds += 1;
    }

    test "runtime init, queue lifecycle, advertising config, and service setters" {
        s_tx_cmds = 0;
        rt.setTxFn(mockTx);
        defer rt.resetTxFn();

        try rt.init(.{
            .device_name = "EK-RA8D2",
            .initial_battery_pct = 90,
        });
        defer rt.deinit();

        try std.testing.expect(rt.hasPendingWork());
        try std.testing.expect(rt.stepOnce());
        try std.testing.expect(s_tx_cmds >= 1);

        var ad = gap.AdBuilder{};
        try ad.addFlags(gap.AdFlags.le_general_disc | gap.AdFlags.br_edr_not_supported);
        try ad.addName("EK-RA8D2", true);
        try ad.addUuid16List(&.{@import("gatt.zig").Uuid16.battery_service}, true);
        try rt.setAdvertisingData(ad.slice());

        try rt.setDeviceName("RA8-TEST");
        try rt.setBatteryLevel(75);
        try std.testing.expectError(error.InvalidParameter, rt.setDeviceName(""));
        try std.testing.expectError(error.InvalidParameter, rt.setBatteryLevel(101));
        try std.testing.expectError(error.InvalidLength, rt.enqueueH4Rx(&.{}));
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

        rt.setCsprngFn(null);
        rt.setTestRngFn(null);
        defer {
            rt.setCsprngFn(null);
            rt.setTestRngFn(null);
        }

        try std.testing.expect(!rt.hasCsprng());
        var buf: [16]u8 = @splat(0xCC);
        try std.testing.expect(!rt.tryFillRandom(&buf));
        for (buf) |b| try std.testing.expectEqual(@as(u8, 0), b);

        // Failing CSPRNG must fail closed and scrub partial output (no fallback).
        rt.setCsprngFn(MockRng.failFill);
        rt.setTestRngFn(MockRng.testFill);
        @memset(&buf, 0xCC);
        try std.testing.expect(!rt.tryFillRandom(&buf));
        for (buf) |b| try std.testing.expectEqual(@as(u8, 0), b);

        // Working CSPRNG fills output cleanly.
        rt.setCsprngFn(MockRng.okFill);
        try std.testing.expect(rt.hasCsprng());
        try std.testing.expect(rt.tryFillRandom(&buf));
        try std.testing.expectEqual(@as(u8, 0xA0), buf[0]);
        try std.testing.expectEqual(@as(u8, 0xAF), buf[15]);

        // Explicit host-test-only RNG hook works when production CSPRNG is unset.
        rt.setCsprngFn(null);
        try std.testing.expect(rt.tryFillRandom(&buf));
        try std.testing.expectEqual(@as(u8, 0x50), buf[0]);
    }
};
