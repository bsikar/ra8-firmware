//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Phase 2 high-level Feasycom FSC-BT1058 AT-command controller for LDAC,
//! aptX Lossless / Adaptive / HD / classic, AAC, SBC, and LC3 codec policy,
//! safe AT-injection-checked device naming, AVRCP absolute volume, bounded
//! reconnect backoff, and link telemetry snapshots.

const std = @import("std");
const bt_mod = @import("fsc_bt1058.zig");
const mock = @import("mock.zig");

pub const max_device_name_len: usize = 32;
pub const max_avrcp_volume: u8 = 127;

pub const ControllerError = bt_mod.Error || error{
    InvalidDeviceName,
    VolumeOutOfRange,
    ReconnectExhausted,
};

/// Bitmask of enabled A2DP sink codecs advertised by FSC-BT1058.
/// Baseline SBC (bit 0) is always enforced when encoding AT commands.
pub const CodecMask = packed struct(u8) {
    sbc: bool = true,
    aac: bool = true,
    aptx: bool = true,
    aptx_hd: bool = true,
    aptx_adaptive: bool = true,
    ldac: bool = true,
    aptx_lossless: bool = true,
    lc3: bool = false,

    pub fn toEffectiveByte(self: CodecMask) u8 {
        return @as(u8, @bitCast(self)) | 0x01; // SBC mandatory per A2DP spec.
    }

    pub fn supports(self: CodecMask, codec: bt_mod.AudioCodec) bool {
        return switch (codec) {
            .sbc => true,
            .aac => self.aac,
            .aptx => self.aptx,
            .aptx_hd => self.aptx_hd,
            .aptx_adaptive => self.aptx_adaptive,
            .ldac => self.ldac,
            .aptx_lossless => self.aptx_lossless,
            .lc3 => self.lc3,
            .unknown => false,
        };
    }
};

pub const CodecProfile = enum(u8) {
    /// Audiophile lossless/high-res priority (LDAC + aptX Lossless/Adaptive/HD + AAC + SBC).
    audiophile_hi_res,
    /// Low-latency balanced mode (aptX Adaptive + aptX + AAC + SBC; disables LDAC 990k buffering).
    low_latency,
    /// Universal compatibility mode (AAC + SBC only).
    compatibility_aac_sbc,
    /// Strict baseline SBC only (troubleshooting / noisy RF).
    sbc_only,

    pub fn codecMask(self: CodecProfile) CodecMask {
        return switch (self) {
            .audiophile_hi_res => .{
                .sbc = true,
                .aac = true,
                .aptx = true,
                .aptx_hd = true,
                .aptx_adaptive = true,
                .ldac = true,
                .aptx_lossless = true,
                .lc3 = true,
            },
            .low_latency => .{
                .sbc = true,
                .aac = true,
                .aptx = true,
                .aptx_hd = false,
                .aptx_adaptive = true,
                .ldac = false,
                .aptx_lossless = false,
                .lc3 = true,
            },
            .compatibility_aac_sbc => .{
                .sbc = true,
                .aac = true,
                .aptx = false,
                .aptx_hd = false,
                .aptx_adaptive = false,
                .ldac = false,
                .aptx_lossless = false,
                .lc3 = false,
            },
            .sbc_only => .{
                .sbc = true,
                .aac = false,
                .aptx = false,
                .aptx_hd = false,
                .aptx_adaptive = false,
                .ldac = false,
                .aptx_lossless = false,
                .lc3 = false,
            },
        };
    }
};

pub const LdacQuality = enum(u2) {
    best_effort = 0,
    mobile_330kbps = 1,
    standard_660kbps = 2,
    high_990kbps = 3,
};

pub const ReconnectConfig = struct {
    initial_backoff_ms: u32 = 1_000,
    max_backoff_ms: u32 = 8_000,
    max_attempts: u8 = 4,
};

pub const LinkSnapshot = struct {
    powered: bool,
    a2dp: bt_mod.A2dpState,
    hfp: bt_mod.HfpState,
    avrcp: bt_mod.AvrcpState,
    pairing: bt_mod.PairingState,
    codec: bt_mod.CodecInfo,
    allowed_codecs: CodecMask,
    ldac_quality: LdacQuality,
    avrcp_volume: u8,
    reconnect_attempts: u8,
    overflow_count: u32,
};

