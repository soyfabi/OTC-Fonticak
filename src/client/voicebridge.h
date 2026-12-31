#pragma once

#if defined(_WIN64) && defined(FONTICAK_VOICE)
#include <windows.h>
#include <atomic>
#include <filesystem>
#include <framework/platform/platformwindow.h>

// The client uses /MT and the LiveKit SDK uses /MD. Only POD values cross
// this optional DLL boundary. Loading failure must never prevent login.
class VoiceBridge {
    using Control = int (__cdecl*)(int, HWND);
    using Grant = void (__cdecl*)(const char*, size_t);
    Grant grant = nullptr;
    std::atomic<Control> control{nullptr};
public:
    int start() {
        if (!control.load()) {
            wchar_t path[32768];
            auto size = GetModuleFileNameW(nullptr, path, 32768);
            if (!size || size >= 32768) return -1;
            auto dll = std::filesystem::path(path).parent_path() / L"voice" / L"fonticak_voice.dll";
            auto module = LoadLibraryExW(dll.c_str(), nullptr,
                LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
            if (!module) return -1;
            auto fn = reinterpret_cast<Control>(GetProcAddress(module, "voiceControl"));
            if (!fn) { FreeLibrary(module); return -1; }
            grant = reinterpret_cast<Grant>(GetProcAddress(module, "voiceGrant"));
            control.store(fn);
        }
        return call(1);
    }
    int call(int op, HWND hwnd = nullptr) {
        auto fn = control.load();
        return fn ? fn(op, hwnd) : -1;
    }
    int status() { return call(0); }
    void stop() { call(2); }
    void authorize(const std::string& envelope) {
        if (grant) grant(envelope.data(), envelope.size());
    }
    void talk(bool pressed) { call(pressed ? 3 : 4, static_cast<HWND>(g_window.getNativeWindowHandle())); }
};
inline VoiceBridge g_voice;
#endif
