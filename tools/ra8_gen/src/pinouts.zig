//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Generate and verify `docs/pinouts/` from the RA8D2/RA8P1 datasheets (`RA8FW-1579`).

const std = @import("std");
const fs_util = @import("fs_util.zig");
const model = @import("pinout_model.zig");
const parse = @import("pinout_parse.zig");
const render = @import("pinout_render.zig");

const parts_per_group: usize = 32;

const OutputFile = struct {
    name: []const u8,
    content: []const u8,
};

fn variantColIdx(v: model.Variant) usize {
    if (std.mem.eql(u8, &v.package, "AC")) return if (v.mipi) 0 else 1;
    if (std.mem.eql(u8, &v.package, "AB")) return if (v.mipi) 2 else 3;
    return if (v.mipi) 0 else 1;
}

fn validateVariant(
    alloc: std.mem.Allocator,
    variant: model.Variant,
    rows: []const parse.PinRow,
    figures: *const [6]std.StringHashMapUnmanaged(void),
) !struct { balls: usize, io_pins: usize } {
    const bidx = variantColIdx(variant);
    var ball_set: std.StringHashMapUnmanaged(void) = .empty;
    var port_set: std.StringHashMapUnmanaged(void) = .empty;
    var mine_count: usize = 0;

    for (rows) |r| {
        const b = r.balls[bidx] orelse continue;
        mine_count += 1;
        if (ball_set.contains(b)) return error.ParseError;
        try ball_set.put(alloc, b, {});
        const p = r.fields[@backingInt(model.Field.port)];
        if (p.len > 0) try port_set.put(alloc, p, {});
    }

    const pkg = model.getPackage(&variant.package) orelse return error.ParseError;
    if (mine_count != pkg.balls) return error.ParseError;
    if (port_set.count() != model.expectedIoPorts(variant)) return error.ParseError;

    const drawn = &figures[variant.keyIdx()];
    if (port_set.count() != drawn.count()) return error.ParseError;
    var pit = port_set.keyIterator();
    while (pit.next()) |k| {
        if (!drawn.contains(k.*)) return error.ParseError;
    }
    return .{ .balls = mine_count, .io_pins = port_set.count() };
}

fn buildSignatureMap(alloc: std.mem.Allocator, rows: []const parse.PinRow, cols: []const model.Variant) !std.StringHashMapUnmanaged([]const u8) {
    var out: std.StringHashMapUnmanaged([]const u8) = .empty;
    for (rows) |r| {
        for (cols, 0..) |col, ci| {
            const b = r.balls[ci] orelse continue;
            const key = try std.fmt.allocPrint(alloc, "{s}:{d}:{s}", .{ &col.package, @intFromBool(col.mipi), b });
            const val = try std.mem.join(alloc, "\x1f", &r.fields);
            try out.put(alloc, key, val);
        }
    }
    return out;
}

fn compareGroups(
    alloc: std.mem.Allocator,
    std_a: []const parse.PinRow,
    sip_a: []const parse.PinRow,
    std_b: []const parse.PinRow,
    sip_b: []const parse.PinRow,
) ![]const []const u8 {
    var notes: std.ArrayList([]const u8) = .empty;
    inline for ([_]struct { label: []const u8, a: []const parse.PinRow, b: []const parse.PinRow, cols: []const model.Variant }{
        .{ .label = "Standard", .a = std_a, .b = std_b, .cols = &model.standard_cols },
        .{ .label = "SiP", .a = sip_a, .b = sip_b, .cols = &model.sip_cols },
    }) |pair| {
        var sig_a = try buildSignatureMap(alloc, pair.a, pair.cols);
        var sig_b = try buildSignatureMap(alloc, pair.b, pair.cols);

        var diff_count: usize = 0;
        var ait = sig_a.iterator();
        while (ait.next()) |e| {
            const bval = sig_b.get(e.key_ptr.*) orelse {
                diff_count += 1;
                continue;
            };
            if (!std.mem.eql(u8, e.value_ptr.*, bval)) diff_count += 1;
        }
        var bit = sig_b.keyIterator();
        while (bit.next()) |k| {
            if (!sig_a.contains(k.*)) diff_count += 1;
        }

        if (diff_count == 0) {
            try notes.append(alloc, try std.fmt.allocPrint(
                alloc,
                "- **{s} products: identical.** Every ball of every {s} package carries the same function set on the RA8D2 and the RA8P1 -- {d} (variant, ball) pairs compared, established by diffing the two parsed pin lists rather than by assertion.",
                .{ pair.label, pair.label, sig_a.count() },
            ));
        } else {
            try notes.append(alloc, try std.fmt.allocPrint(alloc, "- **{s} products: {d} pair(s) differ** between RA8D2 and RA8P1.", .{ pair.label, diff_count }));
        }
    }
    try notes.appendSlice(alloc, &.{
        "",
        "The one function the two groups do not share (the RA8P1's Ethos-U55",
        "NPU) is not pinned out, so pin compatibility is what the diff above",
        "shows. See `docs/reference/ra8p1_vs_ra8d2.md` for the register-level delta.",
    });
    return notes.toOwnedSlice(alloc);
}

