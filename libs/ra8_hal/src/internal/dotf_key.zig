//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DOTF key and IV staging and key rotation (RA8FW-840, was part of
//! ra8_dotf.c). Pure over a ChanState and a register sink with writeReg00 and
//! writeReg03; the exports are in src/dotf_key_abi.zig.

const state = @import("dotf_state.zig");
const ctrl = @import("dotf_ctrl.zig");
/// Re-exported so host tests share the same types and constants.
pub const state_mod = state;
pub const ctrl_mod = ctrl;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;

pub const Iv = [state.iv_words]u32;

/// AES key length in 32-bit words; anything not 192/256 is 128.
fn keyWords(size: u32) u8 {
    if (size == ctrl.key_size_192) return 6;
    if (size == ctrl.key_size_256) return 8;
    return 4;
}

/// A handle the hardware can take: marked valid, with a real key size.
fn validHandle(h: *const state.KeyHandle) bool {
    return h.valid != 0 and ctrl.validKeySize(h.size);
}

/// REG03 is the AES staging window (HUM 45.3 p 3049). FSP's r_ospi_b.c
/// feeds it big-endian, so each word is byte-swapped.
pub fn stageKey(regs: anytype, h: *const state.KeyHandle) void {
    for (h.words[0..keyWords(h.size)]) |w| regs.writeReg03(@byteSwap(w));
}

/// Counter = {IV[127:28], Address[31:4]} (HUM 45.1 p 3048).
pub fn stageIv(regs: anytype, iv: *const Iv) void {
    for (iv) |w| regs.writeReg03(@byteSwap(w));
}

/// ra8_dotf_install_key after the null and channel checks.
pub fn installKey(st: *state.ChanState, regs: anytype, h: *const state.KeyHandle) u16 {
    if (!validHandle(h)) return invalid_arg;
    st.key = h.*;
    st.cached_key_size = h.size;
    stageKey(regs, h);
    return ok;
}

/// ra8_dotf_set_iv after the null and channel checks.
pub fn setIv(st: *state.ChanState, regs: anytype, iv: *const Iv) void {
    st.iv_cache = iv.*;
    st.iv_valid = 1;
    stageIv(regs, iv);
}

/// internal_validate_rotate_inputs after the channel check.
pub fn validateRotate(st: *const state.ChanState, h: *const state.KeyHandle) u16 {
    if (!validHandle(h)) return invalid_arg;
    if (st.active_region_id == state.no_region) return invalid_state;
    return ok;
}

