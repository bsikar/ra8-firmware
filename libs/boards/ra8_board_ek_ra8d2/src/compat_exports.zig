//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! COMPAT(W5C): isolated temporary C-ABI export wrappers (`exports`) and
//! zero-import `@extern` bridge (`bridge`) for `ra8_board_ek_ra8d2`.
//!
//! - `exports` is pulled into `libra8_board_ek_ra8d2.a` by `src/root.zig` to
//!   satisfy `tests/support/zig/*` and `examples/*` until W5B/W5C.
//! - `bridge` lets `src/ra8_board_ek_ra8d2.zig` compile with `&.{}` imports
//!   under `build/workspace/ra8_pkgs.zig` (and share singleton state with the
//!   static archive) until W5C wires `fw_core`/`ra8_hal`/`fw_if_api`/
//!   `if_ra8_cgc`/`if_ra8_gpt`/`build_config` directly onto `ra8_board_ek_ra8d2`
//!   and replaces `ra8_board_ek_ra8d2.zig` with `board_api.zig`.
//!
//! Delete this entire file in W5C.

const clock_types = @import("internal/clock_types.zig");
const gpt_types = @import("internal/gpt_types.zig");
const hooks_mod = @import("internal/hooks.zig");
const pdm_mic = @import("internal/pdm_mic.zig");
const stream = @import("internal/stream.zig");

