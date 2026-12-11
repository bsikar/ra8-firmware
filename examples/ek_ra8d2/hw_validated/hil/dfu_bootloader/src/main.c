/**
 * @file examples/ek_ra8d2/hw_validated/hil/dfu_bootloader/src/main.c
 * @brief Real USB-DFU MRAM bootloader: boot the active app slot, or accept a DFU update.
 *
 * @par Tag
 * [Ring 6 / APP] {World: S}
 *
 * @details
 * The immutable first 128 KiB of code-MRAM. At every reset it:
 *
 *  1. Reads the no-init SRAM DFU trigger word (one-shot, cleared after read).
 *  2. Validates both application slots (magic + length + software CRC32 over the
 *     image body) and reads their monotonic sequence numbers.
 *  3. Runs the pure ::ra8_dfu_boot_decide policy: trigger set OR neither slot
 *     valid -> stay in DFU; otherwise jump to the valid slot with the higher
 *     sequence number (Slot A on a tie).
 *
 * On a JUMP it copies the slot's image body to a fixed SRAM run base
 * (::k_ra8_dfu_run_base), points VTOR there, loads the image's initial MSP, and
 * branches to its reset vector -- a same-world (Secure) hand-off. Copy-to-run
 * means an app is linked ONCE at the run base and the same image boots from
 * either slot (no per-slot build). On DFU it brings up the
 * USBX DFU device (libs/ra8_dfu) on USB-FS (J11), programs the INACTIVE slot as
 * the host DFU_DNLOADs it, and soft-resets once the image header is committed so
 * the next boot decision selects the freshly written slot.
 *
 * Brick-safety: the bootloader region is never erased, a freshly written bad
 * slot fails its CRC (so the older valid slot still boots), and SWD re-flash of
 * the bootloader is always available. The DFU path writes only the inactive
 * slot -- no BTFLG, no option-setting, nothing irreversible.
 *
 * @note The console is hand-rolled (raw SCI8, not the BSP
 *       ``ra8_board_uart_console`` API) on purpose: this immutable bootloader
 *       keeps its dependency surface minimal and self-contained for
 *       brick-safety, so it does not pull in the board-support library.
 *
 * @note An app is copied to SRAM and run there, so it is linked at the single
 *       ::k_ra8_dfu_run_base (linker ORIGIN), not at a slot base; the identical
 *       image boots from either slot. See this app's README for the run base
 *       and the staging procedure.
 *
 * ## Pinout (USB-FS device + console only)
 *
 * FS device: P4_07 VBUS sense, P5_00 VBUSEN GPIO LOW (device role; the USB host
 * supplies VBUS), P8_14 D+, P8_15 D- (PSEL usb_fs). Console: PD_02/PD_03 SCI8
 * (PSEL sci_async, 115200 to the J-Link OB CDC).
 *
 * @author Brighton Sikarskie
 * @date 2026-06-16
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include <stdint.h>

#include "ra8_board_ek_ra8d2.h"
#include "ra8_boot_entry.h"
#include "ra8_cgc.h"
#include "ra8_dfu.h"
#include "ra8_dfu_device.h"
#include "ra8_err.h"
#include "ra8_flash.h"
#include "ra8_gpio_constants.h"
#include "ra8_isr.h"
#include "ra8_port_constants.h"
#include "ra8_port_utils.h"
#include "ra8_sci.h"
#include "ra8_time.h"
#include "ra8_usb.h"
#include "ra8_usb_compose.h"
#include "ra8_usb_desc.h"
#include "ra8_wdt.h"
#ifdef RA8_ENABLE_ROOT_OF_TRUST
#include "dfu_decrypt_crypto.h"
#include "mbedtls/memory_buffer_alloc.h"
#include "ra8_dfu_antirollback.h"
#include "ra8_dfu_decrypt.h"
#include "ra8_dfu_enc_key.h"
#include "ra8_psa_crypto.h"
#include "ra8_rot.h"
#include "ra8_rsip.h"
#endif

#ifndef RA8_OFF_TARGET
#include "tx_api.h"
#include "ux_api.h"
#include "ux_dcd_ra8_usb.h"
#include "ux_device_class_dfu.h"
#include "ux_device_stack.h"

extern void _tx_timer_interrupt(void); /**< @brief ThreadX 1 ms tick worker. */

/**
 * @var s_tx_kernel_up
 * @brief Gates ThreadX tick delivery until ::tx_application_define has run.
 * @since 0.1.0
 */
static volatile bool s_tx_kernel_up = false;

void SysTick_Handler(void);
void SysTick_Handler(void)
{
  ra8_time_on_tick();
  if (s_tx_kernel_up) {
    _tx_timer_interrupt();
    ux_dcd_ra8_usb_irq_reenable();
  }
}
#endif

/* -------------------------------------------------------------------------- */
/* Pinout (FSP-aligned, EK-RA8D2 v1 User's Manual) */
/* -------------------------------------------------------------------------- */

/** @brief J-Link OB CDC TX pin (PD_02 -- SCI8 TX). */
static const ra8_port_pin_t k_blc_pin_sci_tx = (ra8_port_pin_t)k_ra8_board_uart_console_pin_txd;

/** @brief J-Link OB CDC RX pin (PD_03 -- SCI8 RX). */
static const ra8_port_pin_t k_blc_pin_sci_rx = (ra8_port_pin_t)k_ra8_board_uart_console_pin_rxd;

/* -------------------------------------------------------------------------- */
/* Tunables */
/* -------------------------------------------------------------------------- */

/**
 * @enum blc_config_t
 * @brief Compile-time settings: thread, pool, console, cadence.
 */
typedef enum : uint32_t {
  k_blc_thread_stack    = 4096U,   /**< Device worker stack (bytes).     */
  k_blc_usbx_pool_bytes = 32768U,  /**< USBX memory pool (bytes).        */
  k_blc_idle_ticks      = 50U,     /**< Worker back-off (1 ms ticks).    */
  k_blc_baud            = 115200U, /**< J-Link OB CDC log baud.          */
  k_blc_sci_channel     = 8U,      /**< SCI8 -> J-Link OB CDC bridge.    */
  k_blc_print_cap       = 160U,    /**< Bound for console-string scans.  */
  k_blc_dev_priority    = 8U,      /**< Device bring-up worker priority. */
  k_blc_mrcfreq_mhz     = 250U,    /**< Code MRAM clock rate (MHz).      */
  k_blc_mrefreq_mhz     = 125U,    /**< Extra MRAM clock rate (MHz).     */
} blc_config_t;

/**
 * @enum blc_hex_t
 * @brief Hex text-formatter sizing constants.
 */
