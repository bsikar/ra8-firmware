//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware-free Apache NimBLE GAP/GATT peripheral core over ble_hci_c6link.

const c6link = @import("fw_c6link");
const ble = @import("ra8_ble_host");
const is_64 = @sizeOf(usize) == 8;

const k_ra8_ok: u16 = 0;
const k_ra8_err_not_initialized: u16 = 271;
const k_ra8_c6link_announce_transfers: u16 = 8;
const k_ra8_ble_addr_bytes: usize = 6;
const k_c6_ble_nimble_bas_uuid16: u16 = 0x180F;
const k_c6_ble_nimble_name_max: usize = 31;

const BLE_HS_ADV_F_DISC_GEN: u8 = 0x02;
const BLE_HS_ADV_F_BREDR_UNSUP: u8 = 0x04;
const BLE_GAP_CONN_MODE_UND: u8 = 2;
const BLE_GAP_DISC_MODE_GEN: u8 = 2;
const BLE_HS_FOREVER: i32 = 0x7FFF_FFFF;
const BLE_UUID_TYPE_16: u8 = 16;

const BLE_GAP_EVENT_CONNECT: u8 = 0;
const BLE_GAP_EVENT_DISCONNECT: u8 = 1;
const BLE_GAP_EVENT_ADV_COMPLETE: u8 = 9;
const BLE_GAP_EVENT_SUBSCRIBE: u8 = 14;
const BLE_GAP_EVENT_MTU: u8 = 15;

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
    transfer: ?*const fn (?*anyopaque, [*]const u8, [*]u8, u16) callconv(.c) u16 = null,
    handshake_active: ?*const fn (?*anyopaque) callconv(.c) bool = null,
    delay_ms: ?*const fn (?*anyopaque, u16) callconv(.c) void = null,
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

