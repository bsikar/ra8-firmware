//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Render parsed RA8 pin lists into `docs/pinouts/` files (`RA8FW-1579`).
//! Port of `scripts/gen/pinout_render.py`.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const model = @import("pinout_model.zig");
const parse = @import("pinout_parse.zig");

const rule = "--------------------------------------------------------------------------------";
const eq_rule = "================================================================================";
const ports_per_line: usize = 6;

pub fn fieldWidth(f: model.Field) usize {
    return switch (f) {
        .port => 6,
        .power => 12,
        .exbus => 9,
        .irq => 11,
        .comms => 44,
        .timer => 24,
        .analog => 11,
        .video => 18,
    };
}

pub fn wrapCell(alloc: std.mem.Allocator, value: []const u8, width: usize) ![]const []const u8 {
    if (value.len == 0) {
        const one = try alloc.alloc([]const u8, 1);
        one[0] = "-";
        return one;
    }
    const eff_width = @max(width, 1);
    var pieces: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, value, '/');
    while (it.next()) |seg| {
        try pieces.append(alloc, seg);
    }
    for (0..pieces.items.len) |i| {
        if (i + 1 < pieces.items.len) {
            pieces.items[i] = try std.fmt.allocPrint(alloc, "{s}/", .{pieces.items[i]});
        }
    }

    var out: std.ArrayList([]const u8) = .empty;
    var line: []const u8 = "";
    for (pieces.items) |raw_piece| {
        var piece = raw_piece;
        if (line.len > 0 and line.len + piece.len > eff_width) {
            try out.append(alloc, line);
            line = "";
        }
        while (piece.len > eff_width) {
            if (line.len > 0) {
                try out.append(alloc, line);
                line = "";
            }
            try out.append(alloc, piece[0..eff_width]);
            piece = piece[eff_width..];
        }
        line = if (line.len == 0) piece else try std.fmt.allocPrint(alloc, "{s}{s}", .{ line, piece });
    }
    if (line.len > 0) try out.append(alloc, line);
    return out.toOwnedSlice(alloc);
}

fn appendCentered(buf: *std.ArrayList(u8), alloc: std.mem.Allocator, text: []const u8, width: usize) !void {
    if (text.len >= width) {
        try buf.appendSlice(alloc, text);
        return;
    }
    const pad = width - text.len;
    // Python str.center puts extra space on the left when width is odd and text is even,
    // and on the right when width is even and text is odd. Specifically:
    // left = pad // 2 + (pad & width & 1) ... actually Python C:
    // marg = n - len; left = marg // 2 + (marg & width & 1) -> wait:
    // In CPython unicodeobject.c: left = marg/2 + (marg & width & 1)? Let's check:
    // width=5, len=2 -> marg=3, width&1=1 -> left=1+(1&1)=2, right=1 ("  ab ")
    // width=4, len=1 -> marg=3, width&1=0 -> left=1, right=2 (" a  ")
    const left = (pad / 2) + (pad & width & 1);
    const right = pad - left;
    for (0..left) |_| try buf.append(alloc, ' ');
    try buf.appendSlice(alloc, text);
    for (0..right) |_| try buf.append(alloc, ' ');
}

fn appendLeft(buf: *std.ArrayList(u8), alloc: std.mem.Allocator, text: []const u8, width: usize) !void {
    try buf.appendSlice(alloc, text);
    if (text.len < width) {
        for (0..width - text.len) |_| try buf.append(alloc, ' ');
    }
}

fn upperAscii(alloc: std.mem.Allocator, s: []const u8) ![]u8 {
    const out = try alloc.dupe(u8, s);
    for (out) |*c| c.* = std.ascii.toUpper(c.*);
    return out;
}

fn wrapTextSimple(alloc: std.mem.Allocator, text: []const u8, width: usize, initial: []const u8, subseq: []const u8) ![]const []const u8 {
    // Matches Python textwrap.wrap for plain space-separated prose with fixed indents.
    var words: std.ArrayList([]const u8) = .empty;
    var it = std.mem.tokenizeAny(u8, text, " \t\r\n");
    while (it.next()) |w| try words.append(alloc, w);

    var lines: std.ArrayList([]const u8) = .empty;
    var wi: usize = 0;
    var first = true;
    while (wi < words.items.len) {
        const indent = if (first) initial else subseq;
        first = false;
        var cur: std.ArrayList(u8) = .empty;
        try cur.appendSlice(alloc, indent);
        try cur.appendSlice(alloc, words.items[wi]);
        wi += 1;
        while (wi < words.items.len and cur.items.len + 1 + words.items[wi].len <= width) {
            try cur.append(alloc, ' ');
            try cur.appendSlice(alloc, words.items[wi]);
            wi += 1;
        }
        try lines.append(alloc, try cur.toOwnedSlice(alloc));
    }
    return lines.toOwnedSlice(alloc);
}

