#include <windows.h>
#include <dbt.h>
#include <wtsapi32.h>
#include <stdlib.h>
#include <errno.h>
#include "display_settings.h"

#pragma comment(lib, "wtsapi32.lib")

static HANDLE g_display_changed;
static HANDLE g_display_stop;

static BOOL is_appsandbox_display(const DISPLAYCONFIG_PATH_INFO *path)
{
    DISPLAYCONFIG_TARGET_DEVICE_NAME target = {0};
    target.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME;
    target.header.size = sizeof(target);
    target.header.adapterId = path->targetInfo.adapterId;
    target.header.id = path->targetInfo.id;
    return DisplayConfigGetDeviceInfo(&target.header) == ERROR_SUCCESS &&
        !_wcsicmp(target.monitorFriendlyDeviceName, L"AppSandboxVDD");
}

/* The GPU-backed modes can appear after the startup topology has already
 * selected 60 Hz. Keep the fixed-mode preference in the guest and apply it
 * only when this virtual display advertises it at the current resolution. */
typedef struct {
    WCHAR source[CCHDEVICENAME];
    DWORD width, height, rate;
    DWORD preferred;
    BOOL fixed;
} RefreshState;

static const WCHAR display_key[] = L"SOFTWARE\\AppSandbox\\Display";

static void update_refresh(RefreshState *state, const DISPLAYCONFIG_PATH_INFO *path)
{
    DISPLAYCONFIG_SOURCE_DEVICE_NAME source = {0};
    source.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME;
    source.header.size = sizeof(source);
    source.header.adapterId = path->sourceInfo.adapterId;
    source.header.id = path->sourceInfo.id;
    if (DisplayConfigGetDeviceInfo(&source.header) != ERROR_SUCCESS) return;
    const WCHAR *name = source.viewGdiDeviceName;
    DEVMODEW current = {0};
    current.dmSize = sizeof(current);
    if (!EnumDisplaySettingsW(name, ENUM_CURRENT_SETTINGS, &current) || current.dmDisplayFrequency <= 1) return;
    BOOL same_source = !wcscmp(state->source, name);
    if (state->fixed && same_source && state->width == current.dmPelsWidth &&
        state->height == current.dmPelsHeight && state->rate == current.dmDisplayFrequency) return;

    BOOL multiple_rates = FALSE, supported = FALSE;
    DEVMODEW candidate = {0};
    candidate.dmSize = sizeof(candidate);
    for (DWORD i = 0; EnumDisplaySettingsW(name, i, &candidate); ++i) {
        if (candidate.dmPelsWidth != current.dmPelsWidth || candidate.dmPelsHeight != current.dmPelsHeight ||
            candidate.dmBitsPerPel != current.dmBitsPerPel || candidate.dmDisplayFrequency <= 1) continue;
        if (candidate.dmDisplayFrequency != current.dmDisplayFrequency) multiple_rates = TRUE;
        if (candidate.dmDisplayFrequency == state->preferred) supported = TRUE;
    }
    if (!multiple_rates) {
        state->fixed = FALSE; /* Match-window or single-rate display. */
        return;
    }
    if ((!state->fixed || !same_source) && state->preferred &&
        current.dmDisplayFrequency != state->preferred) {
        if (!supported) return;
        current.dmDisplayFrequency = state->preferred;
        current.dmFields = DM_DISPLAYFREQUENCY;
        if (ChangeDisplaySettingsExW(name, &current, NULL, CDS_UPDATEREGISTRY, NULL) != DISP_CHANGE_SUCCESSFUL)
            return;
    }
    if (state->preferred != current.dmDisplayFrequency &&
        RegSetKeyValueW(HKEY_LOCAL_MACHINE, display_key, L"FixedRefreshHz", REG_DWORD,
                        &current.dmDisplayFrequency, sizeof(DWORD)) == ERROR_SUCCESS)
        state->preferred = current.dmDisplayFrequency;
    wcscpy_s(state->source, ARRAYSIZE(state->source), name);
    state->width = current.dmPelsWidth;
    state->height = current.dmPelsHeight;
    state->rate = current.dmDisplayFrequency;
    state->fixed = TRUE;
}

