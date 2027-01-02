//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_verify diff-legacy`: 1:1 field-by-field parity verification between
//! every legacy `<app>/hil.conf` + `emu_fixtures` entry across all 4 target
//! classes (`ek-ra8d2`, `fpb-ra8e1`, `fpb-ra4t1`, `ra8p1`) and `<app>/verify.zon`.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const schema = @import("schema.zig");
const app_zon = @import("app_zon.zig");
const hil_lanes = @import("hil_lanes.zig");
const hil_conf = @import("hil_conf.zig");
const parity = @import("parity.zig");

pub const DiffItem = struct {
    rel_dir: []const u8,
    field: []const u8,
    detail: []const u8,
};

pub const DiffReport = struct {
    total_legacy: usize = 0,
    matched: usize = 0,
    ek_ra8d2: usize = 0,
    fpb_ra8e1: usize = 0,
    fpb_ra4t1: usize = 0,
    ra8p1: usize = 0,
    diffs: []const DiffItem = &.{},

    pub fn ok(self: DiffReport) bool {
        return self.diffs.len == 0;
    }
};

fn optStrEq(a: ?[]const u8, b: ?[]const u8) bool {
    if (a == null and b == null) return true;
    if (a == null or b == null) return false;
    return std.mem.eql(u8, a.?, b.?);
}

fn strSliceEq(a: []const []const u8, b: []const []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| {
        if (!std.mem.eql(u8, x, y)) return false;
    }
    return true;
}

fn touchEq(a: schema.TouchScript, b: schema.TouchScript) bool {
    if (@backingInt(a) != @backingInt(b)) return false;
    return switch (a) {
        .none, .sw1_down => true,
        .tap => |ta| std.meta.eql(ta, b.tap),
        .sequence => |sa| blk: {
            const sb = b.sequence;
            if (sa.len != sb.len) break :blk false;
            for (sa, sb) |x, y| {
                if (!std.meta.eql(x, y)) break :blk false;
            }
            break :blk true;
        },
    };
}

fn memprobeEq(a: ?schema.MemprobeSpec, b: ?schema.MemprobeSpec) bool {
    if (a == null and b == null) return true;
    if (a == null or b == null) return false;
    const x = a.?;
    const y = b.?;
    return std.mem.eql(u8, x.symbol, y.symbol) and
        x.min_advance == y.min_advance and
        x.probe_seconds == y.probe_seconds and
        x.boot_s == y.boot_s and
        optStrEq(x.failure_symbol, y.failure_symbol) and
        x.max_failure == y.max_failure and
        x.heartbeat_only == y.heartbeat_only;
}

fn rttEq(a: ?schema.RttSpec, b: ?schema.RttSpec) bool {
    if (a == null and b == null) return true;
    if (a == null or b == null) return false;
    return std.mem.eql(u8, a.?.buf_symbol, b.?.buf_symbol) and a.?.buf_bytes == b.?.buf_bytes;
}

fn ethEq(a: ?schema.EthTcpSpec, b: ?schema.EthTcpSpec) bool {
    if (a == null and b == null) return true;
    if (a == null or b == null) return false;
    const x = a.?;
    const y = b.?;
    return std.mem.eql(u8, x.board_ip, y.board_ip) and
        x.port == y.port and
        x.proto == y.proto and
        x.payload_bytes == y.payload_bytes and
        x.boot_timeout_s == y.boot_timeout_s and
        x.probe_timeout_s == y.probe_timeout_s;
}

