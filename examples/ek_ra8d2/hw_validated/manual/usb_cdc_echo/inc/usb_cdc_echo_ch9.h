/**
 * @file examples/ek_ra8d2/hw_validated/manual/usb_cdc_echo/inc/usb_cdc_echo_ch9.h
 * @brief Chapter-9 SETUP router, CDC-ACM descriptors, and line-coding codec
 *
 * @par Tag
 * [Ring 6 / APP] {World: NS}
 *
 * @details
 * The pure, hardware-free heart of the ``usb_cdc_echo`` example. The native
 * ``ra8_usb`` device driver and ``ra8_usb_cdc`` class layer do not embed a
 * USB chapter-9 responder -- they expect the application to answer standard
 * GET_DESCRIPTOR / SET_ADDRESS / SET_CONFIGURATION requests on EP0 and route
 * CDC class SETUP packets into ``ra8_usb_cdc_handle_setup``. This header-only
 * module factors the chapter-9 decision logic, CDC-ACM descriptor tables, and
 * 7-byte line-coding wire encoder out of ``main.c`` so both firmware and host
 * unit tests compile the exact same code with full MC/DC coverage:
 *
 *  - ::cdc_ch9_route_setup classifies an incoming 8-byte SETUP envelope into a
 *    ::cdc_ch9_action_t.
 *  - ::cdc_ch9_descriptor hands back the byte table + length for a descriptor
 *    action (DEVICE, CONFIGURATION, or STRING 0..3).
 *  - ::cdc_ch9_clamp_len applies the host's ``wLength`` ceiling.
 *  - ::cdc_ch9_encode_line_coding serializes ::ra8_usb_cdc_line_coding_t into
 *    the 7-byte little-endian wire payload for GET_LINE_CODING.
 *
 * The configuration advertises one CDC ACM function via an Interface
 * Association Descriptor (IAD) matching the pipes ``ra8_usb_cdc_init`` opens:
 *
 *  - IF0: CDC Communications (0x02/0x02/0x01) + Header/CallMgmt/ACM/Union
 *    functional descriptors + interrupt-IN EP3 (0x83, 8-byte MPS).
 *  - IF1: CDC Data (0x0A/0x00/0x00) + bulk-OUT EP2 (0x02, 64-byte MPS) and
 *    bulk-IN EP1 (0x81, 64-byte MPS).
 *
 * Reference: USB 2.0 sec 9.4 "Standard Device Requests", sec 9.6 "Standard
 * USB Descriptor Definitions"; USB CDC 1.20 sec 5 + PSTN 1.20 sec 6.3.
 *
 * @author Brighton Sikarskie
 * @date 2026-12-11
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#pragma once

#ifdef __cplusplus
extern "C" {
#endif

#include <stdint.h>

#include "ra8_usb.h"
#include "ra8_usb_cdc.h"

/* =============================================================================
 * SETUP-envelope field constants (USB 2.0 sec 9.3 "USB Device Requests")
 * =============================================================================
 */

/**
 * @enum cdc_ch9_req_field_t
 * @brief Masks, values, and shifts used to decode a SETUP envelope.
 *
 * @details Per USB 2.0 sec 9.3 Table 9-2: bits 6:5 of ``bmRequestType`` carry
 * the request type (standard / class / vendor) and bits 4:0 carry the
 * recipient. For GET_DESCRIPTOR, ``wValue`` high byte carries the descriptor
 * type and low byte carries the descriptor index.
 *
 * @see cdc_ch9_route_setup
 */
typedef enum : uint8_t {
  k_cdc_ch9_bm_type_mask     = 0x60U, /**< Request-type field, bits 6:5.     */
  k_cdc_ch9_bm_type_standard = 0x00U, /**< Standard USB 2.0 request.         */
  k_cdc_ch9_bm_type_class    = 0x20U, /**< Class-specific request (CDC ACM). */
  k_cdc_ch9_desc_type_shift  = 8U,    /**< Shift to extract descriptor type. */
  k_cdc_ch9_desc_idx_mask    = 0xFFU, /**< Mask to extract descriptor index. */
} cdc_ch9_req_field_t;

