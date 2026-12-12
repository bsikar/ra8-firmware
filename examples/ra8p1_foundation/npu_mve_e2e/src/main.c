/**
 * @file examples/ra8p1_foundation/npu_mve_e2e/src/main.c
 * @brief RA8P1 end-to-end Helium/MVE + Ethos-U55 Vela Conv2D verification
 *
 * @par Tag
 * [Ring 6 / APP] {World: S}
 *
 * @details
 * Exercises the complete RA8P1 offline ML pipeline on Cortex-M85 + Ethos-U55:
 *
 *  1. **Helium/MVE preprocessing & requantization (`vqrshl.s32`)**:
 *     Validates MVE T2 scalar saturating rounding shifts across positive
 *     saturation and negative round-half-up boundary cases, then requantizes
 *     256 fixed-point Q8 input samples into the int8 `[1, 8, 8, 4]` tensor
 *     consumed by the Ethos-U55 Conv2D operator.
 *  2. **Real Ethos-U55 Vela command-stream inference (`Conv2D`)**:
 *     Initializes the NPU through `ra8_npu`, verifies APB MMIO registers
 *     (`NPU_ID`, `NPU_CONFIG`, `NPU_PROT`, `QREAD`, `NPU_STATUS`), loads the
 *     distilled Vela `.npub` container (`ra8_npu_model_conv_int8_vela.h`) into
 *     a 16-byte-aligned SRAM arena, submits (`QBASE`/`QSIZE`/`BASEP0..4`),
 *     runs (`NPU_CMD`), waits for `STATUS.cmd_end`, checks post-run `QREAD`,
 *     acknowledges `CMD.clear_irq`, and verifies all 256 output bytes against
 *     the TFLite-Micro golden.
 *  3. **Helium/MVE post-processing (`vmladav.s8`)**:
 *     Computes a 256-element signed int8 dot product over the NPU output
 *     activations via MVE `vmladavaq_s8` and asserts bit-exact equality with
 *     an independent scalar reference and the precomputed golden score.
 *
 * The verdict is emitted over the SCI8 console:
 *
 * @code
 * npu-mve-e2e: id=0x10060000 cfg=0x00003008 prot=0x00000000 qread=0x00000128
 *   mve=OK npu=OK dot=0x000004D8 out=0x54E8D0A4 verdict=PASS
 * @endcode
 *
 * @par Architectural ring
 * See docs/RING_AND_WORLD.md for what `[Ring 6 / APP] {World: S}` means --
 * application-layer code that runs in the Secure world.
 *
 * @author Brighton Sikarskie
 * @date 2026-12-11
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include <arm_mve.h>
#include <limits.h>
#include <stddef.h>
#include <stdint.h>

#include "ra8_attributes.h"
#include "ra8_board_ra8p1.h"
#include "ra8_boot_entry.h"
#include "ra8_cgc.h"
#include "ra8_device.h"
#include "ra8_err.h"
#include "ra8_npu.h"
#include "ra8_npu_loader.h"
#include "ra8_npu_model_conv_int8_vela.h"

#ifndef RA8_HAS_NPU
#error "npu_mve_e2e must be built with cmake/toolchain-ra8p1.cmake (RA8_DEVICE_RA8P1)."
#endif

#if !defined(__ARM_FEATURE_MVE) || (__ARM_FEATURE_MVE < 1)
#error "npu_mve_e2e requires ARMv8.1-M Helium MVE (__ARM_FEATURE_MVE >= 1)."
#endif

/**
 * @enum npu_mve_geom_t
 * @brief Console baud, SRAM arena capacity, tensor geometry, and formatting.
 */
typedef enum : uint32_t {
  k_mve_e2e_baud          = 115200U, /**< SCI8 console baud rate.                */
  k_mve_e2e_arena_bytes   = 1024U,   /**< Static 16-byte-aligned SRAM arena.     */
  k_mve_e2e_arena_align   = 16U,     /**< Ethos-U55 AXI arena alignment (bytes). */
  k_mve_e2e_tensor_len    = 256U,    /**< Elements in [1, 8, 8, 4] int8 tensor.  */
  k_mve_e2e_input_region  = 1U,      /**< BASEP slot holding Vela input tensor.  */
  k_mve_e2e_input_offset  = 256U,    /**< Byte offset of input inside region 1.  */
  k_mve_e2e_output_region = 1U,      /**< BASEP slot holding Vela output tensor. */
  k_mve_e2e_output_offset = 0U,      /**< Byte offset of output inside region 1. */
  k_mve_e2e_lanes_s32     = 4U,      /**< 32-bit lanes per 128-bit MVE Q reg.    */
  k_mve_e2e_lanes_s8      = 16U,     /**< 8-bit lanes per 128-bit MVE Q reg.     */
  k_mve_e2e_hex_digits    = 8U,      /**< Fixed-width hex digits per 32-bit val. */
  k_mve_e2e_hex_shift     = 4U,      /**< Bits per hexadecimal nibble.           */
  k_mve_e2e_hex_mask      = 0x0FU,   /**< Bit mask for one hexadecimal nibble.   */
  k_mve_e2e_byte_mask     = 0xFFU,   /**< 8-bit unsigned wrap mask.              */
  k_mve_e2e_weight_mask   = 0x7FU,   /**< 7-bit mask for signed dot weights.     */
} npu_mve_geom_t;

