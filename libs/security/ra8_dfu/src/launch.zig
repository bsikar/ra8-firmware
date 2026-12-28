//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C membrane for the copy-to-run hand-off that performs NO authentication:
//! `ra8_dfu_launch_unverified` in `ra8_dfu`.
//!
//! The legacy launch implementation carried both the authenticating and the plain hand-off
//! in one translation unit and chose between them with
//! `RA8_ENABLE_ROOT_OF_TRUST` at compile time. A prebuilt archive cannot see
//! an app's compile definitions, and two archives cannot both export
//! `ra8_dfu_launch` for an app that links both, so the flag became two
//! symbols: this one, and `ra8_dfu_launch` in `libs/security/ra8_rot`, which verifies
//! and then calls this. An app that deliberately launches an unauthenticated
//! image names the unauthenticated entry point.

const builtin = @import("builtin");
const std = @import("std");
const image = @import("image");
const launch = @import("launch");

/// Off target there is no SRAM run base to write and no core to branch, so
/// the hand-off stops after its guards.
const off_target = builtin.target.os.tag != .freestanding;

const ra8_scb_set_vtor = @import("ra8_hal").abi.ra8_scb_set_vtor;

/// Order the image stores against the fetch that follows them. The
/// instructions only exist on the target.
fn barrier() void {
    asm volatile ("dsb 0xF\n isb 0xF\n" ::: .{ .memory = true });
}

pub fn ra8_dfu_launch_unverified(src: usize, img_len: u32, entry: u32) void {
    if (!launch.mayCopy(src, img_len, entry)) return;
    if (src != image.layout.run_base) {
        const run_start: u64 = image.layout.run_base;
        const run_end: u64 = run_start + @as(u64, img_len);
        const src_start: u64 = src;
        const src_end: u64 = std.math.add(u64, src_start, @as(u64, img_len)) catch return;
        if (src_start < run_end and run_start < src_end) return;
    }
    if (off_target) return;

    const words = img_len / @sizeOf(u32);
    const run: []volatile u32 = @as([*]volatile u32, @ptrFromInt(image.layout.run_base))[0..words];

    asm volatile ("cpsid i" ::: .{ .memory = true });
    if (src != image.layout.run_base) {
        const source: []const volatile u32 = @as([*]const volatile u32, @ptrFromInt(src))[0..words];
        for (run, source) |*word, value| word.* = value;
    }
    asm volatile ("dsb 0xF" ::: .{ .memory = true }); // stores reach SRAM before the fetch

    const initial_sp = run[0];
    const reset_entry = run[1];
    const exec_addr = reset_entry & ~@as(u32, 1);
    if (initial_sp == 0 or (initial_sp & 7) != 0 or
        (reset_entry & 1) == 0 or
        exec_addr < image.layout.run_base or
        exec_addr >= image.layout.run_base + img_len)
    {
        asm volatile ("cpsie i" ::: .{ .memory = true });
        return;
    }

    // Point the Secure VTOR at the run base, then fence: the vector fetch on
    // the coming branch must see the new base.
    ra8_scb_set_vtor(image.layout.run_base);
    barrier();
    asm volatile ("msr msp, %[sp]\n bx %[entry]\n"
        :
        : [sp] "r" (initial_sp),
          [entry] "r" (reset_entry),
        : .{ .memory = true });
    unreachable;
}
