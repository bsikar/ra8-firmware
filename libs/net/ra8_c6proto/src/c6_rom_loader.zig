//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8-side ESP32-C6 ROM bootloader SLIP recovery protocol (`RA8FW-A-44` / `RA8FW-2476`).
//! Implements RFC 1055 SLIP framing, ESP32-C6 ROM serial command packets
//! (`SYNC`, `FLASH_BEGIN`, `FLASH_DATA`, `FLASH_END`, `SPI_ATTACH`, `CHANGE_BAUDRATE`,
//! `FLASH_MD5`), and BOOT/RESET GPIO strapping over injectable `Ops`.

const std = @import("std");

pub const slip_end: u8 = 0xC0;
pub const slip_esc: u8 = 0xDB;
pub const slip_esc_end: u8 = 0xDC;
pub const slip_esc_esc: u8 = 0xDD;

pub const dir_request: u8 = 0x00;
pub const dir_response: u8 = 0x01;
pub const checksum_seed: u8 = 0xEF;

pub const Cmd = enum(u8) {
    flash_begin = 0x02,
    flash_data = 0x03,
    flash_end = 0x04,
    sync = 0x08,
    spi_attach = 0x0D,
    change_baudrate = 0x0F,
    flash_md5 = 0x13,
};

pub const Error = error{
    BufferTooSmall,
    MalformedSlip,
    InvalidResponse,
    DeviceError,
    IoFailed,
};

pub fn espChecksum(data: []const u8) u32 {
    var acc: u8 = checksum_seed;
    for (data) |b| acc ^= b;
    return acc;
}

/// Encode `raw` payload into RFC 1055 SLIP frame (`0xC0 ... 0xC0`).
pub fn slipEncode(raw: []const u8, out: []u8) Error![]u8 {
    var pos: usize = 0;
    if (out.len < 2) return error.BufferTooSmall;
    out[pos] = slip_end;
    pos += 1;
    for (raw) |b| {
        if (b == slip_end) {
            if (pos + 2 > out.len) return error.BufferTooSmall;
            out[pos] = slip_esc;
            out[pos + 1] = slip_esc_end;
            pos += 2;
        } else if (b == slip_esc) {
            if (pos + 2 > out.len) return error.BufferTooSmall;
            out[pos] = slip_esc;
            out[pos + 1] = slip_esc_esc;
            pos += 2;
        } else {
            if (pos + 1 > out.len) return error.BufferTooSmall;
            out[pos] = b;
            pos += 1;
        }
    }
    if (pos + 1 > out.len) return error.BufferTooSmall;
    out[pos] = slip_end;
    pos += 1;
    return out[0..pos];
}

/// Decode a single SLIP frame into `out`.
pub fn slipDecode(frame: []const u8, out: []u8) Error![]u8 {
    if (frame.len < 2 or frame[0] != slip_end or frame[frame.len - 1] != slip_end) {
        return error.MalformedSlip;
    }
    var pos: usize = 0;
    var i: usize = 1;
    const end_idx = frame.len - 1;
    while (i < end_idx) : (i += 1) {
        const b = frame[i];
        if (b == slip_esc) {
            i += 1;
            if (i >= end_idx) return error.MalformedSlip;
            const decoded: u8 = switch (frame[i]) {
                slip_esc_end => slip_end,
                slip_esc_esc => slip_esc,
                else => return error.MalformedSlip,
            };
            if (pos >= out.len) return error.BufferTooSmall;
            out[pos] = decoded;
            pos += 1;
        } else if (b == slip_end) {
            return error.MalformedSlip;
        } else {
            if (pos >= out.len) return error.BufferTooSmall;
            out[pos] = b;
            pos += 1;
        }
    }
    return out[0..pos];
}

/// Build an ESP32-C6 ROM command header (8 bytes) + payload, then SLIP-frame it.
pub fn buildCommandPacket(cmd: Cmd, payload: []const u8, checksum: u32, raw_scratch: []u8, slip_out: []u8) Error![]u8 {
    const total = 8 + payload.len;
    if (total > raw_scratch.len or payload.len > std.math.maxInt(u16)) return error.BufferTooSmall;
    raw_scratch[0] = dir_request;
    raw_scratch[1] = @backingInt(cmd);
    std.mem.writeInt(u16, raw_scratch[2..4], @intCast(payload.len), .little);
    std.mem.writeInt(u32, raw_scratch[4..8], checksum, .little);
    if (payload.len > 0) @memcpy(raw_scratch[8..total], payload);
    return slipEncode(raw_scratch[0..total], slip_out);
}

pub const Response = struct {
    cmd: u8,
    value: u32,
    status: u8,
    err_code: u8,
};

