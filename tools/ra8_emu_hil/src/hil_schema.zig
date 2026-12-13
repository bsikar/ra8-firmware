//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Schema validation, lane resolution, and dynamic app discovery for ci/hil-lanes.json.

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub const exit_pass: u8 = 0;
pub const exit_fail: u8 = 1;
pub const exit_usage_error: u8 = 2;
pub const exit_skip_probe: u8 = 77;
pub const exit_config_error: u8 = 78;

pub const valid_switch_keys = [_][]const u8{ "1", "2", "3", "4", "5", "6", "7", "8" };

pub const ResolvedLane = struct {
    board: []const u8,
    lane: []const u8,
    aliases: []const []const u8,
    description: []const u8,
    app_roots: []const []const u8,
    required_sw4_profile: ?[]const u8,
    required_sw4_switches: ?std.json.ObjectMap,
    lane_defining_switches: []const []const u8,
    coprocessor_probe: ?std.json.Value,
};

pub const SchemaContext = struct {
    parsed: std.json.Parsed(std.json.Value),
    root_obj: std.json.ObjectMap,

    pub fn deinit(self: *SchemaContext) void {
        self.parsed.deinit();
    }
};

pub fn isValidSwitchKey(k: []const u8) bool {
    for (valid_switch_keys) |vk| {
        if (std.mem.eql(u8, k, vk)) return true;
    }
    return false;
}

pub fn isValidSwitchVal(v: []const u8) bool {
    return std.mem.eql(u8, v, "ON") or std.mem.eql(u8, v, "OFF");
}

pub fn formatSwitches(
    allocator: std.mem.Allocator,
    switches: std.json.ObjectMap,
    keys_opt: ?[]const []const u8,
) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    const keys: []const []const u8 = keys_opt orelse &valid_switch_keys;
    var first = true;
    for (keys) |k| {
        if (fs_util.jsonObjStr(switches, k)) |v| {
            if (!first) try out.append(allocator, ' ');
            first = false;
            try out.appendSlice(allocator, "SW4-");
            try out.appendSlice(allocator, k);
            try out.append(allocator, '=');
            try out.appendSlice(allocator, v);
        }
    }
    return out.toOwnedSlice(allocator);
}

pub fn parsePinsEnvSw4(
    allocator: std.mem.Allocator,
    io: std.Io,
    pins_env_path: []const u8,
    err_writer: anytype,
) !?std.StringHashMap([]const u8) {
    const content = fs_util.readFileAlloc(allocator, io, pins_env_path) catch {
        try err_writer.print("hil_lane_guard.py: missing pins_env_source file: {s}\n", .{pins_env_path});
        return null;
    };
    var map = std.StringHashMap([]const u8).init(allocator);
    var lineno: usize = 0;
    var lines = std.mem.splitScalar(u8, content, '\n');
    while (lines.next()) |raw_line| {
        lineno += 1;
        const line = fs_util.trimWhitespace(raw_line);
        if (line.len == 0 or line[0] == '#') continue;
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        const key = fs_util.trimWhitespace(line[0..eq]);
        const val = fs_util.trimWhitespace(line[eq + 1 ..]);
        if (!std.mem.startsWith(u8, key, "RA8_SW4_")) continue;
        const suffix = key["RA8_SW4_".len..];
        if (!isValidSwitchKey(suffix)) continue;
        const upper = try std.ascii.allocUpperString(allocator, val);
        if (!isValidSwitchVal(upper)) {
            try err_writer.print("hil_lane_guard.py: {s}:{d}: invalid {s}='{s}'\n", .{ pins_env_path, lineno, key, val });
            return null;
        }
        try map.put(suffix, upper);
    }
    if (map.count() == 0) {
        try err_writer.print("hil_lane_guard.py: {s}: no RA8_SW4_<n> declarations found\n", .{pins_env_path});
        return null;
    }
    return map;
}

