//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_verify manifest export-json`: compiles sibling `<app>/verify.zon`,
//! `<app>/app.zon`, and `ci/hil-lanes.json` into a single deterministic JSON
//! manifest (`zig-out/verify/manifest.json`) for `star-hil` and `ra8_eil`.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const schema = @import("schema.zig");
const app_zon = @import("app_zon.zig");
const hil_lanes = @import("hil_lanes.zig");
const parity = @import("parity.zig");

pub const ResolvedCase = struct {
    id: []const u8,
    app: []const u8,
    board: []const u8,
    device: []const u8,
    elf_rel: []const u8,
    ns_elf_rel: ?[]const u8,
    cpu1_elf_rel: ?[]const u8,
    effective_max_msp_used_bytes: ?u64,
    app_meta: app_zon.AppMeta,
    manifest: schema.VerifyManifest,
};

pub const ExportOptions = struct {
    verify_overlay: ?[]const u8 = null,
    board_filter: ?[]const u8 = null,
    lane_filter: ?[]const u8 = null,
};

fn writeCountRule(w: *std.Io.Writer, rule: schema.CountRule) !void {
    switch (rule) {
        .exact => |v| try w.print("{{\"op\":\"exact\",\"value\":{d}}}", .{v}),
        .max => |v| try w.print("{{\"op\":\"max\",\"value\":{d}}}", .{v}),
        .min => |v| try w.print("{{\"op\":\"min\",\"value\":{d}}}", .{v}),
        .range => |r| try w.print("{{\"op\":\"range\",\"min\":{d},\"max\":{d}}}", .{ r.min, r.max }),
    }
}

fn writeSdCard(w: *std.Io.Writer, sd: schema.SdCardFixture) !void {
    switch (sd) {
        .none => try w.writeAll("null"),
        .blank => |b| try w.print("{{\"kind\":\"blank\",\"size_mib\":{d},\"fs\":\"{s}\"}}", .{ b.size_mib, @tagName(b.fs) }),
        .prepopulated => |p| try w.print("{{\"kind\":\"prepopulated\",\"recipe\":\"{s}\"}}", .{@tagName(p.recipe)}),
    }
}

fn writeTouchScript(w: *std.Io.Writer, ts: schema.TouchScript) !void {
    switch (ts) {
        .none => try w.writeAll("null"),
        .sw1_down => try w.writeAll("{\"kind\":\"sw1_down\"}"),
        .tap => |t| try w.print("{{\"kind\":\"tap\",\"x\":{d},\"y\":{d}}}", .{ t.x, t.y }),
        .sequence => |seq| {
            try w.writeAll("{\"kind\":\"sequence\",\"taps\":[");
            for (seq, 0..) |t, i| {
                if (i > 0) try w.writeByte(',');
                try w.print("{{\"x\":{d},\"y\":{d}}}", .{ t.x, t.y });
            }
            try w.writeAll("]}");
        },
    }
}

fn writeFaultAction(w: *std.Io.Writer, act: schema.FaultAction) !void {
    try w.print("{{\"at_offset_ms\":{d},\"kind\":", .{act.at_offset_ms});
    switch (act.kind) {
        .unplug => |dev| {
            try w.writeAll("{\"op\":\"unplug\",\"target\":");
            try fs_util.writeJsonString(w, dev);
            try w.writeByte('}');
        },
        .plug => |dev| {
            try w.writeAll("{\"op\":\"plug\",\"target\":");
            try fs_util.writeJsonString(w, dev);
            try w.writeByte('}');
        },
        .i2c_nack_every => |s| try w.print("{{\"op\":\"i2c_nack_every\",\"bus\":{d},\"addr\":{d},\"n\":{d}}}", .{ s.bus, s.addr, s.n }),
        .i2c_bus_low => |s| try w.print("{{\"op\":\"i2c_bus_low\",\"bus\":{d},\"duration_ms\":{d}}}", .{ s.bus, s.duration_ms }),
        .spi_garbage => |s| try w.print("{{\"op\":\"spi_garbage\",\"bus\":{d},\"byte\":{d}}}", .{ s.bus, s.byte }),
        .uart_stuck => |p| try w.print("{{\"op\":\"uart_stuck\",\"port\":{d}}}", .{p}),
        .power_cut_sd => |b| try w.print("{{\"op\":\"power_cut_sd\",\"bus\":{d}}}", .{b}),
    }
    try w.writeByte('}');
}

