// Mistria Access: SDL3.dll proxy.
//
// The game's SDL3.dll is renamed to SDL3_orig.dll. This DLL takes its place:
// every export is forwarded to SDL3_orig (see the generated SDL3.def) except
// SDL_SetClipboardText. The mod's GML calls clipboard_set_text("#FOMA#<mode><text>");
// those calls are spoken through NVDA (or SAPI when NVDA isn't running) and never
// reach the real clipboard. Anything else is passed through untouched.

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <sapi.h>
#include <string>
#include <deque>
#include <mutex>
#include <condition_variable>
#include <thread>
#include <cstdio>
#include <cstring>

#include "sdl3_forwards.h"   // generated: forward every other SDL3 export to SDL3_orig.dll

// Exported through SDL3.def so the installer can tell this DLL from the real SDL3.
extern "C" const char FomAccessProxyMarker[] = "FOM_ACCESS_PROXY_MARKER 0.2";

static const char kPrefix[] = "#FOMA#";
static const size_t kPrefixLen = sizeof(kPrefix) - 1;

typedef bool (__cdecl *SetClipboardTextFn)(const char*);
typedef unsigned long (__stdcall *NvdaVoidFn)();
typedef unsigned long (__stdcall *NvdaTextFn)(const wchar_t*);

static HMODULE g_self = nullptr;
static wchar_t g_dir[MAX_PATH] = L"";

// ---------------------------------------------------------------- log

static std::mutex g_log_mutex;
static FILE* g_log = nullptr;
static long g_log_bytes = 0;

static void log_line(const char* tag, const std::wstring& text) {
    std::lock_guard<std::mutex> lock(g_log_mutex);
    if (!g_log) {
        std::wstring path = std::wstring(g_dir) + L"mistria_access.log";
        g_log = _wfopen(path.c_str(), L"wb");
        if (!g_log) return;
        fputs("\xEF\xBB\xBF", g_log);
    }
    if (g_log_bytes > 4 * 1024 * 1024) return;
    SYSTEMTIME st;
    GetLocalTime(&st);
    int n = WideCharToMultiByte(CP_UTF8, 0, text.c_str(), (int)text.size(), nullptr, 0, nullptr, nullptr);
    std::string utf8(n, '\0');
    WideCharToMultiByte(CP_UTF8, 0, text.c_str(), (int)text.size(), &utf8[0], n, nullptr, nullptr);
    g_log_bytes += fprintf(g_log, "%02d:%02d:%02d.%03d %s %s\r\n",
        st.wHour, st.wMinute, st.wSecond, st.wMilliseconds, tag, utf8.c_str());
    fflush(g_log);
}

// ---------------------------------------------------------------- speech

struct Job { char mode; std::wstring text; };

static std::mutex g_q_mutex;
static std::condition_variable g_q_cv;
static std::deque<Job> g_queue;
static bool g_worker_started = false;

static HMODULE g_nvda = nullptr;
static NvdaVoidFn nvda_test = nullptr;
static NvdaVoidFn nvda_cancel = nullptr;
static NvdaTextFn nvda_speak = nullptr;
static ISpVoice* g_sapi = nullptr;

static bool nvda_running() {
    return nvda_test && nvda_test() == 0;
}

static void speech_init() {
    std::wstring path = std::wstring(g_dir) + L"nvdaControllerClient.dll";
    g_nvda = LoadLibraryW(path.c_str());
    if (g_nvda) {
        nvda_test = (NvdaVoidFn)GetProcAddress(g_nvda, "nvdaController_testIfRunning");
        nvda_cancel = (NvdaVoidFn)GetProcAddress(g_nvda, "nvdaController_cancelSpeech");
        nvda_speak = (NvdaTextFn)GetProcAddress(g_nvda, "nvdaController_speakText");
        log_line("[dll]", nvda_running() ? L"NVDA controller loaded, NVDA is running"
                                         : L"NVDA controller loaded, NVDA is not running (SAPI fallback)");
    } else {
        log_line("[dll]", L"nvdaControllerClient.dll not found next to the game; using SAPI");
    }
}

static void sapi_speak(const std::wstring& text, bool interrupt) {
    if (!g_sapi) {
        if (FAILED(CoCreateInstance(CLSID_SpVoice, nullptr, CLSCTX_ALL, IID_ISpVoice, (void**)&g_sapi))) {
            g_sapi = nullptr;
            return;
        }
    }
    DWORD flags = SPF_ASYNC | SPF_IS_NOT_XML;
    if (interrupt) flags |= SPF_PURGEBEFORESPEAK;
    g_sapi->Speak(text.empty() ? L"" : text.c_str(), flags, nullptr);
}

static void speak(char mode, const std::wstring& text) {
    if (nvda_running()) {
        if (mode == 'S' || mode == 'X') nvda_cancel();
        if (mode != 'X' && !text.empty()) nvda_speak(text.c_str());
    } else {
        if (mode == 'X') sapi_speak(L"", true);
        else if (!text.empty()) sapi_speak(text, mode == 'S');
    }
}

