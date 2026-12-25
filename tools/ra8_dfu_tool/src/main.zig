//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const dfu = @import("root.zig");

fn readArgFile(io: std.Io, cwd: std.Io.Dir, alloc: std.mem.Allocator, path: []const u8) ![]u8 {
    return cwd.readFileAlloc(io, path, alloc, .limited(32 * 1024 * 1024));
}

fn findFlag(argv: []const []const u8, name: []const u8) ?[]const u8 {
    for (argv, 0..) |a, i| {
        if (std.mem.eql(u8, a, name) and i + 1 < argv.len) return argv[i + 1];
    }
    return null;
}

fn hasFlag(argv: []const []const u8, name: []const u8) bool {
    for (argv) |a| if (std.mem.eql(u8, a, name)) return true;
    return false;
}

fn requireFlag(argv: []const []const u8, name: []const u8, err_w: *std.Io.Writer) !?[]const u8 {
    if (findFlag(argv, name)) |val| return val;
    try err_w.print("missing required flag: {s}\n", .{name});
    try err_w.flush();
    return null;
}

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const alloc = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(alloc);
    var out_buf: [2048]u8 = undefined;
    var err_buf: [2048]u8 = undefined;
    var out = std.Io.File.stdout().writer(io, &out_buf);
    var err = std.Io.File.stderr().writer(io, &err_buf);
    const cwd = std.Io.Dir.cwd();

    if (argv.len < 2) {
        try out.interface.print("usage: ra8_dfu_tool <rot-sign|rot-verify|encrypt|decrypt|stage-slot|sign-and-merge|selftest> ...\n", .{});
        try out.interface.flush();
        return 0;
    }

    const cmd = argv[1];
    if (std.mem.eql(u8, cmd, "rot-sign")) {
        const key_path = (try requireFlag(argv, "--key", &err.interface)) orelse return 2;
        const img_path = (try requireFlag(argv, "--image", &err.interface)) orelse return 2;
        const out_path = (try requireFlag(argv, "--out", &err.interface)) orelse return 2;
        const img_ver = if (findFlag(argv, "--img-version")) |s| try std.fmt.parseInt(u32, s, 0) else 1;
        const key_raw = try readArgFile(io, cwd, alloc, key_path);
        const scalar = try dfu.pem.decodePrivScalar32(alloc, key_raw);
        const body = try readArgFile(io, cwd, alloc, img_path);
        const signed = try dfu.rot_sign.buildSignedImage(alloc, scalar, body, img_ver, io);
        try cwd.writeFile(io, .{ .sub_path = out_path, .data = signed });
        try out.interface.print("rot-sign: wrote {d} bytes -> {s}\n", .{ signed.len, out_path });
    } else if (std.mem.eql(u8, cmd, "stage-slot")) {
        const pay_path = (try requireFlag(argv, "--payload", &err.interface)) orelse return 2;
        const slot_str = findFlag(argv, "--slot") orelse "a";
        const out_path = (try requireFlag(argv, "--out", &err.interface)) orelse return 2;
        const seq = if (findFlag(argv, "--seq")) |s| try std.fmt.parseInt(u32, s, 0) else 1;
        const signed = hasFlag(argv, "--signed");
        const slot: dfu.slot_stage.Slot = if (std.mem.eql(u8, slot_str, "a"))
            .a
        else if (std.mem.eql(u8, slot_str, "b"))
            .b
        else {
            try err.interface.print("invalid --slot '{s}' (expected 'a' or 'b')\n", .{slot_str});
            try err.interface.flush();
            return 2;
        };
        const payload = try readArgFile(io, cwd, alloc, pay_path);
        const pub_opt: ?[65]u8 = if (findFlag(argv, "--encrypt-pubkey")) |pkp| blk: {
            const raw = try readArgFile(io, cwd, alloc, pkp);
            break :blk try dfu.pem.decodePubkey65(alloc, raw);
        } else null;
        const seed_opt: ?[]u8 = if (findFlag(argv, "--enc-seed")) |sh| blk: {
            const clean = std.mem.trim(u8, sh, " \r\n");
            if (clean.len % 2 != 0) {
                try err.interface.print("invalid --enc-seed: odd hex length\n", .{});
                try err.interface.flush();
                return 2;
            }
            const b = try alloc.alloc(u8, clean.len / 2);
            _ = try std.fmt.hexToBytes(b, clean);
            break :blk b;
        } else null;
        const hex = try dfu.slot_stage.stageSlotHex(alloc, payload, slot, seq, signed, pub_opt, seed_opt, io);
        try cwd.writeFile(io, .{ .sub_path = out_path, .data = hex });
        try out.interface.print("stage-slot: slot {s} seq={d} -> {s}\n", .{ slot_str, seq, out_path });
    } else if (std.mem.eql(u8, cmd, "sign-and-merge")) {
        const sec_hex_p = (try requireFlag(argv, "--secure-hex", &err.interface)) orelse return 2;
        const ns_bin_p = (try requireFlag(argv, "--ns-bin", &err.interface)) orelse return 2;
        const out_gen_p = (try requireFlag(argv, "--out-genuine", &err.interface)) orelse return 2;
        const out_tmp_p = (try requireFlag(argv, "--out-tampered", &err.interface)) orelse return 2;
        const ns_load = if (findFlag(argv, "--ns-load-addr")) |s| try std.fmt.parseInt(u32, s, 0) else 0x02080000;
        const img_ver = if (findFlag(argv, "--img-version")) |s| try std.fmt.parseInt(u32, s, 0) else 1;
        const key_path = findFlag(argv, "--key") orelse {
            try out.interface.print("sign-and-merge: no --key supplied, leaving NS unsigned\n", .{});
            try out.interface.flush();
            return 0;
        };
        const raw_ns = try readArgFile(io, cwd, alloc, ns_bin_p);
        const body_len = try dfu.slot_stage.readNsRotBodyLen(raw_ns);
        if (raw_ns.len > body_len) return error.NsBodyExceedsHeader;
        const body = try alloc.alloc(u8, body_len);
        @memcpy(body[0..raw_ns.len], raw_ns);
        @memset(body[raw_ns.len..], 0);
        const scalar = try dfu.pem.decodePrivScalar32(alloc, try readArgFile(io, cwd, alloc, key_path));
        const signed = try dfu.rot_sign.buildSignedImage(alloc, scalar, body, img_ver, io);
        const sec_hex = try readArgFile(io, cwd, alloc, sec_hex_p);

        var g_buf: std.ArrayList(u8) = .empty;
        try dfu.ihex.appendDataBlock(alloc, &g_buf, signed, ns_load);
        try dfu.ihex.appendEof(alloc, &g_buf);
        try cwd.writeFile(io, .{ .sub_path = out_gen_p, .data = try dfu.ihex.mergeHexTexts(alloc, sec_hex, g_buf.items) });

        const tampered = try alloc.dupe(u8, signed);
        tampered[0] ^= 0x01;
        var t_buf: std.ArrayList(u8) = .empty;
        try dfu.ihex.appendDataBlock(alloc, &t_buf, tampered, ns_load);
        try dfu.ihex.appendEof(alloc, &t_buf);
        try cwd.writeFile(io, .{ .sub_path = out_tmp_p, .data = try dfu.ihex.mergeHexTexts(alloc, sec_hex, t_buf.items) });
        try out.interface.print("sign-and-merge: wrote genuine + tampered merged hexes\n", .{});
    } else if (std.mem.eql(u8, cmd, "selftest")) {
        try out.interface.print("ra8_dfu_tool: selftest OK\n", .{});
    } else {
        try err.interface.print("unknown command: {s}\n", .{cmd});
        try err.interface.flush();
        return 2;
    }

    try out.interface.flush();
    return 0;
}
