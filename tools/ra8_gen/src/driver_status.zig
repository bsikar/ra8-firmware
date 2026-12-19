//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Generate `docs/DRIVER_STATUS.md` from pure-Zig tree truth (`RA8FW-1836`).

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub const artefact_rel = "docs/DRIVER_STATUS.md";

pub const Driver = struct {
    name: []const u8,
    sources: []const []const u8,
    api: usize,
    tests: []const []const u8,
    apps: []const []const u8,
};

const compound_prefixes = [_]struct { prefix: []const u8, root: []const u8 }{
    .{ .prefix = "ra8_dotf", .root = "ra8_dotf" },
    .{ .prefix = "ra8_i2c", .root = "ra8_i2c" },
    .{ .prefix = "ra8_i3c", .root = "ra8_i3c" },
    .{ .prefix = "ra8_mipi_csi", .root = "ra8_mipi_csi" },
    .{ .prefix = "ra8_mipi_dsi", .root = "ra8_mipi_dsi" },
    .{ .prefix = "ra8_ofs_words", .root = "ra8_ofs" },
    .{ .prefix = "ra8_rtc", .root = "ra8_rtc" },
    .{ .prefix = "ra8_spi_b", .root = "ra8_spi" },
    .{ .prefix = "ra8_wdt", .root = "ra8_wdt" },
    .{ .prefix = "ra8_xspi", .root = "ra8_xspi" },
};

const excluded_basenames = [_][]const u8{
    "forwarders.zig",
    "hal_common.zig",
    "hal_root.zig",
    "periph_alias.zig",
    "ra8_hal.zig",
    "root.zig",
    "standalone_ra8_hal_options.zig",
    "zig_api.zig",
};

fn isExcludedSource(rel_path: []const u8) bool {
    const base = std.fs.path.basename(rel_path);
    for (excluded_basenames) |name| {
        if (std.mem.eql(u8, base, name)) return true;
    }
    return std.mem.endsWith(u8, base, "_regs.zig") or
        std.mem.endsWith(u8, base, "_test.zig") or
        std.mem.endsWith(u8, base, "_internal.zig");
}

fn isPublicSurfaceSource(rel_path: []const u8) bool {
    return std.mem.indexOfScalar(u8, rel_path, '/') == null or
        std.mem.startsWith(u8, rel_path, "zig_api/");
}

fn isZigFile(name: []const u8) bool {
    return std.mem.endsWith(u8, name, ".zig");
}

fn extends(name: []const u8, root: []const u8) bool {
    if (std.mem.eql(u8, name, root)) return true;
    return name.len > root.len and std.mem.startsWith(u8, name, root) and name[root.len] == '_';
}

fn normalizedStem(alloc: std.mem.Allocator, rel_path: []const u8) ![]const u8 {
    const base = std.fs.path.basename(rel_path);
    const s = if (std.mem.endsWith(u8, base, ".zig")) base[0 .. base.len - 4] else base;
    const prefixed = if (std.mem.startsWith(u8, s, "ra8_"))
        s
    else
        try std.fmt.allocPrint(alloc, "ra8_{s}", .{s});
    for (compound_prefixes) |cp| {
        if (extends(prefixed, cp.prefix)) return cp.root;
    }
    return prefixed;
}

fn strLenDesc(_: void, a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return a.len > b.len;
    return std.mem.order(u8, a, b) == .lt;
}

fn ownerOf(name: []const u8, ordered_roots: []const []const u8) ?[]const u8 {
    for (ordered_roots) |r| {
        if (extends(name, r)) return r;
    }
    return null;
}

fn familyRoots(alloc: std.mem.Allocator, names: []const []const u8) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (names) |n| {
        var is_child = false;
        for (names) |m| {
            if (!std.mem.eql(u8, m, n) and extends(n, m)) {
                is_child = true;
                break;
            }
        }
        if (!is_child) try out.append(alloc, n);
    }
    std.mem.sort([]const u8, out.items, {}, fs_util.strLess);
    return out.toOwnedSlice(alloc);
}