static void worker() {
    CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    speech_init();
    for (;;) {
        Job job;
        {
            std::unique_lock<std::mutex> lock(g_q_mutex);
            g_q_cv.wait(lock, [] { return !g_queue.empty(); });
            // An interrupting message makes everything queued before it pointless.
            while (g_queue.size() > 1 && g_queue[1].mode == 'S') g_queue.pop_front();
            job = g_queue.front();
            g_queue.pop_front();
        }
        speak(job.mode, job.text);
    }
}

static void enqueue(char mode, std::wstring text) {
    std::lock_guard<std::mutex> lock(g_q_mutex);
    if (!g_worker_started) {
        g_worker_started = true;
        std::thread(worker).detach();
    }
    g_queue.push_back(Job{ mode, std::move(text) });
    g_q_cv.notify_one();
}

// ---------------------------------------------------------------- tones
//
// Mode 'B': "freq,ms;freq,ms;..." played in order on a thread of their own,
// so a cue that has to be quick (a fish biting) isn't held up behind speech.
// A frequency of 0 is a pause. At most a few patterns queue up; a burst of
// cues drops the older ones.

static std::mutex g_beep_mutex;
static std::condition_variable g_beep_cv;
static std::deque<std::wstring> g_beeps;
static bool g_beep_started = false;

static void play_pattern(const std::wstring& pattern) {
    size_t pos = 0;
    while (pos < pattern.size()) {
        size_t end = pattern.find(L';', pos);
        if (end == std::wstring::npos) end = pattern.size();
        std::wstring part = pattern.substr(pos, end - pos);
        pos = end + 1;
        size_t comma = part.find(L',');
        if (comma == std::wstring::npos) continue;
        int freq = _wtoi(part.substr(0, comma).c_str());
        int ms = _wtoi(part.substr(comma + 1).c_str());
        if (ms <= 0 || ms > 2000) continue;
        if (freq <= 0) Sleep(ms);
        else Beep((DWORD)freq, (DWORD)ms);
    }
}

static void beep_worker() {
    for (;;) {
        std::wstring pattern;
        {
            std::unique_lock<std::mutex> lock(g_beep_mutex);
            g_beep_cv.wait(lock, [] { return !g_beeps.empty(); });
            pattern = g_beeps.front();
            g_beeps.pop_front();
        }
        play_pattern(pattern);
    }
}

static void enqueue_beep(std::wstring pattern) {
    std::lock_guard<std::mutex> lock(g_beep_mutex);
    if (!g_beep_started) {
        g_beep_started = true;
        std::thread(beep_worker).detach();
    }
    while (g_beeps.size() >= 3) g_beeps.pop_front();
    g_beeps.push_back(std::move(pattern));
    g_beep_cv.notify_one();
}

static std::wstring utf8_to_wide(const char* s, size_t len) {
    if (len == 0) return std::wstring();
    int n = MultiByteToWideChar(CP_UTF8, 0, s, (int)len, nullptr, 0);
    std::wstring w(n, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s, (int)len, &w[0], n);
    return w;
}

// ---------------------------------------------------------------- the one hooked export

static SetClipboardTextFn real_set_clipboard_text() {
    static SetClipboardTextFn fn = nullptr;
    if (!fn) {
        HMODULE orig = GetModuleHandleW(L"SDL3_orig.dll");
        if (!orig) {
            std::wstring path = std::wstring(g_dir) + L"SDL3_orig.dll";
            orig = LoadLibraryW(path.c_str());
        }
        if (orig) fn = (SetClipboardTextFn)GetProcAddress(orig, "SDL_SetClipboardText");
    }
    return fn;
}

extern "C" bool __cdecl Proxy_SDL_SetClipboardText(const char* text) {
    if (text && strncmp(text, kPrefix, kPrefixLen) == 0 && text[kPrefixLen] != '\0') {
        char mode = text[kPrefixLen];
        const char* body = text + kPrefixLen + 1;
        std::wstring w = utf8_to_wide(body, strlen(body));
        switch (mode) {
            case 'S': case 'Q': case 'X':
                log_line(mode == 'S' ? "[say]" : mode == 'Q' ? "[queue]" : "[stop]", w);
                enqueue(mode, std::move(w));
                break;
            case 'B':
                log_line("[beep]", w);
                enqueue_beep(std::move(w));
                break;
            default:
                log_line("[gml]", w);
                break;
        }
        return true;
    }
    SetClipboardTextFn fn = real_set_clipboard_text();
    return fn ? fn(text) : false;
}

BOOL WINAPI DllMain(HINSTANCE inst, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) {
        g_self = inst;
        DisableThreadLibraryCalls(inst);
        DWORD n = GetModuleFileNameW(inst, g_dir, MAX_PATH);
        while (n > 0 && g_dir[n - 1] != L'\\') --n;
        g_dir[n] = L'\0';
        log_line("[dll]", L"Mistria Access proxy loaded");
    }
    return TRUE;
}