/// ra8_dotf_rotate_key once validated: quiesce REG00, restage the key, then
/// the new IV (or the cached one, or none), and re-arm only if it was armed.
pub fn rotate(st: *state.ChanState, regs: anytype, h: *const state.KeyHandle, iv: ?*const Iv) void {
    const was_enabled = st.enabled;
    ctrl.disable(st, regs);
    st.key = h.*;
    st.cached_key_size = h.size;
    stageKey(regs, h);
    if (iv) |new_iv| {
        setIv(st, regs, new_iv);
    } else if (st.iv_valid != 0) {
        stageIv(regs, &st.iv_cache);
    }
    if (was_enabled != 0) ctrl.enable(st, regs);
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

/// Records REG00 writes as 'Z' (zero) or 'A' (armed) and REG03 words.
const FakeRegs = struct {
    order: [32]u8 = undefined,
    n: usize = 0,
    reg03: [16]u32 = undefined,
    m: usize = 0,
    pub fn writeReg00(self: *FakeRegs, v: u32) void {
        self.order[self.n] = if (v == 0) 'Z' else 'A';
        self.n += 1;
    }
    pub fn writeReg03(self: *FakeRegs, v: u32) void {
        self.order[self.n] = 'w';
        self.n += 1;
        self.reg03[self.m] = v;
        self.m += 1;
    }
    fn seq(self: *const FakeRegs) []const u8 {
        return self.order[0..self.n];
    }
};

fn reset() state.ChanState {
    var st = state.ChanState{};
    state.reset(&st);
    return st;
}

fn handle(size: u32) state.KeyHandle {
    var h = state.KeyHandle{ .size = size, .valid = 1 };
    for (&h.words, 0..) |*w, i| w.* = 0x0102_0300 + @as(u32, @intCast(i));
    return h;
}

test "keyWords and handle checks" {
    try std.testing.expectEqual(@as(u8, 4), test_sut.keyWords(ctrl.key_size_128));
    try std.testing.expectEqual(@as(u8, 6), test_sut.keyWords(ctrl.key_size_192));
    try std.testing.expectEqual(@as(u8, 8), test_sut.keyWords(ctrl.key_size_256));
    var h = handle(ctrl.key_size_128);
    try std.testing.expect(test_sut.validHandle(&h));
    h.valid = 0;
    try std.testing.expect(!test_sut.validHandle(&h));
    h = handle(0x0400_0000);
    try std.testing.expect(!test_sut.validHandle(&h));
}

test "installKey caches and stages byte-swapped words" {
    var st = reset();
    var regs = FakeRegs{};
    var bad = handle(ctrl.key_size_192);
    bad.valid = 0;
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.installKey(&st, &regs, &bad));
    try std.testing.expectEqual(@as(usize, 0), regs.n);
    const h = handle(ctrl.key_size_192);
    try std.testing.expectEqual(test_sut.ok, test_sut.installKey(&st, &regs, &h));
    try std.testing.expectEqualSlices(u8, "wwwwww", regs.seq());
    try std.testing.expectEqual(@as(u32, 0x0003_0201), regs.reg03[0]);
    try std.testing.expectEqual(@as(u32, 0x0503_0201), regs.reg03[5]);
    try std.testing.expectEqual(ctrl.key_size_192, st.cached_key_size);
    try std.testing.expectEqual(@as(u8, 1), st.key.valid);
}

test "setIv caches and stages four words" {
    var st = reset();
    var regs = FakeRegs{};
    const iv = test_sut.Iv{ 0x1122_3344, 2, 3, 4 };
    test_sut.setIv(&st, &regs, &iv);
    try std.testing.expectEqual(@as(u8, 1), st.iv_valid);
    try std.testing.expectEqual(iv, st.iv_cache);
    try std.testing.expectEqual(@as(u32, 0x4433_2211), regs.reg03[0]);
    try std.testing.expectEqual(@as(usize, 4), regs.m);
}

test "rotate validation" {
    var st = reset();
    const h = handle(ctrl.key_size_128);
    try std.testing.expectEqual(test_sut.invalid_state, test_sut.validateRotate(&st, &h));
    st.active_region_id = 0;
    try std.testing.expectEqual(test_sut.ok, test_sut.validateRotate(&st, &h));
    var bad = h;
    bad.size = 0;
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.validateRotate(&st, &bad));
}

test "rotate quiesces, restages, and re-arms only if armed" {
    var st = reset();
    var regs = FakeRegs{};
    const h = handle(ctrl.key_size_128);
    test_sut.rotate(&st, &regs, &h, null);
    try std.testing.expectEqualSlices(u8, "Zwwww", regs.seq());

    regs = .{};
    const iv = test_sut.Iv{ 9, 9, 9, 9 };
    st.enabled = 1;
    test_sut.rotate(&st, &regs, &h, &iv);
    try std.testing.expectEqualSlices(u8, "ZwwwwwwwwA", regs.seq());
    try std.testing.expectEqual(@as(u8, 1), st.enabled);

    regs = .{};
    test_sut.rotate(&st, &regs, &h, null); // cached IV is restaged
    try std.testing.expectEqualSlices(u8, "ZwwwwwwwwA", regs.seq());
    try std.testing.expectEqual(@as(u32, 0x0900_0000), regs.reg03[4]);
}
