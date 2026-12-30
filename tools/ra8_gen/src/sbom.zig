//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CycloneDX 1.5 SBOM generator, freshness check, and OSV commit manifest (`RA8FW-1579`).

const std = @import("std");
const fs_util = @import("fs_util.zig");
const reg = @import("sbom_registry.zig");
const selftest = @import("sbom_selftest.zig");

pub const sbom_rel_path = "docs/sbom/ra8-firmware.cdx.json";
const generator_name = "ra8_gen sbom";
const project_name = "ra8-firmware";
const digest_alg = "SHA-256";
const git_mode_symlink = "120000";
const component_file_floor: usize = 1;
const total_file_floor: usize = 3;

pub const GitEntry = struct {
    mode: []const u8,
    path: []const u8,
};

pub const DigestResult = struct {
    hex: [64]u8,
    count: usize,
};

pub const Context = struct {
    alloc: std.mem.Allocator,
    io: std.Io,
    root: []const u8,
    clean_env: ?*const std.process.Environ.Map = null,
    cache: std.StringHashMapUnmanaged(DigestResult) = .empty,
};

pub fn gitLsFiles(ctx: *Context, rel_path: []const u8) ![]GitEntry {
    const res = try std.process.run(ctx.alloc, ctx.io, .{
        .argv = &.{ "git", "ls-files", "--cached", "--others", "--exclude-standard", "-z", "--", rel_path },
        .cwd = .{ .path = ctx.root },
        .environ_map = ctx.clean_env,
        .stdout_limit = .limited(32 * 1024 * 1024),
        .stderr_limit = .limited(2 * 1024 * 1024),
    });
    defer ctx.alloc.free(res.stdout);
    defer ctx.alloc.free(res.stderr);
    if (res.term != .exited or res.term.exited != 0) {
        return error.VacuousScan;
    }

    var list: std.ArrayList(GitEntry) = .empty;
    var it = std.mem.splitScalar(u8, res.stdout, 0);
    while (it.next()) |rec| {
        if (rec.len == 0) continue;
        const full = try fs_util.joinRel(ctx.alloc, ctx.root, rec);
        const st = std.Io.Dir.cwd().statFile(ctx.io, full, .{ .follow_symlinks = false }) catch continue;
        const mode: []const u8 = if (st.kind == .sym_link)
            git_mode_symlink
        else if ((st.permissions.toMode() & 0o100) != 0)
            "100755"
        else
            "100644";
        try list.append(ctx.alloc, .{
            .mode = mode,
            .path = try ctx.alloc.dupe(u8, rec),
        });
    }
    return list.toOwnedSlice(ctx.alloc);
}

fn entryLess(_: void, a: GitEntry, b: GitEntry) bool {
    return std.mem.order(u8, a.path, b.path) == .lt;
}

pub fn digestEntries(ctx: *Context, entries_in: []const GitEntry, strip: []const u8) ![64]u8 {
    if (entries_in.len < component_file_floor) return error.VacuousScan;
    const entries = try ctx.alloc.dupe(GitEntry, entries_in);
    std.mem.sort(GitEntry, entries, {}, entryLess);

    const trimmed = std.mem.trimEnd(u8, strip, "/");
    const prefix = try std.fmt.allocPrint(ctx.alloc, "{s}/", .{trimmed});
    var hasher = std.crypto.hash.sha2.Sha256.init(.{});
    var link_buf: [4096]u8 = undefined;

    for (entries) |e| {
        const inner = if (std.mem.startsWith(u8, e.path, prefix))
            e.path[prefix.len..]
        else
            std.fs.path.basename(e.path);

        const target = try fs_util.joinRel(ctx.alloc, ctx.root, e.path);
        const payload: []const u8 = if (std.mem.eql(u8, e.mode, git_mode_symlink)) blk: {
            const n = try std.Io.Dir.cwd().readLink(ctx.io, target, &link_buf);
            break :blk link_buf[0..n];
        } else try fs_util.readFileAlloc(ctx.alloc, ctx.io, target, 64 * 1024 * 1024);
        const header = try std.fmt.allocPrint(ctx.alloc, "{s} {d} {s} {d}\n", .{ e.mode, inner.len, inner, payload.len });
        hasher.update(header);
        hasher.update(payload);
    }

    var raw: [32]u8 = undefined;
    hasher.final(&raw);
    return std.fmt.bytesToHex(raw, .lower);
}

