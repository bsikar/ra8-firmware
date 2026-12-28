//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of ci/validate_ci_config.py: validate `ci/ci-config.json` &
//! `ci/hil-lanes.json`, parse `verify.zon`, compute collision-free artifact
//! keys, and emit resolved per-board HIL manifests as JSON.

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub const supported_boards = [_][]const u8{ "ek-ra8d2", "fpb-ra8e1", "fpb-ra4t1" };
pub const supported_modes = [_][]const u8{
    "jlink_memprobe",
    "uart_scrape",
    "rtt_scrape",
    "hil_eth_tcp",
    "c6_camera_livestream",
};

const max_key_slug_len: usize = 160;
const min_baud: i64 = 1200;
const max_baud: i64 = 4_000_000;

pub const HilCaseSummary = struct {
    id: []const u8,
    artifact_key: []const u8,
    app_name: []const u8,
    elf: []const u8,
    mode: []const u8,
};

pub const BoardManifestSummary = struct {
    board: []const u8,
    lane: []const u8,
    uart_device: ?[]const u8,
    uart_baud: i64,
    lease_duration: []const u8,
    cases: []HilCaseSummary,
    raw_cases_json: []const u8,
};

pub fn validateCanonicalCaseId(case_id: []const u8) !void {
    if (case_id.len == 0) return error.InvalidCaseId;
    if (std.mem.indexOfScalar(u8, case_id, '\\') != null) return error.InvalidCaseId;
    if (case_id[0] == '/' or case_id[case_id.len - 1] == '/') return error.InvalidCaseId;
    if (std.mem.indexOfScalar(u8, case_id, '/') == null) return error.InvalidCaseId;
    var it = std.mem.splitScalar(u8, case_id, '/');
    while (it.next()) |seg| {
        if (seg.len == 0 or std.mem.eql(u8, seg, ".") or std.mem.eql(u8, seg, "..")) {
            return error.InvalidCaseId;
        }
        for (seg) |c| {
            const ok = std.ascii.isAlphanumeric(c) or c == '_' or c == '.' or c == '-';
            if (!ok) return error.InvalidCaseId;
        }
    }
}

pub fn artifactKeyForCase(alloc: std.mem.Allocator, case_id: []const u8) ![]u8 {
    try validateCanonicalCaseId(case_id);
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(case_id, &digest, .{});
    const hex = std.fmt.bytesToHex(&digest, .lower);
    const short_hex = hex[0..12];

    var slug_buf: std.ArrayList(u8) = .empty;
    defer slug_buf.deinit(alloc);
    var i: usize = 0;
    while (i < case_id.len) : (i += 1) {
        const c = case_id[i];
        if (c == '/') {
            try slug_buf.appendSlice(alloc, "--");
        } else if (std.ascii.isAlphanumeric(c) or c == '.' or c == '_' or c == '-') {
            try slug_buf.append(alloc, c);
        } else {
            try slug_buf.appendSlice(alloc, "--");
        }
    }
    var slug = std.mem.trim(u8, slug_buf.items, "._-");
    if (slug.len == 0) slug = "case";
    if (slug.len > max_key_slug_len) {
        slug = std.mem.trimEnd(u8, slug[0..max_key_slug_len], "._-");
    }
    return std.fmt.allocPrint(alloc, "{s}-{s}", .{ slug, short_hex });
}