fn scrubTrailingSpaces(alloc: std.mem.Allocator, content: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var it = std.mem.splitScalar(u8, content, '\n');
    var first = true;
    while (it.next()) |ln| {
        if (!first) try out.append(alloc, '\n');
        first = false;
        try out.appendSlice(alloc, std.mem.trimEnd(u8, ln, " \t\r"));
    }
    return out.toOwnedSlice(alloc);
}

pub fn buildAll(alloc: std.mem.Allocator, io: std.Io, root: []const u8) ![]OutputFile {
    var files: std.ArrayList(OutputFile) = .empty;
    var variants: std.ArrayList(render.VariantSummary) = .empty;
    var parts_index: std.ArrayList(render.PartIndexEntry) = .empty;
    var std_rows: [2][]const parse.PinRow = undefined;
    var sip_rows: [2][]const parse.PinRow = undefined;

    for (model.groups, 0..) |grp, gi| {
        const pdf_full = try fs_util.joinRel(alloc, root, grp.pdf_rel);
        const text = try parse.pdfText(alloc, io, pdf_full);
        const parts = try parse.extractParts(alloc, text, grp);
        if (parts.len != parts_per_group) return error.ParseError;
        const figures = try parse.figurePortSets(alloc, text);
        std_rows[gi] = try parse.parsePinList(alloc, text, grp, .standard);
        sip_rows[gi] = try parse.parsePinList(alloc, text, grp, .sip);

        for (model.standard_cols) |col| {
            const stats = try validateVariant(alloc, col, std_rows[gi], &figures);
            const slug = try model.variantSlug(alloc, &col.package, col.mipi);
            const fname = try std.fmt.allocPrint(alloc, "{s}_{s}.txt", .{ grp.slug, slug });
            const body = try render.renderVariant(alloc, grp, col, std_rows[gi], parts);
            try files.append(alloc, .{ .name = fname, .content = try scrubTrailingSpaces(alloc, body) });
            try variants.append(alloc, .{ .group = grp.name, .variant = col, .filename = fname, .balls = stats.balls, .io_pins = stats.io_pins });
        }
        for (model.sip_cols) |col| {
            const stats = try validateVariant(alloc, col, sip_rows[gi], &figures);
            const slug = try model.variantSlug(alloc, &col.package, col.mipi);
            const fname = try std.fmt.allocPrint(alloc, "{s}_{s}.txt", .{ grp.slug, slug });
            const body = try render.renderVariant(alloc, grp, col, sip_rows[gi], parts);
            try files.append(alloc, .{ .name = fname, .content = try scrubTrailingSpaces(alloc, body) });
            try variants.append(alloc, .{ .group = grp.name, .variant = col, .filename = fname, .balls = stats.balls, .io_pins = stats.io_pins });
        }
        for (parts) |p| {
            const slug = try model.variantSlug(alloc, &p.package, p.mipi());
            const fname = try std.fmt.allocPrint(alloc, "{s}_{s}.txt", .{ grp.slug, slug });
            try parts_index.append(alloc, .{ .part = p, .filename = fname });
        }
    }

    const compat = try compareGroups(alloc, std_rows[0], sip_rows[0], std_rows[1], sip_rows[1]);
    const readme = try render.renderIndex(alloc, variants.items, parts_index.items, compat);
    try files.append(alloc, .{ .name = "README.md", .content = try scrubTrailingSpaces(alloc, readme) });

    std.mem.sort(OutputFile, files.items, {}, struct {
        fn less(_: void, a: OutputFile, b: OutputFile) bool {
            return std.mem.order(u8, a.name, b.name) == .lt;
        }
    }.less);
    return files.toOwnedSlice(alloc);
}

