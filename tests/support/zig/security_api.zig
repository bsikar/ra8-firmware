// FILE-SIZE-OK: pure-Zig test ABI compatibility definitions migrated from deleted C headers
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig C-ABI compatibility surface for `tests/security/tests/*.zig`,
//! replacing per-suite `translate-c` header imports without altering test behavior.

const common = @import("host_common_api");
const soc = @import("ra8_regs");

// ---- fw_core.err (via host_common_api) ----------------------------------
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

// ---- Host fake MMAP / MMIO / MSTP (via host_common_api) -----------------
pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_limits_t = common.ra8_fake_mmio_limits_t;
pub const k_ra8_fake_mmio_max_faults = common.k_ra8_fake_mmio_max_faults;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;
pub const ra8_fake_mmio_set_wait_hook = common.ra8_fake_mmio_set_wait_hook;

pub const ra8_mstp_t = common.ra8_mstp_t;
pub const k_ra8_mstp_rsip = common.k_ra8_mstp_rsip;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;

// ---- Logging (`libs/fw_core/inc/ra8_log.h` + `log_abi.zig`) ----------------
// Note: `ra8_log_byte_sink_fn_t` is per-byte `(void* ctx, uint8_t byte)`.
pub const ra8_log_byte_sink_fn_t = ?*const fn (?*anyopaque, u8) callconv(.c) void;
pub extern fn ra8_log_set_byte_sink(sink: ra8_log_byte_sink_fn_t, ctx: ?*anyopaque) callconv(.c) void;

// ---- Port / pin constants (`soc.common` / `ra8_port_constants.h`) ----------
pub const ra8_port_t = soc.common.ra8_port_t;
pub const k_ra8_port_count = soc.common.k_ra8_port_count;
pub const k_ra8_port_max = soc.common.k_ra8_port_max;
pub const ra8_pin_t = soc.common.ra8_pin_t;
pub const k_ra8_pin_count = soc.common.k_ra8_pin_count;
pub const k_ra8_pin_max = soc.common.k_ra8_pin_max;
pub const ra8_port_pin_t = soc.common.ra8_port_pin_t;
pub const k_ra8_pin_none = soc.common.k_ra8_pin_none;
pub const k_ra8_pin_led1 = soc.common.k_ra8_pin_led1;
pub const k_ra8_pin_led2 = soc.common.k_ra8_pin_led2;
pub const k_ra8_pin_led3 = soc.common.k_ra8_pin_led3;

// ---- DLM registers (`soc.dlm` / `ra8_dlm_regs.h`) --------------------------
pub const ra8_dlm_reg_addr_t = soc.dlm.ra8_dlm_reg_addr_t;
pub const k_ra8_pscu_base_addr = soc.dlm.k_ra8_pscu_base_addr;
pub const k_ra8_pscu_ns_base_addr = soc.dlm.k_ra8_pscu_ns_base_addr;
pub const k_ra8_dlmmon_addr = soc.dlm.k_ra8_dlmmon_addr;
pub const k_ra8_dlmmon_ns_addr = soc.dlm.k_ra8_dlmmon_ns_addr;
pub const k_ra8_cpu_dbg_base_addr = soc.dlm.k_ra8_cpu_dbg_base_addr;
pub const k_ra8_cpu_dbg_ns_base_addr = soc.dlm.k_ra8_cpu_dbg_ns_base_addr;
pub const k_ra8_cpu_dbg_dbgstr_addr = soc.dlm.k_ra8_cpu_dbg_dbgstr_addr;
pub const k_ra8_cpu_dbg_dbgstopcr_addr = soc.dlm.k_ra8_cpu_dbg_dbgstopcr_addr;
pub const k_ra8_cpu_dbg_dbgauth0_addr = soc.dlm.k_ra8_cpu_dbg_dbgauth0_addr;
pub const k_ra8_cpu_dbg_alctrl_addr = soc.dlm.k_ra8_cpu_dbg_alctrl_addr;
pub const k_ra8_dlmmon_state_mask = soc.dlm.k_ra8_dlmmon_state_mask;
pub const k_ra8_dlmmon_state_oem_default = soc.dlm.k_ra8_dlmmon_state_oem_default;
pub const k_ra8_dlmmon_state_rma_req = soc.dlm.k_ra8_dlmmon_state_rma_req;
pub const k_ra8_dlmmon_state_rma_ack = soc.dlm.k_ra8_dlmmon_state_rma_ack;
pub const k_ra8_dlmmon_state_rma_ret = soc.dlm.k_ra8_dlmmon_state_rma_ret;
pub const k_ra8_dbgauth0_dbgen0 = soc.dlm.k_ra8_dbgauth0_dbgen0;
pub const k_ra8_dbgauth0_dbgen1 = soc.dlm.k_ra8_dbgauth0_dbgen1;
pub const k_ra8_dbgauth0_niden0 = soc.dlm.k_ra8_dbgauth0_niden0;
pub const k_ra8_dbgauth0_niden1 = soc.dlm.k_ra8_dbgauth0_niden1;
pub const k_ra8_dbgauth0_deviceen = soc.dlm.k_ra8_dbgauth0_deviceen;
pub const k_ra8_dbgauth0_swdbg = soc.dlm.k_ra8_dbgauth0_swdbg;
pub const k_ra8_dbgauth0_all_enables = soc.dlm.k_ra8_dbgauth0_all_enables;
pub const k_ra8_dbgstr_cdbgpwrupreq = soc.dlm.k_ra8_dbgstr_cdbgpwrupreq;
pub const k_ra8_dbgstr_cdbgpwrupack = soc.dlm.k_ra8_dbgstr_cdbgpwrupack;
pub const k_ra8_alctrl_al_mask = soc.dlm.k_ra8_alctrl_al_mask;
pub const k_ra8_alctrl_failcnt_mask = soc.dlm.k_ra8_alctrl_failcnt_mask;
pub const k_ra8_alctrl_failcnt_shift = soc.dlm.k_ra8_alctrl_failcnt_shift;
pub const k_ra8_alctrl_al0 = soc.dlm.k_ra8_alctrl_al0;
pub const k_ra8_alctrl_al1 = soc.dlm.k_ra8_alctrl_al1;
pub const k_ra8_alctrl_al2 = soc.dlm.k_ra8_alctrl_al2;

// ---- Board memmap & target model (`ra8_board_memmap.h`, `ra8_target_model.h`)
pub const ra8_board_memmap_base_t = usize;
pub const k_ra8_board_mram_base: ra8_board_memmap_base_t = 0x02000000;
pub const k_ra8_board_ofs_cfg_base: ra8_board_memmap_base_t = 0x02C9F000;
pub const k_ra8_board_ofs_otp_base: ra8_board_memmap_base_t = 0x02E07000;
pub const k_ra8_board_itcm_base: ra8_board_memmap_base_t = 0x00000000;
pub const k_ra8_board_dtcm_base: ra8_board_memmap_base_t = 0x20000000;
pub const k_ra8_board_sram_base: ra8_board_memmap_base_t = 0x22000000;
pub const k_ra8_board_noinit_base: ra8_board_memmap_base_t = 0x220FFF00;
pub const k_ra8_board_sdram_base: ra8_board_memmap_base_t = 0x68000000;
pub const k_ra8_board_ns_mram_base: ra8_board_memmap_base_t = 0x12080000;
pub const k_ra8_board_ns_sram_base: ra8_board_memmap_base_t = 0x32100000;

pub const ra8_board_memmap_size_t = u32;
pub const k_ra8_board_mram_size: ra8_board_memmap_size_t = 0x00100000;
pub const k_ra8_board_sram_size: ra8_board_memmap_size_t = 0x000FFF00;
pub const k_ra8_board_noinit_size: ra8_board_memmap_size_t = 0x00000100;
pub const k_ra8_board_ns_mram_size: ra8_board_memmap_size_t = 0x00080000;
pub const k_ra8_board_ns_sram_size: ra8_board_memmap_size_t = 0x000A0000;

pub const k_ra8_periph_bus_base_addr: usize = 0x40000000;
pub const k_ra8_periph_bus_ns_base_addr: usize = 0x50000000;

// ---- SAU (`soc.sau` + `ra8_sau.h`) -----------------------------------------
pub const r_sau_regs_t = soc.sau.r_sau_regs_t;
pub const k_ra8_sau_ctrl_enable = soc.sau.k_ra8_sau_ctrl_enable;
pub const k_ra8_sau_ctrl_allns = soc.sau.k_ra8_sau_ctrl_allns;
pub const k_ra8_sau_rlar_enable = soc.sau.k_ra8_sau_rlar_enable;
pub const k_ra8_sau_rlar_nsc = soc.sau.k_ra8_sau_rlar_nsc;
pub const ra8_sau_regs = soc.sau.ra8_sau_regs;