fn colIdxInRows(variant: model.Variant) usize {
    if (std.mem.eql(u8, &variant.package, "AC")) return if (variant.mipi) 0 else 1;
    if (std.mem.eql(u8, &variant.package, "AB")) return if (variant.mipi) 2 else 3;
    return if (variant.mipi) 0 else 1;
}

fn renderGrid(alloc: std.mem.Allocator, rows: []const parse.PinRow, variant: model.Variant, out_lines: *std.ArrayList([]const u8)) !void {
    const bidx = colIdxInRows(variant);
    var placed: std.StringHashMapUnmanaged([]const u8) = .empty;
    var row_set: std.StringHashMapUnmanaged(void) = .empty;
    var num_set: std.AutoHashMapUnmanaged(u16, void) = .empty;
    var max_val_len: usize = 0;

    for (rows) |r| {
        const ball = r.balls[bidx] orelse continue;
        const port_s = r.fields[@backingInt(model.Field.port)];
        const pow_s = r.fields[@backingInt(model.Field.power)];
        const val = if (port_s.len > 0) port_s else if (pow_s.len > 0) pow_s else "-";
        try placed.put(alloc, ball, val);
        max_val_len = @max(max_val_len, val.len);
        const sb = model.splitBall(ball) orelse return error.ParseError;
        try row_set.put(alloc, sb.row, {});
        try num_set.put(alloc, sb.num, {});
    }

    var letters: std.ArrayList([]const u8) = .empty;
    var rit = row_set.keyIterator();
    while (rit.next()) |k| try letters.append(alloc, k.*);
    std.mem.sort([]const u8, letters.items, {}, struct {
        fn less(_: void, a: []const u8, b: []const u8) bool {
            if (a.len != b.len) return a.len < b.len;
            return std.mem.order(u8, a, b) == .lt;
        }
    }.less);

    var numbers: std.ArrayList(u16) = .empty;
    var nit = num_set.keyIterator();
    while (nit.next()) |k| try numbers.append(alloc, k.*);
    std.mem.sort(u16, numbers.items, {}, std.sort.asc(u16));

    var width: usize = max_val_len;
    var pad: usize = 0;
    for (numbers.items) |n| {
        const s = try std.fmt.allocPrint(alloc, "{d}", .{n});
        width = @max(width, s.len);
    }
    for (letters.items) |l| pad = @max(pad, l.len);

    var hdr: std.ArrayList(u8) = .empty;
    for (0..pad + 1) |_| try hdr.append(alloc, ' ');
    for (numbers.items, 0..) |n, idx| {
        if (idx > 0) try hdr.append(alloc, ' ');
        const s = try std.fmt.allocPrint(alloc, "{d}", .{n});
        try appendCentered(&hdr, alloc, s, width);
    }
    try out_lines.append(alloc, std.mem.trimEnd(u8, try hdr.toOwnedSlice(alloc), " "));

    for (letters.items) |letter| {
        var line: std.ArrayList(u8) = .empty;
        try appendLeft(&line, alloc, letter, pad);
        try line.append(alloc, ' ');
        for (numbers.items, 0..) |num, idx| {
            if (idx > 0) try line.append(alloc, ' ');
            const bkey = try std.fmt.allocPrint(alloc, "{s}{d}", .{ letter, num });
            const val = placed.get(bkey) orelse "";
            try appendCentered(&line, alloc, val, width);
        }
        try out_lines.append(alloc, std.mem.trimEnd(u8, try line.toOwnedSlice(alloc), " "));
    }
}

