//! E-reader device chrome -- Library + Reading screens.

const abi = @import("ui_api.zig");
const state = @import("ui_state.zig");
const chrome = @import("ui_chrome.zig");
const input = @import("ereader_ui_input.zig");

comptime {
    _ = state;
}

const s_panel_timing: abi.GlcdcTiming = .{};
var s_pclka_hz: u32 = 0;

fn panicHalt() noreturn {
    _ = abi.ra8_board_led_on(abi.k_ra8_board_led_red);
    while (true) {
        asm volatile ("wfi");
    }
}

fn displayBindGfx(fb: *const abi.DisplayFb) u32 {
    if (fb.pixels == null) return 2;
    const gfx_fmt: u8 = switch (fb.pixfmt) {
        abi.k_display_pixfmt_rgb565 => abi.k_ra8_gfx_format_rgb565,
        abi.k_display_pixfmt_rgb888 => abi.k_ra8_gfx_format_rgb888,
        2, 3 => return abi.k_ra8_err_not_supported,
        else => return abi.k_ra8_err_invalid_arg,
    };
    const surf: abi.GfxSurface = .{
        .pixels = fb.pixels,
        .w = fb.width_px,
        .h = fb.height_px,
        .stride_bytes = fb.stride_bytes,
        .fmt = gfx_fmt,
    };
    return abi.fw_gfx_init_surface(&surf);
}

fn bringupClocks() void {
    const cfg: abi.BringupCfg = .{
        .leds_mask = abi.k_ra8_board_bringup_led1 | abi.k_ra8_board_bringup_led3,
        .enable_interrupts = true,
    };
    var out: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&cfg, &out) != abi.k_ra8_ok) panicHalt();
}

fn bringupPanel() void {
    abi.ra8_delay_ms(abi.k_er_settle_ms);
    if (abi.ra8_sdramc_init() != abi.k_ra8_ok) panicHalt();
    const k_er_display_cfg: abi.DisplayCfg = .{
        .iface = &abi.k_display_backend_lcd_ra8_glcdc,
        .framebuffer = &state.s_framebuffer,
        .framebuffer_bytes = @sizeOf(@TypeOf(state.s_framebuffer)),
        .width_px = abi.k_er_fb_w,
        .height_px = abi.k_er_fb_h,
        .pixfmt = abi.k_display_pixfmt_rgb565,
        .panel_timing = &s_panel_timing,
    };
    if (abi.display_init(&k_er_display_cfg, &state.s_display) != abi.k_ra8_ok) panicHalt();
    const disp = state.s_display orelse panicHalt();
    if (abi.display_get_framebuffer(disp, &state.s_fb) != abi.k_ra8_ok) panicHalt();
}

fn bringupGfx() void {
    if (displayBindGfx(&state.s_fb) != abi.k_ra8_ok) panicHalt();
}

fn bringupTouch() void {
    const cfg: abi.Ra8BoardTouchCfg = .{
        .max_points = abi.k_er_touch_max_points,
        .irq_pin = abi.k_ra8_touch_irq_pin_unset,
    };
    _ = abi.ra8_board_touch_open(&cfg);
}

fn tryLoadFont() void {
    if (abi.ra8_cgc_get_clock_hz(abi.k_ra8_clock_id_pclka, &s_pclka_hz) != abi.k_ra8_ok) return;
    const cfg: abi.Ra8SdfontCfg = .{
        .spi_channel = abi.k_er_spi_chan,
        .sck = abi.k_ra8_board_pmod2_spi_sck,
        .cipo = abi.k_ra8_board_pmod2_spi_cipo,
        .copi = abi.k_ra8_board_pmod2_spi_copi,
        .cs = abi.k_ra8_board_pmod2_spi_cs,
        .pclka_hz = s_pclka_hz,
        .filename = "FONT.OTF",
        .provision_blob = null,
        .provision_len = 0,
    };
    var got: u32 = 0;
    if (abi.ra8_sdfont_load(&cfg, &state.s_font_buf, abi.k_er_font_cap, &got, null) != abi.k_ra8_ok) return;
    state.s_font_len = got;
    state.s_have_font = true;
}

pub fn main() void {
    bringupClocks();
    bringupPanel();
    bringupGfx();
    bringupTouch();
    _ = abi.fw_batt_monitor_init(&state.s_batt_mon);
    _ = abi.ra8_board_sw_init(abi.k_ra8_board_sw1);
    _ = abi.ra8_board_sw_init(abi.k_ra8_board_sw2);
    tryLoadFont();

    _ = abi.display_policy_init(&chrome.s_policy, abi.k_display_policy_fast_clean, abi.k_er_clean_every);
    _ = abi.fw_ui_nav_init(&state.s_nav, abi.k_er_screen_library);
    chrome.appsInit();
    chrome.renderCurrent();
    chrome.flushEvent(abi.k_display_event_open);

    while (true) {
        input.pollTouch();
        input.pollButtons();
        input.figureZoomTick();
        input.pollBattery();
        if (state.g_er_loop_ticks % abi.k_er_led_every == 0) {
            _ = abi.ra8_board_led_toggle(abi.k_ra8_board_led_blue);
        }
        state.g_er_loop_ticks += 1;
        abi.ra8_delay_ms(abi.k_er_frame_ms);
    }
}