/**
 * @enum npu_mve_expect_t
 * @brief Expected Ethos-U55 MMIO probe words and golden digests.
 */
typedef enum : uint32_t {
  k_mve_e2e_expect_id   = 0x10060000U, /**< Ethos-U55 arch 1.0.6 NPU_ID.         */
  k_mve_e2e_expect_cfg  = 0x00003008U, /**< RA8P1 U55-256 NPU_CONFIG (48 KiB).   */
  k_mve_e2e_expect_prot = 0x00000000U, /**< Privileged + Secure post-reset PROT. */
  k_mve_e2e_fnv_offset  = 0x811C9DC5U, /**< FNV-1a 32-bit offset basis.          */
  k_mve_e2e_fnv_prime   = 0x01000193U, /**< FNV-1a 32-bit prime.                 */
  k_mve_e2e_expect_fnv  = 0x54E8D0A4U, /**< FNV-1a digest of conv_int8 golden.   */
} npu_mve_expect_t;

/**
 * @enum npu_mve_math_t
 * @brief Fixed-point Q8 quantization and signed dot-product test constants.
 */
typedef enum : int32_t {
  k_mve_e2e_inp_step    = 37,          /**< Golden input stride mod 256.          */
  k_mve_e2e_inp_bias    = 128,         /**< Unsigned-to-signed int8 bias.         */
  k_mve_e2e_q8_scale    = 256,         /**< Q8 fixed-point scale (1 << 8).        */
  k_mve_e2e_q8_shift    = -8,          /**< Scalar right shift for Q8 -> int8.    */
  k_mve_e2e_q8_lo_off   = -128,        /**< Lower half-up boundary (-0.5 in Q8).  */
  k_mve_e2e_q8_hi_off   = 127,         /**< Upper round-down boundary (< +0.5).   */
  k_mve_e2e_i8_min      = -128,        /**< Minimum signed 8-bit activation.      */
  k_mve_e2e_i8_max      = 127,         /**< Maximum signed 8-bit activation.      */
  k_mve_e2e_rshift_edge = -3,          /**< Negative T2 scalar shift edge test.   */
  k_mve_e2e_lshift_edge = 4,           /**< Positive T2 scalar shift edge test.   */
  k_mve_e2e_sat_pos_in  = 0x08000000,  /**< Positive overflow input for << 4.     */
  k_mve_e2e_sat_neg_in  = -0x08000001, /**< Negative overflow input for << 4.     */
  k_mve_e2e_mid_pos_in  = 0x01234567,  /**< Non-overflow positive input for << 4. */
  k_mve_e2e_mid_neg_in  = -0x01234567, /**< Non-overflow negative input for << 4. */
  k_mve_e2e_mid_pos_out = 0x12345670,  /**< Exact << 4 result for mid_pos_in.     */
  k_mve_e2e_mid_neg_out = -0x12345670, /**< Exact << 4 result for mid_neg_in.     */
  k_mve_e2e_tie_pos_hi  = 4,           /**< +4 >> 3 rounds half-up to +1.         */
  k_mve_e2e_tie_pos_lo  = 3,           /**< +3 >> 3 rounds down to 0.             */
  k_mve_e2e_tie_neg_hi  = -4,          /**< -4 >> 3 rounds half-up to 0.          */
  k_mve_e2e_tie_neg_lo  = -5,          /**< -5 >> 3 rounds down to -1.            */
  k_mve_e2e_w_mul       = 11,          /**< Post-processing weight stride.        */
  k_mve_e2e_w_add       = 5,           /**< Post-processing weight offset.        */
  k_mve_e2e_w_bias      = 64,          /**< Center post-processing weights at 0.  */
  k_mve_e2e_expect_dot  = 1240,        /**< Golden vmladav.s8 dot-product score.  */
} npu_mve_math_t;

/**
 * @enum npu_mve_lane_idx_t
 * @brief Named lane indices for 4-lane 32-bit MVE vectors.
 */
typedef enum : uint8_t {
  k_mve_lane_0 = 0U, /**< Vector lane 0. */
  k_mve_lane_1 = 1U, /**< Vector lane 1. */
  k_mve_lane_2 = 2U, /**< Vector lane 2. */
  k_mve_lane_3 = 3U, /**< Vector lane 3. */
} npu_mve_lane_idx_t;

/**
 * @struct npu_mve_report_t
 * @brief Final diagnostic snapshot emitted on the SCI8 console.
 */
typedef struct {
  uint32_t id;     /**< NPU_ID register value.                      */
  uint32_t cfg;    /**< NPU_CONFIG register value.                  */
  uint32_t prot;   /**< NPU_PROT register value.                    */
  uint32_t qread;  /**< Post-run QREAD byte offset.                 */
  uint32_t dot;    /**< Unsigned bit pattern of MVE vmladav score.  */
  uint32_t check;  /**< FNV-1a digest of the 256-byte NPU output.   */
  bool     mve_ok; /**< True when MVE vqrshl + vmladav checks pass. */
  bool     npu_ok; /**< True when Ethos-U55 MMIO + Conv2D pass.     */
  bool     pass;   /**< Overall end-to-end verdict.                 */
} npu_mve_report_t;

