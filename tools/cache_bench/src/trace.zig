//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic synthetic cursors and bounded captured-trace parsing.

const std = @import("std");
const internal = @import("internal_types.zig");

const k_cb_obj_book: u32 = 1;
const k_cb_obj_comic: u32 = 2;
const k_cb_footprint: u32 = 8192;
const k_cb_accesses: u32 = 120000;
const k_cb_hot_pages: u32 = 96;
const k_cb_reread_pct: u32 = 82;
const k_cb_jump_pct: u32 = 4;
const k_cb_tile_span: u32 = 6144;
const k_cb_sr_hot: u32 = 192;
const k_cb_sr_hot_pass: u32 = 3;
const k_cb_sr_scan: u32 = 1500;
const k_cb_pct_full: u32 = 100;
const k_cb_mixed_phase: u32 = 2048;
const k_cb_huge_footprint: u32 = 1835008;
const k_cb_huge_hot: u32 = 256;
const k_cb_huge_hot_pass: u32 = 3;
const k_cb_huge_scan: u32 = 4000;

const k_rng_shift_a: u6 = 13;
const k_rng_shift_b: u6 = 7;
const k_rng_shift_c: u6 = 17;
const k_cb_base_dec: u8 = 10;
const k_cb_key_high_shift: u5 = 24;

const k_rng_seed_random: u64 = 0x9E3779B97F4A7C15;
const k_rng_seed_reread: u64 = 0xD1B54A32D192ED03;
const k_rng_seed_toc: u64 = 0x2545F4914F6CDD1D;
const k_rng_seed_mixed_a: u64 = 0x9E3779B97F4A7C15;
const k_rng_seed_mixed_b: u64 = 0xABCDEF1234567890;
const k_cb_hash_offset: u64 = 0xCBF29CE484222325;
const k_cb_hash_prime: u64 = 0x100000001B3;

fn internalRng(state: *u64) u64 {
    var value = state.*;
    value ^= value << k_rng_shift_a;
    value ^= value >> k_rng_shift_b;
    value ^= value << k_rng_shift_c;
    state.* = value;
    return value;
}

fn internalRandBelow(state: *u64, span: u32) u32 {
    return if (span == 0) 0 else @intCast(internalRng(state) % @as(u64, span));
}

fn internalTraceHash(hash_in: u64, key: internal.cb_key_t) u64 {
    const bytes = [_]u8{
        @truncate(key.object_id),
        @truncate(key.object_id >> 8),
        @truncate(key.object_id >> 16),
        @truncate(key.object_id >> k_cb_key_high_shift),
        @truncate(key.page),
        @truncate(key.page >> 8),
        @truncate(key.page >> 16),
        @truncate(key.page >> k_cb_key_high_shift),
    };
    var hash = hash_in;
    for (bytes) |byte| {
        hash ^= byte;
        hash *%= k_cb_hash_prime;
    }
    return hash;
}

pub fn cb_traces_synthetic(out: [*]internal.cb_trace_t) void {
    const names = [internal.k_cb_synthetic_trace_count][*:0]const u8{
        "seq-pageturn",
        "random",
        "reread-locality",
        "linear+jumps",
        "cbz-scroll",
        "hotset+scan",
        "hugebook-7GiB",
        "mixed-session",
    };
    const footprints = [internal.k_cb_synthetic_trace_count]u32{
        k_cb_footprint,
        k_cb_footprint,
        k_cb_footprint,
        k_cb_footprint,
        k_cb_tile_span,
        k_cb_footprint,
        k_cb_huge_footprint,
        k_cb_footprint,
    };
    for (0..internal.k_cb_synthetic_trace_count) |i| {
        out[i] = std.mem.zeroes(internal.cb_trace_t);
        out[i].name = names[i];
        out[i].n = k_cb_accesses;
        out[i].footprint = footprints[i];
        out[i].kind = @intCast(i);
    }
}

fn internalTraceReadByte(cursor: *internal.cb_trace_cursor_t, out: *u8, eof: *bool) internal.cb_io_status_t {
    if (cursor.read_at == cursor.read_count) {
        const trace = cursor.trace orelse return internal.k_cb_io_fault;
        if (cursor.source_offset >= trace.source.size) {
            eof.* = true;
            return internal.k_cb_io_ok;
        }
        var count: usize = 0;
        const remaining = trace.source.size - cursor.source_offset;
        const request: usize = if (remaining < cursor.read_buffer.len)
            @intCast(remaining)
        else
            cursor.read_buffer.len;
        const read_fn = trace.source.read orelse return internal.k_cb_io_fault;
        const status = read_fn(
            trace.source.ctx,
            cursor.source_offset,
            &cursor.read_buffer,
            request,
            &count,
        );
        if (status != internal.k_cb_io_ok or count == 0 or count > request) {
            return if (status == internal.k_cb_io_ok) internal.k_cb_io_fault else status;
        }
        cursor.source_offset += count;
        cursor.read_at = 0;
        cursor.read_count = count;
    }
    out.* = cursor.read_buffer[cursor.read_at];
    cursor.read_at += 1;
    eof.* = false;
    return internal.k_cb_io_ok;
}