fn extractZonBlock(text: []const u8, key: []const u8) ?[]const u8 {
    var needle_buf: [128]u8 = undefined;
    const needle = std.fmt.bufPrint(&needle_buf, ".{s}", .{key}) catch return null;
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, text, pos, needle)) |idx| {
        var i = idx + needle.len;
        while (i < text.len and (text[i] == ' ' or text[i] == '\t')) i += 1;
        if (i >= text.len or text[i] != '=') {
            pos = idx + 1;
            continue;
        }
        i += 1;
        while (i < text.len and (text[i] == ' ' or text[i] == '\t')) i += 1;
        if (i + 1 >= text.len or text[i] != '.' or text[i + 1] != '{') {
            pos = idx + 1;
            continue;
        }
        const start = i + 2;
        var depth: usize = 1;
        var in_str = false;
        var esc = false;
        var j = start;
        while (j < text.len and depth > 0) : (j += 1) {
            const c = text[j];
            if (in_str) {
                if (esc) {
                    esc = false;
                } else if (c == '\\') {
                    esc = true;
                } else if (c == '"') {
                    in_str = false;
                }
            } else {
                if (c == '"') {
                    in_str = true;
                } else if (c == '{') {
                    depth += 1;
                } else if (c == '}') {
                    depth -= 1;
                }
            }
        }
        if (depth == 0) return text[start .. j - 1];
        return null;
    }
    return null;
}

fn findZonField(body: []const u8, key: []const u8) ?[]const u8 {
    var needle_buf: [128]u8 = undefined;
    const needle = std.fmt.bufPrint(&needle_buf, ".{s}", .{key}) catch return null;
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, body, pos, needle)) |idx| {
        var i = idx + needle.len;
        while (i < body.len and (body[i] == ' ' or body[i] == '\t')) i += 1;
        if (i >= body.len or body[i] != '=') {
            pos = idx + 1;
            continue;
        }
        i += 1;
        while (i < body.len and (body[i] == ' ' or body[i] == '\t')) i += 1;
        return body[i..];
    }
    return null;
}

fn zonStr(alloc: std.mem.Allocator, body: []const u8, key: []const u8) !?[]const u8 {
    const rest = findZonField(body, key) orelse return null;
    if (rest.len == 0 or rest[0] != '"') return null;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 1;
    while (i < rest.len) : (i += 1) {
        const c = rest[i];
        if (c == '"') return try out.toOwnedSlice(alloc);
        if (c == '\\' and i + 1 < rest.len) {
            i += 1;
            const n = rest[i];
            try out.append(alloc, switch (n) {
                'n' => '\n',
                'r' => '\r',
                't' => '\t',
                else => n,
            });
        } else {
            try out.append(alloc, c);
        }
    }
    return null;
}

fn zonToken(alloc: std.mem.Allocator, body: []const u8, key: []const u8) !?[]const u8 {
    const rest = findZonField(body, key) orelse return null;
    var start: usize = 0;
    if (rest.len > 0 and rest[0] == '.') start = 1;
    var end = start;
    while (end < rest.len) : (end += 1) {
        const c = rest[end];
        if (!(std.ascii.isAlphanumeric(c) or c == '_')) break;
    }
    if (end == start) return null;
    var out: std.ArrayList(u8) = .empty;
    for (rest[start..end]) |c| {
        if (c != '_' or !std.ascii.isDigit(rest[start])) try out.append(alloc, c);
    }
    return try out.toOwnedSlice(alloc);
}

pub fn isVerifyZonExcluded(alloc: std.mem.Allocator, io: std.Io, verify_path: []const u8) bool {
    const text = fs_util.readFileAlloc(alloc, io, verify_path, 256 * 1024) catch return false;
    return extractZonBlock(text, "exclude") != null;
}

