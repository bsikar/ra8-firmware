//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded runtime network provisioning parser and UART receiver
//! (`examples/ek_ra8d2/common/network_provision/src/root.zig`).

const std = @import("std");

pub const ssid_bytes_max: usize = 32;
pub const psk_bytes_max: usize = 64;
pub const url_bytes_max: usize = 511;
pub const prefix_bytes: usize = 8;
pub const line_bytes_max: usize = 1225;
pub const timeout_ms_default: u32 = 30000;
pub const timeout_ms_max: u32 = 60000;

pub const prefix: *const [prefix_bytes]u8 = "RA8NET1:";

/// Subset of `ra8_err_t` returned by `ra8_net_provision`.
pub const Err = enum(u16) {
    ok = 0,
    invalid_arg = 0x103,
    invalid_size = 0x105,
    timeout = 0x108,
    protocol_error = 0x406,
    null_ptr = 0x504,
};

const text_printable_min: u8 = 0x20;
const text_delete: u8 = 0x7F;
const psk_bytes_min: usize = 8;

/// ABI-compatible credential record (`ra8_net_credentials_t`).
pub const Credentials = extern struct {
    ssid: [ssid_bytes_max + 1]u8 = @splat(0),
    psk: [psk_bytes_max + 1]u8 = @splat(0),
    url: [url_bytes_max + 1]u8 = @splat(0),
    url_len: u16 = 0,
    ssid_len: u8 = 0,
    psk_len: u8 = 0,

    pub fn clear(self: *Credentials) void {
        secureZeroBytes(std.mem.asBytes(self));
    }

    pub fn ssidSlice(self: *const Credentials) []const u8 {
        return self.ssid[0..self.ssid_len];
    }

    pub fn pskSlice(self: *const Credentials) []const u8 {
        return self.psk[0..self.psk_len];
    }

    pub fn urlSlice(self: *const Credentials) []const u8 {
        return self.url[0..self.url_len];
    }
};

pub const UartWriteFn = *const fn (?[*]const u8, usize) callconv(.c) u16;
pub const UartReadFn = *const fn (?[*]u8, usize, ?*usize) callconv(.c) u16;
pub const WaitFn = *const fn (u32) callconv(.c) void;

/// ABI-compatible UART byte-I/O callback table (`ra8_net_provision_uart_t`).
pub const Uart = extern struct {
    write: ?UartWriteFn,
    read: ?UartReadFn,
    wait_ms: ?WaitFn,
};

comptime {
    if (@sizeOf(Credentials) != 614) @compileError("ra8_net_credentials_t size mismatch");
    if (@alignOf(Credentials) != 2) @compileError("ra8_net_credentials_t align mismatch");
    if (@offsetOf(Credentials, "ssid") != 0) @compileError("ssid offset mismatch");
    if (@offsetOf(Credentials, "psk") != 33) @compileError("psk offset mismatch");
    if (@offsetOf(Credentials, "url") != 98) @compileError("url offset mismatch");
    if (@offsetOf(Credentials, "url_len") != 610) @compileError("url_len offset mismatch");
    if (@offsetOf(Credentials, "ssid_len") != 612) @compileError("ssid_len offset mismatch");
    if (@offsetOf(Credentials, "psk_len") != 613) @compileError("psk_len offset mismatch");
}

pub const ready_prompt_bytes = "ra8_net_provision: READY v1\r\n";

/// Exported NUL-terminated prompt matching `extern const char k_ra8_net_provision_ready_prompt[]`.
pub export const k_ra8_net_provision_ready_prompt: [ready_prompt_bytes.len + 1]u8 =
    (ready_prompt_bytes ++ "\x00").*;

/// Erase `bytes` using volatile writes so the compiler cannot elide dead stores.
fn secureZeroBytes(bytes: []u8) void {
    const volatile_bytes: []volatile u8 = @as([*]volatile u8, @ptrCast(bytes.ptr))[0..bytes.len];
    for (volatile_bytes) |*b| {
        b.* = 0;
    }
}

fn hexNibble(digit: u8) ?u8 {
    return switch (digit) {
        '0'...'9' => digit - '0',
        'a'...'f' => digit - 'a' + 10,
        'A'...'F' => digit - 'A' + 10,
        else => null,
    };
}

const DecodeResult = union(enum) {
    ok: usize,
    err: Err,
};

fn decodeField(line: []const u8, begin: usize, end: usize, output: []u8) DecodeResult {
    const encoded = end - begin;
    if ((encoded % 2) != 0) return .{ .err = .invalid_size };
    const decoded = encoded / 2;
    if (decoded >= output.len) return .{ .err = .invalid_size };

    for (0..decoded) |index| {
        const high = hexNibble(line[begin + index * 2]) orelse return .{ .err = .protocol_error };
        const low = hexNibble(line[begin + index * 2 + 1]) orelse return .{ .err = .protocol_error };
        output[index] = (high << 4) | low;
    }
    output[decoded] = 0;
    return .{ .ok = decoded };
}

