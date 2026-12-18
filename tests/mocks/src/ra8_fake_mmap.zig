// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-side MMIO backing store for RA8D2 HAL unit tests.

const std = @import("std");
const builtin = @import("builtin");
const c = @import("mocks_src_compat");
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

extern const __executable_start: u8;
extern fn sbrk(increment: isize) ?*anyopaque;
extern fn personality(persona: c_ulong) c_int;
extern fn getenv(name: [*:0]const u8) ?[*:0]u8;
extern fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;
extern fn execv(path: [*:0]const u8, argv: [*c][*c]u8) c_int;
extern fn abort() noreturn;
extern fn write(fd: c_int, buf: [*]const u8, count: usize) isize;

const addr_no_randomize: c_ulong = 0x0040_000;

fn internalRegionMappable(asan_shadow_gap: bool) bool {
    if (under_asan) return !asan_shadow_gap;
    return true;
}

fn internalCheckOverlap(image_lo: usize, image_hi: usize) void {
    for (s_ra8_fake_regions) |region| {
        if (!internalRegionMappable(region.asan_shadow_gap)) continue;
        if (region.base < image_hi and image_lo < (region.base + region.size)) {
            var buf: [256]u8 = undefined;
            const msg = std.fmt.bufPrint(
                &buf,
                "ra8_fake_mmap: window 0x{x}..0x{x} overlaps the loaded image/heap 0x{x}..0x{x} -- relink the test binary clear of the backing windows\n",
                .{ region.base, region.base + region.size, image_lo, image_hi },
            ) catch "ra8_fake_mmap: window overlaps loaded image/heap\n";
            _ = write(2, msg.ptr, msg.len);
            abort();
        }
    }
}

fn internalMapRegions() void {
    const prot: c_int = c.PROT_READ | c.PROT_WRITE;
    const map_flags: c_int = c.MAP_FIXED | c.MAP_ANONYMOUS | c.MAP_PRIVATE;
    const map_failed: *anyopaque = @ptrFromInt(std.math.maxInt(usize));

    for (s_ra8_fake_regions) |region| {
        if (!internalRegionMappable(region.asan_shadow_gap)) continue;
        const p = c.mmap(@ptrFromInt(region.base), region.size, prot, map_flags, -1, 0);
        if (p == map_failed or @intFromPtr(p) != region.base) {
            var buf: [160]u8 = undefined;
            const msg = std.fmt.bufPrint(
                &buf,
                "ra8_fake_mmap: failed to map 0x{x}..0x{x}\n",
                .{ region.base, region.base + region.size },
            ) catch "ra8_fake_mmap: failed to map\n";
            _ = write(2, msg.ptr, msg.len);
            abort();
        }
        const slice: [*]u8 = @ptrCast(p);
        @memset(slice[0..region.size], 0);
    }
}

fn internalInstall(argc: c_int, argv: [*c][*c]u8, envp: [*c][*c]u8) callconv(.c) void {
    _ = argc;
    _ = envp;
    if (s_ra8_fake_mapped != 0) return;

    if (builtin.target.os.tag == .linux) {
        if (getenv("RA8_FAKE_NO_ASLR") == null) {
            _ = personality(addr_no_randomize);
            _ = setenv("RA8_FAKE_NO_ASLR", "1", 1);
            _ = execv("/proc/self/exe", argv);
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

const init_section = if (builtin.target.os.tag == .macos) "__DATA,__mod_init_func" else ".init_array";

export const ra8_fake_mmap_init_array: *const fn (c_int, [*c][*c]u8, [*c][*c]u8) callconv(.c) void linksection(init_section) = &internalInstall;

export fn ra8_fake_mmap_reset() callconv(.c) void {
    for (s_ra8_fake_regions) |region| {
        if (!internalRegionMappable(region.asan_shadow_gap)) continue;
        const slice: [*]u8 = @ptrFromInt(region.base);
        @memset(slice[0..region.size], 0);
    }
}
