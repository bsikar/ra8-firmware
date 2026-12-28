// FILE-SIZE-OK: pure-Zig test ABI compatibility definitions migrated from deleted C headers
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for the 47 mock/app integration
//! tests in `tests/zig_host/mocks_tests_part2.zig` (`RA8FW-1851`).
//!
//! Re-exports shared primitives from `hal_mocks_api`, peripheral
//! register structs/constants/accessors directly from `ra8_regs`, and verified
//! C-ABI structs, enum constants, and `extern fn` bindings for the `fw_*`,
//! `ra8_io`, `ra8_board_ek_ra8d2`, `ra8_mpu`, `ra8_nsc`, `ra8_scb`,
//! `ra8_usb_pal`, and `ra8_hal` drivers exercised by part 2.

const std = @import("std");
pub const common = @import("hal_mocks_api");
pub const soc = @import("ra8_regs");

// ============================================================================
// Re-exports from hal_mocks_api
// ============================================================================

// ---- fw_core.err -----------------------------------------------------------
pub const Ra8Err = common.Ra8Err;
pub const k_ra8_ok = common.k_ra8_ok;
pub const k_ra8_fail = common.k_ra8_fail;
pub const k_ra8_err_no_mem = common.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = common.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = common.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = common.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = common.k_ra8_err_not_supported;
pub const k_ra8_err_timeout = common.k_ra8_err_timeout;
pub const k_ra8_err_busy = common.k_ra8_err_busy;
pub const k_ra8_err_no_data = common.k_ra8_err_no_data;
pub const k_ra8_err_would_block = common.k_ra8_err_would_block;
pub const k_ra8_err_exists = common.k_ra8_err_exists;
pub const k_ra8_err_empty = common.k_ra8_err_empty;
pub const k_ra8_err_cancelled = common.k_ra8_err_cancelled;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_estop = common.k_ra8_err_estop;
pub const k_ra8_err_not_empty = common.k_ra8_err_not_empty;
pub const k_ra8_err_access_denied = common.k_ra8_err_access_denied;

pub const k_ra8_err_hw_init_failed = common.k_ra8_err_hw_init_failed;
pub const k_ra8_err_hw_not_ready = common.k_ra8_err_hw_not_ready;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_hw_error = common.k_ra8_err_hw_error;
pub const k_ra8_err_gpio_conflict = common.k_ra8_err_gpio_conflict;
pub const k_ra8_err_gpio_invalid_port = common.k_ra8_err_gpio_invalid_port;
pub const k_ra8_err_gpio_invalid_pin = common.k_ra8_err_gpio_invalid_pin;
pub const k_ra8_err_out_of_range = common.k_ra8_err_out_of_range;
pub const k_ra8_err_hw_unmapped = common.k_ra8_err_hw_unmapped;

pub const k_ra8_err_rtos_error = common.k_ra8_err_rtos_error;
pub const k_ra8_err_rtos_thread_create = common.k_ra8_err_rtos_thread_create;
pub const k_ra8_err_rtos_semaphore = common.k_ra8_err_rtos_semaphore;
pub const k_ra8_err_rtos_mutex = common.k_ra8_err_rtos_mutex;
pub const k_ra8_err_rtos_queue = common.k_ra8_err_rtos_queue;
pub const k_ra8_err_rtos_timer = common.k_ra8_err_rtos_timer;

pub const k_ra8_err_comm_error = common.k_ra8_err_comm_error;
pub const k_ra8_err_spi_error = common.k_ra8_err_spi_error;
pub const k_ra8_err_uart_error = common.k_ra8_err_uart_error;
pub const k_ra8_err_i2c_error = common.k_ra8_err_i2c_error;
pub const k_ra8_err_crc_mismatch = common.k_ra8_err_crc_mismatch;
pub const k_ra8_err_protocol_error = common.k_ra8_err_protocol_error;
pub const k_ra8_err_nack = common.k_ra8_err_nack;
pub const k_ra8_err_conflict = common.k_ra8_err_conflict;
pub const k_ra8_err_retry_limit = common.k_ra8_err_retry_limit;

pub const k_ra8_err_validation_failed = common.k_ra8_err_validation_failed;
pub const k_ra8_err_checksum_mismatch = common.k_ra8_err_checksum_mismatch;
pub const k_ra8_err_range_check_failed = common.k_ra8_err_range_check_failed;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;
pub const k_ra8_err_decomp_output_cap = common.k_ra8_err_decomp_output_cap;
pub const k_ra8_err_decomp_ratio = common.k_ra8_err_decomp_ratio;
pub const k_ra8_err_decomp_entries = common.k_ra8_err_decomp_entries;
pub const k_ra8_err_decomp_depth = common.k_ra8_err_decomp_depth;
pub const k_ra8_err_decomp_iterations = common.k_ra8_err_decomp_iterations;

pub const ra8_err_is_ok = common.ra8_err_is_ok;
pub const ra8_err_is_err = common.ra8_err_is_err;
pub const ra8_err_to_str = common.ra8_err_to_str;

// ---- Host fake MMAP / MMIO / Time / IRQ / World / DMA / xSPI seams ---------
pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const Ra8FakeMmioLimits = common.Ra8FakeMmioLimits;
pub const k_ra8_fake_mmio_max_faults = common.k_ra8_fake_mmio_max_faults;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;
pub const ra8_fake_mmio_set_wait_hook = common.ra8_fake_mmio_set_wait_hook;
pub const ra8_fake_mmio_wait_eval = common.ra8_fake_mmio_wait_eval;
pub const ra8_fake_mmio_poll = common.ra8_fake_mmio_poll;
pub const ra8_fake_mmio_read_to_set32 = common.ra8_fake_mmio_read_to_set32;
pub const ra8_fake_mmio_write1_clear32 = common.ra8_fake_mmio_write1_clear32;
pub const ra8_fake_time_reset = common.ra8_fake_time_reset;
pub const ra8_fake_time_advance_ms = common.ra8_fake_time_advance_ms;
pub const Ra8ElcEvent = common.Ra8ElcEvent;
pub const ra8_fake_irq_fire = common.ra8_fake_irq_fire;
pub const Ra8FakeWorldLimits = common.Ra8FakeWorldLimits;
pub const k_ra8_fake_world_max_regions = common.k_ra8_fake_world_max_regions;
pub const Ra8FakeWorldAttr = common.Ra8FakeWorldAttr;
pub const k_ra8_fake_world_attr_secure = common.k_ra8_fake_world_attr_secure;
pub const k_ra8_fake_world_attr_ns = common.k_ra8_fake_world_attr_ns;
pub const ra8_fake_world_reset = common.ra8_fake_world_reset;
pub const ra8_fake_world_mark_ns = common.ra8_fake_world_mark_ns;
pub const ra8_fake_world_mark_s = common.ra8_fake_world_mark_s;
pub const ra8_fake_world_check_ns_range = common.ra8_fake_world_check_ns_range;
pub const ra8_fake_dma_memcpy = common.ra8_fake_dma_memcpy;
pub const ra8_fake_dma_complete = common.ra8_fake_dma_complete;
pub const Ra8FakeXspiFlashVals = common.Ra8FakeXspiFlashVals;
pub const k_ra8_fake_xspi_flash_bytes = common.k_ra8_fake_xspi_flash_bytes;
pub const k_ra8_fake_xspi_flash_jedec_id = common.k_ra8_fake_xspi_flash_jedec_id;
pub const k_ra8_fake_xspi_flash_status_idle = common.k_ra8_fake_xspi_flash_status_idle;
pub const k_ra8_fake_xspi_flash_busy_forever = common.k_ra8_fake_xspi_flash_busy_forever;
pub const ra8_fake_xspi_flash_install = common.ra8_fake_xspi_flash_install;
pub const ra8_fake_xspi_flash_set_busy_polls = common.ra8_fake_xspi_flash_set_busy_polls;

// ---- ra8_hw_err / ra8_time / ra8_mstp / ra8_isr / ra8_dma ------------------
pub const Ra8HwErrBudget = common.Ra8HwErrBudget;
pub const k_ra8_hw_budget_short = common.k_ra8_hw_budget_short;
pub const k_ra8_hw_budget_medium = common.k_ra8_hw_budget_medium;
pub const k_ra8_hw_budget_long = common.k_ra8_hw_budget_long;
pub const k_ra8_hw_budget_xlong = common.k_ra8_hw_budget_xlong;
pub const ra8_hw_wait_flag_set8 = common.ra8_hw_wait_flag_set8;
pub const ra8_hw_wait_flag_clear8 = common.ra8_hw_wait_flag_clear8;
pub const ra8_hw_wait_flag_set32 = common.ra8_hw_wait_flag_set32;
pub const ra8_hw_wait_flag_clear32 = common.ra8_hw_wait_flag_clear32;

pub const ra8_time_init = common.ra8_time_init;
pub const ra8_time_ms = common.ra8_time_ms;
pub const ra8_delay_ms = common.ra8_delay_ms;
pub const ra8_time_on_tick = common.ra8_time_on_tick;
pub const ra8_now_ms = common.ra8_now_ms;
pub const ra8_sleep_ms = common.ra8_sleep_ms;

pub const Ra8Mstp = common.Ra8Mstp;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;

pub const Ra8IsrSlotCount = common.Ra8IsrSlotCount;
pub const k_ra8_isr_slot_count = common.k_ra8_isr_slot_count;
pub const Ra8IsrPrio = common.Ra8IsrPrio;
pub const k_ra8_isr_prio_max = common.k_ra8_isr_prio_max;
pub const k_ra8_isr_prio_default = common.k_ra8_isr_prio_default;
pub const Ra8IsrInvalidSlot = common.Ra8IsrInvalidSlot;
pub const k_ra8_isr_slot_none = common.k_ra8_isr_slot_none;
pub const Ra8IsrHandler = common.Ra8IsrHandler;
pub const ra8_isr_init = common.ra8_isr_init;
pub const ra8_isr_register = common.ra8_isr_register;
pub const ra8_isr_unregister = common.ra8_isr_unregister;
pub const ra8_isr_dispatch = common.ra8_isr_dispatch;
pub const ra8_isr_set_priority = common.ra8_isr_set_priority;
pub const ra8_isr_lookup_slot = common.ra8_isr_lookup_slot;
pub const ra8_isr_set_dtc = common.ra8_isr_set_dtc;
pub const ra8_isr_globals_enable = common.ra8_isr_globals_enable;
pub const ra8_isr_globals_disable = common.ra8_isr_globals_disable;

pub const Ra8DmaChannelCount = common.Ra8DmaChannelCount;
pub const k_ra8_dma_channel_count = common.k_ra8_dma_channel_count;
pub const Ra8DmaInvalidChannel = common.Ra8DmaInvalidChannel;
pub const k_ra8_dma_channel_none = common.k_ra8_dma_channel_none;
pub const Ra8DmacWidth = common.Ra8DmacWidth;
pub const k_ra8_dmac_width_byte = common.k_ra8_dmac_width_byte;
pub const k_ra8_dmac_width_half = common.k_ra8_dmac_width_half;
pub const k_ra8_dmac_width_word = common.k_ra8_dmac_width_word;
pub const Ra8DmaCompleteFn = common.Ra8DmaCompleteFn;
pub const Ra8DmaRequest = common.Ra8DmaRequest;
pub const ra8_dma_init = common.ra8_dma_init;
pub const ra8_dma_deinit = common.ra8_dma_deinit;
pub const ra8_dma_request = common.ra8_dma_request;
pub const ra8_dma_release = common.ra8_dma_release;
pub const ra8_dma_channel_is_busy = common.ra8_dma_channel_is_busy;
pub const ra8_dma_fake_peek_request = common.ra8_dma_fake_peek_request;
pub const ra8_dma_dispatch_complete = common.ra8_dma_dispatch_complete;

