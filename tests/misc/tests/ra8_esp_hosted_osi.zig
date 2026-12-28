// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_esp_hosted_osi`.
//! Drives `ra8_esp_hosted_osi` and `ra8_esp_hosted_osi_absent`:
//! completeness scan, full and absent binders, event dispatch, non-slice rows,
//! and default SPI configuration.

const std = @import("std");
const esp = @import("esp_hosted_helpers.zig");
const ep = esp.ep;
const fw_core = @import("fw_core");
const err = fw_core.err;

const t_osi_payload_bytes: usize = 4;
const t_osi_base_cap: usize = 32;
const t_osi_reg: u32 = 0x18;
const t_osi_ticks: u32 = 100;
const t_osi_lines_single: u32 = 1;
const t_osi_lines_dual: u32 = 2;
const t_osi_lines_quad: u32 = 4;
const t_osi_event_id: i32 = 7;
const t_osi_spi_mode: u8 = 3;
const t_osi_printf_arg: c_int = 9;
const t_osi_all_bits: u8 = 0xFF;

const EventRecord = struct {
    calls: u32 = 0,
    ctx: ?*anyopaque = null,
    base: [t_osi_base_cap]u8 = @splat(0),
    event_id: i32 = 0,
    data: ?*const anyopaque = null,
    data_len: usize = 0,
};

var event: EventRecord = .{};

fn eventCb(
    ctx: ?*anyopaque,
    base: ?[*]const u8,
    event_id: i32,
    data: ?*const anyopaque,
    data_len: usize,
) callconv(.c) void {
    event.calls += 1;
    event.ctx = ctx;
    event.event_id = event_id;
    event.data = data;
    event.data_len = data_len;
    event.base[0] = 0;
    if (base) |b| {
        const src = std.mem.sliceTo(b, 0);
        const n = @min(src.len, t_osi_base_cap - 1);
        @memcpy(event.base[0..n], src[0..n]);
        event.base[n] = 0;
    }
}

fn eventReset() void {
    event = .{};
}

fn eventBase() []const u8 {
    return std.mem.sliceTo(&event.base, 0);
}

fn logSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

fn logInit() void {
    fw_core.log.init();
    fw_core.log.setByteSink(logSink, null);
}

fn logDeinit() void {
    fw_core.log.setByteSink(null, null);
}

const CtxBufferRowFn = *const fn (?*anyopaque, ?[*]u8, u16) callconv(.c) c_int;
const SdioRowFn = *const fn (?*anyopaque, u32, ?[*]u8, u16, bool) callconv(.c) c_int;

fn driveCtxBufferRow(row: CtxBufferRowFn) !void {
    var ctx: u8 = 0;
    var buf: [t_osi_payload_bytes]u8 = @splat(0);

    try std.testing.expectEqual(ep.types.RET_FAIL, row(&ctx, &buf, buf.len));
    try std.testing.expectEqual(ep.types.RET_INVALID, row(null, &buf, buf.len));
    try std.testing.expectEqual(ep.types.RET_INVALID, row(&ctx, null, buf.len));
    try std.testing.expectEqual(ep.types.RET_INVALID, row(&ctx, &buf, 0));
}

fn driveSdioRow(row: SdioRowFn) !void {
    var ctx: u8 = 0;
    var buf: [t_osi_payload_bytes]u8 = @splat(0);

    try std.testing.expectEqual(ep.types.RET_FAIL, row(&ctx, t_osi_reg, &buf, buf.len, false));
    try std.testing.expectEqual(ep.types.RET_INVALID, row(null, t_osi_reg, &buf, buf.len, false));
    try std.testing.expectEqual(ep.types.RET_INVALID, row(&ctx, t_osi_reg, null, buf.len, false));
    try std.testing.expectEqual(ep.types.RET_INVALID, row(&ctx, t_osi_reg, &buf, 0, false));

    // Register offset and lock flag are carried, not consulted.
    try std.testing.expectEqual(ep.types.RET_FAIL, row(&ctx, 0, &buf, buf.len, true));
}

test "osi completeness scan" {
    logInit();
    defer logDeinit();
    var table: ep.types.HostedOsiFuncs = .{};

    try std.testing.expect(!ep.osi.osiIsComplete(null));
    try std.testing.expect(!ep.osi.osiIsComplete(&table));

    @memset(std.mem.asBytes(&table), t_osi_all_bits);
    try std.testing.expect(ep.osi.osiIsComplete(&table));

    // Clear an early row.
    table._h_memcpy = null;
    try std.testing.expect(!ep.osi.osiIsComplete(&table));

    // Clear a late row.
    @memset(std.mem.asBytes(&table), t_osi_all_bits);
    table._h_event_post = null;
    try std.testing.expect(!ep.osi.osiIsComplete(&table));
}

test "osi absent binder" {
    logInit();
    defer logDeinit();
    var table: ep.types.HostedOsiFuncs = .{};

    ep.osi_absent.osiBindAbsent(null);
    ep.osi_absent.osiBindAbsent(&table);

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
    try std.testing.expect(!ep.osi.osiIsComplete(&table));
}