fn stripComments(alloc: std.mem.Allocator, text: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    var at_line_start = true;
    var in_multiline_str = false;
    var in_str = false;
    while (i < text.len) {
        const ch = text[i];
        if (ch == '\n') {
            in_str = false;
            in_multiline_str = false;
            at_line_start = true;
            try out.append(alloc, '\n');
            i += 1;
            continue;
        }
        if (at_line_start and (ch == ' ' or ch == '\t' or ch == '\r')) {
            try out.append(alloc, ch);
            i += 1;
            continue;
        }
        if (at_line_start) {
            at_line_start = false;
            if (i + 1 < text.len and ch == '\\' and text[i + 1] == '\\') {
                in_multiline_str = true;
            }
        }
        if (in_multiline_str) {
            try out.append(alloc, ch);
            i += 1;
            continue;
        }
        if (in_str) {
            try out.append(alloc, ch);
            if (ch == '\\' and i + 1 < text.len and text[i + 1] != '\n') {
                try out.append(alloc, text[i + 1]);
                i += 2;
                continue;
            }
            if (ch == '"') in_str = false;
            i += 1;
            continue;
        }
        if (ch == '"') {
            in_str = true;
            try out.append(alloc, ch);
            i += 1;
        } else if (ch == '/' and i + 1 < text.len and text[i + 1] == '/') {
            i += 2;
            while (i < text.len and text[i] != '\n') : (i += 1) {}
            try out.append(alloc, ' ');
        } else {
            try out.append(alloc, ch);
            i += 1;
        }
    }
    return out.toOwnedSlice(alloc);
}

fn isIdentStart(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or c == '_';
}

fn isIdentChar(c: u8) bool {
    return isIdentStart(c) or (c >= '0' and c <= '9');
}

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\r' or c == '\n';
}

fn scanDeclFns(text: []const u8, ctx: anytype, comptime onIdent: fn (@TypeOf(ctx), []const u8) anyerror!void) !void {
    var prev1: []const u8 = "";
    var prev2: []const u8 = "";
    var expect_fn_name = false;
    var i: usize = 0;
    while (i < text.len) {
        const ch = text[i];
        if (isSpace(ch)) {
            i += 1;
        } else if (isIdentStart(ch)) {
            const start = i;
            i += 1;
            while (i < text.len and isIdentChar(text[i])) : (i += 1) {}
            const tok = text[start..i];
            if (expect_fn_name) {
                expect_fn_name = false;
                var j = i;
                while (j < text.len and isSpace(text[j])) : (j += 1) {}
                if (j < text.len and text[j] == '(' and
                    !std.mem.startsWith(u8, tok, "priv_") and
                    !std.mem.startsWith(u8, tok, "test_"))
                {
                    try onIdent(ctx, tok);
                }
                prev2 = "";
                prev1 = "";
            } else if (std.mem.eql(u8, tok, "fn")) {
                const is_exported = std.mem.eql(u8, prev1, "pub") or
                    std.mem.eql(u8, prev1, "export") or
                    (std.mem.eql(u8, prev1, "inline") and
                        (std.mem.eql(u8, prev2, "pub") or std.mem.eql(u8, prev2, "export")));
                expect_fn_name = is_exported;
                prev2 = prev1;
                prev1 = tok;
            } else {
                prev2 = prev1;
                prev1 = tok;
            }
        } else {
            expect_fn_name = false;
            prev2 = "";
            prev1 = "";
            i += 1;
        }
    }
}

fn scanCalls(text: []const u8, ctx: anytype, comptime onIdent: fn (@TypeOf(ctx), []const u8) anyerror!void) !void {
    var i: usize = 0;
    while (i < text.len) {
        if (text[i] >= 'a' and text[i] <= 'z' and (i == 0 or !isIdentChar(text[i - 1]))) {
            const start = i;
            i += 1;
            while (i < text.len and (isIdentChar(text[i]) and !(text[i] >= 'A' and text[i] <= 'Z'))) : (i += 1) {}
            const ident = text[start..i];
            var j = i;
            while (j < text.len and isSpace(text[j])) : (j += 1) {}
            if (j < text.len and text[j] == '(') {
                try onIdent(ctx, ident);
            }
        } else {
            i += 1;
        }
    }
}

