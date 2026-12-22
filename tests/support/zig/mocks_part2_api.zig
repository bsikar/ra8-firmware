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
pub const ra8_err_t = common.ra8_err_t;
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
pub const ra8_fake_mmio_limits_t = common.ra8_fake_mmio_limits_t;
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
pub const ra8_elc_event_t = common.ra8_elc_event_t;
pub const ra8_fake_irq_fire = common.ra8_fake_irq_fire;
pub const ra8_fake_world_limits_t = common.ra8_fake_world_limits_t;
pub const k_ra8_fake_world_max_regions = common.k_ra8_fake_world_max_regions;
pub const ra8_fake_world_attr_t = common.ra8_fake_world_attr_t;
pub const k_ra8_fake_world_attr_secure = common.k_ra8_fake_world_attr_secure;
pub const k_ra8_fake_world_attr_ns = common.k_ra8_fake_world_attr_ns;
pub const ra8_fake_world_reset = common.ra8_fake_world_reset;
pub const ra8_fake_world_mark_ns = common.ra8_fake_world_mark_ns;
pub const ra8_fake_world_mark_s = common.ra8_fake_world_mark_s;
pub const ra8_fake_world_check_ns_range = common.ra8_fake_world_check_ns_range;
pub const ra8_fake_dma_memcpy = common.ra8_fake_dma_memcpy;
pub const ra8_fake_dma_complete = common.ra8_fake_dma_complete;
pub const ra8_fake_xspi_flash_vals_t = common.ra8_fake_xspi_flash_vals_t;
pub const k_ra8_fake_xspi_flash_bytes = common.k_ra8_fake_xspi_flash_bytes;
pub const k_ra8_fake_xspi_flash_jedec_id = common.k_ra8_fake_xspi_flash_jedec_id;
pub const k_ra8_fake_xspi_flash_status_idle = common.k_ra8_fake_xspi_flash_status_idle;
pub const k_ra8_fake_xspi_flash_busy_forever = common.k_ra8_fake_xspi_flash_busy_forever;
pub const ra8_fake_xspi_flash_install = common.ra8_fake_xspi_flash_install;
pub const ra8_fake_xspi_flash_set_busy_polls = common.ra8_fake_xspi_flash_set_busy_polls;

// ---- ra8_hw_err / ra8_time / ra8_mstp / ra8_isr / ra8_dma ------------------
pub const ra8_hw_err_budget_t = common.ra8_hw_err_budget_t;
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

pub const ra8_mstp_t = common.ra8_mstp_t;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;

pub const ra8_isr_slot_count_t = common.ra8_isr_slot_count_t;
pub const k_ra8_isr_slot_count = common.k_ra8_isr_slot_count;
pub const ra8_isr_prio_t = common.ra8_isr_prio_t;
pub const k_ra8_isr_prio_max = common.k_ra8_isr_prio_max;
pub const k_ra8_isr_prio_default = common.k_ra8_isr_prio_default;
pub const ra8_isr_invalid_slot_t = common.ra8_isr_invalid_slot_t;
pub const k_ra8_isr_slot_none = common.k_ra8_isr_slot_none;
pub const ra8_isr_handler_t = common.ra8_isr_handler_t;
pub const ra8_isr_init = common.ra8_isr_init;
pub const ra8_isr_register = common.ra8_isr_register;
pub const ra8_isr_unregister = common.ra8_isr_unregister;
pub const ra8_isr_dispatch = common.ra8_isr_dispatch;
pub const ra8_isr_set_priority = common.ra8_isr_set_priority;
pub const ra8_isr_lookup_slot = common.ra8_isr_lookup_slot;
pub const ra8_isr_set_dtc = common.ra8_isr_set_dtc;
pub const ra8_isr_globals_enable = common.ra8_isr_globals_enable;
pub const ra8_isr_globals_disable = common.ra8_isr_globals_disable;

pub const ra8_dma_channel_count_t = common.ra8_dma_channel_count_t;
pub const k_ra8_dma_channel_count = common.k_ra8_dma_channel_count;
pub const ra8_dma_invalid_channel_t = common.ra8_dma_invalid_channel_t;
pub const k_ra8_dma_channel_none = common.k_ra8_dma_channel_none;
pub const ra8_dmac_width_t = common.ra8_dmac_width_t;
pub const k_ra8_dmac_width_byte = common.k_ra8_dmac_width_byte;
pub const k_ra8_dmac_width_half = common.k_ra8_dmac_width_half;
pub const k_ra8_dmac_width_word = common.k_ra8_dmac_width_word;
pub const ra8_dma_complete_fn_t = common.ra8_dma_complete_fn_t;
pub const ra8_dma_request_t = common.ra8_dma_request_t;
pub const ra8_dma_init = common.ra8_dma_init;
pub const ra8_dma_deinit = common.ra8_dma_deinit;
pub const ra8_dma_request = common.ra8_dma_request;
pub const ra8_dma_release = common.ra8_dma_release;
pub const ra8_dma_channel_is_busy = common.ra8_dma_channel_is_busy;
pub const ra8_dma_fake_peek_request = common.ra8_dma_fake_peek_request;
pub const ra8_dma_dispatch_complete = common.ra8_dma_dispatch_complete;

// ---- ra8_port_constants / ra8_log / memmap / target_model ------------------
pub const ra8_port_t = common.ra8_port_t;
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

pub const ra8_pin_t = common.ra8_pin_t;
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

pub const ra8_port_pin_t = common.ra8_port_pin_t;
pub const k_ra8_pin_none = common.k_ra8_pin_none;
pub const k_ra8_pin_led1 = common.k_ra8_pin_led1;
pub const k_ra8_pin_led2 = common.k_ra8_pin_led2;
pub const k_ra8_pin_led3 = common.k_ra8_pin_led3;
pub const k_ra8_pin_lcd_reset_l = common.k_ra8_pin_lcd_reset_l;
pub const k_ra8_pin_lcd_blen = common.k_ra8_pin_lcd_blen;
pub const RA8_PIN = common.RA8_PIN;
pub const RA8_PIN_PORT = common.RA8_PIN_PORT;
pub const RA8_PIN_PIN = common.RA8_PIN_PIN;
pub const ra8_pin_dir_t = common.ra8_pin_dir_t;
pub const k_ra8_dir_input = common.k_ra8_dir_input;
pub const k_ra8_dir_output = common.k_ra8_dir_output;
pub const ra8_level_t = common.ra8_level_t;
pub const k_ra8_level_low = common.k_ra8_level_low;
pub const k_ra8_level_high = common.k_ra8_level_high;
pub const ra8_pin_pull_t = common.ra8_pin_pull_t;
pub const k_ra8_pull_none = common.k_ra8_pull_none;
pub const k_ra8_pull_up = common.k_ra8_pull_up;
pub const k_ra8_pull_down = common.k_ra8_pull_down;
pub const ra8_pin_drive_t = common.ra8_pin_drive_t;
pub const k_ra8_drive_low = common.k_ra8_drive_low;
pub const k_ra8_drive_medium = common.k_ra8_drive_medium;
pub const k_ra8_drive_high = common.k_ra8_drive_high;
pub const k_ra8_drive_highest = common.k_ra8_drive_highest;

pub const RA8_LOG_LEVEL_NONE = common.RA8_LOG_LEVEL_NONE;
pub const RA8_LOG_LEVEL_ERROR = common.RA8_LOG_LEVEL_ERROR;
pub const RA8_LOG_LEVEL_WARN = common.RA8_LOG_LEVEL_WARN;
pub const RA8_LOG_LEVEL_INFO = common.RA8_LOG_LEVEL_INFO;
pub const RA8_LOG_LEVEL_DEBUG = common.RA8_LOG_LEVEL_DEBUG;
pub const ra8_log_level_t = common.ra8_log_level_t;
pub const k_ra8_log_level_none = common.k_ra8_log_level_none;
pub const k_ra8_log_level_error = common.k_ra8_log_level_error;
pub const k_ra8_log_level_warn = common.k_ra8_log_level_warn;
pub const k_ra8_log_level_info = common.k_ra8_log_level_info;
pub const k_ra8_log_level_debug = common.k_ra8_log_level_debug;
pub const ra8_log_byte_sink_fn_t = common.ra8_log_byte_sink_fn_t;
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

pub const ra8_board_memmap_base_t = common.ra8_board_memmap_base_t;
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

pub const ra8_board_memmap_size_t = common.ra8_board_memmap_size_t;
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

pub const ra8_target_model_bus_t = common.ra8_target_model_bus_t;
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
pub const ra8_plodiv_t = soc.cgc.ra8_plodiv_t;
pub const k_ra8_plodiv_div4 = soc.cgc.k_ra8_plodiv_div4;

