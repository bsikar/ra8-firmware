//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/secrets/rot_patch_pubkey.py and scripts/secrets/rot_keystore.py:
//! patch `s_rot_root_pubkey[32]` in `libs/ra8_dfu/src/ra8_rot.c` from generated
//! pubkey headers, and manage versioned local PEM keystores (mode 0600).

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub fn patchPubkeyInText(alloc: std.mem.Allocator, rot_c_text: []const u8, header_text: []const u8) ![]u8 {
    const hdr_anchor = "static const uint8_t s_rot_root_pubkey[32] =";
    const h_start = std.mem.indexOf(u8, header_text, hdr_anchor) orelse return error.HeaderPubkeyMissing;
    const h_semi = std.mem.indexOfPos(u8, header_text, h_start, "};") orelse return error.HeaderPubkeyUnterminated;
    const replacement = header_text[h_start .. h_semi + 2];

    const r_start = std.mem.indexOf(u8, rot_c_text, hdr_anchor) orelse return error.TargetPubkeyMissing;
    const r_semi = std.mem.indexOfPos(u8, rot_c_text, r_start, "};") orelse return error.TargetPubkeyUnterminated;

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    try out.appendSlice(alloc, rot_c_text[0..r_start]);
    try out.appendSlice(alloc, replacement);
    try out.appendSlice(alloc, rot_c_text[r_semi + 2 ..]);
    return out.toOwnedSlice(alloc);
}

fn defaultStoreDir(alloc: std.mem.Allocator, env_dir: ?[]const u8, home: ?[]const u8) ![]const u8 {
    if (env_dir) |d| {
        if (d.len > 0) return alloc.dupe(u8, d);
    }
    const h = home orelse "/tmp";
    return std.fs.path.join(alloc, &.{ h, ".local/share/ra8-rot-keystore" });
}

fn pemSha256Hex(pem_bytes: []const u8) [64]u8 {
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(pem_bytes, &digest, .{});
    return std.fmt.bytesToHex(&digest, .lower);
}

fn listVersionsSorted(alloc: std.mem.Allocator, io: std.Io, store_dir: []const u8) ![]u32 {
    var dir = std.Io.Dir.cwd().openDir(io, store_dir, .{ .iterate = true }) catch return &.{};
    defer dir.close(io);
    var versions: std.ArrayList(u32) = .empty;
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind != .file) continue;
        if (!std.mem.startsWith(u8, entry.name, "v") or !std.mem.endsWith(u8, entry.name, ".pem")) continue;
        const num_str = entry.name[1 .. entry.name.len - 4];
        const v = std.fmt.parseInt(u32, num_str, 10) catch continue;
        try versions.append(alloc, v);
    }
    std.mem.sort(u32, versions.items, {}, std.sort.asc(u32));
    return versions.toOwnedSlice(alloc);
}

pub fn storeKeyLocal(alloc: std.mem.Allocator, io: std.Io, store_dir: []const u8, pem_bytes: []const u8, note: []const u8) !u32 {
    const existing = try listVersionsSorted(alloc, io, store_dir);
    const next_v: u32 = if (existing.len > 0) existing[existing.len - 1] + 1 else 1;
    const pem_path = try std.fs.path.join(alloc, &.{ store_dir, try std.fmt.allocPrint(alloc, "v{d}.pem", .{next_v}) });
    const meta_path = try std.fs.path.join(alloc, &.{ store_dir, try std.fmt.allocPrint(alloc, "v{d}.meta", .{next_v}) });
    try fs_util.writeSecretFile(io, pem_path, pem_bytes, false);
    const fp = pemSha256Hex(pem_bytes);
    const meta = try std.fmt.allocPrint(alloc, "version={d}\nfingerprint={s}\nnote={s}\n", .{ next_v, &fp, note });
    try fs_util.writeSecretFile(io, meta_path, meta, false);
    return next_v;
}

pub fn runPatchPubkey(
    alloc: std.mem.Allocator,
    io: std.Io,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    if (args.len < 2) {
        try stderr.writeAll("usage: ra8_ci_tools rot-patch-pubkey <ra8_rot.c> <pubkey-c-header>\n");
        try stderr.flush();
        return 2;
    }
    const rot_c_path = args[0];
    const header_path = args[1];
    const rot_txt = try fs_util.readFileAlloc(alloc, io, rot_c_path, 2 * 1024 * 1024);
    const hdr_txt = try fs_util.readFileAlloc(alloc, io, header_path, 256 * 1024);
    const updated = patchPubkeyInText(alloc, rot_txt, hdr_txt) catch |e| {
        try stderr.print("rot-patch-pubkey: {s}\n", .{@errorName(e)});
        try stderr.flush();
        return 1;
    };
    if (std.mem.eql(u8, updated, rot_txt)) {
        try stdout.print("rot-patch-pubkey: {s} already carries that key (no change)\n", .{rot_c_path});
    } else {
        try fs_util.writeFile(io, rot_c_path, updated);
        try stdout.print("rot-patch-pubkey: updated s_rot_root_pubkey in {s}\n", .{rot_c_path});
    }
    try stdout.flush();
    return 0;
}

