//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig CLI (`ra8_emu_hil`) replacing Python/shell helpers in scripts/emu and scripts/hil.

const std = @import("std");
const lib = @import("ra8_emu_hil");
const fs_util = lib.fs_util;
const schema = lib.hil_schema;
const sw4 = lib.hil_sw4;
const fixtures = lib.emu_fixtures;
const resolve = lib.emu_resolve;
const probes = lib.hil_probes;

fn usage(w: anytype) !void {
    try w.writeAll(
        \\Usage: ra8_emu_hil <subcommand> [options]
        \\  hil-lanes <validate|resolve-lane|discover-apps|check-sw4|write-summary> ...
        \\  epub-pack --input-dir <dir> --output <epub>
        \\  ppm-colors --ppm <path>
        \\  emu-extra-args --app <name> [--sd-image <p>] [--button-sw1 <p>]
        \\  uart-expect --app <name> [--repo-root <dir>]
        \\  manifest-hashes --manifest <path>
        \\  is-yield [--json <str>]
        \\  override-write --out <path> [--commit <sha>] [--force-recompile <bool>]
        \\  override-get --file <path> --field <commit|force_recompile>
        \\  json-field (--json <str> | --file <path>) --field <key> [--default-empty]
        \\  cache-key --commit <sha> --arch <a> --zig-ver <v> --flags <f>
        \\  c6-eval --log <path> [--uart-rc <n>] [--absent-pattern <pat>]
        \\  eval-uart --log <path> --expect <s> [--expect-negative <pipe_expr>]
        \\  extract-rtt --log <path>
        \\  --selftest
        \\  -h, --help
        \\
    );
}

fn nextArg(args: []const []const u8, i: *usize, flag: []const u8, err: anytype) !?[]const u8 {
    if (i.* + 1 >= args.len) {
        try err.print("ra8_emu_hil: {s} requires a value\n", .{flag});
        return null;
    }
    i.* += 1;
    return args[i.*];
}

fn resolveRepoRoot(allocator: std.mem.Allocator, io: std.Io, env: *const std.process.Environ.Map) ![]const u8 {
    if (env.get("RA8_REPO_ROOT")) |r| {
        if (r.len > 0) return allocator.dupe(u8, r);
    }
    const cwd = try std.process.currentPathAlloc(io, allocator);
    var cur: []const u8 = cwd;
    while (true) {
        const probe = try std.fs.path.join(allocator, &.{ cur, "ci", "hil-lanes.json" });
        if (fs_util.isFile(io, probe)) return cur;
        const parent = std.fs.path.dirname(cur) orelse break;
        if (std.mem.eql(u8, parent, cur)) break;
        cur = parent;
    }
    return ".";
}