fn writeOptU32(w: *std.Io.Writer, v: ?u32) !void {
    if (v) |n| try w.print("{d}", .{n}) else try w.writeAll("null");
}

fn writeOptU64(w: *std.Io.Writer, v: ?u64) !void {
    if (v) |n| try w.print("{d}", .{n}) else try w.writeAll("null");
}

fn collectVerifyDirs(
    arena: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    verify_overlay: ?[]const u8,
) ![][]const u8 {
    var seen = std.StringHashMap(void).init(arena);
    var rel_dirs: std.ArrayList([]const u8) = .empty;

    var files: std.ArrayList([]const u8) = .empty;
    const root_vzon = try fs_util.joinRel(arena, repo_root, "verify.zon");
    if (fs_util.fileExists(io, root_vzon)) {
        const gop = try seen.getOrPut(".");
        if (!gop.found_existing) try rel_dirs.append(arena, ".");
    }
    if (verify_overlay) |ov| {
        const ov_vzon = try fs_util.joinRel(arena, ov, "verify.zon");
        if (fs_util.fileExists(io, ov_vzon)) {
            const gop = try seen.getOrPut(".");
            if (!gop.found_existing) try rel_dirs.append(arena, ".");
        }
    }
    for ([_][]const u8{ "examples", "apps/board" }) |sub| {
        try fs_util.collectFilesRecursive(arena, io, try fs_util.joinRel(arena, repo_root, sub), &.{ "build", "zig-out", ".zig-cache" }, &files);
        if (verify_overlay) |ov| {
            try fs_util.collectFilesRecursive(arena, io, try fs_util.joinRel(arena, ov, sub), &.{ "build", "zig-out", ".zig-cache" }, &files);
        }
    }

    for (files.items) |fp| {
        if (!std.mem.eql(u8, std.fs.path.basename(fp), "verify.zon")) continue;
        const dir_abs = std.fs.path.dirname(fp) orelse continue;
        const rel = if (verify_overlay) |ov|
            (if (std.mem.startsWith(u8, dir_abs, ov)) fs_util.relativeTo(ov, dir_abs) else fs_util.relativeTo(repo_root, dir_abs))
        else
            fs_util.relativeTo(repo_root, dir_abs);
        const gop = try seen.getOrPut(rel);
        if (!gop.found_existing) try rel_dirs.append(arena, rel);
    }

    fs_util.sortStrings(rel_dirs.items);
    return rel_dirs.toOwnedSlice(arena);
}

fn readRootPackageName(arena: std.mem.Allocator, io: std.Io, repo_root: []const u8) ?[]const u8 {
    const zpath = fs_util.joinRel(arena, repo_root, "build.zig.zon") catch return null;
    const text = std.Io.Dir.cwd().readFileAlloc(io, zpath, arena, .limited(256 * 1024)) catch return null;
    const needle = ".name = .";
    const pos = std.mem.indexOf(u8, text, needle) orelse return null;
    const rest = text[pos + needle.len ..];
    var end: usize = 0;
    while (end < rest.len and (std.ascii.isAlphanumeric(rest[end]) or rest[end] == '_' or rest[end] == '-')) : (end += 1) {}
    if (end == 0) return null;
    return rest[0..end];
}

