//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap PDF 1.7 / 2.0 lexer and structural object parser (RA8FW-1761).
//! Dictionaries and arrays are represented as validated zero-copy byte spans
//! with bounded nesting depth so arbitrarily large structures consume O(1) RAM.

const std = @import("std");
const types = @import("types.zig");
const PdfError = types.PdfError;

pub const max_nesting_depth: u8 = 48;

pub const ObjRef = struct {
    num: u32,
    gen: u16,

    pub fn eql(a: ObjRef, b: ObjRef) bool {
        return a.num == b.num and a.gen == b.gen;
    }
};

pub const StringKind = enum { literal, hex };

pub const StringVal = struct {
    kind: StringKind,
    raw: []const u8,

    pub fn decode(self: StringVal, out: []u8) PdfError![]u8 {
        return switch (self.kind) {
            .literal => decodeLiteralString(self.raw, out),
            .hex => decodeHexString(self.raw, out),
        };
    }
};

pub const StreamVal = struct {
    dict_bytes: []const u8,
    raw_data: []const u8,
};

pub const Value = union(enum) {
    null_val,
    boolean: bool,
    integer: i64,
    real: f64,
    name: []const u8,
    string: StringVal,
    ref: ObjRef,
    array: []const u8,
    dict: []const u8,
    stream: StreamVal,

    pub fn asInt(self: Value) ?i64 {
        return switch (self) {
            .integer => |v| v,
            .real => |v| if (std.math.isFinite(v) and v >= -9e15 and v <= 9e15) @intFromFloat(v) else null,
            else => null,
        };
    }

    pub fn asU32(self: Value) ?u32 {
        const i = self.asInt() orelse return null;
        if (i < 0 or i > std.math.maxInt(u32)) return null;
        return @intCast(i);
    }

    pub fn asFloat(self: Value) ?f64 {
        return switch (self) {
            .integer => |v| @floatFromInt(v),
            .real => |v| v,
            else => null,
        };
    }

    pub fn asF32(self: Value) ?f32 {
        const f = self.asFloat() orelse return null;
        if (!std.math.isFinite(f)) return null;
        return @floatCast(f);
    }

    pub fn asName(self: Value) ?[]const u8 {
        return switch (self) {
            .name => |n| n,
            else => null,
        };
    }

    pub fn asRef(self: Value) ?ObjRef {
        return switch (self) {
            .ref => |r| r,
            else => null,
        };
    }

    pub fn asBool(self: Value) ?bool {
        return switch (self) {
            .boolean => |b| b,
            else => null,
        };
    }

    pub fn asDict(self: Value) ?[]const u8 {
        return switch (self) {
            .dict => |d| d,
            .stream => |s| s.dict_bytes,
            else => null,
        };
    }

    pub fn asArray(self: Value) ?[]const u8 {
        return switch (self) {
            .array => |a| a,
            else => null,
        };
    }

    pub fn asString(self: Value) ?StringVal {
        return switch (self) {
            .string => |s| s,
            else => null,
        };
    }
};

pub const Token = union(enum) {
    boolean: bool,
    integer: i64,
    real: f64,
    name: []const u8,
    literal_string: []const u8,
    hex_string: []const u8,
    array_start,
    array_end,
    dict_start,
    dict_end,
    keyword: []const u8,
    eof,
};

pub const IndirectObject = struct {
    num: u32,
    gen: u16,
    value: Value,
    end_pos: usize,
};

pub fn isWhitespace(c: u8) bool {
    return c == 0x00 or c == 0x09 or c == 0x0A or c == 0x0C or c == 0x0D or c == 0x20;
}

pub fn isDelimiter(c: u8) bool {
    return switch (c) {
        '(', ')', '<', '>', '[', ']', '{', '}', '/', '%' => true,
        else => false,
    };
}

pub fn hexVal(c: u8) ?u4 {
    return switch (c) {
        '0'...'9' => @intCast(c - '0'),
        'a'...'f' => @intCast(c - 'a' + 10),
        'A'...'F' => @intCast(c - 'A' + 10),
        else => null,
    };
}

