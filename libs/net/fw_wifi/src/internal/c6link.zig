//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Layouts and arithmetic for the ESP32-C6 wifi backend, the half that needs
//! no co-processor. The `fw_c6link` structs are mirrored here because the
//! backend copies fields straight out of them, so their shapes are part of
//! this translation unit's contract; the comptime block pins every offset the
//! copies depend on.
//!
//! The link calls themselves live in `wifi_c6link.zig`. Keeping the
//! flag folding, the arena floor and the two record copies here is what makes
//! them host-testable without a transport.

const std = @import("std");

/// The facade types, re-exported so a test binary reaches them through this
/// file rather than importing `internal/root.zig` as a second module.
pub const core = @import("root.zig");

/// Geometry and budgets this backend reads from `fw_c6link.h`.
pub const c6 = struct {
    /// `k_ra8_c6link_mac_bytes`, and the facade's own MAC width.
    pub const mac_bytes: usize = 6;
    /// `k_ra8_c6link_ssid_max`, and the facade's own SSID capacity.
    pub const ssid_max: usize = 32;
    /// `k_ra8_c6link_pass_max`.
    pub const pass_max: usize = 64;
    /// `k_ra8_c6link_arena_min`: the smallest arena a link will open on.
    pub const arena_min: u32 = 2048;
    /// `k_ra8_c6link_announce_transfers`, the poll budget open and service use.
    pub const announce_transfers: u16 = 8;
};

comptime {
    // The straight copies below are only correct while the two libraries agree
    // on both widths, which is what the C asserted at the top of the file.
    std.debug.assert(c6.mac_bytes == core.mac_bytes);
    std.debug.assert(c6.ssid_max == core.ssid_max);
}

/// `fw_c6link_mac_t`.
pub const Mac = extern struct {
    octet: [c6.mac_bytes]u8 = @splat(0),
};

/// `fw_c6link_transport_t`: the SPI seam the link clocks through.
pub const Transport = extern struct {
    transfer: ?*const fn (
        ctx: ?*anyopaque,
        tx: ?[*]const u8,
        rx: ?[*]u8,
        len: u16,
    ) callconv(.c) u16 = null,
    handshake_active: ?*const fn (ctx: ?*anyopaque) callconv(.c) bool = null,
    delay_ms: ?*const fn (ctx: ?*anyopaque, ms: u16) callconv(.c) void = null,
    ctx: ?*anyopaque = null,
};

/// `fw_c6link_rx_cb_t`: inbound ethernet frames, passed through untouched.
pub const RxCb = *const fn (ctx: ?*anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) void;

/// `fw_c6link_event_kind_t`.
pub const EventKind = enum(u8) {
    boot = 0,
    sta_connected = 1,
    sta_disconnected = 2,
    wifi = 3,
    _,
};

/// `fw_c6link_event_t`.
pub const Event = extern struct {
    kind: EventKind = .boot,
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    reason: u16 = 0,
    wifi_event_id: i32 = 0,
    reset_reason: u32 = 0,
    bssid: Mac = .{},
    ssid: [c6.ssid_max + 1]u8 = @splat(0),
};

/// `fw_c6link_sta_cfg_t`. Held by value on the join stack and zeroed after.
pub const StaCfg = extern struct {
    ssid: [c6.ssid_max + 1]u8 = @splat(0),
    pass: [c6.pass_max + 1]u8 = @splat(0),
    bssid: Mac = .{},
    ssid_len: u8 = 0,
    pass_len: u8 = 0,
    channel: u8 = 0,
    bssid_set: bool = false,
};

/// `fw_c6link_ap_info_t`: the record `get_ap` copies out of.
pub const ApInfo = extern struct {
    bssid: Mac = .{},
    ssid: [c6.ssid_max + 1]u8 = @splat(0),
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    authmode: i32 = 0,
};

/// `fw_c6link_stats_t`: filled by a poll, read by nobody here.
pub const Stats = extern struct {
    transfers: u16 = 0,
    data: u16 = 0,
    idle: u16 = 0,
    bad_checksum: u16 = 0,
    malformed: u16 = 0,
    rpc_in: u16 = 0,
    events: u16 = 0,
    eth_in: u16 = 0,
    undecodable: u16 = 0,
    unrouted: u16 = 0,
    hs_timeouts: u16 = 0,
};

