//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SW4 DIP-switch hardware verification and HIL run summary generation.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const schema = @import("hil_schema.zig");

pub const default_rig_sw4_files = [_][]const u8{
    "/etc/ra8-ci/rig-sw4.json",
    "/etc/ra8-ci/rig-sw4.env",
};

pub const Sw4VerifyOptions = struct {
    app_dir: ?[]const u8 = null,
    case_ids: []const []const u8 = &.{},
    sw4_confirmed: ?[]const u8 = null,
    sw4_actual: ?[]const u8 = null,
    sw4_probe_cmd: ?[]const u8 = null,
    rig_sw4_file: ?[]const u8 = null,
    deployment_file: ?[]const u8 = null,
    env: ?*const std.process.Environ.Map = null,
};

pub const Sw4Spec = struct {
    profile: ?[]const u8,
    switches: ?std.json.ObjectMap,
};

pub const Sw4Observation = struct {
    source: []const u8,
    ok: bool,
    profile: ?[]const u8,
    switches: ?std.json.ObjectMap,
    error_msg: []const u8,
};

pub const Sw4Result = struct {
    verdict: []const u8,
    exit_code: u8,
    board: []const u8,
    lane: []const u8,
    required_profile: ?[]const u8,
    required_switches: ?std.json.ObjectMap,
    required_summary: ?[]const u8,
    observed_profile: ?[]const u8,
    observed_switches: ?std.json.ObjectMap,
    operator_confirmed: bool,
    operator_confirmed_profile: ?[]const u8,
    verification_source: []const u8,
    reason: []const u8,
};

fn envGet(env: ?*const std.process.Environ.Map, key: []const u8) []const u8 {
    if (env) |m| return fs_util.trimWhitespace(m.get(key) orelse "");
    return "";
}

fn cloneSwitchMap(allocator: std.mem.Allocator, src: std.json.ObjectMap) !std.json.ObjectMap {
    var dst: std.json.ObjectMap = .empty;
    var it = src.iterator();
    while (it.next()) |e| {
        try dst.put(allocator, try allocator.dupe(u8, e.key_ptr.*), e.value_ptr.*);
    }
    return dst;
}

fn matchSwitchesToProfile(switches: std.json.ObjectMap, board_cfg: std.json.ObjectMap) ?[]const u8 {
    const profiles = fs_util.jsonObjMap(board_cfg, "sw4_profiles") orelse return null;
    var match: ?[]const u8 = null;
    var count: usize = 0;
    var it = profiles.iterator();
    while (it.next()) |entry| {
        const pmap = switch (entry.value_ptr.*) {
            .object => |m| m,
            else => continue,
        };
        const psw = fs_util.jsonObjMap(pmap, "switches") orelse continue;
        const defining = fs_util.jsonObjArr(pmap, "lane_defining_switches") orelse continue;
        var all_match = true;
        for (defining) |dk| {
            if (dk != .string) {
                all_match = false;
                break;
            }
            const o = fs_util.jsonObjStr(switches, dk.string) orelse "";
            const p = fs_util.jsonObjStr(psw, dk.string) orelse "__none__";
            if (!std.mem.eql(u8, o, p)) {
                all_match = false;
                break;
            }
        }
        if (all_match) {
            match = entry.key_ptr.*;
            count += 1;
        }
    }
    return if (count == 1) match else null;
}

fn parseSwitchAssign(allocator: std.mem.Allocator, tok: []const u8) !?struct { key: []const u8, val: []const u8 } {
    const eq = std.mem.indexOfScalar(u8, tok, '=') orelse return null;
    const lhs = tok[0..eq];
    const rhs = tok[eq + 1 ..];
    var key_num: []const u8 = "";
    if (std.ascii.startsWithIgnoreCase(lhs, "SW4-")) {
        key_num = lhs[4..];
    } else if (std.ascii.startsWithIgnoreCase(lhs, "RA8_SW4_")) {
        key_num = lhs[8..];
    } else {
        return null;
    }
    if (!schema.isValidSwitchKey(key_num)) return null;
    const upper = try std.ascii.allocUpperString(allocator, fs_util.trimWhitespace(rhs));
    if (!schema.isValidSwitchVal(upper)) return null;
    return .{ .key = key_num, .val = upper };
}