/**
 * @enum cdc_ch9_std_request_t
 * @brief Standard ``bRequest`` codes this device answers (USB 2.0 Table 9-4).
 *
 * @details Covers the three standard requests required for USB 2.0
 * enumeration of a single-configuration CDC ACM device; all other standard
 * requests STALL EP0.
 */
typedef enum : uint8_t {
  k_cdc_ch9_std_set_address       = 0x05U, /**< SET_ADDRESS.       */
  k_cdc_ch9_std_get_descriptor    = 0x06U, /**< GET_DESCRIPTOR.    */
  k_cdc_ch9_std_set_configuration = 0x09U, /**< SET_CONFIGURATION. */
} cdc_ch9_std_request_t;

/**
 * @enum cdc_ch9_desc_type_t
 * @brief ``bDescriptorType`` values carried in GET_DESCRIPTOR ``wValue`` high byte.
 */
typedef enum : uint8_t {
  k_cdc_ch9_dt_device = 0x01U, /**< DEVICE descriptor.        */
  k_cdc_ch9_dt_config = 0x02U, /**< CONFIGURATION descriptor. */
  k_cdc_ch9_dt_string = 0x03U, /**< STRING descriptor.        */
} cdc_ch9_desc_type_t;

/**
 * @enum cdc_ch9_string_idx_t
 * @brief String descriptor indices advertised in the DEVICE descriptor.
 */
typedef enum : uint8_t {
  k_cdc_ch9_str_langid       = 0U, /**< Index 0: supported LANGID list. */
  k_cdc_ch9_str_manufacturer = 1U, /**< Index 1: manufacturer string.   */
  k_cdc_ch9_str_product      = 2U, /**< Index 2: product string.        */
  k_cdc_ch9_str_serial       = 3U, /**< Index 3: serial-number string.  */
} cdc_ch9_string_idx_t;

/**
 * @enum cdc_ch9_coding_wire_t
 * @brief Offsets, shifts, and masks for the 7-byte CDC line-coding structure.
 *
 * @details Matches USB CDC PSTN 1.20 Table 17 ("Line Coding Structure"):
 * bytes 0..3 carry ``dwDTERate`` little-endian, byte 4 ``bCharFormat``,
 * byte 5 ``bParityType``, byte 6 ``bDataBits``.
 */
typedef enum : uint8_t {
  k_cdc_ch9_line_coding_bytes = 7U,    /**< Wire length of Line Coding struct. */
  k_cdc_ch9_baud_shift_b1     = 8U,    /**< Bit shift for dwDTERate byte 1.    */
  k_cdc_ch9_baud_shift_b2     = 16U,   /**< Bit shift for dwDTERate byte 2.    */
  k_cdc_ch9_baud_shift_b3     = 24U,   /**< Bit shift for dwDTERate byte 3.    */
  k_cdc_ch9_byte_mask         = 0xFFU, /**< Low-byte extraction mask.          */
  k_cdc_ch9_idx_baud_b0       = 0U,    /**< Offset of dwDTERate LSB.           */
  k_cdc_ch9_idx_baud_b1       = 1U,    /**< Offset of dwDTERate byte 1.        */
  k_cdc_ch9_idx_baud_b2       = 2U,    /**< Offset of dwDTERate byte 2.        */
  k_cdc_ch9_idx_baud_b3       = 3U,    /**< Offset of dwDTERate MSB.           */
  k_cdc_ch9_idx_char_format   = 4U,    /**< Offset of bCharFormat (stop bits). */
  k_cdc_ch9_idx_parity_type   = 5U,    /**< Offset of bParityType.             */
  k_cdc_ch9_idx_data_bits     = 6U,    /**< Offset of bDataBits.               */
} cdc_ch9_coding_wire_t;

