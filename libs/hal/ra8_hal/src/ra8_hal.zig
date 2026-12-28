//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_hal` (zero `export fn` emissions).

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
    pub extern fn ra8_dma_dispatch_complete(channel: u8) callconv(.c) void;
    pub extern fn ra8_dma_channel_is_busy(channel: u8, out_busy: ?*bool) callconv(.c) u16;
    pub extern fn ra8_dma_release(channel: u8) callconv(.c) u16;
    pub extern fn ra8_dma_request(req: ?*const anyopaque, out_channel: ?*u8) callconv(.c) Err;
    pub extern fn ra8_dma_deinit() callconv(.c) Err;
    // CGC / MSTP / ISR / PFS / GPIO
    pub extern fn ra8_cgc_init() callconv(.c) Err;
    pub extern fn ra8_cgc_get_clock_hz(id: u8, out_hz: ?*u32) callconv(.c) Err;
    pub extern fn ra8_cgc_eswclk_init() callconv(.c) Err;
    pub extern fn ra8_cgc_eswclk_hz(out_hz: ?*u32) callconv(.c) Err;
    pub extern fn ra8_mstp_init() callconv(.c) Err;
    pub extern fn ra8_mstp_enable(id: u16) callconv(.c) Err;
    pub extern fn ra8_mstp_disable(id: u16) callconv(.c) Err;
    pub extern fn ra8_isr_globals_enable() callconv(.c) void;
    pub extern fn ra8_isr_globals_disable() callconv(.c) void;
    pub inline fn ra8_rtc_init() Err {
        return direct.ra8_rtc_init();
    }
    pub extern fn ra8_rtc_deinit() callconv(.c) Err;
    pub inline fn ra8_rtc_set(dt: ?*const anyopaque) Err {
        return direct.ra8_rtc_set(dt);
    }
    pub inline fn ra8_rtc_get(out: ?*anyopaque) Err {
        return direct.ra8_rtc_get(out);
    }
    pub inline fn ra8_rtc_set_alarm(alarm: ?*const anyopaque) Err {
        return direct.ra8_rtc_set_alarm(alarm);
    }
    pub extern fn ra8_rtc_set_irq_enable(mask: u8) callconv(.c) Err;
    pub extern fn ra8_npu_init() callconv(.c) Err;
    pub extern fn ra8_npu_deinit() callconv(.c) Err;
    pub extern fn ra8_npu_reset() callconv(.c) Err;
    pub extern fn ra8_npu_read_id(out_id: ?*u32) callconv(.c) Err;
    pub extern fn ra8_npu_submit(job: ?*const anyopaque) callconv(.c) Err;
    pub extern fn ra8_npu_run() callconv(.c) Err;
    pub extern fn ra8_npu_wait() callconv(.c) Err;
    pub extern fn ra8_sdcard_init(cfg: ?*const anyopaque) callconv(.c) Err;
    pub extern fn ra8_sdcard_read_blocks(lba: u32, buf: ?[*]u8, count: u32) callconv(.c) Err;
    pub extern fn ra8_sdcard_write_blocks(lba: u32, buf: ?[*]const u8, count: u32) callconv(.c) Err;
    pub extern fn ra8_sdcard_get_capacity(out_blocks: ?*u32) callconv(.c) Err;
    pub extern fn ra8_flash_init(cfg: ?*const anyopaque) callconv(.c) Err;
    pub extern fn ra8_reset_init() callconv(.c) Err;
    pub extern fn ra8_reset_get_cause(out: ?*u8) callconv(.c) Err;
    pub inline fn ra8_wdt_refresh_for(which: u8) Err {
        return direct.ra8_wdt_refresh_for(which);
    }
    pub extern fn fw_audio_source_pdm_init(source: ?*anyopaque, state: ?*anyopaque, cfg: ?*const anyopaque) callconv(.c) Err;
    pub extern fn fw_camera_source_ceu_init(source: ?*anyopaque, state: ?*anyopaque, cfg: ?*const anyopaque) callconv(.c) Err;
    pub extern fn fw_camera_ov5640_open(source: ?*anyopaque, state: ?*anyopaque, sensor: ?*anyopaque, mode: u8, cfg: ?*const anyopaque) callconv(.c) Err;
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
    pub extern fn ra8_dmac_start_block(channel: u8, cfg: *const dmac.Config) callconv(.c) Err;
    pub extern fn ra8_dmac_software_trigger(channel: u8) callconv(.c) Err;
    pub extern fn ra8_dmac_wait_idle(channel: u8, poll_limit: u32) callconv(.c) Err;
    pub extern fn ra8_dmac_stop(channel: u8) callconv(.c) Err;

    // GPT
    pub extern fn ra8_gpt_init(channel: u8, cfg: *const gpt.Cfg) callconv(.c) Err;
    pub extern fn ra8_gpt_deinit(ch: u8) callconv(.c) Err;
    pub extern fn ra8_gpt_start(ch: u8) callconv(.c) Err;
    pub extern fn ra8_gpt_stop(channel: u8) callconv(.c) Err;
    pub extern fn ra8_gpt_read(channel: u8, out: ?*u32) callconv(.c) Err;
    pub extern fn ra8_gpt_period_set(ch: u8, period: u32) callconv(.c) Err;
    pub extern fn ra8_gpt_set_duty(channel: u8, which: u8, value: u32) callconv(.c) Err;
    pub extern fn ra8_gpt_duty_cycle_set(ch: u8, pin: u8, compare: u32) callconv(.c) Err;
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
    pub extern fn ra8_sci_init(channel: u8, cfg: *const sci.Cfg) callconv(.c) Err;
    pub inline fn ra8_sci_deinit(channel: u8) Err {
        return direct.ra8_sci_deinit(channel);
    }
    pub extern fn ra8_sci_write_polling(channel: u8, data: ?[*]const u8, len: u32) callconv(.c) Err;
    pub extern fn ra8_sci_getc_polling(channel: u8, out_byte: ?*u8) callconv(.c) Err;
    pub extern fn ra8_sci_flush(channel: u8) callconv(.c) Err;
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
    pub extern fn ra8_rsip_get_backend(op: u8) callconv(.c) u8;
    pub extern fn ra8_rsip_trng_read(buf: ?[*]u8, len: u32) callconv(.c) Err;
    pub extern fn ra8_rsip_sha256(msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8) callconv(.c) Err;
    pub extern fn ra8_flash_extra_mram_write(mram_addr: u32, src: [*]const u8, len: u32) callconv(.c) Err;
    pub extern fn ra8_flash_arc_read(counter: u8, out_count: ?*u32) callconv(.c) Err;
    pub extern fn ra8_flash_arc_increment(counter: u8) callconv(.c) Err;
    pub inline fn ra8_sau_configure(cfg: *const sau.Cfg) Err {
        return direct.ra8_sau_configure(cfg);
    }
    pub inline fn ra8_sau_region_count() u8 {
        return direct.ra8_sau_region_count();
    }
    pub extern fn ra8_sram_set_boundary(bank: u8, offset: u32) callconv(.c) Err;

    // ETH / GLCDC / PDM
    pub extern fn ra8_eth_init() callconv(.c) Err;
    pub extern fn ra8_eth_open(cfg: ?*const eth.Cfg) callconv(.c) Err;
    pub extern fn ra8_eth_close() callconv(.c) Err;
    pub extern fn ra8_eth_write(buf: [*]const u8, len: u32) callconv(.c) Err;
    pub extern fn ra8_eth_read(buf: [*]u8, max_len: u32, got_len: *u32) callconv(.c) Err;
    pub extern fn ra8_eth_deinit() callconv(.c) Err;
    pub extern fn ra8_eth_attach_handler(handler: ?eth.EventFn, ctx: ?*anyopaque) callconv(.c) void;
    pub extern fn ra8_eth_link_status(out_status: *eth.Link) callconv(.c) Err;
    pub const ra8_eth_coma_bringup = eth_api.coma.ra8_eth_coma_bringup;
    pub extern fn ra8_eth_rgmii_select(port: u8) callconv(.c) Err;
    pub inline fn ra8_etha_init(port: u8, cfg: *const eth.EthaConfig) Err {
        return etha.ra8_etha_init(port, @ptrCast(cfg));
    }
    pub const ra8_etha_set_mode = etha.ra8_etha_set_mode;
    pub extern fn ra8_rmac_init(port: u8, cfg: *const eth.RmacConfig) callconv(.c) Err;
    pub extern fn ra8_rmac_mdio_c22_read(port: u8, phy_addr: u8, reg_addr: u8, out_value: *u16) callconv(.c) Err;
    pub extern fn ra8_rmac_mdio_c22_write(port: u8, phy_addr: u8, reg_addr: u8, value: u16) callconv(.c) Err;
    pub inline fn ra8_glcdc_set_background_color(argb: u32) Err {
        return direct.ra8_glcdc_set_background_color(argb);
    }
    pub extern fn ra8_glcdc_start(enable: bool) callconv(.c) Err;
    pub extern fn ra8_pdm_init() callconv(.c) Err;
    pub extern fn ra8_pdm_deinit() callconv(.c) Err;
    pub extern fn ra8_pdm_configure(ch: u8, cfg: *const pdm.Config) callconv(.c) Err;
    pub extern fn ra8_pdm_start(ch: u8) callconv(.c) Err;
    pub extern fn ra8_pdm_read_enable(ch: u8) callconv(.c) Err;
    pub extern fn ra8_pdm_read(ch: u8, out: ?[*]i32, max: u32, out_count: ?*u32) callconv(.c) Err;
    pub extern fn ra8_pdm_stream_enable(ch: u8, fn_ptr: ?pdm.StreamFn, ctx: ?*anyopaque, prio: u8) callconv(.c) Err;
    pub extern fn ra8_pdm_stop(ch: u8) callconv(.c) Err;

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
    pub extern fn ra8_flash_set_window(low: usize, high: usize) callconv(.c) Err;
    pub extern fn ra8_flash_write_block(mram_addr: u32, src: [*]const u8, len: u32, world: u8) callconv(.c) Err;
    pub extern fn ra8_usb_host_init(speed: u8) callconv(.c) Err;
    pub extern fn ra8_usb_host_deinit(speed: u8) callconv(.c) Err;
    pub extern fn ra8_usb_host_bus_reset(speed: u8, assert_reset: bool) callconv(.c) Err;
    pub extern fn ra8_usb_host_set_uact(speed: u8, enable: bool) callconv(.c) Err;
    pub extern fn ra8_usb_host_set_target(speed: u8, dev_addr: u8) callconv(.c) Err;
    pub extern fn ra8_usb_host_line_state(speed: u8) callconv(.c) Err;
    pub extern fn ra8_usb_host_control_xfer(speed: u8, setup: ?*const anyopaque, data: ?[*]u8, data_len: u16, out_received: ?*u16) callconv(.c) Err;
    pub extern fn ra8_usb_device_init(speed: u8) callconv(.c) Err;
    pub extern fn ra8_usb_device_deinit(speed: u8) callconv(.c) Err;
    pub extern fn ra8_usb_device_attach(speed: u8, attached: bool) callconv(.c) Err;
    pub extern fn ra8_usb_attach_handler(speed: u8, fn_ptr: ?*const anyopaque, ctx: ?*anyopaque) callconv(.c) void;
    pub extern fn ra8_usb_dispatch(speed: u8) callconv(.c) void;
    pub extern fn ra8_usb_intsts0_snapshot(speed: u8) callconv(.c) u16;
    pub extern fn ra8_usb_clear_status(speed: u8, mask: u16) callconv(.c) Err;
    pub extern fn ra8_usb_device_busreset_rearm(speed: u8) callconv(.c) Err;
    pub extern fn ra8_usb_configure_endpoint(speed: u8, pipe_num: u8, ep_num: u8, dir: u8, ep_type: u8, max_pkt: u16) callconv(.c) Err;
    pub extern fn ra8_usb_stall_endpoint(speed: u8, pipe_num: u8) callconv(.c) Err;
    pub extern fn ra8_usb_queue_in(speed: u8, pipe_num: u8, data: ?[*]const u8, len: u16) callconv(.c) Err;
    pub extern fn ra8_usb_queue_out(speed: u8, pipe_num: u8, buf: [*]u8, inout_len: *u16, rearm: bool) callconv(.c) Err;
    pub extern fn ra8_usb_rearm_out_pipe(speed: u8, pipe_num: u8) callconv(.c) Err;
    pub extern fn ra8_usb_park_out_pipe(speed: u8, pipe_num: u8) callconv(.c) Err;
    pub extern fn ra8_usb_read_setup_unconditional(speed: u8, out_setup: *usb.Setup) callconv(.c) Err;
    pub extern fn ra8_usb_control_response(speed: u8, accept: bool) callconv(.c) Err;
    pub extern fn ra8_usb_dcp_in_data(speed: u8, data: ?[*]const u8, len: u16) callconv(.c) Err;
    pub extern fn ra8_usb_dcp_out_arm(speed: u8) callconv(.c) Err;
    pub extern fn ra8_usb_dcp_out_read(speed: u8, buf: [*]u8, max_len: u16, out_received: *u16) callconv(.c) Err;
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
    pub extern fn ra8_glcdc_init(cfg: ?*const anyopaque) callconv(.c) Err;
    pub inline fn ra8_glcdc_layer1_show(fb_addr: usize) Err {
        return direct.ra8_glcdc_layer1_show(fb_addr);
    }
    pub extern fn ra8_glcdc_deinit() callconv(.c) Err;
    pub extern fn ra8_ceu_init(cfg: ?*const anyopaque) callconv(.c) Err;
    pub extern fn ra8_ceu_deinit() callconv(.c) Err;
    pub extern fn ra8_ceu_reset() callconv(.c) Err;
    pub extern fn ra8_ceu_clear_status(event_bits: u32) callconv(.c) Err;
    pub extern fn ra8_ceu_status_snapshot(out_status: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_ceu_capture_start_ex(buffers: ?*const anyopaque) callconv(.c) Err;
    pub inline fn ra8_wdt_init(cfg: ?*const anyopaque) Err {
        return direct.ra8_wdt_init(cfg);
    }
    pub inline fn ra8_wdt_refresh_deferred() void {
        direct.ra8_wdt_refresh_deferred();
    }
    pub extern fn ra8_rsip_aes128_install_plain(key: ?[*]const u8, out: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_rsip_aes256_install_plain(key: ?[*]const u8, out: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_rsip_aes_gcm(key: ?*const anyopaque, dir: u8, iv: ?[*]const u8, aad: ?[*]const u8, aad_len: u32, in: ?[*]const u8, out: ?[*]u8, in_len: u32, tag_buf: ?[*]u8) callconv(.c) Err;
    pub extern fn ra8_rsip_chacha20_install_plain(key: ?[*]const u8, out: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_rsip_chacha20_poly1305(key: ?*const anyopaque, dir: u8, nonce: ?[*]const u8, aad: ?[*]const u8, aad_len: u32, in: ?[*]const u8, out: ?[*]u8, in_len: u32, tag_buf: ?[*]u8) callconv(.c) Err;
    pub inline fn ra8_pwr_init() Err {
        return direct.ra8_pwr_init();
    }
    pub extern fn ra8_isr_init() callconv(.c) Err;
    pub extern fn ra8_isr_register(event: u16, handler: ?*const anyopaque, ctx: ?*anyopaque, priority: u8, out_slot: ?*u16) callconv(.c) Err;
    pub extern fn ra8_isr_lookup_slot(event: u16, out_slot: *u16) callconv(.c) Err;
    pub extern fn ra8_dma_init() callconv(.c) Err;
    pub extern fn ra8_cgc_pll2_enable(mul_int: u8, mul_quarters: u8, p_div_code: u8) callconv(.c) Err;
    pub extern fn ra8_cgc_usbfs_clock_enable() callconv(.c) Err;
    pub extern fn ra8_cgc_usbhs_pll_enable() callconv(.c) Err;
    pub extern fn ra8_cpu1_release(entry: ?*anyopaque, sp: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_ipc_init(cfg: ?*const anyopaque) callconv(.c) Err;
    pub extern fn ra8_ipc_attach_event_handler(channel: u8, event_id: u8, cb: ?*const anyopaque, ctx: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_ipc_install_isr(unit: u8, prio: u8) callconv(.c) Err;
    pub extern fn ra8_ipc_send_event(channel: u8, event_id: u8) callconv(.c) Err;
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
    pub extern fn ra8_drw_init(cfg: ?*const anyopaque) callconv(.c) Err;
    pub extern fn ra8_drw_fill_rect(rect: ?*const anyopaque) callconv(.c) Err;
    pub extern fn ra8_drw_wait_idle(poll_budget: u32) callconv(.c) Err;
    pub extern fn ra8_drw_deinit() callconv(.c) Err;
    pub extern fn ra8_adc_init() callconv(.c) Err;
    pub extern fn ra8_adc_read_channel(channel: u8, out_raw: *u16) callconv(.c) Err;
    pub extern fn ra8_dac_b_init() callconv(.c) Err;
    pub extern fn ra8_dac_b_write(channel: u8, value: u16) callconv(.c) Err;
    pub extern fn ra8_acmphs_init() callconv(.c) Err;
    pub extern fn ra8_acmphs_read_output(channel: u8, out: *u8) callconv(.c) Err;
    pub inline fn ra8_crc_init(poly: u8) Err {
        return direct.ra8_crc_init(poly);
    }
    pub inline fn ra8_crc_compute(data: [*]const u8, len: u32, out_crc: *u32) Err {
        return direct.ra8_crc_compute(data, len, out_crc);
    }
    pub inline fn ra8_sdramc_init() Err {
        return direct.ra8_sdramc_init();
    }
    pub extern fn ra8_xspi_init(instance: u8, mode: u32) callconv(.c) Err;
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
    pub extern fn ra8_xspi_get_status(instance: u8, out_mask: ?*u32) callconv(.c) Err;
    pub extern fn ra8_sci_putc_polling(channel: u8, byte: u8) callconv(.c) Err;
    pub extern fn ra8_i3c_init(channel: u8, cfg: ?*const anyopaque) callconv(.c) Err;
    pub extern fn ra8_i3c_write(channel: u8, target_7b: u8, data: ?[*]const u8, len: u32, repeated_start: bool) callconv(.c) Err;
    pub extern fn ra8_i3c_read(channel: u8, target_7b: u8, out_buf: ?[*]u8, len: u32, repeated_start: bool) callconv(.c) Err;
    pub inline fn ra8_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) Err {
        return direct.ra8_spi_xfer8(channel, tx, rx);
    }
    pub inline fn ra8_spi_read(channel: u8, rx: ?*anyopaque, len: u32, bit_width: u8) Err {
        return direct.ra8_spi_read(channel, rx, len, bit_width);
    }
    pub extern fn ra8_touch_open(cfg: ?*const anyopaque) callconv(.c) Err;
    pub extern fn ra8_touch_read(out_points: ?*anyopaque, max_count: u8, got_count: *u8) callconv(.c) Err;
    pub inline fn ra8_mpc_set_open_drain(port: u8, pin_index: u8, enable: bool) Err {
        return direct.ra8_mpc_set_open_drain(port, pin_index, enable);
    }
    pub inline fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: ?*const anyopaque) Err {
        return direct.ra8_icu_configure_irq_pin(irq_num, cfg);
    }
    pub extern fn ra8_mipi_phy_init(cfg: ?*const anyopaque) callconv(.c) Err;
    pub extern fn ra8_mipi_dsi_init(cfg: ?*const anyopaque) callconv(.c) Err;
    pub extern fn ra8_mipi_dsi_hs_clock_start() callconv(.c) Err;
    pub extern fn ra8_ssie_init(channel: u8, cfg: ?*const anyopaque) callconv(.c) Err;
    pub extern fn ra8_ssie_write_buffer(channel: u8, data: ?*const anyopaque, len: u16, out_written: *u16) callconv(.c) Err;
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
