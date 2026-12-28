// FILE-SIZE-OK: pure-Zig test ABI compatibility definitions migrated from deleted C headers
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/hal` part 1 (48 suites,
//! `RA8FW-1851`): ADC/TSN, CANFD, CGC, DAC_B, DMA/DMAC, ETHER_PHY, FUELGAUGE,
//! GLCDC, GPIO, GPT, HW_ERR, I2C, I3C, I3C_I2C, ICU, IPC, ISR, IWDT, LPM/ULPT,
//! MIPI_CSI, and MIPI_DSI.

pub const common = @import("hal_mocks_api");
pub const soc = @import("ra8_regs");

// ---- Re-exports from hal_mocks_api -------------------------------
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

// ---- Re-exports from ra8_regs ----------------------------------------------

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
pub const RCanfd = soc.canfd.r_canfd_t;
pub const ra8_canfd = soc.canfd.ra8_canfd;
pub const Ra8CtmsMode = soc.canfd.ra8_ctms_mode_t;

// soc.cgc
pub const k_ra8_hococr_hcstp = soc.cgc.k_ra8_hococr_hcstp;
pub const k_ra8_plodiv_div4 = soc.cgc.k_ra8_plodiv_div4;
pub const Ra8Plodiv = soc.cgc.ra8_plodiv_t;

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

// soc.fuelgauge_max17048 (libs/hal/ra8_hal/src/ext/fuelgauge_max17048.zig)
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
pub const Ra8GlcdcPixelFmt = soc.glcdc.ra8_glcdc_pixel_fmt_t;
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
pub const RI2cRegs = soc.i2c.r_i2c_regs_t;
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
pub const RI3cI2cRegs = soc.i3c_i2c.r_i3c_i2c_regs_t;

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
pub const Ra8IcuFclksel = soc.icu.ra8_icu_fclksel_t;
pub const ra8_icu_ielsr = soc.icu.ra8_icu_ielsr;
pub const ra8_icu_irqcr = soc.icu.ra8_icu_irqcr;
pub const Ra8IcuIrqmd = soc.icu.ra8_icu_irqmd_t;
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
pub const Ra8IpcCoreId = soc.ipc.ra8_ipc_core_id_t;
pub const ra8_ipc_ipcpar = soc.ipc.ra8_ipc_ipcpar;
pub const ra8_ipc_ipcsar = soc.ipc.ra8_ipc_ipcsar;
pub const ra8_ipc_nmi = soc.ipc.ra8_ipc_nmi;
pub const ra8_ipc_sem = soc.ipc.ra8_ipc_sem;
pub const Ra8IpcSemAttrGroup = soc.ipc.ra8_ipc_sem_attr_group_t;

// soc.iwdt
pub const k_ra8_iwdt_refresh_b = soc.iwdt.k_ra8_iwdt_refresh_b;
pub const RIwdtRegs = soc.iwdt.r_iwdt_regs_t;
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
pub const Ra8LpmDcssmode = soc.lpm.ra8_lpm_dcssmode_t;
pub const Ra8LpmDpsierIdx = soc.lpm.ra8_lpm_dpsier_idx_t;
pub const ra8_lpm_icu_reg32 = soc.lpm.ra8_lpm_icu_reg32;
pub const Ra8LpmLdoState = soc.lpm.ra8_lpm_ldo_state_t;
pub const ra8_lpm_scb_scr = soc.lpm.ra8_lpm_scb_scr;
pub const Ra8LpmSscr1Ss2lp = soc.lpm.ra8_lpm_sscr1_ss2lp_t;
pub const ra8_lpm_sysc_reg16 = soc.lpm.ra8_lpm_sysc_reg16;
pub const ra8_lpm_sysc_reg8 = soc.lpm.ra8_lpm_sysc_reg8;
pub const Ra8SleepMode = soc.lpm.ra8_sleep_mode_t;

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
pub const Ra8MipiCsiVlsien = soc.mipi_csi.ra8_mipi_csi_vlsien_t;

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
pub const Ra8MipiDsiBta = soc.mipi_dsi.ra8_mipi_dsi_bta_t;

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
pub const Ra8PfsDscr = soc.pfs.ra8_pfs_dscr_t;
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
pub const RTsnCalRegs = soc.tsn.r_tsn_cal_regs_t;

// soc.ulpt
pub const ra8_ulpt = soc.ulpt.ra8_ulpt;

// ---- ra8_adc.h -------------------------------------------------------------
pub const Ra8AdcResolution = u8;
pub const k_ra8_adc_res_16bit: Ra8AdcResolution = 0;
pub const k_ra8_adc_res_14bit: Ra8AdcResolution = 1;
pub const k_ra8_adc_res_12bit: Ra8AdcResolution = 2;
pub const k_ra8_adc_res_10bit: Ra8AdcResolution = 3;

pub const Ra8AdcTrigger = u8;
pub const k_ra8_adc_trig_software: Ra8AdcTrigger = 0;
pub const k_ra8_adc_trig_external: Ra8AdcTrigger = 1;
pub const k_ra8_adc_trig_elc: Ra8AdcTrigger = 2;

pub const Ra8AdcCfg = extern struct {
    resolution: Ra8AdcResolution = 0,
    trigger: Ra8AdcTrigger = 0,
    right_aligned: bool = false,
    scan_mode: bool = false,
};

pub const Ra8AdcStatusMask = u16;
pub const k_ra8_adc_status_none: Ra8AdcStatusMask = 0x0000;
pub const k_ra8_adc_status_busy: Ra8AdcStatusMask = 0x8000;
pub const k_ra8_adc_status_ie: Ra8AdcStatusMask = 0x1000;

pub const Ra8AdcCompleteFn = ?*const fn (?*anyopaque, u16) callconv(.c) void;

pub const Ra8AdcTriggerSrc = u8;
pub const k_ra8_adc_trig_src_software: Ra8AdcTriggerSrc = 0;
pub const k_ra8_adc_trig_src_elc: Ra8AdcTriggerSrc = 1;
pub const k_ra8_adc_trig_src_gpt: Ra8AdcTriggerSrc = 2;
pub const k_ra8_adc_trig_src_pin: Ra8AdcTriggerSrc = 3;

pub const Ra8AdcPriority = u8;
pub const k_ra8_adc_priority_low: Ra8AdcPriority = 0;
pub const k_ra8_adc_priority_high: Ra8AdcPriority = 1;

pub const Ra8AdcOversample = u8;
pub const k_ra8_adc_oversample_off: Ra8AdcOversample = 0;
pub const k_ra8_adc_oversample_4x: Ra8AdcOversample = 1;
pub const k_ra8_adc_oversample_16x: Ra8AdcOversample = 2;
pub const k_ra8_adc_oversample_64x: Ra8AdcOversample = 3;

pub const Ra8AdcScanGroupCaps = u8;
pub const k_ra8_adc_scan_group_max_channels: Ra8AdcScanGroupCaps = 8;

pub const Ra8AdcScanGroupCfg = extern struct {
    num_channels: u8 = 0,
    channels: [k_ra8_adc_scan_group_max_channels]u8 = @splat(0),
    trigger: Ra8AdcTriggerSrc = 0,
    priority: Ra8AdcPriority = 0,
};

pub const Ra8AdcSelfdiagMode = u8;
pub const k_ra8_adc_selfdiag_mode_1: Ra8AdcSelfdiagMode = 1;
pub const k_ra8_adc_selfdiag_mode_2: Ra8AdcSelfdiagMode = 2;
pub const k_ra8_adc_selfdiag_mode_3: Ra8AdcSelfdiagMode = 3;

pub const Ra8AdcInternalChan = u8;
pub const k_ra8_adc_chan_temperature: Ra8AdcInternalChan = 0x64;
pub const k_ra8_adc_chan_int_ref_volt: Ra8AdcInternalChan = 0x65;

pub extern fn ra8_adc_init() callconv(.c) Ra8Err;
pub extern fn ra8_adc_init_configured(cfg: ?*const Ra8AdcCfg) callconv(.c) Ra8Err;
pub extern fn ra8_adc_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_adc_read_channel(channel: u8, out_raw: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_adc_set_resolution(resolution: Ra8AdcResolution) callconv(.c) Ra8Err;
pub extern fn ra8_adc_get_status(out_mask: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_adc_clear_status() callconv(.c) Ra8Err;
pub extern fn ra8_adc_attach_handler(fn_cb: Ra8AdcCompleteFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_adc_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_adc_exit_stop() callconv(.c) Ra8Err;
pub extern fn ra8_adc_dispatch_cnv_end(channel: u8) callconv(.c) void;
pub extern fn ra8_adc_configure_scan_group(group: u8, cfg: ?*const Ra8AdcScanGroupCfg) callconv(.c) Ra8Err;
pub extern fn ra8_adc_start_group(group: u8) callconv(.c) Ra8Err;
pub extern fn ra8_adc_stop_group(group: u8) callconv(.c) Ra8Err;
pub extern fn ra8_adc_read_group_results(group: u8, out_buf: ?[*]u16, out_count: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_adc_set_continuous_scan(group: u8, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_adc_set_compare_window(channel: u8, low: u16, high: u16) callconv(.c) Ra8Err;
pub extern fn ra8_adc_set_oversampling(channel: u8, mode: Ra8AdcOversample) callconv(.c) Ra8Err;
pub extern fn ra8_adc_self_diagnose(mode: Ra8AdcSelfdiagMode, out_code: ?*u16, out_pass: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_adc_read_internal_channel(chan: Ra8AdcInternalChan, out_raw: ?*u16) callconv(.c) Ra8Err;

// ---- ra8_tsn.h -------------------------------------------------------------
pub const Ra8TsnCalTemp = i16;
pub const k_ra8_tsn_cal_temp_high_125: Ra8TsnCalTemp = 125;
pub const k_ra8_tsn_cal_temp_high_105: Ra8TsnCalTemp = 105;
pub const k_ra8_tsn_cal_temp_low_n40: Ra8TsnCalTemp = -40;

pub const Ra8TsnConfig = extern struct {
    high_ref_degc: Ra8TsnCalTemp = 0,
    low_ref_degc: Ra8TsnCalTemp = 0,
    stab_us: u16 = 0,
};

pub extern fn ra8_tsn_init(cfg: ?*const Ra8TsnConfig) callconv(.c) Ra8Err;
pub extern fn ra8_tsn_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_tsn_read_raw(raw: u16, out_code: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_tsn_convert_to_milli_c(raw_code: u16, out_milli_c: ?*i32) callconv(.c) Ra8Err;
pub extern fn ra8_tsn_read_die_temp_milli_c(out_milli_c: ?*i32) callconv(.c) Ra8Err;
pub extern fn ra8_tsn_get_status(out_tscr: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_tsn_clear_status() callconv(.c) Ra8Err;
pub extern fn ra8_tsn_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_tsn_exit_stop() callconv(.c) Ra8Err;

// ---- ra8_canfd.h -----------------------------------------------------------
pub const Ra8CanfdFrame = extern struct {
    id: u32 = 0,
    dlc: u8 = 0,
    is_extended: u8 = 0,
    is_fd: u8 = 0,
    is_brs: u8 = 0,
    data: [k_ra8_canfd_data_bytes_max]u8 = @splat(0),
};

pub const Ra8CanfdEventFn = ?*const fn (?*anyopaque, u8, u32) callconv(.c) void;

pub const Ra8CanfdAflCapacity = u8;
pub const k_ra8_canfd_afl_rule_capacity: Ra8CanfdAflCapacity = 16;

pub const Ra8CanfdAflRule = extern struct {
    id: u32 = 0,
    mask: u32 = 0,
    extended: bool = false,
    rtr: bool = false,
    target_rx: u8 = 0,
};

pub const Ra8CanfdTdcCfg = extern struct {
    enable: bool = false,
    manual: bool = false,
    offset: u8 = 0,
};

pub extern fn ra8_canfd_init(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_set_bitrate(channel: u8, bitrate_bps: u32, data_bitrate_bps: u32) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_transmit(channel: u8, frame: ?*const Ra8CanfdFrame) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_receive(channel: u8, out_frame: ?*Ra8CanfdFrame) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_get_error_state(channel: u8, tx_err: ?*u8, rx_err: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_get_status(channel: u8, out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_clear_status(channel: u8, mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_attach_handler(fn_cb: Ra8CanfdEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_dispatch(channel: u8) callconv(.c) void;
pub extern fn ra8_canfd_filter_set(filter_id: u16, accept_id: u32, mask: u32, dlc: u8) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_set_accept_filter(channel: u8, rules: ?[*]const Ra8CanfdAflRule, count: u8) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_set_brs(channel: u8, fast_bitrate: u32) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_set_tdc(channel: u8, cfg: ?*const Ra8CanfdTdcCfg) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_set_iso_mode(enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_set_test_mode(channel: u8, mode: c_uint) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_enter_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_exit_stop(channel: u8) callconv(.c) Ra8Err;

// ---- ra8_cgc.h -------------------------------------------------------------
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

pub const Ra8CgcOstdFn = ?*const fn (?*anyopaque) callconv(.c) void;

pub extern fn ra8_cgc_init() callconv(.c) Ra8Err;
pub extern fn ra8_cgc_npuclk_init() callconv(.c) Ra8Err;
pub extern fn ra8_cgc_use_hoco() callconv(.c) Ra8Err;
pub extern fn ra8_cgc_get_clock_hz(id: Ra8ClockId, out_hz: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_cgc_switch_pll1_target(new_cpuclk_hz: u32) callconv(.c) Ra8Err;
pub extern fn ra8_cgc_enable_stop_detection(handler: Ra8CgcOstdFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_cgc_disable_stop_detection() callconv(.c) Ra8Err;
pub extern fn ra8_cgc_usbhs_pll_enable() callconv(.c) Ra8Err;
pub extern fn ra8_cgc_eswclk_init() callconv(.c) Ra8Err;
pub extern fn ra8_cgc_eswclk_hz(out_hz: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_cgc_pll2_enable(mul_int: u8, mul_quarters: u8, p_div_code: Ra8Plodiv) callconv(.c) Ra8Err;
pub extern fn ra8_cgc_usbfs_clock_enable() callconv(.c) Ra8Err;
pub extern fn ra8_cgc_fake_trigger_stop_detection() callconv(.c) void;

// ---- ra8_dac_b.h -----------------------------------------------------------
pub const Ra8DacBVref = u8;
pub const k_ra8_dac_b_vref_normal: Ra8DacBVref = 0;
pub const k_ra8_dac_b_vref_low: Ra8DacBVref = 1;

pub const Ra8DacBDataFormat = u8;
pub const k_ra8_dac_b_format_right: Ra8DacBDataFormat = 0;
pub const k_ra8_dac_b_format_left: Ra8DacBDataFormat = 1;

pub const Ra8DacBCfg = extern struct {
    vref: Ra8DacBVref = 0,
    data_format: Ra8DacBDataFormat = 0,
    internal_output_enabled: bool = false,
    enable_channel0: bool = false,
    enable_channel1: bool = false,
};

pub const Ra8DacBUpdateFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;

pub extern fn ra8_dac_b_init() callconv(.c) Ra8Err;
pub extern fn ra8_dac_b_init_configured(cfg: ?*const Ra8DacBCfg) callconv(.c) Ra8Err;
pub extern fn ra8_dac_b_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_dac_b_write(channel: u8, value: u16) callconv(.c) Ra8Err;
pub extern fn ra8_dac_b_set_vref(vref: Ra8DacBVref) callconv(.c) Ra8Err;
pub extern fn ra8_dac_b_set_output_enable(channel: u8, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_dac_b_get_status(out_mask: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_dac_b_clear_status() callconv(.c) Ra8Err;
pub extern fn ra8_dac_b_attach_handler(fn_cb: Ra8DacBUpdateFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_dac_b_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_dac_b_exit_stop() callconv(.c) Ra8Err;
pub extern fn ra8_dac_b_dispatch_update(channel: u8) callconv(.c) void;

// ---- ra8_dmac.h & ra8_dmac_internal.h --------------------------------------
pub const Ra8DmacMode = u8;
pub const k_ra8_dmac_mode_normal: Ra8DmacMode = 0;
pub const k_ra8_dmac_mode_repeat: Ra8DmacMode = 1;
pub const k_ra8_dmac_mode_block: Ra8DmacMode = 2;
pub const k_ra8_dmac_mode_repeat_block: Ra8DmacMode = 3;

pub const Ra8DmacRepeatArea = u8;
pub const k_ra8_dmac_repeat_area_dest: Ra8DmacRepeatArea = 0;
pub const k_ra8_dmac_repeat_area_src: Ra8DmacRepeatArea = 1;
pub const k_ra8_dmac_repeat_area_none: Ra8DmacRepeatArea = 2;

pub const Ra8DmacConfig = extern struct {
    src: u32 = 0,
    dst: u32 = 0,
    count: u16 = 0,
    width: Ra8DmacWidth = 0,
    src_inc: bool = false,
    dst_inc: bool = false,
    mode: Ra8DmacMode = 0,
    block_count: u16 = 0,
    repeat_area: Ra8DmacRepeatArea = 0,
    irq_each: bool = false,
    enable_dtie: bool = false,
};

pub const Ra8DmacAddrMode = u8;
pub const k_ra8_dmac_addr_fixed: Ra8DmacAddrMode = 0;
pub const k_ra8_dmac_addr_offset: Ra8DmacAddrMode = 1;
pub const k_ra8_dmac_addr_increment: Ra8DmacAddrMode = 2;
pub const k_ra8_dmac_addr_decrement: Ra8DmacAddrMode = 3;

pub const Ra8DmacCallbackFn = ?*const fn (?*anyopaque) callconv(.c) void;

pub extern fn ra8_dmac_start(channel: u8, cfg: ?*const Ra8DmacConfig) callconv(.c) Ra8Err;
pub extern fn ra8_dmac_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_dmac_start_repeat(channel: u8, cfg: ?*const Ra8DmacConfig) callconv(.c) Ra8Err;
pub extern fn ra8_dmac_start_block(channel: u8, cfg: ?*const Ra8DmacConfig) callconv(.c) Ra8Err;
pub extern fn ra8_dmac_set_address_mode(channel: u8, src_mode: Ra8DmacAddrMode, dest_mode: Ra8DmacAddrMode) callconv(.c) Ra8Err;
pub extern fn ra8_dmac_attach_half_complete_handler(channel: u8, fn_cb: Ra8DmacCallbackFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_dmac_attach_callback(channel: u8, fn_cb: Ra8DmacCallbackFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_dmac_dispatch(channel: u8) callconv(.c) void;
pub extern fn ra8_dmac_dispatch_half(channel: u8) callconv(.c) void;
pub extern fn ra8_dmac_software_trigger(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_dmac_is_active(channel: u8, out_active: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_dmac_wait_idle(channel: u8, poll_limit: u32) callconv(.c) Ra8Err;

pub extern fn priv_ra8_dmac_internal_mode_disables_dts(mode_normal_val: u32, mode_repeat_block_val: u32, mode: u32) callconv(.c) bool;
pub extern fn priv_ra8_dmac_internal_dmint_extra_irq(irq_each: bool, mode_repeat_block_val: u32, mode: u32) callconv(.c) bool;

// ---- ra8_ether_phy.h -------------------------------------------------------
pub const Ra8EtherPhySpeed = u8;
pub const k_ra8_ether_phy_speed_no_link: Ra8EtherPhySpeed = 0;
pub const k_ra8_ether_phy_speed_10h: Ra8EtherPhySpeed = 1;
pub const k_ra8_ether_phy_speed_10f: Ra8EtherPhySpeed = 2;
pub const k_ra8_ether_phy_speed_100h: Ra8EtherPhySpeed = 3;
pub const k_ra8_ether_phy_speed_100f: Ra8EtherPhySpeed = 4;
pub const k_ra8_ether_phy_speed_1000h: Ra8EtherPhySpeed = 5;
pub const k_ra8_ether_phy_speed_1000f: Ra8EtherPhySpeed = 6;

pub const Ra8EtherPhyMii = u8;
pub const k_ra8_ether_phy_mii: Ra8EtherPhyMii = 0;
pub const k_ra8_ether_phy_rmii: Ra8EtherPhyMii = 1;
pub const k_ra8_ether_phy_gmii: Ra8EtherPhyMii = 2;
pub const k_ra8_ether_phy_rgmii: Ra8EtherPhyMii = 3;

pub const Ra8EtherPhyClause22Reg = u8;
pub const k_ra8_ether_phy_reg_control: Ra8EtherPhyClause22Reg = 0;
pub const k_ra8_ether_phy_reg_status: Ra8EtherPhyClause22Reg = 1;
pub const k_ra8_ether_phy_reg_id_low: Ra8EtherPhyClause22Reg = 2;
pub const k_ra8_ether_phy_reg_id_high: Ra8EtherPhyClause22Reg = 3;
pub const k_ra8_ether_phy_reg_an_advert: Ra8EtherPhyClause22Reg = 4;
pub const k_ra8_ether_phy_reg_an_partner: Ra8EtherPhyClause22Reg = 5;
pub const k_ra8_ether_phy_reg_an_expand: Ra8EtherPhyClause22Reg = 6;

pub const Ra8EtherPhyAddrLimit = u8;
pub const k_ra8_ether_phy_addr_max: Ra8EtherPhyAddrLimit = 31;

pub const Ra8EtherPhyIo = extern struct {
    read: ?*const fn (?*anyopaque, u8, u8, ?*u16) callconv(.c) Ra8Err = null,
    write: ?*const fn (?*anyopaque, u8, u8, u16) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8EtherPhyLink = extern struct {
    link_up: u8 = 0,
    auto_neg_done: u8 = 0,
    speed: Ra8EtherPhySpeed = 0,
    bmsr: u16 = 0,
};

pub const Ra8EtherPhyCfg = extern struct {
    io: Ra8EtherPhyIo = .{},
    phy_address: u8 = 0,
    mii_type: Ra8EtherPhyMii = 0,
    reset_wait_us: u16 = 0,
};

pub extern fn ra8_ether_phy_open(cfg: ?*const Ra8EtherPhyCfg) callconv(.c) Ra8Err;
pub extern fn ra8_ether_phy_close() callconv(.c) Ra8Err;
pub extern fn ra8_ether_phy_mdio_read(reg_addr: u8, out_data: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_ether_phy_mdio_write(reg_addr: u8, data: u16) callconv(.c) Ra8Err;
pub extern fn ra8_ether_phy_auto_negotiate_start() callconv(.c) Ra8Err;
pub extern fn ra8_ether_phy_link_status_get(out: ?*Ra8EtherPhyLink) callconv(.c) Ra8Err;

// ---- ra8_i2c_bus_ops.h & ra8_fuelgauge.h -----------------------------------
pub const Ra8I2cBusOps = extern struct {
    write: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, bool) callconv(.c) Ra8Err = null,
    read: ?*const fn (?*anyopaque, u8, ?[*]u8, u32) callconv(.c) Ra8Err = null,
    transfer: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, ?[*]u8, u32) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8FuelgaugeAddr = u8;
pub const k_ra8_fuelgauge_default_addr_7b: Ra8FuelgaugeAddr = @intCast(k_ra8_fuelgauge_max17048_addr_7b);

pub const Ra8FuelgaugeCfg = extern struct {
    bus: Ra8I2cBusOps = .{},
    target_7b: u8 = 0,
};

pub const Ra8FuelgaugeState = extern struct {
    vcell_mv: u16 = 0,
    crate_raw: i16 = 0,
    soc_pct: u8 = 0,
    charging: bool = false,
};

pub const Ra8Fuelgauge = extern struct {
    bus: Ra8I2cBusOps = .{},
    target_7b: u8 = 0,
    opened: bool = false,
};

pub extern fn ra8_fuelgauge_open(fg: ?*Ra8Fuelgauge, cfg: ?*const Ra8FuelgaugeCfg) callconv(.c) Ra8Err;
pub extern fn ra8_fuelgauge_read(fg: ?*Ra8Fuelgauge, out: ?*Ra8FuelgaugeState) callconv(.c) Ra8Err;
pub extern fn ra8_fuelgauge_close(fg: ?*Ra8Fuelgauge) callconv(.c) Ra8Err;

// ---- ra8_glcdc.h -----------------------------------------------------------
pub const Ra8GlcdcTiming = extern struct {
    h_active: u16 = 0,
    h_front: u16 = 0,
    h_back: u16 = 0,
    h_sync: u16 = 0,
    v_active: u16 = 0,
    v_front: u16 = 0,
    v_back: u16 = 0,
    v_sync: u16 = 0,
};

pub const Ra8GlcdcConfig = extern struct {
    framebuffer_addr: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    format: Ra8GlcdcPixelFmt = 0,
    timing: Ra8GlcdcTiming = .{},
};

pub const Ra8GlcdcLayer2Cfg = extern struct {
    framebuffer_addr: u32 = 0,
    line_stride_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pos_x: u16 = 0,
    pos_y: u16 = 0,
    format: Ra8GlcdcPixelFmt = 0,
    alpha: u8 = 0,
};

pub const Ra8GlcdcBlendMode = u8;
pub const k_ra8_blend_overwrite: Ra8GlcdcBlendMode = 0;
pub const k_ra8_blend_normal: Ra8GlcdcBlendMode = 1;
pub const k_ra8_blend_alpha: Ra8GlcdcBlendMode = 2;

pub const Ra8GlcdcDitherMode = u8;
pub const k_ra8_dither_off: Ra8GlcdcDitherMode = 0;
pub const k_ra8_dither_truncate: Ra8GlcdcDitherMode = 1;
pub const k_ra8_dither_2x2: Ra8GlcdcDitherMode = 2;

pub const Ra8GlcdcEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const Ra8GlcdcColorChannel = u8;
pub const k_ra8_glcdc_ch_r: Ra8GlcdcColorChannel = 0;
pub const k_ra8_glcdc_ch_g: Ra8GlcdcColorChannel = 1;
pub const k_ra8_glcdc_ch_b: Ra8GlcdcColorChannel = 2;
pub const k_ra8_glcdc_ch_count: Ra8GlcdcColorChannel = 3;

pub const Ra8GlcdcGammaLutConst = u8;
pub const k_ra8_glcdc_gamma_lut_depth: Ra8GlcdcGammaLutConst = 16;

pub extern fn ra8_glcdc_init(cfg: ?*const Ra8GlcdcConfig) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_start(enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_get_status(out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_clear_status(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_attach_handler(fn_cb: Ra8GlcdcEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_dispatch() callconv(.c) void;
pub extern fn ra8_glcdc_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_exit_stop() callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_set_layer2(cfg: ?*const Ra8GlcdcLayer2Cfg) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_layer1_show(fb_addr: usize) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_layer2_show(fb_addr: usize, panel_x: u16, panel_y: u16, fb_w: u16, fb_h: u16) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_layer2_chroma_key_enable(key_rgb888: u32) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_set_blend(mode: Ra8GlcdcBlendMode, global_alpha: u8) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_set_background_color(argb: u32) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_set_clut_double_buffered(layer: u8, clut: ?[*]const u32, entries: u32, swap_now: bool) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_set_dithering(mode: Ra8GlcdcDitherMode) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_set_brightness(r: u8, g: u8, b: u8) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_set_contrast(r: u8, g: u8, b: u8) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_set_gamma(channel: Ra8GlcdcColorChannel, gain: ?[*]const u16, threshold: ?[*]const u16, count: u8) callconv(.c) Ra8Err;
pub extern fn ra8_glcdc_gamma_enable(enable: bool) callconv(.c) Ra8Err;

// ---- ra8_gpio_constants.h, ra8_pin_interface.h & ra8_port_utils.h ----------
pub const Ra8Psel = u8;
pub const k_ra8_psel_gpio: Ra8Psel = 0x00;
pub const k_ra8_psel_agt: Ra8Psel = 0x01;
pub const k_ra8_psel_gpt_trig: Ra8Psel = 0x02;
pub const k_ra8_psel_gpt0: Ra8Psel = 0x03;
pub const k_ra8_psel_sci_async: Ra8Psel = 0x04;
pub const k_ra8_psel_sci_sync: Ra8Psel = 0x05;
pub const k_ra8_psel_spi: Ra8Psel = 0x06;
pub const k_ra8_psel_iic: Ra8Psel = 0x07;
pub const k_ra8_psel_rtc_clkout: Ra8Psel = 0x09;
pub const k_ra8_psel_cac_adc: Ra8Psel = 0x0A;
pub const k_ra8_psel_bus: Ra8Psel = 0x0B;
pub const k_ra8_psel_sci_de: Ra8Psel = 0x0D;
pub const k_ra8_psel_sci_alt: Ra8Psel = 0x0E;
pub const k_ra8_psel_ceu: Ra8Psel = 0x0F;
pub const k_ra8_psel_can: Ra8Psel = 0x10;
pub const k_ra8_psel_ssie: Ra8Psel = 0x12;
pub const k_ra8_psel_usb_fs: Ra8Psel = 0x13;
pub const k_ra8_psel_usb_hs: Ra8Psel = 0x14;
pub const k_ra8_psel_sdhi: Ra8Psel = 0x15;
pub const k_ra8_psel_ether_mii: Ra8Psel = 0x16;
pub const k_ra8_psel_ether_rmii: Ra8Psel = 0x17;
pub const k_ra8_psel_ether_rgmii: Ra8Psel = 0x18;
pub const k_ra8_psel_glcdc: Ra8Psel = 0x19;
pub const k_ra8_psel_pdm: Ra8Psel = 0x1B;
pub const k_ra8_psel_qspi: Ra8Psel = 0x1C;
pub const k_ra8_psel_ulpt: Ra8Psel = 0x1E;
pub const k_ra8_psel_adc_b: Ra8Psel = 0x00;
pub const k_ra8_psel_dac: Ra8Psel = 0x00;

pub const Ra8PinInterface = extern struct {
    output_init: ?*const fn (?*anyopaque, Ra8PortPin, Ra8Level) callconv(.c) Ra8Err = null,
    input_init: ?*const fn (?*anyopaque, Ra8PortPin, Ra8PinPull) callconv(.c) Ra8Err = null,
    write: ?*const fn (?*anyopaque, Ra8PortPin, Ra8Level) callconv(.c) Ra8Err = null,
    read: ?*const fn (?*anyopaque, Ra8PortPin, ?*Ra8Level) callconv(.c) Ra8Err = null,
    toggle: ?*const fn (?*anyopaque, Ra8PortPin) callconv(.c) Ra8Err = null,
    release: ?*const fn (?*anyopaque, Ra8PortPin) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub extern const g_ra8_gpio_pin_interface: Ra8PinInterface;
pub extern fn ra8_pin_interface_default() callconv(.c) ?*const Ra8PinInterface;

pub const Ra8GpioIrqCfg = extern struct {
    pull: Ra8PinPull = 0,
    sense: Ra8IcuIrqmd = 0,
    filter_div: Ra8IcuFclksel = 0,
    filter_en: bool = false,
    priority: u8 = 0,
};

pub extern fn ra8_gpio_output_init(pin: Ra8PortPin, init_level: Ra8Level) callconv(.c) Ra8Err;
pub extern fn ra8_gpio_input_init(pin: Ra8PortPin, pull: Ra8PinPull) callconv(.c) Ra8Err;
pub extern fn ra8_gpio_write(pin: Ra8PortPin, level: Ra8Level) callconv(.c) Ra8Err;
pub extern fn ra8_gpio_toggle(pin: Ra8PortPin) callconv(.c) Ra8Err;
pub extern fn ra8_gpio_read(pin: Ra8PortPin, out_level: ?*Ra8Level) callconv(.c) Ra8Err;
pub extern fn ra8_gpio_release(pin: Ra8PortPin) callconv(.c) Ra8Err;
pub extern fn ra8_pfs_route_peripheral(pin: Ra8PortPin, psel: Ra8Psel, owner: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_pfs_set_drive_strength(pin: Ra8PortPin, dscr: Ra8PfsDscr) callconv(.c) Ra8Err;
pub extern fn ra8_gpio_attach_irq(pin: Ra8PortPin, irq_num: u8, cfg: ?*const Ra8GpioIrqCfg, handler: Ra8IsrHandler, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_gpio_detach_irq(pin: Ra8PortPin, irq_num: u8) callconv(.c) Ra8Err;

// ---- ra8_gpt.h & ra8_gpt_capture.h -----------------------------------------
pub const Ra8GptMode = u8;
pub const k_ra8_gpt_mode_saw_pwm: Ra8GptMode = 0;
pub const k_ra8_gpt_mode_saw_one_shot: Ra8GptMode = 1;
pub const k_ra8_gpt_mode_triangle_pwm: Ra8GptMode = 4;
pub const k_ra8_gpt_mode_triangle_pwm2: Ra8GptMode = 5;
pub const k_ra8_gpt_mode_triangle_pwm3: Ra8GptMode = 6;

pub const Ra8GptPrescaler = u8;
pub const k_ra8_gpt_ps_div_1: Ra8GptPrescaler = 0;
pub const k_ra8_gpt_ps_div_4: Ra8GptPrescaler = 1;
pub const k_ra8_gpt_ps_div_16: Ra8GptPrescaler = 2;
pub const k_ra8_gpt_ps_div_64: Ra8GptPrescaler = 3;
pub const k_ra8_gpt_ps_div_256: Ra8GptPrescaler = 4;
pub const k_ra8_gpt_ps_div_1024: Ra8GptPrescaler = 5;

pub const Ra8GptCfg = extern struct {
    mode: Ra8GptMode = 0,
    prescaler: Ra8GptPrescaler = 0,
    period: u32 = 0,
    duty_a: u32 = 0,
    duty_b: u32 = 0,
    auto_start: bool = false,
};

pub const Ra8GptStatusMask = u32;
pub const k_ra8_gpt_status_none: Ra8GptStatusMask = 0x0000_0000;
pub const k_ra8_gpt_status_ccra: Ra8GptStatusMask = 0x0000_0001;
pub const k_ra8_gpt_status_ccrb: Ra8GptStatusMask = 0x0000_0002;
pub const k_ra8_gpt_status_overflow: Ra8GptStatusMask = 0x0000_0040;
pub const k_ra8_gpt_status_underflow: Ra8GptStatusMask = 0x0000_0080;

pub const Ra8GptCcrSel = u8;
pub const k_ra8_gpt_ccr_a: Ra8GptCcrSel = 0;
pub const k_ra8_gpt_ccr_b: Ra8GptCcrSel = 1;

pub const Ra8GptEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const Ra8GptPwmPin = u8;
pub const k_ra8_gpt_pin_a: Ra8GptPwmPin = 0;
pub const k_ra8_gpt_pin_b: Ra8GptPwmPin = 1;

pub const Ra8GptPwmPolarity = u8;
pub const k_ra8_gpt_pol_active_high: Ra8GptPwmPolarity = 0;
pub const k_ra8_gpt_pol_active_low: Ra8GptPwmPolarity = 1;

pub const Ra8GptPwmStopLevel = u8;
pub const k_ra8_gpt_stop_low: Ra8GptPwmStopLevel = 0;
pub const k_ra8_gpt_stop_high: Ra8GptPwmStopLevel = 1;

pub const Ra8GptPwmDisable = u8;
pub const k_ra8_gpt_disable_none: Ra8GptPwmDisable = 0;
pub const k_ra8_gpt_disable_high_z: Ra8GptPwmDisable = 1;
pub const k_ra8_gpt_disable_drive_low: Ra8GptPwmDisable = 2;
pub const k_ra8_gpt_disable_drive_hi: Ra8GptPwmDisable = 3;

pub const Ra8GptPwmPinCfg = extern struct {
    output_enable: bool = false,
    polarity: Ra8GptPwmPolarity = 0,
    stop_level: Ra8GptPwmStopLevel = 0,
    disable_on_fault: Ra8GptPwmDisable = 0,
};

pub const Ra8GptThreePhaseIdx = u8;
pub const k_ra8_gpt_three_phase_u: Ra8GptThreePhaseIdx = 0;
pub const k_ra8_gpt_three_phase_v: Ra8GptThreePhaseIdx = 1;
pub const k_ra8_gpt_three_phase_w: Ra8GptThreePhaseIdx = 2;
pub const k_ra8_gpt_three_phase_count: Ra8GptThreePhaseIdx = 3;

pub const Ra8GptThreePhaseCfg = extern struct {
    channels: [k_ra8_gpt_three_phase_count]u8 = @splat(0),
    mode: Ra8GptMode = 0,
    prescaler: Ra8GptPrescaler = 0,
    period_counts: u32 = 0,
    initial_duty_u: u32 = 0,
    initial_duty_v: u32 = 0,
    initial_duty_w: u32 = 0,
};

pub const Ra8GptCaptureSource = u32;
pub const k_ra8_gpt_cap_src_none: Ra8GptCaptureSource = 0x0000_0000;
pub const k_ra8_gpt_cap_src_gtetrga_rising: Ra8GptCaptureSource = 0x0000_0001;
pub const k_ra8_gpt_cap_src_gtetrga_falling: Ra8GptCaptureSource = 0x0000_0002;
pub const k_ra8_gpt_cap_src_gtetrgb_rising: Ra8GptCaptureSource = 0x0000_0004;
pub const k_ra8_gpt_cap_src_gtetrgb_falling: Ra8GptCaptureSource = 0x0000_0008;
pub const k_ra8_gpt_cap_src_gtetrgc_rising: Ra8GptCaptureSource = 0x0000_0010;
pub const k_ra8_gpt_cap_src_gtetrgc_falling: Ra8GptCaptureSource = 0x0000_0020;
pub const k_ra8_gpt_cap_src_gtetrgd_rising: Ra8GptCaptureSource = 0x0000_0040;
pub const k_ra8_gpt_cap_src_gtetrgd_falling: Ra8GptCaptureSource = 0x0000_0080;
pub const k_ra8_gpt_cap_src_ioca_rising: Ra8GptCaptureSource = 0x0000_0300;
pub const k_ra8_gpt_cap_src_ioca_falling: Ra8GptCaptureSource = 0x0000_0C00;
pub const k_ra8_gpt_cap_src_iocb_rising: Ra8GptCaptureSource = 0x0000_3000;
pub const k_ra8_gpt_cap_src_iocb_falling: Ra8GptCaptureSource = 0x0000_C000;
pub const k_ra8_gpt_cap_src_elc_a: Ra8GptCaptureSource = 0x0001_0000;
pub const k_ra8_gpt_cap_src_elc_b: Ra8GptCaptureSource = 0x0002_0000;
pub const k_ra8_gpt_cap_src_elc_c: Ra8GptCaptureSource = 0x0004_0000;
pub const k_ra8_gpt_cap_src_elc_d: Ra8GptCaptureSource = 0x0008_0000;
pub const k_ra8_gpt_cap_src_elc_e: Ra8GptCaptureSource = 0x0010_0000;
pub const k_ra8_gpt_cap_src_elc_f: Ra8GptCaptureSource = 0x0020_0000;
pub const k_ra8_gpt_cap_src_elc_g: Ra8GptCaptureSource = 0x0040_0000;
pub const k_ra8_gpt_cap_src_elc_h: Ra8GptCaptureSource = 0x0080_0000;
pub const k_ra8_gpt_cap_src_other_channel: Ra8GptCaptureSource = 0x0100_0000;
pub const k_ra8_gpt_cap_src_valid_mask: Ra8GptCaptureSource = 0x01FF_FFFF;

pub const Ra8GptCountSource = u32;
pub const k_ra8_gpt_cnt_src_none: Ra8GptCountSource = 0x0000_0000;
pub const k_ra8_gpt_cnt_src_gtetrga_rising: Ra8GptCountSource = 0x0000_0001;
pub const k_ra8_gpt_cnt_src_gtetrga_falling: Ra8GptCountSource = 0x0000_0002;
pub const k_ra8_gpt_cnt_src_gtetrgb_rising: Ra8GptCountSource = 0x0000_0004;
pub const k_ra8_gpt_cnt_src_gtetrgb_falling: Ra8GptCountSource = 0x0000_0008;
pub const k_ra8_gpt_cnt_src_gtetrgc_rising: Ra8GptCountSource = 0x0000_0010;
pub const k_ra8_gpt_cnt_src_gtetrgc_falling: Ra8GptCountSource = 0x0000_0020;
pub const k_ra8_gpt_cnt_src_gtetrgd_rising: Ra8GptCountSource = 0x0000_0040;
pub const k_ra8_gpt_cnt_src_gtetrgd_falling: Ra8GptCountSource = 0x0000_0080;
pub const k_ra8_gpt_cnt_src_ioca_rising: Ra8GptCountSource = 0x0000_0300;
pub const k_ra8_gpt_cnt_src_ioca_falling: Ra8GptCountSource = 0x0000_0C00;
pub const k_ra8_gpt_cnt_src_iocb_rising: Ra8GptCountSource = 0x0000_3000;
pub const k_ra8_gpt_cnt_src_iocb_falling: Ra8GptCountSource = 0x0000_C000;
pub const k_ra8_gpt_cnt_src_elc_a: Ra8GptCountSource = 0x0001_0000;
pub const k_ra8_gpt_cnt_src_elc_b: Ra8GptCountSource = 0x0002_0000;
pub const k_ra8_gpt_cnt_src_elc_c: Ra8GptCountSource = 0x0004_0000;
pub const k_ra8_gpt_cnt_src_elc_d: Ra8GptCountSource = 0x0008_0000;
pub const k_ra8_gpt_cnt_src_elc_e: Ra8GptCountSource = 0x0010_0000;
pub const k_ra8_gpt_cnt_src_elc_f: Ra8GptCountSource = 0x0020_0000;
pub const k_ra8_gpt_cnt_src_elc_g: Ra8GptCountSource = 0x0040_0000;
pub const k_ra8_gpt_cnt_src_elc_h: Ra8GptCountSource = 0x0080_0000;
pub const k_ra8_gpt_cnt_src_valid_mask: Ra8GptCountSource = 0x00FF_FFFF;

pub extern fn ra8_gpt_init(channel: u8, cfg: ?*const Ra8GptCfg) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_start_free_run(channel: u8, period: u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_start(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_read(channel: u8, out: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_set_period(channel: u8, period: u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_set_duty(channel: u8, which: Ra8GptCcrSel, value: u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_period_set(channel: u8, period_counts: u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_duty_cycle_set(channel: u8, pin: Ra8GptPwmPin, compare_counts: u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_counter_set(channel: u8, value: u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_pwm_pin_configure(channel: u8, pin: Ra8GptPwmPin, cfg: ?*const Ra8GptPwmPinCfg) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_dead_time_set(channel: u8, rising_dt: u32, falling_dt: u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_three_phase_open(cfg: ?*const Ra8GptThreePhaseCfg) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_three_phase_set_duty(u_duty: u32, v_duty: u32, w_duty: u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_three_phase_close() callconv(.c) Ra8Err;
pub extern fn ra8_gpt_get_status(channel: u8, out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_clear_status(channel: u8, mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_attach_handler(channel: u8, fn_cb: Ra8GptEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_enter_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_exit_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_write_dma(channel: u8, periods: ?[*]const u32, count: u16, on_complete: Ra8DmaCompleteFn, ctx: ?*anyopaque, out_dma_channel: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_read_dma(channel: u8, out_counts: ?[*]u32, count: u16, on_complete: Ra8DmaCompleteFn, ctx: ?*anyopaque, out_dma_channel: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_dispatch_ovf(channel: u8) callconv(.c) void;
pub extern fn ra8_gpt_dispatch_und(channel: u8) callconv(.c) void;
pub extern fn ra8_gpt_dispatch_ccra(channel: u8) callconv(.c) void;
pub extern fn ra8_gpt_dispatch_ccrb(channel: u8) callconv(.c) void;
pub extern fn ra8_gpt_capture_configure(channel: u8, which: Ra8GptCcrSel, source_mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_capture_read(channel: u8, which: Ra8GptCcrSel, out_value: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_gpt_event_count_configure(channel: u8, up_source: u32, down_source: u32) callconv(.c) Ra8Err;

// ---- ra8_i2c.h & ra8_i2c_internal.h ----------------------------------------
pub const Ra8I2cSpeed = u32;
pub const k_ra8_i2c_speed_standard: Ra8I2cSpeed = 100_000;
pub const k_ra8_i2c_speed_fast: Ra8I2cSpeed = 400_000;
pub const k_ra8_i2c_speed_fast_plus: Ra8I2cSpeed = 1_000_000;

pub const Ra8I2cCfg = extern struct {
    bus_hz: u32 = 0,
    pclkb_hz: u32 = 0,
};

pub const Ra8I2cErrMask = u8;
pub const k_ra8_i2c_err_none: Ra8I2cErrMask = 0x00;
pub const k_ra8_i2c_err_arb_lost: Ra8I2cErrMask = 0x01;
pub const k_ra8_i2c_err_nack: Ra8I2cErrMask = 0x02;
pub const k_ra8_i2c_err_timeout: Ra8I2cErrMask = 0x04;

pub const Ra8I2cPeripheralSlot = u8;
pub const k_ra8_i2c_peripheral_slot_0: Ra8I2cPeripheralSlot = 0;
pub const k_ra8_i2c_peripheral_slot_1: Ra8I2cPeripheralSlot = 1;
pub const k_ra8_i2c_peripheral_slot_2: Ra8I2cPeripheralSlot = 2;

pub const Ra8I2cPeripheralEvent = u8;
pub const k_ra8_i2c_peripheral_event_none: Ra8I2cPeripheralEvent = 0;
pub const k_ra8_i2c_peripheral_event_write: Ra8I2cPeripheralEvent = 1;
pub const k_ra8_i2c_peripheral_event_read: Ra8I2cPeripheralEvent = 2;
pub const k_ra8_i2c_peripheral_event_stop: Ra8I2cPeripheralEvent = 3;

pub const Ra8I2cPeripheralEventFn = ?*const fn (?*anyopaque, Ra8I2cPeripheralEvent) callconv(.c) void;

pub const Ra8I2cPeripheralCfg = extern struct {
    own_addr_7b: u8 = 0,
    slot: Ra8I2cPeripheralSlot = 0,
    general_call: bool = false,
    clock_stretch: bool = false,
    irq_enable: bool = false,
};

pub extern fn ra8_i2c_init(channel: u8, cfg: ?*const Ra8I2cCfg) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_set_clock(channel: u8, bus_hz: u32, pclkb_hz: u32) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_write(channel: u8, peripheral_7b: u8, data: ?[*]const u8, len: u32, send_stop: bool) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_read(channel: u8, peripheral_7b: u8, data: ?[*]u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_transfer(channel: u8, peripheral_7b: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_scan(channel: u8, peripheral_7b: u8, out_acked: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_get_errors(channel: u8, out_mask: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_clear_errors(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_init(channel: u8, cfg: ?*const Ra8I2cPeripheralCfg) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_poll(channel: u8, out_event: ?*Ra8I2cPeripheralEvent) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_receive(channel: u8, buf: ?[*]u8, capacity: u32, out_received: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_transmit(channel: u8, data: ?[*]const u8, len: u32, out_sent: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_attach_handler(channel: u8, fn_cb: Ra8I2cPeripheralEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_dispatch(channel: u8) callconv(.c) void;
pub extern fn priv_ra8_i2c_internal_clk_invalid(bus_hz: u32, pclkb_hz: u32) callconv(.c) bool;

// ---- ra8_i3c.h & ra8_i3c_internal.h ----------------------------------------
pub const Ra8I3cMode = u8;
pub const k_ra8_i3c_mode_native: Ra8I3cMode = 0;
pub const k_ra8_i3c_mode_i2c: Ra8I3cMode = 1;

pub const Ra8I3cCfg = extern struct {
    mode: Ra8I3cMode = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const Ra8I3cErr = u8;
pub const k_ra8_i3c_err_none: Ra8I3cErr = 0x00;
pub const k_ra8_i3c_err_arb_lost: Ra8I3cErr = 0x01;
pub const k_ra8_i3c_err_nack: Ra8I3cErr = 0x02;
pub const k_ra8_i3c_err_timeout: Ra8I3cErr = 0x04;

pub const Ra8I3cEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const Ra8I3cDaaTarget = extern struct {
    pid: [6]u8 = @splat(0),
    bcr: u8 = 0,
    dcr: u8 = 0,
    dynamic_address: u8 = 0,
};

pub const Ra8I3cIbiType = u8;
pub const k_ra8_i3c_ibi_type_interrupt: Ra8I3cIbiType = 0;
pub const k_ra8_i3c_ibi_type_hot_join: Ra8I3cIbiType = 1;
pub const k_ra8_i3c_ibi_type_main_request: Ra8I3cIbiType = 2;

pub const Ra8I3cIbi = extern struct {
    address: u8 = 0,
    type: Ra8I3cIbiType = 0,
    payload_len: u8 = 0,
    payload: [8]u8 = @splat(0),
    last: u8 = 0,
};

pub const Ra8I3cHdrMode = u8;
pub const k_ra8_i3c_hdr_mode_sdr: Ra8I3cHdrMode = 0;
pub const k_ra8_i3c_hdr_mode_ddr: Ra8I3cHdrMode = 1;
pub const k_ra8_i3c_hdr_mode_ts: Ra8I3cHdrMode = 2;

pub const Ra8I3cPeripheralCfg = extern struct {
    peripheral_addr_7b: u8 = 0,
    general_call: u8 = 0,
};

pub const Ra8I3cPeripheralStatus = u8;
pub const k_ra8_i3c_peripheral_status_idle: Ra8I3cPeripheralStatus = 0x00;
pub const k_ra8_i3c_peripheral_status_aas: Ra8I3cPeripheralStatus = 0x01;
pub const k_ra8_i3c_peripheral_status_rx_full: Ra8I3cPeripheralStatus = 0x02;
pub const k_ra8_i3c_peripheral_status_tx_empty: Ra8I3cPeripheralStatus = 0x04;
pub const k_ra8_i3c_peripheral_status_stop: Ra8I3cPeripheralStatus = 0x08;
pub const k_ra8_i3c_peripheral_status_nack: Ra8I3cPeripheralStatus = 0x10;

pub extern fn ra8_i3c_init(channel: u8, cfg: ?*const Ra8I3cCfg) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_write(channel: u8, addr: u8, data: ?[*]const u8, len: u32, restart: bool) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_read(channel: u8, addr: u8, buf: ?[*]u8, len: u32, restart: bool) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_transfer(channel: u8, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_set_clock(channel: u8, bus_hz: u32, pclka_hz: u32) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_scan(channel: u8, addr: u8, out_acked: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_get_errors(channel: u8, out_mask: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_clear_errors(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_abort(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_attach_handler(channel: u8, fn_cb: Ra8I3cEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_dispatch(channel: u8) callconv(.c) void;
pub extern fn ra8_i3c_set_address(addr: u32) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_bus_enable(enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_get_status(out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_clear_status(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_i3c_exit_stop() callconv(.c) Ra8Err;
pub extern fn ra8_i3c_dynamic_address_assign(targets: ?[*]Ra8I3cDaaTarget, target_count: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_set_dynamic_address(static_addr: u8, dynamic_addr: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_reset_dynamic_addresses() callconv(.c) Ra8Err;
pub extern fn ra8_i3c_send_ccc(ccc: u8, target_addr: u8, payload: ?[*]const u8, len: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_recv_ccc(ccc: u8, target_addr: u8, buf: ?[*]u8, max_len: u8, got_len: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_set_hdr_mode(target_addr: u8, mode: Ra8I3cHdrMode) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_ibi_enable(target_addr: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_ibi_drain(ibi: ?*Ra8I3cIbi) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_ibi_read(out_ibi: ?*Ra8I3cIbi) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_target_open(static_addr: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_peripheral_open(channel: u8, cfg: ?*const Ra8I3cPeripheralCfg) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_peripheral_close(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_peripheral_send(channel: u8, data: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_peripheral_receive(channel: u8, buf: ?[*]u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_peripheral_status(channel: u8, out_mask: ?*u8) callconv(.c) Ra8Err;
pub extern fn priv_ra8_i3c_internal_recv_ccc_invalid(addr_mask: u8, target: u8, max_len: u8) callconv(.c) bool;
pub extern fn priv_ra8_i3c_internal_hdr_mode_invalid(sdr_val: u32, ddr_val: u32, ts_val: u32, mode: u32) callconv(.c) bool;

// ---- ra8_i3c_i2c.h, ra8_i3c_i2c_internal.h & ra8_i3c_i2c_peripheral.h ------
pub const Ra8I3cI2cSpeed = u32;
pub const k_ra8_i3c_i2c_speed_standard: Ra8I3cI2cSpeed = 100_000;
pub const k_ra8_i3c_i2c_speed_fast: Ra8I3cI2cSpeed = 400_000;
pub const k_ra8_i3c_i2c_speed_fast_plus: Ra8I3cI2cSpeed = 1_000_000;

pub const Ra8I3cI2cCfg = extern struct {
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const Ra8I3cI2cErrMask = u8;
pub const k_ra8_i3c_i2c_err_none: Ra8I3cI2cErrMask = 0x00;
pub const k_ra8_i3c_i2c_err_arb_lost: Ra8I3cI2cErrMask = 0x01;
pub const k_ra8_i3c_i2c_err_nack: Ra8I3cI2cErrMask = 0x02;
pub const k_ra8_i3c_i2c_err_timeout: Ra8I3cI2cErrMask = 0x04;

pub const Ra8I3cI2cCompleteFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;

pub const Ra8I3cI2cPeripheralCfg = extern struct {
    peripheral_addr_7b: u8 = 0,
    general_call: u8 = 0,
};

pub const Ra8I3cI2cPeripheralStatus = u8;
pub const k_ra8_i3c_i2c_peripheral_status_idle: Ra8I3cI2cPeripheralStatus = 0x00;
pub const k_ra8_i3c_i2c_peripheral_status_aas: Ra8I3cI2cPeripheralStatus = 0x01;
pub const k_ra8_i3c_i2c_peripheral_status_rx_full: Ra8I3cI2cPeripheralStatus = 0x02;
pub const k_ra8_i3c_i2c_peripheral_status_tx_empty: Ra8I3cI2cPeripheralStatus = 0x04;
pub const k_ra8_i3c_i2c_peripheral_status_stop: Ra8I3cI2cPeripheralStatus = 0x08;
pub const k_ra8_i3c_i2c_peripheral_status_nack: Ra8I3cI2cPeripheralStatus = 0x10;

pub extern fn ra8_i3c_i2c_init(channel: u8, cfg: ?*const Ra8I3cI2cCfg) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_set_clock(channel: u8, bus_hz: u32, pclka_hz: u32) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_write(channel: u8, target_7b: u8, data: ?[*]const u8, len: u32, restart: bool) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_read(channel: u8, target_7b: u8, buf: ?[*]u8, len: u32, restart: bool) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_transfer(channel: u8, target_7b: u8, tx: ?[*]const u8, tx_len: u32, rx: ?[*]u8, rx_len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_abort(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_scan(channel: u8, target_7b: u8, out_acked: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_get_errors(channel: u8, out_mask: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_clear_errors(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_attach_handler(channel: u8, fn_cb: Ra8I3cI2cCompleteFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_dispatch_eri(channel: u8) callconv(.c) void;
pub extern fn ra8_i3c_i2c_peripheral_open(channel: u8, cfg: ?*const Ra8I3cI2cPeripheralCfg) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_peripheral_close(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_peripheral_send(channel: u8, data: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_peripheral_receive(channel: u8, buf: ?[*]u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_i2c_peripheral_status(channel: u8, out_mask: ?*u8) callconv(.c) Ra8Err;
pub extern fn priv_i3c_i2c_len_buf_invalid(len: u32, buf: ?*const anyopaque) callconv(.c) bool;
pub extern fn priv_i3c_i2c_should_dispatch(mask: u8, cb: ?*const anyopaque) callconv(.c) bool;

// ---- ra8_icu.h -------------------------------------------------------------
pub const Ra8IcuIrqCfg = extern struct {
    sense: Ra8IcuIrqmd = 0,
    filter_div: Ra8IcuFclksel = 0,
    filter_en: bool = false,
};

pub extern fn ra8_icu_init() callconv(.c) Ra8Err;
pub extern fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: ?*const Ra8IcuIrqCfg) callconv(.c) Ra8Err;
pub extern fn ra8_icu_read_irqcr(irq_num: u8, out_val: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_icu_nmi_enable(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_icu_nmi_disable(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_icu_nmi_clear(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_icu_nmi_status(out_status: ?*u32) callconv(.c) Ra8Err;

// ---- ra8_ipc_types.h, ra8_ipc_xfer.h & ra8_ipc_sync.h ----------------------
pub const Ra8IpcEvent = u32;
pub const k_ra8_ipc_event_none: Ra8IpcEvent = 0x0000_0000;
pub const k_ra8_ipc_event_irq0: Ra8IpcEvent = 0x0000_0001;
pub const k_ra8_ipc_event_irq1: Ra8IpcEvent = 0x0000_0002;
pub const k_ra8_ipc_event_irq2: Ra8IpcEvent = 0x0000_0004;
pub const k_ra8_ipc_event_irq3: Ra8IpcEvent = 0x0000_0008;
pub const k_ra8_ipc_event_irq4: Ra8IpcEvent = 0x0000_0010;
pub const k_ra8_ipc_event_irq5: Ra8IpcEvent = 0x0000_0020;
pub const k_ra8_ipc_event_irq6: Ra8IpcEvent = 0x0000_0040;
pub const k_ra8_ipc_event_irq7: Ra8IpcEvent = 0x0000_0080;
pub const k_ra8_ipc_event_irq_all: Ra8IpcEvent = 0x0000_00FF;
pub const k_ra8_ipc_event_msg_ready: Ra8IpcEvent = 0x0001_0000;
pub const k_ra8_ipc_event_fifo_full: Ra8IpcEvent = 0x0002_0000;
pub const k_ra8_ipc_event_err_empty: Ra8IpcEvent = 0x0100_0000;
pub const k_ra8_ipc_event_err_full: Ra8IpcEvent = 0x0200_0000;

pub const Ra8IpcIrqEventId = u8;
pub const k_ra8_ipc_irq_event_0: Ra8IpcIrqEventId = 0;
pub const k_ra8_ipc_irq_event_1: Ra8IpcIrqEventId = 1;
pub const k_ra8_ipc_irq_event_2: Ra8IpcIrqEventId = 2;
pub const k_ra8_ipc_irq_event_3: Ra8IpcIrqEventId = 3;
pub const k_ra8_ipc_irq_event_4: Ra8IpcIrqEventId = 4;
pub const k_ra8_ipc_irq_event_5: Ra8IpcIrqEventId = 5;
pub const k_ra8_ipc_irq_event_6: Ra8IpcIrqEventId = 6;
pub const k_ra8_ipc_irq_event_7: Ra8IpcIrqEventId = 7;

pub const Ra8IpcRetryLimits = u16;
pub const k_ra8_ipc_retry_default: Ra8IpcRetryLimits = 16;
pub const k_ra8_ipc_retry_max: Ra8IpcRetryLimits = 1024;
pub const k_ra8_ipc_sem_take_max: Ra8IpcRetryLimits = 1024;

pub const Ra8IpcWorld = u8;
pub const k_ra8_ipc_world_secure: Ra8IpcWorld = 0;
pub const k_ra8_ipc_world_non_secure: Ra8IpcWorld = 1;

pub const Ra8IpcAccess = u8;
pub const k_ra8_ipc_access_privileged: Ra8IpcAccess = 0;
pub const k_ra8_ipc_access_unprivileged: Ra8IpcAccess = 1;

pub const Ra8IpcAttr = extern struct {
    world: Ra8IpcWorld = 0,
    access: Ra8IpcAccess = 0,
};

pub const Ra8IpcConfig = extern struct {
    channel: u8 = 0,
    reset_fifo: bool = false,
    clear_status: bool = false,
    event_mask: u32 = 0,
};

pub const Ra8IpcEventFn = ?*const fn (?*anyopaque, u8, u32, u32) callconv(.c) void;
pub const Ra8IpcIrqFn = ?*const fn (?*anyopaque, u8, Ra8IpcIrqEventId) callconv(.c) void;
pub const Ra8IpcNmiFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;

pub const Ra8IpcRing = extern struct {
    slots: ?[*]volatile u32 = null,
    head: ?*volatile u32 = null,
    tail: ?*volatile u32 = null,
    capacity: u32 = 0,
    channel: u8 = 0,
    sem_id: u8 = 0,
    notify_id: Ra8IpcIrqEventId = 0,
};

pub extern fn ra8_ipc_init(cfg: ?*const Ra8IpcConfig) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_reset_fifo(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_set_event_mask(channel: u8, mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_channel_for_send(core: Ra8IpcCoreId, pair: u8, out_channel: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_channel_for_recv(core: Ra8IpcCoreId, pair: u8, out_channel: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_send_event(channel: u8, event_id: Ra8IpcIrqEventId) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_clear_event(channel: u8, event_id: Ra8IpcIrqEventId) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_send_message(channel: u8, message: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_send_message_retry(channel: u8, message: u32, max_retries: u16) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_send_burst(channel: u8, data: ?[*]const u32, count: u32, out_written: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_recv_message(channel: u8, out_msg: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_recv_message_retry(channel: u8, out_msg: ?*u32, max_retries: u16) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_recv_burst(channel: u8, out_data: ?[*]u32, capacity: u32, out_read: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_get_status(channel: u8, out_sta: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_clear_status(channel: u8, mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_clear_errors(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_can_send(channel: u8, out_can_send: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_has_data(channel: u8, out_has_data: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_get_attribution(channel: u8, out_attr: ?*Ra8IpcAttr) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_get_nmi_attribution(unit: u8, out_attr: ?*Ra8IpcAttr) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_get_sem_attribution(group: Ra8IpcSemAttrGroup, out_attr: ?*Ra8IpcAttr) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_can_access(channel: u8, required: ?*const Ra8IpcAttr, out_can_access: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_sem_try_take(sem_id: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_sem_take_timeout(sem_id: u8, max_spins: u16) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_sem_release(sem_id: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_sem_is_locked(sem_id: u8, out_locked: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_nmi_send(unit: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_nmi_clear(unit: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_nmi_get_status(unit: u8, out_pending: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_attach_nmi_handler(fn_cb: Ra8IpcNmiFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_dispatch_nmi(unit: u8) callconv(.c) void;
pub extern fn ra8_ipc_attach_handler(fn_cb: Ra8IpcEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_attach_event_handler(channel: u8, event_id: Ra8IpcIrqEventId, fn_cb: Ra8IpcIrqFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_dispatch(channel: u8) callconv(.c) void;
pub extern fn ra8_ipc_install_isr(unit: u8, priority: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_uninstall_isr(unit: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_ring_init(ring: ?*Ra8IpcRing) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_ring_produce(ring: ?*Ra8IpcRing, payload: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_ring_consume(ring: ?*Ra8IpcRing, out_payload: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_ring_is_empty(ring: ?*const Ra8IpcRing, out_empty: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_ring_is_full(ring: ?*const Ra8IpcRing, out_full: ?*bool) callconv(.c) Ra8Err;

// ---- ra8_iwdt.h ------------------------------------------------------------
pub const Ra8IwdtStatusMask = u16;
pub const k_ra8_iwdt_status_none: Ra8IwdtStatusMask = 0x0000;
pub const k_ra8_iwdt_status_underflow: Ra8IwdtStatusMask = 0x4000;
pub const k_ra8_iwdt_status_refresh: Ra8IwdtStatusMask = 0x8000;

pub const Ra8IwdtEventFn = ?*const fn (?*anyopaque, u16) callconv(.c) void;

pub extern fn ra8_iwdt_init() callconv(.c) Ra8Err;
pub extern fn ra8_iwdt_refresh_deferred() callconv(.c) void;
pub extern fn ra8_iwdt_get_status(out_mask: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_iwdt_clear_status() callconv(.c) Ra8Err;
pub extern fn ra8_iwdt_get_counter(out_counter: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_iwdt_attach_handler(fn_cb: Ra8IwdtEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_iwdt_dispatch() callconv(.c) void;

// ---- ra8_lpm.h & ra8_lpm_ulpt.h --------------------------------------------
pub const Ra8LpmConfig = extern struct {
    io_port_keep: bool = false,
    opa_bus_keep: bool = false,
    sscr_fast_return: bool = false,
    dcdc_softstart: Ra8LpmDcssmode = 0,
    sscr_low_power: Ra8LpmSscr1Ss2lp = 0,
};

pub const Ra8LpmLdoCfg = extern struct {
    pll1: Ra8LpmLdoState = 0,
    pll2: Ra8LpmLdoState = 0,
    hoco: Ra8LpmLdoState = 0,
};

pub const Ra8LpmRamRetention = extern struct {
    pdramscr0_bits: u16 = 0,
    cpu0_tcm_keep: bool = false,
    cpu1_tcm_keep: bool = false,
};

pub const Ra8LpmPdTimeout = u32;
pub const k_ra8_lpm_pd_timeout_default: Ra8LpmPdTimeout = 100_000;

pub const Ra8LpmClock = u8;
pub const k_ra8_lpm_clock_moco: Ra8LpmClock = 0;
pub const k_ra8_lpm_clock_hoco: Ra8LpmClock = 1;
pub const k_ra8_lpm_clock_loco: Ra8LpmClock = 2;
pub const k_ra8_lpm_clock_main: Ra8LpmClock = 3;
pub const k_ra8_lpm_clock_sub: Ra8LpmClock = 4;
pub const k_ra8_lpm_clock_count: Ra8LpmClock = 5;

pub const Ra8LpmUlptConst = u32;
pub const k_ra8_lpm_ulpt_loco_hz: Ra8LpmUlptConst = 32_768;
pub const k_ra8_lpm_ulpt_start_poll_max: Ra8LpmUlptConst = 0x40000;
pub const k_ra8_lpm_ulpt_default_isr_prio: Ra8LpmUlptConst = 4;

pub extern fn ra8_lpm_init(cfg: ?*const Ra8LpmConfig) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_lpm_prcr_unlock() callconv(.c) Ra8Err;
pub extern fn ra8_lpm_prcr_relock() callconv(.c) Ra8Err;
pub extern fn ra8_lpm_set_wakeup_sources(wupen0: u32, wupen1: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_arm_wupen0_bits(bits: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_clear_wupen0_bits(bits: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_arm_wupen1_bits(bits: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_clear_wupen1_bits(bits: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_arm_dpsier(idx: Ra8LpmDpsierIdx, value: u8) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_clear_dpsifr(idx: Ra8LpmDpsierIdx) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_set_dpsiegr(idx: Ra8LpmDpsierIdx, value: u8) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_snooze_set_request_sources(ulpt0_underflow: bool, ulpt1_underflow: bool, acmphs0: bool) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_snooze_set_end_sources(ulpt0: bool, ulpt1: bool, usbfs: bool, usbhs: bool) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_set_ram_retention(cfg: ?*const Ra8LpmRamRetention) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_set_ldo_standby(cfg: ?*const Ra8LpmLdoCfg) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_set_clock_stop(clock: Ra8LpmClock, stop: bool) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_graphics_power_on(timeout_iters: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_get_clock_stop(clock: Ra8LpmClock, stop: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_get_opccr(opccr: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_wait_for_opccr(poll_limit: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_enter_sleep(mode: Ra8SleepMode) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_enter_deep_standby() callconv(.c) Ra8Err;
pub extern fn ra8_lpm_get_status(out: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_get_exit_cause(out: ?*u64) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_get_dpsi_state(enables: ?*[4]u8, flags: ?*[4]u8, edges: ?*[3]u8) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_ulpt_ms_to_ticks(period_ms: u32, out_ticks: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_ulpt_wake_prepare(isr_cb: Ra8IsrHandler, isr_ctx: ?*anyopaque, priority: u8) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_ulpt_standby_ticks(period_ticks: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_ulpt_standby_ms(period_ms: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lpm_ulpt_wake_disarm() callconv(.c) Ra8Err;

// ---- ra8_mipi_csi_types.h, ra8_mipi_csi_ctrl.h & ra8_mipi_csi_isr.h --------
pub const Ra8MipiCsiLanes = u8;
pub const k_ra8_mipi_csi_lanes_1: Ra8MipiCsiLanes = 1;
pub const k_ra8_mipi_csi_lanes_2: Ra8MipiCsiLanes = 2;

pub const Ra8MipiCsiConfig = extern struct {
    lanes: Ra8MipiCsiLanes = 0,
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
    vlsien: Ra8MipiCsiVlsien = 0,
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

pub const Ra8MipiCsiEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;
pub const Ra8MipiCsiDlEventFn = ?*const fn (?*anyopaque, u8, u32) callconv(.c) void;
pub const Ra8MipiCsiVcEventFn = ?*const fn (?*anyopaque, u8, u32) callconv(.c) void;
pub const Ra8MipiCsiPmEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;
pub const Ra8MipiCsiShortEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const Ra8MipiCsiShortPacket = extern struct {
    payload: u16 = 0,
    data_type: u8 = 0,
    vc: u8 = 0,
    raw: u32 = 0,
};

pub const Ra8MipiCsiModuleInfo = extern struct {
    version: u8 = 0,
    lanes_max: u8 = 0,
    fifo_stages: u8 = 0,
    raw: u32 = 0,
};

pub const Ra8MipiCsiDataFormat = u8;
pub const k_ra8_mipi_csi_format_off: Ra8MipiCsiDataFormat = 0;
pub const k_ra8_mipi_csi_format_yuv420: Ra8MipiCsiDataFormat = 0x18;
pub const k_ra8_mipi_csi_format_yuv422_8: Ra8MipiCsiDataFormat = 0x1E;
pub const k_ra8_mipi_csi_format_yuv422_10: Ra8MipiCsiDataFormat = 0x1F;
pub const k_ra8_mipi_csi_format_rgb888: Ra8MipiCsiDataFormat = 0x24;
pub const k_ra8_mipi_csi_format_raw8: Ra8MipiCsiDataFormat = 0x2A;
pub const k_ra8_mipi_csi_format_raw10: Ra8MipiCsiDataFormat = 0x2B;

pub const Ra8MipiCsiErrorReport = extern struct {
    vc: u8 = 0,
    ecc_corrected: bool = false,
    ecc_two_bit_error: bool = false,
    crc_error: bool = false,
    raw_vcst: u32 = 0,
};

pub const Ra8MipiCsiErrorFn = ?*const fn (?*anyopaque, ?*const Ra8MipiCsiErrorReport) callconv(.c) void;

pub extern fn ra8_mipi_csi_init(cfg: ?*const Ra8MipiCsiConfig) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_reset() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_start_receive() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_stop_receive() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_get_status(out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_clear_status(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_set_rx_irq_enable(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_get_module_irq_status(out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_get_module_info(out: ?*Ra8MipiCsiModuleInfo) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_set_data_type_filter(low_mask: u32, high_mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_set_ecc_mode(eccv13: bool, lfsren: bool) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_set_frame_error_mode(zlmd: bool, edmd: bool, rvmd: bool) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_set_epd(enable: bool, option_2: bool, long_spacer: u16, short_spacer: u16) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_set_lrte(vlsien: Ra8MipiCsiVlsien, eotp_enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_dl_get_status(lane: u8, out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_dl_clear_status(lane: u8, mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_dl_set_irq_enable(lane: u8, mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_vc_get_status(vc: u8, out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_vc_clear_status(vc: u8, mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_vc_set_irq_enable(vc: u8, mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_pm_get_status(out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_pm_clear_status(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_pm_set_irq_enable(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_short_packet_configure(threshold: u8, store_enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_short_packet_set_irq_enable(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_short_packet_get_status(out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_short_packet_clear_status(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_read_short_packet(out: ?*Ra8MipiCsiShortPacket) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_short_packet_clear_fifo() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_short_packet_re_enable_store() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_attach_handler(fn_cb: Ra8MipiCsiEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_attach_dl_handler(fn_cb: Ra8MipiCsiDlEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_attach_vc_handler(fn_cb: Ra8MipiCsiVcEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_attach_pm_handler(fn_cb: Ra8MipiCsiPmEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_attach_short_packet_handler(fn_cb: Ra8MipiCsiShortEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_dispatch() callconv(.c) void;
pub extern fn ra8_mipi_csi_dispatch_dl() callconv(.c) void;
pub extern fn ra8_mipi_csi_dispatch_vc() callconv(.c) void;
pub extern fn ra8_mipi_csi_dispatch_pm() callconv(.c) void;
pub extern fn ra8_mipi_csi_dispatch_short_packet() callconv(.c) void;
pub extern fn ra8_mipi_csi_set_virtual_channels(vc_mask: u16) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_set_data_format(vc: u8, format: Ra8MipiCsiDataFormat) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_attach_error_handler(fn_cb: Ra8MipiCsiErrorFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_csi_exit_stop() callconv(.c) Ra8Err;

// ---- ra8_mipi_dsi_types.h & ra8_mipi_dsi_api.h -----------------------------
pub const Ra8MipiDsiLaneCount = u8;
pub const k_ra8_mipi_dsi_lanes_1: Ra8MipiDsiLaneCount = 1;
pub const k_ra8_mipi_dsi_lanes_2: Ra8MipiDsiLaneCount = 2;

pub const Ra8MipiDsiClockMode = u8;
pub const k_ra8_mipi_dsi_clock_non_continuous: Ra8MipiDsiClockMode = 0;
pub const k_ra8_mipi_dsi_clock_continuous: Ra8MipiDsiClockMode = 1;

pub const Ra8MipiDsiVc = u8;
pub const k_ra8_mipi_dsi_vc0: Ra8MipiDsiVc = 0;
pub const k_ra8_mipi_dsi_vc1: Ra8MipiDsiVc = 1;
pub const k_ra8_mipi_dsi_vc2: Ra8MipiDsiVc = 2;
pub const k_ra8_mipi_dsi_vc3: Ra8MipiDsiVc = 3;

pub const Ra8MipiDsiDt = u8;
pub const k_ra8_mipi_dsi_dt_none: Ra8MipiDsiDt = 0x00;
pub const k_ra8_mipi_dsi_dt_v_sync_start: Ra8MipiDsiDt = 0x01;
pub const k_ra8_mipi_dsi_dt_color_mode_off: Ra8MipiDsiDt = 0x02;
pub const k_ra8_mipi_dsi_dt_gen_short_write_0: Ra8MipiDsiDt = 0x03;
pub const k_ra8_mipi_dsi_dt_gen_read_0: Ra8MipiDsiDt = 0x04;
pub const k_ra8_mipi_dsi_dt_dcs_short_write_0: Ra8MipiDsiDt = 0x05;
pub const k_ra8_mipi_dsi_dt_dcs_read: Ra8MipiDsiDt = 0x06;
pub const k_ra8_mipi_dsi_dt_compression_mode: Ra8MipiDsiDt = 0x07;
pub const k_ra8_mipi_dsi_dt_end_of_transmission: Ra8MipiDsiDt = 0x08;
pub const k_ra8_mipi_dsi_dt_null_packet: Ra8MipiDsiDt = 0x09;
pub const k_ra8_mipi_dsi_dt_pixel_rgb565: Ra8MipiDsiDt = 0x0E;
pub const k_ra8_mipi_dsi_dt_v_sync_end: Ra8MipiDsiDt = 0x11;
pub const k_ra8_mipi_dsi_dt_color_mode_on: Ra8MipiDsiDt = 0x12;
pub const k_ra8_mipi_dsi_dt_gen_short_write_1: Ra8MipiDsiDt = 0x13;
pub const k_ra8_mipi_dsi_dt_gen_read_1: Ra8MipiDsiDt = 0x14;
pub const k_ra8_mipi_dsi_dt_dcs_short_write_1: Ra8MipiDsiDt = 0x15;
pub const k_ra8_mipi_dsi_dt_execute_queue: Ra8MipiDsiDt = 0x16;
pub const k_ra8_mipi_dsi_dt_blanking_packet: Ra8MipiDsiDt = 0x19;
pub const k_ra8_mipi_dsi_dt_pixel_rgb666: Ra8MipiDsiDt = 0x1E;
pub const k_ra8_mipi_dsi_dt_h_sync_start: Ra8MipiDsiDt = 0x21;
pub const k_ra8_mipi_dsi_dt_shutdown_peripheral: Ra8MipiDsiDt = 0x22;
pub const k_ra8_mipi_dsi_dt_gen_short_write_2: Ra8MipiDsiDt = 0x23;
pub const k_ra8_mipi_dsi_dt_gen_read_2: Ra8MipiDsiDt = 0x24;
pub const k_ra8_mipi_dsi_dt_gen_long_write: Ra8MipiDsiDt = 0x29;
pub const k_ra8_mipi_dsi_dt_pixel_rgb666_loose: Ra8MipiDsiDt = 0x2E;
pub const k_ra8_mipi_dsi_dt_h_sync_end: Ra8MipiDsiDt = 0x31;
pub const k_ra8_mipi_dsi_dt_turn_on_peripheral: Ra8MipiDsiDt = 0x32;
pub const k_ra8_mipi_dsi_dt_set_max_return_pkt: Ra8MipiDsiDt = 0x37;
pub const k_ra8_mipi_dsi_dt_dcs_long_write: Ra8MipiDsiDt = 0x39;
pub const k_ra8_mipi_dsi_dt_pixel_rgb888: Ra8MipiDsiDt = 0x3E;

pub const Ra8MipiDsiLaneSel = u8;
pub const k_ra8_mipi_dsi_lane_none: Ra8MipiDsiLaneSel = 0;
pub const k_ra8_mipi_dsi_lane_clock: Ra8MipiDsiLaneSel = 1 << 0;
pub const k_ra8_mipi_dsi_lane_data: Ra8MipiDsiLaneSel = 1 << 1;
pub const k_ra8_mipi_dsi_lane_all: Ra8MipiDsiLaneSel = (1 << 0) | (1 << 1);

pub const Ra8MipiDsiEvent = u8;
pub const k_ra8_mipi_dsi_event_seq0: Ra8MipiDsiEvent = 0;
pub const k_ra8_mipi_dsi_event_seq1: Ra8MipiDsiEvent = 1;
pub const k_ra8_mipi_dsi_event_video: Ra8MipiDsiEvent = 2;
pub const k_ra8_mipi_dsi_event_receive: Ra8MipiDsiEvent = 3;
pub const k_ra8_mipi_dsi_event_fatal: Ra8MipiDsiEvent = 4;
pub const k_ra8_mipi_dsi_event_phy: Ra8MipiDsiEvent = 5;

pub const Ra8MipiDsiTiming = extern struct {
    clock_stop_time: u16 = 0,
    clock_beforehand_time: u8 = 0,
    clock_keep_time: u8 = 0,
    go_lp_and_back: u16 = 0,
};

pub const Ra8MipiDsiTimeouts = extern struct {
    hs_tx_timeout: u32 = 0,
    lp_rx_host_timeout: u32 = 0,
    turnaround_timeout: u32 = 0,
    bta_timeout: u32 = 0,
    lp_rw_timeout: u32 = 0,
    hs_rw_timeout: u32 = 0,
};

pub const Ra8MipiDsiVideoCfg = extern struct {
    pixel_format: Ra8MipiDsiDt = 0,
    virtual_channel: Ra8MipiDsiVc = 0,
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

pub const Ra8MipiDsiCommand = extern struct {
    cmd_id: Ra8MipiDsiDt = 0,
    virtual_channel: Ra8MipiDsiVc = 0,
    bta: Ra8MipiDsiBta = 0,
    low_power: bool = false,
    ack_request: bool = false,
    aux_operation: bool = false,
    action_code: u8 = 0,
    tx_len: u16 = 0,
    p_tx_buffer: ?[*]const u8 = null,
    p_rx_buffer: ?[*]u8 = null,
};

pub const Ra8MipiDsiRxResult = extern struct {
    data: [2]u8 = @splat(0),
    cmd_id: Ra8MipiDsiDt = 0,
    virtual_channel: Ra8MipiDsiVc = 0,
    long_packet: bool = false,
    rx_success: bool = false,
    rx_fatal_error: bool = false,
    rx_fail: bool = false,
    rx_packet_data_fail: bool = false,
    rx_correctable_error: bool = false,
    rx_ack_and_error: bool = false,
    info_overwritten: bool = false,
};

pub const Ra8MipiDsiLinkStatus = extern struct {
    sequence_ch0_running: bool = false,
    sequence_ch1_running: bool = false,
    video_running: bool = false,
    hs_busy: bool = false,
    lp_busy: bool = false,
};

pub const Ra8MipiDsiAckError = extern struct {
    error_report: u16 = 0,
    virtual_channel: Ra8MipiDsiVc = 0,
};

pub const Ra8MipiDsiConfig = extern struct {
    lane_count: Ra8MipiDsiLaneCount = 0,
    clock_mode: Ra8MipiDsiClockMode = 0,
    max_return_packet_size: u16 = 0,
    ulps_wakeup_period: u8 = 0,
    ecc_check_enable: bool = false,
    eotp_enable: bool = false,
    scramble_enable: bool = false,
    tearing_detect_enable: bool = false,
    crc_check_vc_mask: u8 = 0,
    timing: Ra8MipiDsiTiming = .{},
    timeouts: Ra8MipiDsiTimeouts = .{},
};

pub const Ra8MipiDsiVideoTiming = extern struct {
    horizontal_sync: u16 = 0,
    horizontal_back_porch: u16 = 0,
    horizontal_active: u16 = 0,
    horizontal_front_porch: u16 = 0,
    vertical_sync: u16 = 0,
    vertical_back_porch: u16 = 0,
    vertical_active: u16 = 0,
    vertical_front_porch: u16 = 0,
};

pub const Ra8MipiDsiEventFn = ?*const fn (?*anyopaque, Ra8MipiDsiEvent, u32) callconv(.c) void;

pub extern fn ra8_mipi_dsi_init(cfg: ?*const Ra8MipiDsiConfig) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_exit_stop() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_soft_reset() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_hs_clock_start() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_hs_clock_stop() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_send_short_packet(cmd_id: Ra8MipiDsiDt, vc: Ra8MipiDsiVc, param0: u8, param1: u8) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_send_long_packet(cmd_id: Ra8MipiDsiDt, vc: Ra8MipiDsiVc, data: ?[*]const u8, tx_len: u16, low_power: bool) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_send_command(cmd: ?*const Ra8MipiDsiCommand) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_read_packet(cmd_id: Ra8MipiDsiDt, vc: Ra8MipiDsiVc, param0: u8, param1: u8, p_rx_buffer: ?[*]u8, rx_len: u16) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_ulps_enter(lanes: u8) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_ulps_exit(lanes: u8) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_video_configure(vcfg: ?*const Ra8MipiDsiVideoCfg) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_video_start(vcfg: ?*const Ra8MipiDsiVideoCfg) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_video_stop() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_get_status(out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_link_status_get(out_status: ?*Ra8MipiDsiLinkStatus) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_clear_status(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_ack_error_get(out_err: ?*Ra8MipiDsiAckError) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_rx_result_get(slot: u8, out_result: ?*Ra8MipiDsiRxResult) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_rx_payload_read(dest: ?[*]u8, max_len: u16, out_len: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_te_event_pending(out_pending: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_te_event_clear() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_irq_enable(event: Ra8MipiDsiEvent, mask: u32, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_attach_handler(fn_cb: Ra8MipiDsiEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_dispatch() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_seq0() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_seq1() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_video() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_receive() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_fatal() callconv(.c) void;
pub extern fn ra8_mipi_dsi_dispatch_phy() callconv(.c) void;
pub extern fn ra8_mipi_dsi_set_video_timing(timing: ?*const Ra8MipiDsiVideoTiming) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_send_command_short(dt: Ra8MipiDsiDt, params: ?*const [2]u8) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_send_command_long(dt: Ra8MipiDsiDt, payload: ?[*]const u8, len: u16) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_send_command_payload(packet_type: Ra8MipiDsiDt, payload: ?[*]const u8, len: u16) callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_enter_ulps() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_exit_ulps() callconv(.c) Ra8Err;
pub extern fn ra8_mipi_dsi_get_link_status(out: ?*Ra8MipiDsiLinkStatus) callconv(.c) Ra8Err;
