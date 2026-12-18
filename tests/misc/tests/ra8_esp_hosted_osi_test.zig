// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_esp_hosted_osi.c`.
//! Drives `ra8_esp_hosted_osi.c` and `ra8_esp_hosted_osi_absent.c`:
//! completeness scan, full and absent binders, event dispatch, non-slice rows,
//! and default SPI configuration.

const std = @import("std");
const c = @import("misc_part2_esp_compat");

const k_t_osi_payload_bytes: usize = 4;
const k_t_osi_base_cap: usize = 32;
const k_t_osi_reg: u32 = 0x18;
const k_t_osi_ticks: u32 = 100;
const k_t_osi_lines_single: u32 = 1;
const k_t_osi_lines_dual: u32 = 2;
const k_t_osi_lines_quad: u32 = 4;
const k_t_osi_event_id: i32 = 7;
const k_t_osi_spi_mode: u8 = 3;
const k_t_osi_printf_arg: c_int = 9;
const k_t_osi_all_bits: u8 = 0xFF;

const EventRecord = struct {
    calls: u32 = 0,
    ctx: ?*anyopaque = null,
    base: [k_t_osi_base_cap]u8 = @splat(0),
    event_id: i32 = 0,
    data: ?*const anyopaque = null,
    data_len: usize = 0,
};

var s_event: EventRecord = .{};

fn internalEventCb(
    ctx: ?*anyopaque,
    base: [*c]const u8,
    event_id: i32,
    data: ?*const anyopaque,
    data_len: usize,
) callconv(.c) void {
    s_event.calls += 1;
    s_event.ctx = ctx;
    s_event.event_id = event_id;
    s_event.data = data;
    s_event.data_len = data_len;
    s_event.base[0] = 0;
    if (base != null) {
        const src = std.mem.span(@as([*:0]const u8, @ptrCast(base)));
        const n = @min(src.len, k_t_osi_base_cap - 1);
        @memcpy(s_event.base[0..n], src[0..n]);
        s_event.base[n] = 0;
    }
}

fn internalEventReset() void {
    s_event = .{};
}

fn internalEventBase() []const u8 {
    const base_z: [*:0]const u8 = @ptrCast(&s_event.base);
    return std.mem.span(base_z);
}

fn internalLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

fn internalLogInit() void {
    c.ra8_log_init();
    c.ra8_log_set_byte_sink(internalLogSink, null);
}

fn internalLogDeinit() void {
    c.ra8_log_set_byte_sink(null, null);
}

const CtxBufferRowFn = *const fn (?*anyopaque, [*c]u8, u16) callconv(.c) c_int;
const SdioRowFn = *const fn (?*anyopaque, u32, [*c]u8, u16, bool) callconv(.c) c_int;

fn internalDriveCtxBufferRow(row: CtxBufferRowFn) !void {
    var ctx: u8 = 0;
    var buf: [k_t_osi_payload_bytes]u8 = @splat(0);

    try std.testing.expectEqual(c.RET_FAIL, row(&ctx, &buf, buf.len));
    try std.testing.expectEqual(c.RET_INVALID, row(null, &buf, buf.len));
    try std.testing.expectEqual(c.RET_INVALID, row(&ctx, null, buf.len));
    try std.testing.expectEqual(c.RET_INVALID, row(&ctx, &buf, 0));
}

fn internalDriveSdioRow(row: SdioRowFn) !void {
    var ctx: u8 = 0;
    var buf: [k_t_osi_payload_bytes]u8 = @splat(0);

    try std.testing.expectEqual(c.RET_FAIL, row(&ctx, k_t_osi_reg, &buf, buf.len, false));
    try std.testing.expectEqual(c.RET_INVALID, row(null, k_t_osi_reg, &buf, buf.len, false));
    try std.testing.expectEqual(c.RET_INVALID, row(&ctx, k_t_osi_reg, null, buf.len, false));
    try std.testing.expectEqual(c.RET_INVALID, row(&ctx, k_t_osi_reg, &buf, 0, false));

    // Register offset and lock flag are carried, not consulted.
    try std.testing.expectEqual(c.RET_FAIL, row(&ctx, 0, &buf, buf.len, true));
}