pub fn renderVariant(
    alloc: std.mem.Allocator,
    group: model.Group,
    variant: model.Variant,
    rows: []const parse.PinRow,
    parts: []const model.Part,
) ![]u8 {
    const pkg = model.getPackage(&variant.package) orelse return error.ParseError;
    const bidx = colIdxInRows(variant);
    const RowRef = struct { ball: []const u8, row: parse.PinRow };
    var mine: std.ArrayList(RowRef) = .empty;
    var io_pins: std.ArrayList(RowRef) = .empty;
    for (rows) |r| {
        if (r.balls[bidx]) |b| {
            try mine.append(alloc, .{ .ball = b, .row = r });
            if (r.fields[@backingInt(model.Field.port)].len > 0) {
                try io_pins.append(alloc, .{ .ball = b, .row = r });
            }
        }
    }
    std.mem.sort(RowRef, mine.items, {}, struct {
        fn less(_: void, a: RowRef, b: RowRef) bool {
            return model.ballLess({}, a.ball, b.ball);
        }
    }.less);

    var lines: std.ArrayList([]const u8) = .empty;
    const kind_str = if (pkg.sip) "SiP" else "Standard";
    const table_str = if (pkg.sip) group.sip_table else group.std_table;
    const title = try std.fmt.allocPrint(alloc, "{s} group pinout -- LFBGA {d}-pin, {s} MIPI DSI/CSI", .{
        group.name, pkg.balls, if (variant.mipi) "with" else "without",
    });

    try lines.appendSlice(alloc, &.{
        eq_rule,
        title,
        eq_rule,
        "",
        "GENERATED FILE -- DO NOT EDIT BY HAND.",
        "  Regenerate with: zig build gen-tool && ./zig-out/bin/ra8_gen pinouts",
        "",
        try std.fmt.allocPrint(alloc, "Source : {s} Group Datasheet {s}, section 1.7", .{ group.name, group.doc_id }),
        try std.fmt.allocPrint(alloc, "         \"Pin Lists\", Table {s} \"Pin list for the {s} product\",", .{ table_str, kind_str }),
        try std.fmt.allocPrint(alloc, "         column \"BGA{d}{s}\".", .{ pkg.balls, if (variant.mipi) "" else " without MIPI" }),
        "",
        try std.fmt.allocPrint(alloc, "Package       : {s} ({s})", .{ pkg.renesas, pkg.jeita }),
        try std.fmt.allocPrint(alloc, "                LFBGA {d}-pin, {s}", .{ pkg.balls, pkg.body }),
        try std.fmt.allocPrint(alloc, "Balls         : {d}", .{mine.items.len}),
        try std.fmt.allocPrint(alloc, "I/O port pins : {d}", .{io_pins.items.len}),
        try std.fmt.allocPrint(alloc, "MIPI DSI/CSI  : {s}", .{if (variant.mipi) "available" else "not available"}),
    });
    const wrapped_tag = try wrapTextSimple(alloc, group.tagline, 64, "Group         : ", "                ");
    try lines.appendSlice(alloc, wrapped_tag);
    try lines.append(alloc, "");

    // Matching part numbers
    var matching: std.ArrayList(model.Part) = .empty;
    for (parts) |p| {
        if (std.mem.eql(u8, &p.package, &variant.package) and p.mipi() == variant.mipi) {
            try matching.append(alloc, p);
        }
    }
    try lines.appendSlice(alloc, &.{
        try std.fmt.allocPrint(alloc, "Part numbers using this ball map ({d}):", .{matching.items.len}),
        "",
        "    Part number      Cores   Code memory                      Junction temp",
        "    ---------------- ------- -------------------------------- --------------",
    });
    for (matching.items) |p| {
        var ln: std.ArrayList(u8) = .empty;
        try ln.appendSlice(alloc, "    ");
        try appendLeft(&ln, alloc, p.number, 16);
        try ln.append(alloc, ' ');
        try appendLeft(&ln, alloc, p.cores(), 7);
        try ln.append(alloc, ' ');
        try appendLeft(&ln, alloc, model.mramLabel(p.mram), 32);
        try ln.append(alloc, ' ');
        try appendLeft(&ln, alloc, model.tempLabel(p.temp), 14);
        try lines.append(alloc, std.mem.trimEnd(u8, try ln.toOwnedSlice(alloc), " "));
    }
    try lines.appendSlice(alloc, &.{
        "",
        "Every part number above has an identical ball map; they",
        "differ only in core count, memory size and temperature",
        "grade. See docs/pinouts/README.md for the full matrix.",
        "",
        rule,
        "1. Ball grid (top view)",
        rule,
        "",
        "Each cell names the I/O port pin, or the power/system",
        "function for balls that are not port pins. Blank = no ball.",
        "",
    });
    try renderGrid(alloc, rows, variant, &lines);
    try lines.append(alloc, "");

    // Section 2
    try lines.appendSlice(alloc, &.{ rule, "2. Alternate functions per ball", rule, "" });
    for (model.column_order) |col| {
        var ln: std.ArrayList(u8) = .empty;
        try ln.appendSlice(alloc, "  ");
        try appendLeft(&ln, alloc, try upperAscii(alloc, col.name()), 7);
        try ln.appendSlice(alloc, col.heading());
        try lines.append(alloc, try ln.toOwnedSlice(alloc));
    }
    try lines.appendSlice(alloc, &.{
        "",
        "  A field reads \"-\" when the ball offers nothing in that",
        "  category. Suffixes _A/_B/_C are the datasheet's pin-",
        "  candidate variants; \"-DS\" marks a deep-standby-capable",
        "  interrupt input.",
        "",
    });

    var thdr: std.ArrayList(u8) = .empty;
    try appendLeft(&thdr, alloc, "BALL", 5);
    for (model.column_order) |col| {
        try appendLeft(&thdr, alloc, try upperAscii(alloc, col.name()), fieldWidth(col) + 1);
    }
    const thdr_s = std.mem.trimEnd(u8, try thdr.toOwnedSlice(alloc), " ");
    try lines.append(alloc, thdr_s);
    const dash_hdr = try alloc.alloc(u8, thdr_s.len);
    @memset(dash_hdr, '-');
    try lines.append(alloc, dash_hdr);

    for (mine.items) |m| {
        var cells: [8][]const []const u8 = undefined;
        var max_lines: usize = 1;
        for (model.column_order, 0..) |col, ci| {
            cells[ci] = try wrapCell(alloc, m.row.fields[@backingInt(col)], fieldWidth(col));
            max_lines = @max(max_lines, cells[ci].len);
        }
        for (0..max_lines) |li| {
            var ln: std.ArrayList(u8) = .empty;
            try appendLeft(&ln, alloc, if (li == 0) m.ball else "", 5);
            for (model.column_order, 0..) |col, ci| {
                const piece = if (li < cells[ci].len) cells[ci][li] else "";
                try appendLeft(&ln, alloc, piece, fieldWidth(col) + 1);
            }
            try lines.append(alloc, std.mem.trimEnd(u8, try ln.toOwnedSlice(alloc), " "));
        }
    }
    try lines.append(alloc, "");

    // Section 3
    try lines.appendSlice(alloc, &.{
        rule,
        "3. I/O port pin index",
        rule,
        "",
        try std.fmt.allocPrint(alloc, "{d} port pins, in port order.", .{io_pins.items.len}),
        "",
    });
    std.mem.sort(RowRef, io_pins.items, {}, struct {
        fn less(_: void, a: RowRef, b: RowRef) bool {
            return model.portLess({}, a.row.fields[@backingInt(model.Field.port)], b.row.fields[@backingInt(model.Field.port)]);
        }
    }.less);

    var pi: usize = 0;
    while (pi < io_pins.items.len) : (pi += ports_per_line) {
        const end = @min(pi + ports_per_line, io_pins.items.len);
        var ln: std.ArrayList(u8) = .empty;
        try ln.appendSlice(alloc, "    ");
        for (io_pins.items[pi..end], 0..) |item, ci| {
            if (ci > 0) try ln.appendSlice(alloc, "  ");
            try appendLeft(&ln, alloc, item.row.fields[@backingInt(model.Field.port)], 5);
            try ln.append(alloc, ' ');
            try appendLeft(&ln, alloc, item.ball, 4);
        }
        try lines.append(alloc, std.mem.trimEnd(u8, try ln.toOwnedSlice(alloc), " "));
    }
    try lines.append(alloc, "");

    try lines.append(alloc, "");
    return std.mem.join(alloc, "\n", lines.items);
}

