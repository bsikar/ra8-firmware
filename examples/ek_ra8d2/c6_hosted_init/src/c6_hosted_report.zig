//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Banner, resolved pin map, side-band sampler, and event counter for c6_hosted_init.

const std = @import("std");
const con = @import("c6_hosted_console.zig");
const c6proto = @import("ra8_c6proto");

const k_c6_hosted_sck_hz: u32 = 5_000_000;
const k_c6_hosted_edge_poll_ms: u32 = 2;
const k_ra8_board_pmod1_sci_channel: u32 = 2;
const k_ra8_spi_mode_3: u32 = 3;
const k_ra8_esp_hosted_irq_none: u8 = 0xFF;

const k_ra8_esp_hosted_pin_cs: u16 = 0x0804;
const k_ra8_esp_hosted_pin_copi: u16 = 0x0801;
const k_ra8_esp_hosted_pin_cipo: u16 = 0x0802;
const k_ra8_esp_hosted_pin_sck: u16 = 0x0803;
const k_ra8_esp_hosted_pin_handshake: u16 = 0x0006;
const k_ra8_esp_hosted_pin_data_ready: u16 = 0x0402;

const H_GPIO_HANDSHAKE_Port: ?*anyopaque = @ptrFromInt(0);
const H_GPIO_HANDSHAKE_Pin: i32 = 6;
const H_HS_VAL_ACTIVE: i32 = 1;
const H_GPIO_DATA_READY_Port: ?*anyopaque = @ptrFromInt(4);
const H_GPIO_DATA_READY_Pin: i32 = 2;
const H_DR_VAL_ACTIVE: i32 = 1;
const H_GPIO_PORT_RESET: ?*anyopaque = @ptrFromInt(0xFF);
const H_GPIO_PIN_RESET: i32 = -1;

const HostedConfig = extern struct {
    funcs: [*]const u8,
};

const g_h: *HostedConfig = @ptrCast(@alignCast(&c6proto.esp_port.types.g_h));
const ra8_esp_hosted_pin_irq_num = c6proto.esp_port.pins.ra8_esp_hosted_pin_irq_num;

var s_c6_hosted_events: u32 = 0;

fn readGpioVtable(port: ?*anyopaque, pin: u32) i32 {
    const ReadGpioFn = *const fn (?*anyopaque, u32) callconv(.c) i32;
    const f: ReadGpioFn = @as(*const ReadGpioFn, @ptrCast(@alignCast(&g_h.funcs[144]))).*;
    return @intCast(f(port, pin));
}

fn c6HostedPrintRoute(label: []const u8, pin: u16) void {
    const irq = ra8_esp_hosted_pin_irq_num(pin);
    con.c6_hosted_puts("c6_hosted_init: ");
    con.c6_hosted_print_pin(label, pin);
    if (irq == k_ra8_esp_hosted_irq_none) {
        con.c6_hosted_puts(" irq=none path=software-edge-detector poll_ms=");
        con.c6_hosted_put_u32(k_c6_hosted_edge_poll_ms);
    } else {
        con.c6_hosted_puts(" irq=");
        con.c6_hosted_put_u32(irq);
        con.c6_hosted_puts(" path=icu-edge");
    }
    con.c6_hosted_puts("\r\n");
}

fn c6HostedReadSideband(label: []const u8, gpio_port: ?*anyopaque, gpio_pin: i32, active: i32) void {
    con.c6_hosted_puts("c6_hosted_init: sideband ");
    con.c6_hosted_puts(label);
    if (gpio_pin < 0) {
        con.c6_hosted_puts(" unwired\r\n");
        return;
    }
    const level = readGpioVtable(gpio_port, @intCast(gpio_pin));
    con.c6_hosted_puts(" level=");
    con.c6_hosted_put_i32(level);
    con.c6_hosted_puts(" active_level=");
    con.c6_hosted_put_i32(active);
    con.c6_hosted_puts(if (level == active) " state=asserted\r\n" else " state=deasserted\r\n");
}