typedef enum : uint8_t {
  k_blc_hex_chars_u32   = 8U,  /**< 32-bit value -> "ABCDEF01".    */
  k_blc_nibble_bits     = 4U,  /**< Bits per hex nibble.           */
  k_blc_hex_digit_split = 10U, /**< Threshold between '0-9'/'A-F'. */
} blc_hex_t;

/** @brief 4-bit nibble mask for the hex formatter. */
typedef enum : uint32_t {
  k_blc_nibble_mask = 0xFU, /**< 4-bit nibble mask. */
} blc_mask_t;

/**
 * @enum blc_scb_t
 * @brief Cortex-M85 System Control Block address used by the DFU-commit reset.
 *
 * @details Accessed by absolute address (the project does not vendor a CMSIS
 * SCB struct). AIRCR is the Secure alias since the bootloader runs Secure. The
 * copy-to-run hand-off's VTOR write lives in ::ra8_dfu_launch.
 */
typedef enum : uintptr_t {
  k_blc_scb_aircr_addr = 0xE000ED0CU, /**< SCB->AIRCR (reset control). */
} blc_scb_t;

/** @brief AIRCR write to request a system reset (VECTKEY 0x05FA | SYSRESETREQ). */
typedef enum : uint32_t {
  k_blc_aircr_sysreset = 0x05FA0004U, /**< 0x05FA<<16 | (1<<2). */
} blc_reset_t;

/**
 * @var g_dfu_trigger
 * @brief No-init SRAM word an application writes (== ::k_ra8_dfu_trigger_magic)
 *        before resetting to request the bootloader's DFU mode.
 * @details Lives in `.noinit` (survives a warm reset, never bss-cleared). The
 * bootloader reads it once and clears it, so the request is one-shot.
 * @warning Garbage on a cold boot; an exact magic match is required, so a stray
 *          value almost never (1 in 2^32) trips a false DFU entry.
 * @since 0.1.0
 */
[[gnu::section(".noinit")]] static volatile uint32_t g_dfu_trigger;

#ifndef RA8_OFF_TARGET

/* -------------------------------------------------------------------------- */
/* ThreadX worker + USBX pool storage */
/* -------------------------------------------------------------------------- */

/** @brief ThreadX TCB for the USBX device-side worker thread. */
static TX_THREAD s_device_thread;
/** @brief Stack backing storage for ::s_device_thread. */
static UCHAR s_device_stack[k_blc_thread_stack];
/** @brief USBX memory pool (USBX uses ``tx_byte_pool`` internally). */
static UCHAR s_usbx_pool[k_blc_usbx_pool_bytes];

/**
 * @var s_device_framework
 * @brief USBX device + DFU descriptors, synthesised at bring-up.
 *
 * @details Built by ::ra8_usb_device_compose from ::k_demo_usb_dev and
 *          ::k_demo_usb_dfu rather than typed out by hand: a single DFU-mode
 *          interface with no data endpoints, since DFU 1.1 sec 4.1.2 runs
 *          every transfer on the default control pipe, plus the DFU functional
 *          descriptor. ::s_device_framework_len carries the length actually
 *          written, which is what the stack wants; sizeof() would hand it the
 *          whole buffer.
 * @since 0.1.0
 */
static UCHAR s_device_framework[k_ra8_usb_desc_framework_bytes_max];

/** @brief Bytes of ::s_device_framework the builder actually wrote. */
static ULONG s_device_framework_len;

/** @brief Identity and DFU geometry this app publishes. */
typedef enum : uint16_t {
  k_demo_usb_vid        = 0x1209U, /**< idVendor, pid.codes.            */
  k_demo_usb_pid        = 0x0019U, /**< idProduct.                      */
  k_demo_usb_bcd_device = 0x0100U, /**< bcdDevice, 1.00.                */
  k_demo_usb_power_ma   = 100U,    /**< Bus draw in mA.                 */
  k_demo_usb_detach_ms  = 255U,    /**< wDetachTimeOut in ms.           */
  k_demo_usb_xfer_bytes = 64U,     /**< wTransferSize, bytes a block.   */
  k_demo_usb_bcd_dfu    = 0x0110U, /**< bcdDFUVersion, DFU 1.1.         */
  k_demo_usb_functions  = 1U,      /**< Functions the device publishes. */
} demo_usb_desc_t;

/**
 * @var k_demo_usb_dev
 * @brief The identity this app publishes.
 * @since 0.1.0
 */
static const ra8_usb_desc_device_t k_demo_usb_dev = {
  .vid           = (uint16_t)k_demo_usb_vid,
  .pid           = (uint16_t)k_demo_usb_pid,
  .bcd_device    = (uint16_t)k_demo_usb_bcd_device,
  .manufacturer  = "Brighton Sikarskie",
  .product       = "RA8D2 DFU",
  .serial        = "00000019",
  .langid        = 0U,
  .max_power_ma  = (uint16_t)k_demo_usb_power_ma,
  .self_powered  = false,
  .remote_wakeup = false,
};

/**
 * @var k_demo_usb_dfu
 * @brief The DFU function this app publishes: download, upload, tolerant.
 * @note @c dfu_mode selects bInterfaceProtocol 0x02, so a host enumerates
 *       straight into dfuIDLE instead of needing a DFU_DETACH first.
 * @since 0.1.0
 */
static const ra8_usb_desc_dfu_t k_demo_usb_dfu = {
  .can_download           = true,
  .can_upload             = true,
  .manifestation_tolerant = true,
  .will_detach            = false,
  .dfu_mode               = true,
  .detach_timeout_ms      = (uint16_t)k_demo_usb_detach_ms,
  .transfer_bytes         = (uint16_t)k_demo_usb_xfer_bytes,
  .bcd_dfu                = (uint16_t)k_demo_usb_bcd_dfu,
};

/**
 * @var s_string_framework
 * @brief Synthesised string framework: manufacturer, product, serial.
 * @note Written once by ::blc_usb_build_frameworks, then read-only.
 * @since 0.1.0
 */
static UCHAR s_string_framework[k_ra8_usb_desc_strings_bytes_max];

/** @brief Bytes written to ::s_string_framework. */
static uint32_t s_string_framework_len = 0U;

/**
 * @var s_language_id_framework
 * @brief Synthesised language-id framework -- US English.
 * @note Written once by ::blc_usb_build_frameworks, then read-only.
 * @since 0.1.0
 */
static UCHAR s_language_id_framework[k_ra8_usb_desc_langid_bytes];

/** @brief Bytes written to ::s_language_id_framework. */
static uint32_t s_language_id_framework_len = 0U;

