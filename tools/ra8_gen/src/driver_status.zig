//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Generate `docs/DRIVER_STATUS.md` from tree truth (`RA8FW-1579`).
//! Port of `scripts/gen/gen_driver_status.py`.

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub const artefact_rel = "docs/DRIVER_STATUS.md";

pub const Driver = struct {
    name: []const u8,
    headers: []const []const u8,
    sources: []const []const u8,
    api: usize,
    tests: []const []const u8,
    apps: []const []const u8,
};

fn extends(name: []const u8, root: []const u8) bool {
    if (std.mem.eql(u8, name, root)) return true;
    return name.len > root.len and std.mem.startsWith(u8, name, root) and name[root.len] == '_';
}

fn isDriverHeader(name: []const u8) bool {
    if (!std.mem.endsWith(u8, name, ".h")) return false;
    if (std.mem.endsWith(u8, name, "_regs.h")) return false;
    if (std.mem.endsWith(u8, name, "_internal.h")) return false;
    return true;
}

fn isSourceFile(name: []const u8) bool {
    return std.mem.endsWith(u8, name, ".c") or std.mem.endsWith(u8, name, ".cpp");
}

fn stem(filename: []const u8) []const u8 {
    if (std.fs.path.extension(filename).len > 0) {
        return filename[0 .. filename.len - std.fs.path.extension(filename).len];
    }
    return filename;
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

fn sourceOwner(alloc: std.mem.Allocator, name_stem: []const u8, ordered_roots: []const []const u8) !?[]const u8 {
    if (ownerOf(name_stem, ordered_roots)) |r| return r;
    const prefixed = try std.fmt.allocPrint(alloc, "ra8_{s}", .{name_stem});
    defer alloc.free(prefixed);
    return ownerOf(prefixed, ordered_roots);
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
    while (i < text.len) {
        if (i + 1 < text.len and text[i] == '/' and text[i + 1] == '*') {
            i += 2;
            while (i + 1 < text.len and !(text[i] == '*' and text[i + 1] == '/')) : (i += 1) {}
            if (i + 1 < text.len) i += 2 else i = text.len;
            try out.append(alloc, ' ');
        } else if (i + 1 < text.len and text[i] == '/' and text[i + 1] == '/') {
            i += 2;
            while (i < text.len and text[i] != '\n') : (i += 1) {}
            try out.append(alloc, ' ');
        } else {
            try out.append(alloc, text[i]);
            i += 1;
        }
    }
    return out.toOwnedSlice(alloc);
}

fn isIdentBody(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= '0' and c <= '9') or c == '_';
}

fn isIdentBoundary(c: u8) bool {
    return !((c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '_');
}

fn scanCalls(text: []const u8, ctx: anytype, comptime onIdent: fn (@TypeOf(ctx), []const u8) anyerror!void) !void {
    var i: usize = 0;
    while (i < text.len) {
        if (text[i] >= 'a' and text[i] <= 'z' and (i == 0 or isIdentBoundary(text[i - 1]))) {
            const start = i;
            i += 1;
            while (i < text.len and isIdentBody(text[i])) : (i += 1) {}
            const ident = text[start..i];
            var j = i;
            while (j < text.len and (text[j] == ' ' or text[j] == '\t' or text[j] == '\r' or text[j] == '\n' or text[j] == 0x0b or text[j] == 0x0c)) : (j += 1) {}
            if (j < text.len and text[j] == '(') {
                try onIdent(ctx, ident);
            }
        } else {
            i += 1;
        }
    }
}

fn listSortedFiles(alloc: std.mem.Allocator, io: std.Io, dir_path: []const u8, comptime pred: fn ([]const u8) bool) ![]const []const u8 {
    var dir = std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true }) catch return &.{};
    defer dir.close(io);
    var list: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind == .file and pred(entry.name)) {
            try list.append(alloc, try alloc.dupe(u8, entry.name));
        }
    }
    std.mem.sort([]const u8, list.items, {}, fs_util.strLess);
    return list.toOwnedSlice(alloc);
}

fn walkSortedSourceFiles(alloc: std.mem.Allocator, io: std.Io, base_path: []const u8) ![]const []const u8 {
    var dir = std.Io.Dir.cwd().openDir(io, base_path, .{ .iterate = true }) catch return &.{};
    defer dir.close(io);
    var list: std.ArrayList([]const u8) = .empty;
    var walker = try dir.walk(alloc);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind == .file and isSourceFile(entry.basename)) {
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
        const probe = try std.fmt.allocPrint(alloc, "{s}/{s}/{s}/CMakeLists.txt", .{ std.mem.trimEnd(u8, root, "/"), app_root, cur });
        const ok = fs_util.fileExists(io, probe);
        alloc.free(probe);
        if (ok) return std.fs.path.basename(cur);
        cur = std.fs.path.dirname(cur) orelse break;
    }
    return null;
}

