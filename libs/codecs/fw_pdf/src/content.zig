//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap PDF content-stream operator interpreter (RA8FW-1765):
//! graphics state stack (`q`/`Q`), CTM (`cm`), color spaces, paths & clipping,
//! text state & matrix, XObjects (`Do`), and inline images (`BI`/`ID`/`EI`).

const std = @import("std");
const types = @import("types.zig");
const lexer = @import("lexer.zig");

const PdfError = types.PdfError;
const Matrix = types.Matrix;
const Point = types.Point;
const Rect = types.Rect;
const Color = types.Color;

pub const max_gstack: usize = 32;
pub const max_path_ops: usize = 256;
pub const max_operands: usize = 32;

pub const PathOpKind = enum { move_to, line_to, curve_to, close };

pub const PathOp = struct {
    kind: PathOpKind,
    p0: Point = .{},
    p1: Point = .{},
    p2: Point = .{},
};

pub const Path = struct {
    ops: [max_path_ops]PathOp = undefined,
    len: usize = 0,
    cur: Point = .{},
    subpath_start: Point = .{},
    has_current: bool = false,

    pub fn clear(self: *Path) void {
        self.len = 0;
        self.has_current = false;
    }

    pub fn moveTo(self: *Path, x: f32, y: f32) void {
        if (self.len < max_path_ops) {
            self.ops[self.len] = .{ .kind = .move_to, .p0 = .{ .x = x, .y = y } };
            self.len += 1;
        }
        self.cur = .{ .x = x, .y = y };
        self.subpath_start = self.cur;
        self.has_current = true;
    }

    pub fn lineTo(self: *Path, x: f32, y: f32) void {
        if (!self.has_current) {
            self.moveTo(x, y);
            return;
        }
        if (self.len < max_path_ops) {
            self.ops[self.len] = .{ .kind = .line_to, .p0 = .{ .x = x, .y = y } };
            self.len += 1;
        }
        self.cur = .{ .x = x, .y = y };
    }

    pub fn curveTo(self: *Path, x1: f32, y1: f32, x2: f32, y2: f32, x3: f32, y3: f32) void {
        if (!self.has_current) self.moveTo(x1, y1);
        if (self.len < max_path_ops) {
            self.ops[self.len] = .{
                .kind = .curve_to,
                .p0 = .{ .x = x1, .y = y1 },
                .p1 = .{ .x = x2, .y = y2 },
                .p2 = .{ .x = x3, .y = y3 },
            };
            self.len += 1;
        }
        self.cur = .{ .x = x3, .y = y3 };
    }

    pub fn closePath(self: *Path) void {
        if (!self.has_current) return;
        if (self.len < max_path_ops) {
            self.ops[self.len] = .{ .kind = .close };
            self.len += 1;
        }
        self.cur = self.subpath_start;
    }

    pub fn appendRect(self: *Path, x: f32, y: f32, w: f32, h: f32) void {
        self.moveTo(x, y);
        self.lineTo(x + w, y);
        self.lineTo(x + w, y + h);
        self.lineTo(x, y + h);
        self.closePath();
    }

    pub fn bounds(self: *const Path, ctm: Matrix) Rect {
        var r = Rect{};
        var has_pt = false;
        for (self.ops[0..self.len]) |op| {
            switch (op.kind) {
                .move_to, .line_to => {
                    const p = ctm.transformPoint(op.p0);
                    r = expandRect(r, p, &has_pt);
                },
                .curve_to => {
                    r = expandRect(r, ctm.transformPoint(op.p0), &has_pt);
                    r = expandRect(r, ctm.transformPoint(op.p1), &has_pt);
                    r = expandRect(r, ctm.transformPoint(op.p2), &has_pt);
                },
                .close => {},
            }
        }
        return r;
    }
};

fn expandRect(r: Rect, p: Point, has_pt: *bool) Rect {
    if (!has_pt.*) {
        has_pt.* = true;
        return .{ .x0 = p.x, .y0 = p.y, .x1 = p.x, .y1 = p.y };
    }
    return .{
        .x0 = @min(r.x0, p.x),
        .y0 = @min(r.y0, p.y),
        .x1 = @max(r.x1, p.x),
        .y1 = @max(r.y1, p.y),
    };
}

