#pragma once

#include <windows.h>
#include <virtdisk.h>
#include <stdio.h>
#include <wchar.h>

#pragma comment(lib, "virtdisk.lib")

/* Hold the returned handle until finished with the image. A temporary
 * attachment goes away on close. A pre-existing mount belongs to its owner. */
static DWORD open_windows_install_image(const wchar_t *iso, HANDLE *mount, wchar_t image[MAX_PATH])
{
    VIRTUAL_STORAGE_TYPE type = { VIRTUAL_STORAGE_TYPE_DEVICE_ISO };
    OPEN_VIRTUAL_DISK_PARAMETERS params = { OPEN_VIRTUAL_DISK_VERSION_1 };
    wchar_t physical[MAX_PATH];
    ULONG bytes = sizeof(physical);
    DWORD error = OpenVirtualDisk(&type, iso, VIRTUAL_DISK_ACCESS_READ,
                                  OPEN_VIRTUAL_DISK_FLAG_NONE, &params, mount);
    if (error != ERROR_SUCCESS) return error;
    if (GetVirtualDiskPhysicalPath(*mount, &bytes, physical) != ERROR_SUCCESS) {
        error = AttachVirtualDisk(*mount, NULL, ATTACH_VIRTUAL_DISK_FLAG_READ_ONLY, 0, NULL, NULL);
        if (error != ERROR_SUCCESS) return error;
    }
    bytes = sizeof(physical);
    error = GetVirtualDiskPhysicalPath(*mount, &bytes, physical);
    if (error != ERROR_SUCCESS) return error;
    const wchar_t *device = wcsrchr(physical, L'\\');
    if (!device) return ERROR_INVALID_NAME;
    for (int attempt = 0; attempt < 40; ++attempt) {
        DWORD drives = GetLogicalDrives();
        for (int i = 0; i < 26; ++i) {
            wchar_t letter[] = L"A:", target[MAX_PATH];
            letter[0] += (wchar_t)i;
            if (!(drives & (1u << i)) || !QueryDosDeviceW(letter, target, MAX_PATH)) continue;
            const wchar_t *volume = wcsrchr(target, L'\\');
            if (!volume || _wcsicmp(volume, device)) continue;
            swprintf_s(image, MAX_PATH, L"%s\\sources\\install.wim", letter);
            if (GetFileAttributesW(image) != INVALID_FILE_ATTRIBUTES) return ERROR_SUCCESS;
            swprintf_s(image, MAX_PATH, L"%s\\sources\\install.esd", letter);
            if (GetFileAttributesW(image) != INVALID_FILE_ATTRIBUTES) return ERROR_SUCCESS;
            wchar_t root[] = {letter[0], L':', L'\\', 0};
            if (GetVolumeInformationW(root, NULL, 0, NULL, NULL, NULL, NULL, 0))
                return ERROR_FILE_NOT_FOUND;
        }
        Sleep(250);
    }
    return ERROR_NOT_READY;
}
