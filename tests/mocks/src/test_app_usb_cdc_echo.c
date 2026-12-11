/**
 * @file test_app_usb_cdc_echo.c
 * @brief Host unit + integration test for the bare-metal usb_cdc_echo app
 *
 * @details
 * Exercises both halves of the production app at
 * ``examples/ek_ra8d2/hw_validated/manual/usb_cdc_echo``:
 *
 *  1. The pure, hardware-free chapter-9 module (``usb_cdc_echo_ch9.h``):
 *     - ::cdc_ch9_route_setup -- SETUP envelope classifier (standard
 *       GET_DESCRIPTOR / SET_ADDRESS / SET_CONFIGURATION, CDC class, stall).
 *     - ::cdc_ch9_descriptor -- descriptor table lookup + NULL-guard MC/DC.
 *     - ::cdc_ch9_clamp_len -- ``wLength`` ceiling.
 *     - ::cdc_ch9_encode_line_coding -- 7-byte little-endian codec + MC/DC.
 *     - Descriptor table consistency (18-byte DEVICE, 75-byte CONFIG with
 *       IAD + CDC Control + CDC Data + EP3/EP2/EP1, UTF-16LE STRING 0..3).
 *  2. The native ``ra8_usb_cdc`` + board bring-up sequence under mocked MMIO:
 *     - Four USB-FS pins routed via ``ra8_pfs_route_peripheral`` (and
 *       out-of-range port rejection).
 *     - ``ra8_board_led_init(LED1)`` -> ``ra8_usb_cdc_init(FS)`` ->
 *       ``ra8_usb_cdc_attach(true)`` / ``(false)``.
 *     - CDC class SETUP handling (SET_CONTROL_LINE_STATE + GET_LINE_CODING
 *       encoding) and ``ra8_usb_cdc_recv`` / ``ra8_usb_cdc_send`` validation.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include <stdint.h>

#include "ra8_attributes.h"
#include "ra8_board_ek_ra8d2.h"
#include "ra8_err.h"
#include "ra8_fake_mmap.h"
#include "ra8_gpio_constants.h"
#include "ra8_mstp.h"
#include "ra8_pin_validator.h"
#include "ra8_port_constants.h"
#include "ra8_port_utils.h"
#include "ra8_usb.h"
#include "ra8_usb_cdc.h"
#include "ra8_usb_regs.h"
#include "unity_minimal.h"
#include "usb_cdc_echo_ch9.h"

/* =============================================================================
 * Local wire constants and descriptor offsets
 * =============================================================================
 */

/** @brief bmRequestType envelopes and protocol constants for test vectors. */
typedef enum : uint8_t {
  k_t_bm_std_out      = 0x00U, /**< Standard | Device    | Out.            */
  k_t_bm_std_iface    = 0x01U, /**< Standard | Interface | Out.            */
  k_t_bm_std_in       = 0x80U, /**< Standard | Device    | In.             */
  k_t_bm_class_out    = 0x21U, /**< Class    | Interface | Out.            */
  k_t_bm_class_in     = 0xA1U, /**< Class    | Interface | In.             */
  k_t_bm_vendor_in    = 0xC0U, /**< Vendor   | Device    | In.             */
  k_t_bm_reserved     = 0x60U, /**< Reserved request type (bits 6:5 = 11). */
  k_t_req_set_iface   = 0x0BU, /**< Standard SET_INTERFACE (unsupported).  */
  k_t_dt_unknown_hi   = 0x22U, /**< Unknown descriptor type high byte.     */
  k_t_str_idx_unknown = 4U,    /**< Out-of-range string descriptor index.  */
  k_t_assigned_addr   = 7U,    /**< Sample USB address for SET_ADDRESS.    */
  k_t_bad_port        = 0x0FU, /**< Out-of-range IOPORT number.            */
  k_t_pin_port_shift  = 8U,    /**< Shift of port byte in ra8_port_pin_t.  */
} test_cdc_wire_t;