/**
 * @var s_npu_arena
 * @brief Static 16-byte-aligned runtime SRAM arena for Vela tensor regions.
 * @details Passed to `ra8_npu_load()` for scratch, input, and output buffers.
 * @note Owned by this application for the single synchronous inference job.
 * @since 0.1.0
 */
alignas(k_mve_e2e_arena_align) static uint8_t s_npu_arena[k_mve_e2e_arena_bytes];

/**
 * @var s_raw_q8_input
 * @brief Fixed-point Q8 input buffer fed into MVE `vqrshl.s32` requantization.
 * @details Holds 256 signed Q8 samples prior to Helium MVE rounding shift.
 * @note Populated by `internal_seed_q8_and_weights()` before MVE preprocessing.
 * @since 0.1.0
 */
alignas(k_mve_e2e_arena_align) static int32_t s_raw_q8_input[k_mve_e2e_tensor_len];

/**
 * @var s_post_weights
 * @brief Deterministic signed int8 weight vector for MVE `vmladav.s8` reduction.
 * @details Dot-multiplied against the 256-byte Ethos-U55 Conv2D output tensor.
 * @note Populated by `internal_seed_q8_and_weights()`.
 * @since 0.1.0
 */
alignas(k_mve_e2e_arena_align) static int8_t s_post_weights[k_mve_e2e_tensor_len];

/**
 * @var s_conv_int8_golden_out
 * @brief TFLite-Micro reference int8 output for the Vela `conv_int8` model.
 * @details Matches `tools/vela/generated/conv_int8_vela_golden.zig` byte for
 *          byte so the RA8P1 image verifies every output activation on target.
 * @note Read-only reference table; never modified.
 * @since 0.1.0
 */
static const int8_t s_conv_int8_golden_out[k_mve_e2e_tensor_len] = {
  83,  55,  27,  -1, -18, -13, -7,  -2, 39,  27,  15,  3,  5,   1,   -3,  -7, -4,  0,   4,   8,
  34,  21,  7,   -7, -48, -28, -8,  12, 70,  47,  23,  0,  -31, -21, -11, 0,  26,  19,  12,  4,
  -8,  -8,  -7,  -6, -17, -9,  0,   9,  21,  12,  3,   -6, -61, -36, -11, 13, 57,  38,  20,  1,
  -44, -29, -14, 1,  13,  11,  8,   6,  -21, -16, -10, -5, -30, -17, -3,  10, 8,   4,   0,   -4,
  -74, -44, -15, 15, 44,  30,  16,  3,  9,   4,   -2,  -8, 0,   3,   5,   7,  39,  23,  8,   -7,
  -43, -25, -7,  12, 74,  49,  25,  0,  -27, -18, -9,  -1, 31,  22,  13,  4,  -4,  -5,  -6,  -7,
  -13, -6,  1,   8,  26,  15,  5,   -6, -56, -33, -10, 13, 61,  41,  21,  1,  -40, -26, -13, 1,
  18,  14,  9,   5,  -17, -13, -9,  -5, -26, -14, -2,  10, 12,  7,   1,   -5, -70, -42, -14, 14,
  48,  33,  18,  2,  -53, -35, -16, 2,  5,   5,   6,   7,  43,  26,  9,   -8, -39, -22, -6,  11,
  79,  52,  26,  -1, -22, -15, -8,  -1, 35,  25,  14,  4,  1,   -2,  -5,  -7, -9,  -3,  3,   8,
  30,  18,  6,   -6, -52, -31, -9,  12, 66,  44,  22,  1,  -36, -24, -12, 0,  22,  16,  11,  5,
  -13, -10, -8,  -6, -22, -11, -1,  9,  17,  9,   2,   -5, -65, -39, -13, 14, 53,  36,  19,  2,
  -49, -32, -15, 1,  9,   8,   7,   6,  -26, -19, -11, -4, -35, -20, -4,  11,
};

/**
 * @var g_npu_mve_e2e_pass
 * @brief Final verdict (1 = PASS, 0 = FAIL) for external debugger inspection.
 * @details Non-static `volatile` word readable by a memory probe after parking.
 * @note Read externally only.
 * @since 0.1.0
 */
volatile uint32_t g_npu_mve_e2e_pass = 0U;

/**
 * @var s_vqrshl_shift_q8
 * @brief Runtime shift register preventing compile-time folding of `vqrshl`.
 * @details Volatile so GCC emits the MVE T2 scalar-shift `vqrshl.s32 Qd, Rm`.
 * @note Constant value `-8`, kept volatile only to force the register operand.
 * @since 0.1.0
 */
static volatile int32_t s_vqrshl_shift_q8 = (int32_t)k_mve_e2e_q8_shift;

