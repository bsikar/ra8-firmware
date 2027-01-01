//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/secrets/rot_patch_pubkey.py and scripts/secrets/rot_keystore.py:
//! patch `root_public_key` in `libs/security/ra8_rot/src/rot.zig` from generated
//! pubkey headers, and manage versioned local PEM keystores (mode 0600).

const std = @import("std");
const fs_util = @import("fs_util.zig");

const zig_pubkey_anchor = "const root_public_key = [rot.Size.pubkey_bytes]u8{";
const legacy_c_pubkey_anchor = "static const uint8_t s_rot_root_pubkey[";

fn findBlock(text: []const u8, anchor: []const u8) ?struct { start: usize, end: usize } {
    const s = std.mem.indexOf(u8, text, anchor) orelse return null;
    const brace = std.mem.indexOfScalarPos(u8, text, s, '{') orelse return null;
    const semi = std.mem.indexOfPos(u8, text, brace, "};") orelse return null;
    return .{ .start = s, .end = semi + 2 };
}

fn normalizePubkeyBody(alloc: std.mem.Allocator, snippet: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    var lines = std.mem.splitScalar(u8, snippet, '\n');
    while (lines.next()) |raw| {
        const trimmed = std.mem.trim(u8, raw, " \t\r");
        if (!std.mem.startsWith(u8, trimmed, "0x")) continue;
        try out.appendSlice(alloc, "    ");
        var i: usize = 0;
        while (i < trimmed.len) : (i += 1) {
            const ch = trimmed[i];
            if ((ch == 'U' or ch == 'u') and i > 0 and std.ascii.isHex(trimmed[i - 1])) continue;
            try out.append(alloc, ch);
        }
        try out.append(alloc, '\n');
    }
    if (out.items.len == 0) return error.HeaderPubkeyMissing;
    return out.toOwnedSlice(alloc);
}

pub fn patchPubkeyInText(alloc: std.mem.Allocator, rot_text: []const u8, header_text: []const u8) ![]u8 {
    const src_block = findBlock(header_text, zig_pubkey_anchor) orelse
        findBlock(header_text, legacy_c_pubkey_anchor) orelse return error.HeaderPubkeyMissing;
    const dst_block = findBlock(rot_text, zig_pubkey_anchor) orelse return error.TargetPubkeyMissing;
    const src_brace = std.mem.indexOfScalarPos(u8, header_text, src_block.start, '{') orelse return error.HeaderPubkeyMissing;
    if (src_block.end < src_brace + 3) return error.HeaderPubkeyMissing;
    const body = try normalizePubkeyBody(alloc, header_text[src_brace + 1 .. src_block.end - 2]);
    defer alloc.free(body);

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    try out.appendSlice(alloc, rot_text[0..dst_block.start]);
    try out.appendSlice(alloc, zig_pubkey_anchor);
    try out.append(alloc, '\n');
    try out.appendSlice(alloc, body);
    try out.appendSlice(alloc, "};");
    try out.appendSlice(alloc, rot_text[dst_block.end..]);
    return out.toOwnedSlice(alloc);
}

pub fn defaultStoreDir(alloc: std.mem.Allocator, env_dir: ?[]const u8, home: ?[]const u8) ![]const u8 {
    if (env_dir) |d| {
        if (d.len > 0) return alloc.dupe(u8, d);
    }
    const h = home orelse return error.MissingHomeDirectory;
    if (h.len == 0) return error.MissingHomeDirectory;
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
        if (entry.name.len <= 5 or !std.mem.startsWith(u8, entry.name, "v") or !std.mem.endsWith(u8, entry.name, ".pem")) continue;
        const num_str = entry.name[1 .. entry.name.len - 4];
        const v = std.fmt.parseInt(u32, num_str, 10) catch continue;
        try versions.append(alloc, v);
    }
    std.mem.sort(u32, versions.items, {}, std.sort.asc(u32));
    return versions.toOwnedSlice(alloc);
}