/* =============================================================================
 * Router action
 * =============================================================================
 */

/**
 * @enum cdc_ch9_action_t
 * @brief The decision ::cdc_ch9_route_setup produces for a SETUP envelope.
 *
 * @details Each enumerator directs ``main.c`` on which EP0 side effect to run:
 * stage a specific descriptor, latch an address, activate configuration,
 * delegate to ``ra8_usb_cdc_handle_setup``, or STALL EP0.
 *
 * @see cdc_ch9_route_setup
 * @see cdc_ch9_descriptor
 */
typedef enum : uint8_t {
  k_cdc_ch9_action_stall             = 0U, /**< Unsupported: STALL EP0.                */
  k_cdc_ch9_action_get_device_desc   = 1U, /**< Stage the DEVICE descriptor.           */
  k_cdc_ch9_action_get_config_desc   = 2U, /**< Stage the CONFIGURATION descriptor.    */
  k_cdc_ch9_action_get_string_langid = 3U, /**< Stage STRING index 0 (LANGID).         */
  k_cdc_ch9_action_get_string_mfg    = 4U, /**< Stage STRING index 1 (manufacturer).   */
  k_cdc_ch9_action_get_string_prod   = 5U, /**< Stage STRING index 2 (product).        */
  k_cdc_ch9_action_get_string_serial = 6U, /**< Stage STRING index 3 (serial number).  */
  k_cdc_ch9_action_set_address       = 7U, /**< SET_ADDRESS: latch USBADDR and ACK.    */
  k_cdc_ch9_action_set_configuration = 8U, /**< SET_CONFIGURATION: ACK + arm bulk OUT. */
  k_cdc_ch9_action_cdc_class         = 9U, /**< Route to the ra8_usb_cdc class layer.  */
} cdc_ch9_action_t;

/* =============================================================================
 * Descriptor tables (USB 2.0 sec 9.6 + USB CDC 1.20 sec 5)
 * =============================================================================
 */

/**
 * @var g_cdc_ch9_device_desc
 * @brief 18-byte DEVICE descriptor for the native CDC ACM echo device.
 * @details Miscellaneous / IAD class (0xEF/0x02/0x01), 64-byte EP0, VID 0x1209
 *          (pid.codes test range), PID 0x000A, string indices 1..3, 1 config.
 * @note Read-only wire-format constant.
 * @since 0.1.0
 */
static const uint8_t g_cdc_ch9_device_desc[] = {
  0x12U, /* bLength = 18             */
  0x01U, /* bDescriptorType = DEVICE */
  0x00U,
  0x02U, /* bcdUSB = 2.00                  */
  0xEFU, /* bDeviceClass = Miscellaneous   */
  0x02U, /* bDeviceSubClass = Common Class */
  0x01U, /* bDeviceProtocol = IAD          */
  0x40U, /* bMaxPacketSize0 = 64           */
  0x09U,
  0x12U, /* idVendor = 0x1209 (pid.codes) */
  0x0AU,
  0x00U, /* idProduct = 0x000A */
  0x00U,
  0x01U, /* bcdDevice = 1.00       */
  0x01U, /* iManufacturer = 1      */
  0x02U, /* iProduct = 2           */
  0x03U, /* iSerialNumber = 3      */
  0x01U, /* bNumConfigurations = 1 */
};

/**
 * @var g_cdc_ch9_config_desc
 * @brief 75-byte CONFIGURATION descriptor: IAD + CDC Control (IF0) + Data (IF1).
 * @details wTotalLength = 0x004B (75 bytes). Endpoints match ``ra8_usb_cdc``:
 *          EP3 IN (0x83, 8B interrupt notification on PIPE6), EP2 OUT (0x02,
 *          64B bulk on PIPE2), EP1 IN (0x81, 64B bulk on PIPE1).
 * @note Read-only wire-format constant.
 * @since 0.1.0
 */