pub extern fn ra8_sau_is_enabled() callconv(.c) bool;
pub extern fn ra8_sau_region_count() callconv(.c) u8;

// ---- TrustZone IPC attribution & secure boot (`ra8_tz_ipc_attr.h`, `ra8_tz_secure_boot.h`)
pub const ra8_tz_ipc_world_t = u8;
pub const k_ra8_tz_ipc_world_secure: ra8_tz_ipc_world_t = 0;
pub const k_ra8_tz_ipc_world_non_secure: ra8_tz_ipc_world_t = 1;

pub const ra8_tz_ipc_access_t = u8;
pub const k_ra8_tz_ipc_access_privileged: ra8_tz_ipc_access_t = 0;
pub const k_ra8_tz_ipc_access_unprivileged: ra8_tz_ipc_access_t = 1;

pub const ra8_tz_ipc_target_t = u8;
pub const k_ra8_tz_ipc_target_sem_low: ra8_tz_ipc_target_t = 0;
pub const k_ra8_tz_ipc_target_sem_high: ra8_tz_ipc_target_t = 1;
pub const k_ra8_tz_ipc_target_nmi_unit0: ra8_tz_ipc_target_t = 2;
pub const k_ra8_tz_ipc_target_nmi_unit1: ra8_tz_ipc_target_t = 3;
pub const k_ra8_tz_ipc_target_channel0: ra8_tz_ipc_target_t = 4;
pub const k_ra8_tz_ipc_target_channel1: ra8_tz_ipc_target_t = 5;
pub const k_ra8_tz_ipc_target_channel2: ra8_tz_ipc_target_t = 6;
pub const k_ra8_tz_ipc_target_channel3: ra8_tz_ipc_target_t = 7;
pub const k_ra8_tz_ipc_target_count: ra8_tz_ipc_target_t = 8;

pub const ra8_tz_ipc_target_attr_t = extern struct {
    world: ra8_tz_ipc_world_t = 0,
    access: ra8_tz_ipc_access_t = 0,
};

pub const ra8_tz_ipc_attribution_t = extern struct {
    target: [k_ra8_tz_ipc_target_count]ra8_tz_ipc_target_attr_t = @splat(.{}),
};

