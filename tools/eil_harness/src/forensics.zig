//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pass-2 deterministic forensic failure capsule exporter (RFC 0002 Rev 2 §4):
//! Emits `<artifacts>/failures/<case_id>/` capped at `<= 10 MiB`:
//! - `bundle.ra8bundle` (`ra8.snapshot.bundle` mountable in Antigravity MCP)
//! - `verdict.json` (failure_class, assertion diff, ELF SHA-256, 1-cmd reproducer)
//! - `hardware_truth.json` (SCB fault regs, DWARF backtrace, device_metrics, counters)
//! - `uart.log` & `rtt.log`
//! - `display_final.png` & `display_diff.png` (encoded in pure Zig via `ra8.render.png`)
//! - `repro.ra8trace`

const std = @import("std");
const ra8 = @import("ra8");
const manifest_loader = @import("manifest_loader.zig");
const hardware_truth = @import("hardware_truth.zig");
const reports = @import("reports.zig");

pub const max_bundle_bytes: usize = 10 * 1024 * 1024; // 10 MiB hard cap per case
pub const max_bundles_per_job: u32 = 5;

pub const CapsuleInput = struct {
    case: manifest_loader.CaseSpec,
    failure_class: []const u8,
    detail: []const u8,
    elf_bytes: []const u8,
    uart_log: []const u8,
    rtt_log: []const u8,
    truth: hardware_truth.HardwareTruthSnapshot,
    frame: ?ra8.session.display.Frame = null,
    golden_rgba: ?[]const u8 = null,
};

fn computeSha256Hex(bytes: []const u8) [64]u8 {
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(bytes, &digest, .{});
    return std.fmt.bytesToHex(digest, .lower);
}

fn computeBlake3Id16(bytes: []const u8) [16]u8 {
    var out: [16]u8 = undefined;
    std.crypto.hash.Blake3.hash(bytes, &out, .{});
    return out;
}

/// Sanitize a repo-relative case ID into a safe flat directory segment.
pub fn sanitizeCaseDir(alloc: std.mem.Allocator, case_id: []const u8) ![]u8 {
    var out = try alloc.alloc(u8, case_id.len);
    for (case_id, 0..) |c, i| {
        out[i] = if (std.ascii.isAlphanumeric(c) or c == '_' or c == '-') c else '_';
    }
    return out;
}

/// Encode an ARGB pixel frame to PNG bytes using `ra8.render.png`.
pub fn encodeFramePng(alloc: std.mem.Allocator, width: u32, height: u32, pixels: []const u32) ![]u8 {
    const rgba = try alloc.alloc(u8, pixels.len * ra8.render.png.bytes_per_pixel);
    defer alloc.free(rgba);
    try ra8.render.png.fromArgb(pixels, rgba);

    var aw: std.Io.Writer.Allocating = .init(alloc);
    errdefer aw.deinit();
    try ra8.render.png.encode(alloc, &aw.writer, width, height, rgba);
    return aw.toOwnedSlice();
}

/// Compute a visual pixel diff PNG highlighting mismatched pixels in red and
/// dimmed matching pixels in grayscale.
pub fn encodeDiffPng(
    alloc: std.mem.Allocator,
    width: u32,
    height: u32,
    actual: []const u32,
    golden: []const u32,
) ![]u8 {
    const count = @min(actual.len, golden.len);
    const diff_pixels = try alloc.alloc(u32, count);
    defer alloc.free(diff_pixels);
    for (0..count) |i| {
        if (actual[i] == golden[i]) {
            const g = ra8.session.display.grayscale(actual[i]) / 2;
            diff_pixels[i] = 0xFF00_0000 | (@as(u32, g) << 16) | (@as(u32, g) << 8) | @as(u32, g);
        } else {
            diff_pixels[i] = 0xFFFF_2020; // bright red mismatch
        }
    }
    return encodeFramePng(alloc, width, height, diff_pixels);
}

