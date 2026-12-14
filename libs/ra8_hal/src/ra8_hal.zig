//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_hal` (zero `export fn` emissions).

pub const Err = u16;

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
    pub const PinInterface = extern struct {
        output_init: *const fn (?*anyopaque, u16, u8) callconv(.c) Err,
        input_init: *const fn (?*anyopaque, u16, u8) callconv(.c) Err,
        write: *const fn (?*anyopaque, u16, u8) callconv(.c) Err,
        read: *const fn (?*anyopaque, u16, ?*u8) callconv(.c) Err,
        toggle: *const fn (?*anyopaque, u16) callconv(.c) Err,
        release: *const fn (?*anyopaque, u16) callconv(.c) Err,
        ctx: ?*anyopaque,
    };
};

pub const eth = struct {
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
    // CGC / MSTP / ISR / PFS / GPIO
    pub extern fn ra8_cgc_init() callconv(.c) Err;
    pub extern fn ra8_cgc_get_clock_hz(id: u8, out_hz: ?*u32) callconv(.c) Err;
    pub extern fn ra8_cgc_eswclk_init() callconv(.c) Err;
    pub extern fn ra8_cgc_eswclk_hz(out_hz: ?*u32) callconv(.c) Err;
    pub extern fn ra8_mstp_init() callconv(.c) Err;
    pub extern fn ra8_mstp_enable(id: u16) callconv(.c) Err;
    pub extern fn ra8_mstp_disable(id: u16) callconv(.c) Err;
    pub extern fn ra8_isr_globals_enable() callconv(.c) void;
    pub extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: ?[*:0]const u8) callconv(.c) Err;
    pub extern fn ra8_pfs_set_drive_strength(pin: u16, dscr: u8) callconv(.c) Err;
    pub extern fn ra8_pin_interface_default() callconv(.c) *const pfs.PinInterface;
    pub extern fn ra8_gpio_output_init(pin: u16, init_level: u8) callconv(.c) Err;
    pub extern fn ra8_gpio_input_init(pin: u16, pull: u8) callconv(.c) Err;
    pub extern fn ra8_gpio_write(pin: u16, level: u8) callconv(.c) Err;
    pub extern fn ra8_gpio_read(pin: u16, out_level: ?*u8) callconv(.c) Err;
    pub extern fn ra8_gpio_release(pin: u16) callconv(.c) Err;

    // DMAC
    pub extern fn ra8_dmac_start_block(channel: u8, cfg: *const dmac.Config) callconv(.c) Err;
    pub extern fn ra8_dmac_software_trigger(channel: u8) callconv(.c) Err;
    pub extern fn ra8_dmac_wait_idle(channel: u8, poll_limit: u32) callconv(.c) Err;
    pub extern fn ra8_dmac_stop(channel: u8) callconv(.c) Err;

    // GPT
    pub extern fn ra8_gpt_init(channel: u8, cfg: *const gpt.Cfg) callconv(.c) Err;
    pub extern fn ra8_gpt_deinit(channel: u8) callconv(.c) Err;
    pub extern fn ra8_gpt_start(channel: u8) callconv(.c) Err;
    pub extern fn ra8_gpt_stop(channel: u8) callconv(.c) Err;
    pub extern fn ra8_gpt_read(channel: u8, out: ?*u32) callconv(.c) Err;
    pub extern fn ra8_gpt_period_set(channel: u8, period_counts: u32) callconv(.c) Err;
    pub extern fn ra8_gpt_set_duty(channel: u8, which: u8, value: u32) callconv(.c) Err;
    pub extern fn ra8_gpt_duty_cycle_set(channel: u8, pin: u8, compare_counts: u32) callconv(.c) Err;
    pub extern fn ra8_gpt_pwm_pin_configure(channel: u8, pin: u8, cfg: *const gpt.PinCfg) callconv(.c) Err;
    pub extern fn ra8_gpt_get_status(channel: u8, out_mask: *u32) callconv(.c) Err;
    pub extern fn ra8_gpt_clear_status(channel: u8, mask: u32) callconv(.c) Err;
    pub extern fn ra8_gpt_capture_configure(channel: u8, which: u8, source_mask: u32) callconv(.c) Err;
    pub extern fn ra8_gpt_capture_read(channel: u8, which: u8, out_value: ?*u32) callconv(.c) Err;

    // I2C / SPI / SCI / SCI_SPI
    pub extern fn ra8_i2c_init(channel: u8, cfg: *const i2c.Cfg) callconv(.c) Err;
    pub extern fn ra8_i2c_deinit(channel: u8) callconv(.c) Err;
    pub extern fn ra8_i2c_write(channel: u8, peripheral_7b: u8, data: ?[*]const u8, len: u32, send_stop: bool) callconv(.c) Err;
    pub extern fn ra8_i2c_read(channel: u8, peripheral_7b: u8, data: ?[*]u8, len: u32) callconv(.c) Err;
    pub extern fn ra8_spi_init(channel: u8, cfg: *const spi.Cfg) callconv(.c) Err;
    pub extern fn ra8_spi_deinit(channel: u8) callconv(.c) Err;
    pub extern fn ra8_spi_write(channel: u8, tx: ?*const anyopaque, len: u32, bit_width: u8) callconv(.c) Err;
    pub extern fn ra8_spi_write_read(channel: u8, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, bit_width: u8) callconv(.c) Err;
    pub extern fn ra8_sci_init(channel: u8, cfg: *const sci.Cfg) callconv(.c) Err;
    pub extern fn ra8_sci_deinit(channel: u8) callconv(.c) Err;
    pub extern fn ra8_sci_write_polling(channel: u8, data: ?[*]const u8, len: u32) callconv(.c) Err;
    pub extern fn ra8_sci_getc_polling(channel: u8, out_byte: ?*u8) callconv(.c) Err;
    pub extern fn ra8_sci_flush(channel: u8) callconv(.c) Err;
    pub extern fn ra8_sci_spi_init(channel: u8, cfg: ?*const sci_spi.Cfg) callconv(.c) Err;
    pub extern fn ra8_sci_spi_set_clock(channel: u8, baud_hz: u32, pclk_hz: u32) callconv(.c) Err;
    pub extern fn ra8_sci_spi_xfer(channel: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) Err;

    // RSIP / Flash / SAU / SRAM
    pub extern fn ra8_rsip_get_backend(op: u8) callconv(.c) u8;
    pub extern fn ra8_rsip_trng_read(buf: ?[*]u8, len: u32) callconv(.c) Err;
    pub extern fn ra8_rsip_sha256(msg: [*]const u8, msg_len: u32, digest: [*]u8) callconv(.c) Err;
    pub extern fn ra8_flash_extra_mram_write(mram_addr: u32, src: [*]const u8, len: u32) callconv(.c) Err;
    pub extern fn ra8_flash_arc_read(counter: u8, out_count: ?*u32) callconv(.c) Err;
    pub extern fn ra8_flash_arc_increment(counter: u8) callconv(.c) Err;
    pub extern fn ra8_sau_configure(cfg: *const sau.Cfg) callconv(.c) Err;
    pub extern fn ra8_sau_region_count() callconv(.c) u8;
    pub extern fn ra8_sram_set_boundary(bank: u8, offset: u32) callconv(.c) Err;

    // ETH / GLCDC / PDM
    pub extern fn ra8_eth_init() callconv(.c) Err;
    pub extern fn ra8_eth_deinit() callconv(.c) Err;
    pub extern fn ra8_eth_attach_handler(handler: ?eth.EventFn, ctx: ?*anyopaque) callconv(.c) void;
    pub extern fn ra8_eth_link_status(out_status: *eth.Link) callconv(.c) Err;
    pub extern fn ra8_eth_coma_bringup() callconv(.c) Err;
    pub extern fn ra8_eth_rgmii_select(port: u8) callconv(.c) Err;
    pub extern fn ra8_etha_init(port: u8, cfg: *const eth.EthaConfig) callconv(.c) Err;
    pub extern fn ra8_etha_set_mode(port: u8, mode: u8) callconv(.c) Err;
    pub extern fn ra8_rmac_init(port: u8, cfg: *const eth.RmacConfig) callconv(.c) Err;
    pub extern fn ra8_rmac_mdio_c22_read(port: u8, phy_addr: u8, reg_addr: u8, out_value: *u16) callconv(.c) Err;
    pub extern fn ra8_rmac_mdio_c22_write(port: u8, phy_addr: u8, reg_addr: u8, value: u16) callconv(.c) Err;
    pub extern fn ra8_glcdc_init(cfg: *const glcdc.Config) callconv(.c) Err;
    pub extern fn ra8_glcdc_set_background_color(argb: u32) callconv(.c) Err;
    pub extern fn ra8_glcdc_start(enable: bool) callconv(.c) Err;
    pub extern fn ra8_pdm_init() callconv(.c) Err;
    pub extern fn ra8_pdm_deinit() callconv(.c) Err;
    pub extern fn ra8_pdm_configure(ch: u8, cfg: *const pdm.Config) callconv(.c) Err;
    pub extern fn ra8_pdm_start(ch: u8) callconv(.c) Err;
    pub extern fn ra8_pdm_read_enable(ch: u8) callconv(.c) Err;
    pub extern fn ra8_pdm_read(ch: u8, out: [*]i32, max: u32, out_count: *u32) callconv(.c) Err;
    pub extern fn ra8_pdm_stream_enable(ch: u8, fn_ptr: ?pdm.StreamFn, ctx: ?*anyopaque, prio: u8) callconv(.c) Err;
    pub extern fn ra8_pdm_stop(ch: u8) callconv(.c) Err;
};