pub fn decodeName(raw: []const u8, out: []u8) PdfError![]u8 {
    var i: usize = 0;
    var w: usize = 0;
    while (i < raw.len) {
        if (w >= out.len) return PdfError.BufferTooSmall;
        if (raw[i] == '#' and i + 2 < raw.len) {
            if (hexVal(raw[i + 1])) |hi| {
                if (hexVal(raw[i + 2])) |lo| {
                    out[w] = (@as(u8, hi) << 4) | lo;
                    w += 1;
                    i += 3;
                    continue;
                }
            }
        }
        out[w] = raw[i];
        w += 1;
        i += 1;
    }
    return out[0..w];
}

pub fn nameEql(raw: []const u8, expected: []const u8) bool {
    if (std.mem.indexOfScalar(u8, raw, '#') == null) {
        return std.mem.eql(u8, raw, expected);
    }
    var buf: [128]u8 = undefined;
    const decoded = decodeName(raw, &buf) catch return false;
    return std.mem.eql(u8, decoded, expected);
}

pub fn decodeLiteralString(raw: []const u8, out: []u8) PdfError![]u8 {
    var i: usize = 0;
    var w: usize = 0;
    while (i < raw.len) {
        const c = raw[i];
        if (c == '\\') {
            i += 1;
            if (i >= raw.len) break;
            const esc = raw[i];
            switch (esc) {
                'n' => {
                    if (w >= out.len) return PdfError.BufferTooSmall;
                    out[w] = '\n';
                    w += 1;
                    i += 1;
                },
                'r' => {
                    if (w >= out.len) return PdfError.BufferTooSmall;
                    out[w] = '\r';
                    w += 1;
                    i += 1;
                },
                't' => {
                    if (w >= out.len) return PdfError.BufferTooSmall;
                    out[w] = '\t';
                    w += 1;
                    i += 1;
                },
                'b' => {
                    if (w >= out.len) return PdfError.BufferTooSmall;
                    out[w] = 0x08;
                    w += 1;
                    i += 1;
                },
                'f' => {
                    if (w >= out.len) return PdfError.BufferTooSmall;
                    out[w] = 0x0C;
                    w += 1;
                    i += 1;
                },
                '\r' => {
                    i += 1;
                    if (i < raw.len and raw[i] == '\n') i += 1;
                },
                '\n' => {
                    i += 1;
                },
                '0'...'7' => {
                    var val: u16 = esc - '0';
                    i += 1;
                    var digits: u8 = 1;
                    while (digits < 3 and i < raw.len and raw[i] >= '0' and raw[i] <= '7') : (digits += 1) {
                        val = (val << 3) | (raw[i] - '0');
                        i += 1;
                    }
                    if (w >= out.len) return PdfError.BufferTooSmall;
                    out[w] = @truncate(val);
                    w += 1;
                },
                else => {
                    if (w >= out.len) return PdfError.BufferTooSmall;
                    out[w] = esc;
                    w += 1;
                    i += 1;
                },
            }
        } else if (c == '\r') {
            if (w >= out.len) return PdfError.BufferTooSmall;
            out[w] = '\n';
            w += 1;
            i += 1;
            if (i < raw.len and raw[i] == '\n') i += 1;
        } else {
            if (w >= out.len) return PdfError.BufferTooSmall;
            out[w] = c;
            w += 1;
            i += 1;
        }
    }
    return out[0..w];
}

pub fn decodeHexString(raw: []const u8, out: []u8) PdfError![]u8 {
    var w: usize = 0;
    var hi_nibble: ?u4 = null;
    for (raw) |c| {
        if (isWhitespace(c)) continue;
        const nib = hexVal(c) orelse return PdfError.InvalidSyntax;
        if (hi_nibble) |hi| {
            if (w >= out.len) return PdfError.BufferTooSmall;
            out[w] = (@as(u8, hi) << 4) | nib;
            w += 1;
            hi_nibble = null;
        } else {
            hi_nibble = nib;
        }
    }
    if (hi_nibble) |hi| {
        if (w >= out.len) return PdfError.BufferTooSmall;
        out[w] = @as(u8, hi) << 4;
        w += 1;
    }
    return out[0..w];
}