/** @brief Offsets and expected values for descriptor consistency assertions. */
typedef enum : uint8_t {
  k_t_desc_len_off    = 0U,    /**< bLength byte offset in any descriptor. */
  k_t_desc_type_off   = 1U,    /**< bDescriptorType byte offset.           */
  k_t_cfg_total_lo    = 2U,    /**< wTotalLength low byte offset.          */
  k_t_cfg_total_hi    = 3U,    /**< wTotalLength high byte offset.         */
  k_t_cfg_numif       = 4U,    /**< bNumInterfaces offset.                 */
  k_t_cfg_if0_class   = 22U,   /**< IF0 bInterfaceClass (9 + 8 + 5).       */
  k_t_cfg_ep_intr_off = 47U,   /**< EP3 IN bEndpointAddress (45 + 2).      */
  k_t_cfg_if1_class   = 57U,   /**< IF1 bInterfaceClass (52 + 5).          */
  k_t_cfg_ep_out_off  = 63U,   /**< EP2 OUT bEndpointAddress (61 + 2).     */
  k_t_cfg_ep_in_off   = 70U,   /**< EP1 IN bEndpointAddress (68 + 2).      */
  k_t_expect_dev_len  = 18U,   /**< DEVICE descriptor byte length.         */
  k_t_expect_cfg_len  = 75U,   /**< CONFIGURATION descriptor byte length.  */
  k_t_expect_numif    = 2U,    /**< Two interfaces (CDC Control + Data).   */
  k_t_class_cdc       = 0x02U, /**< CDC Communications interface class.    */
  k_t_class_cdc_data  = 0x0AU, /**< CDC Data interface class.              */
  k_t_ep_intr_in      = 0x83U, /**< EP3 IN interrupt endpoint address.     */
  k_t_ep_bulk_out     = 0x02U, /**< EP2 OUT bulk endpoint address.         */
  k_t_ep_bulk_in      = 0x81U, /**< EP1 IN bulk endpoint address.          */
} test_cdc_desc_t;

/** @brief Sample line-coding and wLength constants. */
typedef enum : uint32_t {
  k_t_wlen_probe       = 8U,      /**< Initial DEVICE descriptor probe length. */
  k_t_wlen_big         = 255U,    /**< Host wLength exceeding descriptor size. */
  k_t_wlen_exact       = 4U,      /**< Equal-length clamp test value.          */
  k_t_baud_default     = 9600U,   /**< Default CDC baud rate.                  */
  k_t_baud_115200      = 115200U, /**< Sample non-default baud rate.           */
  k_t_baud_115200_b0   = 0x00U,   /**< Byte 0 of 115200 LE.                    */
  k_t_baud_115200_b1   = 0xC2U,   /**< Byte 1 of 115200 LE.                    */
  k_t_baud_115200_b2   = 0x01U,   /**< Byte 2 of 115200 LE.                    */
  k_t_baud_115200_b3   = 0x00U,   /**< Byte 3 of 115200 LE.                    */
  k_t_stop_bits_2      = 2U,      /**< Two stop bits encoding.                 */
  k_t_parity_even      = 2U,      /**< Even parity encoding.                   */
  k_t_data_bits_8      = 8U,      /**< Eight data bits encoding.               */
  k_t_echo_payload_len = 8U,      /**< Sample bulk echo payload length.        */
} test_cdc_vals_t;

/** @brief Pin map matching EK-RA8D2 USB-FS receptacle (J11). */
static const ra8_port_pin_t k_test_cdc_pin_vbus =
  (ra8_port_pin_t)(((uint16_t)k_ra8_port_4 << k_t_pin_port_shift) | (uint16_t)k_ra8_pin_7);
static const ra8_port_pin_t k_test_cdc_pin_vbusen =
  (ra8_port_pin_t)(((uint16_t)k_ra8_port_5 << k_t_pin_port_shift) | (uint16_t)k_ra8_pin_0);
static const ra8_port_pin_t k_test_cdc_pin_dp =
  (ra8_port_pin_t)(((uint16_t)k_ra8_port_8 << k_t_pin_port_shift) | (uint16_t)k_ra8_pin_14);
static const ra8_port_pin_t k_test_cdc_pin_dm =
  (ra8_port_pin_t)(((uint16_t)k_ra8_port_8 << k_t_pin_port_shift) | (uint16_t)k_ra8_pin_15);

/* =============================================================================
 * Helpers
 * =============================================================================
 */

/**
 * @brief Reset fake MMIO, pin validator, MSTP, and ``ra8_usb_cdc`` state.
 * @pre Single-threaded host test process.
 * @post All mocked peripherals and CDC singleton state are clean.
 */