pub fn treeDigest(ctx: *Context, comp: reg.Component) !DigestResult {
    if (ctx.cache.get(comp.path)) |hit| return hit;
    const entries = try gitLsFiles(ctx, comp.path);
    const hex = try digestEntries(ctx, entries, comp.path);
    const res = DigestResult{ .hex = hex, .count = entries.len };
    try ctx.cache.put(ctx.alloc, comp.path, res);
    return res;
}

pub fn isNonVendored(comp: reg.Component) bool {
    return std.mem.eql(u8, comp.provenance, reg.prov_not_vendored) or
        std.mem.eql(u8, comp.provenance, reg.prov_dep_pinned);
}

fn containsRoot(list: []const []const u8, candidate: []const u8) bool {
    for (list) |item| {
        if (std.mem.eql(u8, item, candidate)) return true;
    }
    return false;
}

fn vendorRootFor(rel_path: []const u8) ?[]const u8 {
    if (std.mem.startsWith(u8, rel_path, "libs/third_party/")) return "libs/third_party";
    if (std.mem.startsWith(u8, rel_path, "apps/shared_libs/third_party/")) return "apps/shared_libs/third_party";
    if (std.mem.startsWith(u8, rel_path, "tools/")) {
        var it = std.mem.splitScalar(u8, rel_path, '/');
        const p0 = it.next() orelse return null;
        const p1 = it.next() orelse return null;
        const p2 = it.next() orelse return null;
        if (std.mem.eql(u8, p0, "tools") and std.mem.eql(u8, p2, "third_party") and p1.len > 0) {
            return rel_path[0 .. p0.len + 1 + p1.len + 1 + p2.len];
        }
    }
    return null;
}

fn vendorRoots(ctx: *Context) ![]const []const u8 {
    var roots: std.ArrayList([]const u8) = .empty;
    for ([_][]const u8{ "libs/third_party", "apps/shared_libs/third_party" }) |fixed| {
        try roots.append(ctx.alloc, fixed);
    }
    for (reg.registry) |c| {
        if (vendorRootFor(c.path)) |vr| {
            if (!containsRoot(roots.items, vr)) try roots.append(ctx.alloc, vr);
        }
    }
    const tools_path = try fs_util.joinRel(ctx.alloc, ctx.root, "tools");
    if (std.Io.Dir.cwd().openDir(ctx.io, tools_path, .{ .iterate = true })) |dir_val| {
        var dir = dir_val;
        defer dir.close(ctx.io);
        var it = dir.iterate();
        while (try it.next(ctx.io)) |entry| {
            if (entry.kind != .directory) continue;
            const tp_rel = try std.fmt.allocPrint(ctx.alloc, "tools/{s}/third_party", .{entry.name});
            const tp_full = try fs_util.joinRel(ctx.alloc, ctx.root, tp_rel);
            if (fs_util.dirExists(ctx.io, tp_full) and !containsRoot(roots.items, tp_rel)) {
                try roots.append(ctx.alloc, tp_rel);
            }
        }
    } else |_| {}
    std.mem.sort([]const u8, roots.items, {}, fs_util.strLess);
    return roots.toOwnedSlice(ctx.alloc);
}