fn walkSortedZigFiles(alloc: std.mem.Allocator, io: std.Io, base_path: []const u8) ![]const []const u8 {
    var dir = std.Io.Dir.cwd().openDir(io, base_path, .{ .iterate = true }) catch return &.{};
    defer dir.close(io);
    var list: std.ArrayList([]const u8) = .empty;
    var walker = try dir.walk(alloc);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind == .file and isZigFile(entry.basename)) {
            const normalized = try alloc.dupe(u8, entry.path);
            for (normalized) |*c| {
                if (c.* == '\\') c.* = '/';
            }
            try list.append(alloc, normalized);
        }
    }
    std.mem.sort([]const u8, list.items, {}, fs_util.strLess);
    return list.toOwnedSlice(alloc);
}

fn appDirectoryName(alloc: std.mem.Allocator, io: std.Io, root: []const u8, app_root: []const u8, rel_under_app_root: []const u8) !?[]const u8 {
    var cur = std.fs.path.dirname(rel_under_app_root) orelse return null;
    while (cur.len > 0) {
        const probe = try std.fmt.allocPrint(alloc, "{s}/{s}/{s}/app.zon", .{ std.mem.trimEnd(u8, root, "/"), app_root, cur });
        const ok = fs_util.fileExists(io, probe);
        alloc.free(probe);
        if (ok) return std.fs.path.basename(cur);
        cur = std.fs.path.dirname(cur) orelse break;
    }
    return null;
}

const CallCtx = struct {
    alloc: std.mem.Allocator,
    ordered: []const []const u8,
    idx_map: *std.StringHashMapUnmanaged(usize),
    sym_map: *std.StringHashMapUnmanaged(usize),
    sets: []std.StringHashMapUnmanaged(void),
    key: []const u8,
};

fn onCall(c: CallCtx, sym: []const u8) !void {
    const target_idx: ?usize = c.sym_map.get(sym) orelse if (ownerOf(sym, c.ordered)) |own| c.idx_map.get(own) else null;
    if (target_idx) |idx| {
        if (!c.sets[idx].contains(c.key)) {
            try c.sets[idx].put(c.alloc, c.key, {});
        }
    }
}

fn collectApiSyms(
    alloc: std.mem.Allocator,
    io: std.Io,
    src_dir: []const u8,
    src_lists: []const std.ArrayList([]const u8),
    has_public: []const bool,
    api_sets: []std.StringHashMapUnmanaged(void),
    sym_to_idx: *std.StringHashMapUnmanaged(usize),
) !void {
    const ApiCtx = struct {
        alloc: std.mem.Allocator,
        idx: usize,
        set: *std.StringHashMapUnmanaged(void),
        sym_map: *std.StringHashMapUnmanaged(usize),
    };
    const onApi = struct {
        fn handle(c: ApiCtx, sym: []const u8) !void {
            try c.set.put(c.alloc, sym, {});
            if (!c.sym_map.contains(sym)) try c.sym_map.put(c.alloc, sym, c.idx);
        }
    }.handle;

    for (0..src_lists.len) |i| {
        const use_public_only = has_public[i];
        for (src_lists[i].items) |rel| {
            if (use_public_only and !isPublicSurfaceSource(rel)) continue;
            const full_src = try fs_util.joinRel(alloc, src_dir, rel);
            const raw = fs_util.readFileAlloc(alloc, io, full_src, 8 * 1024 * 1024) catch continue;
            const stripped = try stripComments(alloc, raw);
            try scanDeclFns(stripped, ApiCtx{ .alloc = alloc, .idx = i, .set = &api_sets[i], .sym_map = sym_to_idx }, onApi);
        }
    }
}

