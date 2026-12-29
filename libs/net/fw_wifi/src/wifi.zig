//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported entry points for `fw_wifi`. The lifecycle arithmetic
//! lives in `internal/root.zig`; this file owns the exported symbols, the
//! handle and vtable layouts, the argument guards in their original order and
//! the `ra8_err_t` mapping.
//!
//! The radio is a caller-supplied seam: every operation dispatches through the
//! `fw_wifi_backend_t` rows an application selected by address, so this
//! translation unit names no radio and links against no driver, exactly as the
//! C did. That is what keeps it host-testable against a mock table.

const std = @import("std");
pub const implementation = @import("internal/root.zig");
pub const types = @import("fw_wifi_types.zig");

// The ESP32-C6 backend (`wifi_c6link.zig`) is not imported here. It is
// compiled as its own object and added to the same archive by build.zig, so a
// link pulls it in only when something names `k_ra8_wifi_backend_c6link` or
// `fw_wifi_c6link_setup`. An app that selects the backend gets it; a link that
// uses the facade alone is not made to resolve the `ra8_c6link_*` transport the
// backend calls. Forcing it into this object instead had left every
// facade-only host test unable to link.

/// 48-bit station address (`fw_wifi_mac_t`).
const Mac = implementation.Mac;
/// DHCP lease record (`fw_wifi_lease_t`).
const Lease = implementation.Lease;
/// Associated-AP record (`fw_wifi_ap_t`).
const Ap = implementation.Ap;
/// Handle snapshot (`fw_wifi_status_t`).
const Status = implementation.Status;
/// Lifecycle position (`fw_wifi_state_t`).
const State = implementation.State;
/// Association reading (`fw_wifi_link_t`).
const Link = implementation.Link;

/// Component tag on facade log lines.
const tag: [:0]const u8 = "WIFI";

const ra8_log_emit_error = @import("fw_core").log.emitError;

