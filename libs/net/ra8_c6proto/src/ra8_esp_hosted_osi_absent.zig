//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Explicit diagnostic fail-closed handlers for absent transports (SDIO, SPI-HD, UART).

const abi = @import("esp_hosted_types.zig");

const esp_hosted_tag: [:0]const u8 = "H_absent";

fn absentSlot(slot: [:0]const u8) i32 {
    abi.ra8_esp_hosted_log_write(
        abi.ESP_LOG_ERROR,
        esp_hosted_tag,
        "%s: transport not present on this board",
        slot.ptr,
    );
    return abi.RET_FAIL;
}

fn sdioCardInit(ctx: ?*anyopaque, show_config: bool) callconv(.c) i32 {
    _ = show_config;
    return if (ctx == null) abi.RET_INVALID else absentSlot("_h_sdio_card_init");
}

fn sdioCardDeinit(ctx: ?*anyopaque) callconv(.c) i32 {
    return if (ctx == null) abi.RET_INVALID else absentSlot("_h_sdio_card_deinit");
}

fn sdioReadReg(ctx: ?*anyopaque, reg: u32, data: ?[*]u8, size: u16, lock_required: bool) callconv(.c) i32 {
    _ = reg;
    _ = lock_required;
    return if (ctx == null or data == null or size == 0) abi.RET_INVALID else absentSlot("_h_sdio_read_reg");
}

fn sdioWriteReg(ctx: ?*anyopaque, reg: u32, data: ?[*]u8, size: u16, lock_required: bool) callconv(.c) i32 {
    _ = reg;
    _ = lock_required;
    return if (ctx == null or data == null or size == 0) abi.RET_INVALID else absentSlot("_h_sdio_write_reg");
}

fn sdioReadBlock(ctx: ?*anyopaque, reg: u32, data: ?[*]u8, size: u16, lock_required: bool) callconv(.c) i32 {
    _ = reg;
    _ = lock_required;
    return if (ctx == null or data == null or size == 0) abi.RET_INVALID else absentSlot("_h_sdio_read_block");
}

fn sdioWriteBlock(ctx: ?*anyopaque, reg: u32, data: ?[*]u8, size: u16, lock_required: bool) callconv(.c) i32 {
    _ = reg;
    _ = lock_required;
    return if (ctx == null or data == null or size == 0) abi.RET_INVALID else absentSlot("_h_sdio_write_block");
}

fn sdioWaitIntr(ctx: ?*anyopaque, ticks_to_wait: u32) callconv(.c) i32 {
    _ = ticks_to_wait;
    return if (ctx == null) abi.RET_INVALID else absentSlot("_h_sdio_wait_slave_intr");
}

fn spiHdReadReg(reg: u32, data: ?*u32, poll: i32, lock_required: bool) callconv(.c) i32 {
    _ = reg;
    _ = poll;
    _ = lock_required;
    return if (data == null) abi.RET_INVALID else absentSlot("_h_spi_hd_read_reg");
}

fn spiHdWriteReg(reg: u32, data: ?*u32, lock_required: bool) callconv(.c) i32 {
    _ = reg;
    _ = lock_required;
    return if (data == null) abi.RET_INVALID else absentSlot("_h_spi_hd_write_reg");
}

fn spiHdReadDma(data: ?[*]u8, size: u16, lock_required: bool) callconv(.c) i32 {
    _ = lock_required;
    return if (data == null or size == 0) abi.RET_INVALID else absentSlot("_h_spi_hd_read_dma");
}

fn spiHdWriteDma(data: ?[*]u8, size: u16, lock_required: bool) callconv(.c) i32 {
    _ = lock_required;
    return if (data == null or size == 0) abi.RET_INVALID else absentSlot("_h_spi_hd_write_dma");
}

fn spiHdSetDataLines(data_lines: u32) callconv(.c) i32 {
    if (data_lines != abi.H_SPI_HD_CONFIG_1_DATA_LINE and
        data_lines != abi.H_SPI_HD_CONFIG_2_DATA_LINES and
        data_lines != abi.H_SPI_HD_CONFIG_4_DATA_LINES)
    {
        return abi.RET_INVALID;
    }
    return absentSlot("_h_spi_hd_set_data_lines");
}

fn spiHdSendCmd9() callconv(.c) i32 {
    return absentSlot("_h_spi_hd_send_cmd9");
}

fn uartRead(ctx: ?*anyopaque, data: ?[*]u8, size: u16) callconv(.c) i32 {
    return if (ctx == null or data == null or size == 0) abi.RET_INVALID else absentSlot("_h_uart_read");
}

fn uartWrite(ctx: ?*anyopaque, data: ?[*]u8, size: u16) callconv(.c) i32 {
    return if (ctx == null or data == null or size == 0) abi.RET_INVALID else absentSlot("_h_uart_write");
}

fn uartFlushInput(ctx: ?*anyopaque) callconv(.c) i32 {
    return if (ctx == null) abi.RET_INVALID else absentSlot("_h_uart_flush_input");
}

pub fn osiBindAbsent(out_opt: ?*abi.HostedOsiFuncs) callconv(.c) void {
    const out = out_opt orelse return;
    out._h_sdio_card_init = sdioCardInit;
    out._h_sdio_card_deinit = sdioCardDeinit;
    out._h_sdio_read_reg = sdioReadReg;
    out._h_sdio_write_reg = sdioWriteReg;
    out._h_sdio_read_block = sdioReadBlock;
    out._h_sdio_write_block = sdioWriteBlock;
    out._h_sdio_wait_slave_intr = sdioWaitIntr;

    out._h_spi_hd_read_reg = spiHdReadReg;
    out._h_spi_hd_write_reg = spiHdWriteReg;
    out._h_spi_hd_read_dma = spiHdReadDma;
    out._h_spi_hd_write_dma = spiHdWriteDma;
    out._h_spi_hd_set_data_lines = spiHdSetDataLines;
    out._h_spi_hd_send_cmd9 = spiHdSendCmd9;

    out._h_uart_read = uartRead;
    out._h_uart_write = uartWrite;
    out._h_uart_flush_input = uartFlushInput;
}

// Compatibility aliases for untouched `tests/support/zig/misc_esp_api.zig`:
pub const priv_ra8_esp_hosted_osi_bind_absent = osiBindAbsent;