fn internalParseTraceLine(line: [*:0]const u8, object_id: *u32, page: *u32) bool {
    const slice = std.mem.span(line);
    var it = std.mem.tokenizeAny(u8, slice, " \t\r\n\x0b\x0c");
    const first_tok = it.next() orelse return false;
    const second_tok = it.next() orelse return false;
    const obj_str = if (std.mem.startsWith(u8, first_tok, "+")) first_tok[1..] else first_tok;
    const page_str = if (std.mem.startsWith(u8, second_tok, "+")) second_tok[1..] else second_tok;
    const object = std.fmt.parseUnsigned(u32, obj_str, k_cb_base_dec) catch return false;
    const page_value = std.fmt.parseUnsigned(u32, page_str, k_cb_base_dec) catch return false;
    object_id.* = object;
    page.* = page_value;
    return true;
}

fn internalTraceCapturedNext(
    cursor: *internal.cb_trace_cursor_t,
    key: *internal.cb_key_t,
    done: *bool,
) internal.cb_io_status_t {
    var length: usize = 0;
    var eof = false;
    while ((length + 1) < cursor.line.len) {
        var value: u8 = 0;
        const status = internalTraceReadByte(cursor, &value, &eof);
        if (status != internal.k_cb_io_ok) {
            return status;
        }
        if (eof) {
            break;
        }
        cursor.line[length] = value;
        length += 1;
        if (value == '\n') {
            break;
        }
    }
    if (length == 0 and eof) {
        done.* = true;
        return internal.k_cb_io_ok;
    }
    cursor.line[length] = 0;
    if (!internalParseTraceLine(@ptrCast(&cursor.line), &key.object_id, &key.page)) {
        done.* = true;
        return internal.k_cb_io_ok;
    }
    done.* = false;
    return internal.k_cb_io_ok;
}

fn internalTraceScanKey(index: u64, huge: bool) internal.cb_key_t {
    const hot: u32 = if (huge) k_cb_huge_hot else k_cb_sr_hot;
    const passes: u32 = if (huge) k_cb_huge_hot_pass else k_cb_sr_hot_pass;
    const scan: u32 = if (huge) k_cb_huge_scan else k_cb_sr_scan;
    const footprint: u32 = if (huge) k_cb_huge_footprint else k_cb_footprint;
    const hot_span: u64 = @as(u64, hot) * @as(u64, passes);
    const cycle: u64 = hot_span + @as(u64, scan);
    const round: u64 = index / cycle;
    const pos: u64 = index % cycle;
    const page: u32 = if (pos < hot_span)
        @intCast(pos % hot)
    else
        hot + @as(
            u32,
            @intCast((@as(u64, hot) + (round * scan) + (pos - hot_span)) % @as(u64, footprint - hot)),
        );
    return .{ .object_id = k_cb_obj_book, .page = page };
}

fn internalTraceSyntheticNext(cursor: *internal.cb_trace_cursor_t) internal.cb_key_t {
    const index = cursor.index;
    const trace = cursor.trace orelse return .{ .object_id = 0, .page = 0 };
    switch (trace.kind) {
        internal.k_cb_trace_seq => {
            return .{
                .object_id = k_cb_obj_book,
                .page = @intCast(index % @as(u64, k_cb_footprint)),
            };
        },
        internal.k_cb_trace_random => {
            return .{
                .object_id = k_cb_obj_book,
                .page = internalRandBelow(&cursor.rng, k_cb_footprint),
            };
        },
        internal.k_cb_trace_reread => {
            var page: u32 = 0;
            if (internalRandBelow(&cursor.rng, k_cb_pct_full) < k_cb_reread_pct) {
                page = cursor.hot + internalRandBelow(&cursor.rng, k_cb_hot_pages);
            } else {
                page = internalRandBelow(&cursor.rng, k_cb_footprint);
                cursor.hot = if (page < k_cb_hot_pages) 0 else page - k_cb_hot_pages;
            }
            return .{ .object_id = k_cb_obj_book, .page = page % k_cb_footprint };
        },
        internal.k_cb_trace_jumps => {
            cursor.page = if (internalRandBelow(&cursor.rng, k_cb_pct_full) < k_cb_jump_pct)
                internalRandBelow(&cursor.rng, k_cb_footprint)
            else
                (cursor.page + 1) % k_cb_footprint;
            return .{ .object_id = k_cb_obj_book, .page = cursor.page };
        },
        internal.k_cb_trace_scroll => {
            return .{
                .object_id = k_cb_obj_comic,
                .page = @intCast(index % @as(u64, k_cb_tile_span)),
            };
        },
        internal.k_cb_trace_scan => return internalTraceScanKey(index, false),
        internal.k_cb_trace_huge => return internalTraceScanKey(index, true),
        internal.k_cb_trace_mixed => {
            const phase: u32 = @intCast((index / k_cb_mixed_phase) % 4);
            if (phase == 0) {
                cursor.page = (cursor.page + 1) % k_cb_footprint;
            } else if (phase == 1) {
                cursor.page = cursor.hot + internalRandBelow(&cursor.rng, k_cb_hot_pages);
            } else if (phase == 2) {
                cursor.page = internalRandBelow(&cursor.rng, k_cb_footprint);
                cursor.hot = if (cursor.page < k_cb_hot_pages) 0 else cursor.page - k_cb_hot_pages;
            } else {
                return .{ .object_id = k_cb_obj_comic, .page = cursor.page % k_cb_tile_span };
            }
            return .{ .object_id = k_cb_obj_book, .page = cursor.page % k_cb_footprint };
        },
        else => return .{ .object_id = 0, .page = 0 },
    }
}