static const uint8_t g_cdc_ch9_config_desc[] = {
  /* Configuration descriptor (USB 2.0 sec 9.6.3) -- 9 bytes. */
  0x09U, /* bLength                         */
  0x02U, /* bDescriptorType = CONFIGURATION */
  0x4BU,
  0x00U, /* wTotalLength = 75          */
  0x02U, /* bNumInterfaces = 2         */
  0x01U, /* bConfigurationValue = 1    */
  0x00U, /* iConfiguration = 0         */
  0x80U, /* bmAttributes = bus-powered */
  0x32U, /* bMaxPower = 100 mA         */
  /* Interface Association Descriptor (USB ECN IAD) -- 8 bytes. */
  0x08U, /* bLength                         */
  0x0BU, /* bDescriptorType = IAD           */
  0x00U, /* bFirstInterface = 0             */
  0x02U, /* bInterfaceCount = 2             */
  0x02U, /* bFunctionClass = CDC            */
  0x02U, /* bFunctionSubClass = ACM         */
  0x01U, /* bFunctionProtocol = AT commands */
  0x00U, /* iFunction = 0                   */
  /* IF0: CDC Communications Interface -- 9 bytes. */
  0x09U, /* bLength                          */
  0x04U, /* bDescriptorType = INTERFACE      */
  0x00U, /* bInterfaceNumber = 0             */
  0x00U, /* bAlternateSetting = 0            */
  0x01U, /* bNumEndpoints = 1                */
  0x02U, /* bInterfaceClass = CDC            */
  0x02U, /* bInterfaceSubClass = ACM         */
  0x01U, /* bInterfaceProtocol = AT commands */
  0x00U, /* iInterface = 0                   */
  /* CDC Header Functional Descriptor -- 5 bytes. */
  0x05U, /* bFunctionLength                */
  0x24U, /* bDescriptorType = CS_INTERFACE */
  0x00U, /* bDescriptorSubType = Header    */
  0x20U,
  0x01U, /* bcdCDC = 1.20 */
  /* CDC Call Management Functional Descriptor -- 5 bytes. */
  0x05U, /* bFunctionLength                      */
  0x24U, /* bDescriptorType = CS_INTERFACE       */
  0x01U, /* bDescriptorSubType = Call Management */
  0x01U, /* bmCapabilities = handles call mgmt   */
  0x01U, /* bDataInterface = 1                   */
  /* CDC ACM Functional Descriptor -- 4 bytes. */
  0x04U, /* bFunctionLength                      */
  0x24U, /* bDescriptorType = CS_INTERFACE       */
  0x02U, /* bDescriptorSubType = ACM             */
  0x02U, /* bmCapabilities = line coding + state */
  /* CDC Union Functional Descriptor -- 5 bytes. */
  0x05U, /* bFunctionLength                */
  0x24U, /* bDescriptorType = CS_INTERFACE */
  0x06U, /* bDescriptorSubType = Union     */
  0x00U, /* bControlInterface = 0          */
  0x01U, /* bSubordinateInterface0 = 1     */
  /* EP3 IN Interrupt (CDC notification, PIPE6) -- 7 bytes. */
  0x07U, /* bLength                    */
  0x05U, /* bDescriptorType = ENDPOINT */
  0x83U, /* bEndpointAddress = EP3 IN  */
  0x03U, /* bmAttributes = Interrupt   */
  0x08U,
  0x00U, /* wMaxPacketSize = 8 */
  0xFFU, /* bInterval = 255 ms */
  /* IF1: CDC Data Interface -- 9 bytes. */
  0x09U, /* bLength                     */
  0x04U, /* bDescriptorType = INTERFACE */
  0x01U, /* bInterfaceNumber = 1        */
  0x00U, /* bAlternateSetting = 0       */
  0x02U, /* bNumEndpoints = 2           */
  0x0AU, /* bInterfaceClass = CDC Data  */
  0x00U, /* bInterfaceSubClass = 0      */
  0x00U, /* bInterfaceProtocol = 0      */
  0x00U, /* iInterface = 0              */
  /* EP2 OUT Bulk (CDC data OUT, PIPE2) -- 7 bytes. */
  0x07U, /* bLength                    */
  0x05U, /* bDescriptorType = ENDPOINT */
  0x02U, /* bEndpointAddress = EP2 OUT */
  0x02U, /* bmAttributes = Bulk        */
  0x40U,
  0x00U, /* wMaxPacketSize = 64 */
  0x00U, /* bInterval = 0       */
  /* EP1 IN Bulk (CDC data IN, PIPE1) -- 7 bytes. */
  0x07U, /* bLength                    */
  0x05U, /* bDescriptorType = ENDPOINT */
  0x81U, /* bEndpointAddress = EP1 IN  */
  0x02U, /* bmAttributes = Bulk        */
  0x40U,
  0x00U, /* wMaxPacketSize = 64 */
  0x00U, /* bInterval = 0       */
};

