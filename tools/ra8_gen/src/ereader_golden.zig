//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Golden-image regression gate for the e-reader chrome (`RA8FW-1579`).
//! Port of `scripts/gen/ereader_golden.py`.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const png_zip = @import("png_zip.zig");

const Screen = struct {
    name: []const u8,
    extra: []const []const u8,
};

const screens = [_]Screen{
    .{ .name = "library", .extra = &.{} },
    .{ .name = "reading", .extra = &.{ "--touch", "250,250" } },
    .{ .name = "keyboard", .extra = &.{ "--touch", "200,100" } },
    .{ .name = "battery_low", .extra = &.{ "--click", "--battery", "8" } },
};

pub fn validatePpm(data: []const u8) ![]const u8 {
    if (data.len < 2 or data[0] != 'P' or data[1] != '6') return error.InvalidPpm;
    var idx: usize = 2;
    var tokens: [3]usize = undefined;
    var ti: usize = 0;
    while (ti < 3) : (ti += 1) {
        while (idx < data.len and (data[idx] == ' ' or data[idx] == '\t' or data[idx] == '\n' or data[idx] == '\r')) : (idx += 1) {}
        const start = idx;
        while (idx < data.len and !(data[idx] == ' ' or data[idx] == '\t' or data[idx] == '\n' or data[idx] == '\r')) : (idx += 1) {}
        if (idx == start) return error.InvalidPpm;
        tokens[ti] = std.fmt.parseInt(usize, data[start..idx], 10) catch return error.InvalidPpm;
    }
    if (idx >= data.len) return error.InvalidPpm;
    idx += 1;
    const expected = tokens[0] * tokens[1] * 3;
    if (data.len - idx != expected) return error.InvalidPpm;
    return data;
}

fn renderPanel(alloc: std.mem.Allocator, io: std.Io, emulator: []const u8, elf: []const u8, extra: []const []const u8) ![]u8 {
    var seed: [8]u8 = undefined;
    io.random(&seed);
    const tmpdir = try std.fmt.allocPrint(alloc, "/tmp/ra8_golden_{x}", .{std.mem.readInt(u64, &seed, .little)});
    try std.Io.Dir.cwd().createDirPath(io, tmpdir);
    defer std.Io.Dir.cwd().deleteTree(io, tmpdir) catch {};

    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(alloc, &.{ emulator, elf, "--ms", "2000" });
    try argv.appendSlice(alloc, extra);
    try argv.appendSlice(alloc, &.{ "--frames-out", tmpdir });

    const res = try fs_util.runCmd(alloc, io, argv.items, null);
    if (res.term != .exited or res.term.exited != 0) return error.EmulatorFailed;

    var dir = try std.Io.Dir.cwd().openDir(io, tmpdir, .{ .iterate = true });
    defer dir.close(io);
    var frames: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind == .file and std.mem.startsWith(u8, entry.name, "frame_") and std.mem.endsWith(u8, entry.name, ".ppm")) {
            try frames.append(alloc, try alloc.dupe(u8, entry.name));
        }
    }
    if (frames.items.len == 0) return error.NoFramesProduced;
    std.mem.sort([]const u8, frames.items, {}, fs_util.strLess);
    const last_path = try fs_util.joinRel(alloc, tmpdir, frames.items[frames.items.len - 1]);
    const raw = try fs_util.readFileAlloc(alloc, io, last_path, 32 * 1024 * 1024);
    _ = try validatePpm(raw);
    return raw;
}

pub fn run(alloc: std.mem.Allocator, io: std.Io, args: []const []const u8, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();

    if (args.len < 1) {
        try err_out.print("usage: ra8_gen ereader-golden <check|update> --elf E --emulator B --golden-dir D [--out-dir O]\n", .{});
        return 2;
    }
    const mode = args[0];
    const is_update = std.mem.eql(u8, mode, "update");
    const is_check = std.mem.eql(u8, mode, "check");
    if (!is_update and !is_check) {
        try err_out.print("ereader-golden: mode must be 'check' or 'update'\n", .{});
        return 2;
    }

    var elf: ?[]const u8 = null;
    var emulator: ?[]const u8 = null;
    var golden_dir: ?[]const u8 = null;
    var out_dir: ?[]const u8 = null;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--elf") and i + 1 < args.len) {
            i += 1;
            elf = args[i];
        } else if (std.mem.eql(u8, args[i], "--emulator") and i + 1 < args.len) {
            i += 1;
            emulator = args[i];
        } else if (std.mem.eql(u8, args[i], "--golden-dir") and i + 1 < args.len) {
            i += 1;
            golden_dir = args[i];
        } else if (std.mem.eql(u8, args[i], "--out-dir") and i + 1 < args.len) {
            i += 1;
            out_dir = args[i];
        } else {
            try err_out.print("ereader-golden: unknown arg '{s}'\n", .{args[i]});
            return 2;
        }
    }

    const elf_p = elf orelse return 2;
    const emu_p = emulator orelse return 2;
    const gdir = golden_dir orelse return 2;
    if (!fs_util.fileExists(io, elf_p)) {
        try err_out.print("error: elf not found: {s}\n", .{elf_p});
        return 2;
    }
    if (!fs_util.fileExists(io, emu_p)) {
        try err_out.print("error: ra8_emulator not found: {s}\n", .{emu_p});
        return 2;
    }

    if (is_update) {
        try std.Io.Dir.cwd().createDirPath(io, gdir);
        for (screens) |scr| {
            const panel = try renderPanel(a, io, emu_p, elf_p, scr.extra);
            const gz = try png_zip.compressFlate(a, panel, .gzip);
            const gp = try std.fmt.allocPrint(a, "{s}/{s}.ppm.gz", .{ gdir, scr.name });
            try fs_util.writeFile(io, gp, gz);
            try out.print("  updated {s}.ppm.gz ({d} bytes -> {d} gz)\n", .{ scr.name, panel.len, gz.len });
        }
        return 0;
    }

    var failures: usize = 0;
    for (screens) |scr| {
        const gp = try std.fmt.allocPrint(a, "{s}/{s}.ppm.gz", .{ gdir, scr.name });
        if (!fs_util.fileExists(io, gp)) {
            try out.print("  [FAIL] {s}: golden missing ({s}); run 'update'\n", .{ scr.name, gp });
            failures += 1;
            continue;
        }
        const actual = try renderPanel(a, io, emu_p, elf_p, scr.extra);
        const gz_bytes = try fs_util.readFileAlloc(a, io, gp, 32 * 1024 * 1024);
        const expected = try png_zip.decompressFlate(a, gz_bytes, .gzip);
        if (std.mem.eql(u8, actual, expected)) {
            try out.print("  [PASS] {s}: chrome matches golden\n", .{scr.name});
            continue;
        }
        failures += 1;
        const msg = if (actual.len != expected.len) "size differs" else "pixels differ";
        try out.print("  [FAIL] {s}: {s} (actual {d} vs golden {d})\n", .{ scr.name, msg, actual.len, expected.len });
        if (out_dir) |od| {
            try std.Io.Dir.cwd().createDirPath(io, od);
            const dump_p = try std.fmt.allocPrint(a, "{s}/{s}.actual.ppm", .{ od, scr.name });
            try fs_util.writeFile(io, dump_p, actual);
            try out.print("         wrote {s} for inspection\n", .{dump_p});
        }
    }
    if (failures != 0) {
        try out.print("[FAIL] ereader chrome golden: {d} screen(s) drifted.\n", .{failures});
        return 1;
    }
    try out.print("[PASS] ereader chrome golden: all screens match.\n", .{});
    return 0;
}
