//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host tests for bounded runtime network provisioning (`ra8_net_provision`).

const std = @import("std");
const fw_core = @import("fw_core");
const prov = @import("network_provision");
const fw_err = fw_core.err;

const test_uart_bytes: usize = 1536;
const test_uart_chunk_bytes: usize = 7;
const test_fill: u8 = 0xA5;

const TestUart = struct {
    input: [test_uart_bytes]u8 = @splat(0),
    output: [test_uart_bytes]u8 = @splat(0),
    input_length: usize = 0,
    input_offset: usize = 0,
    output_length: usize = 0,
    chunk_bytes: usize = test_uart_chunk_bytes,
    report_extra: usize = 0,
    waits: u32 = 0,
    reads: u32 = 0,
    write_result: fw_err.Err = fw_err.ok,
    read_result: fw_err.Err = fw_err.ok,
    read_before_write: bool = false,
};

var test_uart: TestUart = .{};

fn testUartReset() void {
    test_uart = .{};
}

fn testUartWrite(data: ?[*]const u8, length: usize) callconv(.c) fw_err.Err {
    if ((test_uart.output_length + length) > test_uart.output.len) {
        return fw_err.invalid_size;
    }
    if (length > 0) {
        @memcpy(test_uart.output[test_uart.output_length..][0..length], data.?[0..length]);
        test_uart.output_length += length;
    }
    return test_uart.write_result;
}

fn testUartRead(data: ?[*]u8, capacity: usize, out_length: ?*usize) callconv(.c) fw_err.Err {
    test_uart.reads += 1;
    if (test_uart.output_length == 0) {
        test_uart.read_before_write = true;
    }
    out_length.?.* = 0;
    if (test_uart.read_result != fw_err.ok) {
        return test_uart.read_result;
    }
    var available = test_uart.input_length - test_uart.input_offset;
    if (available > test_uart.chunk_bytes) available = test_uart.chunk_bytes;
    if (available > capacity) available = capacity;
    if (available != 0) {
        @memcpy(data.?[0..available], test_uart.input[test_uart.input_offset..][0..available]);
        test_uart.input_offset += available;
    }
    out_length.?.* = available + test_uart.report_extra;
    return fw_err.ok;
}

fn testUartWait(delay_ms: u32) callconv(.c) void {
    test_uart.waits += delay_ms;
}

fn makePacket(ssid: []const u8, psk: []const u8, url: []const u8, out: []u8) usize {
    const prefix = "RA8NET1:";
    const hex = "0123456789abcdef";
    const total = prefix.len + (ssid.len * 2) + 1 + (psk.len * 2) + 1 + (url.len * 2) + 1;
    if (total > out.len) return 0;

    @memcpy(out[0..prefix.len], prefix);
    var used: usize = prefix.len;
    const fields = [_][]const u8{ ssid, psk, url };
    for (fields, 0..) |field, idx| {
        for (field) |byte| {
            out[used] = hex[byte >> 4];
            out[used + 1] = hex[byte & 0x0F];
            used += 2;
        }
        out[used] = if (idx == 2) '\n' else ':';
        used += 1;
    }
    return used;
}

fn expectRejected(packet: []const u8) !void {
    var credentials: prov.Credentials = undefined;
    @memset(std.mem.asBytes(&credentials), test_fill);
    try std.testing.expect(prov.ra8_net_provision_parse(packet.ptr, packet.len, &credentials) != fw_err.ok);
    for (std.mem.asBytes(&credentials)) |b| {
        try std.testing.expectEqual(@as(u8, 0), b);
    }
}

test "net provision parser accepts valid packets" {
    var packet: [prov.line_bytes_max]u8 = @splat(0);
    var credentials: prov.Credentials = .{};

    var length = makePacket("bench", "password", "", &packet);
    try std.testing.expect(length != 0);
    try std.testing.expectEqual(fw_err.ok, prov.ra8_net_provision_parse(&packet, length, &credentials));
    try std.testing.expectEqualStrings("bench", std.mem.sliceTo(&credentials.ssid, 0));
    try std.testing.expectEqualStrings("password", std.mem.sliceTo(&credentials.psk, 0));
    try std.testing.expectEqual(@as(u16, 0), credentials.url_len);

    const uppercase_hex = "RA8NET1:6A:70617373776F7264:\n";
    try std.testing.expectEqual(fw_err.ok, prov.ra8_net_provision_parse(uppercase_hex, uppercase_hex.len, &credentials));
    try std.testing.expectEqualStrings("j", std.mem.sliceTo(&credentials.ssid, 0));
    try std.testing.expectEqualStrings("password", std.mem.sliceTo(&credentials.psk, 0));

    const psk_63: [prov.psk_bytes_max - 1]u8 = @splat('p');
    length = makePacket("bench", &psk_63, "", &packet);
    try std.testing.expect(length != 0);
    try std.testing.expectEqual(fw_err.ok, prov.ra8_net_provision_parse(&packet, length, &credentials));
    try std.testing.expectEqual(@as(u16, prov.psk_bytes_max - 1), credentials.psk_len);

    const max_ssid: [prov.ssid_bytes_max]u8 = @splat('s');
    const max_psk: [prov.psk_bytes_max]u8 = @splat('a');
    const max_url: [prov.url_bytes_max]u8 = @splat('u');
    length = makePacket(&max_ssid, &max_psk, &max_url, &packet);
    try std.testing.expectEqual(packet.len, length);
    try std.testing.expectEqual(fw_err.ok, prov.ra8_net_provision_parse(&packet, length, &credentials));
    try std.testing.expectEqual(@as(u16, prov.ssid_bytes_max), credentials.ssid_len);
    try std.testing.expectEqual(@as(u16, prov.psk_bytes_max), credentials.psk_len);
    try std.testing.expectEqual(@as(u16, prov.url_bytes_max), credentials.url_len);
    prov.ra8_net_provision_clear(&credentials);
}