/// Temporary `@extern` bridge used by `src/ra8_board_ek_ra8d2.zig` while
/// `build/workspace/ra8_pkgs.zig` passes `&.{}` to the module.
pub const bridge = struct {
    fn sym(comptime T: type, comptime name: []const u8) *const T {
        return @extern(*const T, .{ .name = name });
    }

    pub fn ra8_board_lcd_panel_power_on() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_lcd_panel_power_on")();
    }
    pub fn ra8_board_glcdc_init(fmt: u8) u16 {
        return sym(fn (u8) callconv(.c) u16, "ra8_board_glcdc_init")(fmt);
    }
    pub fn ra8_board_backlight_init(initial_on: bool) u16 {
        return sym(fn (bool) callconv(.c) u16, "ra8_board_backlight_init")(initial_on);
    }
    pub fn ra8_board_backlight_set(on: bool) u16 {
        return sym(fn (bool) callconv(.c) u16, "ra8_board_backlight_set")(on);
    }
    pub fn ra8_board_backlight_set_brightness(percent: u8) u16 {
        return sym(fn (u8) callconv(.c) u16, "ra8_board_backlight_set_brightness")(percent);
    }
    pub fn ra8_board_backlight_caps(out_caps: ?*anyopaque) u16 {
        return sym(fn (?*anyopaque) callconv(.c) u16, "ra8_board_backlight_caps")(out_caps);
    }
    pub fn ra8_board_sw_init(sw_id: u8) u16 {
        return sym(fn (u8) callconv(.c) u16, "ra8_board_sw_init")(sw_id);
    }
    pub fn ra8_board_sw_read(sw_id: u8, out_pressed: ?*u8) u16 {
        return sym(fn (u8, ?*u8) callconv(.c) u16, "ra8_board_sw_read")(sw_id, out_pressed);
    }
    pub fn ra8_board_touch_open(cfg: ?*const anyopaque) u16 {
        return sym(fn (?*const anyopaque) callconv(.c) u16, "ra8_board_touch_open")(cfg);
    }
    pub fn ra8_board_uart_console_init(baud: u32) u16 {
        return sym(fn (u32) callconv(.c) u16, "ra8_board_uart_console_init")(baud);
    }
    pub fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
        return sym(fn (?[*]const u8, usize) callconv(.c) u16, "ra8_board_uart_console_write")(data, len);
    }
    pub fn ra8_board_uart_console_flush() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_uart_console_flush")();
    }
    pub fn ra8_board_io_expander_set_usbhs_host_mode() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_io_expander_set_usbhs_host_mode")();
    }
    pub fn ra8_board_clocks_init(out_rates: ?*anyopaque) u16 {
        return sym(fn (?*anyopaque) callconv(.c) u16, "ra8_board_clocks_init")(out_rates);
    }
    pub fn ra8_board_clock() *const anyopaque {
        return sym(fn () callconv(.c) *const anyopaque, "ra8_board_clock")();
    }
    pub fn ra8_board_bringup(cfg: ?*const anyopaque, out: ?*anyopaque) u16 {
        return sym(fn (?*const anyopaque, ?*anyopaque) callconv(.c) u16, "ra8_board_bringup")(cfg, out);
    }
    pub fn ra8_board_uart_console_read(out: ?[*]u8, cap: usize, out_len: ?*usize) u16 {
        return sym(fn (?[*]u8, usize, ?*usize) callconv(.c) u16, "ra8_board_uart_console_read")(out, cap, out_len);
    }
    pub fn ra8_board_led_init(led: u8) u16 {
        return sym(fn (u8) callconv(.c) u16, "ra8_board_led_init")(led);
    }
    pub fn ra8_board_led_on(led: u8) u16 {
        return sym(fn (u8) callconv(.c) u16, "ra8_board_led_on")(led);
    }
    pub fn ra8_board_led_off(led: u8) u16 {
        return sym(fn (u8) callconv(.c) u16, "ra8_board_led_off")(led);
    }
    pub fn ra8_board_led_toggle(led: u8) u16 {
        return sym(fn (u8) callconv(.c) u16, "ra8_board_led_toggle")(led);
    }
    pub fn ra8_board_sw_attach_irq(sw: u8, cb: ?*const fn (?*anyopaque) callconv(.c) void, ctx: ?*anyopaque) u16 {
        return sym(fn (u8, ?*const fn (?*anyopaque) callconv(.c) void, ?*anyopaque) callconv(.c) u16, "ra8_board_sw_attach_irq")(sw, cb, ctx);
    }
    pub fn ra8_board_get_info(out: ?*anyopaque) u16 {
        return sym(fn (?*anyopaque) callconv(.c) u16, "ra8_board_get_info")(out);
    }
    pub fn ra8_board_shared_ram(out: ?*anyopaque) u16 {
        return sym(fn (?*anyopaque) callconv(.c) u16, "ra8_board_shared_ram")(out);
    }
    pub fn ra8_board_set_hooks(next: ?*const hooks_mod.BoardHooks) void {
        sym(fn (?*const anyopaque) callconv(.c) void, "ra8_board_set_hooks")(next);
    }
    pub fn ra8_board_get_hooks(out: ?*hooks_mod.BoardHooks) void {
        sym(fn (?*anyopaque) callconv(.c) void, "ra8_board_get_hooks")(out);
    }
    pub fn ra8_board_clock_profile_to_chip(module: clock_types.Module, out_chip: ?*clock_types.Module) clock_types.ErrCode {
        return sym(fn (clock_types.Module, ?*clock_types.Module) callconv(.c) clock_types.ErrCode, "ra8_board_clock_profile_to_chip")(module, out_chip);
    }
    pub fn ra8_board_clock_profile_count(kind: u8) u8 {
        return sym(fn (u8) callconv(.c) u8, "ra8_board_clock_profile_count")(kind);
    }
    pub fn ra8_board_clock_profile_bind(clk: ?*clock_types.FwClock) u16 {
        return sym(fn (?*clock_types.FwClock) callconv(.c) u16, "ra8_board_clock_profile_bind")(clk);
    }
    pub fn ra8_board_camera_xclk_start(frequency_hz: u32) u16 {
        return sym(fn (u32) callconv(.c) u16, "ra8_board_camera_xclk_start")(frequency_hz);
    }
    pub fn ra8_board_camera_select_parallel() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_camera_select_parallel")();
    }
    pub fn ra8_board_camera_route_parallel_pins() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_camera_route_parallel_pins")();
    }
    pub fn ra8_board_camera_reset() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_camera_reset")();
    }
    pub fn ra8_board_camera_delay_ms(ctx: ?*anyopaque, milliseconds: u32) void {
        sym(fn (?*anyopaque, u32) callconv(.c) void, "ra8_board_camera_delay_ms")(ctx, milliseconds);
    }
    pub fn ra8_board_camera_i2c_ops(out: ?*anyopaque) u16 {
        return sym(fn (?*anyopaque) callconv(.c) u16, "ra8_board_camera_i2c_ops")(out);
    }
    pub fn ra8_board_camera_get_ceu_config(mode: u8, frame_bytes_max: u32, out_config: ?*anyopaque) u16 {
        return sym(fn (u8, u32, ?*anyopaque) callconv(.c) u16, "ra8_board_camera_get_ceu_config")(mode, frame_bytes_max, out_config);
    }
    pub fn ra8_board_panel_backdrop_begin(rgb888: u32) u16 {
        return sym(fn (u32) callconv(.c) u16, "ra8_board_panel_backdrop_begin")(rgb888);
    }
    pub fn ra8_board_panel_backdrop_set(rgb888: u32) u16 {
        return sym(fn (u32) callconv(.c) u16, "ra8_board_panel_backdrop_set")(rgb888);
    }
    pub fn ra8_board_pdm_mic_route() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_pdm_mic_route")();
    }
    pub fn ra8_board_pdm_mic_get_config(microphone: u8, out_config: ?*pdm_mic.Config) u16 {
        return sym(fn (u8, ?*pdm_mic.Config) callconv(.c) u16, "ra8_board_pdm_mic_get_config")(microphone, out_config);
    }
    pub fn ra8_board_console_stream(out: ?*stream.IoStream) u16 {
        return sym(fn (?*stream.IoStream) callconv(.c) u16, "ra8_board_console_stream")(out);
    }
    pub fn ra8_board_timer_to_chip(index: u8, out_chip: ?*u8) u16 {
        return sym(fn (u8, ?*u8) callconv(.c) u16, "ra8_board_timer_to_chip")(index, out_chip);
    }
    pub fn ra8_board_pwm_to_chip(index: u8, out_chip: ?*u8) u16 {
        return sym(fn (u8, ?*u8) callconv(.c) u16, "ra8_board_pwm_to_chip")(index, out_chip);
    }
    pub fn ra8_board_timer_profile_bind(handle: ?*gpt_types.FwTimer) u16 {
        return sym(fn (?*gpt_types.FwTimer) callconv(.c) u16, "ra8_board_timer_profile_bind")(handle);
    }
    pub fn ra8_board_pwm_profile_bind(handle: ?*gpt_types.FwPwm) u16 {
        return sym(fn (?*gpt_types.FwPwm) callconv(.c) u16, "ra8_board_pwm_profile_bind")(handle);
    }
    pub fn ra8_board_timer() *const gpt_types.FwTimer {
        return sym(fn () callconv(.c) *const gpt_types.FwTimer, "ra8_board_timer")();
    }
    pub fn ra8_board_pwm() *const gpt_types.FwPwm {
        return sym(fn () callconv(.c) *const gpt_types.FwPwm, "ra8_board_pwm")();
    }
    pub fn ra8_board_eth_eswm_bring_up(out_eswclk_hz: ?*u32) u16 {
        return sym(fn (?*u32) callconv(.c) u16, "ra8_board_eth_eswm_bring_up")(out_eswclk_hz);
    }
    pub fn ra8_board_eth_etha_to_config() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_eth_etha_to_config")();
    }
    pub fn ra8_board_led_pin(led: u8, out_pin: ?*u16) u16 {
        return sym(fn (u8, ?*u16) callconv(.c) u16, "ra8_board_led_pin")(led, out_pin);
    }
    pub fn ra8_board_sw_pin(sw: u8, out_pin: ?*u16) u16 {
        return sym(fn (u8, ?*u16) callconv(.c) u16, "ra8_board_sw_pin")(sw, out_pin);
    }
    pub fn ra8_board_mipi_dsi_init() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_mipi_dsi_init")();
    }
    pub fn ra8_board_io_expander_set_usbhs_device_mode() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_io_expander_set_usbhs_device_mode")();
    }
    pub fn ra8_board_io_expander_apply_project_sw4_defaults() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_io_expander_apply_project_sw4_defaults")();
    }
    pub fn ra8_board_io_expander_apply_sw4(output_byte: u8) u16 {
        return sym(fn (u8) callconv(.c) u16, "ra8_board_io_expander_apply_sw4")(output_byte);
    }
    pub fn ra8_board_io_expander_set_octospi_active() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_io_expander_set_octospi_active")();
    }
    pub fn ra8_board_usb_port_init(port: u32, role: u32) u16 {
        return sym(fn (u32, u32) callconv(.c) u16, "ra8_board_usb_port_init")(port, role);
    }
    pub fn ra8_board_usbhs_pwr_set(on: bool) u16 {
        return sym(fn (bool) callconv(.c) u16, "ra8_board_usbhs_pwr_set")(on);
    }
    pub fn ra8_board_usbhs_device_init() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_usbhs_device_init")();
    }
    pub fn ra8_board_usbhs_host_init() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_usbhs_host_init")();
    }
    pub fn ra8_board_audio_init(sample_rate_hz: u32, bit_depth: u8, channels: u8) u16 {
        return sym(fn (u32, u8, u8) callconv(.c) u16, "ra8_board_audio_init")(sample_rate_hz, bit_depth, channels);
    }
    pub fn ra8_board_audio_play_sample_block(buf: ?[*]const i16, len: u32) u16 {
        return sym(fn (?[*]const i16, u32) callconv(.c) u16, "ra8_board_audio_play_sample_block")(buf, len);
    }
    pub fn ra8_board_ethernet_init() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_ethernet_init")();
    }
    pub fn ra8_board_xspi_pins_init() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_xspi_pins_init")();
    }
    pub fn ra8_board_pmod2_spi_bus_init() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_pmod2_spi_bus_init")();
    }
    pub fn ra8_board_pmod2_spi_cs_set(asserted: bool) u16 {
        return sym(fn (bool) callconv(.c) u16, "ra8_board_pmod2_spi_cs_set")(asserted);
    }
    pub fn ra8_board_sdhi_pins_init() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_sdhi_pins_init")();
    }
    pub fn ra8_board_arduino_pin_init(pin: u16, mode: u8) u16 {
        return sym(fn (u16, u8) callconv(.c) u16, "ra8_board_arduino_pin_init")(pin, mode);
    }
    pub fn ra8_board_arduino_gpio_write(pin: u16, level: u32) u16 {
        return sym(fn (u16, u32) callconv(.c) u16, "ra8_board_arduino_gpio_write")(pin, level);
    }
    pub fn ra8_board_arduino_gpio_read(pin: u16, out_level: ?*u8) u16 {
        return sym(fn (u16, ?*u8) callconv(.c) u16, "ra8_board_arduino_gpio_read")(pin, out_level);
    }
};

