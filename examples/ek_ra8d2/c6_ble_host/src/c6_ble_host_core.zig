//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware-free `ra8_ble_host` GAP/GATT peripheral core over `ble_hci_c6link`.

const std = @import("std");
const c6link = @import("fw_c6link");
const ext_ic = @import("ra8_ext_ic");
const ble = @import("ra8_ble_host");

const ok: u16 = 0;
const not_initialized: u16 = 271;
const ra8_c6link_announce_transfers: u16 = 8;
const ra8_ble_addr_bytes: usize = 6;
const c6_ble_host_name_max: usize = 31;

pub const battery_init: u8 = 85;

pub const Evt = enum(u8) {
    sync_ok = 0,
    adv_ok = 1,
    adv_fail = 2,
    connected = 3,
    conn_fail = 4,
    disconn = 5,
    subscribe = 6,
    mtu = 7,
    host_reset = 8,
};

pub const Ra8C6linkFwVersion = extern struct {
    major: u32 = 0,
    minor: u32 = 0,
    patch: u32 = 0,
    chip_id: u32 = 0,
    target: [16]u8 = @splat(0),
    target_len: u8 = 0,
};

pub const Ra8C6linkTransport = extern struct {
    transfer: ?*const fn (?*anyopaque, [*]const u8, [*]u8, u16) u16 = null,
    handshake_active: ?*const fn (?*anyopaque) bool = null,
    delay_ms: ?*const fn (?*anyopaque, u16) void = null,
    ctx: ?*anyopaque = null,
};

const Ra8C6linkCfg = extern struct {
    transport: Ra8C6linkTransport = .{},
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
    event_cb: ?*const anyopaque = null,
    rx_cb: ?*const anyopaque = null,
    cb_ctx: ?*anyopaque = null,
};

const Ra8BleConfig = extern struct {
    use_external_osc: u8 = 0,
    deep_sleep_enable: u8 = 0,
};

pub const State = extern struct {
    link_opened: bool = false,
    ready_ok: bool = false,
    ble_opened: bool = false,
    c6_bound: bool = false,
    hs_bound: bool = false,
    synced: bool = false,
    advertising: bool = false,
    connected: bool = false,
    own_addr_type: u8 = 0,
    battery_level: u8 = 0,
    bd_addr: [ra8_ble_addr_bytes]u8 = @splat(0),
    peer_addr: [ra8_ble_addr_bytes]u8 = @splat(0),
    conn_handle: u16 = 0,
    mtu: u16 = 0,
    subscribe_attr_handle: u16 = 0,
    last_status: i32 = 0,
    reset_reason: i32 = 0,
    sync_count: u32 = 0,
    adv_starts: u32 = 0,
    connect_count: u32 = 0,
    disconnect_count: u32 = 0,
    subscribe_count: u32 = 0,
    fw: Ra8C6linkFwVersion = .{},
    open_err: u16 = 0,
    ready_err: u16 = 0,
    ble_err: u16 = 0,
};

pub const LinkCfg = extern struct {
    link: ?*anyopaque = null,
    transport: Ra8C6linkTransport = .{},
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
};

pub const AppCfg = struct {
    device_name: []const u8 = "EK-RA8D2",
    initial_battery_pct: u8 = battery_init,
    notify_cb: ?*const fn (?*anyopaque, Evt, *const State) void = null,
    notify_ctx: ?*anyopaque = null,
};

const fw_c6link_open = c6link.abi.fw_c6link_open;
const fw_c6link_await_ready = c6link.abi.fw_c6link_await_ready;
const ra8_ble_open = ext_ic.abi.ra8_ble_open;
const ra8_ble_close = ext_ic.abi.ra8_ble_close;
const ble_hci_c6link_init = ble.hci_c6link.ble_hci_c6link_init;
const ble_hci_c6link_deinit = ble.hci_c6link.ble_hci_c6link_deinit;

var state: State = .{};
var notify_cb_val: ?*const fn (?*anyopaque, Evt, *const State) void = null;
var notify_ctx_val: ?*anyopaque = null;
var dev_name: [c6_ble_host_name_max]u8 = init_name: {
    var b: [c6_ble_host_name_max]u8 = @splat(0);
    @memcpy(b[0..8], "EK-RA8D2");
    break :init_name b;
};
var dev_name_len: u8 = 8;

fn emitNotify(evt: Evt) void {
    if (notify_cb_val) |cb| {
        cb(notify_ctx_val, evt, &state);
    }
}

fn startAdvertising() void {
    var ad = ble.gap.AdBuilder{};
    ad.addFlags(ble.gap.AdFlags.le_general_disc | ble.gap.AdFlags.br_edr_not_supported) catch {
        state.advertising = false;
        state.last_status = -1;
        emitNotify(.adv_fail);
        return;
    };
    ad.addName(dev_name[0..dev_name_len], true) catch {
        state.advertising = false;
        state.last_status = -1;
        emitNotify(.adv_fail);
        return;
    };
    ad.addUuid16List(&.{ble.gatt.Uuid16.battery_service}, true) catch {
        state.advertising = false;
        state.last_status = -1;
        emitNotify(.adv_fail);
        return;
    };

    ble.runtime.setAdvertisingData(ad.slice()) catch {
        state.advertising = false;
        state.last_status = -1;
        emitNotify(.adv_fail);
        return;
    };

    ble.runtime.startAdvertising(.{}) catch {
        state.advertising = false;
        state.last_status = -1;
        emitNotify(.adv_fail);
        return;
    };

    state.advertising = true;
    state.last_status = 0;
    state.adv_starts +%= 1;
    emitNotify(.adv_ok);
}

