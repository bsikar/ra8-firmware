//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Recover RA8 pin-list tables and section 1.6 ball-grid figures from PDF text (`RA8FW-1579`).
//! Port of `scripts/gen/pinout_parse.py`, preserving exact Unicode codepoint column offsets.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const model = @import("pinout_model.zig");

const min_layout_votes: usize = 2;

pub const PinRow = struct {
    balls: [4]?[]const u8 = .{ null, null, null, null },
    fields: [8][]const u8 = .{ "", "", "", "", "", "", "", "" },
};

pub fn pdfText(alloc: std.mem.Allocator, io: std.Io, pdf_path: []const u8) ![]u8 {
    if (!fs_util.fileExists(io, pdf_path)) return error.PdfMissing;
    const res = fs_util.runCmd(alloc, io, &.{ "pdftotext", "-layout", pdf_path, "-" }, null) catch return error.PdftotextFailed;
    if (res.term != .exited or res.term.exited != 0) return error.PdftotextFailed;
    return res.stdout;
}

fn isPyWhitespace(cp: u21) bool {
    return cp == ' ' or cp == '\t' or cp == '\r' or cp == '\n' or cp == 0x0b or cp == 0x0c;
}

const LineInfo = struct {
    bytes: []const u8,
    cp_byte_offs: []usize, // length cp_len + 1

    fn build(alloc: std.mem.Allocator, bytes: []const u8) !LineInfo {
        var offs: std.ArrayList(usize) = .empty;
        var it = (try std.unicode.Utf8View.init(bytes)).iterator();
        while (true) {
            try offs.append(alloc, it.i);
            _ = it.nextCodepoint() orelse break;
        }
        return .{ .bytes = bytes, .cp_byte_offs = try offs.toOwnedSlice(alloc) };
    }

    fn cpLen(self: LineInfo) usize {
        return self.cp_byte_offs.len - 1;
    }

    fn sliceCps(self: LineInfo, start_cp: usize, end_cp: usize) []const u8 {
        const s = @min(start_cp, self.cpLen());
        const e = @min(@max(end_cp, s), self.cpLen());
        return std.mem.trim(u8, self.bytes[self.cp_byte_offs[s]..self.cp_byte_offs[e]], " \t\r\n");
    }

    fn wordStarts(self: LineInfo, alloc: std.mem.Allocator) ![]usize {
        var starts: std.ArrayList(usize) = .empty;
        var it = (std.unicode.Utf8View.initUnchecked(self.bytes)).iterator();
        var cp_idx: usize = 0;
        var prev_ws = true;
        while (it.nextCodepoint()) |cp| : (cp_idx += 1) {
            const ws = isPyWhitespace(cp);
            if (!ws and prev_ws) try starts.append(alloc, cp_idx);
            prev_ws = ws;
        }
        return starts.toOwnedSlice(alloc);
    }
};

fn startsWithRowToken(line: []const u8) bool {
    // ^(?:[A-Z]{1,2}\d{1,2}|—)(?:\s|$)
    if (std.mem.startsWith(u8, line, model.dash)) {
        const rest = line[model.dash.len..];
        return rest.len == 0 or rest[0] == ' ' or rest[0] == '\t' or rest[0] == '\r';
    }
    var sp = std.mem.indexOfAny(u8, line, " \t\r");
    const tok = if (sp) |idx| line[0..idx] else line;
    _ = &sp;
    return model.splitBall(tok) != null;
}

const TableBlockHeader = struct {
    table_no: []const u8,
    kind: model.TableKind,
    part: usize,
    total: usize,
};