#endif /* !RA8_OFF_TARGET */

/* -------------------------------------------------------------------------- */
/* J-Link probes */
/* -------------------------------------------------------------------------- */

/** @brief J-Link debug-probe "not yet written" sentinel. */
typedef enum : uint32_t {
  k_blc_dbg_unset = 0xFFFFFFFFU, /**< Probe word value before main writes it. */
} blc_dbg_t;

/** @brief Boot decision outcome (::ra8_dfu_action_t), J-Link-readable. */
static volatile uint32_t s_dbg_action = k_blc_dbg_unset;
/** @brief Slot the DFU path targets (::ra8_dfu_slot_t), J-Link-readable. */
static volatile uint32_t s_dbg_target = k_blc_dbg_unset;
/** @brief Active DFU target slot cached for post-commit trial state init. */
static ra8_dfu_slot_t s_dfu_target = k_ra8_dfu_slot_a;
/** @brief Device worker progress: 4 = DFU class attached. */
static volatile uint32_t s_dbg_dev_step;
/** @brief Device bring-up error (0 = none). */
static volatile uint32_t s_dbg_dev_err;
#ifdef RA8_ENABLE_ROOT_OF_TRUST
/** @brief Boot-time device decryption key probe status (::ra8_err_t), J-Link-readable. */
static volatile uint32_t s_dbg_enc_key_status = k_blc_dbg_unset;
#endif

/**
 * @var g_blc_dfu_tick
 * @brief HIL liveness counter -- advanced once per DFU device service step.
 *
 * @details
 * Flashed standalone (the HIL scenario), neither application slot is valid, so
 * ::blc_decide deterministically returns ::k_ra8_dfu_action_dfu and control ends
 * up in ::blc_device_worker's service loop. This counter is incremented on every
 * pass of that loop, so a J-Link double-halt mem32 read (scripts/
 * hil_jlink_memprobe.sh, HIL_MODE=jlink_memprobe) sees it advance and proves the
 * bootloader booted, decided "no bootable slot", and brought the USBX DFU device
 * up -- not merely that the chip is alive with PC in MRAM. A copy-to-run jump to
 * a valid slot would leave this counter frozen (PC moves to the SRAM run window);
 * the dfu_copy_to_run app gates that path instead.
 *
 * Global (non-static) and `volatile` so the symbol stays linker-visible for nm
 * and the increment is not optimized away.
 *
 * @note Read externally by J-Link only; firmware never reads it back.
 * @since 0.1.0
 */
volatile uint32_t g_blc_dfu_tick = 0U;

/* -------------------------------------------------------------------------- */
/* Console helpers (SCI8 -> J-Link OB CDC) */
/* -------------------------------------------------------------------------- */

/**
 * @brief Format one nibble (0..15) into an uppercase hex character.
 * @param[in] nibble 4-bit value.
 * @return ASCII '0'..'9' or 'A'..'F'.
 * @retval '0' For a zero nibble.
 * @pre Caller has masked the value to 4 bits.
 * @pre None beyond the mask contract.
 * @post Returned byte is printable hex.
 * @post No state changes.
 * @note Pure function.
 * @since 0.1.0
 */
static uint8_t blc_nibble_to_hex(uint32_t nibble)
{
  if (nibble < k_blc_hex_digit_split) {
    return (uint8_t)((uint8_t)'0' + (uint8_t)nibble);
  }
  return (uint8_t)((uint8_t)'A' + (uint8_t)nibble - (uint8_t)k_blc_hex_digit_split);
}

/**
 * @brief Bounded ASCII string length (cap ::k_blc_print_cap).
 * @param[in] text NUL-terminated string.
 * @return Number of bytes before the NUL, capped.
 * @retval 0 For an empty string.
 * @pre @p text is non-NULL with readable storage.
 * @pre @p text fits the cap.
 * @post No state changes.
 * @post Return value never exceeds ::k_blc_print_cap.
 * @note Bounded scan.
 * @since 0.1.0
 */
static uint32_t blc_str_len(const char* text)
{
  uint32_t len = 0U;
  while (len < (uint32_t)k_blc_print_cap) {
    if (text[len] == '\0') {
      break;
    }
    len++;
  }
  return len;
}

/**
 * @brief Print a NUL-terminated ASCII string over SCI8 (polled).
 * @param[in] text String to print (CR/LF included by the caller).
 * @return ra8_err_t propagated from `ra8_sci_write_polling`.
 * @retval k_ra8_ok All bytes queued.
 * @pre SCI8 init already ran; @p text is non-NULL.
 * @pre @p text is NUL-terminated within ::k_blc_print_cap bytes.
 * @post The string bytes are in the SCI8 TX FIFO.
 * @post No other state changes.
 * @note Blocking polled TX.
 * @since 0.1.0
 */
[[nodiscard]] static ra8_err_t blc_print(const char* text)
{
  return ra8_sci_write_polling((uint8_t)k_blc_sci_channel, (const uint8_t*)text, blc_str_len(text));
}

/**
 * @brief Print a value as fixed-width (8-digit) uppercase hex.
 * @param[in] value Value to print.
 * @return ra8_err_t propagated from the SCI helper.
 * @retval k_ra8_ok All bytes queued.
 * @pre SCI8 init already ran.
 * @pre None beyond console readiness.
 * @post One 8-character hex token is in the SCI8 TX FIFO.
 * @post No other state changes.
 * @note Blocking polled TX.
 * @since 0.1.0
 */
[[nodiscard]] static ra8_err_t blc_print_hex(uint32_t value)
{
  uint8_t out[k_blc_hex_chars_u32] = {};
  for (uint8_t i = 0U; i < (uint8_t)k_blc_hex_chars_u32; i++) {
    const uint8_t shift = (uint8_t)(((uint8_t)k_blc_hex_chars_u32 - 1U - i) * k_blc_nibble_bits);
    out[i]              = blc_nibble_to_hex((value >> shift) & k_blc_nibble_mask);
  }
  return ra8_sci_write_polling((uint8_t)k_blc_sci_channel, out, (uint32_t)k_blc_hex_chars_u32);
}

/* -------------------------------------------------------------------------- */
/* Boot decision + slot hand-off */
/* -------------------------------------------------------------------------- */