/**
 * @var g_cdc_ch9_string0_desc
 * @brief STRING descriptor index 0 -- supported LANGID list (en-US 0x0409).
 * @note Read-only wire-format constant.
 * @since 0.1.0
 */
static const uint8_t g_cdc_ch9_string0_desc[] = {
  0x04U, /* bLength = 4              */
  0x03U, /* bDescriptorType = STRING */
  0x09U,
  0x04U, /* wLANGID[0] = 0x0409 (en-US) */
};

/**
 * @var g_cdc_ch9_string1_desc
 * @brief STRING descriptor index 1 -- UTF-16LE "Brighton Sikarskie".
 * @note Read-only wire-format constant.
 * @since 0.1.0
 */
static const uint8_t g_cdc_ch9_string1_desc[] = {
  0x26U, 0x03U, 'B',   0x00U, 'r',   0x00U, 'i',   0x00U, 'g',   0x00U, 'h',   0x00U, 't',
  0x00U, 'o',   0x00U, 'n',   0x00U, ' ',   0x00U, 'S',   0x00U, 'i',   0x00U, 'k',   0x00U,
  'a',   0x00U, 'r',   0x00U, 's',   0x00U, 'k',   0x00U, 'i',   0x00U, 'e',   0x00U,
};

/**
 * @var g_cdc_ch9_string2_desc
 * @brief STRING descriptor index 2 -- UTF-16LE "EK-RA8D2 CDC Echo!".
 * @note Read-only wire-format constant.
 * @since 0.1.0
 */
static const uint8_t g_cdc_ch9_string2_desc[] = {
  0x26U, 0x03U, 'E',   0x00U, 'K',   0x00U, '-',   0x00U, 'R',   0x00U, 'A',   0x00U, '8',
  0x00U, 'D',   0x00U, '2',   0x00U, ' ',   0x00U, 'C',   0x00U, 'D',   0x00U, 'C',   0x00U,
  ' ',   0x00U, 'E',   0x00U, 'c',   0x00U, 'h',   0x00U, 'o',   0x00U, '!',   0x00U,
};

/**
 * @var g_cdc_ch9_string3_desc
 * @brief STRING descriptor index 3 -- UTF-16LE "00000001".
 * @note Read-only wire-format constant.
 * @since 0.1.0
 */
static const uint8_t g_cdc_ch9_string3_desc[] = {
  0x12U,
  0x03U,
  '0',
  0x00U,
  '0',
  0x00U,
  '0',
  0x00U,
  '0',
  0x00U,
  '0',
  0x00U,
  '0',
  0x00U,
  '0',
  0x00U,
  '1',
  0x00U,
};

/* =============================================================================
 * Router helpers
 * =============================================================================
 */

/**
 * @brief Route a standard GET_DESCRIPTOR(STRING) by its ``wValue`` low byte.
 *
 * @param[in] desc_idx String descriptor index (0..3 supported).
 *
 * @return ::cdc_ch9_action_t Matching string descriptor action or STALL.
 *
 * @pre None.
 * @post No state mutated (pure function).
 *
 * @note Reentrant and thread-safe.
 * @since 0.1.0
 */
