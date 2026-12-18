// FILE-SIZE-OK: pure-Zig test ABI compatibility definitions migrated from deleted C headers
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/hal` part 1 (48 suites,
//! `RA8FW-1851`): ADC/TSN, CANFD, CGC, DAC_B, DMA/DMAC, ETHER_PHY, FUELGAUGE,
//! GLCDC, GPIO, GPT, HW_ERR, I2C, I3C, I3C_I2C, ICU, IPC, ISR, IWDT, LPM/ULPT,
//! MIPI_CSI, and MIPI_DSI.

pub const common = @import("hal_mocks_common_compat");
pub const soc = @import("soc_ra8");

// ---- Re-exports from hal_mocks_common_compat -------------------------------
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

// ---- Re-exports from soc_ra8 ----------------------------------------------

// soc.adc_b
pub const k_ra8_adc_avg_16x = soc.adc_b.k_ra8_adc_avg_16x;
pub const k_ra8_adc_b_adexdr_no_index = soc.adc_b.k_ra8_adc_b_adexdr_no_index;
pub const k_ra8_adc_b_chan_selfdiag_adc0 = soc.adc_b.k_ra8_adc_b_chan_selfdiag_adc0;
pub const k_ra8_adc_b_max_channels = soc.adc_b.k_ra8_adc_b_max_channels;
pub const k_ra8_adc_b_off_adcmpmdr0 = soc.adc_b.k_ra8_adc_b_off_adcmpmdr0;
pub const k_ra8_adc_b_off_adcmpmdr1 = soc.adc_b.k_ra8_adc_b_off_adcmpmdr1;
pub const k_ra8_adc_b_scan_groups = soc.adc_b.k_ra8_adc_b_scan_groups;
pub const k_ra8_adcalendsr_adc0 = soc.adc_b.k_ra8_adcalendsr_adc0;
pub const k_ra8_adcalstcr_default = soc.adc_b.k_ra8_adcalstcr_default;
pub const k_ra8_adchcr_bit_cnvcs = soc.adc_b.k_ra8_adchcr_bit_cnvcs;
pub const k_ra8_adchcr_bit_sgsel = soc.adc_b.k_ra8_adchcr_bit_sgsel;
pub const k_ra8_adchcr_mask_ainmd = soc.adc_b.k_ra8_adchcr_mask_ainmd;
pub const k_ra8_adchcr_mask_cnvcs = soc.adc_b.k_ra8_adchcr_mask_cnvcs;
pub const k_ra8_adchcr_mask_sgsel = soc.adc_b.k_ra8_adchcr_mask_sgsel;
pub const k_ra8_adchcr_sgsel_base = soc.adc_b.k_ra8_adchcr_sgsel_base;
pub const k_ra8_adclkcr_pclka_div3 = soc.adc_b.k_ra8_adclkcr_pclka_div3;
pub const k_ra8_adclkenr_mask_clken = soc.adc_b.k_ra8_adclkenr_mask_clken;
pub const k_ra8_adclksr_mask_clksr = soc.adc_b.k_ra8_adclksr_mask_clksr;
pub const k_ra8_adcmpmd_field_step = soc.adc_b.k_ra8_adcmpmd_field_step;
pub const k_ra8_adcmpmd_inside = soc.adc_b.k_ra8_adcmpmd_inside;
pub const k_ra8_adcmptbr_bit_high = soc.adc_b.k_ra8_adcmptbr_bit_high;
pub const k_ra8_adcmptbr_bit_low = soc.adc_b.k_ra8_adcmptbr_bit_low;
pub const k_ra8_adcmptbr_mask_high = soc.adc_b.k_ra8_adcmptbr_mask_high;
pub const k_ra8_adcmptbr_mask_low = soc.adc_b.k_ra8_adcmptbr_mask_low;
pub const k_ra8_adcnvstr_default = soc.adc_b.k_ra8_adcnvstr_default;
pub const k_ra8_addopcrb_bit_adc = soc.adc_b.k_ra8_addopcrb_bit_adc;
pub const k_ra8_addopcrb_bit_avemd = soc.adc_b.k_ra8_addopcrb_bit_avemd;
pub const k_ra8_addopcrb_mask_adc = soc.adc_b.k_ra8_addopcrb_mask_adc;
pub const k_ra8_addopcrb_mask_avemd = soc.adc_b.k_ra8_addopcrb_mask_avemd;
pub const k_ra8_addopcrb_mask_cmptblem = soc.adc_b.k_ra8_addopcrb_mask_cmptblem;
pub const k_ra8_addopcrc_adprc_10bit = soc.adc_b.k_ra8_addopcrc_adprc_10bit;
pub const k_ra8_addopcrc_adprc_12bit = soc.adc_b.k_ra8_addopcrc_adprc_12bit;
pub const k_ra8_addopcrc_adprc_14bit = soc.adc_b.k_ra8_addopcrc_adprc_14bit;
pub const k_ra8_addopcrc_adprc_16bit = soc.adc_b.k_ra8_addopcrc_adprc_16bit;
pub const k_ra8_addopcrc_bit_adprc = soc.adc_b.k_ra8_addopcrc_bit_adprc;
pub const k_ra8_addopcrc_bit_signsel = soc.adc_b.k_ra8_addopcrc_bit_signsel;
pub const k_ra8_addopcrc_mask_adprc = soc.adc_b.k_ra8_addopcrc_mask_adprc;
pub const k_ra8_addopcrc_mask_signsel = soc.adc_b.k_ra8_addopcrc_mask_signsel;
pub const k_ra8_addopcrc_signsel_signed = soc.adc_b.k_ra8_addopcrc_signsel_signed;
pub const k_ra8_adexdr_mask_err = soc.adc_b.k_ra8_adexdr_mask_err;
pub const k_ra8_admdr_mask_admd0 = soc.adc_b.k_ra8_admdr_mask_admd0;
pub const k_ra8_adrefcr_mask_vde = soc.adc_b.k_ra8_adrefcr_mask_vde;
pub const k_ra8_adsgdcr_mask_diagval = soc.adc_b.k_ra8_adsgdcr_mask_diagval;
pub const k_ra8_adsger_mask_sgren = soc.adc_b.k_ra8_adsger_mask_sgren;
pub const k_ra8_adsr_mask_adact0 = soc.adc_b.k_ra8_adsr_mask_adact0;
pub const k_ra8_adsstr0_default = soc.adc_b.k_ra8_adsstr0_default;
pub const k_ra8_adstopr_mask_adstop0 = soc.adc_b.k_ra8_adstopr_mask_adstop0;
pub const k_ra8_adstopr_mask_adstop1 = soc.adc_b.k_ra8_adstopr_mask_adstop1;
pub const k_ra8_adstr_mask_adst = soc.adc_b.k_ra8_adstr_mask_adst;
pub const k_ra8_avemd_average = soc.adc_b.k_ra8_avemd_average;
pub const k_ra8_avemd_off = soc.adc_b.k_ra8_avemd_off;
pub const ra8_adc_b_adcalendscr = soc.adc_b.ra8_adc_b_adcalendscr;
pub const ra8_adc_b_adcalendsr = soc.adc_b.ra8_adc_b_adcalendsr;
pub const ra8_adc_b_adcalstcr = soc.adc_b.ra8_adc_b_adcalstcr;
pub const ra8_adc_b_adchcr = soc.adc_b.ra8_adc_b_adchcr;
pub const ra8_adc_b_adclkcr = soc.adc_b.ra8_adc_b_adclkcr;
pub const ra8_adc_b_adclkenr = soc.adc_b.ra8_adc_b_adclkenr;
pub const ra8_adc_b_adclksr = soc.adc_b.ra8_adc_b_adclksr;
pub const ra8_adc_b_adcmpenr = soc.adc_b.ra8_adc_b_adcmpenr;
pub const ra8_adc_b_adcmpmdr = soc.adc_b.ra8_adc_b_adcmpmdr;
pub const ra8_adc_b_adcmptbr = soc.adc_b.ra8_adc_b_adcmptbr;
pub const ra8_adc_b_adcnvstr = soc.adc_b.ra8_adc_b_adcnvstr;
pub const ra8_adc_b_addopcrb = soc.adc_b.ra8_adc_b_addopcrb;
pub const ra8_adc_b_addopcrc = soc.adc_b.ra8_adc_b_addopcrc;
pub const ra8_adc_b_addr = soc.adc_b.ra8_adc_b_addr;
pub const ra8_adc_b_adexdr = soc.adc_b.ra8_adc_b_adexdr;
pub const ra8_adc_b_adexdr_index_for_chan = soc.adc_b.ra8_adc_b_adexdr_index_for_chan;
pub const ra8_adc_b_adintcr = soc.adc_b.ra8_adc_b_adintcr;
pub const ra8_adc_b_admdr = soc.adc_b.ra8_adc_b_admdr;
pub const ra8_adc_b_adrefcr = soc.adc_b.ra8_adc_b_adrefcr;
pub const ra8_adc_b_adscanendscr = soc.adc_b.ra8_adc_b_adscanendscr;
pub const ra8_adc_b_adscanendsr = soc.adc_b.ra8_adc_b_adscanendsr;
pub const ra8_adc_b_adsgdcr = soc.adc_b.ra8_adc_b_adsgdcr;
pub const ra8_adc_b_adsger = soc.adc_b.ra8_adc_b_adsger;
pub const ra8_adc_b_adsr = soc.adc_b.ra8_adc_b_adsr;
pub const ra8_adc_b_adsstr0 = soc.adc_b.ra8_adc_b_adsstr0;
pub const ra8_adc_b_adstopr = soc.adc_b.ra8_adc_b_adstopr;
pub const ra8_adc_b_adstr = soc.adc_b.ra8_adc_b_adstr;
pub const ra8_adc_b_adtrgenr = soc.adc_b.ra8_adc_b_adtrgenr;

// soc.canfd
pub const k_ra8_canfd_data_bytes_max = soc.canfd.k_ra8_canfd_data_bytes_max;
pub const k_ra8_canfd_fd_brs = soc.canfd.k_ra8_canfd_fd_brs;
pub const k_ra8_canfd_fd_fdf = soc.canfd.k_ra8_canfd_fd_fdf;
pub const k_ra8_canfd_id_ide = soc.canfd.k_ra8_canfd_id_ide;
pub const k_ra8_canfd_rx_fifo_count = soc.canfd.k_ra8_canfd_rx_fifo_count;
pub const k_ra8_canfd_tmc_txreq = soc.canfd.k_ra8_canfd_tmc_txreq;
pub const k_ra8_chmdc_operation = soc.canfd.k_ra8_chmdc_operation;
pub const k_ra8_chmdc_reset = soc.canfd.k_ra8_chmdc_reset;
pub const k_ra8_cnctr_mask_chmdc = soc.canfd.k_ra8_cnctr_mask_chmdc;
pub const k_ra8_cnctr_mask_ctme = soc.canfd.k_ra8_cnctr_mask_ctme;
pub const k_ra8_ctms_basic = soc.canfd.k_ra8_ctms_basic;
pub const k_ra8_ctms_self_test_1 = soc.canfd.k_ra8_ctms_self_test_1;
pub const k_ra8_fdcfg_mask_tdco = soc.canfd.k_ra8_fdcfg_mask_tdco;
pub const k_ra8_fdcfg_mask_tdcoc = soc.canfd.k_ra8_fdcfg_mask_tdcoc;
pub const k_ra8_fdcfg_mask_tde = soc.canfd.k_ra8_fdcfg_mask_tde;
pub const k_ra8_fdcfg_shift_tdco = soc.canfd.k_ra8_fdcfg_shift_tdco;
pub const k_ra8_gfdcfg_bit_niso = soc.canfd.k_ra8_gfdcfg_bit_niso;
pub const k_ra8_gsts_bit_graminit = soc.canfd.k_ra8_gsts_bit_graminit;
pub const k_ra8_rfpctr_value_ack = soc.canfd.k_ra8_rfpctr_value_ack;
pub const k_ra8_rfsts_bit_empty = soc.canfd.k_ra8_rfsts_bit_empty;
pub const r_canfd_t = soc.canfd.r_canfd_t;
pub const ra8_canfd = soc.canfd.ra8_canfd;
pub const ra8_ctms_mode_t = soc.canfd.ra8_ctms_mode_t;

// soc.cgc
pub const k_ra8_hococr_hcstp = soc.cgc.k_ra8_hococr_hcstp;
pub const k_ra8_plodiv_div4 = soc.cgc.k_ra8_plodiv_div4;
pub const ra8_plodiv_t = soc.cgc.ra8_plodiv_t;

// soc.dac_b
pub const k_ra8_dacr0_mask_dacen = soc.dac_b.k_ra8_dacr0_mask_dacen;
pub const k_ra8_dacr0_mask_dae = soc.dac_b.k_ra8_dacr0_mask_dae;
pub const k_ra8_dacr0_mask_daoutdis = soc.dac_b.k_ra8_dacr0_mask_daoutdis;
pub const k_ra8_dacr1_mask_dpsel = soc.dac_b.k_ra8_dacr1_mask_dpsel;
pub const k_ra8_dacr2_mask_ofssel = soc.dac_b.k_ra8_dacr2_mask_ofssel;
pub const ra8_dac_b = soc.dac_b.ra8_dac_b;

// soc.dmac
pub const k_ra8_dmamd_dm_mask = soc.dmac.k_ra8_dmamd_dm_mask;
pub const k_ra8_dmamd_dm_pos = soc.dmac.k_ra8_dmamd_dm_pos;
pub const k_ra8_dmamd_sm_mask = soc.dmac.k_ra8_dmamd_sm_mask;
pub const k_ra8_dmamd_sm_pos = soc.dmac.k_ra8_dmamd_sm_pos;
pub const k_ra8_dmreq_swreq_mask = soc.dmac.k_ra8_dmreq_swreq_mask;
pub const k_ra8_dmsts_act_mask = soc.dmac.k_ra8_dmsts_act_mask;
pub const k_ra8_dmtmd_md_block = soc.dmac.k_ra8_dmtmd_md_block;
pub const k_ra8_dmtmd_md_mask = soc.dmac.k_ra8_dmtmd_md_mask;
pub const k_ra8_dmtmd_md_pos = soc.dmac.k_ra8_dmtmd_md_pos;
pub const k_ra8_dmtmd_md_repeat = soc.dmac.k_ra8_dmtmd_md_repeat;
pub const ra8_dmac = soc.dmac.ra8_dmac;

// soc.elc
pub const k_ra8_elc_event_none = soc.elc.k_ra8_elc_event_none;
pub const k_ra8_elc_event_ulpt0_ulpti = soc.elc.k_ra8_elc_event_ulpt0_ulpti;

// soc.fuelgauge_max17048
pub const k_ra8_fuelgauge_max17048_addr_7b = soc.fuelgauge_max17048.k_ra8_fuelgauge_max17048_addr_7b;
pub const k_ra8_fuelgauge_max17048_reg_bytes = soc.fuelgauge_max17048.k_ra8_fuelgauge_max17048_reg_bytes;
pub const k_ra8_fuelgauge_max17048_reg_crate = soc.fuelgauge_max17048.k_ra8_fuelgauge_max17048_reg_crate;
pub const k_ra8_fuelgauge_max17048_reg_ptr_bytes = soc.fuelgauge_max17048.k_ra8_fuelgauge_max17048_reg_ptr_bytes;
pub const k_ra8_fuelgauge_max17048_reg_soc = soc.fuelgauge_max17048.k_ra8_fuelgauge_max17048_reg_soc;
pub const k_ra8_fuelgauge_max17048_reg_vcell = soc.fuelgauge_max17048.k_ra8_fuelgauge_max17048_reg_vcell;
pub const k_ra8_fuelgauge_max17048_reg_version = soc.fuelgauge_max17048.k_ra8_fuelgauge_max17048_reg_version;

// soc.glcdc
pub const k_ra8_glcdc_base_addr = soc.glcdc.k_ra8_glcdc_base_addr;
pub const k_ra8_glcdc_fmt_rgb565 = soc.glcdc.k_ra8_glcdc_fmt_rgb565;
pub const k_ra8_glcdc_off_bg_bgc = soc.glcdc.k_ra8_glcdc_off_bg_bgc;
pub const k_ra8_glcdc_off_bg_en = soc.glcdc.k_ra8_glcdc_off_bg_en;
pub const k_ra8_glcdc_off_bg_hsize = soc.glcdc.k_ra8_glcdc_off_bg_hsize;
pub const k_ra8_glcdc_off_bg_vsize = soc.glcdc.k_ra8_glcdc_off_bg_vsize;
pub const k_ra8_glcdc_off_gr1_ab1 = soc.glcdc.k_ra8_glcdc_off_gr1_ab1;
pub const k_ra8_glcdc_off_gr1_ab7 = soc.glcdc.k_ra8_glcdc_off_gr1_ab7;
pub const k_ra8_glcdc_off_gr1_clut0 = soc.glcdc.k_ra8_glcdc_off_gr1_clut0;
pub const k_ra8_glcdc_off_gr1_clut1 = soc.glcdc.k_ra8_glcdc_off_gr1_clut1;
pub const k_ra8_glcdc_off_gr1_clutint = soc.glcdc.k_ra8_glcdc_off_gr1_clutint;
pub const k_ra8_glcdc_off_gr1_en = soc.glcdc.k_ra8_glcdc_off_gr1_en;
pub const k_ra8_glcdc_off_gr1_fmt = soc.glcdc.k_ra8_glcdc_off_gr1_fmt;
pub const k_ra8_glcdc_off_gr1_line = soc.glcdc.k_ra8_glcdc_off_gr1_line;
pub const k_ra8_glcdc_off_gr1_saddr = soc.glcdc.k_ra8_glcdc_off_gr1_saddr;
pub const k_ra8_glcdc_off_gr2_ab1 = soc.glcdc.k_ra8_glcdc_off_gr2_ab1;
pub const k_ra8_glcdc_off_gr2_ab2 = soc.glcdc.k_ra8_glcdc_off_gr2_ab2;
pub const k_ra8_glcdc_off_gr2_ab4 = soc.glcdc.k_ra8_glcdc_off_gr2_ab4;
pub const k_ra8_glcdc_off_gr2_ab5 = soc.glcdc.k_ra8_glcdc_off_gr2_ab5;
pub const k_ra8_glcdc_off_gr2_ab7 = soc.glcdc.k_ra8_glcdc_off_gr2_ab7;
pub const k_ra8_glcdc_off_gr2_ab8 = soc.glcdc.k_ra8_glcdc_off_gr2_ab8;
pub const k_ra8_glcdc_off_gr2_ab9 = soc.glcdc.k_ra8_glcdc_off_gr2_ab9;
pub const k_ra8_glcdc_off_gr2_clut1 = soc.glcdc.k_ra8_glcdc_off_gr2_clut1;
pub const k_ra8_glcdc_off_gr2_en = soc.glcdc.k_ra8_glcdc_off_gr2_en;
pub const k_ra8_glcdc_off_gr2_flm3 = soc.glcdc.k_ra8_glcdc_off_gr2_flm3;
pub const k_ra8_glcdc_off_gr2_flmrd = soc.glcdc.k_ra8_glcdc_off_gr2_flmrd;
pub const k_ra8_glcdc_off_gr2_fmt = soc.glcdc.k_ra8_glcdc_off_gr2_fmt;
pub const k_ra8_glcdc_off_gr2_line = soc.glcdc.k_ra8_glcdc_off_gr2_line;
pub const k_ra8_glcdc_off_gr2_saddr = soc.glcdc.k_ra8_glcdc_off_gr2_saddr;
pub const k_ra8_glcdc_off_gr2_size = soc.glcdc.k_ra8_glcdc_off_gr2_size;
pub const k_ra8_glcdc_off_out_bright1 = soc.glcdc.k_ra8_glcdc_off_out_bright1;
pub const k_ra8_glcdc_off_out_bright2 = soc.glcdc.k_ra8_glcdc_off_out_bright2;
pub const k_ra8_glcdc_off_out_contrast = soc.glcdc.k_ra8_glcdc_off_out_contrast;
pub const k_ra8_glcdc_off_out_gamsw = soc.glcdc.k_ra8_glcdc_off_out_gamsw;
pub const k_ra8_glcdc_off_panel_dtha = soc.glcdc.k_ra8_glcdc_off_panel_dtha;
pub const k_ra8_glcdc_off_sys_cfg = soc.glcdc.k_ra8_glcdc_off_sys_cfg;
pub const k_ra8_glcdc_off_sys_stat = soc.glcdc.k_ra8_glcdc_off_sys_stat;
pub const ra8_glcdc_gam_regs = soc.glcdc.ra8_glcdc_gam_regs;
pub const ra8_glcdc_pixel_fmt_t = soc.glcdc.ra8_glcdc_pixel_fmt_t;
pub const ra8_glcdc_reg32 = soc.glcdc.ra8_glcdc_reg32;

// soc.gpt
pub const ra8_gpt = soc.gpt.ra8_gpt;

// soc.i2c
pub const k_ra8_i2c_icmr1_cks_pos = soc.i2c.k_ra8_i2c_icmr1_cks_pos;
pub const k_ra8_i2c_msk_iccr1_ice = soc.i2c.k_ra8_i2c_msk_iccr1_ice;
pub const k_ra8_i2c_msk_iccr2_bbsy = soc.i2c.k_ra8_i2c_msk_iccr2_bbsy;
pub const k_ra8_i2c_msk_iccr2_rs = soc.i2c.k_ra8_i2c_msk_iccr2_rs;
pub const k_ra8_i2c_msk_iccr2_sp = soc.i2c.k_ra8_i2c_msk_iccr2_sp;
pub const k_ra8_i2c_msk_icfer_fmpe = soc.i2c.k_ra8_i2c_msk_icfer_fmpe;
pub const k_ra8_i2c_msk_icsr2_al = soc.i2c.k_ra8_i2c_msk_icsr2_al;
pub const k_ra8_i2c_msk_icsr2_nackf = soc.i2c.k_ra8_i2c_msk_icsr2_nackf;
pub const k_ra8_i2c_msk_icsr2_rdrf = soc.i2c.k_ra8_i2c_msk_icsr2_rdrf;
pub const k_ra8_i2c_msk_icsr2_tdre = soc.i2c.k_ra8_i2c_msk_icsr2_tdre;
pub const k_ra8_i2c_msk_icsr2_tend = soc.i2c.k_ra8_i2c_msk_icsr2_tend;
pub const r_i2c_regs_t = soc.i2c.r_i2c_regs_t;
pub const ra8_i2c_regs = soc.i2c.ra8_i2c_regs;

// soc.i3c
pub const k_ra8_i3c_ntst_ibiqeff_mask = soc.i3c.k_ra8_i3c_ntst_ibiqeff_mask;
pub const ra8_i3c = soc.i3c.ra8_i3c;

// soc.i3c_i2c
pub const i3c_i2c_regs = soc.i3c_i2c.i3c_i2c_regs;
pub const k_ra8_i3c_i2c_msk_ackctl_acktwp = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ackctl_acktwp;
pub const k_ra8_i3c_i2c_msk_bcst_bfref = soc.i3c_i2c.k_ra8_i3c_i2c_msk_bcst_bfref;
pub const k_ra8_i3c_i2c_msk_bctl_buse = soc.i3c_i2c.k_ra8_i3c_i2c_msk_bctl_buse;
pub const k_ra8_i3c_i2c_msk_bst_nackdf = soc.i3c_i2c.k_ra8_i3c_i2c_msk_bst_nackdf;
pub const k_ra8_i3c_i2c_msk_bst_spcnddf = soc.i3c_i2c.k_ra8_i3c_i2c_msk_bst_spcnddf;
pub const k_ra8_i3c_i2c_msk_cndctl_spcnd = soc.i3c_i2c.k_ra8_i3c_i2c_msk_cndctl_spcnd;
pub const k_ra8_i3c_i2c_msk_cndctl_stcnd = soc.i3c_i2c.k_ra8_i3c_i2c_msk_cndctl_stcnd;
pub const k_ra8_i3c_i2c_msk_ntst_rdbff0 = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_rdbff0;
pub const k_ra8_i3c_i2c_msk_ntst_tdbef0 = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_tdbef0;
pub const r_i3c_i2c_regs_t = soc.i3c_i2c.r_i3c_i2c_regs_t;

// soc.icu
pub const k_ra8_icu_fclksel_pclkb = soc.icu.k_ra8_icu_fclksel_pclkb;
pub const k_ra8_icu_fclksel_pclkb_32 = soc.icu.k_ra8_icu_fclksel_pclkb_32;
pub const k_ra8_icu_fclksel_pclkb_64 = soc.icu.k_ra8_icu_fclksel_pclkb_64;
pub const k_ra8_icu_irqmd_both = soc.icu.k_ra8_icu_irqmd_both;
pub const k_ra8_icu_irqmd_falling = soc.icu.k_ra8_icu_irqmd_falling;
pub const k_ra8_icu_irqmd_rising = soc.icu.k_ra8_icu_irqmd_rising;
pub const k_ra8_ielsr_dtce_mask = soc.icu.k_ra8_ielsr_dtce_mask;
pub const k_ra8_ielsr_iels_mask = soc.icu.k_ra8_ielsr_iels_mask;
pub const k_ra8_ielsr_ir_mask = soc.icu.k_ra8_ielsr_ir_mask;
pub const ra8_icu_fclksel_t = soc.icu.ra8_icu_fclksel_t;
pub const ra8_icu_ielsr = soc.icu.ra8_icu_ielsr;
pub const ra8_icu_irqcr = soc.icu.ra8_icu_irqcr;
pub const ra8_icu_irqmd_t = soc.icu.ra8_icu_irqmd_t;
pub const ra8_icu_nmiclr = soc.icu.ra8_icu_nmiclr;
pub const ra8_icu_nmier = soc.icu.ra8_icu_nmier;
pub const ra8_icu_nmisr = soc.icu.ra8_icu_nmisr;
pub const ra8_icu_wupen0 = soc.icu.ra8_icu_wupen0;
pub const ra8_icu_wupen1 = soc.icu.ra8_icu_wupen1;

// soc.ipc
pub const k_ra8_ipc_attr_shift_ir_base = soc.ipc.k_ra8_ipc_attr_shift_ir_base;
pub const k_ra8_ipc_clr_mask_fclr = soc.ipc.k_ra8_ipc_clr_mask_fclr;
pub const k_ra8_ipc_clr_mask_rclr = soc.ipc.k_ra8_ipc_clr_mask_rclr;
pub const k_ra8_ipc_clr_mask_rst = soc.ipc.k_ra8_ipc_clr_mask_rst;
pub const k_ra8_ipc_core_cpu0 = soc.ipc.k_ra8_ipc_core_cpu0;
pub const k_ra8_ipc_core_cpu1 = soc.ipc.k_ra8_ipc_core_cpu1;
pub const k_ra8_ipc_irq_event_count = soc.ipc.k_ra8_ipc_irq_event_count;
pub const k_ra8_ipc_nmi_mask_bit = soc.ipc.k_ra8_ipc_nmi_mask_bit;
pub const k_ra8_ipc_nmi_stride = soc.ipc.k_ra8_ipc_nmi_stride;
pub const k_ra8_ipc_nmi_unit_count = soc.ipc.k_ra8_ipc_nmi_unit_count;
pub const k_ra8_ipc_sem_count = soc.ipc.k_ra8_ipc_sem_count;
pub const k_ra8_ipc_sem_group_high = soc.ipc.k_ra8_ipc_sem_group_high;
pub const k_ra8_ipc_sem_group_low = soc.ipc.k_ra8_ipc_sem_group_low;
pub const k_ra8_ipc_sem_mask_lock = soc.ipc.k_ra8_ipc_sem_mask_lock;
pub const k_ra8_ipc_sta_mask_ferr = soc.ipc.k_ra8_ipc_sta_mask_ferr;
pub const k_ra8_ipc_sta_mask_full = soc.ipc.k_ra8_ipc_sta_mask_full;
pub const k_ra8_ipc_sta_mask_irq0 = soc.ipc.k_ra8_ipc_sta_mask_irq0;
pub const k_ra8_ipc_sta_mask_irq_all = soc.ipc.k_ra8_ipc_sta_mask_irq_all;
pub const k_ra8_ipc_sta_mask_rdy = soc.ipc.k_ra8_ipc_sta_mask_rdy;
pub const k_ra8_ipc_unit_ipc0 = soc.ipc.k_ra8_ipc_unit_ipc0;
pub const k_ra8_ipc_unit_ipc1 = soc.ipc.k_ra8_ipc_unit_ipc1;
pub const k_ra8_ipcpar_mask_paipcir0 = soc.ipc.k_ra8_ipcpar_mask_paipcir0;
pub const k_ra8_ipcpar_mask_paipcir2 = soc.ipc.k_ra8_ipcpar_mask_paipcir2;
pub const k_ra8_ipcpar_mask_paipcnmi0 = soc.ipc.k_ra8_ipcpar_mask_paipcnmi0;
pub const k_ra8_ipcpar_mask_paipcsem0 = soc.ipc.k_ra8_ipcpar_mask_paipcsem0;
pub const k_ra8_ipcsar_mask_saipcir1 = soc.ipc.k_ra8_ipcsar_mask_saipcir1;
pub const k_ra8_ipcsar_mask_saipcir2 = soc.ipc.k_ra8_ipcsar_mask_saipcir2;
pub const k_ra8_ipcsar_mask_saipcnmi1 = soc.ipc.k_ra8_ipcsar_mask_saipcnmi1;
pub const k_ra8_ipcsar_mask_saipcsem1 = soc.ipc.k_ra8_ipcsar_mask_saipcsem1;
pub const ra8_ipc_channel = soc.ipc.ra8_ipc_channel;
pub const ra8_ipc_core_id_t = soc.ipc.ra8_ipc_core_id_t;
pub const ra8_ipc_ipcpar = soc.ipc.ra8_ipc_ipcpar;
pub const ra8_ipc_ipcsar = soc.ipc.ra8_ipc_ipcsar;
pub const ra8_ipc_nmi = soc.ipc.ra8_ipc_nmi;
pub const ra8_ipc_sem = soc.ipc.ra8_ipc_sem;
pub const ra8_ipc_sem_attr_group_t = soc.ipc.ra8_ipc_sem_attr_group_t;

// soc.iwdt
pub const k_ra8_iwdt_refresh_b = soc.iwdt.k_ra8_iwdt_refresh_b;
pub const r_iwdt_regs_t = soc.iwdt.r_iwdt_regs_t;
pub const ra8_iwdt = soc.iwdt.ra8_iwdt;

// soc.lpm
pub const k_ra8_lpm_dcssmode_128us = soc.lpm.k_ra8_lpm_dcssmode_128us;
pub const k_ra8_lpm_dcssmode_256us = soc.lpm.k_ra8_lpm_dcssmode_256us;
pub const k_ra8_lpm_dpsbycr_dcssmode_shift = soc.lpm.k_ra8_lpm_dpsbycr_dcssmode_shift;
pub const k_ra8_lpm_dpsbycr_iokeep_mask = soc.lpm.k_ra8_lpm_dpsbycr_iokeep_mask;
pub const k_ra8_lpm_dpsbycr_off = soc.lpm.k_ra8_lpm_dpsbycr_off;
pub const k_ra8_lpm_dpsbycr_reset_val = soc.lpm.k_ra8_lpm_dpsbycr_reset_val;
pub const k_ra8_lpm_dpsiegr0_off = soc.lpm.k_ra8_lpm_dpsiegr0_off;
pub const k_ra8_lpm_dpsiegr1_off = soc.lpm.k_ra8_lpm_dpsiegr1_off;
pub const k_ra8_lpm_dpsiegr2_off = soc.lpm.k_ra8_lpm_dpsiegr2_off;
pub const k_ra8_lpm_dpsier0_off = soc.lpm.k_ra8_lpm_dpsier0_off;
pub const k_ra8_lpm_dpsier1_off = soc.lpm.k_ra8_lpm_dpsier1_off;
pub const k_ra8_lpm_dpsier2_drtcaie_mask = soc.lpm.k_ra8_lpm_dpsier2_drtcaie_mask;
pub const k_ra8_lpm_dpsier2_off = soc.lpm.k_ra8_lpm_dpsier2_off;
pub const k_ra8_lpm_dpsier3_diwdtie_mask = soc.lpm.k_ra8_lpm_dpsier3_diwdtie_mask;
pub const k_ra8_lpm_dpsier3_dulpt0ie_mask = soc.lpm.k_ra8_lpm_dpsier3_dulpt0ie_mask;
pub const k_ra8_lpm_dpsier3_dusbfsie_mask = soc.lpm.k_ra8_lpm_dpsier3_dusbfsie_mask;
pub const k_ra8_lpm_dpsier3_off = soc.lpm.k_ra8_lpm_dpsier3_off;
pub const k_ra8_lpm_dpsier_idx_0 = soc.lpm.k_ra8_lpm_dpsier_idx_0;
pub const k_ra8_lpm_dpsier_idx_1 = soc.lpm.k_ra8_lpm_dpsier_idx_1;
pub const k_ra8_lpm_dpsier_idx_2 = soc.lpm.k_ra8_lpm_dpsier_idx_2;
pub const k_ra8_lpm_dpsier_idx_3 = soc.lpm.k_ra8_lpm_dpsier_idx_3;
pub const k_ra8_lpm_dpsifr0_off = soc.lpm.k_ra8_lpm_dpsifr0_off;
pub const k_ra8_lpm_dpsifr3_off = soc.lpm.k_ra8_lpm_dpsifr3_off;
pub const k_ra8_lpm_hocoldocr_off = soc.lpm.k_ra8_lpm_hocoldocr_off;
pub const k_ra8_lpm_ldo_disabled = soc.lpm.k_ra8_lpm_ldo_disabled;
pub const k_ra8_lpm_ldo_retained = soc.lpm.k_ra8_lpm_ldo_retained;
pub const k_ra8_lpm_ldocr_skeep_mask = soc.lpm.k_ra8_lpm_ldocr_skeep_mask;
pub const k_ra8_lpm_lococr_off = soc.lpm.k_ra8_lpm_lococr_off;
pub const k_ra8_lpm_lpscr_off = soc.lpm.k_ra8_lpm_lpscr_off;
pub const k_ra8_lpm_opccr_off = soc.lpm.k_ra8_lpm_opccr_off;
pub const k_ra8_lpm_opccr_opcmtsf_msk = soc.lpm.k_ra8_lpm_opccr_opcmtsf_msk;
pub const k_ra8_lpm_pdctr_pdcsf_mask = soc.lpm.k_ra8_lpm_pdctr_pdcsf_mask;
pub const k_ra8_lpm_pdctr_pdpgsf_mask = soc.lpm.k_ra8_lpm_pdctr_pdpgsf_mask;
pub const k_ra8_lpm_pdctrgd_off = soc.lpm.k_ra8_lpm_pdctrgd_off;
pub const k_ra8_lpm_pdramscr0_all_keep = soc.lpm.k_ra8_lpm_pdramscr0_all_keep;
pub const k_ra8_lpm_pdramscr0_off = soc.lpm.k_ra8_lpm_pdramscr0_off;
pub const k_ra8_lpm_pdramscr0_sram1_keep = soc.lpm.k_ra8_lpm_pdramscr0_sram1_keep;
pub const k_ra8_lpm_pdramscr1_off = soc.lpm.k_ra8_lpm_pdramscr1_off;
pub const k_ra8_lpm_pdramscr1_rkeep0_mask = soc.lpm.k_ra8_lpm_pdramscr1_rkeep0_mask;
pub const k_ra8_lpm_pdramscr1_rkeep1_mask = soc.lpm.k_ra8_lpm_pdramscr1_rkeep1_mask;
pub const k_ra8_lpm_pll1ldocr_off = soc.lpm.k_ra8_lpm_pll1ldocr_off;
pub const k_ra8_lpm_pll2ldocr_off = soc.lpm.k_ra8_lpm_pll2ldocr_off;
pub const k_ra8_lpm_prcr_key = soc.lpm.k_ra8_lpm_prcr_key;
pub const k_ra8_lpm_prcr_off = soc.lpm.k_ra8_lpm_prcr_off;
pub const k_ra8_lpm_prcr_prc1_msk = soc.lpm.k_ra8_lpm_prcr_prc1_msk;
pub const k_ra8_lpm_sbycr_off = soc.lpm.k_ra8_lpm_sbycr_off;
pub const k_ra8_lpm_sbycr_ope_mask = soc.lpm.k_ra8_lpm_sbycr_ope_mask;
pub const k_ra8_lpm_sbycr_reset_val = soc.lpm.k_ra8_lpm_sbycr_reset_val;
pub const k_ra8_lpm_scb_scr_sleepdeep = soc.lpm.k_ra8_lpm_scb_scr_sleepdeep;
pub const k_ra8_lpm_ss2lp_default = soc.lpm.k_ra8_lpm_ss2lp_default;
pub const k_ra8_lpm_ss2lp_low = soc.lpm.k_ra8_lpm_ss2lp_low;
pub const k_ra8_lpm_sscr1_off = soc.lpm.k_ra8_lpm_sscr1_off;
pub const k_ra8_lpm_sscr1_ss2fr_mask = soc.lpm.k_ra8_lpm_sscr1_ss2fr_mask;
pub const k_ra8_lpm_sscr1_ss2lp_shift = soc.lpm.k_ra8_lpm_sscr1_ss2lp_shift;
pub const k_ra8_lpm_wupen0_acmphs0 = soc.lpm.k_ra8_lpm_wupen0_acmphs0;
pub const k_ra8_lpm_wupen0_irq3 = soc.lpm.k_ra8_lpm_wupen0_irq3;
pub const k_ra8_lpm_wupen0_off = soc.lpm.k_ra8_lpm_wupen0_off;
pub const k_ra8_lpm_wupen0_rtcalm = soc.lpm.k_ra8_lpm_wupen0_rtcalm;
pub const k_ra8_lpm_wupen1_i3c0 = soc.lpm.k_ra8_lpm_wupen1_i3c0;
pub const k_ra8_lpm_wupen1_off = soc.lpm.k_ra8_lpm_wupen1_off;
pub const k_ra8_lpm_wupen1_ulpt0u = soc.lpm.k_ra8_lpm_wupen1_ulpt0u;
pub const k_ra8_lpm_wupen1_ulpt1u = soc.lpm.k_ra8_lpm_wupen1_ulpt1u;
pub const k_ra8_sleep_mode_deep_sleep = soc.lpm.k_ra8_sleep_mode_deep_sleep;
pub const k_ra8_sleep_mode_deep_standby_1 = soc.lpm.k_ra8_sleep_mode_deep_standby_1;
pub const k_ra8_sleep_mode_deep_standby_2 = soc.lpm.k_ra8_sleep_mode_deep_standby_2;
pub const k_ra8_sleep_mode_deep_standby_3 = soc.lpm.k_ra8_sleep_mode_deep_standby_3;
pub const k_ra8_sleep_mode_sleep = soc.lpm.k_ra8_sleep_mode_sleep;
pub const k_ra8_sleep_mode_software_std = soc.lpm.k_ra8_sleep_mode_software_std;
pub const ra8_lpm_dcssmode_t = soc.lpm.ra8_lpm_dcssmode_t;
pub const ra8_lpm_dpsier_idx_t = soc.lpm.ra8_lpm_dpsier_idx_t;
pub const ra8_lpm_icu_reg32 = soc.lpm.ra8_lpm_icu_reg32;
pub const ra8_lpm_ldo_state_t = soc.lpm.ra8_lpm_ldo_state_t;
pub const ra8_lpm_scb_scr = soc.lpm.ra8_lpm_scb_scr;
pub const ra8_lpm_sscr1_ss2lp_t = soc.lpm.ra8_lpm_sscr1_ss2lp_t;
pub const ra8_lpm_sysc_reg16 = soc.lpm.ra8_lpm_sysc_reg16;
pub const ra8_lpm_sysc_reg8 = soc.lpm.ra8_lpm_sysc_reg8;
pub const ra8_sleep_mode_t = soc.lpm.ra8_sleep_mode_t;

// soc.mipi_csi
pub const k_ra8_mipi_csi_dlie_all_mask = soc.mipi_csi.k_ra8_mipi_csi_dlie_all_mask;
pub const k_ra8_mipi_csi_dlie_eshe_mask = soc.mipi_csi.k_ra8_mipi_csi_dlie_eshe_mask;
pub const k_ra8_mipi_csi_dlie_esse_mask = soc.mipi_csi.k_ra8_mipi_csi_dlie_esse_mask;
pub const k_ra8_mipi_csi_dlsc_all_mask = soc.mipi_csi.k_ra8_mipi_csi_dlsc_all_mask;
pub const k_ra8_mipi_csi_dlsc_eshc_mask = soc.mipi_csi.k_ra8_mipi_csi_dlsc_eshc_mask;
pub const k_ra8_mipi_csi_dlst_esh_mask = soc.mipi_csi.k_ra8_mipi_csi_dlst_esh_mask;
pub const k_ra8_mipi_csi_dlst_ess_mask = soc.mipi_csi.k_ra8_mipi_csi_dlst_ess_mask;
pub const k_ra8_mipi_csi_dteh_rgb888_mask = soc.mipi_csi.k_ra8_mipi_csi_dteh_rgb888_mask;
pub const k_ra8_mipi_csi_dtel_yuv422_8_mask = soc.mipi_csi.k_ra8_mipi_csi_dtel_yuv422_8_mask;
pub const k_ra8_mipi_csi_emct_eotpen_mask = soc.mipi_csi.k_ra8_mipi_csi_emct_eotpen_mask;
pub const k_ra8_mipi_csi_emct_vlsien_mask = soc.mipi_csi.k_ra8_mipi_csi_emct_vlsien_mask;
pub const k_ra8_mipi_csi_emct_vlsien_shift = soc.mipi_csi.k_ra8_mipi_csi_emct_vlsien_shift;
pub const k_ra8_mipi_csi_epct_epden_mask = soc.mipi_csi.k_ra8_mipi_csi_epct_epden_mask;
pub const k_ra8_mipi_csi_epct_epdop_mask = soc.mipi_csi.k_ra8_mipi_csi_epct_epdop_mask;
pub const k_ra8_mipi_csi_epct_slp_mask = soc.mipi_csi.k_ra8_mipi_csi_epct_slp_mask;
pub const k_ra8_mipi_csi_epct_ssp_mask = soc.mipi_csi.k_ra8_mipi_csi_epct_ssp_mask;
pub const k_ra8_mipi_csi_gsct_gfif_mask = soc.mipi_csi.k_ra8_mipi_csi_gsct_gfif_mask;
pub const k_ra8_mipi_csi_gsct_shth_mask = soc.mipi_csi.k_ra8_mipi_csi_gsct_shth_mask;
pub const k_ra8_mipi_csi_gsie_all_mask = soc.mipi_csi.k_ra8_mipi_csi_gsie_all_mask;
pub const k_ra8_mipi_csi_gsie_gnee_mask = soc.mipi_csi.k_ra8_mipi_csi_gsie_gnee_mask;
pub const k_ra8_mipi_csi_gsiu_finc_mask = soc.mipi_csi.k_ra8_mipi_csi_gsiu_finc_mask;
pub const k_ra8_mipi_csi_gsiu_gfen_mask = soc.mipi_csi.k_ra8_mipi_csi_gsiu_gfen_mask;
pub const k_ra8_mipi_csi_gssc_govc_mask = soc.mipi_csi.k_ra8_mipi_csi_gssc_govc_mask;
pub const k_ra8_mipi_csi_gsst_gcd_mask = soc.mipi_csi.k_ra8_mipi_csi_gsst_gcd_mask;
pub const k_ra8_mipi_csi_gsst_gne_mask = soc.mipi_csi.k_ra8_mipi_csi_gsst_gne_mask;
pub const k_ra8_mipi_csi_gsst_gov_mask = soc.mipi_csi.k_ra8_mipi_csi_gsst_gov_mask;
pub const k_ra8_mipi_csi_gsst_pnum_shift = soc.mipi_csi.k_ra8_mipi_csi_gsst_pnum_shift;
pub const k_ra8_mipi_csi_mct0_eccv13_mask = soc.mipi_csi.k_ra8_mipi_csi_mct0_eccv13_mask;
pub const k_ra8_mipi_csi_mct0_edmd_mask = soc.mipi_csi.k_ra8_mipi_csi_mct0_edmd_mask;
pub const k_ra8_mipi_csi_mct0_grmd_mask = soc.mipi_csi.k_ra8_mipi_csi_mct0_grmd_mask;
pub const k_ra8_mipi_csi_mct0_lfsren_mask = soc.mipi_csi.k_ra8_mipi_csi_mct0_lfsren_mask;
pub const k_ra8_mipi_csi_mct0_rvmd_mask = soc.mipi_csi.k_ra8_mipi_csi_mct0_rvmd_mask;
pub const k_ra8_mipi_csi_mct0_vdln_mask = soc.mipi_csi.k_ra8_mipi_csi_mct0_vdln_mask;
pub const k_ra8_mipi_csi_mct0_zlmd_mask = soc.mipi_csi.k_ra8_mipi_csi_mct0_zlmd_mask;
pub const k_ra8_mipi_csi_mct3_rxen_mask = soc.mipi_csi.k_ra8_mipi_csi_mct3_rxen_mask;
pub const k_ra8_mipi_csi_mist_dl0s_mask = soc.mipi_csi.k_ra8_mipi_csi_mist_dl0s_mask;
pub const k_ra8_mipi_csi_mist_dl1s_mask = soc.mipi_csi.k_ra8_mipi_csi_mist_dl1s_mask;
pub const k_ra8_mipi_csi_mist_rxs_mask = soc.mipi_csi.k_ra8_mipi_csi_mist_rxs_mask;
pub const k_ra8_mipi_csi_mist_vc_shift = soc.mipi_csi.k_ra8_mipi_csi_mist_vc_shift;
pub const k_ra8_mipi_csi_off_dlie0 = soc.mipi_csi.k_ra8_mipi_csi_off_dlie0;
pub const k_ra8_mipi_csi_off_dlie1 = soc.mipi_csi.k_ra8_mipi_csi_off_dlie1;
pub const k_ra8_mipi_csi_off_dlsc0 = soc.mipi_csi.k_ra8_mipi_csi_off_dlsc0;
pub const k_ra8_mipi_csi_off_dlst0 = soc.mipi_csi.k_ra8_mipi_csi_off_dlst0;
pub const k_ra8_mipi_csi_off_dlst1 = soc.mipi_csi.k_ra8_mipi_csi_off_dlst1;
pub const k_ra8_mipi_csi_off_dteh = soc.mipi_csi.k_ra8_mipi_csi_off_dteh;
pub const k_ra8_mipi_csi_off_dtel = soc.mipi_csi.k_ra8_mipi_csi_off_dtel;
pub const k_ra8_mipi_csi_off_emct = soc.mipi_csi.k_ra8_mipi_csi_off_emct;
pub const k_ra8_mipi_csi_off_epct = soc.mipi_csi.k_ra8_mipi_csi_off_epct;
pub const k_ra8_mipi_csi_off_gsct = soc.mipi_csi.k_ra8_mipi_csi_off_gsct;
pub const k_ra8_mipi_csi_off_gsht = soc.mipi_csi.k_ra8_mipi_csi_off_gsht;
pub const k_ra8_mipi_csi_off_gsie = soc.mipi_csi.k_ra8_mipi_csi_off_gsie;
pub const k_ra8_mipi_csi_off_gsiu = soc.mipi_csi.k_ra8_mipi_csi_off_gsiu;
pub const k_ra8_mipi_csi_off_gssc = soc.mipi_csi.k_ra8_mipi_csi_off_gssc;
pub const k_ra8_mipi_csi_off_gsst = soc.mipi_csi.k_ra8_mipi_csi_off_gsst;
pub const k_ra8_mipi_csi_off_mcg = soc.mipi_csi.k_ra8_mipi_csi_off_mcg;
pub const k_ra8_mipi_csi_off_mct0 = soc.mipi_csi.k_ra8_mipi_csi_off_mct0;
pub const k_ra8_mipi_csi_off_mct2 = soc.mipi_csi.k_ra8_mipi_csi_off_mct2;
pub const k_ra8_mipi_csi_off_mct3 = soc.mipi_csi.k_ra8_mipi_csi_off_mct3;
pub const k_ra8_mipi_csi_off_mist = soc.mipi_csi.k_ra8_mipi_csi_off_mist;
pub const k_ra8_mipi_csi_off_pmie = soc.mipi_csi.k_ra8_mipi_csi_off_pmie;
pub const k_ra8_mipi_csi_off_pmsc = soc.mipi_csi.k_ra8_mipi_csi_off_pmsc;
pub const k_ra8_mipi_csi_off_pmst = soc.mipi_csi.k_ra8_mipi_csi_off_pmst;
pub const k_ra8_mipi_csi_off_rtct = soc.mipi_csi.k_ra8_mipi_csi_off_rtct;
pub const k_ra8_mipi_csi_off_rtst = soc.mipi_csi.k_ra8_mipi_csi_off_rtst;
pub const k_ra8_mipi_csi_off_rxie = soc.mipi_csi.k_ra8_mipi_csi_off_rxie;
pub const k_ra8_mipi_csi_off_rxsc = soc.mipi_csi.k_ra8_mipi_csi_off_rxsc;
pub const k_ra8_mipi_csi_off_rxst = soc.mipi_csi.k_ra8_mipi_csi_off_rxst;
pub const k_ra8_mipi_csi_off_vcie0 = soc.mipi_csi.k_ra8_mipi_csi_off_vcie0;
pub const k_ra8_mipi_csi_off_vcsc0 = soc.mipi_csi.k_ra8_mipi_csi_off_vcsc0;
pub const k_ra8_mipi_csi_off_vcst0 = soc.mipi_csi.k_ra8_mipi_csi_off_vcst0;
pub const k_ra8_mipi_csi_pmie_all_mask = soc.mipi_csi.k_ra8_mipi_csi_pmie_all_mask;
pub const k_ra8_mipi_csi_pmie_dsxe_mask = soc.mipi_csi.k_ra8_mipi_csi_pmie_dsxe_mask;
pub const k_ra8_mipi_csi_pmsc_all_mask = soc.mipi_csi.k_ra8_mipi_csi_pmsc_all_mask;
pub const k_ra8_mipi_csi_pmst_w1c_mask = soc.mipi_csi.k_ra8_mipi_csi_pmst_w1c_mask;
pub const k_ra8_mipi_csi_rtct_vsrst_mask = soc.mipi_csi.k_ra8_mipi_csi_rtct_vsrst_mask;
pub const k_ra8_mipi_csi_rtst_vsrsts_mask = soc.mipi_csi.k_ra8_mipi_csi_rtst_vsrsts_mask;
pub const k_ra8_mipi_csi_rxie_ractdete_mask = soc.mipi_csi.k_ra8_mipi_csi_rxie_ractdete_mask;
pub const k_ra8_mipi_csi_rxsc_ractdetc_mask = soc.mipi_csi.k_ra8_mipi_csi_rxsc_ractdetc_mask;
pub const k_ra8_mipi_csi_vcst_crc_mask = soc.mipi_csi.k_ra8_mipi_csi_vcst_crc_mask;
pub const k_ra8_mipi_csi_vcst_ecc_mask = soc.mipi_csi.k_ra8_mipi_csi_vcst_ecc_mask;
pub const k_ra8_mipi_csi_vcst_fsr_mask = soc.mipi_csi.k_ra8_mipi_csi_vcst_fsr_mask;
pub const k_ra8_mipi_csi_vcst_lsr_mask = soc.mipi_csi.k_ra8_mipi_csi_vcst_lsr_mask;
pub const k_ra8_mipi_csi_vcst_mlf_mask = soc.mipi_csi.k_ra8_mipi_csi_vcst_mlf_mask;
pub const k_ra8_mipi_csi_vlsien_fixed = soc.mipi_csi.k_ra8_mipi_csi_vlsien_fixed;
pub const k_ra8_mipi_csi_vlsien_x1 = soc.mipi_csi.k_ra8_mipi_csi_vlsien_x1;
pub const k_ra8_mipi_csi_vlsien_x2 = soc.mipi_csi.k_ra8_mipi_csi_vlsien_x2;
pub const k_ra8_mipi_csi_vlsien_x4 = soc.mipi_csi.k_ra8_mipi_csi_vlsien_x4;
pub const ra8_mipi_csi_reg32 = soc.mipi_csi.ra8_mipi_csi_reg32;
pub const ra8_mipi_csi_vc_off = soc.mipi_csi.ra8_mipi_csi_vc_off;
pub const ra8_mipi_csi_vlsien_t = soc.mipi_csi.ra8_mipi_csi_vlsien_t;

// soc.mipi_dsi
pub const k_ra8_mipi_dsi_bta_none = soc.mipi_dsi.k_ra8_mipi_dsi_bta_none;
pub const k_ra8_mipi_dsi_bta_read = soc.mipi_dsi.k_ra8_mipi_dsi_bta_read;
pub const k_ra8_mipi_dsi_dsc0a_shift_bta = soc.mipi_dsi.k_ra8_mipi_dsi_dsc0a_shift_bta;
pub const k_ra8_mipi_dsi_dsc0c_actcode_shift = soc.mipi_dsi.k_ra8_mipi_dsi_dsc0c_actcode_shift;
pub const k_ra8_mipi_dsi_dsc0c_auxop = soc.mipi_dsi.k_ra8_mipi_dsi_dsc0c_auxop;
pub const k_ra8_mipi_dsi_ferrsr_clear_all = soc.mipi_dsi.k_ra8_mipi_dsi_ferrsr_clear_all;
pub const k_ra8_mipi_dsi_ferrsr_htxto = soc.mipi_dsi.k_ra8_mipi_dsi_ferrsr_htxto;
pub const k_ra8_mipi_dsi_isr_ferr = soc.mipi_dsi.k_ra8_mipi_dsi_isr_ferr;
pub const k_ra8_mipi_dsi_isr_ppi = soc.mipi_dsi.k_ra8_mipi_dsi_isr_ppi;
pub const k_ra8_mipi_dsi_isr_rcv = soc.mipi_dsi.k_ra8_mipi_dsi_isr_rcv;
pub const k_ra8_mipi_dsi_isr_sq0 = soc.mipi_dsi.k_ra8_mipi_dsi_isr_sq0;
pub const k_ra8_mipi_dsi_isr_sq1 = soc.mipi_dsi.k_ra8_mipi_dsi_isr_sq1;
pub const k_ra8_mipi_dsi_isr_vm = soc.mipi_dsi.k_ra8_mipi_dsi_isr_vm;
pub const k_ra8_mipi_dsi_link_sq0run = soc.mipi_dsi.k_ra8_mipi_dsi_link_sq0run;
pub const k_ra8_mipi_dsi_link_vrun = soc.mipi_dsi.k_ra8_mipi_dsi_link_vrun;
pub const k_ra8_mipi_dsi_payload_max = soc.mipi_dsi.k_ra8_mipi_dsi_payload_max;
pub const k_ra8_mipi_dsi_plsr_clear_all = soc.mipi_dsi.k_ra8_mipi_dsi_plsr_clear_all;
pub const k_ra8_mipi_dsi_plsr_clulpent = soc.mipi_dsi.k_ra8_mipi_dsi_plsr_clulpent;
pub const k_ra8_mipi_dsi_rxrss_rxsuc = soc.mipi_dsi.k_ra8_mipi_dsi_rxrss_rxsuc;
pub const k_ra8_mipi_dsi_rxrssr_slt1vld = soc.mipi_dsi.k_ra8_mipi_dsi_rxrssr_slt1vld;
pub const k_ra8_mipi_dsi_rxrssr_slt2vld = soc.mipi_dsi.k_ra8_mipi_dsi_rxrssr_slt2vld;
pub const k_ra8_mipi_dsi_rxrssr_slt3vld = soc.mipi_dsi.k_ra8_mipi_dsi_rxrssr_slt3vld;
pub const k_ra8_mipi_dsi_rxsr_btarend = soc.mipi_dsi.k_ra8_mipi_dsi_rxsr_btarend;
pub const k_ra8_mipi_dsi_rxsr_clear_all = soc.mipi_dsi.k_ra8_mipi_dsi_rxsr_clear_all;
pub const k_ra8_mipi_dsi_sqch_aactfin = soc.mipi_dsi.k_ra8_mipi_dsi_sqch_aactfin;
pub const k_ra8_mipi_dsi_sqch_chsel = soc.mipi_dsi.k_ra8_mipi_dsi_sqch_chsel;
pub const k_ra8_mipi_dsi_sqch_clear_all = soc.mipi_dsi.k_ra8_mipi_dsi_sqch_clear_all;
pub const k_ra8_mipi_dsi_sqch_start = soc.mipi_dsi.k_ra8_mipi_dsi_sqch_start;
pub const k_ra8_mipi_dsi_txset_clen = soc.mipi_dsi.k_ra8_mipi_dsi_txset_clen;
pub const k_ra8_mipi_dsi_txset_dlen = soc.mipi_dsi.k_ra8_mipi_dsi_txset_dlen;
pub const k_ra8_mipi_dsi_txset_lane2 = soc.mipi_dsi.k_ra8_mipi_dsi_txset_lane2;
pub const k_ra8_mipi_dsi_ulpscr_clent = soc.mipi_dsi.k_ra8_mipi_dsi_ulpscr_clent;
pub const k_ra8_mipi_dsi_ulpscr_clexit = soc.mipi_dsi.k_ra8_mipi_dsi_ulpscr_clexit;
pub const k_ra8_mipi_dsi_ulpscr_dlent = soc.mipi_dsi.k_ra8_mipi_dsi_ulpscr_dlent;
pub const k_ra8_mipi_dsi_ulpscr_dlexit = soc.mipi_dsi.k_ra8_mipi_dsi_ulpscr_dlexit;
pub const k_ra8_mipi_dsi_vmset0_hbpnolp = soc.mipi_dsi.k_ra8_mipi_dsi_vmset0_hbpnolp;
pub const k_ra8_mipi_dsi_vmset0_hfpnolp = soc.mipi_dsi.k_ra8_mipi_dsi_vmset0_hfpnolp;
pub const k_ra8_mipi_dsi_vmset0_hsanolp = soc.mipi_dsi.k_ra8_mipi_dsi_vmset0_hsanolp;
pub const k_ra8_mipi_dsi_vmset0_vstart = soc.mipi_dsi.k_ra8_mipi_dsi_vmset0_vstart;
pub const k_ra8_mipi_dsi_vmsr_vbufovf = soc.mipi_dsi.k_ra8_mipi_dsi_vmsr_vbufovf;
pub const k_ra8_mipi_dsi_vmsr_vbufudf = soc.mipi_dsi.k_ra8_mipi_dsi_vmsr_vbufudf;
pub const k_ra8_mipi_dsi_vmsr_virdy = soc.mipi_dsi.k_ra8_mipi_dsi_vmsr_virdy;
pub const ra8_mipi_dsi = soc.mipi_dsi.ra8_mipi_dsi;
pub const ra8_mipi_dsi_bta_t = soc.mipi_dsi.ra8_mipi_dsi_bta_t;

// soc.mrms
pub const k_ra8_mrcpfb_disable = soc.mrms.k_ra8_mrcpfb_disable;
pub const k_ra8_mrcpfb_enable = soc.mrms.k_ra8_mrcpfb_enable;
pub const ra8_mrms_mrcfreq = soc.mrms.ra8_mrms_mrcfreq;
pub const ra8_mrms_mrcpfb = soc.mrms.ra8_mrms_mrcpfb;
pub const ra8_mrms_mrefreq = soc.mrms.ra8_mrms_mrefreq;

// soc.mstp
pub const k_ra8_mstp_dmac0_dtc0 = soc.mstp.k_ra8_mstp_dmac0_dtc0;
pub const k_ra8_mstp_ethphyclk = soc.mstp.k_ra8_mstp_ethphyclk;
pub const k_ra8_mstp_gpt0 = soc.mstp.k_ra8_mstp_gpt0;
pub const k_ra8_mstp_gpt1 = soc.mstp.k_ra8_mstp_gpt1;
pub const k_ra8_mstp_gpt2 = soc.mstp.k_ra8_mstp_gpt2;
pub const k_ra8_mstp_i3c = soc.mstp.k_ra8_mstp_i3c;
pub const ra8_mstp = soc.mstp.ra8_mstp;

// soc.pfs
pub const k_ra8_pfs_bit_psel0 = soc.pfs.k_ra8_pfs_bit_psel0;
pub const k_ra8_pfs_mask_pcr = soc.pfs.k_ra8_pfs_mask_pcr;
pub const k_ra8_pfs_mask_pdr = soc.pfs.k_ra8_pfs_mask_pdr;
pub const k_ra8_pfs_mask_pmr = soc.pfs.k_ra8_pfs_mask_pmr;
pub const k_ra8_pfs_mask_podr = soc.pfs.k_ra8_pfs_mask_podr;
pub const ra8_pfs_dscr_t = soc.pfs.ra8_pfs_dscr_t;
pub const ra8_pfs_pmn = soc.pfs.ra8_pfs_pmn;

// soc.port
pub const k_ra8_pcntr_high_half_shift = soc.port.k_ra8_pcntr_high_half_shift;
pub const ra8_port = soc.port.ra8_port;

// soc.sram
pub const k_ra8_sram_wtsc_wten = soc.sram.k_ra8_sram_wtsc_wten;
pub const ra8_sram_regs = soc.sram.ra8_sram_regs;

// soc.system
pub const k_ra8_eswckcr_bit_sreq = soc.system.k_ra8_eswckcr_bit_sreq;
pub const k_ra8_eswckcr_mask_sel = soc.system.k_ra8_eswckcr_mask_sel;
pub const k_ra8_eswcksel_pll1p = soc.system.k_ra8_eswcksel_pll1p;
pub const k_ra8_oscsf_bit_hocosf = soc.system.k_ra8_oscsf_bit_hocosf;
pub const k_ra8_oscsf_bit_moscsf = soc.system.k_ra8_oscsf_bit_moscsf;
pub const k_ra8_oscsf_bit_pll2sf = soc.system.k_ra8_oscsf_bit_pll2sf;
pub const k_ra8_usbckcr_bit_srdy = soc.system.k_ra8_usbckcr_bit_srdy;
pub const k_ra8_usbckcr_bit_sreq = soc.system.k_ra8_usbckcr_bit_sreq;
pub const ra8_sys_canfdckcr = soc.system.ra8_sys_canfdckcr;
pub const ra8_sys_eswckcr = soc.system.ra8_sys_eswckcr;
pub const ra8_sys_eswckdivcr = soc.system.ra8_sys_eswckdivcr;
pub const ra8_sys_eswpckcr = soc.system.ra8_sys_eswpckcr;
pub const ra8_sys_eswpckdivcr = soc.system.ra8_sys_eswpckdivcr;
pub const ra8_sys_hococr = soc.system.ra8_sys_hococr;
pub const ra8_sys_oscsf = soc.system.ra8_sys_oscsf;
pub const ra8_sys_pdctreswm = soc.system.ra8_sys_pdctreswm;
pub const ra8_sys_scickcr = soc.system.ra8_sys_scickcr;
pub const ra8_sys_vscr = soc.system.ra8_sys_vscr;

// soc.tsn
pub const k_ra8_tsn_cal_base_addr = soc.tsn.k_ra8_tsn_cal_base_addr;
pub const r_tsn_cal_regs_t = soc.tsn.r_tsn_cal_regs_t;

// soc.ulpt
pub const ra8_ulpt = soc.ulpt.ra8_ulpt;

// ---- ra8_adc.h -------------------------------------------------------------
pub const ra8_adc_resolution_t = u8;
pub const k_ra8_adc_res_16bit: ra8_adc_resolution_t = 0;
pub const k_ra8_adc_res_14bit: ra8_adc_resolution_t = 1;
pub const k_ra8_adc_res_12bit: ra8_adc_resolution_t = 2;
pub const k_ra8_adc_res_10bit: ra8_adc_resolution_t = 3;

pub const ra8_adc_trigger_t = u8;
pub const k_ra8_adc_trig_software: ra8_adc_trigger_t = 0;
pub const k_ra8_adc_trig_external: ra8_adc_trigger_t = 1;
pub const k_ra8_adc_trig_elc: ra8_adc_trigger_t = 2;

pub const ra8_adc_cfg_t = extern struct {
    resolution: ra8_adc_resolution_t = 0,
    trigger: ra8_adc_trigger_t = 0,
    right_aligned: bool = false,
    scan_mode: bool = false,
};

pub const ra8_adc_status_mask_t = u16;
pub const k_ra8_adc_status_none: ra8_adc_status_mask_t = 0x0000;
pub const k_ra8_adc_status_busy: ra8_adc_status_mask_t = 0x8000;
pub const k_ra8_adc_status_ie: ra8_adc_status_mask_t = 0x1000;

pub const ra8_adc_complete_fn_t = ?*const fn (?*anyopaque, u16) callconv(.c) void;

pub const ra8_adc_trigger_src_t = u8;
pub const k_ra8_adc_trig_src_software: ra8_adc_trigger_src_t = 0;
pub const k_ra8_adc_trig_src_elc: ra8_adc_trigger_src_t = 1;
pub const k_ra8_adc_trig_src_gpt: ra8_adc_trigger_src_t = 2;
pub const k_ra8_adc_trig_src_pin: ra8_adc_trigger_src_t = 3;

pub const ra8_adc_priority_t = u8;
pub const k_ra8_adc_priority_low: ra8_adc_priority_t = 0;
pub const k_ra8_adc_priority_high: ra8_adc_priority_t = 1;

pub const ra8_adc_oversample_t = u8;
pub const k_ra8_adc_oversample_off: ra8_adc_oversample_t = 0;
pub const k_ra8_adc_oversample_4x: ra8_adc_oversample_t = 1;
pub const k_ra8_adc_oversample_16x: ra8_adc_oversample_t = 2;
pub const k_ra8_adc_oversample_64x: ra8_adc_oversample_t = 3;

pub const ra8_adc_scan_group_caps_t = u8;
pub const k_ra8_adc_scan_group_max_channels: ra8_adc_scan_group_caps_t = 8;

pub const ra8_adc_scan_group_cfg_t = extern struct {
    num_channels: u8 = 0,
    channels: [k_ra8_adc_scan_group_max_channels]u8 = @splat(0),
    trigger: ra8_adc_trigger_src_t = 0,
    priority: ra8_adc_priority_t = 0,
};

pub const ra8_adc_selfdiag_mode_t = u8;
pub const k_ra8_adc_selfdiag_mode_1: ra8_adc_selfdiag_mode_t = 1;
pub const k_ra8_adc_selfdiag_mode_2: ra8_adc_selfdiag_mode_t = 2;
pub const k_ra8_adc_selfdiag_mode_3: ra8_adc_selfdiag_mode_t = 3;

pub const ra8_adc_internal_chan_t = u8;
pub const k_ra8_adc_chan_temperature: ra8_adc_internal_chan_t = 0x64;
pub const k_ra8_adc_chan_int_ref_volt: ra8_adc_internal_chan_t = 0x65;

pub extern fn ra8_adc_init() callconv(.c) ra8_err_t;
pub extern fn ra8_adc_init_configured(cfg: ?*const ra8_adc_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_adc_read_channel(channel: u8, out_raw: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_set_resolution(resolution: ra8_adc_resolution_t) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_get_status(out_mask: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_clear_status() callconv(.c) ra8_err_t;
pub extern fn ra8_adc_attach_handler(fn_cb: ra8_adc_complete_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_adc_exit_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_adc_dispatch_cnv_end(channel: u8) callconv(.c) void;
pub extern fn ra8_adc_configure_scan_group(group: u8, cfg: ?*const ra8_adc_scan_group_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_start_group(group: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_stop_group(group: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_read_group_results(group: u8, out_buf: ?[*]u16, out_count: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_set_continuous_scan(group: u8, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_set_compare_window(channel: u8, low: u16, high: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_set_oversampling(channel: u8, mode: ra8_adc_oversample_t) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_self_diagnose(mode: ra8_adc_selfdiag_mode_t, out_code: ?*u16, out_pass: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_read_internal_channel(chan: ra8_adc_internal_chan_t, out_raw: ?*u16) callconv(.c) ra8_err_t;

// ---- ra8_tsn.h -------------------------------------------------------------
pub const ra8_tsn_cal_temp_t = i16;
pub const k_ra8_tsn_cal_temp_high_125: ra8_tsn_cal_temp_t = 125;
pub const k_ra8_tsn_cal_temp_high_105: ra8_tsn_cal_temp_t = 105;
pub const k_ra8_tsn_cal_temp_low_n40: ra8_tsn_cal_temp_t = -40;

pub const ra8_tsn_config_t = extern struct {
    high_ref_degc: ra8_tsn_cal_temp_t = 0,
    low_ref_degc: ra8_tsn_cal_temp_t = 0,
    stab_us: u16 = 0,
};

pub extern fn ra8_tsn_init(cfg: ?*const ra8_tsn_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_read_raw(raw: u16, out_code: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_convert_to_milli_c(raw_code: u16, out_milli_c: ?*i32) callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_read_die_temp_milli_c(out_milli_c: ?*i32) callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_get_status(out_tscr: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_clear_status() callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_exit_stop() callconv(.c) ra8_err_t;

// ---- ra8_canfd.h -----------------------------------------------------------
pub const ra8_canfd_frame_t = extern struct {
    id: u32 = 0,
    dlc: u8 = 0,
    is_extended: u8 = 0,
    is_fd: u8 = 0,
    is_brs: u8 = 0,
    data: [k_ra8_canfd_data_bytes_max]u8 = @splat(0),
};

pub const ra8_canfd_event_fn_t = ?*const fn (?*anyopaque, u8, u32) callconv(.c) void;

pub const ra8_canfd_afl_capacity_t = u8;
pub const k_ra8_canfd_afl_rule_capacity: ra8_canfd_afl_capacity_t = 16;

pub const ra8_canfd_afl_rule_t = extern struct {
    id: u32 = 0,
    mask: u32 = 0,
    extended: bool = false,
    rtr: bool = false,
    target_rx: u8 = 0,
};

pub const ra8_canfd_tdc_cfg_t = extern struct {
    enable: bool = false,
    manual: bool = false,
    offset: u8 = 0,
};

pub extern fn ra8_canfd_init(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_set_bitrate(channel: u8, bitrate_bps: u32, data_bitrate_bps: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_transmit(channel: u8, frame: ?*const ra8_canfd_frame_t) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_receive(channel: u8, out_frame: ?*ra8_canfd_frame_t) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_get_error_state(channel: u8, tx_err: ?*u8, rx_err: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_get_status(channel: u8, out_mask: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_clear_status(channel: u8, mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_attach_handler(fn_cb: ra8_canfd_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_dispatch(channel: u8) callconv(.c) void;
pub extern fn ra8_canfd_filter_set(filter_id: u16, accept_id: u32, mask: u32, dlc: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_set_accept_filter(channel: u8, rules: ?[*]const ra8_canfd_afl_rule_t, count: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_set_brs(channel: u8, fast_bitrate: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_set_tdc(channel: u8, cfg: ?*const ra8_canfd_tdc_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_set_iso_mode(enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_set_test_mode(channel: u8, mode: c_uint) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_enter_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_exit_stop(channel: u8) callconv(.c) ra8_err_t;

// ---- ra8_cgc.h -------------------------------------------------------------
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

pub const ra8_cgc_ostd_fn_t = ?*const fn (?*anyopaque) callconv(.c) void;

pub extern fn ra8_cgc_init() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_npuclk_init() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_use_hoco() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_get_clock_hz(id: ra8_clock_id_t, out_hz: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_switch_pll1_target(new_cpuclk_hz: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_enable_stop_detection(handler: ra8_cgc_ostd_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_disable_stop_detection() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_usbhs_pll_enable() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_eswclk_init() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_eswclk_hz(out_hz: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_pll2_enable(mul_int: u8, mul_quarters: u8, p_div_code: ra8_plodiv_t) callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_usbfs_clock_enable() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_fake_trigger_stop_detection() callconv(.c) void;

// White-box coverage wrappers for ra8_cgc_usb_cov / ra8_cgc_usb_cov2
pub extern fn ra8_cgc_pll2_enable_cov(mul_int: u8, mul_quarters: u8, p_div_code: ra8_plodiv_t) callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_ensure_hoco_running_for_usb_ck_cov() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_usbfs_clock_enable_cov() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_usbhs_pll_enable_cov() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_pll2_enable_cov2(mul_int: u8, mul_quarters: u8, p_div_code: ra8_plodiv_t) callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_ensure_hoco_running_for_usb_ck_cov2() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_usbfs_clock_enable_cov2() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_usbhs_pll_enable_cov2() callconv(.c) ra8_err_t;

// ---- ra8_dac_b.h -----------------------------------------------------------
pub const ra8_dac_b_vref_t = u8;
pub const k_ra8_dac_b_vref_normal: ra8_dac_b_vref_t = 0;
pub const k_ra8_dac_b_vref_low: ra8_dac_b_vref_t = 1;

pub const ra8_dac_b_data_format_t = u8;
pub const k_ra8_dac_b_format_right: ra8_dac_b_data_format_t = 0;
pub const k_ra8_dac_b_format_left: ra8_dac_b_data_format_t = 1;

pub const ra8_dac_b_cfg_t = extern struct {
    vref: ra8_dac_b_vref_t = 0,
    data_format: ra8_dac_b_data_format_t = 0,
    internal_output_enabled: bool = false,
    enable_channel0: bool = false,
    enable_channel1: bool = false,
};

pub const ra8_dac_b_update_fn_t = ?*const fn (?*anyopaque, u8) callconv(.c) void;

pub extern fn ra8_dac_b_init() callconv(.c) ra8_err_t;
pub extern fn ra8_dac_b_init_configured(cfg: ?*const ra8_dac_b_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dac_b_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_dac_b_write(channel: u8, value: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_dac_b_set_vref(vref: ra8_dac_b_vref_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dac_b_set_output_enable(channel: u8, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_dac_b_get_status(out_mask: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_dac_b_clear_status() callconv(.c) ra8_err_t;
pub extern fn ra8_dac_b_attach_handler(fn_cb: ra8_dac_b_update_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_dac_b_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_dac_b_exit_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_dac_b_dispatch_update(channel: u8) callconv(.c) void;

// ---- ra8_dmac.h & ra8_dmac_internal.h --------------------------------------
pub const ra8_dmac_mode_t = u8;
pub const k_ra8_dmac_mode_normal: ra8_dmac_mode_t = 0;
pub const k_ra8_dmac_mode_repeat: ra8_dmac_mode_t = 1;
pub const k_ra8_dmac_mode_block: ra8_dmac_mode_t = 2;
pub const k_ra8_dmac_mode_repeat_block: ra8_dmac_mode_t = 3;

pub const ra8_dmac_repeat_area_t = u8;
pub const k_ra8_dmac_repeat_area_dest: ra8_dmac_repeat_area_t = 0;
pub const k_ra8_dmac_repeat_area_src: ra8_dmac_repeat_area_t = 1;
pub const k_ra8_dmac_repeat_area_none: ra8_dmac_repeat_area_t = 2;

pub const ra8_dmac_config_t = extern struct {
    src: u32 = 0,
    dst: u32 = 0,
    count: u16 = 0,
    width: ra8_dmac_width_t = 0,
    src_inc: bool = false,
    dst_inc: bool = false,
    mode: ra8_dmac_mode_t = 0,
    block_count: u16 = 0,
    repeat_area: ra8_dmac_repeat_area_t = 0,
    irq_each: bool = false,
    enable_dtie: bool = false,
};

pub const ra8_dmac_addr_mode_t = u8;
pub const k_ra8_dmac_addr_fixed: ra8_dmac_addr_mode_t = 0;
pub const k_ra8_dmac_addr_offset: ra8_dmac_addr_mode_t = 1;
pub const k_ra8_dmac_addr_increment: ra8_dmac_addr_mode_t = 2;
pub const k_ra8_dmac_addr_decrement: ra8_dmac_addr_mode_t = 3;

pub const ra8_dmac_callback_fn_t = ?*const fn (?*anyopaque) callconv(.c) void;

pub extern fn ra8_dmac_start(channel: u8, cfg: ?*const ra8_dmac_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dmac_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_dmac_start_repeat(channel: u8, cfg: ?*const ra8_dmac_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dmac_start_block(channel: u8, cfg: ?*const ra8_dmac_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dmac_set_address_mode(channel: u8, src_mode: ra8_dmac_addr_mode_t, dest_mode: ra8_dmac_addr_mode_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dmac_attach_half_complete_handler(channel: u8, fn_cb: ra8_dmac_callback_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_dmac_attach_callback(channel: u8, fn_cb: ra8_dmac_callback_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_dmac_dispatch(channel: u8) callconv(.c) void;
pub extern fn ra8_dmac_dispatch_half(channel: u8) callconv(.c) void;
pub extern fn ra8_dmac_software_trigger(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_dmac_is_active(channel: u8, out_active: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_dmac_wait_idle(channel: u8, poll_limit: u32) callconv(.c) ra8_err_t;

pub extern fn priv_ra8_dmac_internal_mode_disables_dts(mode_normal_val: u32, mode_repeat_block_val: u32, mode: u32) callconv(.c) bool;
pub extern fn priv_ra8_dmac_internal_dmint_extra_irq(irq_each: bool, mode_repeat_block_val: u32, mode: u32) callconv(.c) bool;

// ---- ra8_ether_phy.h -------------------------------------------------------
pub const ra8_ether_phy_speed_t = u8;
pub const k_ra8_ether_phy_speed_no_link: ra8_ether_phy_speed_t = 0;
pub const k_ra8_ether_phy_speed_10h: ra8_ether_phy_speed_t = 1;
pub const k_ra8_ether_phy_speed_10f: ra8_ether_phy_speed_t = 2;
pub const k_ra8_ether_phy_speed_100h: ra8_ether_phy_speed_t = 3;
pub const k_ra8_ether_phy_speed_100f: ra8_ether_phy_speed_t = 4;
pub const k_ra8_ether_phy_speed_1000h: ra8_ether_phy_speed_t = 5;
pub const k_ra8_ether_phy_speed_1000f: ra8_ether_phy_speed_t = 6;

pub const ra8_ether_phy_mii_t = u8;
pub const k_ra8_ether_phy_mii: ra8_ether_phy_mii_t = 0;
pub const k_ra8_ether_phy_rmii: ra8_ether_phy_mii_t = 1;
pub const k_ra8_ether_phy_gmii: ra8_ether_phy_mii_t = 2;
pub const k_ra8_ether_phy_rgmii: ra8_ether_phy_mii_t = 3;

pub const ra8_ether_phy_clause22_reg_t = u8;
pub const k_ra8_ether_phy_reg_control: ra8_ether_phy_clause22_reg_t = 0;
pub const k_ra8_ether_phy_reg_status: ra8_ether_phy_clause22_reg_t = 1;
pub const k_ra8_ether_phy_reg_id_low: ra8_ether_phy_clause22_reg_t = 2;
pub const k_ra8_ether_phy_reg_id_high: ra8_ether_phy_clause22_reg_t = 3;
pub const k_ra8_ether_phy_reg_an_advert: ra8_ether_phy_clause22_reg_t = 4;
pub const k_ra8_ether_phy_reg_an_partner: ra8_ether_phy_clause22_reg_t = 5;
pub const k_ra8_ether_phy_reg_an_expand: ra8_ether_phy_clause22_reg_t = 6;

pub const ra8_ether_phy_addr_limit_t = u8;
pub const k_ra8_ether_phy_addr_max: ra8_ether_phy_addr_limit_t = 31;

pub const ra8_ether_phy_io_t = extern struct {
    read: ?*const fn (?*anyopaque, u8, u8, ?*u16) callconv(.c) ra8_err_t = null,
    write: ?*const fn (?*anyopaque, u8, u8, u16) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_ether_phy_link_t = extern struct {
    link_up: u8 = 0,
    auto_neg_done: u8 = 0,
    speed: ra8_ether_phy_speed_t = 0,
    bmsr: u16 = 0,
};

pub const ra8_ether_phy_cfg_t = extern struct {
    io: ra8_ether_phy_io_t = .{},
    phy_address: u8 = 0,
    mii_type: ra8_ether_phy_mii_t = 0,
    reset_wait_us: u16 = 0,
};

pub extern fn ra8_ether_phy_open(cfg: ?*const ra8_ether_phy_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ether_phy_close() callconv(.c) ra8_err_t;
pub extern fn ra8_ether_phy_mdio_read(reg_addr: u8, out_data: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_ether_phy_mdio_write(reg_addr: u8, data: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_ether_phy_auto_negotiate_start() callconv(.c) ra8_err_t;
pub extern fn ra8_ether_phy_link_status_get(out: ?*ra8_ether_phy_link_t) callconv(.c) ra8_err_t;

// ---- ra8_i2c_bus_ops.h & ra8_fuelgauge.h -----------------------------------
pub const ra8_i2c_bus_ops_t = extern struct {
    write: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, bool) callconv(.c) ra8_err_t = null,
    read: ?*const fn (?*anyopaque, u8, ?[*]u8, u32) callconv(.c) ra8_err_t = null,
    transfer: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, ?[*]u8, u32) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_fuelgauge_addr_t = u8;
pub const k_ra8_fuelgauge_default_addr_7b: ra8_fuelgauge_addr_t = @intCast(k_ra8_fuelgauge_max17048_addr_7b);

pub const ra8_fuelgauge_cfg_t = extern struct {
    bus: ra8_i2c_bus_ops_t = .{},
    target_7b: u8 = 0,
};

pub const ra8_fuelgauge_state_t = extern struct {
    vcell_mv: u16 = 0,
    crate_raw: i16 = 0,
    soc_pct: u8 = 0,
    charging: bool = false,
};

pub const ra8_fuelgauge_t = extern struct {
    bus: ra8_i2c_bus_ops_t = .{},
    target_7b: u8 = 0,
    opened: bool = false,
};

pub extern fn ra8_fuelgauge_open(fg: ?*ra8_fuelgauge_t, cfg: ?*const ra8_fuelgauge_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fuelgauge_read(fg: ?*ra8_fuelgauge_t, out: ?*ra8_fuelgauge_state_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fuelgauge_close(fg: ?*ra8_fuelgauge_t) callconv(.c) ra8_err_t;

// ---- ra8_glcdc.h -----------------------------------------------------------
pub const ra8_glcdc_timing_t = extern struct {
    h_active: u16 = 0,
    h_front: u16 = 0,
    h_back: u16 = 0,
    h_sync: u16 = 0,
    v_active: u16 = 0,
    v_front: u16 = 0,
    v_back: u16 = 0,
    v_sync: u16 = 0,
};

pub const ra8_glcdc_config_t = extern struct {
    framebuffer_addr: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    format: ra8_glcdc_pixel_fmt_t = 0,
    timing: ra8_glcdc_timing_t = .{},
};

pub const ra8_glcdc_layer2_cfg_t = extern struct {
    framebuffer_addr: u32 = 0,
    line_stride_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pos_x: u16 = 0,
    pos_y: u16 = 0,
    format: ra8_glcdc_pixel_fmt_t = 0,
    alpha: u8 = 0,
};

pub const ra8_glcdc_blend_mode_t = u8;
pub const k_ra8_blend_overwrite: ra8_glcdc_blend_mode_t = 0;
pub const k_ra8_blend_normal: ra8_glcdc_blend_mode_t = 1;
pub const k_ra8_blend_alpha: ra8_glcdc_blend_mode_t = 2;

pub const ra8_glcdc_dither_mode_t = u8;
pub const k_ra8_dither_off: ra8_glcdc_dither_mode_t = 0;
pub const k_ra8_dither_truncate: ra8_glcdc_dither_mode_t = 1;
pub const k_ra8_dither_2x2: ra8_glcdc_dither_mode_t = 2;

pub const ra8_glcdc_event_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const ra8_glcdc_color_channel_t = u8;
pub const k_ra8_glcdc_ch_r: ra8_glcdc_color_channel_t = 0;
pub const k_ra8_glcdc_ch_g: ra8_glcdc_color_channel_t = 1;
pub const k_ra8_glcdc_ch_b: ra8_glcdc_color_channel_t = 2;
pub const k_ra8_glcdc_ch_count: ra8_glcdc_color_channel_t = 3;

pub const ra8_glcdc_gamma_lut_const_t = u8;
pub const k_ra8_glcdc_gamma_lut_depth: ra8_glcdc_gamma_lut_const_t = 16;

pub extern fn ra8_glcdc_init(cfg: ?*const ra8_glcdc_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_start(enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_get_status(out_mask: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_clear_status(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_attach_handler(fn_cb: ra8_glcdc_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_dispatch() callconv(.c) void;
pub extern fn ra8_glcdc_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_exit_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_set_layer2(cfg: ?*const ra8_glcdc_layer2_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_layer1_show(fb_addr: usize) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_layer2_show(fb_addr: usize, panel_x: u16, panel_y: u16, fb_w: u16, fb_h: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_layer2_chroma_key_enable(key_rgb888: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_set_blend(mode: ra8_glcdc_blend_mode_t, global_alpha: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_set_background_color(argb: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_set_clut_double_buffered(layer: u8, clut: ?[*]const u32, entries: u32, swap_now: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_set_dithering(mode: ra8_glcdc_dither_mode_t) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_set_brightness(r: u8, g: u8, b: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_set_contrast(r: u8, g: u8, b: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_set_gamma(channel: ra8_glcdc_color_channel_t, gain: ?[*]const u16, threshold: ?[*]const u16, count: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_glcdc_gamma_enable(enable: bool) callconv(.c) ra8_err_t;

// ---- ra8_gpio_constants.h, ra8_pin_interface.h & ra8_port_utils.h ----------
pub const ra8_psel_t = u8;
pub const k_ra8_psel_gpio: ra8_psel_t = 0x00;
pub const k_ra8_psel_agt: ra8_psel_t = 0x01;
pub const k_ra8_psel_gpt_trig: ra8_psel_t = 0x02;
pub const k_ra8_psel_gpt0: ra8_psel_t = 0x03;
pub const k_ra8_psel_sci_async: ra8_psel_t = 0x04;
pub const k_ra8_psel_sci_sync: ra8_psel_t = 0x05;
pub const k_ra8_psel_spi: ra8_psel_t = 0x06;
pub const k_ra8_psel_iic: ra8_psel_t = 0x07;
pub const k_ra8_psel_rtc_clkout: ra8_psel_t = 0x09;
pub const k_ra8_psel_cac_adc: ra8_psel_t = 0x0A;
pub const k_ra8_psel_bus: ra8_psel_t = 0x0B;
pub const k_ra8_psel_sci_de: ra8_psel_t = 0x0D;
pub const k_ra8_psel_sci_alt: ra8_psel_t = 0x0E;
pub const k_ra8_psel_ceu: ra8_psel_t = 0x0F;
pub const k_ra8_psel_can: ra8_psel_t = 0x10;
pub const k_ra8_psel_ssie: ra8_psel_t = 0x12;
pub const k_ra8_psel_usb_fs: ra8_psel_t = 0x13;
pub const k_ra8_psel_usb_hs: ra8_psel_t = 0x14;
pub const k_ra8_psel_sdhi: ra8_psel_t = 0x15;
pub const k_ra8_psel_ether_mii: ra8_psel_t = 0x16;
pub const k_ra8_psel_ether_rmii: ra8_psel_t = 0x17;
pub const k_ra8_psel_ether_rgmii: ra8_psel_t = 0x18;
pub const k_ra8_psel_glcdc: ra8_psel_t = 0x19;
pub const k_ra8_psel_pdm: ra8_psel_t = 0x1B;
pub const k_ra8_psel_qspi: ra8_psel_t = 0x1C;
pub const k_ra8_psel_ulpt: ra8_psel_t = 0x1E;
pub const k_ra8_psel_adc_b: ra8_psel_t = 0x00;
pub const k_ra8_psel_dac: ra8_psel_t = 0x00;

pub const ra8_pin_interface_t = extern struct {
    output_init: ?*const fn (?*anyopaque, ra8_port_pin_t, ra8_level_t) callconv(.c) ra8_err_t = null,
    input_init: ?*const fn (?*anyopaque, ra8_port_pin_t, ra8_pin_pull_t) callconv(.c) ra8_err_t = null,
    write: ?*const fn (?*anyopaque, ra8_port_pin_t, ra8_level_t) callconv(.c) ra8_err_t = null,
    read: ?*const fn (?*anyopaque, ra8_port_pin_t, ?*ra8_level_t) callconv(.c) ra8_err_t = null,
    toggle: ?*const fn (?*anyopaque, ra8_port_pin_t) callconv(.c) ra8_err_t = null,
    release: ?*const fn (?*anyopaque, ra8_port_pin_t) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub extern const g_ra8_gpio_pin_interface: ra8_pin_interface_t;
pub extern fn ra8_pin_interface_default() callconv(.c) ?*const ra8_pin_interface_t;

pub const ra8_gpio_irq_cfg_t = extern struct {
    pull: ra8_pin_pull_t = 0,
    sense: ra8_icu_irqmd_t = 0,
    filter_div: ra8_icu_fclksel_t = 0,
    filter_en: bool = false,
    priority: u8 = 0,
};

pub extern fn ra8_gpio_output_init(pin: ra8_port_pin_t, init_level: ra8_level_t) callconv(.c) ra8_err_t;
pub extern fn ra8_gpio_input_init(pin: ra8_port_pin_t, pull: ra8_pin_pull_t) callconv(.c) ra8_err_t;
pub extern fn ra8_gpio_write(pin: ra8_port_pin_t, level: ra8_level_t) callconv(.c) ra8_err_t;
pub extern fn ra8_gpio_toggle(pin: ra8_port_pin_t) callconv(.c) ra8_err_t;
pub extern fn ra8_gpio_read(pin: ra8_port_pin_t, out_level: ?*ra8_level_t) callconv(.c) ra8_err_t;
pub extern fn ra8_gpio_release(pin: ra8_port_pin_t) callconv(.c) ra8_err_t;
pub extern fn ra8_pfs_route_peripheral(pin: ra8_port_pin_t, psel: ra8_psel_t, owner: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_pfs_set_drive_strength(pin: ra8_port_pin_t, dscr: ra8_pfs_dscr_t) callconv(.c) ra8_err_t;
pub extern fn ra8_gpio_attach_irq(pin: ra8_port_pin_t, irq_num: u8, cfg: ?*const ra8_gpio_irq_cfg_t, handler: ra8_isr_handler_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_gpio_detach_irq(pin: ra8_port_pin_t, irq_num: u8) callconv(.c) ra8_err_t;

// ---- ra8_gpt.h & ra8_gpt_capture.h -----------------------------------------
pub const ra8_gpt_mode_t = u8;
pub const k_ra8_gpt_mode_saw_pwm: ra8_gpt_mode_t = 0;
pub const k_ra8_gpt_mode_saw_one_shot: ra8_gpt_mode_t = 1;
pub const k_ra8_gpt_mode_triangle_pwm: ra8_gpt_mode_t = 4;
pub const k_ra8_gpt_mode_triangle_pwm2: ra8_gpt_mode_t = 5;
pub const k_ra8_gpt_mode_triangle_pwm3: ra8_gpt_mode_t = 6;

pub const ra8_gpt_prescaler_t = u8;
pub const k_ra8_gpt_ps_div_1: ra8_gpt_prescaler_t = 0;
pub const k_ra8_gpt_ps_div_4: ra8_gpt_prescaler_t = 1;
pub const k_ra8_gpt_ps_div_16: ra8_gpt_prescaler_t = 2;
pub const k_ra8_gpt_ps_div_64: ra8_gpt_prescaler_t = 3;
pub const k_ra8_gpt_ps_div_256: ra8_gpt_prescaler_t = 4;
pub const k_ra8_gpt_ps_div_1024: ra8_gpt_prescaler_t = 5;

pub const ra8_gpt_cfg_t = extern struct {
    mode: ra8_gpt_mode_t = 0,
    prescaler: ra8_gpt_prescaler_t = 0,
    period: u32 = 0,
    duty_a: u32 = 0,
    duty_b: u32 = 0,
    auto_start: bool = false,
};

pub const ra8_gpt_status_mask_t = u32;
pub const k_ra8_gpt_status_none: ra8_gpt_status_mask_t = 0x0000_0000;
pub const k_ra8_gpt_status_ccra: ra8_gpt_status_mask_t = 0x0000_0001;
pub const k_ra8_gpt_status_ccrb: ra8_gpt_status_mask_t = 0x0000_0002;
pub const k_ra8_gpt_status_overflow: ra8_gpt_status_mask_t = 0x0000_0040;
pub const k_ra8_gpt_status_underflow: ra8_gpt_status_mask_t = 0x0000_0080;

pub const ra8_gpt_ccr_sel_t = u8;
pub const k_ra8_gpt_ccr_a: ra8_gpt_ccr_sel_t = 0;
pub const k_ra8_gpt_ccr_b: ra8_gpt_ccr_sel_t = 1;

pub const ra8_gpt_event_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const ra8_gpt_pwm_pin_t = u8;
pub const k_ra8_gpt_pin_a: ra8_gpt_pwm_pin_t = 0;
pub const k_ra8_gpt_pin_b: ra8_gpt_pwm_pin_t = 1;

pub const ra8_gpt_pwm_polarity_t = u8;
pub const k_ra8_gpt_pol_active_high: ra8_gpt_pwm_polarity_t = 0;
pub const k_ra8_gpt_pol_active_low: ra8_gpt_pwm_polarity_t = 1;

pub const ra8_gpt_pwm_stop_level_t = u8;
pub const k_ra8_gpt_stop_low: ra8_gpt_pwm_stop_level_t = 0;
pub const k_ra8_gpt_stop_high: ra8_gpt_pwm_stop_level_t = 1;

pub const ra8_gpt_pwm_disable_t = u8;
pub const k_ra8_gpt_disable_none: ra8_gpt_pwm_disable_t = 0;
pub const k_ra8_gpt_disable_high_z: ra8_gpt_pwm_disable_t = 1;
pub const k_ra8_gpt_disable_drive_low: ra8_gpt_pwm_disable_t = 2;
pub const k_ra8_gpt_disable_drive_hi: ra8_gpt_pwm_disable_t = 3;

pub const ra8_gpt_pwm_pin_cfg_t = extern struct {
    output_enable: bool = false,
    polarity: ra8_gpt_pwm_polarity_t = 0,
    stop_level: ra8_gpt_pwm_stop_level_t = 0,
    disable_on_fault: ra8_gpt_pwm_disable_t = 0,
};

pub const ra8_gpt_three_phase_idx_t = u8;
pub const k_ra8_gpt_three_phase_u: ra8_gpt_three_phase_idx_t = 0;
pub const k_ra8_gpt_three_phase_v: ra8_gpt_three_phase_idx_t = 1;
pub const k_ra8_gpt_three_phase_w: ra8_gpt_three_phase_idx_t = 2;
pub const k_ra8_gpt_three_phase_count: ra8_gpt_three_phase_idx_t = 3;

pub const ra8_gpt_three_phase_cfg_t = extern struct {
    channels: [k_ra8_gpt_three_phase_count]u8 = @splat(0),
    mode: ra8_gpt_mode_t = 0,
    prescaler: ra8_gpt_prescaler_t = 0,
    period_counts: u32 = 0,
    initial_duty_u: u32 = 0,
    initial_duty_v: u32 = 0,
    initial_duty_w: u32 = 0,
};

pub const ra8_gpt_capture_source_t = u32;
pub const k_ra8_gpt_cap_src_none: ra8_gpt_capture_source_t = 0x0000_0000;
pub const k_ra8_gpt_cap_src_gtetrga_rising: ra8_gpt_capture_source_t = 0x0000_0001;
pub const k_ra8_gpt_cap_src_gtetrga_falling: ra8_gpt_capture_source_t = 0x0000_0002;
pub const k_ra8_gpt_cap_src_gtetrgb_rising: ra8_gpt_capture_source_t = 0x0000_0004;
pub const k_ra8_gpt_cap_src_gtetrgb_falling: ra8_gpt_capture_source_t = 0x0000_0008;
pub const k_ra8_gpt_cap_src_gtetrgc_rising: ra8_gpt_capture_source_t = 0x0000_0010;
pub const k_ra8_gpt_cap_src_gtetrgc_falling: ra8_gpt_capture_source_t = 0x0000_0020;
pub const k_ra8_gpt_cap_src_gtetrgd_rising: ra8_gpt_capture_source_t = 0x0000_0040;
pub const k_ra8_gpt_cap_src_gtetrgd_falling: ra8_gpt_capture_source_t = 0x0000_0080;
pub const k_ra8_gpt_cap_src_ioca_rising: ra8_gpt_capture_source_t = 0x0000_0300;
pub const k_ra8_gpt_cap_src_ioca_falling: ra8_gpt_capture_source_t = 0x0000_0C00;
pub const k_ra8_gpt_cap_src_iocb_rising: ra8_gpt_capture_source_t = 0x0000_3000;
pub const k_ra8_gpt_cap_src_iocb_falling: ra8_gpt_capture_source_t = 0x0000_C000;
pub const k_ra8_gpt_cap_src_elc_a: ra8_gpt_capture_source_t = 0x0001_0000;
pub const k_ra8_gpt_cap_src_elc_b: ra8_gpt_capture_source_t = 0x0002_0000;
pub const k_ra8_gpt_cap_src_elc_c: ra8_gpt_capture_source_t = 0x0004_0000;
pub const k_ra8_gpt_cap_src_elc_d: ra8_gpt_capture_source_t = 0x0008_0000;
pub const k_ra8_gpt_cap_src_elc_e: ra8_gpt_capture_source_t = 0x0010_0000;
pub const k_ra8_gpt_cap_src_elc_f: ra8_gpt_capture_source_t = 0x0020_0000;
pub const k_ra8_gpt_cap_src_elc_g: ra8_gpt_capture_source_t = 0x0040_0000;
pub const k_ra8_gpt_cap_src_elc_h: ra8_gpt_capture_source_t = 0x0080_0000;
pub const k_ra8_gpt_cap_src_other_channel: ra8_gpt_capture_source_t = 0x0100_0000;
pub const k_ra8_gpt_cap_src_valid_mask: ra8_gpt_capture_source_t = 0x01FF_FFFF;

pub const ra8_gpt_count_source_t = u32;
pub const k_ra8_gpt_cnt_src_none: ra8_gpt_count_source_t = 0x0000_0000;
pub const k_ra8_gpt_cnt_src_gtetrga_rising: ra8_gpt_count_source_t = 0x0000_0001;
pub const k_ra8_gpt_cnt_src_gtetrga_falling: ra8_gpt_count_source_t = 0x0000_0002;
pub const k_ra8_gpt_cnt_src_gtetrgb_rising: ra8_gpt_count_source_t = 0x0000_0004;
pub const k_ra8_gpt_cnt_src_gtetrgb_falling: ra8_gpt_count_source_t = 0x0000_0008;
pub const k_ra8_gpt_cnt_src_gtetrgc_rising: ra8_gpt_count_source_t = 0x0000_0010;
pub const k_ra8_gpt_cnt_src_gtetrgc_falling: ra8_gpt_count_source_t = 0x0000_0020;
pub const k_ra8_gpt_cnt_src_gtetrgd_rising: ra8_gpt_count_source_t = 0x0000_0040;
pub const k_ra8_gpt_cnt_src_gtetrgd_falling: ra8_gpt_count_source_t = 0x0000_0080;
pub const k_ra8_gpt_cnt_src_ioca_rising: ra8_gpt_count_source_t = 0x0000_0300;
pub const k_ra8_gpt_cnt_src_ioca_falling: ra8_gpt_count_source_t = 0x0000_0C00;
pub const k_ra8_gpt_cnt_src_iocb_rising: ra8_gpt_count_source_t = 0x0000_3000;
pub const k_ra8_gpt_cnt_src_iocb_falling: ra8_gpt_count_source_t = 0x0000_C000;
pub const k_ra8_gpt_cnt_src_elc_a: ra8_gpt_count_source_t = 0x0001_0000;
pub const k_ra8_gpt_cnt_src_elc_b: ra8_gpt_count_source_t = 0x0002_0000;
pub const k_ra8_gpt_cnt_src_elc_c: ra8_gpt_count_source_t = 0x0004_0000;
pub const k_ra8_gpt_cnt_src_elc_d: ra8_gpt_count_source_t = 0x0008_0000;
pub const k_ra8_gpt_cnt_src_elc_e: ra8_gpt_count_source_t = 0x0010_0000;
pub const k_ra8_gpt_cnt_src_elc_f: ra8_gpt_count_source_t = 0x0020_0000;
pub const k_ra8_gpt_cnt_src_elc_g: ra8_gpt_count_source_t = 0x0040_0000;
pub const k_ra8_gpt_cnt_src_elc_h: ra8_gpt_count_source_t = 0x0080_0000;
pub const k_ra8_gpt_cnt_src_valid_mask: ra8_gpt_count_source_t = 0x00FF_FFFF;

pub extern fn ra8_gpt_init(channel: u8, cfg: ?*const ra8_gpt_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_start_free_run(channel: u8, period: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_start(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_read(channel: u8, out: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_set_period(channel: u8, period: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_set_duty(channel: u8, which: ra8_gpt_ccr_sel_t, value: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_period_set(channel: u8, period_counts: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_duty_cycle_set(channel: u8, pin: ra8_gpt_pwm_pin_t, compare_counts: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_counter_set(channel: u8, value: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_pwm_pin_configure(channel: u8, pin: ra8_gpt_pwm_pin_t, cfg: ?*const ra8_gpt_pwm_pin_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_dead_time_set(channel: u8, rising_dt: u32, falling_dt: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_three_phase_open(cfg: ?*const ra8_gpt_three_phase_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_three_phase_set_duty(u_duty: u32, v_duty: u32, w_duty: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_three_phase_close() callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_get_status(channel: u8, out_mask: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_clear_status(channel: u8, mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_attach_handler(channel: u8, fn_cb: ra8_gpt_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_enter_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_exit_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_write_dma(channel: u8, periods: ?[*]const u32, count: u16, on_complete: ra8_dma_complete_fn_t, ctx: ?*anyopaque, out_dma_channel: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_read_dma(channel: u8, out_counts: ?[*]u32, count: u16, on_complete: ra8_dma_complete_fn_t, ctx: ?*anyopaque, out_dma_channel: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_dispatch_ovf(channel: u8) callconv(.c) void;
pub extern fn ra8_gpt_dispatch_und(channel: u8) callconv(.c) void;
pub extern fn ra8_gpt_dispatch_ccra(channel: u8) callconv(.c) void;
pub extern fn ra8_gpt_dispatch_ccrb(channel: u8) callconv(.c) void;
pub extern fn ra8_gpt_capture_configure(channel: u8, which: ra8_gpt_ccr_sel_t, source_mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_capture_read(channel: u8, which: ra8_gpt_ccr_sel_t, out_value: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_gpt_event_count_configure(channel: u8, up_source: u32, down_source: u32) callconv(.c) ra8_err_t;

// ---- ra8_i2c.h & ra8_i2c_internal.h ----------------------------------------
pub const ra8_i2c_speed_t = u32;
pub const k_ra8_i2c_speed_standard: ra8_i2c_speed_t = 100_000;
pub const k_ra8_i2c_speed_fast: ra8_i2c_speed_t = 400_000;
pub const k_ra8_i2c_speed_fast_plus: ra8_i2c_speed_t = 1_000_000;

pub const ra8_i2c_cfg_t = extern struct {
    bus_hz: u32 = 0,
    pclkb_hz: u32 = 0,
};

pub const ra8_i2c_err_mask_t = u8;
pub const k_ra8_i2c_err_none: ra8_i2c_err_mask_t = 0x00;
pub const k_ra8_i2c_err_arb_lost: ra8_i2c_err_mask_t = 0x01;
pub const k_ra8_i2c_err_nack: ra8_i2c_err_mask_t = 0x02;
pub const k_ra8_i2c_err_timeout: ra8_i2c_err_mask_t = 0x04;

pub const ra8_i2c_peripheral_slot_t = u8;
pub const k_ra8_i2c_peripheral_slot_0: ra8_i2c_peripheral_slot_t = 0;
pub const k_ra8_i2c_peripheral_slot_1: ra8_i2c_peripheral_slot_t = 1;
pub const k_ra8_i2c_peripheral_slot_2: ra8_i2c_peripheral_slot_t = 2;

pub const ra8_i2c_peripheral_event_t = u8;
pub const k_ra8_i2c_peripheral_event_none: ra8_i2c_peripheral_event_t = 0;
pub const k_ra8_i2c_peripheral_event_write: ra8_i2c_peripheral_event_t = 1;
pub const k_ra8_i2c_peripheral_event_read: ra8_i2c_peripheral_event_t = 2;
pub const k_ra8_i2c_peripheral_event_stop: ra8_i2c_peripheral_event_t = 3;

pub const ra8_i2c_peripheral_event_fn_t = ?*const fn (?*anyopaque, ra8_i2c_peripheral_event_t) callconv(.c) void;

pub const ra8_i2c_peripheral_cfg_t = extern struct {
    own_addr_7b: u8 = 0,
    slot: ra8_i2c_peripheral_slot_t = 0,
    general_call: bool = false,
    clock_stretch: bool = false,
    irq_enable: bool = false,
};

pub extern fn ra8_i2c_init(channel: u8, cfg: ?*const ra8_i2c_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_set_clock(channel: u8, bus_hz: u32, pclkb_hz: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_write(channel: u8, peripheral_7b: u8, data: ?[*]const u8, len: u32, send_stop: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_read(channel: u8, peripheral_7b: u8, data: ?[*]u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_transfer(channel: u8, peripheral_7b: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_scan(channel: u8, peripheral_7b: u8, out_acked: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_get_errors(channel: u8, out_mask: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_clear_errors(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_init(channel: u8, cfg: ?*const ra8_i2c_peripheral_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_poll(channel: u8, out_event: ?*ra8_i2c_peripheral_event_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_receive(channel: u8, buf: ?[*]u8, capacity: u32, out_received: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_transmit(channel: u8, data: ?[*]const u8, len: u32, out_sent: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_attach_handler(channel: u8, fn_cb: ra8_i2c_peripheral_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_dispatch(channel: u8) callconv(.c) void;
pub extern fn priv_ra8_i2c_internal_clk_invalid(bus_hz: u32, pclkb_hz: u32) callconv(.c) bool;

// ---- ra8_i3c.h & ra8_i3c_internal.h ----------------------------------------
pub const ra8_i3c_mode_t = u8;
pub const k_ra8_i3c_mode_native: ra8_i3c_mode_t = 0;
pub const k_ra8_i3c_mode_i2c: ra8_i3c_mode_t = 1;

pub const ra8_i3c_cfg_t = extern struct {
    mode: ra8_i3c_mode_t = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const ra8_i3c_err_t = u8;
pub const k_ra8_i3c_err_none: ra8_i3c_err_t = 0x00;
pub const k_ra8_i3c_err_arb_lost: ra8_i3c_err_t = 0x01;
pub const k_ra8_i3c_err_nack: ra8_i3c_err_t = 0x02;
pub const k_ra8_i3c_err_timeout: ra8_i3c_err_t = 0x04;

pub const ra8_i3c_event_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const ra8_i3c_daa_target_t = extern struct {
    pid: [6]u8 = @splat(0),
    bcr: u8 = 0,
    dcr: u8 = 0,
    dynamic_address: u8 = 0,
};

pub const ra8_i3c_ibi_type_t = u8;
pub const k_ra8_i3c_ibi_type_interrupt: ra8_i3c_ibi_type_t = 0;
pub const k_ra8_i3c_ibi_type_hot_join: ra8_i3c_ibi_type_t = 1;
pub const k_ra8_i3c_ibi_type_main_request: ra8_i3c_ibi_type_t = 2;

pub const ra8_i3c_ibi_t = extern struct {
    address: u8 = 0,
    type: ra8_i3c_ibi_type_t = 0,
    payload_len: u8 = 0,
    payload: [8]u8 = @splat(0),
    last: u8 = 0,
};

pub const ra8_i3c_hdr_mode_t = u8;
pub const k_ra8_i3c_hdr_mode_sdr: ra8_i3c_hdr_mode_t = 0;
pub const k_ra8_i3c_hdr_mode_ddr: ra8_i3c_hdr_mode_t = 1;
pub const k_ra8_i3c_hdr_mode_ts: ra8_i3c_hdr_mode_t = 2;

pub const ra8_i3c_peripheral_cfg_t = extern struct {
    peripheral_addr_7b: u8 = 0,
    general_call: u8 = 0,
};

pub const ra8_i3c_peripheral_status_t = u8;
pub const k_ra8_i3c_peripheral_status_idle: ra8_i3c_peripheral_status_t = 0x00;
pub const k_ra8_i3c_peripheral_status_aas: ra8_i3c_peripheral_status_t = 0x01;
pub const k_ra8_i3c_peripheral_status_rx_full: ra8_i3c_peripheral_status_t = 0x02;
pub const k_ra8_i3c_peripheral_status_tx_empty: ra8_i3c_peripheral_status_t = 0x04;
pub const k_ra8_i3c_peripheral_status_stop: ra8_i3c_peripheral_status_t = 0x08;
pub const k_ra8_i3c_peripheral_status_nack: ra8_i3c_peripheral_status_t = 0x10;

pub extern fn ra8_i3c_init(channel: u8, cfg: ?*const ra8_i3c_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_write(channel: u8, addr: u8, data: ?[*]const u8, len: u32, restart: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_read(channel: u8, addr: u8, buf: ?[*]u8, len: u32, restart: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_transfer(channel: u8, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_set_clock(channel: u8, bus_hz: u32, pclka_hz: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_scan(channel: u8, addr: u8, out_acked: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_get_errors(channel: u8, out_mask: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_clear_errors(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_abort(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_attach_handler(channel: u8, fn_cb: ra8_i3c_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_dispatch(channel: u8) callconv(.c) void;
pub extern fn ra8_i3c_set_address(addr: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_bus_enable(enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_get_status(out_mask: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_clear_status(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_exit_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_dynamic_address_assign(targets: ?[*]ra8_i3c_daa_target_t, target_count: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_set_dynamic_address(static_addr: u8, dynamic_addr: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_reset_dynamic_addresses() callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_send_ccc(ccc: u8, target_addr: u8, payload: ?[*]const u8, len: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_recv_ccc(ccc: u8, target_addr: u8, buf: ?[*]u8, max_len: u8, got_len: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_set_hdr_mode(target_addr: u8, mode: ra8_i3c_hdr_mode_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_ibi_enable(target_addr: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_ibi_drain(ibi: ?*ra8_i3c_ibi_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_ibi_read(out_ibi: ?*ra8_i3c_ibi_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_target_open(static_addr: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_peripheral_open(channel: u8, cfg: ?*const ra8_i3c_peripheral_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_peripheral_close(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_peripheral_send(channel: u8, data: ?[*]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_peripheral_receive(channel: u8, buf: ?[*]u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_peripheral_status(channel: u8, out_mask: ?*u8) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_i3c_internal_recv_ccc_invalid(addr_mask: u8, target: u8, max_len: u8) callconv(.c) bool;
pub extern fn priv_ra8_i3c_internal_hdr_mode_invalid(sdr_val: u32, ddr_val: u32, ts_val: u32, mode: u32) callconv(.c) bool;

// ---- ra8_i3c_i2c.h, ra8_i3c_i2c_internal.h & ra8_i3c_i2c_peripheral.h ------
pub const ra8_i3c_i2c_speed_t = u32;
pub const k_ra8_i3c_i2c_speed_standard: ra8_i3c_i2c_speed_t = 100_000;
pub const k_ra8_i3c_i2c_speed_fast: ra8_i3c_i2c_speed_t = 400_000;
pub const k_ra8_i3c_i2c_speed_fast_plus: ra8_i3c_i2c_speed_t = 1_000_000;

pub const ra8_i3c_i2c_cfg_t = extern struct {
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const ra8_i3c_i2c_err_mask_t = u8;
pub const k_ra8_i3c_i2c_err_none: ra8_i3c_i2c_err_mask_t = 0x00;
pub const k_ra8_i3c_i2c_err_arb_lost: ra8_i3c_i2c_err_mask_t = 0x01;
pub const k_ra8_i3c_i2c_err_nack: ra8_i3c_i2c_err_mask_t = 0x02;
pub const k_ra8_i3c_i2c_err_timeout: ra8_i3c_i2c_err_mask_t = 0x04;

pub const ra8_i3c_i2c_complete_fn_t = ?*const fn (?*anyopaque, u8) callconv(.c) void;

pub const ra8_i3c_i2c_peripheral_cfg_t = extern struct {
    peripheral_addr_7b: u8 = 0,
    general_call: u8 = 0,
};

pub const ra8_i3c_i2c_peripheral_status_t = u8;
pub const k_ra8_i3c_i2c_peripheral_status_idle: ra8_i3c_i2c_peripheral_status_t = 0x00;
pub const k_ra8_i3c_i2c_peripheral_status_aas: ra8_i3c_i2c_peripheral_status_t = 0x01;
pub const k_ra8_i3c_i2c_peripheral_status_rx_full: ra8_i3c_i2c_peripheral_status_t = 0x02;
pub const k_ra8_i3c_i2c_peripheral_status_tx_empty: ra8_i3c_i2c_peripheral_status_t = 0x04;
pub const k_ra8_i3c_i2c_peripheral_status_stop: ra8_i3c_i2c_peripheral_status_t = 0x08;
pub const k_ra8_i3c_i2c_peripheral_status_nack: ra8_i3c_i2c_peripheral_status_t = 0x10;

pub extern fn ra8_i3c_i2c_init(channel: u8, cfg: ?*const ra8_i3c_i2c_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_set_clock(channel: u8, bus_hz: u32, pclka_hz: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_write(channel: u8, target_7b: u8, data: ?[*]const u8, len: u32, restart: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_read(channel: u8, target_7b: u8, buf: ?[*]u8, len: u32, restart: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_transfer(channel: u8, target_7b: u8, tx: ?[*]const u8, tx_len: u32, rx: ?[*]u8, rx_len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_abort(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_scan(channel: u8, target_7b: u8, out_acked: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_get_errors(channel: u8, out_mask: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_clear_errors(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_attach_handler(channel: u8, fn_cb: ra8_i3c_i2c_complete_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_dispatch_eri(channel: u8) callconv(.c) void;
pub extern fn ra8_i3c_i2c_peripheral_open(channel: u8, cfg: ?*const ra8_i3c_i2c_peripheral_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_peripheral_close(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_peripheral_send(channel: u8, data: ?[*]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_peripheral_receive(channel: u8, buf: ?[*]u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_i2c_peripheral_status(channel: u8, out_mask: ?*u8) callconv(.c) ra8_err_t;
pub extern fn priv_i3c_i2c_len_buf_invalid(len: u32, buf: ?*const anyopaque) callconv(.c) bool;
pub extern fn priv_i3c_i2c_should_dispatch(mask: u8, cb: ?*const anyopaque) callconv(.c) bool;

// ---- ra8_icu.h -------------------------------------------------------------
pub const ra8_icu_irq_cfg_t = extern struct {
    sense: ra8_icu_irqmd_t = 0,
    filter_div: ra8_icu_fclksel_t = 0,
    filter_en: bool = false,
};

pub extern fn ra8_icu_init() callconv(.c) ra8_err_t;
pub extern fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: ?*const ra8_icu_irq_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_icu_read_irqcr(irq_num: u8, out_val: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_icu_nmi_enable(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_icu_nmi_disable(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_icu_nmi_clear(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_icu_nmi_status(out_status: ?*u32) callconv(.c) ra8_err_t;

// ---- ra8_ipc_types.h, ra8_ipc_xfer.h & ra8_ipc_sync.h ----------------------
pub const ra8_ipc_event_t = u32;
pub const k_ra8_ipc_event_none: ra8_ipc_event_t = 0x0000_0000;
pub const k_ra8_ipc_event_irq0: ra8_ipc_event_t = 0x0000_0001;
pub const k_ra8_ipc_event_irq1: ra8_ipc_event_t = 0x0000_0002;
pub const k_ra8_ipc_event_irq2: ra8_ipc_event_t = 0x0000_0004;
pub const k_ra8_ipc_event_irq3: ra8_ipc_event_t = 0x0000_0008;
pub const k_ra8_ipc_event_irq4: ra8_ipc_event_t = 0x0000_0010;
pub const k_ra8_ipc_event_irq5: ra8_ipc_event_t = 0x0000_0020;
pub const k_ra8_ipc_event_irq6: ra8_ipc_event_t = 0x0000_0040;
pub const k_ra8_ipc_event_irq7: ra8_ipc_event_t = 0x0000_0080;
pub const k_ra8_ipc_event_irq_all: ra8_ipc_event_t = 0x0000_00FF;
pub const k_ra8_ipc_event_msg_ready: ra8_ipc_event_t = 0x0001_0000;
pub const k_ra8_ipc_event_fifo_full: ra8_ipc_event_t = 0x0002_0000;
pub const k_ra8_ipc_event_err_empty: ra8_ipc_event_t = 0x0100_0000;
pub const k_ra8_ipc_event_err_full: ra8_ipc_event_t = 0x0200_0000;

pub const ra8_ipc_irq_event_id_t = u8;
pub const k_ra8_ipc_irq_event_0: ra8_ipc_irq_event_id_t = 0;
pub const k_ra8_ipc_irq_event_1: ra8_ipc_irq_event_id_t = 1;
pub const k_ra8_ipc_irq_event_2: ra8_ipc_irq_event_id_t = 2;
pub const k_ra8_ipc_irq_event_3: ra8_ipc_irq_event_id_t = 3;
pub const k_ra8_ipc_irq_event_4: ra8_ipc_irq_event_id_t = 4;
pub const k_ra8_ipc_irq_event_5: ra8_ipc_irq_event_id_t = 5;
pub const k_ra8_ipc_irq_event_6: ra8_ipc_irq_event_id_t = 6;
pub const k_ra8_ipc_irq_event_7: ra8_ipc_irq_event_id_t = 7;

pub const ra8_ipc_retry_limits_t = u16;
pub const k_ra8_ipc_retry_default: ra8_ipc_retry_limits_t = 16;
pub const k_ra8_ipc_retry_max: ra8_ipc_retry_limits_t = 1024;
pub const k_ra8_ipc_sem_take_max: ra8_ipc_retry_limits_t = 1024;

pub const ra8_ipc_world_t = u8;
pub const k_ra8_ipc_world_secure: ra8_ipc_world_t = 0;
pub const k_ra8_ipc_world_non_secure: ra8_ipc_world_t = 1;

pub const ra8_ipc_access_t = u8;
pub const k_ra8_ipc_access_privileged: ra8_ipc_access_t = 0;
pub const k_ra8_ipc_access_unprivileged: ra8_ipc_access_t = 1;

pub const ra8_ipc_attr_t = extern struct {
    world: ra8_ipc_world_t = 0,
    access: ra8_ipc_access_t = 0,
};

pub const ra8_ipc_config_t = extern struct {
    channel: u8 = 0,
    reset_fifo: bool = false,
    clear_status: bool = false,
    event_mask: u32 = 0,
};

pub const ra8_ipc_event_fn_t = ?*const fn (?*anyopaque, u8, u32, u32) callconv(.c) void;
pub const ra8_ipc_irq_fn_t = ?*const fn (?*anyopaque, u8, ra8_ipc_irq_event_id_t) callconv(.c) void;
pub const ra8_ipc_nmi_fn_t = ?*const fn (?*anyopaque, u8) callconv(.c) void;

pub const ra8_ipc_ring_t = extern struct {
    slots: ?[*]volatile u32 = null,
    head: ?*volatile u32 = null,
    tail: ?*volatile u32 = null,
    capacity: u32 = 0,
    channel: u8 = 0,
    sem_id: u8 = 0,
    notify_id: ra8_ipc_irq_event_id_t = 0,
};

pub extern fn ra8_ipc_init(cfg: ?*const ra8_ipc_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_reset_fifo(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_set_event_mask(channel: u8, mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_channel_for_send(core: ra8_ipc_core_id_t, pair: u8, out_channel: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_channel_for_recv(core: ra8_ipc_core_id_t, pair: u8, out_channel: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_send_event(channel: u8, event_id: ra8_ipc_irq_event_id_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_clear_event(channel: u8, event_id: ra8_ipc_irq_event_id_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_send_message(channel: u8, message: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_send_message_retry(channel: u8, message: u32, max_retries: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_send_burst(channel: u8, data: ?[*]const u32, count: u32, out_written: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_recv_message(channel: u8, out_msg: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_recv_message_retry(channel: u8, out_msg: ?*u32, max_retries: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_recv_burst(channel: u8, out_data: ?[*]u32, capacity: u32, out_read: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_get_status(channel: u8, out_sta: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_clear_status(channel: u8, mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_clear_errors(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_can_send(channel: u8, out_can_send: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_has_data(channel: u8, out_has_data: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_get_attribution(channel: u8, out_attr: ?*ra8_ipc_attr_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_get_nmi_attribution(unit: u8, out_attr: ?*ra8_ipc_attr_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_get_sem_attribution(group: ra8_ipc_sem_attr_group_t, out_attr: ?*ra8_ipc_attr_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_can_access(channel: u8, required: ?*const ra8_ipc_attr_t, out_can_access: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_sem_try_take(sem_id: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_sem_take_timeout(sem_id: u8, max_spins: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_sem_release(sem_id: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_sem_is_locked(sem_id: u8, out_locked: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_nmi_send(unit: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_nmi_clear(unit: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_nmi_get_status(unit: u8, out_pending: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_attach_nmi_handler(fn_cb: ra8_ipc_nmi_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_dispatch_nmi(unit: u8) callconv(.c) void;
pub extern fn ra8_ipc_attach_handler(fn_cb: ra8_ipc_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_attach_event_handler(channel: u8, event_id: ra8_ipc_irq_event_id_t, fn_cb: ra8_ipc_irq_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_dispatch(channel: u8) callconv(.c) void;
pub extern fn ra8_ipc_install_isr(unit: u8, priority: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_uninstall_isr(unit: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_ring_init(ring: ?*ra8_ipc_ring_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_ring_produce(ring: ?*ra8_ipc_ring_t, payload: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_ring_consume(ring: ?*ra8_ipc_ring_t, out_payload: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_ring_is_empty(ring: ?*const ra8_ipc_ring_t, out_empty: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_ring_is_full(ring: ?*const ra8_ipc_ring_t, out_full: ?*bool) callconv(.c) ra8_err_t;

// ---- ra8_iwdt.h ------------------------------------------------------------
pub const ra8_iwdt_status_mask_t = u16;
pub const k_ra8_iwdt_status_none: ra8_iwdt_status_mask_t = 0x0000;
pub const k_ra8_iwdt_status_underflow: ra8_iwdt_status_mask_t = 0x4000;
pub const k_ra8_iwdt_status_refresh: ra8_iwdt_status_mask_t = 0x8000;

pub const ra8_iwdt_event_fn_t = ?*const fn (?*anyopaque, u16) callconv(.c) void;

pub extern fn ra8_iwdt_init() callconv(.c) ra8_err_t;
pub extern fn ra8_iwdt_refresh_deferred() callconv(.c) void;
pub extern fn ra8_iwdt_get_status(out_mask: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_iwdt_clear_status() callconv(.c) ra8_err_t;
pub extern fn ra8_iwdt_get_counter(out_counter: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_iwdt_attach_handler(fn_cb: ra8_iwdt_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_iwdt_dispatch() callconv(.c) void;

// ---- ra8_lpm.h & ra8_lpm_ulpt.h --------------------------------------------
pub const ra8_lpm_config_t = extern struct {
    io_port_keep: bool = false,
    opa_bus_keep: bool = false,
    sscr_fast_return: bool = false,
    dcdc_softstart: ra8_lpm_dcssmode_t = 0,
    sscr_low_power: ra8_lpm_sscr1_ss2lp_t = 0,
};

pub const ra8_lpm_ldo_cfg_t = extern struct {
    pll1: ra8_lpm_ldo_state_t = 0,
    pll2: ra8_lpm_ldo_state_t = 0,
    hoco: ra8_lpm_ldo_state_t = 0,
};

pub const ra8_lpm_ram_retention_t = extern struct {
    pdramscr0_bits: u16 = 0,
    cpu0_tcm_keep: bool = false,
    cpu1_tcm_keep: bool = false,
};

pub const ra8_lpm_pd_timeout_t = u32;
pub const k_ra8_lpm_pd_timeout_default: ra8_lpm_pd_timeout_t = 100_000;

pub const ra8_lpm_clock_t = u8;
pub const k_ra8_lpm_clock_moco: ra8_lpm_clock_t = 0;
pub const k_ra8_lpm_clock_hoco: ra8_lpm_clock_t = 1;
pub const k_ra8_lpm_clock_loco: ra8_lpm_clock_t = 2;
pub const k_ra8_lpm_clock_main: ra8_lpm_clock_t = 3;
pub const k_ra8_lpm_clock_sub: ra8_lpm_clock_t = 4;
pub const k_ra8_lpm_clock_count: ra8_lpm_clock_t = 5;

pub const ra8_lpm_ulpt_const_t = u32;
pub const k_ra8_lpm_ulpt_loco_hz: ra8_lpm_ulpt_const_t = 32_768;
pub const k_ra8_lpm_ulpt_start_poll_max: ra8_lpm_ulpt_const_t = 0x40000;
pub const k_ra8_lpm_ulpt_default_isr_prio: ra8_lpm_ulpt_const_t = 4;

pub extern fn ra8_lpm_init(cfg: ?*const ra8_lpm_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_prcr_unlock() callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_prcr_relock() callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_set_wakeup_sources(wupen0: u32, wupen1: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_arm_wupen0_bits(bits: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_clear_wupen0_bits(bits: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_arm_wupen1_bits(bits: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_clear_wupen1_bits(bits: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_arm_dpsier(idx: ra8_lpm_dpsier_idx_t, value: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_clear_dpsifr(idx: ra8_lpm_dpsier_idx_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_set_dpsiegr(idx: ra8_lpm_dpsier_idx_t, value: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_snooze_set_request_sources(ulpt0_underflow: bool, ulpt1_underflow: bool, acmphs0: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_snooze_set_end_sources(ulpt0: bool, ulpt1: bool, usbfs: bool, usbhs: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_set_ram_retention(cfg: ?*const ra8_lpm_ram_retention_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_set_ldo_standby(cfg: ?*const ra8_lpm_ldo_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_set_clock_stop(clock: ra8_lpm_clock_t, stop: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_graphics_power_on(timeout_iters: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_get_clock_stop(clock: ra8_lpm_clock_t, stop: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_get_opccr(opccr: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_wait_for_opccr(poll_limit: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_enter_sleep(mode: ra8_sleep_mode_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_enter_deep_standby() callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_get_status(out: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_get_exit_cause(out: ?*u64) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_get_dpsi_state(enables: ?*[4]u8, flags: ?*[4]u8, edges: ?*[3]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_ulpt_ms_to_ticks(period_ms: u32, out_ticks: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_ulpt_wake_prepare(isr_cb: ra8_isr_handler_t, isr_ctx: ?*anyopaque, priority: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_ulpt_standby_ticks(period_ticks: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_ulpt_standby_ms(period_ms: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lpm_ulpt_wake_disarm() callconv(.c) ra8_err_t;

// ---- ra8_mipi_csi_types.h, ra8_mipi_csi_ctrl.h & ra8_mipi_csi_isr.h --------
pub const ra8_mipi_csi_lanes_t = u8;
pub const k_ra8_mipi_csi_lanes_1: ra8_mipi_csi_lanes_t = 1;
pub const k_ra8_mipi_csi_lanes_2: ra8_mipi_csi_lanes_t = 2;

pub const ra8_mipi_csi_config_t = extern struct {
    lanes: ra8_mipi_csi_lanes_t = 0,
    generic_rule: bool = false,
    eccv13: bool = false,
    lfsren: bool = false,
    zlmd: bool = false,
    edmd: bool = false,
    rvmd: bool = false,
    frrclk: u16 = 0,
    frrskw: u16 = 0,
    epd_enable: bool = false,
    epd_option_2: bool = false,
    epd_long_spacer: u16 = 0,
    epd_short_spacer: u16 = 0,
    vlsien: ra8_mipi_csi_vlsien_t = 0,
    eotp_enable: bool = false,
    dt_low_mask: u32 = 0,
    dt_high_mask: u32 = 0,
    rx_irq_mask: u32 = 0,
    dl_irq_mask: [2]u32 = @splat(0),
    vc_irq_mask: [16]u32 = @splat(0),
    pm_irq_mask: u32 = 0,
    short_irq_mask: u32 = 0,
    short_threshold: u8 = 0,
    short_store_enable: bool = false,
};

pub const ra8_mipi_csi_event_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;
pub const ra8_mipi_csi_dl_event_fn_t = ?*const fn (?*anyopaque, u8, u32) callconv(.c) void;
pub const ra8_mipi_csi_vc_event_fn_t = ?*const fn (?*anyopaque, u8, u32) callconv(.c) void;
pub const ra8_mipi_csi_pm_event_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;
pub const ra8_mipi_csi_short_event_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const ra8_mipi_csi_short_packet_t = extern struct {
    payload: u16 = 0,
    data_type: u8 = 0,
    vc: u8 = 0,
    raw: u32 = 0,
};

pub const ra8_mipi_csi_module_info_t = extern struct {
    version: u8 = 0,
    lanes_max: u8 = 0,
    fifo_stages: u8 = 0,
    raw: u32 = 0,
};

pub const ra8_mipi_csi_data_format_t = u8;
pub const k_ra8_mipi_csi_format_off: ra8_mipi_csi_data_format_t = 0;
pub const k_ra8_mipi_csi_format_yuv420: ra8_mipi_csi_data_format_t = 0x18;
pub const k_ra8_mipi_csi_format_yuv422_8: ra8_mipi_csi_data_format_t = 0x1E;
pub const k_ra8_mipi_csi_format_yuv422_10: ra8_mipi_csi_data_format_t = 0x1F;
pub const k_ra8_mipi_csi_format_rgb888: ra8_mipi_csi_data_format_t = 0x24;
pub const k_ra8_mipi_csi_format_raw8: ra8_mipi_csi_data_format_t = 0x2A;
pub const k_ra8_mipi_csi_format_raw10: ra8_mipi_csi_data_format_t = 0x2B;

pub const ra8_mipi_csi_error_report_t = extern struct {
    vc: u8 = 0,
    ecc_corrected: bool = false,
    ecc_two_bit_error: bool = false,
    crc_error: bool = false,
    raw_vcst: u32 = 0,
};

pub const ra8_mipi_csi_error_fn_t = ?*const fn (?*anyopaque, ?*const ra8_mipi_csi_error_report_t) callconv(.c) void;

pub extern fn ra8_mipi_csi_init(cfg: ?*const ra8_mipi_csi_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_reset() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_start_receive() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_stop_receive() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_get_status(out_mask: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_clear_status(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_set_rx_irq_enable(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_get_module_irq_status(out_mask: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_get_module_info(out: ?*ra8_mipi_csi_module_info_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_set_data_type_filter(low_mask: u32, high_mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_set_ecc_mode(eccv13: bool, lfsren: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_set_frame_error_mode(zlmd: bool, edmd: bool, rvmd: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_set_epd(enable: bool, option_2: bool, long_spacer: u16, short_spacer: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_set_lrte(vlsien: ra8_mipi_csi_vlsien_t, eotp_enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_dl_get_status(lane: u8, out_mask: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_dl_clear_status(lane: u8, mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_dl_set_irq_enable(lane: u8, mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_vc_get_status(vc: u8, out_mask: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_vc_clear_status(vc: u8, mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_vc_set_irq_enable(vc: u8, mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_pm_get_status(out_mask: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_pm_clear_status(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_pm_set_irq_enable(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_short_packet_configure(threshold: u8, store_enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_short_packet_set_irq_enable(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_short_packet_get_status(out_mask: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_short_packet_clear_status(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_read_short_packet(out: ?*ra8_mipi_csi_short_packet_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_short_packet_clear_fifo() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_short_packet_re_enable_store() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_attach_handler(fn_cb: ra8_mipi_csi_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_attach_dl_handler(fn_cb: ra8_mipi_csi_dl_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_attach_vc_handler(fn_cb: ra8_mipi_csi_vc_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_attach_pm_handler(fn_cb: ra8_mipi_csi_pm_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_attach_short_packet_handler(fn_cb: ra8_mipi_csi_short_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_dispatch() callconv(.c) void;
pub extern fn ra8_mipi_csi_dispatch_dl() callconv(.c) void;
pub extern fn ra8_mipi_csi_dispatch_vc() callconv(.c) void;
pub extern fn ra8_mipi_csi_dispatch_pm() callconv(.c) void;
pub extern fn ra8_mipi_csi_dispatch_short_packet() callconv(.c) void;
pub extern fn ra8_mipi_csi_set_virtual_channels(vc_mask: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_set_data_format(vc: u8, format: ra8_mipi_csi_data_format_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_attach_error_handler(fn_cb: ra8_mipi_csi_error_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_csi_exit_stop() callconv(.c) ra8_err_t;

// ---- ra8_mipi_dsi_types.h & ra8_mipi_dsi_api.h -----------------------------
pub const ra8_mipi_dsi_lane_count_t = u8;
pub const k_ra8_mipi_dsi_lanes_1: ra8_mipi_dsi_lane_count_t = 1;
pub const k_ra8_mipi_dsi_lanes_2: ra8_mipi_dsi_lane_count_t = 2;

pub const ra8_mipi_dsi_clock_mode_t = u8;
pub const k_ra8_mipi_dsi_clock_non_continuous: ra8_mipi_dsi_clock_mode_t = 0;
pub const k_ra8_mipi_dsi_clock_continuous: ra8_mipi_dsi_clock_mode_t = 1;

pub const ra8_mipi_dsi_vc_t = u8;
pub const k_ra8_mipi_dsi_vc0: ra8_mipi_dsi_vc_t = 0;
pub const k_ra8_mipi_dsi_vc1: ra8_mipi_dsi_vc_t = 1;
pub const k_ra8_mipi_dsi_vc2: ra8_mipi_dsi_vc_t = 2;
pub const k_ra8_mipi_dsi_vc3: ra8_mipi_dsi_vc_t = 3;

pub const ra8_mipi_dsi_dt_t = u8;
pub const k_ra8_mipi_dsi_dt_none: ra8_mipi_dsi_dt_t = 0x00;
pub const k_ra8_mipi_dsi_dt_v_sync_start: ra8_mipi_dsi_dt_t = 0x01;
pub const k_ra8_mipi_dsi_dt_color_mode_off: ra8_mipi_dsi_dt_t = 0x02;
pub const k_ra8_mipi_dsi_dt_gen_short_write_0: ra8_mipi_dsi_dt_t = 0x03;
pub const k_ra8_mipi_dsi_dt_gen_read_0: ra8_mipi_dsi_dt_t = 0x04;
pub const k_ra8_mipi_dsi_dt_dcs_short_write_0: ra8_mipi_dsi_dt_t = 0x05;
pub const k_ra8_mipi_dsi_dt_dcs_read: ra8_mipi_dsi_dt_t = 0x06;
pub const k_ra8_mipi_dsi_dt_compression_mode: ra8_mipi_dsi_dt_t = 0x07;
pub const k_ra8_mipi_dsi_dt_end_of_transmission: ra8_mipi_dsi_dt_t = 0x08;
pub const k_ra8_mipi_dsi_dt_null_packet: ra8_mipi_dsi_dt_t = 0x09;
pub const k_ra8_mipi_dsi_dt_pixel_rgb565: ra8_mipi_dsi_dt_t = 0x0E;
pub const k_ra8_mipi_dsi_dt_v_sync_end: ra8_mipi_dsi_dt_t = 0x11;
pub const k_ra8_mipi_dsi_dt_color_mode_on: ra8_mipi_dsi_dt_t = 0x12;
pub const k_ra8_mipi_dsi_dt_gen_short_write_1: ra8_mipi_dsi_dt_t = 0x13;
pub const k_ra8_mipi_dsi_dt_gen_read_1: ra8_mipi_dsi_dt_t = 0x14;
pub const k_ra8_mipi_dsi_dt_dcs_short_write_1: ra8_mipi_dsi_dt_t = 0x15;
pub const k_ra8_mipi_dsi_dt_execute_queue: ra8_mipi_dsi_dt_t = 0x16;
pub const k_ra8_mipi_dsi_dt_blanking_packet: ra8_mipi_dsi_dt_t = 0x19;
pub const k_ra8_mipi_dsi_dt_pixel_rgb666: ra8_mipi_dsi_dt_t = 0x1E;
pub const k_ra8_mipi_dsi_dt_h_sync_start: ra8_mipi_dsi_dt_t = 0x21;
pub const k_ra8_mipi_dsi_dt_shutdown_peripheral: ra8_mipi_dsi_dt_t = 0x22;
pub const k_ra8_mipi_dsi_dt_gen_short_write_2: ra8_mipi_dsi_dt_t = 0x23;
pub const k_ra8_mipi_dsi_dt_gen_read_2: ra8_mipi_dsi_dt_t = 0x24;
pub const k_ra8_mipi_dsi_dt_gen_long_write: ra8_mipi_dsi_dt_t = 0x29;
pub const k_ra8_mipi_dsi_dt_pixel_rgb666_loose: ra8_mipi_dsi_dt_t = 0x2E;
pub const k_ra8_mipi_dsi_dt_h_sync_end: ra8_mipi_dsi_dt_t = 0x31;
pub const k_ra8_mipi_dsi_dt_turn_on_peripheral: ra8_mipi_dsi_dt_t = 0x32;
pub const k_ra8_mipi_dsi_dt_set_max_return_pkt: ra8_mipi_dsi_dt_t = 0x37;
pub const k_ra8_mipi_dsi_dt_dcs_long_write: ra8_mipi_dsi_dt_t = 0x39;
pub const k_ra8_mipi_dsi_dt_pixel_rgb888: ra8_mipi_dsi_dt_t = 0x3E;

pub const ra8_mipi_dsi_lane_sel_t = u8;
pub const k_ra8_mipi_dsi_lane_none: ra8_mipi_dsi_lane_sel_t = 0;
pub const k_ra8_mipi_dsi_lane_clock: ra8_mipi_dsi_lane_sel_t = 1 << 0;
pub const k_ra8_mipi_dsi_lane_data: ra8_mipi_dsi_lane_sel_t = 1 << 1;
pub const k_ra8_mipi_dsi_lane_all: ra8_mipi_dsi_lane_sel_t = (1 << 0) | (1 << 1);

pub const ra8_mipi_dsi_event_t = u8;
pub const k_ra8_mipi_dsi_event_seq0: ra8_mipi_dsi_event_t = 0;
pub const k_ra8_mipi_dsi_event_seq1: ra8_mipi_dsi_event_t = 1;
pub const k_ra8_mipi_dsi_event_video: ra8_mipi_dsi_event_t = 2;
pub const k_ra8_mipi_dsi_event_receive: ra8_mipi_dsi_event_t = 3;
pub const k_ra8_mipi_dsi_event_fatal: ra8_mipi_dsi_event_t = 4;
pub const k_ra8_mipi_dsi_event_phy: ra8_mipi_dsi_event_t = 5;

pub const ra8_mipi_dsi_timing_t = extern struct {
    clock_stop_time: u16 = 0,
    clock_beforehand_time: u8 = 0,
    clock_keep_time: u8 = 0,
    go_lp_and_back: u16 = 0,
};

pub const ra8_mipi_dsi_timeouts_t = extern struct {
    hs_tx_timeout: u32 = 0,
    lp_rx_host_timeout: u32 = 0,
    turnaround_timeout: u32 = 0,
    bta_timeout: u32 = 0,
    lp_rw_timeout: u32 = 0,
    hs_rw_timeout: u32 = 0,
};

pub const ra8_mipi_dsi_video_cfg_t = extern struct {
    pixel_format: ra8_mipi_dsi_dt_t = 0,
    virtual_channel: ra8_mipi_dsi_vc_t = 0,
    sync_pulse: bool = false,
    hsa_no_lp: bool = false,
    hbp_no_lp: bool = false,
    hfp_no_lp: bool = false,
    vsync_active_high: bool = false,
    hsync_active_high: bool = false,
    vertical_sync_lines: u16 = 0,
    vertical_active_lines: u16 = 0,
    vertical_back_porch: u16 = 0,
    vertical_front_porch: u16 = 0,
    horizontal_sync_lines: u16 = 0,
    horizontal_active_pixels: u16 = 0,
    horizontal_back_porch: u16 = 0,
    horizontal_front_porch: u16 = 0,
    video_mode_delay: u16 = 0,
};

pub const ra8_mipi_dsi_command_t = extern struct {
    cmd_id: ra8_mipi_dsi_dt_t = 0,
    virtual_channel: ra8_mipi_dsi_vc_t = 0,
    bta: ra8_mipi_dsi_bta_t = 0,
    low_power: bool = false,
    ack_request: bool = false,
    aux_operation: bool = false,
    action_code: u8 = 0,
    tx_len: u16 = 0,
    p_tx_buffer: ?[*]const u8 = null,
    p_rx_buffer: ?[*]u8 = null,
};

pub const ra8_mipi_dsi_rx_result_t = extern struct {
    data: [2]u8 = @splat(0),
    cmd_id: ra8_mipi_dsi_dt_t = 0,
    virtual_channel: ra8_mipi_dsi_vc_t = 0,
    long_packet: bool = false,
    rx_success: bool = false,
    rx_fatal_error: bool = false,
    rx_fail: bool = false,
    rx_packet_data_fail: bool = false,
    rx_correctable_error: bool = false,
    rx_ack_and_error: bool = false,
    info_overwritten: bool = false,
};

pub const ra8_mipi_dsi_link_status_t = extern struct {
    sequence_ch0_running: bool = false,
    sequence_ch1_running: bool = false,
    video_running: bool = false,
    hs_busy: bool = false,
    lp_busy: bool = false,
};

pub const ra8_mipi_dsi_ack_error_t = extern struct {
    error_report: u16 = 0,
    virtual_channel: ra8_mipi_dsi_vc_t = 0,
};

pub const ra8_mipi_dsi_config_t = extern struct {
    lane_count: ra8_mipi_dsi_lane_count_t = 0,
    clock_mode: ra8_mipi_dsi_clock_mode_t = 0,
    max_return_packet_size: u16 = 0,
    ulps_wakeup_period: u8 = 0,
    ecc_check_enable: bool = false,
    eotp_enable: bool = false,
    scramble_enable: bool = false,
    tearing_detect_enable: bool = false,
    crc_check_vc_mask: u8 = 0,
    timing: ra8_mipi_dsi_timing_t = .{},
    timeouts: ra8_mipi_dsi_timeouts_t = .{},
};

pub const ra8_mipi_dsi_video_timing_t = extern struct {
    horizontal_sync: u16 = 0,
    horizontal_back_porch: u16 = 0,
    horizontal_active: u16 = 0,
    horizontal_front_porch: u16 = 0,
    vertical_sync: u16 = 0,
    vertical_back_porch: u16 = 0,
    vertical_active: u16 = 0,
    vertical_front_porch: u16 = 0,
};

pub const ra8_mipi_dsi_event_fn_t = ?*const fn (?*anyopaque, ra8_mipi_dsi_event_t, u32) callconv(.c) void;

pub extern fn ra8_mipi_dsi_init(cfg: ?*const ra8_mipi_dsi_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_exit_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_soft_reset() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_hs_clock_start() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_hs_clock_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_send_short_packet(cmd_id: ra8_mipi_dsi_dt_t, vc: ra8_mipi_dsi_vc_t, param0: u8, param1: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_send_long_packet(cmd_id: ra8_mipi_dsi_dt_t, vc: ra8_mipi_dsi_vc_t, data: ?[*]const u8, tx_len: u16, low_power: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_send_command(cmd: ?*const ra8_mipi_dsi_command_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_read_packet(cmd_id: ra8_mipi_dsi_dt_t, vc: ra8_mipi_dsi_vc_t, param0: u8, param1: u8, p_rx_buffer: ?[*]u8, rx_len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_ulps_enter(lanes: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_ulps_exit(lanes: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_video_configure(vcfg: ?*const ra8_mipi_dsi_video_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_video_start(vcfg: ?*const ra8_mipi_dsi_video_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_video_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_get_status(out_mask: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_link_status_get(out_status: ?*ra8_mipi_dsi_link_status_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_clear_status(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_ack_error_get(out_err: ?*ra8_mipi_dsi_ack_error_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_rx_result_get(slot: u8, out_result: ?*ra8_mipi_dsi_rx_result_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_rx_payload_read(dest: ?[*]u8, max_len: u16, out_len: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_te_event_pending(out_pending: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_te_event_clear() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_irq_enable(event: ra8_mipi_dsi_event_t, mask: u32, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_attach_handler(fn_cb: ra8_mipi_dsi_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_dispatch() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_seq0() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_seq1() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_video() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_receive() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_fatal() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_phy() callconv(.c) void;
pub extern fn ra8_mipi_dsi_set_video_timing(timing: ?*const ra8_mipi_dsi_video_timing_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_send_command_short(dt: ra8_mipi_dsi_dt_t, params: ?*const [2]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_send_command_long(dt: ra8_mipi_dsi_dt_t, payload: ?[*]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_send_command_payload(packet_type: ra8_mipi_dsi_dt_t, payload: ?[*]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_enter_ulps() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_exit_ulps() callconv(.c) ra8_err_t;
pub extern fn ra8_mipi_dsi_get_link_status(out: ?*ra8_mipi_dsi_link_status_t) callconv(.c) ra8_err_t;
