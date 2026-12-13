//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/secrets/wifi_provision.py: read Wi-Fi credentials from env
//! or 0600 env file, frame `RA8NET1:<hex(ssid)>:<hex(psk)>:<hex(url)>\n`, and
//! refuse emission to an interactive TTY.

const std = @import("std");
const fs_util = @import("fs_util.zig");

const error_exit: u8 = 2;

pub fn makePacket(alloc: std.mem.Allocator, ssid: []const u8, psk: []const u8, url: []const u8) ![]u8 {
    if (ssid.len == 0 or ssid.len > 32) return error.InvalidSsid;
    if (psk.len > 63) return error.InvalidPsk;
    if (url.len > 255) return error.InvalidUrl;
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    try out.appendSlice(alloc, "RA8NET1:");
    for (ssid) |b| try out.appendSlice(alloc, &std.fmt.bytesToHex(&[_]u8{b}, .lower));
    try out.append(alloc, ':');
    for (psk) |b| try out.appendSlice(alloc, &std.fmt.bytesToHex(&[_]u8{b}, .lower));
    try out.append(alloc, ':');
    for (url) |b| try out.appendSlice(alloc, &std.fmt.bytesToHex(&[_]u8{b}, .lower));
    try out.appendSlice(alloc, ":\n");
    return out.toOwnedSlice(alloc);
}

fn unquote(s: []const u8) []const u8 {
    const t = std.mem.trim(u8, s, " \t\r\n");
    if (t.len >= 2 and ((t[0] == '"' and t[t.len - 1] == '"') or (t[0] == '\'' and t[t.len - 1] == '\''))) {
        return t[1 .. t.len - 1];
    }
    return t;
}

pub fn parseEnvText(text: []const u8) struct { ssid: []const u8, psk: []const u8, url: []const u8 } {
    var ssid: []const u8 = "";
    var psk: []const u8 = "";
    var url: []const u8 = "";
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0 or line[0] == '#') continue;
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        const k = std.mem.trim(u8, line[0..eq], " \t");
        const v = unquote(line[eq + 1 ..]);
        if (std.mem.eql(u8, k, "RA8_C6_WIFI_SSID")) ssid = v;
        if (std.mem.eql(u8, k, "RA8_C6_WIFI_PSK")) psk = v;
        if (std.mem.eql(u8, k, "RA8_C6_WIFI_URL")) url = v;
    }
    return .{ .ssid = ssid, .psk = psk, .url = url };
}

pub fn run(
    alloc: std.mem.Allocator,
    io: std.Io,
    env: *const std.process.Environ.Map,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    var env_file: ?[]const u8 = null;
    var command: ?[]const u8 = null;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "--selftest")) return try runSelftest(alloc, stdout, stderr);
        if (std.mem.eql(u8, a, "--env-file") and i + 1 < args.len) {
            i += 1;
            env_file = args[i];
        } else if (std.mem.eql(u8, a, "--timeout") and i + 1 < args.len) {
            i += 1;
        } else if (!std.mem.startsWith(u8, a, "-")) {
            command = a;
        }
    }
    if (command == null or !std.mem.eql(u8, command.?, "emit")) {
        try stderr.writeAll("usage: ra8_ci_tools wifi-provision [--env-file PATH] <emit|--selftest>\n");
        try stderr.flush();
        return error_exit;
    }
    if (try std.Io.File.stdout().isTty(io)) {
        try stderr.writeAll("wifi_provision: refusing to print credential material to a terminal\n");
        try stderr.flush();
        return error_exit;
    }
    var ssid = env.get("RA8_C6_WIFI_SSID") orelse "";
    var psk = env.get("RA8_C6_WIFI_PSK") orelse "";
    var url = env.get("RA8_C6_WIFI_URL") orelse "";
    if (ssid.len == 0) {
        if (env_file) |ef| {
            const text = fs_util.readFileAlloc(alloc, io, ef, 64 * 1024) catch "";
            const parsed = parseEnvText(text);
            ssid = parsed.ssid;
            if (psk.len == 0) psk = parsed.psk;
            if (url.len == 0) url = parsed.url;
        }
    }
    const packet = makePacket(alloc, ssid, psk, url) catch |e| {
        try stderr.print("wifi_provision: {s}\n", .{@errorName(e)});
        try stderr.flush();
        return error_exit;
    };
    try stdout.writeAll(packet);
    try stdout.flush();
    return 0;
}

pub fn runSelftest(alloc: std.mem.Allocator, stdout: *std.Io.Writer, stderr: *std.Io.Writer) !u8 {
    const packet = try makePacket(alloc, "bench", "correct-horse", "");
    const want = "RA8NET1:62656e6368:636f72726563742d686f727365::\n";
    if (!std.mem.eql(u8, packet, want)) {
        try stderr.print("FAIL wifi-provision selftest: got {s}, want {s}\n", .{ packet, want });
        try stderr.flush();
        return 1;
    }
    const env_p = parseEnvText("RA8_C6_WIFI_SSID=\"bench wifi\"\nRA8_C6_WIFI_PSK=secret\n");
    if (!std.mem.eql(u8, env_p.ssid, "bench wifi") or !std.mem.eql(u8, env_p.psk, "secret")) {
        try stderr.writeAll("FAIL wifi-provision selftest: env parsing failed\n");
        try stderr.flush();
        return 1;
    }
    try stdout.writeAll("ra8_ci_tools wifi-provision --selftest: PASS (packet framing, env parsing)\n");
    try stdout.flush();
    return 0;
}