static inline cdc_ch9_action_t cdc_ch9_route_string(uint8_t desc_idx)
{
  switch (desc_idx) {
    case (uint8_t)k_cdc_ch9_str_langid:
      return k_cdc_ch9_action_get_string_langid;
    case (uint8_t)k_cdc_ch9_str_manufacturer:
      return k_cdc_ch9_action_get_string_mfg;
    case (uint8_t)k_cdc_ch9_str_product:
      return k_cdc_ch9_action_get_string_prod;
    case (uint8_t)k_cdc_ch9_str_serial:
      return k_cdc_ch9_action_get_string_serial;
    default:
      return k_cdc_ch9_action_stall;
  }
}

/**
 * @brief Route a standard GET_DESCRIPTOR by its ``wValue`` high and low bytes.
 *
 * @param[in] setup Decoded SETUP (non-NULL, standard GET_DESCRIPTOR).
 *
 * @return ::cdc_ch9_action_t The resolved descriptor action, or STALL.
 *
 * @pre @p setup is non-NULL (caller-guaranteed).
 * @pre The request is a standard GET_DESCRIPTOR.
 * @post No state mutated (pure function).
 *
 * @note Reentrant and thread-safe.
 * @since 0.1.0
 */
static inline cdc_ch9_action_t cdc_ch9_route_get_descriptor(const ra8_usb_setup_t* setup)
{
  const uint8_t desc_type = (uint8_t)(setup->w_value >> (uint8_t)k_cdc_ch9_desc_type_shift);
  const uint8_t desc_idx  = (uint8_t)(setup->w_value & (uint8_t)k_cdc_ch9_desc_idx_mask);
  switch (desc_type) {
    case (uint8_t)k_cdc_ch9_dt_device:
      return k_cdc_ch9_action_get_device_desc;
    case (uint8_t)k_cdc_ch9_dt_config:
      return k_cdc_ch9_action_get_config_desc;
    case (uint8_t)k_cdc_ch9_dt_string:
      return cdc_ch9_route_string(desc_idx);
    default:
      return k_cdc_ch9_action_stall;
  }
}

/**
 * @brief Route a standard request by its ``bRequest`` code.
 *
 * @param[in] setup Decoded SETUP (non-NULL, standard request type).
 *
 * @return ::cdc_ch9_action_t The resolved standard action, or STALL.
 *
 * @pre @p setup is non-NULL (caller-guaranteed).
 * @pre The request type is standard.
 * @post No state mutated (pure function).
 *
 * @note Reentrant and thread-safe.
 * @since 0.1.0
 */
static inline cdc_ch9_action_t cdc_ch9_route_standard(const ra8_usb_setup_t* setup)
{
  switch (setup->b_request) {
    case (uint8_t)k_cdc_ch9_std_get_descriptor:
      return cdc_ch9_route_get_descriptor(setup);
    case (uint8_t)k_cdc_ch9_std_set_address:
      return k_cdc_ch9_action_set_address;
    case (uint8_t)k_cdc_ch9_std_set_configuration:
      return k_cdc_ch9_action_set_configuration;
    default:
      return k_cdc_ch9_action_stall;
  }
}

/* =============================================================================
 * Public router, descriptor accessor, and line-coding codec
 * =============================================================================
 */