pub const Lexer = struct {
    data: []const u8,
    pos: usize = 0,

    pub fn init(data: []const u8) Lexer {
        return .{ .data = data, .pos = 0 };
    }

    pub fn initAt(data: []const u8, pos: usize) Lexer {
        return .{ .data = data, .pos = @min(pos, data.len) };
    }

    pub fn skipWhitespaceAndComments(self: *Lexer) void {
        while (self.pos < self.data.len) {
            const c = self.data[self.pos];
            if (isWhitespace(c)) {
                self.pos += 1;
            } else if (c == '%') {
                self.pos += 1;
                while (self.pos < self.data.len and self.data[self.pos] != '\n' and self.data[self.pos] != '\r') {
                    self.pos += 1;
                }
            } else {
                break;
            }
        }
    }

    pub fn nextToken(self: *Lexer) PdfError!Token {
        self.skipWhitespaceAndComments();
        if (self.pos >= self.data.len) return .eof;

        const c = self.data[self.pos];
        switch (c) {
            '[' => {
                self.pos += 1;
                return .array_start;
            },
            ']' => {
                self.pos += 1;
                return .array_end;
            },
            '<' => {
                if (self.pos + 1 < self.data.len and self.data[self.pos + 1] == '<') {
                    self.pos += 2;
                    return .dict_start;
                }
                return self.scanHexString();
            },
            '>' => {
                if (self.pos + 1 < self.data.len and self.data[self.pos + 1] == '>') {
                    self.pos += 2;
                    return .dict_end;
                }
                self.pos += 1;
                return PdfError.InvalidSyntax;
            },
            '(' => return self.scanLiteralString(),
            '/' => return self.scanName(),
            ')', '{', '}' => {
                self.pos += 1;
                return PdfError.InvalidSyntax;
            },
            else => return self.scanAtom(),
        }
    }

    fn scanName(self: *Lexer) Token {
        self.pos += 1; // skip '/'
        const start = self.pos;
        while (self.pos < self.data.len) {
            const ch = self.data[self.pos];
            if (isWhitespace(ch) or isDelimiter(ch)) break;
            self.pos += 1;
        }
        return .{ .name = self.data[start..self.pos] };
    }

    fn scanLiteralString(self: *Lexer) PdfError!Token {
        self.pos += 1; // skip '('
        const start = self.pos;
        var depth: u32 = 1;
        while (self.pos < self.data.len) {
            const ch = self.data[self.pos];
            if (ch == '\\') {
                self.pos = @min(self.pos + 2, self.data.len);
                continue;
            }
            if (ch == '(') {
                depth += 1;
                if (depth > 1024) return PdfError.DepthExceeded;
            } else if (ch == ')') {
                depth -= 1;
                if (depth == 0) {
                    const raw = self.data[start..self.pos];
                    self.pos += 1;
                    return .{ .literal_string = raw };
                }
            }
            self.pos += 1;
        }
        return PdfError.UnexpectedEof;
    }

    fn scanHexString(self: *Lexer) PdfError!Token {
        self.pos += 1; // skip '<'
        const start = self.pos;
        while (self.pos < self.data.len) {
            if (self.data[self.pos] == '>') {
                const raw = self.data[start..self.pos];
                self.pos += 1;
                return .{ .hex_string = raw };
            }
            self.pos += 1;
        }
        return PdfError.UnexpectedEof;
    }

    fn scanAtom(self: *Lexer) Token {
        const start = self.pos;
        while (self.pos < self.data.len) {
            const ch = self.data[self.pos];
            if (isWhitespace(ch) or isDelimiter(ch)) break;
            self.pos += 1;
        }
        const word = self.data[start..self.pos];
        if (std.mem.eql(u8, word, "true")) return .{ .boolean = true };
        if (std.mem.eql(u8, word, "false")) return .{ .boolean = false };
        if (parseNumber(word)) |num_tok| return num_tok;
        return .{ .keyword = word };
    }

    pub fn parseValue(self: *Lexer, depth: u8) PdfError!Value {
        if (depth >= max_nesting_depth) return PdfError.DepthExceeded;
        const tok = try self.nextToken();
        return switch (tok) {
            .boolean => |b| .{ .boolean = b },
            .real => |r| .{ .real = r },
            .name => |n| .{ .name = n },
            .literal_string => |s| .{ .string = .{ .kind = .literal, .raw = s } },
            .hex_string => |s| .{ .string = .{ .kind = .hex, .raw = s } },
            .integer => |n| blk: {
                // Look ahead for indirect reference: `<num> <gen> R`
                if (n >= 0 and n <= std.math.maxInt(u32)) {
                    const saved = self.pos;
                    const t2 = self.nextToken() catch {
                        self.pos = saved;
                        break :blk .{ .integer = n };
                    };
                    if (t2 == .integer and t2.integer >= 0 and t2.integer <= std.math.maxInt(u16)) {
                        const t3 = self.nextToken() catch {
                            self.pos = saved;
                            break :blk .{ .integer = n };
                        };
                        if (t3 == .keyword and std.mem.eql(u8, t3.keyword, "R")) {
                            break :blk .{ .ref = .{
                                .num = @intCast(n),
                                .gen = @intCast(t2.integer),
                            } };
                        }
                    }
                    self.pos = saved;
                }
                break :blk .{ .integer = n };
            },
            .array_start => .{ .array = try self.captureContainer(.array_end, depth + 1) },
            .dict_start => .{ .dict = try self.captureContainer(.dict_end, depth + 1) },
            .keyword => |kw| if (std.mem.eql(u8, kw, "null"))
                .null_val
            else
                PdfError.InvalidSyntax,
            .array_end, .dict_end, .eof => PdfError.InvalidSyntax,
        };
    }

    fn captureContainer(self: *Lexer, close_tag: std.meta.Tag(Token), depth: u8) PdfError![]const u8 {
        if (depth >= max_nesting_depth) return PdfError.DepthExceeded;
        const start = self.pos;
        var nested: u8 = 0;
        var stack: [max_nesting_depth]std.meta.Tag(Token) = undefined;
        stack[0] = close_tag;
        while (true) {
            const before = self.pos;
            const tok = try self.nextToken();
            switch (tok) {
                .array_start => {
                    nested += 1;
                    if (depth + nested >= max_nesting_depth) return PdfError.DepthExceeded;
                    stack[nested] = .array_end;
                },
                .dict_start => {
                    nested += 1;
                    if (depth + nested >= max_nesting_depth) return PdfError.DepthExceeded;
                    stack[nested] = .dict_end;
                },
                .array_end => {
                    if (stack[nested] != .array_end) return PdfError.InvalidSyntax;
                    if (nested == 0) return self.data[start..before];
                    nested -= 1;
                },
                .dict_end => {
                    if (stack[nested] != .dict_end) return PdfError.InvalidSyntax;
                    if (nested == 0) return self.data[start..before];
                    nested -= 1;
                },
                .eof => return PdfError.UnexpectedEof,
                else => {},
            }
        }
    }
};