test "osi absent sdio rows" {
    logInit();
    defer logDeinit();
    var table: ep.types.HostedOsiFuncs = .{};
    var ctx: u8 = 0;

    ep.osi_absent.osiBindAbsent(&table);
    const wait_intr = table._h_sdio_wait_slave_intr.?; // LEGACY-OK: vendored vtable field name

    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_sdio_card_init.?(&ctx, true));
    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_sdio_card_init.?(&ctx, false));
    try std.testing.expectEqual(ep.types.RET_INVALID, table._h_sdio_card_init.?(null, true));

    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_sdio_card_deinit.?(&ctx));
    try std.testing.expectEqual(ep.types.RET_INVALID, table._h_sdio_card_deinit.?(null));

    try driveSdioRow(table._h_sdio_read_reg.?);
    try driveSdioRow(table._h_sdio_write_reg.?);
    try driveSdioRow(table._h_sdio_read_block.?);
    try driveSdioRow(table._h_sdio_write_block.?);

    try std.testing.expectEqual(ep.types.RET_FAIL, wait_intr(&ctx, t_osi_ticks));
    try std.testing.expectEqual(ep.types.RET_INVALID, wait_intr(null, t_osi_ticks));
    try std.testing.expectEqual(ep.types.RET_FAIL, wait_intr(&ctx, 0));
}

test "osi absent half-duplex spi rows" {
    logInit();
    defer logDeinit();
    var table: ep.types.HostedOsiFuncs = .{};
    var word: u32 = 0;
    var buf: [t_osi_payload_bytes]u8 = @splat(0);

    ep.osi_absent.osiBindAbsent(&table);

    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_spi_hd_read_reg.?(t_osi_reg, &word, 0, false));
    try std.testing.expectEqual(ep.types.RET_INVALID, table._h_spi_hd_read_reg.?(t_osi_reg, null, 0, false));
    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_spi_hd_read_reg.?(t_osi_reg, &word, 1, true));

    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_spi_hd_write_reg.?(t_osi_reg, &word, false));
    try std.testing.expectEqual(ep.types.RET_INVALID, table._h_spi_hd_write_reg.?(t_osi_reg, null, false));

    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_spi_hd_read_dma.?(&buf, buf.len, false));
    try std.testing.expectEqual(ep.types.RET_INVALID, table._h_spi_hd_read_dma.?(null, buf.len, false));
    try std.testing.expectEqual(ep.types.RET_INVALID, table._h_spi_hd_read_dma.?(&buf, 0, false));

    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_spi_hd_write_dma.?(&buf, buf.len, true));
    try std.testing.expectEqual(ep.types.RET_INVALID, table._h_spi_hd_write_dma.?(null, buf.len, true));
    try std.testing.expectEqual(ep.types.RET_INVALID, table._h_spi_hd_write_dma.?(&buf, 0, true));

    try std.testing.expectEqual(ep.types.RET_INVALID, table._h_spi_hd_set_data_lines.?(0));
    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_spi_hd_set_data_lines.?(t_osi_lines_single));
    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_spi_hd_set_data_lines.?(t_osi_lines_dual));
    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_spi_hd_set_data_lines.?(t_osi_lines_quad));

    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_spi_hd_send_cmd9.?());
}

test "osi absent uart rows" {
    logInit();
    defer logDeinit();
    var table: ep.types.HostedOsiFuncs = .{};
    var ctx: u8 = 0;

    ep.osi_absent.osiBindAbsent(&table);

    try driveCtxBufferRow(table._h_uart_read.?);
    try driveCtxBufferRow(table._h_uart_write.?);

    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_uart_flush_input.?(&ctx));
    try std.testing.expectEqual(ep.types.RET_INVALID, table._h_uart_flush_input.?(null));
}

test "osi event handler registration" {
    logInit();
    defer logDeinit();
    var app_state: u8 = 0;

    try std.testing.expectEqual(err.ok, ep.osi.ra8_esp_hosted_port_set_event_cb(eventCb, &app_state));
    try std.testing.expectEqual(err.invalid_arg, ep.osi.ra8_esp_hosted_port_set_event_cb(null, &app_state));
    try std.testing.expectEqual(err.ok, ep.osi.ra8_esp_hosted_port_set_event_cb(null, null));

    try std.testing.expectEqual(ep.types.RET_FAIL, ep.osi.osiDispatchEvent("B", 1, null, 0));

    try std.testing.expectEqual(err.ok, ep.osi.ra8_esp_hosted_port_set_event_cb(eventCb, null));
    try std.testing.expectEqual(err.ok, ep.osi.ra8_esp_hosted_port_set_event_cb(null, null));
}

