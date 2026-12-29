//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for SDRAMC (RA8FW-608). Pin routing, drive strength and
//! the `.sdram_data` zero-fill live in companion HAL/startup units behind externs.

const common = @import("../hal_common.zig");
const sd = @import("../internal/sdramc.zig");

const tag = "SDRAM";
const owner = "ra8_sdramc";
const psel_bus: u8 = 0x0B;
const dscr_high_speed_high: u8 = 2;

inline fn ra8_pfs_route_peripheral(_p0: u16, _p1: u8, _p2: [*:0]const u8) u16 {
    const target = @import("../gpio.zig").ra8_pfs_route_peripheral;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2)));
}
const ra8_pfs_set_drive_strength = @import("gpio_pins.zig").ra8_pfs_set_drive_strength;
const ra8_boot_zero_sdram_bss = common.zeroSdramBss;

const Hw = struct {
    fn ptr(comptime T: type, addr: usize) *volatile T {
        return @ptrFromInt(addr);
    }
    pub fn read8(_: Hw, off: usize) u8 {
        return ptr(u8, sd.base + off).*;
    }
    pub fn write8(_: Hw, off: usize, value: u8) void {
        ptr(u8, sd.base + off).* = value;
    }
    pub fn write16(_: Hw, off: usize, value: u16) void {
        ptr(u16, sd.base + off).* = value;
    }
    pub fn write32(_: Hw, off: usize, value: u32) void {
        ptr(u32, sd.base + off).* = value;
    }
    pub fn prcr(_: Hw, value: u16) void {
        ptr(u16, sd.prcr_addr).* = value;
    }
    pub fn sdckocr(_: Hw, value: u8) void {
        ptr(u8, sd.sdckocr_addr).* = value;
    }
    pub fn route(_: Hw, pin: u16) u16 {
        return ra8_pfs_route_peripheral(pin, psel_bus, owner);
    }
    pub fn drive(_: Hw, pin: u16) u16 {
        return ra8_pfs_set_drive_strength(pin, dscr_high_speed_high);
    }
    pub fn zeroBss(_: Hw) u16 {
        return ra8_boot_zero_sdram_bss();
    }
    pub const err = common.Log(tag).err;
    pub const info = common.Log(tag).info;
};

pub fn ra8_sdramc_init() u16 {
    return sd.init(Hw{});
}

pub fn ra8_sdramc_deinit() u16 {
    return sd.deinit(Hw{});
}

pub fn ra8_sdramc_set_refresh_interval(sdrfcr: u16) u16 {
    return sd.setRefreshInterval(Hw{}, sdrfcr);
}

pub fn ra8_sdramc_get_status(out_enabled: ?*u8) u16 {
    return sd.getStatus(Hw{}, out_enabled);
}

pub fn ra8_sdramc_enter_stop() u16 {
    return sd.enterStop(Hw{});
}

pub fn ra8_sdramc_exit_stop() u16 {
    return sd.exitStop(Hw{});
}

pub fn ra8_sdramc_enter_self_refresh() u16 {
    return sd.enterSelfRefresh(Hw{});
}

pub fn ra8_sdramc_exit_self_refresh() u16 {
    return sd.exitSelfRefresh(Hw{});
}