fn parseNumber(word: []const u8) ?Token {
    if (word.len == 0) return null;
    var i: usize = 0;
    if (word[i] == '+' or word[i] == '-') i += 1;
    if (i >= word.len) return null;
    var has_digit = false;
    var has_dot = false;
    while (i < word.len) : (i += 1) {
        const c = word[i];
        if (c >= '0' and c <= '9') {
            has_digit = true;
        } else if (c == '.' and !has_dot) {
            has_dot = true;
        } else {
            return null;
        }
    }
    if (!has_digit) return null;
    if (!has_dot) {
        if (std.fmt.parseInt(i64, word, 10)) |v| return .{ .integer = v } else |_| {}
    }
    const f = std.fmt.parseFloat(f64, word) catch return null;
    if (!std.math.isFinite(f)) return null;
    return .{ .real = f };
}

pub const DictEntry = struct {
    key: []const u8,
    value: Value,
};

pub const DictIter = struct {
    lex: Lexer,

    pub fn init(dict_bytes: []const u8) DictIter {
        return .{ .lex = Lexer.init(dict_bytes) };
    }

    pub fn next(self: *DictIter) PdfError!?DictEntry {
        self.lex.skipWhitespaceAndComments();
        if (self.lex.pos >= self.lex.data.len) return null;
        const k_tok = try self.lex.nextToken();
        const key = switch (k_tok) {
            .name => |n| n,
            .eof => return null,
            else => return PdfError.InvalidSyntax,
        };
        const val = try self.lex.parseValue(1);
        return .{ .key = key, .value = val };
    }
};

pub fn dictLookup(dict_bytes: []const u8, key: []const u8) PdfError!?Value {
    var it = DictIter.init(dict_bytes);
    while (try it.next()) |entry| {
        if (nameEql(entry.key, key)) return entry.value;
    }
    return null;
}

pub const ArrayIter = struct {
    lex: Lexer,

    pub fn init(array_bytes: []const u8) ArrayIter {
        return .{ .lex = Lexer.init(array_bytes) };
    }

    pub fn next(self: *ArrayIter) PdfError!?Value {
        self.lex.skipWhitespaceAndComments();
        if (self.lex.pos >= self.lex.data.len) return null;
        return try self.lex.parseValue(1);
    }
};

