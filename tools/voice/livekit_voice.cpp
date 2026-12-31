#define NOMINMAX
#include <windows.h>
#include <livekit/livekit.h>
#include <atomic>
#include <chrono>
#include <thread>
#include <memory>
#include <mutex>
#include <string>
#include <algorithm>
#ifdef VOICE_TEST
#include <fstream>
#include <cmath>
#endif

using namespace std::chrono_literals;
namespace {
enum State { NoDevice = -3, NoTicket = -2, Failed = -1, Offline, Connecting, Listening, Talking, Reconnecting };
std::atomic<int> state{Offline};
std::atomic<unsigned> epoch{0};
std::atomic<bool> enabled{false}, closing{false};
std::atomic<HWND> owner{nullptr};
std::atomic<ULONGLONG> deadline{0};
std::thread worker;
std::mutex grantLock;
std::string url, token, channel;
std::atomic<ULONGLONG> lease{0};

std::string env(const char* key) {
    DWORD size = GetEnvironmentVariableA(key, nullptr, 0);
    if (!size || size > 32768) return {};
    std::string value(size, 0);
    const auto len = GetEnvironmentVariableA(key, value.data(), size);
    if (!len || len >= size) return {};
    value.resize(len);
    return value;
}

bool active(unsigned generation) {
    return enabled && !closing && generation == epoch.load() && GetTickCount64() < lease;
}
bool focused(HWND hwnd) {
#ifdef VOICE_TEST
    if (!env("VOICE_TEST_PEER").empty()) return hwnd == HWND_MESSAGE;
#endif
    return hwnd && GetForegroundWindow() == hwnd;
}
bool transmitting() {
    return GetTickCount64() < deadline && focused(owner.load());
}
#ifdef VOICE_TEST
std::atomic<int> received{0}, joins{0};
#endif

void session(unsigned generation) {
    using namespace livekit;
    state = Connecting;
    RoomOptions options;
    options.connect_timeout = 5s;
    Room room;
    std::string endpoint, ticket;
    {
        std::lock_guard lock(grantLock);
        if (!active(generation)) return;
        endpoint = url;
        ticket = token;
    }
    if (!room.connect(endpoint, ticket, options) || !active(generation)) return;
    auto local = room.localParticipant().lock();
    if (!local) return;
    std::shared_ptr<LocalAudioTrack> track;
    std::unique_ptr<PlatformAudio> devices;
#ifdef VOICE_TEST
    auto peer = env("VOICE_TEST_PEER");
    std::shared_ptr<AudioSource> testSource;
    if (!peer.empty()) {
        testSource = std::make_shared<AudioSource>(48000, 1, 100);
        track = LocalAudioTrack::createLocalAudioTrack("voice", testSource);
        room.setOnAudioFrameCallback(peer, "voice", [](const AudioFrame& f) {
            if (std::any_of(f.data().begin(), f.data().end(), [](int v) {return v > 400 || v < -400;}))
                ++received;
        });
    } else
#endif
    {
        devices = std::make_unique<PlatformAudio>();
        if (devices->recordingDeviceCount() < 1 || devices->playoutDeviceCount() < 1) {
            state = NoDevice;
            return;
        }
        track = LocalAudioTrack::createLocalAudioTrack("voice", devices->createAudioSource());
    }
    track->mute();
    TrackPublishOptions publish;
    publish.source = TrackSource::SOURCE_MICROPHONE;
    local->publishTrack(track, publish);
    bool live = false;
    deadline = 0;
#ifdef VOICE_TEST
    ++joins;
    int sample = 0;
#endif
    while (active(generation)) {
        const auto connection = room.connectionState();
        if (connection == ConnectionState::Disconnected) break;
        const bool online = connection == ConnectionState::Connected;
        if (!online) deadline = 0;
        const bool want = online && transmitting();
        if (want != live) {
            if (want) track->unmute();
            else track->mute();
            live = want;
        }
        state = !online ? Reconnecting : live ? Talking : Listening;
#ifdef VOICE_TEST
        if (testSource && live) {
            std::vector<int16_t> data(480);
            for (auto& s : data) s = static_cast<int16_t>(8000 * std::sin((sample++ % 48000) * (peer == "alice" ? 0.11 : 0.06)));
            testSource->captureFrame(AudioFrame(std::move(data), 48000, 1, 480), 250);
        }
#endif
        std::this_thread::sleep_for(10ms);
    }
    if (live) track->mute();
    room.disconnect();
}

void run() noexcept {
    try {
        if (!livekit::initialize(livekit::LogLevel::Off)) { state = Failed; return; }
        int delay = 1;
        while (!closing) {
            if (!enabled || GetTickCount64() >= lease) {
                state = enabled ? NoTicket : Offline;
                delay = 1;
                std::this_thread::sleep_for(50ms);
                continue;
            }
            auto generation = epoch.load();
            try { session(generation); }
            catch (const livekit::PlatformAudioError&) { state = NoDevice; }
            catch (...) { state = Failed; }
            deadline = 0;
            if (state == Listening || state == Talking) delay = 1;
            if (state >= 0) state = Reconnecting;
            for (int i = 0; i < delay * 20 && active(generation); ++i)
                std::this_thread::sleep_for(50ms);
            delay = std::min(30, delay * 2);
        }
        livekit::shutdown();
    } catch (...) { state = Failed; }
}
}