pub const GraphicsState = struct {
    ctm: Matrix = Matrix.identity,
    fill_color: Color = Color.black,
    stroke_color: Color = Color.black,
    line_width: f32 = 1.0,
    line_cap: u8 = 0,
    line_join: u8 = 0,
    miter_limit: f32 = 10.0,
    dash_phase: f32 = 0.0,
    clip_rect: Rect = .{ .x0 = -1e6, .y0 = -1e6, .x1 = 1e6, .y1 = 1e6 },
    font_name: types.FixedBuf(32) = .{},
    font_size: f32 = 12.0,
    char_space: f32 = 0.0,
    word_space: f32 = 0.0,
    horiz_scale: f32 = 100.0,
    leading: f32 = 0.0,
    render_mode: u8 = 0,
    rise: f32 = 0.0,
};

pub const RenderSink = struct {
    ctx: *anyopaque,
    onFillPath: ?*const fn (ctx: *anyopaque, state: *const GraphicsState, path: *const Path, even_odd: bool) void = null,
    onStrokePath: ?*const fn (ctx: *anyopaque, state: *const GraphicsState, path: *const Path) void = null,
    onTextRun: ?*const fn (ctx: *anyopaque, state: *const GraphicsState, tm: Matrix, raw: []const u8) f32 = null,
    onXObject: ?*const fn (ctx: *anyopaque, state: *const GraphicsState, name: []const u8) void = null,
    onInlineImage: ?*const fn (ctx: *anyopaque, state: *const GraphicsState, dict: []const u8, data: []const u8) void = null,
};

