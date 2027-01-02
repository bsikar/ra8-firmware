//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 Cortex-M85 L1 I/D-cache, FCACHE, and MPU verification via `ra8_hal` + `ra8_mpu`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const mpu = @import("ra8_mpu");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const dev_map = hal.regs.device_map.mapFor(.ra8e1);

const buf_len: usize = 512;
var cache_buf: [buf_len]u8 align(32) = @splat(0);
var ro_region_buf: [32]u8 align(32) = .{
    0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17,
    0x18, 0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F,
    0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27,
    0x28, 0x29, 0x2A, 0x2B, 0x2C, 0x2D, 0x2E, 0x2F,
};

const FcacheHw = struct {
    mmio: hal.mmio.FixedMmio(dev_map.fcache_base) = .{},

    pub fn read16(self: *const FcacheHw, off: usize) u16 {
        return self.mmio.read16(off);
    }
    pub fn read8(self: *const FcacheHw, off: usize) u8 {
        return self.mmio.read8(off);
    }
    pub fn write16(self: *FcacheHw, off: usize, v: u16) void {
        self.mmio.write16(off, v);
    }
    pub fn write8(self: *FcacheHw, off: usize, v: u8) void {
        self.mmio.write8(off, v);
    }
};

export var g_cache_mpu_pass: u32 = 0;
export var g_cache_mpu_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_cache_mpu_fail;
    fp.* +%= 1;
    _ = board.console.write(msg);
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.all,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("cache_mpu_fpb_ra8e1: FAIL bringup\r\n");
    hal.isr.enableGlobals();

    hal.sys.cache.ra8_cache_icache_enable();
    hal.sys.cache.ra8_cache_dcache_enable();
    for (0..buf_len) |i| {
        cache_buf[i] = @truncate((i *% 31) +% 7);
    }
    if (hal.sys.cache.ra8_cache_dcache_clean_invalidate_by_addr(&cache_buf, buf_len) != ok) {
        failHalt("cache_mpu_fpb_ra8e1: FAIL dcache_maint\r\n");
    }
    for (0..buf_len) |i| {
        const expected: u8 = @truncate((i *% 31) +% 7);
        if (cache_buf[i] != expected) failHalt("cache_mpu_fpb_ra8e1: FAIL dcache_verify\r\n");
    }

    var fcache_hw = FcacheHw{};
    hal.fcache.enable(&fcache_hw);
    if (hal.fcache.invalidate(&fcache_hw) != ok) failHalt("cache_mpu_fpb_ra8e1: FAIL fcache_inv\r\n");

    const regions = [_]mpu.Region{
        .{
            .base = @intFromPtr(&ro_region_buf),
            .size = ro_region_buf.len,
            .priv = 1,
            .unpriv = 1,
            .executable = false,
            .shareable = 3,
            .attr_idx = 0,
        },
    };
    const mcfg: mpu.Config = .{
        .regions = &regions,
        .region_count = regions.len,
        .mair0 = 0x0000_00FF,
        .mair1 = 0,
        .privdefena = true,
        .hfnmiena = false,
    };
    if (mpu.configure(&mcfg) != ok) failHalt("cache_mpu_fpb_ra8e1: FAIL mpu_cfg\r\n");
    if (mpu.enable() != ok) failHalt("cache_mpu_fpb_ra8e1: FAIL mpu_en\r\n");
    if (mpu.isEnabled() == 0) failHalt("cache_mpu_fpb_ra8e1: FAIL mpu_state\r\n");

    var sum: u32 = 0;
    const ro_ptr: [*]const volatile u8 = &ro_region_buf;
    for (0..ro_region_buf.len) |i| {
        sum +%= ro_ptr[i];
    }
    if (sum != 0x03F0) failHalt("cache_mpu_fpb_ra8e1: FAIL mpu_read\r\n");
    if (mpu.disable() != ok) failHalt("cache_mpu_fpb_ra8e1: FAIL mpu_dis\r\n");

    const pp: *volatile u32 = &g_cache_mpu_pass;
    pp.* +%= 1;
    _ = board.leds.toggle(board.leds.led1);
    _ = board.console.write("cache_mpu_fpb_ra8e1: PASS\r\n");

    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(200);
    }
}