fn collectCallSites(
    alloc: std.mem.Allocator,
    io: std.Io,
    root: []const u8,
    ordered: []const []const u8,
    root_idx_map: *std.StringHashMapUnmanaged(usize),
    sym_to_idx: *std.StringHashMapUnmanaged(usize),
    test_sets: []std.StringHashMapUnmanaged(void),
    app_sets: []std.StringHashMapUnmanaged(void),
) !void {
    const tests_base = try fs_util.joinRel(alloc, root, "tests");
    for (try walkSortedZigFiles(alloc, io, tests_base)) |rel| {
        const full = try fs_util.joinRel(alloc, tests_base, rel);
        const raw = fs_util.readFileAlloc(alloc, io, full, 16 * 1024 * 1024) catch continue;
        const stripped = try stripComments(alloc, raw);
        const key = try std.fmt.allocPrint(alloc, "tests/{s}", .{rel});
        try scanCalls(stripped, CallCtx{
            .alloc = alloc,
            .ordered = ordered,
            .idx_map = root_idx_map,
            .sym_map = sym_to_idx,
            .sets = test_sets,
            .key = key,
        }, onCall);
    }

    for ([_][]const u8{ "examples", "apps" }) |app_root| {
        const base = try fs_util.joinRel(alloc, root, app_root);
        for (try walkSortedZigFiles(alloc, io, base)) |rel| {
            const app_name = (try appDirectoryName(alloc, io, root, app_root, rel)) orelse continue;
            const full = try fs_util.joinRel(alloc, base, rel);
            const raw = fs_util.readFileAlloc(alloc, io, full, 16 * 1024 * 1024) catch continue;
            const stripped = try stripComments(alloc, raw);
            try scanCalls(stripped, CallCtx{
                .alloc = alloc,
                .ordered = ordered,
                .idx_map = root_idx_map,
                .sym_map = sym_to_idx,
                .sets = app_sets,
                .key = app_name,
            }, onCall);
        }
    }
}

fn sortedSetKeys(alloc: std.mem.Allocator, set: *std.StringHashMapUnmanaged(void)) ![]const []const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    var it = set.keyIterator();
    while (it.next()) |k| try list.append(alloc, k.*);
    std.mem.sort([]const u8, list.items, {}, fs_util.strLess);
    return list.toOwnedSlice(alloc);
}

pub fn collect(alloc: std.mem.Allocator, io: std.Io, root: []const u8) ![]Driver {
    const src_dir = try fs_util.joinRel(alloc, root, "libs/ra8_hal/src");
    const all_srcs = try walkSortedZigFiles(alloc, io, src_dir);

    var stem_map: std.StringHashMapUnmanaged(void) = .empty;
    var stem_list: std.ArrayList([]const u8) = .empty;
    var driver_srcs: std.ArrayList([]const u8) = .empty;
    for (all_srcs) |rel| {
        if (isExcludedSource(rel)) continue;
        try driver_srcs.append(alloc, rel);
        const s = try normalizedStem(alloc, rel);
        if (!stem_map.contains(s)) {
            try stem_map.put(alloc, s, {});
            try stem_list.append(alloc, s);
        }
    }

    const roots = try familyRoots(alloc, stem_list.items);
    const ordered = try alloc.dupe([]const u8, roots);
    std.mem.sort([]const u8, ordered, {}, strLenDesc);

    var root_idx_map: std.StringHashMapUnmanaged(usize) = .empty;
    for (roots, 0..) |r, idx| try root_idx_map.put(alloc, r, idx);

    const src_lists = try alloc.alloc(std.ArrayList([]const u8), roots.len);
    const api_sets = try alloc.alloc(std.StringHashMapUnmanaged(void), roots.len);
    const has_public = try alloc.alloc(bool, roots.len);
    const test_sets = try alloc.alloc(std.StringHashMapUnmanaged(void), roots.len);
    const app_sets = try alloc.alloc(std.StringHashMapUnmanaged(void), roots.len);
    @memset(src_lists, .empty);
    @memset(api_sets, .empty);
    @memset(has_public, false);
    @memset(test_sets, .empty);
    @memset(app_sets, .empty);

    for (driver_srcs.items) |rel| {
        if (ownerOf(try normalizedStem(alloc, rel), ordered)) |own| {
            const idx = root_idx_map.get(own).?;
            try src_lists[idx].append(alloc, rel);
            if (isPublicSurfaceSource(rel)) has_public[idx] = true;
        }
    }

    var sym_to_idx: std.StringHashMapUnmanaged(usize) = .empty;
    try collectApiSyms(alloc, io, src_dir, src_lists, has_public, api_sets, &sym_to_idx);
    try collectCallSites(alloc, io, root, ordered, &root_idx_map, &sym_to_idx, test_sets, app_sets);

    const drivers = try alloc.alloc(Driver, roots.len);
    for (roots, 0..) |name, i| {
        drivers[i] = .{
            .name = name,
            .sources = src_lists[i].items,
            .api = api_sets[i].count(),
            .tests = try sortedSetKeys(alloc, &test_sets[i]),
            .apps = try sortedSetKeys(alloc, &app_sets[i]),
        };
    }
    return drivers;
}