RA8_INTERNAL static void internal_reset_world(void)
{
  ra8_fake_mmap_reset();
  ra8_pin_validator_reset();
  (void)ra8_mstp_init();
  (void)ra8_usb_cdc_deinit();
}

/**
 * @brief Build a SETUP envelope from its four active fields.
 *
 * @param[in] bm   bmRequestType.
 * @param[in] req  bRequest.
 * @param[in] wval wValue.
 * @param[in] wlen wLength.
 * @return Populated ::ra8_usb_setup_t.
 * @pre None.
 * @post Pure helper; no state mutated.
 */
RA8_INTERNAL static ra8_usb_setup_t
internal_make_setup(uint8_t bm, uint8_t req, uint16_t wval, uint16_t wlen)
{
  ra8_usb_setup_t s = {};
  s.bm_request_type = bm;
  s.b_request       = req;
  s.w_value         = wval;
  s.w_index         = 0U;
  s.w_length        = wlen;
  return s;
}

/**
 * @brief Pack a GET_DESCRIPTOR ``wValue`` from descriptor type and index.
 *
 * @param[in] desc_type Descriptor type (high byte).
 * @param[in] desc_idx  Descriptor index (low byte).
 * @return Encoded ``wValue``.
 * @pre None.
 * @post Pure helper; no state mutated.
 */
RA8_INTERNAL static uint16_t internal_desc_wval(uint8_t desc_type, uint8_t desc_idx)
{
  return (uint16_t)(((uint16_t)desc_type << (uint8_t)k_cdc_ch9_desc_type_shift) |
                    (uint16_t)desc_idx);
}

/* =============================================================================
 * Chapter-9 router + descriptor + codec tests
 * =============================================================================
 */

/**
 * @test test_ch9_route_standard
 * @brief Verify GET_DESCRIPTOR (DEVICE/CONFIG/STRING 0..3/unknown), SET_ADDRESS,
 *        SET_CONFIGURATION, and unsupported standard requests.
 *
 * @par MC/DC:
 * Exercises every switch arm in ``cdc_ch9_route_standard``,
 * ``cdc_ch9_route_get_descriptor``, and ``cdc_ch9_route_string`` including
 * default STALL paths.
 */
RA8_INTERNAL static void internal_test_ch9_route_standard(void)
{
  TEST_BEGIN("usb_cdc_echo ch9: standard SETUP routing");
  ra8_usb_setup_t s;

  s = internal_make_setup(k_t_bm_std_in,
                          k_cdc_ch9_std_get_descriptor,
                          internal_desc_wval(k_cdc_ch9_dt_device, 0U),
                          (uint16_t)k_t_wlen_probe);
  TEST_ASSERT_EQ(k_cdc_ch9_action_get_device_desc, cdc_ch9_route_setup(&s));

  s = internal_make_setup(k_t_bm_std_in,
                          k_cdc_ch9_std_get_descriptor,
                          internal_desc_wval(k_cdc_ch9_dt_config, 0U),
                          (uint16_t)k_t_wlen_big);
  TEST_ASSERT_EQ(k_cdc_ch9_action_get_config_desc, cdc_ch9_route_setup(&s));

  s = internal_make_setup(k_t_bm_std_in,
                          k_cdc_ch9_std_get_descriptor,
                          internal_desc_wval(k_cdc_ch9_dt_string, k_cdc_ch9_str_langid),
                          (uint16_t)k_t_wlen_big);
  TEST_ASSERT_EQ(k_cdc_ch9_action_get_string_langid, cdc_ch9_route_setup(&s));

  s = internal_make_setup(k_t_bm_std_in,
                          k_cdc_ch9_std_get_descriptor,
                          internal_desc_wval(k_cdc_ch9_dt_string, k_cdc_ch9_str_manufacturer),
                          (uint16_t)k_t_wlen_big);
  TEST_ASSERT_EQ(k_cdc_ch9_action_get_string_mfg, cdc_ch9_route_setup(&s));

  s = internal_make_setup(k_t_bm_std_in,
                          k_cdc_ch9_std_get_descriptor,
                          internal_desc_wval(k_cdc_ch9_dt_string, k_cdc_ch9_str_product),
                          (uint16_t)k_t_wlen_big);
  TEST_ASSERT_EQ(k_cdc_ch9_action_get_string_prod, cdc_ch9_route_setup(&s));

  s = internal_make_setup(k_t_bm_std_in,
                          k_cdc_ch9_std_get_descriptor,
                          internal_desc_wval(k_cdc_ch9_dt_string, k_cdc_ch9_str_serial),
                          (uint16_t)k_t_wlen_big);
  TEST_ASSERT_EQ(k_cdc_ch9_action_get_string_serial, cdc_ch9_route_setup(&s));

  s = internal_make_setup(k_t_bm_std_in,
                          k_cdc_ch9_std_get_descriptor,
                          internal_desc_wval(k_cdc_ch9_dt_string, k_t_str_idx_unknown),
                          (uint16_t)k_t_wlen_big);
  TEST_ASSERT_EQ(k_cdc_ch9_action_stall, cdc_ch9_route_setup(&s));

  s = internal_make_setup(k_t_bm_std_in,
                          k_cdc_ch9_std_get_descriptor,
                          internal_desc_wval(k_t_dt_unknown_hi, 0U),
                          (uint16_t)k_t_wlen_big);
  TEST_ASSERT_EQ(k_cdc_ch9_action_stall, cdc_ch9_route_setup(&s));

  s = internal_make_setup(k_t_bm_std_out, k_cdc_ch9_std_set_address, k_t_assigned_addr, 0U);
  TEST_ASSERT_EQ(k_cdc_ch9_action_set_address, cdc_ch9_route_setup(&s));

  s = internal_make_setup(k_t_bm_std_out, k_cdc_ch9_std_set_configuration, 1U, 0U);
  TEST_ASSERT_EQ(k_cdc_ch9_action_set_configuration, cdc_ch9_route_setup(&s));

  s = internal_make_setup(k_t_bm_std_iface, k_t_req_set_iface, 0U, 0U);
  TEST_ASSERT_EQ(k_cdc_ch9_action_stall, cdc_ch9_route_setup(&s));
  TEST_END("usb_cdc_echo ch9: standard SETUP routing");
}