/// `fw_c6link_fw_version_t`: read by `await_ready` and then discarded.
pub const FwVersion = extern struct {
    major: u32 = 0,
    minor: u32 = 0,
    patch: u32 = 0,
    chip_id: u32 = 0,
    target: [16]u8 = @splat(0),
    target_len: u8 = 0,
};

/// `fw_c6link_cfg_t`, assembled by `open` from the handle's own fields.
pub const LinkCfg = extern struct {
    transport: Transport = .{},
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
    event_cb: ?*const fn (ctx: ?*anyopaque, ev: ?*const Event) callconv(.c) void = null,
    rx_cb: ?RxCb = null,
    cb_ctx: ?*anyopaque = null,
};

/// `fw_wifi_c6link_cfg_t`: what a board hands `fw_wifi_c6link_setup`.
pub const Cfg = extern struct {
    link: ?*anyopaque = null,
    transport: Transport = .{},
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
    rx_cb: ?RxCb = null,
};

/// `fw_wifi_c6link_t`: the backend's own context, owned by the caller.
pub const Handle = extern struct {
    link: ?*anyopaque = null,
    transport: Transport = .{},
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
    rx_cb: ?RxCb = null,
    connected: bool = false,
    disconnected: bool = false,
    reason: u16 = 0,
};

comptime {
    const ptr = @sizeOf(*anyopaque);
    std.debug.assert(@sizeOf(Mac) == 6);
    std.debug.assert(@sizeOf(Transport) == ptr * 4);
    std.debug.assert(@sizeOf(Event) == 56);
    std.debug.assert(@offsetOf(Event, "reason") == 4);
    std.debug.assert(@offsetOf(Event, "wifi_event_id") == 8);
    std.debug.assert(@offsetOf(Event, "bssid") == 16);
    std.debug.assert(@offsetOf(Event, "ssid") == 22);
    std.debug.assert(@sizeOf(StaCfg) == 108);
    std.debug.assert(@offsetOf(StaCfg, "pass") == 33);
    std.debug.assert(@offsetOf(StaCfg, "bssid") == 98);
    std.debug.assert(@offsetOf(StaCfg, "bssid_set") == 107);
    std.debug.assert(@sizeOf(ApInfo) == @sizeOf(core.Ap));
    std.debug.assert(@alignOf(ApInfo) == @alignOf(core.Ap));
    std.debug.assert(@offsetOf(ApInfo, "bssid") == @offsetOf(core.Ap, "bssid"));
    std.debug.assert(@offsetOf(ApInfo, "ssid") == @offsetOf(core.Ap, "ssid"));
    std.debug.assert(@offsetOf(ApInfo, "ssid_len") == @offsetOf(core.Ap, "ssid_len"));
    std.debug.assert(@offsetOf(ApInfo, "channel") == @offsetOf(core.Ap, "channel"));
    std.debug.assert(@offsetOf(ApInfo, "rssi") == @offsetOf(core.Ap, "rssi"));
    std.debug.assert(@offsetOf(ApInfo, "authmode") == @offsetOf(core.Ap, "authmode"));
    std.debug.assert(@sizeOf(Stats) == 22);
    std.debug.assert(@sizeOf(FwVersion) == 36);
    std.debug.assert(@offsetOf(Handle, "transport") == ptr);
    std.debug.assert(@offsetOf(Handle, "connected") == ptr * 8);
}

/// An arena under `k_ra8_c6link_arena_min` cannot hold the two frames the
/// handshake clocks, so `setup` refuses it rather than letting a decode fail
/// at run time.
pub fn arenaTooSmall(bytes: u32) bool {
    return bytes < c6.arena_min;
}

/// Rebuild the handle from the config a board supplied. Every other field,
/// the event latches included, starts from zero: a handle set up again must
/// not carry a connect or disconnect heard on its previous link into the next
/// `service` reading.
pub fn applyCfg(self: *Handle, cfg: *const Cfg) void {
    self.* = .{
        .link = cfg.link,
        .transport = cfg.transport,
        .arena = cfg.arena,
        .arena_bytes = cfg.arena_bytes,
        .rx_cb = cfg.rx_cb,
    };
}

/// Clear the association flags ahead of a join so a stale disconnect from the
/// previous attempt cannot decide this one.
pub fn armJoin(self: *Handle) void {
    self.connected = false;
    self.disconnected = false;
    self.reason = 0;
}

/// Fold one link event into the handle. Only the two station transitions say
/// anything about association; boot and the passthrough wifi events do not.
pub fn noteEvent(self: *Handle, ev: *const Event) void {
    if (ev.kind == .sta_connected) {
        self.connected = true;
        self.disconnected = false;
        self.reason = 0;
        return;
    }
    if (ev.kind == .sta_disconnected) {
        self.disconnected = true;
        self.reason = ev.reason;
    }
}

