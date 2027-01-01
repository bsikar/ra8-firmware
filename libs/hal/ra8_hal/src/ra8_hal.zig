//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_hal` (zero `export fn` emissions).

const hal_common = @import("hal_common.zig");
pub const Err = u16;

pub const regs = @import("ra8_regs");
pub const mmio = @import("internal/mmio_bus.zig");

pub const dmac = struct {
    const impl = @import("internal/dma.zig");
    pub const Config = impl.Config;
    pub const Request = impl.Request;
};

pub const gpt = struct {
    const impl = @import("internal/gpt.zig");
    pub const Cfg = impl.Cfg;
    pub const PinCfg = impl.PinCfg;
    pub const ThreePhaseCfg = impl.ThreePhaseCfg;
    pub const Mode = struct {
        pub const saw_pwm: u8 = 0;
        pub const saw_one_shot: u8 = 1;
    };
    pub const Prescaler = struct {
        pub const div_1: u8 = 0;
    };
    pub const Pin = struct {
        pub const a: u8 = 0;
    };
    pub const Ccr = struct {
        pub const a: u8 = 0;
    };
    pub const Polarity = struct {
        pub const active_high: u8 = 0;
        pub const active_low: u8 = 1;
    };
    pub const StopLevel = struct {
        pub const low: u8 = 0;
        pub const high: u8 = 1;
    };
    pub const Disable = struct {
        pub const none: u8 = 0;
    };
    pub const Status = struct {
        pub const ccra: u32 = 0x01;
        pub const overflow: u32 = 0x40;
    };
    pub const CapSrc = struct {
        pub const none: u32 = 0;
        pub const valid_mask: u32 = 0x01FF_FFFF;
    };
    pub fn sawCfg(mode: u8, period: u32) Cfg {
        return .{
            .mode = mode,
            .prescaler = 0,
            .period = period,
            .duty_a = 0,
            .duty_b = 0,
            .auto_start = false,
        };
    }
};

pub const i2c = struct {
    pub const Cfg = extern struct {
        bus_hz: u32,
        pclkb_hz: u32,
    };
};

pub const spi = struct {
    const impl = @import("internal/spi_b_setup.zig");
    pub const Cfg = impl.Cfg;
};

pub const sci = struct {
    const impl = @import("internal/sci_cfg.zig");
    pub const Cfg = impl.Cfg;
};

pub const sci_spi = struct {
    pub const Mode = enum(u8) {
        cpol0_cpha0 = 0,
        cpol0_cpha1 = 1,
        cpol1_cpha0 = 2,
        cpol1_cpha1 = 3,
    };
    pub const Cfg = extern struct {
        baud_hz: u32,
        pclk_hz: u32,
        mode: Mode,
        lsb_first: bool,
    };
};

pub const pfs = struct {
    pub const PinInterface = @import("direct/gpio.zig").PinInterface;
};

const eth_api = @import("zig_api/eth.zig");

pub const eth = struct {
    pub const coma = eth_api.coma;
    pub const gptp = eth_api.gptp;
    pub const mfwd = eth_api.mfwd;
    pub const rmacPhySpeedOk = eth_api.rmacPhySpeedOk;
    const impl = @import("internal/eth.zig");
    const rmac_impl = @import("internal/rmac.zig");
    const etha_impl = @import("internal/etha_life.zig");
    pub const Cfg = impl.Cfg;
    pub const Link = impl.Link;
    pub const Stats = impl.Stats;
    pub const RmacConfig = rmac_impl.Config;
    pub const EthaConfig = etha_impl.Config;
    pub const EventFn = *const fn (ctx: ?*anyopaque, event: u32) void;
};

pub const glcdc = struct {
    const impl = @import("internal/glcdc.zig");
    pub const Timing = impl.Timing;
    pub const Config = impl.Config;
};

pub const pdm = struct {
    const impl = @import("internal/pdm.zig");
    pub const Config = impl.Config;
    pub const StreamFn = *const fn (ctx: ?*anyopaque, samples: [*]const i32, count: u32) void;
};

pub const sau = struct {
    const impl = @import("internal/sau.zig");
    pub const Region = impl.Region;
    pub const Cfg = impl.Cfg;
};

pub const FakeMmioHooks = hal_common.FakeMmioHooks;
pub const setFakeMmioHooks = hal_common.setFakeMmioHooks;

pub const abi = @import("abi.zig");

pub const bkup = @import("zig_api/bkup.zig");
pub const ble = @import("zig_api/ble.zig");
pub const bscan = @import("zig_api/bscan.zig");
pub const cac = @import("zig_api/cac.zig");
pub const cnecc = @import("zig_api/cnecc.zig");
pub const dotf = @import("zig_api/dotf.zig");
pub const drw = @import("zig_api/drw.zig");
pub const dtc = @import("zig_api/dtc.zig");
pub const epaper = @import("zig_api/epaper.zig");
pub const eth_gwca = @import("zig_api/eth_gwca.zig");
pub const etha = @import("zig_api/etha.zig");
pub const flash = @import("zig_api/flash.zig");
pub const lvd = @import("zig_api/lvd.zig");
pub const sys = @import("zig_api/sys.zig");
pub const usb = @import("zig_api/usb.zig");
pub const i3c = @import("zig_api/i3c.zig");
pub const ipc = @import("zig_api/ipc.zig");
pub const lpm = @import("zig_api/lpm.zig");
pub const mipi = @import("zig_api/mipi.zig");
pub const rsip = @import("zig_api/rsip.zig");

pub const isr = struct {
    pub const init = abi.ra8_isr_init;
    pub const enableGlobals = abi.ra8_isr_globals_enable;
    pub const disableGlobals = abi.ra8_isr_globals_disable;
    pub const register = abi.ra8_isr_register;
    pub inline fn lookupSlot(event: u16, out_slot: *u16) Err {
        return abi.ra8_isr_lookup_slot(event, out_slot);
    }
};

pub const helpers = @import("direct_helpers.zig");

pub const direct = @import("direct.zig");

// Wave 9 silicon & multi-MCU drivers (`RA8FW-2468`, `RA8FW-2469`, `RA8FW-2470`, `RA8FW-2471`, `RA8FW-2475`).
pub const rmpu = @import("internal/rmpu.zig");
pub const bus = @import("internal/bus.zig");
pub const cache_m33 = @import("internal/cache_m33.zig");
pub const tcm = @import("internal/tcm.zig");
pub const cpu_ocd = @import("internal/cpu_ocd.zig");
pub const periph_dma = @import("internal/periph_dma.zig");
pub const faci = @import("internal/faci.zig");
pub const sci_classic = @import("internal/sci_classic.zig");
pub const adc12 = @import("internal/adc12.zig");
pub const etherc0 = @import("internal/etherc0.zig");
pub const tfu = @import("internal/tfu.zig");
pub const fcache = @import("internal/fcache.zig");
