// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-side MMIO backing store for RA8D2 HAL unit tests.
//!
//! Maps the fixed-address register, SRAM, SDRAM, and MRAM windows the HAL
//! dereferences before `main` runs. Linux and macOS map them with `mmap`
//! (`MAP_FIXED`) from an `.init_array` / `__mod_init_func` constructor; Windows
//! reserves and commits them with `VirtualAlloc` from a `.CRT$XCU` constructor.

const std = @import("std");
const builtin = @import("builtin");
const fake_mmap_options = @import("fake_mmap_options");
const mm = @import("ra8_fake_mmap_regions.zig");

var s_ra8_fake_mapped: u8 = 0;

const under_asan: bool = fake_mmap_options.under_asan;

const os_tag = builtin.target.os.tag;
const is_windows = os_tag == .windows;

// Permanent linker boundary: ELF image start symbol on Linux.
extern const __executable_start: u8;

// Permanent OS boundary: Windows fixed-address commit of a window.
const win = struct {
    const mem_commit: u32 = 0x1000;
    const mem_reserve: u32 = 0x2000;
    const page_readwrite: u32 = 0x04;
    extern "kernel32" fn VirtualAlloc(
        address: ?*anyopaque,
        size: usize,
        allocation_type: u32,
        protect: u32,
    ) callconv(.winapi) ?*anyopaque;
};

const addr_no_randomize: usize = 0x0040_000;

fn fail(comptime fmt: []const u8, args: anytype) noreturn {
    std.debug.print(fmt, args);
    std.process.abort();
}

fn internalCheckOverlap(image_lo: usize, image_hi: usize) void {
    for (mm.regions) |region| {
        if (!mm.regionMappable(under_asan, region.asan_shadow_gap)) continue;
        if (region.base < image_hi and image_lo < (region.base + region.size)) {
            fail(
                "ra8_fake_mmap: window 0x{x}..0x{x} overlaps the loaded image/heap 0x{x}..0x{x} -- relink the test binary clear of the backing windows\n",
                .{ region.base, region.base + region.size, image_lo, image_hi },
            );
        }
    }
}

/// Map one window at exactly `region.base`; false if the OS put it elsewhere
/// or refused.
fn mapRegionAtBase(region: mm.Region) bool {
    if (comptime is_windows) {
        const p = win.VirtualAlloc(
            @ptrFromInt(region.base),
            region.size,
            win.mem_reserve | win.mem_commit,
            win.page_readwrite,
        );
        return p != null and @intFromPtr(p.?) == region.base;
    } else {
        const p = std.c.mmap(
            @ptrFromInt(region.base),
            region.size,
            .{ .READ = true, .WRITE = true },
            .{ .TYPE = .PRIVATE, .FIXED = true, .ANONYMOUS = true },
            -1,
            0,
        );
        return p != std.c.MAP_FAILED and @intFromPtr(p) == region.base;
    }
}

fn internalMapRegions() void {
    for (mm.regions) |region| {
        if (!mm.regionMappable(under_asan, region.asan_shadow_gap)) continue;
        if (!mapRegionAtBase(region)) {
            fail("ra8_fake_mmap: failed to map 0x{x}..0x{x}\n", .{ region.base, region.base + region.size });
        }
        const slice: [*]u8 = @ptrFromInt(region.base);
        @memset(slice[0..region.size], 0);
    }
}

fn internalReexecNoAslr(argv: [*:null]const ?[*:0]const u8, envp: ?[*:null]const ?[*:0]const u8) void {
    var new_env: [512]?[*:0]const u8 = @splat(null);
    var n: usize = 0;
    if (envp) |e| {
        while (n + 2 < new_env.len) : (n += 1) {
            const entry = e[n] orelse break;
            new_env[n] = entry;
        }
    }
    new_env[n] = "RA8_FAKE_NO_ASLR=1";
    new_env[n + 1] = null;
    _ = std.os.linux.syscall1(.personality, addr_no_randomize);
    _ = std.c.execve("/proc/self/exe", argv, @ptrCast(&new_env));
}

fn internalInstall(argv: ?[*:null]const ?[*:0]const u8, envp: ?[*:null]const ?[*:0]const u8) void {
    if (s_ra8_fake_mapped != 0) return;

    if (comptime os_tag == .linux) {
        if (std.c.getenv("RA8_FAKE_NO_ASLR") == null) {
            internalReexecNoAslr(argv.?, envp);
        }
        const brk_now = std.os.linux.syscall1(.brk, 0);
        if (brk_now != 0) {
            const image_lo = @intFromPtr(&__executable_start);
            internalCheckOverlap(image_lo, brk_now);
        }
    }

    internalMapRegions();
    s_ra8_fake_mapped = 1;
}

/// Permanent OS loader boundary: ELF/Mach-O pass `(argc, argv, envp)` to `.init_array`.
fn internalInstallPosix(argc: c_int, argv: ?[*:null]const ?[*:0]const u8, envp: ?[*:null]const ?[*:0]const u8) callconv(.c) void {
    _ = argc;
    internalInstall(argv, envp);
}

/// Permanent OS loader boundary: Windows CRT runs `.CRT$XCU` entries before `main`.
fn internalInstallWindows() callconv(.c) void {
    internalInstall(null, null);
}

const InitFn = if (is_windows)
    *const fn () callconv(.c) void
else
    *const fn (c_int, ?[*:null]const ?[*:0]const u8, ?[*:null]const ?[*:0]const u8) callconv(.c) void;

const init_fn: InitFn = if (is_windows) &internalInstallWindows else &internalInstallPosix;

const init_section = switch (os_tag) {
    .windows => ".CRT$XCU",
    .macos => "__DATA,__mod_init_func",
    else => ".init_array",
};

export const ra8_fake_mmap_init_array: InitFn linksection(init_section) = init_fn;

pub fn reset() void {
    mm.resetFor(under_asan);
}

pub const ra8_fake_mmap_reset = reset;
