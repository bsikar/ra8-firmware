//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded Alphabet Soup word-search puzzle solver in pure Zig.

const std = @import("std");
const c = @import("soup_api.zig");

pub const k_soup_max_grid_rows: u32 = 128;
pub const k_soup_max_grid_cols: u32 = 128;
pub const k_soup_max_word_chars: u32 = 128;
pub const k_soup_max_file_capacity: u32 = 65536;
pub const k_soup_max_parse_steps: u32 = 65536;
pub const k_soup_max_line_steps: u32 = 1024;
pub const k_soup_max_dim_digits: u32 = 8;
pub const k_soup_direction_count: u32 = 8;

pub const soup_grid_t = extern struct {
    row_count: u32 = 0,
    col_count: u32 = 0,
    cells: [k_soup_max_grid_rows][k_soup_max_grid_cols]u8 = @splat(@splat(0)),
};

pub const soup_context_t = extern struct {
    grid: soup_grid_t = .{},
    word_buffer: [k_soup_max_word_chars]u8 = @splat(0),
    search_key_buffer: [k_soup_max_word_chars]u8 = @splat(0),
};

const SoupDir = struct {
    delta_row: i32,
    delta_col: i32,
};

const search_directions = [8]SoupDir{
    .{ .delta_row = 0, .delta_col = 1 },
    .{ .delta_row = 1, .delta_col = 1 },
    .{ .delta_row = 1, .delta_col = 0 },
    .{ .delta_row = 1, .delta_col = -1 },
    .{ .delta_row = 0, .delta_col = -1 },
    .{ .delta_row = -1, .delta_col = -1 },
    .{ .delta_row = -1, .delta_col = 0 },
    .{ .delta_row = -1, .delta_col = 1 },
};

const decimal_base: u32 = 10;
const decimal_overflow_cap: u32 = 429496729;

pub export fn soup_init(ctx: ?*soup_context_t) callconv(.c) c.ra8_err_t {
    const out = ctx orelse return c.k_ra8_err_null_ptr;
    out.* = std.mem.zeroes(soup_context_t);
    return c.k_ra8_ok;
}

fn matchRay(grid: *const soup_grid_t, key: [*:0]const u8, span: i32, r: i32, c_idx: i32, dir: SoupDir) bool {
    const end_row = r + dir.delta_row * span;
    const end_col = c_idx + dir.delta_col * span;
    const rows: i32 = @intCast(grid.row_count);
    const cols: i32 = @intCast(grid.col_count);
    if (end_row < 0 or end_row >= rows or end_col < 0 or end_col >= cols) return false;
    var step: i32 = 1;
    while (step <= span) : (step += 1) {
        const rr: usize = @intCast(r + dir.delta_row * step);
        const cc: usize = @intCast(c_idx + dir.delta_col * step);
        if (grid.cells[rr][cc] != key[@intCast(step)]) return false;
    }
    return true;
}

fn checkCell(
    grid: *const soup_grid_t,
    key: [*:0]const u8,
    span: i32,
    r: i32,
    col: i32,
    out_end_row: *u32,
    out_end_col: *u32,
) bool {
    for (search_directions) |dir| {
        if (matchRay(grid, key, span, r, col, dir)) {
            out_end_row.* = @intCast(r + dir.delta_row * span);
            out_end_col.* = @intCast(col + dir.delta_col * span);
            return true;
        }
    }
    return false;
}

pub export fn soup_find_word(
    grid_opt: ?*const soup_grid_t,
    key_opt: ?[*:0]const u8,
    key_len: u32,
    out_start_row: ?*u32,
    out_start_col: ?*u32,
    out_end_row: ?*u32,
    out_end_col: ?*u32,
) callconv(.c) bool {
    const grid = grid_opt orelse return false;
    const key = key_opt orelse return false;
    const sr = out_start_row orelse return false;
    const sc = out_start_col orelse return false;
    const er = out_end_row orelse return false;
    const ec = out_end_col orelse return false;
    if (key_len == 0 or key_len > k_soup_max_word_chars or
        grid.row_count == 0 or grid.row_count > k_soup_max_grid_rows or
        grid.col_count == 0 or grid.col_count > k_soup_max_grid_cols)
    {
        return false;
    }
    const rows: i32 = @intCast(grid.row_count);
    const cols: i32 = @intCast(grid.col_count);
    const span: i32 = @intCast(key_len - 1);
    const lead = key[0];

    var r: i32 = 0;
    while (r < rows) : (r += 1) {
        var col: i32 = 0;
        while (col < cols) : (col += 1) {
            if (grid.cells[@intCast(r)][@intCast(col)] != lead) continue;
            if (checkCell(grid, key, span, r, col, er, ec)) {
                sr.* = @intCast(r);
                sc.* = @intCast(col);
                return true;
            }
        }
    }
    return false;
}

fn parseU32(text: []const u8, pos: *usize) union(enum) { ok: u32, err: c.ra8_err_t } {
    var val: u32 = 0;
    var found = false;
    var i: u32 = 0;
    while (i < k_soup_max_dim_digits) : (i += 1) {
        if (pos.* >= text.len) break;
        const ch = text[pos.*];
        if (ch < '0' or ch > '9') break;
        const digit: u32 = ch - '0';
        if (val > decimal_overflow_cap) return .{ .err = c.k_ra8_err_range_check_failed };
        val = val * decimal_base + digit;
        found = true;
        pos.* += 1;
    }
    if (!found) return .{ .err = c.k_ra8_err_invalid_arg };
    return .{ .ok = val };
}