/**
 * @brief Read the trigger, both slots, and trial boot-state to resolve the reset plan.
 *
 * @details Reads and clears the one-shot ::g_dfu_trigger, validates both slots
 * (CRC over the body) and their sequence numbers, reads the torn-write-safe
 * ::ra8_dfu_boot_state_t if present, then folds them through the pure
 * ::ra8_dfu_boot_decide_trial policy. When launching an unconfirmed trial slot,
 * also returns that slot's header sequence in @p out_boot_seq so `main` can persist
 * the decremented `tries_left` before handing off control.
 *
 * @param[out] out_plan     Resolved trial-aware boot plan (non-NULL).
 * @param[out] out_boot_seq Sequence number of the chosen boot slot (0 on DFU).
 *
 * @pre @p out_plan and @p out_boot_seq are non-NULL.
 * @pre Both slots are readable code-MRAM (always true post-reset).
 * @post ::g_dfu_trigger has been cleared to 0.
 *
 * @note Pure reads only -- no ra8_flash_open, no programming.
 * @since 0.1.0
 */
static void blc_decide(ra8_dfu_boot_plan_t* out_plan, uint32_t* out_boot_seq)
{
  if (out_plan == nullptr || out_boot_seq == nullptr) {
    if (out_plan != nullptr) {
      *out_plan = (ra8_dfu_boot_plan_t){
        .action     = k_ra8_dfu_action_dfu,
        .is_trial   = false,
        .next_tries = 0U,
        .dfu_target = k_ra8_dfu_slot_a,
      };
    }
    return;
  }
  const bool trig = (g_dfu_trigger == (uint32_t)k_ra8_dfu_trigger_magic);
  g_dfu_trigger   = 0U; /* one-shot: consume the request */

  const bool a_valid = ra8_dfu_slot_valid(k_ra8_dfu_slot_a);
  const bool b_valid = ra8_dfu_slot_valid(k_ra8_dfu_slot_b);
  uint32_t   a_seq   = 0U;
  uint32_t   b_seq   = 0U;
  /* A failed read leaves seq at 0 (treated as oldest) -- a safe default that
   * never wins the higher-seq tiebreak, so the discarded return is intentional. */
  (void)ra8_dfu_slot_seq(k_ra8_dfu_slot_a, &a_seq);
  (void)ra8_dfu_slot_seq(k_ra8_dfu_slot_b, &b_seq);

  ra8_dfu_boot_state_t        boot_state     = {};
  const bool                  has_boot_state = (ra8_dfu_boot_state_read(&boot_state) == k_ra8_ok);
  const ra8_dfu_boot_state_t* st_ptr         = has_boot_state ? &boot_state : nullptr;

  if (ra8_dfu_boot_decide_trial(trig, a_valid, a_seq, b_valid, b_seq, st_ptr, out_plan) !=
      k_ra8_ok) {
    *out_plan = (ra8_dfu_boot_plan_t){
      .action     = k_ra8_dfu_action_dfu,
      .is_trial   = false,
      .next_tries = 0U,
      .dfu_target = k_ra8_dfu_slot_a,
    };
    *out_boot_seq = 0U;
    return;
  }

  if (out_plan->action == k_ra8_dfu_action_jump_a) {
    *out_boot_seq = a_seq;
  } else if (out_plan->action == k_ra8_dfu_action_jump_b) {
    *out_boot_seq = b_seq;
  } else {
    *out_boot_seq = 0U;
  }
}

/**
 * @brief Copy a validated slot's image to the SRAM run base and launch it.
 *
 * @details
 * Reads the slot header for its `img_len` / `entry`, then delegates to the
 * shared ::ra8_dfu_launch_trial (when @p is_trial is true) or ::ra8_dfu_launch
 * (when confirmed / non-trial), which cross-checks the run target, verifies the
 * slot signature and anti-rollback floor (committing the floor only when
 * @p is_trial is false), copies the image body to ::k_ra8_dfu_run_base, and
 * branches to it.
 *
 * @param[in] slot     Slot to boot (A or B); already passed ::ra8_dfu_slot_valid.
 * @param[in] is_trial True for an unconfirmed trial boot; false for confirmed.
 *
 * @return void -- returns to the caller ONLY when the run target is invalid
 *         (so `main` drops to DFU); on a valid image it does not return.
 *
 * @pre @p slot is A or B and passed CRC validation in ::blc_decide.
 * @pre The image was linked at ::k_ra8_dfu_run_base (its header `entry` records it).
 * @post On a valid image, control is in the application at the run base.
 * @post On an invalid run target, no copy/jump happens and control returns.
 *
 * @note Not thread-safe; the final hand-off of a single-threaded boot.
 * @since 0.1.0
 */
static void blc_boot_slot(ra8_dfu_slot_t slot, bool is_trial)
{
  ra8_dfu_img_hdr_t hdr = {};
  if (ra8_dfu_read_header(slot, &hdr) != k_ra8_ok) {
    return; /* unreadable header -> let main fall through to DFU */
  }
  const uintptr_t base = ra8_dfu_slot_base(slot);
  if (is_trial) {
    ra8_dfu_launch_trial(base, hdr.img_len, hdr.entry);
  } else {
    ra8_dfu_launch(base, hdr.img_len, hdr.entry);
  }
  /* Returns only if run-target or RoT verification rejected the image -> main -> DFU. */
}

#ifdef RA8_ENABLE_ROOT_OF_TRUST
/**
 * @brief Persist the anti-rollback floor for an already-confirmed slot before DFU.
 *
 * @details If an unconfirmed trial slot called ::ra8_dfu_confirm() and the
 * device reset directly into DFU mode before a confirmed normal launch occurred,
 * commit that confirmed slot's authenticated image version now so a subsequent
 * DFU transfer cannot downgrade past the confirmed release.
 *
 * @return void.
 * @pre PSA crypto and boot state are readable.
 * @post Anti-rollback counter is at least the confirmed slot's version if authentic.
 * @note No-op when no confirmed valid authentic slot is recorded. @since 0.1.0
 */