// ---- ra8_port_constants / ra8_log / memmap / target_model ------------------
pub const Ra8Port = common.Ra8Port;
pub const k_ra8_port_0 = common.k_ra8_port_0;
pub const k_ra8_port_1 = common.k_ra8_port_1;
pub const k_ra8_port_2 = common.k_ra8_port_2;
pub const k_ra8_port_3 = common.k_ra8_port_3;
pub const k_ra8_port_4 = common.k_ra8_port_4;
pub const k_ra8_port_5 = common.k_ra8_port_5;
pub const k_ra8_port_6 = common.k_ra8_port_6;
pub const k_ra8_port_7 = common.k_ra8_port_7;
pub const k_ra8_port_8 = common.k_ra8_port_8;
pub const k_ra8_port_9 = common.k_ra8_port_9;
pub const k_ra8_port_10 = common.k_ra8_port_10;
pub const k_ra8_port_11 = common.k_ra8_port_11;
pub const k_ra8_port_12 = common.k_ra8_port_12;
pub const k_ra8_port_13 = common.k_ra8_port_13;
pub const k_ra8_port_14 = common.k_ra8_port_14;
pub const k_ra8_port_count = common.k_ra8_port_count;
pub const k_ra8_port_max = common.k_ra8_port_max;

pub const Ra8Pin = common.Ra8Pin;
pub const k_ra8_pin_0 = common.k_ra8_pin_0;
pub const k_ra8_pin_1 = common.k_ra8_pin_1;
pub const k_ra8_pin_2 = common.k_ra8_pin_2;
pub const k_ra8_pin_3 = common.k_ra8_pin_3;
pub const k_ra8_pin_4 = common.k_ra8_pin_4;
pub const k_ra8_pin_5 = common.k_ra8_pin_5;
pub const k_ra8_pin_6 = common.k_ra8_pin_6;
pub const k_ra8_pin_7 = common.k_ra8_pin_7;
pub const k_ra8_pin_8 = common.k_ra8_pin_8;
pub const k_ra8_pin_9 = common.k_ra8_pin_9;
pub const k_ra8_pin_10 = common.k_ra8_pin_10;
pub const k_ra8_pin_11 = common.k_ra8_pin_11;
pub const k_ra8_pin_12 = common.k_ra8_pin_12;
pub const k_ra8_pin_13 = common.k_ra8_pin_13;
pub const k_ra8_pin_14 = common.k_ra8_pin_14;
pub const k_ra8_pin_15 = common.k_ra8_pin_15;
pub const k_ra8_pin_count = common.k_ra8_pin_count;
pub const k_ra8_pin_max = common.k_ra8_pin_max;

pub const Ra8PortPin = common.Ra8PortPin;
pub const k_ra8_pin_none = common.k_ra8_pin_none;
pub const k_ra8_pin_led1 = common.k_ra8_pin_led1;
pub const k_ra8_pin_led2 = common.k_ra8_pin_led2;
pub const k_ra8_pin_led3 = common.k_ra8_pin_led3;
pub const k_ra8_pin_lcd_reset_l = common.k_ra8_pin_lcd_reset_l;
pub const k_ra8_pin_lcd_blen = common.k_ra8_pin_lcd_blen;
pub const RA8_PIN = common.RA8_PIN;
pub const RA8_PIN_PORT = common.RA8_PIN_PORT;
pub const RA8_PIN_PIN = common.RA8_PIN_PIN;
pub const Ra8PinDir = common.Ra8PinDir;
pub const k_ra8_dir_input = common.k_ra8_dir_input;
pub const k_ra8_dir_output = common.k_ra8_dir_output;
pub const Ra8Level = common.Ra8Level;
pub const k_ra8_level_low = common.k_ra8_level_low;
pub const k_ra8_level_high = common.k_ra8_level_high;
pub const Ra8PinPull = common.Ra8PinPull;
pub const k_ra8_pull_none = common.k_ra8_pull_none;
pub const k_ra8_pull_up = common.k_ra8_pull_up;
pub const k_ra8_pull_down = common.k_ra8_pull_down;
pub const Ra8PinDrive = common.Ra8PinDrive;
pub const k_ra8_drive_low = common.k_ra8_drive_low;
pub const k_ra8_drive_medium = common.k_ra8_drive_medium;
pub const k_ra8_drive_high = common.k_ra8_drive_high;
pub const k_ra8_drive_highest = common.k_ra8_drive_highest;

pub const RA8_LOG_LEVEL_NONE = common.RA8_LOG_LEVEL_NONE;
pub const RA8_LOG_LEVEL_ERROR = common.RA8_LOG_LEVEL_ERROR;
pub const RA8_LOG_LEVEL_WARN = common.RA8_LOG_LEVEL_WARN;
pub const RA8_LOG_LEVEL_INFO = common.RA8_LOG_LEVEL_INFO;
pub const RA8_LOG_LEVEL_DEBUG = common.RA8_LOG_LEVEL_DEBUG;
pub const Ra8LogLevel = common.Ra8LogLevel;
pub const k_ra8_log_level_none = common.k_ra8_log_level_none;
pub const k_ra8_log_level_error = common.k_ra8_log_level_error;
pub const k_ra8_log_level_warn = common.k_ra8_log_level_warn;
pub const k_ra8_log_level_info = common.k_ra8_log_level_info;
pub const k_ra8_log_level_debug = common.k_ra8_log_level_debug;
pub const Ra8LogByteSinkFn = common.Ra8LogByteSinkFn;
pub const ra8_log_init = common.ra8_log_init;
pub const ra8_log_set_byte_sink = common.ra8_log_set_byte_sink;
pub const ra8_log_emit_error = common.ra8_log_emit_error;
pub const ra8_log_emit_warn = common.ra8_log_emit_warn;
pub const ra8_log_emit_info = common.ra8_log_emit_info;
pub const ra8_log_emit_debug = common.ra8_log_emit_debug;
pub const ra8_log_emit_error_val = common.ra8_log_emit_error_val;
pub const ra8_log_emit_warn_val = common.ra8_log_emit_warn_val;
pub const ra8_log_emit_info_val = common.ra8_log_emit_info_val;
pub const ra8_log_emit_debug_val = common.ra8_log_emit_debug_val;
pub const ra8_log_error = common.ra8_log_error;
pub const ra8_log_warn = common.ra8_log_warn;
pub const ra8_log_info = common.ra8_log_info;
pub const ra8_log_debug = common.ra8_log_debug;
pub const ra8_log_error_val = common.ra8_log_error_val;
pub const ra8_log_warn_val = common.ra8_log_warn_val;
pub const ra8_log_info_val = common.ra8_log_info_val;
pub const ra8_log_debug_val = common.ra8_log_debug_val;

pub const Ra8BoardMemmapBase = common.Ra8BoardMemmapBase;
pub const k_ra8_board_mram_base = common.k_ra8_board_mram_base;
pub const k_ra8_board_ofs_cfg_base = common.k_ra8_board_ofs_cfg_base;
pub const k_ra8_board_ofs_otp_base = common.k_ra8_board_ofs_otp_base;
pub const k_ra8_board_itcm_base = common.k_ra8_board_itcm_base;
pub const k_ra8_board_dtcm_base = common.k_ra8_board_dtcm_base;
pub const k_ra8_board_sram_base = common.k_ra8_board_sram_base;
pub const k_ra8_board_noinit_base = common.k_ra8_board_noinit_base;
pub const k_ra8_board_sdram_base = common.k_ra8_board_sdram_base;
pub const k_ra8_board_ns_mram_base = common.k_ra8_board_ns_mram_base;
pub const k_ra8_board_ns_sram_base = common.k_ra8_board_ns_sram_base;

pub const Ra8BoardMemmapSize = common.Ra8BoardMemmapSize;
pub const k_ra8_board_mram_size = common.k_ra8_board_mram_size;
pub const k_ra8_board_ofs_cfg_size = common.k_ra8_board_ofs_cfg_size;
pub const k_ra8_board_ofs_otp_size = common.k_ra8_board_ofs_otp_size;
pub const k_ra8_board_itcm_size = common.k_ra8_board_itcm_size;
pub const k_ra8_board_dtcm_size = common.k_ra8_board_dtcm_size;
pub const k_ra8_board_sram_size = common.k_ra8_board_sram_size;
pub const k_ra8_board_noinit_size = common.k_ra8_board_noinit_size;
pub const k_ra8_board_sdram_size = common.k_ra8_board_sdram_size;
pub const k_ra8_board_ns_mram_size = common.k_ra8_board_ns_mram_size;
pub const k_ra8_board_ns_sram_size = common.k_ra8_board_ns_sram_size;

pub const Ra8TargetModelBus = common.Ra8TargetModelBus;
pub const k_ra8_periph_bus_base_addr = common.k_ra8_periph_bus_base_addr;
pub const k_ra8_idau_ns_alias_offset = common.k_ra8_idau_ns_alias_offset;
pub const k_ra8_periph_bus_ns_base_addr = common.k_ra8_periph_bus_ns_base_addr;
pub const k_ra8_cpscu_base_addr = common.k_ra8_cpscu_base_addr;
pub const k_ra8_pscu_base_addr = common.k_ra8_pscu_base_addr;
pub const k_ra8_pscu_psarb_addr = common.k_ra8_pscu_psarb_addr;
pub const k_ra8_pscu_psarc_addr = common.k_ra8_pscu_psarc_addr;
pub const k_ra8_pscu_psard_addr = common.k_ra8_pscu_psard_addr;
pub const k_ra8_pscu_psare_addr = common.k_ra8_pscu_psare_addr;
pub const k_ra8_samon_cms_addr = common.k_ra8_samon_cms_addr;
pub const k_ra8_samon_sfs_addr = common.k_ra8_samon_sfs_addr;
pub const k_ra8_core_ppb_base_addr = common.k_ra8_core_ppb_base_addr;
pub const k_ra8_core_itm_base_addr = common.k_ra8_core_itm_base_addr;
pub const k_ra8_core_dwt_base_addr = common.k_ra8_core_dwt_base_addr;
pub const k_ra8_core_fpb_base_addr = common.k_ra8_core_fpb_base_addr;
pub const k_ra8_core_scs_base_addr = common.k_ra8_core_scs_base_addr;
pub const k_ra8_core_itns_base_addr = common.k_ra8_core_itns_base_addr;
pub const k_ra8_core_scb_base_addr = common.k_ra8_core_scb_base_addr;
pub const k_ra8_core_dcb_base_addr = common.k_ra8_core_dcb_base_addr;
pub const k_ra8_core_scs_ns_base_addr = common.k_ra8_core_scs_ns_base_addr;
pub const k_ra8_core_scb_ns_base_addr = common.k_ra8_core_scb_ns_base_addr;

// Re-exports from ra8_regs (register structs, bit masks, accessors)

// ---- soc.cgc ---------------------------------------------------------------
pub const Ra8Plodiv = soc.cgc.ra8_plodiv_t;
pub const k_ra8_plodiv_div4 = soc.cgc.k_ra8_plodiv_div4;

// ---- soc.ipc ---------------------------------------------------------------
pub const Ra8IpcCoreId = soc.ipc.ra8_ipc_core_id_t;
pub const k_ra8_ipc_core_cpu0 = soc.ipc.k_ra8_ipc_core_cpu0;