// ---- soc.ipc ---------------------------------------------------------------
pub const ra8_ipc_core_id_t = soc.ipc.ra8_ipc_core_id_t;
pub const k_ra8_ipc_core_cpu0 = soc.ipc.k_ra8_ipc_core_cpu0;

// ---- soc.lpm ---------------------------------------------------------------
pub const ra8_lpm_dcssmode_t = soc.lpm.ra8_lpm_dcssmode_t;
pub const ra8_lpm_sscr1_ss2lp_t = soc.lpm.ra8_lpm_sscr1_ss2lp_t;
pub const ra8_lpm_dpsier_idx_t = soc.lpm.ra8_lpm_dpsier_idx_t;
pub const ra8_sleep_mode_t = soc.lpm.ra8_sleep_mode_t;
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
pub const r_mpu_regs_t = soc.mpu.r_mpu_regs_t;
pub const ra8_mpu_regs = soc.mpu.ra8_mpu_regs;
pub const k_ra8_mpu_ctrl_enable = soc.mpu.k_ra8_mpu_ctrl_enable;
pub const k_ra8_mpu_ctrl_privdefena = soc.mpu.k_ra8_mpu_ctrl_privdefena;

// ---- soc.ospi / soc.rtc / soc.sci / soc.spi / soc.ssie / soc.usb -----------
pub const ra8_xspi_lio_mode_t = soc.ospi.ra8_xspi_lio_mode_t;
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

pub const fw_ui_rect_t = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};

pub const fw_box_t = extern struct {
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
    rect: fw_ui_rect_t = .{},
};

pub const fw_gfx_format_t = u8;
pub const k_ra8_gfx_format_rgb565: fw_gfx_format_t = 2;
pub const k_ra8_gfx_format_rgb888: fw_gfx_format_t = 3;
pub const k_ra8_gfx_format_argb8888: fw_gfx_format_t = 4;

pub const fw_gfx_font_t = extern struct {
    glyph_data: [*c]const u8 = null,
    glyph_width: u8 = 0,
    glyph_height: u8 = 0,
    bytes_per_glyph: u8 = 0,
    first_codepoint: u8 = 0,
    last_codepoint: u8 = 0,
};

pub extern const fw_gfx_font_8x16: fw_gfx_font_t;

pub extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: fw_gfx_format_t) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_clear(color: u32) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_pixel(x: i32, y: i32, color: u32) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_text_out(
    x: i32,
    y: i32,
    str: [*c]const u8,
    font: [*c]const fw_gfx_font_t,
    fg_color: u32,
    bg_color: u32,
) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_text_size(
    str: [*c]const u8,
    font: [*c]const fw_gfx_font_t,
    out_w: [*c]u32,
    out_h: [*c]u32,
) callconv(.c) ra8_err_t;

pub const fw_widget_ev_kind_t = u8;
pub const k_ra8_widget_ev_touch: fw_widget_ev_kind_t = 0;
pub const k_ra8_widget_ev_button: fw_widget_ev_kind_t = 1;

pub const fw_widget_event_t = extern struct {
    kind: fw_widget_ev_kind_t = 0,
    reserved: u8 = 0,
    button_id: u16 = 0,
    x: i32 = 0,
    y: i32 = 0,
};

pub const fw_widget_refresh_t = u8;
pub const k_ra8_widget_refresh_none: fw_widget_refresh_t = 0;
pub const k_ra8_widget_refresh_fast: fw_widget_refresh_t = 1;
pub const k_ra8_widget_refresh_quality: fw_widget_refresh_t = 2;

pub const fw_widget_axis_t = u8;
pub const k_ra8_widget_axis_col: fw_widget_axis_t = 0;
pub const k_ra8_widget_axis_row: fw_widget_axis_t = 1;

pub const fw_widget_text_face_t = u8;
pub const fw_widget_text_weight_t = u8;
pub const fw_widget_text_size_t = u8;
pub const fw_widget_pixel_format_t = u8;

pub const fw_widget_align_t = u8;
pub const k_ra8_widget_align_left: fw_widget_align_t = 0;
pub const k_ra8_widget_align_center: fw_widget_align_t = 1;
pub const k_ra8_widget_align_right: fw_widget_align_t = 2;

pub const fw_widget_label_wrap_t = u8;

pub const fw_widget_vtable_t = extern struct {
    measure: ?*const fn ([*c]fw_widget_t, i32, i32, [*c]i32, [*c]i32) callconv(.c) void = null,
    render: ?*const fn ([*c]fw_widget_t) callconv(.c) void = null,
    on_input: ?*const fn ([*c]fw_widget_t, [*c]const fw_widget_event_t) callconv(.c) bool = null,
};

pub const fw_widget_t = extern struct {
    vt: [*c]const fw_widget_vtable_t = null,
    ctx: ?*anyopaque = null,
    rect: fw_ui_rect_t = .{},
    fixed: i16 = 0,
    flex: u16 = 0,
    action_id: u16 = 0,
    refresh: u8 = 0,
    visible: bool = false,
    dirty: bool = false,
};

pub const fw_widget_canvas_caps_t = extern struct {
    pixel_format: fw_widget_pixel_format_t = 0,
    color: u8 = 0,
    alpha: u8 = 0,
    gray4: u8 = 0,
    dither: u8 = 0,
    line: u8 = 0,
    blit: u8 = 0,
    clip: u8 = 0,
};

pub const fw_widget_paint_t = extern struct {
    user: ?*anyopaque = null,
    fill_rect: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32) callconv(.c) void = null,
    draw_text: ?*const fn (?*anyopaque, i32, i32, [*c]const u8, u32, u32) callconv(.c) void = null,
    text_size: ?*const fn (?*anyopaque, [*c]const u8, [*c]i32, [*c]i32) callconv(.c) void = null,
    draw_text_face: ?*const fn (?*anyopaque, i32, i32, [*c]const u8, fw_widget_text_face_t, u32, u32) callconv(.c) void = null,
    text_size_face: ?*const fn (?*anyopaque, [*c]const u8, fw_widget_text_face_t, [*c]i32, [*c]i32) callconv(.c) void = null,
    draw_text_style: ?*const fn (?*anyopaque, i32, i32, [*c]const u8, fw_widget_text_face_t, fw_widget_text_weight_t, fw_widget_text_size_t, u32, u32) callconv(.c) void = null,
    text_size_style: ?*const fn (?*anyopaque, [*c]const u8, fw_widget_text_face_t, fw_widget_text_weight_t, fw_widget_text_size_t, [*c]i32, [*c]i32) callconv(.c) void = null,
    draw_line: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32) callconv(.c) void = null,
    blit: ?*const fn (?*anyopaque, i32, i32, i32, i32, [*c]const u8, i32, fw_widget_pixel_format_t) callconv(.c) void = null,
    push_clip: ?*const fn (?*anyopaque, i32, i32, i32, i32) callconv(.c) void = null,
    pop_clip: ?*const fn (?*anyopaque) callconv(.c) void = null,
    fill_rect_alpha: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32, u8) callconv(.c) void = null,
    caps: [*c]const fw_widget_canvas_caps_t = null,
};

pub const fw_widget_panel_t = extern struct {
    children: [*c]fw_widget_t = null,
    box_scratch: [*c]fw_box_t = null,
    count: u16 = 0,
    box_cap: u16 = 0,
    gap: i16 = 0,
    pad: i16 = 0,
    axis: fw_widget_axis_t = 0,
    reserved: u8 = 0,
    paint: [*c]const fw_widget_paint_t = null,
    bg: u32 = 0,
};

pub const fw_widget_label_t = extern struct {
    paint: [*c]const fw_widget_paint_t = null,
    text: [*c]const u8 = null,
    fg: u32 = 0,
    bg: u32 = 0,
    pad: i16 = 0,
    @"align": fw_widget_align_t = 0,
    face: fw_widget_text_face_t = 0,
    weight: fw_widget_text_weight_t = 0,
    size: fw_widget_text_size_t = 0,
    wrap: fw_widget_label_wrap_t = 0,
};

pub extern fn fw_widget_invalidate(w: [*c]fw_widget_t, refresh: fw_widget_refresh_t) callconv(.c) ra8_err_t;
pub extern fn fw_widget_label_init(w: [*c]fw_widget_t, label: [*c]fw_widget_label_t) callconv(.c) ra8_err_t;
pub extern fn fw_widget_panel_init(w: [*c]fw_widget_t, panel: [*c]fw_widget_panel_t) callconv(.c) ra8_err_t;
pub extern fn fw_widget_panel_compose(
    panel_w: [*c]fw_widget_t,
    frame: [*c]const fw_ui_rect_t,
    out_damage: [*c]fw_ui_rect_t,
    out_hint: [*c]fw_widget_refresh_t,
    out_dirty: [*c]u16,
) callconv(.c) ra8_err_t;