/* QueryDisplayConfig returns one path per target. A cloned source drives
 * more than one monitor, so changing its frequency would affect both. */
static void refresh_active_display(RefreshState *state, const DISPLAYCONFIG_PATH_INFO *paths, UINT32 count)
{
    for (UINT32 i = 0; i < count; ++i) {
        if (!is_appsandbox_display(&paths[i])) continue;
        for (UINT32 j = 0; j < count; ++j) {
            if (i != j && paths[i].sourceInfo.id == paths[j].sourceInfo.id &&
                !memcmp(&paths[i].sourceInfo.adapterId, &paths[j].sourceInfo.adapterId, sizeof(LUID))) {
                state->fixed = FALSE;
                return;
            }
        }
        update_refresh(state, &paths[i]);
        return;
    }
    state->fixed = FALSE;
}

static int update_displays(RefreshState *refresh, BOOL disable_extra)
{
    HDESK original_desktop = GetThreadDesktop(GetCurrentThreadId());
    HDESK input_desktop = OpenInputDesktop(0, FALSE, GENERIC_ALL);
    DISPLAYCONFIG_PATH_INFO *paths = NULL;
    DISPLAYCONFIG_MODE_INFO *modes = NULL;
    UINT32 path_count = 0, mode_count = 0;
    LONG result = ERROR_INSUFFICIENT_BUFFER;

    if (!input_desktop || !SetThreadDesktop(input_desktop)) {
        result = (LONG)GetLastError();
        goto done;
    }

    UINT32 query = disable_extra ? QDC_ALL_PATHS : QDC_ONLY_ACTIVE_PATHS;
    for (int attempt = 0; attempt < 3; attempt++) {
        free(paths);
        free(modes);
        paths = NULL;
        modes = NULL;
        result = GetDisplayConfigBufferSizes(query, &path_count, &mode_count);
        if (result != ERROR_SUCCESS || !path_count) break;
        paths = calloc(path_count, sizeof(*paths));
        modes = calloc(mode_count ? mode_count : 1, sizeof(*modes));
        if (!paths || !modes) {
            result = ERROR_NOT_ENOUGH_MEMORY;
            break;
        }
        result = QueryDisplayConfig(query, &path_count, paths,
                                    &mode_count, modes, NULL);
        if (result != ERROR_INSUFFICIENT_BUFFER) break;
    }

    if (result == ERROR_SUCCESS && paths && modes) {
        if (!disable_extra) {
            refresh_active_display(refresh, paths, path_count);
            goto done;
        }
        UINT32 kept = 0, active = 0;
        BOOL activate = FALSE;
        for (UINT32 i = 0; i < path_count; i++) {
            if (paths[i].flags & DISPLAYCONFIG_PATH_ACTIVE) active++;
            if (!paths[i].targetInfo.targetAvailable || !is_appsandbox_display(&paths[i])) continue;
            UINT32 j;
            for (j = 0; j < kept; j++) {
                if (paths[j].targetInfo.id == paths[i].targetInfo.id &&
                    paths[j].targetInfo.adapterId.LowPart == paths[i].targetInfo.adapterId.LowPart &&
                    paths[j].targetInfo.adapterId.HighPart == paths[i].targetInfo.adapterId.HighPart) break;
            }
            if (j < kept) continue;
            if (!(paths[i].flags & DISPLAYCONFIG_PATH_ACTIVE)) {
                activate = TRUE;
                paths[i].flags |= DISPLAYCONFIG_PATH_ACTIVE;
            }
            paths[kept++] = paths[i];
        }
        if (kept && (activate || kept < active)) {
            POINTL origin = {0};
            BOOL have_origin = FALSE;
            for (UINT32 i = 0; i < kept; i++) {
                UINT32 index = paths[i].sourceInfo.modeInfoIdx;
                if (index == DISPLAYCONFIG_PATH_MODE_IDX_INVALID) continue;
                if (index >= mode_count || modes[index].infoType != DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE) {
                    result = ERROR_INVALID_DATA;
                    goto done;
                }
                POINTL position = modes[index].sourceMode.position;
                if (!have_origin || (position.x == 0 && position.y == 0)) {
                    origin = position;
                    have_origin = TRUE;
                }
            }
            for (UINT32 i = 0; i < mode_count; i++) {
                if (modes[i].infoType == DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE) {
                    modes[i].sourceMode.position.x -= origin.x;
                    modes[i].sourceMode.position.y -= origin.y;
                }
            }
            if (WaitForSingleObject(g_display_stop, 0) != WAIT_OBJECT_0)
                result = SetDisplayConfig(kept, paths, mode_count, modes,
                    SDC_APPLY | SDC_USE_SUPPLIED_DISPLAY_CONFIG | SDC_SAVE_TO_DATABASE |
                    (activate ? SDC_ALLOW_CHANGES : 0));
        }
    }
done:
    free(modes);
    free(paths);
    if (input_desktop) {
        SetThreadDesktop(original_desktop);
        CloseDesktop(input_desktop);
    }
    return (int)result;
}