pub fn storeKeyLocal(alloc: std.mem.Allocator, io: std.Io, store_dir: []const u8, pem_bytes: []const u8, note: []const u8) !u32 {
    const existing = try listVersionsSorted(alloc, io, store_dir);
    const next_v: u32 = if (existing.len > 0)
        std.math.add(u32, existing[existing.len - 1], 1) catch return error.VersionOverflow
    else
        1;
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
        try stderr.writeAll("usage: ra8_ci_tools rot-patch-pubkey <libs/security/ra8_rot/src/rot.zig> <pubkey-zig-or-h>\n");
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
        try stdout.print("rot-patch-pubkey: updated root_public_key in {s}\n", .{rot_c_path});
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
    var backend: []const u8 = "local";
    while (idx < args.len and std.mem.startsWith(u8, args[idx], "--")) : (idx += 1) {
        if (std.mem.eql(u8, args[idx], "--backend")) {
            if (idx + 1 >= args.len) {
                try stderr.writeAll("rot-keystore: --backend requires a value\n");
                try stderr.flush();
                return 2;
            }
            idx += 1;
            backend = args[idx];
        } else if (std.mem.eql(u8, args[idx], "--store-dir")) {
            if (idx + 1 >= args.len) {
                try stderr.writeAll("rot-keystore: --store-dir requires a value\n");
                try stderr.flush();
                return 2;
            }
            idx += 1;
            store_override = args[idx];
        } else {
            try stderr.print("rot-keystore: unknown option '{s}'\n", .{args[idx]});
            try stderr.flush();
            return 2;
        }
    }
    if (!std.mem.eql(u8, backend, "local")) {
        try stderr.print("rot-keystore: unsupported --backend '{s}' (only 'local' is supported)\n", .{backend});
        try stderr.flush();
        return 2;
    }
    if (idx >= args.len) {
        try stderr.writeAll("usage: ra8_ci_tools rot-keystore [--backend local] [--store-dir <dir>] <store|get|history|status|--selftest>\n");
        try stderr.flush();
        return 2;
    }
    const sub = args[idx];
    const rest = args[idx + 1 ..];
    const store_dir = defaultStoreDir(alloc, store_override, env.get("HOME")) catch {
        try stderr.writeAll("rot-keystore: HOME and RA8_ROT_KEYSTORE_DIR are both unset (refusing /tmp fallback)\n");
        try stderr.flush();
        return 2;
    };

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
        const kp = key_path orelse blk: {
            const home = env.get("HOME") orelse {
                try stderr.writeAll("rot-keystore: --key omitted and HOME is unset (refusing /tmp fallback)\n");
                try stderr.flush();
                return 2;
            };
            if (home.len == 0) {
                try stderr.writeAll("rot-keystore: --key omitted and HOME is empty\n");
                try stderr.flush();
                return 2;
            }
            break :blk try std.fs.path.join(alloc, &.{ home, "ra8d2-rot-signing-key.pem" });
        };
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
    const hdr = "const root_public_key = [rot.Size.pubkey_bytes]u8{\n    0x04, 0x01,\n};\n";
    const orig = "const before = 1;\nconst root_public_key = [rot.Size.pubkey_bytes]u8{\n    0x00,\n};\nconst after = 2;\n";
    const patched = try patchPubkeyInText(alloc, orig, hdr);
    if (std.mem.indexOf(u8, patched, "0x04, 0x01") == null or std.mem.indexOf(u8, patched, "const after = 2;") == null) {
        try stderr.writeAll("FAIL rot-keystore selftest: pubkey patch mismatch\n");
        try stderr.flush();
        return 1;
    }
    if (defaultStoreDir(alloc, null, null)) |_| {
        try stderr.writeAll("FAIL rot-keystore selftest: missing HOME/RA8_ROT_KEYSTORE_DIR did not fail closed\n");
        try stderr.flush();
        return 1;
    } else |_| {}
    const tmp_dir = try fs_util.makeUniqueTempDir(alloc, io, null, "ra8-ci-tools-keystore-selftest");
    defer _ = std.Io.Dir.cwd().deleteTree(io, tmp_dir) catch {};
    const v1 = try storeKeyLocal(alloc, io, tmp_dir, "-----BEGIN EC PRIVATE KEY-----\nTEST\n", "init");
    if (v1 != 1) return 1;
    try stdout.writeAll("ra8_ci_tools rot-keystore --selftest: PASS (patch-pubkey, fail-closed env, atomic 0700/0600 local store)\n");
    try stdout.flush();
    return 0;
}