/// Down unless a connect was seen, and a later disconnect wins outright. Two
/// single-condition tests in that order, so the precedence lives in the
/// sequence rather than in a compound decision owing MC/DC vectors.
pub fn linkState(self: *const Handle) core.Link {
    var link: core.Link = .down;
    if (self.connected) link = .up;
    if (self.disconnected) link = .down;
    return link;
}

/// `get_mac`'s copy: the station address, octet for octet.
pub fn copyMac(out: *core.Mac, mac: *const Mac) void {
    out.octet = mac.octet;
}

/// `get_ap`'s copy: the whole AP record, clamped to `ssid_max` and NUL-terminated.
pub fn copyAp(out: *core.Ap, info: *const ApInfo) void {
    const len: u8 = @min(info.ssid_len, @as(u8, @intCast(c6.ssid_max)));
    out.bssid.octet = info.bssid.octet;
    out.ssid = info.ssid;
    out.ssid[len] = 0;
    out.ssid_len = len;
    out.channel = info.channel;
    out.rssi = info.rssi;
    out.authmode = info.authmode;
}

/// Normalize `n` scanned `ApInfo` records into facade `Ap` storage.
/// Reading each source element by value before writing `dst[i]` makes
/// same-address conversion well-defined when a caller's buffer backs both.
pub fn normalizeScanRecords(dst: []core.Ap, src: []const ApInfo) void {
    const n = @min(dst.len, src.len);
    for (dst[0..n], src[0..n]) |*d, s| {
        const snapshot = s;
        copyAp(d, &snapshot);
    }
}

test "the mirrored widths match the facade's" {
    try std.testing.expectEqual(core.mac_bytes, c6.mac_bytes);
    try std.testing.expectEqual(core.ssid_max, c6.ssid_max);
}

test "an arena under the link's floor is refused" {
    try std.testing.expect(arenaTooSmall(0));
    try std.testing.expect(arenaTooSmall(c6.arena_min - 1));
}

test "an arena at or above the floor is accepted" {
    try std.testing.expect(!arenaTooSmall(c6.arena_min));
    try std.testing.expect(!arenaTooSmall(64 * 1024));
}

test "setup copies the board's config into the handle" {
    var arena: [c6.arena_min]u8 = undefined;
    var link: u32 = 0;
    var handle: Handle = .{};
    const cfg: Cfg = .{
        .link = @ptrCast(&link),
        .arena = &arena,
        .arena_bytes = arena.len,
    };

    applyCfg(&handle, &cfg);

    try std.testing.expect(handle.link == @as(?*anyopaque, @ptrCast(&link)));
    try std.testing.expectEqual(@as(u32, arena.len), handle.arena_bytes);
    try std.testing.expect(handle.arena != null);
}

test "setup leaves a fresh handle down" {
    var handle: Handle = .{};
    const cfg: Cfg = .{ .arena_bytes = c6.arena_min };

    applyCfg(&handle, &cfg);

    try std.testing.expectEqual(core.Link.down, linkState(&handle));
}

test "setup clears the latches a previous link left behind" {
    var handle: Handle = .{};
    const up: Event = .{ .kind = .sta_connected };
    const down: Event = .{ .kind = .sta_disconnected, .reason = 0x0F03 };
    noteEvent(&handle, &up);
    noteEvent(&handle, &down);
    const cfg: Cfg = .{ .arena_bytes = c6.arena_min };

    applyCfg(&handle, &cfg);

    try std.testing.expect(!handle.connected);
    try std.testing.expect(!handle.disconnected);
    try std.testing.expectEqual(@as(u16, 0), handle.reason);

    // A connect heard on the new link must now bring it up; a disconnect
    // latched from the old one would otherwise pin it down.
    noteEvent(&handle, &up);
    try std.testing.expectEqual(core.Link.up, linkState(&handle));
}

test "a connect event brings the link up" {
    var handle: Handle = .{};
    const ev: Event = .{ .kind = .sta_connected };

    noteEvent(&handle, &ev);

    try std.testing.expect(handle.connected);
    try std.testing.expectEqual(core.Link.up, linkState(&handle));
}