static DWORD WINAPI display_worker(LPVOID parameter)
{
    HWND window = (HWND)parameter;
    HANDLE events[] = {g_display_stop, g_display_changed};
    RefreshState refresh = {0};
    DWORD size = sizeof(refresh.preferred);
    RegGetValueW(HKEY_LOCAL_MACHINE, display_key, L"FixedRefreshHz", RRF_RT_REG_DWORD,
                 NULL, &refresh.preferred, &size);
    BOOL disable_extra = asb_display_settings_enabled();
    for (;;) {
        /* Frequency-only changes do not always broadcast WM_DISPLAYCHANGE. */
        DWORD wait = WaitForMultipleObjects(ARRAYSIZE(events), events, FALSE, 2000);
        if (wait != WAIT_TIMEOUT && wait != WAIT_OBJECT_0 + 1) break;
        DWORD result = ERROR_SUCCESS;
        if (disable_extra && wait != WAIT_TIMEOUT) result = (DWORD)update_displays(&refresh, TRUE);
        if (result == ERROR_SUCCESS) result = (DWORD)update_displays(&refresh, FALSE);
        if (result != ERROR_SUCCESS) {
            PostMessageW(window, WM_CLOSE, 0, 0);
            return result;
        }
    }
    return 0;
}

static LRESULT CALLBACK display_window_proc(HWND window, UINT message, WPARAM wparam, LPARAM lparam)
{
    switch (message) {
    case WM_DISPLAYCHANGE:
    case WM_WTSSESSION_CHANGE:
        SetEvent(g_display_changed);
        return 0;
    case WM_DEVICECHANGE:
        if ((wparam == DBT_DEVICEARRIVAL || wparam == DBT_DEVICEREMOVECOMPLETE) &&
            lparam && ((DEV_BROADCAST_HDR *)lparam)->dbch_devicetype == DBT_DEVTYP_DEVICEINTERFACE)
            SetEvent(g_display_changed);
        return 0;
    case WM_CLOSE:
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(window, message, wparam, lparam);
}

static int watch_hyperv_outputs(HANDLE stop_event, HANDLE parent)
{
    static const GUID monitor_interface =
        {0xe6f07b5f, 0xee97, 0x4a90, {0xb0, 0x76, 0x33, 0xf5, 0x7b, 0xf4, 0xea, 0xa7}};
    WNDCLASSW cls = {0};
    DEV_BROADCAST_DEVICEINTERFACE_W filter = {0};
    HWND window = NULL;
    HANDLE worker = NULL;
    HDEVNOTIFY notification = NULL;
    BOOL session_notifications = FALSE;
    DWORD result = 1;
    MSG message;

    g_display_changed = CreateEventW(NULL, FALSE, FALSE, NULL);
    g_display_stop = stop_event ? stop_event : CreateEventW(NULL, TRUE, FALSE, NULL);
    if (!g_display_changed || !g_display_stop) goto done;
    cls.hInstance = GetModuleHandleW(NULL);
    cls.lpfnWndProc = display_window_proc;
    cls.lpszClassName = L"AppSandboxDisplayMonitor";
    if (!RegisterClassW(&cls)) goto done;
    window = CreateWindowExW(0, cls.lpszClassName, L"", WS_POPUP,
                            0, 0, 0, 0, NULL, NULL, cls.hInstance, NULL);
    if (!window) goto done;
    filter.dbcc_size = sizeof(filter);
    filter.dbcc_devicetype = DBT_DEVTYP_DEVICEINTERFACE;
    filter.dbcc_classguid = monitor_interface;
    notification = RegisterDeviceNotificationW(window, &filter, DEVICE_NOTIFY_WINDOW_HANDLE);
    session_notifications = WTSRegisterSessionNotification(window, NOTIFY_FOR_THIS_SESSION);
    if (!notification) goto done;
    worker = CreateThread(NULL, 0, display_worker, window, 0, NULL);
    if (!worker) goto done;
    SetEvent(g_display_changed);
    for (;;) {
        HANDLE events[] = {g_display_stop, parent};
        DWORD count = parent ? ARRAYSIZE(events) : 1;
        DWORD wait = MsgWaitForMultipleObjects(count, events, FALSE, INFINITE, QS_ALLINPUT);
        if (wait != WAIT_OBJECT_0 + count) break;
        while (PeekMessageW(&message, NULL, 0, 0, PM_REMOVE)) {
            if (message.message == WM_QUIT) goto done;
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
    }
done:
    if (g_display_stop) SetEvent(g_display_stop);
    if (worker) {
        WaitForSingleObject(worker, INFINITE);
        GetExitCodeThread(worker, &result);
        CloseHandle(worker);
    }
    if (notification) UnregisterDeviceNotification(notification);
    if (session_notifications) WTSUnRegisterSessionNotification(window);
    if (window && IsWindow(window)) DestroyWindow(window);
    if (g_display_stop) CloseHandle(g_display_stop);
    if (g_display_changed) CloseHandle(g_display_changed);
    return (int)result;
}

int wmain(int argc, wchar_t **argv)
{
    HANDLE stop_event = NULL;
    HANDLE parent = NULL;
    if (argc != 1) {
        if (argc != 3 || wcscmp(argv[1], L"--stop-event")) return ERROR_INVALID_PARAMETER;
        wchar_t *end;
        errno = 0;
        DWORD parent_id = wcstoul(argv[2], &end, 10);
        if (errno || !parent_id || end == argv[2] || *end != ':') return ERROR_INVALID_PARAMETER;
        wchar_t *start = end + 1;
        unsigned long long value = _wcstoui64(start, &end, 10);
        if (errno || !value || start == end || *end || value != (ULONG_PTR)value) return ERROR_INVALID_PARAMETER;
        parent = OpenProcess(PROCESS_DUP_HANDLE | SYNCHRONIZE, FALSE, parent_id);
        if (!parent) return (int)GetLastError();
        BOOL copied = DuplicateHandle(parent, (HANDLE)(ULONG_PTR)value, GetCurrentProcess(),
                                      &stop_event, SYNCHRONIZE | EVENT_MODIFY_STATE, FALSE, 0);
        DWORD error = copied ? ERROR_SUCCESS : GetLastError();
        if (!copied) {
            CloseHandle(parent);
            return (int)error;
        }
    }
    int result = watch_hyperv_outputs(stop_event, parent);
    if (parent) CloseHandle(parent);
    return result;
}