const header_text =
    \\<!-- GENERATED by ra8_gen driver-status -- do not edit by hand. -->
    \\
    \\# Driver status
    \\
    \\Every pure-Zig driver in `libs/ra8_hal`, and what the tree says about it. Regenerate with:
    \\
    \\```sh
    \\zig build gen-tool && ./zig-out/bin/ra8_gen driver-status
    \\```
    \\
    \\The `regen-drift` gate fails when the committed copy drifts from a fresh
    \\run, so this page cannot rot.
    \\
    \\**It carries only what is derivable.** Status beyond tree-derivable facts -- FSP
    \\parity, whether a driver has run on real silicon, when it was last audited -- is
    \\not guessed at here.
    \\
    \\A driver is a pure-Zig FAMILY under `libs/ra8_hal/src`: `<driver>.zig`,
    \\`internal/<driver>.zig`, and `zig_api/<driver>.zig` belong to one row. The
    \\family root is the shortest stem no other is a prefix of, matched at an
    \\underscore boundary so `ra8_etha` stays separate from `ra8_eth`.
    \\
    \\Where each column comes from:
    \\
    \\- **Src** -- `.zig` driver files in the family under `libs/ra8_hal/src/`
    \\  (excluding infrastructure helpers and register maps).
    \\- **API** -- distinct exported/public `fn` declarations (`export fn` / `pub fn`,
    \\  excluding `priv_*`), comments stripped first.
    \\- **Tests** -- `.zig` files under `tests/` calling at least one of the driver's
    \\  symbols. Matched by content rather than filename.
    \\- **Apps** -- app directories under `examples/` and `apps/` calling one of its
    \\  symbols.
    \\
    \\
;

pub fn render(alloc: std.mem.Allocator, drivers: []const Driver) ![]u8 {
    var tested: usize = 0;
    var used: usize = 0;
    var untouched: usize = 0;
    for (drivers) |d| {
        if (d.tests.len > 0) tested += 1;
        if (d.apps.len > 0) used += 1;
        if (d.tests.len == 0 and d.apps.len == 0) untouched += 1;
    }

    var buf: std.ArrayList(u8) = .empty;
    try buf.appendSlice(alloc, header_text);
    const summary = try std.fmt.allocPrint(
        alloc,
        "{d} drivers: {d} named by a host test, {d} named by an app, {d} by neither.\n\n",
        .{ drivers.len, tested, used, untouched },
    );
    try buf.appendSlice(alloc, summary);
    try buf.appendSlice(alloc, "| Driver | Src | API | Tests | Apps |\n|---|---:|---:|---:|---:|\n");
    for (drivers) |d| {
        const line = try std.fmt.allocPrint(
            alloc,
            "| `{s}` | {d} | {d} | {d} | {d} |\n",
            .{ d.name, d.sources.len, d.api, d.tests.len, d.apps.len },
        );
        try buf.appendSlice(alloc, line);
    }
    return buf.toOwnedSlice(alloc);
}

pub fn run(alloc: std.mem.Allocator, io: std.Io, args: []const []const u8, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();

    var check_only = false;
    var run_selftest = false;
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--check")) {
            check_only = true;
        } else if (std.mem.eql(u8, arg, "--selftest")) {
            run_selftest = true;
        } else {
            try err_out.print("usage: ra8_gen driver-status [--check] [--selftest]\n", .{});
            return 2;
        }
    }

    if (run_selftest) return selftestCli(a, io, out, err_out);

    const root = try fs_util.findRepoRoot(a, io);
    const drivers = try collect(a, io, root);
    const page = try render(a, drivers);
    const target = try fs_util.joinRel(a, root, artefact_rel);

    if (check_only) {
        const current = fs_util.readFileAlloc(a, io, target, 16 * 1024 * 1024) catch {
            try err_out.print("driver-status: {s} is missing\n", .{artefact_rel});
            return 1;
        };
        if (!std.mem.eql(u8, current, page)) {
            try err_out.print("driver-status: {s} is stale\n", .{artefact_rel});
            return 1;
        }
        try out.print("driver-status: {s} matches the tree ({d} drivers).\n", .{ artefact_rel, drivers.len });
        return 0;
    }

    try fs_util.writeFile(io, target, page);
    try out.print("driver-status: wrote {s} ({d} bytes)\n", .{ artefact_rel, page.len });
    return 0;
}