pub const VariantSummary = struct {
    group: []const u8,
    variant: model.Variant,
    filename: []const u8,
    balls: usize,
    io_pins: usize,
};

pub const PartIndexEntry = struct {
    part: model.Part,
    filename: []const u8,
};

pub fn renderIndex(
    alloc: std.mem.Allocator,
    variants: []const VariantSummary,
    parts: []const PartIndexEntry,
    compat: []const []const u8,
) ![]u8 {
    var aw: std.Io.Writer.Allocating = .init(alloc);
    const w = &aw.writer;
    try w.writeAll(
        \\# RA8 pinout reference
        \\
        \\Ball maps for every orderable RA8D2 and RA8P1 part number, parsed
        \\out of section 1.7 "Pin Lists" of the two group datasheets by
        \\`ra8_gen pinouts`. **These files are generated -- edit the
        \\generator, not the output.** `ra8_gen pinouts --check` runs in CI, so
        \\a datasheet revision that moves a ball cannot land without the
        \\reference moving with it.
        \\
        \\## Which file do I want?
        \\
        \\A part number's ball map is fixed by exactly two of its fields: the
        \\**package** and whether its **feature set** bonds out MIPI DSI/CSI
        \\(`B` and `K` do; `A` and `J` do not). Memory size, core count and
        \\temperature grade never move a ball, so the 64 part numbers below
        \\collapse onto 12 ball maps.
        \\
        \\| Group | Package | MIPI DSI/CSI | Balls | I/O | Pinout file |
        \\|---|---|---|---|---|---|
        \\
    );
    for (variants) |v| {
        const pkg = model.getPackage(&v.variant.package) orelse return error.ParseError;
        try w.print("| {s} | LFBGA {d}{s} | {s} | {d} | {d} | [`{s}`]({s}) |\n", .{
            v.group,
            pkg.balls,
            if (pkg.sip) " (SiP)" else "",
            if (v.variant.mipi) "yes" else "no",
            v.balls,
            v.io_pins,
            v.filename,
            v.filename,
        });
    }
    try w.writeAll(
        \\
        \\## Part number -> ball map
        \\
        \\Decoded from the part-numbering scheme (Figure 1.2 of either
        \\datasheet), cross-checked against the printed product list.
        \\
        \\| Part number | Group | Cores | MIPI | Code memory | SRAM[^sram] | Junction temp | Package | Pinout file |
        \\|---|---|---|---|---|---|---|---|---|
        \\
    );
    for (parts) |pe| {
        const p = pe.part;
        const pkg = model.getPackage(&p.package) orelse return error.ParseError;
        try w.print("| `{s}` | {s} | {s} | {s} | {s} | {s} | {s} | LFBGA {d}{s} | [`{s}`]({s}) |\n", .{
            p.number,
            p.group,
            p.cores(),
            if (p.mipi()) "yes" else "no",
            model.mramLabel(p.mram),
            p.sram(),
            model.tempLabel(p.temp),
            pkg.balls,
            if (pkg.sip) " SiP" else "",
            pe.filename,
            pe.filename,
        });
    }
    try w.writeAll(
        \\
        \\[^sram]: SRAM is the one column here that is not pinout data and not read
        \\    per-part: the Function Comparison table merges it across columns, giving
        \\    1792 KB for the single-core feature sets (`A`, `B`) and 1664 KB for the
        \\    dual-core ones (`J`, `K`), the latter spending 128 KB on the CM33 TCM.
        \\    Every SiP part is dual-core. Take it as orientation and confirm against
        \\    the datasheet before sizing anything against it.
        \\
        \\## Reading a part number
        \\
        \\```
        \\R 7 K A 8 D 2 A D L C AB
        \\          | | | | | |  +-- package: AB=LFBGA224 AC=LFBGA289 AJ=LFBGA303
        \\          | | | | | +----- quality grade: C=standard S=SiP
        \\          | | | | +------- junction temp: L=0..95C D=-40..105C
        \\          | | | +--------- code memory: D=512KB F=1MB R=1MB+4MB S=1MB+8MB
        \\          | | +----------- feature set: A/B single core, J/K dual core;
        \\          | |              B/K bond out MIPI DSI/CSI, A/J do not
        \\          +-+------------- group: D2=RA8D2, P1=RA8P1
        \\```
        \\
        \\The leading `R7K`/`R7J` also encodes the memory technology (`K`=MRAM,
        \\`J`=MRAM+flash SiP) and so tracks the quality-grade and package
        \\fields; the generator rejects a part number where the three
        \\disagree.
        \\
        \\## Pin compatibility between the two groups
        \\
        \\
    );
    for (compat) |c| {
        try w.print("{s}\n", .{c});
    }
    try w.writeAll(
        \\
        \\## Sources
        \\
        \\| Group | Datasheet | Committed as |
        \\|---|---|---|
        \\
    );
    for (model.groups) |g| {
        try w.print("| {s} | {s} | `{s}` |\n", .{ g.name, g.doc_id, g.pdf_rel });
    }
    try w.writeAll(
        \\
        \\The Hardware User's Manual, not the datasheet, is the authority on
        \\*register* programming for any of these pins -- see
        \\`docs/reference/README.md`. The datasheet is the authority on which
        \\ball carries which function, which is what these files record.
    );
    try w.writeAll("\n\n");
    return aw.toOwnedSlice();
}
