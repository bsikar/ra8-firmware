//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported `fw_wifi` ESP32-C6 backend: the ESP32-C6
//! backend rows the wifi facade dispatches through, plus the setup call a
//! board uses to point a handle at its link.
//!
//! Every row here is a thin delegation to `fw_c6link`, directly via native Zig `@import`. The
//! arithmetic that does not need the co-processor -- the arena floor, the
//! association flags, the two record copies -- lives in `internal/c6link.zig`
//! so the host tests can reach it without a transport.

const std = @import("std");
const implementation = @import("internal/c6link.zig");
const core = implementation.core;
const types = @import("fw_wifi_types.zig");

/// Component tag on this backend's log lines, matching `RA8_WIFI_C6_TAG`.
const tag: [:0]const u8 = "WIFI-C6";

const fw_core = @import("fw_core");
const c6_abi = @import("fw_c6link").abi;
const ra8_log_emit_error = fw_core.log.emitError;
const ra8_secure_memzero = fw_core.secure_abi.memzero;
fn fw_c6link_open(link: ?*anyopaque, cfg: ?*const implementation.LinkCfg) u16 {
    return c6_abi.fw_c6link_open(link, cfg);
}
const fw_c6link_close = c6_abi.fw_c6link_close;
fn fw_c6link_poll(link: ?*anyopaque, max_transactions: u16, stats: ?*implementation.Stats) u16 {
    return c6_abi.fw_c6link_poll(link, max_transactions, stats);
}
fn fw_c6link_await_ready(link: ?*anyopaque, max_transactions: u16, out: ?*implementation.FwVersion) u16 {
    return c6_abi.fw_c6link_await_ready(link, max_transactions, out);
}
fn fw_c6link_sta_cfg_set(cfg: ?*implementation.StaCfg, ssid: ?[*:0]const u8, pass: ?[*:0]const u8) u16 {
    return c6_abi.fw_c6link_sta_cfg_set(cfg, ssid, pass);
}
const fw_c6link_wifi_start = c6_abi.fw_c6link_wifi_start;
const fw_c6link_wifi_stop = c6_abi.fw_c6link_wifi_stop;
fn fw_c6link_wifi_join(link: ?*anyopaque, cfg: ?*const implementation.StaCfg) u16 {
    return c6_abi.fw_c6link_wifi_join(link, cfg);
}
const fw_c6link_wifi_leave = c6_abi.fw_c6link_wifi_leave;
fn fw_c6link_wifi_mac(link: ?*anyopaque, out: ?*implementation.Mac) u16 {
    return c6_abi.fw_c6link_wifi_mac(link, out);
}
fn fw_c6link_wifi_ap_info(link: ?*anyopaque, out: ?*implementation.ApInfo) u16 {
    return c6_abi.fw_c6link_wifi_ap_info(link, out);
}
fn fw_c6link_wifi_scan(link: ?*anyopaque, out: ?[*]implementation.ApInfo, max: u16, count: ?*u16) u16 {
    return c6_abi.fw_c6link_wifi_scan(link, @ptrCast(out), max, count);
}

