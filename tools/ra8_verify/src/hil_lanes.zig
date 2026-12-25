//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native parser for `ci/hil-lanes.json`: extracts board/lane contracts,
//! `app_roots`, SW4 profiles, and coprocessor probes for `check-parity`
//! and `manifest export-json`.

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub const Sw4Profile = struct {
    name: []const u8,
    description: []const u8,
    switches: [8][]const u8,
    has_switches: bool,
    pins_env_source: ?[]const u8 = null,
};

pub const CoprocessorProbe = struct {
    device: []const u8,
    probe_case_id: []const u8,
    probe_app: []const u8,
    present_banner: []const u8,
    absent_banner_pattern: []const u8,
    on_absent: []const u8,
};

pub const LaneSpec = struct {
    board: []const u8,
    lane: []const u8,
    canonical_id: []const u8,
    description: []const u8,
    app_roots: []const []const u8,
    required_sw4_profile: ?[]const u8 = null,
    coprocessor_probe: ?CoprocessorProbe = null,
};

pub const BoardSpec = struct {
    name: []const u8,
    default_lane: []const u8,
    sw4_profiles: []const Sw4Profile,
    lanes: []const LaneSpec,
};

pub const HilLanesConfig = struct {
    schema_version: i64,
    boards: []const BoardSpec,

    pub fn findLaneByCanonical(self: *const HilLanesConfig, lane_id: []const u8) ?LaneSpec {
        for (self.boards) |b| {
            for (b.lanes) |l| {
                if (std.mem.eql(u8, l.canonical_id, lane_id)) return l;
                if (std.mem.eql(u8, l.lane, b.default_lane) and std.mem.eql(u8, b.name, lane_id)) return l;
            }
        }
        return null;
    }

    pub fn findLaneForRelDir(self: *const HilLanesConfig, rel_dir: []const u8) ?LaneSpec {
        for (self.boards) |b| {
            for (b.lanes) |l| {
                for (l.app_roots) |root| {
                    if (std.mem.startsWith(u8, rel_dir, root)) {
                        if (rel_dir.len > root.len and rel_dir[root.len] == '/') return l;
                    }
                }
            }
        }
        return null;
    }

    pub fn hasSw4Profile(self: *const HilLanesConfig, board_name: []const u8, profile_name: []const u8) bool {
        for (self.boards) |b| {
            if (!std.mem.eql(u8, b.name, board_name)) continue;
            for (b.sw4_profiles) |p| {
                if (std.mem.eql(u8, p.name, profile_name)) return true;
            }
        }
        return false;
    }

    pub fn isKnownLaneId(self: *const HilLanesConfig, lane_id: []const u8) bool {
        if (std.mem.eql(u8, lane_id, "ra8p1")) return true;
        return self.findLaneByCanonical(lane_id) != null;
    }
};

pub fn loadHilLanes(arena: std.mem.Allocator, io: std.Io, repo_root: []const u8) !HilLanesConfig {
    const path = try fs_util.joinRel(arena, repo_root, "ci/hil-lanes.json");
    const content = try fs_util.readFileAlloc(arena, io, path);
    return parseHilLanesJson(arena, content);
}

