//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig module root for `ra8_sdmmc_spi`.

pub const core = @import("internal/root.zig");
pub const driver = @import("sdmmc_spi.zig");

pub const Transport = core.Transport;
pub const State = core.State;
pub const SciPins = core.SciPins;
pub const SciSpiCfg = core.SciSpiCfg;
pub const FsBackend = core.FsBackend;
pub const SciBusCtx = core.SciBusCtx;

pub const crc7 = driver.ra8_sdmmc_spi_crc7;
pub const crc16 = driver.ra8_sdmmc_spi_crc16;
pub const transportSci = driver.ra8_sdmmc_spi_transport_sci;
pub const init = driver.ra8_sdmmc_spi_init;
pub const deinit = driver.ra8_sdmmc_spi_deinit;
pub const readBlock = driver.ra8_sdmmc_spi_read_block;
pub const readBlocks = driver.ra8_sdmmc_spi_read_blocks;
pub const writeBlock = driver.ra8_sdmmc_spi_write_block;
pub const writeBlocks = driver.ra8_sdmmc_spi_write_blocks;
pub const eraseBlocks = driver.ra8_sdmmc_spi_erase_blocks;
pub const getCapacity = driver.ra8_sdmmc_spi_get_capacity;
pub const getCardType = driver.ra8_sdmmc_spi_get_card_type;
pub const bindFsBackend = driver.ra8_sdmmc_spi_bind_fs_backend;

pub const abi = struct {
    pub fn ra8_sdmmc_spi_init(transport: ?*const anyopaque) u16 {
        return driver.ra8_sdmmc_spi_init(@ptrCast(@alignCast(transport)));
    }
    pub fn ra8_sdmmc_spi_bind_fs_backend(out_backend: ?*anyopaque) u16 {
        return driver.ra8_sdmmc_spi_bind_fs_backend(@ptrCast(@alignCast(out_backend)));
    }
    pub const ra8_sdmmc_spi_deinit = driver.ra8_sdmmc_spi_deinit;
    pub const ra8_sdmmc_spi_read_block = driver.ra8_sdmmc_spi_read_block;
    pub const ra8_sdmmc_spi_read_blocks = driver.ra8_sdmmc_spi_read_blocks;
    pub const ra8_sdmmc_spi_write_block = driver.ra8_sdmmc_spi_write_block;
    pub const ra8_sdmmc_spi_write_blocks = driver.ra8_sdmmc_spi_write_blocks;
    pub const ra8_sdmmc_spi_erase_blocks = driver.ra8_sdmmc_spi_erase_blocks;
    pub const ra8_sdmmc_spi_get_capacity = driver.ra8_sdmmc_spi_get_capacity;
    pub const ra8_sdmmc_spi_get_card_type = driver.ra8_sdmmc_spi_get_card_type;
    pub const ra8_sdmmc_spi_transport_sci = driver.ra8_sdmmc_spi_transport_sci;
};