/// Log a rejected pointer the way `RA8_CHECK_NULL_PTR` did, then answer
/// `k_ra8_err_null_ptr`.
fn nullPtr(message: [:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return core.err_null_ptr;
}

/// `k_ra8_err_invalid_size`, the answer to an arena under the link's floor.
const err_invalid_size: u16 = 0x0105;

/// The event sink the handle registers on its link, so an association change
/// reaches the flags `service` reads.
fn onEvent(ctx: ?*anyopaque, ev: ?*const implementation.Event) callconv(.c) void {
    const self: *implementation.Handle = @ptrCast(@alignCast(ctx orelse return));
    implementation.noteEvent(self, ev orelse return);
}

fn opOpen(ctx: ?*anyopaque) callconv(.c) u16 {
    const self: *implementation.Handle = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    if (self.link == null) return nullPtr("ctx.link");
    if (self.arena == null) return nullPtr("ctx.arena");

    const cfg: implementation.LinkCfg = .{
        .transport = self.transport,
        .arena = self.arena,
        .arena_bytes = self.arena_bytes,
        .event_cb = &onEvent,
        .rx_cb = self.rx_cb,
        .cb_ctx = self,
    };
    const opened = fw_c6link_open(self.link, &cfg);
    if (opened != core.err_ok) return opened;

    var fw: implementation.FwVersion = .{};
    const ready_err = fw_c6link_await_ready(self.link, implementation.c6.announce_transfers, &fw);
    if (ready_err != core.err_ok) {
        _ = fw_c6link_close(self.link);
        return ready_err;
    }
    return core.err_ok;
}

fn opClose(ctx: ?*anyopaque) callconv(.c) u16 {
    const self: *implementation.Handle = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    if (self.link == null) return nullPtr("ctx.link");
    return fw_c6link_close(self.link);
}

fn opRadioUp(ctx: ?*anyopaque) callconv(.c) u16 {
    const self: *implementation.Handle = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    if (self.link == null) return nullPtr("ctx.link");
    return fw_c6link_wifi_start(self.link);
}

fn opRadioDown(ctx: ?*anyopaque) callconv(.c) u16 {
    const self: *implementation.Handle = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    if (self.link == null) return nullPtr("ctx.link");
    return fw_c6link_wifi_stop(self.link);
}

fn opJoin(ctx: ?*anyopaque, ssid: ?[*:0]const u8, psk: ?[*:0]const u8) callconv(.c) u16 {
    const self: *implementation.Handle = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    if (self.link == null) return nullPtr("ctx.link");
    const name = ssid orelse return nullPtr("ssid");

    implementation.armJoin(self);

    var sta: implementation.StaCfg = .{};
    const set = fw_c6link_sta_cfg_set(&sta, name, psk);
    if (set != core.err_ok) {
        ra8_secure_memzero(&sta, @sizeOf(implementation.StaCfg));
        return set;
    }
    const joined = fw_c6link_wifi_join(self.link, &sta);
    ra8_secure_memzero(&sta, @sizeOf(implementation.StaCfg));
    return joined;
}

fn opLeave(ctx: ?*anyopaque) callconv(.c) u16 {
    const self: *implementation.Handle = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    if (self.link == null) return nullPtr("ctx.link");
    return fw_c6link_wifi_leave(self.link);
}

fn opService(ctx: ?*anyopaque, out_link: ?*u8) callconv(.c) u16 {
    const self: *implementation.Handle = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    if (self.link == null) return nullPtr("ctx.link");
    const sink = out_link orelse return nullPtr("out_link");

    var stats: implementation.Stats = .{};
    const err = fw_c6link_poll(self.link, implementation.c6.announce_transfers, &stats);
    if (err != core.err_ok) return err;

    sink.* = @backingInt(implementation.linkState(self));
    return core.err_ok;
}

fn opGetMac(ctx: ?*anyopaque, out: ?*core.Mac) callconv(.c) u16 {
    const self: *implementation.Handle = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    if (self.link == null) return nullPtr("ctx.link");
    const sink = out orelse return nullPtr("out");

    var mac: implementation.Mac = .{};
    const err = fw_c6link_wifi_mac(self.link, &mac);
    if (err != core.err_ok) return err;

    implementation.copyMac(sink, &mac);
    return core.err_ok;
}

fn opGetAp(ctx: ?*anyopaque, out: ?*core.Ap) callconv(.c) u16 {
    const self: *implementation.Handle = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    if (self.link == null) return nullPtr("ctx.link");
    const sink = out orelse return nullPtr("out");

    var ap: implementation.ApInfo = .{};
    const err = fw_c6link_wifi_ap_info(self.link, &ap);
    if (err != core.err_ok) return err;

    implementation.copyAp(sink, &ap);
    return core.err_ok;
}

fn opScan(ctx: ?*anyopaque, out: ?[*]core.Ap, max: u16, count: ?*u16) callconv(.c) u16 {
    const self: *implementation.Handle = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx")));
    if (self.link == null) return nullPtr("ctx.link");
    const records = out orelse return nullPtr("out");
    const found = count orelse return nullPtr("count");
    found.* = 0;

    const raw: [*]implementation.ApInfo = @ptrCast(@alignCast(records));
    var reported: u16 = 0;
    const err = fw_c6link_wifi_scan(self.link, raw, max, &reported);
    if (err != core.err_ok) {
        @memset(records[0..max], core.Ap.empty);
        return err;
    }

    const kept: u16 = @min(reported, max);
    implementation.normalizeScanRecords(records[0..kept], raw[0..kept]);
    if (kept < max) {
        @memset(records[kept..max], core.Ap.empty);
    }
    found.* = kept;
    return core.err_ok;
}

fn opIdle(ctx: ?*anyopaque, ms: u16) callconv(.c) void {
    const self: *implementation.Handle = @ptrCast(@alignCast(ctx orelse return));
    const delay = self.transport.delay_ms orelse return;
    delay(self.transport.ctx, ms);
}

/// `k_ra8_wifi_backend_c6link`: the vtable a board points `fw_wifi_cfg_t` at.
/// Committed to rodata so the address stays valid for the program's life, the
/// way the C's file-scope `const` did.
pub const k_ra8_wifi_backend_c6link: types.Backend = .{
    .open = &opOpen,
    .close = &opClose,
    .radio_up = &opRadioUp,
    .radio_down = &opRadioDown,
    .join = &opJoin,
    .leave = &opLeave,
    .service = &opService,
    .get_mac = &opGetMac,
    .get_ap = &opGetAp,
    .scan = &opScan,
    .idle = &opIdle,
};

pub fn fw_wifi_c6link_setup(
    self: ?*implementation.Handle,
    cfg: ?*const implementation.Cfg,
    out_wcfg: ?*types.Config,
) callconv(.c) u16 {
    const handle = self orelse return nullPtr("self");
    const source = cfg orelse return nullPtr("cfg");
    const sink = out_wcfg orelse return nullPtr("out_wcfg");
    if (source.link == null) return nullPtr("cfg.link");
    if (source.arena == null) return nullPtr("cfg.arena");
    if (implementation.arenaTooSmall(source.arena_bytes)) return err_invalid_size;

    implementation.applyCfg(handle, source);
    sink.backend = &k_ra8_wifi_backend_c6link;
    sink.backend_ctx = handle;
    return core.err_ok;
}