pub fn loadResolvedCases(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    lanes_cfg: *const hil_lanes.HilLanesConfig,
    opts: ExportOptions,
) ![]ResolvedCase {
    const rel_dirs = try collectVerifyDirs(arena, io, repo_root, opts.verify_overlay);
    var cases: std.ArrayList(ResolvedCase) = .empty;

    for (rel_dirs) |rel_dir| {
        const vpath = (try parity.resolveVerifyZonPath(arena, io, repo_root, opts.verify_overlay, rel_dir)) orelse continue;
        const zsrc = try fs_util.readFileAllocZ(arena, io, vpath);
        var vdiag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
        const manifest = try schema.parseVerifyZon(gpa, arena, zsrc, &vdiag);

        const is_root = std.mem.eql(u8, rel_dir, ".");
        const dir_abs = if (is_root) repo_root else try fs_util.joinRel(arena, repo_root, rel_dir);
        const dir_base = if (is_root)
            (readRootPackageName(arena, io, repo_root) orelse blk: {
                const bn = std.fs.path.basename(repo_root);
                break :blk if (bn.len > 0 and !std.mem.eql(u8, bn, ".")) bn else "app";
            })
        else
            std.fs.path.basename(rel_dir);
        var app_diag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
        const app_meta = try app_zon.loadAppMeta(gpa, arena, io, dir_abs, dir_base, &app_diag);

        var board: []const u8 = if (manifest.eil.device_override) |dev|
            dev.toBoardName()
        else
            app_zon.inferBoardFromRelDir(rel_dir);
        if (manifest.shared.lanes.len > 0) {
            const first = manifest.shared.lanes[0];
            if (lanes_cfg.findLaneByCanonical(first)) |l| {
                board = l.board;
            } else if (schema.DeviceOverride.fromBoardOrPart(first)) |dev| {
                board = dev.toBoardName();
            }
        } else if (app_meta.board) |b| {
            board = app_zon.normalizeBoardName(b);
        }

        if (opts.board_filter) |bf| {
            if (!std.mem.eql(u8, board, app_zon.normalizeBoardName(bf))) continue;
        }
        if (opts.lane_filter) |lf| {
            if (!fs_util.sliceContainsStr(manifest.shared.lanes, lf)) continue;
        }

        const device = if (manifest.eil.device_override) |dev| dev.toBoardName() else board;
        const elf_rel = manifest.shared.elf_rel orelse try std.fmt.allocPrint(arena, "zig-out/arm/{s}.elf", .{app_meta.name});
        const ns_elf_rel = if (app_meta.has_ns_elf) try std.fmt.allocPrint(arena, "zig-out/arm/{s}_ns.elf", .{app_meta.name}) else null;
        const cpu1_elf_rel = manifest.shared.cpu1_elf_rel orelse (if (app_meta.has_cpu1) try std.fmt.allocPrint(arena, "zig-out/arm/{s}_cpu1.elf", .{app_meta.name}) else null);
        const eff_msp: ?u64 = manifest.eil.budgets.max_msp_used_bytes orelse
            if (app_meta.stack_bytes) |sb| (sb * 90) / 100 else null;

        try cases.append(arena, .{
            .id = if (is_root) app_meta.name else rel_dir,
            .app = app_meta.name,
            .board = board,
            .device = device,
            .elf_rel = elf_rel,
            .ns_elf_rel = ns_elf_rel,
            .cpu1_elf_rel = cpu1_elf_rel,
            .effective_max_msp_used_bytes = eff_msp,
            .app_meta = app_meta,
            .manifest = manifest,
        });
    }

    return cases.toOwnedSlice(arena);
}

pub fn exportManifestJson(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    opts: ExportOptions,
    writer: *std.Io.Writer,
) !usize {
    const lanes_cfg = hil_lanes.loadHilLanes(arena, io, repo_root) catch hil_lanes.HilLanesConfig{
        .schema_version = 1,
        .boards = &.{},
    };
    const cases = try loadResolvedCases(gpa, arena, io, repo_root, &lanes_cfg, opts);

    try writer.writeAll("{\n  \"schema_version\": 1,\n  \"generator\": \"ra8_verify\",\n  \"boards\": {");
    for (lanes_cfg.boards, 0..) |b, bi| {
        if (bi > 0) try writer.writeByte(',');
        try writer.writeAll("\n    ");
        try fs_util.writeJsonString(writer, b.name);
        try writer.writeAll(": {\n      \"default_lane\": ");
        try fs_util.writeJsonString(writer, b.default_lane);
        try writer.writeAll(",\n      \"lanes\": {");
        for (b.lanes, 0..) |l, li| {
            if (li > 0) try writer.writeByte(',');
            try writer.writeAll("\n        ");
            try fs_util.writeJsonString(writer, l.lane);
            try writer.writeAll(": {\"canonical_id\":");
            try fs_util.writeJsonString(writer, l.canonical_id);
            try writer.writeAll(",\"required_sw4_profile\":");
            try fs_util.writeJsonOptString(writer, l.required_sw4_profile);
            try writer.writeAll(",\"app_roots\":");
            try fs_util.writeJsonStringArray(writer, l.app_roots);
            try writer.writeByte('}');
        }
        try writer.writeAll("\n      }\n    }");
    }
    try writer.writeAll("\n  },\n  \"cases\": [");

    for (cases, 0..) |c, ci| {
        if (ci > 0) try writer.writeByte(',');
        try writeCaseJson(arena, writer, c);
    }

    try writer.writeAll("\n  ]\n}\n");
    return cases.len;
}