fn collectThirdPartyDirs(ctx: *Context, roots: []const []const u8) !std.StringHashMapUnmanaged(void) {
    var found: std.StringHashMapUnmanaged(void) = .empty;
    for (roots) |rel_root| {
        const base = try fs_util.joinRel(ctx.alloc, ctx.root, rel_root);
        var dir = std.Io.Dir.cwd().openDir(ctx.io, base, .{ .iterate = true }) catch continue;
        defer dir.close(ctx.io);
        var it = dir.iterate();
        while (try it.next(ctx.io)) |entry| {
            if (entry.kind != .directory) continue;
            const rel = try std.fmt.allocPrint(ctx.alloc, "{s}/{s}", .{ rel_root, entry.name });
            try found.put(ctx.alloc, rel, {});
        }
    }
    return found;
}

fn collectCataloguedTopDirs(ctx: *Context, roots: []const []const u8) !std.StringHashMapUnmanaged(void) {
    var dirs: std.StringHashMapUnmanaged(void) = .empty;
    for (reg.registry) |c| {
        for (roots) |rel_root| {
            const pfx = try std.fmt.allocPrint(ctx.alloc, "{s}/", .{rel_root});
            if (std.mem.startsWith(u8, c.path, pfx)) {
                const rest = c.path[pfx.len..];
                const child = if (std.mem.indexOfScalar(u8, rest, '/')) |idx| rest[0..idx] else rest;
                if (child.len > 0) {
                    const top = try std.fmt.allocPrint(ctx.alloc, "{s}/{s}", .{ rel_root, child });
                    try dirs.put(ctx.alloc, top, {});
                }
                break;
            }
        }
    }
    return dirs;
}

fn probeVersion(ctx: *Context, comp: reg.Component) !?[]const u8 {
    const pf = comp.probe_file orelse return null;
    const rel = try std.fmt.allocPrint(ctx.alloc, "{s}/{s}", .{ comp.path, pf });
    const full = try fs_util.joinRel(ctx.alloc, ctx.root, rel);
    const text = fs_util.readFileAlloc(ctx.alloc, ctx.io, full, 4 * 1024 * 1024) catch return null;

    if (comp.probe_re) |pat| {
        if (std.mem.indexOf(u8, pat, "MZ_VERSION") != null) {
            if (std.mem.indexOf(u8, text, "MZ_VERSION")) |idx| {
                const rest = text[idx + "MZ_VERSION".len ..];
                if (std.mem.indexOfScalar(u8, rest, '"')) |q1| {
                    if (std.mem.indexOfScalarPos(u8, rest, q1 + 1, '"')) |q2| {
                        return rest[q1 + 1 .. q2];
                    }
                }
            }
            return null;
        }
        if (std.mem.indexOf(u8, pat, "stb_image - v") != null) {
            if (std.mem.indexOf(u8, text, "stb_image - v")) |idx| {
                const start = idx + "stb_image - v".len;
                var end = start;
                while (end < text.len and ((text[end] >= '0' and text[end] <= '9') or text[end] == '.')) : (end += 1) {}
                if (end > start) return text[start..end];
            }
            return null;
        }
    }
    return null;
}

pub const CheckLists = struct {
    errors: [][]const u8,
    warnings: [][]const u8,
};

