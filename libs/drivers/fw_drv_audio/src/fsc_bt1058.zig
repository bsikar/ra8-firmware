//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Feasycom FSC-BT1058 (Qualcomm QCC5181) Bluetooth 5.3 audio sink UART AT
//! driver with bounded zero-heap line parser, power/reset sequencing
//! (`BT_SYS_CTRL` >= 100 ms post-power), pairing control, A2DP/HFP/AVRCP state
//! machines, and LDAC / aptX Lossless / aptX Adaptive / aptX HD / aptX / AAC /
//! SBC / LC3 codec reporting.

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const default_baud: u32 = 115_200;
pub const max_line_len: usize = 128;
pub const max_version_len: usize = 48;

pub const Error = bus.UartError || bus.GpioError || error{
    CommandTimeout,
    AtError,
    LineOverflow,
    NotPowered,
    InvalidResponse,
};

pub const A2dpState = enum(u8) {
    disconnected,
    connecting,
    connected,
    streaming,
};

pub const HfpState = enum(u8) {
    disconnected,
    connecting,
    connected,
    outgoing_call,
    incoming_call,
    active_call,
};

pub const AvrcpState = enum(u8) {
    disconnected,
    connected,
    playing,
    paused,
};

pub const PairingState = enum(u8) {
    idle,
    discoverable,
    paired,
    failed,
};

pub const AudioCodec = enum(u8) {
    unknown,
    sbc,
    aac,
    aptx,
    aptx_hd,
    aptx_adaptive,
    aptx_lossless,
    ldac,
    lc3,
};

pub const CodecInfo = struct {
    codec: AudioCodec = .unknown,
    sample_rate_hz: u32 = 0,
    bit_depth: u8 = 0,
};

pub const Event = union(enum) {
    none,
    ok,
    at_error,
    a2dp_state: A2dpState,
    hfp_state: HfpState,
    avrcp_state: AvrcpState,
    codec_changed: CodecInfo,
    pairing_changed: PairingState,
    version_updated,
    line_overflow,
    unknown_line,
};

pub const Pins = struct {
    /// `BT_PWR_EN` (TPS7A2033 3.3V LDO enable).
    pwr_en: ?bus.GpioPin = null,
    /// `BT_RESET_N` (active-low module reset).
    reset_n: ?bus.GpioPin = null,
    /// `BT_SYS_CTRL` (assert high >= 100 ms after VBAT_IN/VDD_IO stable).
    sys_ctrl: ?bus.GpioPin = null,
};

pub const Config = struct {
    reset_pulse_ms: u32 = 20,
    /// FSC-BT1058 datasheet requires SYS_CTRL high >= 100 ms after supply stable.
    sys_ctrl_delay_ms: u32 = 100,
    command_timeout_ms: u32 = 500,
    /// Disable fixed 44.1/48 kHz resampling (`AT+A2DPRES=0`) for native I2S rate.
    native_i2s_rate: bool = true,
};

/// Bounded zero-heap AT line accumulator. Oversized lines are discarded cleanly
/// through `\n` and reported as `.line_overflow` without corrupting subsequent
/// frames.
pub const LineParser = struct {
    buf: [max_line_len]u8 = undefined,
    len: usize = 0,
    overflowed: bool = false,

    pub const LineResult = union(enum) {
        incomplete,
        line: []const u8,
        overflow,
    };

    pub fn reset(self: *LineParser) void {
        self.len = 0;
        self.overflowed = false;
    }

    pub fn feedByte(self: *LineParser, byte: u8) LineResult {
        if (byte == '\n') {
            if (self.overflowed) {
                self.reset();
                return .overflow;
            }
            var end = self.len;
            if (end > 0 and self.buf[end - 1] == '\r') end -= 1;
            self.len = 0;
            if (end == 0) return .incomplete;
            return .{ .line = self.buf[0..end] };
        }
        if (self.overflowed) return .incomplete;
        if (self.len < max_line_len) {
            self.buf[self.len] = byte;
            self.len += 1;
        } else {
            self.overflowed = true;
        }
        return .incomplete;
    }
};