pub fn collect(alloc: std.mem.Allocator, io: std.Io, root: []const u8) ![]Driver {
    const inc_dir = try fs_util.joinRel(alloc, root, "libs/ra8_hal/inc");
    const src_dir = try fs_util.joinRel(alloc, root, "libs/ra8_hal/src");
    const pub_hdrs = try listSortedFiles(alloc, io, inc_dir, isDriverHeader);
    const srcs = try listSortedFiles(alloc, io, src_dir, isSourceFile);

    var hdr_stems: std.StringHashMapUnmanaged(void) = .empty;
    var hdr_stem_list: std.ArrayList([]const u8) = .empty;
    for (pub_hdrs) |h| {
        const s = stem(h);
        if (!hdr_stems.contains(s)) {
            try hdr_stems.put(alloc, s, {});
            try hdr_stem_list.append(alloc, s);
        }
    }
    const hdr_roots = try familyRoots(alloc, hdr_stem_list.items);
    const ordered_hdr = try alloc.dupe([]const u8, hdr_roots);
    std.mem.sort([]const u8, ordered_hdr, {}, strLenDesc);

    var orphan_map: std.StringHashMapUnmanaged(void) = .empty;
    var orphan_list: std.ArrayList([]const u8) = .empty;
    for (srcs) |s| {
        const st = stem(s);
        if (try sourceOwner(alloc, st, ordered_hdr) == null and !orphan_map.contains(st)) {
            try orphan_map.put(alloc, st, {});
            try orphan_list.append(alloc, st);
        }
    }
    const orphan_roots = try familyRoots(alloc, orphan_list.items);

    var all_map: std.StringHashMapUnmanaged(void) = .empty;
    var roots_list: std.ArrayList([]const u8) = .empty;
    for (hdr_roots) |r| {
        if (!all_map.contains(r)) {
            try all_map.put(alloc, r, {});
            try roots_list.append(alloc, r);
        }
    }
    for (orphan_roots) |r| {
        if (!all_map.contains(r)) {
            try all_map.put(alloc, r, {});
            try roots_list.append(alloc, r);
        }
    }
    std.mem.sort([]const u8, roots_list.items, {}, fs_util.strLess);
    const roots = roots_list.items;
    const ordered = try alloc.dupe([]const u8, roots);
    std.mem.sort([]const u8, ordered, {}, strLenDesc);

    var root_idx_map: std.StringHashMapUnmanaged(usize) = .empty;
    for (roots, 0..) |r, idx| try root_idx_map.put(alloc, r, idx);

    const hdr_lists = try alloc.alloc(std.ArrayList([]const u8), roots.len);
    const src_lists = try alloc.alloc(std.ArrayList([]const u8), roots.len);
    const test_sets = try alloc.alloc(std.StringHashMapUnmanaged(void), roots.len);
    const app_sets = try alloc.alloc(std.StringHashMapUnmanaged(void), roots.len);
    for (0..roots.len) |i| {
        hdr_lists[i] = .empty;
        src_lists[i] = .empty;
        test_sets[i] = .empty;
        app_sets[i] = .empty;
    }

    for (pub_hdrs) |h| {
        if (ownerOf(stem(h), ordered)) |own| {
            const idx = root_idx_map.get(own).?;
            try hdr_lists[idx].append(alloc, try std.fmt.allocPrint(alloc, "libs/ra8_hal/inc/{s}", .{h}));
        }
    }
    for (srcs) |s| {
        if (try sourceOwner(alloc, stem(s), ordered)) |own| {
            const idx = root_idx_map.get(own).?;
            try src_lists[idx].append(alloc, try std.fmt.allocPrint(alloc, "libs/ra8_hal/src/{s}", .{s}));
        }
    }

    const tests_base = try fs_util.joinRel(alloc, root, "tests");
    const test_files = try walkSortedSourceFiles(alloc, io, tests_base);
    const Ctx = struct {
        alloc: std.mem.Allocator,
        ordered: []const []const u8,
        idx_map: *std.StringHashMapUnmanaged(usize),
        sets: []std.StringHashMapUnmanaged(void),
        key: []const u8,
    };
    const onCall = struct {
        fn handle(c: Ctx, sym: []const u8) !void {
            if (ownerOf(sym, c.ordered)) |own| {
                const idx = c.idx_map.get(own).?;
                if (!c.sets[idx].contains(c.key)) {
                    try c.sets[idx].put(c.alloc, c.key, {});
                }
            }
        }
    }.handle;

    for (test_files) |rel| {
        const full = try fs_util.joinRel(alloc, tests_base, rel);
        const text = fs_util.readFileAlloc(alloc, io, full, 16 * 1024 * 1024) catch continue;
        const key = try std.fmt.allocPrint(alloc, "tests/{s}", .{rel});
        try scanCalls(text, Ctx{ .alloc = alloc, .ordered = ordered, .idx_map = &root_idx_map, .sets = test_sets, .key = key }, onCall);
    }

    for ([_][]const u8{ "examples", "apps" }) |app_root| {
        const base = try fs_util.joinRel(alloc, root, app_root);
        const files = try walkSortedSourceFiles(alloc, io, base);
        for (files) |rel| {
            const app_name = (try appDirectoryName(alloc, io, root, app_root, rel)) orelse continue;
            const full = try fs_util.joinRel(alloc, base, rel);
            const text = fs_util.readFileAlloc(alloc, io, full, 16 * 1024 * 1024) catch continue;
            try scanCalls(text, Ctx{ .alloc = alloc, .ordered = ordered, .idx_map = &root_idx_map, .sets = app_sets, .key = app_name }, onCall);
        }
    }

    const drivers = try alloc.alloc(Driver, roots.len);
    for (roots, 0..) |name, i| {
        var api_set: std.StringHashMapUnmanaged(void) = .empty;
        const ApiCtx = struct {
            alloc: std.mem.Allocator,
            prefix: []const u8,
            set: *std.StringHashMapUnmanaged(void),
        };
        const onApi = struct {
            fn handle(c: ApiCtx, sym: []const u8) !void {
                if (std.mem.startsWith(u8, sym, c.prefix)) {
                    try c.set.put(c.alloc, sym, {});
                }
            }
        }.handle;
        const pfx = try std.fmt.allocPrint(alloc, "{s}_", .{name});
        for (hdr_lists[i].items) |rel_hdr| {
            const full_hdr = try fs_util.joinRel(alloc, root, rel_hdr);
            const raw = fs_util.readFileAlloc(alloc, io, full_hdr, 8 * 1024 * 1024) catch continue;
            const stripped = try stripComments(alloc, raw);
            try scanCalls(stripped, ApiCtx{ .alloc = alloc, .prefix = pfx, .set = &api_set }, onApi);
        }

        var t_list: std.ArrayList([]const u8) = .empty;
        var tit = test_sets[i].keyIterator();
        while (tit.next()) |k| try t_list.append(alloc, k.*);
        std.mem.sort([]const u8, t_list.items, {}, fs_util.strLess);

        var a_list: std.ArrayList([]const u8) = .empty;
        var ait = app_sets[i].keyIterator();
        while (ait.next()) |k| try a_list.append(alloc, k.*);
        std.mem.sort([]const u8, a_list.items, {}, fs_util.strLess);

        drivers[i] = .{
            .name = name,
            .headers = hdr_lists[i].items,
            .sources = src_lists[i].items,
            .api = api_set.count(),
            .tests = t_list.items,
            .apps = a_list.items,
        };
    }
    return drivers;
}