// TFS relays a short-lived grant. Only the backend can sign a new ticket.
extern "C" __declspec(dllexport) void __cdecl voiceGrant(const char* data, size_t length) noexcept {
    try {
        if (!enabled || closing || length > 16384) return;
        std::string body(data, length);
        auto a = body.find('\n'), b = body.find('\n', a + 1);
        std::lock_guard lock(grantLock);
        if (body.empty()) {
            lease = 0;
            deadline = 0;
            ++epoch;
            channel.clear();
            SecureZeroMemory(token.data(), token.size());
            token.clear();
            return;
        }
        if (a == std::string::npos || b == std::string::npos || !a || b + 1 >= length) return;
        auto endpoint = body.substr(a+1, b-a-1);
        if (!endpoint.starts_with("wss://") && !endpoint.starts_with("ws://127.0.0.1:")) return;
        auto next = body.substr(0,a);
        if (next != channel || endpoint != url) {
            deadline = 0;
            ++epoch;
        }
        channel = next;
        url = endpoint;
        token = body.substr(b+1);
        lease = GetTickCount64() + 30000;
    } catch (...) { lease = 0; }
}

extern "C" __declspec(dllexport) int __cdecl voiceControl(int op, HWND hwnd) noexcept {
    try {
        switch (op) {
        case 1:
            if (!worker.joinable()) {
                url = env("FONTICAK_VOICE_URL");
                token = env("FONTICAK_VOICE_TOKEN");
                SetEnvironmentVariableA("FONTICAK_VOICE_TOKEN", nullptr);
                if (!token.empty() && (url.starts_with("wss://") || url.starts_with("ws://127.0.0.1:")))
                    lease = GetTickCount64() + 900000;
                else state = NoTicket;
                worker = std::thread(run);
            }
            deadline = 0;
            enabled = true;
            break;
        case 2:
        case 5:
            if (!channel.empty()) voiceGrant("", 0);
            deadline = 0;
            enabled = false;
            ++epoch;
            if (op == 5) {
                closing = true;
                if (worker.joinable()) worker.join();
                SecureZeroMemory(token.data(), token.size());
            }
            break;
        case 3:
            if (enabled && (state == Listening || state == Talking) && focused(hwnd)) {
                owner = hwnd;
                deadline = GetTickCount64() + 180;
            }
            break;
        case 4: deadline = 0; break;
        case 6:
#ifdef VOICE_TEST
            {
                std::ofstream out(env("VOICE_TEST_LOG"));
                for (int i = 0; i < 500; ++i) {
                    bool pressed = (i >= 40 && i < 90) || i >= 140;
                    if (i >= 260 && i < 310) owner = nullptr; // lost focus, no release callback
                    else voiceControl(pressed ? 3 : 4, HWND_MESSAGE);
                    if (i%10 == 0) out << i/10 << " " << state.load() << " " << joins.load() << " " << received.load() << std::endl;
                    std::this_thread::sleep_for(100ms);
                }
                return received > 20 ? 0 : 2;
            }
#else
            return 1;
#endif
        }
        return state.load();
    } catch (...) { return state = Failed; }
}