fn writeCaseJson(arena: std.mem.Allocator, writer: *std.Io.Writer, c: ResolvedCase) !void {
    try writer.writeAll("\n    {\n      \"id\": ");
    try fs_util.writeJsonString(writer, c.id);
    try writer.writeAll(",\n      \"app\": ");
    try fs_util.writeJsonString(writer, c.app);
    try writer.writeAll(",\n      \"board\": ");
    try fs_util.writeJsonString(writer, c.board);
    try writer.writeAll(",\n      \"elf_rel\": ");
    try fs_util.writeJsonString(writer, c.elf_rel);
    try writer.writeAll(",\n      \"ns_elf_rel\": ");
    try fs_util.writeJsonOptString(writer, c.ns_elf_rel);
    try writer.writeAll(",\n      \"cpu1_elf_rel\": ");
    try fs_util.writeJsonOptString(writer, c.cpu1_elf_rel);

    try writer.writeAll(",\n      \"app_meta\": {\"has_app_zon\":");
    try writer.print("{},\"board\":", .{c.app_meta.has_app_zon});
    try fs_util.writeJsonOptString(writer, c.app_meta.board);
    try writer.writeAll(",\"stack_bytes\":");
    try writeOptU64(writer, c.app_meta.stack_bytes);
    try writer.print(",\"trust_zone\":{},\"has_ns\":{},\"has_cpu1\":{},\"rtos_mod_manager\":{},\"libs\":", .{
        c.app_meta.trust_zone,
        c.app_meta.has_ns,
        c.app_meta.has_cpu1,
        c.app_meta.rtos_mod_manager,
    });
    try fs_util.writeJsonStringArray(writer, c.app_meta.libs);
    try writer.writeByte('}');

    try writer.writeAll(",\n      \"excluded\": ");
    if (c.manifest.exclude) |ex| {
        try writer.writeAll("{\"reason\":");
        try fs_util.writeJsonString(writer, ex.reason);
        try writer.writeAll(",\"ticket\":");
        try fs_util.writeJsonString(writer, ex.ticket);
        try writer.writeByte('}');
    } else {
        try writer.writeAll("null");
    }

    try writeSharedJson(arena, writer, c.manifest.shared);
    try writeEilJson(writer, c.device, c.effective_max_msp_used_bytes, c.manifest.eil);
    try writer.writeAll("\n    }");
}