/**
 * @var s_vqrshl_shift_r3
 * @brief Runtime shift register (`-3`) for negative-shift round-half-up test.
 * @details Volatile so GCC emits a live T2 scalar `vqrshl.s32` instruction.
 * @note Constant value `-3`.
 * @since 0.1.0
 */
static volatile int32_t s_vqrshl_shift_r3 = (int32_t)k_mve_e2e_rshift_edge;

/**
 * @var s_vqrshl_shift_l4
 * @brief Runtime shift register (`+4`) for positive-shift saturation test.
 * @details Volatile so GCC emits a live T2 scalar `vqrshl.s32` instruction.
 * @note Constant value `+4`.
 * @since 0.1.0
 */
static volatile int32_t s_vqrshl_shift_l4 = (int32_t)k_mve_e2e_lshift_edge;

/**
 * @brief Park forever in WFI after a fatal boot initialization error.
 *
 * @details Uses the `*panic_halt` naming convention so emulator gates flag a
 *          pre-banner clock or console bring-up failure as a hard error.
 *
 * @pre Called only when CGC or SCI8 console initialization fails.
 * @pre No verdict banner can be emitted.
 * @post CPU remains halted in WFI until reset or debugger intervention.
 * @post No NPU or MVE test stages execute.
 * @note Single-threaded boot panic sink.
 * @since 0.1.0
 */
RA8_INTERNAL static void internal_npu_mve_panic_halt(void)
{
  while (1) {
    __asm__ volatile("wfi");
  }
}

/**
 * @brief Park cleanly in WFI after emitting the console verdict banner.
 *
 * @details Distinct from ::internal_npu_mve_panic_halt so emulator runners read
 *          this terminal PC as a clean stop and judge by the emitted banner.
 *
 * @pre Verdict banner has been flushed to the SCI8 console.
 * @pre ::g_npu_mve_e2e_pass holds its final value.
 * @post CPU remains parked in WFI until reset.
 * @post All output buffers and globals stay stable for inspection.
 * @note The emitted UART banner is the authoritative verdict.
 * @since 0.1.0
 */
RA8_INTERNAL static void internal_npu_mve_park(void)
{
  while (1) {
    __asm__ volatile("wfi");
  }
}

/**
 * @brief Bring up CGC and the SCI8 console, halting on fatal init failure.
 *
 * @pre Reset_Handler has initialized `.data` and zeroed `.bss`.
 * @pre Called once in single-threaded boot context before peripheral init.
 * @post On return, PLL1 / NPUCLK and the SCI8 UART console are ready.
 * @post Any init failure transfers to ::internal_npu_mve_panic_halt.
 * @note Respects canonical `CGC -> board console -> peripheral` init order.
 * @since 0.1.0
 */
RA8_INTERNAL static void internal_npu_mve_setup_or_halt(void)
{
  if (ra8_cgc_init() != k_ra8_ok) {
    internal_npu_mve_panic_halt();
  }
  if (ra8_board_uart_console_init((uint32_t)k_mve_e2e_baud) != k_ra8_ok) {
    internal_npu_mve_panic_halt();
  }
}

/**
 * @brief Clamp a signed 32-bit requantized sample into `[-128, 127]`.
 *
 * @param[in] v Requantized integer sample.
 * @return Saturated `int8_t` activation.
 * @retval -128..127 Clamped activation value.
 *
 * @pre None; accepts any `int32_t`.
 * @pre Pure value helper with no side effects.
 * @post Result lies within `[INT8_MIN, INT8_MAX]`.
 * @post No shared state is modified.
 * @note Re-entrant and thread-safe.
 * @since 0.1.0
 */
RA8_INTERNAL static int8_t internal_clamp_i8(int32_t v)
{
  if (v < (int32_t)k_mve_e2e_i8_min) {
    return (int8_t)k_mve_e2e_i8_min;
  }
  if (v > (int32_t)k_mve_e2e_i8_max) {
    return (int8_t)k_mve_e2e_i8_max;
  }
  return (int8_t)v;
}

/**
 * @brief Seed Q8 fixed-point input samples and signed int8 dot weights.
 *
 * @details Encodes each golden `conv_int8` input sample in Q8 format with
 *          alternating `-128` (`-0.5`) and `+127` (`+0.496`) fractional offsets
 *          so MVE `vqrshl.s32` rounding must recover every exact int8 value.
 *
 * @pre Static buffers ::s_raw_q8_input and ::s_post_weights are allocated.
 * @pre Single-threaded boot context owns both arrays exclusively.
 * @post ::s_raw_q8_input holds 256 Q8 samples matching the `conv_int8` input.
 * @post ::s_post_weights holds 256 signed weights in `[-64, 63]`.
 * @note Loop bound is statically fixed to ::k_mve_e2e_tensor_len.
 * @since 0.1.0
 */