pub const Interpreter = struct {
    gstack: [max_gstack]GraphicsState = undefined,
    gtop: usize = 0,
    path: Path = .{},
    pending_clip: bool = false,
    in_text: bool = false,
    text_matrix: Matrix = Matrix.identity,
    text_line_matrix: Matrix = Matrix.identity,
    operands: [max_operands]lexer.Value = undefined,
    op_len: usize = 0,

    pub fn init(initial_ctm: Matrix) Interpreter {
        var interp = Interpreter{};
        interp.gstack[0] = .{ .ctm = initial_ctm };
        return interp;
    }

    pub fn state(self: *Interpreter) *GraphicsState {
        return &self.gstack[self.gtop];
    }

    pub fn execute(self: *Interpreter, stream: []const u8, sink: RenderSink) PdfError!void {
        var lex = lexer.Lexer.init(stream);
        var ops_guard: usize = 0;
        while (ops_guard < 200_000) : (ops_guard += 1) {
            lex.skipWhitespaceAndComments();
            if (lex.pos >= lex.data.len) break;

            const saved = lex.pos;
            const tok = lex.nextToken() catch break;
            switch (tok) {
                .eof => break,
                .keyword => |kw| {
                    if (std.mem.eql(u8, kw, "BI")) {
                        self.handleInlineImage(&lex, sink);
                        self.op_len = 0;
                    } else if (std.mem.eql(u8, kw, "null")) {
                        self.pushOp(.null_val);
                    } else {
                        self.dispatchOperator(kw, sink);
                        self.op_len = 0;
                    }
                },
                else => {
                    lex.pos = saved;
                    const val = lex.parseValue(0) catch {
                        lex.pos = @min(saved + 1, lex.data.len);
                        continue;
                    };
                    self.pushOp(val);
                },
            }
        }
    }

    fn pushOp(self: *Interpreter, v: lexer.Value) void {
        if (self.op_len < max_operands) {
            self.operands[self.op_len] = v;
            self.op_len += 1;
        }
    }

    fn numAt(self: *const Interpreter, idx: usize) f32 {
        if (idx >= self.op_len) return 0;
        return self.operands[idx].asF32() orelse 0;
    }

    fn dispatchOperator(self: *Interpreter, op: []const u8, sink: RenderSink) void {
        const st = self.state();

        // Graphics state stack & CTM
        if (std.mem.eql(u8, op, "q")) {
            if (self.gtop + 1 < max_gstack) {
                self.gstack[self.gtop + 1] = self.gstack[self.gtop];
                self.gtop += 1;
            }
        } else if (std.mem.eql(u8, op, "Q")) {
            if (self.gtop > 0) self.gtop -= 1;
        } else if (std.mem.eql(u8, op, "cm") and self.op_len >= 6) {
            const m = Matrix{
                .a = self.numAt(0),
                .b = self.numAt(1),
                .c = self.numAt(2),
                .d = self.numAt(3),
                .e = self.numAt(4),
                .f = self.numAt(5),
            };
            st.ctm = m.multiply(st.ctm);
        } else if (std.mem.eql(u8, op, "w") and self.op_len >= 1) {
            st.line_width = @max(0.0, self.numAt(0));
        } else if (std.mem.eql(u8, op, "J") and self.op_len >= 1) {
            st.line_cap = @intCast(std.math.clamp(self.operands[0].asInt() orelse 0, 0, 2));
        } else if (std.mem.eql(u8, op, "j") and self.op_len >= 1) {
            st.line_join = @intCast(std.math.clamp(self.operands[0].asInt() orelse 0, 0, 2));
        } else if (std.mem.eql(u8, op, "M") and self.op_len >= 1) {
            st.miter_limit = @max(1.0, self.numAt(0));
        }
        // Color operators
        else if (std.mem.eql(u8, op, "g") and self.op_len >= 1) {
            st.fill_color = Color.fromGray(self.numAt(0));
        } else if (std.mem.eql(u8, op, "G") and self.op_len >= 1) {
            st.stroke_color = Color.fromGray(self.numAt(0));
        } else if (std.mem.eql(u8, op, "rg") and self.op_len >= 3) {
            st.fill_color = Color.fromRgb(self.numAt(0), self.numAt(1), self.numAt(2));
        } else if (std.mem.eql(u8, op, "RG") and self.op_len >= 3) {
            st.stroke_color = Color.fromRgb(self.numAt(0), self.numAt(1), self.numAt(2));
        } else if (std.mem.eql(u8, op, "k") and self.op_len >= 4) {
            st.fill_color = Color.fromCmyk(self.numAt(0), self.numAt(1), self.numAt(2), self.numAt(3));
        } else if (std.mem.eql(u8, op, "K") and self.op_len >= 4) {
            st.stroke_color = Color.fromCmyk(self.numAt(0), self.numAt(1), self.numAt(2), self.numAt(3));
        } else if (std.mem.eql(u8, op, "sc") or std.mem.eql(u8, op, "scn")) {
            st.fill_color = self.colorFromOperands();
        } else if (std.mem.eql(u8, op, "SC") or std.mem.eql(u8, op, "SCN")) {
            st.stroke_color = self.colorFromOperands();
        }
        // Path construction
        else if (std.mem.eql(u8, op, "m") and self.op_len >= 2) {
            self.path.moveTo(self.numAt(0), self.numAt(1));
        } else if (std.mem.eql(u8, op, "l") and self.op_len >= 2) {
            self.path.lineTo(self.numAt(0), self.numAt(1));
        } else if (std.mem.eql(u8, op, "c") and self.op_len >= 6) {
            self.path.curveTo(self.numAt(0), self.numAt(1), self.numAt(2), self.numAt(3), self.numAt(4), self.numAt(5));
        } else if (std.mem.eql(u8, op, "v") and self.op_len >= 4) {
            self.path.curveTo(self.path.cur.x, self.path.cur.y, self.numAt(0), self.numAt(1), self.numAt(2), self.numAt(3));
        } else if (std.mem.eql(u8, op, "y") and self.op_len >= 4) {
            self.path.curveTo(self.numAt(0), self.numAt(1), self.numAt(2), self.numAt(3), self.numAt(2), self.numAt(3));
        } else if (std.mem.eql(u8, op, "h")) {
            self.path.closePath();
        } else if (std.mem.eql(u8, op, "re") and self.op_len >= 4) {
            self.path.appendRect(self.numAt(0), self.numAt(1), self.numAt(2), self.numAt(3));
        }
        // Clipping
        else if (std.mem.eql(u8, op, "W") or std.mem.eql(u8, op, "W*")) {
            self.pending_clip = true;
        }
        // Path painting
        else if (std.mem.eql(u8, op, "S")) {
            if (sink.onStrokePath) |cb| cb(sink.ctx, st, &self.path);
            self.finishPath();
        } else if (std.mem.eql(u8, op, "s")) {
            self.path.closePath();
            if (sink.onStrokePath) |cb| cb(sink.ctx, st, &self.path);
            self.finishPath();
        } else if (std.mem.eql(u8, op, "f") or std.mem.eql(u8, op, "F")) {
            if (sink.onFillPath) |cb| cb(sink.ctx, st, &self.path, false);
            self.finishPath();
        } else if (std.mem.eql(u8, op, "f*")) {
            if (sink.onFillPath) |cb| cb(sink.ctx, st, &self.path, true);
            self.finishPath();
        } else if (std.mem.eql(u8, op, "B") or std.mem.eql(u8, op, "B*")) {
            const eo = std.mem.eql(u8, op, "B*");
            if (sink.onFillPath) |cb| cb(sink.ctx, st, &self.path, eo);
            if (sink.onStrokePath) |cb| cb(sink.ctx, st, &self.path);
            self.finishPath();
        } else if (std.mem.eql(u8, op, "b") or std.mem.eql(u8, op, "b*")) {
            self.path.closePath();
            const eo = std.mem.eql(u8, op, "b*");
            if (sink.onFillPath) |cb| cb(sink.ctx, st, &self.path, eo);
            if (sink.onStrokePath) |cb| cb(sink.ctx, st, &self.path);
            self.finishPath();
        } else if (std.mem.eql(u8, op, "n")) {
            self.finishPath();
        }
        // Text state & objects
        else if (std.mem.eql(u8, op, "BT")) {
            self.in_text = true;
            self.text_matrix = Matrix.identity;
            self.text_line_matrix = Matrix.identity;
        } else if (std.mem.eql(u8, op, "ET")) {
            self.in_text = false;
        } else if (std.mem.eql(u8, op, "Tf") and self.op_len >= 2) {
            if (self.operands[0].asName()) |n| {
                st.font_name.clear();
                st.font_name.appendSlice(n[0..@min(n.len, 32)]) catch {};
            }
            st.font_size = self.numAt(1);
        } else if (std.mem.eql(u8, op, "Tc") and self.op_len >= 1) {
            st.char_space = self.numAt(0);
        } else if (std.mem.eql(u8, op, "Tw") and self.op_len >= 1) {
            st.word_space = self.numAt(0);
        } else if (std.mem.eql(u8, op, "Tz") and self.op_len >= 1) {
            st.horiz_scale = self.numAt(0);
        } else if (std.mem.eql(u8, op, "TL") and self.op_len >= 1) {
            st.leading = self.numAt(0);
        } else if (std.mem.eql(u8, op, "Tr") and self.op_len >= 1) {
            st.render_mode = @intCast(std.math.clamp(self.operands[0].asInt() orelse 0, 0, 7));
        } else if (std.mem.eql(u8, op, "Ts") and self.op_len >= 1) {
            st.rise = self.numAt(0);
        } else if (std.mem.eql(u8, op, "Td") and self.op_len >= 2) {
            const t = Matrix.translate(self.numAt(0), self.numAt(1));
            self.text_line_matrix = t.multiply(self.text_line_matrix);
            self.text_matrix = self.text_line_matrix;
        } else if (std.mem.eql(u8, op, "TD") and self.op_len >= 2) {
            const ty = self.numAt(1);
            st.leading = -ty;
            const t = Matrix.translate(self.numAt(0), ty);
            self.text_line_matrix = t.multiply(self.text_line_matrix);
            self.text_matrix = self.text_line_matrix;
        } else if (std.mem.eql(u8, op, "Tm") and self.op_len >= 6) {
            self.text_matrix = .{
                .a = self.numAt(0),
                .b = self.numAt(1),
                .c = self.numAt(2),
                .d = self.numAt(3),
                .e = self.numAt(4),
                .f = self.numAt(5),
            };
            self.text_line_matrix = self.text_matrix;
        } else if (std.mem.eql(u8, op, "T*")) {
            const t = Matrix.translate(0, -st.leading);
            self.text_line_matrix = t.multiply(self.text_line_matrix);
            self.text_matrix = self.text_line_matrix;
        } else if (std.mem.eql(u8, op, "Tj") and self.op_len >= 1) {
            if (self.operands[0].asString()) |sv| self.emitTextString(sv, sink);
        } else if (std.mem.eql(u8, op, "'") and self.op_len >= 1) {
            const t = Matrix.translate(0, -st.leading);
            self.text_line_matrix = t.multiply(self.text_line_matrix);
            self.text_matrix = self.text_line_matrix;
            if (self.operands[0].asString()) |sv| self.emitTextString(sv, sink);
        } else if (std.mem.eql(u8, op, "\"") and self.op_len >= 3) {
            st.word_space = self.numAt(0);
            st.char_space = self.numAt(1);
            const t = Matrix.translate(0, -st.leading);
            self.text_line_matrix = t.multiply(self.text_line_matrix);
            self.text_matrix = self.text_line_matrix;
            if (self.operands[2].asString()) |sv| self.emitTextString(sv, sink);
        } else if (std.mem.eql(u8, op, "TJ") and self.op_len >= 1) {
            if (self.operands[0].asArray()) |arr| self.emitTextArray(arr, sink);
        } else if (std.mem.eql(u8, op, "Do") and self.op_len >= 1) {
            if (self.operands[0].asName()) |n| {
                if (sink.onXObject) |cb| cb(sink.ctx, st, n);
            }
        }
    }

    fn colorFromOperands(self: *const Interpreter) Color {
        if (self.op_len >= 4) return Color.fromCmyk(self.numAt(0), self.numAt(1), self.numAt(2), self.numAt(3));
        if (self.op_len >= 3) return Color.fromRgb(self.numAt(0), self.numAt(1), self.numAt(2));
        if (self.op_len >= 1) return Color.fromGray(self.numAt(0));
        return Color.black;
    }

    fn finishPath(self: *Interpreter) void {
        if (self.pending_clip) {
            const st = self.state();
            const pb = self.path.bounds(st.ctm);
            st.clip_rect = st.clip_rect.intersect(pb);
            self.pending_clip = false;
        }
        self.path.clear();
    }

    fn emitTextString(self: *Interpreter, sv: lexer.StringVal, sink: RenderSink) void {
        var buf: [512]u8 = undefined;
        const decoded = sv.decode(&buf) catch return;
        const st = self.state();
        if (sink.onTextRun) |cb| {
            const adv = cb(sink.ctx, st, self.text_matrix, decoded);
            self.text_matrix = Matrix.translate(adv, 0).multiply(self.text_matrix);
        }
    }

    fn emitTextArray(self: *Interpreter, arr_bytes: []const u8, sink: RenderSink) void {
        var it = lexer.ArrayIter.init(arr_bytes);
        const st = self.state();
        while (it.next() catch null) |elem| {
            if (elem.asString()) |sv| {
                self.emitTextString(sv, sink);
            } else if (elem.asF32()) |adj| {
                const tx = -(adj / 1000.0) * st.font_size * (st.horiz_scale / 100.0);
                self.text_matrix = Matrix.translate(tx, 0).multiply(self.text_matrix);
            }
        }
    }

    fn handleInlineImage(self: *Interpreter, lex: *lexer.Lexer, sink: RenderSink) void {
        const dict_start = lex.pos;
        const id_pos = std.mem.indexOfPos(u8, lex.data, dict_start, "ID") orelse return;
        const dict_bytes = lex.data[dict_start..id_pos];
        var img_start = id_pos + 2;
        if (img_start < lex.data.len and lexer.isWhitespace(lex.data[img_start])) img_start += 1;
        const ei_pos = std.mem.indexOfPos(u8, lex.data, img_start, "EI") orelse {
            lex.pos = lex.data.len;
            return;
        };
        var img_end = ei_pos;
        if (img_end > img_start and lexer.isWhitespace(lex.data[img_end - 1])) img_end -= 1;
        lex.pos = ei_pos + 2;
        if (sink.onInlineImage) |cb| cb(sink.ctx, self.state(), dict_bytes, lex.data[img_start..img_end]);
    }
};