fn writeSharedJson(arena: std.mem.Allocator, writer: *std.Io.Writer, sh: schema.SharedContract) !void {
    const neg_joined: ?[]const u8 = if (sh.expect_negative.len > 0)
        try std.mem.join(arena, "|", sh.expect_negative)
    else
        null;

    try writer.writeAll(",\n      \"shared\": {\n        \"lanes\": ");
    try fs_util.writeJsonStringArray(writer, sh.lanes);
    try writer.print(",\n        \"mode\": \"{s}\",\n        \"expect\": ", .{@tagName(sh.mode)});
    try fs_util.writeJsonOptString(writer, sh.expect);
    try writer.print(",\n        \"expect_short_ok\": {},\n        \"expect_negative\": ", .{sh.expect_short_ok});
    try fs_util.writeJsonStringArray(writer, sh.expect_negative);
    try writer.writeAll(",\n        \"expect_negative_regex\": ");
    try fs_util.writeJsonOptString(writer, neg_joined);
    try writer.print(",\n        \"hil_timeout_s\": {d},\n        \"boot_dwell_s\": ", .{sh.hil_timeout_s});
    try writeOptU32(writer, sh.boot_dwell_s);
    try writer.print(",\n        \"post_power_cycle_halt\": {},\n        \"provision_wifi\": {},\n        \"self_build\": {},\n        \"memprobe\": ", .{
        sh.post_power_cycle_halt,
        sh.provision_wifi,
        sh.self_build,
    });
    if (sh.memprobe) |mp| {
        try writer.writeAll("{\"symbol\":");
        try fs_util.writeJsonString(writer, mp.symbol);
        try writer.print(",\"min_advance\":{d},\"probe_seconds\":{d},\"boot_s\":", .{ mp.min_advance, mp.probe_seconds });
        try writeOptU32(writer, mp.boot_s);
        try writer.writeAll(",\"failure_symbol\":");
        try fs_util.writeJsonOptString(writer, mp.failure_symbol);
        try writer.print(",\"max_failure\":{d},\"heartbeat_only\":{}}}", .{ mp.max_failure, mp.heartbeat_only });
    } else {
        try writer.writeAll("null");
    }
    try writer.writeAll(",\n        \"rtt\": ");
    if (sh.rtt) |r| {
        try writer.writeAll("{\"buf_symbol\":");
        try fs_util.writeJsonString(writer, r.buf_symbol);
        try writer.print(",\"buf_bytes\":{d}}}", .{r.buf_bytes});
    } else {
        try writer.writeAll("null");
    }
    try writer.writeAll(",\n        \"eth_tcp\": ");
    if (sh.eth_tcp) |et| {
        try writer.writeAll("{\"board_ip\":");
        try fs_util.writeJsonString(writer, et.board_ip);
        try writer.print(",\"port\":{d},\"proto\":\"{s}\",\"payload_bytes\":{d},\"boot_timeout_s\":{d},\"probe_timeout_s\":{d}}}", .{
            et.port,
            @tagName(et.proto),
            et.payload_bytes,
            et.boot_timeout_s,
            et.probe_timeout_s,
        });
    } else {
        try writer.writeAll("null");
    }
    try writer.writeAll(",\n        \"camera_livestream\": ");
    if (sh.camera_livestream) |cam| {
        try writer.print("{{\"frame_width\":{d},\"frame_height\":{d}}}", .{ cam.frame_width, cam.frame_height });
    } else {
        try writer.writeAll("null");
    }
    try writer.writeAll(",\n        \"fixtures\": {\"sd_card\":");
    try writeSdCard(writer, sh.fixtures.sd_card);
    try writer.print(",\"click_board\":{},\"usb_loop\":{},\"ethernet\":{},\"touch_script\":", .{
        sh.fixtures.click_board,
        sh.fixtures.usb_loop,
        sh.fixtures.ethernet,
    });
    try writeTouchScript(writer, sh.fixtures.touch_script);
    try writer.writeAll(",\"sw4_profile\":");
    try fs_util.writeJsonOptString(writer, sh.fixtures.sw4_profile);
    try writer.writeAll("}\n      }");
}