pub const FscBt1058 = struct {
    uart: bus.UartBus,
    clock: bus.Clock,
    pins: Pins,
    cfg: Config,
    powered: bool = false,
    a2dp: A2dpState = .disconnected,
    hfp: HfpState = .disconnected,
    avrcp: AvrcpState = .disconnected,
    pairing: PairingState = .idle,
    codec: CodecInfo = .{},
    version_buf: [max_version_len]u8 = @splat(0),
    version_len: usize = 0,
    overflow_count: u32 = 0,
    parser: LineParser = .{},

    pub fn init(uart: bus.UartBus, clock: bus.Clock, pins: Pins, cfg: Config) FscBt1058 {
        return .{
            .uart = uart,
            .clock = clock,
            .pins = pins,
            .cfg = cfg,
        };
    }

    /// Powers on the FSC-BT1058 respecting datasheet `BT_SYS_CTRL` >= 100 ms
    /// post-supply holdoff, verifies AT responsiveness, and optionally disables
    /// internal A2DP resampling (`AT+A2DPRES=0`).
    pub fn powerOn(self: *FscBt1058) Error!void {
        self.resetStates();
        if (self.pins.sys_ctrl) |p| try p.setLow();
        if (self.pins.reset_n) |p| try p.setLow();
        if (self.pins.pwr_en) |p| try p.setHigh();

        self.clock.delayMs(self.cfg.reset_pulse_ms);
        if (self.pins.reset_n) |p| try p.setHigh();

        const holdoff = @max(self.cfg.sys_ctrl_delay_ms, 100);
        self.clock.delayMs(holdoff);
        if (self.pins.sys_ctrl) |p| try p.setHigh();

        self.powered = true;
        try self.sendCommandExpectOk("AT\r\n");
        if (self.cfg.native_i2s_rate) {
            try self.sendCommandExpectOk("AT+A2DPRES=0\r\n");
        }
    }

    pub fn powerOff(self: *FscBt1058) Error!void {
        if (self.pins.sys_ctrl) |p| try p.setLow();
        if (self.pins.reset_n) |p| try p.setLow();
        if (self.pins.pwr_en) |p| try p.setLow();
        self.powered = false;
        self.resetStates();
    }

    pub fn version(self: *const FscBt1058) []const u8 {
        return self.version_buf[0..self.version_len];
    }

    pub fn queryVersion(self: *FscBt1058) Error![]const u8 {
        if (!self.powered) return error.NotPowered;
        try self.sendCommandExpectOk("AT+VER\r\n");
        return self.version();
    }

    pub fn enterPairing(self: *FscBt1058) Error!void {
        if (!self.powered) return error.NotPowered;
        try self.sendCommandExpectOk("AT+SCAN=2\r\n");
        self.pairing = .discoverable;
    }

    pub fn exitPairing(self: *FscBt1058) Error!void {
        if (!self.powered) return error.NotPowered;
        try self.sendCommandExpectOk("AT+SCAN=0\r\n");
        if (self.pairing == .discoverable) self.pairing = .idle;
    }

    pub fn clearPairedList(self: *FscBt1058) Error!void {
        if (!self.powered) return error.NotPowered;
        try self.sendCommandExpectOk("AT+PLIST=0\r\n");
        self.pairing = .idle;
    }

    pub fn disconnect(self: *FscBt1058) Error!void {
        if (!self.powered) return error.NotPowered;
        try self.sendCommandExpectOk("AT+DISC\r\n");
        self.a2dp = .disconnected;
        self.hfp = .disconnected;
        self.avrcp = .disconnected;
        self.codec = .{};
    }

    pub fn reconnect(self: *FscBt1058) Error!void {
        if (!self.powered) return error.NotPowered;
        try self.sendCommandExpectOk("AT+A2DPCONN\r\n");
        if (self.a2dp == .disconnected) self.a2dp = .connecting;
    }

    pub fn playPause(self: *FscBt1058) Error!void {
        if (!self.powered) return error.NotPowered;
        try self.sendCommandExpectOk("AT+PLAYPAUSE\r\n");
    }

    pub fn nextTrack(self: *FscBt1058) Error!void {
        if (!self.powered) return error.NotPowered;
        try self.sendCommandExpectOk("AT+FORWARD\r\n");
    }

    pub fn prevTrack(self: *FscBt1058) Error!void {
        if (!self.powered) return error.NotPowered;
        try self.sendCommandExpectOk("AT+BACKWARD\r\n");
    }

    pub fn stopPlayback(self: *FscBt1058) Error!void {
        if (!self.powered) return error.NotPowered;
        try self.sendCommandExpectOk("AT+STOP\r\n");
    }

    pub fn queryCodec(self: *FscBt1058) Error!CodecInfo {
        if (!self.powered) return error.NotPowered;
        try self.sendCommandExpectOk("AT+A2DPCODEC\r\n");
        return self.codec;
    }

    /// Reads up to one chunk from UART, feeds bytes into the bounded AT parser,
    /// updates internal state machines, and returns the next parsed event.
    pub fn poll(self: *FscBt1058) Error!Event {
        var rx_byte: [1]u8 = undefined;
        var guard: usize = 0;
        while (guard < max_line_len * 2) : (guard += 1) {
            const n = try self.uart.read(&rx_byte);
            if (n == 0) return .none;
            switch (self.parser.feedByte(rx_byte[0])) {
                .incomplete => {},
                .overflow => {
                    self.overflow_count += 1;
                    return .line_overflow;
                },
                .line => |line| return self.applyLine(line),
            }
        }
        return .none;
    }

    pub fn sendCommandExpectOk(self: *FscBt1058, cmd: []const u8) Error!void {
        if (!self.powered) return error.NotPowered;
        try self.uart.writeAll(cmd);
        const start = self.clock.nowMs();
        while (true) {
            const ev = try self.poll();
            switch (ev) {
                .ok => return,
                .at_error => return error.AtError,
                .line_overflow => return error.LineOverflow,
                .none => {
                    if (self.clock.elapsedMs(start) >= self.cfg.command_timeout_ms) {
                        return error.CommandTimeout;
                    }
                    self.clock.delayMs(1);
                },
                else => {}, // Interleaved URCs already applied to state machines.
            }
        }
    }

    fn resetStates(self: *FscBt1058) void {
        self.a2dp = .disconnected;
        self.hfp = .disconnected;
        self.avrcp = .disconnected;
        self.pairing = .idle;
        self.codec = .{};
        self.parser.reset();
    }

    fn applyLine(self: *FscBt1058, line: []const u8) Event {
        if (std.mem.eql(u8, line, "OK")) return .ok;
        if (std.mem.eql(u8, line, "ERROR") or std.mem.startsWith(u8, line, "+ERR")) {
            return .at_error;
        }
        if (std.mem.startsWith(u8, line, "+A2DPSTAT=")) {
            const code = parseUint(line["+A2DPSTAT=".len..]) orelse return .unknown_line;
            self.a2dp = switch (code) {
                0, 1 => .disconnected,
                2 => .connecting,
                3 => .connected,
                4 => .streaming,
                else => return .unknown_line,
            };
            if (self.a2dp == .disconnected) self.codec = .{};
            return .{ .a2dp_state = self.a2dp };
        }
        if (std.mem.startsWith(u8, line, "+HFPSTAT=")) {
            const code = parseUint(line["+HFPSTAT=".len..]) orelse return .unknown_line;
            self.hfp = switch (code) {
                0, 1 => .disconnected,
                2 => .connecting,
                3 => .connected,
                4 => .outgoing_call,
                5 => .incoming_call,
                6 => .active_call,
                else => return .unknown_line,
            };
            return .{ .hfp_state = self.hfp };
        }
        if (std.mem.startsWith(u8, line, "+AVRCPSTAT=")) {
            const code = parseUint(line["+AVRCPSTAT=".len..]) orelse return .unknown_line;
            self.avrcp = switch (code) {
                0, 1 => .disconnected,
                2 => .connected,
                3 => .playing,
                4 => .paused,
                else => return .unknown_line,
            };
            return .{ .avrcp_state = self.avrcp };
        }
        if (std.mem.startsWith(u8, line, "+A2DPCODEC=")) {
            self.codec = parseCodecInfo(line["+A2DPCODEC=".len..]);
            return .{ .codec_changed = self.codec };
        }
        if (std.mem.startsWith(u8, line, "+PAIR=")) {
            const code = parseUint(line["+PAIR=".len..]) orelse return .unknown_line;
            self.pairing = switch (code) {
                0 => .idle,
                1 => .discoverable,
                2 => .paired,
                else => .failed,
            };
            return .{ .pairing_changed = self.pairing };
        }
        if (std.mem.startsWith(u8, line, "+VER=")) {
            const payload = line["+VER=".len..];
            const n = @min(payload.len, max_version_len);
            @memcpy(self.version_buf[0..n], payload[0..n]);
            self.version_len = n;
            return .version_updated;
        }
        return .unknown_line;
    }
};

