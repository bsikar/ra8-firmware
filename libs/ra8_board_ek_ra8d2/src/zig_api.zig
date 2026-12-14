//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig facade over the `ra8_board_ek_ra8d2` static archive. Exposes types,
//! constants, and C ABI extern bindings for board surfaces whose C headers have
//! been retired.

const gpt_types = @import("internal/gpt_types.zig");
const pdm_mic = @import("internal/pdm_mic.zig");
const stream = @import("internal/stream.zig");

pub const backdrop = struct {
    extern fn ra8_board_panel_backdrop_begin(rgb888: u32) callconv(.c) u32;
    extern fn ra8_board_panel_backdrop_set(rgb888: u32) callconv(.c) u32;

    pub fn begin(rgb888: u32) u16 {
        return @truncate(ra8_board_panel_backdrop_begin(rgb888));
    }

    pub fn set(rgb888: u32) u16 {
        return @truncate(ra8_board_panel_backdrop_set(rgb888));
    }
};

pub const pdm = struct {
    pub const MicConfig = pdm_mic.Config;
    pub const ChannelCfg = pdm_mic.ChannelCfg;

    pub const mic1: u8 = 0;
    pub const mic2: u8 = 1;
    pub const mic_count: u8 = 2;

    extern fn ra8_board_pdm_mic_route() callconv(.c) u32;
    extern fn ra8_board_pdm_mic_get_config(microphone: u8, out_config: ?*MicConfig) callconv(.c) u32;

    pub fn micRoute() u16 {
        return @truncate(ra8_board_pdm_mic_route());
    }

    pub fn micGetConfig(microphone: u8, out_config: ?*MicConfig) u16 {
        return @truncate(ra8_board_pdm_mic_get_config(microphone, out_config));
    }
};

pub const console_stream = struct {
    pub const IoStream = stream.IoStream;

    extern fn ra8_board_console_stream(out: ?*IoStream) callconv(.c) u32;

    pub fn open(out: ?*IoStream) u16 {
        return @truncate(ra8_board_console_stream(out));
    }
};

pub const gpt_profile = struct {
    pub const FwTimer = gpt_types.FwTimer;
    pub const FwPwm = gpt_types.FwPwm;
    pub const TimerCh = gpt_types.TimerCh;
    pub const PwmCh = gpt_types.PwmCh;
    pub const TimerCaps = gpt_types.TimerCaps;
    pub const PwmCaps = gpt_types.PwmCaps;

    pub const pwm_arduino_d6: u8 = 0;
    pub const pwm_arduino_d10: u8 = 1;
    pub const pwm_arduino_d11: u8 = 2;

    pub const pwm_count: u8 = 3;
    pub const timer_count: u8 = 7;

    extern fn ra8_board_timer_to_chip(index: u8, out_chip: ?*u8) callconv(.c) u16;
    extern fn ra8_board_pwm_to_chip(index: u8, out_chip: ?*u8) callconv(.c) u16;
    extern fn ra8_board_timer_profile_bind(handle: ?*FwTimer) callconv(.c) u16;
    extern fn ra8_board_pwm_profile_bind(handle: ?*FwPwm) callconv(.c) u16;
    extern fn ra8_board_timer() callconv(.c) *const FwTimer;
    extern fn ra8_board_pwm() callconv(.c) *const FwPwm;

    pub fn timerToChip(index: u8, out_chip: ?*u8) u16 {
        return ra8_board_timer_to_chip(index, out_chip);
    }

    pub fn pwmToChip(index: u8, out_chip: ?*u8) u16 {
        return ra8_board_pwm_to_chip(index, out_chip);
    }

    pub fn timerProfileBind(handle: ?*FwTimer) u16 {
        return ra8_board_timer_profile_bind(handle);
    }

    pub fn pwmProfileBind(handle: ?*FwPwm) u16 {
        return ra8_board_pwm_profile_bind(handle);
    }

    pub fn timer() *const FwTimer {
        return ra8_board_timer();
    }

    pub fn pwm() *const FwPwm {
        return ra8_board_pwm();
    }
};

pub const internal = struct {
    pub const k_panel_pclka_mhz: u16 = 60;
    pub const k_panel_pll_nmul: u16 = 48;

    extern fn priv_ra8_board_uart_console_is_up() callconv(.c) bool;
    extern fn priv_ra8_board_eth_eswm_bring_up(out_eswclk_hz: ?*u32) callconv(.c) u32;
    extern fn priv_ra8_board_eth_etha_to_config() callconv(.c) u32;

    pub fn uartConsoleIsUp() bool {
        return priv_ra8_board_uart_console_is_up();
    }

    pub fn ethEswmBringUp(out_eswclk_hz: ?*u32) u16 {
        return @truncate(priv_ra8_board_eth_eswm_bring_up(out_eswclk_hz));
    }

    pub fn ethEthaToConfig() u16 {
        return @truncate(priv_ra8_board_eth_etha_to_config());
    }
};