pub fn parseVerifyZon(alloc: std.mem.Allocator, io: std.Io, verify_path: []const u8) !std.StringHashMap([]const u8) {
    const text = try fs_util.readFileAlloc(alloc, io, verify_path, 256 * 1024);
    const shared = extractZonBlock(text, "shared") orelse return error.InvalidVerifyZon;
    var map = std.StringHashMap([]const u8).init(alloc);

    if (try zonToken(alloc, shared, "mode")) |mode_raw| {
        const mode = if (std.mem.eql(u8, mode_raw, "eth_tcp")) "hil_eth_tcp" else mode_raw;
        try map.put("HIL_MODE", mode);
    }
    if (try zonStr(alloc, shared, "expect")) |v| try map.put("HIL_EXPECT", v);
    if (try zonToken(alloc, shared, "hil_timeout_s")) |v| try map.put("HIL_TIMEOUT_S", v);
    if (try zonToken(alloc, shared, "post_power_cycle_halt")) |v| {
        try map.put("HIL_POST_POWER_CYCLE_HALT", if (std.mem.eql(u8, v, "true")) "1" else "0");
    }
    if (try zonToken(alloc, shared, "provision_wifi")) |v| {
        try map.put("HIL_PROVISION_WIFI", if (std.mem.eql(u8, v, "true")) "1" else "0");
    }
    if (try zonToken(alloc, shared, "self_build")) |v| {
        try map.put("HIL_SELF_BUILD", if (std.mem.eql(u8, v, "true")) "1" else "0");
    }
    if (extractZonBlock(shared, "memprobe")) |mp| {
        if (try zonStr(alloc, mp, "symbol")) |v| try map.put("HIL_PROBE_SYMBOL", v);
        if (try zonToken(alloc, mp, "min_advance")) |v| try map.put("HIL_PROBE_MIN_ADVANCE", v);
        if (try zonToken(alloc, mp, "probe_seconds")) |v| try map.put("HIL_PROBE_SECONDS", v);
        if (try zonToken(alloc, mp, "boot_s")) |v| try map.put("HIL_PROBE_BOOT_S", v);
        if (try zonStr(alloc, mp, "failure_symbol")) |v| try map.put("HIL_PROBE_FAILURE_SYMBOL", v);
        if (try zonToken(alloc, mp, "max_failure")) |v| try map.put("HIL_PROBE_MAX_FAILURE", v);
    }
    if (extractZonBlock(shared, "rtt")) |rtt| {
        if (try zonStr(alloc, rtt, "buf_symbol")) |v| try map.put("HIL_RTT_BUF_SYMBOL", v);
        if (try zonToken(alloc, rtt, "buf_bytes")) |v| try map.put("HIL_RTT_BUF_BYTES", v);
    }
    if (extractZonBlock(shared, "eth_tcp")) |eth| {
        if (try zonStr(alloc, eth, "board_ip")) |v| try map.put("HIL_BOARD_IP", v);
        if (try zonToken(alloc, eth, "port")) |v| try map.put("HIL_PORT", v);
        if (try zonToken(alloc, eth, "proto")) |v| try map.put("HIL_PROTO", v);
        if (try zonToken(alloc, eth, "payload_bytes")) |v| try map.put("HIL_PAYLOAD_BYTES", v);
        if (try zonToken(alloc, eth, "boot_timeout_s")) |v| try map.put("HIL_BOOT_TIMEOUT_S", v);
        if (try zonToken(alloc, eth, "probe_timeout_s")) |v| try map.put("HIL_PROBE_TIMEOUT_S", v);
    }
    if (extractZonBlock(shared, "camera_livestream")) |cam| {
        if (try zonToken(alloc, cam, "frame_width")) |v| try map.put("HIL_FRAME_WIDTH", v);
        if (try zonToken(alloc, cam, "frame_height")) |v| try map.put("HIL_FRAME_HEIGHT", v);
    }
    return map;
}

fn jsonBool(val: ?std.json.Value, default_val: bool) bool {
    if (val) |v| {
        return switch (v) {
            .bool => |b| b,
            else => default_val,
        };
    }
    return default_val;
}

fn confBool(conf: *const std.StringHashMap([]const u8), key: []const u8, default_val: bool) bool {
    const s = conf.get(key) orelse return default_val;
    if (std.mem.eql(u8, s, "1") or std.ascii.eqlIgnoreCase(s, "true") or std.ascii.eqlIgnoreCase(s, "yes")) return true;
    if (std.mem.eql(u8, s, "0") or std.ascii.eqlIgnoreCase(s, "false") or std.ascii.eqlIgnoreCase(s, "no")) return false;
    return default_val;
}