fn hasNoControls(text: []const u8) bool {
    for (text) |byte| {
        if (byte < text_printable_min or byte == text_delete) return false;
    }
    return true;
}

fn pskIsHex(psk: []const u8) bool {
    for (psk) |byte| {
        if (hexNibble(byte) == null) return false;
    }
    return true;
}

fn validateCandidate(candidate: *const Credentials) u16 {
    if (candidate.ssid_len == 0) return @backingInt(Err.invalid_size);
    if (candidate.psk_len < psk_bytes_min) return @backingInt(Err.invalid_size);
    if (!hasNoControls(candidate.ssidSlice())) return @backingInt(Err.protocol_error);
    if (!hasNoControls(candidate.pskSlice())) return @backingInt(Err.protocol_error);
    if (!hasNoControls(candidate.urlSlice())) return @backingInt(Err.protocol_error);
    if (candidate.psk_len == psk_bytes_max and !pskIsHex(candidate.psk[0..psk_bytes_max])) {
        return @backingInt(Err.protocol_error);
    }
    return @backingInt(Err.ok);
}

fn decodeLine(line: []const u8, candidate: *Credentials) u16 {
    var separators: [2]usize = .{ 0, 0 };
    var separator_count: usize = 0;
    for (prefix_bytes..(line.len - 1)) |index| {
        if (line[index] == ':') {
            if (separator_count >= 2) return @backingInt(Err.protocol_error);
            separators[separator_count] = index;
            separator_count += 1;
        }
    }
    if (separator_count != 2) return @backingInt(Err.protocol_error);

    switch (decodeField(line, prefix_bytes, separators[0], &candidate.ssid)) {
        .ok => |n| candidate.ssid_len = @intCast(n),
        .err => |e| return @backingInt(e),
    }
    switch (decodeField(line, separators[0] + 1, separators[1], &candidate.psk)) {
        .ok => |n| candidate.psk_len = @intCast(n),
        .err => |e| return @backingInt(e),
    }
    switch (decodeField(line, separators[1] + 1, line.len - 1, &candidate.url)) {
        .ok => |n| candidate.url_len = @intCast(n),
        .err => |e| return @backingInt(e),
    }

    return validateCandidate(candidate);
}

/// Parse one complete newline-terminated `RA8NET1:` wire record into `out`.
pub fn parse(line: []const u8, out: *Credentials) u16 {
    out.clear();
    if (line.len <= prefix_bytes or line.len > line_bytes_max) {
        return @backingInt(Err.invalid_size);
    }
    if (!std.mem.eql(u8, line[0..prefix_bytes], prefix)) {
        return @backingInt(Err.protocol_error);
    }
    if (line[line.len - 1] != '\n') {
        return @backingInt(Err.protocol_error);
    }

    var candidate: Credentials = .{};
    defer candidate.clear();

    const err = decodeLine(line, &candidate);
    if (err == @backingInt(Err.ok)) {
        out.* = candidate;
    }
    return err;
}

fn validateReceiver(uart: ?*const Uart, timeout_ms: u32) u16 {
    const u = uart orelse return @backingInt(Err.null_ptr);
    if (u.write == null or u.read == null or u.wait_ms == null) {
        return @backingInt(Err.null_ptr);
    }
    if (timeout_ms == 0 or timeout_ms > timeout_ms_max) {
        return @backingInt(Err.invalid_arg);
    }
    return @backingInt(Err.ok);
}

fn receiveLine(uart: *const Uart, timeout_ms: u32, line: []u8) struct { err: u16, len: usize } {
    const read_fn = uart.read.?;
    const wait_fn = uart.wait_ms.?;
    var err: u16 = @backingInt(Err.ok);
    var used: usize = 0;
    var complete = false;

    for (0..timeout_ms) |_| {
        var received: usize = 0;
        const remaining = line.len - used;
        err = read_fn(@ptrCast(&line[used]), remaining, &received);
        if (err != @backingInt(Err.ok)) break;
        if (received > remaining) {
            err = @backingInt(Err.protocol_error);
            break;
        }
        if (std.mem.indexOfScalar(u8, line[used .. used + received], '\n')) |nl_off| {
            used += nl_off + 1;
            if (nl_off + 1 != received) {
                err = @backingInt(Err.protocol_error);
            }
            complete = true;
            break;
        }
        used += received;
        if (used == line.len) {
            err = @backingInt(Err.invalid_size);
            break;
        }
        wait_fn(1);
    }

    if (err == @backingInt(Err.ok) and !complete) {
        err = @backingInt(Err.timeout);
    }
    return .{ .err = err, .len = used };
}