pub fn c6_hosted_print_banner(cpuclk_hz: u32, pclka_hz: u32) callconv(.c) void {
    con.c6_hosted_puts("\r\nc6_hosted_init: EK-RA8D2 <-> ESP32-C6 esp-hosted port bring-up\r\n");
    con.c6_hosted_puts("c6_hosted_init: port=port/esp-hosted (RA8D2 + ThreadX) driver=esp-hosted-mcu\r\n");
    con.c6_hosted_puts("c6_hosted_init: cpuclk0_hz=");
    con.c6_hosted_put_u32(cpuclk_hz);
    con.c6_hosted_puts(" pclka_hz=");
    con.c6_hosted_put_u32(pclka_hz);
    con.c6_hosted_puts("\r\nc6_hosted_init: spi sci=");
    con.c6_hosted_put_u32(k_ra8_board_pmod1_sci_channel);
    con.c6_hosted_puts(" mode=");
    con.c6_hosted_put_u32(k_ra8_spi_mode_3);
    con.c6_hosted_puts(" sck_hz=");
    con.c6_hosted_put_u32(k_c6_hosted_sck_hz);
    con.c6_hosted_puts("\r\n");
}

pub fn c6_hosted_print_pin_map() callconv(.c) void {
    con.c6_hosted_puts("c6_hosted_init: bus");
    con.c6_hosted_print_pin(" cs", k_ra8_esp_hosted_pin_cs);
    con.c6_hosted_print_pin(" copi", k_ra8_esp_hosted_pin_copi);
    con.c6_hosted_print_pin(" cipo", k_ra8_esp_hosted_pin_cipo);
    con.c6_hosted_print_pin(" sck", k_ra8_esp_hosted_pin_sck);
    con.c6_hosted_puts("\r\nc6_hosted_init: driver-view");
    con.c6_hosted_print_gpio(" handshake", H_GPIO_HANDSHAKE_Port, H_GPIO_HANDSHAKE_Pin);
    con.c6_hosted_print_gpio(" data_ready", H_GPIO_DATA_READY_Port, H_GPIO_DATA_READY_Pin);
    con.c6_hosted_print_gpio(" reset", H_GPIO_PORT_RESET, H_GPIO_PIN_RESET);
    con.c6_hosted_puts("\r\n");
    c6HostedPrintRoute("handshake", k_ra8_esp_hosted_pin_handshake);
    c6HostedPrintRoute("data_ready", k_ra8_esp_hosted_pin_data_ready);
}

pub fn c6_hosted_report_sideband() callconv(.c) void {
    c6HostedReadSideband("handshake", H_GPIO_HANDSHAKE_Port, H_GPIO_HANDSHAKE_Pin, H_HS_VAL_ACTIVE);
    c6HostedReadSideband("data_ready", H_GPIO_DATA_READY_Port, H_GPIO_DATA_READY_Pin, H_DR_VAL_ACTIVE);
}

pub fn c6_hosted_on_event(
    ctx: ?*anyopaque,
    base: ?[*:0]const u8,
    event_id: i32,
    data: ?*const anyopaque,
    data_len: usize,
) callconv(.c) void {
    _ = ctx;
    _ = data;
    @as(*volatile u32, &s_c6_hosted_events).* +%= 1;
    con.c6_hosted_puts("c6_hosted_init: event base=");
    con.c6_hosted_puts(if (base) |b| std.mem.sliceTo(b, 0) else "(null)");
    con.c6_hosted_puts(" id=");
    con.c6_hosted_put_i32(event_id);
    con.c6_hosted_puts(" len=");
    con.c6_hosted_put_u32(@truncate(data_len));
    con.c6_hosted_puts("\r\n");
}

pub fn c6_hosted_event_count() callconv(.c) u32 {
    return @as(*const volatile u32, &s_c6_hosted_events).*;
}