fn onHostEvent(_: ?*anyopaque, ev: ble.host.Event) void {
    switch (ev) {
        .gap => |gev| switch (gev) {
            .synced => |s| {
                state.bd_addr = s.bd_addr.bytes;
                state.own_addr_type = 0;
                state.synced = true;
                state.last_status = 0;
                state.sync_count +%= 1;
                emitNotify(.sync_ok);
                startAdvertising();
            },
            .connected => |c_ev| {
                state.connected = true;
                state.advertising = false;
                state.last_status = 0;
                state.conn_handle = c_ev.conn_handle;
                state.peer_addr = c_ev.peer_addr.bytes;
                state.connect_count +%= 1;
                emitNotify(.connected);
            },
            .connect_failed => |st| {
                state.connected = false;
                state.last_status = @intCast(st);
                emitNotify(.conn_fail);
                startAdvertising();
            },
            .disconnected => |d_ev| {
                state.connected = false;
                state.advertising = false;
                state.last_status = @intCast(d_ev.reason);
                state.conn_handle = d_ev.conn_handle;
                state.disconnect_count +%= 1;
                emitNotify(.disconn);
                startAdvertising();
            },
            .adv_failed => |st| {
                state.advertising = false;
                state.last_status = @intCast(st);
                emitNotify(.adv_fail);
            },
            else => {},
        },
        .gatt_server => |sev| switch (sev) {
            .mtu_changed => |m| {
                state.conn_handle = m.conn_handle;
                state.mtu = m.mtu;
                emitNotify(.mtu);
            },
            .subscribe => |sub| {
                state.subscribe_attr_handle = sub.value_handle;
                state.subscribe_count +%= 1;
                emitNotify(.subscribe);
            },
            else => {},
        },
        .hardware_error => |code| {
            state.synced = false;
            state.advertising = false;
            state.connected = false;
            state.reset_reason = @intCast(code);
            emitNotify(.host_reset);
        },
        else => {},
    }
}

fn setDeviceName(name: []const u8) void {
    const src = if (name.len > 0) name else "EK-RA8D2";
    const n = @min(src.len, c6_ble_host_name_max);
    dev_name = @splat(0);
    @memcpy(dev_name[0..n], src[0..n]);
    dev_name_len = @intCast(n);
}

pub fn bindLink(cfg_opt: ?*const LinkCfg) bool {
    state.open_err = not_initialized;
    state.ready_err = not_initialized;
    state.ble_err = not_initialized;
    const cfg = cfg_opt orelse return false;
    const link = cfg.link orelse return false;
    const arena = cfg.arena orelse return false;

    const lcfg = Ra8C6linkCfg{ .transport = cfg.transport, .arena = arena, .arena_bytes = cfg.arena_bytes };
    state.open_err = fw_c6link_open(link, &lcfg);
    if (state.open_err != ok) return false;
    state.link_opened = true;

    state.ready_err = fw_c6link_await_ready(link, ra8_c6link_announce_transfers, &state.fw);
    if (state.ready_err != ok) return false;
    state.ready_ok = true;

    const bcfg = Ra8BleConfig{};
    state.ble_err = ra8_ble_open(&bcfg);
    if (state.ble_err != ok) return false;
    state.ble_opened = true;

    state.ble_err = ble_hci_c6link_init(link);
    if (state.ble_err != ok) return false;
    state.c6_bound = true;

    state.ble_err = ble.hci_ra8_ble.init();
    if (state.ble_err != ok) return false;
    state.hs_bound = true;
    return true;
}

pub fn stackInit(cfg_opt: ?*const AppCfg) bool {
    const cfg = cfg_opt orelse return false;
    notify_cb_val = cfg.notify_cb;
    notify_ctx_val = cfg.notify_ctx;
    state.battery_level = cfg.initial_battery_pct;
    setDeviceName(cfg.device_name);

    ble.runtime.init(.{
        .device_name = dev_name[0..dev_name_len],
        .initial_battery_pct = state.battery_level,
        .auto_restart_adv = false,
        .event_cb = onHostEvent,
        .event_ctx = null,
    }) catch return false;
    return true;
}

pub fn getState(out_opt: ?*State) void {
    if (out_opt) |out| {
        out.* = state;
    }
}

pub fn resetState() void {
    _ = ble.hci_ra8_ble.deinit();
    _ = ble_hci_c6link_deinit();
    ble.runtime.deinit();
    if (state.ble_opened) {
        _ = ra8_ble_close();
    }
    notify_cb_val = null;
    notify_ctx_val = null;
    state = .{};
    setDeviceName("EK-RA8D2");
}
