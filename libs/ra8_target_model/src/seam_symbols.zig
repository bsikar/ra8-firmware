//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical ELF, linker-script, bootloader, diagnostic, and RTOS / TXM
//! inspection symbol names, matching `libs/ra8_core/inc/ra8_seam_symbols.h`.

/// Primary core reset entry handler symbol in ELF vector table.
pub const reset_handler = "Reset_Handler";

/// Linker-defined top of Secure main stack.
pub const stack_top = "g_ra8_ls_stack_top";
/// Linker-defined reserved main stack size in bytes.
pub const stack_size = "g_ra8_ls_stack_size";
/// Linker-defined start of Non-Secure `.ns_bss` section.
pub const ns_bss_start = "g_ra8_ls_ns_bss_start";
/// Linker-defined end of Non-Secure `.ns_bss` section.
pub const ns_bss_end = "g_ra8_ls_ns_bss_end";
/// Linker-defined initial Non-Secure main stack pointer (`MSP_NS`).
pub const ns_stack_top = "g_ra8_ls_ns_stack_top";
/// Linker-defined Non-Secure vector-table base (`VTOR_NS`).
pub const ns_run_start = "g_ra8_ls_ns_run_start";
/// Linker-defined start of Secure Gateway veneer section (`.gnu.sgstubs`).
pub const sgstubs_start = "g_ra8_ls_sgstubs_start";
/// Linker-defined end of Secure Gateway veneer section (`.gnu.sgstubs`).
pub const sgstubs_end = "g_ra8_ls_sgstubs_end";

/// Warm-reset `.noinit` trigger word polled by DFU bootloader.
pub const dfu_trigger = "g_dfu_trigger";
/// Versioned fixed-capacity UI widget inspection channel symbol.
pub const widget_debug_tree = "ra8_widget_debug_tree";

/// ThreadX active thread control-block pointer symbol.
pub const tx_thread_current_ptr = "_tx_thread_current_ptr";
/// ThreadX circular list head of created thread control blocks.
pub const tx_thread_created_ptr = "_tx_thread_created_ptr";
/// ThreadX count of created threads in the circular list.
pub const tx_thread_created_count = "_tx_thread_created_count";
/// ThreadX Modules linked-list head of loaded modules.
pub const txm_loaded_list_ptr = "_txm_module_manager_loaded_list_ptr";
/// ThreadX Modules last memory-protection fault diagnostic record.
pub const txm_memory_fault_info = "_txm_module_manager_memory_fault_info";
