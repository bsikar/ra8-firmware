#pragma once
#include "ux_api.h"

#define UX_SLAVE_CLASS_STORAGE_MEDIA_CDROM 0x05U
#define UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PERIPHERAL_TYPE 0U
#define UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_REMOVABLE_MEDIA 1U
#define UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_VENDOR_INFORMATION 8U
#define UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_ID 16U
#define UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_REVISION 32U
#define UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH 36U
#define UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH_CD_ROM 0x5BU
#define UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE 2U
#define UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD 0x00U
#define UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL 0x80U
#define UX_SLAVE_CLASS_STORAGE_CSW_PASSED 0x00U
#define UX_SLAVE_CLASS_STORAGE_CSW_FAILED 0x01U
#define UX_SLAVE_CLASS_STORAGE_CSW_PHASE_ERROR 0x02U

typedef struct UX_SLAVE_CLASS_STORAGE_LUN_STRUCT {
    ULONG ux_slave_class_storage_media_type;
    ULONG ux_slave_class_storage_media_removable_flag;
    ULONG ux_slave_class_storage_request_sense_status;
} UX_SLAVE_CLASS_STORAGE_LUN;

typedef struct UX_SLAVE_CLASS_STORAGE_STRUCT {
    UX_SLAVE_CLASS_STORAGE_LUN ux_slave_class_storage_lun[UX_MAX_SLAVE_LUN];
    UCHAR* ux_slave_class_storage_vendor_id;
    UCHAR* ux_slave_class_storage_product_id;
    UCHAR* ux_slave_class_storage_product_rev;
    UCHAR* ux_slave_class_storage_product_serial;
    ULONG ux_slave_class_storage_host_length;
    UCHAR ux_slave_class_storage_cbw_flags;
    UCHAR ux_slave_class_storage_csw_status;
    ULONG ux_slave_class_storage_csw_residue;
} UX_SLAVE_CLASS_STORAGE;