fn validateVerdicts(root: std.json.ObjectMap, err_writer: anytype) !bool {
    const verdicts = fs_util.jsonObjMap(root, "verdicts") orelse {
        try err_writer.writeAll("hil_lane_guard.py: 'verdicts' must be an object\n");
        return false;
    };
    const Expected = struct { name: []const u8, code: i64 };
    const checks = [_]Expected{
        .{ .name = "PASS", .code = exit_pass },
        .{ .name = "FAIL", .code = exit_fail },
        .{ .name = "USAGE_ERROR", .code = exit_usage_error },
        .{ .name = "SKIP", .code = exit_pass },
        .{ .name = "CONFIG_ERROR", .code = exit_config_error },
    };
    for (checks) |chk| {
        const entry = fs_util.jsonObjMap(verdicts, chk.name) orelse {
            try err_writer.print("hil_lane_guard.py: verdicts.{s}.exit_code must be {d}\n", .{ chk.name, chk.code });
            return false;
        };
        if (fs_util.jsonObjInt(entry, "exit_code") != chk.code) {
            try err_writer.print("hil_lane_guard.py: verdicts.{s}.exit_code must be {d}\n", .{ chk.name, chk.code });
            return false;
        }
    }
    const skip_entry = fs_util.jsonObjMap(verdicts, "SKIP").?;
    if (fs_util.jsonObjInt(skip_entry, "probe_exit_code") != exit_skip_probe) {
        try err_writer.print("hil_lane_guard.py: verdicts.SKIP.probe_exit_code must be {d}\n", .{exit_skip_probe});
        return false;
    }
    return true;
}

fn validateSw4Profile(
    allocator: std.mem.Allocator,
    io: std.Io,
    board: []const u8,
    profile_name: []const u8,
    val: std.json.Value,
    repo_root: []const u8,
    check_pins_env: bool,
    err_writer: anytype,
) !bool {
    const prof = switch (val) {
        .object => |m| m,
        else => {
            try err_writer.print("hil_lane_guard.py: boards.{s}.sw4_profiles.{s} must be an object\n", .{ board, profile_name });
            return false;
        },
    };
    const switches = fs_util.jsonObjMap(prof, "switches") orelse {
        try err_writer.print("hil_lane_guard.py: boards.{s}.sw4_profiles.{s}.switches must define SW4 1..8\n", .{ board, profile_name });
        return false;
    };
    if (switches.count() != valid_switch_keys.len) {
        try err_writer.print("hil_lane_guard.py: boards.{s}.sw4_profiles.{s}.switches must define SW4 1..8\n", .{ board, profile_name });
        return false;
    }
    for (valid_switch_keys) |k| {
        const sv = fs_util.jsonObjStr(switches, k) orelse {
            try err_writer.print("hil_lane_guard.py: boards.{s}.sw4_profiles.{s}.switches must define SW4 1..8\n", .{ board, profile_name });
            return false;
        };
        if (!isValidSwitchVal(sv)) {
            try err_writer.print("hil_lane_guard.py: boards.{s}.sw4_profiles.{s}.switches.{s} invalid: '{s}'\n", .{ board, profile_name, k, sv });
            return false;
        }
    }
    const defining = fs_util.jsonObjArr(prof, "lane_defining_switches") orelse {
        try err_writer.print("hil_lane_guard.py: boards.{s}.sw4_profiles.{s}.lane_defining_switches invalid\n", .{ board, profile_name });
        return false;
    };
    if (defining.len == 0) {
        try err_writer.print("hil_lane_guard.py: boards.{s}.sw4_profiles.{s}.lane_defining_switches invalid\n", .{ board, profile_name });
        return false;
    }
    for (defining) |item| {
        const ds = switch (item) {
            .string => |s| s,
            else => "",
        };
        if (!isValidSwitchKey(ds)) {
            try err_writer.print("hil_lane_guard.py: boards.{s}.sw4_profiles.{s}.lane_defining_switches invalid\n", .{ board, profile_name });
            return false;
        }
    }

    const pins_val = prof.get("pins_env_source") orelse return true;
    if (pins_val == .null) return true;
    const pins_rel = switch (pins_val) {
        .string => |s| s,
        else => "",
    };
    if (pins_rel.len == 0) {
        try err_writer.print("hil_lane_guard.py: boards.{s}.sw4_profiles.{s}.pins_env_source invalid\n", .{ board, profile_name });
        return false;
    }
    if (!check_pins_env) return true;

    const full_pins = try std.fs.path.join(allocator, &.{ repo_root, pins_rel });
    const pins_map = (try parsePinsEnvSw4(allocator, io, full_pins, err_writer)) orelse return false;
    var it = pins_map.iterator();
    while (it.next()) |entry| {
        const k = entry.key_ptr.*;
        const expected = entry.value_ptr.*;
        const actual = fs_util.jsonObjStr(switches, k) orelse "";
        if (!std.mem.eql(u8, actual, expected)) {
            try err_writer.print(
                "hil_lane_guard.py: boards.{s}.sw4_profiles.{s}: SW4-{s}={s} disagrees with {s} (RA8_SW4_{s}={s})\n",
                .{ board, profile_name, k, actual, pins_rel, k, expected },
            );
            return false;
        }
    }
    return true;
}