// ---- soc.lpm ---------------------------------------------------------------
pub const Ra8LpmDcssmode = soc.lpm.ra8_lpm_dcssmode_t;
pub const Ra8LpmSscr1Ss2lp = soc.lpm.ra8_lpm_sscr1_ss2lp_t;
pub const Ra8LpmDpsierIdx = soc.lpm.ra8_lpm_dpsier_idx_t;
pub const Ra8SleepMode = soc.lpm.ra8_sleep_mode_t;
pub const k_ra8_lpm_dcssmode_128us = soc.lpm.k_ra8_lpm_dcssmode_128us;
pub const k_ra8_lpm_dpsier2_drtcaie_mask = soc.lpm.k_ra8_lpm_dpsier2_drtcaie_mask;
pub const k_ra8_lpm_dpsier2_off = soc.lpm.k_ra8_lpm_dpsier2_off;
pub const k_ra8_lpm_dpsier_idx_2 = soc.lpm.k_ra8_lpm_dpsier_idx_2;
pub const k_ra8_lpm_lpscr_off = soc.lpm.k_ra8_lpm_lpscr_off;
pub const k_ra8_lpm_prcr_off = soc.lpm.k_ra8_lpm_prcr_off;
pub const k_ra8_lpm_prcr_prc1_msk = soc.lpm.k_ra8_lpm_prcr_prc1_msk;
pub const k_ra8_lpm_ss2lp_default = soc.lpm.k_ra8_lpm_ss2lp_default;
pub const k_ra8_lpm_wupen0_iwdt = soc.lpm.k_ra8_lpm_wupen0_iwdt;
pub const k_ra8_lpm_wupen0_off = soc.lpm.k_ra8_lpm_wupen0_off;
pub const k_ra8_lpm_wupen0_pvd1 = soc.lpm.k_ra8_lpm_wupen0_pvd1;
pub const k_ra8_lpm_wupen0_pvd2 = soc.lpm.k_ra8_lpm_wupen0_pvd2;
pub const k_ra8_lpm_wupen0_rtcalm = soc.lpm.k_ra8_lpm_wupen0_rtcalm;
pub const k_ra8_lpm_wupen0_rtcprd = soc.lpm.k_ra8_lpm_wupen0_rtcprd;
pub const k_ra8_lpm_wupen0_vbatt = soc.lpm.k_ra8_lpm_wupen0_vbatt;
pub const k_ra8_lpm_wupen1_comphs0 = soc.lpm.k_ra8_lpm_wupen1_comphs0;
pub const k_ra8_lpm_wupen1_i3c0 = soc.lpm.k_ra8_lpm_wupen1_i3c0;
pub const k_ra8_lpm_wupen1_off = soc.lpm.k_ra8_lpm_wupen1_off;
pub const k_ra8_lpm_wupen1_sosc = soc.lpm.k_ra8_lpm_wupen1_sosc;
pub const k_ra8_lpm_wupen1_ulpt0a = soc.lpm.k_ra8_lpm_wupen1_ulpt0a;
pub const k_ra8_lpm_wupen1_ulpt0b = soc.lpm.k_ra8_lpm_wupen1_ulpt0b;
pub const k_ra8_lpm_wupen1_ulpt0u = soc.lpm.k_ra8_lpm_wupen1_ulpt0u;
pub const k_ra8_sleep_mode_sleep = soc.lpm.k_ra8_sleep_mode_sleep;
pub const k_ra8_sleep_mode_software_std = soc.lpm.k_ra8_sleep_mode_software_std;
pub const k_ra8_sleep_mode_deep_standby_3 = soc.lpm.k_ra8_sleep_mode_deep_standby_3;
pub const ra8_lpm_icu_reg32 = soc.lpm.ra8_lpm_icu_reg32;
pub const ra8_lpm_sysc_reg16 = soc.lpm.ra8_lpm_sysc_reg16;
pub const ra8_lpm_sysc_reg8 = soc.lpm.ra8_lpm_sysc_reg8;

// ---- soc.lvd / soc.system --------------------------------------------------
pub const k_ra8_lvd_sr_mask_det = soc.lvd.k_ra8_lvd_sr_mask_det;
pub const k_ra8_lvd_sr_mask_mon = soc.lvd.k_ra8_lvd_sr_mask_mon;
pub const k_ra8_prcr_grp3_pvd = soc.system.k_ra8_prcr_grp3_pvd;
pub const k_ra8_prcr_key = soc.system.k_ra8_prcr_key;
pub const k_ra8_prcr_lock_all = soc.system.k_ra8_prcr_lock_all;
pub const ra8_sys_oscsf = soc.system.ra8_sys_oscsf;

// ---- soc.mpu ---------------------------------------------------------------
pub const RMpuRegs = soc.mpu.r_mpu_regs_t;
pub const ra8_mpu_regs = soc.mpu.ra8_mpu_regs;
pub const k_ra8_mpu_ctrl_enable = soc.mpu.k_ra8_mpu_ctrl_enable;
pub const k_ra8_mpu_ctrl_privdefena = soc.mpu.k_ra8_mpu_ctrl_privdefena;

// ---- soc.ospi / soc.rtc / soc.sci / soc.spi / soc.ssie / soc.usb -----------
pub const Ra8XspiLioMode = soc.ospi.ra8_xspi_lio_mode_t;
pub const k_ra8_xspi_lio_1s1s1s = soc.ospi.k_ra8_xspi_lio_1s1s1s;
pub const ra8_rtc = soc.rtc.ra8_rtc;
pub const k_ra8_sci_csr_bit_tdre = soc.sci.k_ra8_sci_csr_bit_tdre;
pub const ra8_sci = soc.sci.ra8_sci;
pub const k_ra8_spcr2_mask_splp2 = soc.spi.k_ra8_spcr2_mask_splp2;
pub const ra8_spi = soc.spi.ra8_spi;
pub const k_ra8_ssie_mask_iirq = soc.ssie.k_ra8_ssie_mask_iirq;
pub const ra8_ssie = soc.ssie.ra8_ssie;
pub const k_ra8_syscfg_bit_dprpu = soc.usb.k_ra8_syscfg_bit_dprpu;
pub const ra8_usb_fs = soc.usb.ra8_usb_fs;

// fw_ui / fw_box / fw_gfx / fw_widget / fw_app

pub const FwUiRect = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};

pub const FwBox = extern struct {
    kind: u8 = 0,
    grid_cols: u8 = 0,
    fixed: i16 = 0,
    flex: u16 = 0,
    pad: i16 = 0,
    gap: i16 = 0,
    fill: u32 = 0,
    border: u32 = 0,
    border_w: i16 = 0,
    tag: i16 = 0,
    first_child: i32 = 0,
    next: i32 = 0,
    rect: FwUiRect = .{},
};

pub const FwGfxFormat = u8;
pub const k_ra8_gfx_format_rgb565: FwGfxFormat = 2;
pub const k_ra8_gfx_format_rgb888: FwGfxFormat = 3;
pub const k_ra8_gfx_format_argb8888: FwGfxFormat = 4;

pub const FwGfxFont = extern struct {
    glyph_data: ?[*]const u8 = null,
    glyph_width: u8 = 0,
    glyph_height: u8 = 0,
    bytes_per_glyph: u8 = 0,
    first_codepoint: u8 = 0,
    last_codepoint: u8 = 0,
};

const fw_gfx = @import("fw_gfx");
const fw_widget = @import("fw_widget");
const fw_app = @import("fw_app");
pub const fw_app_mod = fw_app;
const fw_ota = @import("fw_ota");

pub const fw_gfx_font_8x16: FwGfxFont = .{
    .glyph_data = fw_gfx.font.font_8x16.glyph_data,
    .glyph_width = fw_gfx.font.font_8x16.glyph_width,
    .glyph_height = fw_gfx.font.font_8x16.glyph_height,
    .bytes_per_glyph = fw_gfx.font.font_8x16.bytes_per_glyph,
    .first_codepoint = fw_gfx.font.font_8x16.first_codepoint,
    .last_codepoint = fw_gfx.font.font_8x16.last_codepoint,
};
pub fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: FwGfxFormat) Ra8Err {
    return fw_gfx.abi.fw_gfx_init(fb, width, height, format);
}
pub fn fw_gfx_clear(color: u32) Ra8Err {
    return fw_gfx.abi.fw_gfx_clear(color);
}
pub fn fw_gfx_pixel(x: i32, y: i32, color: u32) Ra8Err {
    return fw_gfx.abi.fw_gfx_pixel(x, y, color);
}
pub fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) Ra8Err {
    return fw_gfx.abi.fw_gfx_rect(x, y, w, h, color, filled);
}
pub fn fw_gfx_text_out(
    x: i32,
    y: i32,
    str: ?[*:0]const u8,
    font: ?*const FwGfxFont,
    fg_color: u32,
    bg_color: u32,
) Ra8Err {
    return fw_gfx.abi.fw_gfx_text_out(x, y, str, if (font) |ptr| @ptrCast(ptr) else null, fg_color, bg_color);
}
pub fn fw_gfx_text_size(
    str: ?[*:0]const u8,
    font: ?*const FwGfxFont,
    out_w: ?*u32,
    out_h: ?*u32,
) Ra8Err {
    return fw_gfx.abi.fw_gfx_text_size(str, if (font) |ptr| @ptrCast(ptr) else null, out_w, out_h);
}

pub const FwWidgetEvKind = u8;
pub const k_ra8_widget_ev_touch: FwWidgetEvKind = 0;
pub const k_ra8_widget_ev_button: FwWidgetEvKind = 1;

pub const FwWidgetEvent = extern struct {
    kind: FwWidgetEvKind = 0,
    reserved: u8 = 0,
    button_id: u16 = 0,
    x: i32 = 0,
    y: i32 = 0,
};

pub const FwWidgetRefresh = u8;
pub const k_ra8_widget_refresh_none: FwWidgetRefresh = 0;
pub const k_ra8_widget_refresh_fast: FwWidgetRefresh = 1;
pub const k_ra8_widget_refresh_quality: FwWidgetRefresh = 2;

pub const FwWidgetAxis = u8;
pub const k_ra8_widget_axis_col: FwWidgetAxis = 0;
pub const k_ra8_widget_axis_row: FwWidgetAxis = 1;

pub const FwWidgetTextFace = u8;
pub const FwWidgetTextWeight = u8;
pub const FwWidgetTextSize = u8;
pub const FwWidgetPixelFormat = u8;

pub const FwWidgetAlign = u8;
pub const k_ra8_widget_align_left: FwWidgetAlign = 0;
pub const k_ra8_widget_align_center: FwWidgetAlign = 1;
pub const k_ra8_widget_align_right: FwWidgetAlign = 2;

pub const FwWidgetLabelWrap = u8;

pub const FwWidgetVtable = extern struct {
    measure: ?*const fn (?*FwWidget, i32, i32, ?*i32, ?*i32) void = null,
    render: ?*const fn (?*FwWidget) void = null,
    on_input: ?*const fn (?*FwWidget, ?*const FwWidgetEvent) bool = null,
};

pub const FwWidget = extern struct {
    vt: ?*const FwWidgetVtable = null,
    ctx: ?*anyopaque = null,
    rect: FwUiRect = .{},
    fixed: i16 = 0,
    flex: u16 = 0,
    action_id: u16 = 0,
    refresh: u8 = 0,
    visible: bool = false,
    dirty: bool = false,
};

pub const FwWidgetCanvasCaps = extern struct {
    pixel_format: FwWidgetPixelFormat = 0,
    color: u8 = 0,
    alpha: u8 = 0,
    gray4: u8 = 0,
    dither: u8 = 0,
    line: u8 = 0,
    blit: u8 = 0,
    clip: u8 = 0,
};

pub const FwWidgetPaint = extern struct {
    user: ?*anyopaque = null,
    fill_rect: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32) void = null,
    draw_text: ?*const fn (?*anyopaque, i32, i32, ?[*:0]const u8, u32, u32) void = null,
    text_size: ?*const fn (?*anyopaque, ?[*:0]const u8, ?*i32, ?*i32) void = null,
    draw_text_face: ?*const fn (?*anyopaque, i32, i32, ?[*]const u8, FwWidgetTextFace, u32, u32) void = null,
    text_size_face: ?*const fn (?*anyopaque, ?[*]const u8, FwWidgetTextFace, ?*i32, ?*i32) void = null,
    draw_text_style: ?*const fn (?*anyopaque, i32, i32, ?[*]const u8, FwWidgetTextFace, FwWidgetTextWeight, FwWidgetTextSize, u32, u32) void = null,
    text_size_style: ?*const fn (?*anyopaque, ?[*]const u8, FwWidgetTextFace, FwWidgetTextWeight, FwWidgetTextSize, ?*i32, ?*i32) void = null,
    draw_line: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32) void = null,
    blit: ?*const fn (?*anyopaque, i32, i32, i32, i32, ?[*]const u8, i32, FwWidgetPixelFormat) void = null,
    push_clip: ?*const fn (?*anyopaque, i32, i32, i32, i32) void = null,
    pop_clip: ?*const fn (?*anyopaque) void = null,
    fill_rect_alpha: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32, u8) void = null,
    caps: ?*const FwWidgetCanvasCaps = null,
};