pub fn runSelftest(alloc: std.mem.Allocator) !usize {
    const origins = [_]usize{ 0, 9, 18, 27, 36, 50, 58, 67, 79, 105, 125, 137 };
    const lay = struct {
        fn row(a: std.mem.Allocator, cells: []const []const u8) ![]const u8 {
            var line: std.ArrayList(u8) = .empty;
            var cp_len: usize = 0;
            for (cells, 0..) |cell, i| {
                const orig = origins[i];
                while (cp_len < orig) : (cp_len += 1) try line.append(a, ' ');
                try line.appendSlice(a, cell);
                cp_len += std.unicode.utf8CountCodepoints(cell) catch cell.len;
            }
            return line.toOwnedSlice(a);
        }
    }.row;

    const d = model.dash;
    const page = [_][]const u8{
        "         BGA289            BGA224",
        "BGA289   MIPI     BGA224   MIPI     Debug, CAC   ports",
        "",
        try lay(alloc, &.{ "A1", "A1", "C4", "C4", d, "P609", "D7/DQ7", "IRQ29", "TXD0_C/SDA0_C/", "GTIU/", d, "LCD_DA" }),
        try lay(alloc, &.{ "", "", "", "", "", "", "", "", "MOSI0_C", "GTIOC5B", "", "TA6_A" }),
        try lay(alloc, &.{ "A2", d, "C5", "C5", "VSS", d, d, d, d, d, d, d }),
        try lay(alloc, &.{ "A3", "A3", d, d, d, "P610", d, "IRQ2", d, d, d, d }),
        "",
        "R01DS0493EJ0130 Rev.1.30                          Page 26 of 292",
    };

    var fails: usize = 0;
    const rows = try parse.parseBlock(alloc, &page, 4);
    if (rows.len != 3) fails += 1;
    if (rows.len == 3) {
        if (!std.mem.eql(u8, rows[0][8], "TXD0_C/SDA0_C/MOSI0_C")) fails += 1;
        if (!std.mem.eql(u8, rows[0][11], "LCD_DATA6_A")) fails += 1;
        if (!std.mem.eql(u8, rows[1][1], d)) fails += 1;
        if (!std.mem.eql(u8, rows[2][0], "A3") or !std.mem.eql(u8, rows[2][5], "P610")) fails += 1;
    }

    if (parse.parseBlock(alloc, &.{ "A1  A1  C4  P609", "A2  A2", "A3   A3  C6" }, 4)) |_| {
        fails += 1;
    } else |_| {}

    const narrow = [_][]const u8{
        try lay(alloc, &.{ "A1", "A1", "C4", "C4", d, "P609" }),
        try lay(alloc, &.{ "A1", "A1", "C4", "C4", d, "P609" }),
        try lay(alloc, &.{ "A1", "A1", "C4", "C4", d, "P609" }),
        try lay(alloc, &.{ "A1", "A1", "C4", "C4", d, "P609" }),
    };
    if (parse.parseBlock(alloc, &narrow, 4)) |_| {
        fails += 1;
    } else |_| {}

    const p = try model.decodePart("R7KA8D2KFLCAC");
    if (!std.mem.eql(u8, p.group, "RA8D2") or !std.mem.eql(u8, p.cores(), "dual") or !p.mipi() or !std.mem.eql(u8, &p.package, "AC")) fails += 1;
    if (model.decodePart("R7KA8D2ADLCAZ")) |_| fails += 1 else |_| {}
    if (model.decodePart("R7KA8D2JRLSAJ")) |_| fails += 1 else |_| {}

    var doc: std.ArrayList(u8) = .empty;
    for (model.figure_variants, 0..) |fv, i| {
        try doc.appendSlice(alloc, try std.fmt.allocPrint(alloc, "  {s} grid  P0{d:0>2}  P1{d:0>2}\n  Figure 1.{d}      Pin assignment for {s}\n", .{ fv.label, i, i, i + 3, fv.label }));
    }
    const figs = try parse.figurePortSets(alloc, doc.items);
    if (!figs[0].contains("P000") or !figs[0].contains("P100")) fails += 1;
    const broken = std.mem.replaceOwned(u8, alloc, doc.items, "Figure 1.3      Pin assignment for BGA 289-pin", "") catch doc.items;
    if (parse.figurePortSets(alloc, broken)) |_| fails += 1 else |_| {}

    const wrapped = try render.wrapCell(alloc, "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/B/C", 10);
    for (wrapped) |ln| if (ln.len > 10) {
        fails += 1;
    };
    const joined = try std.mem.join(alloc, "", wrapped);
    if (!std.mem.eql(u8, joined, "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/B/C")) fails += 1;
    const empty = try render.wrapCell(alloc, "", 10);
    if (empty.len != 1 or !std.mem.eql(u8, empty[0], "-")) fails += 1;

    return fails;
}