fn confInt(conf: *const std.StringHashMap([]const u8), key: []const u8, default_val: i64) i64 {
    const s = conf.get(key) orelse return default_val;
    return std.fmt.parseInt(i64, s, 10) catch default_val;
}

fn buildCaseJson(
    alloc: std.mem.Allocator,
    io: std.Io,
    case_id: []const u8,
    repo_root: []const u8,
    uart_dev: ?[]const u8,
    uart_baud: i64,
    ovr_obj: ?std.json.ObjectMap,
    buf: *std.ArrayList(u8),
) !HilCaseSummary {
    try validateCanonicalCaseId(case_id);
    const app_dir = try std.fs.path.join(alloc, &.{ repo_root, case_id });
    if (!fs_util.dirExists(io, app_dir)) return error.MissingHilAppDir;
    const conf_path = try std.fs.path.join(alloc, &.{ app_dir, "verify.zon" });
    if (!fs_util.fileExists(io, conf_path)) return error.MissingVerifyZon;
    var conf = try parseVerifyZon(alloc, io, conf_path);

    const mode: []const u8 = if (ovr_obj) |o| blk: {
        if (o.get("mode")) |mv| {
            if (mv == .string) break :blk mv.string;
        }
        break :blk conf.get("HIL_MODE") orelse "";
    } else (conf.get("HIL_MODE") orelse "");

    var mode_ok = false;
    for (supported_modes) |sm| {
        if (std.mem.eql(u8, sm, mode)) {
            mode_ok = true;
            break;
        }
    }
    if (!mode_ok) return error.UnsupportedHilMode;

    const app_name = std.fs.path.basename(app_dir);
    const elf_rel = try std.fmt.allocPrint(alloc, "{s}/build/{s}.elf", .{ case_id, app_name });
    const art_key = try artifactKeyForCase(alloc, case_id);
    const ppc_halt = if (ovr_obj) |ovr|
        if (ovr.get("post_power_cycle_halt")) |val|
            jsonBool(val, false)
        else
            confBool(&conf, "HIL_POST_POWER_CYCLE_HALT", false)
    else
        confBool(&conf, "HIL_POST_POWER_CYCLE_HALT", false);

    var w: std.Io.Writer.Allocating = .init(alloc);
    try w.writer.writeAll("    {\n      \"id\": ");
    try fs_util.writeJsonString(&w.writer, case_id);
    try w.writer.writeAll(",\n      \"artifact_key\": ");
    try fs_util.writeJsonString(&w.writer, art_key);
    try w.writer.writeAll(",\n      \"app_name\": ");
    try fs_util.writeJsonString(&w.writer, app_name);
    try w.writer.writeAll(",\n      \"elf\": ");
    try fs_util.writeJsonString(&w.writer, elf_rel);
    try w.writer.writeAll(",\n      \"mode\": ");
    try fs_util.writeJsonString(&w.writer, mode);
    try w.writer.print(",\n      \"post_power_cycle_halt\": {s}", .{if (ppc_halt) "true" else "false"});

    if (std.mem.eql(u8, mode, "jlink_memprobe")) {
        const sym = conf.get("HIL_PROBE_SYMBOL") orelse return error.MissingHilSymbol;
        const min_adv = ovrInt(ovr_obj, "min_advance") orelse confInt(&conf, "HIL_PROBE_MIN_ADVANCE", 5);
        const secs = ovrInt(ovr_obj, "seconds") orelse confInt(&conf, "HIL_PROBE_SECONDS", 3);
        const fail_sym = conf.get("HIL_PROBE_FAILURE_SYMBOL") orelse "";
        try w.writer.writeAll(",\n      \"symbol\": ");
        try fs_util.writeJsonString(&w.writer, sym);
        try w.writer.print(",\n      \"min_advance\": {d},\n      \"seconds\": {d},\n      \"failure_symbol\": ", .{ min_adv, secs });
        try fs_util.writeJsonString(&w.writer, fail_sym);
        try w.writer.writeAll(",\n      \"max_failure_advance\": null");
    } else if (std.mem.eql(u8, mode, "uart_scrape") or std.mem.eql(u8, mode, "rtt_scrape")) {
        const exp = conf.get("HIL_EXPECT") orelse return error.MissingHilExpect;
        const exp_neg = conf.get("HIL_EXPECT_NEGATIVE") orelse "";
        const timeout_s = confInt(&conf, "HIL_TIMEOUT_S", 10);
        const short_ok = confBool(&conf, "HIL_EXPECT_SHORT_OK", false);
        try w.writer.writeAll(",\n      \"expect\": ");
        try fs_util.writeJsonString(&w.writer, exp);
        try w.writer.writeAll(",\n      \"expect_negative\": ");
        try fs_util.writeJsonString(&w.writer, exp_neg);
        if (std.mem.eql(u8, mode, "uart_scrape")) {
            const baud = confInt(&conf, "HIL_BAUD", uart_baud);
            const sdev = conf.get("HIL_SERIAL_DEVICE") orelse (uart_dev orelse "");
            try w.writer.print(",\n      \"timeout_s\": {d},\n      \"baud\": {d},\n      \"serial_device\": ", .{ timeout_s, baud });
            try fs_util.writeJsonString(&w.writer, sdev);
        } else {
            const buf_sym = conf.get("HIL_RTT_BUF_SYMBOL") orelse "s_rtt_up_buf";
            const buf_bytes = confInt(&conf, "HIL_RTT_BUF_BYTES", 128);
            try w.writer.writeAll(",\n      \"rtt_buf_symbol\": ");
            try fs_util.writeJsonString(&w.writer, buf_sym);
            try w.writer.print(",\n      \"rtt_buf_bytes\": {d},\n      \"timeout_s\": {d}", .{ buf_bytes, timeout_s });
        }
        try w.writer.print(",\n      \"expect_short_ok\": {s}", .{if (short_ok) "true" else "false"});
    } else if (std.mem.eql(u8, mode, "hil_eth_tcp")) {
        const ip = conf.get("HIL_BOARD_IP") orelse return error.MissingHilBoardIp;
        const port = confInt(&conf, "HIL_PORT", 7);
        const proto = conf.get("HIL_PROTO") orelse "tcp";
        const payload = confInt(&conf, "HIL_PAYLOAD_BYTES", 256);
        const boot_timeout_s = confInt(&conf, "HIL_BOOT_TIMEOUT_S", 25);
        const probe_timeout_s = confInt(&conf, "HIL_PROBE_TIMEOUT_S", 15);
        try w.writer.writeAll(",\n      \"board_ip\": ");
        try fs_util.writeJsonString(&w.writer, ip);
        try w.writer.print(",\n      \"port\": {d},\n      \"proto\": ", .{port});
        try fs_util.writeJsonString(&w.writer, proto);
        try w.writer.print(",\n      \"payload_bytes\": {d},\n      \"boot_timeout_s\": {d},\n      \"probe_timeout_s\": {d}", .{ payload, boot_timeout_s, probe_timeout_s });
    } else {
        const fw = confInt(&conf, "HIL_FRAME_WIDTH", 320);
        const fh = confInt(&conf, "HIL_FRAME_HEIGHT", 240);
        try w.writer.print(",\n      \"frame_width\": {d},\n      \"frame_height\": {d}", .{ fw, fh });
    }
    try w.writer.writeAll("\n    }");
    try buf.appendSlice(alloc, w.written());
    return .{
        .id = case_id,
        .artifact_key = art_key,
        .app_name = app_name,
        .elf = elf_rel,
        .mode = mode,
    };
}