pub fn crossCheck(ctx: *Context) !CheckLists {
    var errors: std.ArrayList([]const u8) = .empty;
    var warnings: std.ArrayList([]const u8) = .empty;

    const roots = try vendorRoots(ctx);
    var on_disk = try collectThirdPartyDirs(ctx, roots);
    var catalogued = try collectCataloguedTopDirs(ctx, roots);

    var extra_list: std.ArrayList([]const u8) = .empty;
    var oit = on_disk.keyIterator();
    while (oit.next()) |k| {
        if (!catalogued.contains(k.*)) try extra_list.append(ctx.alloc, k.*);
    }
    std.mem.sort([]const u8, extra_list.items, {}, fs_util.strLess);
    for (extra_list.items) |extra| {
        try errors.append(ctx.alloc, try std.fmt.allocPrint(ctx.alloc, "{s}: on disk but not in REGISTRY (uncatalogued SOUP)", .{extra}));
    }

    var missing_list: std.ArrayList([]const u8) = .empty;
    var cit = catalogued.keyIterator();
    while (cit.next()) |k| {
        if (!on_disk.contains(k.*)) try missing_list.append(ctx.alloc, k.*);
    }
    std.mem.sort([]const u8, missing_list.items, {}, fs_util.strLess);
    for (missing_list.items) |m| {
        try errors.append(ctx.alloc, try std.fmt.allocPrint(ctx.alloc, "{s}: in REGISTRY but not on disk", .{m}));
    }

    for (reg.registry) |comp| {
        const comp_full = try fs_util.joinRel(ctx.alloc, ctx.root, comp.path);
        if (std.mem.eql(u8, comp.provenance, reg.prov_not_vendored)) {
            if (fs_util.pathExists(ctx.io, comp_full)) {
                try warnings.append(ctx.alloc, try std.fmt.allocPrint(ctx.alloc, "{s}: marked not-vendored but present on disk", .{comp.key}));
            }
            continue;
        }
        if (std.mem.eql(u8, comp.provenance, reg.prov_dep_pinned)) {
            if (comp.dep_pin_spec) |spec| {
                if (!fs_util.fileExists(ctx.io, comp_full)) {
                    try errors.append(ctx.alloc, try std.fmt.allocPrint(ctx.alloc, "{s}: pin authority '{s}' does not exist", .{ comp.key, comp.path }));
                } else {
                    const txt = try fs_util.readFileAlloc(ctx.alloc, ctx.io, comp_full, 4 * 1024 * 1024);
                    if (std.mem.indexOf(u8, txt, spec) == null) {
                        try errors.append(ctx.alloc, try std.fmt.allocPrint(ctx.alloc, "{s}: pin {s} is absent from '{s}' -- the recorded version and the installed one have drifted", .{ comp.key, spec, comp.path }));
                    }
                }
            } else {
                try errors.append(ctx.alloc, try std.fmt.allocPrint(ctx.alloc, "{s}: {s} component declares no dep_pin_spec", .{ comp.key, reg.prov_dep_pinned }));
            }
            continue;
        }
        if (!fs_util.pathExists(ctx.io, comp_full)) {
            try errors.append(ctx.alloc, try std.fmt.allocPrint(ctx.alloc, "{s}: recorded path '{s}' does not exist", .{ comp.key, comp.path }));
            continue;
        }
        if (comp.expected_version) |exp| {
            if (try probeVersion(ctx, comp)) |probed| {
                if (!std.mem.eql(u8, probed, exp)) {
                    try errors.append(ctx.alloc, try std.fmt.allocPrint(ctx.alloc, "{s}: version drift -- source says {s}, registry says {s}", .{ comp.key, probed, exp }));
                }
            } else {
                const probe_name = comp.probe_file orelse "<none>";
                try errors.append(ctx.alloc, try std.fmt.allocPrint(ctx.alloc, "{s}: version probe found no version in '{s}'", .{ comp.key, probe_name }));
            }
        }
        if (comp.license_file) |lf| {
            const lf_full = try fs_util.joinRel(ctx.alloc, ctx.root, lf);
            if (!fs_util.fileExists(ctx.io, lf_full)) {
                try errors.append(ctx.alloc, try std.fmt.allocPrint(ctx.alloc, "{s}: declared LICENSE '{s}' is missing", .{ comp.key, lf }));
            }
        } else if (comp.spdx != null) {
            try warnings.append(ctx.alloc, try std.fmt.allocPrint(ctx.alloc, "{s}: no standalone LICENSE file in-tree (license in headers)", .{comp.key}));
        }
    }

    var total: usize = 0;
    for (reg.registry) |comp| {
        if (isNonVendored(comp)) continue;
        if (treeDigest(ctx, comp)) |res| {
            total += res.count;
        } else |_| {
            try errors.append(ctx.alloc, try std.fmt.allocPrint(ctx.alloc, "{s}: '{s}' enumerated 0 tracked files, floor is {d}", .{ comp.key, comp.path, component_file_floor }));
        }
    }
    if (total > 0 and total < total_file_floor) {
        try errors.append(ctx.alloc, try std.fmt.allocPrint(ctx.alloc, "only {d} vendored file(s) enumerated across all components, floor is {d}", .{ total, total_file_floor }));
    }

    return .{
        .errors = try errors.toOwnedSlice(ctx.alloc),
        .warnings = try warnings.toOwnedSlice(ctx.alloc),
    };
}