pub const fw_app_vtable_t = extern struct {
    init: ?*const fn ([*c]fw_app_t) callconv(.c) ra8_err_t = null,
    on_enter: ?*const fn ([*c]fw_app_t) callconv(.c) void = null,
    tick: ?*const fn ([*c]fw_app_t) callconv(.c) void = null,
    render: ?*const fn ([*c]const fw_app_t) callconv(.c) void = null,
    on_input: ?*const fn ([*c]fw_app_t, [*c]const fw_widget_event_t) callconv(.c) bool = null,
    on_leave: ?*const fn ([*c]fw_app_t) callconv(.c) void = null,
    deinit: ?*const fn ([*c]fw_app_t) callconv(.c) void = null,
};

pub const fw_app_t = extern struct {
    vt: [*c]const fw_app_vtable_t = null,
    ctx: ?*anyopaque = null,
    id: u16 = 0,
    name: [*c]const u8 = null,
    removable: bool = false,
    initialized: bool = false,
};

pub const fw_app_registry_t = extern struct {
    apps: [*c][*c]fw_app_t = null,
    cap: u16 = 0,
    count: u16 = 0,
    active: i16 = 0,
};

pub extern fn fw_app_registry_init(reg: [*c]fw_app_registry_t, storage: [*c][*c]fw_app_t, cap: u16) callconv(.c) ra8_err_t;
pub extern fn fw_app_register(reg: [*c]fw_app_registry_t, app: [*c]fw_app_t) callconv(.c) ra8_err_t;
pub extern fn fw_app_count(reg: [*c]const fw_app_registry_t, out_count: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn fw_app_at(reg: [*c]const fw_app_registry_t, idx: u16, out_app: [*c][*c]fw_app_t) callconv(.c) ra8_err_t;
pub extern fn fw_app_uninstall(reg: [*c]fw_app_registry_t, id: u16) callconv(.c) ra8_err_t;

// fw_mem (arena, slab, keycache, tile_cache, vmem, vmem_stream, vsource)

pub const fw_arena_t = extern struct {
    base: [*c]u8 = null,
    size: u32 = 0,
    used: u32 = 0,
    high_water: u32 = 0,
};

pub extern fn fw_arena_init(arena: [*c]fw_arena_t, base: ?*anyopaque, size: u32) callconv(.c) ra8_err_t;
pub extern fn fw_arena_carve(arena: [*c]fw_arena_t, bytes: u32, alignment: u32, out_ptr: [*c]?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn fw_arena_remaining(arena: [*c]const fw_arena_t, out_remaining: [*c]u32) callconv(.c) ra8_err_t;

pub const ra8_slab_t = extern struct {
    base: [*c]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    free_head: u32 = 0,
    free_count: u32 = 0,
};

pub extern fn ra8_slab_init(slab: [*c]ra8_slab_t, buffer: ?*anyopaque, buffer_bytes: u32, cell_bytes: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_slab_alloc(slab: [*c]ra8_slab_t, out_cell: [*c]?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_slab_free(slab: [*c]ra8_slab_t, cell: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_slab_stats(slab: [*c]const ra8_slab_t, out_free: [*c]u32, out_total: [*c]u32) callconv(.c) ra8_err_t;

pub const fw_keycache_evict_t = u8;
pub const fw_keycache_hash_fn = ?*const fn (?*const anyopaque, u32, ?*anyopaque) callconv(.c) u32;
pub const fw_keycache_render_fn = ?*const fn (?*anyopaque, ?*const anyopaque, [*c]u8, u32, ?*anyopaque) callconv(.c) ra8_err_t;

pub const fw_keycache_cell_t = extern struct {
    prev: i32 = 0,
    next: i32 = 0,
    hash_next: i32 = 0,
    pin_count: u16 = 0,
    seg: u8 = 0,
    valid: u8 = 0,
};

pub const fw_keycache_cfg_t = extern struct {
    cell_mem: [*c]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    key_mem: [*c]u8 = null,
    key_bytes: u32 = 0,
    user_mem: [*c]u8 = null,
    user_bytes: u32 = 0,
    meta: [*c]fw_keycache_cell_t = null,
    buckets: [*c]i32 = null,
    bucket_count: u32 = 0,
    render: fw_keycache_render_fn = null,
    render_ctx: ?*anyopaque = null,
    evict: fw_keycache_evict_t = 0,
    protected_pct: u8 = 0,
    hash: fw_keycache_hash_fn = null,
    hash_ctx: ?*anyopaque = null,
};

pub const fw_keycache_t = extern struct {
    cfg: fw_keycache_cfg_t = .{},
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

pub const ra8_tile_key_t = extern struct {
    image_id: u32 = 0,
    tile_x: u16 = 0,
    tile_y: u16 = 0,
    zoom: u16 = 0,
    reserved: u16 = 0,
};

pub const ra8_tile_dims_t = extern struct {
    w: u16 = 0,
    h: u16 = 0,
};

pub const ra8_tile_t = extern struct {
    pixels: [*c]const u8 = null,
    width: u16 = 0,
    height: u16 = 0,
};

pub const ra8_tile_decode_fn = ?*const fn (?*anyopaque, [*c]const ra8_tile_key_t, [*c]u8, u32, [*c]u16, [*c]u16) callconv(.c) ra8_err_t;

pub const fw_tile_cache_cfg_t = extern struct {
    cell_mem: [*c]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    meta: [*c]fw_keycache_cell_t = null,
    keys: [*c]ra8_tile_key_t = null,
    dims: [*c]ra8_tile_dims_t = null,
    buckets: [*c]i32 = null,
    bucket_count: u32 = 0,
    decode: ra8_tile_decode_fn = null,
    decode_ctx: ?*anyopaque = null,
};

pub const fw_tile_cache_t = extern struct {
    kc: fw_keycache_t = .{},
    decode: ra8_tile_decode_fn = null,
    decode_ctx: ?*anyopaque = null,
};

pub extern fn fw_tile_cache_init(tc: [*c]fw_tile_cache_t, cfg: [*c]const fw_tile_cache_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_tile_cache_get(tc: [*c]fw_tile_cache_t, key: [*c]const ra8_tile_key_t, out_tile: [*c]ra8_tile_t) callconv(.c) ra8_err_t;
pub extern fn fw_tile_cache_put(tc: [*c]fw_tile_cache_t, pixels: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_tile_cache_stats(tc: [*c]const fw_tile_cache_t, out_hits: [*c]u32, out_misses: [*c]u32, out_evictions: [*c]u32) callconv(.c) ra8_err_t;

pub const fw_vmem_loader_fn = ?*const fn (?*anyopaque, u32, u64, [*c]u8, u32) callconv(.c) ra8_err_t;
pub const fw_vmem_frame_t = fw_keycache_cell_t;

pub const fw_vmem_key_t = extern struct {
    object_id: u32 = 0,
    offset: u64 = 0,
};

pub const fw_vmem_cfg_t = extern struct {
    frame_mem: [*c]u8 = null,
    frame_bytes: u32 = 0,
    frame_count: u32 = 0,
    meta: [*c]fw_vmem_frame_t = null,
    keys: [*c]fw_vmem_key_t = null,
    buckets: [*c]i32 = null,
    bucket_count: u32 = 0,
    loader: fw_vmem_loader_fn = null,
    loader_ctx: ?*anyopaque = null,
    protected_pct: u8 = 0,
};

pub const fw_vmem_t = extern struct {
    cfg: fw_vmem_cfg_t = .{},
    kc: fw_keycache_t = .{},
    protected_cap: u32 = 0,
};

pub extern fn fw_vmem_init(vm: [*c]fw_vmem_t, cfg: [*c]const fw_vmem_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_vmem_stats(vm: [*c]const fw_vmem_t, out_hits: [*c]u32, out_misses: [*c]u32, out_evictions: [*c]u32) callconv(.c) ra8_err_t;

pub const fw_vmem_stream_t = extern struct {
    vm: [*c]fw_vmem_t = null,
    object_id: u32 = 0,
    frame_bytes: u32 = 0,
    size: u64 = 0,
};

pub extern fn fw_vmem_stream_init(st: [*c]fw_vmem_stream_t, vm: [*c]fw_vmem_t, object_id: u32, size: u64) callconv(.c) ra8_err_t;
pub extern fn fw_vmem_stream_read_checked(st: [*c]fw_vmem_stream_t, offset: u64, buf: ?*anyopaque, len: u32, out_read: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn fw_vmem_stream_read(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: u32, out_read: [*c]u32) callconv(.c) ra8_err_t;

pub const ra8_vsource_read_fn = ?*const fn (?*anyopaque, u64, [*c]u8, u32) callconv(.c) ra8_err_t;

pub const ra8_vsource_obj_t = extern struct {
    read: ra8_vsource_read_fn = null,
    ctx: ?*anyopaque = null,
    xip: [*c]const u8 = null,
    base: u64 = 0,
    size: u64 = 0,
};

pub const ra8_vsource_t = extern struct {
    objs: [*c]ra8_vsource_obj_t = null,
    cap: u32 = 0,
    count: u32 = 0,
};

pub extern fn ra8_vsource_init(vs: [*c]ra8_vsource_t, objs: [*c]ra8_vsource_obj_t, cap: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_vsource_add_paged(
    vs: [*c]ra8_vsource_t,
    read: ra8_vsource_read_fn,
    ctx: ?*anyopaque,
    base: u64,
    size: u64,
    out_id: [*c]u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_vsource_loader(ctx: ?*anyopaque, object_id: u32, offset: u64, frame: [*c]u8, frame_bytes: u32) callconv(.c) ra8_err_t;

// fw_modem_at / fw_ota / fw_power_profile / fw_crypto / fw_touch_cal / fw_wifi

pub const fw_modem_at_io_t = extern struct {
    tx_byte: ?*const fn (?*anyopaque, u8) callconv(.c) ra8_err_t = null,
    rx_byte: ?*const fn (?*anyopaque, [*c]u8) callconv(.c) ra8_err_t = null,
    now_ms: ?*const fn (?*anyopaque) callconv(.c) u32 = null,
    ctx: ?*anyopaque = null,
};

pub const fw_modem_at_cfg_t = extern struct {
    io: fw_modem_at_io_t = .{},
    line_buf: [*c]u8 = null,
    line_buf_len: u16 = 0,
    default_timeout_ms: u16 = 0,
};

pub const fw_modem_at_urc_fn_t = ?*const fn ([*c]const u8, ?*anyopaque) callconv(.c) void;

pub extern fn fw_modem_at_init(cfg: [*c]const fw_modem_at_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_modem_at_send_cmd(cmd: [*c]const u8, expected_response: [*c]const u8, timeout_ms: u16) callconv(.c) ra8_err_t;
pub extern fn fw_modem_at_send_cmd_capture(cmd: [*c]const u8, out_buf: [*c]u8, buf_len: usize, timeout_ms: u16) callconv(.c) ra8_err_t;
pub extern fn fw_modem_at_register_unsolicited_handler(prefix: [*c]const u8, fn_ptr: fw_modem_at_urc_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn fw_modem_at_poll() callconv(.c) ra8_err_t;

pub const fw_ota_constants_t = u32;
pub const k_ra8_ota_sha256_bytes: fw_ota_constants_t = 32;
pub const k_ra8_ota_signature_max_bytes: fw_ota_constants_t = 96;
pub const k_ra8_ota_url_max_bytes: fw_ota_constants_t = 256;
pub const k_ra8_ota_version_str_bytes: fw_ota_constants_t = 32;

pub const fw_ota_state_t = u8;
pub const k_ra8_ota_state_idle: fw_ota_state_t = 0;
pub const k_ra8_ota_state_checking: fw_ota_state_t = 1;
pub const k_ra8_ota_state_downloading: fw_ota_state_t = 2;
pub const k_ra8_ota_state_verifying: fw_ota_state_t = 3;
pub const k_ra8_ota_state_committing: fw_ota_state_t = 4;
pub const k_ra8_ota_state_done: fw_ota_state_t = 5;
pub const k_ra8_ota_state_error: fw_ota_state_t = 6;
pub const k_ra8_ota_state_count: fw_ota_state_t = 7;

pub const fw_ota_manifest_t = extern struct {
    version: [k_ra8_ota_version_str_bytes]u8 = @splat(0),
    image_url: [k_ra8_ota_url_max_bytes]u8 = @splat(0),
    image_size_bytes: u32 = 0,
    image_sha256: [k_ra8_ota_sha256_bytes]u8 = @splat(0),
    signature: [k_ra8_ota_signature_max_bytes]u8 = @splat(0),
    signature_len: u16 = 0,
};

pub const fw_ota_progress_t = extern struct {
    state: fw_ota_state_t = 0,
    bytes_done: u32 = 0,
    bytes_total: u32 = 0,
    last_err: ra8_err_t = 0,
};

pub const fw_ota_progress_cb_t = ?*const fn ([*c]const fw_ota_progress_t) callconv(.c) void;

pub const fw_ota_net_iface_t = extern struct {
    open: ?*const fn (?*anyopaque, [*c]const u8, [*c]u32) callconv(.c) ra8_err_t = null,
    read: ?*const fn (?*anyopaque, [*c]u8, u32, [*c]u32) callconv(.c) ra8_err_t = null,
    close: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const fw_ota_crypto_iface_t = extern struct {
    sha256_init: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
    sha256_update: ?*const fn (?*anyopaque, [*c]const u8, u32) callconv(.c) ra8_err_t = null,
    sha256_final: ?*const fn (?*anyopaque, [*c]u8) callconv(.c) ra8_err_t = null,
    ecdsa_verify: ?*const fn (?*anyopaque, u32, [*c]const u8, [*c]const u8, u32) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const fw_ota_flash_iface_t = extern struct {
    erase: ?*const fn (?*anyopaque, u32, u32) callconv(.c) ra8_err_t = null,
    program: ?*const fn (?*anyopaque, u32, [*c]const u8, u32) callconv(.c) ra8_err_t = null,
    set_startup: ?*const fn (?*anyopaque, u8, bool) callconv(.c) ra8_err_t = null,
    readback: ?*const fn (?*anyopaque, u32, [*c]u8, u32) callconv(.c) ra8_err_t = null,
    inactive_bank_addr: u32 = 0,
    bank_size_bytes: u32 = 0,
    inactive_bank_index: u8 = 0,
    ctx: ?*anyopaque = null,
};

pub const fw_ota_cfg_t = extern struct {
    manifest_url: [k_ra8_ota_url_max_bytes]u8 = @splat(0),
    pubkey_handle: u32 = 0,
    on_progress: fw_ota_progress_cb_t = null,
    net: fw_ota_net_iface_t = .{},
    crypto: fw_ota_crypto_iface_t = .{},
    flash: fw_ota_flash_iface_t = .{},
    run_as_thread: bool = false,
};

pub extern fn fw_ota_init(cfg: [*c]const fw_ota_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_ota_deinit() callconv(.c) ra8_err_t;
pub extern fn fw_ota_download_to_inactive_bank(manifest: [*c]const fw_ota_manifest_t) callconv(.c) ra8_err_t;
pub extern fn fw_ota_verify_signature(manifest: [*c]const fw_ota_manifest_t) callconv(.c) ra8_err_t;
pub extern fn fw_ota_commit_and_reboot() callconv(.c) ra8_err_t;
pub extern fn fw_ota_get_state() callconv(.c) fw_ota_state_t;

pub const fw_power_profile_limits_t = u8;
pub const k_ra8_power_profile_max_regions: fw_power_profile_limits_t = 16;

pub const fw_power_profile_region_id_t = u8;
pub const k_ra8_power_profile_region_active: fw_power_profile_region_id_t = 0;
pub const k_ra8_power_profile_region_sleep: fw_power_profile_region_id_t = 1;
pub const k_ra8_power_profile_region_software_standby: fw_power_profile_region_id_t = 2;
pub const k_ra8_power_profile_region_deep_standby: fw_power_profile_region_id_t = 3;
pub const k_ra8_power_profile_region_snooze: fw_power_profile_region_id_t = 4;
pub const k_ra8_power_profile_region_user_0: fw_power_profile_region_id_t = 5;

pub const fw_power_profile_gpio_pulse_fn_t = ?*const fn (?*anyopaque, fw_power_profile_region_id_t, bool) callconv(.c) void;
pub const fw_power_profile_now_us_fn_t = ?*const fn (?*anyopaque) callconv(.c) u64;

pub const fw_power_profile_region_stats_t = extern struct {
    entries: u64 = 0,
    exits: u64 = 0,
    total_time_us: u64 = 0,
    last_enter_us: u64 = 0,
    is_open: bool = false,
};

pub const fw_power_profile_stats_t = extern struct {
    regions: [k_ra8_power_profile_max_regions]fw_power_profile_region_stats_t = std.mem.zeroes([k_ra8_power_profile_max_regions]fw_power_profile_region_stats_t),
};

pub const fw_power_profile_config_t = extern struct {
    pulse: fw_power_profile_gpio_pulse_fn_t = null,
    now_us: fw_power_profile_now_us_fn_t = null,
    user_ctx_gpio: ?*anyopaque = null,
    user_ctx_time: ?*anyopaque = null,
};

pub extern fn fw_power_profile_init(cfg: [*c]const fw_power_profile_config_t) callconv(.c) ra8_err_t;
pub extern fn fw_power_profile_mark_enter(region_id: fw_power_profile_region_id_t) callconv(.c) ra8_err_t;
pub extern fn fw_power_profile_mark_exit(region_id: fw_power_profile_region_id_t) callconv(.c) ra8_err_t;
pub extern fn fw_power_profile_get_stats(out_stats: [*c]fw_power_profile_stats_t) callconv(.c) ra8_err_t;

pub extern fn fw_crypto_init() callconv(.c) ra8_err_t;
pub extern fn fw_crypto_deinit() callconv(.c) ra8_err_t;
pub extern fn fw_crypto_random(out: [*c]u8, out_len: usize) callconv(.c) ra8_err_t;

pub const fw_touch_cal_limits_t = u8;
pub const k_ra8_touch_cal_blob_size: fw_touch_cal_limits_t = 36;

pub const fw_touch_cal_point_t = extern struct {
    x: i32 = 0,
    y: i32 = 0,
};

pub const fw_touch_cal_matrix_t = extern struct {
    a: f32 = 0,
    b: f32 = 0,
    c: f32 = 0,
    d: f32 = 0,
    e: f32 = 0,
    f: f32 = 0,
};

pub extern fn fw_touch_cal_compute(
    raw: [*c]const fw_touch_cal_point_t,
    screen: [*c]const fw_touch_cal_point_t,
    n: u8,
    out_mtx: [*c]fw_touch_cal_matrix_t,
) callconv(.c) ra8_err_t;
pub extern fn fw_touch_cal_apply(
    raw: fw_touch_cal_point_t,
    matrix: [*c]const fw_touch_cal_matrix_t,
    screen_width: u16,
    screen_height: u16,
    out_screen: [*c]fw_touch_cal_point_t,
) callconv(.c) ra8_err_t;
pub extern fn fw_touch_cal_save(matrix: [*c]const fw_touch_cal_matrix_t, dst: [*c]u8, dst_size: usize) callconv(.c) ra8_err_t;
pub extern fn fw_touch_cal_load(src: [*c]const u8, src_size: usize, out_matrix: [*c]fw_touch_cal_matrix_t) callconv(.c) ra8_err_t;

pub const fw_wifi_limits_t = u8;
pub const k_ra8_wifi_mac_bytes: fw_wifi_limits_t = 6;
pub const k_ra8_wifi_ssid_max: fw_wifi_limits_t = 32;

pub const fw_wifi_state_t = u8;
pub const fw_wifi_link_t = u8;
pub const k_ra8_wifi_link_down: fw_wifi_link_t = 0;
pub const k_ra8_wifi_link_up: fw_wifi_link_t = 1;

pub const fw_wifi_mac_t = extern struct {
    octet: [k_ra8_wifi_mac_bytes]u8 = @splat(0),
};

pub const fw_wifi_lease_t = extern struct {
    ip: u32 = 0,
    mask: u32 = 0,
    gateway: u32 = 0,
    dhcp_server: u32 = 0,
    bound: bool = false,
};

pub const fw_wifi_ap_t = extern struct {
    bssid: fw_wifi_mac_t = .{},
    ssid: [k_ra8_wifi_ssid_max + 1]u8 = @splat(0),
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    authmode: i32 = 0,
};

pub const fw_wifi_ip_bind_fn = ?*const fn (?*anyopaque, [*c]const fw_wifi_mac_t, [*c]fw_wifi_lease_t) callconv(.c) ra8_err_t;

pub const fw_wifi_backend_t = extern struct {
    open: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
    close: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
    radio_up: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
    radio_down: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
    join: ?*const fn (?*anyopaque, [*c]const u8, [*c]const u8) callconv(.c) ra8_err_t = null,
    leave: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
    service: ?*const fn (?*anyopaque, [*c]fw_wifi_link_t) callconv(.c) ra8_err_t = null,
    get_mac: ?*const fn (?*anyopaque, [*c]fw_wifi_mac_t) callconv(.c) ra8_err_t = null,
    get_ap: ?*const fn (?*anyopaque, [*c]fw_wifi_ap_t) callconv(.c) ra8_err_t = null,
    scan: ?*const fn (?*anyopaque, [*c]fw_wifi_ap_t, u16, [*c]u16) callconv(.c) ra8_err_t = null,
    idle: ?*const fn (?*anyopaque, u16) callconv(.c) void = null,
};

pub const fw_wifi_cfg_t = extern struct {
    backend: [*c]const fw_wifi_backend_t = null,
    backend_ctx: ?*anyopaque = null,
    ip_bind: fw_wifi_ip_bind_fn = null,
    ip_ctx: ?*anyopaque = null,
};

pub const fw_wifi_t = extern struct {
    backend: [*c]const fw_wifi_backend_t = null,
    backend_ctx: ?*anyopaque = null,
    ip_bind: fw_wifi_ip_bind_fn = null,
    ip_ctx: ?*anyopaque = null,
    mac: fw_wifi_mac_t = .{},
    lease: fw_wifi_lease_t = .{},
    state: fw_wifi_state_t = 0,
    rssi: i8 = 0,
    open: bool = false,
    radio_on: bool = false,
    mac_valid: bool = false,
};

// fw_fs & ra8_io

pub const ra8_fs_mode_t = u8;
pub const k_ra8_fs_mode_read: ra8_fs_mode_t = 0;
pub const k_ra8_fs_mode_write: ra8_fs_mode_t = 1;
pub const k_ra8_fs_mode_append: ra8_fs_mode_t = 2;

pub const ra8_fs_type_t = u8;
pub const k_ra8_fs_type_unknown: ra8_fs_type_t = 0;
pub const k_ra8_fs_type_fat12: ra8_fs_type_t = 12;
pub const k_ra8_fs_type_fat16: ra8_fs_type_t = 16;
pub const k_ra8_fs_type_fat32: ra8_fs_type_t = 32;
pub const k_ra8_fs_type_exfat: ra8_fs_type_t = 64;

pub const ra8_fs_backend_t = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, [*c]u8) callconv(.c) ra8_err_t = null,
    write_block: ?*const fn (?*anyopaque, u64, u32, [*c]const u8) callconv(.c) ra8_err_t = null,
    get_capacity: ?*const fn (?*anyopaque, [*c]u64, [*c]u32) callconv(.c) ra8_err_t = null,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_fs_format_opts_t = extern struct {
    type: ra8_fs_type_t = 0,
    label: [*c]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

pub const ra8_fs_mount_t = extern struct {
    backend: ra8_fs_backend_t = .{},
    type: ra8_fs_type_t = 0,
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

pub const ra8_fs_file_t = extern struct {
    mount: [*c]ra8_fs_mount_t = null,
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
    mode: ra8_fs_mode_t = 0,
    in_use: u8 = 0,
    no_fat_chain: u8 = 0,
    dirty: u8 = 0,
};

pub extern fn ra8_fs_format(backend: [*c]const ra8_fs_backend_t, opts: [*c]const ra8_fs_format_opts_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_mount(backend: [*c]const ra8_fs_backend_t, out_handle: [*c][*c]ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_unmount(handle: [*c]ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_close(file: [*c]ra8_fs_file_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_read(file: [*c]ra8_fs_file_t, buf: [*c]u8, max_len: u32, got_len: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_write(file: [*c]ra8_fs_file_t, buf: [*c]const u8, len: u32) callconv(.c) ra8_err_t;

pub const ra8_io_block_size_t = u16;
pub const k_ra8_io_block_size_bytes: ra8_io_block_size_t = 512;

pub const ra8_io_erase_value_t = u8;
pub const k_ra8_io_erase_value_zero: ra8_io_erase_value_t = 0x00;
pub const k_ra8_io_erase_value_ones: ra8_io_erase_value_t = 0xFF;

pub const ra8_io_blockdev_caps_t = extern struct {
    block_count: u32 = 0,
    erase_unit_blocks: u32 = 0,
    program_size_bytes: u32 = 0,
    logical_block_bytes: u16 = 0,
    erase_value: u8 = 0,
    must_erase_before_write: bool = false,
    read_only: bool = false,
};

pub const ra8_io_blockdev_iface_t = opaque {};
pub const ra8_io_blockdev_t = extern struct {
    iface: ?*const ra8_io_blockdev_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_io_blockdev_ram_state_t = extern struct {
    storage: [*c]u8 = null,
    block_count: u32 = 0,
    read_only: bool = false,
};

pub const ra8_io_blockdev_xspi_state_t = extern struct {
    instance: u8 = 0,
    base_off: u32 = 0,
    block_count: u32 = 0,
    read_only: bool = false,
};

pub const ra8_io_stream_iface_t = opaque {};
pub const ra8_io_stream_t = extern struct {
    iface: ?*const ra8_io_stream_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_io_stream_ram_state_t = extern struct {
    buf: [*c]u8 = null,
    cap: u32 = 0,
    len: u32 = 0,
};

pub extern fn ra8_io_blockdev_get_caps(bd: [*c]const ra8_io_blockdev_t, out: [*c]ra8_io_blockdev_caps_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_as_fs_backend(bd: [*c]const ra8_io_blockdev_t, out: [*c]ra8_fs_backend_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_ram_init(
    bd: [*c]ra8_io_blockdev_t,
    state: [*c]ra8_io_blockdev_ram_state_t,
    storage: [*c]u8,
    block_count: u32,
    read_only: bool,
) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_xspi_init(
    bd: [*c]ra8_io_blockdev_t,
    state: [*c]ra8_io_blockdev_xspi_state_t,
    instance: u8,
    base_off: u32,
    block_count: u32,
    read_only: bool,
) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_puts(s: [*c]ra8_io_stream_t, str: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_ram_init(s: [*c]ra8_io_stream_t, state: [*c]ra8_io_stream_ram_state_t, buf: [*c]u8, cap: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_ram_used(state: [*c]const ra8_io_stream_ram_state_t, out_used: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_init() callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_mount(name: [*c]const u8, mount: [*c]ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_unmount(name: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_open(path: [*c]const u8, mode: ra8_fs_mode_t, out_file: [*c][*c]ra8_fs_file_t) callconv(.c) ra8_err_t;

// ra8_board_ek_ra8d2 / ra8_gpio_constants / ra8_port_utils / ra8_mpu / ra8_nsc / ra8_scb

pub const ra8_board_led_id_t = u8;
pub const k_ra8_board_led1: ra8_board_led_id_t = 0;
pub const k_ra8_board_led2: ra8_board_led_id_t = 1;
pub const k_ra8_board_led3: ra8_board_led_id_t = 2;
pub const k_ra8_board_led_count: ra8_board_led_id_t = 3;

pub const ra8_board_uart_sci_channel_t = u8;
pub const k_ra8_board_uart_console_sci_channel: ra8_board_uart_sci_channel_t = 8;

pub inline fn ra8_board_led_init(led: ra8_board_led_id_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_init(led: ra8_board_led_id_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(led));
}
pub inline fn ra8_board_led_toggle(led: ra8_board_led_id_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: ra8_board_led_id_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
pub inline fn ra8_board_uart_console_init(baud: u32) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_init(baud));
}
pub inline fn ra8_board_uart_console_write(data: [*c]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*c]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
pub inline fn ra8_board_uart_console_flush() ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
pub inline fn ra8_board_ethernet_init() ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_ethernet_init() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_ethernet_init());
}

pub const ra8_psel_t = u8;
pub const k_ra8_psel_gpio: ra8_psel_t = 0x00;
pub const k_ra8_psel_sci_async: ra8_psel_t = 0x04;
pub const k_ra8_psel_usb_fs: ra8_psel_t = 0x13;
pub const k_ra8_psel_usb_hs: ra8_psel_t = 0x14;

pub extern fn ra8_pfs_route_peripheral(pin: ra8_port_pin_t, psel: ra8_psel_t, owner: [*c]const u8) callconv(.c) ra8_err_t;

pub const ra8_mpu_perm_t = u8;
pub const k_ra8_mpu_perm_none: ra8_mpu_perm_t = 0;
pub const k_ra8_mpu_perm_ro: ra8_mpu_perm_t = 1;
pub const k_ra8_mpu_perm_rw: ra8_mpu_perm_t = 2;

pub const ra8_mpu_share_t = u8;
pub const k_ra8_mpu_share_non: ra8_mpu_share_t = 0;
pub const k_ra8_mpu_share_outer: ra8_mpu_share_t = 2;
pub const k_ra8_mpu_share_inner: ra8_mpu_share_t = 3;

pub const ra8_mpu_attr_idx_t = u8;
pub const k_ra8_mpu_attr_idx_0: ra8_mpu_attr_idx_t = 0;
pub const k_ra8_mpu_attr_idx_1: ra8_mpu_attr_idx_t = 1;
pub const k_ra8_mpu_attr_idx_2: ra8_mpu_attr_idx_t = 2;
pub const k_ra8_mpu_attr_idx_3: ra8_mpu_attr_idx_t = 3;
pub const k_ra8_mpu_attr_idx_4: ra8_mpu_attr_idx_t = 4;
pub const k_ra8_mpu_attr_idx_5: ra8_mpu_attr_idx_t = 5;
pub const k_ra8_mpu_attr_idx_6: ra8_mpu_attr_idx_t = 6;
pub const k_ra8_mpu_attr_idx_7: ra8_mpu_attr_idx_t = 7;

pub const ra8_mpu_region_t = extern struct {
    base: usize = 0,
    size: u32 = 0,
    priv: ra8_mpu_perm_t = 0,
    unpriv: ra8_mpu_perm_t = 0,
    executable: bool = false,
    shareable: ra8_mpu_share_t = 0,
    attr_idx: ra8_mpu_attr_idx_t = 0,
};

pub const ra8_mpu_cfg_t = extern struct {
    regions: [*c]const ra8_mpu_region_t = null,
    region_count: u8 = 0,
    mair0: u32 = 0,
    mair1: u32 = 0,
    privdefena: bool = false,
    hfnmiena: bool = false,
};

pub extern fn ra8_mpu_configure(cfg: [*c]const ra8_mpu_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mpu_enable() callconv(.c) ra8_err_t;
pub extern fn ra8_mpu_disable() callconv(.c) ra8_err_t;
pub extern fn ra8_mpu_apply_boot_map() callconv(.c) ra8_err_t;
pub extern fn ra8_mpu_boot_map(out_count: [*c]u8) callconv(.c) [*c]const ra8_mpu_region_t;
pub inline fn ra8_mpu_is_enabled() bool {
    const Abi = struct {
        extern fn ra8_mpu_is_enabled() callconv(.c) u8;
    };
    return Abi.ra8_mpu_is_enabled() != 0;
}

pub const ra8_clock_id_t = u8;
pub const k_ra8_clock_id_cpuclk0: ra8_clock_id_t = 0;
pub const k_ra8_clock_id_cpuclk1: ra8_clock_id_t = 1;
pub const k_ra8_clock_id_iclk: ra8_clock_id_t = 2;
pub const k_ra8_clock_id_pclka: ra8_clock_id_t = 3;
pub const k_ra8_clock_id_pclkb: ra8_clock_id_t = 4;
pub const k_ra8_clock_id_pclkc: ra8_clock_id_t = 5;
pub const k_ra8_clock_id_pclkd: ra8_clock_id_t = 6;
pub const k_ra8_clock_id_pclke: ra8_clock_id_t = 7;
pub const k_ra8_clock_id_fclk: ra8_clock_id_t = 8;
pub const k_ra8_clock_id_mriclk: ra8_clock_id_t = 9;

pub extern fn ra8_cgc_init() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_get_clock_hz(id: ra8_clock_id_t, out_hz: [*c]u32) callconv(.c) ra8_err_t;

pub extern fn ra8_nsc_cgc_pll2_enable(mul_int: u8, mul_quarters: u8, p_div_code: ra8_plodiv_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_cgc_usbfs_clock_enable() callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_cgc_get_clock_hz(id: ra8_clock_id_t, hz_out: [*c]u32) callconv(.c) ra8_err_t;

pub const ra8_scb_fault_status_t = extern struct {
    cfsr: u32 = 0,
    hfsr: u32 = 0,
    dfsr: u32 = 0,
    mmfar: u32 = 0,
    bfar: u32 = 0,
    afsr: u32 = 0,
    sfsr: u32 = 0,
    sfar: u32 = 0,
};

pub inline fn ra8_scb_read_fault_status(out: [*c]ra8_scb_fault_status_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_scb_read_fault_status(out: [*c]ra8_scb_fault_status_t) callconv(.c) i32;
    };
    return @intCast(Abi.ra8_scb_read_fault_status(out));
}
pub extern fn ra8_scb_set_vtor(base: usize) callconv(.c) void;
pub extern fn ra8_scb_get_vtor() callconv(.c) usize;
pub extern fn ra8_scb_trace_enabled() callconv(.c) bool;
pub extern fn ra8_scb_trace_enable() callconv(.c) void;

// ra8_hal peripheral drivers

// ---- ra8_canfd -------------------------------------------------------------
pub const ra8_canfd_frame_t = extern struct {
    id: u32 = 0,
    dlc: u8 = 0,
    is_extended: u8 = 0,
    is_fd: u8 = 0,
    is_brs: u8 = 0,
    data: [soc.canfd.k_ra8_canfd_data_bytes_max]u8 = @splat(0),
};

pub extern fn ra8_canfd_init(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_set_bitrate(channel: u8, bitrate_bps: u32, data_bitrate_bps: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_transmit(channel: u8, frame: [*c]const ra8_canfd_frame_t) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_receive(channel: u8, out_frame: [*c]ra8_canfd_frame_t) callconv(.c) ra8_err_t;

// ---- ra8_eth ---------------------------------------------------------------
pub const ra8_eth_event_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const ra8_eth_cfg_t = extern struct {
    mac_address: [6]u8 = @splat(0),
    channel: u8 = 0,
    num_tx_descriptors: u16 = 0,
    num_rx_descriptors: u16 = 0,
    buffer_size: u16 = 0,
};

pub const ra8_eth_stats_t = extern struct {
    tx_ok: u32 = 0,
    rx_ok: u32 = 0,
    tx_err: u32 = 0,
    rx_err: u32 = 0,
};

pub extern fn ra8_eth_init() callconv(.c) ra8_err_t;
pub extern fn ra8_eth_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_eth_get_status(out_mask: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_eth_clear_status(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_eth_attach_handler(fn_ptr: ra8_eth_event_fn_t, ctx: ?*anyopaque) callconv(.c) void;
pub extern fn ra8_eth_open(cfg: [*c]const ra8_eth_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_eth_close() callconv(.c) ra8_err_t;
pub extern fn ra8_eth_get_stats(out_stats: [*c]ra8_eth_stats_t) callconv(.c) ra8_err_t;

// ---- ra8_gpt ---------------------------------------------------------------
pub const ra8_gpt_mode_t = u8;
pub const k_ra8_gpt_mode_saw_pwm: ra8_gpt_mode_t = 0;

pub const ra8_gpt_prescaler_t = u8;
pub const k_ra8_gpt_ps_div_1: ra8_gpt_prescaler_t = 0;
pub const k_ra8_gpt_ps_div_4: ra8_gpt_prescaler_t = 1;

pub const ra8_gpt_cfg_t = extern struct {
    mode: ra8_gpt_mode_t = 0,
    prescaler: ra8_gpt_prescaler_t = 0,
    period: u32 = 0,
    duty_a: u32 = 0,
    duty_b: u32 = 0,
    auto_start: bool = false,
};

pub extern fn ra8_gpt_init(channel: u8, cfg: [*c]const ra8_gpt_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_start_free_run(channel: u8, period: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_read(channel: u8, out: [*c]u32) callconv(.c) ra8_err_t;

// ---- ra8_ipc ---------------------------------------------------------------
pub const ra8_ipc_event_t = u32;
pub const k_ra8_ipc_event_msg_ready: ra8_ipc_event_t = 0x0001_0000;

pub const ra8_ipc_config_t = extern struct {
    channel: u8 = 0,
    reset_fifo: bool = false,
    clear_status: bool = false,
    event_mask: u32 = 0,
};

pub extern fn ra8_ipc_init(cfg: [*c]const ra8_ipc_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_channel_for_send(core: ra8_ipc_core_id_t, pair: u8, out_channel: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_channel_for_recv(core: ra8_ipc_core_id_t, pair: u8, out_channel: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_send_message_retry(channel: u8, message: u32, max_retries: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_recv_message(channel: u8, out_msg: [*c]u32) callconv(.c) ra8_err_t;

// ---- ra8_iwdt / ra8_reset --------------------------------------------------
pub extern fn ra8_iwdt_init() callconv(.c) ra8_err_t;
pub extern fn ra8_iwdt_refresh_deferred() callconv(.c) void;
pub extern fn ra8_iwdt_get_status(out_mask: [*c]u16) callconv(.c) ra8_err_t;

pub const ra8_reset_cause_t = u8;
pub const k_ra8_reset_cause_unknown: ra8_reset_cause_t = 0;
pub const k_ra8_reset_cause_power_on: ra8_reset_cause_t = 1;
pub const k_ra8_reset_cause_iwdt: ra8_reset_cause_t = 11;
pub const k_ra8_reset_cause_software: ra8_reset_cause_t = 13;

pub extern fn ra8_reset_init() callconv(.c) ra8_err_t;
pub extern fn ra8_reset_test_only_reset_state() callconv(.c) void;
pub extern fn ra8_reset_get_cause(out: [*c]ra8_reset_cause_t) callconv(.c) ra8_err_t;

// ---- ra8_lpm / ra8_lpm_ulpt ------------------------------------------------
pub const ra8_lpm_ulpt_const_t = u32;
pub const k_ra8_lpm_ulpt_default_isr_prio: ra8_lpm_ulpt_const_t = 4;

pub const ra8_lpm_config_t = extern struct {
    io_port_keep: bool = false,
    opa_bus_keep: bool = false,
    sscr_fast_return: bool = false,
    dcdc_softstart: ra8_lpm_dcssmode_t = 0,
    sscr_low_power: ra8_lpm_sscr1_ss2lp_t = 0,
};

pub extern fn ra8_lpm_init(cfg: [*c]const ra8_lpm_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_prcr_unlock() callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_prcr_relock() callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_arm_wupen0_bits(bits: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_clear_wupen0_bits(bits: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_arm_wupen1_bits(bits: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_clear_wupen1_bits(bits: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_arm_dpsier(idx: ra8_lpm_dpsier_idx_t, value: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_enter_sleep(mode: ra8_sleep_mode_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_get_status(out: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_get_exit_cause(out: [*c]u64) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_ulpt_wake_prepare(isr_cb: ra8_isr_handler_t, isr_ctx: ?*anyopaque, priority: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_ulpt_standby_ms(period_ms: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_ulpt_wake_disarm() callconv(.c) ra8_err_t;

// ---- ra8_poeg --------------------------------------------------------------
pub const ra8_poeg_status_mask_t = u32;
pub const k_ra8_poeg_status_none: ra8_poeg_status_mask_t = 0x0000_0000;
pub const k_ra8_poeg_status_pidf: ra8_poeg_status_mask_t = 0x0000_0001;
pub const k_ra8_poeg_status_iocf: ra8_poeg_status_mask_t = 0x0000_0002;
pub const k_ra8_poeg_status_ovrf: ra8_poeg_status_mask_t = 0x0000_0004;
pub const k_ra8_poeg_status_ssf: ra8_poeg_status_mask_t = 0x0000_0008;
pub const k_ra8_poeg_status_st: ra8_poeg_status_mask_t = 0x0001_0000;

pub const ra8_poeg_enable_mask_t = u32;
pub const k_ra8_poeg_en_pide: ra8_poeg_enable_mask_t = 0x0000_0010;

pub const ra8_poeg_cfg_t = extern struct {
    enable_pin: bool = false,
    enable_ioc: bool = false,
    enable_osc_stop: bool = false,
    invert_input: bool = false,
};

pub extern fn ra8_poeg_init(group: u8, cfg: [*c]const ra8_poeg_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_poeg_trigger_stop(group: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_poeg_get_status(group: u8, out_mask: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_poeg_clear_status(group: u8, mask: u32) callconv(.c) ra8_err_t;

// ---- ra8_rsip --------------------------------------------------------------
pub const ra8_rsip_sha_buf_t = u16;
pub const k_ra8_rsip_sha256_state_words: ra8_rsip_sha_buf_t = 8;
pub const k_ra8_rsip_sha256_block: ra8_rsip_sha_buf_t = 64;

pub const ra8_rsip_sha256_ctx_t = extern struct {
    state: [k_ra8_rsip_sha256_state_words]u32 = @splat(0),
    block: [k_ra8_rsip_sha256_block]u8 = @splat(0),
    total_bytes: u64 = 0,
    used: u32 = 0,
    initialized: u8 = 0,
};

pub extern fn ra8_rsip_sha256(msg: [*c]const u8, msg_len: u32, digest: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_sha256_init(ctx: [*c]ra8_rsip_sha256_ctx_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_sha256_update(ctx: [*c]ra8_rsip_sha256_ctx_t, data: [*c]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_sha256_final(ctx: [*c]ra8_rsip_sha256_ctx_t, digest_out: [*c]u8) callconv(.c) ra8_err_t;

// ---- ra8_sci / ra8_sdramc / ra8_spi / ra8_ssie / ra8_ulpt / ra8_xspi -------
pub const ra8_sci_parity_t = u8;
pub const k_ra8_sci_parity_none: ra8_sci_parity_t = 0;

pub const ra8_sci_stop_bits_t = u8;
pub const k_ra8_sci_stop_1: ra8_sci_stop_bits_t = 0;

pub const ra8_sci_data_bits_t = u8;
pub const k_ra8_sci_data_8: ra8_sci_data_bits_t = 8;

pub const ra8_sci_cfg_t = extern struct {
    baud: u32 = 0,
    data_bits: ra8_sci_data_bits_t = 0,
    parity: ra8_sci_parity_t = 0,
    stop_bits: ra8_sci_stop_bits_t = 0,
    pclk_hz: u32 = 0,
};

pub extern fn ra8_sci_init(channel: u8, cfg: [*c]const ra8_sci_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_write_polling(channel: u8, data: [*c]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_flush(channel: u8) callconv(.c) ra8_err_t;

pub extern fn ra8_sdramc_init() callconv(.c) ra8_err_t;
pub extern fn ra8_sdramc_get_status(out_enabled: [*c]u8) callconv(.c) ra8_err_t;

pub const ra8_spi_mode_t = u8;
pub const k_ra8_spi_mode_0: ra8_spi_mode_t = 0;

pub const ra8_spi_cfg_t = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: ra8_spi_mode_t = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

pub extern fn ra8_spi_init(channel: u8, cfg: [*c]const ra8_spi_cfg_t) callconv(.c) ra8_err_t;

pub const ra8_ssie_role_t = u8;
pub const k_ra8_ssie_role_peripheral: ra8_ssie_role_t = 0;
pub const k_ra8_ssie_role_controller: ra8_ssie_role_t = 1;

pub const ra8_ssie_format_t = u8;
pub const k_ra8_ssie_format_i2s: ra8_ssie_format_t = 0;

pub const ra8_ssie_data_word_t = u8;
pub const k_ra8_ssie_dwl_16: ra8_ssie_data_word_t = 1;

pub const ra8_ssie_system_word_t = u8;
pub const k_ra8_ssie_swl_32: ra8_ssie_system_word_t = 3;

pub const ra8_ssie_bclk_div_t = u8;
pub const k_ra8_ssie_bclk_div_32: ra8_ssie_bclk_div_t = 0x5;

pub const ra8_ssie_dir_t = u8;
pub const k_ra8_ssie_dir_rx: ra8_ssie_dir_t = 1;
pub const k_ra8_ssie_dir_tx: ra8_ssie_dir_t = 2;
pub const k_ra8_ssie_dir_tx_rx: ra8_ssie_dir_t = 3;

pub const ra8_ssie_cfg_t = extern struct {
    role: ra8_ssie_role_t = 0,
    format: ra8_ssie_format_t = 0,
    data_word: ra8_ssie_data_word_t = 0,
    system_word: ra8_ssie_system_word_t = 0,
    bclk_div: ra8_ssie_bclk_div_t = 0,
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

pub extern fn ra8_ssie_init(channel: u8, cfg: [*c]const ra8_ssie_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_start(channel: u8, dir: ra8_ssie_dir_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_write_sample(channel: u8, sample: u32) callconv(.c) ra8_err_t;

pub extern fn ra8_ulpt_init() callconv(.c) ra8_err_t;
pub extern fn ra8_ulpt_start(channel: u8, period: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ulpt_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ulpt_get_status(channel: u8, out_mask: [*c]u8) callconv(.c) ra8_err_t;

/// `libs/ra8_hal/src/xspi_init_abi.zig` exports `mode: u32`; `ra8_xspi_lio_mode_t` (`u16`) widens implicitly.
pub extern fn ra8_xspi_init(instance: u8, mode: u32) callconv(.c) ra8_err_t;

// ---- ra8_usb / ra8_usb_cdc / ra8_usb_hmsc / ra8_usb_pal --------------------
pub const ra8_usb_speed_t = u8;
pub const k_ra8_usb_speed_fs: ra8_usb_speed_t = 0;
pub const k_ra8_usb_speed_hs: ra8_usb_speed_t = 1;

pub const ra8_usb_setup_t = extern struct {
    bm_request_type: u8 = 0,
    b_request: u8 = 0,
    w_value: u16 = 0,
    w_index: u16 = 0,
    w_length: u16 = 0,
};

pub const ra8_usb_cdc_request_t = u8;
pub const k_ra8_cdc_req_set_line_coding: ra8_usb_cdc_request_t = 0x20;
pub const k_ra8_cdc_req_get_line_coding: ra8_usb_cdc_request_t = 0x21;
pub const k_ra8_cdc_req_set_control_line_state: ra8_usb_cdc_request_t = 0x22;

pub const ra8_usb_cdc_line_state_t = u16;
pub const k_ra8_cdc_line_state_dtr: ra8_usb_cdc_line_state_t = 0x0001;
pub const k_ra8_cdc_line_state_rts: ra8_usb_cdc_line_state_t = 0x0002;

pub const ra8_usb_cdc_line_coding_t = extern struct {
    dte_rate: u32 = 0,
    char_format: u8 = 0,
    parity_type: u8 = 0,
    data_bits: u8 = 0,
};

pub extern fn ra8_usb_cdc_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_cdc_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_usb_cdc_attach(attached: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_cdc_send(data: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_cdc_recv(out_buf: [*c]u8, inout_len: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_cdc_handle_setup(setup: [*c]const ra8_usb_setup_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_cdc_get_line_coding(out: [*c]ra8_usb_cdc_line_coding_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_cdc_get_line_state(out_dtr: [*c]bool, out_rts: [*c]bool) callconv(.c) ra8_err_t;

pub const ra8_usb_hmsc_device_t = extern struct {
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

pub const ra8_usb_hmsc_inquiry_response_t = extern struct {
    peripheral_qualifier: u8 = 0,
    peripheral_device_type: u8 = 0,
    removable: u8 = 0,
    version: u8 = 0,
    vendor_id: [8]u8 = @splat(0),
    product_id: [16]u8 = @splat(0),
    product_revision: [4]u8 = @splat(0),
};

pub const ra8_usb_hmsc_attach_fn_t = ?*const fn (?*anyopaque, [*c]const ra8_usb_hmsc_device_t) callconv(.c) void;

pub extern fn ra8_usb_hmsc_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_close() callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_attach_callback(on_attach: ra8_usb_hmsc_attach_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_inquiry(target_lun: u8, response: [*c]ra8_usb_hmsc_inquiry_response_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_read_capacity(target_lun: u8, block_count: [*c]u32, block_size: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_read10(target_lun: u8, lba: u32, block_count: u16, out_buf: [*c]u8) callconv(.c) ra8_err_t;

pub const ra8_usb_pal_ep_dir_t = u8;
pub const k_ra8_usb_pal_ep_dir_out: ra8_usb_pal_ep_dir_t = 0;
pub const k_ra8_usb_pal_ep_dir_in: ra8_usb_pal_ep_dir_t = 1;

pub const ra8_usb_pal_ep_type_t = u8;
pub const k_ra8_usb_pal_ep_type_control: ra8_usb_pal_ep_type_t = 0;
pub const k_ra8_usb_pal_ep_type_iso: ra8_usb_pal_ep_type_t = 1;
pub const k_ra8_usb_pal_ep_type_bulk: ra8_usb_pal_ep_type_t = 2;
pub const k_ra8_usb_pal_ep_type_intr: ra8_usb_pal_ep_type_t = 3;

pub const ra8_usb_pal_state_t = u8;
pub const k_ra8_usb_pal_state_detached: ra8_usb_pal_state_t = 0;
pub const k_ra8_usb_pal_state_attached: ra8_usb_pal_state_t = 1;
pub const k_ra8_usb_pal_state_default: ra8_usb_pal_state_t = 2;
pub const k_ra8_usb_pal_state_addressed: ra8_usb_pal_state_t = 3;
pub const k_ra8_usb_pal_state_configd: ra8_usb_pal_state_t = 4;
pub const k_ra8_usb_pal_state_suspended: ra8_usb_pal_state_t = 5;

pub const ra8_usb_pal_event_fn_t = ?*const fn (?*anyopaque, ra8_usb_speed_t, u16) callconv(.c) void;

pub extern fn ra8_usb_pal_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_attach(attached: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_get_state(out_state: [*c]ra8_usb_pal_state_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_ep_open(
    ep_addr: u8,
    dir: ra8_usb_pal_ep_dir_t,
    ep_type: ra8_usb_pal_ep_type_t,
    max_packet: u16,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_ep_send(ep_addr: u8, data: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_set_event_handler(fn_ptr: ra8_usb_pal_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