fn matchTableHeader(line_in: []const u8) ?TableBlockHeader {
    // ^Table\s+(\d+\.\d+)\s+Pin list for the (Standard|SiP) product\s+\((\d+) of (\d+)\)\s*$
    const s = std.mem.trim(u8, line_in, " \t\r");
    if (!std.mem.startsWith(u8, s, "Table")) return null;
    var rest = std.mem.trimStart(u8, s["Table".len..], " \t");
    if (rest.len == s["Table".len..].len) return null;

    const sp1 = std.mem.indexOfAny(u8, rest, " \t") orelse return null;
    const table_no = rest[0..sp1];
    const dot = std.mem.indexOfScalar(u8, table_no, '.') orelse return null;
    if (dot == 0 or dot + 1 == table_no.len) return null;
    for (table_no[0..dot]) |c| if (c < '0' or c > '9') return null;
    for (table_no[dot + 1 ..]) |c| if (c < '0' or c > '9') return null;

    rest = std.mem.trimStart(u8, rest[sp1..], " \t");
    if (!std.mem.startsWith(u8, rest, "Pin list for the ")) return null;
    rest = rest["Pin list for the ".len..];

    const kind: model.TableKind = if (std.mem.startsWith(u8, rest, "Standard product")) blk: {
        rest = rest["Standard product".len..];
        break :blk .standard;
    } else if (std.mem.startsWith(u8, rest, "SiP product")) blk: {
        rest = rest["SiP product".len..];
        break :blk .sip;
    } else return null;

    rest = std.mem.trimStart(u8, rest, " \t");
    if (rest.len < 5 or rest[0] != '(' or rest[rest.len - 1] != ')') return null;
    const inner = rest[1 .. rest.len - 1];
    const of_idx = std.mem.indexOf(u8, inner, " of ") orelse return null;
    const part = std.fmt.parseInt(usize, inner[0..of_idx], 10) catch return null;
    const total = std.fmt.parseInt(usize, inner[of_idx + " of ".len ..], 10) catch return null;
    return .{ .table_no = table_no, .kind = kind, .part = part, .total = total };
}

pub fn parseBlock(alloc: std.mem.Allocator, lines: []const []const u8, n_ball_cols: usize) ![][]const []const u8 {
    const n_cols = n_ball_cols + 8;
    var data_infos: std.ArrayList(LineInfo) = .empty;
    for (lines) |ln| {
        if (startsWithRowToken(ln)) try data_infos.append(alloc, try LineInfo.build(alloc, ln));
    }
    if (data_infos.items.len == 0) return &.{};

    // Count column-origin tuples across data rows
    const Vote = struct { origins: []const usize, count: usize };
    var votes: std.ArrayList(Vote) = .empty;
    for (data_infos.items) |info| {
        const starts = try info.wordStarts(alloc);
        var found = false;
        for (votes.items) |*v| {
            if (std.mem.eql(usize, v.origins, starts)) {
                v.count += 1;
                found = true;
                break;
            }
        }
        if (!found) try votes.append(alloc, .{ .origins = starts, .count = 1 });
    }
    std.mem.sort(Vote, votes.items, {}, struct {
        fn less(_: void, a: Vote, b: Vote) bool {
            return a.count > b.count;
        }
    }.less);

    var origins: ?[]const usize = null;
    for (votes.items) |v| {
        if (v.origins.len == n_cols) {
            if (v.count < min_layout_votes) return error.ParseError;
            origins = v.origins;
            break;
        }
    }
    const cols = origins orelse return error.ParseError;

    var rows: std.ArrayList(std.ArrayList([]const u8)) = .empty;
    for (lines) |ln| {
        if (startsWithRowToken(ln)) {
            const info = try LineInfo.build(alloc, ln);
            var cells: std.ArrayList([]const u8) = .empty;
            for (0..cols.len) |ci| {
                const start_cp = cols[ci];
                const end_cp = if (ci + 1 < cols.len) cols[ci + 1] else info.cpLen() + 1;
                try cells.append(alloc, info.sliceCps(start_cp, end_cp));
            }
            if (cells.items.len != n_cols) return error.ParseError;
            try rows.append(alloc, cells);
        } else if (rows.items.len > 0) {
            const info = try LineInfo.build(alloc, ln);
            const starts = try info.wordStarts(alloc);
            if (starts.len > 0) {
                var all_in = true;
                for (starts) |s| {
                    var hit = false;
                    for (cols) |c| if (c == s) {
                        hit = true;
                        break;
                    };
                    if (!hit) {
                        all_in = false;
                        break;
                    }
                }
                if (all_in) {
                    const last = &rows.items[rows.items.len - 1];
                    for (0..cols.len) |ci| {
                        const start_cp = cols[ci];
                        const end_cp = if (ci + 1 < cols.len) cols[ci + 1] else info.cpLen() + 1;
                        const frag = info.sliceCps(start_cp, end_cp);
                        if (frag.len > 0) {
                            last.items[ci] = try std.fmt.allocPrint(alloc, "{s}{s}", .{ last.items[ci], frag });
                        }
                    }
                }
            }
        }
    }

    const out = try alloc.alloc([]const []const u8, rows.items.len);
    for (rows.items, 0..) |r, idx| out[idx] = r.items;
    return out;
}