/// Emit the readiness prompt and receive/parse one credential record over `uart`.
pub fn receive(uart: ?*const Uart, timeout_ms: u32, out: *Credentials) u16 {
    out.clear();
    var err = validateReceiver(uart, timeout_ms);
    if (err != @backingInt(Err.ok)) return err;

    const u = uart.?;
    err = u.write.?(&k_ra8_net_provision_ready_prompt, ready_prompt_bytes.len);

    var line: [line_bytes_max]u8 = @splat(0);
    defer secureZeroBytes(&line);

    var used: usize = 0;
    if (err == @backingInt(Err.ok)) {
        const rx = receiveLine(u, timeout_ms, &line);
        err = rx.err;
        used = rx.len;
    }
    if (err == @backingInt(Err.ok)) {
        err = parse(line[0..used], out);
    }
    if (err != @backingInt(Err.ok)) {
        out.clear();
    }
    return err;
}

pub export fn ra8_net_provision_clear(credentials: ?*Credentials) callconv(.c) void {
    if (credentials) |c| c.clear();
}

pub export fn ra8_net_provision_parse(
    line: ?[*]const u8,
    line_length: usize,
    out: ?*Credentials,
) callconv(.c) u16 {
    const dst = out orelse return @backingInt(Err.null_ptr);
    dst.clear();
    const src = line orelse return @backingInt(Err.null_ptr);
    return parse(src[0..line_length], dst);
}

pub export fn ra8_net_provision_receive(
    uart: ?*const Uart,
    timeout_ms: u32,
    out: ?*Credentials,
) callconv(.c) u16 {
    const dst = out orelse return @backingInt(Err.null_ptr);
    return receive(uart, timeout_ms, dst);
}

test "network_provision parse accepts valid record and scrubs secrets on clear" {
    const testing = std.testing;
    // SSID="LabNet" (4c61624e6574), PSK="passphrase" (70617373706872617365), URL="https://example.test" (68747470733a2f2f6578616d706c652e74657374)
    const line = "RA8NET1:4c61624e6574:70617373706872617365:68747470733a2f2f6578616d706c652e74657374\n";
    var creds: Credentials = .{};
    try testing.expectEqual(@backingInt(Err.ok), parse(line, &creds));
    try testing.expectEqualStrings("LabNet", creds.ssidSlice());
    try testing.expectEqualStrings("passphrase", creds.pskSlice());
    try testing.expectEqualStrings("https://example.test", creds.urlSlice());
    creds.clear();
    try testing.expectEqual(@as(u8, 0), creds.ssid_len);
    try testing.expectEqual(@as(u8, 0), creds.psk_len);
    try testing.expectEqual(@as(u8, 0), creds.psk[0]);
}

test "network_provision parse rejects bad prefix, odd hex, control bytes, and short PSK" {
    const testing = std.testing;
    var creds: Credentials = .{};
    try testing.expectEqual(@backingInt(Err.protocol_error), parse("BADPREF1:41:3132333435363738:\n", &creds));
    try testing.expectEqual(@backingInt(Err.protocol_error), parse("RA8NET1:41:3132333435363738:", &creds));
    try testing.expectEqual(@backingInt(Err.invalid_size), parse("RA8NET1:4:3132333435363738:\n", &creds));
    try testing.expectEqual(@backingInt(Err.invalid_size), parse("RA8NET1:41:31323334353637:\n", &creds));
    try testing.expectEqual(@backingInt(Err.protocol_error), parse("RA8NET1:01:3132333435363738:\n", &creds));
}

test "network_provision receive enforces null uart, invalid timeout, and timeout expiry" {
    const testing = std.testing;
    var creds: Credentials = .{};
    try testing.expectEqual(@backingInt(Err.null_ptr), receive(null, 10, &creds));
    const Stub = struct {
        fn w(_: ?[*]const u8, _: usize) callconv(.c) u16 {
            return @backingInt(Err.ok);
        }
        fn r(_: ?[*]u8, _: usize, got: ?*usize) callconv(.c) u16 {
            if (got) |g| g.* = 0;
            return @backingInt(Err.ok);
        }
        fn wait(_: u32) callconv(.c) void {}
    };
    const uart: Uart = .{ .write = Stub.w, .read = Stub.r, .wait_ms = Stub.wait };
    try testing.expectEqual(@backingInt(Err.invalid_arg), receive(&uart, 0, &creds));
    try testing.expectEqual(@backingInt(Err.invalid_arg), receive(&uart, timeout_ms_max + 1, &creds));
    try testing.expectEqual(@backingInt(Err.timeout), receive(&uart, 2, &creds));
}