static void blc_commit_confirmed_slot_floor(void)
{
  ra8_dfu_boot_state_t boot_state = {};
  if (ra8_dfu_boot_state_read(&boot_state) != k_ra8_ok || boot_state.confirmed == 0U) {
    return;
  }
  const ra8_dfu_slot_t slot = (ra8_dfu_slot_t)boot_state.trial_slot;
  if ((slot != k_ra8_dfu_slot_a && slot != k_ra8_dfu_slot_b) || !ra8_dfu_slot_valid(slot)) {
    return;
  }
  ra8_dfu_img_hdr_t hdr = {};
  if (ra8_dfu_read_header(slot, &hdr) != k_ra8_ok ||
      !ra8_dfu_run_target_valid(hdr.entry, hdr.img_len)) {
    return;
  }
  const uintptr_t base    = ra8_dfu_slot_base(slot);
  const uint32_t  enc_max = (uint32_t)k_ra8_dfu_img_max - (uint32_t)k_ra8_dfu_enc_envelope_bytes -
                            (uint32_t)sizeof(ra8_rot_trailer_t);
  if ((ra8_dfu_enc_classify_image((const void*)base, hdr.img_len) ==
       k_ra8_dfu_img_kind_encrypted) &&
      (hdr.img_len > enc_max)) {
    return;
  }
  uint8_t* const  run_buf = (uint8_t*)(uintptr_t)k_ra8_dfu_run_base;
  uint32_t        img_ver = 0U;
  const ra8_err_t dec_err = ra8_dfu_decrypt_copy_and_verify((const void*)base,
                                                            hdr.img_len,
                                                            run_buf,
                                                            hdr.img_len,
                                                            nullptr,
                                                            &img_ver);
  /* Always scrub transient plaintext out of SRAM before entering DFU. */
  ra8_dfu_decrypt_zeroize(run_buf, hdr.img_len);
  if (dec_err == k_ra8_ok) {
    (void)ra8_rot_antirollback_verify(ra8_rot_antirollback_default_store(), img_ver);
  }
}
#endif

#ifndef RA8_OFF_TARGET

/**
 * @brief Request a system reset via AIRCR.SYSRESETREQ. Never returns.
 * @return Does not return.
 * @pre Called after a committed DFU image, to re-run the boot decision.
 * @pre Caller accepts that volatile state is lost.
 * @post The core resets and re-enters Reset_Handler.
 * @note Spins in WFI until the reset lands.
 * @since 0.1.0
 */
[[noreturn]] static void blc_system_reset(void)
{
  __asm__ volatile("dsb 0xF" ::: "memory");
  /* HUM Ch 6.1 Table 6.1 p 244 "Software reset (AIRCR.SYSRESETREQ)"; the
   * Cortex-M85 AIRCR itself is defined in ARMv8-M ARM B3.2.6 at 0xE000ED0C. */
  *(volatile uint32_t*)(uintptr_t)k_blc_scb_aircr_addr = (uint32_t)k_blc_aircr_sysreset;
  __asm__ volatile("dsb 0xF" ::: "memory");
  /* NASA Rule 2 exemption: spin until the reset lands (a few cycles); the
   * function is [[noreturn]] and never iterates unboundedly in practice. */
  while (1) {
    __asm__ volatile("wfi");
  }
}

/**
 * @brief Synthesises the device, string and language-id frameworks.
 *
 * @details One ::ra8_usb_device_compose call replaces the three encoder
 * calls this app used to write out by hand: every byte the host enumerates
 * comes from ::k_demo_usb_dev and the single class entry below, through
 * libs/ra8_usb_pal.
 *
 * @return ra8_err_t ::k_ra8_ok on success, propagated builder error otherwise.
 * @retval k_ra8_ok All three frameworks were written.
 *
 * @pre Call once before USBX bring-up.
 * @post On success the framework buffers are read-only.
 *
 * @note Single-call; not idempotent.
 * @since 0.1.0
 */
static ra8_err_t blc_usb_build_frameworks(void)
{
  const ra8_usb_class_t function = {
    .kind = k_ra8_usb_class_dfu,
    .dfu  = k_demo_usb_dfu,
  };
  const ra8_usb_device_cfg_t cfg = {
    .desc        = &k_demo_usb_dev,
    .classes     = &function,
    .class_count = (uint8_t)k_demo_usb_functions,
  };
  ra8_usb_device_frameworks_t fw = {
    .device      = s_device_framework,
    .device_cap  = (uint32_t)sizeof(s_device_framework),
    .strings     = s_string_framework,
    .strings_cap = (uint32_t)sizeof(s_string_framework),
    .langid      = s_language_id_framework,
    .langid_cap  = (uint32_t)sizeof(s_language_id_framework),
  };

  const ra8_err_t composed = ra8_usb_device_compose(&cfg, &fw);
  if (composed != k_ra8_ok) {
    return composed;
  }

  s_device_framework_len      = (ULONG)fw.device_len;
  s_string_framework_len      = fw.strings_len;
  s_language_id_framework_len = fw.langid_len;
  return k_ra8_ok;
}

/**
 * @brief DFU device worker: bring the DFU class up, drain commits, reset on done.
 * @param[in] arg ThreadX entry argument (unused).
 * @return Never returns.
 * @pre ::ra8_dfu_device_set_target selected the inactive slot (main did it).
 * @pre USB-FS pins + clock are up (main did both).
 * @post The FS device is attached in DFU mode; commits trigger a system reset.
 * @post On any bring-up failure the thread parks (::s_dbg_dev_err set).
 * @note The DFU class runs its own thread; this worker only services it.
 * @par Unified pipeline mapping (see docs/design/unified_update_pipeline.md):
 * ``STAGE`` + header-last ``COMMIT`` for ``transport=dfu, apply_mode=ab_slots``
 * (``ra8_dfu_program_image`` + ``ra8_dfu_program_commit`` + unconfirmed
 * ``boot_state``), leaving reset-time ``VERIFY`` / trial ``ROLLBACK`` to
 * ``blc_decide`` and ``blc_boot_slot``.
 * @since 0.1.0
 */
static VOID blc_device_worker(ULONG arg)
{
  (void)arg;

  if (blc_usb_build_frameworks() != k_ra8_ok) {
    s_dbg_dev_err = (uint32_t)k_ra8_err_invalid_arg;
    return;
  }

  const ra8_err_t e = ra8_dfu_device_start(k_ra8_usb_speed_fs,
                                           s_usbx_pool,
                                           (uint32_t)sizeof(s_usbx_pool),
                                           s_device_framework,
                                           s_device_framework_len,
                                           s_string_framework,
                                           s_string_framework_len,
                                           s_language_id_framework,
                                           s_language_id_framework_len);
  if (e != k_ra8_ok) {
    s_dbg_dev_err = (uint32_t)e;
    (void)blc_print("dfu-bootloader: FAIL device bring-up\r\n");
    return;
  }
  s_dbg_dev_step = 4U;
  (void)blc_print("dfu-bootloader: DFU device up on USB-FS, awaiting DFU_DNLOAD...\r\n");

  /* NASA Rule 2 exemption: deliberate RTOS service loop. It exits only via
   * blc_system_reset() once an image commits (that call does not return). */
  bool reported_manifest = false;
  while (1) {
    (void)ra8_dfu_device_worker_step();
    g_blc_dfu_tick += 1U; /* HIL liveness: proves the DFU service loop iterates */
    if (!reported_manifest && ra8_dfu_device_manifested()) {
      reported_manifest = true;
      (void)blc_print("dfu-bootloader: manifest received, blocks=0x");
      (void)blc_print_hex(ra8_dfu_device_block_writes());
      (void)blc_print(" len=0x");
      (void)blc_print_hex(ra8_dfu_device_image_len());
      (void)blc_print("\r\n");
    }
    if (ra8_dfu_device_committed() && (ra8_dfu_device_last_error() == k_ra8_ok)) {
      uint32_t new_seq = 0U;
      (void)ra8_dfu_slot_seq(s_dfu_target, &new_seq);
      const ra8_err_t st_err = ra8_dfu_boot_state_write(s_dfu_target,
                                                        (uint8_t)k_ra8_dfu_boot_state_default_tries,
                                                        false,
                                                        new_seq);
      if (st_err != k_ra8_ok) {
        (void)blc_print("dfu-bootloader: WARN trial state write failed\r\n");
      }
      (void)blc_print("dfu-bootloader: image committed -- resetting into new slot\r\n");
      blc_system_reset();
    }
    tx_thread_sleep((ULONG)k_blc_idle_ticks);
  }
}