fn skipEol(text: []const u8, pos: *usize) void {
    var step: u32 = 0;
    while (step < k_soup_max_line_steps and pos.* < text.len) : (step += 1) {
        if (text[pos.*] != '\r' and text[pos.*] != '\n') break;
        pos.* += 1;
    }
}

fn parseDimensions(text: []const u8, pos: *usize, out_rows: *u32, out_cols: *u32) c.ra8_err_t {
    const rows = switch (parseU32(text, pos)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    if (pos.* >= text.len or (text[pos.*] != 'x' and text[pos.*] != 'X')) {
        return c.k_ra8_err_invalid_arg;
    }
    pos.* += 1;
    const cols = switch (parseU32(text, pos)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    skipEol(text, pos);
    if (rows == 0 or rows > k_soup_max_grid_rows or cols == 0 or cols > k_soup_max_grid_cols) {
        return c.k_ra8_err_range_check_failed;
    }
    out_rows.* = rows;
    out_cols.* = cols;
    return c.k_ra8_ok;
}

fn parseSingleRow(text: []const u8, pos: *usize, row_cells: *[k_soup_max_grid_cols]u8, expected_cols: u32) c.ra8_err_t {
    var col: u32 = 0;
    var step: u32 = 0;
    while (step < k_soup_max_line_steps and pos.* < text.len) : (step += 1) {
        const ch = text[pos.*];
        if (ch == 0 or ch == '\n' or ch == '\r') break;
        if (ch != ' ' and ch != '\t') {
            if (col >= expected_cols) return c.k_ra8_err_invalid_size;
            row_cells[col] = ch;
            col += 1;
        }
        pos.* += 1;
    }
    if (col != expected_cols) return c.k_ra8_err_invalid_size;
    skipEol(text, pos);
    return c.k_ra8_ok;
}

fn emitMatch(out_stream: *c.ra8_io_stream_t, word: [*:0]const u8, sr: u32, sc: u32, er: u32, ec: u32) void {
    _ = c.ra8_io_stream_puts(out_stream, word);
    _ = c.ra8_io_stream_putc(out_stream, ' ');
    _ = c.ra8_io_stream_put_u32(out_stream, sr);
    _ = c.ra8_io_stream_putc(out_stream, ':');
    _ = c.ra8_io_stream_put_u32(out_stream, sc);
    _ = c.ra8_io_stream_putc(out_stream, ' ');
    _ = c.ra8_io_stream_put_u32(out_stream, er);
    _ = c.ra8_io_stream_putc(out_stream, ':');
    _ = c.ra8_io_stream_put_u32(out_stream, ec);
    _ = c.ra8_io_stream_putc(out_stream, '\n');
}

fn parseWordEntry(text: []const u8, pos: *usize, word: []u8, search_key: []u8) u32 {
    var word_len: u32 = 0;
    var search_len: u32 = 0;
    var step: u32 = 0;
    while (step < k_soup_max_line_steps and pos.* < text.len) : (step += 1) {
        const ch = text[pos.*];
        if (ch == 0 or ch == '\r' or ch == '\n') break;
        if (word_len + 1 < word.len) {
            word[word_len] = ch;
            word_len += 1;
        }
        if (ch != ' ' and ch != '\t') {
            if (search_len + 1 < search_key.len) {
                search_key[search_len] = ch;
                search_len += 1;
            }
        }
        pos.* += 1;
    }
    skipEol(text, pos);
    return search_len;
}

pub export fn soup_solve(
    ctx_opt: ?*soup_context_t,
    text_opt: ?[*]const u8,
    text_len: u32,
    stream_opt: ?*c.ra8_io_stream_t,
) callconv(.c) c.ra8_err_t {
    const ctx = ctx_opt orelse return c.k_ra8_err_null_ptr;
    const text_ptr = text_opt orelse return c.k_ra8_err_null_ptr;
    const out_stream = stream_opt orelse return c.k_ra8_err_null_ptr;
    if (text_len == 0 or text_len > k_soup_max_file_capacity) return c.k_ra8_err_invalid_size;

    const init_rc = soup_init(ctx);
    if (init_rc != c.k_ra8_ok) return init_rc;

    const text = text_ptr[0..text_len];
    var pos: usize = 0;
    const dim_rc = parseDimensions(text, &pos, &ctx.grid.row_count, &ctx.grid.col_count);
    if (dim_rc != c.k_ra8_ok) return dim_rc;

    var r: u32 = 0;
    while (r < ctx.grid.row_count) : (r += 1) {
        const row_rc = parseSingleRow(text, &pos, &ctx.grid.cells[r], ctx.grid.col_count);
        if (row_rc != c.k_ra8_ok) return row_rc;
    }

    var step: u32 = 0;
    while (step < k_soup_max_parse_steps and pos < text.len) : (step += 1) {
        if (text[pos] == 0) break;
        @memset(&ctx.word_buffer, 0);
        @memset(&ctx.search_key_buffer, 0);
        const slen = parseWordEntry(text, &pos, &ctx.word_buffer, &ctx.search_key_buffer);
        if (slen == 0) continue;

        var sr: u32 = 0;
        var sc: u32 = 0;
        var er: u32 = 0;
        var ec: u32 = 0;
        if (soup_find_word(&ctx.grid, @ptrCast(&ctx.search_key_buffer), slen, &sr, &sc, &er, &ec)) {
            emitMatch(out_stream, @ptrCast(&ctx.word_buffer), sr, sc, er, ec);
        }
    }

    return c.ra8_io_stream_flush(out_stream);
}