RA8_INTERNAL static void internal_seed_q8_and_weights(void)
{
  for (uint32_t i = 0U; i < (uint32_t)k_mve_e2e_tensor_len; ++i) {
    const int32_t target =
      (int32_t)((i * (uint32_t)k_mve_e2e_inp_step) & (uint32_t)k_mve_e2e_byte_mask) -
      (int32_t)k_mve_e2e_inp_bias;
    const int32_t frac =
      ((i & 1U) != 0U) ? (int32_t)k_mve_e2e_q8_hi_off : (int32_t)k_mve_e2e_q8_lo_off;
    s_raw_q8_input[i] = (target * (int32_t)k_mve_e2e_q8_scale) + frac;

    const int32_t w   = (int32_t)(((i * (uint32_t)k_mve_e2e_w_mul) + (uint32_t)k_mve_e2e_w_add) &
                                  (uint32_t)k_mve_e2e_weight_mask) -
                        (int32_t)k_mve_e2e_w_bias;
    s_post_weights[i] = (int8_t)w;
  }
}

/**
 * @brief Verify MVE T2 scalar-shift `vqrshl.s32` rounding and saturation edges.
 *
 * @details Exercises `vqrshlq_n_s32` with both a negative runtime shift (`-3`,
 *          checking round-half-up ties on signed values) and a positive runtime
 *          shift (`+4`, checking signed 32-bit saturation at `INT32_MAX` and
 *          `INT32_MIN`). Marked `noinline` so the MVE instructions execute live.
 *
 * @return `true` if all eight output lanes match exact ARMv8.1-M semantics.
 * @retval true  Both negative-shift rounding and positive-shift saturation match.
 * @retval false At least one lane diverged from expected `vqrshl.s32` output.
 *
 * @pre CPACR enables CP10/CP11 (done by `SystemInit`).
 * @pre Runtime shift globals hold `-3` and `+4`.
 * @post No static arenas or NPU state are modified.
 * @post Both MVE T2 scalar shift directions have been executed on CPU0.
 * @note Pure check over stack-local 16-byte-aligned arrays.
 * @since 0.1.0
 */
[[gnu::noinline]] RA8_INTERNAL static bool internal_mve_verify_vqrshl_edges(void)
{
  alignas(k_mve_e2e_arena_align) static const int32_t k_r_in[k_mve_e2e_lanes_s32] = {
    k_mve_e2e_tie_pos_hi,
    k_mve_e2e_tie_pos_lo,
    k_mve_e2e_tie_neg_hi,
    k_mve_e2e_tie_neg_lo,
  };
  alignas(k_mve_e2e_arena_align) static const int32_t k_l_in[k_mve_e2e_lanes_s32] = {
    k_mve_e2e_sat_pos_in,
    k_mve_e2e_sat_neg_in,
    k_mve_e2e_mid_pos_in,
    k_mve_e2e_mid_neg_in,
  };
  alignas(k_mve_e2e_arena_align) int32_t r_out[k_mve_e2e_lanes_s32] = {};
  alignas(k_mve_e2e_arena_align) int32_t l_out[k_mve_e2e_lanes_s32] = {};

  const int32x4_t vr = vqrshlq_n_s32(vldrwq_s32(k_r_in), s_vqrshl_shift_r3);
  const int32x4_t vl = vqrshlq_n_s32(vldrwq_s32(k_l_in), s_vqrshl_shift_l4);
  vstrwq_s32(r_out, vr);
  vstrwq_s32(l_out, vl);

  const bool r_ok = (r_out[k_mve_lane_0] == 1) && (r_out[k_mve_lane_1] == 0) &&
                    (r_out[k_mve_lane_2] == 0) && (r_out[k_mve_lane_3] == -1);
  const bool l_ok = (l_out[k_mve_lane_0] == INT32_MAX) && (l_out[k_mve_lane_1] == INT32_MIN) &&
                    (l_out[k_mve_lane_2] == (int32_t)k_mve_e2e_mid_pos_out) &&
                    (l_out[k_mve_lane_3] == (int32_t)k_mve_e2e_mid_neg_out);
  return r_ok && l_ok;
}

/**
 * @brief Requantize Q8 samples to int8 using MVE T2 scalar shift `vqrshl.s32`.
 *
 * @details Loads 4 lanes of Q8 fixed-point values per iteration, shifts with
 *          `vqrshlq_n_s32(v, s_vqrshl_shift_q8)` (`-8`), clamps to signed 8-bit,
 *          and stores into the Ethos-U55 input tensor slot.
 *
 * @param[in]  src_q8 Source Q8 array (::k_mve_e2e_tensor_len elements).
 * @param[out] dst_i8 Destination int8 tensor (::k_mve_e2e_tensor_len elements).
 * @return `true` when every requantized byte matches the exact expected input.
 * @retval true  All 256 activations match `(i * 37) % 256 - 128`.
 * @retval false Null pointer or any activation mismatch.
 *
 * @pre @p src_q8 and @p dst_i8 are non-NULL and 256 elements long.
 * @pre CPACR enables CP10/CP11 for MVE vector execution.
 * @post On return, @p dst_i8 contains the requantized int8 NPU input tensor.
 * @post @p src_q8 is unmodified.
 * @note Loop bound is fixed to `256 / 4 = 64` iterations (NASA Rule 2).
 * @since 0.1.0
 */
