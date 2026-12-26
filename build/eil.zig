//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig EIL (emulator-in-the-loop) entrypoint (`zig build eil`):
//! 1. Validates `<app>/verify.zon` parity (`ra8_verify check-parity`) and exports
//!    `zig-out/verify/manifest.json` (unless `-Dmanifest` is supplied).
//! 2. Builds the EIL-enabled ARM ELFs for the selected board (or `-Donly` list)
//!    into `zig-out/arm/` via the native Zig cross-build graph (unless `-Dskip-build`).
//! 3. Reuses prebuilt `tools/eil_harness/zig-out/bin/ra8_eil` (or `-Dra8-eil`)
//!    when present, else builds `tools/eil_harness` on demand, and runs `ra8_eil run`.

const std = @import("std");
const build_type = @import("build_type.zig");
const cross_image = @import("cross_image.zig");
const cross_sources = @import("cross_sources.zig");

pub const step_description =
    "Build ARM ELFs for a board and run in-process ra8_eil verification (-Dboard=ek-ra8d2|fpb-ra8e1|fpb-ra4t1|ra8p1)";

pub const Options = struct {
    board: []const u8,
    only: ?[]const u8 = null,
    skip_build: bool = false,
    ra8_eil_bin: ?[]const u8 = null,
    manifest_path: ?[]const u8 = null,
    artifacts_dir: ?[]const u8 = null,
    eil_jobs: ?[]const u8 = null,
    emu_optimize: []const u8 = "ReleaseFast",
};

fn isValidBoard(board: []const u8) bool {
    return std.mem.eql(u8, board, "ek-ra8d2") or
        std.mem.eql(u8, board, "fpb-ra8e1") or
        std.mem.eql(u8, board, "fpb-ra4t1") or
        std.mem.eql(u8, board, "ra8p1");
}

fn tokenMatchesApp(only_csv: []const u8, app: cross_sources.CrossApp) bool {
    var it = std.mem.splitScalar(u8, only_csv, ',');
    while (it.next()) |raw| {
        const tok = std.mem.trim(u8, raw, " \t");
        if (tok.len == 0) continue;
        if (std.mem.eql(u8, tok, app.name) or std.mem.eql(u8, tok, app.dir)) return true;
    }
    return false;
}

fn appVerifyMatchesBoardAndEil(b: *std.Build, app_dir: []const u8, board: []const u8) bool {
    const verify_path = b.fmt("{s}/verify.zon", .{app_dir});
    const text = std.Io.Dir.cwd().readFileAlloc(b.graph.io, verify_path, b.allocator, .limited(256 * 1024)) catch return false;
    defer b.allocator.free(text);
    if (std.mem.indexOf(u8, text, ".exclude =") != null) return false;
    if (std.mem.indexOf(u8, text, ".enabled = false") != null) return false;
    const lane_needle = b.fmt("\"{s}\"", .{board});
    return std.mem.indexOf(u8, text, lane_needle) != null;
}

fn fileExists(b: *std.Build, path: []const u8) bool {
    std.Io.Dir.cwd().access(b.graph.io, path, .{}) catch return false;
    return true;
}

pub fn add(
    b: *std.Build,
    eil_step: *std.Build.Step,
    globals: build_type.Globals,
    toolchain: cross_image.lld_toolchain.Toolchain,
    opt_override: cross_image.lld_toolchain.OptOverride,
    opts: Options,
) void {
    if (!isValidBoard(opts.board)) {
        eil_step.dependOn(&b.addFail(b.fmt(
            "ra8: unsupported -Dboard={s} (expected ek-ra8d2, fpb-ra8e1, fpb-ra4t1, or ra8p1)",
            .{opts.board},
        )).step);
        return;
    }

    const manifest_out = opts.manifest_path orelse "zig-out/verify/manifest.json";
    const artifacts_out = opts.artifacts_dir orelse b.fmt("zig-out/eil-artifacts/{s}", .{opts.board});
    const default_bin = "tools/eil_harness/zig-out/bin/ra8_eil";
    const ra8_eil_path = opts.ra8_eil_bin orelse default_bin;

    // 1. Validate verify.zon parity and export manifest.json when not pre-supplied.
    var manifest_step: ?*std.Build.Step = null;
    if (opts.manifest_path == null) {
        const build_verify = b.addSystemCommand(&.{
            b.graph.zig_exe,
            "build",
            "--build-file",
            "tools/ra8_verify/build.zig",
        });
        build_verify.setName("eil build ra8_verify");

        const check_parity = b.addSystemCommand(&.{
            "tools/ra8_verify/zig-out/bin/ra8_verify",
            "check-parity",
        });
        check_parity.setName("eil ra8_verify check-parity");
        check_parity.step.dependOn(&build_verify.step);

        const export_manifest = b.addSystemCommand(&.{
            "tools/ra8_verify/zig-out/bin/ra8_verify",
            "manifest",
            "export-json",
            "--out",
            manifest_out,
        });
        export_manifest.setName("eil ra8_verify export-json");
        export_manifest.step.dependOn(&check_parity.step);
        manifest_step = &export_manifest.step;
    }

    // 2. Execute ra8_eil run against the exported manifest and built ELFs.
    const run_eil = b.addSystemCommand(&.{
        ra8_eil_path,
        "run",
        "--manifest",
        manifest_out,
        "--repo-root",
        ".",
        "--board",
        opts.board,
        "--artifacts",
        artifacts_out,
    });
    if (opts.only) |only_csv| {
        run_eil.addArgs(&.{ "--only", only_csv });
    }
    if (opts.eil_jobs) |jobs| {
        run_eil.addArgs(&.{ "-j", jobs });
    }
    run_eil.setName(b.fmt("eil run ({s})", .{opts.board}));
    if (manifest_step) |ms| run_eil.step.dependOn(ms);

    // 3. Build selected ARM ELFs into zig-out/arm/ unless -Dskip-build=true.
    if (!opts.skip_build) {
        const all_apps = cross_sources.allCrossApps(b);
        var selected: std.ArrayList(cross_sources.CrossApp) = .empty;
        for (all_apps) |app| {
            if (opts.only) |only_csv| {
                if (tokenMatchesApp(only_csv, app)) {
                    selected.append(b.allocator, app) catch @panic("OOM");
                }
            } else if (appVerifyMatchesBoardAndEil(b, app.dir, opts.board)) {
                selected.append(b.allocator, app) catch @panic("OOM");
            }
        }
        if (selected.items.len == 0) {
            eil_step.dependOn(&b.addFail(b.fmt(
                "ra8: no EIL apps matched board '{s}' (only='{s}')",
                .{ opts.board, opts.only orelse "" },
            )).step);
            return;
        }
        cross_image.addCrossBuildSelected(b, &run_eil.step, globals, selected.items, toolchain, opt_override);
    }

    // 4. Build tools/eil_harness on demand only when no prebuilt ra8_eil exists.
    if (opts.ra8_eil_bin == null and !fileExists(b, default_bin)) {
        const build_harness = b.addSystemCommand(&.{
            b.graph.zig_exe,
            "build",
            "--build-file",
            "tools/eil_harness/build.zig",
            "-Drelease",
            b.fmt("-Demu-optimize={s}", .{opts.emu_optimize}),
        });
        build_harness.setName("eil build ra8_eil");
        run_eil.step.dependOn(&build_harness.step);
    }

    eil_step.dependOn(&run_eil.step);
}