fn validateCoprocProbe(board: []const u8, lane_name: []const u8, val_opt: ?std.json.Value, err_writer: anytype) !bool {
    const val = val_opt orelse return true;
    if (val == .null) return true;
    const probe = switch (val) {
        .object => |m| m,
        else => {
            try err_writer.print("hil_lane_guard.py: boards.{s}.lanes.{s}.coprocessor_probe must be object or null\n", .{ board, lane_name });
            return false;
        },
    };
    const req_fields = [_][]const u8{ "device", "probe_case_id", "probe_app", "present_banner", "absent_banner_pattern" };
    for (req_fields) |field| {
        const s = fs_util.jsonObjStr(probe, field) orelse "";
        if (fs_util.trimWhitespace(s).len == 0) {
            try err_writer.print("hil_lane_guard.py: boards.{s}.lanes.{s}.coprocessor_probe.{s} required\n", .{ board, lane_name, field });
            return false;
        }
    }
    const on_absent = fs_util.jsonObjStr(probe, "on_absent") orelse "";
    if (!std.mem.eql(u8, on_absent, "SKIP")) {
        try err_writer.print("hil_lane_guard.py: boards.{s}.lanes.{s}.coprocessor_probe.on_absent must be SKIP\n", .{ board, lane_name });
        return false;
    }
    return true;
}

