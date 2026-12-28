//! App-specific test parameters for `usb_selftest_ospi`.

pub const ospi_instance: u8 = 0;
pub const ospi_test_offset: u32 = 0x00100000;
pub const ospi_bytes: u32 = 0x00100000;
pub const ospi_erase_sector: usize = 0x00001000;
pub const ospi_erase_count: u32 = 256;
pub const ospi_pat_smul: u32 = 31;
pub const ospi_pat_imul: u32 = 131;
pub const ospi_pat_bias: u32 = 0xA5;
pub const fat_data_clusters: u32 = 2048;
pub const fat_last_data_clus: u32 = 2049;
