//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const dfu = @import("root.zig");

const secret_mode: u32 = 0o600;
const public_mode: u32 = 0o644;

fn readArgFile(io: std.Io, cwd: std.Io.Dir, alloc: std.mem.Allocator, path: []const u8) ![]u8 {
    return cwd.readFileAlloc(io, path, alloc, .limited(32 * 1024 * 1024));
}

fn fileExists(io: std.Io, cwd: std.Io.Dir, path: []const u8) bool {
    const f = cwd.openFile(io, path, .{}) catch return false;
    f.close(io);
    return true;
}

fn isSymlink(io: std.Io, cwd: std.Io.Dir, path: []const u8) bool {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    _ = cwd.readLink(io, path, &buf) catch return false;
    return true;
}

fn writeFileMode(
    io: std.Io,
    cwd: std.Io.Dir,
    path: []const u8,
    data: []const u8,
    mode: u32,
    force: bool,
) !void {
    if (isSymlink(io, cwd, path)) return error.SymlinkRefused;
    if (!force and fileExists(io, cwd, path)) return error.FileAlreadyExists;
    if (std.fs.path.dirname(path)) |parent| {
        if (parent.len > 0) try cwd.createDirPath(io, parent);
    }
    const f = try cwd.createFile(io, path, .{
        .truncate = true,
        .exclusive = !force,
        .permissions = .fromMode(mode),
    });
    defer f.close(io);
    try f.writeStreamingAll(io, data);
    f.setPermissions(io, .fromMode(mode)) catch {};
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

fn runKeygen(
    alloc: std.mem.Allocator,
    io: std.Io,
    cwd: std.Io.Dir,
    argv: []const []const u8,
    out_w: *std.Io.Writer,
    err_w: *std.Io.Writer,
) !u8 {
    const key_path = (try requireFlag(argv, "--key", err_w)) orelse return 2;
    const pub_zig_opt = findFlag(argv, "--pubkey-zig");
    const pub_c_opt = findFlag(argv, "--pubkey-c");
    const pub_pem_opt = findFlag(argv, "--pubkey-pem");
    const pub_bin_opt = findFlag(argv, "--pubkey-bin");
    const force = hasFlag(argv, "--force");

    if (isSymlink(io, cwd, key_path)) {
        try err_w.print("keygen: refusing to write private key through symlink: {s}\n", .{key_path});
        try err_w.flush();
        return 1;
    }
    if (!force and fileExists(io, cwd, key_path)) {
        try err_w.print("keygen: refusing to overwrite existing key: {s} (pass --force)\n", .{key_path});
        try err_w.flush();
        return 1;
    }

    var kp = try dfu.pem.generateKeypair(io);
    defer std.crypto.secureZero(u8, &kp.scalar);
    const secret_pem = try dfu.pem.encodeSec1Pem(alloc, &kp.scalar);
    defer std.crypto.secureZero(u8, secret_pem);

    writeFileMode(io, cwd, key_path, secret_pem, secret_mode, force) catch |e| {
        try err_w.print("keygen: failed writing private key {s}: {s}\n", .{ key_path, @errorName(e) });
        try err_w.flush();
        return 1;
    };
    try out_w.print("wrote private key: {s}\n", .{key_path});

    var emitted_any = false;
    if (pub_zig_opt) |p| {
        const zig_txt = try dfu.pem.formatPubkeyZigSnippet(alloc, &kp.pubkey65);
        try writeFileMode(io, cwd, p, zig_txt, public_mode, true);
        try out_w.print("wrote public-key Zig snippet: {s}\n", .{p});
        emitted_any = true;
    }
    if (pub_c_opt) |p| {
        const c_txt = try dfu.pem.formatPubkeyCHeader(alloc, &kp.pubkey65);
        try writeFileMode(io, cwd, p, c_txt, public_mode, true);
        try out_w.print("wrote public-key C header: {s}\n", .{p});
        emitted_any = true;
    }
    if (pub_pem_opt) |p| {
        const pem_txt = try dfu.pem.encodeSpkiPem(alloc, &kp.pubkey65);
        try writeFileMode(io, cwd, p, pem_txt, public_mode, true);
        try out_w.print("wrote public-key PEM: {s}\n", .{p});
        emitted_any = true;
    }
    if (pub_bin_opt) |p| {
        try writeFileMode(io, cwd, p, &kp.pubkey65, public_mode, true);
        try out_w.print("wrote public-key BIN: {s}\n", .{p});
        emitted_any = true;
    }
    if (!emitted_any) {
        const zig_txt = try dfu.pem.formatPubkeyZigSnippet(alloc, &kp.pubkey65);
        try out_w.writeAll(zig_txt);
    }
    return 0;
}

fn runRotSign(
    alloc: std.mem.Allocator,
    io: std.Io,
    cwd: std.Io.Dir,
    argv: []const []const u8,
    out_w: *std.Io.Writer,
    err_w: *std.Io.Writer,
) !u8 {
    const key_path = (try requireFlag(argv, "--key", err_w)) orelse return 2;
    const img_path = (try requireFlag(argv, "--image", err_w)) orelse return 2;
    const out_path = (try requireFlag(argv, "--out", err_w)) orelse return 2;
    const img_ver = if (findFlag(argv, "--img-version")) |s|
        std.fmt.parseInt(u32, s, 0) catch {
            try err_w.print("rot-sign: invalid --img-version '{s}'\n", .{s});
            try err_w.flush();
            return 2;
        }
    else
        1;
    const key_raw = readArgFile(io, cwd, alloc, key_path) catch |e| {
        try err_w.print("rot-sign: failed reading --key {s}: {s}\n", .{ key_path, @errorName(e) });
        try err_w.flush();
        return 1;
    };
    defer std.crypto.secureZero(u8, key_raw);
    var scalar = dfu.pem.decodePrivScalar32(alloc, key_raw) catch |e| {
        try err_w.print("rot-sign: invalid private key {s}: {s}\n", .{ key_path, @errorName(e) });
        try err_w.flush();
        return 1;
    };
    defer std.crypto.secureZero(u8, &scalar);
    const body = readArgFile(io, cwd, alloc, img_path) catch |e| {
        try err_w.print("rot-sign: failed reading --image {s}: {s}\n", .{ img_path, @errorName(e) });
        try err_w.flush();
        return 1;
    };
    const signed = dfu.rot_sign.buildSignedImage(alloc, scalar, body, img_ver, io) catch |e| {
        try err_w.print("rot-sign: signing failed: {s}\n", .{@errorName(e)});
        try err_w.flush();
        return 1;
    };
    try writeFileMode(io, cwd, out_path, signed, public_mode, true);
    try out_w.print("rot-sign: wrote {d} bytes -> {s}\n", .{ signed.len, out_path });
    return 0;
}

fn runRotVerify(
    alloc: std.mem.Allocator,
    io: std.Io,
    cwd: std.Io.Dir,
    argv: []const []const u8,
    out_w: *std.Io.Writer,
    err_w: *std.Io.Writer,
) !u8 {
    const img_path = (try requireFlag(argv, "--image", err_w)) orelse return 2;
    const pub_path = findFlag(argv, "--pubkey");
    const key_path = findFlag(argv, "--key");
    if ((pub_path == null and key_path == null) or (pub_path != null and key_path != null)) {
        try err_w.writeAll("rot-verify: supply exactly one of --pubkey or --key\n");
        try err_w.flush();
        return 2;
    }
    const min_ver: ?u32 = if (findFlag(argv, "--min-version")) |s|
        std.fmt.parseInt(u32, s, 0) catch {
            try err_w.print("rot-verify: invalid --min-version '{s}'\n", .{s});
            try err_w.flush();
            return 2;
        }
    else
        null;

    const pubkey65: [65]u8 = if (pub_path) |pp| blk: {
        const raw = readArgFile(io, cwd, alloc, pp) catch |e| {
            try err_w.print("rot-verify: failed reading --pubkey {s}: {s}\n", .{ pp, @errorName(e) });
            try err_w.flush();
            return 1;
        };
        break :blk dfu.pem.decodePubkey65(alloc, raw) catch |e| {
            try err_w.print("rot-verify: invalid public key {s}: {s}\n", .{ pp, @errorName(e) });
            try err_w.flush();
            return 1;
        };
    } else blk: {
        const kp = key_path.?;
        const raw = readArgFile(io, cwd, alloc, kp) catch |e| {
            try err_w.print("rot-verify: failed reading --key {s}: {s}\n", .{ kp, @errorName(e) });
            try err_w.flush();
            return 1;
        };
        defer std.crypto.secureZero(u8, raw);
        var scalar = dfu.pem.decodePrivScalar32(alloc, raw) catch |e| {
            try err_w.print("rot-verify: invalid private key {s}: {s}\n", .{ kp, @errorName(e) });
            try err_w.flush();
            return 1;
        };
        defer std.crypto.secureZero(u8, &scalar);
        break :blk dfu.pem.derivePubkey65(scalar) catch |e| {
            try err_w.print("rot-verify: failed deriving public key: {s}\n", .{@errorName(e)});
            try err_w.flush();
            return 1;
        };
    };

    const signed = readArgFile(io, cwd, alloc, img_path) catch |e| {
        try err_w.print("rot-verify: failed reading --image {s}: {s}\n", .{ img_path, @errorName(e) });
        try err_w.flush();
        return 1;
    };
    const info = dfu.rot_sign.verifySignedImage(pubkey65, signed) catch |e| {
        try err_w.print("rot-verify: FAIL ({s})\n", .{@errorName(e)});
        try err_w.flush();
        return 1;
    };
    if (min_ver) |mv| {
        if (info.img_version < mv) {
            try err_w.print("rot-verify: FAIL (img_version {d} < min-version {d})\n", .{ info.img_version, mv });
            try err_w.flush();
            return 1;
        }
    }
    const digest_hex = std.fmt.bytesToHex(&info.digest, .lower);
    try out_w.print(
        "rot-verify: OK (body_len={d} img_version={d} sha256={s})\n",
        .{ info.body_len, info.img_version, &digest_hex },
    );
    return 0;
}

fn runEncrypt(
    alloc: std.mem.Allocator,
    io: std.Io,
    cwd: std.Io.Dir,
    argv: []const []const u8,
    out_w: *std.Io.Writer,
    err_w: *std.Io.Writer,
) !u8 {
    const in_path = (try requireFlag(argv, "--in", err_w)) orelse return 2;
    const out_path = (try requireFlag(argv, "--out", err_w)) orelse return 2;
    const pub_path = (try requireFlag(argv, "--pubkey", err_w)) orelse return 2;
    const signed = hasFlag(argv, "--signed");
    const seed_opt: ?[]u8 = if (findFlag(argv, "--enc-seed")) |sh| blk: {
        const trimmed = std.mem.trim(u8, sh, " \t\r\n");
        if (trimmed.len == 0) break :blk null;
        break :blk dfu.dfu_encrypt.parseSeedHex(alloc, trimmed) catch |e| {
            try err_w.print("encrypt: invalid --enc-seed: {s}\n", .{@errorName(e)});
            try err_w.flush();
            return 2;
        };
    } else null;

    const raw_in = readArgFile(io, cwd, alloc, in_path) catch |e| {
        try err_w.print("encrypt: failed reading --in {s}: {s}\n", .{ in_path, @errorName(e) });
        try err_w.flush();
        return 1;
    };
    const pub_raw = readArgFile(io, cwd, alloc, pub_path) catch |e| {
        try err_w.print("encrypt: failed reading --pubkey {s}: {s}\n", .{ pub_path, @errorName(e) });
        try err_w.flush();
        return 1;
    };
    const pubkey65 = dfu.pem.decodePubkey65(alloc, pub_raw) catch |e| {
        try err_w.print("encrypt: invalid --pubkey {s}: {s}\n", .{ pub_path, @errorName(e) });
        try err_w.flush();
        return 1;
    };

    var out_bytes: []u8 = undefined;
    var body_len: usize = 0;
    const kind = if (signed) "signed+encrypted" else "encrypted";
    if (signed) {
        out_bytes = dfu.dfu_encrypt.encryptSignedImage(alloc, raw_in, pubkey65, seed_opt, io) catch |e| {
            try err_w.print("encrypt: failed: {s}\n", .{@errorName(e)});
            try err_w.flush();
            return 1;
        };
        body_len = raw_in.len - dfu.rot_sign.trailer_bytes;
    } else {
        const res = dfu.dfu_encrypt.encryptBody(alloc, raw_in, pubkey65, seed_opt, .{}, io) catch |e| {
            try err_w.print("encrypt: failed: {s}\n", .{@errorName(e)});
            try err_w.flush();
            return 1;
        };
        out_bytes = try alloc.alloc(u8, res.ciphertext.len + dfu.dfu_encrypt.envelope_bytes);
        @memcpy(out_bytes[0..res.ciphertext.len], res.ciphertext);
        @memcpy(out_bytes[res.ciphertext.len..], &res.envelope);
        body_len = raw_in.len;
    }

    writeFileMode(io, cwd, out_path, out_bytes, public_mode, true) catch |e| {
        try err_w.print("encrypt: failed writing --out {s}: {s}\n", .{ out_path, @errorName(e) });
        try err_w.flush();
        return 1;
    };
    try out_w.print("encrypt: {s} {d} body bytes -> {s} ({d} bytes)\n", .{ kind, body_len, out_path, out_bytes.len });
    return 0;
}

fn runDecrypt(
    alloc: std.mem.Allocator,
    io: std.Io,
    cwd: std.Io.Dir,
    argv: []const []const u8,
    out_w: *std.Io.Writer,
    err_w: *std.Io.Writer,
) !u8 {
    const in_path = (try requireFlag(argv, "--in", err_w)) orelse return 2;
    const out_path = (try requireFlag(argv, "--out", err_w)) orelse return 2;
    const priv_path = findFlag(argv, "--priv-pem") orelse findFlag(argv, "--key") orelse {
        try err_w.writeAll("missing required flag: --priv-pem\n");
        try err_w.flush();
        return 2;
    };
    const signed = hasFlag(argv, "--signed");
    const rot_pub_path = findFlag(argv, "--rot-pubkey-pem") orelse findFlag(argv, "--rot-pubkey");

    const raw_in = readArgFile(io, cwd, alloc, in_path) catch |e| {
        try err_w.print("decrypt: failed reading --in {s}: {s}\n", .{ in_path, @errorName(e) });
        try err_w.flush();
        return 1;
    };
    const secret_raw = readArgFile(io, cwd, alloc, priv_path) catch |e| {
        try err_w.print("decrypt: failed reading --priv-pem {s}: {s}\n", .{ priv_path, @errorName(e) });
        try err_w.flush();
        return 1;
    };
    defer std.crypto.secureZero(u8, secret_raw);
    var priv32 = dfu.pem.decodePrivScalar32(alloc, secret_raw) catch |e| {
        try err_w.print("decrypt: invalid private key {s}: {s}\n", .{ priv_path, @errorName(e) });
        try err_w.flush();
        return 1;
    };
    defer std.crypto.secureZero(u8, &priv32);

    const rot_pub_opt: ?[65]u8 = if (rot_pub_path) |rpp| blk: {
        if (rpp.len == 0) break :blk null;
        const rraw = readArgFile(io, cwd, alloc, rpp) catch |e| {
            try err_w.print("decrypt: failed reading --rot-pubkey-pem {s}: {s}\n", .{ rpp, @errorName(e) });
            try err_w.flush();
            return 1;
        };
        break :blk dfu.pem.decodePubkey65(alloc, rraw) catch |e| {
            try err_w.print("decrypt: invalid --rot-pubkey-pem {s}: {s}\n", .{ rpp, @errorName(e) });
            try err_w.flush();
            return 1;
        };
    } else null;

    var out_bytes: []u8 = undefined;
    if (signed) {
        out_bytes = dfu.dfu_encrypt.decryptSignedImage(alloc, raw_in, priv32, rot_pub_opt) catch |e| {
            try err_w.print("decrypt: FAIL ({s})\n", .{@errorName(e)});
            try err_w.flush();
            return 1;
        };
    } else {
        if (raw_in.len <= dfu.dfu_encrypt.envelope_bytes) {
            try err_w.writeAll("decrypt: FAIL (TooShort)\n");
            try err_w.flush();
            return 1;
        }
        const body_len = raw_in.len - dfu.dfu_encrypt.envelope_bytes;
        var env: [dfu.dfu_encrypt.envelope_bytes]u8 = undefined;
        @memcpy(&env, raw_in[body_len..]);
        out_bytes = dfu.dfu_encrypt.decryptBody(alloc, raw_in[0..body_len], &env, priv32) catch |e| {
            try err_w.print("decrypt: FAIL ({s})\n", .{@errorName(e)});
            try err_w.flush();
            return 1;
        };
    }

    writeFileMode(io, cwd, out_path, out_bytes, secret_mode, true) catch |e| {
        try err_w.print("decrypt: failed writing --out {s}: {s}\n", .{ out_path, @errorName(e) });
        try err_w.flush();
        return 1;
    };
    try out_w.print("decrypt: decrypted -> {s} ({d} bytes)\n", .{ out_path, out_bytes.len });
    return 0;
}

fn runSelftest(alloc: std.mem.Allocator, io: std.Io, out_w: *std.Io.Writer, err_w: *std.Io.Writer) !u8 {
    // 1. Keygen + PEM codec + Zig/C snippet format round-trip
    var rot_kp = try dfu.pem.generateKeypair(io);
    defer std.crypto.secureZero(u8, &rot_kp.scalar);
    const sec1 = try dfu.pem.encodeSec1Pem(alloc, &rot_kp.scalar);
    defer std.crypto.secureZero(u8, sec1);
    const spki = try dfu.pem.encodeSpkiPem(alloc, &rot_kp.pubkey65);
    const dec_s = try dfu.pem.decodePrivScalar32(alloc, sec1);
    const dec_p = try dfu.pem.decodePubkey65(alloc, spki);
    if (!std.mem.eql(u8, &dec_s, &rot_kp.scalar) or !std.mem.eql(u8, &dec_p, &rot_kp.pubkey65)) {
        try err_w.writeAll("selftest FAIL: PEM round-trip mismatch\n");
        try err_w.flush();
        return 1;
    }
    const zig_snip = try dfu.pem.formatPubkeyZigSnippet(alloc, &rot_kp.pubkey65);
    const c_snip = try dfu.pem.formatPubkeyCHeader(alloc, &rot_kp.pubkey65);
    if (std.mem.indexOf(u8, zig_snip, "const root_public_key") == null or
        std.mem.indexOf(u8, c_snip, "s_rot_root_pubkey") == null)
    {
        try err_w.writeAll("selftest FAIL: pubkey snippet format mismatch\n");
        try err_w.flush();
        return 1;
    }

    // 2. ROT1 sign + verify round-trip + tampered body / forged img_version rejection
    var body: [128]u8 = undefined;
    for (&body, 0..) |*b, idx| b.* = @intCast((idx * 13 + 7) & 0xFF);
    const signed = try dfu.rot_sign.buildSignedImage(alloc, rot_kp.scalar, &body, 7, io);
    const vinfo = try dfu.rot_sign.verifySignedImage(rot_kp.pubkey65, signed);
    if (vinfo.img_version != 7 or vinfo.body_len != body.len) {
        try err_w.writeAll("selftest FAIL: ROT1 metadata mismatch\n");
        try err_w.flush();
        return 1;
    }
    const tampered_body = try alloc.dupe(u8, signed);
    tampered_body[0] ^= 0x01;
    if (dfu.rot_sign.verifySignedImage(rot_kp.pubkey65, tampered_body)) |_| {
        try err_w.writeAll("selftest FAIL: tampered body was accepted\n");
        try err_w.flush();
        return 1;
    } else |_| {}
    const forged_ver = try alloc.dupe(u8, signed);
    std.mem.writeInt(u32, forged_ver[body.len + 8 ..][0..4], 99, .little);
    if (dfu.rot_sign.verifySignedImage(rot_kp.pubkey65, forged_ver)) |_| {
        try err_w.writeAll("selftest FAIL: forged img_version was accepted\n");
        try err_w.flush();
        return 1;
    } else |_| {}

    // 3. ECIES-P256 + AES-128-CTR signed encrypt/decrypt + negative checks
    var dev_kp = try dfu.pem.generateKeypair(io);
    defer std.crypto.secureZero(u8, &dev_kp.scalar);
    var wrong_kp = try dfu.pem.generateKeypair(io);
    defer std.crypto.secureZero(u8, &wrong_kp.scalar);

    const enc_signed = try dfu.dfu_encrypt.encryptSignedImage(alloc, signed, dev_kp.pubkey65, null, io);
    const dec_signed = try dfu.dfu_encrypt.decryptSignedImage(alloc, enc_signed, dev_kp.scalar, rot_kp.pubkey65);
    if (!std.mem.eql(u8, dec_signed, signed)) {
        try err_w.writeAll("selftest FAIL: encrypted signed round-trip mismatch\n");
        try err_w.flush();
        return 1;
    }
    if (dfu.dfu_encrypt.decryptSignedImage(alloc, enc_signed, wrong_kp.scalar, rot_kp.pubkey65)) |_| {
        try err_w.writeAll("selftest FAIL: wrong device key was accepted\n");
        try err_w.flush();
        return 1;
    } else |_| {}
    const bad_mac = try alloc.dupe(u8, enc_signed);
    bad_mac[body.len + dfu.dfu_encrypt.envelope_bytes - 1] ^= 0x01;
    if (dfu.dfu_encrypt.decryptSignedImage(alloc, bad_mac, dev_kp.scalar, rot_kp.pubkey65)) |_| {
        try err_w.writeAll("selftest FAIL: tampered envelope MAC was accepted\n");
        try err_w.flush();
        return 1;
    } else |_| {}

    try out_w.print("ra8_dfu_tool: selftest OK\n", .{});
    return 0;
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
        try out.interface.print("usage: ra8_dfu_tool <keygen|rot-sign|rot-verify|encrypt|decrypt|stage-slot|sign-and-merge|selftest> ...\n", .{});
        try out.interface.flush();
        return 0;
    }

    const cmd = argv[1];
    var rc: u8 = 0;
    if (std.mem.eql(u8, cmd, "keygen")) {
        rc = try runKeygen(alloc, io, cwd, argv, &out.interface, &err.interface);
    } else if (std.mem.eql(u8, cmd, "rot-sign")) {
        rc = try runRotSign(alloc, io, cwd, argv, &out.interface, &err.interface);
    } else if (std.mem.eql(u8, cmd, "rot-verify")) {
        rc = try runRotVerify(alloc, io, cwd, argv, &out.interface, &err.interface);
    } else if (std.mem.eql(u8, cmd, "encrypt")) {
        rc = try runEncrypt(alloc, io, cwd, argv, &out.interface, &err.interface);
    } else if (std.mem.eql(u8, cmd, "decrypt")) {
        rc = try runDecrypt(alloc, io, cwd, argv, &out.interface, &err.interface);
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
            if (pub_opt == null) {
                try err.interface.writeAll("stage-slot: --enc-seed requires --encrypt-pubkey\n");
                try err.interface.flush();
                return 2;
            }
            break :blk dfu.dfu_encrypt.parseSeedHex(alloc, sh) catch |e| {
                try err.interface.print("invalid --enc-seed: {s}\n", .{@errorName(e)});
                try err.interface.flush();
                return 2;
            };
        } else null;
        const hex = try dfu.slot_stage.stageSlotHex(alloc, payload, slot, seq, signed, pub_opt, seed_opt, io);
        try writeFileMode(io, cwd, out_path, hex, public_mode, true);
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
        const key_raw = try readArgFile(io, cwd, alloc, key_path);
        defer std.crypto.secureZero(u8, key_raw);
        var scalar = try dfu.pem.decodePrivScalar32(alloc, key_raw);
        defer std.crypto.secureZero(u8, &scalar);
        const signed = try dfu.rot_sign.buildSignedImage(alloc, scalar, body, img_ver, io);
        const staged: []u8 = if (findFlag(argv, "--encrypt-pubkey")) |pkp| blk: {
            const pk_raw = try readArgFile(io, cwd, alloc, pkp);
            const pk65 = try dfu.pem.decodePubkey65(alloc, pk_raw);
            const seed_opt: ?[]u8 = if (findFlag(argv, "--enc-seed")) |sh|
                try dfu.dfu_encrypt.parseSeedHex(alloc, sh)
            else
                null;
            break :blk try dfu.dfu_encrypt.encryptSignedImage(alloc, signed, pk65, seed_opt, io);
        } else signed;
        const sec_hex = try readArgFile(io, cwd, alloc, sec_hex_p);

        var g_buf: std.ArrayList(u8) = .empty;
        try dfu.ihex.appendDataBlock(alloc, &g_buf, staged, ns_load);
        try dfu.ihex.appendEof(alloc, &g_buf);
        try writeFileMode(io, cwd, out_gen_p, try dfu.ihex.mergeHexTexts(alloc, sec_hex, g_buf.items), public_mode, true);

        const tampered = try alloc.dupe(u8, staged);
        const tamper_off: usize = if (tampered.len > 0x48) 0x48 else 0;
        tampered[tamper_off] ^= 0x01;
        var t_buf: std.ArrayList(u8) = .empty;
        try dfu.ihex.appendDataBlock(alloc, &t_buf, tampered, ns_load);
        try dfu.ihex.appendEof(alloc, &t_buf);
        try writeFileMode(io, cwd, out_tmp_p, try dfu.ihex.mergeHexTexts(alloc, sec_hex, t_buf.items), public_mode, true);
        try out.interface.print("sign-and-merge: wrote genuine + tampered merged hexes\n", .{});
    } else if (std.mem.eql(u8, cmd, "selftest")) {
        rc = try runSelftest(alloc, io, &out.interface, &err.interface);
    } else {
        try err.interface.print("unknown command: {s}\n", .{cmd});
        try err.interface.flush();
        return 2;
    }

    try out.interface.flush();
    return rc;
}