fn parseSwitchKvTokens(allocator: std.mem.Allocator, text: []const u8) !?std.json.ObjectMap {
    const trimmed = fs_util.trimWhitespace(text);
    if (trimmed.len == 0) return null;
    var parsed: std.json.ObjectMap = .empty;
    var it = std.mem.tokenizeAny(u8, trimmed, " \t\r\n,;");
    while (it.next()) |tok| {
        const kv = (try parseSwitchAssign(allocator, tok)) orelse return null;
        try parsed.put(allocator, kv.key, .{ .string = kv.val });
    }
    return if (parsed.count() > 0) parsed else null;
}

fn extractSw4FromDict(
    allocator: std.mem.Allocator,
    obj: std.json.ObjectMap,
    board_cfg: std.json.ObjectMap,
) !Sw4Spec {
    const raw_prof = fs_util.jsonObjStr(obj, "profile") orelse fs_util.jsonObjStr(obj, "sw4_profile");
    const raw_sw = fs_util.jsonObjMap(obj, "switches") orelse fs_util.jsonObjMap(obj, "sw4_switches");
    var switches: ?std.json.ObjectMap = null;
    if (raw_sw) |sw_map| {
        if (sw_map.count() > 0) {
            var norm: std.json.ObjectMap = .empty;
            var it = sw_map.iterator();
            while (it.next()) |entry| {
                var ks = entry.key_ptr.*;
                if (std.mem.startsWith(u8, ks, "SW4-")) ks = ks[4..];
                if (std.mem.startsWith(u8, ks, "RA8_SW4_")) ks = ks[8..];
                if (!schema.isValidSwitchKey(ks)) return .{ .profile = null, .switches = null };
                const vs_raw = switch (entry.value_ptr.*) {
                    .string => |s| s,
                    else => return .{ .profile = null, .switches = null },
                };
                const vs = try std.ascii.allocUpperString(allocator, fs_util.trimWhitespace(vs_raw));
                if (!schema.isValidSwitchVal(vs)) return .{ .profile = null, .switches = null };
                try norm.put(allocator, ks, .{ .string = vs });
            }
            switches = norm;
        }
    }

    var profile: ?[]const u8 = null;
    if (raw_prof) |rp| {
        if (fs_util.trimWhitespace(rp).len > 0) {
            profile = schema.resolveProfileName(board_cfg, rp) orelse return .{ .profile = null, .switches = null };
            if (switches == null) {
                if (fs_util.jsonObjMap(board_cfg, "sw4_profiles")) |profs| {
                    if (fs_util.jsonObjMap(profs, profile.?)) |p| {
                        if (fs_util.jsonObjMap(p, "switches")) |psw| {
                            switches = try cloneSwitchMap(allocator, psw);
                        }
                    }
                }
            }
        }
    } else if (switches) |sw| {
        profile = matchSwitchesToProfile(sw, board_cfg);
    }

    return .{ .profile = profile, .switches = switches };
}

pub fn parseSw4Spec(
    allocator: std.mem.Allocator,
    raw: []const u8,
    board_cfg: std.json.ObjectMap,
) !Sw4Spec {
    const text = fs_util.trimWhitespace(raw);
    if (text.len == 0) return .{ .profile = null, .switches = null };
    if (text[0] == '{') {
        const parsed = std.json.parseFromSlice(std.json.Value, allocator, text, .{}) catch
            return .{ .profile = null, .switches = null };
        if (parsed.value != .object) return .{ .profile = null, .switches = null };
        return extractSw4FromDict(allocator, parsed.value.object, board_cfg);
    }
    if (schema.resolveProfileName(board_cfg, text)) |profile| {
        if (fs_util.jsonObjMap(board_cfg, "sw4_profiles")) |profs| {
            if (fs_util.jsonObjMap(profs, profile)) |p| {
                if (fs_util.jsonObjMap(p, "switches")) |psw| {
                    return .{ .profile = profile, .switches = try cloneSwitchMap(allocator, psw) };
                }
            }
        }
    }
    if (try parseSwitchKvTokens(allocator, text)) |kv| {
        return .{ .profile = matchSwitchesToProfile(kv, board_cfg), .switches = kv };
    }
    return .{ .profile = null, .switches = null };
}