/**
 * @test test_ch9_route_type
 * @brief Request-type routing: class / vendor / reserved / NULL.
 *
 * @par MC/DC:
 * Covers the ``setup == nullptr`` guard and all switch arms on
 * ``bm_request_type & k_cdc_ch9_bm_type_mask``.
 */
RA8_INTERNAL static void internal_test_ch9_route_type(void)
{
  TEST_BEGIN("usb_cdc_echo ch9: class/vendor/reserved/NULL routing");
  ra8_usb_setup_t s;

  s = internal_make_setup(k_t_bm_class_out, k_ra8_cdc_req_set_control_line_state, 0U, 0U);
  TEST_ASSERT_EQ(k_cdc_ch9_action_cdc_class, cdc_ch9_route_setup(&s));

  s = internal_make_setup(k_t_bm_class_in,
                          k_ra8_cdc_req_get_line_coding,
                          0U,
                          (uint16_t)k_cdc_ch9_line_coding_bytes);
  TEST_ASSERT_EQ(k_cdc_ch9_action_cdc_class, cdc_ch9_route_setup(&s));

  s = internal_make_setup(k_t_bm_vendor_in, 0x01U, 0U, 0U);
  TEST_ASSERT_EQ(k_cdc_ch9_action_stall, cdc_ch9_route_setup(&s));

  s = internal_make_setup(k_t_bm_reserved, 0x00U, 0U, 0U);
  TEST_ASSERT_EQ(k_cdc_ch9_action_stall, cdc_ch9_route_setup(&s));

  TEST_ASSERT_EQ(k_cdc_ch9_action_stall, cdc_ch9_route_setup(nullptr));
  TEST_END("usb_cdc_echo ch9: class/vendor/reserved/NULL routing");
}

/**
 * @test test_ch9_descriptor_accessor
 * @brief Descriptor lookup for every table plus NULL-guard MC/DC.
 *
 * @par MC/DC:
 * Decision: ``(out_desc == nullptr) || (out_len == nullptr)`` (2 conditions, N+1=3):
 * - V1: both non-NULL             -> false (returns table).
 * - V2: out_desc NULL, out_len ok -> true  (returns false).
 * - V3: out_desc ok, out_len NULL -> true  (returns false).
 */
