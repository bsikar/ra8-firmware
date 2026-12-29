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

pub const FakeMmioHooks = hal_common.FakeMmioHooks;
pub const setFakeMmioHooks = hal_common.setFakeMmioHooks;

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
    pub inline fn ceuWaitForFrame(_p0: ?*anyopaque, _p1: ?*u32) Err {
        const target = @import("camera_source_ceu.zig").waitForFrameCeu;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), _p1));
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
    pub inline fn ra8_gpt_init(_p0: u8, _p1: ?*const gpt.Cfg) Err {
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
    pub inline fn ra8_i2c_init(_p0: u8, _p1: ?*const anyopaque) Err {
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
    pub inline fn ra8_spi_init(channel: u8, cfg: ?*const anyopaque) Err {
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
    pub inline fn ra8_sci_init(_p0: u8, _p1: ?*const sci.Cfg) Err {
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
    pub inline fn ra8_sci_spi_init(channel: u8, cfg: ?*const anyopaque) Err {
        return direct.ra8_sci_spi_init(channel, cfg);
    }
    pub inline fn ra8_sci_spi_set_clock(channel: u8, baud_hz: u32, pclk_hz: u32) Err {
        return direct.ra8_sci_spi_set_clock(channel, baud_hz, pclk_hz);
    }
    pub inline fn ra8_sci_spi_xfer(channel: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) Err {
        return direct.ra8_sci_spi_xfer(channel, tx, rx, len);
    }
    pub inline fn ra8_sci_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) Err {
        return @import("sci_spi.zig").ra8_sci_spi_xfer8(channel, tx, rx);
    }
    pub inline fn ra8_spi_set_clock(channel: u8, baud_hz: u32, pclka_hz: u32) Err {
        return @import("spi_b_clock.zig").ra8_spi_set_clock(channel, baud_hz, pclka_hz);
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
    pub inline fn ra8_flash_extra_mram_write(_p0: u32, _p1: ?[*]const u8, _p2: u32) Err {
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
    pub inline fn ra8_eth_write(_p0: ?[*]const u8, _p1: u32) Err {
        const target = @import("eth_core.zig").ra8_eth_write;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_eth_read(_p0: ?[*]u8, _p1: u32, _p2: ?*u32) Err {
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
    pub inline fn ra8_eth_link_status(_p0: ?*eth.Link) Err {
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
    pub inline fn ra8_rmac_init(_p0: u8, _p1: ?*const eth.RmacConfig) Err {
        const target = @import("rmac.zig").ra8_rmac_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rmac_mdio_c22_read(_p0: u8, _p1: u8, _p2: u8, _p3: ?*u16) Err {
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
    pub inline fn ra8_pdm_configure(_p0: u8, _p1: ?*const pdm.Config) Err {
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
    // FPU probe & Ethos-U driver shim
    pub inline fn ra8_fpu_dp_madd(a: f64, b: f64, c: f64) f64 {
        return @import("fpu_probe.zig").ra8_fpu_dp_madd(a, b, c);
    }
    pub inline fn ethosu_reserve_driver() ?*anyopaque {
        return @ptrCast(@import("ethosu.zig").ethosu_reserve_driver());
    }
    pub inline fn ethosu_invoke_v3(
        drv: ?*anyopaque,
        custom_data_ptr: ?*const anyopaque,
        custom_data_size: i32,
        base_addr: ?[*]const u64,
        base_addr_size: ?[*]const usize,
        num_base_addr: i32,
        pmu_events: ?*anyopaque,
    ) i32 {
        const target = @import("ethosu.zig").ethosu_invoke_v3;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return target(
            hal_common.coerceArg(P[0].?, drv),
            hal_common.coerceArg(P[1].?, custom_data_ptr),
            custom_data_size,
            base_addr,
            base_addr_size,
            num_base_addr,
            pmu_events,
        );
    }
    pub inline fn ethosu_release_driver(drv: ?*anyopaque) void {
        const target = @import("ethosu.zig").ethosu_release_driver;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, drv));
    }

    pub const ra8_cache_dcache_invalidate_all = sys.cache.ra8_cache_dcache_invalidate_all;
    pub const ra8_cache_icache_enable = sys.cache.ra8_cache_icache_enable;
    pub const ra8_cache_dcache_enable = sys.cache.ra8_cache_dcache_enable;
    pub const ra8_cache_dcache_clean_by_addr = sys.cache.ra8_cache_dcache_clean_by_addr;
    pub const ra8_cache_dcache_invalidate_by_addr = sys.cache.ra8_cache_dcache_invalidate_by_addr;
    pub const ra8_cache_dcache_clean_invalidate_by_addr = sys.cache.ra8_cache_dcache_clean_invalidate_by_addr;
    pub const ra8_hw_dsb = hal_common.dsb;
    pub const ra8_hw_isb = hal_common.isb;
    pub const ra8_scb_set_vtor = hal_common.scbSetVtor;
    pub inline fn ra8_flash_open(cfg: ?*const anyopaque) Err {
        return direct.ra8_flash_open(cfg);
    }
    pub inline fn ra8_flash_set_window(_p0: usize, _p1: usize) Err {
        const target = @import("flash_irq.zig").ra8_flash_set_window;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_flash_write_block(_p0: u32, _p1: ?[*]const u8, _p2: u32, _p3: u8) Err {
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
    pub inline fn ra8_usb_queue_out(_p0: u8, _p1: u8, _p2: ?[*]u8, _p3: ?*u16, _p4: bool) Err {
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
    pub inline fn ra8_usb_read_setup_unconditional(_p0: u8, _p1: ?*usb.Setup) Err {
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
    pub inline fn ra8_usb_dcp_out_read(_p0: u8, _p1: ?[*]u8, _p2: u16, _p3: ?*u16) Err {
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
    pub inline fn ra8_isr_lookup_slot(_p0: u16, _p1: ?*u16) Err {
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
    pub inline fn ra8_adc_read_channel(_p0: u8, _p1: ?*u16) Err {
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
    pub inline fn ra8_acmphs_read_output(_p0: u8, _p1: ?*u8) Err {
        const target = @import("acmphs.zig").ra8_acmphs_read_output;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_crc_init(poly: u8) Err {
        return direct.ra8_crc_init(poly);
    }
    pub inline fn ra8_crc_compute(data: ?[*]const u8, len: u32, out_crc: ?*u32) Err {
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
    pub inline fn ra8_touch_read(_p0: ?*anyopaque, _p1: u8, _p2: ?*u8) Err {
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
    pub inline fn ra8_ssie_write_buffer(_p0: u8, _p1: ?*const anyopaque, _p2: u16, _p3: ?*u16) Err {
        const target = @import("ssie.zig").ra8_ssie_write_buffer;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn fw_camera_source_ceu_get_last_events(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("camera_source_ceu.zig").fw_camera_source_ceu_get_last_events;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn i2c_target_drain_rx(_p0: ?*volatile anyopaque, _p1: ?*anyopaque, _p2: u32, _p3: ?*anyopaque) Err {
        const target = @import("i2c_target.zig").targetDrainRx;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn i2c_target_peripheral_poll_done(_p0: u8, _p1: u8) bool {
        const target = @import("i2c_target.zig").peripheralPollDone;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(bool, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn i2c_target_peripheral_rx_continue(_p0: u8, _p1: u32, _p2: u32) bool {
        const target = @import("i2c_target.zig").peripheralRxContinue;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(bool, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn i2c_target_peripheral_tx_continue(_p0: u8, _p1: u32, _p2: u32) bool {
        const target = @import("i2c_target.zig").peripheralTxContinue;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(bool, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn i2c_target_peripheral_tx_done(_p0: u8) bool {
        const target = @import("i2c_target.zig").peripheralTxDone;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(bool, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_acmphs_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("acmphs.zig").ra8_acmphs_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_acmphs_channel_deinit(_p0: u8) Err {
        const target = @import("acmphs.zig").ra8_acmphs_channel_deinit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_acmphs_channel_enable(_p0: u8) Err {
        const target = @import("acmphs.zig").ra8_acmphs_channel_enable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_acmphs_channel_init(_p0: u8, _p1: ?*const anyopaque) Err {
        const target = @import("acmphs.zig").ra8_acmphs_channel_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_acmphs_clear_status(_p0: u8) Err {
        const target = @import("acmphs.zig").ra8_acmphs_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_acmphs_dispatch(_p0: u8) void {
        const target = @import("acmphs.zig").ra8_acmphs_dispatch;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, _p0));
    }
    pub inline fn ra8_acmphs_enter_stop(_p0: u8) Err {
        const target = @import("acmphs.zig").ra8_acmphs_enter_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_acmphs_exit_stop(_p0: u8) Err {
        const target = @import("acmphs.zig").ra8_acmphs_exit_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_acmphs_get_status(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("acmphs.zig").ra8_acmphs_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_acmphs_set_inputs(_p0: u8, _p1: u8, _p2: u8) Err {
        const target = @import("acmphs.zig").ra8_acmphs_set_inputs;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_ble_attach_acl_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("ble.zig").ra8_ble_attach_acl_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ble_attach_event_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("ble.zig").ra8_ble_attach_event_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ble_bind_transport(_p0: ?*const anyopaque) Err {
        const target = @import("ble.zig").ra8_ble_bind_transport;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ble_close() Err {
        const target = @import("ble.zig").ra8_ble_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_ble_dispatch() Err {
        const target = @import("ble.zig").ra8_ble_dispatch;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_ble_hci_send_acl_data(_p0: u16, _p1: ?*const anyopaque, _p2: u16) Err {
        const target = @import("ble.zig").ra8_ble_hci_send_acl_data;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_ble_hci_send_command(_p0: u16, _p1: ?*const anyopaque, _p2: u8) Err {
        const target = @import("ble.zig").ra8_ble_hci_send_command;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_ble_open(_p0: ?*const anyopaque) Err {
        const target = @import("ble.zig").ra8_ble_open;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ble_rx_push(_p0: ?*const anyopaque, _p1: u16) Err {
        const target = @import("ble.zig").ra8_ble_rx_push;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ble_scan_start(_p0: u8, _p1: u16, _p2: u16) Err {
        const target = @import("ble.zig").ra8_ble_scan_start;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_ble_set_advertising_data(_p0: ?*const anyopaque, _p1: u8) Err {
        const target = @import("ble.zig").ra8_ble_set_advertising_data;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ble_set_advertising_enable(_p0: u8) Err {
        const target = @import("ble.zig").ra8_ble_set_advertising_enable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ble_set_random_address(_p0: ?*const anyopaque) Err {
        const target = @import("ble.zig").ra8_ble_set_random_address;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ble_unbind_transport() Err {
        const target = @import("ble.zig").ra8_ble_unbind_transport;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_canfd_deinit(_p0: u8) Err {
        const target = @import("canfd_init.zig").ra8_canfd_deinit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_canfd_filter_set(_p0: u16, _p1: u32, _p2: u32, _p3: u8) Err {
        const target = @import("canfd_filter.zig").ra8_canfd_filter_set;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_canfd_init(_p0: u8) Err {
        const target = @import("canfd_init.zig").ra8_canfd_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("ceu.zig").ra8_ceu_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ceu_bundle_size_set(_p0: u32) Err {
        const target = @import("ceu.zig").ra8_ceu_bundle_size_set;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_byte_swap_set(_p0: ?*const anyopaque) Err {
        const target = @import("ceu.zig").ra8_ceu_byte_swap_set;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_capture_arm(_p0: ?*anyopaque) Err {
        const target = @import("ceu.zig").ra8_ceu_capture_arm;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_capture_disarm() Err {
        const target = @import("ceu.zig").ra8_ceu_capture_disarm;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_ceu_capture_mode_set(_p0: u8) Err {
        const target = @import("ceu.zig").ra8_ceu_capture_mode_set;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_capture_start(_p0: u32) Err {
        const target = @import("ceu.zig").ra8_ceu_capture_start;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_data_size_get(_p0: ?*anyopaque) Err {
        const target = @import("ceu.zig").ra8_ceu_data_size_get;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_dispatch() void {
        const target = @import("ceu.zig").ra8_ceu_dispatch;
        target();
    }
    pub inline fn ra8_ceu_dma_pump(_p0: u8, _p1: ?*const anyopaque, _p2: ?*anyopaque, _p3: u32) Err {
        const target = @import("ceu.zig").ra8_ceu_dma_pump;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_ceu_enter_stop() Err {
        const target = @import("ceu.zig").ra8_ceu_enter_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_ceu_firewall_set(_p0: bool, _p1: u32) Err {
        const target = @import("ceu.zig").ra8_ceu_firewall_set;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ceu_frame_drop_set(_p0: u8) Err {
        const target = @import("ceu.zig").ra8_ceu_frame_drop_set;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_get_status(_p0: ?*anyopaque) Err {
        const target = @import("ceu.zig").ra8_ceu_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_interrupts_set(_p0: u32) Err {
        const target = @import("ceu.zig").ra8_ceu_interrupts_set;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_low_pass_set(_p0: bool) Err {
        const target = @import("ceu.zig").ra8_ceu_low_pass_set;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_plane_b_program(_p0: ?*const anyopaque) Err {
        const target = @import("ceu.zig").ra8_ceu_plane_b_program;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ceu_plane_swap_force() Err {
        const target = @import("ceu.zig").ra8_ceu_plane_swap_force;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_ceu_set_dma_buffer(_p0: ?*anyopaque, _p1: u32) Err {
        const target = @import("ceu.zig").ra8_ceu_set_dma_buffer;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_cpu1_halt() Err {
        const target = @import("dual_core.zig").ra8_cpu1_halt;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_cpu1_is_running() bool {
        const target = @import("dual_core.zig").ra8_cpu1_is_running;
        return hal_common.coerceRet(bool, target());
    }
    pub inline fn ra8_dma_fake_peek_request(_p0: u8) ?*const dmac.Request {
        const target = @import("dma.zig").fakePeek;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(?*const dmac.Request, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("drw.zig").ra8_drw_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_drw_blit_textured_rect(_p0: ?*const anyopaque) Err {
        const target = @import("drw.zig").ra8_drw_blit_textured_rect;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_blit_textured_subrect(_p0: ?*const anyopaque, _p1: u16, _p2: u16) Err {
        const target = @import("drw.zig").ra8_drw_blit_textured_subrect;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_drw_cache_flush(_p0: bool, _p1: bool) Err {
        const target = @import("drw.zig").ra8_drw_cache_flush;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_drw_clear_status(_p0: u32) Err {
        const target = @import("drw.zig").ra8_drw_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_clear_texture() Err {
        const target = @import("drw.zig").ra8_drw_clear_texture;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_drw_dispatch() void {
        const target = @import("drw.zig").ra8_drw_dispatch;
        target();
    }
    pub inline fn ra8_drw_draw_line(_p0: ?*const anyopaque) Err {
        const target = @import("drw.zig").ra8_drw_draw_line;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_draw_triangle(_p0: ?*const anyopaque) Err {
        const target = @import("drw.zig").ra8_drw_draw_triangle;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_enter_stop() Err {
        const target = @import("drw.zig").ra8_drw_enter_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_drw_exit_stop() Err {
        const target = @import("drw.zig").ra8_drw_exit_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_drw_get_hwrevision(_p0: ?*anyopaque) Err {
        const target = @import("drw.zig").ra8_drw_get_hwrevision;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_get_status(_p0: ?*anyopaque) Err {
        const target = @import("drw.zig").ra8_drw_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_load_clut(_p0: u8, _p1: ?*const anyopaque, _p2: u32) Err {
        const target = @import("drw.zig").ra8_drw_load_clut;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_drw_perf_arm(_p0: u16, _p1: u16) Err {
        const target = @import("drw.zig").ra8_drw_perf_arm;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_drw_perf_read(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("drw.zig").ra8_drw_perf_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_drw_perf_reset(_p0: u8) Err {
        const target = @import("drw.zig").ra8_drw_perf_reset;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_reset() Err {
        const target = @import("drw.zig").ra8_drw_reset;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_drw_run_dlist(_p0: ?*const anyopaque) Err {
        const target = @import("drw.zig").ra8_drw_run_dlist;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_set_blend(_p0: ?*const anyopaque) Err {
        const target = @import("drw.zig").ra8_drw_set_blend;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_set_color_key(_p0: u32, _p1: bool) Err {
        const target = @import("drw.zig").ra8_drw_set_color_key;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_drw_set_gradient(_p0: ?*const anyopaque) Err {
        const target = @import("drw.zig").ra8_drw_set_gradient;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_set_irq_enables(_p0: u32) Err {
        const target = @import("drw.zig").ra8_drw_set_irq_enables;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_set_pattern(_p0: u8) Err {
        const target = @import("drw.zig").ra8_drw_set_pattern;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_drw_set_pattern_enable(_p0: bool, _p1: bool) Err {
        const target = @import("drw.zig").ra8_drw_set_pattern_enable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_drw_set_texture(_p0: ?*const anyopaque) Err {
        const target = @import("drw.zig").ra8_drw_set_texture;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_dual_core_test_actcsr_key() *const volatile anyopaque {
        const target = @import("dual_core.zig").actcsrTestKey;
        return hal_common.coerceRet(*const volatile anyopaque, target());
    }
    pub inline fn ra8_eth_clear_status(_p0: u32) Err {
        const target = @import("eth_core.zig").ra8_eth_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_eth_dispatch() void {
        const target = @import("eth_core.zig").ra8_eth_dispatch;
        target();
    }
    pub inline fn ra8_eth_enter_stop() Err {
        const target = @import("eth_core.zig").ra8_eth_enter_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_eth_get_stats(_p0: ?*anyopaque) Err {
        const target = @import("eth_core.zig").ra8_eth_get_stats;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_eth_get_status(_p0: ?*anyopaque) Err {
        const target = @import("eth_core.zig").ra8_eth_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_eth_test_inject_rx(_p0: ?*const anyopaque, _p1: u32) Err {
        const target = @import("eth_core.zig").testInjectRx;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_flash_blank_check(_p0: usize, _p1: u32, _p2: ?*anyopaque) Err {
        const target = @import("flash_irq.zig").ra8_flash_blank_check;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_flash_block_protect_set(_p0: u8, _p1: bool, _p2: bool) Err {
        const target = @import("flash.zig").ra8_flash_block_protect_set;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_flash_callback_set(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("flash_irq.zig").ra8_flash_callback_set;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_flash_clear_status(_p0: u8) Err {
        const target = @import("flash.zig").ra8_flash_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_flash_config_set_write(_p0: u32, _p1: ?*const anyopaque) Err {
        const target = @import("flash.zig").ra8_flash_config_set_write;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_flash_deinit() Err {
        const target = @import("flash.zig").ra8_flash_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_flash_dispatch_isr() u32 {
        const target = @import("flash_irq.zig").ra8_flash_dispatch_isr;
        return hal_common.coerceRet(u32, target());
    }
    pub inline fn ra8_flash_enter_pe_mode() Err {
        const target = @import("flash.zig").ra8_flash_enter_pe_mode;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_flash_erase(_p0: usize, _p1: u32) Err {
        const target = @import("flash_irq.zig").ra8_flash_erase;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_flash_erase_block(_p0: u32, _p1: u8) Err {
        const target = @import("flash.zig").ra8_flash_erase_block;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_flash_exit_pe_mode() Err {
        const target = @import("flash.zig").ra8_flash_exit_pe_mode;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_flash_extra_mram_erase(_p0: u32) Err {
        const target = @import("flash.zig").ra8_flash_extra_mram_erase;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_flash_force_stop() Err {
        const target = @import("flash.zig").ra8_flash_force_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_flash_get_ecc_error_addr(_p0: ?*anyopaque, _p1: ?*anyopaque, _p2: ?*anyopaque, _p3: ?*anyopaque) Err {
        const target = @import("flash_ctl.zig").ra8_flash_get_ecc_error_addr;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_flash_get_extended_status(_p0: ?*anyopaque) Err {
        const target = @import("flash.zig").ra8_flash_get_extended_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_flash_get_program_error_addr(_p0: ?*anyopaque) Err {
        const target = @import("flash_ctl.zig").ra8_flash_get_program_error_addr;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_flash_get_startup_area(_p0: ?*anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("flash.zig").ra8_flash_get_startup_area;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_flash_get_status(_p0: ?*anyopaque) Err {
        const target = @import("flash.zig").ra8_flash_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_flash_get_update_status(_p0: ?*anyopaque, _p1: ?*anyopaque, _p2: ?*anyopaque) Err {
        const target = @import("flash_ctl.zig").ra8_flash_get_update_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_flash_msuinitr_kick() Err {
        const target = @import("flash_ctl.zig").ra8_flash_msuinitr_kick;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_flash_reset() Err {
        const target = @import("flash.zig").ra8_flash_reset;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_flash_resume() Err {
        const target = @import("flash.zig").ra8_flash_resume;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_flash_set_ecc_decoder_enable(_p0: bool) Err {
        const target = @import("flash_ctl.zig").ra8_flash_set_ecc_decoder_enable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_flash_set_ecc_encoder_enable(_p0: bool) Err {
        const target = @import("flash_ctl.zig").ra8_flash_set_ecc_encoder_enable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_flash_set_rww_disable(_p0: bool) Err {
        const target = @import("flash.zig").ra8_flash_set_rww_disable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_flash_set_security_attribution(_p0: u16) Err {
        const target = @import("flash_ctl.zig").ra8_flash_set_security_attribution;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_flash_set_startup_area(_p0: u8, _p1: bool) Err {
        const target = @import("flash.zig").ra8_flash_set_startup_area;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_flash_set_update_transfer(_p0: u8) Err {
        const target = @import("flash_ctl.zig").ra8_flash_set_update_transfer;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_flash_suspend() Err {
        const target = @import("flash.zig").ra8_flash_suspend;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_flash_update_clock_freq(_p0: u16, _p1: u8) Err {
        const target = @import("flash_ctl.zig").ra8_flash_update_clock_freq;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_flash_write(_p0: usize, _p1: ?*const anyopaque, _p2: u32) Err {
        const target = @import("flash_irq.zig").ra8_flash_write;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_flash_zeroize_huk() Err {
        const target = @import("flash_ctl.zig").ra8_flash_zeroize_huk;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_i2c_peripheral_attach_handler(_p0: u8, _p1: ?*const anyopaque, _p2: ?*anyopaque) Err {
        const target = @import("i2c_target.zig").ra8_i2c_peripheral_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_i2c_peripheral_deinit(_p0: u8) Err {
        const target = @import("i2c_target.zig").ra8_i2c_peripheral_deinit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_i2c_peripheral_dispatch(_p0: u8) void {
        const target = @import("i2c_target.zig").ra8_i2c_peripheral_dispatch;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, _p0));
    }
    pub inline fn ra8_i2c_peripheral_init(_p0: u8, _p1: ?*const anyopaque) Err {
        const target = @import("i2c_target.zig").ra8_i2c_peripheral_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_i2c_peripheral_poll(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("i2c_target.zig").ra8_i2c_peripheral_poll;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_i2c_peripheral_receive(_p0: u8, _p1: ?*anyopaque, _p2: u32, _p3: ?*anyopaque) Err {
        const target = @import("i2c_target.zig").ra8_i2c_peripheral_receive;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_i2c_peripheral_transmit(_p0: u8, _p1: ?*const anyopaque, _p2: u32, _p3: ?*anyopaque) Err {
        const target = @import("i2c_target.zig").ra8_i2c_peripheral_transmit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_i2c_scan(_p0: u8, _p1: u8, _p2: ?*anyopaque) Err {
        const target = @import("i2c_xfer.zig").ra8_i2c_scan;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_i2c_transfer(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque, _p5: u32) Err {
        const target = @import("i2c_xfer.zig").ra8_i2c_transfer;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
    }
    pub inline fn ra8_i3c_i2c_deinit(_p0: u8) Err {
        const target = @import("i3c_i2c.zig").ra8_i3c_i2c_deinit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_i3c_i2c_init(_p0: u8, _p1: ?*const anyopaque) Err {
        const target = @import("i3c_i2c.zig").ra8_i3c_i2c_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_i3c_i2c_read(_p0: u8, _p1: u8, _p2: ?*anyopaque, _p3: u32, _p4: bool) Err {
        const target = @import("i3c_i2c.zig").ra8_i3c_i2c_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_i3c_i2c_set_clock(_p0: u8, _p1: u32, _p2: u32) Err {
        const target = @import("i3c_i2c.zig").ra8_i3c_i2c_set_clock;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_i3c_i2c_transfer(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque, _p5: u32) Err {
        const target = @import("i3c_i2c.zig").ra8_i3c_i2c_transfer;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
    }
    pub inline fn ra8_i3c_i2c_write(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: bool) Err {
        const target = @import("i3c_i2c.zig").ra8_i3c_i2c_write;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_i3c_transfer(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque, _p5: u32) Err {
        const target = @import("i3c_xfer.zig").ra8_i3c_transfer;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
    }
    pub inline fn ra8_isr_dispatch(_p0: u16) void {
        const target = @import("isr.zig").ra8_isr_dispatch;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, _p0));
    }
    pub inline fn ra8_isr_set_dtc(_p0: u16, _p1: bool) Err {
        const target = @import("isr.zig").ra8_isr_set_dtc;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_isr_set_priority(_p0: u16, _p1: u8) Err {
        const target = @import("isr.zig").ra8_isr_set_priority;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_isr_unregister(_p0: u16) Err {
        const target = @import("isr.zig").ra8_isr_unregister;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_layer3_switch_close() Err {
        const target = @import("layer3_switch.zig").ra8_layer3_switch_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_layer3_switch_open(_p0: ?*const anyopaque) Err {
        const target = @import("layer3_switch.zig").ra8_layer3_switch_open;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_layer3_switch_route_add(_p0: ?*const anyopaque) Err {
        const target = @import("layer3_switch.zig").ra8_layer3_switch_route_add;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_layer3_switch_route_delete(_p0: u32, _p1: u32) Err {
        const target = @import("layer3_switch.zig").ra8_layer3_switch_route_delete;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_layer3_switch_status_get(_p0: ?*anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("layer3_switch.zig").ra8_layer3_switch_status_get;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_lvd_attach_channel_handler(_p0: u8, _p1: ?*const anyopaque, _p2: ?*anyopaque) Err {
        const target = @import("lvd_events.zig").ra8_lvd_attach_channel_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_lvd_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("lvd_events.zig").ra8_lvd_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_lvd_cancel_deep_standby_path() Err {
        const target = @import("lvd_events.zig").ra8_lvd_cancel_deep_standby_path;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_lvd_channel_deinit(_p0: u8) Err {
        const target = @import("lvd.zig").ra8_lvd_channel_deinit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_lvd_channel_init(_p0: u8, _p1: ?*const anyopaque) Err {
        const target = @import("lvd.zig").ra8_lvd_channel_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_lvd_clear_status(_p0: u8) Err {
        const target = @import("lvd_runtime.zig").ra8_lvd_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_lvd_configure_for_standby(_p0: u8) Err {
        const target = @import("lvd_events.zig").ra8_lvd_configure_for_standby;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_lvd_disable_cmpe(_p0: u8) Err {
        const target = @import("lvd_runtime.zig").ra8_lvd_disable_cmpe;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_lvd_disable_elc_event(_p0: u8) Err {
        const target = @import("lvd_events.zig").ra8_lvd_disable_elc_event;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_lvd_disable_irq(_p0: u8) Err {
        const target = @import("lvd_runtime.zig").ra8_lvd_disable_irq;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_lvd_disable_reset(_p0: u8) Err {
        const target = @import("lvd_runtime.zig").ra8_lvd_disable_reset;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_lvd_dispatch(_p0: u8) void {
        const target = @import("lvd_events.zig").ra8_lvd_dispatch;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, _p0));
    }
    pub inline fn ra8_lvd_enable_cmpe(_p0: u8) Err {
        const target = @import("lvd_runtime.zig").ra8_lvd_enable_cmpe;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_lvd_enable_elc_event(_p0: u8) Err {
        const target = @import("lvd_events.zig").ra8_lvd_enable_elc_event;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_lvd_enable_irq(_p0: u8) Err {
        const target = @import("lvd_runtime.zig").ra8_lvd_enable_irq;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_lvd_enable_reset(_p0: u8) Err {
        const target = @import("lvd_runtime.zig").ra8_lvd_enable_reset;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_lvd_filter_delay_us(_p0: u8, _p1: u32) u32 {
        const target = @import("lvd_events.zig").ra8_lvd_filter_delay_us;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u32, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_lvd_get_status(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("lvd_runtime.zig").ra8_lvd_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_lvd_relock_n_channels() Err {
        const target = @import("lvd_events.zig").ra8_lvd_relock_n_channels;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_lvd_set_filter(_p0: u8, _p1: u8, _p2: bool) Err {
        const target = @import("lvd_runtime.zig").ra8_lvd_set_filter;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_lvd_set_hysteresis_mode(_p0: u8, _p1: u8) Err {
        const target = @import("lvd_runtime.zig").ra8_lvd_set_hysteresis_mode;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_lvd_set_irq_edge(_p0: u8, _p1: u8) Err {
        const target = @import("lvd.zig").ra8_lvd_set_irq_edge;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_lvd_set_irq_kind(_p0: u8, _p1: u8) Err {
        const target = @import("lvd.zig").ra8_lvd_set_irq_kind;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_lvd_set_negate_mode(_p0: u8, _p1: u8) Err {
        const target = @import("lvd_runtime.zig").ra8_lvd_set_negate_mode;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_lvd_set_security(_p0: u32) Err {
        const target = @import("lvd_events.zig").ra8_lvd_set_security;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_lvd_set_threshold(_p0: u8, _p1: u8) Err {
        const target = @import("lvd.zig").ra8_lvd_set_threshold;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_lvd_unlock_n_channels() Err {
        const target = @import("lvd_events.zig").ra8_lvd_unlock_n_channels;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_mstp_get_refcount(_p0: u16, _p1: ?*anyopaque) Err {
        const target = @import("mstp.zig").ra8_mstp_get_refcount;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_mstp_is_stopped(_p0: u16, _p1: ?*anyopaque) Err {
        const target = @import("mstp.zig").ra8_mstp_is_stopped;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_npu_arena_bytes(_p0: ?*const anyopaque, _p1: u32, _p2: ?*anyopaque) Err {
        const target = @import("npu_loader.zig").ra8_npu_arena_bytes;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_npu_clear_irq() Err {
        const target = @import("npu.zig").ra8_npu_clear_irq;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_npu_dequantize_i8(_p0: ?*const anyopaque, _p1: ?*anyopaque, _p2: usize, _p3: f32, _p4: i32) Err {
        const target = @import("npu_quant.zig").ra8_npu_dequantize_i8;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_npu_dequantize_u8(_p0: ?*const anyopaque, _p1: ?*anyopaque, _p2: usize, _p3: f32, _p4: i32) Err {
        const target = @import("npu_quant.zig").ra8_npu_dequantize_u8;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_npu_irq_arm() Err {
        const target = @import("npu.zig").ra8_npu_irq_arm;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_npu_irq_handler(_p0: ?*anyopaque) void {
        const target = @import("npu.zig").ra8_npu_irq_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, _p0));
    }
    pub inline fn ra8_npu_load(_p0: ?*const anyopaque, _p1: u32, _p2: ?*const anyopaque, _p3: ?*anyopaque) Err {
        const target = @import("npu_loader.zig").ra8_npu_load;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_npu_model_from_flash(_p0: ?*const anyopaque, _p1: u32, _p2: u32, _p3: ?*anyopaque) Err {
        const target = @import("npu_loader.zig").ra8_npu_model_from_flash;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_npu_poll(_p0: ?*anyopaque) Err {
        const target = @import("npu.zig").ra8_npu_poll;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_npu_quantize_i8(_p0: ?*const anyopaque, _p1: ?*anyopaque, _p2: usize, _p3: f32, _p4: i32) Err {
        const target = @import("npu_quant.zig").ra8_npu_quantize_i8;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_npu_quantize_u8(_p0: ?*const anyopaque, _p1: ?*anyopaque, _p2: usize, _p3: f32, _p4: i32) Err {
        const target = @import("npu_quant.zig").ra8_npu_quantize_u8;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_npu_read_config(_p0: ?*anyopaque) Err {
        const target = @import("npu.zig").ra8_npu_read_config;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_npu_read_prot(_p0: ?*anyopaque) Err {
        const target = @import("npu.zig").ra8_npu_read_prot;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_npu_read_qread(_p0: ?*anyopaque) Err {
        const target = @import("npu.zig").ra8_npu_read_qread;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_npu_read_status(_p0: ?*anyopaque) Err {
        const target = @import("npu.zig").ra8_npu_read_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_npu_shared_arena_bytes(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("npu_loader.zig").ra8_npu_shared_arena_bytes;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_npu_table_load(_p0: ?*const anyopaque, _p1: u32, _p2: ?*const anyopaque, _p3: ?*anyopaque) Err {
        const target = @import("npu_loader.zig").ra8_npu_table_load;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_npu_wait_irq() Err {
        const target = @import("npu.zig").ra8_npu_wait_irq;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_pdm_stream_disable(_p0: u8) Err {
        const target = @import("pdm.zig").ra8_pdm_stream_disable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rmac_attach_handler(_p0: u8, _p1: ?*const anyopaque, _p2: ?*anyopaque) Err {
        const target = @import("rmac.zig").ra8_rmac_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_rmac_clear_status(_p0: u8, _p1: u32, _p2: u32, _p3: u32, _p4: u32) Err {
        const target = @import("rmac_mgmt.zig").ra8_rmac_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_rmac_deinit(_p0: u8) Err {
        const target = @import("rmac.zig").ra8_rmac_deinit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rmac_dispatch(_p0: u8) void {
        const target = @import("rmac.zig").ra8_rmac_dispatch;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, _p0));
    }
    pub inline fn ra8_rmac_enter_stop(_p0: u8) Err {
        const target = @import("rmac.zig").ra8_rmac_enter_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rmac_exit_stop(_p0: u8) Err {
        const target = @import("rmac.zig").ra8_rmac_exit_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rmac_get_status(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("rmac_mgmt.zig").ra8_rmac_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rmac_mdio_c45_read(_p0: u8, _p1: u8, _p2: u8, _p3: u16, _p4: ?*anyopaque) Err {
        const target = @import("rmac.zig").ra8_rmac_mdio_c45_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_rmac_mdio_c45_write(_p0: u8, _p1: u8, _p2: u8, _p3: u16, _p4: u16) Err {
        const target = @import("rmac.zig").ra8_rmac_mdio_c45_write;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_rmac_phy_auto_neg_start(_p0: u8, _p1: u8) Err {
        const target = @import("rmac_phy.zig").ra8_rmac_phy_auto_neg_start;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rmac_phy_auto_neg_wait(_p0: u8, _p1: u8, _p2: u32, _p3: ?*anyopaque) Err {
        const target = @import("rmac_phy.zig").ra8_rmac_phy_auto_neg_wait;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_rmac_phy_auto_negotiate_start() Err {
        const target = @import("rmac_phy_drv.zig").ra8_rmac_phy_auto_negotiate_start;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_rmac_phy_close() Err {
        const target = @import("rmac_phy_drv.zig").ra8_rmac_phy_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_rmac_phy_link_status(_p0: u8, _p1: u8, _p2: ?*anyopaque) Err {
        const target = @import("rmac_phy.zig").ra8_rmac_phy_link_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_rmac_phy_link_status_get(_p0: ?*anyopaque) Err {
        const target = @import("rmac_phy_drv.zig").ra8_rmac_phy_link_status_get;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rmac_phy_lsi_get(_p0: ?*anyopaque) Err {
        const target = @import("rmac_phy_drv.zig").ra8_rmac_phy_lsi_get;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rmac_phy_mdio_read(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("rmac_phy_drv.zig").ra8_rmac_phy_mdio_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rmac_phy_mdio_write(_p0: u8, _p1: u16) Err {
        const target = @import("rmac_phy_drv.zig").ra8_rmac_phy_mdio_write;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rmac_phy_open(_p0: ?*const anyopaque) Err {
        const target = @import("rmac_phy_drv.zig").ra8_rmac_phy_open;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rmac_phy_reset(_p0: u8, _p1: u8) Err {
        const target = @import("rmac_phy.zig").ra8_rmac_phy_reset;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rmac_phy_set_advertise(_p0: u8, _p1: u8, _p2: u16) Err {
        const target = @import("rmac_phy.zig").ra8_rmac_phy_set_advertise;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_rmac_read_stats(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("rmac_mgmt.zig").ra8_rmac_read_stats;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rmac_set_frame_size(_p0: u8, _p1: bool, _p2: u16, _p3: u16) Err {
        const target = @import("rmac.zig").ra8_rmac_set_frame_size;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_rmac_set_link(_p0: u8, _p1: u8, _p2: u8, _p3: u8) Err {
        const target = @import("rmac.zig").ra8_rmac_set_link;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_rmac_set_loopback(_p0: u8, _p1: bool) Err {
        const target = @import("rmac.zig").ra8_rmac_set_loopback;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rmac_set_lpi(_p0: u8, _p1: bool) Err {
        const target = @import("rmac.zig").ra8_rmac_set_lpi;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rmac_set_mac_address(_p0: u8, _p1: ?*const anyopaque) Err {
        const target = @import("rmac.zig").ra8_rmac_set_mac_address;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rmac_set_magic_packet(_p0: u8, _p1: bool) Err {
        const target = @import("rmac.zig").ra8_rmac_set_magic_packet;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rmac_set_pause_frame(_p0: u8, _p1: u8, _p2: u16, _p3: u8, _p4: u8) Err {
        const target = @import("rmac.zig").ra8_rmac_set_pause_frame;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_rmac_set_pfc_group(_p0: u8, _p1: u8, _p2: u8) Err {
        const target = @import("rmac.zig").ra8_rmac_set_pfc_group;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_rmac_set_ptp_filter(_p0: u8, _p1: u8, _p2: u8, _p3: u8, _p4: bool, _p5: bool) Err {
        const target = @import("rmac.zig").ra8_rmac_set_ptp_filter;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
    }
    pub inline fn ra8_rmac_set_rx_filter(_p0: u8, _p1: u32) Err {
        const target = @import("rmac.zig").ra8_rmac_set_rx_filter;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rmac_set_vlan_framing(_p0: u8, _p1: bool, _p2: bool) Err {
        const target = @import("rmac.zig").ra8_rmac_set_vlan_framing;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_rsip_aes192_install_plain(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("rsip_cipher.zig").ra8_rsip_aes192_install_plain;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rsip_aes_ccm(_p0: ?*const anyopaque, _p1: u8, _p2: ?*const anyopaque, _p3: ?*const anyopaque, _p4: u32, _p5: ?*const anyopaque, _p6: ?*anyopaque, _p7: u32, _p8: ?*anyopaque) Err {
        const target = @import("rsip_cipher.zig").ra8_rsip_aes_ccm;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5), hal_common.coerceArg(P[6].?, _p6), hal_common.coerceArg(P[7].?, _p7), hal_common.coerceArg(P[8].?, _p8)));
    }
    pub inline fn ra8_rsip_aes_cipher(_p0: ?*const anyopaque, _p1: u8, _p2: u8, _p3: ?*const anyopaque, _p4: ?*const anyopaque, _p5: ?*anyopaque, _p6: u32) Err {
        const target = @import("rsip_cipher.zig").ra8_rsip_aes_cipher;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5), hal_common.coerceArg(P[6].?, _p6)));
    }
    pub inline fn ra8_rsip_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("rsip.zig").ra8_rsip_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rsip_backend_name(_p0: u8) [*:0]const u8 {
        const target = @import("rsip.zig").ra8_rsip_backend_name;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet([*:0]const u8, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_chacha20(_p0: ?*const anyopaque, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: ?*const anyopaque, _p5: ?*anyopaque, _p6: u32) Err {
        const target = @import("rsip_cipher.zig").ra8_rsip_chacha20;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5), hal_common.coerceArg(P[6].?, _p6)));
    }
    pub inline fn ra8_rsip_clear_status(_p0: u32) Err {
        const target = @import("rsip.zig").ra8_rsip_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_debug_level_get(_p0: ?*anyopaque) Err {
        const target = @import("rsip_devsec.zig").ra8_rsip_debug_level_get;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_debug_level_set(_p0: u8) Err {
        const target = @import("rsip_devsec.zig").ra8_rsip_debug_level_set;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_deinit() Err {
        const target = @import("rsip.zig").ra8_rsip_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_rsip_dispatch() void {
        const target = @import("rsip.zig").ra8_rsip_dispatch;
        target();
    }
    pub inline fn ra8_rsip_dotf_route(_p0: u8, _p1: u8, _p2: bool) Err {
        const target = @import("rsip_asym.zig").ra8_rsip_dotf_route;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_rsip_dpa_arm(_p0: bool) Err {
        const target = @import("rsip_devsec.zig").ra8_rsip_dpa_arm;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_ecdh_compute(_p0: ?*const anyopaque, _p1: u8, _p2: ?*const anyopaque, _p3: ?*const anyopaque, _p4: ?*anyopaque) Err {
        const target = @import("rsip_ecc.zig").ra8_rsip_ecdh_compute;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_rsip_ecdsa_sign(_p0: ?*const anyopaque, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque) Err {
        const target = @import("rsip_ecc.zig").ra8_rsip_ecdsa_sign;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_rsip_ecdsa_verify(_p0: ?*const anyopaque, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: ?*const anyopaque) Err {
        const target = @import("rsip_ecc.zig").ra8_rsip_ecdsa_verify;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_rsip_eddsa_sign(_p0: ?*const anyopaque, _p1: ?*const anyopaque, _p2: u32, _p3: ?*anyopaque) Err {
        const target = @import("rsip_ecc.zig").ra8_rsip_eddsa_sign;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_rsip_eddsa_verify(_p0: ?*const anyopaque, _p1: ?*const anyopaque, _p2: u32, _p3: ?*const anyopaque) Err {
        const target = @import("rsip_ecc.zig").ra8_rsip_eddsa_verify;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_rsip_enter_stop() Err {
        const target = @import("rsip.zig").ra8_rsip_enter_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_rsip_exit_stop() Err {
        const target = @import("rsip.zig").ra8_rsip_exit_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_rsip_get_status(_p0: ?*anyopaque) Err {
        const target = @import("rsip.zig").ra8_rsip_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_hash(_p0: u32, _p1: ?*const anyopaque, _p2: u32, _p3: ?*anyopaque, _p4: u32) Err {
        const target = @import("rsip_asym.zig").ra8_rsip_hash;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_rsip_hmac(_p0: ?*const anyopaque, _p1: ?*const anyopaque, _p2: u32, _p3: ?*anyopaque, _p4: u32) Err {
        const target = @import("rsip_asym.zig").ra8_rsip_hmac;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_rsip_hmac_install_plain(_p0: u32, _p1: ?*const anyopaque, _p2: u32, _p3: ?*anyopaque) Err {
        const target = @import("rsip_cipher.zig").ra8_rsip_hmac_install_plain;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_rsip_hmac_sha256_final(_p0: ?*anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("rsip.zig").ra8_rsip_hmac_sha256_final;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rsip_hmac_sha256_init(_p0: ?*anyopaque, _p1: ?*const anyopaque, _p2: u32) Err {
        const target = @import("rsip.zig").ra8_rsip_hmac_sha256_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_rsip_hmac_sha256_update(_p0: ?*anyopaque, _p1: ?*const anyopaque, _p2: u32) Err {
        const target = @import("rsip.zig").ra8_rsip_hmac_sha256_update;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_rsip_init(_p0: ?*const anyopaque) Err {
        const target = @import("rsip.zig").ra8_rsip_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_kdf(_p0: u32, _p1: ?*const anyopaque, _p2: ?*const anyopaque, _p3: u32, _p4: ?*const anyopaque, _p5: u32, _p6: u32, _p7: ?*anyopaque) Err {
        const target = @import("rsip_asym.zig").ra8_rsip_kdf;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5), hal_common.coerceArg(P[6].?, _p6), hal_common.coerceArg(P[7].?, _p7)));
    }
    pub inline fn ra8_rsip_key_inject_aes(_p0: ?*anyopaque, _p1: ?*const anyopaque, _p2: u16) Err {
        const target = @import("rsip_key_injection.zig").ra8_rsip_key_inject_aes;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_rsip_key_inject_ecc(_p0: ?*anyopaque, _p1: u8, _p2: ?*const anyopaque, _p3: bool) Err {
        const target = @import("rsip_key_injection.zig").ra8_rsip_key_inject_ecc;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_rsip_key_inject_rsa(_p0: ?*anyopaque, _p1: ?*const anyopaque, _p2: ?*const anyopaque, _p3: u16) Err {
        const target = @import("rsip_key_injection.zig").ra8_rsip_key_inject_rsa;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_rsip_key_unwrap(_p0: ?*const anyopaque, _p1: ?*const anyopaque, _p2: ?*const anyopaque, _p3: ?*anyopaque) Err {
        const target = @import("rsip_asym.zig").ra8_rsip_key_unwrap;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_rsip_key_validate(_p0: ?*const anyopaque, _p1: u32) Err {
        const target = @import("rsip_key_injection.zig").ra8_rsip_key_validate;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rsip_key_wrap(_p0: ?*const anyopaque, _p1: ?*const anyopaque, _p2: ?*const anyopaque, _p3: ?*anyopaque) Err {
        const target = @import("rsip_asym.zig").ra8_rsip_key_wrap;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_rsip_kv_count(_p0: ?*anyopaque) Err {
        const target = @import("rsip_asym.zig").ra8_rsip_kv_count;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_kv_erase(_p0: u8) Err {
        const target = @import("rsip_asym.zig").ra8_rsip_kv_erase;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_kv_read(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("rsip_asym.zig").ra8_rsip_kv_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rsip_kv_write(_p0: u8, _p1: ?*const anyopaque) Err {
        const target = @import("rsip_asym.zig").ra8_rsip_kv_write;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rsip_life_advance(_p0: u32) Err {
        const target = @import("rsip_devsec.zig").ra8_rsip_life_advance;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_life_get(_p0: ?*anyopaque) Err {
        const target = @import("rsip_devsec.zig").ra8_rsip_life_get;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_oem_bl_version_get(_p0: ?*anyopaque) Err {
        const target = @import("rsip_asym.zig").ra8_rsip_oem_bl_version_get;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_oem_bl_version_increment() Err {
        const target = @import("rsip_asym.zig").ra8_rsip_oem_bl_version_increment;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_rsip_oem_bl_version_lock() Err {
        const target = @import("rsip_asym.zig").ra8_rsip_oem_bl_version_lock;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_rsip_oem_install(_p0: u32, _p1: ?*const anyopaque, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque) Err {
        const target = @import("rsip_cipher.zig").ra8_rsip_oem_install;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_rsip_poly1305(_p0: ?*const anyopaque, _p1: ?*const anyopaque, _p2: u32, _p3: ?*anyopaque) Err {
        const target = @import("rsip_cipher.zig").ra8_rsip_poly1305;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_rsip_protected_aes_decrypt(_p0: ?*const anyopaque, _p1: ?*anyopaque, _p2: u32) Err {
        const target = @import("rsip_protected.zig").ra8_rsip_protected_aes_decrypt;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_rsip_protected_aes_encrypt(_p0: ?*const anyopaque, _p1: ?*anyopaque, _p2: u32) Err {
        const target = @import("rsip_protected.zig").ra8_rsip_protected_aes_encrypt;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_rsip_protected_aes_finish() Err {
        const target = @import("rsip_protected.zig").ra8_rsip_protected_aes_finish;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_rsip_protected_aes_init(_p0: ?*const anyopaque, _p1: u16, _p2: u8, _p3: ?*const anyopaque) Err {
        const target = @import("rsip_protected.zig").ra8_rsip_protected_aes_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_rsip_protected_ecdsa_sign(_p0: ?*const anyopaque, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque) Err {
        const target = @import("rsip_protected.zig").ra8_rsip_protected_ecdsa_sign;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_rsip_protected_rsa_decrypt(_p0: ?*const anyopaque, _p1: u16, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque, _p5: u32) Err {
        const target = @import("rsip_protected.zig").ra8_rsip_protected_rsa_decrypt;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
    }
    pub inline fn ra8_rsip_rsa_decrypt(_p0: ?*const anyopaque, _p1: u16, _p2: u32, _p3: ?*const anyopaque, _p4: ?*anyopaque, _p5: u32, _p6: ?*anyopaque) Err {
        const target = @import("rsip_rsa.zig").ra8_rsip_rsa_decrypt;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5), hal_common.coerceArg(P[6].?, _p6)));
    }
    pub inline fn ra8_rsip_rsa_encrypt(_p0: ?*const anyopaque, _p1: u16, _p2: u32, _p3: ?*const anyopaque, _p4: u32, _p5: ?*anyopaque) Err {
        const target = @import("rsip_rsa.zig").ra8_rsip_rsa_encrypt;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
    }
    pub inline fn ra8_rsip_rsa_sign(_p0: ?*const anyopaque, _p1: u16, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque) Err {
        const target = @import("rsip_rsa.zig").ra8_rsip_rsa_sign;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_rsip_rsa_verify(_p0: ?*const anyopaque, _p1: u16, _p2: ?*const anyopaque, _p3: u32, _p4: ?*const anyopaque) Err {
        const target = @import("rsip_rsa.zig").ra8_rsip_rsa_verify;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_rsip_sha256_final(_p0: ?*anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("rsip.zig").ra8_rsip_sha256_final;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rsip_sha256_init(_p0: ?*anyopaque) Err {
        const target = @import("rsip.zig").ra8_rsip_sha256_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_sha256_update(_p0: ?*anyopaque, _p1: ?*const anyopaque, _p2: u32) Err {
        const target = @import("rsip.zig").ra8_rsip_sha256_update;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_rsip_tamper_ack(_p0: u32) Err {
        const target = @import("rsip_devsec.zig").ra8_rsip_tamper_ack;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_tamper_enable(_p0: u32) Err {
        const target = @import("rsip_devsec.zig").ra8_rsip_tamper_enable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rsip_tamper_status(_p0: ?*anyopaque) Err {
        const target = @import("rsip_devsec.zig").ra8_rsip_tamper_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rtc_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("rtc_events.zig").ra8_rtc_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_rtc_clear_status(_p0: u8) Err {
        const target = @import("rtc_events.zig").ra8_rtc_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_rtc_dispatch() void {
        const target = @import("rtc_events.zig").ra8_rtc_dispatch;
        target();
    }
    pub inline fn ra8_rtc_enter_stop() Err {
        const target = @import("rtc_stop.zig").ra8_rtc_enter_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_rtc_exit_stop() Err {
        const target = @import("rtc_stop.zig").ra8_rtc_exit_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_rtc_get_status(_p0: ?*anyopaque) Err {
        const target = @import("rtc_events.zig").ra8_rtc_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_sdcard_deinit() Err {
        const target = @import("sdcard.zig").ra8_sdcard_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_sdcard_get_type(_p0: ?*anyopaque) Err {
        const target = @import("sdcard.zig").ra8_sdcard_get_type;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_smbus_alert_dispatch() Err {
        const target = @import("smbus.zig").ra8_smbus_alert_dispatch;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_smbus_alert_register_callback(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("smbus.zig").ra8_smbus_alert_register_callback;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_smbus_block_read(_p0: u8, _p1: u8, _p2: ?*anyopaque, _p3: u8, _p4: ?*anyopaque) Err {
        const target = @import("smbus.zig").ra8_smbus_block_read;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_smbus_block_write(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: u8) Err {
        const target = @import("smbus.zig").ra8_smbus_block_write;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_smbus_deinit() Err {
        const target = @import("smbus.zig").ra8_smbus_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_smbus_init(_p0: ?*const anyopaque) Err {
        const target = @import("smbus.zig").ra8_smbus_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_smbus_pec(_p0: ?*const anyopaque, _p1: u32) u8 {
        const target = @import("smbus.zig").ra8_smbus_pec;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u8, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_smbus_read_byte_data(_p0: u8, _p1: u8, _p2: ?*anyopaque) Err {
        const target = @import("smbus.zig").ra8_smbus_read_byte_data;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_smbus_receive_byte(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("smbus.zig").ra8_smbus_receive_byte;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_smbus_send_byte(_p0: u8, _p1: u8) Err {
        const target = @import("smbus.zig").ra8_smbus_send_byte;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_smbus_write_byte_data(_p0: u8, _p1: u8, _p2: u8) Err {
        const target = @import("smbus.zig").ra8_smbus_write_byte_data;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_sram_attach_bank_handler(_p0: u8, _p1: ?*const anyopaque, _p2: ?*anyopaque) Err {
        const target = @import("sram_security.zig").ra8_sram_attach_bank_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_sram_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("sram_security.zig").ra8_sram_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_sram_clear_address(_p0: u8, _p1: u8) Err {
        const target = @import("sram.zig").ra8_sram_clear_address;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_sram_clear_status(_p0: u16) Err {
        const target = @import("sram.zig").ra8_sram_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_sram_deinit() Err {
        const target = @import("sram.zig").ra8_sram_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_sram_dispatch(_p0: u8, _p1: bool, _p2: usize) void {
        const target = @import("sram_security.zig").ra8_sram_dispatch;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2));
    }
    pub inline fn ra8_sram_dispatch_from_esr(_p0: ?*anyopaque) Err {
        const target = @import("sram_security.zig").ra8_sram_dispatch_from_esr;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_sram_enter_stop(_p0: u8) Err {
        const target = @import("sram.zig").ra8_sram_enter_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_sram_exit_stop(_p0: u8) Err {
        const target = @import("sram.zig").ra8_sram_exit_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_sram_get_bank_info(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("sram.zig").ra8_sram_get_bank_info;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_sram_get_status(_p0: ?*anyopaque) Err {
        const target = @import("sram.zig").ra8_sram_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_sram_init(_p0: ?*const anyopaque) Err {
        const target = @import("sram.zig").ra8_sram_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_sram_self_test(_p0: u8, _p1: u32, _p2: bool, _p3: ?*anyopaque) Err {
        const target = @import("sram.zig").ra8_sram_self_test;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_sram_set_ecc_security(_p0: bool) Err {
        const target = @import("sram_security.zig").ra8_sram_set_ecc_security;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_sram_set_eccrgn(_p0: u8, _p1: u8) Err {
        const target = @import("sram.zig").ra8_sram_set_eccrgn;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_sram_set_mode(_p0: u8, _p1: ?*const anyopaque) Err {
        const target = @import("sram.zig").ra8_sram_set_mode;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_sram_set_security(_p0: u32) Err {
        const target = @import("sram_security.zig").ra8_sram_set_security;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_sram_set_wait_state_for_clock(_p0: u32, _p1: u32) Err {
        const target = @import("sram.zig").ra8_sram_set_wait_state_for_clock;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_sram_zero_init_bank(_p0: u8) Err {
        const target = @import("sram.zig").ra8_sram_zero_init_bank;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ssie_attach_dma(_p0: u8, _p1: ?*const anyopaque) Err {
        const target = @import("ssie_stream.zig").ra8_ssie_attach_dma;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ssie_attach_dma_pair(_p0: u8, _p1: u8, _p2: u8) Err {
        const target = @import("ssie_stream.zig").ra8_ssie_attach_dma_pair;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_ssie_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("ssie.zig").ra8_ssie_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ssie_clear_status(_p0: u8, _p1: u32) Err {
        const target = @import("ssie.zig").ra8_ssie_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ssie_deinit(_p0: u8) Err {
        const target = @import("ssie.zig").ra8_ssie_deinit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ssie_detach_dma(_p0: u8) Err {
        const target = @import("ssie_stream.zig").ra8_ssie_detach_dma;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ssie_dispatch(_p0: u8) void {
        const target = @import("ssie.zig").ra8_ssie_dispatch;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, _p0));
    }
    pub inline fn ra8_ssie_enter_stop(_p0: u8) Err {
        const target = @import("ssie.zig").ra8_ssie_enter_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ssie_exit_stop(_p0: u8) Err {
        const target = @import("ssie.zig").ra8_ssie_exit_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ssie_get_status(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("ssie.zig").ra8_ssie_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ssie_mute(_p0: u8, _p1: bool) Err {
        const target = @import("ssie.zig").ra8_ssie_mute;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ssie_read_buffer(_p0: u8, _p1: ?*anyopaque, _p2: u16, _p3: ?*anyopaque) Err {
        const target = @import("ssie.zig").ra8_ssie_read_buffer;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_ssie_read_sample(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("ssie.zig").ra8_ssie_read_sample;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ssie_recv_iso(_p0: u8, _p1: ?*anyopaque, _p2: u16, _p3: ?*anyopaque) Err {
        const target = @import("ssie_stream.zig").ra8_ssie_recv_iso;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_ssie_send_iso(_p0: u8, _p1: ?*const anyopaque, _p2: u16) Err {
        const target = @import("ssie_stream.zig").ra8_ssie_send_iso;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_ssie_set_fifo_threshold(_p0: u8, _p1: u8, _p2: u8) Err {
        const target = @import("forwarders.zig").ra8_ssie_set_fifo_threshold;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_ssie_set_irq_enable(_p0: u8, _p1: u32, _p2: bool) Err {
        const target = @import("ssie.zig").ra8_ssie_set_irq_enable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_ssie_set_thresholds(_p0: u8, _p1: u8, _p2: u8) Err {
        const target = @import("ssie.zig").ra8_ssie_set_thresholds;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_ssie_start(_p0: u8, _p1: u8) Err {
        const target = @import("ssie.zig").ra8_ssie_start;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ssie_start_recovery(_p0: u8) Err {
        const target = @import("ssie.zig").ra8_ssie_start_recovery;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ssie_stop(_p0: u8) Err {
        const target = @import("ssie.zig").ra8_ssie_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ssie_write_sample(_p0: u8, _p1: u32) Err {
        const target = @import("ssie.zig").ra8_ssie_write_sample;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_touch_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("touch.zig").ra8_touch_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_touch_calibrate() Err {
        const target = @import("touch.zig").ra8_touch_calibrate;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_touch_close() Err {
        const target = @import("touch.zig").ra8_touch_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_touch_dispatch_irq() void {
        const target = @import("touch.zig").ra8_touch_dispatch_irq;
        target();
    }
    pub inline fn ra8_touch_test_decode(_p0: ?*const anyopaque, _p1: u8, _p2: ?*anyopaque, _p3: u8, _p4: ?*anyopaque) Err {
        const target = @import("touch.zig").testDecode;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_tsn_clear_status() Err {
        const target = @import("tsn.zig").ra8_tsn_clear_status;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_tsn_convert_to_milli_c(_p0: u16, _p1: ?*anyopaque) Err {
        const target = @import("tsn.zig").ra8_tsn_convert_to_milli_c;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_tsn_deinit() Err {
        const target = @import("tsn.zig").ra8_tsn_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_tsn_enter_stop() Err {
        const target = @import("tsn.zig").ra8_tsn_enter_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_tsn_exit_stop() Err {
        const target = @import("tsn.zig").ra8_tsn_exit_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_tsn_get_status(_p0: ?*anyopaque) Err {
        const target = @import("tsn.zig").ra8_tsn_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_tsn_init(_p0: ?*const anyopaque) Err {
        const target = @import("tsn.zig").ra8_tsn_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_tsn_read_die_temp_milli_c(_p0: ?*anyopaque) Err {
        const target = @import("tsn.zig").ra8_tsn_read_die_temp_milli_c;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_tsn_read_raw(_p0: u16, _p1: ?*anyopaque) Err {
        const target = @import("tsn.zig").ra8_tsn_read_raw;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ulpt_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("ulpt.zig").ra8_ulpt_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ulpt_deinit(_p0: u8) Err {
        const target = @import("ulpt.zig").ra8_ulpt_deinit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ulpt_dispatch(_p0: u8) void {
        const target = @import("ulpt.zig").ra8_ulpt_dispatch;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, _p0));
    }
    pub inline fn ra8_ulpt_enter_stop(_p0: u8) Err {
        const target = @import("ulpt.zig").ra8_ulpt_enter_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ulpt_exit_stop(_p0: u8) Err {
        const target = @import("ulpt.zig").ra8_ulpt_exit_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_ulpt_get_status(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("ulpt.zig").ra8_ulpt_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ulpt_init() Err {
        const target = @import("ulpt.zig").ra8_ulpt_init;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_ulpt_set_period(_p0: u8, _p1: u32) Err {
        const target = @import("ulpt.zig").ra8_ulpt_set_period;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ulpt_start(_p0: u8, _p1: u32) Err {
        const target = @import("ulpt.zig").ra8_ulpt_start;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_ulpt_stop(_p0: u8) Err {
        const target = @import("ulpt.zig").ra8_ulpt_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_cdc_attach(_p0: bool) Err {
        const target = @import("usb_cdc.zig").ra8_usb_cdc_attach;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_cdc_deinit() Err {
        const target = @import("usb_cdc.zig").ra8_usb_cdc_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_cdc_get_line_coding(_p0: ?*anyopaque) Err {
        const target = @import("usb_cdc.zig").ra8_usb_cdc_get_line_coding;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_cdc_get_line_state(_p0: ?*anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("usb_cdc.zig").ra8_usb_cdc_get_line_state;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_cdc_handle_setup(_p0: ?*const anyopaque) Err {
        const target = @import("usb_cdc.zig").ra8_usb_cdc_handle_setup;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_cdc_init(_p0: u8) Err {
        const target = @import("usb_cdc.zig").ra8_usb_cdc_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_cdc_recv(_p0: ?*anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("usb_cdc.zig").ra8_usb_cdc_recv;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_cdc_send(_p0: ?*const anyopaque, _p1: u16) Err {
        const target = @import("usb_cdc.zig").ra8_usb_cdc_send;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_composite_close() Err {
        const target = @import("usb_composite.zig").ra8_usb_composite_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_composite_dispatch_setup(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("usb_composite.zig").ra8_usb_composite_dispatch_setup;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_composite_get_class_count(_p0: ?*anyopaque) Err {
        const target = @import("usb_composite.zig").ra8_usb_composite_get_class_count;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_composite_get_config_descriptor(_p0: ?*?[*]const u8) Err {
        const target = @import("usb_composite.zig").ra8_usb_composite_get_config_descriptor;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_composite_get_device_descriptor(_p0: ?*?[*]const u8) Err {
        const target = @import("usb_composite.zig").ra8_usb_composite_get_device_descriptor;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_composite_init(_p0: u8) Err {
        const target = @import("usb_composite.zig").ra8_usb_composite_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_composite_register_class(_p0: ?*const anyopaque) Err {
        const target = @import("usb_composite.zig").ra8_usb_composite_register_class;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_composite_set_descriptors(_p0: ?*const anyopaque, _p1: ?*const anyopaque) Err {
        const target = @import("usb_composite.zig").ra8_usb_composite_set_descriptors;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_composite_step() Err {
        const target = @import("usb_composite.zig").ra8_usb_composite_step;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_enter_stop(_p0: u8) Err {
        const target = @import("usb_irq.zig").ra8_usb_enter_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_exit_stop(_p0: u8) Err {
        const target = @import("usb_irq.zig").ra8_usb_exit_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_get_device_state(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("usb_device.zig").ra8_usb_get_device_state;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_get_status(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("usb_device.zig").ra8_usb_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_haud_attach_callback(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("usb_haud.zig").ra8_usb_haud_attach_callback;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_haud_close() Err {
        const target = @import("usb_haud.zig").ra8_usb_haud_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_haud_init(_p0: u8) Err {
        const target = @import("usb_haud.zig").ra8_usb_haud_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_haud_recv_samples(_p0: ?*anyopaque, _p1: u16, _p2: ?*anyopaque) Err {
        const target = @import("usb_haud.zig").ra8_usb_haud_recv_samples;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_usb_haud_send_samples(_p0: ?*const anyopaque, _p1: u16) Err {
        const target = @import("usb_haud.zig").ra8_usb_haud_send_samples;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_haud_set_format(_p0: u8, _p1: u8, _p2: u32) Err {
        const target = @import("usb_haud.zig").ra8_usb_haud_set_format;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_usb_haud_set_mute(_p0: u8, _p1: bool) Err {
        const target = @import("usb_haud.zig").ra8_usb_haud_set_mute;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_haud_set_volume(_p0: u8, _p1: i16) Err {
        const target = @import("usb_haud.zig").ra8_usb_haud_set_volume;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_haud_step() Err {
        const target = @import("usb_haud.zig").ra8_usb_haud_step;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_hcdc_ecm_attach_callback(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_attach_callback;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_hcdc_ecm_close() Err {
        const target = @import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_hcdc_ecm_get_link_status(_p0: ?*anyopaque) Err {
        const target = @import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_get_link_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_hcdc_ecm_init(_p0: u8) Err {
        const target = @import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_hcdc_ecm_parse_mac(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_parse_mac;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_hcdc_ecm_recv_frame(_p0: ?*anyopaque, _p1: u16, _p2: ?*anyopaque) Err {
        const target = @import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_recv_frame;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_usb_hcdc_ecm_send_frame(_p0: ?*const anyopaque, _p1: u16) Err {
        const target = @import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_send_frame;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_hcdc_ecm_set_packet_filter(_p0: u16) Err {
        const target = @import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_set_packet_filter;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_hcdc_ecm_step() Err {
        const target = @import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_step;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_hhid_attach_callback(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("usb_hhid.zig").ra8_usb_hhid_attach_callback;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_hhid_close() Err {
        const target = @import("usb_hhid.zig").ra8_usb_hhid_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_hhid_get_input_report(_p0: ?*anyopaque, _p1: u16, _p2: ?*anyopaque) Err {
        const target = @import("usb_hhid.zig").ra8_usb_hhid_get_input_report;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_usb_hhid_get_report(_p0: u8, _p1: u8, _p2: ?*anyopaque, _p3: u16, _p4: ?*anyopaque) Err {
        const target = @import("usb_hhid.zig").ra8_usb_hhid_get_report;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_usb_hhid_init(_p0: u8) Err {
        const target = @import("usb_hhid.zig").ra8_usb_hhid_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_hhid_set_idle(_p0: u8, _p1: u8) Err {
        const target = @import("usb_hhid.zig").ra8_usb_hhid_set_idle;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_hhid_set_protocol(_p0: u8) Err {
        const target = @import("usb_hhid.zig").ra8_usb_hhid_set_protocol;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_hhid_set_report(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: u16) Err {
        const target = @import("usb_hhid.zig").ra8_usb_hhid_set_report;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_usb_hhid_step() Err {
        const target = @import("usb_hhid.zig").ra8_usb_hhid_step;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_hhub_attach_callback(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("usb_hhub.zig").ra8_usb_hhub_attach_callback;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_hhub_clear_port_feature(_p0: u8, _p1: u16) Err {
        const target = @import("usb_hhub.zig").ra8_usb_hhub_clear_port_feature;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_hhub_close() Err {
        const target = @import("usb_hhub.zig").ra8_usb_hhub_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_hhub_get_port_count(_p0: ?*anyopaque) Err {
        const target = @import("usb_hhub.zig").ra8_usb_hhub_get_port_count;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_hhub_get_port_status(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("usb_hhub.zig").ra8_usb_hhub_get_port_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_hhub_init(_p0: u8) Err {
        const target = @import("usb_hhub.zig").ra8_usb_hhub_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_hhub_set_port_feature(_p0: u8, _p1: u16) Err {
        const target = @import("usb_hhub.zig").ra8_usb_hhub_set_port_feature;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_hhub_step() Err {
        const target = @import("usb_hhub.zig").ra8_usb_hhub_step;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_hmsc_attach_callback(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("usb_hmsc.zig").ra8_usb_hmsc_attach_callback;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_hmsc_build_cbw(_p0: u8, _p1: u32, _p2: bool, _p3: ?*const anyopaque, _p4: u8, _p5: ?*anyopaque) Err {
        const target = @import("usb_hmsc.zig").ra8_usb_hmsc_build_cbw;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
    }
    pub inline fn ra8_usb_hmsc_close() Err {
        const target = @import("usb_hmsc.zig").ra8_usb_hmsc_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_hmsc_decode_csw(_p0: ?*const anyopaque, _p1: u32, _p2: ?*anyopaque) Err {
        const target = @import("usb_hmsc.zig").ra8_usb_hmsc_decode_csw;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_usb_hmsc_enumerate(_p0: ?*anyopaque) Err {
        const target = @import("usb_hmsc_enum.zig").ra8_usb_hmsc_enumerate;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_hmsc_init(_p0: u8) Err {
        const target = @import("usb_hmsc.zig").ra8_usb_hmsc_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_hmsc_inquiry(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("usb_hmsc.zig").ra8_usb_hmsc_inquiry;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_hmsc_read10(_p0: u8, _p1: u32, _p2: u16, _p3: ?*anyopaque) Err {
        const target = @import("usb_hmsc.zig").ra8_usb_hmsc_read10;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_usb_hmsc_read_capacity(_p0: u8, _p1: ?*anyopaque, _p2: ?*anyopaque) Err {
        const target = @import("usb_hmsc.zig").ra8_usb_hmsc_read_capacity;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_usb_hmsc_write10(_p0: u8, _p1: u32, _p2: u16, _p3: ?*const anyopaque) Err {
        const target = @import("usb_hmsc.zig").ra8_usb_hmsc_write10;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_usb_host_bulk_in(_p0: u8, _p1: u8, _p2: ?*anyopaque, _p3: u16, _p4: ?*anyopaque) Err {
        const target = @import("usb_host_bulk.zig").ra8_usb_host_bulk_in;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
    }
    pub inline fn ra8_usb_host_bulk_out(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: u16) Err {
        const target = @import("usb_host_bulk.zig").ra8_usb_host_bulk_out;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_usb_host_ctrl_stage() u8 {
        const target = @import("usb_host_ctrl.zig").ra8_usb_host_ctrl_stage;
        return hal_common.coerceRet(u8, target());
    }
    pub inline fn ra8_usb_host_pipe_setup(_p0: u8, _p1: u8, _p2: u8, _p3: u8, _p4: bool, _p5: u16) Err {
        const target = @import("usb_host_bulk.zig").ra8_usb_host_pipe_setup;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
    }
    pub inline fn ra8_usb_host_setup_request(_p0: u8, _p1: ?*const anyopaque) Err {
        const target = @import("usb_irq.zig").ra8_usb_host_setup_request;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_paud_attach_setup_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("usb_paud.zig").ra8_usb_paud_attach_setup_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_paud_close() Err {
        const target = @import("usb_paud.zig").ra8_usb_paud_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_paud_get_format(_p0: ?*anyopaque) Err {
        const target = @import("usb_paud.zig").ra8_usb_paud_get_format;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_paud_get_volume(_p0: ?*anyopaque) Err {
        const target = @import("usb_paud.zig").ra8_usb_paud_get_volume;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_paud_handle_setup(_p0: ?*const anyopaque) Err {
        const target = @import("usb_paud.zig").ra8_usb_paud_handle_setup;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_paud_init(_p0: u8) Err {
        const target = @import("usb_paud.zig").ra8_usb_paud_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_paud_recv_frame(_p0: ?*anyopaque, _p1: u16, _p2: ?*anyopaque) Err {
        const target = @import("usb_paud.zig").ra8_usb_paud_recv_frame;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_usb_paud_send_frame(_p0: ?*const anyopaque, _p1: u16) Err {
        const target = @import("usb_paud.zig").ra8_usb_paud_send_frame;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_paud_set_descriptors(_p0: ?*const anyopaque, _p1: u16) Err {
        const target = @import("usb_paud.zig").ra8_usb_paud_set_descriptors;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_paud_set_format(_p0: usb.PaudFormat) Err {
        const target = @import("usb_paud.zig").ra8_usb_paud_set_format;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_paud_set_volume(_p0: i16) Err {
        const target = @import("usb_paud.zig").ra8_usb_paud_set_volume;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_phid_attach_setup_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("usb_phid.zig").ra8_usb_phid_attach_setup_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_phid_close() Err {
        const target = @import("usb_phid.zig").ra8_usb_phid_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_phid_get_idle(_p0: ?*anyopaque) Err {
        const target = @import("usb_phid.zig").ra8_usb_phid_get_idle;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_phid_get_protocol(_p0: ?*anyopaque) Err {
        const target = @import("usb_phid.zig").ra8_usb_phid_get_protocol;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_phid_handle_setup(_p0: ?*const anyopaque) Err {
        const target = @import("usb_phid.zig").ra8_usb_phid_handle_setup;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_phid_init(_p0: u8) Err {
        const target = @import("usb_phid.zig").ra8_usb_phid_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_phid_recv_report(_p0: u8, _p1: ?*anyopaque, _p2: u16, _p3: ?*anyopaque) Err {
        const target = @import("usb_phid.zig").ra8_usb_phid_recv_report;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_usb_phid_send_report(_p0: u8, _p1: ?*const anyopaque, _p2: u16) Err {
        const target = @import("usb_phid.zig").ra8_usb_phid_send_report;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_usb_phid_set_descriptors(_p0: ?*const anyopaque, _p1: u16, _p2: ?*const anyopaque, _p3: u16) Err {
        const target = @import("usb_phid.zig").ra8_usb_phid_set_descriptors;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_usb_pmsc_attach_storage(_p0: ?*const anyopaque) Err {
        const target = @import("usb_pmsc.zig").ra8_usb_pmsc_attach_storage;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_pmsc_build_csw(_p0: u8, _p1: u32, _p2: ?*anyopaque) Err {
        const target = @import("usb_pmsc.zig").ra8_usb_pmsc_build_csw;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_usb_pmsc_close() Err {
        const target = @import("usb_pmsc.zig").ra8_usb_pmsc_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_pmsc_dispatch_command(_p0: ?*anyopaque, _p1: u32, _p2: ?*anyopaque, _p3: ?*anyopaque) Err {
        const target = @import("usb_pmsc.zig").ra8_usb_pmsc_dispatch_command;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_usb_pmsc_feed_cbw(_p0: ?*const anyopaque) Err {
        const target = @import("usb_pmsc.zig").ra8_usb_pmsc_feed_cbw;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_pmsc_init(_p0: u8) Err {
        const target = @import("usb_pmsc.zig").ra8_usb_pmsc_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_pmsc_step() Err {
        const target = @import("usb_pmsc.zig").ra8_usb_pmsc_step;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_pprn_attach_setup_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("usb_pprn.zig").ra8_usb_pprn_attach_setup_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_pprn_close() Err {
        const target = @import("usb_pprn.zig").ra8_usb_pprn_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_pprn_get_port_status(_p0: ?*anyopaque) Err {
        const target = @import("usb_pprn.zig").ra8_usb_pprn_get_port_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_pprn_handle_setup(_p0: ?*const anyopaque) Err {
        const target = @import("usb_pprn.zig").ra8_usb_pprn_handle_setup;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_pprn_init(_p0: u8) Err {
        const target = @import("usb_pprn.zig").ra8_usb_pprn_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_pprn_recv(_p0: ?*anyopaque, _p1: u16, _p2: ?*anyopaque) Err {
        const target = @import("usb_pprn.zig").ra8_usb_pprn_recv;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_usb_pprn_send(_p0: ?*const anyopaque, _p1: u16) Err {
        const target = @import("usb_pprn.zig").ra8_usb_pprn_send;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_pprn_set_descriptors(_p0: ?*const anyopaque, _p1: u16, _p2: ?*const anyopaque, _p3: u16) Err {
        const target = @import("usb_pprn.zig").ra8_usb_pprn_set_descriptors;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_usb_pprn_set_port_status(_p0: u8) Err {
        const target = @import("usb_pprn.zig").ra8_usb_pprn_set_port_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_pvnd_attach_setup_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("usb_pvnd.zig").ra8_usb_pvnd_attach_setup_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_pvnd_close() Err {
        const target = @import("usb_pvnd.zig").ra8_usb_pvnd_close;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_usb_pvnd_handle_setup(_p0: ?*const anyopaque) Err {
        const target = @import("usb_pvnd.zig").ra8_usb_pvnd_handle_setup;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_pvnd_init(_p0: u8) Err {
        const target = @import("usb_pvnd.zig").ra8_usb_pvnd_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_usb_pvnd_recv(_p0: ?*anyopaque, _p1: u16, _p2: ?*anyopaque) Err {
        const target = @import("usb_pvnd.zig").ra8_usb_pvnd_recv;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_usb_pvnd_send(_p0: ?*const anyopaque, _p1: u16) Err {
        const target = @import("usb_pvnd.zig").ra8_usb_pvnd_send;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_pvnd_set_descriptors(_p0: ?*const anyopaque, _p1: u16) Err {
        const target = @import("usb_pvnd.zig").ra8_usb_pvnd_set_descriptors;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_read_setup_if_valid(_p0: u8, _p1: ?*anyopaque) Err {
        const target = @import("usb_xfer.zig").ra8_usb_read_setup_if_valid;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_usb_set_address(_p0: u8, _p1: u8) Err {
        const target = @import("usb_device.zig").ra8_usb_set_address;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_vin_attach_frame_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_attach_frame_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_vin_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_vin_capture_arm(_p0: u8) Err {
        const target = @import("vin.zig").ra8_vin_capture_arm;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_capture_disarm() Err {
        const target = @import("vin.zig").ra8_vin_capture_disarm;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_vin_capture_start(_p0: ?*anyopaque, _p1: u16, _p2: u16, _p3: u8) Err {
        const target = @import("vin.zig").ra8_vin_capture_start;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_vin_capture_stop() Err {
        const target = @import("vin.zig").ra8_vin_capture_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_vin_clear_status(_p0: u32) Err {
        const target = @import("vin.zig").ra8_vin_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_deinit() Err {
        const target = @import("vin.zig").ra8_vin_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_vin_dispatch() void {
        const target = @import("vin.zig").ra8_vin_dispatch;
        target();
    }
    pub inline fn ra8_vin_enable_scaling(_p0: bool) Err {
        const target = @import("vin.zig").ra8_vin_enable_scaling;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_enter_stop() Err {
        const target = @import("vin.zig").ra8_vin_enter_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_vin_exit_stop() Err {
        const target = @import("vin.zig").ra8_vin_exit_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_vin_get_active_buffer(_p0: ?*anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_get_active_buffer;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_get_line_count(_p0: ?*anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_get_line_count;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_get_module_status(_p0: ?*anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_get_module_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_get_status(_p0: ?*anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_init(_p0: ?*const anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_lut_program(_p0: ?*const anyopaque, _p1: ?*const anyopaque, _p2: ?*const anyopaque, _p3: bool) Err {
        const target = @import("vin.zig").ra8_vin_lut_program;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_vin_reset() Err {
        const target = @import("vin.zig").ra8_vin_reset;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_vin_set_csi_input(_p0: ?*const anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_set_csi_input;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_set_data_mode(_p0: ?*const anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_set_data_mode;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_set_dithering(_p0: u8, _p1: bool) Err {
        const target = @import("vin.zig").ra8_vin_set_dithering;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_vin_set_field_detect(_p0: ?*const anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_set_field_detect;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_set_framebuffers(_p0: u32, _p1: u32, _p2: u32) Err {
        const target = @import("vin.zig").ra8_vin_set_framebuffers;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_vin_set_interlace_mode(_p0: u8) Err {
        const target = @import("vin.zig").ra8_vin_set_interlace_mode;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_set_interrupt_enable(_p0: u32) Err {
        const target = @import("vin.zig").ra8_vin_set_interrupt_enable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_set_preclip(_p0: ?*const anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_set_preclip;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_set_rgb_to_yc(_p0: u8, _p1: ?*const anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_set_rgb_to_yc;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_vin_set_scanline_compare(_p0: u16) Err {
        const target = @import("vin.zig").ra8_vin_set_scanline_compare;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_set_uds_clip(_p0: u16, _p1: u16) Err {
        const target = @import("vin.zig").ra8_vin_set_uds_clip;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_vin_set_uds_ctrl(_p0: ?*const anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_set_uds_ctrl;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_set_uds_passband(_p0: u8, _p1: u8) Err {
        const target = @import("vin.zig").ra8_vin_set_uds_passband;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_vin_set_uds_scale(_p0: ?*const anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_set_uds_scale;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_set_uv_offset(_p0: u32) Err {
        const target = @import("vin.zig").ra8_vin_set_uv_offset;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_set_window(_p0: u16, _p1: u16, _p2: u16, _p3: u16) Err {
        const target = @import("vin.zig").ra8_vin_set_window;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
    }
    pub inline fn ra8_vin_set_yc_to_rgb(_p0: ?*const anyopaque) Err {
        const target = @import("vin.zig").ra8_vin_set_yc_to_rgb;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vin_set_yuv444_mode(_p0: u8) Err {
        const target = @import("vin.zig").ra8_vin_set_yuv444_mode;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vreg_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
        const target = @import("vreg.zig").ra8_vreg_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_vreg_clear_status(_p0: u8) Err {
        const target = @import("vreg.zig").ra8_vreg_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vreg_deinit() Err {
        const target = @import("vreg.zig").ra8_vreg_deinit;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_vreg_dispatch() void {
        const target = @import("vreg.zig").ra8_vreg_dispatch;
        target();
    }
    pub inline fn ra8_vreg_enter_standby(_p0: u8) Err {
        const target = @import("vreg.zig").ra8_vreg_enter_standby;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vreg_enter_stop() Err {
        const target = @import("vreg.zig").ra8_vreg_enter_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_vreg_exit_stop() Err {
        const target = @import("vreg.zig").ra8_vreg_exit_stop;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_vreg_get_status(_p0: ?*anyopaque) Err {
        const target = @import("vreg.zig").ra8_vreg_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vreg_init(_p0: ?*const anyopaque) Err {
        const target = @import("vreg.zig").ra8_vreg_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vreg_reset() Err {
        const target = @import("vreg.zig").ra8_vreg_reset;
        return hal_common.coerceRet(Err, target());
    }
    pub inline fn ra8_vreg_set_fast_startup(_p0: bool) Err {
        const target = @import("vreg.zig").ra8_vreg_set_fast_startup;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vreg_set_ldo_boost(_p0: bool) Err {
        const target = @import("vreg.zig").ra8_vreg_set_ldo_boost;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vreg_set_lv_profile(_p0: u8) Err {
        const target = @import("vreg.zig").ra8_vreg_set_lv_profile;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vreg_set_mode(_p0: u8) Err {
        const target = @import("vreg.zig").ra8_vreg_set_mode;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vreg_set_ocp(_p0: u8) Err {
        const target = @import("vreg.zig").ra8_vreg_set_ocp;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_vreg_set_vccsel(_p0: u8) Err {
        const target = @import("vreg.zig").ra8_vreg_set_vccsel;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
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