test "osi completeness scan" {
    internalLogInit();
    defer internalLogDeinit();
    var table = std.mem.zeroes(c.hosted_osi_funcs_t);

    try std.testing.expect(!c.priv_ra8_esp_hosted_osi_is_complete(null));
    try std.testing.expect(!c.priv_ra8_esp_hosted_osi_is_complete(&table));

    @memset(std.mem.asBytes(&table), k_t_osi_all_bits);
    try std.testing.expect(c.priv_ra8_esp_hosted_osi_is_complete(&table));

    // Clear an early row.
    table._h_memcpy = null;
    try std.testing.expect(!c.priv_ra8_esp_hosted_osi_is_complete(&table));

    // Clear a late row.
    @memset(std.mem.asBytes(&table), k_t_osi_all_bits);
    table._h_event_post = null;
    try std.testing.expect(!c.priv_ra8_esp_hosted_osi_is_complete(&table));
}

test "osi absent binder" {
    internalLogInit();
    defer internalLogDeinit();
    var table = std.mem.zeroes(c.hosted_osi_funcs_t);

    c.priv_ra8_esp_hosted_osi_bind_absent(null);
    c.priv_ra8_esp_hosted_osi_bind_absent(&table);

    const wait_intr = table._h_sdio_wait_slave_intr; // LEGACY-OK: vendored vtable field name

    try std.testing.expect(table._h_sdio_card_init != null);
    try std.testing.expect(table._h_sdio_card_deinit != null);
    try std.testing.expect(table._h_sdio_read_reg != null);
    try std.testing.expect(table._h_sdio_write_reg != null);
    try std.testing.expect(table._h_sdio_read_block != null);
    try std.testing.expect(table._h_sdio_write_block != null);
    try std.testing.expect(wait_intr != null);

    try std.testing.expect(table._h_spi_hd_read_reg != null);
    try std.testing.expect(table._h_spi_hd_write_reg != null);
    try std.testing.expect(table._h_spi_hd_read_dma != null);
    try std.testing.expect(table._h_spi_hd_write_dma != null);
    try std.testing.expect(table._h_spi_hd_set_data_lines != null);
    try std.testing.expect(table._h_spi_hd_send_cmd9 != null);

    try std.testing.expect(table._h_uart_read != null);
    try std.testing.expect(table._h_uart_write != null);
    try std.testing.expect(table._h_uart_flush_input != null);

    try std.testing.expect(table._h_memcpy == null);
    try std.testing.expect(table._h_malloc == null);
    try std.testing.expect(table._h_thread_create == null);
    try std.testing.expect(table._h_read_gpio == null);
    try std.testing.expect(table._h_do_bus_transfer == null);
    try std.testing.expect(table._h_event_post == null);
    try std.testing.expect(!c.priv_ra8_esp_hosted_osi_is_complete(&table));
}

test "osi absent sdio rows" {
    internalLogInit();
    defer internalLogDeinit();
    var table = std.mem.zeroes(c.hosted_osi_funcs_t);
    var ctx: u8 = 0;

    c.priv_ra8_esp_hosted_osi_bind_absent(&table);
    const wait_intr = table._h_sdio_wait_slave_intr.?; // LEGACY-OK: vendored vtable field name

    try std.testing.expectEqual(c.RET_FAIL, table._h_sdio_card_init.?(&ctx, true));
    try std.testing.expectEqual(c.RET_FAIL, table._h_sdio_card_init.?(&ctx, false));
    try std.testing.expectEqual(c.RET_INVALID, table._h_sdio_card_init.?(null, true));

    try std.testing.expectEqual(c.RET_FAIL, table._h_sdio_card_deinit.?(&ctx));
    try std.testing.expectEqual(c.RET_INVALID, table._h_sdio_card_deinit.?(null));

    try internalDriveSdioRow(table._h_sdio_read_reg.?);
    try internalDriveSdioRow(table._h_sdio_write_reg.?);
    try internalDriveSdioRow(table._h_sdio_read_block.?);
    try internalDriveSdioRow(table._h_sdio_write_block.?);

    try std.testing.expectEqual(c.RET_FAIL, wait_intr(&ctx, k_t_osi_ticks));
    try std.testing.expectEqual(c.RET_INVALID, wait_intr(null, k_t_osi_ticks));
    try std.testing.expectEqual(c.RET_FAIL, wait_intr(&ctx, 0));
}