test "net provision parser rejects malformed packets and decoded controls" {
    const wrong_prefix = "RA8NET2:61:70617373776f7264:\n";

    var credentials: prov.Credentials = undefined;
    @memset(std.mem.asBytes(&credentials), test_fill);
    try std.testing.expectEqual(fw_err.null_ptr, prov.ra8_net_provision_parse(null, 1, &credentials));
    for (std.mem.asBytes(&credentials)) |b| try std.testing.expectEqual(@as(u8, 0), b);
    try std.testing.expectEqual(fw_err.null_ptr, prov.ra8_net_provision_parse(wrong_prefix, wrong_prefix.len, null));

    const bad_vectors = [_][]const u8{
        wrong_prefix,
        "RA8NET1:",
        "RA8NET1:61:70617373776f7264:",
        "RA8NET1:6170617373776f7264\n",
        "RA8NET1:61:70617373776f7264::\n",
        "RA8NET1:6:70617373776f7264:\n",
        "RA8NET1:/1:70617373776f7264:\n",
        "RA8NET1:;1:70617373776f7264:\n",
        "RA8NET1:`1:70617373776f7264:\n",
        "RA8NET1:@1:70617373776f7264:\n",
        "RA8NET1:G1:70617373776f7264:\n",
        "RA8NET1:6g:70617373776f7264:\n",
        "RA8NET1:g1:70617373776f7264:\n",
        "RA8NET1:00:70617373776f7264:\n",
        "RA8NET1:61:00617373776f7264:\n",
        "RA8NET1:61:70617373776f7264:00\n",
        "RA8NET1:1f:70617373776f7264:\n",
        "RA8NET1:61:1f617373776f7264:\n",
        "RA8NET1:61:70617373776f7264:7f\n",
    };
    for (bad_vectors) |vec| {
        try expectRejected(vec);
    }

    const overlong: [prov.line_bytes_max + 1]u8 = @splat(0);
    try expectRejected(&overlong);
}

test "net provision parser rejects field bounds" {
    var packet: [test_uart_bytes]u8 = @splat(0);
    const over_ssid: [prov.ssid_bytes_max + 1]u8 = @splat('s');
    const psk_64_nonhex: [prov.psk_bytes_max]u8 = @splat('p');
    const over_psk: [prov.psk_bytes_max + 1]u8 = @splat('a');
    const over_url: [prov.url_bytes_max + 1]u8 = @splat('u');

    try expectRejected(packet[0..makePacket("", "password", "", &packet)]);
    try expectRejected(packet[0..makePacket(&over_ssid, "password", "", &packet)]);
    try expectRejected(packet[0..makePacket("bench", "1234567", "", &packet)]);
    try expectRejected(packet[0..makePacket("bench", &psk_64_nonhex, "", &packet)]);
    try expectRejected(packet[0..makePacket("bench", &over_psk, "", &packet)]);
    try expectRejected(packet[0..makePacket("bench", "password", &over_url, &packet)]);
}

