//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ICU external-IRQ and NMI control (RA8FW-538).
//! Offsets and bit fields match `ra8_icu` registers; its static inline
//! accessors stay for the C callers that still use them.

pub const base: usize = 0x4000_6000;
pub const off_irqcra0: usize = 0x0000;
pub const off_irqcrb0: usize = 0x0014;
pub const off_intselr: usize = 0x0040;
const off_nmier: usize = 0x6100;
pub const off_nmiclr: usize = 0x6110;
pub const off_nmisr: usize = 0x6120;
pub const off_wupen0: usize = 0x61A0;
pub const off_wupen1: usize = 0x61A4;

pub const num_irqs: u8 = 32;
pub const irqcra_count: u8 = 16;
pub const intselr_word_count: u16 = 32;
pub const max_event: u16 = intselr_word_count * 32 - 1;
const nmiclr_all: u32 = 0xFFFF_FFFF;

pub const irqcr_mask_irqmd: u8 = 0x03;
pub const irqcr_bit_fclksel: u5 = 4;
pub const irqcr_mask_fclksel: u8 = 0x30;
pub const irqcr_mask_flten: u8 = 0x80;

/// `ra8_icu_irq_cfg_t`: sense and filter_div are uint8_t enums.
pub const Cfg = extern struct {
    sense: u8 = 0,
    filter_div: u8 = 0,
    filter_en: bool = false,
};

pub const Error = error{ InvalidIrq, InvalidEvent };

/// The ICU register block. `hardware()` targets the real base; tests pass
/// the address of a fake buffer.
pub const Window = struct {
    base: usize,

    /// Type-safe register pointer for a statically valid IRQ channel `0..31`.
    pub fn irqcrPtr(self: Window, irq: u5) *volatile u8 {
        const idx: usize = irq;
        const off = if (idx < irqcra_count) off_irqcra0 + idx else off_irqcrb0 + (idx - irqcra_count);
        return @ptrFromInt(self.base + off);
    }

    pub fn irqcr(self: Window, irq: u8) Error!*volatile u8 {
        if (irq >= num_irqs) return error.InvalidIrq;
        return self.irqcrPtr(@intCast(irq));
    }

    pub fn reg32(self: Window, off: usize) *volatile u32 {
        return @ptrFromInt(self.base + off);
    }
};

pub fn hardware() Window {
    return .{ .base = base };
}

/// IRQCR value for `cfg`: IRQMD bits 1..0, FCLKSEL bits 5..4, FLTEN bit 7.
fn irqcrValue(cfg: Cfg) u8 {
    const fclk: u8 = @truncate(@as(u32, cfg.filter_div) << irqcr_bit_fclksel);
    var value = (cfg.sense & irqcr_mask_irqmd) | (fclk & irqcr_mask_fclksel);
    if (cfg.filter_en) value |= irqcr_mask_flten;
    return value;
}

/// Reset state: every IRQCR 0, NMIER 0, NMI status cleared, no wake-up source.
pub fn init(w: Window) void {
    for (0..num_irqs) |irq| w.irqcrPtr(@intCast(irq)).* = 0;
    w.reg32(off_nmier).* = 0;
    w.reg32(off_nmiclr).* = nmiclr_all;
    w.reg32(off_wupen0).* = 0;
    w.reg32(off_wupen1).* = 0;
}

pub fn configureIrqPin(w: Window, irq: u8, cfg: Cfg) Error!void {
    (try w.irqcr(irq)).* = irqcrValue(cfg);
}

pub fn readIrqcr(w: Window, irq: u8) Error!u8 {
    return (try w.irqcr(irq)).*;
}

pub fn nmiEnable(w: Window, mask: u32) void {
    const nmier = w.reg32(off_nmier);
    nmier.* = nmier.* | mask;
}

pub fn nmiDisable(w: Window, mask: u32) void {
    const nmier = w.reg32(off_nmier);
    nmier.* = nmier.* & ~mask;
}

pub fn nmiClear(w: Window, mask: u32) void {
    w.reg32(off_nmiclr).* = mask;
}

pub fn nmiStatus(w: Window) u32 {
    return w.reg32(off_nmisr).*;
}