fn readRigSw4File(
    allocator: std.mem.Allocator,
    io: std.Io,
    path: []const u8,
    board: []const u8,
    board_cfg: std.json.ObjectMap,
) !Sw4Observation {
    const raw = fs_util.readFileAlloc(allocator, io, path) catch |err| {
        return .{
            .source = "rig_config",
            .ok = false,
            .profile = null,
            .switches = null,
            .error_msg = try std.fmt.allocPrint(allocator, "failed to read {s}: {s}", .{ path, @errorName(err) }),
        };
    };
    const text = fs_util.trimWhitespace(raw);
    if (text.len == 0) {
        return .{
            .source = "rig_config",
            .ok = false,
            .profile = null,
            .switches = null,
            .error_msg = try std.fmt.allocPrint(allocator, "rig SW4 file is empty: {s}", .{path}),
        };
    }
    if (text[0] == '{') {
        const parsed = std.json.parseFromSlice(std.json.Value, allocator, text, .{}) catch |err| {
            return .{
                .source = "rig_config",
                .ok = false,
                .profile = null,
                .switches = null,
                .error_msg = try std.fmt.allocPrint(allocator, "invalid JSON in {s}: {s}", .{ path, @errorName(err) }),
            };
        };
        if (parsed.value != .object) {
            return .{
                .source = "rig_config",
                .ok = false,
                .profile = null,
                .switches = null,
                .error_msg = try std.fmt.allocPrint(allocator, "{s} must be a JSON object", .{path}),
            };
        }
        const target = if (fs_util.jsonObjMap(parsed.value.object, "boards")) |boards|
            fs_util.jsonObjMap(boards, board) orelse parsed.value.object
        else
            parsed.value.object;
        const ext = try extractSw4FromDict(allocator, target, board_cfg);
        if (ext.profile == null and ext.switches == null) {
            return .{
                .source = "rig_config",
                .ok = false,
                .profile = null,
                .switches = null,
                .error_msg = try std.fmt.allocPrint(allocator, "unrecognized SW4 in {s}", .{path}),
            };
        }
        return .{ .source = "rig_config", .ok = true, .profile = ext.profile, .switches = ext.switches, .error_msg = "" };
    }

    var sw_map: std.json.ObjectMap = .empty;
    var prof_val: ?[]const u8 = null;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw_line| {
        const line = fs_util.trimWhitespace(raw_line);
        if (line.len == 0 or line[0] == '#') continue;
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        const k = fs_util.trimWhitespace(line[0..eq]);
        const v = fs_util.unquote(line[eq + 1 ..]);
        if (std.mem.eql(u8, k, "RA8_HIL_SW4_PROFILE") or std.mem.eql(u8, k, "SW4_PROFILE")) {
            prof_val = v;
        } else if (try parseSwitchAssign(allocator, try std.fmt.allocPrint(allocator, "{s}={s}", .{ k, v }))) |kv| {
            try sw_map.put(allocator, kv.key, .{ .string = kv.val });
        }
    }

    if (prof_val) |pv| {
        const resolved = schema.resolveProfileName(board_cfg, pv) orelse {
            return .{
                .source = "rig_config",
                .ok = false,
                .profile = null,
                .switches = null,
                .error_msg = try std.fmt.allocPrint(allocator, "unknown SW4 profile '{s}' in {s}", .{ pv, path }),
            };
        };
        if (sw_map.count() == 0) {
            if (fs_util.jsonObjMap(board_cfg, "sw4_profiles")) |profs| {
                if (fs_util.jsonObjMap(profs, resolved)) |p| {
                    if (fs_util.jsonObjMap(p, "switches")) |psw| {
                        sw_map = try cloneSwitchMap(allocator, psw);
                    }
                }
            }
        }
        return .{ .source = "rig_config", .ok = true, .profile = resolved, .switches = if (sw_map.count() > 0) sw_map else null, .error_msg = "" };
    }
    if (sw_map.count() > 0) {
        return .{
            .source = "rig_config",
            .ok = true,
            .profile = matchSwitchesToProfile(sw_map, board_cfg),
            .switches = sw_map,
            .error_msg = "",
        };
    }
    return .{
        .source = "rig_config",
        .ok = false,
        .profile = null,
        .switches = null,
        .error_msg = try std.fmt.allocPrint(allocator, "no SW4 fields found in {s}", .{path}),
    };
}