pub fn parsePinList(alloc: std.mem.Allocator, text: []const u8, group: model.Group, kind: model.TableKind) ![]PinRow {
    const n_balls: usize = if (kind == .standard) 4 else 2;
    const want = if (kind == .standard) group.std_table else group.sip_table;

    var seen_parts: std.AutoHashMapUnmanaged(usize, void) = .empty;
    var total_parts: ?usize = null;
    var all_raw_rows: std.ArrayList([]const []const u8) = .empty;

    var page_it = std.mem.splitScalar(u8, text, 0x0c); // '\f'
    while (page_it.next()) |page| {
        var cur: ?TableBlockHeader = null;
        var lines: std.ArrayList([]const u8) = .empty;
        var line_it = std.mem.splitScalar(u8, page, '\n');
        while (line_it.next()) |ln| {
            if (matchTableHeader(ln)) |hdr| {
                if (cur) |c| {
                    if (c.kind == kind) {
                        if (!std.mem.eql(u8, c.table_no, want)) return error.ParseError;
                        try seen_parts.put(alloc, c.part, {});
                        total_parts = c.total;
                        const blk = try parseBlock(alloc, lines.items, n_balls);
                        try all_raw_rows.appendSlice(alloc, blk);
                    }
                }
                cur = hdr;
                lines.clearRetainingCapacity();
            } else if (cur != null) {
                try lines.append(alloc, ln);
            }
        }
        if (cur) |c| {
            if (c.kind == kind) {
                if (!std.mem.eql(u8, c.table_no, want)) return error.ParseError;
                try seen_parts.put(alloc, c.part, {});
                total_parts = c.total;
                const blk = try parseBlock(alloc, lines.items, n_balls);
                try all_raw_rows.appendSlice(alloc, blk);
            }
        }
    }

    const total = total_parts orelse return error.ParseError;
    for (1..total + 1) |p| {
        if (!seen_parts.contains(p)) return error.ParseError;
    }

    var out: std.ArrayList(PinRow) = .empty;
    for (all_raw_rows.items) |cells| {
        var row = PinRow{};
        for (0..n_balls) |bi| {
            if (!std.mem.eql(u8, cells[bi], model.dash)) {
                if (model.splitBall(cells[bi]) == null) return error.ParseError;
                row.balls[bi] = cells[bi];
            }
        }
        for (0..8) |fi| {
            const c = cells[n_balls + fi];
            row.fields[fi] = if (std.mem.eql(u8, c, model.dash)) "" else c;
        }
        try out.append(alloc, row);
    }
    return out.toOwnedSlice(alloc);
}