test "a disconnect event records its reason and wins over a connect" {
    var handle: Handle = .{};
    const up: Event = .{ .kind = .sta_connected };
    const down: Event = .{ .kind = .sta_disconnected, .reason = 0x0F03 };

    noteEvent(&handle, &up);
    noteEvent(&handle, &down);

    try std.testing.expectEqual(@as(u16, 0x0F03), handle.reason);
    try std.testing.expectEqual(core.Link.down, linkState(&handle));
}

test "boot and passthrough wifi events say nothing about association" {
    var handle: Handle = .{};
    const boot: Event = .{ .kind = .boot, .reset_reason = 3 };
    const wifi: Event = .{ .kind = .wifi, .wifi_event_id = 42, .reason = 7 };

    noteEvent(&handle, &boot);
    noteEvent(&handle, &wifi);

    try std.testing.expect(!handle.connected);
    try std.testing.expect(!handle.disconnected);
    try std.testing.expectEqual(@as(u16, 0), handle.reason);
    try std.testing.expectEqual(core.Link.down, linkState(&handle));
}

test "arming a join clears a previous attempt's flags" {
    var handle: Handle = .{ .connected = true, .disconnected = true, .reason = 9 };

    armJoin(&handle);

    try std.testing.expect(!handle.connected);
    try std.testing.expect(!handle.disconnected);
    try std.testing.expectEqual(@as(u16, 0), handle.reason);
}

test "a stale disconnect cannot decide a re-armed join" {
    var handle: Handle = .{ .disconnected = true, .reason = 4 };
    const up: Event = .{ .kind = .sta_connected };

    armJoin(&handle);
    noteEvent(&handle, &up);

    try std.testing.expectEqual(core.Link.up, linkState(&handle));
}

test "get_mac copies every octet in transmission order" {
    const mac: Mac = .{ .octet = .{ 0x02, 0x11, 0x22, 0x33, 0x44, 0x55 } };
    var out: core.Mac = core.Mac.zero;

    copyMac(&out, &mac);

    try std.testing.expectEqualSlices(u8, &mac.octet, &out.octet);
}

test "get_ap copies the whole record including the ssid's trailing nul" {
    var info: ApInfo = .{
        .bssid = .{ .octet = .{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF } },
        .ssid_len = 5,
        .channel = 11,
        .rssi = -57,
        .authmode = 4,
    };
    @memcpy(info.ssid[0..5], "ra8ap");
    var out: core.Ap = .{};

    copyAp(&out, &info);

    try std.testing.expectEqualSlices(u8, &info.bssid.octet, &out.bssid.octet);
    try std.testing.expectEqualStrings("ra8ap", out.ssid[0..out.ssid_len]);
    try std.testing.expectEqual(@as(u8, 0), out.ssid[5]);
    try std.testing.expectEqual(@as(u8, 11), out.channel);
    try std.testing.expectEqual(@as(i8, -57), out.rssi);
    try std.testing.expectEqual(@as(i32, 4), out.authmode);
}

test "an ap record at the ssid capacity copies without truncation" {
    var info: ApInfo = .{ .ssid_len = @intCast(c6.ssid_max) };
    @memset(info.ssid[0..c6.ssid_max], 'z');
    var out: core.Ap = .{};

    copyAp(&out, &info);

    try std.testing.expectEqual(@as(usize, c6.ssid_max), out.ssid_len);
    try std.testing.expectEqual(@as(u8, 'z'), out.ssid[c6.ssid_max - 1]);
    try std.testing.expectEqual(@as(u8, 0), out.ssid[c6.ssid_max]);
}

test "the ap record and the facade's agree on shape, which is what the copy assumes" {
    try std.testing.expectEqual(@sizeOf(core.Ap), @sizeOf(ApInfo));
    try std.testing.expectEqual(@alignOf(core.Ap), @alignOf(ApInfo));
    try std.testing.expectEqual(@offsetOf(core.Ap, "bssid"), @offsetOf(ApInfo, "bssid"));
    try std.testing.expectEqual(@offsetOf(core.Ap, "ssid"), @offsetOf(ApInfo, "ssid"));
    try std.testing.expectEqual(@offsetOf(core.Ap, "ssid_len"), @offsetOf(ApInfo, "ssid_len"));
    try std.testing.expectEqual(@offsetOf(core.Ap, "channel"), @offsetOf(ApInfo, "channel"));
    try std.testing.expectEqual(@offsetOf(core.Ap, "rssi"), @offsetOf(ApInfo, "rssi"));
    try std.testing.expectEqual(
        @offsetOf(core.Ap, "authmode"),
        @offsetOf(ApInfo, "authmode"),
    );
}