pub const FwWidgetPanel = extern struct {
    children: ?*FwWidget = null,
    box_scratch: ?*FwBox = null,
    count: u16 = 0,
    box_cap: u16 = 0,
    gap: i16 = 0,
    pad: i16 = 0,
    axis: FwWidgetAxis = 0,
    reserved: u8 = 0,
    paint: ?*const FwWidgetPaint = null,
    bg: u32 = 0,
};

pub const FwWidgetLabel = extern struct {
    paint: ?*const FwWidgetPaint = null,
    text: ?[*:0]const u8 = null,
    fg: u32 = 0,
    bg: u32 = 0,
    pad: i16 = 0,
    @"align": FwWidgetAlign = 0,
    face: FwWidgetTextFace = 0,
    weight: FwWidgetTextWeight = 0,
    size: FwWidgetTextSize = 0,
    wrap: FwWidgetLabelWrap = 0,
};

pub fn fw_widget_invalidate(w: ?*FwWidget, refresh: FwWidgetRefresh) Ra8Err {
    return fw_widget.core.fw_widget_invalidate(if (w) |ptr| @ptrCast(ptr) else null, @fromBackingInt(@intCast(refresh)));
}
pub fn fw_widget_label_init(w: ?*FwWidget, label: ?*FwWidgetLabel) Ra8Err {
    return fw_widget.label.fw_widget_label_init(if (w) |ptr| @ptrCast(ptr) else null, if (label) |ptr| @ptrCast(ptr) else null);
}
pub fn fw_widget_panel_init(w: ?*FwWidget, panel: ?*FwWidgetPanel) Ra8Err {
    return fw_widget.panel.fw_widget_panel_init(if (w) |ptr| @ptrCast(ptr) else null, if (panel) |ptr| @ptrCast(ptr) else null);
}
pub fn fw_widget_panel_compose(
    panel_w: ?*FwWidget,
    frame: ?*const FwUiRect,
    out_damage: ?*FwUiRect,
    out_hint: ?*FwWidgetRefresh,
    out_dirty: ?*u16,
) Ra8Err {
    var hint_val: fw_widget.types.Refresh = .none;
    const rc = fw_widget.panel.fw_widget_panel_compose(
        if (panel_w) |ptr| @ptrCast(ptr) else null,
        if (frame) |ptr| @ptrCast(ptr) else null,
        if (out_damage) |ptr| @ptrCast(ptr) else null,
        if (out_hint != null) &hint_val else null,
        out_dirty,
    );
    if (out_hint) |h| h.* = @backingInt(hint_val);
    return rc;
}

pub const FwAppVtable = extern struct {
    init: ?*const fn (?*FwApp) callconv(.c) Ra8Err = null,
    on_enter: ?*const fn (?*FwApp) callconv(.c) void = null,
    tick: ?*const fn (?*FwApp) callconv(.c) void = null,
    render: ?*const fn (?*const FwApp) callconv(.c) void = null,
    on_input: ?*const fn (?*FwApp, ?*const FwWidgetEvent) callconv(.c) bool = null,
    on_leave: ?*const fn (?*FwApp) callconv(.c) void = null,
    deinit: ?*const fn (?*FwApp) callconv(.c) void = null,
};

pub const FwApp = extern struct {
    vt: ?*const FwAppVtable = null,
    ctx: ?*anyopaque = null,
    id: u16 = 0,
    name: ?[*:0]const u8 = null,
    removable: bool = false,
    initialized: bool = false,
};

pub const FwAppRegistry = extern struct {
    apps: ?[*]?*FwApp = null,
    cap: u16 = 0,
    count: u16 = 0,
    active: i16 = 0,
};

pub fn fw_app_registry_init(reg: ?*FwAppRegistry, storage: ?[*]?*FwApp, cap: u16) Ra8Err {
    return fw_app.fw_app_registry_init(if (reg) |ptr| @ptrCast(ptr) else null, if (storage) |ptr| @ptrCast(ptr) else null, cap);
}
pub fn fw_app_register(reg: ?*FwAppRegistry, app: ?*FwApp) Ra8Err {
    return fw_app.fw_app_register(if (reg) |ptr| @ptrCast(ptr) else null, if (app) |ptr| @ptrCast(ptr) else null);
}
pub fn fw_app_count(reg: ?*const FwAppRegistry, out_count: ?*u16) Ra8Err {
    return fw_app.fw_app_count(if (reg) |ptr| @ptrCast(ptr) else null, out_count);
}
pub fn fw_app_at(reg: ?*const FwAppRegistry, idx: u16, out_app: ?*?*FwApp) Ra8Err {
    return fw_app.fw_app_at(if (reg) |ptr| @ptrCast(ptr) else null, idx, if (out_app) |ptr| @ptrCast(ptr) else null);
}
pub fn fw_app_uninstall(reg: ?*FwAppRegistry, id: u16) Ra8Err {
    return fw_app.fw_app_uninstall(if (reg) |ptr| @ptrCast(ptr) else null, id);
}

// fw_mem (arena, slab, keycache, tile_cache, vmem, vmem_stream, vsource)

pub const FwArena = extern struct {
    base: ?[*]u8 = null,
    size: u32 = 0,
    used: u32 = 0,
    high_water: u32 = 0,
};

pub extern fn fw_arena_init(arena: ?*FwArena, base: ?*anyopaque, size: u32) callconv(.c) Ra8Err;
pub extern fn fw_arena_carve(arena: ?*FwArena, bytes: u32, alignment: u32, out_ptr: ?*?*anyopaque) callconv(.c) Ra8Err;
pub extern fn fw_arena_remaining(arena: ?*const FwArena, out_remaining: ?*u32) callconv(.c) Ra8Err;

pub const Ra8Slab = extern struct {
    base: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    free_head: u32 = 0,
    free_count: u32 = 0,
};

pub extern fn ra8_slab_init(slab: ?*Ra8Slab, buffer: ?*anyopaque, buffer_bytes: u32, cell_bytes: u32) callconv(.c) Ra8Err;
pub extern fn ra8_slab_alloc(slab: ?*Ra8Slab, out_cell: ?*?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_slab_free(slab: ?*Ra8Slab, cell: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_slab_stats(slab: ?*const Ra8Slab, out_free: ?*u32, out_total: ?*u32) callconv(.c) Ra8Err;

pub const FwKeycacheEvict = u8;
pub const fw_keycache_hash_fn = ?*const fn (?*const anyopaque, u32, ?*anyopaque) callconv(.c) u32;
pub const fw_keycache_render_fn = ?*const fn (?*anyopaque, ?*const anyopaque, ?[*]u8, u32, ?*anyopaque) callconv(.c) Ra8Err;

pub const FwKeycacheCell = extern struct {
    prev: i32 = 0,
    next: i32 = 0,
    hash_next: i32 = 0,
    pin_count: u16 = 0,
    seg: u8 = 0,
    valid: u8 = 0,
};

pub const FwKeycacheCfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    key_mem: ?[*]u8 = null,
    key_bytes: u32 = 0,
    user_mem: ?[*]u8 = null,
    user_bytes: u32 = 0,
    meta: ?[*]FwKeycacheCell = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    render: fw_keycache_render_fn = null,
    render_ctx: ?*anyopaque = null,
    evict: FwKeycacheEvict = 0,
    protected_pct: u8 = 0,
    hash: fw_keycache_hash_fn = null,
    hash_ctx: ?*anyopaque = null,
};

pub const FwKeycache = extern struct {
    cfg: FwKeycacheCfg = .{},
    pb_head: i32 = 0,
    pb_tail: i32 = 0,
    pt_head: i32 = 0,
    pt_tail: i32 = 0,
    protected_count: u32 = 0,
    protected_cap: u32 = 0,
    hits: u32 = 0,
    misses: u32 = 0,
    evictions: u32 = 0,
};

pub const Ra8TileKey = extern struct {
    image_id: u32 = 0,
    tile_x: u16 = 0,
    tile_y: u16 = 0,
    zoom: u16 = 0,
    reserved: u16 = 0,
};

pub const Ra8TileDims = extern struct {
    w: u16 = 0,
    h: u16 = 0,
};

pub const Ra8Tile = extern struct {
    pixels: ?[*]const u8 = null,
    width: u16 = 0,
    height: u16 = 0,
};

pub const ra8_tile_decode_fn = ?*const fn (?*anyopaque, ?*const Ra8TileKey, ?[*]u8, u32, ?*u16, ?*u16) callconv(.c) Ra8Err;

pub const FwTileCacheCfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    meta: ?[*]FwKeycacheCell = null,
    keys: ?[*]Ra8TileKey = null,
    dims: ?[*]Ra8TileDims = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    decode: ra8_tile_decode_fn = null,
    decode_ctx: ?*anyopaque = null,
};

pub const FwTileCache = extern struct {
    kc: FwKeycache = .{},
    decode: ra8_tile_decode_fn = null,
    decode_ctx: ?*anyopaque = null,
};

pub extern fn fw_tile_cache_init(tc: ?*FwTileCache, cfg: ?*const FwTileCacheCfg) callconv(.c) Ra8Err;
pub extern fn fw_tile_cache_get(tc: ?*FwTileCache, key: ?*const Ra8TileKey, out_tile: ?*Ra8Tile) callconv(.c) Ra8Err;
pub extern fn fw_tile_cache_put(tc: ?*FwTileCache, pixels: ?[*]const u8) callconv(.c) Ra8Err;
pub extern fn fw_tile_cache_stats(tc: ?*const FwTileCache, out_hits: ?*u32, out_misses: ?*u32, out_evictions: ?*u32) callconv(.c) Ra8Err;

pub const fw_vmem_loader_fn = ?*const fn (?*anyopaque, u32, u64, ?[*]u8, u32) callconv(.c) Ra8Err;
pub const FwVmemFrame = FwKeycacheCell;

pub const FwVmemKey = extern struct {
    object_id: u32 = 0,
    offset: u64 = 0,
};

pub const FwVmemCfg = extern struct {
    frame_mem: ?[*]u8 = null,
    frame_bytes: u32 = 0,
    frame_count: u32 = 0,
    meta: ?[*]FwVmemFrame = null,
    keys: ?[*]FwVmemKey = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    loader: fw_vmem_loader_fn = null,
    loader_ctx: ?*anyopaque = null,
    protected_pct: u8 = 0,
};

pub const FwVmem = extern struct {
    cfg: FwVmemCfg = .{},
    kc: FwKeycache = .{},
    protected_cap: u32 = 0,
};

pub extern fn fw_vmem_init(vm: ?*FwVmem, cfg: ?*const FwVmemCfg) callconv(.c) Ra8Err;
pub extern fn fw_vmem_stats(vm: ?*const FwVmem, out_hits: ?*u32, out_misses: ?*u32, out_evictions: ?*u32) callconv(.c) Ra8Err;

pub const FwVmemStream = extern struct {
    vm: ?*FwVmem = null,
    object_id: u32 = 0,
    frame_bytes: u32 = 0,
    size: u64 = 0,
};