RA8_INTERNAL static void internal_test_ch9_descriptor_accessor(void)
{
  TEST_BEGIN("usb_cdc_echo ch9: descriptor accessor + NULL guard MC/DC");
  const uint8_t* p   = nullptr;
  uint16_t       len = 0U;

  TEST_ASSERT_EQ(true, cdc_ch9_descriptor(k_cdc_ch9_action_get_device_desc, &p, &len));
  TEST_ASSERT_NOT_NULL(p);
  TEST_ASSERT_EQ(k_t_expect_dev_len, len);

  TEST_ASSERT_EQ(true, cdc_ch9_descriptor(k_cdc_ch9_action_get_config_desc, &p, &len));
  TEST_ASSERT_EQ(k_t_expect_cfg_len, len);

  TEST_ASSERT_EQ(true, cdc_ch9_descriptor(k_cdc_ch9_action_get_string_langid, &p, &len));
  TEST_ASSERT_EQ(len, p[k_t_desc_len_off]);
  TEST_ASSERT_EQ(k_cdc_ch9_dt_string, p[k_t_desc_type_off]);

  TEST_ASSERT_EQ(true, cdc_ch9_descriptor(k_cdc_ch9_action_get_string_mfg, &p, &len));
  TEST_ASSERT_EQ(len, p[k_t_desc_len_off]);
  TEST_ASSERT_EQ(k_cdc_ch9_dt_string, p[k_t_desc_type_off]);

  TEST_ASSERT_EQ(true, cdc_ch9_descriptor(k_cdc_ch9_action_get_string_prod, &p, &len));
  TEST_ASSERT_EQ(len, p[k_t_desc_len_off]);
  TEST_ASSERT_EQ(k_cdc_ch9_dt_string, p[k_t_desc_type_off]);

  TEST_ASSERT_EQ(true, cdc_ch9_descriptor(k_cdc_ch9_action_get_string_serial, &p, &len));
  TEST_ASSERT_EQ(len, p[k_t_desc_len_off]);
  TEST_ASSERT_EQ(k_cdc_ch9_dt_string, p[k_t_desc_type_off]);

  TEST_ASSERT_EQ(false, cdc_ch9_descriptor(k_cdc_ch9_action_set_address, &p, &len));
  TEST_ASSERT_EQ(false, cdc_ch9_descriptor(k_cdc_ch9_action_get_device_desc, nullptr, &len));
  TEST_ASSERT_EQ(false, cdc_ch9_descriptor(k_cdc_ch9_action_get_device_desc, &p, nullptr));
  TEST_END("usb_cdc_echo ch9: descriptor accessor + NULL guard MC/DC");
}

/**
 * @test test_ch9_descriptor_consistency
 * @brief Verify CONFIG wTotalLength, CDC interfaces, and endpoint addresses.
 *
 * @par MC/DC:
 * No compound decision varied here; validates static CDC descriptor invariants
 * against ``ra8_usb_cdc.h`` pipe/endpoint assignments.
 */
RA8_INTERNAL static void internal_test_ch9_descriptor_consistency(void)
{
  TEST_BEGIN("usb_cdc_echo ch9: CDC descriptor consistency");
  const uint8_t* cfg = nullptr;
  uint16_t       len = 0U;
  TEST_ASSERT_EQ(true, cdc_ch9_descriptor(k_cdc_ch9_action_get_config_desc, &cfg, &len));

  const uint16_t total =
    (uint16_t)((uint16_t)cfg[k_t_cfg_total_lo] |
               (uint16_t)((uint16_t)cfg[k_t_cfg_total_hi] << (uint8_t)k_cdc_ch9_desc_type_shift));
  TEST_ASSERT_EQ(len, total);
  TEST_ASSERT_EQ(k_t_expect_numif, cfg[k_t_cfg_numif]);
  TEST_ASSERT_EQ(k_t_class_cdc, cfg[k_t_cfg_if0_class]);
  TEST_ASSERT_EQ(k_t_ep_intr_in, cfg[k_t_cfg_ep_intr_off]);
  TEST_ASSERT_EQ(k_t_class_cdc_data, cfg[k_t_cfg_if1_class]);
  TEST_ASSERT_EQ(k_t_ep_bulk_out, cfg[k_t_cfg_ep_out_off]);
  TEST_ASSERT_EQ(k_t_ep_bulk_in, cfg[k_t_cfg_ep_in_off]);
  TEST_END("usb_cdc_echo ch9: CDC descriptor consistency");
}