pub fn resolveBoardHil(
    alloc: std.mem.Allocator,
    io: std.Io,
    config_path: []const u8,
    repo_root: []const u8,
    board: []const u8,
    lane_arg: ?[]const u8,
) !BoardManifestSummary {
    const cfg_text = try fs_util.readFileAlloc(alloc, io, config_path, 1024 * 1024);
    const parsed = try std.json.parseFromSlice(std.json.Value, alloc, cfg_text, .{});
    if (parsed.value != .object) return error.InvalidCiConfigRoot;
    const root_obj = parsed.value.object;
    const sv = root_obj.get("schema_version") orelse return error.MissingSchemaVersion;
    if (sv != .integer or sv.integer != 1) return error.UnsupportedSchemaVersion;
    const hil_val = root_obj.get("hil") orelse return error.MissingHilSection;
    if (hil_val != .object) return error.InvalidHilSection;
    const board_val = hil_val.object.get(board) orelse return error.MissingBoardConfig;
    if (board_val != .object) return error.InvalidBoardConfig;
    const bobj = board_val.object;

    const uart_device: ?[]const u8 = if (bobj.get("uart_device")) |ud|
        if (ud == .string) ud.string else null
    else
        null;
    const uart_baud: i64 = if (bobj.get("uart_baud")) |ub|
        if (ub == .integer) ub.integer else 115200
    else
        115200;
    if (uart_baud < min_baud or uart_baud > max_baud) return error.InvalidBaud;
    const lease = if (bobj.get("lease_duration")) |ld|
        if (ld == .string) ld.string else "30m"
    else
        "30m";

    // Determine roots from selectors or hil-lanes lane definition
    var roots: std.ArrayList([]const u8) = .empty;
    var exclude_map = std.StringHashMap(void).init(alloc);
    var allowed_modes = std.StringHashMap(void).init(alloc);
    var ovr_map = std.StringHashMap(std.json.ObjectMap).init(alloc);

    if (bobj.get("cases")) |cases_val| {
        if (cases_val == .array) {
            for (cases_val.array.items) |item| {
                if (item != .object) continue;
                if (item.object.get("id")) |idv| {
                    if (idv == .string) try ovr_map.put(idv.string, item.object);
                }
            }
        }
    }

    const active_lane = lane_arg orelse "default";
    if (lane_arg != null and !std.mem.eql(u8, active_lane, "default")) {
        const lanes_path = try std.fs.path.join(alloc, &.{ repo_root, "ci/hil-lanes.json" });
        const lanes_txt = try fs_util.readFileAlloc(alloc, io, lanes_path, 512 * 1024);
        const lparsed = try std.json.parseFromSlice(std.json.Value, alloc, lanes_txt, .{});
        if (lparsed.value != .object) return error.InvalidHilLanes;
        const boards_val = lparsed.value.object.get("boards") orelse return error.InvalidHilLanes;
        if (boards_val != .object) return error.InvalidHilLanes;
        const lboard_val = boards_val.object.get(board) orelse return error.UnknownHilBoard;
        if (lboard_val != .object) return error.InvalidHilLanes;
        const lanes_val = lboard_val.object.get("lanes") orelse return error.InvalidHilLanes;
        if (lanes_val != .object) return error.InvalidHilLanes;
        const lane_obj = lanes_val.object.get(active_lane) orelse return error.UnknownHilLane;
        if (lane_obj != .object) return error.InvalidHilLanes;
        const app_roots_val = lane_obj.object.get("app_roots") orelse return error.InvalidHilLanes;
        if (app_roots_val != .array) return error.InvalidHilLanes;
        for (app_roots_val.array.items) |r| {
            if (r == .string) try roots.append(alloc, r.string);
        }
    } else if (bobj.get("selectors")) |sel| {
        if (sel == .object) {
            if (sel.object.get("roots")) |rv| {
                if (rv == .array) {
                    for (rv.array.items) |r| {
                        if (r == .string) try roots.append(alloc, r.string);
                    }
                }
            }
            if (sel.object.get("modes")) |mv| {
                if (mv == .array) {
                    for (mv.array.items) |m| {
                        if (m == .string) try allowed_modes.put(m.string, {});
                    }
                }
            }
            if (sel.object.get("exclude")) |exv| {
                if (exv == .object) {
                    var ex_it = exv.object.iterator();
                    while (ex_it.next()) |kv| try exclude_map.put(kv.key_ptr.*, {});
                }
            }
        }
    }

    var case_ids: std.ArrayList([]const u8) = .empty;
    for (roots.items) |rel_root| {
        const abs_root = try std.fs.path.join(alloc, &.{ repo_root, rel_root });
        var files: std.ArrayList([]const u8) = .empty;
        try fs_util.collectFilesRecursive(alloc, io, abs_root, &.{"build"}, &files);
        for (files.items) |f| {
            if (!std.mem.eql(u8, std.fs.path.basename(f), "verify.zon")) continue;
            if (isVerifyZonExcluded(alloc, io, f)) continue;
            const dir_p = std.fs.path.dirname(f) orelse continue;
            if (!std.mem.startsWith(u8, dir_p, repo_root)) continue;
            const rel_case = std.mem.trimStart(u8, dir_p[repo_root.len..], "/");
            if (exclude_map.contains(rel_case)) continue;
            if (allowed_modes.count() > 0) {
                var parsed_z = parseVerifyZon(alloc, io, f) catch continue;
                const m = parsed_z.get("HIL_MODE") orelse continue;
                if (!allowed_modes.contains(m)) continue;
            }
            try case_ids.append(alloc, try alloc.dupe(u8, rel_case));
        }
    }
    fs_util.sortStrings(case_ids.items);

    var cases: std.ArrayList(HilCaseSummary) = .empty;
    var raw_buf: std.ArrayList(u8) = .empty;
    try raw_buf.appendSlice(alloc, "[\n");
    for (case_ids.items, 0..) |cid, idx| {
        if (idx > 0) try raw_buf.appendSlice(alloc, ",\n");
        const ovr = ovr_map.get(cid);
        const rec = try buildCaseJson(alloc, io, cid, repo_root, uart_device, uart_baud, ovr, &raw_buf);
        try cases.append(alloc, rec);
    }
    try raw_buf.appendSlice(alloc, "\n  ]");
    return .{
        .board = board,
        .lane = active_lane,
        .uart_device = uart_device,
        .uart_baud = uart_baud,
        .lease_duration = lease,
        .cases = cases.items,
        .raw_cases_json = raw_buf.items,
    };
}