test "osi absent half-duplex spi rows" {
    internalLogInit();
    defer internalLogDeinit();
    var table = std.mem.zeroes(c.hosted_osi_funcs_t);
    var word: u32 = 0;
    var buf: [k_t_osi_payload_bytes]u8 = @splat(0);

    c.priv_ra8_esp_hosted_osi_bind_absent(&table);

    try std.testing.expectEqual(c.RET_FAIL, table._h_spi_hd_read_reg.?(k_t_osi_reg, &word, 0, false));
    try std.testing.expectEqual(c.RET_INVALID, table._h_spi_hd_read_reg.?(k_t_osi_reg, null, 0, false));
    try std.testing.expectEqual(c.RET_FAIL, table._h_spi_hd_read_reg.?(k_t_osi_reg, &word, 1, true));

    try std.testing.expectEqual(c.RET_FAIL, table._h_spi_hd_write_reg.?(k_t_osi_reg, &word, false));
    try std.testing.expectEqual(c.RET_INVALID, table._h_spi_hd_write_reg.?(k_t_osi_reg, null, false));

    try std.testing.expectEqual(c.RET_FAIL, table._h_spi_hd_read_dma.?(&buf, buf.len, false));
    try std.testing.expectEqual(c.RET_INVALID, table._h_spi_hd_read_dma.?(null, buf.len, false));
    try std.testing.expectEqual(c.RET_INVALID, table._h_spi_hd_read_dma.?(&buf, 0, false));

    try std.testing.expectEqual(c.RET_FAIL, table._h_spi_hd_write_dma.?(&buf, buf.len, true));
    try std.testing.expectEqual(c.RET_INVALID, table._h_spi_hd_write_dma.?(null, buf.len, true));
    try std.testing.expectEqual(c.RET_INVALID, table._h_spi_hd_write_dma.?(&buf, 0, true));

    try std.testing.expectEqual(c.RET_INVALID, table._h_spi_hd_set_data_lines.?(0));
    try std.testing.expectEqual(c.RET_FAIL, table._h_spi_hd_set_data_lines.?(k_t_osi_lines_single));
    try std.testing.expectEqual(c.RET_FAIL, table._h_spi_hd_set_data_lines.?(k_t_osi_lines_dual));
    try std.testing.expectEqual(c.RET_FAIL, table._h_spi_hd_set_data_lines.?(k_t_osi_lines_quad));

    try std.testing.expectEqual(c.RET_FAIL, table._h_spi_hd_send_cmd9.?());
}

test "osi absent uart rows" {
    internalLogInit();
    defer internalLogDeinit();
    var table = std.mem.zeroes(c.hosted_osi_funcs_t);
    var ctx: u8 = 0;

    c.priv_ra8_esp_hosted_osi_bind_absent(&table);

    try internalDriveCtxBufferRow(table._h_uart_read.?);
    try internalDriveCtxBufferRow(table._h_uart_write.?);

    try std.testing.expectEqual(c.RET_FAIL, table._h_uart_flush_input.?(&ctx));
    try std.testing.expectEqual(c.RET_INVALID, table._h_uart_flush_input.?(null));
}

test "osi event handler registration" {
    internalLogInit();
    defer internalLogDeinit();
    var app_state: u8 = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_esp_hosted_port_set_event_cb(internalEventCb, &app_state));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_esp_hosted_port_set_event_cb(null, &app_state));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_esp_hosted_port_set_event_cb(null, null));

    try std.testing.expectEqual(c.RET_FAIL, c.priv_ra8_esp_hosted_osi_dispatch_event("B", 1, null, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_esp_hosted_port_set_event_cb(internalEventCb, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_esp_hosted_port_set_event_cb(null, null));
}

test "osi event dispatch" {
    internalLogInit();
    defer internalLogDeinit();
    var app_state: u8 = 0;
    const payload = [k_t_osi_payload_bytes]u8{ 1, 2, 3, 4 };

    internalEventReset();
    try std.testing.expectEqual(
        c.RET_FAIL,
        c.priv_ra8_esp_hosted_osi_dispatch_event("TEST_EVENT", k_t_osi_event_id, &payload, payload.len),
    );
    try std.testing.expectEqual(@as(u32, 0), s_event.calls);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_esp_hosted_port_set_event_cb(internalEventCb, &app_state));

    internalEventReset();
    try std.testing.expectEqual(
        c.RET_OK,
        c.priv_ra8_esp_hosted_osi_dispatch_event("TEST_EVENT", k_t_osi_event_id, &payload, payload.len),
    );
    try std.testing.expectEqual(@as(u32, 1), s_event.calls);
    try std.testing.expectEqualStrings("TEST_EVENT", internalEventBase());
    try std.testing.expectEqual(k_t_osi_event_id, s_event.event_id);
    try std.testing.expectEqual(@as(?*const anyopaque, @ptrCast(&payload)), s_event.data);
    try std.testing.expectEqual(payload.len, s_event.data_len);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&app_state)), s_event.ctx);

    internalEventReset();
    try std.testing.expectEqual(
        c.RET_INVALID,
        c.priv_ra8_esp_hosted_osi_dispatch_event("TEST_EVENT", k_t_osi_event_id, null, payload.len),
    );
    try std.testing.expectEqual(@as(u32, 0), s_event.calls);

    internalEventReset();
    try std.testing.expectEqual(
        c.RET_OK,
        c.priv_ra8_esp_hosted_osi_dispatch_event("TEST_EVENT", k_t_osi_event_id, null, 0),
    );
    try std.testing.expectEqual(@as(u32, 1), s_event.calls);
    try std.testing.expect(s_event.data == null);
    try std.testing.expectEqual(@as(usize, 0), s_event.data_len);

    internalEventReset();
    try std.testing.expectEqual(
        c.RET_OK,
        c.priv_ra8_esp_hosted_osi_dispatch_event(null, k_t_osi_event_id, null, 0),
    );
    try std.testing.expectEqual(@as(u32, 1), s_event.calls);
    try std.testing.expectEqualStrings("", internalEventBase());

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_esp_hosted_port_set_event_cb(null, null));
}