/**
 * @brief ThreadX application-define hook. Spawns the single DFU device worker.
 * @param[in] first_unused_memory Sentinel (unused; static stacks).
 * @return void.
 * @pre Called from ``tx_kernel_enter`` after scheduler init.
 * @pre The DFU target slot was selected before ``tx_kernel_enter``.
 * @post One auto-start worker is queued; ``s_tx_kernel_up`` is true.
 * @note Called once at boot; not thread-safe.
 * @since 0.1.0
 */
VOID tx_application_define(VOID* first_unused_memory)
{
  static CHAR s_device_thread_name[] = "dfu_device";

  (void)first_unused_memory;
  s_tx_kernel_up = true;
  (void)tx_thread_create(&s_device_thread,
                         s_device_thread_name,
                         blc_device_worker,
                         0UL,
                         s_device_stack,
                         (ULONG)k_blc_thread_stack,
                         (UINT)k_blc_dev_priority,
                         (UINT)k_blc_dev_priority,
                         TX_NO_TIME_SLICE,
                         TX_AUTO_START);
}
#endif /* !RA8_OFF_TARGET */

/* -------------------------------------------------------------------------- */
/* Startup */
/* -------------------------------------------------------------------------- */

/**
 * @brief Halt forever in WFI -- panic stop on init failure.
 * @return void.
 * @pre Called only after a fatal boot error.
 * @pre Interrupts may be in any state.
 * @post CPU is parked.
 * @post No further code runs.
 * @note Not reachable post-boot.
 * @since 0.1.0
 */
[[noreturn]] static void blc_panic_halt(void)
{
  /* NASA Rule 2 exemption: terminal panic spin -- intentionally never exits. */
  while (1) {
    __asm__ volatile("wfi");
  }
}

/**
 * @brief Arm WDT0 in reset-on-expiry mode before launching a trial slot.
 *
 * @details
 * Configures WDT0 (HUM Ch 27) with a 16384-cycle window over CLKDIV /8192,
 * hardware reset on expiry (`WDTRCR.RSTIRQS = 1`, HUM Ch 27.2.4 p 1262), and
 * Sleep-keep-count (`WDTCSTPR.SLCSTP = 0`, HUM Ch 27.2.5 p 1262) so a hung or
 * WFI-stalled trial payload always triggers a hardware reset back into the
 * bootloader instead of hanging forever.
 *
 * At PCLKB = 62.5 MHz (HUM Ch 27.2.2 Table 27.2 p 1259):
 *   Period = 16,384 * 8,192 / 62,500,000 = ~2.15 seconds.
 * This timeout leaves ample margin for the bootloader's SHA-256 + ECDSA-P256 RoT
 * image verification and SRAM copy (~506 ms measured on EK-RA8D2 silicon) while
 * still leaving ~1.64 s for the trial payload to initialize, execute self-tests,
 * and call ::ra8_dfu_confirm(). Confirmed boots leave WDT0 disarmed.
 *
 * @return void -- halts in ::blc_panic_halt if WDT bring-up fails.
 * @pre Called once on a trial boot right before ::blc_boot_slot.
 * @post WDT0 is armed and counting down toward an internal reset unless kicked.
 * @note Firmware-only (`!RA8_OFF_TARGET`). @since 0.1.0
 */
static void blc_arm_trial_watchdog_or_halt(void)
{
#ifndef RA8_OFF_TARGET
  const ra8_wdt_cfg_t cfg = {
    .timeout       = k_ra8_wdt_timeout_16384,
    .clock_div     = k_ra8_wdt_clkdiv_8192,
    .window_start  = k_ra8_wdt_window_start_100,
    .window_end    = k_ra8_wdt_window_end_0,
    .on_expiry     = k_ra8_wdt_on_expiry_reset,
    .stop_in_sleep = k_ra8_wdt_sleep_keep_count,
  };
  if (ra8_wdt_init(&cfg) != k_ra8_ok) {
    blc_panic_halt();
  }
#endif
}

/**
 * @brief Open the USB-FS port in the device role via the board facade.
 * @return void.
 * @pre IOPORT is reachable.
 * @pre Called once from ::blc_setup_or_halt.
 * @post FS carries the device role (VBUSEN LOW; the host supplies VBUS).
 * @post Panic-halts on any routing failure.
 * @note Panic-halts on any routing failure.
 * @since 0.1.0
 */
static void blc_route_usb_or_halt(void)
{
  /* One board call replaces the four-step FS choreography: it routes VBUS,
   * D+ and D- to the USBFS function and keeps VBUSEN a GPIO strapped LOW for
   * the device role. The pin identities are board facts, so they live in
   * libs/ra8_board_ek_ra8d2 rather than being re-declared here. */
  if (ra8_board_usb_port_init(k_ra8_board_usb_port_fs, k_ra8_board_usb_role_device) != k_ra8_ok) {
    blc_panic_halt();
  }
}

#ifdef RA8_ENABLE_ROOT_OF_TRUST
/**
 * @enum blc_rot_const_t
 * @brief Root-of-trust setup constant.
 */
typedef enum : uint32_t {
  k_blc_psa_heap_bytes = 0x10000U, /**< 64 KiB tf-psa-crypto buffer-alloc arena. */
} blc_rot_const_t;