[[gnu::noinline]] RA8_INTERNAL static bool internal_mve_requantize_q8_to_i8(const int32_t* src_q8,
                                                                            int8_t*        dst_i8)
{
  if ((src_q8 == nullptr) || (dst_i8 == nullptr)) {
    return false;
  }
  const int32_t shift = s_vqrshl_shift_q8;
  bool          ok    = true;
  for (uint32_t i = 0U; i < (uint32_t)k_mve_e2e_tensor_len; i += (uint32_t)k_mve_e2e_lanes_s32) {
    alignas(k_mve_e2e_arena_align) int32_t lanes[k_mve_e2e_lanes_s32] = {};
    const int32x4_t                        qv = vqrshlq_n_s32(vldrwq_s32(&src_q8[i]), shift);
    vstrwq_s32(lanes, qv);
    for (uint32_t lane = 0U; lane < (uint32_t)k_mve_e2e_lanes_s32; ++lane) {
      const uint32_t idx = i + lane;
      const int8_t   val = internal_clamp_i8(lanes[lane]);
      const int8_t   expect =
        (int8_t)((int32_t)((idx * (uint32_t)k_mve_e2e_inp_step) & (uint32_t)k_mve_e2e_byte_mask) -
                 (int32_t)k_mve_e2e_inp_bias);
      dst_i8[idx] = val;
      if (val != expect) {
        ok = false;
      }
    }
  }
  return ok;
}

/**
 * @brief Compute a 256-element signed int8 dot product via MVE `vmladav.s8`.
 *
 * @details Accumulates 16 signed int8 lanes per iteration using `vmladavaq_s8`
 *          (MVE `vmladava.s8`) into a 32-bit signed scalar accumulator.
 *
 * @param[in] a First signed int8 vector (::k_mve_e2e_tensor_len elements).
 * @param[in] b Second signed int8 vector (::k_mve_e2e_tensor_len elements).
 * @return Exact 32-bit signed dot product, or 0 if either pointer is null.
 * @retval INT32_MIN..INT32_MAX Exact dot product over all 256 elements.
 *
 * @pre @p a and @p b are non-NULL and at least 256 bytes long.
 * @pre CPACR enables CP10/CP11 for MVE vector execution.
 * @post Neither input buffer is modified.
 * @post Result equals `sum_{i=0..255} (int32_t)a[i] * (int32_t)b[i]`.
 * @note Bounded to `256 / 16 = 16` iterations (NASA Rule 2).
 * @since 0.1.0
 */
[[gnu::noinline]] RA8_INTERNAL static int32_t internal_mve_dot_i8(const int8_t* a, const int8_t* b)
{
  if ((a == nullptr) || (b == nullptr)) {
    return 0;
  }
  int32_t acc = 0;
  for (uint32_t i = 0U; i < (uint32_t)k_mve_e2e_tensor_len; i += (uint32_t)k_mve_e2e_lanes_s8) {
    const int8x16_t va = vldrbq_s8(&a[i]);
    const int8x16_t vb = vldrbq_s8(&b[i]);
    acc                = vmladavaq_s8(acc, va, vb);
  }
  return acc;
}

/**
 * @brief Compute scalar reference dot product over 256 signed int8 elements.
 *
 * @param[in] a First signed int8 vector (::k_mve_e2e_tensor_len elements).
 * @param[in] b Second signed int8 vector (::k_mve_e2e_tensor_len elements).
 * @return Exact 32-bit signed scalar dot product, or 0 if either input is null.
 * @retval INT32_MIN..INT32_MAX Scalar dot product over all 256 elements.
 *
 * @pre @p a and @p b are non-NULL and at least 256 bytes long.
 * @pre Input product sum fits without overflow in `int32_t`.
 * @post Neither input buffer is modified.
 * @post Used to cross-check ::internal_mve_dot_i8().
 * @note Bounded to ::k_mve_e2e_tensor_len iterations (NASA Rule 2).
 * @since 0.1.0
 */
RA8_INTERNAL static int32_t internal_scalar_dot_i8(const int8_t* a, const int8_t* b)
{
  if ((a == nullptr) || (b == nullptr)) {
    return 0;
  }
  int32_t acc = 0;
  for (uint32_t i = 0U; i < (uint32_t)k_mve_e2e_tensor_len; ++i) {
    acc += (int32_t)a[i] * (int32_t)b[i];
  }
  return acc;
}

/**
 * @brief Verify all 256 Ethos-U55 Conv2D output bytes and compute FNV-1a digest.
 *
 * @param[in]  output    Output tensor produced by Ethos-U55 (256 bytes).
 * @param[out] out_check FNV-1a 32-bit digest of the 256 output bytes.
 * @return `true` when every byte matches ::s_conv_int8_golden_out and digest matches.
 * @retval true  All 256 bytes and the FNV-1a checkword are bit-exact.
 * @retval false Null pointer, byte mismatch, or digest mismatch.
 *
 * @pre @p output and @p out_check are non-NULL.
 * @pre The Ethos-U55 job has completed cleanly.
 * @post `*out_check` holds the computed FNV-1a digest (when non-NULL).
 * @post @p output is not modified.
 * @note Bounded to ::k_mve_e2e_tensor_len iterations (NASA Rule 2).
 * @since 0.1.0
 */