pub fn loadAndValidate(
    allocator: std.mem.Allocator,
    io: std.Io,
    config_path: []const u8,
    repo_root: []const u8,
    check_pins_env: bool,
    err_writer: anytype,
) !?SchemaContext {
    const bytes = fs_util.readFileAlloc(allocator, io, config_path) catch |err| {
        try err_writer.print("hil_lane_guard.py: failed to load lanes config {s}: {s}\n", .{ config_path, @errorName(err) });
        return null;
    };
    const parsed = std.json.parseFromSlice(std.json.Value, allocator, bytes, .{}) catch |err| {
        try err_writer.print("hil_lane_guard.py: failed to load lanes config {s}: {s}\n", .{ config_path, @errorName(err) });
        return null;
    };
    errdefer parsed.deinit();

    const root_obj = switch (parsed.value) {
        .object => |m| m,
        else => {
            try err_writer.print("hil_lane_guard.py: {s}: root must be a JSON object\n", .{config_path});
            return null;
        },
    };

    if (fs_util.jsonObjInt(root_obj, "schema_version") != 1) {
        try err_writer.writeAll("hil_lane_guard.py: unsupported lanes schema_version\n");
        return null;
    }
    if (!try validateVerdicts(root_obj, err_writer)) return null;

    const boards = fs_util.jsonObjMap(root_obj, "boards") orelse {
        try err_writer.writeAll("hil_lane_guard.py: 'boards' must be a non-empty object\n");
        return null;
    };
    if (boards.count() == 0) {
        try err_writer.writeAll("hil_lane_guard.py: 'boards' must be a non-empty object\n");
        return null;
    }

    var bit = boards.iterator();
    while (bit.next()) |b_entry| {
        const board = b_entry.key_ptr.*;
        const board_cfg = switch (b_entry.value_ptr.*) {
            .object => |m| m,
            else => {
                try err_writer.print("hil_lane_guard.py: boards.{s} must be an object\n", .{board});
                return null;
            },
        };
        const sw4_profiles = fs_util.jsonObjMap(board_cfg, "sw4_profiles") orelse {
            try err_writer.print("hil_lane_guard.py: boards.{s} must declare sw4_profiles and non-empty lanes\n", .{board});
            return null;
        };
        const lanes = fs_util.jsonObjMap(board_cfg, "lanes") orelse {
            try err_writer.print("hil_lane_guard.py: boards.{s} must declare sw4_profiles and non-empty lanes\n", .{board});
            return null;
        };
        if (lanes.count() == 0) {
            try err_writer.print("hil_lane_guard.py: boards.{s} must declare sw4_profiles and non-empty lanes\n", .{board});
            return null;
        }
        const def_lane = fs_util.jsonObjStr(board_cfg, "default_lane") orelse "";
        if (!lanes.contains(def_lane)) {
            try err_writer.print("hil_lane_guard.py: boards.{s}.default_lane must name a declared lane\n", .{board});
            return null;
        }

        var pit = sw4_profiles.iterator();
        while (pit.next()) |p_entry| {
            if (!try validateSw4Profile(allocator, io, board, p_entry.key_ptr.*, p_entry.value_ptr.*, repo_root, check_pins_env, err_writer)) {
                return null;
            }
        }

        var lit = lanes.iterator();
        while (lit.next()) |l_entry| {
            const lname = l_entry.key_ptr.*;
            const lane = switch (l_entry.value_ptr.*) {
                .object => |m| m,
                else => {
                    try err_writer.print("hil_lane_guard.py: boards.{s}.lanes.{s} must be an object\n", .{ board, lname });
                    return null;
                },
            };
            const roots = fs_util.jsonObjArr(lane, "app_roots") orelse {
                try err_writer.print("hil_lane_guard.py: boards.{s}.lanes.{s}.app_roots must be non-empty list\n", .{ board, lname });
                return null;
            };
            if (roots.len == 0) {
                try err_writer.print("hil_lane_guard.py: boards.{s}.lanes.{s}.app_roots must be non-empty list\n", .{ board, lname });
                return null;
            }
            for (roots) |r| {
                if (r != .string) {
                    try err_writer.print("hil_lane_guard.py: boards.{s}.lanes.{s}.app_roots must be non-empty list\n", .{ board, lname });
                    return null;
                }
            }
            if (lane.get("required_sw4_profile")) |rp| {
                if (rp != .null) {
                    const rps = switch (rp) {
                        .string => |s| s,
                        else => "",
                    };
                    if (!sw4_profiles.contains(rps)) {
                        try err_writer.print("hil_lane_guard.py: boards.{s}.lanes.{s}.required_sw4_profile '{s}' is not declared in sw4_profiles\n", .{ board, lname, rps });
                        return null;
                    }
                }
            }
            if (!try validateCoprocProbe(board, lname, lane.get("coprocessor_probe"), err_writer)) return null;
        }
    }

    return .{ .parsed = parsed, .root_obj = root_obj };
}

