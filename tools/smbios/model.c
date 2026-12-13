// Guest-only UEFI application. Uses the PI SMBIOS protocol; no disk writes.
#include <Uefi.h>
#include <Protocol/Smbios.h>

// shim validates the second stage against its SBAT revocation policy.
// Keep the component ID stable and increment its generation on revocation.
#pragma section(".sbat", read)
__declspec(allocate(".sbat")) const CHAR8 AsbSbat[] =
    "sbat,1,SBAT Version,sbat,1,https://github.com/rhboot/shim/blob/main/SBAT.md\n"
    "appsandbox.model,1,App Sandbox,appsandbox-model,1,https://github.com/gresmax/appsandbox\n";
#pragma comment(linker, "/include:AsbSbat")

static EFI_GUID smbiosGuid = EFI_SMBIOS_PROTOCOL_GUID;
static CHAR8 model[] = "App Sandbox x64";

static BOOLEAN isDefault(const CHAR8 *s)
{
    const CHAR8 *expected = "Virtual Machine";
    while (*expected && *s == *expected) {
        ++s;
        ++expected;
    }
    return *expected == 0 && *s == 0;
}

// Only the five descriptive fields used by Microsoft Hyper-V firmware.
// Never change serial numbers, UUIDs, asset tags or manufacturer strings.
static EFI_STATUS update(EFI_SMBIOS_PROTOCOL *protocol, EFI_SMBIOS_TYPE type,
                         UINTN offset)
{
    EFI_SMBIOS_HANDLE handle = SMBIOS_HANDLE_PI_RESERVED;
    EFI_SMBIOS_TABLE_HEADER *record;
    EFI_STATUS status = protocol->GetNext(protocol, &handle, &type, &record, NULL);
    if (EFI_ERROR(status))
        return status;
    const UINT8 *bytes = (const UINT8 *)record;
    if (type == SMBIOS_TYPE_SYSTEM_ENCLOSURE) {
        // SKU follows the variable length contained-element array.
        if (record->Length < 21)
            return EFI_NOT_FOUND;
        offset = 21 + bytes[19] * bytes[20];
    }
    if (offset >= record->Length || !bytes[offset])
        return EFI_NOT_FOUND;
    UINTN index = bytes[offset];
    const CHAR8 *s = (const CHAR8 *)record + record->Length;
    for (UINTN i = 1; i < index; ++i) {
        if (!*s)
            return EFI_NOT_FOUND;
        while (*s)
            ++s;
        ++s;
    }
    if (!isDefault(s))
        return EFI_NOT_FOUND;
    return protocol->UpdateString(protocol, &handle, &index, model);
}

EFI_STATUS EFIAPI EfiMain(EFI_HANDLE image, EFI_SYSTEM_TABLE *system)
{
    (void)image;
    EFI_SMBIOS_PROTOCOL *protocol = NULL;
    EFI_STATUS status = system->BootServices->LocateProtocol(
        &smbiosGuid, NULL, (VOID **)&protocol);
    if (EFI_ERROR(status))
        return status;
    update(protocol, SMBIOS_TYPE_SYSTEM_INFORMATION, 5);
    update(protocol, SMBIOS_TYPE_SYSTEM_INFORMATION, 26);
    update(protocol, SMBIOS_TYPE_BASEBOARD_INFORMATION, 5);
    update(protocol, SMBIOS_TYPE_BASEBOARD_INFORMATION, 10);
    update(protocol, SMBIOS_TYPE_SYSTEM_ENCLOSURE, 21);

    // Return to the firmware so it can select the next boot option.
    return EFI_NOT_FOUND;
}