test "osi full binder and non-slice rows" {
    internalLogInit();
    defer internalLogDeinit();
    var table = std.mem.zeroes(c.hosted_osi_funcs_t);
    var app_state: u8 = 0;
    var payload: [k_t_osi_payload_bytes]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_esp_hosted_osi_bind_all(null));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_osi_bind_all(&table));
    try std.testing.expect(c.priv_ra8_esp_hosted_osi_is_complete(&table));

    try std.testing.expectEqual(c.RET_FAIL, table._h_event_post.?("TEST_EVENT", 1, &payload, payload.len, 0));
    try std.testing.expectEqual(c.RET_FAIL, table._h_event_wifi_post.?(1, &payload, payload.len, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_esp_hosted_port_set_event_cb(internalEventCb, &app_state));
    internalEventReset();
    try std.testing.expectEqual(c.RET_OK, table._h_event_wifi_post.?(2, &payload, payload.len, 0));
    try std.testing.expectEqual(@as(u32, 1), s_event.calls);
    try std.testing.expectEqualStrings("WIFI_EVENT", internalEventBase());

    internalEventReset();
    try std.testing.expectEqual(c.RET_OK, table._h_event_post.?("OTHER", 3, &payload, payload.len, 0));
    try std.testing.expectEqualStrings("OTHER", internalEventBase());
    try std.testing.expectEqual(@as(i32, 3), s_event.event_id);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_esp_hosted_port_set_event_cb(null, null));

    table._h_printf.?(1, "H_t", "row %d", k_t_osi_printf_arg);
    table._h_hosted_init_hook.?();

    try std.testing.expectEqual(c.RET_FAIL, table._h_restart_host.?());
    try std.testing.expectEqual(c.RET_FAIL, table._h_config_host_power_save_hal_impl.?(1, null, 2, 1));
    try std.testing.expectEqual(c.RET_FAIL, table._h_start_host_power_save_hal_impl.?(1));
}

test "osi default spi configuration" {
    internalLogInit();
    defer internalLogDeinit();
    const cfg = c.esp_hosted_get_default_spi_config();

    try std.testing.expectEqual(@as(c_int, c.RA8_PIN_PIN(c.k_ra8_esp_hosted_pin_chip_select)), cfg.pin_cs.pin);
    try std.testing.expectEqual(@as(c_int, c.RA8_PIN_PIN(c.k_ra8_esp_hosted_pin_copi)), cfg.pin_mosi.pin);
    try std.testing.expectEqual(@as(c_int, c.RA8_PIN_PIN(c.k_ra8_esp_hosted_pin_cipo)), cfg.pin_miso.pin);
    try std.testing.expectEqual(@as(c_int, c.RA8_PIN_PIN(c.k_ra8_esp_hosted_pin_sck)), cfg.pin_sclk.pin);

    try std.testing.expectEqual(cfg.pin_sclk.port, cfg.pin_cs.port);
    try std.testing.expectEqual(cfg.pin_miso.port, cfg.pin_mosi.port);

    try std.testing.expectEqual(k_t_osi_spi_mode, cfg.mode);
    try std.testing.expect(cfg.clk_mhz > 0);
    try std.testing.expect(cfg.tx_queue_size > 0);
    try std.testing.expectEqual(cfg.tx_queue_size, cfg.rx_queue_size);
}