pub extern fn ra8_tz_ipc_attribution_encode(
    cfg: [*c]const ra8_tz_ipc_attribution_t,
    out_ipcsar: [*c]u32,
    out_ipcpar: [*c]u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_tz_ipc_attribution_cpu1_pingpong(out_cfg: [*c]ra8_tz_ipc_attribution_t) callconv(.c) ra8_err_t;
pub extern fn ra8_tz_secure_boot_security_init_map(cfg: [*c]const ra8_tz_ipc_attribution_t) callconv(.c) ra8_err_t;

pub const ra8_tz_sau_region_t = u8;
pub const k_ra8_tz_sau_region_code_nsc: ra8_tz_sau_region_t = 0;
pub const k_ra8_tz_sau_region_ns_mram: ra8_tz_sau_region_t = 1;
pub const k_ra8_tz_sau_region_sram_nsc: ra8_tz_sau_region_t = 2;
pub const k_ra8_tz_sau_region_ns_sram: ra8_tz_sau_region_t = 3;
pub const k_ra8_tz_sau_region_ns_periph: ra8_tz_sau_region_t = 4;
pub const k_ra8_tz_sau_region_count: ra8_tz_sau_region_t = 5;

pub const ra8_tz_secure_boot_step_t = u8;
pub const k_ra8_tz_secure_boot_step_idle: ra8_tz_secure_boot_step_t = 0;
pub const k_ra8_tz_secure_boot_step_sau_done: ra8_tz_secure_boot_step_t = 1;
pub const k_ra8_tz_secure_boot_step_prcr_unlocked: ra8_tz_secure_boot_step_t = 2;
pub const k_ra8_tz_secure_boot_step_ipcsar_written: ra8_tz_secure_boot_step_t = 3;
pub const k_ra8_tz_secure_boot_step_prcr_relocked: ra8_tz_secure_boot_step_t = 4;
pub const k_ra8_tz_secure_boot_step_blxns_armed: ra8_tz_secure_boot_step_t = 5;
pub const k_ra8_tz_secure_boot_step_branched: ra8_tz_secure_boot_step_t = 6;

pub const k_ra8_tz_ns_rot_header_magic: u32 = 0x3152534E;
pub const k_ra8_tz_ns_rot_header_offset: u8 = 0x40;

pub const ra8_ns_rot_header_t = extern struct {
    magic: u32 = 0,
    body_len: u32 = 0,
};

pub extern fn ra8_tz_ns_signed_body_len(ns_vector_table: [*c]const u32) callconv(.c) u32;
pub extern fn ra8_tz_secure_boot_sau_init() callconv(.c) ra8_err_t;
pub extern fn ra8_tz_secure_boot_security_init(ipcsar_value: u32, ipcpar_value: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_tz_secure_boot_jump_ns(ns_vector_table: [*c]const u32) callconv(.c) ra8_err_t;
pub extern fn ra8_tz_secure_boot_run(ipcsar_value: u32, ipcpar_value: u32, ns_vector_table: [*c]const u32) callconv(.c) ra8_err_t;
pub extern fn ra8_tz_secure_boot_host_reset() callconv(.c) void;
pub extern fn ra8_tz_secure_boot_get_step() callconv(.c) ra8_tz_secure_boot_step_t;
pub extern fn ra8_tz_secure_boot_host_blxns_target() callconv(.c) u32;

// ---- fw_secure_app (`key_vault.h`, `ota_commit.h`, internal headers) -------
pub const fw_key_vault_limits_t = u16;
pub const k_ra8_key_vault_slots: fw_key_vault_limits_t = 8;
pub const k_ra8_key_vault_key_bytes: fw_key_vault_limits_t = 32;
pub const k_ra8_key_vault_chal_bytes: fw_key_vault_limits_t = 32;
pub const k_ra8_key_vault_digest_bytes: fw_key_vault_limits_t = 32;
pub const k_ra8_key_vault_mac_key_bytes: fw_key_vault_limits_t = 32;

pub extern fn fw_key_vault_init() callconv(.c) ra8_err_t;
pub extern fn fw_key_vault_store(slot: u16, key: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_key_vault_sha256_xor_challenge(slot: u16, challenge: [*c]const u8, out: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn fw_key_vault_set_mac_key(key: [*c]const u8, key_len: u16) callconv(.c) ra8_err_t;
pub extern fn fw_key_vault_load_mac_key(out: [*c]u8, out_cap: u16, out_len: [*c]u16) callconv(.c) ra8_err_t;

pub const fw_ota_bank_t = u8;
pub const k_ra8_ota_bank_a: fw_ota_bank_t = 0;
pub const k_ra8_ota_bank_b: fw_ota_bank_t = 1;
pub const k_ra8_ota_bank_config_allowed: u32 = 0x00000003;

pub extern fn fw_ota_commit_reset() callconv(.c) ra8_err_t;
pub extern fn fw_ota_commit_swap_bank(target: fw_ota_bank_t) callconv(.c) ra8_err_t;
pub extern fn fw_ota_commit_pending(out_target: [*c]fw_ota_bank_t) callconv(.c) ra8_err_t;
pub extern fn fw_ota_commit_set_bank_config(raw_value: u32) callconv(.c) ra8_err_t;
pub extern fn fw_ota_commit_get_bank_config(out_value: [*c]u32) callconv(.c) ra8_err_t;

pub const k_ra8_secure_trng_max_bytes: u16 = 256;
pub extern fn priv_ra8_secure_trng_reset() callconv(.c) ra8_err_t;
pub extern fn priv_ra8_secure_trng_read(out: [*c]u8, len: u32) callconv(.c) ra8_err_t;

pub const k_ra8_key_import_blob_bytes: u16 = 48;
pub const k_ra8_key_import_mac_bytes: u16 = 16;
pub const k_ra8_key_import_key_bytes: u16 = 32;
pub const k_ra8_key_import_handle_zero: u16 = 0;
pub extern fn priv_ra8_key_import_reset() callconv(.c) ra8_err_t;
pub extern fn priv_ra8_key_import_seal(blob: [*c]const u8, blob_len: u32, out_handle: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_key_import_resolve(handle: u32, out_slot: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_key_import_build_blob(material: [*c]const u8, out_blob: [*c]u8) callconv(.c) ra8_err_t;

pub const k_ra8_sec_cmac_tag_bytes: u16 = 16;
pub const k_ra8_sec_cmac_key_128: u16 = 16;
pub const k_ra8_sec_cmac_key_256: u16 = 32;
pub const k_ra8_sec_cmac_max_msg_bytes: u16 = 256;
pub extern fn priv_ra8_sec_cmac_compute(
    key: [*c]const u8,
    key_len: u16,
    msg: [*c]const u8,
    msg_len: u32,
    out_mac: [*c]u8,
) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_sec_cmac_verify(
    key: [*c]const u8,
    key_len: u16,
    msg: [*c]const u8,
    msg_len: u32,
    mac: [*c]const u8,
    mac_len: u16,
) callconv(.c) ra8_err_t;

// ---- NSC (`ra8_nsc.h`) -----------------------------------------------------
pub extern fn ra8_nsc_key_vault_challenge(slot: u16, ns_chal: [*c]const u8, ns_digest: [*c]u8) callconv(.c) ra8_err_t;

// ---- Keycache (`fw_keycache.h`) --------------------------------------------
pub const fw_keycache_evict_t = u8;
pub const k_ra8_keycache_evict_lru: fw_keycache_evict_t = 0;
pub const k_ra8_keycache_evict_slru: fw_keycache_evict_t = 1;

pub const fw_keycache_hash_fn = ?*const fn (?*const anyopaque, u32, ?*anyopaque) callconv(.c) u32;
pub const fw_keycache_render_fn = ?*const fn (?*anyopaque, ?*const anyopaque, ?[*]u8, u32, ?*anyopaque) callconv(.c) ra8_err_t;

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

pub const fw_keycache_view_t = extern struct {
    data: [*c]u8 = null,
    user: ?*anyopaque = null,
};

pub extern fn fw_keycache_init(kc: [*c]fw_keycache_t, cfg: [*c]const fw_keycache_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_keycache_get(kc: [*c]fw_keycache_t, key: ?*const anyopaque, out_view: [*c]fw_keycache_view_t) callconv(.c) ra8_err_t;
pub extern fn fw_keycache_prefetch(kc: [*c]fw_keycache_t, key: ?*const anyopaque) callconv(.c) ra8_err_t;
pub extern fn fw_keycache_put(kc: [*c]fw_keycache_t, data: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_keycache_stats(
    kc: [*c]const fw_keycache_t,
    out_hits: [*c]u32,
    out_misses: [*c]u32,
    out_evictions: [*c]u32,
) callconv(.c) ra8_err_t;

// ---- Keyboard & UI rect (`fw_ui.h`, `fw_keyboard.h`) -----------------------
pub const fw_ui_rect_t = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};

pub const ra8_kbd_limits_t = u8;
pub const k_ra8_kbd_rows: ra8_kbd_limits_t = 4;
pub const k_ra8_kbd_max_keys: ra8_kbd_limits_t = 40;
pub const k_ra8_kbd_text_max: ra8_kbd_limits_t = 64;
pub const k_ra8_kbd_no_hit: ra8_kbd_limits_t = 255;

pub const ra8_kbd_layer_t = u8;
pub const k_ra8_kbd_layer_letters: ra8_kbd_layer_t = 0;
pub const k_ra8_kbd_layer_numbers: ra8_kbd_layer_t = 1;
pub const k_ra8_kbd_layer_symbols: ra8_kbd_layer_t = 2;

pub const ra8_kbd_key_kind_t = u8;
pub const k_ra8_kbd_key_char: ra8_kbd_key_kind_t = 0;
pub const k_ra8_kbd_key_space: ra8_kbd_key_kind_t = 1;
pub const k_ra8_kbd_key_backspace: ra8_kbd_key_kind_t = 2;
pub const k_ra8_kbd_key_enter: ra8_kbd_key_kind_t = 3;
pub const k_ra8_kbd_key_shift: ra8_kbd_key_kind_t = 4;
pub const k_ra8_kbd_key_layer: ra8_kbd_key_kind_t = 5;

pub const ra8_kbd_key_t = extern struct {
    rect: fw_ui_rect_t = .{},
    ch_lower: u8 = 0,
    ch_upper: u8 = 0,
    kind: ra8_kbd_key_kind_t = 0,
    aux: u8 = 0,
};

pub const ra8_kbd_layout_t = extern struct {
    keys: [k_ra8_kbd_max_keys]ra8_kbd_key_t = @splat(.{}),
    count: u8 = 0,
    shift: bool = false,
    layer: u8 = 0,
    frame: fw_ui_rect_t = .{},
};

pub const ra8_kbd_text_t = extern struct {
    buf: [k_ra8_kbd_text_max]u8 = @splat(0),
    len: u8 = 0,
    committed: bool = false,
};

pub extern fn ra8_kbd_layout_init(kb: [*c]ra8_kbd_layout_t, frame: [*c]const fw_ui_rect_t) callconv(.c) ra8_err_t;
pub extern fn ra8_kbd_hit(kb: [*c]const ra8_kbd_layout_t, px: i32, py: i32) callconv(.c) u8;
pub inline fn ra8_kbd_key_glyph(kb: [*c]const ra8_kbd_layout_t, key_idx: u8) u8 {
    const Abi = struct {
        extern fn ra8_kbd_key_glyph(kb: [*c]const ra8_kbd_layout_t, key_idx: u8) callconv(.c) c_char;
    };
    return @bitCast(Abi.ra8_kbd_key_glyph(kb, key_idx));
}
pub extern fn ra8_kbd_text_init(t: [*c]ra8_kbd_text_t) callconv(.c) ra8_err_t;
pub extern fn ra8_kbd_apply(t: [*c]ra8_kbd_text_t, kb: [*c]ra8_kbd_layout_t, key_idx: u8) callconv(.c) ra8_err_t;

// ---- PSA Crypto (`fw_crypto.h`) ----------------------------------------
pub const fw_psa_limits_t = u8;
pub const k_ra8_psa_max_keys: fw_psa_limits_t = 16;
pub const k_ra8_psa_max_key_bytes: fw_psa_limits_t = 96;
pub const k_ra8_psa_sha256_len: fw_psa_limits_t = 32;
pub const k_ra8_psa_gcm_nonce_len: fw_psa_limits_t = 12;
pub const k_ra8_psa_gcm_tag_len: fw_psa_limits_t = 16;
pub const k_ra8_psa_max_sig_bytes: fw_psa_limits_t = 96;

pub const fw_psa_key_type_t = u8;
pub const k_ra8_psa_key_type_raw: fw_psa_key_type_t = 0;
pub const k_ra8_psa_key_type_aes: fw_psa_key_type_t = 1;
pub const k_ra8_psa_key_type_hmac: fw_psa_key_type_t = 2;
pub const k_ra8_psa_key_type_ecc_p256_priv: fw_psa_key_type_t = 3;
pub const k_ra8_psa_key_type_ecc_p256_pub: fw_psa_key_type_t = 4;

pub const fw_psa_alg_t = u8;
pub const k_ra8_psa_alg_none: fw_psa_alg_t = 0;
pub const k_ra8_psa_alg_sha_256: fw_psa_alg_t = 1;
pub const k_ra8_psa_alg_aes_gcm: fw_psa_alg_t = 2;
pub const k_ra8_psa_alg_ecdsa_sha_256: fw_psa_alg_t = 3;

pub const fw_psa_key_usage_t = u32;
pub const k_ra8_psa_usage_none: fw_psa_key_usage_t = 0x00;
pub const k_ra8_psa_usage_sign: fw_psa_key_usage_t = 0x01;
pub const k_ra8_psa_usage_verify: fw_psa_key_usage_t = 0x02;
pub const k_ra8_psa_usage_encrypt: fw_psa_key_usage_t = 0x04;
pub const k_ra8_psa_usage_decrypt: fw_psa_key_usage_t = 0x08;
pub const k_ra8_psa_usage_derive: fw_psa_key_usage_t = 0x10;

pub const struct_fw_psa_key_handle = opaque {};
pub const fw_psa_key_t = ?*struct_fw_psa_key_handle;

pub const fw_psa_key_attr_t = extern struct {
    type: fw_psa_key_type_t = 0,
    alg: fw_psa_alg_t = 0,
    usage: fw_psa_key_usage_t = 0,
};

pub extern fn fw_crypto_init() callconv(.c) ra8_err_t;
pub extern fn fw_crypto_deinit() callconv(.c) ra8_err_t;
pub extern fn fw_psa_key_import(
    out_handle: [*c]fw_psa_key_t,
    attr: [*c]const fw_psa_key_attr_t,
    data: [*c]const u8,
    data_len: usize,
) callconv(.c) ra8_err_t;
pub extern fn fw_psa_key_destroy(handle: fw_psa_key_t) callconv(.c) ra8_err_t;
pub extern fn fw_psa_hash_compute(
    alg: fw_psa_alg_t,
    input: [*c]const u8,
    input_len: usize,
    out: [*c]u8,
    out_cap: usize,
    out_len: [*c]usize,
) callconv(.c) ra8_err_t;
pub extern fn fw_psa_sign_hash(
    handle: fw_psa_key_t,
    alg: fw_psa_alg_t,
    hash: [*c]const u8,
    hash_len: usize,
    sig: [*c]u8,
    sig_cap: usize,
    sig_len: [*c]usize,
) callconv(.c) ra8_err_t;
pub extern fn fw_psa_verify_hash(
    handle: fw_psa_key_t,
    alg: fw_psa_alg_t,
    hash: [*c]const u8,
    hash_len: usize,
    sig: [*c]const u8,
    sig_len: usize,
) callconv(.c) ra8_err_t;
pub extern fn fw_psa_aead_encrypt(
    handle: fw_psa_key_t,
    alg: fw_psa_alg_t,
    nonce: [*c]const u8,
    nonce_len: usize,
    aad: [*c]const u8,
    aad_len: usize,
    plain: [*c]const u8,
    plain_len: usize,
    out: [*c]u8,
    out_cap: usize,
    out_len: [*c]usize,
) callconv(.c) ra8_err_t;
pub extern fn fw_psa_aead_decrypt(
    handle: fw_psa_key_t,
    alg: fw_psa_alg_t,
    nonce: [*c]const u8,
    nonce_len: usize,
    aad: [*c]const u8,
    aad_len: usize,
    cipher: [*c]const u8,
    cipher_len: usize,
    out: [*c]u8,
    out_cap: usize,
    out_len: [*c]usize,
) callconv(.c) ra8_err_t;
pub extern fn fw_crypto_random(out: [*c]u8, out_len: usize) callconv(.c) ra8_err_t;

// ---- Root of Trust (`ra8_rot.h`) -------------------------------------------
pub const ra8_rot_size_t = u8;
pub const k_ra8_rot_digest_bytes: ra8_rot_size_t = 32;
pub const k_ra8_rot_sig_bytes: ra8_rot_size_t = 64;
pub const k_ra8_rot_pubkey_bytes: ra8_rot_size_t = 65;

pub const ra8_rot_const_t = u32;
pub const k_ra8_rot_trailer_magic: ra8_rot_const_t = 0x524F5431;
pub const k_ra8_rot_version: ra8_rot_const_t = 0x00000001;
pub const k_ra8_rot_body_max: ra8_rot_const_t = 0x00100000;

pub const ra8_rot_trailer_t = extern struct {
    magic: u32 = 0,
    version: u32 = 0,
    img_version: u32 = 0,
    body_len: u32 = 0,
    sig_len: u32 = 0,
    digest: [k_ra8_rot_digest_bytes]u8 = @splat(0),
    sig: [k_ra8_rot_sig_bytes]u8 = @splat(0),
};

pub extern fn ra8_rot_verify_image(
    body: [*c]const u8,
    body_len: u32,
    trailer: [*c]const ra8_rot_trailer_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rot_trailer_after(image_base: ?*const anyopaque, body_len: u32) callconv(.c) [*c]const ra8_rot_trailer_t;
pub extern fn ra8_rot_trailer_image_version(trailer: [*c]const ra8_rot_trailer_t) callconv(.c) u32;
pub extern fn ra8_rot_root_public_key(out_key: [*c][*c]const u8, out_len: [*c]u32) callconv(.c) ra8_err_t;

// ---- DFU encrypted key & decrypt (`ra8_dfu_enc_key.h`, `ra8_dfu_decrypt.h`)
pub const ra8_dfu_enc_key_size_t = u8;
pub const k_ra8_dfu_enc_privkey_bytes: ra8_dfu_enc_key_size_t = 32;
pub const k_ra8_dfu_enc_pubkey_bytes: ra8_dfu_enc_key_size_t = 65;
pub const k_ra8_dfu_enc_fingerprint_bytes: ra8_dfu_enc_key_size_t = 12;
pub const k_ra8_dfu_enc_page_bytes: ra8_dfu_enc_key_size_t = 32;
pub const k_ra8_dfu_enc_record_crc_span: ra8_dfu_enc_key_size_t = 60;
pub const k_ra8_dfu_enc_record_bytes: ra8_dfu_enc_key_size_t = 64;

pub const ra8_dfu_enc_key_const_t = u32;
pub const k_ra8_dfu_enc_record_magic: ra8_dfu_enc_key_const_t = 0x5238444B;
pub const k_ra8_dfu_enc_record_version: ra8_dfu_enc_key_const_t = 0x00000001;
pub const k_ra8_dfu_enc_extra_mram_offset: ra8_dfu_enc_key_const_t = 0x000000A0;
pub const k_ra8_dfu_enc_extra_mram_addr: ra8_dfu_enc_key_const_t = 0x02E076A0;

pub const ra8_dfu_enc_key_backend_t = u8;
pub const k_ra8_dfu_enc_backend_none: ra8_dfu_enc_key_backend_t = 0;
pub const k_ra8_dfu_enc_backend_rsip_slot: ra8_dfu_enc_key_backend_t = 1;
pub const k_ra8_dfu_enc_backend_otp: ra8_dfu_enc_key_backend_t = 2;
pub const k_ra8_dfu_enc_backend_dev_key: ra8_dfu_enc_key_backend_t = 3;

pub const ra8_dfu_enc_key_flags_t = u32;
pub const k_ra8_dfu_enc_flag_none: ra8_dfu_enc_key_flags_t = 0x00000000;
pub const k_ra8_dfu_enc_flag_ecies_p256: ra8_dfu_enc_key_flags_t = 0x00000001;
pub const k_ra8_dfu_enc_flag_dev_only: ra8_dfu_enc_key_flags_t = 0x80000000;
pub const k_ra8_dfu_enc_flag_valid_mask: ra8_dfu_enc_key_flags_t = 0x80000001;

pub const ra8_dfu_enc_key_record_t = extern struct {
    magic: u32 = 0,
    version: u32 = 0,
    flags: u32 = 0,
    key_id: u32 = 0,
    priv_scalar: [k_ra8_dfu_enc_privkey_bytes]u8 = @splat(0),
    pub_fingerprint: [k_ra8_dfu_enc_fingerprint_bytes]u8 = @splat(0),
    crc32: u32 = 0,
};

pub const ra8_dfu_enc_key_slot_t = extern struct {
    backend: u8 = 0,
    reserved0: u8 = 0,
    reserved1: u8 = 0,
    reserved2: u8 = 0,
    key_id: u32 = 0,
    flags: u32 = 0,
    priv_scalar: [k_ra8_dfu_enc_privkey_bytes]u8 = @splat(0),
    pub_fingerprint: [k_ra8_dfu_enc_fingerprint_bytes]u8 = @splat(0),
};

pub const ra8_dfu_enc_key_read_rsip_fn_t = ?*const fn (u32, [*c]ra8_dfu_enc_key_slot_t) callconv(.c) ra8_err_t;
pub const ra8_dfu_enc_key_read_otp_fn_t = ?*const fn ([*c]ra8_dfu_enc_key_record_t) callconv(.c) ra8_err_t;
pub const ra8_dfu_enc_key_read_dev_fn_t = ?*const fn ([*c]ra8_dfu_enc_key_record_t) callconv(.c) ra8_err_t;

pub const ra8_dfu_enc_key_provider_t = extern struct {
    read_rsip: ra8_dfu_enc_key_read_rsip_fn_t = null,
    read_otp: ra8_dfu_enc_key_read_otp_fn_t = null,
    read_dev: ra8_dfu_enc_key_read_dev_fn_t = null,
    allow_dev: u8 = 0,
    reserved0: u8 = 0,
    reserved1: u8 = 0,
    reserved2: u8 = 0,
};

pub extern fn ra8_dfu_enc_key_validate_scalar(scalar32: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_enc_key_record_validate(record: [*c]const ra8_dfu_enc_key_record_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_enc_key_record_seal(
    key_id: u32,
    flags: u32,
    priv_scalar32: [*c]const u8,
    pub_fingerprint12: [*c]const u8,
    out_record: [*c]ra8_dfu_enc_key_record_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_enc_key_load(
    provider: [*c]const ra8_dfu_enc_key_provider_t,
    slot_id: u32,
    out_slot: [*c]ra8_dfu_enc_key_slot_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_enc_key_zeroize(slot: [*c]ra8_dfu_enc_key_slot_t) callconv(.c) void;
pub extern fn ra8_dfu_enc_key_record_zeroize(record: [*c]ra8_dfu_enc_key_record_t) callconv(.c) void;
pub extern fn ra8_dfu_enc_key_default_provider() callconv(.c) [*c]const ra8_dfu_enc_key_provider_t;
pub extern fn ra8_dfu_enc_key_provision_otp(record: [*c]const ra8_dfu_enc_key_record_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_enc_key_reset_host_otp() callconv(.c) void;

pub const ra8_dfu_enc_size_t = u8;
pub const k_ra8_dfu_enc_reserved_bytes: ra8_dfu_enc_size_t = 3;
pub const k_ra8_dfu_enc_nonce_counter_bytes: ra8_dfu_enc_size_t = 4;
pub const k_ra8_dfu_enc_nonce_random_bytes: ra8_dfu_enc_size_t = 12;
pub const k_ra8_dfu_enc_aes_key_bytes: ra8_dfu_enc_size_t = 16;
pub const k_ra8_dfu_enc_nonce_iv_bytes: ra8_dfu_enc_size_t = 16;
pub const k_ra8_dfu_enc_shared_secret_bytes: ra8_dfu_enc_size_t = 32;
pub const k_ra8_dfu_enc_mac_key_bytes: ra8_dfu_enc_size_t = 32;
pub const k_ra8_dfu_enc_mac_tag_bytes: ra8_dfu_enc_size_t = 32;
pub const k_ra8_dfu_enc_envelope_mac_span: ra8_dfu_enc_size_t = 116;
pub const k_ra8_dfu_enc_envelope_bytes: ra8_dfu_enc_size_t = 148;

pub const ra8_dfu_enc_const_t = u32;
pub const k_ra8_dfu_enc_envelope_magic: ra8_dfu_enc_const_t = 0x5238454E;
pub const k_ra8_dfu_enc_envelope_version: ra8_dfu_enc_const_t = 0x00000001;
pub const k_ra8_dfu_enc_envelope_flag_ecies_aes128_ctr: ra8_dfu_enc_const_t = 0x00000001;
pub const k_ra8_dfu_enc_envelope_flag_valid_mask: ra8_dfu_enc_const_t = 0x00000001;

pub const ra8_dfu_enc_image_kind_t = u8;
pub const k_ra8_dfu_img_kind_unknown: ra8_dfu_enc_image_kind_t = 0;
pub const k_ra8_dfu_img_kind_plaintext: ra8_dfu_enc_image_kind_t = 1;
pub const k_ra8_dfu_img_kind_encrypted: ra8_dfu_enc_image_kind_t = 2;

pub const ra8_dfu_enc_envelope_t = extern struct {
    magic: u32 = 0,
    version: u32 = 0,
    flags: u32 = 0,
    body_len: u32 = 0,
    ephem_pubkey: [k_ra8_dfu_enc_pubkey_bytes]u8 = @splat(0),
    reserved: [k_ra8_dfu_enc_reserved_bytes]u8 = @splat(0),
    nonce_iv: [k_ra8_dfu_enc_nonce_iv_bytes]u8 = @splat(0),
    wrapped_key: [k_ra8_dfu_enc_aes_key_bytes]u8 = @splat(0),
    mac_tag: [k_ra8_dfu_enc_mac_tag_bytes]u8 = @splat(0),
};

pub const ra8_dfu_decrypt_ecdh_fn_t = ?*const fn ([*c]const u8, [*c]const u8, [*c]u8) callconv(.c) ra8_err_t;
pub const ra8_dfu_decrypt_aes_ctr_fn_t = ?*const fn ([*c]const u8, [*c]const u8, [*c]const u8, [*c]u8, u32) callconv(.c) ra8_err_t;
pub const ra8_dfu_decrypt_sha256_fn_t = ?*const fn ([*c]const u8, u32, [*c]u8) callconv(.c) ra8_err_t;

pub const ra8_dfu_decrypt_crypto_t = extern struct {
    ecdh_p256: ra8_dfu_decrypt_ecdh_fn_t = null,
    aes128_ctr: ra8_dfu_decrypt_aes_ctr_fn_t = null,
    sha256: ra8_dfu_decrypt_sha256_fn_t = null,
};

pub extern fn ra8_dfu_enc_envelope_validate(env: [*c]const ra8_dfu_enc_envelope_t, expected_body_len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_enc_classify_image(slot_base: ?*const anyopaque, body_len: u32) callconv(.c) ra8_dfu_enc_image_kind_t;
pub extern fn ra8_dfu_enc_envelope_after(slot_base: ?*const anyopaque, body_len: u32) callconv(.c) [*c]const ra8_dfu_enc_envelope_t;
pub extern fn ra8_dfu_enc_rot_trailer_after(slot_base: ?*const anyopaque, body_len: u32) callconv(.c) [*c]const ra8_rot_trailer_t;
pub extern fn ra8_dfu_decrypt_set_crypto(crypto: [*c]const ra8_dfu_decrypt_crypto_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_decrypt_set_key_provider(provider: [*c]const ra8_dfu_enc_key_provider_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_decrypt_body_with_key(
    ciphertext: [*c]const u8,
    body_len: u32,
    envelope: [*c]const ra8_dfu_enc_envelope_t,
    device_priv_scalar32: [*c]const u8,
    out_plaintext: [*c]u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_decrypt_copy_and_verify(
    slot_base: ?*const anyopaque,
    body_len: u32,
    run_dst: [*c]u8,
    run_dst_cap: u32,
    key_provider: [*c]const ra8_dfu_enc_key_provider_t,
    out_img_version: [*c]u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_decrypt_zeroize(buf: [*c]u8, len: u32) callconv(.c) void;

// ---- RSIP registers & constants (`soc.rsip` / `ra8_rsip_regs.h`) -----------
pub const ra8_rsip_reg32 = soc.rsip.fields.ra8_rsip_reg32;
pub const k_ra8_rsip_base_addr = soc.rsip.offsets.k_ra8_rsip_base_addr;

pub const k_ra8_rsip_off_ctrl = soc.rsip.offsets.k_ra8_rsip_off_ctrl;
pub const k_ra8_rsip_off_status = soc.rsip.offsets.k_ra8_rsip_off_status;
pub const k_ra8_rsip_off_isr = soc.rsip.offsets.k_ra8_rsip_off_isr;
pub const k_ra8_rsip_off_dotf0_ctrl = soc.rsip.offsets.k_ra8_rsip_off_dotf0_ctrl;
pub const k_ra8_rsip_off_dotf1_ctrl = soc.rsip.offsets.k_ra8_rsip_off_dotf1_ctrl;
pub const k_ra8_rsip_off_kdf_out = soc.rsip.offsets.k_ra8_rsip_off_kdf_out;
pub const k_ra8_rsip_off_mbox_op = soc.rsip.offsets.k_ra8_rsip_off_mbox_op;
pub const k_ra8_rsip_off_mbox_ret = soc.rsip.offsets.k_ra8_rsip_off_mbox_ret;
pub const k_ra8_rsip_off_data_out0 = soc.rsip.offsets.k_ra8_rsip_off_data_out0;
pub const k_ra8_rsip_off_data_out1 = soc.rsip.offsets.k_ra8_rsip_off_data_out1;
pub const k_ra8_rsip_off_data_out2 = soc.rsip.offsets.k_ra8_rsip_off_data_out2;
pub const k_ra8_rsip_off_data_out3 = soc.rsip.offsets.k_ra8_rsip_off_data_out3;
pub const k_ra8_rsip_off_sym_iv3 = soc.rsip.offsets.k_ra8_rsip_off_sym_iv3;
pub const k_ra8_rsip_off_hash_status = soc.rsip.offsets.k_ra8_rsip_off_hash_status;
pub const k_ra8_rsip_off_asym_ctrl = soc.rsip.offsets.k_ra8_rsip_off_asym_ctrl;
pub const k_ra8_rsip_off_asym_curve = soc.rsip.offsets.k_ra8_rsip_off_asym_curve;
pub const k_ra8_rsip_off_asym_arg = soc.rsip.offsets.k_ra8_rsip_off_asym_arg;
pub const k_ra8_rsip_off_asym_rsa_size = soc.rsip.offsets.k_ra8_rsip_off_asym_rsa_size;
pub const k_ra8_rsip_off_kv_ctrl = soc.rsip.offsets.k_ra8_rsip_off_kv_ctrl;
pub const k_ra8_rsip_off_kv_slot = soc.rsip.offsets.k_ra8_rsip_off_kv_slot;
pub const k_ra8_rsip_off_kv_data = soc.rsip.offsets.k_ra8_rsip_off_kv_data;
pub const k_ra8_rsip_off_kw_handle = soc.rsip.offsets.k_ra8_rsip_off_kw_handle;

pub const k_ra8_rsip_mask_ctrl_enable = soc.rsip.fields.k_ra8_rsip_mask_ctrl_enable;
pub const k_ra8_rsip_mask_ctrl_dpa_arm = soc.rsip.fields.k_ra8_rsip_mask_ctrl_dpa_arm;
pub const k_ra8_rsip_mask_status_bistok = soc.rsip.fields.k_ra8_rsip_mask_status_bistok;
pub const k_ra8_rsip_mask_isr_done = soc.rsip.fields.k_ra8_rsip_mask_isr_done;
pub const k_ra8_rsip_mask_isr_rnd = soc.rsip.fields.k_ra8_rsip_mask_isr_rnd;

pub const ra8_rsip_aes_mode_t = soc.rsip.fields.ra8_rsip_aes_mode_t;
pub const k_ra8_rsip_aes_mode_ecb = soc.rsip.fields.k_ra8_rsip_aes_mode_ecb;
pub const k_ra8_rsip_aes_mode_cbc = soc.rsip.fields.k_ra8_rsip_aes_mode_cbc;
pub const k_ra8_rsip_aes_mode_ctr = soc.rsip.fields.k_ra8_rsip_aes_mode_ctr;
pub const k_ra8_rsip_aes_mode_gcm = soc.rsip.fields.k_ra8_rsip_aes_mode_gcm;
pub const k_ra8_rsip_aes_mode_ccm = soc.rsip.fields.k_ra8_rsip_aes_mode_ccm;
pub const k_ra8_rsip_aes_mode_cmac = soc.rsip.fields.k_ra8_rsip_aes_mode_cmac;
pub const k_ra8_rsip_aes_mode_gmac = soc.rsip.fields.k_ra8_rsip_aes_mode_gmac;

pub const ra8_rsip_aes_dir_t = soc.rsip.fields.ra8_rsip_aes_dir_t;
pub const k_ra8_rsip_dir_encrypt = soc.rsip.fields.k_ra8_rsip_dir_encrypt;
pub const k_ra8_rsip_dir_decrypt = soc.rsip.fields.k_ra8_rsip_dir_decrypt;

pub const k_ra8_rsip_sym_alg_aes128 = soc.rsip.fields.k_ra8_rsip_sym_alg_aes128;

pub const ra8_rsip_hash_alg_t = soc.rsip.fields.ra8_rsip_hash_alg_t;
pub const k_ra8_rsip_hash_sha224 = soc.rsip.fields.k_ra8_rsip_hash_sha224;
pub const k_ra8_rsip_hash_sha256 = soc.rsip.fields.k_ra8_rsip_hash_sha256;
pub const k_ra8_rsip_hash_sha384 = soc.rsip.fields.k_ra8_rsip_hash_sha384;
pub const k_ra8_rsip_hash_sha512 = soc.rsip.fields.k_ra8_rsip_hash_sha512;
pub const k_ra8_rsip_hash_sha512_224 = soc.rsip.fields.k_ra8_rsip_hash_sha512_224;
pub const k_ra8_rsip_hash_sha512_256 = soc.rsip.fields.k_ra8_rsip_hash_sha512_256;
pub const k_ra8_rsip_hash_sha3_224 = soc.rsip.fields.k_ra8_rsip_hash_sha3_224;
pub const k_ra8_rsip_hash_sha3_256 = soc.rsip.fields.k_ra8_rsip_hash_sha3_256;
pub const k_ra8_rsip_hash_sha3_384 = soc.rsip.fields.k_ra8_rsip_hash_sha3_384;
pub const k_ra8_rsip_hash_sha3_512 = soc.rsip.fields.k_ra8_rsip_hash_sha3_512;
pub const k_ra8_rsip_hash_shake128 = soc.rsip.fields.k_ra8_rsip_hash_shake128;
pub const k_ra8_rsip_hash_shake256 = soc.rsip.fields.k_ra8_rsip_hash_shake256;

pub const ra8_rsip_rsa_size_t = soc.rsip.fields.ra8_rsip_rsa_size_t;
pub const k_ra8_rsip_rsa_1024 = soc.rsip.fields.k_ra8_rsip_rsa_1024;
pub const k_ra8_rsip_rsa_2048 = soc.rsip.fields.k_ra8_rsip_rsa_2048;
pub const k_ra8_rsip_rsa_3072 = soc.rsip.fields.k_ra8_rsip_rsa_3072;
pub const k_ra8_rsip_rsa_4096 = soc.rsip.fields.k_ra8_rsip_rsa_4096;

pub const ra8_rsip_rsa_pad_t = soc.rsip.fields.ra8_rsip_rsa_pad_t;
pub const k_ra8_rsip_rsa_pad_oaep = soc.rsip.fields.k_ra8_rsip_rsa_pad_oaep;

pub const ra8_rsip_curve_t = soc.rsip.fields.ra8_rsip_curve_t;
pub const k_ra8_rsip_curve_secp192r1 = soc.rsip.fields.k_ra8_rsip_curve_secp192r1;
pub const k_ra8_rsip_curve_secp224r1 = soc.rsip.fields.k_ra8_rsip_curve_secp224r1;
pub const k_ra8_rsip_curve_secp256r1 = soc.rsip.fields.k_ra8_rsip_curve_secp256r1;
pub const k_ra8_rsip_curve_secp384r1 = soc.rsip.fields.k_ra8_rsip_curve_secp384r1;
pub const k_ra8_rsip_curve_secp521r1 = soc.rsip.fields.k_ra8_rsip_curve_secp521r1;
pub const k_ra8_rsip_curve_secp256k1 = soc.rsip.fields.k_ra8_rsip_curve_secp256k1;
pub const k_ra8_rsip_curve_brain384r1 = soc.rsip.fields.k_ra8_rsip_curve_brain384r1;
pub const k_ra8_rsip_curve_brain512r1 = soc.rsip.fields.k_ra8_rsip_curve_brain512r1;
pub const k_ra8_rsip_curve_ed25519 = soc.rsip.fields.k_ra8_rsip_curve_ed25519;

pub const k_ra8_rsip_asym_op_rsa_encrypt = soc.rsip.fields.k_ra8_rsip_asym_op_rsa_encrypt;
pub const k_ra8_rsip_asym_op_rsa_decrypt = soc.rsip.fields.k_ra8_rsip_asym_op_rsa_decrypt;
pub const k_ra8_rsip_asym_op_ecdsa_sign = soc.rsip.fields.k_ra8_rsip_asym_op_ecdsa_sign;
pub const k_ra8_rsip_asym_op_ecdsa_verify = soc.rsip.fields.k_ra8_rsip_asym_op_ecdsa_verify;
pub const k_ra8_rsip_asym_op_eddsa_sign = soc.rsip.fields.k_ra8_rsip_asym_op_eddsa_sign;
pub const k_ra8_rsip_asym_op_eddsa_verify = soc.rsip.fields.k_ra8_rsip_asym_op_eddsa_verify;

pub const ra8_rsip_oem_cmd_t = soc.rsip.fields.ra8_rsip_oem_cmd_t;
pub const k_ra8_rsip_oem_cmd_invalid = soc.rsip.fields.k_ra8_rsip_oem_cmd_invalid;
pub const k_ra8_rsip_oem_cmd_aes128 = soc.rsip.fields.k_ra8_rsip_oem_cmd_aes128;
pub const k_ra8_rsip_oem_cmd_aes192 = soc.rsip.fields.k_ra8_rsip_oem_cmd_aes192;
pub const k_ra8_rsip_oem_cmd_aes256 = soc.rsip.fields.k_ra8_rsip_oem_cmd_aes256;
pub const k_ra8_rsip_oem_cmd_aes128_xts = soc.rsip.fields.k_ra8_rsip_oem_cmd_aes128_xts;
pub const k_ra8_rsip_oem_cmd_chacha20 = soc.rsip.fields.k_ra8_rsip_oem_cmd_chacha20;
pub const k_ra8_rsip_oem_cmd_hmac_sha224 = soc.rsip.fields.k_ra8_rsip_oem_cmd_hmac_sha224;
pub const k_ra8_rsip_oem_cmd_hmac_sha256 = soc.rsip.fields.k_ra8_rsip_oem_cmd_hmac_sha256;
pub const k_ra8_rsip_oem_cmd_hmac_sha384 = soc.rsip.fields.k_ra8_rsip_oem_cmd_hmac_sha384;
pub const k_ra8_rsip_oem_cmd_hmac_sha512 = soc.rsip.fields.k_ra8_rsip_oem_cmd_hmac_sha512;
pub const k_ra8_rsip_oem_cmd_hmac_sha512_224 = soc.rsip.fields.k_ra8_rsip_oem_cmd_hmac_sha512_224;
pub const k_ra8_rsip_oem_cmd_hmac_sha512_256 = soc.rsip.fields.k_ra8_rsip_oem_cmd_hmac_sha512_256;
pub const k_ra8_rsip_oem_cmd_rsa2048_priv = soc.rsip.fields.k_ra8_rsip_oem_cmd_rsa2048_priv;
pub const k_ra8_rsip_oem_cmd_ecc_secp256r1_priv = soc.rsip.fields.k_ra8_rsip_oem_cmd_ecc_secp256r1_priv;
pub const k_ra8_rsip_oem_cmd_ecc_ed25519_priv = soc.rsip.fields.k_ra8_rsip_oem_cmd_ecc_ed25519_priv;

pub const k_ra8_rsip_handle_words_aes128 = soc.rsip.fields.k_ra8_rsip_handle_words_aes128;
pub const k_ra8_rsip_handle_words_aes192 = soc.rsip.fields.k_ra8_rsip_handle_words_aes192;
pub const k_ra8_rsip_handle_words_aes256 = soc.rsip.fields.k_ra8_rsip_handle_words_aes256;
pub const k_ra8_rsip_handle_words_chacha20 = soc.rsip.fields.k_ra8_rsip_handle_words_chacha20;
pub const k_ra8_rsip_handle_words_hmac_sha224 = soc.rsip.fields.k_ra8_rsip_handle_words_hmac_sha224;
pub const k_ra8_rsip_handle_words_hmac_sha256 = soc.rsip.fields.k_ra8_rsip_handle_words_hmac_sha256;
pub const k_ra8_rsip_handle_words_hmac_sha384 = soc.rsip.fields.k_ra8_rsip_handle_words_hmac_sha384;
pub const k_ra8_rsip_handle_words_hmac_sha512 = soc.rsip.fields.k_ra8_rsip_handle_words_hmac_sha512;
pub const k_ra8_rsip_handle_words_ecc256_priv = soc.rsip.fields.k_ra8_rsip_handle_words_ecc256_priv;
pub const k_ra8_rsip_handle_words_rsa2048_priv = soc.rsip.fields.k_ra8_rsip_handle_words_rsa2048_priv;
pub const k_ra8_rsip_handle_words_rsa4096_priv = soc.rsip.fields.k_ra8_rsip_handle_words_rsa4096_priv;

pub const ra8_rsip_kdf_op_t = soc.rsip.fields.ra8_rsip_kdf_op_t;
pub const k_ra8_rsip_kdf_op_hkdf_sha256 = soc.rsip.fields.k_ra8_rsip_kdf_op_hkdf_sha256;
pub const k_ra8_rsip_kdf_op_hkdf_sha384 = soc.rsip.fields.k_ra8_rsip_kdf_op_hkdf_sha384;
pub const k_ra8_rsip_kdf_op_hkdf_sha512 = soc.rsip.fields.k_ra8_rsip_kdf_op_hkdf_sha512;
pub const k_ra8_rsip_kdf_op_huk_label = soc.rsip.fields.k_ra8_rsip_kdf_op_huk_label;
pub const k_ra8_rsip_kdf_op_uid_label = soc.rsip.fields.k_ra8_rsip_kdf_op_uid_label;

pub const k_ra8_rsip_kv_op_read = soc.rsip.fields.k_ra8_rsip_kv_op_read;
pub const k_ra8_rsip_kv_op_write = soc.rsip.fields.k_ra8_rsip_kv_op_write;
pub const k_ra8_rsip_kv_op_erase = soc.rsip.fields.k_ra8_rsip_kv_op_erase;

pub const ra8_rsip_life_state_t = soc.rsip.fields.ra8_rsip_life_state_t;
pub const k_ra8_rsip_life_cm = soc.rsip.fields.k_ra8_rsip_life_cm;
pub const k_ra8_rsip_life_dpl = soc.rsip.fields.k_ra8_rsip_life_dpl;

pub const ra8_rsip_debug_level_t = soc.rsip.fields.ra8_rsip_debug_level_t;
pub const k_ra8_rsip_debug_al0 = soc.rsip.fields.k_ra8_rsip_debug_al0;
pub const k_ra8_rsip_debug_al1 = soc.rsip.fields.k_ra8_rsip_debug_al1;

pub const k_ra8_rsip_tamper_src_ext0 = soc.rsip.fields.k_ra8_rsip_tamper_src_ext0;
pub const k_ra8_rsip_tamper_src_volt = soc.rsip.fields.k_ra8_rsip_tamper_src_volt;
pub const k_ra8_rsip_dotf_on = soc.rsip.fields.k_ra8_rsip_dotf_on;
pub const k_ra8_rsip_sha256_digest_bytes = soc.rsip.fields.k_ra8_rsip_sha256_digest_bytes;

// ---- RSIP HAL (`ra8_rsip_core.h`, `ra8_rsip_keys.h`, `ra8_rsip_mgmt.h`) ----
pub const ra8_rsip_config_t = extern struct {
    run_bist: bool = false,
};

pub const ra8_rsip_event_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const ra8_rsip_backend_t = u8;
pub const k_ra8_rsip_backend_unsupported: ra8_rsip_backend_t = 0;
pub const k_ra8_rsip_backend_software: ra8_rsip_backend_t = 1;
pub const k_ra8_rsip_backend_hardware: ra8_rsip_backend_t = 2;

pub const ra8_rsip_op_t = u8;
pub const k_ra8_rsip_op_trng: ra8_rsip_op_t = 0;
pub const k_ra8_rsip_op_sha256: ra8_rsip_op_t = 1;
pub const k_ra8_rsip_op_aes: ra8_rsip_op_t = 2;
pub const k_ra8_rsip_op_ecdsa: ra8_rsip_op_t = 3;

pub const k_ra8_rsip_sha256_state_words: u16 = 8;
pub const k_ra8_rsip_sha256_block: u16 = 64;
pub const k_ra8_rsip_hmac_inner_pad: u16 = 0x36;
pub const k_ra8_rsip_hmac_outer_pad: u16 = 0x5C;

pub const ra8_rsip_sha256_ctx_t = extern struct {
    state: [k_ra8_rsip_sha256_state_words]u32 = @splat(0),
    block: [k_ra8_rsip_sha256_block]u8 = @splat(0),
    total_bytes: u64 = 0,
    used: u32 = 0,
    initialized: u8 = 0,
};

pub const ra8_rsip_hmac_sha256_ctx_t = extern struct {
    inner: ra8_rsip_sha256_ctx_t = .{},
    key_block: [k_ra8_rsip_sha256_block]u8 = @splat(0),
    initialized: u8 = 0,
};

pub const ra8_rsip_key_handle_t = extern struct {
    alg: u32 = 0,
    body_words: u32 = 0,
    body: [k_ra8_rsip_handle_words_rsa4096_priv]u32 = @splat(0),
};

pub extern fn ra8_rsip_get_backend(op: ra8_rsip_op_t) callconv(.c) ra8_rsip_backend_t;
pub extern fn ra8_rsip_backend_name(backend: ra8_rsip_backend_t) callconv(.c) [*:0]const u8;
pub extern fn ra8_rsip_init(cfg: [*c]const ra8_rsip_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_get_status(out: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_clear_status(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_attach_handler(fn_cb: ra8_rsip_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_dispatch() callconv(.c) void;
pub extern fn ra8_rsip_trng_read(buf: [*c]u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_sha256(msg: [*c]const u8, msg_len: u32, digest: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_sha256_init(ctx: [*c]ra8_rsip_sha256_ctx_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_sha256_update(ctx: [*c]ra8_rsip_sha256_ctx_t, data: [*c]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_sha256_final(ctx: [*c]ra8_rsip_sha256_ctx_t, digest_out: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_hmac_sha256_init(ctx: [*c]ra8_rsip_hmac_sha256_ctx_t, key: [*c]const u8, key_len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_hmac_sha256_update(ctx: [*c]ra8_rsip_hmac_sha256_ctx_t, data: [*c]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_hmac_sha256_final(ctx: [*c]ra8_rsip_hmac_sha256_ctx_t, mac_out: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_exit_stop() callconv(.c) ra8_err_t;

pub extern fn ra8_rsip_aes128_install_plain(key: [*c]const u8, out: [*c]ra8_rsip_key_handle_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_aes192_install_plain(key: [*c]const u8, out: [*c]ra8_rsip_key_handle_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_aes256_install_plain(key: [*c]const u8, out: [*c]ra8_rsip_key_handle_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_chacha20_install_plain(key: [*c]const u8, out: [*c]ra8_rsip_key_handle_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_hmac_install_plain(
    alg: ra8_rsip_oem_cmd_t,
    key: [*c]const u8,
    key_len: u32,
    out: [*c]ra8_rsip_key_handle_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_oem_install(
    cmd: ra8_rsip_oem_cmd_t,
    iv: [*c]const u8,
    oem_blob: [*c]const u8,
    blob_len: u32,
    out: [*c]ra8_rsip_key_handle_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_aes_cipher(
    key: [*c]const ra8_rsip_key_handle_t,
    mode: ra8_rsip_aes_mode_t,
    dir: ra8_rsip_aes_dir_t,
    iv: [*c]const u8,
    in: [*c]const u8,
    out: [*c]u8,
    len: u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_aes_gcm(
    key: [*c]const ra8_rsip_key_handle_t,
    dir: ra8_rsip_aes_dir_t,
    iv: [*c]const u8,
    aad: [*c]const u8,
    aad_len: u32,
    in: [*c]const u8,
    out: [*c]u8,
    in_len: u32,
    tag: [*c]u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_aes_ccm(
    key: [*c]const ra8_rsip_key_handle_t,
    dir: ra8_rsip_aes_dir_t,
    iv: [*c]const u8,
    aad: [*c]const u8,
    aad_len: u32,
    in: [*c]const u8,
    out: [*c]u8,
    in_len: u32,
    tag: [*c]u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_chacha20(
    key: [*c]const ra8_rsip_key_handle_t,
    dir: ra8_rsip_aes_dir_t,
    nonce: [*c]const u8,
    counter: u32,
    in: [*c]const u8,
    out: [*c]u8,
    len: u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_chacha20_poly1305(
    key: [*c]const ra8_rsip_key_handle_t,
    dir: ra8_rsip_aes_dir_t,
    nonce: [*c]const u8,
    aad: [*c]const u8,
    aad_len: u32,
    in: [*c]const u8,
    out: [*c]u8,
    in_len: u32,
    tag: [*c]u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_poly1305(one_time_key: [*c]const u8, msg: [*c]const u8, msg_len: u32, tag: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_hash(
    alg: ra8_rsip_hash_alg_t,
    msg: [*c]const u8,
    msg_len: u32,
    digest: [*c]u8,
    digest_len: u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_hmac(
    key: [*c]const ra8_rsip_key_handle_t,
    msg: [*c]const u8,
    msg_len: u32,
    mac: [*c]u8,
    mac_len: u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_rsa_sign(
    key: [*c]const ra8_rsip_key_handle_t,
    size: ra8_rsip_rsa_size_t,
    digest: [*c]const u8,
    digest_len: u32,
    signature: [*c]u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_rsa_verify(
    key: [*c]const ra8_rsip_key_handle_t,
    size: ra8_rsip_rsa_size_t,
    digest: [*c]const u8,
    digest_len: u32,
    signature: [*c]const u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_rsa_encrypt(
    key: [*c]const ra8_rsip_key_handle_t,
    size: ra8_rsip_rsa_size_t,
    pad: ra8_rsip_rsa_pad_t,
    plaintext: [*c]const u8,
    plaintext_len: u32,
    ciphertext: [*c]u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_rsa_decrypt(
    key: [*c]const ra8_rsip_key_handle_t,
    size: ra8_rsip_rsa_size_t,
    pad: ra8_rsip_rsa_pad_t,
    ciphertext: [*c]const u8,
    plaintext: [*c]u8,
    plaintext_cap: u32,
    recovered_len: [*c]u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_ecdsa_sign(
    key: [*c]const ra8_rsip_key_handle_t,
    curve: ra8_rsip_curve_t,
    digest: [*c]const u8,
    digest_len: u32,
    signature: [*c]u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_ecdsa_verify(
    key: [*c]const ra8_rsip_key_handle_t,
    curve: ra8_rsip_curve_t,
    digest: [*c]const u8,
    digest_len: u32,
    signature: [*c]const u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_eddsa_sign(
    key: [*c]const ra8_rsip_key_handle_t,
    msg: [*c]const u8,
    msg_len: u32,
    signature: [*c]u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_eddsa_verify(
    key: [*c]const ra8_rsip_key_handle_t,
    msg: [*c]const u8,
    msg_len: u32,
    signature: [*c]const u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_ecdh_compute(
    key: [*c]const ra8_rsip_key_handle_t,
    curve: ra8_rsip_curve_t,
    peer_x: [*c]const u8,
    peer_y: [*c]const u8,
    out: [*c]ra8_rsip_key_handle_t,
) callconv(.c) ra8_err_t;

pub extern fn ra8_rsip_oem_bl_version_get(out: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_oem_bl_version_increment() callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_oem_bl_version_lock() callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_kv_read(slot: u8, out: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_kv_write(slot: u8, in: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_kv_erase(slot: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_kv_count(out: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_key_wrap(
    kek: [*c]const ra8_rsip_key_handle_t,
    iv: [*c]const u8,
    src: [*c]const ra8_rsip_key_handle_t,
    blob: [*c]u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_key_unwrap(
    kek: [*c]const ra8_rsip_key_handle_t,
    iv: [*c]const u8,
    blob: [*c]const u8,
    dest: [*c]ra8_rsip_key_handle_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_kdf(
    op: ra8_rsip_kdf_op_t,
    ikm: [*c]const ra8_rsip_key_handle_t,
    label: [*c]const u8,
    label_len: u32,
    salt: [*c]const u8,
    salt_len: u32,
    out_len: u32,
    out: [*c]ra8_rsip_key_handle_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_life_get(out: [*c]ra8_rsip_life_state_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_life_advance(state: ra8_rsip_life_state_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_debug_level_get(out: [*c]ra8_rsip_debug_level_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_debug_level_set(level: ra8_rsip_debug_level_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_tamper_enable(sources: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_tamper_status(out: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_tamper_ack(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_dpa_arm(enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_rsip_dotf_route(which: u8, slot: u8, on: bool) callconv(.c) ra8_err_t;

comptime {
    if (@sizeOf(fw_ui_rect_t) != 16) @compileError("fw_ui_rect_t ABI size");
    if (@sizeOf(ra8_kbd_key_t) != 20) @compileError("ra8_kbd_key_t ABI size");
    if (@sizeOf(ra8_kbd_layout_t) != 820) @compileError("ra8_kbd_layout_t ABI size");
    if (@offsetOf(ra8_kbd_layout_t, "frame") != 804) @compileError("ra8_kbd_layout_t.frame ABI offset");
    if (@sizeOf(ra8_kbd_text_t) != 66) @compileError("ra8_kbd_text_t ABI size");
    if (@sizeOf(fw_psa_key_attr_t) != 8) @compileError("fw_psa_key_attr_t ABI size");
    if (@offsetOf(fw_psa_key_attr_t, "usage") != 4) @compileError("fw_psa_key_attr_t.usage ABI offset");
    if (@sizeOf(ra8_rot_trailer_t) != 116) @compileError("ra8_rot_trailer_t ABI size");
    if (@sizeOf(ra8_dfu_enc_key_record_t) != 64) @compileError("ra8_dfu_enc_key_record_t ABI size");
    if (@offsetOf(ra8_dfu_enc_key_record_t, "crc32") != 60) @compileError("ra8_dfu_enc_key_record_t.crc32 ABI offset");
    if (@sizeOf(ra8_dfu_enc_key_slot_t) != 56) @compileError("ra8_dfu_enc_key_slot_t ABI size");
    if (@offsetOf(ra8_dfu_enc_key_slot_t, "pub_fingerprint") != 44) @compileError("ra8_dfu_enc_key_slot_t.pub_fingerprint ABI offset");
    if (@sizeOf(ra8_dfu_enc_envelope_t) != 148) @compileError("ra8_dfu_enc_envelope_t ABI size");
    if (@offsetOf(ra8_dfu_enc_envelope_t, "mac_tag") != 116) @compileError("ra8_dfu_enc_envelope_t.mac_tag ABI offset");
    if (@sizeOf(ra8_rsip_key_handle_t) != 1048) @compileError("ra8_rsip_key_handle_t ABI size");
    if (@sizeOf(ra8_rsip_sha256_ctx_t) != 112) @compileError("ra8_rsip_sha256_ctx_t ABI size");
    if (@offsetOf(ra8_rsip_sha256_ctx_t, "total_bytes") != 96) @compileError("ra8_rsip_sha256_ctx_t.total_bytes ABI offset");
    if (@sizeOf(ra8_rsip_hmac_sha256_ctx_t) != 184) @compileError("ra8_rsip_hmac_sha256_ctx_t ABI size");
}
