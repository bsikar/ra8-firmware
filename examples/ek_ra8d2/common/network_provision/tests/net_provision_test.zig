//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const np = @import("network_provision");

const ok = @backingInt(np.Err.ok);
const invalid_arg = @backingInt(np.Err.invalid_arg);
const invalid_size = @backingInt(np.Err.invalid_size);
const timeout_err = @backingInt(np.Err.timeout);
const protocol_error = @backingInt(np.Err.protocol_error);
const null_ptr = @backingInt(np.Err.null_ptr);

fn makePacket(ssid: []const u8, psk: []const u8, url: []const u8, buf: []u8) ![]const u8 {
    var pos: usize = 0;
    const hex = "0123456789abcdef";
    @memcpy(buf[pos .. pos + np.prefix_bytes], np.prefix);
    pos += np.prefix_bytes;
    for ([_][]const u8{ ssid, psk, url }, 0..) |field, idx| {
        for (field) |b| {
            buf[pos] = hex[b >> 4];
            buf[pos + 1] = hex[b & 0x0F];
            pos += 2;
        }
        buf[pos] = if (idx < 2) ':' else '\n';
        pos += 1;
    }
    return buf[0..pos];
}

test "parse accepts valid packets including uppercase hex and max bounds" {
    var creds: np.Credentials = .{};
    var buf: [np.line_bytes_max]u8 = undefined;

    const pkt1 = try makePacket("bench", "password", "", &buf);
    try std.testing.expectEqual(ok, np.ra8_net_provision_parse(pkt1.ptr, pkt1.len, &creds));
    try std.testing.expectEqualStrings("bench", creds.ssidSlice());
    try std.testing.expectEqualStrings("password", creds.pskSlice());
    try std.testing.expectEqual(@as(u16, 0), creds.url_len);

    const upper = "RA8NET1:6A:70617373776F7264:\n";
    try std.testing.expectEqual(ok, np.ra8_net_provision_parse(upper.ptr, upper.len, &creds));
    try std.testing.expectEqualStrings("j", creds.ssidSlice());
    try std.testing.expectEqualStrings("password", creds.pskSlice());

    const max_ssid: [np.ssid_bytes_max]u8 = @splat('s');
    const max_psk: [np.psk_bytes_max]u8 = @splat('a');
    const max_url: [np.url_bytes_max]u8 = @splat('u');
    const pkt_max = try makePacket(&max_ssid, &max_psk, &max_url, &buf);
    try std.testing.expectEqual(np.line_bytes_max, pkt_max.len);
    try std.testing.expectEqual(ok, np.ra8_net_provision_parse(pkt_max.ptr, pkt_max.len, &creds));
    try std.testing.expectEqual(@as(u8, np.ssid_bytes_max), creds.ssid_len);
    try std.testing.expectEqual(@as(u8, np.psk_bytes_max), creds.psk_len);
    try std.testing.expectEqual(@as(u16, np.url_bytes_max), creds.url_len);
    np.ra8_net_provision_clear(&creds);
    for (std.mem.asBytes(&creds)) |b| try std.testing.expectEqual(@as(u8, 0), b);
}

test "parse rejects malformed framing, controls, and invalid field bounds" {
    var creds: np.Credentials = undefined;
    @memset(std.mem.asBytes(&creds), 0xA5);

    try std.testing.expectEqual(null_ptr, np.ra8_net_provision_parse(null, 0, &creds));
    for (std.mem.asBytes(&creds)) |b| try std.testing.expectEqual(@as(u8, 0), b);
    try std.testing.expectEqual(null_ptr, np.ra8_net_provision_parse("RA8NET1:61:70617373776f7264:\n", 29, null));

    const wrong_prefix = "RA8NET2:61:70617373776f7264:\n";
    try std.testing.expectEqual(protocol_error, np.ra8_net_provision_parse(wrong_prefix.ptr, wrong_prefix.len, &creds));

    var buf: [np.line_bytes_max]u8 = undefined;
    var bad_psk: [np.psk_bytes_max]u8 = @splat('p');
    bad_psk[np.psk_bytes_max - 1] = 'g';
    const non_hex_64_psk = try makePacket("a", &bad_psk, "", &buf);
    try std.testing.expectEqual(protocol_error, np.ra8_net_provision_parse(non_hex_64_psk.ptr, non_hex_64_psk.len, &creds));

    const ctrl_ssid = "RA8NET1:0a:70617373776f7264:\n";
    try std.testing.expectEqual(protocol_error, np.ra8_net_provision_parse(ctrl_ssid.ptr, ctrl_ssid.len, &creds));

    const short_psk = "RA8NET1:61:31323334353637:\n";
    try std.testing.expectEqual(invalid_size, np.ra8_net_provision_parse(short_psk.ptr, short_psk.len, &creds));
}