fn ovrInt(ovr_obj: ?std.json.ObjectMap, key: []const u8) ?i64 {
    const ovr = ovr_obj orelse return null;
    const val = ovr.get(key) orelse return null;
    return if (val == .integer) val.integer else null;
}

pub fn run(
    alloc: std.mem.Allocator,
    io: std.Io,
    default_root: []const u8,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    var config_path: []const u8 = try std.fs.path.join(alloc, &.{ default_root, "ci/ci-config.json" });
    var repo_root = default_root;
    var sub: []const u8 = "validate";
    var board_arg: ?[]const u8 = null;
    var lane_arg: ?[]const u8 = null;

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "--selftest")) return try runSelftest(alloc, io, default_root, stdout, stderr);
        if (std.mem.eql(u8, a, "--config") and i + 1 < args.len) {
            i += 1;
            config_path = args[i];
        } else if (std.mem.eql(u8, a, "--repo-root") and i + 1 < args.len) {
            i += 1;
            repo_root = args[i];
        } else if (std.mem.eql(u8, a, "--lanes-config") and i + 1 < args.len) {
            i += 1;
        } else if (std.mem.eql(u8, a, "--board") and i + 1 < args.len) {
            i += 1;
            board_arg = args[i];
        } else if (std.mem.eql(u8, a, "--lane") and i + 1 < args.len) {
            i += 1;
            lane_arg = args[i];
        } else if (!std.mem.startsWith(u8, a, "-")) {
            sub = a;
        }
    }

    if (std.mem.eql(u8, sub, "resolve-hil")) {
        const b = board_arg orelse {
            try stderr.writeAll("ci-config resolve-hil: --board required\n");
            try stderr.flush();
            return 2;
        };
        const m = resolveBoardHil(alloc, io, config_path, repo_root, b, lane_arg) catch |e| {
            try stderr.print("ci-config error: {s}\n", .{@errorName(e)});
            try stderr.flush();
            return 1;
        };
        try stdout.writeAll("{\n  \"schema_version\": 1,\n  \"board\": ");
        try fs_util.writeJsonString(stdout, m.board);
        try stdout.writeAll(",\n  \"uart_device\": ");
        if (m.uart_device) |ud| try fs_util.writeJsonString(stdout, ud) else try stdout.writeAll("null");
        try stdout.print(",\n  \"uart_baud\": {d},\n  \"lease_duration\": ", .{m.uart_baud});
        try fs_util.writeJsonString(stdout, m.lease_duration);
        try stdout.print(",\n  \"cases\": {s},\n  \"lane\": ", .{m.raw_cases_json});
        try fs_util.writeJsonString(stdout, m.lane);
        try stdout.writeAll("\n}\n");
        try stdout.flush();
        return 0;
    }

    // Default: validate all 3 boards and check global artifact_key uniqueness.
    var seen_keys = std.StringHashMap([]const u8).init(alloc);
    try stdout.writeAll("ci-config valid: {");
    for (supported_boards, 0..) |b, idx| {
        const m = resolveBoardHil(alloc, io, config_path, repo_root, b, null) catch |e| {
            try stderr.print("ci-config error ({s}): {s}\n", .{ b, @errorName(e) });
            try stderr.flush();
            return 1;
        };
        for (m.cases) |c| {
            if (seen_keys.contains(c.artifact_key)) {
                try stderr.print("ci-config error: duplicate artifact_key {s}\n", .{c.artifact_key});
                try stderr.flush();
                return 1;
            }
            try seen_keys.put(c.artifact_key, c.id);
        }
        if (idx > 0) try stdout.writeAll(", ");
        try stdout.print("'{s}': {d}", .{ b, m.cases.len });
    }
    try stdout.writeAll("}\n");
    try stdout.flush();
    return 0;
}