const header_text =
    \\<!-- GENERATED by scripts/gen/gen_driver_status.py -- do not edit by hand. -->
    \\
    \\# Driver status
    \\
    \\Every driver in `libs/ra8_hal`, and what the tree says about it. Regenerate with:
    \\
    \\```sh
    \\python3 scripts/gen/gen_driver_status.py
    \\```
    \\
    \\The `artefact-freshness` gate fails when the committed copy drifts from a fresh
    \\run, so this page cannot rot the way its hand-maintained predecessor did -- that
    \\one ended up naming 33 deleted source files and a library that no longer existed.
    \\
    \\**It carries only what is derivable.** Status beyond tree-derivable facts -- FSP
    \\parity, whether a driver has run on real silicon, when it was last audited -- is
    \\written down nowhere the generator can read, so it is not guessed at here. That
    \\belongs in the [issue tracker](https://github.com/bsikar/ra8-firmware/issues).
    \\
    \\A driver is a source FAMILY: `ra8_ceu.c`, with the
    \\headers `ra8_ceu.h`, `ra8_ceu_api.h` and `ra8_ceu_types.h`, are one row. The
    \\family root is the shortest header name no other is a prefix of, matched at an
    \\underscore boundary so `ra8_etha` stays separate from `ra8_eth`. A source whose
    \\name predates the `ra8_` file convention (`adc.c`, `gpio.c`) is matched by its
    \\prefixed name too; one that matches no header family gets a row of its own.
    \\
    \\Where each column comes from:
    \\
    \\- **Src** / **Hdr** -- files in the family under `libs/ra8_hal/src` and
    \\  `libs/ra8_hal/inc`. The HUM-derived `*_regs.h` layouts and module-private
    \\  `*_internal.h` headers are not drivers and are excluded.
    \\- **API** -- distinct `<driver>_*` functions those headers declare, comments
    \\  stripped first.
    \\- **Tests** -- files under `tests/` naming at least one of the driver's symbols.
    \\  Matched by content rather than filename, so a driver exercised from a
    \\  differently-named suite is not reported as untested.
    \\- **Apps** -- app directories under `examples/` (and `apps/`, when present)
    \\  naming one of its symbols.
    \\
    \\A driver with no sources is a contract declared but not implemented here. One
    \\with no tests and no apps is exactly the gap this page exists to make visible.
    \\
    \\
;

pub fn render(alloc: std.mem.Allocator, drivers: []const Driver) ![]u8 {
    var tested: usize = 0;
    var used: usize = 0;
    var untouched: usize = 0;
    var headerless: usize = 0;
    for (drivers) |d| {
        if (d.tests.len > 0) tested += 1;
        if (d.apps.len > 0) used += 1;
        if (d.tests.len == 0 and d.apps.len == 0) untouched += 1;
        if (d.sources.len == 0) headerless += 1;
    }

    var buf: std.ArrayList(u8) = .empty;
    try buf.appendSlice(alloc, header_text);
    const summary = try std.fmt.allocPrint(
        alloc,
        "{d} drivers: {d} named by a host test, {d} named by an app, {d} by neither, {d} declared but not implemented here.\n\n",
        .{ drivers.len, tested, used, untouched, headerless },
    );
    try buf.appendSlice(alloc, summary);
    try buf.appendSlice(alloc, "| Driver | Src | Hdr | API | Tests | Apps |\n|---|---:|---:|---:|---:|---:|\n");
    for (drivers) |d| {
        const line = try std.fmt.allocPrint(
            alloc,
            "| `{s}` | {d} | {d} | {d} | {d} | {d} |\n",
            .{ d.name, d.sources.len, d.headers.len, d.api, d.tests.len, d.apps.len },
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
    const inc = try fs_util.joinRel(alloc, tmp_root, "libs/ra8_hal/inc");
    const src = try fs_util.joinRel(alloc, tmp_root, "libs/ra8_hal/src");
    try std.Io.Dir.cwd().createDirPath(io, inc);
    try std.Io.Dir.cwd().createDirPath(io, src);

    try fs_util.writeFile(io, try fs_util.joinRel(alloc, inc, "ra8_foo.h"), "#pragma once\n#include \"ra8_foo_api.h\"\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, inc, "ra8_foo_api.h"), "#pragma once\nra8_err_t ra8_foo_init(void);\nra8_err_t ra8_foo_read(int x);\n/* ra8_foo_ghost() only appears in prose. */\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, src, "ra8_foo.c"), "void ra8_foo_init(void) {}\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, src, "ra8_foo_dma.c"), "void ra8_foo_dma(void) {}\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, inc, "ra8_fooa.h"), "#pragma once\nra8_err_t ra8_fooa_init(void);\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, src, "ra8_fooa.c"), "void ra8_fooa_init(void) {}\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, inc, "ra8_bar.h"), "#pragma once\nra8_err_t ra8_bar_init(void);\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, inc, "ra8_foo_regs.h"), "#pragma once\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, inc, "ra8_foo_internal.h"), "#pragma once\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, tmp_root, "tests/src/test_something_else.c"), "void t(void) { ra8_foo_init(); }\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, tmp_root, "examples/tier/blinky/CMakeLists.txt"), "add_executable(blinky src/main.c)\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, tmp_root, "examples/tier/blinky/src/main.c"), "int main(void) { ra8_foo_read(1); }\n");

    const drivers = try collect(alloc, io, tmp_root);
    const page = try render(alloc, drivers);
    var map: std.StringHashMapUnmanaged(Driver) = .empty;
    for (drivers) |d| try map.put(alloc, d.name, d);

    var failures: usize = 0;
    const checks = [_]bool{
        map.count() == 3 and map.contains("ra8_foo") and map.contains("ra8_fooa") and map.contains("ra8_bar"),
        !map.contains("ra8_foo_regs"),
        map.get("ra8_fooa").?.sources.len != 0,
        map.get("ra8_foo").?.sources.len == 2,
        map.get("ra8_foo").?.headers.len == 2,
        map.get("ra8_foo").?.api == 2,
        map.get("ra8_bar").?.sources.len == 0,
        map.get("ra8_foo").?.tests.len == 1 and std.mem.eql(u8, map.get("ra8_foo").?.tests[0], "tests/src/test_something_else.c"),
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
    try out.print("driver-status --selftest: all 12 cases pass.\n", .{});
    return 0;
}