pub fn parseIndirectObject(data: []const u8, offset: usize) PdfError!IndirectObject {
    if (offset >= data.len) return PdfError.OutOfBounds;
    var lex = Lexer.initAt(data, offset);
    const t_num = try lex.nextToken();
    const num: u32 = switch (t_num) {
        .integer => |n| if (n >= 0 and n <= std.math.maxInt(u32)) @intCast(n) else return PdfError.InvalidSyntax,
        else => return PdfError.InvalidSyntax,
    };
    const t_gen = try lex.nextToken();
    const gen: u16 = switch (t_gen) {
        .integer => |g| if (g >= 0 and g <= std.math.maxInt(u16)) @intCast(g) else return PdfError.InvalidSyntax,
        else => return PdfError.InvalidSyntax,
    };
    const t_obj = try lex.nextToken();
    if (t_obj != .keyword or !std.mem.eql(u8, t_obj.keyword, "obj")) {
        return PdfError.InvalidSyntax;
    }

    const val = try lex.parseValue(0);
    const after_val = lex.pos;
    const next_tok = lex.nextToken() catch Token.eof;
    if (next_tok == .keyword and std.mem.eql(u8, next_tok.keyword, "stream")) {
        const dict_bytes = switch (val) {
            .dict => |d| d,
            else => return PdfError.InvalidSyntax,
        };
        var s_pos = lex.pos;
        if (s_pos < data.len and data[s_pos] == '\r') s_pos += 1;
        if (s_pos < data.len and data[s_pos] == '\n') s_pos += 1;
        const stream_slice = try extractStreamSlice(data, s_pos, dict_bytes);
        return .{
            .num = num,
            .gen = gen,
            .value = .{ .stream = .{ .dict_bytes = dict_bytes, .raw_data = stream_slice.data } },
            .end_pos = stream_slice.end_pos,
        };
    }
    return .{
        .num = num,
        .gen = gen,
        .value = val,
        .end_pos = if (next_tok == .keyword and std.mem.eql(u8, next_tok.keyword, "endobj")) lex.pos else after_val,
    };
}

const StreamSlice = struct { data: []const u8, end_pos: usize };

fn extractStreamSlice(data: []const u8, start: usize, dict_bytes: []const u8) PdfError!StreamSlice {
    if (start > data.len) return PdfError.UnexpectedEof;
    if (try dictLookup(dict_bytes, "Length")) |len_val| {
        if (len_val.asU32()) |decl_len| {
            if (std.math.add(usize, start, decl_len)) |end| {
                if (end <= data.len) {
                    var check = end;
                    if (check < data.len and data[check] == '\r') check += 1;
                    if (check < data.len and data[check] == '\n') check += 1;
                    if (std.mem.startsWith(u8, data[check..], "endstream")) {
                        return .{ .data = data[start..end], .end_pos = check + 9 };
                    }
                }
            } else |_| {}
        }
    }
    const found = std.mem.indexOfPos(u8, data, start, "endstream") orelse return PdfError.UnexpectedEof;
    var end = found;
    if (end > start and data[end - 1] == '\n') end -= 1;
    if (end > start and data[end - 1] == '\r') end -= 1;
    return .{ .data = data[start..end], .end_pos = found + 9 };
}

test "pdf lexer decodes names, literal/hex strings, and dict lookups" {
    const testing = std.testing;
    try testing.expect(isWhitespace(' ') and isWhitespace('\n') and !isWhitespace('A'));
    try testing.expect(isDelimiter('(') and isDelimiter('/') and !isDelimiter('x'));
    try testing.expectEqual(@as(?u4, 0xA), hexVal('a'));
    try testing.expectEqual(@as(?u4, 0xF), hexVal('F'));
    try testing.expectEqual(@as(?u4, null), hexVal('z'));

    var out: [32]u8 = undefined;
    try testing.expectEqualStrings("A#B", try decodeName("A#23B", &out));
    try testing.expect(nameEql("Type", "Type"));
    try testing.expectEqualStrings("Hi\n", try decodeLiteralString("Hi\\n", &out));
    try testing.expectEqualStrings("AB", try decodeHexString("4142", &out));

    const v = (try dictLookup("/Count 3 /Name /Page", "Count")).?;
    try testing.expectEqual(@as(?i64, 3), v.asInt());
}