pub fn getBoardCfg(root_obj: std.json.ObjectMap, board: []const u8, err_writer: anytype) !?std.json.ObjectMap {
    const boards = fs_util.jsonObjMap(root_obj, "boards") orelse {
        try err_writer.print("hil_lane_guard.py: unsupported board '{s}' in hil-lanes.json\n", .{board});
        return null;
    };
    return fs_util.jsonObjMap(boards, board) orelse {
        try err_writer.print("hil_lane_guard.py: unsupported board '{s}' in hil-lanes.json\n", .{board});
        return null;
    };
}

pub fn resolveProfileName(board_cfg: std.json.ObjectMap, raw_name: []const u8) ?[]const u8 {
    const needle = fs_util.trimWhitespace(raw_name);
    if (needle.len == 0) return null;
    const profiles = fs_util.jsonObjMap(board_cfg, "sw4_profiles") orelse return null;
    var it = profiles.iterator();
    while (it.next()) |entry| {
        const canonical = entry.key_ptr.*;
        if (std.ascii.eqlIgnoreCase(canonical, needle)) return canonical;
        const pmap = switch (entry.value_ptr.*) {
            .object => |m| m,
            else => continue,
        };
        if (fs_util.jsonObjArr(pmap, "aliases")) |aliases| {
            for (aliases) |a| {
                if (a == .string and std.ascii.eqlIgnoreCase(a.string, needle)) return canonical;
            }
        }
    }
    return null;
}

fn laneForPath(board_cfg: std.json.ObjectMap, rel_path: []const u8) ?[]const u8 {
    const clean = std.mem.trim(u8, fs_util.trimWhitespace(rel_path), "/");
    const lanes = fs_util.jsonObjMap(board_cfg, "lanes") orelse return null;
    var it = lanes.iterator();
    while (it.next()) |entry| {
        const lmap = switch (entry.value_ptr.*) {
            .object => |m| m,
            else => continue,
        };
        const roots = fs_util.jsonObjArr(lmap, "app_roots") orelse continue;
        for (roots) |r| {
            if (r != .string) continue;
            const norm = std.mem.trim(u8, r.string, "/");
            if (std.mem.eql(u8, clean, norm) or
                (clean.len > norm.len and std.mem.startsWith(u8, clean, norm) and clean[norm.len] == '/'))
            {
                return entry.key_ptr.*;
            }
        }
    }
    return null;
}

fn stringListFromJsonArr(allocator: std.mem.Allocator, arr: ?[]const std.json.Value) ![]const []const u8 {
    const items = arr orelse return &.{};
    var out: std.ArrayList([]const u8) = .empty;
    for (items) |v| {
        if (v == .string) try out.append(allocator, v.string);
    }
    return out.toOwnedSlice(allocator);
}