fn uuidV5Url(alloc: std.mem.Allocator, name: []const u8) ![]u8 {
    const ns_url = [16]u8{ 0x6b, 0xa7, 0xb8, 0x11, 0x9d, 0xad, 0x11, 0xd1, 0x80, 0xb4, 0x00, 0xc0, 0x4f, 0xd4, 0x30, 0xc8 };
    var h = std.crypto.hash.Sha1.init(.{});
    h.update(&ns_url);
    h.update(name);
    var digest: [20]u8 = undefined;
    h.final(&digest);
    digest[6] = (digest[6] & 0x0f) | 0x50;
    digest[8] = (digest[8] & 0x3f) | 0x80;
    return std.fmt.allocPrint(alloc, "urn:uuid:{s}-{s}-{s}-{s}-{s}", .{
        std.fmt.bytesToHex(digest[0..4], .lower),
        std.fmt.bytesToHex(digest[4..6], .lower),
        std.fmt.bytesToHex(digest[6..8], .lower),
        std.fmt.bytesToHex(digest[8..10], .lower),
        std.fmt.bytesToHex(digest[10..16], .lower),
    });
}

fn writeJsonStr(w: *std.Io.Writer, s: []const u8) !void {
    try w.writeByte('"');
    for (s) |c| {
        switch (c) {
            '"' => try w.writeAll("\\\""),
            '\\' => try w.writeAll("\\\\"),
            '\n' => try w.writeAll("\\n"),
            '\r' => try w.writeAll("\\r"),
            '\t' => try w.writeAll("\\t"),
            else => {
                if (c < 0x20) {
                    try w.print("\\u{x:0>4}", .{c});
                } else {
                    try w.writeByte(c);
                }
            },
        }
    }
    try w.writeByte('"');
}

fn writeIndent(w: *std.Io.Writer, level: usize) !void {
    for (0..level * 2) |_| try w.writeByte(' ');
}

fn writeKvStr(w: *std.Io.Writer, level: usize, key: []const u8, val: []const u8, comma: bool) !void {
    try writeIndent(w, level);
    try writeJsonStr(w, key);
    try w.writeAll(": ");
    try writeJsonStr(w, val);
    try w.writeAll(if (comma) ",\n" else "\n");
}

fn writeProp(w: *std.Io.Writer, level: usize, name: []const u8, val: []const u8, comma: bool) !void {
    try writeIndent(w, level);
    try w.writeAll("{\n");
    try writeKvStr(w, level + 1, "name", name, true);
    try writeKvStr(w, level + 1, "value", val, false);
    try writeIndent(w, level);
    try w.writeAll(if (comma) "},\n" else "}\n");
}