pub fn parseHilLanesJson(arena: std.mem.Allocator, content: []const u8) !HilLanesConfig {
    const parsed = try std.json.parseFromSlice(std.json.Value, arena, content, .{});
    const root_obj = switch (parsed.value) {
        .object => |m| m,
        else => return error.InvalidHilLanesJson,
    };
    const schema_ver = fs_util.jsonObjInt(root_obj, "schema_version") orelse return error.InvalidHilLanesJson;
    const boards_obj = fs_util.jsonObjMap(root_obj, "boards") orelse return error.InvalidHilLanesJson;

    var board_names: std.ArrayList([]const u8) = .empty;
    var bit = boards_obj.iterator();
    while (bit.next()) |e| try board_names.append(arena, e.key_ptr.*);
    fs_util.sortStrings(board_names.items);

    var boards: std.ArrayList(BoardSpec) = .empty;
    for (board_names.items) |bname| {
        const bobj = fs_util.jsonObjMap(boards_obj, bname) orelse return error.InvalidHilLanesJson;
        const default_lane = fs_util.jsonObjStr(bobj, "default_lane") orelse "default";

        var profiles: std.ArrayList(Sw4Profile) = .empty;
        if (fs_util.jsonObjMap(bobj, "sw4_profiles")) |pobj| {
            var pnames: std.ArrayList([]const u8) = .empty;
            var pit = pobj.iterator();
            while (pit.next()) |pe| try pnames.append(arena, pe.key_ptr.*);
            fs_util.sortStrings(pnames.items);

            for (pnames.items) |pname| {
                const prof = fs_util.jsonObjMap(pobj, pname) orelse continue;
                var switches: [8][]const u8 = .{ "OFF", "OFF", "OFF", "OFF", "OFF", "OFF", "OFF", "OFF" };
                var has_sw = false;
                if (fs_util.jsonObjMap(prof, "switches")) |sw_obj| {
                    has_sw = true;
                    const keys = [_][]const u8{ "1", "2", "3", "4", "5", "6", "7", "8" };
                    for (keys, 0..) |k, idx| {
                        if (fs_util.jsonObjStr(sw_obj, k)) |v| switches[idx] = v;
                    }
                }
                try profiles.append(arena, .{
                    .name = pname,
                    .description = fs_util.jsonObjStr(prof, "description") orelse "",
                    .switches = switches,
                    .has_switches = has_sw,
                    .pins_env_source = fs_util.jsonObjStr(prof, "pins_env_source"),
                });
            }
        }

        var lanes: std.ArrayList(LaneSpec) = .empty;
        if (fs_util.jsonObjMap(bobj, "lanes")) |lobj| {
            var lnames: std.ArrayList([]const u8) = .empty;
            var lit = lobj.iterator();
            while (lit.next()) |le| try lnames.append(arena, le.key_ptr.*);
            fs_util.sortStrings(lnames.items);

            for (lnames.items) |lname| {
                const lmap = fs_util.jsonObjMap(lobj, lname) orelse continue;
                var roots: std.ArrayList([]const u8) = .empty;
                if (fs_util.jsonObjArray(lmap, "app_roots")) |arr| {
                    for (arr) |item| {
                        switch (item) {
                            .string => |s| try roots.append(arena, std.mem.trimEnd(u8, s, "/")),
                            else => {},
                        }
                    }
                }
                var probe: ?CoprocessorProbe = null;
                if (fs_util.jsonObjMap(lmap, "coprocessor_probe")) |pmap| {
                    probe = .{
                        .device = fs_util.jsonObjStr(pmap, "device") orelse "",
                        .probe_case_id = fs_util.jsonObjStr(pmap, "probe_case_id") orelse "",
                        .probe_app = fs_util.jsonObjStr(pmap, "probe_app") orelse "",
                        .present_banner = fs_util.jsonObjStr(pmap, "present_banner") orelse "",
                        .absent_banner_pattern = fs_util.jsonObjStr(pmap, "absent_banner_pattern") orelse "",
                        .on_absent = fs_util.jsonObjStr(pmap, "on_absent") orelse "SKIP",
                    };
                }
                const canonical = if (std.mem.eql(u8, lname, default_lane))
                    bname
                else
                    try std.fmt.allocPrint(arena, "{s}:{s}", .{ bname, lname });

                try lanes.append(arena, .{
                    .board = bname,
                    .lane = lname,
                    .canonical_id = canonical,
                    .description = fs_util.jsonObjStr(lmap, "description") orelse "",
                    .app_roots = try roots.toOwnedSlice(arena),
                    .required_sw4_profile = fs_util.jsonObjStr(lmap, "required_sw4_profile"),
                    .coprocessor_probe = probe,
                });
            }
        }

        try boards.append(arena, .{
            .name = bname,
            .default_lane = default_lane,
            .sw4_profiles = try profiles.toOwnedSlice(arena),
            .lanes = try lanes.toOwnedSlice(arena),
        });
    }

    return .{
        .schema_version = schema_ver,
        .boards = try boards.toOwnedSlice(arena),
    };
}