/**
 * @test test_ch9_clamp_and_line_coding_mcdc
 * @brief Cover ``cdc_ch9_clamp_len`` bounds and ``cdc_ch9_encode_line_coding`` MC/DC.
 *
 * @par MC/DC:
 * Decision 1 (``cdc_ch9_clamp_len``): ``available < requested`` -> true (<),
 * false (>), false (==).
 * Decision 2 (``cdc_ch9_encode_line_coding``):
 * ``(coding == nullptr) || (out_buf == nullptr) || (out_cap < 7)`` (3 conditions, N+1=4):
 * - V1: valid coding, valid buf, cap=7 -> false (encodes 7 LE bytes).
 * - V2: NULL coding, valid buf, cap=7  -> true  (varies C1 only).
 * - V3: valid coding, NULL buf, cap=7  -> true  (varies C2 only).
 * - V4: valid coding, valid buf, cap=6 -> true  (varies C3 only).
 */
RA8_INTERNAL static void internal_test_ch9_clamp_and_line_coding_mcdc(void)
{
  TEST_BEGIN("usb_cdc_echo ch9: clamp_len + encode_line_coding MC/DC");
  TEST_ASSERT_EQ(k_t_wlen_probe,
                 cdc_ch9_clamp_len((uint16_t)k_t_wlen_probe, (uint16_t)k_t_wlen_big));
  TEST_ASSERT_EQ(k_t_wlen_probe,
                 cdc_ch9_clamp_len((uint16_t)k_t_expect_cfg_len, (uint16_t)k_t_wlen_probe));
  TEST_ASSERT_EQ(k_t_wlen_exact,
                 cdc_ch9_clamp_len((uint16_t)k_t_wlen_exact, (uint16_t)k_t_wlen_exact));

  const ra8_usb_cdc_line_coding_t coding = {
    .dte_rate    = (uint32_t)k_t_baud_115200,
    .char_format = (uint8_t)k_t_stop_bits_2,
    .parity_type = (uint8_t)k_t_parity_even,
    .data_bits   = (uint8_t)k_t_data_bits_8,
  };
  uint8_t wire[k_cdc_ch9_line_coding_bytes] = {};
  TEST_ASSERT_EQ(true, cdc_ch9_encode_line_coding(&coding, wire, (uint16_t)sizeof(wire)));
  TEST_ASSERT_EQ(k_t_baud_115200_b0, wire[k_cdc_ch9_idx_baud_b0]);
  TEST_ASSERT_EQ(k_t_baud_115200_b1, wire[k_cdc_ch9_idx_baud_b1]);
  TEST_ASSERT_EQ(k_t_baud_115200_b2, wire[k_cdc_ch9_idx_baud_b2]);
  TEST_ASSERT_EQ(k_t_baud_115200_b3, wire[k_cdc_ch9_idx_baud_b3]);
  TEST_ASSERT_EQ(k_t_stop_bits_2, wire[k_cdc_ch9_idx_char_format]);
  TEST_ASSERT_EQ(k_t_parity_even, wire[k_cdc_ch9_idx_parity_type]);
  TEST_ASSERT_EQ(k_t_data_bits_8, wire[k_cdc_ch9_idx_data_bits]);

  TEST_ASSERT_EQ(false, cdc_ch9_encode_line_coding(nullptr, wire, (uint16_t)sizeof(wire)));
  TEST_ASSERT_EQ(false, cdc_ch9_encode_line_coding(&coding, nullptr, (uint16_t)sizeof(wire)));
  TEST_ASSERT_EQ(false, cdc_ch9_encode_line_coding(&coding, wire, (uint16_t)(sizeof(wire) - 1U)));
  TEST_END("usb_cdc_echo ch9: clamp_len + encode_line_coding MC/DC");
}

/* =============================================================================
 * Native ra8_usb_cdc + board bring-up integration tests
 * =============================================================================
 */

/**
 * @test test_cdc_pfs_routes_four_usbfs_pins
 * @brief Verify USB-FS pin routing and out-of-range port rejection.
 *
 * @par MC/DC:
 * Covers valid routing of all four USB-FS pins plus invalid-port rejection.
 */
