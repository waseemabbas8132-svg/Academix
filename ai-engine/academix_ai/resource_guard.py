from __future__ import annotations

import ctypes
import os

MINIMUM_FREE_MEMORY_BYTES = 8 * 1024**3


class InferenceMemoryError(RuntimeError):
    pass


def available_physical_memory_bytes() -> int:
    if os.name == "nt":
        class MemoryStatus(ctypes.Structure):
            _fields_ = [
                ("dwLength", ctypes.c_ulong),
                ("dwMemoryLoad", ctypes.c_ulong),
                ("ullTotalPhys", ctypes.c_ulonglong),
                ("ullAvailPhys", ctypes.c_ulonglong),
                ("ullTotalPageFile", ctypes.c_ulonglong),
                ("ullAvailPageFile", ctypes.c_ulonglong),
                ("ullTotalVirtual", ctypes.c_ulonglong),
                ("ullAvailVirtual", ctypes.c_ulonglong),
                ("ullAvailExtendedVirtual", ctypes.c_ulonglong),
            ]

        status = MemoryStatus()
        status.dwLength = ctypes.sizeof(status)
        if not ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(status)):
            raise InferenceMemoryError(
                "Could not read available physical memory; model loading was blocked."
            )
        return int(status.ullAvailPhys)

    try:
        page_size = os.sysconf("SC_PAGE_SIZE")
        available_pages = os.sysconf("SC_AVPHYS_PAGES")
    except (AttributeError, OSError, ValueError) as error:
        raise InferenceMemoryError(
            "Could not read available physical memory; model loading was blocked."
        ) from error
    return int(page_size * available_pages)


def ensure_inference_memory(stage: str) -> None:
    available = available_physical_memory_bytes()
    if available < MINIMUM_FREE_MEMORY_BYTES:
        available_gib = available / 1024**3
        minimum_gib = MINIMUM_FREE_MEMORY_BYTES / 1024**3
        raise InferenceMemoryError(
            f"Insufficient free physical memory for {stage}: {available_gib:.2f} GiB "
            f"available; at least {minimum_gib:.0f} GiB is required. No inference was started."
        )