fn parseUint(s: []const u8) ?u32 {
    if (s.len == 0) return null;
    var val: u32 = 0;
    for (s) |c| {
        if (c < '0' or c > '9') return null;
        val = std.math.mul(u32, val, 10) catch return null;
        val = std.math.add(u32, val, c - '0') catch return null;
    }
    return val;
}

fn parseCodecToken(tok: []const u8) AudioCodec {
    if (eqlIgnoreCase(tok, "LDAC") or std.mem.eql(u8, tok, "5")) return .ldac;
    if (eqlIgnoreCase(tok, "APTX_LOSSLESS") or eqlIgnoreCase(tok, "APTXLOSSLESS") or std.mem.eql(u8, tok, "6")) return .aptx_lossless;
    if (eqlIgnoreCase(tok, "APTX_ADAPTIVE") or eqlIgnoreCase(tok, "APTXADAPTIVE") or std.mem.eql(u8, tok, "4")) return .aptx_adaptive;
    if (eqlIgnoreCase(tok, "APTX_HD") or eqlIgnoreCase(tok, "APTXHD") or std.mem.eql(u8, tok, "3")) return .aptx_hd;
    if (eqlIgnoreCase(tok, "APTX") or std.mem.eql(u8, tok, "2")) return .aptx;
    if (eqlIgnoreCase(tok, "AAC") or std.mem.eql(u8, tok, "1")) return .aac;
    if (eqlIgnoreCase(tok, "SBC") or std.mem.eql(u8, tok, "0")) return .sbc;
    if (eqlIgnoreCase(tok, "LC3") or std.mem.eql(u8, tok, "7")) return .lc3;
    return .unknown;
}

