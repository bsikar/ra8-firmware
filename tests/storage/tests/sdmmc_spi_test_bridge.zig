//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig facade for `ra8_sdmmc_spi` tests (zero `extern fn`).

pub const fw_core = @import("fw_core");
pub const sdmmc = @import("ra8_sdmmc_spi");
pub const soc = @import("ra8_regs");
pub const hal = @import("ra8_hal");
pub const mocks = @import("ra8_test_mocks");

pub const Ra8Err = fw_core.err.Err;
pub const ok = fw_core.err.ok;
pub const fail = fw_core.err.fail;
pub const invalid_arg = fw_core.err.invalid_arg;
pub const invalid_state = fw_core.err.invalid_state;
pub const invalid_size = fw_core.err.invalid_size;
pub const not_found = fw_core.err.not_found;
pub const not_supported = fw_core.err.not_supported;
pub const hw_timeout = fw_core.err.hw_timeout;
pub const hw_error = fw_core.err.hw_error;
pub const out_of_range = fw_core.err.out_of_range;
pub const crc_mismatch = fw_core.err.crc_mismatch;
pub const protocol_error = fw_core.err.protocol_error;
pub const null_ptr = fw_core.err.null_ptr;

pub const ra8_log_set_byte_sink = fw_core.log.setByteSink;
pub const ra8_fake_mmap_reset = mocks.ra8_fake_mmap_reset;
pub const ra8_mstp_init = hal.abi.ra8_mstp_init;
pub const ra8_sci = soc.sci.ra8_sci;
pub const ra8_sci_csr_bit_rdrf = soc.sci.ra8_sci_csr_bit_rdrf;
pub const ra8_sci_csr_bit_tdre = soc.sci.ra8_sci_csr_bit_tdre;
pub const Ra8PortPin = soc.common.Ra8PortPin;
pub const Ra8FsBackend = sdmmc.FsBackend;

pub const Ra8SdmmcSpiLimits = u16;
pub const ra8_sdmmc_spi_block_size: u16 = 512;
pub const ra8_sdmmc_spi_cmd_frame_bytes: u16 = 6;
pub const ra8_sdmmc_spi_csd_response_len: u16 = 16;
pub const ra8_sdmmc_spi_clock_init_hz: u32 = 400_000;
pub const ra8_sdmmc_spi_clock_data_hz: u32 = 25_000_000;
pub const Ra8SdmmcSpiCardType = u8;
pub const ra8_sdmmc_spi_type_unknown: u8 = 0;
pub const ra8_sdmmc_spi_type_sdv1: u8 = 1;
pub const ra8_sdmmc_spi_type_sdv2: u8 = 2;
pub const ra8_sdmmc_spi_type_sdhc: u8 = 3;
pub const Ra8SdmmcSpiTransport = sdmmc.Transport;
pub const Ra8SdmmcSpiSciPins = sdmmc.SciPins;

pub const ra8_sdmmc_spi_transport_sci = sdmmc.transportSci;
pub const ra8_sdmmc_spi_init = sdmmc.init;
pub const ra8_sdmmc_spi_deinit = sdmmc.deinit;
pub const ra8_sdmmc_spi_read_block = sdmmc.readBlock;
pub const ra8_sdmmc_spi_read_blocks = sdmmc.readBlocks;
pub const ra8_sdmmc_spi_write_block = sdmmc.writeBlock;
pub const ra8_sdmmc_spi_write_blocks = sdmmc.writeBlocks;
pub const ra8_sdmmc_spi_erase_blocks = sdmmc.eraseBlocks;
pub const ra8_sdmmc_spi_get_capacity = sdmmc.getCapacity;
pub const ra8_sdmmc_spi_get_card_type = sdmmc.getCardType;
pub const ra8_sdmmc_spi_bind_fs_backend = sdmmc.bindFsBackend;
pub const ra8_sdmmc_spi_crc7 = sdmmc.crc7;
pub const ra8_sdmmc_spi_crc16 = sdmmc.crc16;
