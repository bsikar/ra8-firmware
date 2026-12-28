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
    pub const priv_ra8_rmac_phy_internal_speed_ok = eth_api.priv_ra8_rmac_phy_internal_speed_ok;
    const impl = @import("internal/eth.zig");
    const rmac_impl = @import("internal/rmac.zig");
    const etha_impl = @import("internal/etha_life.zig");
    pub const Cfg = impl.Cfg;
    pub const Link = impl.Link;
    pub const Stats = impl.Stats;
    pub const RmacConfig = rmac_impl.Config;
    pub const EthaConfig = etha_impl.Config;
    pub const EventFn = *const fn (ctx: ?*anyopaque, event: u32) callconv(.c) void;
};

pub const glcdc = struct {
    const impl = @import("internal/glcdc.zig");
    pub const Timing = impl.Timing;
    pub const Config = impl.Config;
};

pub const pdm = struct {
    const impl = @import("internal/pdm.zig");
    pub const Config = impl.Config;
    pub const StreamFn = *const fn (ctx: ?*anyopaque, samples: [*]const i32, count: u32) callconv(.c) void;
};

pub const sau = struct {
    const impl = @import("internal/sau.zig");
    pub const Region = impl.Region;
    pub const Cfg = impl.Cfg;
};

pub const abi = struct {
    pub inline fn ra8_dma_dispatch_complete(_p0: u8) void {
        const target = @import("dma.zig").ra8_dma_dispatch_complete;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, _p0));
    }
    pub inline fn ra8_dma_channel_is_busy(_p0: u8, _p1: ?*bool) u16 {
        const target = @import("dma.zig").ra8_dma_channel_is_busy;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_dma_release(_p0: u8) u16 {
        const target = @import("dma.zig").ra8_dma_release;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_dma_request(_p0: ?*const anyopaque, _p1: ?*u8) Err {
        const target = @import("dma.zig").ra8_dma_request;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_dma_deinit() Err {
        const target = @import("dma.zig").ra8_dma_deinit;
        return hal_common.coerceRet(Err, target());
    }
    // CGC / MSTP / ISR / PFS / GPIO
    pub inline fn ra8_cgc_init() Err {
        const target = @import("cgc.zig").ra8_cgc_init;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_cgc_get_clock_hz(_p0: u8, _p1: ?*u32) Err {
        const target = @import("cgc.zig").ra8_cgc_get_clock_hz;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_cgc_eswclk_init() Err {
        const target = @import("cgc_eswclk.zig").ra8_cgc_eswclk_init;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_cgc_eswclk_hz(_p0: ?*u32) Err {
        const target = @import("cgc_eswclk.zig").ra8_cgc_eswclk_hz;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_mstp_init() Err {
        const target = @import("mstp.zig").ra8_mstp_init;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_mstp_enable(_p0: u16) Err {
        const target = @import("mstp.zig").ra8_mstp_enable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_mstp_disable(_p0: u16) Err {
        const target = @import("mstp.zig").ra8_mstp_disable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_isr_globals_enable() void {
        const target = @import("isr_globals.zig").ra8_isr_globals_enable;
        target();
    }
    pub inline fn ra8_isr_globals_disable() void {
        const target = @import("isr_globals.zig").ra8_isr_globals_disable;
        target();
    }
    pub inline fn ra8_rtc_init() Err {
        return direct.ra8_rtc_init();
    }
    pub inline fn ra8_rtc_deinit() Err {
        const target = @import("rtc_events.zig").ra8_rtc_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_rtc_set(dt: ?*const anyopaque) Err {
        return direct.ra8_rtc_set(dt);
    }
    pub inline fn ra8_rtc_get(out: ?*anyopaque) Err {
        return direct.ra8_rtc_get(out);
    }
    pub inline fn ra8_rtc_set_alarm(alarm: ?*const anyopaque) Err {
        return direct.ra8_rtc_set_alarm(alarm);
    }
    pub inline fn ra8_rtc_set_irq_enable(_p0: u8) Err {
        const target = @import("rtc_events.zig").ra8_rtc_set_irq_enable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_npu_init() Err {
        const target = @import("npu.zig").ra8_npu_init;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_npu_deinit() Err {
        const target = @import("npu.zig").ra8_npu_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_npu_reset() Err {
        const target = @import("npu.zig").ra8_npu_reset;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_npu_read_id(_p0: ?*u32) Err {
        const target = @import("npu.zig").ra8_npu_read_id;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_npu_submit(_p0: ?*const anyopaque) Err {
        const target = @import("npu.zig").ra8_npu_submit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_npu_run() Err {
        const target = @import("npu.zig").ra8_npu_run;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_npu_wait() Err {
        const target = @import("npu.zig").ra8_npu_wait;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_sdcard_init(_p0: ?*const anyopaque) Err {
        const target = @import("sdcard.zig").ra8_sdcard_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_sdcard_read_blocks(_p0: u32, _p1: ?[*]u8, _p2: u32) Err {
        const target = @import("sdcard.zig").ra8_sdcard_read_blocks;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_sdcard_write_blocks(_p0: u32, _p1: ?[*]const u8, _p2: u32) Err {
        const target = @import("sdcard.zig").ra8_sdcard_write_blocks;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_sdcard_get_capacity(_p0: ?*u32) Err {
        const target = @import("sdcard.zig").ra8_sdcard_get_capacity;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_flash_init(_p0: ?*const anyopaque) Err {
        const target = @import("flash.zig").ra8_flash_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_reset_init() Err {
        const target = @import("reset.zig").ra8_reset_init;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_reset_get_cause(_p0: ?*u8) Err {
        const target = @import("reset.zig").ra8_reset_get_cause;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_wdt_refresh_for(which: u8) Err {
        return direct.ra8_wdt_refresh_for(which);
    }
    pub inline fn fw_audio_source_pdm_init(_p0: ?*anyopaque, _p1: ?*anyopaque, _p2: ?*const anyopaque) Err {
        const target = @import("audio_source_pdm.zig").fw_audio_source_pdm_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn fw_camera_source_ceu_init(_p0: ?*anyopaque, _p1: ?*anyopaque, _p2: ?*const anyopaque) Err {
        const target = @import("camera_source_ceu.zig").fw_camera_source_ceu_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn fw_camera_ov5640_open(_p0: ?*anyopaque, _p1: ?*anyopaque, _p2: ?*anyopaque, _p3: u8, _p4: ?*const anyopaque) Err {
        const target = @import("camera_ov5640_open.zig").fw_camera_ov5640_open;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: ?[*:0]const u8) Err {
        return direct.ra8_pfs_route_peripheral(pin, psel, owner);
    }
    pub inline fn ra8_pfs_set_drive_strength(pin: u16, dscr: u8) Err {
        return direct.ra8_pfs_set_drive_strength(pin, dscr);
    }
    pub inline fn ra8_pin_interface_default() *const pfs.PinInterface {
        return direct.ra8_pin_interface_default();
    }
    pub inline fn ra8_gpio_output_init(pin: u16, init_level: u8) Err {
        return direct.ra8_gpio_output_init(pin, init_level);
    }
    pub inline fn ra8_gpio_input_init(pin: u16, pull: u8) Err {
        return direct.ra8_gpio_input_init(pin, pull);
    }
    pub inline fn ra8_gpio_write(pin: u16, level: u8) Err {
        return direct.ra8_gpio_write(pin, level);
    }
    pub inline fn ra8_gpio_read(pin: u16, out_level: ?*u8) Err {
        return direct.ra8_gpio_read(pin, out_level);
    }
    pub inline fn ra8_gpio_toggle(pin: u16) Err {
        return direct.ra8_gpio_toggle(pin);
    }
    pub inline fn ra8_gpio_release(pin: u16) Err {
        return direct.ra8_gpio_release(pin);
    }

    // DMAC
    pub inline fn ra8_dmac_start_block(_p0: u8, _p1: *const dmac.Config) Err {
        const target = @import("dmac.zig").ra8_dmac_start_block;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_dmac_software_trigger(_p0: u8) Err {
        const target = @import("dmac.zig").ra8_dmac_software_trigger;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_dmac_wait_idle(_p0: u8, _p1: u32) Err {
        const target = @import("dmac.zig").ra8_dmac_wait_idle;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_dmac_stop(_p0: u8) Err {
        const target = @import("dmac.zig").ra8_dmac_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }

    // GPT
    pub inline fn ra8_gpt_init(_p0: u8, _p1: *const gpt.Cfg) Err {
        const target = @import("gpt.zig").ra8_gpt_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_gpt_deinit(_p0: u8) Err {
        const target = @import("gpt.zig").ra8_gpt_deinit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_gpt_start(_p0: u8) Err {
        const target = @import("gpt.zig").ra8_gpt_start;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_gpt_stop(_p0: u8) Err {
        const target = @import("gpt.zig").ra8_gpt_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_gpt_read(_p0: u8, _p1: ?*u32) Err {
        const target = @import("gpt.zig").ra8_gpt_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_gpt_period_set(_p0: u8, _p1: u32) Err {
        const target = @import("gpt.zig").ra8_gpt_period_set;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_gpt_set_duty(_p0: u8, _p1: u8, _p2: u32) Err {
        const target = @import("gpt.zig").ra8_gpt_set_duty;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_gpt_duty_cycle_set(_p0: u8, _p1: u8, _p2: u32) Err {
        const target = @import("gpt.zig").ra8_gpt_duty_cycle_set;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_gpt_pwm_pin_configure(_p0: u8, _p1: u8, _p2: *const gpt.PinCfg) Err {
        const target = @import("gpt.zig").ra8_gpt_pwm_pin_configure;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_gpt_get_status(_p0: u8, _p1: *u32) Err {
        const target = @import("gpt.zig").ra8_gpt_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_gpt_clear_status(_p0: u8, _p1: u32) Err {
        const target = @import("gpt.zig").ra8_gpt_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_gpt_capture_configure(_p0: u8, _p1: u8, _p2: u32) Err {
        const target = @import("gpt.zig").ra8_gpt_capture_configure;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_gpt_capture_read(_p0: u8, _p1: u8, _p2: ?*u32) Err {
        const target = @import("gpt.zig").ra8_gpt_capture_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }

    // I2C / SPI / SCI / SCI_SPI
    pub inline fn ra8_i2c_init(_p0: u8, _p1: *const i2c.Cfg) Err {
        const target = @import("i2c_config.zig").ra8_i2c_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_i2c_deinit(_p0: u8) Err {
        const target = @import("i2c_config.zig").ra8_i2c_deinit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_i2c_write(_p0: u8, _p1: u8, _p2: ?[*]const u8, _p3: u32, _p4: bool) Err {
        const target = @import("i2c_xfer.zig").ra8_i2c_write;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_i2c_read(_p0: u8, _p1: u8, _p2: ?[*]u8, _p3: u32) Err {
        const target = @import("i2c_xfer.zig").ra8_i2c_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_spi_init(channel: u8, cfg: *const spi.Cfg) Err {
        return direct.ra8_spi_init(channel, cfg);
    }
    pub inline fn ra8_spi_deinit(channel: u8) Err {
        return direct.ra8_spi_deinit(channel);
    }
    pub inline fn ra8_spi_write(channel: u8, tx: ?*const anyopaque, len: u32, bit_width: u8) Err {
        return direct.ra8_spi_write(channel, tx, len, bit_width);
    }
    pub inline fn ra8_spi_write_read(channel: u8, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, bit_width: u8) Err {
        return direct.ra8_spi_write_read(channel, tx, rx, len, bit_width);
    }
    pub inline fn ra8_sci_init(_p0: u8, _p1: *const sci.Cfg) Err {
        const target = @import("sci.zig").ra8_sci_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_sci_deinit(channel: u8) Err {
        return direct.ra8_sci_deinit(channel);
    }
    pub inline fn ra8_sci_write_polling(_p0: u8, _p1: ?[*]const u8, _p2: u32) Err {
        const target = @import("sci.zig").ra8_sci_write_polling;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_sci_getc_polling(_p0: u8, _p1: ?*u8) Err {
        const target = @import("sci.zig").ra8_sci_getc_polling;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_sci_flush(_p0: u8) Err {
        const target = @import("sci.zig").ra8_sci_flush;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_sci_spi_init(channel: u8, cfg: ?*const sci_spi.Cfg) Err {
        return direct.ra8_sci_spi_init(channel, cfg);
    }
    pub inline fn ra8_sci_spi_set_clock(channel: u8, baud_hz: u32, pclk_hz: u32) Err {
        return direct.ra8_sci_spi_set_clock(channel, baud_hz, pclk_hz);
    }
    pub inline fn ra8_sci_spi_xfer(channel: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) Err {
        return direct.ra8_sci_spi_xfer(channel, tx, rx, len);
    }

    // RSIP / Flash / SAU / SRAM
    pub inline fn ra8_rsip_get_backend(_p0: u8) u8 {
        const target = @import("rsip.zig").ra8_rsip_get_backend;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u8, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_trng_read(_p0: ?[*]u8, _p1: u32) Err {
        const target = @import("rsip.zig").ra8_rsip_trng_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rsip_sha256(_p0: ?[*]const u8, _p1: u32, _p2: ?[*]u8) Err {
        const target = @import("rsip.zig").ra8_rsip_sha256;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_flash_extra_mram_write(_p0: u32, _p1: [*]const u8, _p2: u32) Err {
        const target = @import("flash.zig").ra8_flash_extra_mram_write;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_flash_arc_read(_p0: u8, _p1: ?*u32) Err {
        const target = @import("flash.zig").ra8_flash_arc_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_flash_arc_increment(_p0: u8) Err {
        const target = @import("flash.zig").ra8_flash_arc_increment;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_sau_configure(cfg: *const sau.Cfg) Err {
        return direct.ra8_sau_configure(cfg);
    }
    pub inline fn ra8_sau_region_count() u8 {
        return direct.ra8_sau_region_count();
    }
    pub inline fn ra8_sram_set_boundary(_p0: u8, _p1: u32) Err {
        const target = @import("sram_security.zig").ra8_sram_set_boundary;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }

    // ETH / GLCDC / PDM
    pub inline fn ra8_eth_init() Err {
        const target = @import("eth_core.zig").ra8_eth_init;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_eth_open(_p0: ?*const eth.Cfg) Err {
        const target = @import("eth_core.zig").ra8_eth_open;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_eth_close() Err {
        const target = @import("eth_core.zig").ra8_eth_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_eth_write(_p0: [*]const u8, _p1: u32) Err {
        const target = @import("eth_core.zig").ra8_eth_write;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_eth_read(_p0: [*]u8, _p1: u32, _p2: *u32) Err {
        const target = @import("eth_core.zig").ra8_eth_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_eth_deinit() Err {
        const target = @import("eth_core.zig").ra8_eth_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_eth_attach_handler(_p0: ?eth.EventFn, _p1: ?*anyopaque) void {
        const target = @import("eth_core.zig").ra8_eth_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1));
    }
    pub inline fn ra8_eth_link_status(_p0: *eth.Link) Err {
        const target = @import("eth_link.zig").ra8_eth_link_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub const ra8_eth_coma_bringup = eth_api.coma.ra8_eth_coma_bringup;
    pub inline fn ra8_eth_rgmii_select(_p0: u8) Err {
        const target = @import("eth.zig").ra8_eth_rgmii_select;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_etha_init(port: u8, cfg: *const eth.EthaConfig) Err {
        return etha.ra8_etha_init(port, @ptrCast(cfg));
    }
    pub const ra8_etha_set_mode = etha.ra8_etha_set_mode;
    pub inline fn ra8_rmac_init(_p0: u8, _p1: *const eth.RmacConfig) Err {
        const target = @import("rmac.zig").ra8_rmac_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rmac_mdio_c22_read(_p0: u8, _p1: u8, _p2: u8, _p3: *u16) Err {
        const target = @import("rmac.zig").ra8_rmac_mdio_c22_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_rmac_mdio_c22_write(_p0: u8, _p1: u8, _p2: u8, _p3: u16) Err {
        const target = @import("rmac.zig").ra8_rmac_mdio_c22_write;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_glcdc_set_background_color(argb: u32) Err {
        return direct.ra8_glcdc_set_background_color(argb);
    }
    pub inline fn ra8_glcdc_start(_p0: bool) Err {
        const target = @import("glcdc.zig").ra8_glcdc_start;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_pdm_init() Err {
        const target = @import("pdm.zig").ra8_pdm_init;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_pdm_deinit() Err {
        const target = @import("pdm.zig").ra8_pdm_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_pdm_configure(_p0: u8, _p1: *const pdm.Config) Err {
        const target = @import("pdm.zig").ra8_pdm_configure;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_pdm_start(_p0: u8) Err {
        const target = @import("pdm.zig").ra8_pdm_start;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_pdm_read_enable(_p0: u8) Err {
        const target = @import("pdm.zig").ra8_pdm_read_enable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_pdm_read(_p0: u8, _p1: ?[*]i32, _p2: u32, _p3: ?*u32) Err {
        const target = @import("pdm.zig").ra8_pdm_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_pdm_stream_enable(_p0: u8, _p1: ?pdm.StreamFn, _p2: ?*anyopaque, _p3: u8) Err {
        const target = @import("pdm.zig").ra8_pdm_stream_enable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_pdm_stop(_p0: u8) Err {
        const target = @import("pdm.zig").ra8_pdm_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }

    // Cache / HW / SCB / Flash / USB / Display / Sensors / Security / Dual-core
    pub const ra8_cache_dcache_clean_by_addr = sys.cache.ra8_cache_dcache_clean_by_addr;
    pub const ra8_cache_dcache_invalidate_by_addr = sys.cache.ra8_cache_dcache_invalidate_by_addr;
    pub const ra8_cache_dcache_clean_invalidate_by_addr = sys.cache.ra8_cache_dcache_clean_invalidate_by_addr;
    pub extern fn ra8_hw_dsb() callconv(.c) void;
    pub extern fn ra8_hw_isb() callconv(.c) void;
    pub extern fn ra8_scb_set_vtor(base: usize) callconv(.c) void;
    pub inline fn ra8_flash_open(cfg: ?*const anyopaque) Err {
        return direct.ra8_flash_open(cfg);
    }
    pub inline fn ra8_flash_set_window(_p0: usize, _p1: usize) Err {
        const target = @import("flash_irq.zig").ra8_flash_set_window;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_flash_write_block(_p0: u32, _p1: [*]const u8, _p2: u32, _p3: u8) Err {
        const target = @import("flash.zig").ra8_flash_write_block;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_usb_host_init(_p0: u8) Err {
        const target = @import("usb_irq.zig").ra8_usb_host_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_host_deinit(_p0: u8) Err {
        const target = @import("usb_irq.zig").ra8_usb_host_deinit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_host_bus_reset(_p0: u8, _p1: bool) Err {
        const target = @import("usb_irq.zig").ra8_usb_host_bus_reset;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_host_set_uact(_p0: u8, _p1: bool) Err {
        const target = @import("usb_irq.zig").ra8_usb_host_set_uact;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_host_set_target(_p0: u8, _p1: u8) Err {
        const target = @import("usb_host_bulk.zig").ra8_usb_host_set_target;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_host_line_state(_p0: u8) Err {
        const target = @import("usb_host_bulk.zig").ra8_usb_host_line_state;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_host_control_xfer(_p0: u8, _p1: ?*const anyopaque, _p2: ?[*]u8, _p3: u16, _p4: ?*u16) Err {
        const target = @import("usb_host_ctrl.zig").ra8_usb_host_control_xfer;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_usb_device_init(_p0: u8) Err {
        const target = @import("usb_device.zig").ra8_usb_device_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_device_deinit(_p0: u8) Err {
        const target = @import("usb_device.zig").ra8_usb_device_deinit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_device_attach(_p0: u8, _p1: bool) Err {
        const target = @import("usb_device.zig").ra8_usb_device_attach;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_attach_handler(_p0: u8, _p1: ?*const anyopaque, _p2: ?*anyopaque) void {
        const target = @import("usb_irq.zig").ra8_usb_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2));
    }
    pub inline fn ra8_usb_dispatch(_p0: u8) void {
        const target = @import("usb_irq.zig").ra8_usb_dispatch;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, _p0));
    }
    pub inline fn ra8_usb_intsts0_snapshot(_p0: u8) u16 {
        const target = @import("usb_irq.zig").ra8_usb_intsts0_snapshot;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_clear_status(_p0: u8, _p1: u16) Err {
        const target = @import("usb_device.zig").ra8_usb_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_device_busreset_rearm(_p0: u8) Err {
        const target = @import("usb_device.zig").ra8_usb_device_busreset_rearm;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_configure_endpoint(_p0: u8, _p1: u8, _p2: u8, _p3: u8, _p4: u8, _p5: u16) Err {
        const target = @import("usb_device.zig").ra8_usb_configure_endpoint;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
    }
    pub inline fn ra8_usb_stall_endpoint(_p0: u8, _p1: u8) Err {
        const target = @import("usb_device.zig").ra8_usb_stall_endpoint;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_queue_in(_p0: u8, _p1: u8, _p2: ?[*]const u8, _p3: u16) Err {
        const target = @import("usb_xfer.zig").ra8_usb_queue_in;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_usb_queue_out(_p0: u8, _p1: u8, _p2: [*]u8, _p3: *u16, _p4: bool) Err {
        const target = @import("usb_xfer.zig").ra8_usb_queue_out;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_usb_rearm_out_pipe(_p0: u8, _p1: u8) Err {
        const target = @import("usb_xfer.zig").ra8_usb_rearm_out_pipe;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_park_out_pipe(_p0: u8, _p1: u8) Err {
        const target = @import("usb_xfer.zig").ra8_usb_park_out_pipe;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_read_setup_unconditional(_p0: u8, _p1: *usb.Setup) Err {
        const target = @import("usb_xfer.zig").ra8_usb_read_setup_unconditional;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_control_response(_p0: u8, _p1: bool) Err {
        const target = @import("usb_xfer.zig").ra8_usb_control_response;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_dcp_in_data(_p0: u8, _p1: ?[*]const u8, _p2: u16) Err {
        const target = @import("usb_xfer.zig").ra8_usb_dcp_in_data;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_usb_dcp_out_arm(_p0: u8) Err {
        const target = @import("usb_host_ctrl.zig").ra8_usb_dcp_out_arm;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_dcp_out_read(_p0: u8, _p1: [*]u8, _p2: u16, _p3: *u16) Err {
        const target = @import("usb_host_ctrl.zig").ra8_usb_dcp_out_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_epaper_init(cfg: ?*const anyopaque) Err {
        return epaper.ra8_epaper_init(@ptrCast(@alignCast(cfg)));
    }
    pub inline fn ra8_epaper_image_bytes(area: ?*const anyopaque, pf: u8, out_bytes: *usize) Err {
        return epaper.ra8_epaper_image_bytes(@ptrCast(@alignCast(area)), pf, out_bytes);
    }
    pub inline fn ra8_epaper_load_image(area: ?*const anyopaque, buf: ?[*]const u8, buf_len: usize, pf: u8, endian: u8) Err {
        return epaper.ra8_epaper_load_image(@ptrCast(@alignCast(area)), buf, buf_len, pf, endian);
    }
    pub inline fn ra8_epaper_display_area(area: ?*const anyopaque, waveform: u8) Err {
        return epaper.ra8_epaper_display_area(@ptrCast(@alignCast(area)), waveform);
    }
    pub const ra8_epaper_sleep = epaper.ra8_epaper_sleep;
    pub inline fn ra8_glcdc_init(_p0: ?*const anyopaque) Err {
        const target = @import("glcdc.zig").ra8_glcdc_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_glcdc_layer1_show(fb_addr: usize) Err {
        return direct.ra8_glcdc_layer1_show(fb_addr);
    }
    pub inline fn ra8_glcdc_deinit() Err {
        const target = @import("glcdc.zig").ra8_glcdc_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_ceu_init(_p0: ?*const anyopaque) Err {
        const target = @import("ceu.zig").ra8_ceu_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_deinit() Err {
        const target = @import("ceu.zig").ra8_ceu_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_ceu_reset() Err {
        const target = @import("ceu.zig").ra8_ceu_reset;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_ceu_clear_status(_p0: u32) Err {
        const target = @import("ceu.zig").ra8_ceu_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_status_snapshot(_p0: ?*anyopaque) Err {
        const target = @import("ceu.zig").ra8_ceu_status_snapshot;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_capture_start_ex(_p0: ?*const anyopaque) Err {
        const target = @import("ceu.zig").ra8_ceu_capture_start_ex;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_wdt_init(cfg: ?*const anyopaque) Err {
        return direct.ra8_wdt_init(cfg);
    }
    pub inline fn ra8_wdt_refresh_deferred() void {
        direct.ra8_wdt_refresh_deferred();
    }
    pub inline fn ra8_rsip_aes128_install_plain(_p0: ?[*]const u8, _p1: ?*anyopaque) Err {
        const target = @import("rsip_cipher.zig").ra8_rsip_aes128_install_plain;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rsip_aes256_install_plain(_p0: ?[*]const u8, _p1: ?*anyopaque) Err {
        const target = @import("rsip_cipher.zig").ra8_rsip_aes256_install_plain;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rsip_aes_gcm(_p0: ?*const anyopaque, _p1: u8, _p2: ?[*]const u8, _p3: ?[*]const u8, _p4: u32, _p5: ?[*]const u8, _p6: ?[*]u8, _p7: u32, _p8: ?[*]u8) Err {
        const target = @import("rsip_cipher.zig").ra8_rsip_aes_gcm;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5), hal_common.coerceArg(P[6].?, _p6), hal_common.coerceArg(P[7].?, _p7), hal_common.coerceArg(P[8].?, _p8)));
    }
    pub inline fn ra8_rsip_chacha20_install_plain(_p0: ?[*]const u8, _p1: ?*anyopaque) Err {
        const target = @import("rsip_cipher.zig").ra8_rsip_chacha20_install_plain;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rsip_chacha20_poly1305(_p0: ?*const anyopaque, _p1: u8, _p2: ?[*]const u8, _p3: ?[*]const u8, _p4: u32, _p5: ?[*]const u8, _p6: ?[*]u8, _p7: u32, _p8: ?[*]u8) Err {
        const target = @import("rsip_cipher.zig").ra8_rsip_chacha20_poly1305;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5), hal_common.coerceArg(P[6].?, _p6), hal_common.coerceArg(P[7].?, _p7), hal_common.coerceArg(P[8].?, _p8)));
    }
    pub inline fn ra8_pwr_init() Err {
        return direct.ra8_pwr_init();
    }
    pub inline fn ra8_isr_init() Err {
        const target = @import("isr.zig").ra8_isr_init;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_isr_register(_p0: u16, _p1: ?*const anyopaque, _p2: ?*anyopaque, _p3: u8, _p4: ?*u16) Err {
        const target = @import("isr.zig").ra8_isr_register;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_isr_lookup_slot(_p0: u16, _p1: *u16) Err {
        const target = @import("isr.zig").ra8_isr_lookup_slot;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_dma_init() Err {
        const target = @import("dma.zig").ra8_dma_init;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_cgc_pll2_enable(_p0: u8, _p1: u8, _p2: u8) Err {
        const target = @import("cgc_usb.zig").ra8_cgc_pll2_enable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_cgc_usbfs_clock_enable() Err {
        const target = @import("cgc_usb.zig").ra8_cgc_usbfs_clock_enable;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_cgc_usbhs_pll_enable() Err {
        const target = @import("cgc_usb.zig").ra8_cgc_usbhs_pll_enable;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_cpu1_release(_p0: ?*anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("dual_core.zig").ra8_cpu1_release;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ipc_init(_p0: ?*const anyopaque) Err {
        const target = @import("ipc.zig").ra8_ipc_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ipc_attach_event_handler(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: ?*anyopaque) Err {
        const target = @import("ipc.zig").ra8_ipc_attach_event_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_ipc_install_isr(_p0: u8, _p1: u8) Err {
        const target = @import("ipc.zig").ra8_ipc_install_isr;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ipc_send_event(_p0: u8, _p1: u8) Err {
        const target = @import("ipc.zig").ra8_ipc_send_event;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_lpm_prcr_unlock() Err {
        return direct.ra8_lpm_prcr_unlock();
    }
    pub inline fn ra8_lpm_prcr_relock() Err {
        return direct.ra8_lpm_prcr_relock();
    }
    pub inline fn ra8_lpm_init(cfg: ?*const anyopaque) Err {
        return direct.ra8_lpm_init(cfg);
    }
    pub inline fn ra8_lpm_ulpt_wake_prepare(cb: ?*const anyopaque, ctx: ?*anyopaque, isr_prio: u8) Err {
        return direct.ra8_lpm_ulpt_wake_prepare(cb, ctx, isr_prio);
    }
    pub inline fn ra8_lpm_ulpt_ms_to_ticks(period_ms: u32, out_ticks: *u32) Err {
        return direct.ra8_lpm_ulpt_ms_to_ticks(period_ms, out_ticks);
    }
    pub inline fn ra8_lpm_ulpt_standby_ticks(ticks: u32) Err {
        return direct.ra8_lpm_ulpt_standby_ticks(ticks);
    }
    pub inline fn ra8_lpm_ulpt_wake_disarm() Err {
        return direct.ra8_lpm_ulpt_wake_disarm();
    }
    pub inline fn ra8_lpm_set_clock_stop(clock: u8, stop: bool) Err {
        return direct.ra8_lpm_set_clock_stop(clock, stop);
    }
    pub inline fn ra8_lpm_enter_sleep(mode: u8) Err {
        return direct.ra8_lpm_enter_sleep(mode);
    }
    pub inline fn ra8_drw_init(_p0: ?*const anyopaque) Err {
        const target = @import("drw.zig").ra8_drw_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_fill_rect(_p0: ?*const anyopaque) Err {
        const target = @import("drw.zig").ra8_drw_fill_rect;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_wait_idle(_p0: u32) Err {
        const target = @import("drw.zig").ra8_drw_wait_idle;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_deinit() Err {
        const target = @import("drw.zig").ra8_drw_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_adc_init() Err {
        const target = @import("adc.zig").ra8_adc_init;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_adc_read_channel(_p0: u8, _p1: *u16) Err {
        const target = @import("adc.zig").ra8_adc_read_channel;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_dac_b_init() Err {
        const target = @import("dac_b.zig").ra8_dac_b_init;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_dac_b_write(_p0: u8, _p1: u16) Err {
        const target = @import("dac_b.zig").ra8_dac_b_write;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_acmphs_init() Err {
        const target = @import("acmphs.zig").ra8_acmphs_init;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_acmphs_read_output(_p0: u8, _p1: *u8) Err {
        const target = @import("acmphs.zig").ra8_acmphs_read_output;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_crc_init(poly: u8) Err {
        return direct.ra8_crc_init(poly);
    }
    pub inline fn ra8_crc_compute(data: [*]const u8, len: u32, out_crc: *u32) Err {
        return direct.ra8_crc_compute(data, len, out_crc);
    }
    pub inline fn ra8_sdramc_init() Err {
        return direct.ra8_sdramc_init();
    }
    pub inline fn ra8_xspi_init(_p0: u8, _p1: u32) Err {
        const target = @import("xspi_init.zig").ra8_xspi_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_xspi_flash_read(instance: u8, flash_off: u32, dst: ?[*]u8, len: u32) Err {
        return direct.ra8_xspi_flash_read(instance, flash_off, dst, len);
    }
    pub inline fn ra8_xspi_flash_program(instance: u8, flash_off: u32, data: ?[*]const u8, len: u32) Err {
        return direct.ra8_xspi_flash_program(instance, flash_off, data, len);
    }
    pub inline fn ra8_xspi_flash_erase_sector(instance: u8, flash_off: u32) Err {
        return direct.ra8_xspi_flash_erase_sector(instance, flash_off);
    }
    pub inline fn ra8_xspi_software_reset(instance: u8, cmd_bytes: u8) Err {
        return direct.ra8_xspi_software_reset(instance, cmd_bytes);
    }
    pub inline fn ra8_xspi_flash_read_id(instance: u8, out_id: *u32) Err {
        return direct.ra8_xspi_flash_read_id(instance, out_id);
    }
    pub inline fn ra8_xspi_get_status(_p0: u8, _p1: ?*u32) Err {
        const target = @import("xspi_events.zig").ra8_xspi_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_sci_putc_polling(_p0: u8, _p1: u8) Err {
        const target = @import("sci.zig").ra8_sci_putc_polling;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_i3c_init(_p0: u8, _p1: ?*const anyopaque) Err {
        const target = @import("i3c_life.zig").ra8_i3c_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_i3c_write(_p0: u8, _p1: u8, _p2: ?[*]const u8, _p3: u32, _p4: bool) Err {
        const target = @import("i3c_xfer.zig").ra8_i3c_write;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_i3c_read(_p0: u8, _p1: u8, _p2: ?[*]u8, _p3: u32, _p4: bool) Err {
        const target = @import("i3c_xfer.zig").ra8_i3c_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) Err {
        return direct.ra8_spi_xfer8(channel, tx, rx);
    }
    pub inline fn ra8_spi_read(channel: u8, rx: ?*anyopaque, len: u32, bit_width: u8) Err {
        return direct.ra8_spi_read(channel, rx, len, bit_width);
    }
    pub inline fn ra8_touch_open(_p0: ?*const anyopaque) Err {
        const target = @import("touch.zig").ra8_touch_open;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_touch_read(_p0: ?*anyopaque, _p1: u8, _p2: *u8) Err {
        const target = @import("touch.zig").ra8_touch_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_mpc_set_open_drain(port: u8, pin_index: u8, enable: bool) Err {
        return direct.ra8_mpc_set_open_drain(port, pin_index, enable);
    }
    pub inline fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: ?*const anyopaque) Err {
        return direct.ra8_icu_configure_irq_pin(irq_num, cfg);
    }
    pub inline fn ra8_mipi_phy_init(_p0: ?*const anyopaque) Err {
        const target = @import("mipi_phy.zig").ra8_mipi_phy_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_mipi_dsi_init(_p0: ?*const anyopaque) Err {
        const target = @import("mipi_dsi_lifecycle.zig").ra8_mipi_dsi_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_mipi_dsi_hs_clock_start() Err {
        const target = @import("mipi_dsi_lanes.zig").ra8_mipi_dsi_hs_clock_start;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_ssie_init(_p0: u8, _p1: ?*const anyopaque) Err {
        const target = @import("ssie.zig").ra8_ssie_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ssie_write_buffer(_p0: u8, _p1: ?*const anyopaque, _p2: u16, _p3: *u16) Err {
        const target = @import("ssie.zig").ra8_ssie_write_buffer;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
};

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