fn parseCodecInfo(payload: []const u8) CodecInfo {
    var it = std.mem.splitScalar(u8, payload, ',');
    const tok0 = it.next() orelse return .{};
    var info = CodecInfo{ .codec = parseCodecToken(tok0) };
    if (it.next()) |rate_tok| {
        info.sample_rate_hz = parseUint(rate_tok) orelse 0;
    }
    if (it.next()) |bits_tok| {
        const b = parseUint(bits_tok) orelse 0;
        info.bit_depth = if (b <= 32) @intCast(b) else 0;
    }
    return info;
}

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toUpper(ca) != std.ascii.toUpper(cb)) return false;
    }
    return true;
}

test "FSC-BT1058 powerOn enforces >= 100 ms BT_SYS_CTRL holdoff and AT+A2DPRES=0" {
    var log = mock.EventLog{};
    var clk = mock.MockClock{ .log = &log };
    var uart = mock.MockUartBus{};
    var pwr = mock.MockGpioPin{ .id = 1, .clock = &clk, .log = &log };
    var rst = mock.MockGpioPin{ .id = 2, .clock = &clk, .log = &log };
    var sys_ctrl = mock.MockGpioPin{ .id = 3, .clock = &clk, .log = &log };

    try std.testing.expect(uart.pushRx("OK\r\nOK\r\n"));
    var bt = FscBt1058.init(
        uart.uartBus(),
        clk.clock(),
        .{ .pwr_en = pwr.pin(), .reset_n = rst.pin(), .sys_ctrl = sys_ctrl.pin() },
        .{ .sys_ctrl_delay_ms = 50 }, // Clamped up to datasheet minimum 100 ms!
    );

    try bt.powerOn();
    try std.testing.expect(bt.powered);
    try std.testing.expect(pwr.level);
    try std.testing.expect(rst.level);
    try std.testing.expect(sys_ctrl.level);
    try std.testing.expectEqualStrings("AT\r\nAT+A2DPRES=0\r\n", uart.txSlice());

    // Confirm SYS_CTRL high happened at >= 100 ms after PWR_EN high.
    var pwr_high_ms: ?u64 = null;
    var sys_high_ms: ?u64 = null;
    for (log.slice()) |ev| {
        if (ev.kind == .gpio_write and ev.id == 1 and ev.value == 1) pwr_high_ms = ev.time_ms;
        if (ev.kind == .gpio_write and ev.id == 3 and ev.value == 1) sys_high_ms = ev.time_ms;
    }
    try std.testing.expect(pwr_high_ms != null and sys_high_ms != null);
    try std.testing.expect(sys_high_ms.? - pwr_high_ms.? >= 100);

    try bt.powerOff();
    try std.testing.expect(!bt.powered);
    try std.testing.expect(!pwr.level);
    try std.testing.expect(!sys_ctrl.level);
}