fn matchFigureCaption(line: []const u8) ?[]const u8 {
    // ^\s*Figure 1\.[3-8]\s+Pin assignment for (.+?)\s*$
    const s = std.mem.trim(u8, line, " \t\r");
    if (!std.mem.startsWith(u8, s, "Figure 1.")) return null;
    if (s.len <= "Figure 1.".len) return null;
    const ch = s["Figure 1.".len];
    if (ch < '3' or ch > '8') return null;
    var rest = s["Figure 1.3".len..];
    if (rest.len == 0 or (rest[0] != ' ' and rest[0] != '\t')) return null;
    rest = std.mem.trimStart(u8, rest, " \t");
    if (!std.mem.startsWith(u8, rest, "Pin assignment for ")) return null;
    const label = std.mem.trim(u8, rest["Pin assignment for ".len..], " \t\r");
    return if (label.len > 0) label else null;
}

fn isPortWordChar(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '_';
}

pub fn figurePortSets(alloc: std.mem.Allocator, text: []const u8) ![6]std.StringHashMapUnmanaged(void) {
    var lines: std.ArrayList([]const u8) = .empty;
    var start: usize = 0;
    for (text, 0..) |c, idx| {
        if (c == '\n' or c == 0x0c) {
            try lines.append(alloc, text[start..idx]);
            start = idx + 1;
        }
    }
    try lines.append(alloc, text[start..]);

    const Cap = struct { line_idx: usize, label: []const u8 };
    var caps: std.ArrayList(Cap) = .empty;
    for (lines.items, 0..) |ln, idx| {
        if (matchFigureCaption(ln)) |lbl| try caps.append(alloc, .{ .line_idx = idx, .label = lbl });
    }
    if (caps.items.len != 6) return error.ParseError;

    var out: [6]std.StringHashMapUnmanaged(void) = .{ .empty, .empty, .empty, .empty, .empty, .empty };
    for (caps.items, 0..) |cap, idx| {
        var variant_opt: ?model.Variant = null;
        for (model.figure_variants) |fv| {
            if (std.mem.eql(u8, fv.label, cap.label)) {
                variant_opt = fv.variant;
                break;
            }
        }
        const v = variant_opt orelse return error.ParseError;
        const begin = if (idx > 0) caps.items[idx - 1].line_idx + 1 else 0;
        var ports = &out[v.keyIdx()];
        for (lines.items[begin..cap.line_idx]) |ln| {
            var pos: usize = 0;
            while (pos + 4 <= ln.len) : (pos += 1) {
                if (ln[pos] == 'P' and (pos == 0 or !isPortWordChar(ln[pos - 1]))) {
                    const c1 = ln[pos + 1];
                    const c2 = ln[pos + 2];
                    const c3 = ln[pos + 3];
                    const after_ok = (pos + 4 == ln.len) or !isPortWordChar(ln[pos + 4]);
                    if (((c1 >= '0' and c1 <= '9') or (c1 >= 'A' and c1 <= 'D')) and
                        (c2 >= '0' and c2 <= '9') and (c3 >= '0' and c3 <= '9') and after_ok)
                    {
                        try ports.put(alloc, ln[pos .. pos + 4], {});
                    }
                }
            }
        }
    }
    return out;
}

pub fn extractParts(alloc: std.mem.Allocator, text: []const u8, group: model.Group) ![]model.Part {
    var seen: std.StringHashMapUnmanaged(void) = .empty;
    var parts: std.ArrayList(model.Part) = .empty;
    var pos: usize = 0;
    while (pos + 13 <= text.len) : (pos += 1) {
        if (text[pos] == 'R' and text[pos + 1] == '7' and (pos == 0 or !isPortWordChar(text[pos - 1]))) {
            const after_ok = (pos + 13 == text.len) or !isPortWordChar(text[pos + 13]);
            if (!after_ok) continue;
            const tok = text[pos .. pos + 13];
            if ((tok[2] == 'K' or tok[2] == 'J') and tok[3] == 'A' and tok[4] == '8') {
                if (!seen.contains(tok)) {
                    const p = model.decodePart(tok) catch continue;
                    if (std.mem.eql(u8, p.group, group.name)) {
                        try seen.put(alloc, tok, {});
                        try parts.append(alloc, p);
                    }
                }
            }
        }
    }
    if (parts.items.len == 0) return error.ParseError;
    return parts.toOwnedSlice(alloc);
}