/// Byte offset of the `COMMON_ICU.INTSELRn` word carrying `event` (1..1023).
pub fn intselrOffset(event: u16) Error!usize {
    if (event == 0 or event > max_event) return error.InvalidEvent;
    return off_intselr + @as(usize, event / 32) * @sizeOf(u32);
}

/// Bit mask of `event` within its `COMMON_ICU.INTSELRn` word.
pub fn intselrBit(event: u16) u32 {
    return @as(u32, 1) << @intCast(event % 32);
}

/// Delegate `event` (1..1023) from CPU0 to CPU1 by setting its bit in `COMMON_ICU.INTSELR`.
pub fn routeEventToCpu1(w: Window, event: u16) Error!void {
    const off = try intselrOffset(event);
    const reg = w.reg32(off);
    reg.* = reg.* | intselrBit(event);
}

/// Return `event` (1..1023) to CPU0 by clearing its bit in `COMMON_ICU.INTSELR`.
pub fn routeEventToCpu0(w: Window, event: u16) Error!void {
    const off = try intselrOffset(event);
    const reg = w.reg32(off);
    reg.* = reg.* & ~intselrBit(event);
}

/// Query whether `event` (1..1023) is currently routed to CPU1 in `COMMON_ICU.INTSELR`.
pub fn isEventRoutedToCpu1(w: Window, event: u16) Error!bool {
    const off = try intselrOffset(event);
    return (w.reg32(off).* & intselrBit(event)) != 0;
}

const std = @import("std");
const icu = @This();

var regs: [icu.off_wupen1 + 4]u8 align(4) = undefined;

fn fake() icu.Window {
    @memset(&regs, 0xAA);
    return .{ .base = @intFromPtr(&regs) };
}

fn word(off: usize) u32 {
    return std.mem.readInt(u32, regs[off..][0..4], .little);
}

test "irqcr maps channels 0..15 to IRQCRa and 16..31 to IRQCRb, past NMICR" {
    const w = fake();
    try std.testing.expectEqual(w.base + 0x00, @intFromPtr(try w.irqcr(0)));
    try std.testing.expectEqual(w.base + 0x0F, @intFromPtr(try w.irqcr(15)));
    try std.testing.expectEqual(w.base + 0x14, @intFromPtr(try w.irqcr(16)));
    try std.testing.expectEqual(w.base + 0x23, @intFromPtr(try w.irqcr(31)));
    try std.testing.expectError(error.InvalidIrq, w.irqcr(32));
}

test "init clears every IRQCR, NMIER and WUPEN, and writes NMICLR all-ones" {
    const w = fake();
    icu.init(w);
    for (regs[0x00..0x10]) |b| try std.testing.expectEqual(@as(u8, 0), b);
    try std.testing.expectEqual(@as(u8, 0xAA), regs[0x10]); // NMICR untouched
    for (regs[0x14..0x24]) |b| try std.testing.expectEqual(@as(u8, 0), b);
    try std.testing.expectEqual(@as(u32, 0), word(icu.off_nmier));
    try std.testing.expectEqual(icu.nmiclr_all, word(icu.off_nmiclr));
    try std.testing.expectEqual(@as(u32, 0), word(icu.off_wupen0));
    try std.testing.expectEqual(@as(u32, 0), word(icu.off_wupen1));
}

test "irqcrValue packs IRQMD, FCLKSEL and FLTEN and masks overwide fields" {
    try std.testing.expectEqual(@as(u8, 0x00), icu.irqcrValue(.{ .sense = 0, .filter_div = 0, .filter_en = false }));
    try std.testing.expectEqual(@as(u8, 0xB3), icu.irqcrValue(.{ .sense = 3, .filter_div = 3, .filter_en = true }));
    try std.testing.expectEqual(@as(u8, 0x12), icu.irqcrValue(.{ .sense = 0xFE, .filter_div = 0x11, .filter_en = false }));
}

