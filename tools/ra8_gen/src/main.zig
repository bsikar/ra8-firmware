//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const root = @import("root.zig");

fn printUsage(w: *std.Io.Writer) !void {
    try w.writeAll(
        \\Usage: ra8_gen <subcommand> [args...]
        \\
        \\Subcommands:
        \\  sbom [--check | --print | --commits | --selftest]
        \\  driver-status [--check] [--selftest]
        \\  bluenoise-mask [--check]
        \\  pinouts [--check] [--selftest]
        \\  chapter-map [--check] [--output PATH]
        \\  ereader-golden <check|update> --elf E --emulator B --golden-dir D [--out-dir O]
        \\  comic-fixture [OUT_ZIG]
        \\  comic-large-fixture [OUT_ZIG]
        \\  manga-fixture [OUT_PNG]
        \\  unarch-xz-fixture
        \\  widget-icons [--check]
        \\  rabook-gray8
        \\  rabook-parity [SRC_DIR OUT_DIR [EXAMPLE_ZIG] | --realbook SRC OUT_DIR | --downscale OUT_ZIG | --color OUT_ZIG]
        \\  atlas-verify
        \\  crash-decode <dump.bin> [--elf <fw.elf>] [--json] | --selftest
        \\
    );
}

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const gpa = init.gpa;
    const sentinel_argv = try init.minimal.args.toSlice(init.arena.allocator());
    const argv = try init.arena.allocator().alloc([]const u8, sentinel_argv.len);
    for (argv, sentinel_argv) |*dst, src| dst.* = src;

    var stdout_buf: [4096]u8 = undefined;
    var stdout_w = std.Io.File.stdout().writer(io, &stdout_buf);
    var stderr_w = std.Io.File.stderr().writer(io, &.{});
    const out = &stdout_w.interface;
    const err_out = &stderr_w.interface;
    defer stdout_w.interface.flush() catch {};

    if (argv.len < 2 or std.mem.eql(u8, argv[1], "--help") or std.mem.eql(u8, argv[1], "-h")) {
        try printUsage(out);
        return if (argv.len < 2) 2 else 0;
    }

    const sub = argv[1];
    const rest = argv[2..];
    if (std.mem.eql(u8, sub, "sbom")) return try root.sbom.run(gpa, io, rest, out, err_out);
    if (std.mem.eql(u8, sub, "driver-status")) return try root.driver_status.run(gpa, io, rest, out, err_out);
    if (std.mem.eql(u8, sub, "bluenoise-mask")) return try root.bluenoise_mask.run(gpa, io, rest, out, err_out);
    if (std.mem.eql(u8, sub, "pinouts")) return try root.pinouts.run(gpa, io, rest, out, err_out);
    if (std.mem.eql(u8, sub, "chapter-map")) return try root.chapter_map.run(gpa, io, rest, out, err_out);
    if (std.mem.eql(u8, sub, "ereader-golden")) return try root.ereader_golden.run(gpa, io, rest, out, err_out);
    if (std.mem.eql(u8, sub, "comic-fixture")) return try root.comic_fixture.run(gpa, io, rest, out, err_out);
    if (std.mem.eql(u8, sub, "comic-large-fixture")) return try root.comic_large_fixture.run(gpa, io, rest, out, err_out);
    if (std.mem.eql(u8, sub, "manga-fixture")) return try root.manga_fixture.run(gpa, io, rest, out, err_out);
    if (std.mem.eql(u8, sub, "unarch-xz-fixture")) return try root.unarch_xz_fixture.run(gpa, io, rest, out, err_out);
    if (std.mem.eql(u8, sub, "widget-icons")) return try root.widget_icons.run(gpa, io, rest, out, err_out);
    if (std.mem.eql(u8, sub, "rabook-gray8")) return try root.rabook_gray8.run(gpa, io, rest, out, err_out);
    if (std.mem.eql(u8, sub, "rabook-parity")) return try root.rabook_parity.run(gpa, io, rest, out, err_out);
    if (std.mem.eql(u8, sub, "atlas-verify")) return try root.atlas_verify.run(gpa, io, rest, out, err_out);
    if (std.mem.eql(u8, sub, "crash-decode")) return try root.crash_decode.run(gpa, io, rest, out, err_out);

    try err_out.print("ra8_gen: unknown subcommand '{s}'\n", .{sub});
    try printUsage(err_out);
    return 2;
}