RA8_INTERNAL static bool internal_verify_conv_output(const int8_t* output, uint32_t* out_check)
{
  if ((output == nullptr) || (out_check == nullptr)) {
    return false;
  }
  uint32_t check = (uint32_t)k_mve_e2e_fnv_offset;
  bool     ok    = true;
  for (uint32_t i = 0U; i < (uint32_t)k_mve_e2e_tensor_len; ++i) {
    if (output[i] != s_conv_int8_golden_out[i]) {
      ok = false;
    }
    check = (check ^ (uint32_t)(uint8_t)output[i]) * (uint32_t)k_mve_e2e_fnv_prime;
  }
  *out_check = check;
  return ok && (check == (uint32_t)k_mve_e2e_expect_fnv);
}

/**
 * @brief Load the Vela `.npub`, run MVE preprocessing, execute U55, and verify.
 *
 * @details Drives the full RA8P1 pipeline: NPU init + MMIO register probes
 *          (`NPU_ID`, `NPU_CONFIG`, `NPU_PROT`), `.npub` container load,
 *          Helium/MVE `vqrshl.s32` requantization into the input region,
 *          `QBASE`/`QSIZE`/`BASEP` submit + pre-run `QREAD == 0` check,
 *          `NPU_CMD` run + `STATUS.cmd_end` wait + post-run `QREAD` + `clear_irq`
 *          check, bit-exact 256-byte golden verification, and MVE `vmladav.s8`
 *          post-processing reduction.
 *
 * @param[out] out Populated diagnostic report and final verdict.
 *
 * @pre CGC and SCI8 console are initialized.
 * @pre @p out is non-NULL.
 * @post `*out` contains all captured register probes, digests, and verdicts.
 * @post No NPU job remains active on return.
 * @note Single-threaded synchronous execution.
 * @since 0.1.0
 */
RA8_INTERNAL static void internal_run_pipeline(npu_mve_report_t* out)
{
  if (out == nullptr) {
    return;
  }
  *out = (npu_mve_report_t){};

  internal_seed_q8_and_weights();
  const bool edge_ok = internal_mve_verify_vqrshl_edges();

  if (ra8_npu_init() != k_ra8_ok) {
    return;
  }
  const bool id_ok =
    (ra8_npu_read_id(&out->id) == k_ra8_ok) && (out->id == (uint32_t)k_mve_e2e_expect_id);
  const bool cfg_ok =
    (ra8_npu_read_config(&out->cfg) == k_ra8_ok) && (out->cfg == (uint32_t)k_mve_e2e_expect_cfg);
  const bool prot_ok =
    (ra8_npu_read_prot(&out->prot) == k_ra8_ok) && (out->prot == (uint32_t)k_mve_e2e_expect_prot);

  uint32_t need = 0U;
  if ((ra8_npu_arena_bytes(ra8_npu_model_conv_int8_vela_blob(),
                           ra8_npu_model_conv_int8_vela_bytes(),
                           &need) != k_ra8_ok) ||
      (need > (uint32_t)k_mve_e2e_arena_bytes)) {
    return;
  }

  const ra8_npu_arena_t arena = {.base = s_npu_arena, .bytes = (uint32_t)k_mve_e2e_arena_bytes};
  ra8_npu_job_t         job   = {};
  if (ra8_npu_load(ra8_npu_model_conv_int8_vela_blob(),
                   ra8_npu_model_conv_int8_vela_bytes(),
                   &arena,
                   &job) != k_ra8_ok) {
    return;
  }
  if (job.region_count <= (uint8_t)k_mve_e2e_input_region) {
    return;
  }

  int8_t* const       input_tensor = (int8_t*)(uintptr_t)(job.region_base[k_mve_e2e_input_region] +
                                                          (uint64_t)k_mve_e2e_input_offset);
  const int8_t* const output_tensor =
    (const int8_t*)(uintptr_t)(job.region_base[k_mve_e2e_output_region] +
                               (uint64_t)k_mve_e2e_output_offset);

  const bool req_ok = internal_mve_requantize_q8_to_i8(s_raw_q8_input, input_tensor);

  uint32_t         qread_pre = UINT32_MAX;
  ra8_npu_status_t st_done   = {};
  ra8_npu_status_t st_clear  = {};
  const bool       sub_ok    = (ra8_npu_submit(&job) == k_ra8_ok) &&
                               (ra8_npu_read_qread(&qread_pre) == k_ra8_ok) && (qread_pre == 0U);
  const bool       run_ok = sub_ok && (ra8_npu_run() == k_ra8_ok) && (ra8_npu_wait() == k_ra8_ok);
  const bool post_ok = run_ok && (ra8_npu_read_status(&st_done) == k_ra8_ok) && st_done.cmd_end &&
                       !st_done.running && !st_done.fault &&
                       (ra8_npu_read_qread(&out->qread) == k_ra8_ok) &&
                       (out->qread == job.cmd_stream_bytes) && (ra8_npu_clear_irq() == k_ra8_ok) &&
                       (ra8_npu_read_status(&st_clear) == k_ra8_ok) && !st_clear.irq_raised;

  const bool out_ok = post_ok && internal_verify_conv_output(output_tensor, &out->check);

  const int32_t mve_dot = internal_mve_dot_i8(output_tensor, s_post_weights);
  const int32_t ref_dot = internal_scalar_dot_i8(output_tensor, s_post_weights);
  out->dot              = (uint32_t)mve_dot;
  const bool dot_ok     = (mve_dot == ref_dot) && (mve_dot == (int32_t)k_mve_e2e_expect_dot);

  out->mve_ok = edge_ok && req_ok && dot_ok;
  out->npu_ok = id_ok && cfg_ok && prot_ok && post_ok && out_ok;
  out->pass   = out->mve_ok && out->npu_ok;
}