fn readDeploymentSw4(
    allocator: std.mem.Allocator,
    io: std.Io,
    path: []const u8,
    board: []const u8,
    board_cfg: std.json.ObjectMap,
) !?[]const u8 {
    if (!fs_util.isFile(io, path)) return null;
    const text = fs_util.readFileAlloc(allocator, io, path) catch return null;
    var in_board = false;
    var board_indent: usize = 0;
    const header = try std.fmt.allocPrint(allocator, "{s}:", .{board});
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const trimmed_all = fs_util.trimWhitespace(raw);
        if (trimmed_all.len == 0 or trimmed_all[0] == '#') continue;
        var indent: usize = 0;
        while (indent < raw.len and raw[indent] == ' ') indent += 1;
        const stripped = std.mem.trim(u8, raw, " \t\r");
        if (std.mem.eql(u8, stripped, header)) {
            in_board = true;
            board_indent = indent;
            continue;
        }
        if (in_board) {
            if (indent <= board_indent) {
                in_board = false;
                continue;
            }
            if (std.mem.startsWith(u8, stripped, "sw4_profile:")) {
                const val = fs_util.unquote(stripped["sw4_profile:".len..]);
                return schema.resolveProfileName(board_cfg, val) orelse val;
            }
        }
    }
    return null;
}

fn runSw4Probe(
    allocator: std.mem.Allocator,
    io: std.Io,
    probe_cmd: []const u8,
    board: []const u8,
    lane: []const u8,
    board_cfg: std.json.ObjectMap,
    env_map: ?*const std.process.Environ.Map,
) !Sw4Observation {
    var argv: std.ArrayList([]const u8) = .empty;
    var tok_it = std.mem.tokenizeAny(u8, probe_cmd, " \t\r\n");
    while (tok_it.next()) |t| try argv.append(allocator, t);
    try argv.appendSlice(allocator, &.{ "--board", board, "--lane", lane });

    const res = std.process.run(allocator, io, .{
        .argv = argv.items,
        .environ_map = env_map,
    }) catch |err| {
        return .{
            .source = "automated_probe",
            .ok = false,
            .profile = null,
            .switches = null,
            .error_msg = try std.fmt.allocPrint(allocator, "SW4 probe failed to run: {s}", .{@errorName(err)}),
        };
    };
    const rc: i32 = switch (res.term) {
        .exited => |c| c,
        else => -1,
    };
    if (rc != 0) {
        const detail = fs_util.trimWhitespace(if (fs_util.trimWhitespace(res.stderr).len > 0) res.stderr else res.stdout);
        const msg = if (detail.len > 0)
            try std.fmt.allocPrint(allocator, "SW4 probe exited {d}: {s}", .{ rc, detail })
        else
            try std.fmt.allocPrint(allocator, "SW4 probe exited {d}", .{rc});
        return .{ .source = "automated_probe", .ok = false, .profile = null, .switches = null, .error_msg = msg };
    }
    const parsed = try parseSw4Spec(allocator, res.stdout, board_cfg);
    if (parsed.profile == null and parsed.switches == null) {
        return .{
            .source = "automated_probe",
            .ok = false,
            .profile = null,
            .switches = null,
            .error_msg = try std.fmt.allocPrint(allocator, "SW4 probe returned unparseable state: '{s}'", .{fs_util.trimWhitespace(res.stdout)}),
        };
    }
    return .{ .source = "automated_probe", .ok = true, .profile = parsed.profile, .switches = parsed.switches, .error_msg = "" };
}