pub fn serializeBom(ctx: *Context) ![]u8 {
    var aw: std.Io.Writer.Allocating = .init(ctx.alloc);
    errdefer aw.deinit();
    const w = &aw.writer;

    var canon: std.ArrayList(u8) = .empty;
    for (reg.registry, 0..) |c, i| {
        if (i > 0) try canon.append(ctx.alloc, '|');
        const lic = c.spdx orelse c.license_name orelse "None";
        try canon.appendSlice(ctx.alloc, try std.fmt.allocPrint(ctx.alloc, "{s}={s}={s}", .{ c.key, c.version, lic }));
    }
    const serial = try uuidV5Url(ctx.alloc, canon.items);

    try w.writeAll("{\n");
    try writeKvStr(w, 1, "bomFormat", "CycloneDX", true);
    try writeKvStr(w, 1, "specVersion", "1.5", true);
    try writeKvStr(w, 1, "serialNumber", serial, true);
    try writeIndent(w, 1);
    try w.writeAll("\"version\": 1,\n");
    try writeIndent(w, 1);
    try w.writeAll("\"metadata\": {\n");
    try writeIndent(w, 2);
    try w.writeAll("\"tools\": [\n");
    try writeIndent(w, 3);
    try w.writeAll("{\n");
    try writeKvStr(w, 4, "vendor", project_name, true);
    try writeKvStr(w, 4, "name", generator_name, false);
    try writeIndent(w, 3);
    try w.writeAll("}\n");
    try writeIndent(w, 2);
    try w.writeAll("],\n");
    try writeIndent(w, 2);
    try w.writeAll("\"component\": {\n");
    try writeKvStr(w, 3, "type", "application", true);
    try writeKvStr(w, 3, "bom-ref", project_name, true);
    try writeKvStr(w, 3, "name", project_name, true);
    const version_path = try fs_util.joinRel(ctx.alloc, ctx.root, "VERSION");
    const raw_version = fs_util.readFileAlloc(ctx.alloc, ctx.io, version_path, 256) catch "unversioned";
    const trimmed_version = std.mem.trim(u8, raw_version, " \t\r\n");
    const app_version = if (trimmed_version.len > 0) trimmed_version else "unversioned";
    try writeKvStr(w, 3, "version", app_version, true);
    try writeKvStr(w, 3, "description", "Renesas RA8D2 (Cortex-M85) bare-metal firmware.", false);
    try writeIndent(w, 2);
    try w.writeAll("},\n");
    try writeIndent(w, 2);
    try w.writeAll("\"properties\": [\n");
    try writeProp(w, 3, "ra8:sbomNote", "Generated by ra8_gen sbom from the REGISTRY cross-checked against any present legacy third_party root. Human inventory: THIRD_PARTY_LICENSES.md. Per-component qualification: docs/third_party/.", false);
    try writeIndent(w, 2);
    try w.writeAll("]\n");
    try writeIndent(w, 1);
    try w.writeAll("},\n");
    try writeIndent(w, 1);
    try w.writeAll("\"components\": [\n");

    for (reg.registry, 0..) |c, idx| {
        const last_comp = idx + 1 == reg.registry.len;
        try writeIndent(w, 2);
        try w.writeAll("{\n");
        try writeKvStr(w, 3, "type", c.ctype, true);
        try writeKvStr(w, 3, "bom-ref", c.key, true);
        try writeKvStr(w, 3, "name", c.name, true);
        if (c.group) |g| try writeKvStr(w, 3, "group", g, true);
        try writeKvStr(w, 3, "version", c.version, true);
        try writeKvStr(w, 3, "description", c.description, true);
        try writeKvStr(w, 3, "scope", c.scope, true);
        if (c.spdx != null or c.license_name != null) {
            try writeIndent(w, 3);
            try w.writeAll("\"licenses\": [\n");
            try writeIndent(w, 4);
            try w.writeAll("{\n");
            if (c.spdx) |spdx| {
                if (std.mem.indexOf(u8, spdx, " OR ") != null or std.mem.indexOf(u8, spdx, " AND ") != null) {
                    try writeKvStr(w, 5, "expression", spdx, false);
                } else {
                    try writeIndent(w, 5);
                    try w.writeAll("\"license\": {\n");
                    try writeKvStr(w, 6, "id", spdx, false);
                    try writeIndent(w, 5);
                    try w.writeAll("}\n");
                }
            } else if (c.license_name) |ln| {
                try writeIndent(w, 5);
                try w.writeAll("\"license\": {\n");
                try writeKvStr(w, 6, "name", ln, false);
                try writeIndent(w, 5);
                try w.writeAll("}\n");
            }
            try writeIndent(w, 4);
            try w.writeAll("}\n");
            try writeIndent(w, 3);
            try w.writeAll("],\n");
        }
        if (c.license_note) |note| {
            try writeKvStr(w, 3, "copyright", c.copyright orelse note, true);
        }
        if (c.purl) |purl| {
            try writeKvStr(w, 3, "purl", purl, true);
        }
        var count: usize = 0;
        if (!isNonVendored(c)) {
            const res = try treeDigest(ctx, c);
            count = res.count;
            try writeIndent(w, 3);
            try w.writeAll("\"hashes\": [\n");
            try writeIndent(w, 4);
            try w.writeAll("{\n");
            try writeKvStr(w, 5, "alg", digest_alg, true);
            try writeKvStr(w, 5, "content", &res.hex, false);
            try writeIndent(w, 4);
            try w.writeAll("}\n");
            try writeIndent(w, 3);
            try w.writeAll("],\n");
        }
        try writeIndent(w, 3);
        try w.writeAll("\"externalReferences\": [\n");
        try writeIndent(w, 4);
        try w.writeAll("{\n");
        try writeKvStr(w, 5, "type", "vcs", true);
        try writeKvStr(w, 5, "url", c.url, false);
        try writeIndent(w, 4);
        try w.writeAll("}\n");
        try writeIndent(w, 3);
        try w.writeAll("],\n");

        var props: std.ArrayList(reg.Pair) = .empty;
        try props.append(ctx.alloc, .{ .path = "ra8:provenance", .note = c.provenance });
        try props.append(ctx.alloc, .{ .path = "ra8:path", .note = c.path });
        if (!isNonVendored(c)) {
            try props.append(ctx.alloc, .{ .path = "ra8:fileCount", .note = try std.fmt.allocPrint(ctx.alloc, "{d}", .{count}) });
        }
        if (c.upstream_commit) |uc| try props.append(ctx.alloc, .{ .path = "ra8:upstreamCommit", .note = uc });
        if (c.upstream_ref) |ur| try props.append(ctx.alloc, .{ .path = "ra8:upstreamRef", .note = ur });
        if (c.release_basis) |rb| {
            try props.append(ctx.alloc, .{ .path = "ra8:releaseBasis", .note = rb });
            try props.append(ctx.alloc, .{ .path = "ra8:releaseBasisCommit", .note = c.release_basis_commit orelse "None" });
            const dist_str = if (c.release_basis_distance) |d| try std.fmt.allocPrint(ctx.alloc, "{d}", .{d}) else "None";
            try props.append(ctx.alloc, .{ .path = "ra8:commitsAfterRelease", .note = dist_str });
        }
        if (c.upstream_archive_sha256) |ah| try props.append(ctx.alloc, .{ .path = "ra8:upstreamArchiveSha256", .note = ah });
        if (c.license_original) |lo| try props.append(ctx.alloc, .{ .path = "ra8:licenseOriginal", .note = lo });
        if (c.license_election) |le| try props.append(ctx.alloc, .{ .path = "ra8:licenseElection", .note = le });
        if (c.license_file) |lf| try props.append(ctx.alloc, .{ .path = "ra8:licenseFile", .note = lf });
        if (c.copyright) |cp| try props.append(ctx.alloc, .{ .path = "ra8:copyright", .note = cp });
        try props.append(ctx.alloc, .{ .path = "ra8:modified", .note = if (c.modified) "true" else "false" });
        for (c.extra_notes, 0..) |note, ni| {
            try props.append(ctx.alloc, .{ .path = try std.fmt.allocPrint(ctx.alloc, "ra8:note{d}", .{ni}), .note = note });
        }

        try writeIndent(w, 3);
        try w.writeAll("\"properties\": [\n");
        for (props.items, 0..) |pr, pi| {
            try writeProp(w, 4, pr.path, pr.note, pi + 1 < props.items.len);
        }
        try writeIndent(w, 3);
        try w.writeAll("]\n");
        try writeIndent(w, 2);
        try w.writeAll(if (last_comp) "}\n" else "},\n");
    }

    try writeIndent(w, 1);
    try w.writeAll("]\n");
    try w.writeAll("}\n");
    return aw.toOwnedSlice();
}