test "net provision receiver prompts without echo and handles timeout, invalid deps, io failures, and hostile input" {
    const uart = prov.Uart{
        .write = testUartWrite,
        .read = testUartRead,
        .wait_ms = testUartWait,
    };

    // Prompts without echo
    testUartReset();
    test_uart.input_length = makePacket("bench", "password", "https://example.invalid/a", &test_uart.input);
    var credentials: prov.Credentials = .{};
    try std.testing.expectEqual(fw_err.ok, prov.ra8_net_provision_receive(&uart, 100, &credentials));
    const prompt = std.mem.sliceTo(&prov.ra8_net_provision_ready_prompt, 0);
    try std.testing.expectEqual(prompt.len, test_uart.output_length);
    try std.testing.expectEqualStrings(prompt, test_uart.output[0..test_uart.output_length]);
    try std.testing.expect(!test_uart.read_before_write);
    try std.testing.expect(test_uart.reads > 1);
    try std.testing.expectEqualStrings("https://example.invalid/a", std.mem.sliceTo(&credentials.url, 0));
    prov.ra8_net_provision_clear(&credentials);

    // Timeout quietly
    testUartReset();
    @memset(std.mem.asBytes(&credentials), test_fill);
    try std.testing.expectEqual(fw_err.timeout, prov.ra8_net_provision_receive(&uart, 4, &credentials));
    try std.testing.expectEqual(@as(u32, 4), test_uart.reads);
    try std.testing.expectEqual(@as(u32, 4), test_uart.waits);
    for (std.mem.asBytes(&credentials)) |b| try std.testing.expectEqual(@as(u8, 0), b);

    // Invalid dependencies and timeout bounds
    testUartReset();
    @memset(std.mem.asBytes(&credentials), test_fill);
    try std.testing.expectEqual(fw_err.null_ptr, prov.ra8_net_provision_receive(null, 1, &credentials));
    try std.testing.expectEqual(fw_err.null_ptr, prov.ra8_net_provision_receive(&uart, 1, null));
    var bad_uart = uart;
    bad_uart.write = null;
    try std.testing.expectEqual(fw_err.null_ptr, prov.ra8_net_provision_receive(&bad_uart, 1, &credentials));
    bad_uart.write = testUartWrite;
    bad_uart.read = null;
    try std.testing.expectEqual(fw_err.null_ptr, prov.ra8_net_provision_receive(&bad_uart, 1, &credentials));
    bad_uart.read = testUartRead;
    bad_uart.wait_ms = null;
    try std.testing.expectEqual(fw_err.null_ptr, prov.ra8_net_provision_receive(&bad_uart, 1, &credentials));
    bad_uart.wait_ms = testUartWait;
    try std.testing.expectEqual(fw_err.invalid_arg, prov.ra8_net_provision_receive(&bad_uart, 0, &credentials));
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        prov.ra8_net_provision_receive(&bad_uart, prov.timeout_ms_max + 1, &credentials),
    );
    for (std.mem.asBytes(&credentials)) |b| try std.testing.expectEqual(@as(u8, 0), b);
    try std.testing.expectEqual(@as(usize, 0), test_uart.output_length);
    try std.testing.expectEqual(@as(u32, 0), test_uart.reads);

    // I/O failure propagation
    testUartReset();
    test_uart.write_result = fw_err.protocol_error;
    try std.testing.expectEqual(fw_err.protocol_error, prov.ra8_net_provision_receive(&uart, 2, &credentials));
    try std.testing.expectEqual(@as(u32, 0), test_uart.reads);

    testUartReset();
    test_uart.read_result = fw_err.protocol_error;
    @memset(std.mem.asBytes(&credentials), test_fill);
    try std.testing.expectEqual(fw_err.protocol_error, prov.ra8_net_provision_receive(&uart, 2, &credentials));
    try std.testing.expectEqual(@as(u32, 1), test_uart.reads);
    try std.testing.expectEqual(@as(u32, 0), test_uart.waits);
    for (std.mem.asBytes(&credentials)) |b| try std.testing.expectEqual(@as(u8, 0), b);

    // Hostile input cases
    testUartReset();
    test_uart.input_length = makePacket("bench", "password", "", &test_uart.input);
    test_uart.input[test_uart.input_length] = 'x';
    test_uart.input_length += 1;
    test_uart.chunk_bytes = test_uart.input_length;
    try std.testing.expectEqual(fw_err.protocol_error, prov.ra8_net_provision_receive(&uart, 2, &credentials));

    testUartReset();
    test_uart.report_extra = test_uart.input.len;
    try std.testing.expectEqual(fw_err.protocol_error, prov.ra8_net_provision_receive(&uart, 2, &credentials));

    testUartReset();
    @memset(test_uart.input[0..prov.line_bytes_max], '1');
    test_uart.input_length = prov.line_bytes_max;
    test_uart.chunk_bytes = test_uart.input_length;
    try std.testing.expectEqual(fw_err.invalid_size, prov.ra8_net_provision_receive(&uart, 2, &credentials));

    const malformed = "RA8NET1:61:00:\n";
    testUartReset();
    @memcpy(test_uart.input[0..malformed.len], malformed);
    test_uart.input_length = malformed.len;
    test_uart.chunk_bytes = test_uart.input_length;
    @memset(std.mem.asBytes(&credentials), test_fill);
    try std.testing.expectEqual(fw_err.invalid_size, prov.ra8_net_provision_receive(&uart, 2, &credentials));
    for (std.mem.asBytes(&credentials)) |b| try std.testing.expectEqual(@as(u8, 0), b);
}

test "net provision clear zeroizes record and ignores null" {
    var credentials: prov.Credentials = undefined;
    @memset(std.mem.asBytes(&credentials), test_fill);
    prov.ra8_net_provision_clear(&credentials);
    for (std.mem.asBytes(&credentials)) |b| try std.testing.expectEqual(@as(u8, 0), b);
    prov.ra8_net_provision_clear(null);
}