test "configureIrqPin writes the encoded value and readIrqcr reads it back" {
    const w = fake();
    try icu.configureIrqPin(w, 20, .{ .sense = 1, .filter_div = 2, .filter_en = true });
    try std.testing.expectEqual(@as(u8, 0xA1), regs[0x14 + 4]);
    try std.testing.expectEqual(@as(u8, 0xA1), try icu.readIrqcr(w, 20));
    try std.testing.expectError(error.InvalidIrq, icu.configureIrqPin(w, 32, .{ .sense = 0, .filter_div = 0, .filter_en = false }));
    try std.testing.expectError(error.InvalidIrq, icu.readIrqcr(w, 255));
}

test "NMI enable and disable read-modify-write NMIER; clear and status hit their own registers" {
    const w = fake();
    icu.init(w);
    icu.nmiEnable(w, 0x0005);
    icu.nmiEnable(w, 0x0100);
    try std.testing.expectEqual(@as(u32, 0x0105), word(icu.off_nmier));
    icu.nmiDisable(w, 0x0001);
    try std.testing.expectEqual(@as(u32, 0x0104), word(icu.off_nmier));
    icu.nmiClear(w, 0x0010);
    try std.testing.expectEqual(@as(u32, 0x0010), word(icu.off_nmiclr));
    std.mem.writeInt(u32, regs[icu.off_nmisr..][0..4], 0x8001, .little);
    try std.testing.expectEqual(@as(u32, 0x8001), icu.nmiStatus(w));
}

test "Cfg matches the 3-byte ra8_icu_irq_cfg_t" {
    try std.testing.expectEqual(@as(usize, 3), @sizeOf(icu.Cfg));
    try std.testing.expectEqual(@as(usize, 2), @offsetOf(icu.Cfg, "filter_en"));
}

test "INTSELR maps ELC events to COMMON_ICU 0x0040+4*(ev/32) and delegates CPU0<->CPU1" {
    try std.testing.expectEqual(@as(usize, 0x0040), try icu.intselrOffset(0x001));
    try std.testing.expectEqual(@as(u32, 1 << 1), icu.intselrBit(0x001));
    // GPT0_COUNTER_OVERFLOW (0xC1 = 193): word 6 (+0x18 -> 0x0058), bit 1
    try std.testing.expectEqual(@as(usize, 0x0058), try icu.intselrOffset(0x0C1));
    try std.testing.expectEqual(@as(u32, 1 << 1), icu.intselrBit(0x0C1));
    // High event 0x339 (825): word 25 (+0x64 -> 0x00A4), bit 25
    try std.testing.expectEqual(@as(usize, 0x00A4), try icu.intselrOffset(0x339));
    try std.testing.expectEqual(@as(u32, 1 << 25), icu.intselrBit(0x339));
    try std.testing.expectEqual(@as(usize, 0x00BC), try icu.intselrOffset(0x3FF));
    try std.testing.expectError(error.InvalidEvent, icu.intselrOffset(0));
    try std.testing.expectError(error.InvalidEvent, icu.intselrOffset(1024));

    const w = fake();
    w.reg32(0x0058).* = 0;
    try std.testing.expect(!(try icu.isEventRoutedToCpu1(w, 0x0C1)));
    try icu.routeEventToCpu1(w, 0x0C1);
    try icu.routeEventToCpu1(w, 0x0C2);
    try std.testing.expectEqual(@as(u32, (1 << 1) | (1 << 2)), word(0x0058));
    try std.testing.expect(try icu.isEventRoutedToCpu1(w, 0x0C1));
    try std.testing.expect(try icu.isEventRoutedToCpu1(w, 0x0C2));

    try icu.routeEventToCpu0(w, 0x0C1);
    try std.testing.expectEqual(@as(u32, 1 << 2), word(0x0058));
    try std.testing.expect(!(try icu.isEventRoutedToCpu1(w, 0x0C1)));
    try std.testing.expect(try icu.isEventRoutedToCpu1(w, 0x0C2));

    try std.testing.expectError(error.InvalidEvent, icu.routeEventToCpu1(w, 0));
    try std.testing.expectError(error.InvalidEvent, icu.routeEventToCpu0(w, 1024));
    try std.testing.expectError(error.InvalidEvent, icu.isEventRoutedToCpu1(w, 0));
}
