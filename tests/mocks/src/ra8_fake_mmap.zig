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
const c = @import("mocks_src_api");
const fake_mmap_options = @import("fake_mmap_options");

const Region = struct {
    base: usize,
    size: usize,
    asan_shadow_gap: bool = false,
};

const fake_peri_size: usize = 0x0080_0000;
const fake_core_size: usize = 0x0010_0000;
const fake_mram_size: usize = 0x0010_0000;
const fake_sram_size: usize = 0x0020_0000;
const fake_sdram_size: usize = 0x0010_0000;
const fake_code_mram_size: usize = 0x0010_0000;
const fake_extra_mram_size: usize = 0x0001_1000;

const fake_peri_base: usize = c.k_ra8_periph_bus_base_addr;
const fake_core_base: usize = c.k_ra8_core_ppb_base_addr;
const fake_mram_base: usize = 0x02C0_0000;
const fake_sram_base: usize = c.k_ra8_board_sram_base;
const fake_sdram_base: usize = c.k_ra8_board_sdram_base;
const fake_code_mram_base: usize = c.k_ra8_board_mram_base;
const fake_extra_mram_base: usize = c.k_ra8_board_ofs_otp_base;
const fake_peri_ns_base: usize = c.k_ra8_periph_bus_ns_base_addr;

fn dealiasNs(addr: usize) usize {
    return addr & ~(@as(usize, 1) << 28);
}

comptime {
    if (fake_sram_size < c.k_ra8_board_sram_size + c.k_ra8_board_noinit_size) {
        @compileError("SRAM window must cover the board SRAM region and its NOINIT tail");
    }
    if (dealiasNs(c.k_ra8_board_ns_sram_base) + c.k_ra8_board_ns_sram_size > fake_sram_base + fake_sram_size) {
        @compileError("SRAM window must cover the Non-Secure SRAM placeholder");
    }
    if (fake_code_mram_size < c.k_ra8_board_mram_size) {
        @compileError("Code-MRAM window must cover the board MRAM region");
    }
    if (dealiasNs(c.k_ra8_board_ns_mram_base) + c.k_ra8_board_ns_mram_size > fake_code_mram_base + fake_code_mram_size) {
        @compileError("Code-MRAM window must cover the Non-Secure MRAM placeholder");
    }
    if (fake_extra_mram_size < c.k_ra8_board_ofs_otp_size) {
        @compileError("Extra-MRAM window must cover the board OFS/OTP region");
    }
    if (fake_sdram_size > c.k_ra8_board_sdram_size) {
        @compileError("SDRAM window must be a head of the board SDRAM region, not larger than it");
    }
}

const s_ra8_fake_regions = [_]Region{
    .{ .base = fake_peri_base, .size = fake_peri_size },
    .{ .base = fake_core_base, .size = fake_core_size, .asan_shadow_gap = true },
    .{ .base = fake_mram_base, .size = fake_mram_size },
    .{ .base = fake_sram_base, .size = fake_sram_size },
    .{ .base = fake_sdram_base, .size = fake_sdram_size },
    .{ .base = fake_code_mram_base, .size = fake_code_mram_size },
    .{ .base = fake_extra_mram_base, .size = fake_extra_mram_size },
    .{ .base = fake_peri_ns_base, .size = fake_peri_size },
};

var s_ra8_fake_mapped: u8 = 0;

const under_asan: bool = fake_mmap_options.under_asan;

const os_tag = builtin.target.os.tag;
const is_windows = os_tag == .windows;

// Linux-only: the loaded-image bounds and the ASLR-off re-exec.
extern const __executable_start: u8;
extern fn sbrk(increment: isize) ?*anyopaque;
extern fn personality(persona: c_ulong) c_int;
extern fn getenv(name: [*:0]const u8) ?[*:0]u8;
extern fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;
extern fn execv(path: [*:0]const u8, argv: [*:null]?[*:0]u8) c_int;

// Windows-only: fixed-address commit of a window.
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