/**
 * @var s_blc_psa_heap
 * @brief Static arena backing MBEDTLS_MEMORY_BUFFER_ALLOC for the RoT verify.
 * @details tf-psa-crypto's ECDSA-P256 verify draws its working buffers from this
 *          fixed arena instead of a real heap (NASA Rule 3: no dynamic memory
 *          after init). Sized to match secure_boot_hil's proven verify path.
 * @warning Not thread-safe; consumed only on the single-threaded boot path.
 * @since 0.1.0
 */
static uint8_t s_blc_psa_heap[k_blc_psa_heap_bytes];
#endif

/**
 * @brief Bring CGC + USB-FS clock + SysTick + SCI8 + LEDs + pins up.
 * @return void.
 * @pre Reset_Handler finished C runtime init.
 * @pre SystemInit has run.
 * @post Console works; the USB-FS pins and clock are live.
 * @post Panic-halts on any failure.
 * @note Called once from main.
 * @since 0.1.0
 */
static void blc_setup_or_halt(void)
{
  uint32_t                cpuclk0_hz  = 0U;
  uint32_t                pclka_hz    = 0U;
  const fw_clock_module_t core_module = {.kind = k_fw_clock_module_core, .index = 0U};
  /* PCLKA here feeds SCI8, the J-Link OB console, i.e. the console UART slot. */
  const fw_clock_module_t console_uart_module = {.kind  = k_fw_clock_module_uart,
                                                 .index = (uint8_t)k_ra8_board_clock_uart_console};
  if (ra8_cgc_init() != k_ra8_ok) {
    blc_panic_halt();
  }
  if (ra8_cgc_usbfs_clock_enable() != k_ra8_ok) {
    blc_panic_halt();
  }
  if (fw_clock_rate_for(ra8_board_clock(), core_module, &cpuclk0_hz) != k_ra8_ok) {
    blc_panic_halt();
  }
  if (fw_clock_rate_for(ra8_board_clock(), console_uart_module, &pclka_hz) != k_ra8_ok) {
    blc_panic_halt();
  }
  if (ra8_time_init(cpuclk0_hz) != k_ra8_ok) {
    blc_panic_halt();
  }
  if (ra8_pfs_route_peripheral(k_blc_pin_sci_tx, k_ra8_psel_sci_async, "blc.txd8") != k_ra8_ok) {
    blc_panic_halt();
  }
  if (ra8_pfs_route_peripheral(k_blc_pin_sci_rx, k_ra8_psel_sci_async, "blc.rxd8") != k_ra8_ok) {
    blc_panic_halt();
  }
  const ra8_sci_cfg_t sci_cfg = {
    .baud      = k_blc_baud,
    .data_bits = k_ra8_sci_data_8,
    .parity    = k_ra8_sci_parity_none,
    .stop_bits = k_ra8_sci_stop_1,
    .pclk_hz   = pclka_hz,
  };
  if (ra8_sci_init((uint8_t)k_blc_sci_channel, &sci_cfg) != k_ra8_ok) {
    blc_panic_halt();
  }
  if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) {
    blc_panic_halt();
  }
  const ra8_flash_cfg_t flash_cfg = {
    .mrcfreq_mhz        = (uint16_t)k_blc_mrcfreq_mhz,
    .mrefreq_mhz        = (uint8_t)k_blc_mrefreq_mhz,
    .prefetch_en        = true,
    .ecc_encoder_enable = true,
    .ecc_decoder_enable = true,
  };
  if (ra8_flash_init(&flash_cfg) != k_ra8_ok) {
    blc_panic_halt();
  }
#ifdef RA8_ENABLE_ROOT_OF_TRUST
  /* Bring up the tf-psa-crypto backend for the root-of-trust launch gate: a
   * static buffer-alloc arena (no malloc) then psa_crypto_init. A failure here
   * means the bootloader cannot authenticate any slot, so halt rather than boot
   * an unverified image. */
  mbedtls_memory_buffer_alloc_init(s_blc_psa_heap, sizeof(s_blc_psa_heap));
  if (ra8_psa_crypto_init() != k_ra8_ok) {
    blc_panic_halt();
  }
  if (blc_decrypt_crypto_attach() != k_ra8_ok) {
    blc_panic_halt();
  }
#endif
  blc_route_usb_or_halt();
}

#ifdef RA8_ENABLE_ROOT_OF_TRUST
static ra8_rsip_sha256_ctx_t s_blc_bundle_sha;

/** @brief Reset streaming SHA-256 context for DFU bundle checks. */
static ra8_err_t blc_bundle_sha_init(void* ctx)
{
  (void)ctx;
  return ra8_rsip_sha256_init(&s_blc_bundle_sha);
}

/** @brief Feed bytes into the bootloader's streaming SHA-256 context. */
static ra8_err_t blc_bundle_sha_update(void* ctx, const uint8_t* data, uint32_t len)
{
  (void)ctx;
  return ra8_rsip_sha256_update(&s_blc_bundle_sha, data, len);
}

/** @brief Emit 32-byte SHA-256 digest from the bootloader streaming context. */
static ra8_err_t blc_bundle_sha_final(void* ctx, uint8_t* out32)
{
  (void)ctx;
  return ra8_rsip_sha256_final(&s_blc_bundle_sha, out32);
}

/** @brief Verify an ECDSA-P256 digest against the provisioned root key. */
static ra8_err_t blc_bundle_ecdsa_verify(void*          ctx,
                                         uint32_t       pubkey_handle,
                                         const uint8_t* digest32,
                                         const uint8_t* sig,
                                         uint32_t       sig_len)
{
  (void)ctx;
  (void)pubkey_handle;
  const uint8_t* pub_bytes = nullptr;
  uint32_t       pub_len   = 0U;
  ra8_err_t      e         = ra8_rot_root_public_key(&pub_bytes, &pub_len);
  if (e != k_ra8_ok) {
    return e;
  }
  const ra8_psa_key_attr_t attr = {
    .type  = k_ra8_psa_key_type_ecc_p256_pub,
    .alg   = k_ra8_psa_alg_ecdsa_sha_256,
    .usage = k_ra8_psa_usage_verify,
  };
  ra8_psa_key_t key = nullptr;
  e                 = ra8_psa_key_import(&key, &attr, pub_bytes, (size_t)pub_len);
  if (e != k_ra8_ok) {
    return e;
  }
  e = ra8_psa_verify_hash(key, k_ra8_psa_alg_ecdsa_sha_256, digest32, 32U, sig, (size_t)sig_len);
  (void)ra8_psa_key_destroy(key);
  return e;
}

/** @brief Read active hardware rollback floor for DFU bundle checks. */
static ra8_err_t blc_bundle_read_floor(void* ctx, uint32_t* out_floor)
{
  (void)ctx;
  const ra8_rot_antirollback_store_t* store = ra8_rot_antirollback_default_store();
  if (store == nullptr || store->read == nullptr) {
    return k_ra8_err_null_ptr;
  }
  return store->read(out_floor);
}