/** @brief Write raw bytes to the SCI8 diagnostic console. */
RA8_INTERNAL static void internal_console_write(const uint8_t* data, size_t len)
{
  (void)ra8_board_uart_console_write(data, len);
}

/** @brief Emit an uppercase 8-digit hexadecimal representation of @p value. */
RA8_INTERNAL static void internal_console_hex32(uint32_t value)
{
  static const uint8_t k_hex[]                      = "0123456789ABCDEF";
  uint8_t              digits[k_mve_e2e_hex_digits] = {};
  for (uint8_t i = 0U; i < (uint8_t)k_mve_e2e_hex_digits; ++i) {
    const uint8_t shift =
      (uint8_t)(((uint8_t)k_mve_e2e_hex_digits - 1U - i) * (uint8_t)k_mve_e2e_hex_shift);
    digits[i] = k_hex[(value >> shift) & (uint32_t)k_mve_e2e_hex_mask];
  }
  internal_console_write(digits, (size_t)k_mve_e2e_hex_digits);
}

/** @brief Emit `"OK"` or `"FAIL"` status token. */
RA8_INTERNAL static void internal_console_status(bool ok)
{
  const uint8_t* text = ok ? (const uint8_t*)"OK" : (const uint8_t*)"FAIL";
  const size_t   len  = ok ? 2U : 4U;
  internal_console_write(text, len);
}

/** @brief Emit `"PASS"` or `"FAIL"` verdict token. */
RA8_INTERNAL static void internal_console_verdict(bool pass)
{
  const uint8_t* text = pass ? (const uint8_t*)"PASS" : (const uint8_t*)"FAIL";
  internal_console_write(text, 4U);
}

/**
 * @brief Emit the single-line verification banner over SCI8 and flush.
 *
 * @param[in] rep Final pipeline diagnostic report.
 *
 * @pre SCI8 console is initialized.
 * @pre @p rep is non-NULL and holds final run values.
 * @post Complete banner line is transmitted and flushed.
 * @post @p rep is unmodified.
 * @note Avoids hosted `snprintf` to stay strictly freestanding.
 * @since 0.1.0
 */
RA8_INTERNAL static void internal_emit_report(const npu_mve_report_t* rep)
{
  if (rep == nullptr) {
    return;
  }
  internal_console_write((const uint8_t*)"npu-mve-e2e: id=0x", sizeof("npu-mve-e2e: id=0x") - 1U);
  internal_console_hex32(rep->id);
  internal_console_write((const uint8_t*)" cfg=0x", sizeof(" cfg=0x") - 1U);
  internal_console_hex32(rep->cfg);
  internal_console_write((const uint8_t*)" prot=0x", sizeof(" prot=0x") - 1U);
  internal_console_hex32(rep->prot);
  internal_console_write((const uint8_t*)" qread=0x", sizeof(" qread=0x") - 1U);
  internal_console_hex32(rep->qread);
  internal_console_write((const uint8_t*)" mve=", sizeof(" mve=") - 1U);
  internal_console_status(rep->mve_ok);
  internal_console_write((const uint8_t*)" npu=", sizeof(" npu=") - 1U);
  internal_console_status(rep->npu_ok);
  internal_console_write((const uint8_t*)" dot=0x", sizeof(" dot=0x") - 1U);
  internal_console_hex32(rep->dot);
  internal_console_write((const uint8_t*)" out=0x", sizeof(" out=0x") - 1U);
  internal_console_hex32(rep->check);
  internal_console_write((const uint8_t*)" verdict=", sizeof(" verdict=") - 1U);
  internal_console_verdict(rep->pass);
  internal_console_write((const uint8_t*)"\r\n", sizeof("\r\n") - 1U);
  (void)ra8_board_uart_console_flush();
}

/**
 * @brief Application entry: run RA8P1 MVE + Ethos-U55 Vela E2E check and park.
 *
 * @pre Reset_Handler has relocated `.data` and zeroed `.bss`.
 * @post Verdict banner is flushed to SCI8 and CPU is parked in WFI.
 * @since 0.1.0
 */
void main(void)
{
  internal_npu_mve_setup_or_halt();

  npu_mve_report_t report = {};
  internal_run_pipeline(&report);

  g_npu_mve_e2e_pass = report.pass ? 1U : 0U;
  internal_emit_report(&report);

  internal_npu_mve_park();
}