fn diffOne(
    arena: std.mem.Allocator,
    rel_dir: []const u8,
    expected: schema.VerifyManifest,
    actual: schema.VerifyManifest,
    diffs: *std.ArrayList(DiffItem),
) !void {
    const es = expected.shared;
    const as = actual.shared;

    if (es.mode != as.mode) {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "shared.mode", .detail = "mode mismatch" });
    }
    if (!strSliceEq(es.lanes, as.lanes)) {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "shared.lanes", .detail = "lanes mismatch" });
    }
    if (!optStrEq(es.expect, as.expect)) {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "shared.expect", .detail = "expect mismatch" });
    }
    if (es.expect_short_ok != as.expect_short_ok) {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "shared.expect_short_ok", .detail = "expect_short_ok mismatch" });
    }
    if (!strSliceEq(es.expect_negative, as.expect_negative)) {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "shared.expect_negative", .detail = "expect_negative mismatch" });
    }
    if (es.hil_timeout_s != as.hil_timeout_s) {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "shared.hil_timeout_s", .detail = "hil_timeout_s mismatch" });
    }
    if (es.boot_dwell_s != as.boot_dwell_s) {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "shared.boot_dwell_s", .detail = "boot_dwell_s mismatch" });
    }
    if (es.post_power_cycle_halt != as.post_power_cycle_halt or
        es.provision_wifi != as.provision_wifi or
        es.self_build != as.self_build)
    {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "shared.flags", .detail = "HIL flag mismatch" });
    }
    if (!memprobeEq(es.memprobe, as.memprobe)) {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "shared.memprobe", .detail = "memprobe mismatch" });
    }
    if (!rttEq(es.rtt, as.rtt)) {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "shared.rtt", .detail = "rtt mismatch" });
    }
    if (!ethEq(es.eth_tcp, as.eth_tcp)) {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "shared.eth_tcp", .detail = "eth_tcp mismatch" });
    }
    if (!std.meta.eql(es.camera_livestream, as.camera_livestream)) {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "shared.camera_livestream", .detail = "camera_livestream mismatch" });
    }
    if (!std.meta.eql(es.fixtures.sd_card, as.fixtures.sd_card) or
        es.fixtures.click_board != as.fixtures.click_board or
        es.fixtures.usb_loop != as.fixtures.usb_loop or
        es.fixtures.ethernet != as.fixtures.ethernet or
        !touchEq(es.fixtures.touch_script, as.fixtures.touch_script) or
        !optStrEq(es.fixtures.sw4_profile, as.fixtures.sw4_profile))
    {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "shared.fixtures", .detail = "fixtures mismatch" });
    }
    if (expected.eil.device_override != actual.eil.device_override) {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "eil.device_override", .detail = "device_override mismatch" });
    }
    if (expected.eil.budgets.max_virtual_ms != actual.eil.budgets.max_virtual_ms or
        expected.eil.budgets.max_instructions != actual.eil.budgets.max_instructions)
    {
        try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "eil.budgets", .detail = "budgets mismatch" });
    }
}

pub fn runDiffLegacy(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    verify_overlay: ?[]const u8,
) !DiffReport {
    const lanes_cfg = try hil_lanes.loadHilLanes(arena, io, repo_root);
    var files: std.ArrayList([]const u8) = .empty;
    for ([_][]const u8{ "examples", "apps/board" }) |sub| {
        try fs_util.collectFilesRecursive(arena, io, try fs_util.joinRel(arena, repo_root, sub), &.{ "build", "zig-out", ".zig-cache" }, &files);
    }

    var report: DiffReport = .{};
    var diffs: std.ArrayList(DiffItem) = .empty;

    for (files.items) |full_path| {
        if (!std.mem.eql(u8, std.fs.path.basename(full_path), "hil.conf")) continue;
        report.total_legacy += 1;

        const dir_abs = std.fs.path.dirname(full_path) orelse continue;
        const rel_dir = fs_util.relativeTo(repo_root, dir_abs);
        const dir_base = std.fs.path.basename(dir_abs);

        const text = try fs_util.readFileAlloc(arena, io, full_path);
        const legacy = try hil_conf.parseLegacyHilConf(arena, text);

        var app_diag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
        const app_meta = try app_zon.loadAppMeta(gpa, arena, io, dir_abs, dir_base, &app_diag);
        const expected = try hil_conf.convertLegacyToManifest(arena, rel_dir, app_meta.name, legacy, app_meta, &lanes_cfg);

        const primary_lane = if (expected.shared.lanes.len > 0) expected.shared.lanes[0] else "ek-ra8d2";
        if (std.mem.startsWith(u8, primary_lane, "ek-ra8d2")) {
            report.ek_ra8d2 += 1;
        } else if (std.mem.eql(u8, primary_lane, "fpb-ra8e1")) {
            report.fpb_ra8e1 += 1;
        } else if (std.mem.eql(u8, primary_lane, "fpb-ra4t1")) {
            report.fpb_ra4t1 += 1;
        } else if (std.mem.eql(u8, primary_lane, "ra8p1")) {
            report.ra8p1 += 1;
        }

        const vpath = (try parity.resolveVerifyZonPath(arena, io, repo_root, verify_overlay, rel_dir)) orelse {
            try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "verify.zon", .detail = "missing sibling verify.zon" });
            continue;
        };
        const zsrc = try fs_util.readFileAllocZ(arena, io, vpath);
        var vdiag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
        const actual = schema.parseVerifyZon(gpa, arena, zsrc, &vdiag) catch {
            try diffs.append(arena, .{ .rel_dir = rel_dir, .field = "verify.zon", .detail = "failed to parse verify.zon" });
            continue;
        };

        const before = diffs.items.len;
        try diffOne(arena, rel_dir, expected, actual, &diffs);
        if (diffs.items.len == before) report.matched += 1;
    }

    report.diffs = try diffs.toOwnedSlice(arena);
    return report;
}