pub fn cb_trace_cursor_open(
    trace: ?*const internal.cb_trace_t,
    cursor: ?*internal.cb_trace_cursor_t,
) internal.cb_io_status_t {
    const tr = trace orelse return internal.k_cb_io_fault;
    const cur = cursor orelse return internal.k_cb_io_fault;
    cur.* = std.mem.zeroes(internal.cb_trace_cursor_t);
    cur.trace = tr;
    cur.fingerprint = k_cb_hash_offset;
    switch (tr.kind) {
        internal.k_cb_trace_random => cur.rng = k_rng_seed_random,
        internal.k_cb_trace_reread => cur.rng = k_rng_seed_reread,
        internal.k_cb_trace_jumps => cur.rng = k_rng_seed_toc,
        internal.k_cb_trace_mixed => cur.rng = k_rng_seed_mixed_a ^ k_rng_seed_mixed_b,
        internal.k_cb_trace_captured => {
            if (tr.source.read == null) {
                return internal.k_cb_io_fault;
            }
        },
        else => {},
    }
    return internal.k_cb_io_ok;
}

pub fn cb_trace_cursor_next(
    cursor: ?*internal.cb_trace_cursor_t,
    key: ?*internal.cb_key_t,
    done: ?*bool,
) internal.cb_io_status_t {
    const cur = cursor orelse return internal.k_cb_io_fault;
    const tr = cur.trace orelse return internal.k_cb_io_fault;
    const k = key orelse return internal.k_cb_io_fault;
    const d = done orelse return internal.k_cb_io_fault;
    var status: internal.cb_io_status_t = internal.k_cb_io_ok;
    if (tr.kind == internal.k_cb_trace_captured) {
        status = internalTraceCapturedNext(cur, k, d);
    } else {
        d.* = cur.index >= tr.n;
        if (!d.*) {
            k.* = internalTraceSyntheticNext(cur);
        }
    }
    if (status == internal.k_cb_io_ok and !d.*) {
        cur.fingerprint = internalTraceHash(cur.fingerprint, k.*);
        cur.index += 1;
    }
    return status;
}

pub fn cb_trace_cursor_finish(cursor: ?*const internal.cb_trace_cursor_t) internal.cb_io_status_t {
    const cur = cursor orelse return internal.k_cb_io_fault;
    const tr = cur.trace orelse return internal.k_cb_io_fault;
    if (cur.index != tr.n or
        (tr.kind == internal.k_cb_trace_captured and
            cur.fingerprint != tr.fingerprint))
    {
        return internal.k_cb_io_mutated;
    }
    return internal.k_cb_io_ok;
}

pub fn cb_trace_bind(
    source: ?*const internal.cb_source_t,
    name: ?[*]const u8,
    name_length: usize,
    out: ?*internal.cb_trace_t,
) internal.cb_io_status_t {
    const src = source orelse return internal.k_cb_io_capacity;
    const n = name orelse return internal.k_cb_io_capacity;
    const o = out orelse return internal.k_cb_io_capacity;
    if (src.read == null or
        name_length == 0 or name_length >= internal.k_cb_trace_name_capacity)
    {
        return internal.k_cb_io_capacity;
    }
    o.* = std.mem.zeroes(internal.cb_trace_t);
    o.kind = internal.k_cb_trace_captured;
    o.source = src.*;
    @memcpy(o.name_storage[0..name_length], n[0..name_length]);
    o.name_storage[name_length] = 0;
    o.name = @ptrCast(&o.name_storage);

    var cursor: internal.cb_trace_cursor_t = std.mem.zeroes(internal.cb_trace_cursor_t);
    var status = cb_trace_cursor_open(o, &cursor);
    var done = false;
    while (status == internal.k_cb_io_ok and !done) {
        var key: internal.cb_key_t = std.mem.zeroes(internal.cb_key_t);
        status = cb_trace_cursor_next(&cursor, &key, &done);
    }
    if (status != internal.k_cb_io_ok or cursor.index == 0) {
        o.* = std.mem.zeroes(internal.cb_trace_t);
        return if (status == internal.k_cb_io_ok) internal.k_cb_io_fault else status;
    }
    o.n = cursor.index;
    o.fingerprint = cursor.fingerprint;
    return internal.k_cb_io_ok;
}