test "FSC-BT1058 A2DP, HFP, AVRCP state machines and codec reporting" {
    var clk = mock.MockClock{};
    var uart = mock.MockUartBus{ .max_read_chunk = 1 }; // Fragmented 1-byte reads.
    try std.testing.expect(uart.pushRx("OK\r\nOK\r\n"));

    var bt = FscBt1058.init(uart.uartBus(), clk.clock(), .{}, .{});
    try bt.powerOn();

    // Feed URCs across fragmented single-byte reads.
    try std.testing.expect(uart.pushRx(
        "+PAIR=2\r\n" ++
            "+A2DPSTAT=3\r\n" ++
            "+A2DPSTAT=4\r\n" ++
            "+A2DPCODEC=LDAC,96000,24\r\n" ++
            "+HFPSTAT=6\r\n" ++
            "+AVRCPSTAT=3\r\n",
    ));

    try std.testing.expectEqual(Event{ .pairing_changed = .paired }, try bt.poll());
    try std.testing.expectEqual(Event{ .a2dp_state = .connected }, try bt.poll());
    try std.testing.expectEqual(Event{ .a2dp_state = .streaming }, try bt.poll());
    const codec_ev = try bt.poll();
    try std.testing.expectEqual(AudioCodec.ldac, codec_ev.codec_changed.codec);
    try std.testing.expectEqual(@as(u32, 96_000), codec_ev.codec_changed.sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 24), codec_ev.codec_changed.bit_depth);
    try std.testing.expectEqual(Event{ .hfp_state = .active_call }, try bt.poll());
    try std.testing.expectEqual(Event{ .avrcp_state = .playing }, try bt.poll());

    // Interleaved codec URC + OK during queryCodec() for aptX Lossless / AAC / SBC.
    try std.testing.expect(uart.pushRx("+A2DPCODEC=APTX_LOSSLESS,44100,16\r\nOK\r\n"));
    const c1 = try bt.queryCodec();
    try std.testing.expectEqual(AudioCodec.aptx_lossless, c1.codec);
    try std.testing.expectEqual(@as(u32, 44_100), c1.sample_rate_hz);

    try std.testing.expect(uart.pushRx("+A2DPCODEC=AAC,48000,16\r\nOK\r\n"));
    try std.testing.expectEqual(AudioCodec.aac, (try bt.queryCodec()).codec);

    try std.testing.expect(uart.pushRx("+A2DPCODEC=SBC,44100,16\r\nOK\r\n"));
    try std.testing.expectEqual(AudioCodec.sbc, (try bt.queryCodec()).codec);

    try std.testing.expect(uart.pushRx("+VER=FSC-BT1058-V2.3\r\nOK\r\n"));
    try std.testing.expectEqualStrings("FSC-BT1058-V2.3", try bt.queryVersion());
}