fn cmdHilLanes(
    allocator: std.mem.Allocator,
    io: std.Io,
    env: *const std.process.Environ.Map,
    args: []const []const u8,
    out: anytype,
    err: anytype,
) !u8 {
    const default_root = try resolveRepoRoot(allocator, io, env);
    var repo_root: []const u8 = default_root;
    var config_path: ?[]const u8 = null;
    var subcmd: ?[]const u8 = null;
    var sub_args: std.ArrayList([]const u8) = .empty;

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (subcmd == null and std.mem.eql(u8, a, "--config")) {
            config_path = (try nextArg(args, &i, a, err)) orelse return schema.exit_usage_error;
        } else if (subcmd == null and std.mem.eql(u8, a, "--repo-root")) {
            repo_root = (try nextArg(args, &i, a, err)) orelse return schema.exit_usage_error;
        } else if (subcmd == null) {
            subcmd = a;
        } else {
            try sub_args.append(allocator, a);
        }
    }

    const cmd = subcmd orelse {
        try err.writeAll("hil-lanes: subcommand required\n");
        return schema.exit_usage_error;
    };
    const cfg = config_path orelse try std.fs.path.join(allocator, &.{ repo_root, "ci", "hil-lanes.json" });

    if (std.mem.eql(u8, cmd, "write-summary")) {
        return cmdWriteSummary(allocator, io, sub_args.items, err);
    }

    const check_pins = std.mem.eql(u8, cmd, "validate") and !sliceHas(sub_args.items, "--no-pins-check");
    var ctx = (try schema.loadAndValidate(allocator, io, cfg, repo_root, check_pins, err)) orelse return schema.exit_usage_error;
    defer ctx.deinit();

    if (std.mem.eql(u8, cmd, "validate")) {
        const boards = fs_util.jsonObjMap(ctx.root_obj, "boards") orelse {
            try err.writeAll("hil-lanes validate: missing boards object\n");
            return schema.exit_usage_error;
        };
        const bnames = try allocator.dupe([]const u8, boards.keys());
        std.mem.sort([]const u8, bnames, {}, fs_util.strLessThan);
        try out.writeAll("hil-lanes valid: {");
        for (bnames, 0..) |b, bi| {
            if (bi > 0) try out.writeAll(", ");
            try out.print("'{s}': [", .{b});
            const board_obj = fs_util.jsonObjMap(boards, b) orelse {
                try err.print("hil-lanes validate: missing board \'{s}\' object\n", .{b});
                return schema.exit_usage_error;
            };
            const lanes = fs_util.jsonObjMap(board_obj, "lanes") orelse {
                try err.print("hil-lanes validate: missing lanes object for board \'{s}\'\n", .{b});
                return schema.exit_usage_error;
            };
            const lnames = try allocator.dupe([]const u8, lanes.keys());
            std.mem.sort([]const u8, lnames, {}, fs_util.strLessThan);
            for (lnames, 0..) |l, li| {
                if (li > 0) try out.writeAll(", ");
                try out.print("'{s}'", .{l});
            }
            try out.writeByte(']');
        }
        try out.writeAll("}\n");
        return schema.exit_pass;
    } else if (std.mem.eql(u8, cmd, "resolve-lane")) {
        var board: ?[]const u8 = null;
        var lane: ?[]const u8 = null;
        var app_dir: ?[]const u8 = null;
        var manifest: ?[]const u8 = null;
        var case_ids: std.ArrayList([]const u8) = .empty;
        var si: usize = 0;
        while (si < sub_args.items.len) : (si += 1) {
            const sa = sub_args.items[si];
            if (std.mem.eql(u8, sa, "--board")) {
                board = (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, sa, "--lane")) {
                lane = (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, sa, "--app-dir")) {
                app_dir = (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, sa, "--manifest")) {
                manifest = (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, sa, "--case-id")) {
                try case_ids.append(allocator, (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error);
            } else {
                try err.print("hil-lanes resolve-lane: unknown argument {s}\n", .{sa});
                return schema.exit_usage_error;
            }
        }
        const b = board orelse {
            try err.writeAll("hil-lanes resolve-lane: --board required\n");
            return schema.exit_usage_error;
        };
        if (manifest) |mp| {
            const mb = fs_util.readFileAlloc(allocator, io, mp) catch |e| {
                try err.print("hil-lanes: failed to read manifest {s}: {s}\n", .{ mp, @errorName(e) });
                return schema.exit_usage_error;
            };
            const mparsed = try std.json.parseFromSlice(std.json.Value, allocator, mb, .{});
            if (mparsed.value == .object) {
                if (lane == null) lane = fs_util.jsonObjStr(mparsed.value.object, "lane");
                if (fs_util.jsonObjArr(mparsed.value.object, "cases")) |cases| {
                    for (cases) |c| {
                        if (c == .object) {
                            if (fs_util.jsonObjStr(c.object, "id")) |cid| try case_ids.append(allocator, cid);
                        }
                    }
                }
            }
        }
        const res = (try schema.resolveLane(allocator, ctx.root_obj, b, lane, app_dir, case_ids.items, err)) orelse return schema.exit_usage_error;
        try schema.writeResolvedLaneJson(out, res);
        return schema.exit_pass;
    } else if (std.mem.eql(u8, cmd, "discover-apps")) {
        var board: ?[]const u8 = null;
        var lane: ?[]const u8 = null;
        var as_json = false;
        var si: usize = 0;
        while (si < sub_args.items.len) : (si += 1) {
            const sa = sub_args.items[si];
            if (std.mem.eql(u8, sa, "--board")) {
                board = (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, sa, "--lane")) {
                lane = (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, sa, "--json")) {
                as_json = true;
            } else {
                try err.print("hil-lanes discover-apps: unknown argument {s}\n", .{sa});
                return schema.exit_usage_error;
            }
        }
        const b = board orelse return schema.exit_usage_error;
        const l = lane orelse return schema.exit_usage_error;
        const apps = (try schema.discoverLaneApps(allocator, io, ctx.root_obj, b, l, repo_root, err)) orelse return schema.exit_usage_error;
        if (as_json) {
            try out.writeAll("[\n");
            for (apps, 0..) |app, idx| {
                if (idx > 0) try out.writeAll(",\n");
                try out.writeAll("  ");
                try fs_util.writeJsonString(out, app);
            }
            try out.writeAll("\n]\n");
        } else {
            for (apps) |app| try out.print("{s}\n", .{app});
        }
        return schema.exit_pass;
    } else if (std.mem.eql(u8, cmd, "check-sw4")) {
        var board: ?[]const u8 = null;
        var lane: ?[]const u8 = null;
        var opts: sw4.Sw4VerifyOptions = .{ .env = env };
        var case_ids: std.ArrayList([]const u8) = .empty;
        var si: usize = 0;
        while (si < sub_args.items.len) : (si += 1) {
            const sa = sub_args.items[si];
            if (std.mem.eql(u8, sa, "--board")) {
                board = (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, sa, "--lane")) {
                lane = (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, sa, "--app-dir")) {
                opts.app_dir = (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, sa, "--case-id")) {
                try case_ids.append(allocator, (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error);
            } else if (std.mem.eql(u8, sa, "--sw4-confirmed")) {
                opts.sw4_confirmed = (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, sa, "--sw4-actual")) {
                opts.sw4_actual = (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, sa, "--sw4-probe-cmd")) {
                opts.sw4_probe_cmd = (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, sa, "--rig-sw4-file")) {
                opts.rig_sw4_file = (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, sa, "--deployment-file")) {
                opts.deployment_file = (try nextArg(sub_args.items, &si, sa, err)) orelse return schema.exit_usage_error;
            } else {
                try err.print("hil-lanes check-sw4: unknown argument {s}\n", .{sa});
                return schema.exit_usage_error;
            }
        }
        opts.case_ids = case_ids.items;
        const b = board orelse {
            try err.writeAll("hil-lanes check-sw4: --board required\n");
            return schema.exit_usage_error;
        };
        const res = (try sw4.verifySw4(allocator, io, ctx.root_obj, b, lane, opts, err)) orelse return schema.exit_usage_error;
        try sw4.writeSw4ResultJson(out, res);
        if (!std.mem.eql(u8, res.verdict, "PASS")) {
            try err.print("CONFIG_ERROR: {s}\n", .{res.reason});
        }
        return res.exit_code;
    }

    try err.print("hil-lanes: unknown subcommand '{s}'\n", .{cmd});
    return schema.exit_usage_error;
}

fn cmdWriteSummary(allocator: std.mem.Allocator, io: std.Io, args: []const []const u8, err: anytype) !u8 {
    var output: ?[]const u8 = null;
    var verdict: ?[]const u8 = null;
    var exit_code: ?i64 = null;
    var board: ?[]const u8 = null;
    var lane: ?[]const u8 = null;
    var sw4_json: []const u8 = "";
    var coproc_json: []const u8 = "";
    var cases_file: []const u8 = "";
    var skip_reason: []const u8 = "";

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "--output")) {
            output = (try nextArg(args, &i, a, err)) orelse return schema.exit_usage_error;
        } else if (std.mem.eql(u8, a, "--verdict")) {
            verdict = (try nextArg(args, &i, a, err)) orelse return schema.exit_usage_error;
        } else if (std.mem.eql(u8, a, "--exit-code")) {
            const s = (try nextArg(args, &i, a, err)) orelse return schema.exit_usage_error;
            exit_code = std.fmt.parseInt(i64, s, 10) catch return schema.exit_usage_error;
        } else if (std.mem.eql(u8, a, "--board")) {
            board = (try nextArg(args, &i, a, err)) orelse return schema.exit_usage_error;
        } else if (std.mem.eql(u8, a, "--lane")) {
            lane = (try nextArg(args, &i, a, err)) orelse return schema.exit_usage_error;
        } else if (std.mem.eql(u8, a, "--sw4-json")) {
            sw4_json = (try nextArg(args, &i, a, err)) orelse return schema.exit_usage_error;
        } else if (std.mem.eql(u8, a, "--coprocessor-json")) {
            coproc_json = (try nextArg(args, &i, a, err)) orelse return schema.exit_usage_error;
        } else if (std.mem.eql(u8, a, "--cases-file")) {
            cases_file = (try nextArg(args, &i, a, err)) orelse return schema.exit_usage_error;
        } else if (std.mem.eql(u8, a, "--skip-reason")) {
            skip_reason = (try nextArg(args, &i, a, err)) orelse return schema.exit_usage_error;
        } else {
            try err.print("hil-lanes write-summary: unknown argument {s}\n", .{a});
            return schema.exit_usage_error;
        }
    }
    try sw4.writeRunSummary(
        allocator,
        io,
        output orelse return schema.exit_usage_error,
        verdict orelse return schema.exit_usage_error,
        exit_code orelse return schema.exit_usage_error,
        board orelse return schema.exit_usage_error,
        lane orelse return schema.exit_usage_error,
        sw4_json,
        coproc_json,
        cases_file,
        skip_reason,
    );
    return schema.exit_pass;
}