RA8_INTERNAL static void internal_test_cdc_pfs_routes_four_usbfs_pins(void)
{
  internal_reset_world();
  TEST_BEGIN("usb_cdc_echo: PFS routes VBUS/VBUSEN/D+/D- and rejects bad port");
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_pfs_route_peripheral(k_test_cdc_pin_vbus, k_ra8_psel_usb_fs, "test.vbus"));
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_pfs_route_peripheral(k_test_cdc_pin_vbusen, k_ra8_psel_usb_fs, "test.vbusen"));
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_pfs_route_peripheral(k_test_cdc_pin_dp, k_ra8_psel_usb_fs, "test.dp"));
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_pfs_route_peripheral(k_test_cdc_pin_dm, k_ra8_psel_usb_fs, "test.dm"));
  const ra8_port_pin_t bad_pin =
    (ra8_port_pin_t)(((uint16_t)k_t_bad_port << k_t_pin_port_shift) | (uint16_t)k_ra8_pin_0);
  TEST_ASSERT(ra8_pfs_route_peripheral(bad_pin, k_ra8_psel_usb_fs, "test.bad") != k_ra8_ok);
  TEST_END("usb_cdc_echo: PFS routes VBUS/VBUSEN/D+/D- and rejects bad port");
}

/**
 * @test test_cdc_native_bringup_and_class_flow
 * @brief Exercise LED1 + ``ra8_usb_cdc_init`` + attach/detach + class SETUP + recv/send.
 *
 * @par MC/DC:
 * Exercises the native ``ra8_usb_cdc`` lifecycle, D+ pull-up state transitions,
 * CDC SETUP dispatch, empty-pipe recv, and invalid-arg send rejection.
 */
RA8_INTERNAL static void internal_test_cdc_native_bringup_and_class_flow(void)
{
  internal_reset_world();
  TEST_BEGIN("usb_cdc_echo: native ra8_usb_cdc bring-up + class + echo guards");
  TEST_ASSERT_EQ(k_ra8_ok, ra8_board_led_init(k_ra8_board_led1));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_usb_cdc_init(k_ra8_usb_speed_fs));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_usb_cdc_attach(true));

  volatile r_usb_regs_t* reg   = ra8_usb_fs();
  const uint16_t         dpbit = (uint16_t)(1U << k_ra8_syscfg_bit_dprpu);
  TEST_ASSERT((reg->SYSCFG & dpbit) != 0U);

  const ra8_usb_setup_t dtr_setup =
    internal_make_setup(k_t_bm_class_out,
                        k_ra8_cdc_req_set_control_line_state,
                        (uint16_t)(k_ra8_cdc_line_state_dtr | k_ra8_cdc_line_state_rts),
                        0U);
  TEST_ASSERT_EQ(k_ra8_ok, ra8_usb_cdc_handle_setup(&dtr_setup));
  bool dtr = false;
  bool rts = false;
  TEST_ASSERT_EQ(k_ra8_ok, ra8_usb_cdc_get_line_state(&dtr, &rts));
  TEST_ASSERT(dtr);
  TEST_ASSERT(rts);

  ra8_usb_cdc_line_coding_t coding = {};
  TEST_ASSERT_EQ(k_ra8_ok, ra8_usb_cdc_get_line_coding(&coding));
  TEST_ASSERT_EQ(k_t_baud_default, coding.dte_rate);
  uint8_t wire[k_cdc_ch9_line_coding_bytes] = {};
  TEST_ASSERT_EQ(true, cdc_ch9_encode_line_coding(&coding, wire, (uint16_t)sizeof(wire)));

  uint8_t  buf[k_t_echo_payload_len] = {};
  uint16_t rx_len                    = (uint16_t)sizeof(buf);
  TEST_ASSERT_EQ(k_ra8_err_no_data, ra8_usb_cdc_recv(buf, &rx_len));
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_usb_cdc_send(nullptr, (uint16_t)k_t_echo_payload_len));

  TEST_ASSERT_EQ(k_ra8_ok, ra8_usb_cdc_attach(false));
  TEST_ASSERT_EQ(0U, (reg->SYSCFG & dpbit));
  TEST_END("usb_cdc_echo: native ra8_usb_cdc bring-up + class + echo guards");
}

int main(void)
{
  internal_test_ch9_route_standard();
  internal_test_ch9_route_type();
  internal_test_ch9_descriptor_accessor();
  internal_test_ch9_descriptor_consistency();
  internal_test_ch9_clamp_and_line_coding_mcdc();
  internal_test_cdc_pfs_routes_four_usbfs_pins();
  internal_test_cdc_native_bringup_and_class_flow();
  return 0;
}