pub const C6BleNimbleState = extern struct {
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
    bd_addr: [k_ra8_ble_addr_bytes]u8 = @splat(0),
    peer_addr: [k_ra8_ble_addr_bytes]u8 = @splat(0),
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

pub const C6BleNimbleLinkCfg = extern struct {
    link: ?*anyopaque = null,
    transport: Ra8C6linkTransport = .{},
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
};

pub const C6BleNimbleAppCfg = extern struct {
    device_name: ?[*:0]const u8 = null,
    initial_battery_pct: u8 = 0,
    notify_cb: ?*const fn (?*anyopaque, u8, *const C6BleNimbleState) callconv(.c) void = null,
    notify_ctx: ?*anyopaque = null,
};

const BleUuid16 = extern struct {
    uuid_type: u8 = BLE_UUID_TYPE_16,
    value: u16 = 0,
};

const BleHsAdvFields = extern struct {
    bytes: [if (is_64) 200 else 104]u8 align(@alignOf(usize)) = @splat(0),
};

const BleGapAdvParams = extern struct {
    conn_mode: u8 = 0,
    disc_mode: u8 = 0,
    itvl_min: u16 = 0,
    itvl_max: u16 = 0,
    channel_map: u8 = 0,
    filter_policy: u8 = 0,
    high_duty_cycle: u8 = 0,
    _pad: u8 = 0,
};

const BleGapConnDesc = extern struct {
    bytes: [44]u8 align(2) = @splat(0),
};

const BleGapEvent = extern struct {
    type: u8 = 0,
    rest: [if (is_64) 55 else 51]u8 = @splat(0),
};

comptime {
    if (@sizeOf(BleHsAdvFields) != (if (is_64) 200 else 104)) @compileError("BleHsAdvFields size");
    if (@sizeOf(BleGapAdvParams) != 10) @compileError("BleGapAdvParams size");
    if (@sizeOf(BleGapConnDesc) != 44) @compileError("BleGapConnDesc size");
    if (@sizeOf(BleGapEvent) != (if (is_64) 56 else 52)) @compileError("BleGapEvent size");
}

const ble_hs_cfg = &ble.runtime.ble_hs_cfg;

fn fw_c6link_open(link: *anyopaque, cfg: *const Ra8C6linkCfg) u16 {
    return c6link.abi.fw_c6link_open(link, cfg);
}
fn fw_c6link_await_ready(link: *anyopaque, max_transfers: u16, out_fw: *Ra8C6linkFwVersion) u16 {
    return c6link.abi.fw_c6link_await_ready(link, max_transfers, out_fw);
}
extern fn ra8_ble_open(cfg: *const Ra8BleConfig) callconv(.c) u16;
extern fn ra8_ble_close() callconv(.c) u16;
const ble_hci_c6link_init = ble.hci_c6link.ble_hci_c6link_init;
const ble_hci_c6link_deinit = ble.hci_c6link.ble_hci_c6link_deinit;
const ble_hci_ra8_ble_init = ble.hci_ra8_ble.ble_hci_ra8_ble_init;
const ble_hci_ra8_ble_deinit = ble.hci_ra8_ble.ble_hci_ra8_ble_deinit;

fn ble_gap_adv_set_fields(adv_fields: *const BleHsAdvFields) i32 {
    return ble.runtime.ble_gap_adv_set_fields(@ptrCast(adv_fields));
}
fn ble_gap_adv_start(own_addr_type: u8, direct_addr: ?*const anyopaque, duration_ms: i32, adv_params: *const BleGapAdvParams, cb: ?*const fn (*BleGapEvent, ?*anyopaque) callconv(.c) i32, cb_arg: ?*anyopaque) i32 {
    return ble.runtime.ble_gap_adv_start(own_addr_type, direct_addr, duration_ms, @ptrCast(@alignCast(adv_params)), @ptrCast(cb), cb_arg);
}
fn ble_gap_conn_find(handle: u16, out_desc: *BleGapConnDesc) i32 {
    return ble.runtime.ble_gap_conn_find(handle, @ptrCast(@alignCast(out_desc)));
}
const ble_hs_util_ensure_addr = ble.runtime.ble_hs_util_ensure_addr;
const ble_hs_id_infer_auto = ble.runtime.ble_hs_id_infer_auto;
const ble_hs_id_copy_addr = ble.runtime.ble_hs_id_copy_addr;
const nimble_port_init = ble.runtime.nimble_port_init;
const ble_svc_gap_init = ble.runtime.ble_svc_gap_init;
const ble_svc_gatt_init = ble.runtime.ble_svc_gatt_init;
const ble_svc_bas_init = ble.runtime.ble_svc_bas_init;
const ble_svc_gap_device_name_set = ble.runtime.ble_svc_gap_device_name_set;
const ble_svc_bas_battery_level_set = ble.runtime.ble_svc_bas_battery_level_set;
const ble_store_config_read = ble.runtime.ble_store_config_read;
const ble_store_config_write = ble.runtime.ble_store_config_write;
const ble_store_config_delete = ble.runtime.ble_store_config_delete;
const ble_store_util_status_rr = ble.runtime.ble_store_util_status_rr;

var s_state = C6BleNimbleState{};
var s_notify_cb: ?*const fn (?*anyopaque, u8, *const C6BleNimbleState) callconv(.c) void = null;
var s_notify_ctx: ?*anyopaque = null;
var s_dev_name: [k_c6_ble_nimble_name_max + 1]u8 = init: {
    var buf: [k_c6_ble_nimble_name_max + 1]u8 = @splat(0);
    @memcpy(buf[0..8], "EK-RA8D2");
    break :init buf;
};
var s_dev_name_len: u8 = 8;

const k_bas_uuid = BleUuid16{ .uuid_type = BLE_UUID_TYPE_16, .value = k_c6_ble_nimble_bas_uuid16 };

fn writeFieldPtr(bytes: []u8, off: usize, val: usize) void {
    const p: *usize = @ptrCast(@alignCast(&bytes[off]));
    p.* = val;
}

fn readIntAt(comptime T: type, base: [*]const u8, off: usize) T {
    const p: *const T = @ptrCast(@alignCast(&base[off]));
    return p.*;
}

fn emitNotify(evt: Evt) void {
    if (s_notify_cb) |cb| {
        cb(s_notify_ctx, @backingInt(evt), &s_state);
    }
}

fn startAdvertising() void {
    var fields = BleHsAdvFields{};
    fields.bytes[0] = BLE_HS_ADV_F_DISC_GEN | BLE_HS_ADV_F_BREDR_UNSUP;
    writeFieldPtr(&fields.bytes, if (is_64) 8 else 4, @intFromPtr(&k_bas_uuid));
    fields.bytes[if (is_64) 16 else 8] = 1;
    fields.bytes[if (is_64) 17 else 9] = 1;
    writeFieldPtr(&fields.bytes, if (is_64) 56 else 28, @intFromPtr(&s_dev_name));
    fields.bytes[if (is_64) 64 else 32] = s_dev_name_len;
    fields.bytes[if (is_64) 65 else 33] = 1;

    var rc = ble_gap_adv_set_fields(&fields);
    if (rc != 0) {
        s_state.advertising = false;
        s_state.last_status = rc;
        emitNotify(.adv_fail);
        return;
    }

    const adv_params = BleGapAdvParams{
        .conn_mode = BLE_GAP_CONN_MODE_UND,
        .disc_mode = BLE_GAP_DISC_MODE_GEN,
    };
    rc = ble_gap_adv_start(s_state.own_addr_type, null, BLE_HS_FOREVER, &adv_params, gapEventCb, null);
    if (rc != 0) {
        s_state.advertising = false;
        s_state.last_status = rc;
        emitNotify(.adv_fail);
        return;
    }
    s_state.advertising = true;
    s_state.last_status = 0;
    s_state.adv_starts +%= 1;
    emitNotify(.adv_ok);
}

fn capturePeerAddr(conn_handle: u16) void {
    var desc = BleGapConnDesc{};
    if (ble_gap_conn_find(conn_handle, &desc) == 0) {
        @memcpy(&s_state.peer_addr, desc.bytes[12..18]);
    }
}

fn gapEventCb(event_opt: ?*BleGapEvent, arg: ?*anyopaque) callconv(.c) i32 {
    _ = arg;
    const event = event_opt orelse return 0;
    const raw: [*]const u8 = @ptrCast(event);
    switch (event.type) {
        BLE_GAP_EVENT_CONNECT => {
            s_state.advertising = false;
            const status = readIntAt(i32, raw, if (is_64) 8 else 4);
            const handle = readIntAt(u16, raw, if (is_64) 12 else 8);
            s_state.last_status = status;
            if (status == 0) {
                s_state.connected = true;
                s_state.conn_handle = handle;
                s_state.connect_count +%= 1;
                capturePeerAddr(handle);
                emitNotify(.connected);
            } else {
                s_state.connected = false;
                emitNotify(.conn_fail);
                startAdvertising();
            }
        },
        BLE_GAP_EVENT_DISCONNECT => {
            s_state.connected = false;
            s_state.advertising = false;
            s_state.last_status = readIntAt(i32, raw, if (is_64) 8 else 4);
            s_state.conn_handle = readIntAt(u16, raw, if (is_64) 44 else 40);
            s_state.disconnect_count +%= 1;
            emitNotify(.disconn);
            startAdvertising();
        },
        BLE_GAP_EVENT_ADV_COMPLETE => {
            s_state.advertising = false;
            startAdvertising();
        },
        BLE_GAP_EVENT_SUBSCRIBE => {
            s_state.subscribe_attr_handle = readIntAt(u16, raw, if (is_64) 10 else 6);
            s_state.subscribe_count +%= 1;
            emitNotify(.subscribe);
        },
        BLE_GAP_EVENT_MTU => {
            s_state.conn_handle = readIntAt(u16, raw, if (is_64) 8 else 4);
            s_state.mtu = readIntAt(u16, raw, if (is_64) 12 else 8);
            emitNotify(.mtu);
        },
        else => {},
    }
    return 0;
}

fn onSync() callconv(.c) void {
    var rc = ble_hs_util_ensure_addr(0);
    if (rc != 0) {
        s_state.synced = false;
        s_state.last_status = rc;
        emitNotify(.adv_fail);
        return;
    }
    rc = ble_hs_id_infer_auto(0, &s_state.own_addr_type);
    if (rc != 0) {
        s_state.synced = false;
        s_state.last_status = rc;
        emitNotify(.adv_fail);
        return;
    }
    _ = ble_hs_id_copy_addr(s_state.own_addr_type, &s_state.bd_addr, null);
    s_state.synced = true;
    s_state.last_status = 0;
    s_state.sync_count +%= 1;
    emitNotify(.sync_ok);
    startAdvertising();
}

fn onReset(reason: i32) callconv(.c) void {
    s_state.synced = false;
    s_state.advertising = false;
    s_state.connected = false;
    s_state.reset_reason = reason;
    emitNotify(.host_reset);
}

fn setDeviceName(name_opt: ?[*:0]const u8) void {
    const src: [*:0]const u8 = if (name_opt) |n| (if (n[0] != 0) n else "EK-RA8D2") else "EK-RA8D2";
    var len: usize = 0;
    while (len < k_c6_ble_nimble_name_max and src[len] != 0) : (len += 1) {
        s_dev_name[len] = src[len];
    }
    s_dev_name[len] = 0;
    s_dev_name_len = @intCast(len);
}

pub export fn c6_ble_nimble_bind_link(cfg_opt: ?*const C6BleNimbleLinkCfg) callconv(.c) bool {
    s_state.open_err = k_ra8_err_not_initialized;
    s_state.ready_err = k_ra8_err_not_initialized;
    s_state.ble_err = k_ra8_err_not_initialized;
    const cfg = cfg_opt orelse return false;
    const link = cfg.link orelse return false;
    const arena = cfg.arena orelse return false;

    const lcfg = Ra8C6linkCfg{ .transport = cfg.transport, .arena = arena, .arena_bytes = cfg.arena_bytes };
    s_state.open_err = fw_c6link_open(link, &lcfg);
    if (s_state.open_err != k_ra8_ok) return false;
    s_state.link_opened = true;

    s_state.ready_err = fw_c6link_await_ready(link, k_ra8_c6link_announce_transfers, &s_state.fw);
    if (s_state.ready_err != k_ra8_ok) return false;
    s_state.ready_ok = true;

    const bcfg = Ra8BleConfig{};
    s_state.ble_err = ra8_ble_open(&bcfg);
    if (s_state.ble_err != k_ra8_ok) return false;
    s_state.ble_opened = true;

    s_state.ble_err = ble_hci_c6link_init(link);
    if (s_state.ble_err != k_ra8_ok) return false;
    s_state.c6_bound = true;

    s_state.ble_err = ble_hci_ra8_ble_init();
    if (s_state.ble_err != k_ra8_ok) return false;
    s_state.hs_bound = true;
    return true;
}

pub export fn c6_ble_nimble_stack_init(cfg_opt: ?*const C6BleNimbleAppCfg) callconv(.c) bool {
    const cfg = cfg_opt orelse return false;
    s_notify_cb = cfg.notify_cb;
    s_notify_ctx = cfg.notify_ctx;
    s_state.battery_level = cfg.initial_battery_pct;
    setDeviceName(cfg.device_name);

    writeFieldPtr(ble_hs_cfg, if (is_64) 24 else 12, @intFromPtr(&onReset));
    writeFieldPtr(ble_hs_cfg, if (is_64) 32 else 16, @intFromPtr(&onSync));
    writeFieldPtr(ble_hs_cfg, if (is_64) 48 else 24, @intFromPtr(&ble_store_config_read));
    writeFieldPtr(ble_hs_cfg, if (is_64) 56 else 28, @intFromPtr(&ble_store_config_write));
    writeFieldPtr(ble_hs_cfg, if (is_64) 64 else 32, @intFromPtr(&ble_store_config_delete));
    writeFieldPtr(ble_hs_cfg, if (is_64) 72 else 36, @intFromPtr(&ble_store_util_status_rr));

    nimble_port_init();
    ble_svc_gap_init();
    ble_svc_gatt_init();
    ble_svc_bas_init();

    if (ble_svc_gap_device_name_set(@ptrCast(&s_dev_name)) != 0) return false;
    if (ble_svc_bas_battery_level_set(s_state.battery_level) != 0) return false;
    return true;
}

pub export fn c6_ble_nimble_get_state(out_opt: ?*C6BleNimbleState) callconv(.c) void {
    if (out_opt) |out| {
        out.* = s_state;
    }
}

pub export fn c6_ble_nimble_reset_state() callconv(.c) void {
    _ = ble_hci_ra8_ble_deinit();
    _ = ble_hci_c6link_deinit();
    if (s_state.ble_opened) {
        _ = ra8_ble_close();
    }
    s_notify_cb = null;
    s_notify_ctx = null;
    s_state = .{};
    setDeviceName("EK-RA8D2");
}

pub const k_c6_ble_nimble_battery_init: u8 = 85;