pub const BtAudioController = struct {
    bt: *bt_mod.FscBt1058,
    reconnect_cfg: ReconnectConfig = .{},
    allowed_codecs: CodecMask = CodecProfile.audiophile_hi_res.codecMask(),
    ldac_quality: LdacQuality = .high_990kbps,
    avrcp_volume: u8 = 96,
    reconnect_attempts: u8 = 0,
    next_reconnect_ms: u64 = 0,

    pub fn init(bt: *bt_mod.FscBt1058, reconnect_cfg: ReconnectConfig) BtAudioController {
        return .{
            .bt = bt,
            .reconnect_cfg = reconnect_cfg,
        };
    }

    /// Programs the advertised A2DP codec mask (`AT+A2DPCODECMASK=<2-hex>`).
    /// Always keeps baseline SBC enabled.
    pub fn setCodecMask(self: *BtAudioController, mask: CodecMask) ControllerError!void {
        const byte = mask.toEffectiveByte();
        var cmd_buf: [24]u8 = undefined;
        const cmd = std.fmt.bufPrint(&cmd_buf, "AT+A2DPCODECMASK={X:0>2}\r\n", .{byte}) catch return error.LineOverflow;
        try self.bt.sendCommandExpectOk(cmd);
        var effective = mask;
        effective.sbc = true;
        self.allowed_codecs = effective;
    }

    pub fn applyProfile(self: *BtAudioController, profile: CodecProfile) ControllerError!void {
        try self.setCodecMask(profile.codecMask());
        if (profile == .audiophile_hi_res) {
            try self.setLdacQuality(.high_990kbps);
        }
    }

    pub fn setLdacQuality(self: *BtAudioController, quality: LdacQuality) ControllerError!void {
        var cmd_buf: [20]u8 = undefined;
        const cmd = std.fmt.bufPrint(&cmd_buf, "AT+LDACQUAL={d}\r\n", .{@backingInt(quality)}) catch return error.LineOverflow;
        try self.bt.sendCommandExpectOk(cmd);
        self.ldac_quality = quality;
    }

    /// Validates printable ASCII without CR/LF/`=` AT-command injection and sets
    /// the Bluetooth advertised local name (`AT+NAME=<name>\r\n`).
    pub fn setDeviceName(self: *BtAudioController, name: []const u8) ControllerError!void {
        if (name.len == 0 or name.len > max_device_name_len) return error.InvalidDeviceName;
        for (name) |c| {
            if (c < 0x20 or c > 0x7E or c == '\r' or c == '\n' or c == '=') {
                return error.InvalidDeviceName;
            }
        }
        var cmd_buf: [16 + max_device_name_len]u8 = undefined;
        const cmd = std.fmt.bufPrint(&cmd_buf, "AT+NAME={s}\r\n", .{name}) catch return error.InvalidDeviceName;
        try self.bt.sendCommandExpectOk(cmd);
    }

    pub fn setAvrcpVolume(self: *BtAudioController, vol_0_127: u8) ControllerError!void {
        if (vol_0_127 > max_avrcp_volume) return error.VolumeOutOfRange;
        var cmd_buf: [20]u8 = undefined;
        const cmd = std.fmt.bufPrint(&cmd_buf, "AT+SPKVOL={d}\r\n", .{vol_0_127}) catch return error.LineOverflow;
        try self.bt.sendCommandExpectOk(cmd);
        self.avrcp_volume = vol_0_127;
    }

    /// Polls incoming AT events and resets reconnect backoff once A2DP connects.
    pub fn poll(self: *BtAudioController) ControllerError!bt_mod.Event {
        const ev = try self.bt.poll();
        if (self.bt.a2dp == .connected or self.bt.a2dp == .streaming) {
            self.reconnect_attempts = 0;
            self.next_reconnect_ms = 0;
        }
        return ev;
    }

    /// Attempts a bounded exponential-backoff A2DP reconnect when disconnected.
    /// Returns `true` if a reconnect AT command was issued this tick, `false`
    /// while waiting for the backoff timer or already connected.
    pub fn stepReconnect(self: *BtAudioController, now_ms: u64) ControllerError!bool {
        if (!self.bt.powered) return error.NotPowered;
        if (self.bt.a2dp != .disconnected) {
            self.reconnect_attempts = 0;
            return false;
        }
        if (self.reconnect_attempts >= self.reconnect_cfg.max_attempts) {
            return error.ReconnectExhausted;
        }
        if (self.next_reconnect_ms > 0 and now_ms < self.next_reconnect_ms) {
            return false;
        }

        try self.bt.reconnect();
        const shift: u5 = @intCast(@min(self.reconnect_attempts, 10));
        const raw_backoff: u64 = @as(u64, self.reconnect_cfg.initial_backoff_ms) << shift;
        const clamped: u64 = @min(raw_backoff, @as(u64, self.reconnect_cfg.max_backoff_ms));
        self.reconnect_attempts +|= 1;
        self.next_reconnect_ms = now_ms +| clamped;
        return true;
    }

    pub fn resetReconnectBackoff(self: *BtAudioController) void {
        self.reconnect_attempts = 0;
        self.next_reconnect_ms = 0;
    }

    pub fn snapshot(self: *const BtAudioController) LinkSnapshot {
        return .{
            .powered = self.bt.powered,
            .a2dp = self.bt.a2dp,
            .hfp = self.bt.hfp,
            .avrcp = self.bt.avrcp,
            .pairing = self.bt.pairing,
            .codec = self.bt.codec,
            .allowed_codecs = self.allowed_codecs,
            .ldac_quality = self.ldac_quality,
            .avrcp_volume = self.avrcp_volume,
            .reconnect_attempts = self.reconnect_attempts,
            .overflow_count = self.bt.overflow_count,
        };
    }
};