/// Temporary C-ABI static archive exports instantiated ONLY by `src/root.zig`.
pub const exports = struct {
    const api = @import("board_api.zig");
    const audio = @import("internal/audio.zig");
    const board_info = @import("internal/board_info.zig");
    const glcdc_pins = @import("internal/glcdc_pins.zig");
    const usbhs = @import("internal/usbhs.zig");
    const vocab = @import("internal/vocab.zig");

    export fn ra8_board_shared_ram(out: ?*anyopaque) u16 {
        return api.abi.ra8_board_shared_ram(out);
    }
    export fn ra8_board_console_stream(out: ?*stream.IoStream) u16 {
        return api.console_stream.open(out);
    }
    export fn ra8_board_usb_port_init(port: u32, role: u32) u16 {
        return api.usb.portInit(port, role);
    }
    export fn ra8_board_bringup(cfg: ?*const anyopaque, out: ?*anyopaque) u16 {
        return api.abi.ra8_board_bringup(cfg, out);
    }
    export fn ra8_board_clock_profile_to_chip(
        module: clock_types.Module,
        out_chip: ?*clock_types.Module,
    ) clock_types.ErrCode {
        return api.clock.profileToChip(module, out_chip);
    }
    export fn ra8_board_clock_profile_count(kind: u8) u8 {
        return api.clock.profileCount(kind);
    }
    export fn ra8_board_clock_profile_bind(clk: ?*clock_types.FwClock) clock_types.ErrCode {
        return api.clock.profileBind(clk);
    }
    export fn ra8_board_clock() *const clock_types.FwClock {
        return api.clock.handle();
    }
    export fn ra8_board_clocks_init(out_rates: ?*anyopaque) u16 {
        return api.abi.ra8_board_clocks_init(out_rates);
    }
    export fn ra8_board_uart_console_init(baud: u32) u16 {
        return api.abi.ra8_board_uart_console_init(baud);
    }
    export fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
        return api.abi.ra8_board_uart_console_write(data, len);
    }
    export fn ra8_board_uart_console_read(out: ?[*]u8, cap: usize, out_len: ?*usize) u16 {
        return api.abi.ra8_board_uart_console_read(out, cap, out_len);
    }
    export fn ra8_board_uart_console_flush() u16 {
        return api.abi.ra8_board_uart_console_flush();
    }
    export fn ra8_board_set_hooks(next: ?*const anyopaque) void {
        api.abi.ra8_board_set_hooks(@ptrCast(@alignCast(next)));
    }
    export fn ra8_board_get_hooks(out: ?*anyopaque) void {
        api.abi.ra8_board_get_hooks(@ptrCast(@alignCast(out)));
    }
    export fn ra8_board_ethernet_init() u16 {
        return api.ethernet.init();
    }
    export fn ra8_board_eth_eswm_bring_up(out_eswclk_hz: ?*u32) u16 {
        return api.internal.ethEswmBringUp(out_eswclk_hz);
    }
    export fn ra8_board_eth_etha_to_config() u16 {
        return api.internal.ethEthaToConfig();
    }
    export fn ra8_board_camera_get_ceu_config(
        mode: u8,
        frame_bytes_max: u32,
        out_config: ?*anyopaque,
    ) u16 {
        return api.camera.getCeuConfig(mode, frame_bytes_max, out_config);
    }
    export fn ra8_board_camera_xclk_start(frequency_hz: u32) u16 {
        return api.camera.xclkStart(frequency_hz);
    }
    export fn ra8_board_camera_select_parallel() u16 {
        return api.camera.selectParallel();
    }
    export fn ra8_board_camera_route_parallel_pins() u16 {
        return api.camera.routeParallelPins();
    }
    export fn ra8_board_camera_reset() u16 {
        return api.camera.reset();
    }
    export fn ra8_board_camera_delay_ms(ctx: ?*anyopaque, milliseconds: u32) void {
        api.camera.delayMs(ctx, milliseconds);
    }
    export fn ra8_board_audio_init(sample_rate_hz: u32, bit_depth: u8, channels: u8) u16 {
        return api.audio.init(sample_rate_hz, bit_depth, channels);
    }
    export fn ra8_board_audio_play_sample_block(buf: ?[*]const i16, len: u32) u16 {
        return audio.playSampleBlock(buf, len);
    }
    export fn ra8_board_io_expander_set_usbhs_device_mode() u16 {
        return api.io_expander.setUsbhsDeviceMode();
    }
    export fn ra8_board_io_expander_set_usbhs_host_mode() clock_types.ErrCode {
        return api.io_expander.setUsbhsHostMode();
    }
    export fn ra8_board_io_expander_apply_project_sw4_defaults() u16 {
        return api.io_expander.applyProjectSw4Defaults();
    }
    export fn ra8_board_io_expander_apply_sw4(output_byte: u8) u16 {
        return api.io_expander.applySw4(output_byte);
    }
    export fn ra8_board_io_expander_set_octospi_active() u16 {
        return api.io_expander.setOctospiActive();
    }
    export fn ra8_board_usbhs_pwr_set(on: bool) u16 {
        return api.usb.hsPowerSet(on);
    }
    export fn ra8_board_usbhs_device_init() u16 {
        return api.usb.hsDeviceInit();
    }
    export fn ra8_board_usbhs_host_init() u16 {
        return api.usb.hsHostInit();
    }
    export fn ra8_board_pdm_mic_route() u16 {
        return api.pdm.micRoute();
    }
    export fn ra8_board_pdm_mic_get_config(microphone: u8, out_config: ?*pdm_mic.Config) u16 {
        return api.pdm.micGetConfig(microphone, out_config);
    }
    export fn ra8_board_touch_open(cfg: ?*const anyopaque) u16 {
        return api.abi.ra8_board_touch_open(cfg);
    }
    export fn ra8_board_camera_i2c_ops(out: ?*anyopaque) u16 {
        return api.camera.i2cOps(out);
    }
    export fn ra8_board_get_info(out: ?*anyopaque) u16 {
        return api.abi.ra8_board_get_info(out);
    }
    export fn ra8_board_led_pin(led: u8, out_pin: ?*u16) u16 {
        const dst = out_pin orelse return vocab.Err.invalid_arg;
        return api.leds.pin(led, dst);
    }
    export fn ra8_board_led_init(led: u8) u16 {
        return api.leds.init(led);
    }
    export fn ra8_board_led_on(led: u8) u16 {
        return api.leds.on(led);
    }
    export fn ra8_board_led_off(led: u8) u16 {
        return api.leds.off(led);
    }
    export fn ra8_board_led_toggle(led: u8) u16 {
        return api.leds.toggle(led);
    }
    export fn ra8_board_sw_pin(sw: u8, out_pin: ?*u16) u16 {
        const dst = out_pin orelse return vocab.Err.invalid_arg;
        return api.switches.pin(sw, dst);
    }
    export fn ra8_board_sw_init(sw: u8) u16 {
        return api.switches.init(sw);
    }
    export fn ra8_board_sw_read(sw: u8, out_pressed: ?*u8) u16 {
        return api.abi.ra8_board_sw_read(sw, out_pressed);
    }
    export fn ra8_board_sw_attach_irq(
        sw: u8,
        cb: ?*const fn (?*anyopaque) callconv(.c) void,
        ctx: ?*anyopaque,
    ) u16 {
        return api.switches.attachIrq(sw, cb, ctx);
    }
    export fn ra8_board_glcdc_init(fmt: u8) u16 {
        return api.panel.glcdcInit(fmt);
    }
    export fn ra8_board_panel_backdrop_begin(rgb888: u32) u16 {
        return api.backdrop.begin(rgb888);
    }
    export fn ra8_board_panel_backdrop_set(rgb888: u32) u16 {
        return api.backdrop.set(rgb888);
    }
    export fn ra8_board_lcd_panel_power_on() u16 {
        return api.panel.powerOn();
    }
    export fn ra8_board_backlight_set(on: bool) u16 {
        return api.panel.backlightSet(on);
    }
    export fn ra8_board_backlight_init(initial_on: bool) u16 {
        return api.panel.backlightInit(initial_on);
    }
    export fn ra8_board_backlight_caps(out_caps: ?*anyopaque) u16 {
        return api.abi.ra8_board_backlight_caps(out_caps);
    }
    export fn ra8_board_backlight_set_brightness(percent: u8) u16 {
        return api.panel.backlightBrightness(percent);
    }
    export fn ra8_board_mipi_dsi_init() u16 {
        return api.panel.mipiDsiInit();
    }
    export fn ra8_board_xspi_pins_init() u16 {
        return api.pins.xspiInit();
    }
    export fn ra8_board_pmod2_spi_bus_init() u16 {
        return api.pins.pmod2SpiInit();
    }
    export fn ra8_board_pmod2_spi_cs_set(asserted: bool) u16 {
        return api.pins.pmod2SpiCsSet(asserted);
    }
    export fn ra8_board_sdhi_pins_init() u16 {
        return api.pins.sdhiInit();
    }
    export fn ra8_board_arduino_pin_init(pin: u16, mode: u8) u16 {
        return api.pins.arduinoPinInit(pin, mode);
    }
    export fn ra8_board_arduino_gpio_write(pin: u16, level: u32) u16 {
        return api.pins.arduinoGpioWrite(pin, level);
    }
    export fn ra8_board_arduino_gpio_read(pin: u16, out_level: ?*u8) u16 {
        const dst = out_level orelse return vocab.Err.invalid_arg;
        return api.pins.arduinoGpioRead(pin, dst);
    }
    export fn ra8_board_timer_to_chip(index: u8, out_chip: ?*u8) u16 {
        return api.gpt_profile.timerToChip(index, out_chip);
    }
    export fn ra8_board_pwm_to_chip(index: u8, out_chip: ?*u8) u16 {
        return api.gpt_profile.pwmToChip(index, out_chip);
    }
    export fn ra8_board_timer_profile_bind(tmr: ?*gpt_types.FwTimer) u16 {
        return api.gpt_profile.timerProfileBind(tmr);
    }
    export fn ra8_board_pwm_profile_bind(pwm: ?*gpt_types.FwPwm) u16 {
        return api.gpt_profile.pwmProfileBind(pwm);
    }
    export fn ra8_board_timer() *const gpt_types.FwTimer {
        return api.gpt_profile.timer();
    }
    export fn ra8_board_pwm() *const gpt_types.FwPwm {
        return api.gpt_profile.pwm();
    }

    comptime {
        @export(&usbhs.probe, .{ .name = "g_usbhs_probe" });
        @export(&usbhs.role_probe, .{ .name = "g_usbhs_role_pin_probe" });
        @export(&usbhs.role_err, .{ .name = "g_usbhs_role_pin_err" });

        @export(&c_board_name, .{ .name = "ra8_board_name" });
        @export(&c_board_doc_rev, .{ .name = "ra8_board_doc_rev" });
        @export(&c_board_mcu, .{ .name = "ra8_board_mcu" });

        @export(&c_glcdc_rgb888_pins, .{ .name = "g_ra8_board_glcdc_rgb888_pins" });
        @export(&c_glcdc_rgb666_pins, .{ .name = "g_ra8_board_glcdc_rgb666_pins" });
        @export(&c_glcdc_rgb565_pins, .{ .name = "g_ra8_board_glcdc_rgb565_pins" });
        @export(&c_glcdc_rgb888_pin_count, .{ .name = "g_ra8_board_glcdc_rgb888_pin_count" });
        @export(&c_glcdc_rgb666_pin_count, .{ .name = "g_ra8_board_glcdc_rgb666_pin_count" });
        @export(&c_glcdc_rgb565_pin_count, .{ .name = "g_ra8_board_glcdc_rgb565_pin_count" });
    }

    const c_board_name: [*:0]const u8 = board_info.name.ptr;
    const c_board_doc_rev: [*:0]const u8 = board_info.doc_rev.ptr;
    const c_board_mcu: [*:0]const u8 = board_info.mcu.ptr;

    const CGlcdcPin = extern struct {
        signal: [*:0]const u8,
        pin: u16,
    };

    fn cTable(comptime table: []const glcdc_pins.Entry) [table.len]CGlcdcPin {
        var out: [table.len]CGlcdcPin = undefined;
        for (table, 0..) |entry, i| out[i] = .{ .signal = entry.signal.ptr, .pin = entry.pin };
        return out;
    }

    const c_glcdc_rgb888_pins = cTable(&glcdc_pins.rgb888);
    const c_glcdc_rgb666_pins = cTable(&glcdc_pins.rgb666);
    const c_glcdc_rgb565_pins = cTable(&glcdc_pins.rgb565);
    const c_glcdc_rgb888_pin_count: u32 = glcdc_pins.rgb888.len;
    const c_glcdc_rgb666_pin_count: u32 = glcdc_pins.rgb666.len;
    const c_glcdc_rgb565_pin_count: u32 = glcdc_pins.rgb565.len;
};