pub fn runKeystore(
    alloc: std.mem.Allocator,
    io: std.Io,
    env: *const std.process.Environ.Map,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--selftest")) return try runSelftest(alloc, io, stdout, stderr);
    }
    var idx: usize = 0;
    var store_override: ?[]const u8 = env.get("RA8_ROT_KEYSTORE_DIR");
    while (idx < args.len and std.mem.startsWith(u8, args[idx], "--")) : (idx += 1) {
        if ((std.mem.eql(u8, args[idx], "--backend") or std.mem.eql(u8, args[idx], "--store-dir")) and idx + 1 < args.len) {
            idx += 1;
            if (std.mem.eql(u8, args[idx - 1], "--store-dir")) store_override = args[idx];
        }
    }
    if (idx >= args.len) {
        try stderr.writeAll("usage: ra8_ci_tools rot-keystore [--backend local] <store|get|history|status|--selftest>\n");
        try stderr.flush();
        return 2;
    }
    const sub = args[idx];
    const rest = args[idx + 1 ..];
    const store_dir = try defaultStoreDir(alloc, store_override, env.get("HOME"));

    if (std.mem.eql(u8, sub, "store")) {
        var key_path: ?[]const u8 = null;
        var note: []const u8 = "manual store";
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--key") and i + 1 < rest.len) {
                i += 1;
                key_path = rest[i];
            } else if (std.mem.eql(u8, rest[i], "--note") and i + 1 < rest.len) {
                i += 1;
                note = rest[i];
            }
        }
        const kp = key_path orelse try std.fs.path.join(alloc, &.{ env.get("HOME") orelse "/tmp", "ra8d2-rot-signing-key.pem" });
        const pem = try fs_util.readFileAlloc(alloc, io, kp, 64 * 1024);
        const v = try storeKeyLocal(alloc, io, store_dir, pem, note);
        try stdout.print("stored version {d} in local({s})\n", .{ v, store_dir });
        try stdout.flush();
        return 0;
    } else if (std.mem.eql(u8, sub, "history")) {
        const vers = try listVersionsSorted(alloc, io, store_dir);
        if (vers.len == 0) {
            try stdout.writeAll("(no keys stored)\n");
        } else {
            for (vers) |v| {
                const mp = try std.fs.path.join(alloc, &.{ store_dir, try std.fmt.allocPrint(alloc, "v{d}.meta", .{v}) });
                const meta = fs_util.readFileAlloc(alloc, io, mp, 4096) catch "";
                var fp: []const u8 = "-";
                var note: []const u8 = "-";
                var lines = std.mem.splitScalar(u8, meta, '\n');
                while (lines.next()) |line| {
                    if (std.mem.startsWith(u8, line, "fingerprint=")) fp = line["fingerprint=".len..];
                    if (std.mem.startsWith(u8, line, "note=")) note = line["note=".len..];
                }
                try stdout.print("v{d}  {s}  {s}\n", .{ v, fp, note });
            }
        }
        try stdout.flush();
        return 0;
    } else if (std.mem.eql(u8, sub, "get")) {
        var want_v: ?u32 = null;
        var out_path: ?[]const u8 = null;
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--version") and i + 1 < rest.len) {
                i += 1;
                want_v = try std.fmt.parseInt(u32, rest[i], 10);
            } else if (std.mem.eql(u8, rest[i], "--out") and i + 1 < rest.len) {
                i += 1;
                out_path = rest[i];
            }
        }
        const vers = try listVersionsSorted(alloc, io, store_dir);
        if (vers.len == 0) return 1;
        const target_v = want_v orelse vers[vers.len - 1];
        const pem_path = try std.fs.path.join(alloc, &.{ store_dir, try std.fmt.allocPrint(alloc, "v{d}.pem", .{target_v}) });
        const pem = try fs_util.readFileAlloc(alloc, io, pem_path, 64 * 1024);
        if (out_path) |op| {
            try fs_util.writeSecretFile(io, op, pem, true);
            try stdout.print("wrote version {d} to {s} (mode 0600)\n", .{ target_v, op });
        } else {
            try stdout.writeAll(pem);
        }
        try stdout.flush();
        return 0;
    } else if (std.mem.eql(u8, sub, "status")) {
        const vers = try listVersionsSorted(alloc, io, store_dir);
        try stdout.print("backend: local({s})\n", .{store_dir});
        if (vers.len > 0) {
            try stdout.print("latest:  v{d}\n", .{vers[vers.len - 1]});
        } else {
            try stdout.writeAll("latest:  (none stored)\n");
        }
        try stdout.flush();
        return 0;
    }

    try stderr.print("rot-keystore: unknown subcommand '{s}'\n", .{sub});
    try stderr.flush();
    return 2;
}

pub fn runSelftest(alloc: std.mem.Allocator, io: std.Io, stdout: *std.Io.Writer, stderr: *std.Io.Writer) !u8 {
    const hdr = "/* h */\nstatic const uint8_t s_rot_root_pubkey[32] = { 0x01 };\n";
    const orig = "int a;\nstatic const uint8_t s_rot_root_pubkey[32] = { 0x00 };\nint b;\n";
    const patched = try patchPubkeyInText(alloc, orig, hdr);
    if (std.mem.indexOf(u8, patched, "0x01") == null or std.mem.indexOf(u8, patched, "int b;") == null) {
        try stderr.writeAll("FAIL rot-keystore selftest: pubkey patch mismatch\n");
        try stderr.flush();
        return 1;
    }
    const tmp_dir = "/tmp/ra8-ci-tools-keystore-selftest";
    _ = std.Io.Dir.cwd().deleteTree(io, tmp_dir) catch {};
    defer _ = std.Io.Dir.cwd().deleteTree(io, tmp_dir) catch {};
    const v1 = try storeKeyLocal(alloc, io, tmp_dir, "-----BEGIN EC PRIVATE KEY-----\nTEST\n", "init");
    if (v1 != 1) return 1;
    try stdout.writeAll("ra8_ci_tools rot-keystore --selftest: PASS (patch-pubkey, local store)\n");
    try stdout.flush();
    return 0;
}