fn switchesMatchRequired(
    allocator: std.mem.Allocator,
    observed: std.json.ObjectMap,
    required: std.json.ObjectMap,
    defining: []const []const u8,
) ![]const []const u8 {
    var mismatches: std.ArrayList([]const u8) = .empty;
    for (defining) |key| {
        const obs_val = fs_util.jsonObjStr(observed, key) orelse "MISSING";
        const req_val = fs_util.jsonObjStr(required, key) orelse "";
        if (!std.mem.eql(u8, obs_val, req_val)) {
            try mismatches.append(allocator, try std.fmt.allocPrint(allocator, "SW4-{s}: observed={s}, required={s}", .{ key, obs_val, req_val }));
        }
    }
    for (schema.valid_switch_keys) |key| {
        var in_def = false;
        for (defining) |d| {
            if (std.mem.eql(u8, d, key)) {
                in_def = true;
                break;
            }
        }
        if (in_def) continue;
        const obs_val = fs_util.jsonObjStr(observed, key) orelse continue;
        const req_val = fs_util.jsonObjStr(required, key) orelse continue;
        if (!std.mem.eql(u8, obs_val, req_val)) {
            try mismatches.append(allocator, try std.fmt.allocPrint(allocator, "SW4-{s}: observed={s}, required={s}", .{ key, obs_val, req_val }));
        }
    }
    return mismatches.toOwnedSlice(allocator);
}