/**
 * @brief Classify an 8-byte SETUP envelope into a ::cdc_ch9_action_t.
 *
 * @details
 * Decodes ``bmRequestType`` bits 6:5 (request type). Standard requests dispatch
 * on ``bRequest`` (GET_DESCRIPTOR, SET_ADDRESS, SET_CONFIGURATION); class
 * requests route to ::k_cdc_ch9_action_cdc_class so ``ra8_usb_cdc_handle_setup``
 * validates and executes them; vendor, reserved, or ``NULL`` envelopes STALL.
 *
 * @param[in] setup Decoded SETUP packet (may be ``NULL``).
 *
 * @return ::cdc_ch9_action_t The decoded action.
 * @retval k_cdc_ch9_action_stall             ``setup`` is ``NULL`` or unsupported.
 * @retval k_cdc_ch9_action_get_device_desc   Standard GET_DESCRIPTOR(DEVICE).
 * @retval k_cdc_ch9_action_get_config_desc   Standard GET_DESCRIPTOR(CONFIGURATION).
 * @retval k_cdc_ch9_action_get_string_langid Standard GET_DESCRIPTOR(STRING, 0).
 * @retval k_cdc_ch9_action_get_string_mfg    Standard GET_DESCRIPTOR(STRING, 1).
 * @retval k_cdc_ch9_action_get_string_prod   Standard GET_DESCRIPTOR(STRING, 2).
 * @retval k_cdc_ch9_action_get_string_serial Standard GET_DESCRIPTOR(STRING, 3).
 * @retval k_cdc_ch9_action_set_address       Standard SET_ADDRESS.
 * @retval k_cdc_ch9_action_set_configuration Standard SET_CONFIGURATION.
 * @retval k_cdc_ch9_action_cdc_class         Class-type request for CDC ACM.
 *
 * @pre None (``NULL`` tolerated).
 * @post No state mutated (pure function).
 *
 * @note Reentrant and thread-safe: reads only the argument.
 * @see cdc_ch9_descriptor
 * @since 0.1.0
 */
static inline cdc_ch9_action_t cdc_ch9_route_setup(const ra8_usb_setup_t* setup)
{
  if (setup == nullptr) {
    return k_cdc_ch9_action_stall;
  }
  const uint8_t req_type = (uint8_t)(setup->bm_request_type & (uint8_t)k_cdc_ch9_bm_type_mask);
  switch (req_type) {
    case (uint8_t)k_cdc_ch9_bm_type_standard:
      return cdc_ch9_route_standard(setup);
    case (uint8_t)k_cdc_ch9_bm_type_class:
      return k_cdc_ch9_action_cdc_class;
    default:
      return k_cdc_ch9_action_stall;
  }
}

/**
 * @brief Fetch the descriptor byte table + length for a descriptor action.
 *
 * @param[in]  action   A ::cdc_ch9_action_t. Only GET_DESCRIPTOR actions resolve.
 * @param[out] out_desc Receives a pointer to the static descriptor bytes.
 * @param[out] out_len  Receives the descriptor's full byte length.
 *
 * @return ``true`` when @p action names a descriptor and both outputs were
 *         populated; ``false`` for a non-descriptor action or a ``NULL`` pointer.
 *
 * @pre @p out_desc and @p out_len are non-``NULL``.
 * @post On ``true``, ``*out_desc`` / ``*out_len`` describe a static buffer.
 * @post On ``false``, outputs are left untouched.
 *
 * @note Reentrant and thread-safe: returns pointers to ``static const`` data.
 * @see cdc_ch9_route_setup
 * @since 0.1.0
 */
static inline bool
cdc_ch9_descriptor(cdc_ch9_action_t action, const uint8_t** out_desc, uint16_t* out_len)
{
  if ((out_desc == nullptr) || (out_len == nullptr)) {
    return false;
  }
  switch (action) {
    case k_cdc_ch9_action_get_device_desc:
      *out_desc = g_cdc_ch9_device_desc;
      *out_len  = (uint16_t)sizeof(g_cdc_ch9_device_desc);
      return true;
    case k_cdc_ch9_action_get_config_desc:
      *out_desc = g_cdc_ch9_config_desc;
      *out_len  = (uint16_t)sizeof(g_cdc_ch9_config_desc);
      return true;
    case k_cdc_ch9_action_get_string_langid:
      *out_desc = g_cdc_ch9_string0_desc;
      *out_len  = (uint16_t)sizeof(g_cdc_ch9_string0_desc);
      return true;
    case k_cdc_ch9_action_get_string_mfg:
      *out_desc = g_cdc_ch9_string1_desc;
      *out_len  = (uint16_t)sizeof(g_cdc_ch9_string1_desc);
      return true;
    case k_cdc_ch9_action_get_string_prod:
      *out_desc = g_cdc_ch9_string2_desc;
      *out_len  = (uint16_t)sizeof(g_cdc_ch9_string2_desc);
      return true;
    case k_cdc_ch9_action_get_string_serial:
      *out_desc = g_cdc_ch9_string3_desc;
      *out_len  = (uint16_t)sizeof(g_cdc_ch9_string3_desc);
      return true;
    default:
      return false;
  }
}