const addr_no_randomize: c_ulong = 0x0040_000;

fn fail(comptime fmt: []const u8, args: anytype) noreturn {
    std.debug.print(fmt, args);
    std.process.abort();
}

fn internalRegionMappable(asan_shadow_gap: bool) bool {
    if (under_asan) return !asan_shadow_gap;
    return true;
}

fn internalCheckOverlap(image_lo: usize, image_hi: usize) void {
    for (s_ra8_fake_regions) |region| {
        if (!internalRegionMappable(region.asan_shadow_gap)) continue;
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
fn mapRegionAtBase(region: Region) bool {
    if (comptime is_windows) {
        const p = win.VirtualAlloc(
            @ptrFromInt(region.base),
            region.size,
            win.mem_reserve | win.mem_commit,
            win.page_readwrite,
        );
        return p != null and @intFromPtr(p.?) == region.base;
    } else {
        const prot: c_int = c.PROT_READ | c.PROT_WRITE;
        const map_flags: c_int = c.MAP_FIXED | c.MAP_ANONYMOUS | c.MAP_PRIVATE;
        const map_failed: *anyopaque = @ptrFromInt(std.math.maxInt(usize));
        const p = c.mmap(@ptrFromInt(region.base), region.size, prot, map_flags, -1, 0);
        return p != map_failed and @intFromPtr(p) == region.base;
    }
}

fn internalMapRegions() void {
    for (s_ra8_fake_regions) |region| {
        if (!internalRegionMappable(region.asan_shadow_gap)) continue;
        if (!mapRegionAtBase(region)) {
            fail("ra8_fake_mmap: failed to map 0x{x}..0x{x}\n", .{ region.base, region.base + region.size });
        }
        const slice: [*]u8 = @ptrFromInt(region.base);
        @memset(slice[0..region.size], 0);
    }
}

fn internalInstall(argv: ?[*:null]?[*:0]u8) void {
    if (s_ra8_fake_mapped != 0) return;

    if (comptime os_tag == .linux) {
        if (getenv("RA8_FAKE_NO_ASLR") == null) {
            _ = personality(addr_no_randomize);
            _ = setenv("RA8_FAKE_NO_ASLR", "1", 1);
            _ = execv("/proc/self/exe", argv.?);
        }
        if (sbrk(0)) |brk_now| {
            const image_lo = @intFromPtr(&__executable_start);
            const image_hi = @intFromPtr(brk_now);
            internalCheckOverlap(image_lo, image_hi);
        }
    }

    internalMapRegions();
    s_ra8_fake_mapped = 1;
}

/// ELF/Mach-O loaders pass `(argc, argv, envp)` to `.init_array` entries.
fn internalInstallPosix(argc: c_int, argv: ?[*:null]?[*:0]u8, envp: ?[*:null]?[*:0]u8) callconv(.c) void {
    _ = argc;
    _ = envp;
    internalInstall(argv);
}

/// The CRT runs `.CRT$XCU` entries with no arguments before `main`.
fn internalInstallWindows() callconv(.c) void {
    internalInstall(null);
}

const InitFn = if (is_windows)
    *const fn () callconv(.c) void
else
    *const fn (c_int, ?[*:null]?[*:0]u8, ?[*:null]?[*:0]u8) callconv(.c) void;

const init_fn: InitFn = if (is_windows) &internalInstallWindows else &internalInstallPosix;

const init_section = switch (os_tag) {
    .windows => ".CRT$XCU",
    .macos => "__DATA,__mod_init_func",
    else => ".init_array",
};

export const ra8_fake_mmap_init_array: InitFn linksection(init_section) = init_fn;

export fn ra8_fake_mmap_reset() callconv(.c) void {
    for (s_ra8_fake_regions) |region| {
        if (!internalRegionMappable(region.asan_shadow_gap)) continue;
        const slice: [*]u8 = @ptrFromInt(region.base);
        @memset(slice[0..region.size], 0);
    }
}