/// Log a rejected pointer the way `RA8_CHECK_NULL_PTR` did, then answer
/// `k_ra8_err_null_ptr`.
fn nullPtr(message: [:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return implementation.err_null_ptr;
}

/// IP provider seam (`fw_wifi_ip_bind_fn`).
const IpBindFn = types.IpBindFn;
/// The radio-operation vtable (`fw_wifi_backend_t`).
const Backend = types.Backend;
/// Selection a caller hands `fw_wifi_init` (`fw_wifi_cfg_t`).
const Config = types.Config;

/// Caller-owned handle (`fw_wifi_t`). `state` stays a raw byte: the initial
/// zeroed struct is the only guaranteed initial value, so nothing here may
/// assume the byte names a valid enumerator.
pub const Wifi = extern struct {
    backend: ?*const Backend = null,
    backend_ctx: ?*anyopaque = null,
    ip_bind: ?IpBindFn = null,
    ip_ctx: ?*anyopaque = null,
    mac: Mac = Mac.zero,
    lease: Lease = .{},
    state: u8 = 0,
    rssi: i8 = 0,
    open: bool = false,
    radio_on: bool = false,
    mac_valid: bool = false,
};

comptime {
    const ptr = @sizeOf(usize);
    std.debug.assert(@sizeOf(Backend) == ptr * 11);
    std.debug.assert(@sizeOf(Config) == ptr * 4);
    std.debug.assert(@offsetOf(Config, "ip_bind") == ptr * 2);

    std.debug.assert(@offsetOf(Wifi, "backend") == 0);
    std.debug.assert(@offsetOf(Wifi, "backend_ctx") == ptr);
    std.debug.assert(@offsetOf(Wifi, "ip_bind") == ptr * 2);
    std.debug.assert(@offsetOf(Wifi, "ip_ctx") == ptr * 3);
    std.debug.assert(@offsetOf(Wifi, "mac") == ptr * 4);
    // The 6-byte address is followed by the 4-aligned lease, so two bytes of
    // padding sit between them on both the host and Arm.
    std.debug.assert(@offsetOf(Wifi, "lease") == ptr * 4 + 8);
    std.debug.assert(@offsetOf(Wifi, "state") == ptr * 4 + 28);
    std.debug.assert(@offsetOf(Wifi, "mac_valid") == ptr * 4 + 32);
    std.debug.assert(@sizeOf(Wifi) == std.mem.alignForward(usize, ptr * 4 + 33, ptr));
}

/// Which rows of a candidate table are filled in, in the C's validation order.
fn presenceOf(b: *const Backend) implementation.RowPresence {
    return .{
        .open = b.open != null,
        .close = b.close != null,
        .radio_up = b.radio_up != null,
        .radio_down = b.radio_down != null,
        .join = b.join != null,
        .leave = b.leave != null,
        .service = b.service != null,
        .get_mac = b.get_mac != null,
        .get_ap = b.get_ap != null,
        .scan = b.scan != null,
        .idle = b.idle != null,
    };
}

/// Validate every row of a candidate backend table, naming the first gap.
fn checkBackend(backend: ?*const Backend) u16 {
    const b = backend orelse return nullPtr("backend");
    if (implementation.missingRow(presenceOf(b))) |row| {
        return nullPtr(row.message());
    }
    return implementation.err_ok;
}

/// Raise the radio if it is not already up.
///
/// Idempotent by design: `fw_wifi_connect` may be called repeatedly and must
/// not cycle a radio that is already running, because a backend is entitled to
/// treat a second `radio_up` as an error.
fn ensureRadioUp(wifi: *Wifi) u16 {
    if (wifi.radio_on) return implementation.err_ok;
    const up = wifi.backend.?.radio_up.?(wifi.backend_ctx);
    if (up != implementation.err_ok) return up;
    wifi.radio_on = true;
    return implementation.err_ok;
}

/// Pump the backend until the station associates or the budget runs out.
///
/// A failed attempt ends the attempt, not the wait: servicing a link whose
/// radio is mid-association routinely fails, so the loop records the error and
/// carries on, reporting it only if no attempt in the entire budget succeeded.
fn awaitAssociation(wifi: *Wifi) u16 {
    var last_fault: u16 = implementation.err_ok;
    var answered = false;

    var i: u16 = 0;
    while (i < implementation.join_polls) : (i += 1) {
        var link: u8 = @backingInt(Link.down);
        const serviced = wifi.backend.?.service.?(wifi.backend_ctx, &link);
        if (serviced != implementation.err_ok) {
            last_fault = serviced;
        } else {
            answered = true;
            if (link == @backingInt(Link.up)) {
                wifi.state = @backingInt(State.associated);
                return implementation.err_ok;
            }
        }
        wifi.backend.?.idle.?(wifi.backend_ctx, implementation.poll_gap_ms);
    }

    return implementation.waitVerdict(answered, last_fault);
}

pub fn fw_wifi_init(wifi: ?*Wifi, cfg: ?*const Config) u16 {
    const handle = wifi orelse return nullPtr("wifi");
    const config = cfg orelse return nullPtr("cfg");
    if (config.ip_bind == null) return nullPtr("cfg.ip_bind");

    const table = checkBackend(config.backend);
    if (table != implementation.err_ok) return table;
    if (handle.open) return implementation.err_invalid_state;

    const opened = config.backend.?.open.?(config.backend_ctx);
    if (opened != implementation.err_ok) return opened;

    handle.* = .{};
    handle.backend = config.backend;
    handle.backend_ctx = config.backend_ctx;
    handle.ip_bind = config.ip_bind;
    handle.ip_ctx = config.ip_ctx;
    handle.state = @backingInt(State.down);
    handle.open = true;
    return implementation.err_ok;
}

pub fn fw_wifi_deinit(wifi: ?*Wifi) u16 {
    const handle = wifi orelse return nullPtr("wifi");
    if (!handle.open) return implementation.err_not_initialized;

    const closed = handle.backend.?.close.?(handle.backend_ctx);
    handle.open = false;
    handle.radio_on = false;
    handle.state = @backingInt(State.down);
    return closed;
}

pub fn fw_wifi_connect(wifi: ?*Wifi, ssid: ?[*:0]const u8, psk: ?[*:0]const u8) u16 {
    const handle = wifi orelse return nullPtr("wifi");
    if (ssid == null) return nullPtr("ssid");
    if (!handle.open) return implementation.err_not_initialized;

    const powered = ensureRadioUp(handle);
    if (powered != implementation.err_ok) return powered;

    const got_mac = handle.backend.?.get_mac.?(handle.backend_ctx, &handle.mac);
    if (got_mac != implementation.err_ok) return got_mac;
    handle.mac_valid = true;

    handle.state = @backingInt(State.associating);
    const asked = handle.backend.?.join.?(handle.backend_ctx, ssid, psk);
    if (asked != implementation.err_ok) return asked;
    return awaitAssociation(handle);
}

pub fn fw_wifi_disconnect(wifi: ?*Wifi) u16 {
    const handle = wifi orelse return nullPtr("wifi");
    if (!handle.open) return implementation.err_not_initialized;

    const left = handle.backend.?.leave.?(handle.backend_ctx);
    const stopped = handle.backend.?.radio_down.?(handle.backend_ctx);
    handle.radio_on = false;
    handle.state = @backingInt(State.down);
    handle.lease = .{};
    return if (left != implementation.err_ok) left else stopped;
}

pub fn fw_wifi_wait_ip(wifi: ?*Wifi, out: ?*Lease) u16 {
    const handle = wifi orelse return nullPtr("wifi");
    const sink = out orelse return nullPtr("out");
    sink.* = .{};
    if (!handle.open) return implementation.err_not_initialized;
    if (!implementation.isAssociated(handle.state)) return implementation.err_invalid_state;

    var lease: Lease = .{};
    const bound = handle.ip_bind.?(handle.ip_ctx, &handle.mac, &lease);
    if (bound != implementation.err_ok) {
        handle.lease = .{};
        return bound;
    }
    lease.bound = implementation.leaseBound(lease.ip);
    if (!lease.bound) {
        handle.lease = .{};
        return implementation.err_timeout;
    }

    handle.lease = lease;
    handle.state = @backingInt(State.ip_bound);
    sink.* = lease;
    return implementation.err_ok;
}

pub fn fw_wifi_get_ip(wifi: ?*const Wifi, out: ?*Lease) u16 {
    const handle = wifi orelse return nullPtr("wifi");
    const sink = out orelse return nullPtr("out");
    if (!handle.open) return implementation.err_not_initialized;
    sink.* = handle.lease;
    return implementation.err_ok;
}

pub fn fw_wifi_status(wifi: ?*const Wifi, out: ?*Status) u16 {
    const handle = wifi orelse return nullPtr("wifi");
    const sink = out orelse return nullPtr("out");
    if (!handle.open) return implementation.err_not_initialized;

    sink.* = implementation.statusFrom(handle.state, handle.rssi, handle.lease);
    return implementation.err_ok;
}

pub fn fw_wifi_poll(wifi: ?*Wifi, out: ?*u8) u16 {
    const handle = wifi orelse return nullPtr("wifi");
    const sink = out orelse return nullPtr("out");
    sink.* = @backingInt(Link.down);
    if (!handle.open) return implementation.err_not_initialized;
    if (implementation.isIpBound(handle.state)) return implementation.err_invalid_state;

    var link: u8 = @backingInt(Link.down);
    const serviced = handle.backend.?.service.?(handle.backend_ctx, &link);
    if (serviced != implementation.err_ok) return serviced;

    handle.state = implementation.stateForLink(link);
    sink.* = link;
    return implementation.err_ok;
}

pub fn fw_wifi_get_mac(wifi: ?*Wifi, out: ?*Mac) u16 {
    const handle = wifi orelse return nullPtr("wifi");
    const sink = out orelse return nullPtr("out");
    if (!handle.open) return implementation.err_not_initialized;

    const got = handle.backend.?.get_mac.?(handle.backend_ctx, sink);
    if (got != implementation.err_ok) {
        // A station's own address does not change while it is associated, so a
        // cached one is the right answer when the radio cannot be re-asked;
        // handing the caller 00:00:00:00:00:00 instead is how the bench printed
        // a null MAC out of a run that had in fact associated.
        if (handle.mac_valid) {
            sink.* = handle.mac;
            return implementation.err_ok;
        }
        sink.* = Mac.zero;
        return got;
    }
    handle.mac = sink.*;
    handle.mac_valid = true;
    return implementation.err_ok;
}

pub fn fw_wifi_get_ap(wifi: ?*Wifi, out: ?*Ap) u16 {
    const handle = wifi orelse return nullPtr("wifi");
    const sink = out orelse return nullPtr("out");
    if (!handle.open) return implementation.err_not_initialized;
    if (!implementation.isAssociated(handle.state)) return implementation.err_invalid_state;

    const got = handle.backend.?.get_ap.?(handle.backend_ctx, sink);
    if (got != implementation.err_ok) {
        sink.* = .{};
        return got;
    }
    handle.rssi = sink.rssi;
    return implementation.err_ok;
}

pub fn fw_wifi_scan(wifi: ?*Wifi, out: ?[*]Ap, max: u16, count: ?*u16) u16 {
    const handle = wifi orelse return nullPtr("wifi");
    const records = out orelse return nullPtr("out");
    const found = count orelse return nullPtr("count");
    found.* = 0;
    if (max == 0) return implementation.err_invalid_arg;
    if (!handle.open) return implementation.err_not_initialized;

    const dst = records[0..max];
    @memset(dst, Ap.empty);
    const powered = ensureRadioUp(handle);
    if (powered != implementation.err_ok) return powered;

    var reported: u16 = 0;
    const scanned = handle.backend.?.scan.?(handle.backend_ctx, records, max, &reported);
    if (scanned != implementation.err_ok) {
        @memset(dst, Ap.empty);
        found.* = 0;
        return scanned;
    }
    const kept: u16 = @min(reported, max);
    if (kept < max) {
        @memset(dst[kept..max], Ap.empty);
    }
    found.* = kept;
    return implementation.err_ok;
}

test "fw_wifi exported entry points reject null handles and missing backend" {
    const testing = std.testing;
    var w: Wifi = .{};
    const empty_cfg: Config = .{};
    var st: Status = .{};
    try testing.expectEqual(implementation.err_null_ptr, fw_wifi_init(null, &empty_cfg));
    try testing.expectEqual(implementation.err_null_ptr, fw_wifi_init(&w, null));
    try testing.expectEqual(implementation.err_null_ptr, fw_wifi_init(&w, &empty_cfg));
    try testing.expectEqual(implementation.err_null_ptr, fw_wifi_deinit(null));
    try testing.expectEqual(implementation.err_null_ptr, fw_wifi_status(null, &st));
    try testing.expectEqual(implementation.err_null_ptr, fw_wifi_status(&w, null));
}

const abi_self = @This();

test {
    std.testing.refAllDecls(abi_tests);
}

const abi_tests = struct {
    const abi = abi_self;
    const fw_core = @import("fw_core");

    var line_buf: [160]u8 = undefined;
    var line_len: usize = 0;
    var last_log: [64]u8 = undefined;
    var last_log_len: usize = 0;

    fn sinkByte(_: ?*anyopaque, byte: u8) void {
        if (byte == '\r') return;
        if (byte == '\n') {
            const line = line_buf[0..line_len];
            const msg = if (std.mem.indexOf(u8, line, ": ")) |idx|
                line[idx + 2 ..]
            else
                line;
            const n = @min(msg.len, last_log.len);
            @memcpy(last_log[0..n], msg[0..n]);
            last_log_len = n;
            line_len = 0;
            return;
        }
        if (line_len < line_buf.len) {
            line_buf[line_len] = byte;
            line_len += 1;
        }
    }

    /// Install the byte sink and clear the captured diagnostic.
    fn logFixtureReset() void {
        line_len = 0;
        last_log_len = 0;
        fw_core.log.setByteSink(&sinkByte, null);
    }

    /// The captured diagnostic message bytes (not NUL-terminated, at most 64).
    fn logFixtureLast() []const u8 {
        return last_log[0..last_log_len];
    }

    const impl = abi.implementation;

    const ok: u16 = 0x0000;
    const err_invalid_arg: u16 = 0x0103;
    const err_invalid_state: u16 = 0x0104;
    const err_timeout: u16 = 0x0108;
    const err_not_initialized: u16 = 0x010F;
    const err_hw_timeout: u16 = 0x0203;
    const err_spi_error: u16 = 0x0402;
    const err_protocol_error: u16 = 0x0406;
    const err_null_ptr: u16 = 0x0504;

    const join_polls: u16 = 200;
    const poll_gap_ms: u16 = 50;

    fn lastLog() []const u8 {
        return logFixtureLast();
    }

    /// What the mock backend did and what it should answer next, the same shape
    /// the C suite's `t_mock_t` carries.
    const Mock = struct {
        open_n: i32 = 0,
        close_n: i32 = 0,
        up_n: i32 = 0,
        down_n: i32 = 0,
        join_n: i32 = 0,
        leave_n: i32 = 0,
        service_n: i32 = 0,
        mac_n: i32 = 0,
        ap_n: i32 = 0,
        scan_n: i32 = 0,
        ip_n: i32 = 0,
        idle_n: i32 = 0,
        idle_ms: u16 = 0,

        open_ret: u16 = ok,
        close_ret: u16 = ok,
        up_ret: u16 = ok,
        down_ret: u16 = ok,
        join_ret: u16 = ok,
        leave_ret: u16 = ok,
        service_ret: u16 = ok,
        mac_ret: u16 = ok,
        ap_ret: u16 = ok,
        scan_ret: u16 = ok,
        ip_ret: u16 = ok,

        service_fail_first: u16 = 0,
        link: u8 = 1,
        up_after: u16 = 0,
        mac: impl.Mac = .{ .octet = .{ 0x02, 0, 0, 0, 0, 0x2A } },
        ap: impl.Ap = .{},
        scan_aps: [4]impl.Ap = @splat(.{}),
        scan_count: u16 = 0,
        scan_report_over: u16 = 0,
        lease: impl.Lease = .{},
        last_ssid: [64]u8 = @splat(0),
        last_ssid_len: usize = 0,
        saw_psk_null: bool = false,
    };

    var m: Mock = .{};

    fn mockOpen(ctx: ?*anyopaque) u16 {
        _ = ctx;
        m.open_n += 1;
        return m.open_ret;
    }

    fn mockClose(ctx: ?*anyopaque) u16 {
        _ = ctx;
        m.close_n += 1;
        return m.close_ret;
    }

    fn mockRadioUp(ctx: ?*anyopaque) u16 {
        _ = ctx;
        m.up_n += 1;
        return m.up_ret;
    }

    fn mockRadioDown(ctx: ?*anyopaque) u16 {
        _ = ctx;
        m.down_n += 1;
        return m.down_ret;
    }

    fn mockJoin(ctx: ?*anyopaque, ssid: ?[*:0]const u8, psk: ?[*:0]const u8) u16 {
        _ = ctx;
        m.join_n += 1;
        m.saw_psk_null = (psk == null);
        if (ssid) |s| {
            const text = std.mem.span(s);
            m.last_ssid_len = @min(text.len, m.last_ssid.len);
            @memcpy(m.last_ssid[0..m.last_ssid_len], text[0..m.last_ssid_len]);
        }
        return m.join_ret;
    }

    fn mockLeave(ctx: ?*anyopaque) u16 {
        _ = ctx;
        m.leave_n += 1;
        return m.leave_ret;
    }

    fn mockService(ctx: ?*anyopaque, out_link: ?*u8) u16 {
        _ = ctx;
        m.service_n += 1;
        // A radio busy on the air answers nothing for a while and then starts
        // answering: the silicon behaviour a permanent `service_ret` cannot express.
        if (@as(u16, @intCast(m.service_n)) <= m.service_fail_first) return err_hw_timeout;
        if (m.service_ret != ok) return m.service_ret;
        if (out_link) |sink| {
            sink.* = if (m.up_after != 0)
                @as(u8, if (@as(u16, @intCast(m.service_n)) >= m.up_after) 1 else 0)
            else
                m.link;
        }
        return ok;
    }

    fn mockGetMac(ctx: ?*anyopaque, out: ?*impl.Mac) u16 {
        _ = ctx;
        m.mac_n += 1;
        if (m.mac_ret != ok) return m.mac_ret;
        if (out) |sink| sink.* = m.mac;
        return ok;
    }

    fn mockGetAp(ctx: ?*anyopaque, out: ?*impl.Ap) u16 {
        _ = ctx;
        m.ap_n += 1;
        if (m.ap_ret != ok) return m.ap_ret;
        if (out) |sink| sink.* = m.ap;
        return ok;
    }

    fn mockScan(ctx: ?*anyopaque, out: ?[*]impl.Ap, max: u16, count: ?*u16) u16 {
        _ = ctx;
        m.scan_n += 1;
        if (m.scan_ret != ok) return m.scan_ret;
        const take: u16 = @min(m.scan_count, max);
        if (out) |dst| {
            for (0..take) |i| dst[i] = m.scan_aps[i];
        }
        if (count) |found| {
            found.* = if (m.scan_report_over != 0) m.scan_report_over else take;
        }
        return ok;
    }

    fn mockIdle(ctx: ?*anyopaque, ms: u16) void {
        _ = ctx;
        m.idle_n += 1;
        m.idle_ms = ms;
    }

    fn mockIpBind(ctx: ?*anyopaque, mac: ?*const impl.Mac, out: ?*impl.Lease) u16 {
        _ = ctx;
        _ = mac;
        m.ip_n += 1;
        if (m.ip_ret != ok) return m.ip_ret;
        if (out) |sink| sink.* = m.lease;
        return ok;
    }

    const full_backend: types.Backend = .{
        .open = mockOpen,
        .close = mockClose,
        .radio_up = mockRadioUp,
        .radio_down = mockRadioDown,
        .join = mockJoin,
        .leave = mockLeave,
        .service = mockService,
        .get_mac = mockGetMac,
        .get_ap = mockGetAp,
        .scan = mockScan,
        .idle = mockIdle,
    };

    fn reset() void {
        m = .{};
        m.ap.rssi = -56;
        m.ap.channel = 6;
        m.ap.ssid_len = 3;
        m.ap.ssid[0] = 'r';
        m.ap.ssid[1] = 'a';
        m.ap.ssid[2] = '8';
        m.lease = .{
            .ip = 0xC0A80164,
            .mask = 0xFFFFFF00,
            .gateway = 0xC0A80101,
            .dhcp_server = 0xC0A801FE,
        };
        logFixtureReset();
    }

    fn config() types.Config {
        return .{
            .backend = &full_backend,
            .backend_ctx = @ptrCast(&m),
            .ip_bind = mockIpBind,
            .ip_ctx = @ptrCast(&m),
        };
    }

    fn opened(wifi: *abi.Wifi) !void {
        try std.testing.expectEqual(ok, abi.fw_wifi_init(wifi, &config()));
    }

    test "handle and vtable keep their C layout" {
        const ptr = @sizeOf(usize);
        try std.testing.expectEqual(ptr * 11, @sizeOf(types.Backend));
        try std.testing.expectEqual(ptr * 4, @sizeOf(types.Config));
        try std.testing.expectEqual(ptr * 4, @offsetOf(abi.Wifi, "mac"));
        try std.testing.expectEqual(ptr * 4 + 8, @offsetOf(abi.Wifi, "lease"));
        try std.testing.expectEqual(ptr * 4 + 28, @offsetOf(abi.Wifi, "state"));
    }

    test "init rejects a null handle and a null config" {
        reset();
        var wifi: abi.Wifi = .{};
        var cfg = config();
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_init(null, &cfg));
        try std.testing.expectEqualStrings("wifi", lastLog());
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_init(&wifi, null));
        try std.testing.expectEqualStrings("cfg", lastLog());
    }

    test "init rejects a config with no ip provider" {
        reset();
        var wifi: abi.Wifi = .{};
        var cfg = config();
        cfg.ip_bind = null;
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_init(&wifi, &cfg));
        try std.testing.expectEqualStrings("cfg.ip_bind", lastLog());
        try std.testing.expectEqual(@as(i32, 0), m.open_n);
    }

    test "init rejects a null backend table" {
        reset();
        var wifi: abi.Wifi = .{};
        var cfg = config();
        cfg.backend = null;
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_init(&wifi, &cfg));
        try std.testing.expectEqualStrings("backend", lastLog());
    }

    test "init dents every backend row in turn and names it" {
        const rows = [_]struct { name: []const u8, dent: *const fn (*types.Backend) void }{
            .{ .name = "backend.open", .dent = struct {
                fn f(b: *types.Backend) void {
                    b.open = null;
                }
            }.f },
            .{ .name = "backend.close", .dent = struct {
                fn f(b: *types.Backend) void {
                    b.close = null;
                }
            }.f },
            .{ .name = "backend.radio_up", .dent = struct {
                fn f(b: *types.Backend) void {
                    b.radio_up = null;
                }
            }.f },
            .{ .name = "backend.radio_down", .dent = struct {
                fn f(b: *types.Backend) void {
                    b.radio_down = null;
                }
            }.f },
            .{ .name = "backend.join", .dent = struct {
                fn f(b: *types.Backend) void {
                    b.join = null;
                }
            }.f },
            .{ .name = "backend.leave", .dent = struct {
                fn f(b: *types.Backend) void {
                    b.leave = null;
                }
            }.f },
            .{ .name = "backend.service", .dent = struct {
                fn f(b: *types.Backend) void {
                    b.service = null;
                }
            }.f },
            .{ .name = "backend.get_mac", .dent = struct {
                fn f(b: *types.Backend) void {
                    b.get_mac = null;
                }
            }.f },
            .{ .name = "backend.get_ap", .dent = struct {
                fn f(b: *types.Backend) void {
                    b.get_ap = null;
                }
            }.f },
            .{ .name = "backend.scan", .dent = struct {
                fn f(b: *types.Backend) void {
                    b.scan = null;
                }
            }.f },
            .{ .name = "backend.idle", .dent = struct {
                fn f(b: *types.Backend) void {
                    b.idle = null;
                }
            }.f },
        };

        for (rows) |row| {
            reset();
            var wifi: abi.Wifi = .{};
            var dented = full_backend;
            row.dent(&dented);
            var cfg = config();
            cfg.backend = &dented;
            try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_init(&wifi, &cfg));
            try std.testing.expectEqualStrings(row.name, lastLog());
            // Nothing was opened while validation failed.
            try std.testing.expectEqual(@as(i32, 0), m.open_n);
        }
    }

    test "a backend open failure propagates and leaves the handle closed" {
        reset();
        var wifi: abi.Wifi = .{};
        m.open_ret = err_hw_timeout;
        try std.testing.expectEqual(err_hw_timeout, abi.fw_wifi_init(&wifi, &config()));
        try std.testing.expectEqual(@as(i32, 1), m.open_n);
        try std.testing.expect(!wifi.open);
    }

    test "a second init on an open handle is refused" {
        reset();
        var wifi: abi.Wifi = .{};
        try opened(&wifi);
        try std.testing.expectEqual(@as(i32, 1), m.open_n);
        try std.testing.expectEqual(err_invalid_state, abi.fw_wifi_init(&wifi, &config()));
        // The refusal did not re-open the transport.
        try std.testing.expectEqual(@as(i32, 1), m.open_n);
        var st: impl.Status = .{};
        try std.testing.expectEqual(ok, abi.fw_wifi_status(&wifi, &st));
        try std.testing.expectEqual(@backingInt(impl.State.down), st.state);
    }

    test "deinit guards, surfaces the close result and stays closed" {
        reset();
        var wifi: abi.Wifi = .{};
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_deinit(null));
        try std.testing.expectEqual(err_not_initialized, abi.fw_wifi_deinit(&wifi));
        try opened(&wifi);
        m.close_ret = err_spi_error;
        try std.testing.expectEqual(err_spi_error, abi.fw_wifi_deinit(&wifi));
        try std.testing.expectEqual(@as(i32, 1), m.close_n);
        try std.testing.expectEqual(err_not_initialized, abi.fw_wifi_deinit(&wifi));
    }

    test "connect associates and does not restart a radio already up" {
        reset();
        var wifi: abi.Wifi = .{};
        try opened(&wifi);
        m.up_after = 3;
        try std.testing.expectEqual(ok, abi.fw_wifi_connect(&wifi, "ra8-bench", "secret"));
        try std.testing.expectEqual(@as(i32, 1), m.up_n);
        try std.testing.expectEqual(@as(i32, 1), m.mac_n);
        try std.testing.expectEqual(@as(i32, 1), m.join_n);
        try std.testing.expect(m.service_n >= 3);
        try std.testing.expect(!m.saw_psk_null);
        try std.testing.expectEqualStrings("ra8-bench", m.last_ssid[0..m.last_ssid_len]);

        var st: impl.Status = .{};
        try std.testing.expectEqual(ok, abi.fw_wifi_status(&wifi, &st));
        try std.testing.expectEqual(@backingInt(impl.State.associated), st.state);
        try std.testing.expect(st.associated);
        try std.testing.expect(!st.ip_bound);

        m.up_after = 1;
        m.service_n = 0;
        try std.testing.expectEqual(ok, abi.fw_wifi_connect(&wifi, "ra8-bench", null));
        try std.testing.expectEqual(@as(i32, 1), m.up_n);
        try std.testing.expect(m.saw_psk_null);
    }

    test "connect rides out a quiet radio and paces every failed attempt" {
        reset();
        var wifi: abi.Wifi = .{};
        try opened(&wifi);
        m.service_fail_first = 5;
        m.up_after = 6;
        try std.testing.expectEqual(ok, abi.fw_wifi_connect(&wifi, "ra8-bench", "secret"));
        try std.testing.expectEqual(@as(i32, 6), m.service_n);
        try std.testing.expectEqual(@as(i32, 5), m.idle_n);
        try std.testing.expectEqual(poll_gap_ms, m.idle_ms);
    }

    test "connect guards and backend failures stop before the next step" {
        reset();
        var wifi: abi.Wifi = .{};
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_connect(null, "x", "y"));
        try std.testing.expectEqualStrings("wifi", lastLog());
        try std.testing.expectEqual(err_not_initialized, abi.fw_wifi_connect(&wifi, "x", "y"));
        try opened(&wifi);
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_connect(&wifi, null, "y"));
        try std.testing.expectEqualStrings("ssid", lastLog());

        m.up_ret = err_hw_timeout;
        try std.testing.expectEqual(err_hw_timeout, abi.fw_wifi_connect(&wifi, "x", "y"));
        try std.testing.expectEqual(@as(i32, 0), m.join_n);
        try std.testing.expect(!wifi.radio_on);

        m.up_ret = ok;
        m.mac_ret = err_protocol_error;
        try std.testing.expectEqual(err_protocol_error, abi.fw_wifi_connect(&wifi, "x", "y"));
        try std.testing.expectEqual(@as(i32, 0), m.join_n);

        m.mac_ret = ok;
        m.join_ret = err_protocol_error;
        try std.testing.expectEqual(err_protocol_error, abi.fw_wifi_connect(&wifi, "x", "y"));
    }

    test "a radio silent for the whole budget reports its own fault" {
        reset();
        var wifi: abi.Wifi = .{};
        try opened(&wifi);
        m.service_ret = err_spi_error;
        m.service_n = 0;
        try std.testing.expectEqual(err_spi_error, abi.fw_wifi_connect(&wifi, "x", "y"));
        try std.testing.expectEqual(@as(i32, @intCast(join_polls)), m.service_n);
    }

    test "a radio that answers but never associates times out" {
        reset();
        var wifi: abi.Wifi = .{};
        try opened(&wifi);
        m.up_after = 0;
        m.link = 0;
        m.service_n = 0;
        try std.testing.expectEqual(err_timeout, abi.fw_wifi_connect(&wifi, "x", "y"));
        try std.testing.expectEqual(@as(i32, @intCast(join_polls)), m.service_n);
        try std.testing.expectEqual(@as(i32, @intCast(join_polls)), m.idle_n);
    }

    test "wait_ip guards and refuses before association" {
        reset();
        var wifi: abi.Wifi = .{};
        try opened(&wifi);
        var lease: impl.Lease = .{};
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_wait_ip(null, &lease));
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_wait_ip(&wifi, null));
        try std.testing.expectEqualStrings("out", lastLog());
        try std.testing.expectEqual(err_invalid_state, abi.fw_wifi_wait_ip(&wifi, &lease));
    }

    test "wait_ip surfaces a provider failure and a zero address as no lease" {
        reset();
        var wifi: abi.Wifi = .{};
        try opened(&wifi);
        m.up_after = 1;
        try std.testing.expectEqual(ok, abi.fw_wifi_connect(&wifi, "x", "y"));

        var lease: impl.Lease = .{};
        m.ip_ret = err_timeout;
        try std.testing.expectEqual(err_timeout, abi.fw_wifi_wait_ip(&wifi, &lease));
        try std.testing.expect(!lease.bound);

        m.ip_ret = ok;
        m.lease.ip = 0;
        try std.testing.expectEqual(err_timeout, abi.fw_wifi_wait_ip(&wifi, &lease));
        try std.testing.expect(!lease.bound);
        try std.testing.expect(!wifi.lease.bound);
    }

    test "a real lease binds the handle and get_ip serves it without the provider" {
        reset();
        var wifi: abi.Wifi = .{};
        try opened(&wifi);
        m.up_after = 1;
        try std.testing.expectEqual(ok, abi.fw_wifi_connect(&wifi, "x", "y"));

        var lease: impl.Lease = .{};
        try std.testing.expectEqual(ok, abi.fw_wifi_wait_ip(&wifi, &lease));
        try std.testing.expect(lease.bound);
        try std.testing.expectEqual(@as(u32, 0xC0A80164), lease.ip);
        try std.testing.expectEqual(@as(u32, 0xC0A80101), lease.gateway);

        var st: impl.Status = .{};
        try std.testing.expectEqual(ok, abi.fw_wifi_status(&wifi, &st));
        try std.testing.expectEqual(@backingInt(impl.State.ip_bound), st.state);
        try std.testing.expect(st.ip_bound);

        const before = m.ip_n;
        var cached: impl.Lease = .{};
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_get_ip(&wifi, null));
        try std.testing.expectEqual(ok, abi.fw_wifi_get_ip(&wifi, &cached));
        try std.testing.expect(cached.bound);
        try std.testing.expectEqual(@as(u32, 0xC0A80164), cached.ip);
        try std.testing.expectEqual(before, m.ip_n);
    }

    test "get_ip guards on a closed handle" {
        reset();
        var wifi: abi.Wifi = .{};
        var lease: impl.Lease = .{};
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_get_ip(null, &lease));
        try std.testing.expectEqual(err_not_initialized, abi.fw_wifi_get_ip(&wifi, &lease));
    }

    test "poll guards, surfaces service failures and tracks the link" {
        reset();
        var wifi: abi.Wifi = .{};
        var link: u8 = 1;
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_poll(null, &link));
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_poll(&wifi, null));
        try std.testing.expectEqual(err_not_initialized, abi.fw_wifi_poll(&wifi, &link));
        // The out parameter is cleared before the state guards run.
        try std.testing.expectEqual(@as(u8, 0), link);

        try opened(&wifi);
        m.service_ret = err_spi_error;
        try std.testing.expectEqual(err_spi_error, abi.fw_wifi_poll(&wifi, &link));

        m.service_ret = ok;
        m.up_after = 0;
        m.link = 1;
        try std.testing.expectEqual(ok, abi.fw_wifi_poll(&wifi, &link));
        try std.testing.expectEqual(@as(u8, 1), link);
        try std.testing.expectEqual(@backingInt(impl.State.associated), wifi.state);

        m.link = 0;
        try std.testing.expectEqual(ok, abi.fw_wifi_poll(&wifi, &link));
        try std.testing.expectEqual(@as(u8, 0), link);
        try std.testing.expectEqual(@backingInt(impl.State.down), wifi.state);
    }

    test "poll refuses once an IP is bound so it cannot pre-empt the IP stack" {
        reset();
        var wifi: abi.Wifi = .{};
        try opened(&wifi);
        m.link = 1;
        m.up_after = 1;
        try std.testing.expectEqual(ok, abi.fw_wifi_connect(&wifi, "x", "y"));
        var lease: impl.Lease = .{};
        try std.testing.expectEqual(ok, abi.fw_wifi_wait_ip(&wifi, &lease));
        var link: u8 = 1;
        try std.testing.expectEqual(err_invalid_state, abi.fw_wifi_poll(&wifi, &link));
    }

    test "status guards" {
        reset();
        var wifi: abi.Wifi = .{};
        var st: impl.Status = .{};
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_status(null, &st));
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_status(&wifi, null));
        try std.testing.expectEqual(err_not_initialized, abi.fw_wifi_status(&wifi, &st));
    }

    test "get_mac answers the radio, then falls back to the cached address" {
        reset();
        var wifi: abi.Wifi = .{};
        var mac: impl.Mac = impl.Mac.zero;
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_get_mac(null, &mac));
        try std.testing.expectEqual(err_not_initialized, abi.fw_wifi_get_mac(&wifi, &mac));
        try opened(&wifi);
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_get_mac(&wifi, null));

        // Nothing has ever been read, so the backend's failure is the only honest
        // reply and the caller is handed an all-zero address.
        m.mac_ret = err_protocol_error;
        mac.octet[0] = 0xFF;
        try std.testing.expectEqual(err_protocol_error, abi.fw_wifi_get_mac(&wifi, &mac));
        try std.testing.expectEqual(@as(u8, 0), mac.octet[0]);

        m.mac_ret = ok;
        try std.testing.expectEqual(ok, abi.fw_wifi_get_mac(&wifi, &mac));
        try std.testing.expectEqual(@as(u8, 0x02), mac.octet[0]);
        try std.testing.expectEqual(@as(u8, 0x2A), mac.octet[5]);

        mac = impl.Mac.zero;
        m.mac_ret = err_spi_error;
        try std.testing.expectEqual(ok, abi.fw_wifi_get_mac(&wifi, &mac));
        try std.testing.expectEqual(@as(u8, 0x02), mac.octet[0]);
        try std.testing.expectEqual(@as(u8, 0x2A), mac.octet[5]);
    }

    test "get_ap guards, clears on failure and caches the rssi into status" {
        reset();
        var wifi: abi.Wifi = .{};
        var ap: impl.Ap = .{};
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_get_ap(null, &ap));
        try std.testing.expectEqual(err_not_initialized, abi.fw_wifi_get_ap(&wifi, &ap));
        try opened(&wifi);
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_get_ap(&wifi, null));
        try std.testing.expectEqual(err_invalid_state, abi.fw_wifi_get_ap(&wifi, &ap));

        m.up_after = 1;
        try std.testing.expectEqual(ok, abi.fw_wifi_connect(&wifi, "x", "y"));
        ap.channel = 11;
        m.ap_ret = err_protocol_error;
        try std.testing.expectEqual(err_protocol_error, abi.fw_wifi_get_ap(&wifi, &ap));
        try std.testing.expectEqual(@as(u8, 0), ap.channel);

        m.ap_ret = ok;
        try std.testing.expectEqual(ok, abi.fw_wifi_get_ap(&wifi, &ap));
        try std.testing.expectEqual(@as(i8, -56), ap.rssi);
        var st: impl.Status = .{};
        try std.testing.expectEqual(ok, abi.fw_wifi_status(&wifi, &st));
        try std.testing.expectEqual(@as(i8, -56), st.rssi);
    }

    test "disconnect surfaces a leave failure but still tears the session down" {
        reset();
        var wifi: abi.Wifi = .{};
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_disconnect(null));
        try std.testing.expectEqual(err_not_initialized, abi.fw_wifi_disconnect(&wifi));
        try opened(&wifi);
        m.up_after = 1;
        try std.testing.expectEqual(ok, abi.fw_wifi_connect(&wifi, "x", "y"));
        var lease: impl.Lease = .{};
        try std.testing.expectEqual(ok, abi.fw_wifi_wait_ip(&wifi, &lease));

        m.leave_ret = err_protocol_error;
        try std.testing.expectEqual(err_protocol_error, abi.fw_wifi_disconnect(&wifi));
        try std.testing.expectEqual(@as(i32, 1), m.leave_n);
        try std.testing.expectEqual(@as(i32, 1), m.down_n);

        var st: impl.Status = .{};
        try std.testing.expectEqual(ok, abi.fw_wifi_status(&wifi, &st));
        try std.testing.expectEqual(@backingInt(impl.State.down), st.state);
        try std.testing.expect(!st.ip_bound);
        var cleared: impl.Lease = .{};
        try std.testing.expectEqual(ok, abi.fw_wifi_get_ip(&wifi, &cleared));
        try std.testing.expect(!cleared.bound);
    }

    test "a disconnected handle restarts the radio on the next connect" {
        reset();
        var wifi: abi.Wifi = .{};
        try opened(&wifi);
        m.up_after = 1;
        try std.testing.expectEqual(ok, abi.fw_wifi_connect(&wifi, "x", "y"));
        try std.testing.expectEqual(ok, abi.fw_wifi_disconnect(&wifi));
        m.service_n = 0;
        try std.testing.expectEqual(ok, abi.fw_wifi_connect(&wifi, "x", "y"));
        try std.testing.expectEqual(@as(i32, 2), m.up_n);
    }

    test "a radio_down failure is surfaced when the leave succeeded" {
        reset();
        var wifi: abi.Wifi = .{};
        try opened(&wifi);
        m.up_after = 1;
        try std.testing.expectEqual(ok, abi.fw_wifi_connect(&wifi, "x", "y"));
        m.down_ret = err_spi_error;
        try std.testing.expectEqual(err_spi_error, abi.fw_wifi_disconnect(&wifi));
        try std.testing.expect(!wifi.radio_on);
    }

    fn seedAp(name: []const u8, ch: u8, rssi: i8, auth: i32) impl.Ap {
        var ap: impl.Ap = .{
            .channel = ch,
            .rssi = rssi,
            .authmode = auth,
            .ssid_len = @intCast(name.len),
        };
        @memcpy(ap.ssid[0..name.len], name);
        return ap;
    }

    test "scan validates pointers, max capacity and handle state" {
        reset();
        var wifi: abi.Wifi = .{};
        var aps: [2]impl.Ap = @splat(.{});
        var found: u16 = 99;

        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_scan(null, &aps, 2, &found));
        try std.testing.expectEqualStrings("wifi", lastLog());
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_scan(&wifi, null, 2, &found));
        try std.testing.expectEqualStrings("out", lastLog());
        try std.testing.expectEqual(err_null_ptr, abi.fw_wifi_scan(&wifi, &aps, 2, null));
        try std.testing.expectEqualStrings("count", lastLog());

        found = 77;
        try std.testing.expectEqual(err_invalid_arg, abi.fw_wifi_scan(&wifi, &aps, 0, &found));
        try std.testing.expectEqual(@as(u16, 0), found);

        found = 55;
        try std.testing.expectEqual(err_not_initialized, abi.fw_wifi_scan(&wifi, &aps, 2, &found));
        try std.testing.expectEqual(@as(u16, 0), found);
        try std.testing.expectEqual(@as(i32, 0), m.scan_n);
    }

    test "scan starts the radio once and propagates radio_up failures" {
        reset();
        var wifi: abi.Wifi = .{};
        try opened(&wifi);
        var aps: [2]impl.Ap = @splat(seedAp("stale", 1, -30, 1));
        var found: u16 = 9;

        m.up_ret = err_hw_timeout;
        try std.testing.expectEqual(err_hw_timeout, abi.fw_wifi_scan(&wifi, &aps, 2, &found));
        try std.testing.expectEqual(@as(u16, 0), found);
        try std.testing.expectEqual(@as(u8, 0), aps[0].ssid_len);
        try std.testing.expect(!wifi.radio_on);
        try std.testing.expectEqual(@as(i32, 0), m.scan_n);

        m.up_ret = ok;
        m.scan_count = 1;
        m.scan_aps[0] = seedAp("lab", 6, -52, 3);
        try std.testing.expectEqual(ok, abi.fw_wifi_scan(&wifi, &aps, 2, &found));
        try std.testing.expectEqual(@as(u16, 1), found);
        try std.testing.expect(wifi.radio_on);
        try std.testing.expectEqual(@as(i32, 2), m.up_n);

        m.up_after = 1;
        try std.testing.expectEqual(ok, abi.fw_wifi_connect(&wifi, "lab", "pw"));
        try std.testing.expectEqual(@as(i32, 2), m.up_n);
    }

    test "scan clears caller buffers on backend failure and handles empty scans" {
        reset();
        var wifi: abi.Wifi = .{};
        try opened(&wifi);
        var aps: [3]impl.Ap = @splat(seedAp("dirty", 9, -20, 4));
        var found: u16 = 42;

        m.scan_ret = err_protocol_error;
        try std.testing.expectEqual(err_protocol_error, abi.fw_wifi_scan(&wifi, &aps, 3, &found));
        try std.testing.expectEqual(@as(u16, 0), found);
        for (aps) |entry| {
            try std.testing.expectEqual(@as(u8, 0), entry.ssid_len);
            try std.testing.expectEqual(@as(u8, 0), entry.channel);
        }

        m.scan_ret = ok;
        m.scan_count = 0;
        aps = @splat(seedAp("dirty", 9, -20, 4));
        found = 42;
        try std.testing.expectEqual(ok, abi.fw_wifi_scan(&wifi, &aps, 3, &found));
        try std.testing.expectEqual(@as(u16, 0), found);
        for (aps) |entry| {
            try std.testing.expectEqual(@as(u8, 0), entry.ssid_len);
            try std.testing.expectEqual(@as(u8, 0), entry.ssid[0]);
        }
    }

    test "scan truncates oversized AP lists and zeroes unused tail entries" {
        reset();
        var wifi: abi.Wifi = .{};
        try opened(&wifi);
        m.scan_count = 3;
        m.scan_aps[0] = seedAp("one", 1, -40, 3);
        m.scan_aps[1] = seedAp("two", 6, -55, 4);
        m.scan_aps[2] = seedAp("three", 11, -70, 0);

        var aps: [4]impl.Ap = @splat(seedAp("guard", 14, -10, 9));
        var found: u16 = 0;
        try std.testing.expectEqual(ok, abi.fw_wifi_scan(&wifi, &aps, 2, &found));
        try std.testing.expectEqual(@as(u16, 2), found);
        try std.testing.expectEqualStrings("one", aps[0].ssid[0..aps[0].ssid_len]);
        try std.testing.expectEqualStrings("two", aps[1].ssid[0..aps[1].ssid_len]);
        try std.testing.expectEqualStrings("guard", aps[2].ssid[0..aps[2].ssid_len]);

        m.scan_report_over = 7;
        try std.testing.expectEqual(ok, abi.fw_wifi_scan(&wifi, &aps, 2, &found));
        try std.testing.expectEqual(@as(u16, 2), found);
        try std.testing.expectEqualStrings("guard", aps[2].ssid[0..aps[2].ssid_len]);

        m.scan_report_over = 0;
        m.scan_count = 1;
        aps = @splat(seedAp("guard", 14, -10, 9));
        try std.testing.expectEqual(ok, abi.fw_wifi_scan(&wifi, &aps, 4, &found));
        try std.testing.expectEqual(@as(u16, 1), found);
        try std.testing.expectEqualStrings("one", aps[0].ssid[0..aps[0].ssid_len]);
        for (aps[1..]) |tail| {
            try std.testing.expectEqual(@as(u8, 0), tail.ssid_len);
            try std.testing.expectEqual(@as(u8, 0), tail.channel);
        }
    }
};
