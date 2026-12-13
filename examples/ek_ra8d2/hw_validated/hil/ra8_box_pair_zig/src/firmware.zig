//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Banner formatter shared across host unit tests and bare-metal EK-RA8D2
//! firmware entry point (`builtin.os.tag == .freestanding`).

const builtin = @import("builtin");
const std = @import("std");
const ffi = @import("ffi.zig");
const vectors = @import("vectors.zig");

const pass_prefix = "RA8_BOX_PAIR_ZIG PASS ";
const fail_prefix = "RA8_BOX_PAIR_ZIG FAIL ";
const crlf = "\r\n";

fn pushBytes(dst: []u8, pos: *usize, src: []const u8) void {
    for (src) |byte| {
        if (pos.* >= dst.len) break;
        dst[pos.*] = byte;
        pos.* += 1;
    }
}

fn pushU16(dst: []u8, pos: *usize, value_in: u16) void {
    var value = value_in;
    var digits: [6]u8 = undefined;
    var count: usize = 0;
    while (true) {
        const rem: u8 = @intCast(value % 10);
        digits[count] = '0' + rem;
        value /= 10;
        count += 1;
        if (value == 0 or count == digits.len) break;
    }
    while (count > 0 and pos.* < dst.len) {
        count -= 1;
        dst[pos.*] = digits[count];
        pos.* += 1;
    }
}

/// Format the deterministic `HIL_EXPECT` PASS or FAIL UART verdict line into `buf`.
pub fn formatBanner(buf: []u8, result: vectors.PairResult) []const u8 {
    var pos: usize = 0;
    if (result.failed == 0) {
        pushBytes(buf, &pos, pass_prefix);
        pushU16(buf, &pos, result.passed);
        pushBytes(buf, &pos, "/");
        pushU16(buf, &pos, result.total);
    } else {
        const id = result.failed_id orelse "unknown";
        pushBytes(buf, &pos, fail_prefix);
        pushU16(buf, &pos, result.failed);
        pushBytes(buf, &pos, "/");
        pushU16(buf, &pos, result.total);
        pushBytes(buf, &pos, " ");
        pushBytes(buf, &pos, id);
    }
    pushBytes(buf, &pos, crlf);
    return buf[0..pos];
}

pub const target_entry = if (builtin.os.tag == .freestanding) struct {
    const console_baud: u32 = 115_200;
    const banner_period_ms: u32 = 1_000;
    const banner_buf_bytes: usize = 96;

    /// Observable pass latch for debugger / memprobe inspection.
    pub export var g_ra8_box_pair_zig_pass: u32 = 0;

    fn haltLoop() noreturn {
        while (true) {
            if (builtin.cpu.arch.isThumb() or builtin.cpu.arch.isArm()) {
                asm volatile ("wfi");
            } else {
                std.atomic.spinLoopHint();
            }
        }
    }

    pub export fn main() callconv(.c) noreturn {
        if (ffi.board.bringup(console_baud) != vectors.k_ra8_ok) {
            haltLoop();
        }
        ffi.board.enableGlobalIrqs();

        const result = vectors.runAll();
        var banner: [banner_buf_bytes]u8 = undefined;
        const line = formatBanner(&banner, result);

        if (result.failed != 0) {
            @atomicStore(u32, &g_ra8_box_pair_zig_pass, 0, .release);
            _ = ffi.board.uartWrite(line);
            haltLoop();
        }

        @atomicStore(u32, &g_ra8_box_pair_zig_pass, 1, .release);
        while (true) {
            _ = ffi.board.uartWrite(line);
            if (ffi.board.ledToggle(ffi.board.led1_id) != vectors.k_ra8_ok) {
                break;
            }
            ffi.board.delayMs(banner_period_ms);
        }

        haltLoop();
    }
} else struct {};