/**
 * @brief Clamp a descriptor length to the host's advertised ``wLength``.
 *
 * @param[in] available Full descriptor length the device can offer.
 * @param[in] requested The host's ``wLength`` ceiling.
 *
 * @return ``min(available, requested)``.
 *
 * @pre None.
 * @post Return value is <= both arguments.
 *
 * @note Reentrant and thread-safe.
 * @since 0.1.0
 */
static inline uint16_t cdc_ch9_clamp_len(uint16_t available, uint16_t requested)
{
  return (available < requested) ? available : requested;
}

/**
 * @brief Serialize ::ra8_usb_cdc_line_coding_t into its 7-byte wire format.
 *
 * @details Produces the little-endian payload defined in USB CDC PSTN 1.20
 * Table 17 for staging on EP0 in response to GET_LINE_CODING.
 *
 * @param[in]  coding  Source line-coding struct (non-``NULL``).
 * @param[out] out_buf Destination buffer (non-``NULL``, >= 7 bytes).
 * @param[in]  out_cap Capacity of @p out_buf in bytes.
 *
 * @return ``true`` on success; ``false`` if a pointer is ``NULL`` or
 *         @p out_cap is smaller than 7 bytes.
 *
 * @pre @p coding and @p out_buf are non-``NULL``.
 * @pre @p out_cap >= ::k_cdc_ch9_line_coding_bytes.
 * @post On ``true``, ``out_buf[0..6]`` holds the little-endian wire encoding.
 * @post On ``false``, @p out_buf is untouched.
 *
 * @note Reentrant and thread-safe.
 * @since 0.1.0
 */
static inline bool cdc_ch9_encode_line_coding(const ra8_usb_cdc_line_coding_t* coding,
                                              uint8_t*                         out_buf,
                                              uint16_t                         out_cap)
{
  if ((coding == nullptr) || (out_buf == nullptr) ||
      (out_cap < (uint16_t)k_cdc_ch9_line_coding_bytes)) {
    return false;
  }
  out_buf[k_cdc_ch9_idx_baud_b0] = (uint8_t)(coding->dte_rate & (uint32_t)k_cdc_ch9_byte_mask);
  out_buf[k_cdc_ch9_idx_baud_b1] =
    (uint8_t)((coding->dte_rate >> (uint8_t)k_cdc_ch9_baud_shift_b1) &
              (uint32_t)k_cdc_ch9_byte_mask);
  out_buf[k_cdc_ch9_idx_baud_b2] =
    (uint8_t)((coding->dte_rate >> (uint8_t)k_cdc_ch9_baud_shift_b2) &
              (uint32_t)k_cdc_ch9_byte_mask);
  out_buf[k_cdc_ch9_idx_baud_b3] =
    (uint8_t)((coding->dte_rate >> (uint8_t)k_cdc_ch9_baud_shift_b3) &
              (uint32_t)k_cdc_ch9_byte_mask);
  out_buf[k_cdc_ch9_idx_char_format] = coding->char_format;
  out_buf[k_cdc_ch9_idx_parity_type] = coding->parity_type;
  out_buf[k_cdc_ch9_idx_data_bits]   = coding->data_bits;
  return true;
}

#ifdef __cplusplus
}
#endif