pub fn resolveLane(
    allocator: std.mem.Allocator,
    root_obj: std.json.ObjectMap,
    board: []const u8,
    lane_name_opt: ?[]const u8,
    app_dir_opt: ?[]const u8,
    case_ids: []const []const u8,
    err_writer: anytype,
) !?ResolvedLane {
    const board_cfg = (try getBoardCfg(root_obj, board, err_writer)) orelse return null;
    const lanes = fs_util.jsonObjMap(board_cfg, "lanes").?;
    var canonical_lane: ?[]const u8 = null;

    if (lane_name_opt) |raw| {
        const needle = fs_util.trimWhitespace(raw);
        if (needle.len > 0) {
            var it = lanes.iterator();
            while (it.next()) |entry| {
                if (std.ascii.eqlIgnoreCase(entry.key_ptr.*, needle)) {
                    canonical_lane = entry.key_ptr.*;
                    break;
                }
                const lmap = switch (entry.value_ptr.*) {
                    .object => |m| m,
                    else => continue,
                };
                if (fs_util.jsonObjArr(lmap, "aliases")) |aliases| {
                    for (aliases) |a| {
                        if (a == .string and std.ascii.eqlIgnoreCase(a.string, needle)) {
                            canonical_lane = entry.key_ptr.*;
                            break;
                        }
                    }
                    if (canonical_lane != null) break;
                }
            }
            if (canonical_lane == null) {
                try err_writer.print("hil_lane_guard.py: unknown lane '{s}'\n", .{raw});
                return null;
            }
        }
    }

    if (canonical_lane == null and app_dir_opt != null and app_dir_opt.?.len > 0) {
        canonical_lane = laneForPath(board_cfg, app_dir_opt.?) orelse {
            try err_writer.print("hil_lane_guard.py: app directory '{s}' does not match any lane for board '{s}'\n", .{ app_dir_opt.?, board });
            return null;
        };
    }

    if (canonical_lane == null and case_ids.len > 0) {
        var first_lane: ?[]const u8 = null;
        for (case_ids) |cid| {
            const matched = laneForPath(board_cfg, cid) orelse continue;
            if (first_lane == null) {
                first_lane = matched;
            } else if (!std.mem.eql(u8, first_lane.?, matched)) {
                try err_writer.print("hil_lane_guard.py: board '{s}' manifest mixes cases from incompatible lanes\n", .{board});
                return null;
            }
        }
        canonical_lane = first_lane;
    }

    if (canonical_lane == null) canonical_lane = fs_util.jsonObjStr(board_cfg, "default_lane").?;
    const lane_entry = fs_util.jsonObjMap(lanes, canonical_lane.?).?;

    const req_prof = fs_util.jsonObjStr(lane_entry, "required_sw4_profile");
    var req_sw: ?std.json.ObjectMap = null;
    var defining: []const []const u8 = &.{};
    if (req_prof) |rp| {
        if (fs_util.jsonObjMap(board_cfg, "sw4_profiles")) |profs| {
            if (fs_util.jsonObjMap(profs, rp)) |prof| {
                req_sw = fs_util.jsonObjMap(prof, "switches");
                defining = try stringListFromJsonArr(allocator, fs_util.jsonObjArr(prof, "lane_defining_switches"));
            }
        }
    }

    return .{
        .board = board,
        .lane = canonical_lane.?,
        .aliases = try stringListFromJsonArr(allocator, fs_util.jsonObjArr(lane_entry, "aliases")),
        .description = fs_util.jsonObjStr(lane_entry, "description") orelse "",
        .app_roots = try stringListFromJsonArr(allocator, fs_util.jsonObjArr(lane_entry, "app_roots")),
        .required_sw4_profile = req_prof,
        .required_sw4_switches = req_sw,
        .lane_defining_switches = defining,
        .coprocessor_probe = lane_entry.get("coprocessor_probe"),
    };
}

fn walkHilConfDirs(
    allocator: std.mem.Allocator,
    io: std.Io,
    dir: std.Io.Dir,
    rel_prefix: []const u8,
    found: *std.StringHashMap(void),
) !void {
    var has_hil_conf = false;
    var subdirs: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind == .file and std.mem.eql(u8, entry.name, "hil.conf")) {
            has_hil_conf = true;
        } else if (entry.kind == .directory) {
            if (std.mem.eql(u8, entry.name, "build") or entry.name[0] == '.') continue;
            try subdirs.append(allocator, try allocator.dupe(u8, entry.name));
        }
    }
    if (has_hil_conf and rel_prefix.len > 0) {
        try found.put(try allocator.dupe(u8, rel_prefix), {});
    }
    std.mem.sort([]const u8, subdirs.items, {}, fs_util.strLessThan);
    for (subdirs.items) |subname| {
        var child = dir.openDir(io, subname, .{ .iterate = true }) catch continue;
        defer child.close(io);
        const child_rel = if (rel_prefix.len == 0)
            subname
        else
            try std.fmt.allocPrint(allocator, "{s}/{s}", .{ rel_prefix, subname });
        try walkHilConfDirs(allocator, io, child, child_rel, found);
    }
}