/// Export the full Pass-2 forensic failure capsule to `<artifacts_dir>/failures/<sanitized_id>/`
/// and return the path to `bundle.ra8bundle`.
pub fn exportCapsule(
    alloc: std.mem.Allocator,
    io: std.Io,
    artifacts_dir: []const u8,
    harness: *ra8.session.harness.Harness,
    input: CapsuleInput,
) ![]u8 {
    const safe_id = try sanitizeCaseDir(alloc, input.case.id);
    defer alloc.free(safe_id);

    const case_dir = try std.fs.path.join(alloc, &.{ artifacts_dir, "failures", safe_id });
    defer alloc.free(case_dir);

    // 1. Capture live state snapshot and pack `bundle.ra8bundle` via `ra8.snapshot.bundle.writer`.
    var snap_aw: std.Io.Writer.Allocating = .init(alloc);
    defer snap_aw.deinit();
    try harness.state.files.writeTo(&snap_aw.writer);
    const snap_bytes = snap_aw.written();

    const bundle_path = try std.fs.path.join(alloc, &.{ case_dir, "bundle.ra8bundle" });
    errdefer alloc.free(bundle_path);

    var bundle_aw: std.Io.Writer.Allocating = .init(alloc);
    defer bundle_aw.deinit();

    var snap_reader = std.Io.Reader.fixed(snap_bytes);
    const meta: ra8.snapshot.bundle.manifest.Metadata = .{
        .board = input.case.board,
        .elf0 = .{
            .name = std.fs.path.basename(input.case.elf_path),
            .identity = computeBlake3Id16(input.elf_bytes),
            .size = input.elf_bytes.len,
        },
    };
    var bw = try ra8.snapshot.bundle.writer.Writer.init(
        &bundle_aw.writer,
        meta,
        .{ .reader = &snap_reader, .size = snap_bytes.len },
        null,
    );
    try bw.finish();

    const bundle_bytes = bundle_aw.written();
    if (bundle_bytes.len > max_bundle_bytes) {
        return error.BundleExceedsCap;
    }
    try reports.writeFileCreatingParents(io, bundle_path, bundle_bytes);

    // 2. Write `verdict.json`.
    const elf_sha = computeSha256Hex(input.elf_bytes);
    var v_aw: std.Io.Writer.Allocating = .init(alloc);
    defer v_aw.deinit();
    const vw = &v_aw.writer;
    try vw.writeAll("{\n  \"case_id\": ");
    try reports.writeJsonString(vw, input.case.id);
    try vw.writeAll(",\n  \"app\": ");
    try reports.writeJsonString(vw, input.case.app);
    try vw.writeAll(",\n  \"board\": ");
    try reports.writeJsonString(vw, input.case.board);
    try vw.writeAll(",\n  \"device\": ");
    try reports.writeJsonString(vw, input.case.device);
    try vw.writeAll(",\n  \"failure_class\": ");
    try reports.writeJsonString(vw, input.failure_class);
    try vw.writeAll(",\n  \"detail\": ");
    try reports.writeJsonString(vw, input.detail);
    try vw.print(",\n  \"elf_sha256\": \"{s}\",\n  \"bundle_bytes\": {d},\n  \"reproducer\": ", .{
        elf_sha,
        bundle_bytes.len,
    });
    const repro_cmd = try std.fmt.allocPrint(alloc, "zig build --build-file tools/eil_harness/build.zig run -- --only {s}", .{input.case.app});
    defer alloc.free(repro_cmd);
    try reports.writeJsonString(vw, repro_cmd);
    try vw.writeAll("\n}\n");
    try reports.writeFileCreatingParents(io, try std.fs.path.join(alloc, &.{ case_dir, "verdict.json" }), v_aw.written());

    // 3. Write `hardware_truth.json`.
    const ht_json = try hardware_truth.formatJson(alloc, input.truth);
    defer alloc.free(ht_json);
    try reports.writeFileCreatingParents(io, try std.fs.path.join(alloc, &.{ case_dir, "hardware_truth.json" }), ht_json);

    // 4. Write `uart.log`, `rtt.log`, and `repro.ra8trace`.
    try reports.writeFileCreatingParents(io, try std.fs.path.join(alloc, &.{ case_dir, "uart.log" }), input.uart_log);
    try reports.writeFileCreatingParents(io, try std.fs.path.join(alloc, &.{ case_dir, "rtt.log" }), input.rtt_log);

    const trace_txt = try std.fmt.allocPrint(
        alloc,
        "# ra8_eil deterministic reproducer trace\ncase={s}\ndevice={s}\nelf={s}\nretired_instructions={d}\nvirtual_ns={d}\npc=0x{x:0>8}\ncfsr=0x{x:0>8}\n",
        .{
            input.case.id,
            input.case.device,
            input.case.elf_path,
            input.truth.metrics.retired_instructions,
            input.truth.metrics.virtual_ns,
            input.truth.crash.pc,
            input.truth.crash.cfsr,
        },
    );
    defer alloc.free(trace_txt);
    try reports.writeFileCreatingParents(io, try std.fs.path.join(alloc, &.{ case_dir, "repro.ra8trace" }), trace_txt);

    // 5. Optional `display_final.png` & `display_diff.png` (Frame.pixels is 1-byte grayscale).
    if (input.frame) |fr| {
        const px_count = @as(usize, fr.width) * @as(usize, fr.height);
        if (fr.width > 0 and fr.height > 0 and fr.pixels.len == px_count) {
            const rgba = try alloc.alloc(u8, px_count * ra8.render.png.bytes_per_pixel);
            defer alloc.free(rgba);
            for (fr.pixels, 0..) |g, idx| {
                const at = idx * 4;
                rgba[at] = g;
                rgba[at + 1] = g;
                rgba[at + 2] = g;
                rgba[at + 3] = 0xFF;
            }
            var png_aw: std.Io.Writer.Allocating = .init(alloc);
            defer png_aw.deinit();
            try ra8.render.png.encode(alloc, &png_aw.writer, fr.width, fr.height, rgba);
            try reports.writeFileCreatingParents(io, try std.fs.path.join(alloc, &.{ case_dir, "display_final.png" }), png_aw.written());

            if (input.golden_rgba) |gold| {
                if (gold.len == px_count) {
                    const diff_rgba = try alloc.alloc(u8, px_count * ra8.render.png.bytes_per_pixel);
                    defer alloc.free(diff_rgba);
                    for (fr.pixels, gold, 0..) |a, b, idx| {
                        const at = idx * 4;
                        if (a == b) {
                            const dim = a / 2;
                            diff_rgba[at] = dim;
                            diff_rgba[at + 1] = dim;
                            diff_rgba[at + 2] = dim;
                            diff_rgba[at + 3] = 0xFF;
                        } else {
                            diff_rgba[at] = 0xFF;
                            diff_rgba[at + 1] = 0x20;
                            diff_rgba[at + 2] = 0x20;
                            diff_rgba[at + 3] = 0xFF;
                        }
                    }
                    var diff_aw: std.Io.Writer.Allocating = .init(alloc);
                    defer diff_aw.deinit();
                    try ra8.render.png.encode(alloc, &diff_aw.writer, fr.width, fr.height, diff_rgba);
                    try reports.writeFileCreatingParents(io, try std.fs.path.join(alloc, &.{ case_dir, "display_diff.png" }), diff_aw.written());
                }
            }
        }
    }

    return bundle_path;
}