const MockUart = struct {
    var input: [2048]u8 = @splat(0);
    var input_len: usize = 0;
    var input_pos: usize = 0;
    var chunk_bytes: usize = 7;
    var output: [256]u8 = @splat(0);
    var output_len: usize = 0;
    var reads: usize = 0;
    var waits: usize = 0;
    var read_before_write: bool = false;
    var write_rc: u16 = ok;
    var read_rc: u16 = ok;
    var report_extra: usize = 0;

    fn reset() void {
        input_len = 0;
        input_pos = 0;
        chunk_bytes = 7;
        output_len = 0;
        reads = 0;
        waits = 0;
        read_before_write = false;
        write_rc = ok;
        read_rc = ok;
        report_extra = 0;
    }

    fn writeFn(data: ?[*]const u8, len: usize) callconv(.c) u16 {
        if (write_rc != ok) return write_rc;
        if (data) |p| {
            @memcpy(output[output_len .. output_len + len], p[0..len]);
            output_len += len;
        }
        return ok;
    }

    fn readFn(data: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) u16 {
        reads += 1;
        if (output_len == 0) read_before_write = true;
        if (read_rc != ok) return read_rc;
        const avail = input_len - input_pos;
        const take = @min(@min(avail, cap), chunk_bytes);
        const out = out_len orelse return null_ptr;
        if (take > 0) {
            const dst = data orelse return null_ptr;
            @memcpy(dst[0..take], input[input_pos .. input_pos + take]);
            input_pos += take;
        }
        out.* = take + report_extra;
        return ok;
    }

    fn waitFn(_: u32) callconv(.c) void {
        waits += 1;
    }

    const vtable: np.Uart = .{
        .write = writeFn,
        .read = readFn,
        .wait_ms = waitFn,
    };
};

test "receive prompts without echo, times out quietly, and guards dependencies" {
    MockUart.reset();
    const pkt = try makePacket("bench", "password", "https://example.invalid/a", &MockUart.input);
    MockUart.input_len = pkt.len;
    var creds: np.Credentials = .{};
    try std.testing.expectEqual(ok, np.ra8_net_provision_receive(&MockUart.vtable, 100, &creds));
    try std.testing.expectEqualStrings(np.ready_prompt_bytes, MockUart.output[0..MockUart.output_len]);
    try std.testing.expect(!MockUart.read_before_write);
    try std.testing.expect(MockUart.reads > 1);
    try std.testing.expectEqualStrings("https://example.invalid/a", creds.urlSlice());

    MockUart.reset();
    @memset(std.mem.asBytes(&creds), 0xA5);
    try std.testing.expectEqual(timeout_err, np.ra8_net_provision_receive(&MockUart.vtable, 4, &creds));
    try std.testing.expectEqual(@as(usize, 4), MockUart.reads);
    try std.testing.expectEqual(@as(usize, 4), MockUart.waits);
    for (std.mem.asBytes(&creds)) |b| try std.testing.expectEqual(@as(u8, 0), b);

    try std.testing.expectEqual(null_ptr, np.ra8_net_provision_receive(null, 1, &creds));
    try std.testing.expectEqual(invalid_arg, np.ra8_net_provision_receive(&MockUart.vtable, 0, &creds));
    try std.testing.expectEqual(invalid_arg, np.ra8_net_provision_receive(&MockUart.vtable, np.timeout_ms_max + 1, &creds));

    // Oversized UART read report (> cap) must fail closed and zero credentials.
    MockUart.reset();
    const pkt2 = try makePacket("bench", "password", "", &MockUart.input);
    MockUart.input_len = pkt2.len;
    MockUart.report_extra = 128;
    @memset(std.mem.asBytes(&creds), 0xA5);
    try std.testing.expectEqual(protocol_error, np.ra8_net_provision_receive(&MockUart.vtable, 10, &creds));
    for (std.mem.asBytes(&creds)) |b| try std.testing.expectEqual(@as(u8, 0), b);
}