pub extern fn fw_vmem_stream_init(st: ?*FwVmemStream, vm: ?*FwVmem, object_id: u32, size: u64) callconv(.c) Ra8Err;
pub extern fn fw_vmem_stream_read_checked(st: ?*FwVmemStream, offset: u64, buf: ?*anyopaque, len: u32, out_read: ?*u32) callconv(.c) Ra8Err;
pub extern fn fw_vmem_stream_read(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: u32, out_read: ?*u32) callconv(.c) Ra8Err;

pub const ra8_vsource_read_fn = ?*const fn (?*anyopaque, u64, ?[*]u8, u32) callconv(.c) Ra8Err;

pub const Ra8VsourceObj = extern struct {
    read: ra8_vsource_read_fn = null,
    ctx: ?*anyopaque = null,
    xip: ?[*]const u8 = null,
    base: u64 = 0,
    size: u64 = 0,
};

pub const Ra8Vsource = extern struct {
    objs: ?*Ra8VsourceObj = null,
    cap: u32 = 0,
    count: u32 = 0,
};

pub extern fn ra8_vsource_init(vs: ?*Ra8Vsource, objs: ?[*]Ra8VsourceObj, cap: u32) callconv(.c) Ra8Err;
pub extern fn ra8_vsource_add_paged(
    vs: ?*Ra8Vsource,
    read: ra8_vsource_read_fn,
    ctx: ?*anyopaque,
    base: u64,
    size: u64,
    out_id: ?*u32,
) callconv(.c) Ra8Err;
pub extern fn ra8_vsource_loader(ctx: ?*anyopaque, object_id: u32, offset: u64, frame: ?[*]u8, frame_bytes: u32) callconv(.c) Ra8Err;

// fw_modem_at / fw_ota / fw_power_profile / fw_crypto / fw_touch_cal / fw_wifi

pub const FwModemAtIo = extern struct {
    tx_byte: ?*const fn (?*anyopaque, u8) callconv(.c) Ra8Err = null,
    rx_byte: ?*const fn (?*anyopaque, ?*u8) callconv(.c) Ra8Err = null,
    now_ms: ?*const fn (?*anyopaque) callconv(.c) u32 = null,
    ctx: ?*anyopaque = null,
};

pub const FwModemAtCfg = extern struct {
    io: FwModemAtIo = .{},
    line_buf: ?[*]u8 = null,
    line_buf_len: u16 = 0,
    default_timeout_ms: u16 = 0,
};

pub const FwModemAtUrcFn = ?*const fn (?[*:0]const u8, ?*anyopaque) callconv(.c) void;

