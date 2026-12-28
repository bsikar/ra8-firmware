//! App-specific test parameters for `usb_selftest_microsd`.

pub const microsd_thread_stack: u32 = 4096;
pub const microsd_host_stack: u32 = 8192;
pub const microsd_usbx_pool_bytes: u32 = 32768;
pub const microsd_idle_ticks: u32 = 50;
pub const microsd_boot_wait_ticks: u32 = 500;
pub const microsd_retry_ticks: u32 = 3000;
pub const microsd_baud: u32 = 115200;
pub const microsd_sd_spi_channel: u8 = 0;
pub const microsd_print_cap: usize = 160;
pub const microsd_dev_priority: u32 = 8;
pub const microsd_host_priority: u32 = 24;
pub const microsd_count: u32 = 1;
pub const microsd_sectors: u32 = 64;
pub const microsd_block_size: usize = 512;
pub const microsd_burst_blocks: u16 = 8;
pub const microsd_burst_bytes: usize = 4096;
pub const microsd_no_mismatch: u32 = 0xFFFFFFFF;
pub const microsd_snap_bytes: usize = 64 * 512;
pub const microsd_bootsig_off: usize = 510;
pub const microsd_bootsig_lo: u8 = 0x55;
pub const microsd_bootsig_hi: u8 = 0xAA;