pub fn verifySw4(
    allocator: std.mem.Allocator,
    io: std.Io,
    root_obj: std.json.ObjectMap,
    board: []const u8,
    lane_name_opt: ?[]const u8,
    opts: Sw4VerifyOptions,
    err_writer: anytype,
) !?Sw4Result {
    const lane_info = (try schema.resolveLane(allocator, root_obj, board, lane_name_opt, opts.app_dir, opts.case_ids, err_writer)) orelse return null;
    const board_cfg = (try schema.getBoardCfg(root_obj, board, err_writer)) orelse return null;
    const req_profile = lane_info.required_sw4_profile orelse {
        return .{
            .verdict = "PASS",
            .exit_code = schema.exit_pass,
            .board = board,
            .lane = lane_info.lane,
            .required_profile = null,
            .required_switches = null,
            .required_summary = null,
            .observed_profile = null,
            .observed_switches = null,
            .operator_confirmed = false,
            .operator_confirmed_profile = null,
            .verification_source = "not_applicable",
            .reason = try std.fmt.allocPrint(allocator, "board '{s}' lane '{s}' has no SW4 DIP switch requirement", .{ board, lane_info.lane }),
        };
    };
    const req_sw = lane_info.required_sw4_switches.?;
    const req_fmt = try schema.formatSwitches(allocator, req_sw, lane_info.lane_defining_switches);

    const raw_conf = fs_util.trimWhitespace(opts.sw4_confirmed orelse envGet(opts.env, "RA8_HIL_SW4_CONFIRMED"));
    var confirmed_prof: ?[]const u8 = null;
    if (raw_conf.len > 0) {
        const cp = schema.resolveProfileName(board_cfg, raw_conf) orelse {
            return .{
                .verdict = "CONFIG_ERROR",
                .exit_code = schema.exit_config_error,
                .board = board,
                .lane = lane_info.lane,
                .required_profile = req_profile,
                .required_switches = req_sw,
                .required_summary = req_fmt,
                .observed_profile = null,
                .observed_switches = null,
                .operator_confirmed = false,
                .operator_confirmed_profile = raw_conf,
                .verification_source = "operator_confirmed",
                .reason = try std.fmt.allocPrint(allocator, "unknown --sw4-confirmed profile '{s}' for {s}; lane '{s}' requires '{s}' ({s})", .{ raw_conf, board, lane_info.lane, req_profile, req_fmt }),
            };
        };
        if (!std.mem.eql(u8, cp, req_profile)) {
            return .{
                .verdict = "CONFIG_ERROR",
                .exit_code = schema.exit_config_error,
                .board = board,
                .lane = lane_info.lane,
                .required_profile = req_profile,
                .required_switches = req_sw,
                .required_summary = req_fmt,
                .observed_profile = cp,
                .observed_switches = null,
                .operator_confirmed = true,
                .operator_confirmed_profile = cp,
                .verification_source = "operator_confirmed",
                .reason = try std.fmt.allocPrint(allocator, "SW4 mismatch: operator confirmed '{s}' but lane '{s}' requires '{s}' ({s})", .{ cp, lane_info.lane, req_profile, req_fmt }),
            };
        }
        confirmed_prof = cp;
    }

    var obs_opt: ?Sw4Observation = null;
    const probe_cmd = fs_util.trimWhitespace(opts.sw4_probe_cmd orelse envGet(opts.env, "RA8_HIL_SW4_PROBE_CMD"));
    if (probe_cmd.len > 0) {
        obs_opt = try runSw4Probe(allocator, io, probe_cmd, board, lane_info.lane, board_cfg, opts.env);
    } else {
        const actual = blk: {
            if (opts.sw4_actual) |a| {
                if (fs_util.trimWhitespace(a).len > 0) break :blk fs_util.trimWhitespace(a);
            }
            const s1 = envGet(opts.env, "RA8_HIL_SW4_STATE");
            if (s1.len > 0) break :blk s1;
            break :blk envGet(opts.env, "RA8_HIL_SW4_PROFILE");
        };
        if (actual.len > 0) {
            const p = try parseSw4Spec(allocator, actual, board_cfg);
            const ok = p.profile != null or p.switches != null;
            obs_opt = .{
                .source = "rig_env",
                .ok = ok,
                .profile = p.profile,
                .switches = p.switches,
                .error_msg = if (ok) "" else try std.fmt.allocPrint(allocator, "unrecognized SW4 value: '{s}'", .{actual}),
            };
        } else {
            const rig_path: ?[]const u8 = blk: {
                if (opts.rig_sw4_file) |rf| break :blk rf;
                const erf = envGet(opts.env, "RA8_HIL_RIG_SW4_FILE");
                if (erf.len > 0) break :blk erf;
                for (default_rig_sw4_files) |cand| {
                    if (fs_util.isFile(io, cand)) break :blk cand;
                }
                break :blk null;
            };
            if (rig_path) |rp| {
                obs_opt = try readRigSw4File(allocator, io, rp, board, board_cfg);
            } else if (opts.deployment_file) |df| {
                if (try readDeploymentSw4(allocator, io, df, board, board_cfg)) |dep| {
                    const p = try parseSw4Spec(allocator, dep, board_cfg);
                    const ok = p.profile != null or p.switches != null;
                    obs_opt = .{
                        .source = "deployment_config",
                        .ok = ok,
                        .profile = p.profile,
                        .switches = p.switches,
                        .error_msg = if (ok) "" else try std.fmt.allocPrint(allocator, "unrecognized deployment sw4_profile '{s}' for {s}", .{ dep, board }),
                    };
                }
            }
        }
    }

    if (obs_opt) |obs| {
        if (!obs.ok or obs.switches == null) {
            return .{
                .verdict = "CONFIG_ERROR",
                .exit_code = schema.exit_config_error,
                .board = board,
                .lane = lane_info.lane,
                .required_profile = req_profile,
                .required_switches = req_sw,
                .required_summary = req_fmt,
                .observed_profile = obs.profile,
                .observed_switches = obs.switches,
                .operator_confirmed = confirmed_prof != null,
                .operator_confirmed_profile = confirmed_prof,
                .verification_source = obs.source,
                .reason = try std.fmt.allocPrint(allocator, "SW4 verification failed via {s}: {s}", .{ obs.source, obs.error_msg }),
            };
        }
        const mismatches = try switchesMatchRequired(allocator, obs.switches.?, req_sw, lane_info.lane_defining_switches);
        const prof_mismatch = obs.profile != null and !std.mem.eql(u8, obs.profile.?, req_profile);
        if (mismatches.len > 0 or prof_mismatch) {
            const detail = if (mismatches.len > 0)
                try std.mem.join(allocator, "; ", mismatches)
            else
                try std.fmt.allocPrint(allocator, "observed profile '{s}'", .{obs.profile.?});
            return .{
                .verdict = "CONFIG_ERROR",
                .exit_code = schema.exit_config_error,
                .board = board,
                .lane = lane_info.lane,
                .required_profile = req_profile,
                .required_switches = req_sw,
                .required_summary = req_fmt,
                .observed_profile = obs.profile,
                .observed_switches = obs.switches,
                .operator_confirmed = confirmed_prof != null,
                .operator_confirmed_profile = confirmed_prof,
                .verification_source = obs.source,
                .reason = try std.fmt.allocPrint(allocator, "SW4 mismatch via {s}: {s}; lane '{s}' requires '{s}' ({s})", .{ obs.source, detail, lane_info.lane, req_profile, req_fmt }),
            };
        }
        const src_label = if (confirmed_prof != null)
            try std.fmt.allocPrint(allocator, "{s}+operator_confirmed", .{obs.source})
        else
            obs.source;
        return .{
            .verdict = "PASS",
            .exit_code = schema.exit_pass,
            .board = board,
            .lane = lane_info.lane,
            .required_profile = req_profile,
            .required_switches = req_sw,
            .required_summary = req_fmt,
            .observed_profile = obs.profile orelse req_profile,
            .observed_switches = obs.switches,
            .operator_confirmed = confirmed_prof != null,
            .operator_confirmed_profile = confirmed_prof,
            .verification_source = src_label,
            .reason = try std.fmt.allocPrint(allocator, "SW4 verified for {s} lane '{s}' ({s}: {s}) via {s}", .{ board, lane_info.lane, req_profile, req_fmt, src_label }),
        };
    }

    if (confirmed_prof) |cp| {
        return .{
            .verdict = "PASS",
            .exit_code = schema.exit_pass,
            .board = board,
            .lane = lane_info.lane,
            .required_profile = req_profile,
            .required_switches = req_sw,
            .required_summary = req_fmt,
            .observed_profile = cp,
            .observed_switches = try cloneSwitchMap(allocator, req_sw),
            .operator_confirmed = true,
            .operator_confirmed_profile = cp,
            .verification_source = "operator_confirmed",
            .reason = try std.fmt.allocPrint(allocator, "SW4 confirmed by operator for {s} lane '{s}' ({s}: {s})", .{ board, lane_info.lane, req_profile, req_fmt }),
        };
    }

    return .{
        .verdict = "CONFIG_ERROR",
        .exit_code = schema.exit_config_error,
        .board = board,
        .lane = lane_info.lane,
        .required_profile = req_profile,
        .required_switches = req_sw,
        .required_summary = req_fmt,
        .observed_profile = null,
        .observed_switches = null,
        .operator_confirmed = false,
        .operator_confirmed_profile = null,
        .verification_source = "unverified",
        .reason = try std.fmt.allocPrint(allocator, "SW4 state unverified for {s} lane '{s}'; required profile '{s}' ({s}). Pass --sw4-confirmed {s}, set RA8_HIL_SW4_PROFILE, configure a rig SW4 file, or provide --sw4-probe-cmd.", .{ board, lane_info.lane, req_profile, req_fmt, req_profile }),
    };
}