pub extern fn fw_modem_at_init(cfg: ?*const FwModemAtCfg) callconv(.c) Ra8Err;
pub extern fn fw_modem_at_send_cmd(cmd: ?[*:0]const u8, expected_response: ?[*:0]const u8, timeout_ms: u16) callconv(.c) Ra8Err;
pub extern fn fw_modem_at_send_cmd_capture(cmd: ?[*:0]const u8, out_buf: ?[*]u8, buf_len: usize, timeout_ms: u16) callconv(.c) Ra8Err;
pub extern fn fw_modem_at_register_unsolicited_handler(prefix: ?[*:0]const u8, fn_ptr: FwModemAtUrcFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn fw_modem_at_poll() callconv(.c) Ra8Err;

pub const FwOtaConstants = u32;
pub const k_ra8_ota_sha256_bytes: FwOtaConstants = 32;
pub const k_ra8_ota_signature_max_bytes: FwOtaConstants = 96;
pub const k_ra8_ota_url_max_bytes: FwOtaConstants = 256;
pub const k_ra8_ota_version_str_bytes: FwOtaConstants = 32;

pub const FwOtaState = u8;
pub const k_ra8_ota_state_idle: FwOtaState = 0;
pub const k_ra8_ota_state_checking: FwOtaState = 1;
pub const k_ra8_ota_state_downloading: FwOtaState = 2;
pub const k_ra8_ota_state_verifying: FwOtaState = 3;
pub const k_ra8_ota_state_committing: FwOtaState = 4;
pub const k_ra8_ota_state_done: FwOtaState = 5;
pub const k_ra8_ota_state_error: FwOtaState = 6;
pub const k_ra8_ota_state_count: FwOtaState = 7;

pub const FwOtaManifest = extern struct {
    version: [k_ra8_ota_version_str_bytes]u8 = @splat(0),
    image_url: [k_ra8_ota_url_max_bytes]u8 = @splat(0),
    image_size_bytes: u32 = 0,
    image_sha256: [k_ra8_ota_sha256_bytes]u8 = @splat(0),
    signature: [k_ra8_ota_signature_max_bytes]u8 = @splat(0),
    signature_len: u16 = 0,
};

pub const FwOtaProgress = extern struct {
    state: FwOtaState = 0,
    bytes_done: u32 = 0,
    bytes_total: u32 = 0,
    last_err: Ra8Err = 0,
};

pub const FwOtaProgressCb = ?*const fn (?*const FwOtaProgress) callconv(.c) void;

pub const FwOtaNetIface = extern struct {
    open: ?*const fn (?*anyopaque, ?[*:0]const u8, ?*u32) callconv(.c) Ra8Err = null,
    read: ?*const fn (?*anyopaque, ?[*]u8, u32, ?*u32) callconv(.c) Ra8Err = null,
    close: ?*const fn (?*anyopaque) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const FwOtaCryptoIface = extern struct {
    sha256_init: ?*const fn (?*anyopaque) callconv(.c) Ra8Err = null,
    sha256_update: ?*const fn (?*anyopaque, ?[*]const u8, u32) callconv(.c) Ra8Err = null,
    sha256_final: ?*const fn (?*anyopaque, ?[*]u8) callconv(.c) Ra8Err = null,
    ecdsa_verify: ?*const fn (?*anyopaque, u32, ?[*]const u8, ?[*]const u8, u32) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const FwOtaFlashIface = extern struct {
    erase: ?*const fn (?*anyopaque, u32, u32) callconv(.c) Ra8Err = null,
    program: ?*const fn (?*anyopaque, u32, ?[*]const u8, u32) callconv(.c) Ra8Err = null,
    set_startup: ?*const fn (?*anyopaque, u8, bool) callconv(.c) Ra8Err = null,
    readback: ?*const fn (?*anyopaque, u32, ?[*]u8, u32) callconv(.c) Ra8Err = null,
    inactive_bank_addr: u32 = 0,
    bank_size_bytes: u32 = 0,
    inactive_bank_index: u8 = 0,
    ctx: ?*anyopaque = null,
};

pub const FwOtaCfg = extern struct {
    manifest_url: [k_ra8_ota_url_max_bytes]u8 = @splat(0),
    pubkey_handle: u32 = 0,
    on_progress: FwOtaProgressCb = null,
    net: FwOtaNetIface = .{},
    crypto: FwOtaCryptoIface = .{},
    flash: FwOtaFlashIface = .{},
    run_as_thread: bool = false,
};

fn otaCfgFromWire(src: *const FwOtaCfg) fw_ota.Cfg {
    return .{
        .manifest_url = src.manifest_url,
        .pubkey_handle = src.pubkey_handle,
        .on_progress = if (src.on_progress) |cb| @ptrCast(cb) else null,
        .net = .{
            .open = if (src.net.open) |f| @ptrCast(f) else null,
            .read = if (src.net.read) |f| @ptrCast(f) else null,
            .close = if (src.net.close) |f| @ptrCast(f) else null,
            .ctx = src.net.ctx,
        },
        .crypto = .{
            .sha256_init = if (src.crypto.sha256_init) |f| @ptrCast(f) else null,
            .sha256_update = if (src.crypto.sha256_update) |f| @ptrCast(f) else null,
            .sha256_final = if (src.crypto.sha256_final) |f| @ptrCast(f) else null,
            .ecdsa_verify = if (src.crypto.ecdsa_verify) |f| @ptrCast(f) else null,
            .ctx = src.crypto.ctx,
        },
        .flash = .{
            .erase = if (src.flash.erase) |f| @ptrCast(f) else null,
            .program = if (src.flash.program) |f| @ptrCast(f) else null,
            .set_startup = if (src.flash.set_startup) |f| @ptrCast(f) else null,
            .readback = if (src.flash.readback) |f| @ptrCast(f) else null,
            .inactive_bank_addr = src.flash.inactive_bank_addr,
            .bank_size_bytes = src.flash.bank_size_bytes,
            .inactive_bank_index = src.flash.inactive_bank_index,
            .ctx = src.flash.ctx,
        },
        .run_as_thread = src.run_as_thread,
    };
}
fn otaManifestFromWire(src: *const FwOtaManifest) fw_ota.Manifest {
    return .{
        .version = src.version,
        .image_url = src.image_url,
        .image_size_bytes = src.image_size_bytes,
        .image_sha256 = src.image_sha256,
        .signature = src.signature,
        .signature_len = src.signature_len,
    };
}
pub fn fw_ota_init(cfg: ?*const FwOtaCfg) Ra8Err {
    const c = cfg orelse return fw_ota.init(null);
    const native = otaCfgFromWire(c);
    return fw_ota.init(&native);
}
pub fn fw_ota_deinit() Ra8Err {
    return fw_ota.deinit();
}
pub fn fw_ota_download_to_inactive_bank(manifest: ?*const FwOtaManifest) Ra8Err {
    const m = manifest orelse return fw_ota.downloadToInactiveBank(null);
    const native = otaManifestFromWire(m);
    return fw_ota.downloadToInactiveBank(&native);
}
pub fn fw_ota_verify_signature(manifest: ?*const FwOtaManifest) Ra8Err {
    const m = manifest orelse return fw_ota.verifySignature(null);
    const native = otaManifestFromWire(m);
    return fw_ota.verifySignature(&native);
}
pub fn fw_ota_commit_and_reboot() Ra8Err {
    return fw_ota.commitAndReboot();
}
pub fn fw_ota_get_state() FwOtaState {
    return fw_ota.getState();
}

pub const FwPowerProfileLimits = u8;
pub const k_ra8_power_profile_max_regions: FwPowerProfileLimits = 16;

pub const FwPowerProfileRegionId = u8;
pub const k_ra8_power_profile_region_active: FwPowerProfileRegionId = 0;
pub const k_ra8_power_profile_region_sleep: FwPowerProfileRegionId = 1;
pub const k_ra8_power_profile_region_software_standby: FwPowerProfileRegionId = 2;
pub const k_ra8_power_profile_region_deep_standby: FwPowerProfileRegionId = 3;
pub const k_ra8_power_profile_region_snooze: FwPowerProfileRegionId = 4;
pub const k_ra8_power_profile_region_user_0: FwPowerProfileRegionId = 5;

pub const FwPowerProfileGpioPulseFn = ?*const fn (?*anyopaque, FwPowerProfileRegionId, bool) callconv(.c) void;
pub const FwPowerProfileNowUsFn = ?*const fn (?*anyopaque) callconv(.c) u64;

pub const FwPowerProfileRegionStats = extern struct {
    entries: u64 = 0,
    exits: u64 = 0,
    total_time_us: u64 = 0,
    last_enter_us: u64 = 0,
    is_open: bool = false,
};

pub const FwPowerProfileStats = extern struct {
    regions: [k_ra8_power_profile_max_regions]FwPowerProfileRegionStats = std.mem.zeroes([k_ra8_power_profile_max_regions]FwPowerProfileRegionStats),
};

pub const FwPowerProfileConfig = extern struct {
    pulse: FwPowerProfileGpioPulseFn = null,
    now_us: FwPowerProfileNowUsFn = null,
    user_ctx_gpio: ?*anyopaque = null,
    user_ctx_time: ?*anyopaque = null,
};

pub extern fn fw_power_profile_init(cfg: ?*const FwPowerProfileConfig) callconv(.c) Ra8Err;
pub extern fn fw_power_profile_mark_enter(region_id: FwPowerProfileRegionId) callconv(.c) Ra8Err;
pub extern fn fw_power_profile_mark_exit(region_id: FwPowerProfileRegionId) callconv(.c) Ra8Err;
pub extern fn fw_power_profile_get_stats(out_stats: ?*FwPowerProfileStats) callconv(.c) Ra8Err;

pub extern fn fw_crypto_init() callconv(.c) Ra8Err;
pub extern fn fw_crypto_deinit() callconv(.c) Ra8Err;
pub extern fn fw_crypto_random(out: ?[*]u8, out_len: usize) callconv(.c) Ra8Err;

pub const FwTouchCalLimits = u8;
pub const k_ra8_touch_cal_blob_size: FwTouchCalLimits = 36;

pub const FwTouchCalPoint = extern struct {
    x: i32 = 0,
    y: i32 = 0,
};

pub const FwTouchCalMatrix = extern struct {
    a: f32 = 0,
    b: f32 = 0,
    c: f32 = 0,
    d: f32 = 0,
    e: f32 = 0,
    f: f32 = 0,
};

pub extern fn fw_touch_cal_compute(
    raw: ?[*]const FwTouchCalPoint,
    screen: ?[*]const FwTouchCalPoint,
    n: u8,
    out_mtx: ?*FwTouchCalMatrix,
) callconv(.c) Ra8Err;
pub extern fn fw_touch_cal_apply(
    raw: FwTouchCalPoint,
    matrix: ?*const FwTouchCalMatrix,
    screen_width: u16,
    screen_height: u16,
    out_screen: ?*FwTouchCalPoint,
) callconv(.c) Ra8Err;
pub extern fn fw_touch_cal_save(matrix: ?*const FwTouchCalMatrix, dst: ?[*]u8, dst_size: usize) callconv(.c) Ra8Err;
pub extern fn fw_touch_cal_load(src: ?[*]const u8, src_size: usize, out_matrix: ?*FwTouchCalMatrix) callconv(.c) Ra8Err;

pub const FwWifiLimits = u8;
pub const k_ra8_wifi_mac_bytes: FwWifiLimits = 6;
pub const k_ra8_wifi_ssid_max: FwWifiLimits = 32;

pub const FwWifiState = u8;
pub const FwWifiLink = u8;
pub const k_ra8_wifi_link_down: FwWifiLink = 0;
pub const k_ra8_wifi_link_up: FwWifiLink = 1;

pub const FwWifiMac = extern struct {
    octet: [k_ra8_wifi_mac_bytes]u8 = @splat(0),
};

pub const FwWifiLease = extern struct {
    ip: u32 = 0,
    mask: u32 = 0,
    gateway: u32 = 0,
    dhcp_server: u32 = 0,
    bound: bool = false,
};

pub const FwWifiAp = extern struct {
    bssid: FwWifiMac = .{},
    ssid: [k_ra8_wifi_ssid_max + 1]u8 = @splat(0),
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    authmode: i32 = 0,
};

pub const fw_wifi_ip_bind_fn = ?*const fn (?*anyopaque, ?*const FwWifiMac, ?*FwWifiLease) callconv(.c) Ra8Err;

pub const FwWifiBackend = extern struct {
    open: ?*const fn (?*anyopaque) callconv(.c) Ra8Err = null,
    close: ?*const fn (?*anyopaque) callconv(.c) Ra8Err = null,
    radio_up: ?*const fn (?*anyopaque) callconv(.c) Ra8Err = null,
    radio_down: ?*const fn (?*anyopaque) callconv(.c) Ra8Err = null,
    join: ?*const fn (?*anyopaque, ?[*:0]const u8, ?[*:0]const u8) callconv(.c) Ra8Err = null,
    leave: ?*const fn (?*anyopaque) callconv(.c) Ra8Err = null,
    service: ?*const fn (?*anyopaque, ?*FwWifiLink) callconv(.c) Ra8Err = null,
    get_mac: ?*const fn (?*anyopaque, ?*FwWifiMac) callconv(.c) Ra8Err = null,
    get_ap: ?*const fn (?*anyopaque, ?*FwWifiAp) callconv(.c) Ra8Err = null,
    scan: ?*const fn (?*anyopaque, ?[*]FwWifiAp, u16, ?*u16) callconv(.c) Ra8Err = null,
    idle: ?*const fn (?*anyopaque, u16) callconv(.c) void = null,
};

pub const FwWifiCfg = extern struct {
    backend: ?*const FwWifiBackend = null,
    backend_ctx: ?*anyopaque = null,
    ip_bind: fw_wifi_ip_bind_fn = null,
    ip_ctx: ?*anyopaque = null,
};

pub const FwWifi = extern struct {
    backend: ?*const FwWifiBackend = null,
    backend_ctx: ?*anyopaque = null,
    ip_bind: fw_wifi_ip_bind_fn = null,
    ip_ctx: ?*anyopaque = null,
    mac: FwWifiMac = .{},
    lease: FwWifiLease = .{},
    state: FwWifiState = 0,
    rssi: i8 = 0,
    open: bool = false,
    radio_on: bool = false,
    mac_valid: bool = false,
};

// fw_fs & ra8_io

pub const Ra8FsMode = u8;
pub const k_ra8_fs_mode_read: Ra8FsMode = 0;
pub const k_ra8_fs_mode_write: Ra8FsMode = 1;
pub const k_ra8_fs_mode_append: Ra8FsMode = 2;

pub const Ra8FsType = u8;
pub const k_ra8_fs_type_unknown: Ra8FsType = 0;
pub const k_ra8_fs_type_fat12: Ra8FsType = 12;
pub const k_ra8_fs_type_fat16: Ra8FsType = 16;
pub const k_ra8_fs_type_fat32: Ra8FsType = 32;
pub const k_ra8_fs_type_exfat: Ra8FsType = 64;

pub const Ra8FsBackend = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, ?[*]u8) callconv(.c) Ra8Err = null,
    write_block: ?*const fn (?*anyopaque, u64, u32, ?[*]const u8) callconv(.c) Ra8Err = null,
    get_capacity: ?*const fn (?*anyopaque, ?*u64, ?*u32) callconv(.c) Ra8Err = null,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8FsFormatOpts = extern struct {
    type: Ra8FsType = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

pub const Ra8FsMount = extern struct {
    backend: Ra8FsBackend = .{},
    type: Ra8FsType = 0,
    bytes_per_sector: u32 = 0,
    sectors_per_cluster: u32 = 0,
    reserved_sectors: u32 = 0,
    num_fats: u32 = 0,
    root_entries: u32 = 0,
    total_sectors: u64 = 0,
    fat_size_sectors: u32 = 0,
    root_cluster: u32 = 0,
    first_fat_lba: u64 = 0,
    first_root_lba: u64 = 0,
    first_data_lba: u64 = 0,
    count_of_clusters: u32 = 0,
    partition_base_lba: u64 = 0,
    in_use: u8 = 0,
    exfat_upcase_ok: u8 = 0,
};

pub const Ra8FsFile = extern struct {
    mount: ?*Ra8FsMount = null,
    first_cluster: u32 = 0,
    cur_cluster: u32 = 0,
    walk_cache_idx: u32 = 0,
    walk_cache_cluster: u32 = 0,
    size_bytes: u64 = 0,
    offset: u64 = 0,
    dir_entry_lba: u64 = 0,
    dir_entry_idx: u32 = 0,
    valid_bytes: u64 = 0,
    entry_set_cluster: u32 = 0,
    entry_set_index: u32 = 0,
    entry_set_count: u32 = 0,
    alloc_clusters: u32 = 0,
    tail_cluster: u32 = 0,
    mode: Ra8FsMode = 0,
    in_use: u8 = 0,
    no_fat_chain: u8 = 0,
    dirty: u8 = 0,
};

pub extern fn ra8_fs_format(backend: ?*const Ra8FsBackend, opts: ?*const Ra8FsFormatOpts) callconv(.c) Ra8Err;
pub extern fn ra8_fs_mount(backend: ?*const Ra8FsBackend, out_handle: ?*?*Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn ra8_fs_unmount(handle: ?*Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn ra8_fs_close(file: ?*Ra8FsFile) callconv(.c) Ra8Err;
pub extern fn ra8_fs_read(file: ?*Ra8FsFile, buf: ?[*]u8, max_len: u32, got_len: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_fs_write(file: ?*Ra8FsFile, buf: ?[*]const u8, len: u32) callconv(.c) Ra8Err;

pub const Ra8IoBlockSize = u16;
pub const k_ra8_io_block_size_bytes: Ra8IoBlockSize = 512;

pub const Ra8IoEraseValue = u8;
pub const k_ra8_io_erase_value_zero: Ra8IoEraseValue = 0x00;
pub const k_ra8_io_erase_value_ones: Ra8IoEraseValue = 0xFF;

pub const Ra8IoBlockdevCaps = extern struct {
    block_count: u32 = 0,
    erase_unit_blocks: u32 = 0,
    program_size_bytes: u32 = 0,
    logical_block_bytes: u16 = 0,
    erase_value: u8 = 0,
    must_erase_before_write: bool = false,
    read_only: bool = false,
};

pub const Ra8IoBlockdevIface = opaque {};
pub const Ra8IoBlockdev = extern struct {
    iface: ?*const Ra8IoBlockdevIface = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8IoBlockdevRamState = extern struct {
    storage: ?[*]u8 = null,
    block_count: u32 = 0,
    read_only: bool = false,
};

pub const Ra8IoBlockdevXspiState = extern struct {
    instance: u8 = 0,
    base_off: u32 = 0,
    block_count: u32 = 0,
    read_only: bool = false,
};

pub const Ra8IoStreamIface = opaque {};
pub const Ra8IoStream = extern struct {
    iface: ?*const Ra8IoStreamIface = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8IoStreamRamState = extern struct {
    buf: ?[*]u8 = null,
    cap: u32 = 0,
    len: u32 = 0,
};

pub extern fn ra8_io_blockdev_get_caps(bd: ?*const Ra8IoBlockdev, out: ?*Ra8IoBlockdevCaps) callconv(.c) Ra8Err;
pub extern fn ra8_io_blockdev_as_fs_backend(bd: ?*const Ra8IoBlockdev, out: ?*Ra8FsBackend) callconv(.c) Ra8Err;
pub extern fn ra8_io_blockdev_ram_init(
    bd: ?*Ra8IoBlockdev,
    state: ?*Ra8IoBlockdevRamState,
    storage: ?[*]u8,
    block_count: u32,
    read_only: bool,
) callconv(.c) Ra8Err;
pub extern fn ra8_io_blockdev_xspi_init(
    bd: ?*Ra8IoBlockdev,
    state: ?*Ra8IoBlockdevXspiState,
    instance: u8,
    base_off: u32,
    block_count: u32,
    read_only: bool,
) callconv(.c) Ra8Err;
pub extern fn ra8_io_stream_puts(s: ?*Ra8IoStream, str: ?[*]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_io_stream_ram_init(s: ?*Ra8IoStream, state: ?*Ra8IoStreamRamState, buf: ?[*]u8, cap: u32) callconv(.c) Ra8Err;
pub extern fn ra8_io_stream_ram_used(state: ?*const Ra8IoStreamRamState, out_used: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_init() callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_mount(name: ?[*:0]const u8, mount: ?*Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_unmount(name: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_open(path: ?[*:0]const u8, mode: Ra8FsMode, out_file: ?*?*Ra8FsFile) callconv(.c) Ra8Err;

// ra8_board_ek_ra8d2 / ra8_gpio_constants / ra8_port_utils / ra8_mpu / ra8_nsc / ra8_scb

pub const Ra8BoardLedId = u8;
pub const k_ra8_board_led1: Ra8BoardLedId = 0;
pub const k_ra8_board_led2: Ra8BoardLedId = 1;
pub const k_ra8_board_led3: Ra8BoardLedId = 2;
pub const k_ra8_board_led_count: Ra8BoardLedId = 3;

pub const Ra8BoardUartSciChannel = u8;
pub const k_ra8_board_uart_console_sci_channel: Ra8BoardUartSciChannel = 8;

pub extern fn ra8_board_led_init(led: Ra8BoardLedId) callconv(.c) Ra8Err;
pub extern fn ra8_board_led_toggle(led: Ra8BoardLedId) callconv(.c) Ra8Err;
pub extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) Ra8Err;
pub extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) Ra8Err;
pub extern fn ra8_board_uart_console_flush() callconv(.c) Ra8Err;
pub extern fn ra8_board_ethernet_init() callconv(.c) Ra8Err;

pub const Ra8Psel = u8;
pub const k_ra8_psel_gpio: Ra8Psel = 0x00;
pub const k_ra8_psel_sci_async: Ra8Psel = 0x04;
pub const k_ra8_psel_usb_fs: Ra8Psel = 0x13;
pub const k_ra8_psel_usb_hs: Ra8Psel = 0x14;

pub extern fn ra8_pfs_route_peripheral(pin: Ra8PortPin, psel: Ra8Psel, owner: ?[*]const u8) callconv(.c) Ra8Err;

pub const Ra8MpuPerm = u8;
pub const k_ra8_mpu_perm_none: Ra8MpuPerm = 0;
pub const k_ra8_mpu_perm_ro: Ra8MpuPerm = 1;
pub const k_ra8_mpu_perm_rw: Ra8MpuPerm = 2;

pub const Ra8MpuShare = u8;
pub const k_ra8_mpu_share_non: Ra8MpuShare = 0;
pub const k_ra8_mpu_share_outer: Ra8MpuShare = 2;
pub const k_ra8_mpu_share_inner: Ra8MpuShare = 3;

pub const Ra8MpuAttrIdx = u8;
pub const k_ra8_mpu_attr_idx_0: Ra8MpuAttrIdx = 0;
pub const k_ra8_mpu_attr_idx_1: Ra8MpuAttrIdx = 1;
pub const k_ra8_mpu_attr_idx_2: Ra8MpuAttrIdx = 2;
pub const k_ra8_mpu_attr_idx_3: Ra8MpuAttrIdx = 3;
pub const k_ra8_mpu_attr_idx_4: Ra8MpuAttrIdx = 4;
pub const k_ra8_mpu_attr_idx_5: Ra8MpuAttrIdx = 5;
pub const k_ra8_mpu_attr_idx_6: Ra8MpuAttrIdx = 6;
pub const k_ra8_mpu_attr_idx_7: Ra8MpuAttrIdx = 7;

pub const Ra8MpuRegion = extern struct {
    base: usize = 0,
    size: u32 = 0,
    priv: Ra8MpuPerm = 0,
    unpriv: Ra8MpuPerm = 0,
    executable: bool = false,
    shareable: Ra8MpuShare = 0,
    attr_idx: Ra8MpuAttrIdx = 0,
};

pub const Ra8MpuCfg = extern struct {
    regions: ?[*]const Ra8MpuRegion = null,
    region_count: u8 = 0,
    mair0: u32 = 0,
    mair1: u32 = 0,
    privdefena: bool = false,
    hfnmiena: bool = false,
};

pub extern fn ra8_mpu_configure(cfg: ?*const Ra8MpuCfg) callconv(.c) Ra8Err;
pub extern fn ra8_mpu_enable() callconv(.c) Ra8Err;
pub extern fn ra8_mpu_disable() callconv(.c) Ra8Err;
pub extern fn ra8_mpu_apply_boot_map() callconv(.c) Ra8Err;
pub extern fn ra8_mpu_boot_map(out_count: ?*u8) callconv(.c) ?[*]const Ra8MpuRegion;
pub inline fn ra8_mpu_is_enabled() bool {
    const f = @extern(*const fn () callconv(.c) u8, .{ .name = "ra8_mpu_is_enabled" });
    return f() != 0;
}

pub const Ra8ClockId = u8;
pub const k_ra8_clock_id_cpuclk0: Ra8ClockId = 0;
pub const k_ra8_clock_id_cpuclk1: Ra8ClockId = 1;
pub const k_ra8_clock_id_iclk: Ra8ClockId = 2;
pub const k_ra8_clock_id_pclka: Ra8ClockId = 3;
pub const k_ra8_clock_id_pclkb: Ra8ClockId = 4;
pub const k_ra8_clock_id_pclkc: Ra8ClockId = 5;
pub const k_ra8_clock_id_pclkd: Ra8ClockId = 6;
pub const k_ra8_clock_id_pclke: Ra8ClockId = 7;
pub const k_ra8_clock_id_fclk: Ra8ClockId = 8;
pub const k_ra8_clock_id_mriclk: Ra8ClockId = 9;

pub extern fn ra8_cgc_init() callconv(.c) Ra8Err;
pub extern fn ra8_cgc_get_clock_hz(id: Ra8ClockId, out_hz: ?*u32) callconv(.c) Ra8Err;

pub extern fn ra8_nsc_cgc_pll2_enable(mul_int: u8, mul_quarters: u8, p_div_code: Ra8Plodiv) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_cgc_usbfs_clock_enable() callconv(.c) Ra8Err;
pub extern fn ra8_nsc_cgc_get_clock_hz(id: Ra8ClockId, hz_out: ?*u32) callconv(.c) Ra8Err;

pub const Ra8ScbFaultStatus = extern struct {
    cfsr: u32 = 0,
    hfsr: u32 = 0,
    dfsr: u32 = 0,
    mmfar: u32 = 0,
    bfar: u32 = 0,
    afsr: u32 = 0,
    sfsr: u32 = 0,
    sfar: u32 = 0,
};

pub inline fn ra8_scb_read_fault_status(out: ?*Ra8ScbFaultStatus) Ra8Err {
    const f = @extern(*const fn (out: ?*Ra8ScbFaultStatus) callconv(.c) i32, .{ .name = "ra8_scb_read_fault_status" });
    return @intCast(f(out));
}
pub extern fn ra8_scb_set_vtor(base: usize) callconv(.c) void;
pub extern fn ra8_scb_get_vtor() callconv(.c) usize;
pub extern fn ra8_scb_trace_enabled() callconv(.c) bool;
pub extern fn ra8_scb_trace_enable() callconv(.c) void;

// ra8_hal peripheral drivers

// ---- ra8_canfd -------------------------------------------------------------
pub const Ra8CanfdFrame = extern struct {
    id: u32 = 0,
    dlc: u8 = 0,
    is_extended: u8 = 0,
    is_fd: u8 = 0,
    is_brs: u8 = 0,
    data: [soc.canfd.k_ra8_canfd_data_bytes_max]u8 = @splat(0),
};

pub extern fn ra8_canfd_init(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_set_bitrate(channel: u8, bitrate_bps: u32, data_bitrate_bps: u32) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_transmit(channel: u8, frame: ?*const Ra8CanfdFrame) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_receive(channel: u8, out_frame: ?*Ra8CanfdFrame) callconv(.c) Ra8Err;

// ---- ra8_eth ---------------------------------------------------------------
pub const Ra8EthEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const Ra8EthCfg = extern struct {
    mac_address: [6]u8 = @splat(0),
    channel: u8 = 0,
    num_tx_descriptors: u16 = 0,
    num_rx_descriptors: u16 = 0,
    buffer_size: u16 = 0,
};

pub const Ra8EthStats = extern struct {
    tx_ok: u32 = 0,
    rx_ok: u32 = 0,
    tx_err: u32 = 0,
    rx_err: u32 = 0,
};

pub extern fn ra8_eth_init() callconv(.c) Ra8Err;
pub extern fn ra8_eth_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_eth_get_status(out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_eth_clear_status(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_eth_attach_handler(fn_ptr: Ra8EthEventFn, ctx: ?*anyopaque) callconv(.c) void;
pub extern fn ra8_eth_open(cfg: ?*const Ra8EthCfg) callconv(.c) Ra8Err;
pub extern fn ra8_eth_close() callconv(.c) Ra8Err;
pub extern fn ra8_eth_get_stats(out_stats: ?*Ra8EthStats) callconv(.c) Ra8Err;

// ---- ra8_gpt ---------------------------------------------------------------
pub const Ra8GptMode = u8;
pub const k_ra8_gpt_mode_saw_pwm: Ra8GptMode = 0;

pub const Ra8GptPrescaler = u8;
pub const k_ra8_gpt_ps_div_1: Ra8GptPrescaler = 0;
pub const k_ra8_gpt_ps_div_4: Ra8GptPrescaler = 1;

pub const Ra8GptCfg = extern struct {
    mode: Ra8GptMode = 0,
    prescaler: Ra8GptPrescaler = 0,
    period: u32 = 0,
    duty_a: u32 = 0,
    duty_b: u32 = 0,
    auto_start: bool = false,
};

pub extern fn ra8_gpt_init(channel: u8, cfg: ?*const Ra8GptCfg) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_start_free_run(channel: u8, period: u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_read(channel: u8, out: ?*u32) callconv(.c) Ra8Err;

// ---- ra8_ipc ---------------------------------------------------------------
pub const Ra8IpcEvent = u32;
pub const k_ra8_ipc_event_msg_ready: Ra8IpcEvent = 0x0001_0000;

pub const Ra8IpcConfig = extern struct {
    channel: u8 = 0,
    reset_fifo: bool = false,
    clear_status: bool = false,
    event_mask: u32 = 0,
};

pub extern fn ra8_ipc_init(cfg: ?*const Ra8IpcConfig) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_channel_for_send(core: Ra8IpcCoreId, pair: u8, out_channel: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_channel_for_recv(core: Ra8IpcCoreId, pair: u8, out_channel: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_send_message_retry(channel: u8, message: u32, max_retries: u16) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_recv_message(channel: u8, out_msg: ?*u32) callconv(.c) Ra8Err;

// ---- ra8_iwdt / ra8_reset --------------------------------------------------
pub extern fn ra8_iwdt_init() callconv(.c) Ra8Err;
pub extern fn ra8_iwdt_refresh_deferred() callconv(.c) void;
pub extern fn ra8_iwdt_get_status(out_mask: ?*u16) callconv(.c) Ra8Err;

pub const Ra8ResetCause = u8;
pub const k_ra8_reset_cause_unknown: Ra8ResetCause = 0;
pub const k_ra8_reset_cause_power_on: Ra8ResetCause = 1;
pub const k_ra8_reset_cause_iwdt: Ra8ResetCause = 11;
pub const k_ra8_reset_cause_software: Ra8ResetCause = 13;

pub extern fn ra8_reset_init() callconv(.c) Ra8Err;
pub extern fn ra8_reset_test_only_reset_state() callconv(.c) void;
pub extern fn ra8_reset_get_cause(out: ?*Ra8ResetCause) callconv(.c) Ra8Err;

// ---- ra8_lpm / ra8_lpm_ulpt ------------------------------------------------
pub const Ra8LpmUlptConst = u32;
pub const k_ra8_lpm_ulpt_default_isr_prio: Ra8LpmUlptConst = 4;

pub const Ra8LpmConfig = extern struct {
    io_port_keep: bool = false,
    opa_bus_keep: bool = false,
    sscr_fast_return: bool = false,
    dcdc_softstart: Ra8LpmDcssmode = 0,
    sscr_low_power: Ra8LpmSscr1Ss2lp = 0,
};

pub extern fn ra8_lpm_init(cfg: ?*const Ra8LpmConfig) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_prcr_unlock() callconv(.c) Ra8Err;
pub extern fn ra8_lpm_prcr_relock() callconv(.c) Ra8Err;
pub extern fn ra8_lpm_arm_wupen0_bits(bits: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_clear_wupen0_bits(bits: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_arm_wupen1_bits(bits: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_clear_wupen1_bits(bits: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_arm_dpsier(idx: Ra8LpmDpsierIdx, value: u8) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_enter_sleep(mode: Ra8SleepMode) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_get_status(out: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_get_exit_cause(out: ?*u64) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_ulpt_wake_prepare(isr_cb: Ra8IsrHandler, isr_ctx: ?*anyopaque, priority: u8) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_ulpt_standby_ms(period_ms: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_ulpt_wake_disarm() callconv(.c) Ra8Err;

// ---- ra8_poeg --------------------------------------------------------------
pub const Ra8PoegStatusMask = u32;
pub const k_ra8_poeg_status_none: Ra8PoegStatusMask = 0x0000_0000;
pub const k_ra8_poeg_status_pidf: Ra8PoegStatusMask = 0x0000_0001;
pub const k_ra8_poeg_status_iocf: Ra8PoegStatusMask = 0x0000_0002;
pub const k_ra8_poeg_status_ovrf: Ra8PoegStatusMask = 0x0000_0004;
pub const k_ra8_poeg_status_ssf: Ra8PoegStatusMask = 0x0000_0008;
pub const k_ra8_poeg_status_st: Ra8PoegStatusMask = 0x0001_0000;

pub const Ra8PoegEnableMask = u32;
pub const k_ra8_poeg_en_pide: Ra8PoegEnableMask = 0x0000_0010;

pub const Ra8PoegCfg = extern struct {
    enable_pin: bool = false,
    enable_ioc: bool = false,
    enable_osc_stop: bool = false,
    invert_input: bool = false,
};

pub extern fn ra8_poeg_init(group: u8, cfg: ?*const Ra8PoegCfg) callconv(.c) Ra8Err;
pub extern fn ra8_poeg_trigger_stop(group: u8) callconv(.c) Ra8Err;
pub extern fn ra8_poeg_get_status(group: u8, out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_poeg_clear_status(group: u8, mask: u32) callconv(.c) Ra8Err;

// ---- ra8_rsip --------------------------------------------------------------
pub const Ra8RsipShaBuf = u16;
pub const k_ra8_rsip_sha256_state_words: Ra8RsipShaBuf = 8;
pub const k_ra8_rsip_sha256_block: Ra8RsipShaBuf = 64;

pub const Ra8RsipSha256Ctx = extern struct {
    state: [k_ra8_rsip_sha256_state_words]u32 = @splat(0),
    block: [k_ra8_rsip_sha256_block]u8 = @splat(0),
    total_bytes: u64 = 0,
    used: u32 = 0,
    initialized: u8 = 0,
};

pub extern fn ra8_rsip_sha256(msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_sha256_init(ctx: ?*Ra8RsipSha256Ctx) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_sha256_update(ctx: ?*Ra8RsipSha256Ctx, data: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_sha256_final(ctx: ?*Ra8RsipSha256Ctx, digest_out: ?[*]u8) callconv(.c) Ra8Err;

// ---- ra8_sci / ra8_sdramc / ra8_spi / ra8_ssie / ra8_ulpt / ra8_xspi -------
pub const Ra8SciParity = u8;
pub const k_ra8_sci_parity_none: Ra8SciParity = 0;

pub const Ra8SciStopBits = u8;
pub const k_ra8_sci_stop_1: Ra8SciStopBits = 0;

pub const Ra8SciDataBits = u8;
pub const k_ra8_sci_data_8: Ra8SciDataBits = 8;

pub const Ra8SciCfg = extern struct {
    baud: u32 = 0,
    data_bits: Ra8SciDataBits = 0,
    parity: Ra8SciParity = 0,
    stop_bits: Ra8SciStopBits = 0,
    pclk_hz: u32 = 0,
};

pub extern fn ra8_sci_init(channel: u8, cfg: ?*const Ra8SciCfg) callconv(.c) Ra8Err;
pub extern fn ra8_sci_write_polling(channel: u8, data: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sci_flush(channel: u8) callconv(.c) Ra8Err;

pub extern fn ra8_sdramc_init() callconv(.c) Ra8Err;
pub extern fn ra8_sdramc_get_status(out_enabled: ?*u8) callconv(.c) Ra8Err;

pub const Ra8SpiMode = u8;
pub const k_ra8_spi_mode_0: Ra8SpiMode = 0;

pub const Ra8SpiCfg = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: Ra8SpiMode = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

pub extern fn ra8_spi_init(channel: u8, cfg: ?*const Ra8SpiCfg) callconv(.c) Ra8Err;

pub const Ra8SsieRole = u8;
pub const k_ra8_ssie_role_peripheral: Ra8SsieRole = 0;
pub const k_ra8_ssie_role_controller: Ra8SsieRole = 1;

pub const Ra8SsieFormat = u8;
pub const k_ra8_ssie_format_i2s: Ra8SsieFormat = 0;

pub const Ra8SsieDataWord = u8;
pub const k_ra8_ssie_dwl_16: Ra8SsieDataWord = 1;

pub const Ra8SsieSystemWord = u8;
pub const k_ra8_ssie_swl_32: Ra8SsieSystemWord = 3;

pub const Ra8SsieBclkDiv = u8;
pub const k_ra8_ssie_bclk_div_32: Ra8SsieBclkDiv = 0x5;

pub const Ra8SsieDir = u8;
pub const k_ra8_ssie_dir_rx: Ra8SsieDir = 1;
pub const k_ra8_ssie_dir_tx: Ra8SsieDir = 2;
pub const k_ra8_ssie_dir_tx_rx: Ra8SsieDir = 3;

pub const Ra8SsieCfg = extern struct {
    role: Ra8SsieRole = 0,
    format: Ra8SsieFormat = 0,
    data_word: Ra8SsieDataWord = 0,
    system_word: Ra8SsieSystemWord = 0,
    bclk_div: Ra8SsieBclkDiv = 0,
    use_gpt_clk: bool = false,
    long_frame: bool = false,
    bckp_rising: bool = false,
    lrckp_low: bool = false,
    spdp_high: bool = false,
    byte_swap: bool = false,
    lr_continue: bool = false,
    bck_idle_stop: bool = false,
    enable_aucke: bool = false,
    tx_threshold: u8 = 0,
    rx_threshold: u8 = 0,
};

pub extern fn ra8_ssie_init(channel: u8, cfg: ?*const Ra8SsieCfg) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_start(channel: u8, dir: Ra8SsieDir) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_write_sample(channel: u8, sample: u32) callconv(.c) Ra8Err;

pub extern fn ra8_ulpt_init() callconv(.c) Ra8Err;
pub extern fn ra8_ulpt_start(channel: u8, period: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ulpt_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ulpt_get_status(channel: u8, out_mask: ?*u8) callconv(.c) Ra8Err;

/// `libs/hal/ra8_hal/src/xspi_init_abi.zig` exports `mode: u32`; `ra8_xspi_lio_mode_t` (`u16`) widens implicitly.
pub extern fn ra8_xspi_init(instance: u8, mode: u32) callconv(.c) Ra8Err;

// ---- ra8_usb / ra8_usb_cdc / ra8_usb_hmsc / ra8_usb_pal --------------------
pub const Ra8UsbSpeed = u8;
pub const k_ra8_usb_speed_fs: Ra8UsbSpeed = 0;
pub const k_ra8_usb_speed_hs: Ra8UsbSpeed = 1;

pub const Ra8UsbSetup = extern struct {
    bm_request_type: u8 = 0,
    b_request: u8 = 0,
    w_value: u16 = 0,
    w_index: u16 = 0,
    w_length: u16 = 0,
};

pub const Ra8UsbCdcRequest = u8;
pub const k_ra8_cdc_req_set_line_coding: Ra8UsbCdcRequest = 0x20;
pub const k_ra8_cdc_req_get_line_coding: Ra8UsbCdcRequest = 0x21;
pub const k_ra8_cdc_req_set_control_line_state: Ra8UsbCdcRequest = 0x22;

pub const Ra8UsbCdcLineState = u16;
pub const k_ra8_cdc_line_state_dtr: Ra8UsbCdcLineState = 0x0001;
pub const k_ra8_cdc_line_state_rts: Ra8UsbCdcLineState = 0x0002;

pub const Ra8UsbCdcLineCoding = extern struct {
    dte_rate: u32 = 0,
    char_format: u8 = 0,
    parity_type: u8 = 0,
    data_bits: u8 = 0,
};

pub extern fn ra8_usb_cdc_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_cdc_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_usb_cdc_attach(attached: bool) callconv(.c) Ra8Err;
pub extern fn ra8_usb_cdc_send(data: ?[*]const u8, len: u16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_cdc_recv(out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_cdc_handle_setup(setup: ?*const Ra8UsbSetup) callconv(.c) Ra8Err;
pub extern fn ra8_usb_cdc_get_line_coding(out: ?*Ra8UsbCdcLineCoding) callconv(.c) Ra8Err;
pub extern fn ra8_usb_cdc_get_line_state(out_dtr: ?*bool, out_rts: ?*bool) callconv(.c) Ra8Err;

pub const Ra8UsbHmscDevice = extern struct {
    device_address: u8 = 0,
    bulk_in_ep: u8 = 0,
    bulk_out_ep: u8 = 0,
    max_lun: u8 = 0,
    interface_number: u8 = 0,
    bulk_in_max_packet: u16 = 0,
    bulk_out_max_packet: u16 = 0,
    vendor_id: u16 = 0,
    product_id: u16 = 0,
};

pub const Ra8UsbHmscInquiryResponse = extern struct {
    peripheral_qualifier: u8 = 0,
    peripheral_device_type: u8 = 0,
    removable: u8 = 0,
    version: u8 = 0,
    vendor_id: [8]u8 = @splat(0),
    product_id: [16]u8 = @splat(0),
    product_revision: [4]u8 = @splat(0),
};

pub const Ra8UsbHmscAttachFn = ?*const fn (?*anyopaque, ?*const Ra8UsbHmscDevice) callconv(.c) void;

pub extern fn ra8_usb_hmsc_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_close() callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_attach_callback(on_attach: Ra8UsbHmscAttachFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_inquiry(target_lun: u8, response: ?*Ra8UsbHmscInquiryResponse) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_read_capacity(target_lun: u8, block_count: ?*u32, block_size: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_read10(target_lun: u8, lba: u32, block_count: u16, out_buf: ?[*]u8) callconv(.c) Ra8Err;

pub const Ra8UsbPalEpDir = u8;
pub const k_ra8_usb_pal_ep_dir_out: Ra8UsbPalEpDir = 0;
pub const k_ra8_usb_pal_ep_dir_in: Ra8UsbPalEpDir = 1;

pub const Ra8UsbPalEpType = u8;
pub const k_ra8_usb_pal_ep_type_control: Ra8UsbPalEpType = 0;
pub const k_ra8_usb_pal_ep_type_iso: Ra8UsbPalEpType = 1;
pub const k_ra8_usb_pal_ep_type_bulk: Ra8UsbPalEpType = 2;
pub const k_ra8_usb_pal_ep_type_intr: Ra8UsbPalEpType = 3;

pub const Ra8UsbPalState = u8;
pub const k_ra8_usb_pal_state_detached: Ra8UsbPalState = 0;
pub const k_ra8_usb_pal_state_attached: Ra8UsbPalState = 1;
pub const k_ra8_usb_pal_state_default: Ra8UsbPalState = 2;
pub const k_ra8_usb_pal_state_addressed: Ra8UsbPalState = 3;
pub const k_ra8_usb_pal_state_configd: Ra8UsbPalState = 4;
pub const k_ra8_usb_pal_state_suspended: Ra8UsbPalState = 5;

pub const Ra8UsbPalEventFn = ?*const fn (?*anyopaque, Ra8UsbSpeed, u16) callconv(.c) void;

pub extern fn ra8_usb_pal_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_attach(attached: bool) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_get_state(out_state: ?*Ra8UsbPalState) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_ep_open(
    ep_addr: u8,
    dir: Ra8UsbPalEpDir,
    ep_type: Ra8UsbPalEpType,
    max_packet: u16,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_ep_send(ep_addr: u8, data: ?[*]const u8, len: u16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_set_event_handler(fn_ptr: Ra8UsbPalEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
