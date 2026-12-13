#pragma once
#include "ux_api.h"

typedef struct UX_SYSTEM_SLAVE_STRUCT {
    UX_SLAVE_DCD ux_system_slave_dcd;
    UX_SLAVE_DEVICE ux_system_slave_device;
    UINT ux_system_slave_speed;
    UCHAR* ux_system_slave_device_framework;
    ULONG ux_system_slave_device_framework_length;
    UCHAR* ux_system_slave_device_framework_high_speed;
    ULONG ux_system_slave_device_framework_length_high_speed;
    UCHAR* ux_system_slave_device_framework_full_speed;
    ULONG ux_system_slave_device_framework_length_full_speed;
    UINT (*ux_system_slave_change_function)(ULONG);
} UX_SYSTEM_SLAVE;

extern UX_SYSTEM_SLAVE* _ux_system_slave;
extern UCHAR _ux_system_device_descriptor_structure[];