#pragma once

#include <windows.h>

/* The primary adapter keeps its existing mode and configuration. */
#define ASB_MAX_EXTRA_ADAPTERS 7
typedef struct {
    unsigned count;
    wchar_t targets[ASB_MAX_EXTRA_ADAPTERS][44]; /* switch: + GUID */
} AsbSwitchList;

typedef struct {
    GUID id;
    wchar_t guid[64];
    wchar_t mac[18];
} AsbSwitchEndpoint;