pub fn runSelftest(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8, stdout: *std.Io.Writer, stderr: *std.Io.Writer) !u8 {
    const key = try artifactKeyForCase(alloc, "examples/ek_ra8d2/acmphs_compare");
    if (!std.mem.eql(u8, key, "examples--ek_ra8d2--acmphs_compare-7a8720d07d46")) {
        try stderr.print("FAIL ci-config selftest: artifact_key={s}\n", .{key});
        try stderr.flush();
        return 1;
    }
    if (validateCanonicalCaseId("blink")) |_| {
        try stderr.writeAll("FAIL ci-config selftest: flat case id accepted\n");
        try stderr.flush();
        return 1;
    } else |_| {}
    const cfg = try std.fs.path.join(alloc, &.{ repo_root, "ci/ci-config.json" });
    const m = try resolveBoardHil(alloc, io, cfg, repo_root, "ek-ra8d2", null);
    if (m.cases.len < 10) {
        try stderr.print("FAIL ci-config selftest: expected >=10 ek-ra8d2 HIL cases, got {d}\n", .{m.cases.len});
        try stderr.flush();
        return 1;
    }
    try stdout.print("ra8_ci_tools ci-config --selftest: PASS (artifact_key, strict paths, {d} ek-ra8d2 HIL cases)\n", .{m.cases.len});
    try stdout.flush();
    return 0;
}