pub fn run(alloc: std.mem.Allocator, io: std.Io, args: []const []const u8, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();

    var check_only = false;
    var do_selftest = false;
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--check")) {
            check_only = true;
        } else if (std.mem.eql(u8, arg, "--selftest")) {
            do_selftest = true;
        } else {
            try err_out.print("usage: ra8_gen pinouts [--check] [--selftest]\n", .{});
            return 2;
        }
    }

    if (do_selftest) {
        const fails = try runSelftest(a);
        if (fails > 0) {
            try err_out.print("pinouts --selftest: {d} failure(s)\n", .{fails});
            return 1;
        }
        try out.print("pinouts --selftest: all checks passed\n", .{});
        return 0;
    }

    const root = try fs_util.findRepoRoot(a, io);
    const out_dir = try fs_util.joinRel(a, root, model.out_dir_rel);
    if (check_only) {
        var missing_pdf = false;
        for (model.groups) |grp| {
            const pdf_full = try fs_util.joinRel(a, root, grp.pdf_rel);
            if (!fs_util.fileExists(io, pdf_full)) {
                missing_pdf = true;
                break;
            }
        }
        if (missing_pdf) {
            const readme_path = try fs_util.joinRel(a, out_dir, "README.md");
            const cur = fs_util.readFileAlloc(a, io, readme_path, 8 * 1024 * 1024) catch {
                try err_out.print("pinouts: missing {s}/README.md\n", .{model.out_dir_rel});
                return 1;
            };
            if (cur.len == 0) {
                try err_out.print("pinouts: empty {s}/README.md\n", .{model.out_dir_rel});
                return 1;
            }
            try out.print("pinouts: SKIP (vendor datasheet PDFs not present locally; committed {s}/ verified present)\n", .{model.out_dir_rel});
            return 0;
        }
    }
    const files = buildAll(a, io, root) catch |err| {
        try err_out.print("pinouts: {s}\n", .{@errorName(err)});
        return 1;
    };

    if (check_only) {
        var problems: usize = 0;
        var expected_map: std.StringHashMapUnmanaged(void) = .empty;
        for (files) |f| {
            try expected_map.put(a, f.name, {});
            const full = try fs_util.joinRel(a, out_dir, f.name);
            const cur = fs_util.readFileAlloc(a, io, full, 8 * 1024 * 1024) catch {
                try err_out.print("pinouts: missing {s}/{s}\n", .{ model.out_dir_rel, f.name });
                problems += 1;
                continue;
            };
            if (!std.mem.eql(u8, cur, f.content)) {
                try err_out.print("pinouts: stale {s}/{s}\n", .{ model.out_dir_rel, f.name });
                problems += 1;
            }
        }
        if (std.Io.Dir.cwd().openDir(io, out_dir, .{ .iterate = true })) |dir_val| {
            var dir = dir_val;
            defer dir.close(io);
            var it = dir.iterate();
            while (try it.next(io)) |entry| {
                if (!expected_map.contains(entry.name)) {
                    try err_out.print("pinouts: unexpected {s}/{s}\n", .{ model.out_dir_rel, entry.name });
                    problems += 1;
                }
            }
        } else |_| {}
        if (problems > 0) return 1;
        try out.print("pinouts: {d} file(s) up to date\n", .{files.len});
        return 0;
    }

    var expected_map: std.StringHashMapUnmanaged(void) = .empty;
    for (files) |f| {
        try expected_map.put(a, f.name, {});
        try fs_util.writeFile(io, try fs_util.joinRel(a, out_dir, f.name), f.content);
    }
    if (std.Io.Dir.cwd().openDir(io, out_dir, .{ .iterate = true })) |dir_val| {
        var dir = dir_val;
        defer dir.close(io);
        var it = dir.iterate();
        while (try it.next(io)) |entry| {
            if (!expected_map.contains(entry.name)) {
                const stale = try fs_util.joinRel(a, out_dir, entry.name);
                std.Io.Dir.cwd().deleteFile(io, stale) catch {};
            }
        }
    } else |_| {}
    try out.print("pinouts: wrote {d} file(s) to {s}/\n", .{ files.len, model.out_dir_rel });
    return 0;
}