pub fn writeSw4ResultJson(w: anytype, r: Sw4Result) !void {
    try w.writeAll("{\"verdict\": ");
    try fs_util.writeJsonString(w, r.verdict);
    try w.print(", \"exit_code\": {d}, \"board\": ", .{r.exit_code});
    try fs_util.writeJsonString(w, r.board);
    try w.writeAll(", \"lane\": ");
    try fs_util.writeJsonString(w, r.lane);
    try w.writeAll(", \"required_profile\": ");
    if (r.required_profile) |p| try fs_util.writeJsonString(w, p) else try w.writeAll("null");
    try w.writeAll(", \"required_switches\": ");
    if (r.required_switches) |m| try fs_util.writeJsonValue(w, .{ .object = m }) else try w.writeAll("null");
    try w.writeAll(", \"required_summary\": ");
    if (r.required_summary) |s| try fs_util.writeJsonString(w, s) else try w.writeAll("null");
    try w.writeAll(", \"observed_profile\": ");
    if (r.observed_profile) |p| try fs_util.writeJsonString(w, p) else try w.writeAll("null");
    try w.writeAll(", \"observed_switches\": ");
    if (r.observed_switches) |m| try fs_util.writeJsonValue(w, .{ .object = m }) else try w.writeAll("null");
    try w.print(", \"operator_confirmed\": {}, \"operator_confirmed_profile\": ", .{r.operator_confirmed});
    if (r.operator_confirmed_profile) |p| try fs_util.writeJsonString(w, p) else try w.writeAll("null");
    try w.writeAll(", \"verification_source\": ");
    try fs_util.writeJsonString(w, r.verification_source);
    try w.writeAll(", \"reason\": ");
    try fs_util.writeJsonString(w, r.reason);
    try w.writeAll("}\n");
}