/** @brief Persist a new anti-rollback floor after confirmed trial success. */
static ra8_err_t blc_bundle_commit_floor(void* ctx, uint32_t new_floor)
{
  (void)ctx;
  const ra8_rot_antirollback_store_t* store = ra8_rot_antirollback_default_store();
  if (store == nullptr || store->commit == nullptr) {
    return k_ra8_err_null_ptr;
  }
  return store->commit(new_floor);
}

/** @brief Register hardware RoT + anti-rollback hooks on the DFU update pipeline. */
static void blc_attach_bundle_hooks(void)
{
  static const ra8_dfu_bundle_crypto_t k_bundle_crypto = {
    .sha256_init   = blc_bundle_sha_init,
    .sha256_update = blc_bundle_sha_update,
    .sha256_final  = blc_bundle_sha_final,
    .ecdsa_verify  = blc_bundle_ecdsa_verify,
    .ctx           = nullptr,
  };
  static const ra8_dfu_bundle_rollback_t k_bundle_rollback = {
    .read_floor   = blc_bundle_read_floor,
    .commit_floor = blc_bundle_commit_floor,
    .ctx          = nullptr,
  };
  if (ra8_dfu_set_bundle_hooks(&k_bundle_crypto, 1U, &k_bundle_rollback) != k_ra8_ok) {
    blc_panic_halt();
  }
}

/**
 * @brief Probe the device image-decryption key slot and scrub transient RAM.
 *
 * @details
 * Invokes ::ra8_dfu_enc_key_load against ::ra8_dfu_enc_key_default_provider
 * (RSIP key-slot seam -> Secure Extra-MRAM OTP), records the status code in
 * ::s_dbg_enc_key_status, and immediately calls ::ra8_dfu_enc_key_zeroize so no
 * private scalar lingers on the bootloader stack. Unprovisioned slots remain
 * non-fatal so plaintext signed images keep booting until encrypted-image
 * enforcement is enabled.
 *
 * @return void.
 * @pre SCI8 console is initialized.
 * @pre Extra-MRAM is readable (always true post-reset).
 * @post Transient key material on stack is zeroized before return.
 * @post ::s_dbg_enc_key_status reflects the key-slot probe result.
 * @note Single-threaded boot helper; never prints secret key bytes.
 * @since 0.1.0
 */
static void blc_probe_decryption_key(void)
{
  ra8_dfu_enc_key_slot_t slot    = {};
  const ra8_err_t        err     = ra8_dfu_enc_key_load(blc_decrypt_key_provider(), 0U, &slot);
  const uint8_t          backend = slot.backend;
  s_dbg_enc_key_status           = (uint32_t)err;
  ra8_dfu_enc_key_zeroize(&slot);
  if (err == k_ra8_ok) {
    if (backend == (uint8_t)k_ra8_dfu_enc_backend_dev_key) {
      (void)blc_print("dfu-bootloader: enc-key provisioned (dev)\r\n");
    } else {
      (void)blc_print("dfu-bootloader: enc-key provisioned\r\n");
    }
  } else if (err == k_ra8_err_not_found) {
    (void)blc_print("dfu-bootloader: enc-key unprovisioned\r\n");
  } else {
    (void)blc_print("dfu-bootloader: WARN enc-key fault 0x");
    (void)blc_print_hex((uint32_t)err);
    (void)blc_print("\r\n");
  }
}
#endif

/**
 * @brief Application entry: decide, then boot a slot or enter the DFU device.
 * @pre Reset_Handler copied .data and zeroed .bss.
 * @pre SystemInit set VTOR, FPU, priority grouping.
 * @post Control passes to the active app, or to the ThreadX-hosted DFU device.
 * @post On any HAL init failure the function halts in WFI.
 * @note Single entry point; not re-entrant.
 * @since 0.1.0
 */
void main(void)
{
  blc_setup_or_halt();
  ra8_isr_globals_enable();

  (void)blc_print("\r\nra8d2 dfu-bootloader (immutable, 128K @ 0x02000000)\r\n");
#ifdef RA8_ENABLE_ROOT_OF_TRUST
  blc_probe_decryption_key();
#endif

  ra8_dfu_boot_plan_t plan     = {};
  uint32_t            boot_seq = 0U;
  blc_decide(&plan, &boot_seq);
  s_dbg_action = (uint32_t)plan.action;
  s_dbg_target = (uint32_t)plan.dfu_target;
  s_dfu_target = plan.dfu_target;

  if ((plan.action == k_ra8_dfu_action_jump_a) || (plan.action == k_ra8_dfu_action_jump_b)) {
    const ra8_dfu_slot_t boot_slot =
      (plan.action == k_ra8_dfu_action_jump_a) ? k_ra8_dfu_slot_a : k_ra8_dfu_slot_b;
    bool may_launch = true;
    if (plan.is_trial) {
      if (ra8_dfu_boot_state_write(boot_slot, plan.next_tries, false, boot_seq) != k_ra8_ok) {
        (void)blc_print("dfu-bootloader: trial state write failed -- entering DFU\r\n");
        may_launch = false;
      }
    }
    if (may_launch) {
      (void)blc_print((boot_slot == k_ra8_dfu_slot_a) ? "dfu-bootloader: Slot A"
                                                      : "dfu-bootloader: Slot B");
      (void)blc_print(plan.is_trial ? " (trial) -> copy-to-run @0x" : " -> copy-to-run @0x");
      (void)blc_print_hex((uint32_t)k_ra8_dfu_run_base);
      (void)blc_print("\r\n");
      if (plan.is_trial) {
        (void)blc_print("dfu-bootloader: arming trial watchdog\r\n");
        blc_arm_trial_watchdog_or_halt();
      }
      blc_boot_slot(boot_slot, plan.is_trial); /* returns only if run target / RoT verify fails */
    }
  }

#ifdef RA8_ENABLE_ROOT_OF_TRUST
  blc_commit_confirmed_slot_floor();
  blc_attach_bundle_hooks();
#endif
  /* k_ra8_dfu_action_dfu (or a slot whose run target failed validation): no
   * bootable slot -- accept a DFU update into the inactive slot over USB-FS. */
  (void)blc_print("dfu-bootloader: no bootable slot -- entering DFU\r\n");
#ifndef RA8_OFF_TARGET
  ra8_dfu_device_set_target(plan.dfu_target);
  tx_kernel_enter();
#endif

  blc_panic_halt();
}