pub fn runSelftestOnRoot(alloc: std.mem.Allocator, io: std.Io, tmp_root: []const u8) !usize {
    const src = try fs_util.joinRel(alloc, tmp_root, "libs/ra8_hal/src");
    const internal = try fs_util.joinRel(alloc, tmp_root, "libs/ra8_hal/src/internal");
    try std.Io.Dir.cwd().createDirPath(io, src);
    try std.Io.Dir.cwd().createDirPath(io, internal);

    try fs_util.writeFile(io, try fs_util.joinRel(alloc, src, "foo.zig"),
        \\export fn ra8_foo_init() u16 { return 0; }
        \\pub export fn ra8_foo_read(_: i32) u16 { return 0; }
        \\export fn priv_ra8_foo_secret() void {}
        \\// pub fn ra8_foo_ghost() void {}
        \\
    );
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, internal, "foo.zig"), "pub fn helper() void {}\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, src, "foo_dma.zig"), "export fn ra8_foo_dma() void {}\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, src, "fooa.zig"), "export fn ra8_fooa_init() void {}\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, src, "bar.zig"), "export fn ra8_bar_init() void {}\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, src, "foo_regs.zig"), "pub const x: u32 = 1;\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, src, "hal_common.zig"), "pub fn log() void {}\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, src, "hal_root.zig"), "//! root\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, src, "forwarders.zig"), "export fn ra8_fwd() void {}\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, tmp_root, "tests/src/test_something_else.zig"), "test \"t\" { _ = ra8_foo_init(); }\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, tmp_root, "examples/tier/blinky/app.zon"), ".{ .name = \"blinky\" }\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, tmp_root, "examples/tier/blinky/src/main.zig"), "pub fn main() void { _ = ra8_foo_read(1); }\n");

    const drivers = try collect(alloc, io, tmp_root);
    const page = try render(alloc, drivers);
    var map: std.StringHashMapUnmanaged(Driver) = .empty;
    for (drivers) |d| try map.put(alloc, d.name, d);

    var failures: usize = 0;
    const checks = [_]bool{
        map.count() == 3 and map.contains("ra8_foo") and map.contains("ra8_fooa") and map.contains("ra8_bar"),
        !map.contains("ra8_foo_regs") and !map.contains("ra8_hal_common") and !map.contains("ra8_hal_root") and !map.contains("ra8_forwarders"),
        map.get("ra8_fooa").?.sources.len == 1,
        map.get("ra8_foo").?.sources.len == 3,
        map.get("ra8_foo").?.api == 3,
        map.get("ra8_bar").?.api == 1,
        map.get("ra8_foo").?.tests.len == 1 and std.mem.eql(u8, map.get("ra8_foo").?.tests[0], "tests/src/test_something_else.zig"),
        map.get("ra8_foo").?.apps.len == 1 and std.mem.eql(u8, map.get("ra8_foo").?.apps[0], "blinky"),
        map.get("ra8_bar").?.tests.len == 0 and map.get("ra8_bar").?.apps.len == 0,
        fs_util.isAsciiString(page),
        std.mem.indexOf(u8, page, "`ra8_foo`") != null and std.mem.indexOf(u8, page, "`ra8_fooa`") != null and std.mem.indexOf(u8, page, "`ra8_bar`") != null,
    };
    for (checks) |ok| {
        if (!ok) failures += 1;
    }
    return failures;
}

fn selftestCli(alloc: std.mem.Allocator, io: std.Io, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var seed: [8]u8 = undefined;
    io.random(&seed);
    const tmp_dir = try std.fmt.allocPrint(alloc, "/tmp/ra8_gen_ds_{x}", .{std.mem.readInt(u64, &seed, .little)});
    defer std.Io.Dir.cwd().deleteTree(io, tmp_dir) catch {};
    const fails = try runSelftestOnRoot(alloc, io, tmp_dir);
    if (fails > 0) {
        try err_out.print("driver-status --selftest: {d} case(s) failed.\n", .{fails});
        return 1;
    }
    try out.print("driver-status --selftest: all 11 cases pass.\n", .{});
    return 0;
}