fn writeEilJson(writer: *std.Io.Writer, device: []const u8, eff_msp: ?u64, eil: schema.EilExtensions) !void {
    try writer.print(",\n      \"eil\": {{\n        \"enabled\": {},\n        \"skip_reason\": ", .{eil.enabled});
    try fs_util.writeJsonOptString(writer, eil.skip_reason);
    try writer.writeAll(",\n        \"device\": ");
    try fs_util.writeJsonString(writer, device);
    try writer.writeAll(",\n        \"device_override\": ");
    try fs_util.writeJsonOptString(writer, if (eil.device_override) |d| d.toBoardName() else null);
    try writer.print(",\n        \"bus_errors\": {},\n        \"idle_skip\": {},\n        \"budgets\": {{\"max_virtual_ms\":{d},\"max_instructions\":{d},\"max_dwt_cycles\":", .{
        eil.bus_errors,
        eil.idle_skip,
        eil.budgets.max_virtual_ms,
        eil.budgets.max_instructions,
    });
    try writeOptU64(writer, eil.budgets.max_dwt_cycles);
    try writer.writeAll(",\"max_irq_latency_cycles\":");
    try writeOptU64(writer, eil.budgets.max_irq_latency_cycles);
    try writer.writeAll(",\"max_msp_used_bytes\":");
    try writeOptU64(writer, eff_msp);
    try writer.writeAll("},\n        \"hardware_truth\": {\"mpu_violations\":");
    try writeCountRule(writer, eil.hardware_truth.mpu_violations);
    try writer.writeAll(",\"sau_secure_faults\":");
    try writeCountRule(writer, eil.hardware_truth.sau_secure_faults);
    try writer.writeAll(",\"bus_faults\":");
    try writeCountRule(writer, eil.hardware_truth.bus_faults);
    try writer.writeAll(",\"ecc_single_bit\":");
    try writeCountRule(writer, eil.hardware_truth.ecc_single_bit);
    try writer.writeAll(",\"ecc_double_bit\":");
    try writeCountRule(writer, eil.hardware_truth.ecc_double_bit);
    try writer.writeAll(",\"poeg_trips\":");
    try writeCountRule(writer, eil.hardware_truth.poeg_trips);
    try writer.writeAll(",\"wdt_underflows\":");
    try writeCountRule(writer, eil.hardware_truth.wdt_underflows);
    try writer.writeAll(",\"iwdt_underflows\":");
    try writeCountRule(writer, eil.hardware_truth.iwdt_underflows);
    try writer.writeAll(",\"mipi_phy_errors\":");
    try writeCountRule(writer, eil.hardware_truth.mipi_phy_errors);
    try writer.print(",\"allow_bkpt\":{},\"allow_unmapped_access\":{}}}", .{
        eil.hardware_truth.allow_bkpt,
        eil.hardware_truth.allow_unmapped_access,
    });

    try writer.writeAll(",\n        \"display\": ");
    if (eil.display) |d| {
        try writer.print("{{\"settle_window_ns\":{d},\"width\":", .{d.settle_window_ns});
        try writeOptU32(writer, d.width);
        try writer.writeAll(",\"height\":");
        try writeOptU32(writer, d.height);
        try writer.writeAll(",\"min_unique_colors\":");
        try writeOptU32(writer, d.min_unique_colors);
        try writer.writeAll(",\"golden_crc32\":");
        try writeOptU32(writer, d.golden_crc32);
        try writer.writeAll(",\"golden_file\":");
        try fs_util.writeJsonOptString(writer, d.golden_file);
        try writer.writeByte('}');
    } else {
        try writer.writeAll("null");
    }

    try writer.writeAll(",\n        \"coverage\": ");
    if (eil.coverage) |cov| {
        try writer.print("{{\"min_edges\":{d},\"required_symbols\":", .{cov.min_edges});
        try fs_util.writeJsonStringArray(writer, cov.required_symbols);
        try writer.writeByte('}');
    } else {
        try writer.writeAll("null");
    }

    try writer.writeAll(",\n        \"fault_scenarios\": [");
    for (eil.fault_scenarios, 0..) |fs_item, fi| {
        if (fi > 0) try writer.writeByte(',');
        try writer.writeAll("{\"name\":");
        try fs_util.writeJsonString(writer, fs_item.name);
        try writer.writeAll(",\"checkpoint\":");
        switch (fs_item.checkpoint) {
            .uart_contains => |u| {
                try writer.writeAll("{\"kind\":\"uart_contains\",\"value\":");
                try fs_util.writeJsonString(writer, u);
                try writer.writeByte('}');
            },
            .at_virtual_ms => |ms| try writer.print("{{\"kind\":\"at_virtual_ms\",\"value\":{d}}}", .{ms}),
            .at_symbol => |sym| {
                try writer.writeAll("{\"kind\":\"at_symbol\",\"value\":");
                try fs_util.writeJsonString(writer, sym);
                try writer.writeByte('}');
            },
        }
        try writer.writeAll(",\"actions\":[");
        for (fs_item.actions, 0..) |act, ai| {
            if (ai > 0) try writer.writeByte(',');
            try writeFaultAction(writer, act);
        }
        try writer.writeAll("],\"expect\":{\"uart_contains\":");
        try fs_util.writeJsonOptString(writer, fs_item.expect.uart_contains);
        try writer.print(",\"no_crash\":{},\"max_virtual_ms\":{d}}}}}", .{
            fs_item.expect.no_crash,
            fs_item.expect.max_virtual_ms,
        });
    }
    try writer.writeAll("]\n      }");
}