test "BtAudioController codec profiles, LDAC quality, AT injection guard, and AVRCP volume" {
    var clk = mock.MockClock{};
    var uart = mock.MockUartBus{};
    try std.testing.expect(uart.pushRx("OK\r\nOK\r\nOK\r\nOK\r\nOK\r\nOK\r\nOK\r\n"));

    var bt = bt_mod.FscBt1058.init(uart.uartBus(), clk.clock(), .{}, .{});
    try bt.powerOn();
    uart.clearTx();

    var ctrl = BtAudioController.init(&bt, .{});
    try ctrl.applyProfile(.audiophile_hi_res);
    try ctrl.setCodecMask(.{ .sbc = false, .aac = true, .aptx = false, .aptx_hd = true, .aptx_adaptive = false, .ldac = true, .aptx_lossless = false, .lc3 = false });
    try ctrl.setDeviceName("RA8-Audio");
    try ctrl.setAvrcpVolume(110);

    try std.testing.expectEqualStrings(
        "AT+A2DPCODECMASK=FF\r\nAT+LDACQUAL=3\r\nAT+A2DPCODECMASK=2B\r\nAT+NAME=RA8-Audio\r\nAT+SPKVOL=110\r\n",
        uart.txSlice(),
    );
    // SBC mandatory bit enforced even when caller passed `.sbc = false`.
    try std.testing.expect(ctrl.allowed_codecs.sbc);
    try std.testing.expect(ctrl.allowed_codecs.supports(.ldac));
    try std.testing.expect(ctrl.allowed_codecs.supports(.aptx_hd));
    try std.testing.expect(!ctrl.allowed_codecs.supports(.aptx));

    // AT injection & bounds validation.
    try std.testing.expectError(error.InvalidDeviceName, ctrl.setDeviceName(""));
    try std.testing.expectError(error.InvalidDeviceName, ctrl.setDeviceName("Bad\r\nAT+PLIST=0"));
    try std.testing.expectError(error.InvalidDeviceName, ctrl.setDeviceName("Bad=Name"));
    try std.testing.expectError(error.VolumeOutOfRange, ctrl.setAvrcpVolume(128));
}

test "BtAudioController exponential reconnect backoff, exhaustion, and connect reset" {
    var clk = mock.MockClock{};
    var uart = mock.MockUartBus{};
    try std.testing.expect(uart.pushRx("OK\r\nOK\r\nOK\r\nOK\r\n"));

    var bt = bt_mod.FscBt1058.init(uart.uartBus(), clk.clock(), .{}, .{});
    try bt.powerOn();

    var ctrl = BtAudioController.init(&bt, .{
        .initial_backoff_ms = 1_000,
        .max_backoff_ms = 4_000,
        .max_attempts = 2,
    });

    // Attempt 1 fires at t=0, schedules next at t=1000.
    try std.testing.expect(try ctrl.stepReconnect(0));
    bt.a2dp = .disconnected;
    // Too early at t=500 -> returns false.
    try std.testing.expect(!(try ctrl.stepReconnect(500)));
    // Attempt 2 fires at t=1000, schedules next at t=3000.
    try std.testing.expect(try ctrl.stepReconnect(1_000));
    bt.a2dp = .disconnected;
    // Attempt 3 hits max_attempts -> ReconnectExhausted.
    try std.testing.expectError(error.ReconnectExhausted, ctrl.stepReconnect(5_000));

    // Successful A2DP connection URC clears reconnect attempts cleanly.
    try std.testing.expect(uart.pushRx("+A2DPSTAT=3\r\n+A2DPCODEC=LDAC,96000,24\r\n"));
    _ = try ctrl.poll();
    _ = try ctrl.poll();
    const snap = ctrl.snapshot();
    try std.testing.expectEqual(@as(u8, 0), snap.reconnect_attempts);
    try std.testing.expectEqual(bt_mod.A2dpState.connected, snap.a2dp);
    try std.testing.expectEqual(bt_mod.AudioCodec.ldac, snap.codec.codec);
}

test "BtAudioController stepReconnect saturates next_reconnect_ms near maxInt(u64)" {
    var clk = mock.MockClock{};
    var uart = mock.MockUartBus{};
    try std.testing.expect(uart.pushRx("OK\r\nOK\r\nOK\r\n"));
    var bt = bt_mod.FscBt1058.init(uart.uartBus(), clk.clock(), .{}, .{});
    try bt.powerOn();
    var ctrl = BtAudioController.init(&bt, .{ .max_attempts = 2, .initial_backoff_ms = 500, .max_backoff_ms = 5000 });
    try std.testing.expect(try ctrl.stepReconnect(std.math.maxInt(u64) - 10));
    try std.testing.expectEqual(std.math.maxInt(u64), ctrl.next_reconnect_ms);
    try std.testing.expectError(error.InvalidDeviceName, ctrl.setDeviceName("bad=name"));
}