test "FSC-BT1058 bounded AT line parser recovers cleanly from line overflow" {
    var clk = mock.MockClock{};
    var uart = mock.MockUartBus{};
    try std.testing.expect(uart.pushRx("OK\r\nOK\r\n"));

    var bt = FscBt1058.init(uart.uartBus(), clk.clock(), .{}, .{});
    try bt.powerOn();

    var junk: [max_line_len + 32]u8 = @splat('X');
    junk[junk.len - 2] = '\r';
    junk[junk.len - 1] = '\n';
    try std.testing.expect(uart.pushRx(&junk));
    try std.testing.expect(uart.pushRx("+A2DPCODEC=APTX_HD,48000,24\r\n"));

    try std.testing.expectEqual(Event.line_overflow, try bt.poll());
    try std.testing.expectEqual(@as(u32, 1), bt.overflow_count);
    const next = try bt.poll();
    try std.testing.expectEqual(AudioCodec.aptx_hd, next.codec_changed.codec);
}

test "FSC-BT1058 pairing, AVRCP commands, timeouts, AT ERROR, and powered guard" {
    var clk = mock.MockClock{};
    var uart = mock.MockUartBus{};
    var bt = FscBt1058.init(uart.uartBus(), clk.clock(), .{}, .{ .command_timeout_ms = 10 });

    try std.testing.expectError(error.NotPowered, bt.enterPairing());

    try std.testing.expect(uart.pushRx("OK\r\nOK\r\nOK\r\nOK\r\nOK\r\nOK\r\n"));
    try bt.powerOn();
    try bt.enterPairing();
    try std.testing.expectEqual(PairingState.discoverable, bt.pairing);
    try bt.playPause();
    try bt.nextTrack();
    try bt.exitPairing();
    try std.testing.expectEqual(PairingState.idle, bt.pairing);

    // AT ERROR response.
    try std.testing.expect(uart.pushRx("ERROR\r\n"));
    try std.testing.expectError(error.AtError, bt.prevTrack());

    // Command timeout when module sends nothing.
    try std.testing.expectError(error.CommandTimeout, bt.disconnect());
}

test "FSC-BT1058 numeric codecs, HFP/AVRCP lifecycle, reconnect, clearPairedList, and UART errors" {
    var clk = mock.MockClock{};
    var uart = mock.MockUartBus{};
    try std.testing.expect(uart.pushRx("OK\r\nOK\r\nOK\r\nOK\r\nOK\r\n"));

    var bt = FscBt1058.init(uart.uartBus(), clk.clock(), .{}, .{});
    try bt.powerOn();
    uart.clearTx();
    try bt.clearPairedList();
    try bt.reconnect();
    try bt.stopPlayback();
    try std.testing.expectEqualStrings("AT+PLIST=0\r\nAT+A2DPCONN\r\nAT+STOP\r\n", uart.txSlice());

    try std.testing.expect(uart.pushRx(
        "+A2DPCODEC=5,96000,24\r\n" ++
            "+A2DPCODEC=7,48000,16\r\n" ++
            "+A2DPCODEC=APTX_ADAPTIVE,96000,24\r\n" ++
            "+HFPSTAT=4\r\n" ++
            "+HFPSTAT=5\r\n" ++
            "+AVRCPSTAT=4\r\n" ++
            "+A2DPSTAT=1\r\n",
    ));
    try std.testing.expectEqual(AudioCodec.ldac, (try bt.poll()).codec_changed.codec);
    try std.testing.expectEqual(AudioCodec.lc3, (try bt.poll()).codec_changed.codec);
    try std.testing.expectEqual(AudioCodec.aptx_adaptive, (try bt.poll()).codec_changed.codec);
    try std.testing.expectEqual(Event{ .hfp_state = .outgoing_call }, try bt.poll());
    try std.testing.expectEqual(Event{ .hfp_state = .incoming_call }, try bt.poll());
    try std.testing.expectEqual(Event{ .avrcp_state = .paused }, try bt.poll());
    try std.testing.expectEqual(Event{ .a2dp_state = .disconnected }, try bt.poll());
    // A2DP disconnect clears active codec back to unknown.
    try std.testing.expectEqual(AudioCodec.unknown, bt.codec.codec);

    // UART read error propagates cleanly.
    uart.fail_read_err = error.Framing;
    try std.testing.expectError(error.Framing, bt.poll());
}