pub fn discoverLaneApps(
    allocator: std.mem.Allocator,
    io: std.Io,
    root_obj: std.json.ObjectMap,
    board: []const u8,
    lane_name: []const u8,
    repo_root: []const u8,
    err_writer: anytype,
) !?[][]const u8 {
    const resolved = (try resolveLane(allocator, root_obj, board, lane_name, null, &.{}, err_writer)) orelse return null;
    const repo_abs = std.Io.Dir.cwd().realPathFileAlloc(io, repo_root, allocator) catch |err| {
        try err_writer.print("hil_lane_guard.py: invalid repo root {s}: {s}\n", .{ repo_root, @errorName(err) });
        return null;
    };
    const repo_abs_posix = try fs_util.normalizePosixPath(allocator, repo_abs);

    var found = std.StringHashMap(void).init(allocator);
    for (resolved.app_roots) |raw_root| {
        const joined = try std.fs.path.join(allocator, &.{ repo_root, raw_root });
        const root_abs = std.Io.Dir.cwd().realPathFileAlloc(io, joined, allocator) catch {
            try err_writer.print("hil_lane_guard.py: lane app_root does not exist: {s}\n", .{joined});
            return null;
        };
        const root_abs_posix = try fs_util.normalizePosixPath(allocator, root_abs);
        const inside = std.mem.eql(u8, root_abs_posix, repo_abs_posix) or
            (root_abs_posix.len > repo_abs_posix.len and
                std.mem.startsWith(u8, root_abs_posix, repo_abs_posix) and
                root_abs_posix[repo_abs_posix.len] == '/');
        if (!inside) {
            try err_writer.print("hil_lane_guard.py: lane app_root escapes repo root: {s}\n", .{raw_root});
            return null;
        }
        var root_dir = std.Io.Dir.cwd().openDir(io, joined, .{ .iterate = true }) catch {
            try err_writer.print("hil_lane_guard.py: lane app_root does not exist: {s}\n", .{joined});
            return null;
        };
        defer root_dir.close(io);
        const rel_from_repo = if (root_abs_posix.len == repo_abs_posix.len)
            ""
        else
            root_abs_posix[repo_abs_posix.len + 1 ..];
        try walkHilConfDirs(allocator, io, root_dir, rel_from_repo, &found);
    }

    var out: std.ArrayList([]const u8) = .empty;
    var kit = found.keyIterator();
    while (kit.next()) |k| {
        try out.append(allocator, k.*);
    }
    const owned = try out.toOwnedSlice(allocator);
    std.mem.sort([]const u8, owned, {}, fs_util.strLessThan);
    return owned;
}

pub fn writeResolvedLaneJson(w: anytype, r: ResolvedLane) !void {
    try w.writeAll("{\n  \"board\": ");
    try fs_util.writeJsonString(w, r.board);
    try w.writeAll(",\n  \"lane\": ");
    try fs_util.writeJsonString(w, r.lane);
    try w.writeAll(",\n  \"description\": ");
    try fs_util.writeJsonString(w, r.description);
    try w.writeAll(",\n  \"app_roots\": [");
    for (r.app_roots, 0..) |a, i| {
        if (i > 0) try w.writeAll(", ");
        try fs_util.writeJsonString(w, a);
    }
    try w.writeAll("],\n  \"required_sw4_profile\": ");
    if (r.required_sw4_profile) |rp| try fs_util.writeJsonString(w, rp) else try w.writeAll("null");
    try w.writeAll(",\n  \"required_sw4_switches\": ");
    if (r.required_sw4_switches) |sw| try fs_util.writeJsonValue(w, .{ .object = sw }) else try w.writeAll("null");
    try w.writeAll(",\n  \"lane_defining_switches\": [");
    for (r.lane_defining_switches, 0..) |d, i| {
        if (i > 0) try w.writeAll(", ");
        try fs_util.writeJsonString(w, d);
    }
    try w.writeAll("],\n  \"coprocessor_probe\": ");
    if (r.coprocessor_probe) |cp| try fs_util.writeJsonValue(w, cp) else try w.writeAll("null");
    try w.writeAll("\n}\n");
}
