//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Direct pure-Zig HAL internal helpers exposed on `ra8_hal` for host tests
//! without C-ABI `export fn` / `extern fn` shims.

const dmac_int = @import("internal/dmac.zig");
const i3c_ibi_int = @import("internal/i3c_ibi.zig");
const i3c_i2c_int = @import("internal/i3c_i2c.zig");
const mstp_int = @import("internal/mstp.zig");

pub const dmac = struct {
    pub fn modeDisablesDts(normal_val: u32, repeat_block_val: u32, mode: u32) bool {
        return dmac_int.modeDisablesDts(normal_val, repeat_block_val, mode);
    }
    pub fn dmintExtraIrq(irq_each: bool, repeat_block_val: u32, mode: u32) bool {
        return dmac_int.dmintExtraIrq(irq_each, repeat_block_val, mode);
    }
};

pub const i2c = struct {
    pub fn clkInvalid(bus_hz: u32, pclk_hz: u32) bool {
        return bus_hz == 0 or pclk_hz == 0;
    }
};

pub const i3c = struct {
    pub fn recvCccInvalid(max_target_addr: u8, target_addr: u8, len: u8) bool {
        return target_addr > max_target_addr or len == 0;
    }
    pub fn hdrModeInvalid(ddr: u8, tsp: u8, tsl: u8, mode: u8) bool {
        return i3c_ibi_int.hdrModeInvalid(ddr, tsp, tsl, mode);
    }
};

pub const i3c_i2c = struct {
    pub fn lenBufInvalid(len: u32, buf: ?*const anyopaque) bool {
        return i3c_i2c_int.lenBufInvalid(len, buf);
    }
    pub fn shouldDispatch(mask: u8, cb: ?*const anyopaque) bool {
        return i3c_i2c_int.shouldDispatch(mask, cb);
    }
};

pub const mstp = struct {
    pub fn nsMask(reg: u8) u32 {
        const Hw = struct {
            pub fn psar(_: @This(), r: u8) u32 {
                const addr = mstp_int.psar_addrs[r];
                if (addr == 0) return 0;
                return @as(*volatile u32, @ptrFromInt(addr)).*;
            }
        };
        return mstp_int.nsMask(Hw{}, reg);
    }
};