test "normalizeScanRecords copies multiple scanned records to facade storage" {
    var src: [2]ApInfo = .{ .{}, .{} };
    src[0].bssid = .{ .octet = .{ 0x10, 0x20, 0x30, 0x40, 0x50, 0x60 } };
    src[0].ssid_len = 4;
    src[0].channel = 1;
    src[0].rssi = -48;
    src[0].authmode = 3;
    @memcpy(src[0].ssid[0..4], "benc");

    src[1].bssid = .{ .octet = .{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF } };
    src[1].ssid_len = @intCast(c6.ssid_max);
    src[1].channel = 11;
    src[1].rssi = -71;
    src[1].authmode = 0;
    @memset(src[1].ssid[0..c6.ssid_max], 'k');

    var dst: [2]core.Ap = .{ core.Ap.empty, core.Ap.empty };
    normalizeScanRecords(&dst, &src);

    try std.testing.expectEqualSlices(u8, &src[0].bssid.octet, &dst[0].bssid.octet);
    try std.testing.expectEqualStrings("benc", dst[0].ssid[0..dst[0].ssid_len]);
    try std.testing.expectEqual(@as(u8, 0), dst[0].ssid[4]);
    try std.testing.expectEqual(@as(u8, 1), dst[0].channel);
    try std.testing.expectEqual(@as(i8, -48), dst[0].rssi);
    try std.testing.expectEqual(@as(i32, 3), dst[0].authmode);

    try std.testing.expectEqualSlices(u8, &src[1].bssid.octet, &dst[1].bssid.octet);
    try std.testing.expectEqual(@as(u8, @intCast(c6.ssid_max)), dst[1].ssid_len);
    try std.testing.expectEqual(@as(u8, 0), dst[1].ssid[c6.ssid_max]);
    try std.testing.expectEqual(@as(i32, 0), dst[1].authmode);
}

test "normalizeScanRecords handles same-address in-place conversion cleanly" {
    var buf: [2]ApInfo = .{ .{}, .{} };
    buf[0].bssid = .{ .octet = .{ 1, 2, 3, 4, 5, 6 } };
    buf[0].ssid_len = 3;
    buf[0].channel = 6;
    buf[0].rssi = -60;
    buf[0].authmode = 4;
    @memcpy(buf[0].ssid[0..3], "ap0");

    buf[1].bssid = .{ .octet = .{ 6, 5, 4, 3, 2, 1 } };
    buf[1].ssid_len = 3;
    buf[1].channel = 13;
    buf[1].rssi = -79;
    buf[1].authmode = 2;
    @memcpy(buf[1].ssid[0..3], "ap1");

    const as_ap: []core.Ap = @as([*]core.Ap, @ptrCast(@alignCast(&buf)))[0..buf.len];
    normalizeScanRecords(as_ap, &buf);

    try std.testing.expectEqualStrings("ap0", as_ap[0].ssid[0..as_ap[0].ssid_len]);
    try std.testing.expectEqual(@as(i8, -60), as_ap[0].rssi);
    try std.testing.expectEqualStrings("ap1", as_ap[1].ssid[0..as_ap[1].ssid_len]);
    try std.testing.expectEqual(@as(i32, 2), as_ap[1].authmode);
}

test "the sta config the join stack zeroes has the layout the link expects" {
    try std.testing.expectEqual(@as(usize, 108), @sizeOf(StaCfg));
    try std.testing.expectEqual(@as(usize, 33), @offsetOf(StaCfg, "pass"));
    try std.testing.expectEqual(@as(usize, 107), @offsetOf(StaCfg, "bssid_set"));
}

test "the event record the link fills has the layout this file reads" {
    try std.testing.expectEqual(@as(usize, 56), @sizeOf(Event));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(Event, "reason"));
    try std.testing.expectEqual(@as(usize, 22), @offsetOf(Event, "ssid"));
}

test "copyAp clamps overlong ssid_len and guarantees trailing NUL" {
    var info: ApInfo = .{
        .ssid_len = 250,
        .channel = 6,
        .rssi = -55,
        .authmode = 3,
    };
    @memset(&info.ssid, 'A');
    var out: core.Ap = .{};

    copyAp(&out, &info);

    try std.testing.expectEqual(@as(u8, @intCast(c6.ssid_max)), out.ssid_len);
    try std.testing.expectEqual(@as(u8, 0), out.ssid[c6.ssid_max]);
}