pub fn writeRunSummary(
    allocator: std.mem.Allocator,
    io: std.Io,
    summary_path: []const u8,
    verdict: []const u8,
    exit_code: i64,
    board: []const u8,
    lane: []const u8,
    sw4_json: []const u8,
    coproc_json: []const u8,
    cases_file: []const u8,
    skip_reason: []const u8,
) !void {
    const CaseRow = struct { id: []const u8, verdict: []const u8, reason: ?[]const u8 };
    var cases: std.ArrayList(CaseRow) = .empty;
    var passed: usize = 0;
    var failed: usize = 0;
    var skipped: usize = 0;
    if (cases_file.len > 0 and fs_util.isFile(io, cases_file)) {
        const text = try fs_util.readFileAlloc(allocator, io, cases_file);
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |raw| {
            const line = fs_util.trimWhitespace(raw);
            if (line.len == 0) continue;
            var cols = std.mem.splitScalar(u8, line, '\t');
            const id = cols.next() orelse continue;
            const v = cols.next() orelse continue;
            const reason = cols.next();
            if (std.mem.eql(u8, v, "PASS")) passed += 1 else if (std.mem.eql(u8, v, "FAIL")) failed += 1 else if (std.mem.eql(u8, v, "SKIP")) skipped += 1;
            try cases.append(allocator, .{ .id = id, .verdict = v, .reason = if (reason != null and reason.?.len > 0) reason else null });
        }
    }

    var buf: std.ArrayList(u8) = .empty;
    var aw = std.Io.Writer.Allocating.fromArrayList(allocator, &buf);
    const w = &aw.writer;
    try w.writeAll("{\n  \"schema_version\": 1,\n  \"verdict\": ");
    try fs_util.writeJsonString(w, verdict);
    try w.print(",\n  \"exit_code\": {d},\n  \"board\": ", .{exit_code});
    try fs_util.writeJsonString(w, board);
    try w.writeAll(",\n  \"lane\": ");
    try fs_util.writeJsonString(w, lane);
    try w.writeAll(",\n  \"sw4\": ");
    if (fs_util.trimWhitespace(sw4_json).len > 0) try w.writeAll(fs_util.trimWhitespace(sw4_json)) else try w.writeAll("null");
    try w.writeAll(",\n  \"coprocessor_probe\": ");
    if (fs_util.trimWhitespace(coproc_json).len > 0) try w.writeAll(fs_util.trimWhitespace(coproc_json)) else try w.writeAll("null");
    try w.print(",\n  \"counts\": {{\n    \"total\": {d},\n    \"passed\": {d},\n    \"failed\": {d},\n    \"skipped\": {d}\n  }},\n  \"cases\": [", .{ cases.items.len, passed, failed, skipped });
    for (cases.items, 0..) |c, i| {
        if (i > 0) try w.writeAll(", ");
        try w.writeAll("{\"id\": ");
        try fs_util.writeJsonString(w, c.id);
        try w.writeAll(", \"verdict\": ");
        try fs_util.writeJsonString(w, c.verdict);
        if (c.reason) |r| {
            try w.writeAll(", \"reason\": ");
            try fs_util.writeJsonString(w, r);
        }
        try w.writeByte('}');
    }
    try w.writeByte(']');
    if (skip_reason.len > 0) {
        try w.writeAll(",\n  \"skip_reason\": ");
        try fs_util.writeJsonString(w, skip_reason);
    }
    try w.writeAll("\n}\n");
    var owned = aw.toArrayList();
    defer owned.deinit(allocator);
    try fs_util.writeFileAtomic(allocator, io, summary_path, owned.items);
}