fn sliceHas(items: []const []const u8, target: []const u8) bool {
    for (items) |it| {
        if (std.mem.eql(u8, it, target)) return true;
    }
    return false;
}

fn runSelftest(allocator: std.mem.Allocator, io: std.Io, env: *const std.process.Environ.Map, out: anytype, err: anytype) !u8 {
    const repo_root = try resolveRepoRoot(allocator, io, env);
    const cfg = try std.fs.path.join(allocator, &.{ repo_root, "ci", "hil-lanes.json" });
    var ctx = (try schema.loadAndValidate(allocator, io, cfg, repo_root, true, err)) orelse return 1;
    defer ctx.deinit();

    const c6_apps = (try schema.discoverLaneApps(allocator, io, ctx.root_obj, "ek-ra8d2", "c6", repo_root, err)) orelse return 1;
    if (c6_apps.len == 0) return 1;

    const ppm = "P6\n2 1\n255\n\x00\x00\x00\xff\x00\x00";
    if ((try fixtures.countPpmColors(allocator, ppm)) != 2) return 1;

    if (!resolve.isYieldRequested(allocator, "{\"Phase\":\"yield_requested\"}")) return 1;
    if (resolve.isYieldRequested(allocator, "{\"Phase\":\"active\"}")) return 1;

    if (probes.classifyC6ProbeLog(0, "", "absent") != schema.exit_pass) return 1;
    if (probes.classifyC6ProbeLog(1, "HardFault", "absent") != schema.exit_fail) return 1;
    if (probes.classifyC6ProbeLog(1, "c6_probe: FAIL no esp-hosted frame", "no esp-hosted frame") != schema.exit_skip_probe) return 1;

    try out.print("ra8_emu_hil --selftest: PASS (schema, c6_apps={d}, ppm, yield, c6_eval)\n", .{c6_apps.len});
    return 0;
}

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const allocator = init.arena.allocator();
    const raw_args = try init.minimal.args.toSlice(allocator);
    const args = try allocator.alloc([]const u8, raw_args.len);
    for (args, raw_args) |*dst, src| dst.* = src;

    var out_buf: [4096]u8 = undefined;
    var err_buf: [4096]u8 = undefined;
    var out_w = std.Io.File.stdout().writer(io, &out_buf);
    var err_w = std.Io.File.stderr().writer(io, &err_buf);
    const out = &out_w.interface;
    const err = &err_w.interface;
    defer {
        out.flush() catch {};
        err.flush() catch {};
    }

    if (args.len < 2 or std.mem.eql(u8, args[1], "-h") or std.mem.eql(u8, args[1], "--help")) {
        try usage(out);
        return if (args.len < 2) schema.exit_usage_error else schema.exit_pass;
    }

    const cmd = args[1];
    const rest = args[2..];

    if (std.mem.eql(u8, cmd, "--selftest")) {
        return runSelftest(allocator, io, init.environ_map, out, err);
    } else if (std.mem.eql(u8, cmd, "hil-lanes")) {
        return cmdHilLanes(allocator, io, init.environ_map, rest, out, err);
    } else if (std.mem.eql(u8, cmd, "epub-pack")) {
        var input_dir: ?[]const u8 = null;
        var output: ?[]const u8 = null;
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--input-dir")) {
                input_dir = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--output")) {
                output = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else return schema.exit_usage_error;
        }
        try fixtures.packEpubDir(allocator, io, input_dir orelse return schema.exit_usage_error, output orelse return schema.exit_usage_error);
        return 0;
    } else if (std.mem.eql(u8, cmd, "ppm-colors")) {
        var ppm_path: ?[]const u8 = null;
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--ppm")) {
                ppm_path = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else return schema.exit_usage_error;
        }
        const bytes = fs_util.readFileAlloc(allocator, io, ppm_path orelse return schema.exit_usage_error) catch {
            try out.writeAll("0\n");
            return 0;
        };
        const count = try fixtures.countPpmColors(allocator, bytes);
        try out.print("{d}\n", .{count});
        return 0;
    } else if (std.mem.eql(u8, cmd, "emu-extra-args")) {
        var app: ?[]const u8 = null;
        var sd_img: []const u8 = "";
        var sw1: []const u8 = "";
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--app")) {
                app = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--sd-image")) {
                sd_img = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--button-sw1")) {
                sw1 = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else return schema.exit_usage_error;
        }
        const rendered = try fixtures.formatEmuExtraArgs(allocator, app orelse return schema.exit_usage_error, sd_img, sw1);
        try out.writeAll(rendered);
        return 0;
    } else if (std.mem.eql(u8, cmd, "uart-expect")) {
        var app: ?[]const u8 = null;
        var repo_root: []const u8 = try resolveRepoRoot(allocator, io, init.environ_map);
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--app")) {
                app = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--repo-root")) {
                repo_root = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else return schema.exit_usage_error;
        }
        if (try fixtures.resolveUartExpect(allocator, io, repo_root, app orelse return schema.exit_usage_error)) |exp| {
            try out.writeAll(exp);
        }
        return 0;
    } else if (std.mem.eql(u8, cmd, "manifest-hashes")) {
        var manifest_path: ?[]const u8 = null;
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--manifest")) {
                manifest_path = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else return schema.exit_usage_error;
        }
        try resolve.printManifestHashes(allocator, io, manifest_path orelse return schema.exit_usage_error, out);
        return 0;
    } else if (std.mem.eql(u8, cmd, "is-yield")) {
        var json_arg: ?[]const u8 = null;
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--json")) {
                json_arg = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else return schema.exit_usage_error;
        }
        const bytes = json_arg orelse try fs_util.readStdinAlloc(allocator, io);
        return if (resolve.isYieldRequested(allocator, bytes)) 0 else 1;
    } else if (std.mem.eql(u8, cmd, "override-write")) {
        var out_path: ?[]const u8 = null;
        var commit: []const u8 = "";
        var force: []const u8 = "";
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--out")) {
                out_path = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--commit")) {
                commit = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--force-recompile")) {
                force = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else return schema.exit_usage_error;
        }
        try resolve.writeOverrideJson(allocator, io, out_path orelse return schema.exit_usage_error, commit, force);
        return 0;
    } else if (std.mem.eql(u8, cmd, "override-get")) {
        var file_path: ?[]const u8 = null;
        var field: ?[]const u8 = null;
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--file")) {
                file_path = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--field")) {
                field = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else return schema.exit_usage_error;
        }
        const val = try resolve.readOverrideField(allocator, io, file_path orelse return schema.exit_usage_error, field orelse return schema.exit_usage_error);
        try out.print("{s}\n", .{val});
        return 0;
    } else if (std.mem.eql(u8, cmd, "json-field")) {
        var json_s: ?[]const u8 = null;
        var file_p: ?[]const u8 = null;
        var field: ?[]const u8 = null;
        var default_empty = false;
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--json")) {
                json_s = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--file")) {
                file_p = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--field")) {
                field = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--default-empty")) {
                default_empty = true;
            } else return schema.exit_usage_error;
        }
        const bytes = if (json_s) |js| js else if (file_p) |fp| try fs_util.readFileAlloc(allocator, io, fp) else return schema.exit_usage_error;
        const val = (try resolve.formatJsonField(allocator, bytes, field orelse return schema.exit_usage_error)) orelse {
            if (default_empty) {
                try out.writeAll("\n");
                return 0;
            }
            return 1;
        };
        try out.print("{s}\n", .{val});
        return 0;
    } else if (std.mem.eql(u8, cmd, "cache-key")) {
        var commit: []const u8 = "";
        var arch: []const u8 = "";
        var zig_ver: []const u8 = "";
        var flags: []const u8 = "";
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--commit")) {
                commit = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--arch")) {
                arch = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--zig-ver")) {
                zig_ver = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--flags")) {
                flags = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else return schema.exit_usage_error;
        }
        const key = try resolve.formatCacheKey(allocator, commit, arch, zig_ver, flags);
        try out.writeAll(key);
        return 0;
    } else if (std.mem.eql(u8, cmd, "c6-eval")) {
        var log_p: ?[]const u8 = null;
        var uart_rc: i64 = 1;
        var absent_pat: []const u8 = "c6_probe: FAIL no esp-hosted frame";
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--log")) {
                log_p = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--uart-rc")) {
                const s = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
                uart_rc = std.fmt.parseInt(i64, s, 10) catch return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--absent-pattern")) {
                absent_pat = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else return schema.exit_usage_error;
        }
        const text = fs_util.readFileAlloc(allocator, io, log_p orelse return schema.exit_usage_error) catch "";
        return probes.classifyC6ProbeLog(uart_rc, text, absent_pat);
    } else if (std.mem.eql(u8, cmd, "eval-uart")) {
        var log_p: ?[]const u8 = null;
        var expect: ?[]const u8 = null;
        var neg: []const u8 = "";
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--log")) {
                log_p = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--expect")) {
                expect = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else if (std.mem.eql(u8, rest[i], "--expect-negative")) {
                neg = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else return schema.exit_usage_error;
        }
        const text = try fs_util.readFileAlloc(allocator, io, log_p orelse return schema.exit_usage_error);
        return if (probes.evaluateBannerLog(text, expect orelse return schema.exit_usage_error, neg)) 0 else 1;
    } else if (std.mem.eql(u8, cmd, "extract-rtt")) {
        var log_p: ?[]const u8 = null;
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--log")) {
                log_p = (try nextArg(rest, &i, rest[i], err)) orelse return schema.exit_usage_error;
            } else return schema.exit_usage_error;
        }
        const text = try fs_util.readFileAlloc(allocator, io, log_p orelse return schema.exit_usage_error);
        const ascii = try probes.extractRttAscii(allocator, text);
        try out.writeAll(ascii);
        return 0;
    }

    try err.print("ra8_emu_hil: unknown subcommand '{s}'\n", .{cmd});
    return schema.exit_usage_error;
}
