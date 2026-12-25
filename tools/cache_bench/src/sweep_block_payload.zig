//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Checkpointed allocation-free pseudo-text source for block sweeps.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const internal = @import("internal_types.zig");

const k_cbs_payload_checkpoint_bytes: u32 = 16384;
const k_cbs_no_word: u32 = std.math.maxInt(u32);

const k_cbs_phase_word: u8 = 0;
const k_cbs_phase_dot: u8 = 1;
const k_cbs_phase_newline: u8 = 2;
const k_cbs_phase_space: u8 = 3;

const k_cbs_payload_seed: u64 = 0x9E3779B97F4A7C15;
const k_cbs_payload_shift_a: u6 = 13;
const k_cbs_payload_shift_b: u6 = 7;
const k_cbs_payload_shift_c: u6 = 17;

const s_payload_words = [_][]const u8{
    "the",     "quick",   "reader", "turns",   "another", "page",    "while",   "morning",
    "light",   "settles", "across", "quiet",   "margins", "and",     "chapter", "headings",
    "gather",  "small",   "notes",  "between", "lines",   "of",      "steady",  "prose",
    "carried", "through", "paper",  "towns",   "by",      "patient", "hands",   "again",
};

fn internalPayloadRng(state: *u64) u64 {
    var value = state.*;
    value ^= value << k_cbs_payload_shift_a;
    value ^= value >> k_cbs_payload_shift_b;
    value ^= value << k_cbs_payload_shift_c;
    state.* = value;
    return value;
}

fn internalPayloadNext(state: *internal.cbs_payload_state_t) u8 {
    if (state.phase == k_cbs_phase_dot) {
        state.phase = k_cbs_phase_newline;
        return '.';
    }
    if (state.phase == k_cbs_phase_newline) {
        state.phase = k_cbs_phase_word;
        state.word_index = k_cbs_no_word;
        return '\n';
    }
    if (state.phase == k_cbs_phase_space) {
        state.phase = k_cbs_phase_word;
        state.word_index = k_cbs_no_word;
        return ' ';
    }
    if (state.word_index == k_cbs_no_word) {
        state.word_index = @intCast(internalPayloadRng(&state.rng) % s_payload_words.len);
        state.word_offset = 0;
    }
    const word = s_payload_words[state.word_index];
    if (state.word_offset < word.len) {
        const result = word[state.word_offset];
        state.word_offset += 1;
        return result;
    }
    state.sentence_words += 1;
    if (state.sentence_words == internal.k_cbs_words_per_dot) {
        state.sentence_words = 0;
        state.phase = k_cbs_phase_newline;
        return '.';
    }
    state.phase = k_cbs_phase_word;
    state.word_index = k_cbs_no_word;
    return ' ';
}

pub fn priv_payload_workspace_required() usize {
    const count: usize = (@as(usize, internal.k_cbs_blob_bytes) / k_cbs_payload_checkpoint_bytes) + 1;
    return count * @sizeOf(internal.cbs_payload_state_t);
}

pub fn priv_payload_init(
    payload: ?*internal.cbs_payload_t,
    workspace: ?*anyopaque,
    capacity: usize,
) i32 {
    const required = priv_payload_workspace_required();
    const p_out = payload orelse return 1;
    const ws = workspace orelse return 1;
    if ((@intFromPtr(ws) % @alignOf(internal.cbs_payload_state_t)) != 0 or
        capacity < required)
    {
        return 1;
    }
    const checkpoints: [*]internal.cbs_payload_state_t = @ptrCast(@alignCast(ws));
    var state = std.mem.zeroes(internal.cbs_payload_state_t);
    state.rng = k_cbs_payload_seed;
    state.word_index = k_cbs_no_word;
    const count: u32 = @intCast(required / @sizeOf(internal.cbs_payload_state_t));
    var index: u32 = 0;
    while (index < count) : (index += 1) {
        checkpoints[index] = state;
        if ((index + 1) < count) {
            var i: u32 = 0;
            while (i < k_cbs_payload_checkpoint_bytes) : (i += 1) {
                _ = internalPayloadNext(&state);
            }
        }
    }
    p_out.* = .{
        .checkpoints = checkpoints,
        .checkpoint_count = count,
        .cursor_offset = 0,
        .cursor_state = checkpoints[0],
    };
    return 0;
}

pub fn priv_payload_read(
    ctx: ?*anyopaque,
    offset: u64,
    buffer: [*]u8,
    length: u32,
) callconv(.c) err.ra8_err_t {
    const p: *internal.cbs_payload_t = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_null_ptr));
    const blob_len: u64 = @as(u64, internal.k_cbs_blob_bytes);
    if (offset > blob_len or @as(u64, length) > blob_len - offset) {
        return err.k_ra8_err_out_of_range;
    }
    var state = p.cursor_state;
    if (offset != p.cursor_offset) {
        const checkpoint: u32 = @intCast(offset / k_cbs_payload_checkpoint_bytes);
        if (checkpoint >= p.checkpoint_count) {
            return err.k_ra8_err_out_of_range;
        }
        const cp_ptr = p.checkpoints orelse return err.k_ra8_err_null_ptr;
        const checkpoints: [*]const internal.cbs_payload_state_t = @ptrCast(@alignCast(cp_ptr));
        state = checkpoints[checkpoint];
        const skip: u32 = @intCast(offset % k_cbs_payload_checkpoint_bytes);
        var i: u32 = 0;
        while (i < skip) : (i += 1) {
            _ = internalPayloadNext(&state);
        }
    }
    var i: u32 = 0;
    while (i < length) : (i += 1) {
        buffer[i] = internalPayloadNext(&state);
    }
    p.cursor_offset = offset + length;
    p.cursor_state = state;
    return err.k_ra8_ok;
}