pub fn run(alloc: std.mem.Allocator, io: std.Io, args: []const []const u8, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();

    var do_check = false;
    var do_print = false;
    var do_commits = false;
    var do_selftest = false;
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--check")) {
            do_check = true;
        } else if (std.mem.eql(u8, arg, "--print")) {
            do_print = true;
        } else if (std.mem.eql(u8, arg, "--commits")) {
            do_commits = true;
        } else if (std.mem.eql(u8, arg, "--selftest")) {
            do_selftest = true;
        } else {
            try err_out.print("usage: ra8_gen sbom [--check | --print | --commits | --selftest]\n", .{});
            return 2;
        }
    }

    if (do_selftest) return selftest.runCli(a, io, out, err_out);
    if (do_commits) {
        var count: usize = 0;
        for (reg.registry) |c| {
            if (c.upstream_commit) |uc| {
                try out.print("{s} {s}\n", .{ c.key, uc });
                count += 1;
            }
        }
        if (count == 0) {
            try err_out.print("sbom: no commit-pinned component in REGISTRY\n", .{});
            return 1;
        }
        return 0;
    }

    const root = try fs_util.findRepoRoot(a, io);
    var ctx = Context{ .alloc = a, .io = io, .root = root };
    const checks = crossCheck(&ctx) catch |err| {
        if (err == error.VacuousScan) {
            try err_out.print("sbom: FATAL -- git enumeration failed\n", .{});
            return 2;
        }
        return err;
    };
    const bom = serializeBom(&ctx) catch |err| {
        if (err == error.VacuousScan) {
            try err_out.print("sbom: FATAL -- empty component enumeration\n", .{});
            return 2;
        }
        return err;
    };

    const sbom_full = try fs_util.joinRel(a, root, sbom_rel_path);
    if (do_check) {
        const current = fs_util.readFileAlloc(a, io, sbom_full, 16 * 1024 * 1024) catch {
            try err_out.print("sbom: {s} is missing\n", .{sbom_rel_path});
            return 1;
        };
        for (checks.warnings) |w_msg| try out.print("  WARN {s}\n", .{w_msg});
        if (!std.mem.eql(u8, current, bom) or checks.errors.len > 0) {
            for (checks.errors) |e_msg| try err_out.print("  ERROR {s}\n", .{e_msg});
            if (checks.errors.len == 0) {
                try err_out.print("sbom: {s} is stale; run `ra8_gen sbom` to regenerate\n", .{sbom_rel_path});
            }
            return 1;
        }
        var hashed: usize = 0;
        var files: usize = 0;
        for (reg.registry) |c| {
            if (!isNonVendored(c)) {
                hashed += 1;
                files += (try treeDigest(&ctx, c)).count;
            }
        }
        try out.print("sbom: SBOM matches the tree ({d} components; {d} SHA-256 digests re-derived over {d} vendored files).\n", .{ reg.registry.len, hashed, files });
        return 0;
    }

    if (do_print) {
        try out.writeAll(bom);
    } else {
        try fs_util.writeFile(io, sbom_full, bom);
        try out.print("sbom: wrote {s} ({d} components)\n", .{ sbom_rel_path, reg.registry.len });
    }
    for (checks.warnings) |w_msg| try err_out.print("  WARN {s}\n", .{w_msg});
    if (checks.errors.len > 0) {
        for (checks.errors) |e_msg| try err_out.print("  ERROR {s}\n", .{e_msg});
        return 1;
    }
    return 0;
}