test "osi event dispatch" {
    logInit();
    defer logDeinit();
    var app_state: u8 = 0;
    const payload = [t_osi_payload_bytes]u8{ 1, 2, 3, 4 };

    eventReset();
    try std.testing.expectEqual(
        ep.types.RET_FAIL,
        ep.osi.osiDispatchEvent("TEST_EVENT", t_osi_event_id, &payload, payload.len),
    );
    try std.testing.expectEqual(@as(u32, 0), event.calls);

    try std.testing.expectEqual(err.ok, ep.osi.ra8_esp_hosted_port_set_event_cb(eventCb, &app_state));

    eventReset();
    try std.testing.expectEqual(
        ep.types.RET_OK,
        ep.osi.osiDispatchEvent("TEST_EVENT", t_osi_event_id, &payload, payload.len),
    );
    try std.testing.expectEqual(@as(u32, 1), event.calls);
    try std.testing.expectEqualStrings("TEST_EVENT", eventBase());
    try std.testing.expectEqual(t_osi_event_id, event.event_id);
    try std.testing.expectEqual(@as(?*const anyopaque, @ptrCast(&payload)), event.data);
    try std.testing.expectEqual(payload.len, event.data_len);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&app_state)), event.ctx);

    eventReset();
    try std.testing.expectEqual(
        ep.types.RET_INVALID,
        ep.osi.osiDispatchEvent("TEST_EVENT", t_osi_event_id, null, payload.len),
    );
    try std.testing.expectEqual(@as(u32, 0), event.calls);

    eventReset();
    try std.testing.expectEqual(
        ep.types.RET_OK,
        ep.osi.osiDispatchEvent("TEST_EVENT", t_osi_event_id, null, 0),
    );
    try std.testing.expectEqual(@as(u32, 1), event.calls);
    try std.testing.expect(event.data == null);
    try std.testing.expectEqual(@as(usize, 0), event.data_len);

    eventReset();
    try std.testing.expectEqual(
        ep.types.RET_OK,
        ep.osi.osiDispatchEvent(null, t_osi_event_id, null, 0),
    );
    try std.testing.expectEqual(@as(u32, 1), event.calls);
    try std.testing.expectEqualStrings("", eventBase());

    try std.testing.expectEqual(err.ok, ep.osi.ra8_esp_hosted_port_set_event_cb(null, null));
}

test "osi full binder and non-slice rows" {
    logInit();
    defer logDeinit();
    var table: ep.types.HostedOsiFuncs = .{};
    var app_state: u8 = 0;
    var payload: [t_osi_payload_bytes]u8 = @splat(0);

    try std.testing.expectEqual(err.null_ptr, ep.osi.osiBindAll(null));
    try std.testing.expectEqual(err.ok, ep.osi.osiBindAll(&table));
    try std.testing.expect(ep.osi.osiIsComplete(&table));

    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_event_post.?("TEST_EVENT", 1, &payload, payload.len, 0));
    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_event_wifi_post.?(1, &payload, payload.len, 0));

    try std.testing.expectEqual(err.ok, ep.osi.ra8_esp_hosted_port_set_event_cb(eventCb, &app_state));
    eventReset();
    try std.testing.expectEqual(ep.types.RET_OK, table._h_event_wifi_post.?(2, &payload, payload.len, 0));
    try std.testing.expectEqual(@as(u32, 1), event.calls);
    try std.testing.expectEqualStrings("WIFI_EVENT", eventBase());

    eventReset();
    try std.testing.expectEqual(ep.types.RET_OK, table._h_event_post.?("OTHER", 3, &payload, payload.len, 0));
    try std.testing.expectEqualStrings("OTHER", eventBase());
    try std.testing.expectEqual(@as(i32, 3), event.event_id);
    try std.testing.expectEqual(err.ok, ep.osi.ra8_esp_hosted_port_set_event_cb(null, null));

    table._h_printf.?(1, "H_t", "row %d", t_osi_printf_arg);
    table._h_hosted_init_hook.?();

    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_restart_host.?());
    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_config_host_power_save_hal_impl.?(1, null, 2, 1));
    try std.testing.expectEqual(ep.types.RET_FAIL, table._h_start_host_power_save_hal_impl.?(1));
}

test "osi default spi configuration" {
    logInit();
    defer logDeinit();
    const cfg = ep.osi.esp_hosted_get_default_spi_config();

    try std.testing.expectEqual(@as(c_int, esp.ra8PinPin(ep.types.ra8_esp_hosted_pin_chip_select)), cfg.pin_cs.pin);
    try std.testing.expectEqual(@as(c_int, esp.ra8PinPin(ep.types.ra8_esp_hosted_pin_copi)), cfg.pin_mosi.pin);
    try std.testing.expectEqual(@as(c_int, esp.ra8PinPin(ep.types.ra8_esp_hosted_pin_cipo)), cfg.pin_miso.pin);
    try std.testing.expectEqual(@as(c_int, esp.ra8PinPin(ep.types.ra8_esp_hosted_pin_sck)), cfg.pin_sclk.pin);

    try std.testing.expectEqual(cfg.pin_sclk.port, cfg.pin_cs.port);
    try std.testing.expectEqual(cfg.pin_miso.port, cfg.pin_mosi.port);

    try std.testing.expectEqual(t_osi_spi_mode, cfg.mode);
    try std.testing.expect(cfg.clk_mhz > 0);
    try std.testing.expect(cfg.tx_queue_size > 0);
    try std.testing.expectEqual(cfg.tx_queue_size, cfg.rx_queue_size);
}