pub fn parseResponsePacket(slip_frame: []const u8, scratch: []u8) Error!Response {
    const raw = try slipDecode(slip_frame, scratch);
    if (raw.len < 10 or raw[0] != dir_response) return error.InvalidResponse;
    const size = std.mem.readInt(u16, raw[2..4], .little);
    if (raw.len < 8 + @as(usize, size) or size < 2) return error.InvalidResponse;
    // ESP32-C6 ROM places 2-byte status/error trailer at end of response data.
    const status_off = 8 + @as(usize, size) - 2;
    return .{
        .cmd = raw[1],
        .value = std.mem.readInt(u32, raw[4..8], .little),
        .status = raw[status_off],
        .err_code = raw[status_off + 1],
    };
}

/// Canonical 36-byte ESP32-C6 SYNC payload (`0x07 0x07 0x12 0x20` + 32x `0x55`).
pub const sync_payload: [36]u8 = blk: {
    var buf: [36]u8 = @splat(0x55);
    buf[0] = 0x07;
    buf[1] = 0x07;
    buf[2] = 0x12;
    buf[3] = 0x20;
    break :blk buf;
};

pub const RecoveryOps = struct {
    set_boot_gpio: *const fn (low: bool) void,
    set_reset_gpio: *const fn (low: bool) void,
    delay_ms: *const fn (ms: u32) void,
    uart_write: *const fn (bytes: []const u8) bool,
    uart_read_frame: *const fn (out: []u8) ?usize,
};

/// Strap ESP32-C6 into ROM UART download mode (BOOT=LOW, pulse RESET LOW->HIGH)
/// and send SYNC frame (`RA8FW-A-44` / `RA8FW-2476`).
pub fn enterBootloaderAndSync(ops: RecoveryOps) Error!void {
    ops.set_boot_gpio(true); // Pull GPIO9 low
    ops.set_reset_gpio(true); // Assert RESET low
    ops.delay_ms(20);
    ops.set_reset_gpio(false); // Release RESET high
    ops.delay_ms(50);

    var raw_buf: [64]u8 = undefined;
    var slip_buf: [128]u8 = undefined;
    const pkt = try buildCommandPacket(.sync, &sync_payload, 0, &raw_buf, &slip_buf);
    if (!ops.uart_write(pkt)) return error.IoFailed;

    var rx_buf: [128]u8 = undefined;
    const rx_len = ops.uart_read_frame(&rx_buf) orelse return error.IoFailed;
    const resp = try parseResponsePacket(rx_buf[0..rx_len], &raw_buf);
    if (resp.cmd != @backingInt(Cmd.sync) or resp.status != 0) return error.DeviceError;
}

/// Release BOOT high and pulse RESET to boot normal C6 application firmware.
pub fn rebootNormal(ops: RecoveryOps) void {
    ops.set_boot_gpio(false);
    ops.set_reset_gpio(true);
    ops.delay_ms(20);
    ops.set_reset_gpio(false);
}

test "RA8FW-2476: SLIP encode/decode, ESP32-C6 ROM command framing, and bootloader sync" {
    const raw = [_]u8{ 0x01, slip_end, 0x02, slip_esc, 0x03 };
    var enc_buf: [32]u8 = undefined;
    var dec_buf: [32]u8 = undefined;
    const enc = try slipEncode(&raw, &enc_buf);
    const dec = try slipDecode(enc, &dec_buf);
    try std.testing.expectEqualSlices(u8, &raw, dec);
    try std.testing.expectEqual(@as(u32, 0xEF ^ 0x11 ^ 0x22), espChecksum(&.{ 0x11, 0x22 }));

    const Mock = struct {
        var boot_low: bool = false;
        var rst_pulses: u32 = 0;
        var tx_count: u32 = 0;
        fn setBoot(low: bool) void {
            boot_low = low;
        }
        fn setRst(low: bool) void {
            if (low) rst_pulses += 1;
        }
        fn delay(_: u32) void {}
        fn write(b: []const u8) bool {
            tx_count += @intCast(b.len);
            return b.len > 0 and b[0] == slip_end;
        }
        fn read(out: []u8) ?usize {
            const resp_raw = [_]u8{ dir_response, @backingInt(Cmd.sync), 2, 0, 0, 0, 0, 0, 0, 0 };
            const framed = slipEncode(&resp_raw, out) catch return null;
            return framed.len;
        }
    };
    const ops = RecoveryOps{
        .set_boot_gpio = Mock.setBoot,
        .set_reset_gpio = Mock.setRst,
        .delay_ms = Mock.delay,
        .uart_write = Mock.write,
        .uart_read_frame = Mock.read,
    };
    try enterBootloaderAndSync(ops);
    try std.testing.expect(Mock.boot_low);
    try std.testing.expectEqual(@as(u32, 1), Mock.rst_pulses);
    try std.testing.expect(Mock.tx_count >= 46);
    rebootNormal(ops);
    try std.testing.expect(!Mock.boot_low);
    try std.testing.expectEqual(@as(u32, 2), Mock.rst_pulses);
}
