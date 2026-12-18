/*
 * Copyright (c) 2010-2026 OTClient <https://github.com/edubart/otclient>
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to deal
 * in the Software without restriction, including without limitation the rights
 * to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 * copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in
 * all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 * THE SOFTWARE.
 */

#include "minimap.h"

#include "gameconfig.h"
#include "item.h"
#include "map.h"
#include "spritemanager.h"
#include "thingtypemanager.h"
#include "tile.h"
#include "uiminimap.h"
#include "framework/core/asyncdispatcher.h"
#include "framework/core/clock.h"
#include "framework/core/filestream.h"
#include "framework/core/resourcemanager.h"
#include "framework/graphics/drawpoolmanager.h"
#include "framework/graphics/coordsbuffer.h"
#include "framework/graphics/graphics.h"
#include "framework/graphics/image.h"
#include "framework/graphics/texture.h"
#include <bit>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <physfs.h>

#ifdef WIN32
#include <windows.h>
#include <winhttp.h>
#include <openssl/evp.h>
#ifdef _MSC_VER
#pragma comment(lib, "winhttp.lib")
#endif
#endif

Minimap g_minimap;
static MinimapTile nulltile;

namespace
{
    constexpr Color UnexploredFogShade(0, 0, 0, 96);
    constexpr uint32_t OtmmCircularFog = 1u;
    constexpr size_t MaxHdTiles = 8192;
    constexpr size_t MaxHdItems = 32768;
    constexpr size_t MaxHdTextures = 48;
    constexpr int MaxHdDetailChunks = 32;
    constexpr size_t MaxHdDecodes = 4;
    constexpr int HdChunkSize = 16;
    constexpr int HdChunkPixels = 512;
    constexpr size_t MaxHdIndexEntries = 160000;
    constexpr uint32_t MaxHdIndexBytes = 12 * 1024 * 1024;
    constexpr float HdAnimationScale = 8.f;
    constexpr int MaxHdAnimationFrames = 16;
    constexpr int MaxHdAnimationPixels = 16 * 1024 * 1024;
    constexpr size_t MaxHdAnimationDecodes = 2;
    constexpr size_t MaxQueuedHdDecodes = 12;
    constexpr char HdPackDir[] = "/data/minimap_hd/";
    constexpr char HdAnimationDir[] = "/data/minimap_hd/animation/";
    // A discarded view can leave decode jobs running. Keep their queue bounded
    // and drain it before the resource manager closes the archives.
    BS::thread_pool& hdDecodePool()
    {
        static BS::thread_pool pool{ 2 };
        return pool;
    }
    struct HdDownloadPack
    {
        const char* filename;
        const wchar_t* urlPath;
        uint64_t size;
        std::string_view sha256;
    };

    constexpr HdDownloadPack HdPacks[] = {
        { "global860-map-v3.zip", L"/soyfabi/OTC-Fonticak/releases/download/global860-hd-v3/global860-map-v3.zip",
          97523053, "bd965f088ac1abe8fdf29009794253ca4734d42388531bd46d7ae5531e75dfcd" },
        { "global860-animations-v3.zip", L"/soyfabi/OTC-Fonticak/releases/download/global860-hd-v3/global860-animations-v3.zip",
          63643, "54f6cd7c53e75d7cc74f0f04d7a6590f82f5cd2232def190e9378faeeabf3e94" }
    };

    std::filesystem::path archivePath(bool animations)
    {
        return std::filesystem::u8path(g_resources.getWriteDir()) / "data" / "minimap_hd" /
            (animations ? "animations" : "map_hd") / HdPacks[animations].filename;
    }

    std::filesystem::path manualPackPath(bool animations)
    {
        const auto writeDir = g_resources.getWriteDir();
        if (writeDir.empty())
            return {};

        auto path = std::filesystem::u8path(writeDir) / "data" / "minimap_hd";
        if (animations)
            path /= "animation";

        std::error_code error;
        return std::filesystem::is_regular_file(path / "index.txt", error) ? path : std::filesystem::path{};
    }

#ifdef WIN32
    std::string downloadHdPack(const HdDownloadPack& pack, const std::filesystem::path& archive,
                               const std::atomic_bool& canceled, std::atomic_int& progress)
    {
        using Handle = std::unique_ptr<void, decltype(&WinHttpCloseHandle)>;
        auto partial = archive;
        partial += ".part";

        try {
            const Handle session(WinHttpOpen(L"OTC-Fonticak", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                                             WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0), WinHttpCloseHandle);
            if (!session || !WinHttpSetTimeouts(session.get(), 10000, 10000, 10000, 10000))
                throw std::runtime_error("Unable to start the HTTPS download.");

            const Handle connection(WinHttpConnect(session.get(), L"github.com", INTERNET_DEFAULT_HTTPS_PORT, 0),
                                    WinHttpCloseHandle);
            if (!connection)
                throw std::runtime_error("Unable to connect to GitHub.");

            const Handle request(WinHttpOpenRequest(connection.get(), L"GET", pack.urlPath,
                nullptr, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, WINHTTP_FLAG_SECURE), WinHttpCloseHandle);
            if (canceled)
                return "Download canceled.";
            if (!request || !WinHttpSendRequest(request.get(), WINHTTP_NO_ADDITIONAL_HEADERS, 0,
                                                WINHTTP_NO_REQUEST_DATA, 0, 0, 0) ||
                !WinHttpReceiveResponse(request.get(), nullptr))
                throw std::runtime_error("Unable to download the map pack. Check your connection and try again.");

            DWORD status = 0;
            DWORD statusSize = sizeof(status);
            if (!WinHttpQueryHeaders(request.get(), WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                                     WINHTTP_HEADER_NAME_BY_INDEX, &status, &statusSize, WINHTTP_NO_HEADER_INDEX) ||
                status != 200)
                throw std::runtime_error("The map pack is unavailable on GitHub.");

            std::filesystem::create_directories(archive.parent_path());
            std::ofstream file(partial, std::ios::binary | std::ios::trunc);
            if (!file)
                throw std::runtime_error("Unable to write the map pack to disk.");

            const std::unique_ptr<EVP_MD_CTX, decltype(&EVP_MD_CTX_free)> hash(EVP_MD_CTX_new(), EVP_MD_CTX_free);
            if (!hash || EVP_DigestInit_ex(hash.get(), EVP_sha256(), nullptr) != 1)
                throw std::runtime_error("Unable to initialize SHA-256 verification.");

            std::array<char, 64 * 1024> buffer;
            uint64_t received = 0;
            while (!canceled) {
                DWORD size = 0;
                if (!WinHttpReadData(request.get(), buffer.data(), static_cast<DWORD>(buffer.size()), &size))
                    throw std::runtime_error("The download was interrupted. Try again.");
                if (size == 0)
                    break;
                received += size;
                if (received > pack.size)
                    throw std::runtime_error("The map pack has an unexpected size.");
                if (!file.write(buffer.data(), size))
                    throw std::runtime_error("Unable to save the map pack. Check the available disk space.");
                if (EVP_DigestUpdate(hash.get(), buffer.data(), size) != 1)
                    throw std::runtime_error("Unable to verify the map pack.");
                progress = static_cast<int>(std::min<uint64_t>(99, received * 100 / pack.size));
            }
            file.close();
            if (canceled)
                throw std::runtime_error("Download canceled.");
            if (!file || received != pack.size)
                throw std::runtime_error("The map pack download is incomplete.");

            std::array<unsigned char, 32> digest;
            unsigned int digestSize = 0;
            if (EVP_DigestFinal_ex(hash.get(), digest.data(), &digestSize) != 1 || digestSize != digest.size())
                throw std::runtime_error("Unable to verify the map pack.");
            std::string checksum;
            for (const auto byte : digest)
                checksum += fmt::format("{:02x}", byte);
            if (checksum != pack.sha256)
                throw std::runtime_error("The map pack failed SHA-256 verification.");
            if (canceled)
                throw std::runtime_error("Download canceled.");

            if (!MoveFileExW(partial.c_str(), archive.c_str(), MOVEFILE_REPLACE_EXISTING))
                throw std::runtime_error("Unable to install the map pack.");
            return {};
        } catch (const std::exception& error) {
            std::error_code ignored;
            std::filesystem::remove(partial, ignored);
            return canceled ? "Download canceled." : error.what();
        }
    }
#endif

    uint64_t hdTileKey(int x, int y, int z)
    {
        return (uint64_t(z) << 32) | (uint64_t(y) << 16) | uint64_t(x);
    }

    uint64_t hdChunkKey(int level, int x, int y, int z)
    {
        return (uint64_t(level) << 40) | hdTileKey(x, y, z);
    }

    std::string hdChunkName(int level, int x, int y, int z)
    {
        return fmt::format("satellite-{}-{}-{}-{}.png", level, x, y, z);
    }

    std::string hdAnimationName(int x, int y, int z)
    {
        return fmt::format("animation-{}-{}-{}.png", x, y, z);
    }

    bool hasManualPack(bool animations)
    {
        const std::string directory = animations ? HdAnimationDir : HdPackDir;
        const auto index = directory + "index.txt";
        if (!g_resources.fileExists(index))
            return false;

        try {
            const auto file = g_resources.openFile(index);
            if (file->size() == 0 || file->size() > MaxHdIndexBytes)
                return false;
            std::string contents(file->size(), '\0');
            if (file->read(contents.data(), 1, contents.size()) != contents.size())
                return false;
            std::istringstream input(std::move(contents));
            std::string magic;
            int version, chunkSize, pixelsPerTile;
            uint32_t dat, spr;
            size_t count;
            if (!(input >> magic >> version))
                return false;
            if (animations) {
                if (magic != "FONTICAKHDANIM" || version != 2)
                    return false;
            } else if (magic != "ASTRAHD" || version != 1 ||
                       !(input >> chunkSize >> pixelsPerTile) || chunkSize != HdChunkSize || pixelsPerTile != 32) {
                return false;
            }
            if (!(input >> dat >> spr >> count) || count == 0 || count > MaxHdIndexEntries)
                return false;
            // The original v1 export uses the same sprites but has no Global860 coverage.
            if (dat != 1277983123 || spr != 1277298068 || (!animations && count == 4702))
                return false;

            const auto files = g_resources.listDirectoryFiles(directory);
            if (files.size() < count + 1)
                return false;
            const std::unordered_set<std::string> names(files.begin(), files.end());
            for (size_t i = 0; i < count; ++i) {
                int x, y, z;
                if (animations) {
                    int frames, left, top, width, height, replace;
                    if (!(input >> x >> y >> z >> frames >> left >> top >> width >> height >> replace) ||
                        !names.contains(hdAnimationName(x, y, z)))
                        return false;
                } else {
                    int level;
                    std::string name;
                    if (!(input >> level >> x >> y >> z >> name) ||
                        name != hdChunkName(level, x, y, z) || !names.contains(name))
                        return false;
                }
            }
            std::string extra;
            return !(input >> extra);
        } catch (const std::exception&) {
            return false;
        }
    }

    std::string readHdFile(const std::string& path, uint32_t maxSize)
    {
        const auto file = g_resources.openFile(path);
        const auto size = file->size();
        if (size == 0 || size > maxSize)
            return {};

        std::string data(size, '\0');
        if (file->read(data.data(), 1, size) != static_cast<int>(size))
            return {};
        return data;
    }

    ImagePtr decodeHdPng(const std::string& path, const Size& expected, uint32_t maxSize)
    {
        try {
            const auto data = readHdFile(path, maxSize);
            const auto readBigEndian = [](const char* p) {
                const auto* bytes = reinterpret_cast<const uint8_t*>(p);
                return (uint32_t(bytes[0]) << 24) | (uint32_t(bytes[1]) << 16) |
                    (uint32_t(bytes[2]) << 8) | bytes[3];
            };
            if (data.size() < 33 || data.compare(0, 8, "\x89PNG\r\n\x1a\n", 8) != 0 ||
                data.compare(12, 4, "IHDR") != 0 ||
                readBigEndian(data.data() + 16) != static_cast<uint32_t>(expected.width()) ||
                readBigEndian(data.data() + 20) != static_cast<uint32_t>(expected.height()))
                return nullptr;

            // Reject animation and malformed chunk lengths before decoding.
            for (size_t offset = 8; offset + 12 <= data.size();) {
                const uint32_t length = readBigEndian(data.data() + offset);
                const std::string_view type(data.data() + offset + 4, 4);
                if (length > data.size() - offset - 12 || type == "acTL" || type == "fcTL" ||
                    type == "fdAT" || (type == "IHDR" && (offset != 8 || length != 13)))
                    return nullptr;

                offset += length + 12;
                if (type == "IEND" && length == 0 && offset == data.size())
                    return Image::loadPNG(data.data(), data.size());
            }
        } catch (const std::exception&) {
            // A missing or unreadable chunk leaves the classic map visible.
        }
        return nullptr;
    }
}

// Immutable while decoder jobs are running. Each worker reads its own SPR stream
// so the minimap never seeks a stream used by the game renderer.
struct CompactHdMap
{
    std::vector<std::vector<uint32_t>> sequences;

    struct Command
    {
        int16_t x, y;
        uint32_t sequence;
    };
    static_assert(sizeof(Command) == 8);

    template<typename T>
    static T take(std::string_view& data)
    {
        if (data.size() < sizeof(T))
            throw std::runtime_error("truncated minimap data");
        T value;
        std::memcpy(&value, data.data(), sizeof(value));
        data.remove_prefix(sizeof(value));
        return value;
    }

    static uint32_t readSprite(std::string_view& data)
    {
        const auto id = take<uint32_t>(data);
        if (id > static_cast<uint32_t>(g_sprites.getSpritesCount()))
            throw std::runtime_error("invalid minimap sprite");
        return id;
    }

    CompactHdMap(std::string_view data, std::string_view phases)
    {
        if (data.empty())
            throw std::runtime_error("missing sprite sequences");
        while (!data.empty()) {
            const auto count = take<uint8_t>(data);
            if (!count || count > 64 || sequences.size() >= 65536)
                throw std::runtime_error("invalid sprite sequence");
            sequences.emplace_back(1, readSprite(data));
            // Existing v2 installs can reuse their map without enabling the bundled phases.
            for (unsigned i = 1; i < count; ++i)
                take<uint32_t>(data);
        }
        while (!phases.empty()) {
            auto& ids = sequences.at(take<uint16_t>(phases));
            const auto count = take<uint8_t>(phases);
            if (!count || count >= 64 || ids.size() != 1)
                throw std::runtime_error("invalid animation sequence");
            for (unsigned i = 0; i < count; ++i)
                ids.push_back(readSprite(phases));
        }
    }

    std::pair<ImagePtr, bool> render(uint64_t key, uint64_t tick) const
    {
        try {
            const int level = key >> 40;
            const int x = (key & 0xffff) / 16;
            const int y = ((key >> 16) & 0xffff) / 16;
            const int z = (key >> 32) & 0xff;
            auto result = std::make_shared<Image>(Size(HdChunkPixels));
            bool animated = false;
            FileStreamPtr file;
            static thread_local std::unordered_map<uint32_t, ImagePtr> sprites;
            const auto draw = [&](Command cmd, int cx, int cy) {
                const auto& ids = sequences.at(cmd.sequence);
                animated |= ids.size() > 1;
                const auto id = ids[tick % ids.size()];
                if (!id)
                    return;
                if (sprites.size() >= 4096)
                    sprites.clear();
                auto& image = sprites[id];
                if (!image) {
                    if (!file)
                        file = g_resources.openFile("/things/860/Tibia.spr");
                    image = SpriteManager::decodeSprite(id, file, 8, 32, false);
                    if (!image)
                        return;
                }
                // A sprite crossing a chunk edge is present in both command lists.
                // Sample only the part owned by this chunk.
                const auto src = image->getPixelData();
                const auto dst = result->getPixelData();
                const int ox = (cx - x) * HdChunkPixels;
                const int oy = (cy - y) * HdChunkPixels;
                for (int sy = level / 2; sy < 32; sy += level) {
                    const int py = cmd.y + sy;
                    if (py < 0 || py >= HdChunkPixels)
                        continue;
                    for (int sx = level / 2; sx < 32; sx += level) {
                        const int px = cmd.x + sx;
                        const auto pixel = src + 4 * (sy * 32 + sx);
                        if (px >= 0 && px < HdChunkPixels && pixel[3])
                            std::memcpy(dst + 4 * (((oy + py) / level) * HdChunkPixels + (ox + px) / level), pixel, 4);
                    }
                }
            };

            // Each block contains sixteen length-prefixed 16x16 tile lists.
            for (int gy = y / 4; gy <= (y + level - 1) / 4; ++gy) {
                for (int gx = x / 4; gx <= (x + level - 1) / 4; ++gx) {
                    const auto path = fmt::format("{}blocks/{}-{}-{}.bin", HdPackDir, z, gx, gy);
                    if (!g_resources.fileExists(path))
                        continue;
                    const auto bytes = readHdFile(path, 1024 * 1024);
                    std::string_view block(bytes);
                    for (int i = 0; i < 16; ++i) {
                        const auto length = take<uint32_t>(block);
                        if (length > block.size() || length % sizeof(Command))
                            return {};
                        auto commands = block.substr(0, length);
                        block.remove_prefix(length);
                        const int cx = gx * 4 + i % 4, cy = gy * 4 + i / 4;
                        if (cx < x || cy < y || cx >= x + level || cy >= y + level)
                            continue;
                        while (!commands.empty())
                            draw(take<Command>(commands), cx, cy);
                    }
                }
            }
            return { result, animated };
        } catch (const std::exception& e) {
            g_logger.warning("Unable to render Global860 minimap chunk: {}", e.what());
            return {};
        }
    }
};

using OtmmTiles = std::array<MinimapTile, MMBLOCK_SIZE * MMBLOCK_SIZE>;

static bool decodeOtmmBlock(OtmmTiles& tiles, const uint8_t* data, const uint16_t length)
{
    unsigned long size = sizeof(tiles);
    return uncompress(reinterpret_cast<uint8_t*>(tiles.data()), &size, data, length) == Z_OK && size == sizeof(tiles);
}

static TexturePtr renderClassicBlock(const MinimapTile* personal, const std::vector<uint8_t>* background)
{
    OtmmTiles base;
    const bool hasBase = background && decodeOtmmBlock(base, background->data(), static_cast<uint16_t>(background->size()));
    auto image = std::make_shared<Image>(Size(MMBLOCK_SIZE, MMBLOCK_SIZE));

    bool shouldDraw = false;
    for (uint_fast8_t x = 0; x < MMBLOCK_SIZE; ++x) {
        for (uint_fast8_t y = 0; y < MMBLOCK_SIZE; ++y) {
            const auto i = y * MMBLOCK_SIZE + x;
            uint8_t c = personal ? personal[i].color : UINT8_MAX;
            if (c == UINT8_MAX && hasBase)
                c = base[i].color;

            Color col = Color::black;
            if (c != UINT8_MAX) {
                col = Color::from8bit(c);
                shouldDraw = true;
            }

            image->setPixel(x, y, col);
        }
    }

    return shouldDraw ? std::make_shared<Texture>(image, true, false) : nullptr;
}

void MinimapBlock::update(const std::vector<uint8_t>* background)
{
    if (!m_mustUpdate)
        return;
    m_texture = renderClassicBlock(m_tiles.data(), background);
    m_mustUpdate = false;
}

void MinimapBlock::updateTile(const int x, const int y, const MinimapTile& tile)
{
    auto& current = getTile(x, y);
    if (current.color != tile.color)
        m_mustUpdate = true;
    if (current.hasFlag(MinimapTileFogExplored) != tile.hasFlag(MinimapTileFogExplored))
        ++m_fogRevision;
    current = tile;
}

TexturePtr Minimap::getFogTexture(const Position& pos)
{
    std::array<MinimapBlock*, 9> neighbors{};
    std::array<uint64_t, 9> revisions{};
    for (int dy = -1; dy <= 1; ++dy) {
        for (int dx = -1; dx <= 1; ++dx) {
            const Position neighbor(pos.x + dx * MMBLOCK_SIZE, pos.y + dy * MMBLOCK_SIZE, pos.z);
            if (!neighbor.isMapPosition() || !hasBlock(neighbor))
                continue;

            const int index = (dy + 1) * 3 + dx + 1;
            neighbors[index] = &getBlock(neighbor);
            revisions[index] = neighbors[index]->getFogRevision() + 1;
        }
    }
    if (std::ranges::none_of(neighbors, [](const auto* block) { return block != nullptr; }))
        return nullptr;

    const auto key = hdTileKey(pos.x, pos.y, pos.z);
    const auto cached = m_fogChunks.find(key);
    if (cached != m_fogChunks.end()) {
        m_fogChunkOrder.splice(m_fogChunkOrder.end(), m_fogChunkOrder, cached->second.order);
        if (cached->second.revisions == revisions)
            return cached->second.texture;
    }

    // Sample across chunk boundaries so the gradient continues without seams.
    constexpr int radius = 3;
    constexpr int size = MMBLOCK_SIZE + 2;
    constexpr int stride = size + 2 * radius;
    std::array<bool, stride * stride> explored{};
    for (int y = 0; y < stride; ++y) {
        for (int x = 0; x < stride; ++x) {
            const int localX = x + MMBLOCK_SIZE - radius - 1;
            const int localY = y + MMBLOCK_SIZE - radius - 1;
            auto* block = neighbors[(localY / MMBLOCK_SIZE) * 3 + localX / MMBLOCK_SIZE];
            explored[y * stride + x] = block && block->getTile(localX, localY).hasFlag(MinimapTileFogExplored);
        }
    }

    auto mask = std::make_shared<Image>(Size(size, size));
    for (int y = 0; y < size; ++y) {
        for (int x = 0; x < size; ++x) {
            const int center = (y + radius) * stride + x + radius;
            int distanceSquared = explored[center] ? 0 : radius * radius;
            for (int dy = -radius + 1; dy < radius && distanceSquared > 1; ++dy) {
                for (int dx = -radius + 1; dx < radius; ++dx) {
                    const int distance = dx * dx + dy * dy;
                    if (distance < distanceSquared && explored[center + dy * stride + dx])
                        distanceSquared = distance;
                }
            }
            const float t = std::sqrt(static_cast<float>(distanceSquared)) / radius;
            const int alpha = std::lround(UnexploredFogShade.a() * t * t * (3.f - 2.f * t));
            mask->setPixel(x, y, Color(0, 0, 0, alpha));
        }
    }
    auto texture = std::make_shared<Texture>(mask);
    texture->setSmooth(true);
    if (cached != m_fogChunks.end()) {
        cached->second.revisions = revisions;
        cached->second.texture = texture;
    } else {
        if (m_fogChunks.size() >= 1024) {
            m_fogChunks.erase(m_fogChunkOrder.front());
            m_fogChunkOrder.pop_front();
        }
        m_fogChunkOrder.push_back(key);
        m_fogChunks.emplace(key, FogChunk{ revisions, texture, std::prev(m_fogChunkOrder.end()) });
    }
    return texture;
}

void Minimap::init() {
    m_tileBlocks.resize(g_gameConfig.getMapMaxZ() + 1);
    m_baseBlocks.resize(m_tileBlocks.size());
}

void Minimap::terminate()
{
    cancelPackDownload();
    if (m_packDownload.valid())
        m_packDownload.wait();
    hdDecodePool().wait();
    clean();
}

bool Minimap::mountDownloadedPack(bool animations)
{
    auto& mounted = m_mountedPackPaths[animations];
    if (!mounted.empty())
        return true;
    if (g_resources.getWriteDir().empty())
        return false;

    std::error_code error;
    const auto& pack = HdPacks[animations];
    auto path = archivePath(animations);
    if (std::filesystem::file_size(path, error) != pack.size) {
        if (animations)
            return false;
        path = path.parent_path() / "global860-compact-v2.zip";
        if (std::filesystem::file_size(path, error) != 97588901)
            return false;
    }
    const auto utf8Path = path.generic_u8string();
    const std::string mountPath(utf8Path.begin(), utf8Path.end());
    if (!PHYSFS_mount(mountPath.c_str(), HdPackDir, 0))
        return false;
    if (animations ? !g_resources.fileExists("/data/minimap_hd/phases.bin")
                   : !g_resources.fileExists("/data/minimap_hd/global860.txt") ||
                     !g_resources.fileExists("/data/minimap_hd/sequences.bin")) {
        PHYSFS_unmount(mountPath.c_str());
        return false;
    }
    mounted = mountPath;
    m_reloadHdIndex = true;
    return true;
}

bool Minimap::canUninstallPack(bool animations) const
{
    return !m_mountedPackPaths[animations].empty() || !manualPackPath(animations).empty();
}

std::string Minimap::uninstallPack(bool animations)
{
    if (m_packDownload.valid())
        return "Wait for the current download to finish.";
    if (!canUninstallPack(animations))
        return "No removable map pack was found in the client data folder.";

    auto& mounted = m_mountedPackPaths[animations];
    hdDecodePool().wait();
    std::error_code error;
    if (mounted.empty()) {
        const auto path = manualPackPath(animations);
        const auto dataDir = animations ? path.parent_path().parent_path() : path.parent_path();
        const std::string backupName = animations ? "minimap_hd-animation-backup" : "minimap_hd-backup";
        auto backup = dataDir / backupName;
        for (unsigned suffix = 1; std::filesystem::exists(backup, error); ++suffix)
            backup = dataDir / (backupName + "-" + std::to_string(suffix));
        if (error)
            return "Unable to assign a backup folder for the map pack.";
        std::filesystem::rename(path, backup, error);
        if (error)
            return "Unable to move the map pack to its backup folder.";
    } else {
        if (!PHYSFS_unmount(mounted.c_str()))
            return "The map pack is in use. Try again in a moment.";
        std::filesystem::remove(std::filesystem::u8path(mounted), error);
        mounted.clear();
        if (error) {
            mountDownloadedPack(animations);
            return "Unable to delete the map pack from disk.";
        }
    }
    m_reloadHdIndex = true;
    m_packDownloadError.clear();
    return {};
}

int Minimap::getPackDownloadSizeKb(bool animations) const
{
    return static_cast<int>((HdPacks[animations].size + 500) / 1000);
}

std::string Minimap::getPackDownloadStatus(bool animations)
{
    if (!m_packChecked[animations] && !g_resources.getWriteDir().empty()) {
        m_packChecked[animations] = true;
        mountDownloadedPack(animations);
    }
    if (animations == m_downloadingAnimations && m_packDownload.valid()) {
        if (m_packDownload.wait_for(std::chrono::seconds(0)) != std::future_status::ready)
            return m_cancelPackDownload ? "canceling" : "downloading";

        m_packDownloadError = m_packDownload.get();
        if (m_packDownloadError.empty() && !mountDownloadedPack(animations))
            m_packDownloadError = "Unable to open the downloaded map pack.";
    }
    if (!m_mountedPackPaths[animations].empty() || hasManualPack(animations))
        return "installed";
    return m_downloadingAnimations == animations ? m_packDownloadError : std::string{};
}

bool Minimap::startPackDownload(bool animations)
{
    if (m_packDownload.valid() || getPackDownloadStatus(animations) == "installed")
        return false;
    m_downloadingAnimations = animations;
#ifdef WIN32
    if (animations && getPackDownloadStatus(false) != "installed") {
        m_packDownloadError = "Install the Global860 HD map first.";
        return false;
    }
    if (animations && m_mountedPackPaths[false].empty()) {
        m_packDownloadError = "These animations require the compact Global860 map.";
        return false;
    }
    if (g_resources.getWriteDir().empty()) {
        m_packDownloadError = "The client data directory is unavailable.";
        return false;
    }
    m_cancelPackDownload = false;
    m_packDownloadProgress = 0;
    m_packDownloadError.clear();
    m_packDownload = g_asyncDispatcher.submit_task([this, animations, archive = archivePath(animations)] {
        return downloadHdPack(HdPacks[animations], archive, m_cancelPackDownload, m_packDownloadProgress);
    });
    return true;
#else
    m_packDownloadError = "In-client map downloads are available on Windows.";
    return false;
#endif
}

void Minimap::cancelPackDownload()
{
    m_cancelPackDownload = true;
}

void Minimap::clean()
{
    clearHdTerrain();
    m_fogChunks.clear();
    m_fogChunkOrder.clear();
    SpinLock::Guard lock(m_lock);
    for (uint_fast8_t i = 0; i <= g_gameConfig.getMapMaxZ(); ++i)
        m_tileBlocks[i].clear();
    for (auto& floor : m_baseBlocks)
        floor.clear();
}

void Minimap::clearHdTerrain()
{
    std::scoped_lock lock(m_hdMutex);
    m_hdTiles.clear();
    m_hdTileOrder.clear();
    m_hdItemCount = 0;
}

void Minimap::addHdView()
{
    if (m_hdViewCount.fetch_add(1) != 0)
        return;

    for (const auto& tile : g_map.getTiles())
        updateHdTile(tile->getPosition(), tile);
}

void Minimap::removeHdView()
{
    if (m_hdViewCount.fetch_sub(1) == 1)
        clearHdTerrain();
}

void Minimap::updateHdTile(const Position& pos, const TilePtr& tile)
{
    if (m_hdViewCount == 0 || !pos.isMapPosition())
        return;

    auto items = tile ? tile->getItems() : std::vector<ItemPtr>{};
    if (items.size() > 64)
        items.clear();

    const auto key = hdTileKey(pos.x, pos.y, pos.z);
    std::scoped_lock lock(m_hdMutex);
    if (m_hdViewCount == 0)
        return;

    if (const auto it = m_hdTiles.find(key); it != m_hdTiles.end()) {
        const auto& old = it->second.items;
        if (items.size() == old.size() && std::equal(items.begin(), items.end(), old.begin(),
            [](const ItemPtr& a, const ItemPtr& b) {
                return a->getId() == b->getId() && a->getCountOrSubType() == b->getCountOrSubType();
            })) {
            m_hdTileOrder.splice(m_hdTileOrder.end(), m_hdTileOrder, it->second.order);
            return;
        }
        m_hdItemCount -= old.size();
        m_hdTileOrder.erase(it->second.order);
        m_hdTiles.erase(it);
    }

    if (items.empty())
        return;

    for (auto& item : items) {
        auto snapshot = Item::create(item->getId());
        snapshot->setCountOrSubType(item->getCountOrSubType());
        snapshot->setPosition(pos);
        item = std::move(snapshot);
    }

    while (m_hdTiles.size() >= MaxHdTiles || m_hdItemCount + items.size() > MaxHdItems) {
        const auto oldest = m_hdTileOrder.front();
        m_hdItemCount -= m_hdTiles.at(oldest).items.size();
        m_hdTiles.erase(oldest);
        m_hdTileOrder.pop_front();
    }
    m_hdItemCount += items.size();
    m_hdTileOrder.push_back(key);
    const auto pickupables = std::ranges::count_if(items, [](const ItemPtr& item) { return item->isPickupable(); });
    m_hdTiles.emplace(key, HdTile{ std::move(items), std::prev(m_hdTileOrder.end()), static_cast<size_t>(pickupables) });
}

void Minimap::loadHdIndex()
{
    const auto signatures = std::pair{ g_things.getDatSignature(), g_sprites.getSignature() };
    if (m_hdIndexChecked && signatures == m_hdSignatures)
        return;

    m_hdIndexChecked = true;
    m_hdSignatures = signatures;
    m_compactMap.reset();
    m_hdIndex.clear();
    m_hdLevels.fill(false);
    m_hdAnimations.clear();
    m_hdAnimationIndexChecked = false;
    ++m_hdIndexRevision;

    const bool compact = g_resources.fileExists("/data/minimap_hd/global860.txt");
    const std::string path = std::string(HdPackDir) + (compact ? "global860.txt" : "index.txt");
    if (!g_resources.fileExists(path))
        return;

    try {
        std::istringstream input(readHdFile(path, MaxHdIndexBytes));
        std::string magic;
        int version, chunkSize, pixelsPerTile;
        uint32_t datSignature, sprSignature;
        size_t count;
        if (!(input >> magic >> version >> chunkSize >> pixelsPerTile >> datSignature >> sprSignature >> count) ||
            magic != (compact ? "GLOBAL860" : "ASTRAHD") || version != 1 || chunkSize != HdChunkSize || pixelsPerTile != 32 ||
            count == 0 || count > MaxHdIndexEntries)
            throw std::runtime_error("invalid index header");

        if (std::pair{ datSignature, sprSignature } != signatures)
            throw std::runtime_error("the pack uses different DAT/SPR assets");

        std::unordered_set<uint64_t> index;
        std::array<bool, 11> levels{};
        for (size_t i = 0; i < count; ++i) {
            int level, x, y, z;
            std::string name;
            if (!(input >> level >> x >> y >> z) || level < 1 || level > 1024 ||
                (level & (level - 1)) || x < 0 || x >= 65536 || y < 0 || y >= 65536 ||
                z < 0 || z > g_gameConfig.getMapMaxZ() ||
                x % (HdChunkSize * level) || y % (HdChunkSize * level) ||
                (!compact && (!(input >> name) || name != hdChunkName(level, x, y, z))) ||
                !index.insert(hdChunkKey(level, x, y, z)).second)
                throw std::runtime_error("invalid or duplicate chunk");

            levels[std::countr_zero(static_cast<unsigned>(level))] = true;
        }
        std::string extra;
        if (input >> extra)
            throw std::runtime_error("unexpected trailing index data");

        if (compact) {
            const auto phases = g_resources.fileExists("/data/minimap_hd/phases.bin")
                ? readHdFile("/data/minimap_hd/phases.bin", 1024 * 1024) : std::string{};
            m_compactMap = std::make_shared<CompactHdMap>(readHdFile("/data/minimap_hd/sequences.bin", 1024 * 1024), phases);
        }
        m_hdIndex = std::move(index);
        m_hdLevels = levels;
    } catch (const std::exception& e) {
        g_logger.warning("HD minimap: could not load {} ({})", path, e.what());
    }
}

Size Minimap::HdAnimation::atlasSize() const
{
    const int columns = std::min(4, frames);
    const int rows = (frames + columns - 1) / columns;
    return { columns * (crop.width() + 2), rows * (crop.height() + 2) };
}

void Minimap::loadHdAnimationIndex()
{
    if (m_hdAnimationIndexChecked)
        return;
    m_hdAnimationIndexChecked = true;
    const auto path = std::string(HdAnimationDir) + "index.txt";
    if (!g_resources.fileExists(path))
        return;

    try {
        std::istringstream input(readHdFile(path, 4 * 1024 * 1024));
        std::string magic;
        int version;
        uint32_t dat, spr;
        size_t count;
        if (!(input >> magic >> version >> dat >> spr >> count) ||
            magic != "FONTICAKHDANIM" || version != 2 || std::pair{ dat, spr } != m_hdSignatures ||
            count > m_hdIndex.size())
            throw std::runtime_error("invalid animation index header");

        std::unordered_map<uint64_t, HdAnimation> animations;
        for (size_t i = 0; i < count; ++i) {
            int x, y, z, frames, left, top, width, height, replace;
            if (!(input >> x >> y >> z >> frames >> left >> top >> width >> height >> replace) ||
                x < 0 || x >= 65536 || y < 0 || y >= 65536 || z < 0 || z > g_gameConfig.getMapMaxZ() ||
                frames < 2 || frames > MaxHdAnimationFrames || left < 0 || left >= HdChunkPixels ||
                top < 0 || top >= HdChunkPixels || width < 1 || width > HdChunkPixels - left ||
                height < 1 || height > HdChunkPixels - top || (replace != 0 && replace != 1) ||
                (replace && (left != 0 || top != 0 || width != HdChunkPixels || height != HdChunkPixels)))
                throw std::runtime_error("invalid animation chunk");

            const auto key = hdChunkKey(1, x, y, z);
            if (!m_hdIndex.contains(key) ||
                !animations.emplace(key, HdAnimation{ Rect(left, top, width, height), frames, replace != 0 }).second)
                throw std::runtime_error("unknown or duplicate animation chunk");
        }
        std::string extra;
        if (input >> extra)
            throw std::runtime_error("unexpected trailing animation data");
        m_hdAnimations = std::move(animations);
    } catch (const std::exception& e) {
        g_logger.warning("HD minimap: could not load {} ({})", path, e.what());
    }
}

bool Minimap::drawHdAnimation(uint64_t key, const RectF& dest, uint64_t tick, MinimapHdCache& cache)
{
    const auto metadata = m_hdAnimations.find(key);
    if (metadata == m_hdAnimations.end())
        return false;

    const auto& [crop, frames, replace] = metadata->second;
    auto it = cache.animations.find(key);
    if (it == cache.animations.end()) {
        int pixels = 0;
        size_t pending = 0;
        for (const auto& [cachedKey, entry] : cache.animations) {
            pending += entry.decode.valid();
            if (entry.decode.valid() || entry.texture)
                pixels += m_hdAnimations.at(cachedKey).atlasSize().area();
        }
        const auto size = metadata->second.atlasSize();
        const int maxTextureSize = g_graphics.getMaxTextureSize();
        auto& decoder = hdDecodePool();
        if (pending >= MaxHdAnimationDecodes || decoder.get_tasks_total() >= MaxQueuedHdDecodes ||
            pixels + size.area() > MaxHdAnimationPixels ||
            size.width() > maxTextureSize || size.height() > maxTextureSize)
            return false;

        const auto path = HdAnimationDir + hdAnimationName(key & 0xffff, (key >> 16) & 0xffff, (key >> 32) & 0xff);
        cache.animations[key].decode = decoder.submit_task([path, size] {
            return decodeHdPng(path, size, 20 * 1024 * 1024);
        });
        return false;
    }

    auto& decode = it->second.decode;
    auto& texture = it->second.texture;
    if (decode.valid() && decode.wait_for(std::chrono::seconds(0)) == std::future_status::ready) {
        if (const auto image = decode.get()) {
            texture = std::make_shared<Texture>(image);
            texture->setSmooth(true);
        }
    }
    if (!texture)
        return false;

    if (!replace)
        drawMinimapTexture(dest, cache.textures.at(key).texture, Color::white);

    const float sx = dest.width() / HdChunkPixels;
    const float sy = dest.height() / HdChunkPixels;
    const RectF target(dest.left() + crop.left() * sx, dest.top() + crop.top() * sy,
                       crop.width() * sx, crop.height() * sy);
    const int phase = tick % frames;
    const int columns = std::min(4, frames);
    const RectF source((phase % columns) * (crop.width() + 2) + 1.f,
                       (phase / columns) * (crop.height() + 2) + 1.f, crop.width(), crop.height());
    const auto coords = std::make_shared<CoordsBuffer>(12);
    coords->addRect(target, source);
    g_drawPool.addTexturedCoordsBuffer(texture, coords, Color::white);
    return true;
}

MinimapProjection::MinimapProjection(const Rect& viewport, const Position& center, float scale, const PointF& offset) :
    m_center(center.x, center.y),
    m_origin(viewport.left() + (viewport.width() - scale) * 0.5f + offset.x,
             viewport.top() + (viewport.height() - scale) * 0.5f + offset.y),
    m_scale(scale)
{
}

PointF MinimapProjection::tileEdgeFloat(const Point& world) const
{
    return PointF(m_origin.x + (world.x - m_center.x) * m_scale,
                  m_origin.y + (world.y - m_center.y) * m_scale);
}

Point MinimapProjection::tileEdge(const Point& world) const
{
    const auto edge = tileEdgeFloat(world);
    return Point(std::lround(edge.x), std::lround(edge.y));
}

RectF MinimapProjection::tileRect(const Point& world, const Size& size) const
{
    const auto edge = tileEdgeFloat(world);
    const auto end = tileEdgeFloat(world + size.toPoint());
    return RectF(edge.x, edge.y, end.x - edge.x, end.y - edge.y);
}

void drawMinimapTexture(const RectF& dest, const TexturePtr& texture, const Color& tint)
{
    const auto coords = std::make_shared<CoordsBuffer>(12);
    coords->addRect(dest, RectF(0.f, 0.f, texture->getWidth(), texture->getHeight()));
    g_drawPool.addTexturedCoordsBuffer(texture, coords, tint);
}

Point MinimapProjection::tileCenter(const Point& world) const
{
    return Point(std::floor(m_origin.x + (world.x - m_center.x + 0.5f) * m_scale),
                 std::floor(m_origin.y + (world.y - m_center.y + 0.5f) * m_scale));
}

Point MinimapProjection::screenTile(const Point& screen) const
{
    return m_center + Point(std::floor((screen.x + 0.5f - m_origin.x) / m_scale),
                            std::floor((screen.y + 0.5f - m_origin.y) / m_scale));
}

std::vector<Rect> Minimap::drawHdPack(const Rect& screenRect, const Position& center, const Color& color,
                                     const PointF& offset, float scale, bool zooming, bool animateItems, MinimapHdCache& cache)
{
    const auto drawFallback = [&] {
        draw(screenRect, center, scale, color, offset);
        return std::vector<Rect>{};
    };
    if (!g_things.isDatLoaded() || !g_sprites.isLoaded())
        return drawFallback();
    if (m_reloadHdIndex.exchange(false))
        m_hdIndexChecked = false;
    loadHdIndex();
    if (cache.revision != m_hdIndexRevision) {
        cache = {};
        cache.revision = m_hdIndexRevision;
    }
    if (m_hdIndex.empty())
        return drawFallback();

    const int floor = center.z;
    const MinimapProjection projection(screenRect, center, scale, offset);
    for (auto it = cache.decodes.begin(); it != cache.decodes.end();) {
        if (it->second.wait_for(std::chrono::seconds(0)) != std::future_status::ready) {
            ++it;
            continue;
        }

        auto [image, animated] = it->second.get();
        if (m_hdIndex.contains(it->first)) {
            if (cache.textures.size() == MaxHdTextures) {
                cache.textures.erase(cache.order.front());
                cache.order.pop_front();
            }
            TexturePtr texture;
            if (image && image->getSize() == Size(512, 512)) {
                texture = std::make_shared<Texture>(image, false, false);
                if (image->getBpp() == 4)
                    texture->enableMipmaps(true);
            }
            cache.order.push_back(it->first);
            cache.textures.emplace(it->first, MinimapHdCache::Chunk{ std::move(texture), std::prev(cache.order.end()), animated });
        }
        it = cache.decodes.erase(it);
    }

    struct VisibleChunk
    {
        uint64_t key;
        RectF screen;
        Rect world;
    };
    // Invert the same projection used to draw the chunks, including camera motion.
    const Rect bounds = screenRect.expanded(1);
    const RectF floatBounds(bounds.x(), bounds.y(), bounds.width(), bounds.height());
    const Point first = projection.screenTile(bounds.topLeft());
    const Point last = projection.screenTile(bounds.bottomRight());
    const int left = std::max(0, first.x);
    const int top = std::max(0, first.y);
    const int right = std::min(65535, last.x);
    const int bottom = std::min(65535, last.y);
    const auto visibleChunks = [&](int level) {
        std::vector<VisibleChunk> chunks;
        const int span = HdChunkSize * level;
        for (int y = top / span * span; y <= bottom; y += span) {
            for (int x = left / span * span; x <= right; x += span) {
                const auto key = hdChunkKey(level, x, y, floor);
                if (!m_hdIndex.contains(key))
                    continue;

                const auto rect = projection.tileRect(Point(x, y), Size(span, span));
                if (rect.intersects(floatBounds))
                    chunks.push_back({ key, rect, Rect(x, y, span, span) });
            }
        }
        return chunks;
    };

    const auto requestChunks = [&](const std::vector<VisibleChunk>& chunks, int level) {
        auto& decoder = hdDecodePool();
        for (const auto& chunk : chunks) {
            if (const auto it = cache.textures.find(chunk.key); it != cache.textures.end()) {
                cache.order.splice(cache.order.end(), cache.order, it->second.order);
            } else if (cache.decodes.size() < MaxHdDecodes && !cache.decodes.contains(chunk.key) &&
                       decoder.get_tasks_total() < MaxQueuedHdDecodes) {
                const auto path = HdPackDir + hdChunkName(level, chunk.world.left(), chunk.world.top(), floor);
                cache.decodes.emplace(chunk.key, decoder.submit_task([path, map = m_compactMap, level, key = chunk.key] {
                    if (map && level < 16)
                        return map->render(key, 0);
                    return std::pair{ decodeHdPng(path, Size(HdChunkPixels, HdChunkPixels), 4 * 1024 * 1024), false };
                }));
            }
        }
    };

    std::vector<VisibleChunk> detail;
    std::vector<VisibleChunk> overview;
    std::vector<VisibleChunk> ready;
    std::vector<VisibleChunk> held;
    int detailLevel = 0;
    int overviewLevel = 0;
    int readyLevel = 0;
    for (size_t i = 0; i < m_hdLevels.size(); ++i) {
        if (!m_hdLevels[i])
            continue;

        const int level = 1 << i;
        const float chunkPixels = HdChunkSize * level * scale;
        // Base detail on the viewport size, so dragging across a chunk boundary cannot switch it.
        const int columns = int(std::ceil(bounds.width() / chunkPixels)) + 1;
        const int rows = int(std::ceil(bounds.height() / chunkPixels)) + 1;
        const bool preferred = columns * rows <= MaxHdDetailChunks &&
            (chunkPixels >= 64 || i + 1 == m_hdLevels.size() || !m_hdLevels[i + 1]);
        const bool holdLevel = zooming && level == cache.displayedLevel &&
            static_cast<size_t>(columns * rows) <= MaxHdTextures;
        if (!preferred && !holdLevel)
            continue;

        auto chunks = visibleChunks(level);
        if (chunks.empty())
            continue;

        const bool complete = (holdLevel || ready.empty()) && std::ranges::all_of(chunks, [&](const VisibleChunk& chunk) {
                const auto it = cache.textures.find(chunk.key);
                return it != cache.textures.end() && it->second.texture != nullptr;
            });
        if (holdLevel && complete)
            held = chunks;
        if (!preferred)
            continue;

        if (detail.empty()) {
            detailLevel = level;
            detail = chunks;
        }
        if (ready.empty() && complete) {
            ready = chunks;
            readyLevel = level;
        }
        // Compact levels below 16 require compositing sprites. Use a prebuilt
        // overview for the initial view so it cannot starve the detail jobs.
        if (overview.empty() && (!m_compactMap || level >= 16) && chunkPixels >= std::max(bounds.width(), bounds.height())) {
            overviewLevel = level;
            overview = std::move(chunks);
        }
        if (!zooming && !overview.empty() && !ready.empty())
            break;
    }
    if (detail.empty() && held.empty()) {
        cache.animations.clear();
        return drawFallback();
    }

    if (!overview.empty() && overviewLevel != detailLevel)
        requestChunks(overview, overviewLevel);
    // Load sharper chunks during the animation instead of waiting for the zoom to finish.
    requestChunks(detail, detailLevel);

    // Keep the current image until a sharper level is ready across the entire viewport.
    const bool keepHeld = !held.empty() && (ready.empty() || cache.displayedLevel <= readyLevel);
    const auto& displayed = keepHeld ? held : !ready.empty() ? ready : !overview.empty() ? overview : detail;
    const int displayedLevel = keepHeld ? cache.displayedLevel : readyLevel ? readyLevel : overviewLevel ? overviewLevel : detailLevel;
    const bool animate = animateItems && displayedLevel == 1;
    if (animate && !m_compactMap)
        loadHdAnimationIndex();
    std::erase_if(cache.animations, [&](const auto& entry) {
        if (entry.second.decode.valid() &&
            entry.second.decode.wait_for(std::chrono::seconds(0)) != std::future_status::ready)
            return false;
        return !animate || std::ranges::none_of(displayed, [&](const auto& chunk) { return chunk.key == entry.first; });
    });
    const auto animationTick = animate ? g_clock.millis() / std::max<int>(1, g_gameConfig.getItemTicksPerFrame()) : 0;
    // The surface overview has transparent margins at the end of the exported sea.
    if (m_compactMap && floor == 7 && displayedLevel >= 16 && (keepHeld || !ready.empty()))
        g_drawPool.addFilledRect(screenRect, Color(38, 74, 160));
    else
        draw(screenRect, center, scale, color, offset);
    std::vector<Rect> coverage;
    for (const auto& chunk : displayed) {
        const auto it = cache.textures.find(chunk.key);
        if (it == cache.textures.end() || !it->second.texture)
            continue;
        cache.order.splice(cache.order.end(), cache.order, it->second.order);
        if (animate && m_compactMap && it->second.animated) {
            auto& frame = cache.animations[chunk.key];
            if (frame.decode.valid() && frame.decode.wait_for(std::chrono::seconds(0)) == std::future_status::ready) {
                if (const auto image = frame.decode.get()) {
                    frame.texture = std::make_shared<Texture>(image);
                    frame.texture->enableMipmaps(true);
                }
            }
            auto& decoder = hdDecodePool();
            if (!zooming && !frame.decode.valid() && frame.tick != animationTick && decoder.get_tasks_total() < MaxQueuedHdDecodes) {
                frame.tick = animationTick;
                frame.decode = decoder.submit_task([map = m_compactMap, key = chunk.key, animationTick] {
                    return map->render(key, animationTick).first;
                });
            }
            drawMinimapTexture(chunk.screen, frame.texture ? frame.texture : it->second.texture, Color::white);
        } else if (!animate || m_compactMap || !drawHdAnimation(chunk.key, chunk.screen, animationTick, cache))
            drawMinimapTexture(chunk.screen, it->second.texture, Color::white);
        coverage.push_back(chunk.world);
    }
    if (!coverage.empty())
        cache.displayedLevel = displayedLevel;
    return coverage;
}

void Minimap::setWalkView(const UIMinimapPtr& widget, bool enabled)
{
    std::erase_if(m_walkViews, [&](const auto& entry) {
        const auto view = entry.lock();
        return !view || view == widget;
    });
    if (enabled)
        m_walkViews.emplace_back(widget);
}

void Minimap::onCameraMove() const
{
    for (const auto& entry : m_walkViews) {
        if (const auto view = entry.lock())
            view->updateWalkOffset();
    }
}

void Minimap::drawHd(const Rect& screenRect, const Position& mapCenter, float scale, const Color& color, bool live,
                     const PointF& offset, bool zooming, bool animationsEnabled, bool showFloorItems, MinimapHdCache& cache)
{
    if (screenRect.isEmpty() || !mapCenter.isMapPosition()) {
        draw(screenRect, mapCenter, scale, color, offset);
        return;
    }

    const MinimapProjection projection(screenRect, mapCenter, scale, offset);
    const auto oldClip = g_drawPool.getClipRect();
    const auto clip = oldClip.isValid() ? screenRect.intersection(oldClip) : screenRect;
    if (clip.isEmpty())
        return;
    g_drawPool.setClipRect(clip);
    const bool animateItems = animationsEnabled && scale >= HdAnimationScale;
    const auto packedAreas = drawHdPack(screenRect, mapCenter, color, offset, scale, zooming, animateItems, cache);

    const int spriteSize = g_gameConfig.getSpriteSize();
    const auto view = Rect(projection.screenTile(screenRect.topLeft()),
                           projection.screenTile(screenRect.bottomRight())).expanded(4);
    if (scale >= 2.f && spriteSize > 0 && (live || showFloorItems)) {
        struct VisibleTile
        {
            Point position;
            std::vector<ItemPtr> items;
            bool drawTerrain;
            bool drawPickupables;
        };

        const bool scanViewport = view.size().area() <= 4096;
        std::vector<VisibleTile> tiles;
        size_t itemCount = 0;
        {
            std::scoped_lock lock(m_hdMutex);
            const auto collect = [&](const Point& tile, const HdTile& snapshot) {
                const bool drawTerrain = live && scanViewport &&
                    std::ranges::none_of(packedAreas, [&](const Rect& area) { return area.contains(tile); });
                const bool drawPickupables = showFloorItems && snapshot.pickupables > 0 &&
                    g_map.isAwareOfPosition(Position(tile.x, tile.y, mapCenter.z));
                const size_t visibleItems = (drawTerrain ? snapshot.items.size() - snapshot.pickupables : 0) +
                    (drawPickupables ? snapshot.pickupables : 0);
                if (visibleItems == 0)
                    return;

                itemCount += visibleItems;
                if (itemCount > 8192)
                    return;
                m_hdTileOrder.splice(m_hdTileOrder.end(), m_hdTileOrder, snapshot.order);
                tiles.push_back({ tile, snapshot.items, drawTerrain, drawPickupables });
            };

            if (scanViewport) {
                for (int y = std::max(0, view.top()); y <= std::min(65535, view.bottom()) && itemCount <= 8192; ++y) {
                    for (int x = std::max(0, view.left()); x <= std::min(65535, view.right()) && itemCount <= 8192; ++x) {
                        if (const auto it = m_hdTiles.find(hdTileKey(x, y, mapCenter.z)); it != m_hdTiles.end())
                            collect(Point(x, y), it->second);
                    }
                }
            } else {
                // Wide views still show nearby items without scanning every tile on the screen.
                for (const auto& [key, snapshot] : m_hdTiles) {
                    if ((key >> 32) != mapCenter.z)
                        continue;
                    const Point tile(key & 0xffff, (key >> 16) & 0xffff);
                    if (view.contains(tile))
                        collect(tile, snapshot);
                    if (itemCount > 8192)
                        break;
                }
            }
        }

        if (itemCount <= 8192) {
            if (!scanViewport) {
                std::ranges::sort(tiles, [](const VisibleTile& a, const VisibleTile& b) {
                    return std::tie(a.position.y, a.position.x) < std::tie(b.position.y, b.position.x);
                });
            }

            const auto oldScale = g_drawPool.getScaleFactor();
            const float spriteScale = scale / spriteSize;
            const float pickupSize = std::max(scale, 4.f);
            const float pickupScale = pickupSize / spriteSize;
            const int pickupInset = static_cast<int>((scale - pickupSize) / 2);
            g_drawPool.setScaleFactor(spriteScale);
            for (const auto& [position, items, drawTerrain, drawPickupables] : tiles) {
                const auto dest = projection.tileEdge(position);
                int elevation = 0;
                const auto drawItem = [&](const ItemPtr& item, int itemElevation) {
                    const auto itemPos = dest - Point(itemElevation, itemElevation) * spriteScale;
                    if (item->isPickupable()) {
                        if (drawPickupables) {
                            // Keep small loot sprites legible at normal minimap zoom.
                            g_drawPool.setScaleFactor(pickupScale);
                            item->drawMinimap(itemPos + Point(pickupInset, pickupInset), animateItems);
                            g_drawPool.setScaleFactor(spriteScale);
                        }
                    } else if (drawTerrain) {
                        item->drawMinimap(itemPos, animateItems);
                    }
                };
                const auto drawStackItem = [&](const ItemPtr& item) {
                    drawItem(item, elevation);
                    elevation = std::min<int>(elevation + item->getElevation(), g_gameConfig.getTileMaxElevation());
                };

                for (const auto& item : items) {
                    if (item->isGround() || item->isGroundBorder() || item->isOnBottom())
                        drawStackItem(item);
                }
                for (auto it = items.rbegin(); it != items.rend(); ++it) {
                    if ((*it)->isCommon())
                        drawStackItem(*it);
                }
                for (const auto& item : items) {
                    if (item->isOnTop())
                        drawItem(item, 0);
                }
            }
            g_drawPool.setScaleFactor(oldScale);
        }
    }
    g_drawPool.setClipRect(oldClip);
}

void Minimap::draw(const Rect& screenRect, const Position& mapCenter, const float scale, const Color& color, const PointF& offset)
{
    if (screenRect.isEmpty())
        return;

    const auto oldClipRect = g_drawPool.getClipRect();
    const auto clip = oldClipRect.isValid() ? screenRect.intersection(oldClipRect) : screenRect;
    if (clip.isEmpty())
        return;
    g_drawPool.setClipRect(clip);

    g_drawPool.addFilledRect(screenRect, color);

    if (MMBLOCK_SIZE * scale > 1 && mapCenter.isMapPosition()) {
        const MinimapProjection projection(screenRect, mapCenter, scale, offset);
        const auto blockOff = getBlockOffset(projection.screenTile(clip.topLeft()));
        const auto lastBlock = getBlockOffset(projection.screenTile(clip.bottomRight()));

        SpinLock::Guard lock(m_lock);
        const auto& blocks = m_tileBlocks[mapCenter.z];
        auto& base = m_baseBlocks[mapCenter.z];
        const auto drawBlock = [&](const Position& pos) {
            const auto index = getBlockIndex(pos);
            const auto bg = base.find(index);
            TexturePtr texture;
            if (const auto it = blocks.find(index); it != blocks.end()) {
                it->second->update(bg == base.end() ? nullptr : &bg->second.data);
                texture = it->second->getTexture();
            } else if (bg != base.end()) {
                auto& block = bg->second;
                if (!block.decoded) {
                    block.texture = renderClassicBlock(nullptr, &block.data);
                    block.decoded = true;
                }
                texture = block.texture;
            }
            if (texture) {
                const auto topLeft = projection.tileEdge(Point(pos.x, pos.y));
                const auto bottomRight = projection.tileEdge(Point(pos.x + MMBLOCK_SIZE, pos.y + MMBLOCK_SIZE));
                const Rect dest(topLeft, Size(bottomRight.x - topLeft.x, bottomRight.y - topLeft.y));
                g_drawPool.addTexturedRect(dest, texture, Rect(0, 0, MMBLOCK_SIZE, MMBLOCK_SIZE));
            }
        };

        // Project each shared edge once, avoiding accumulated rounding gaps at fractional zoom.
        const auto columns = (lastBlock.x - blockOff.x) / MMBLOCK_SIZE + 1;
        const auto rows = (lastBlock.y - blockOff.y) / MMBLOCK_SIZE + 1;
        if (static_cast<uint64_t>(columns) * rows > blocks.size() + base.size()) {
            const auto drawVisible = [&](uint32_t index) {
                const auto pos = getIndexPosition(index, mapCenter.z);
                if (pos.x >= blockOff.x && pos.x <= lastBlock.x && pos.y >= blockOff.y && pos.y <= lastBlock.y)
                    drawBlock(pos);
            };
            for (const auto& entry : blocks)
                drawVisible(entry.first);
            for (const auto& entry : base)
                if (!blocks.contains(entry.first))
                    drawVisible(entry.first);
        } else {
            for (int y = std::max(0, blockOff.y); y <= std::min(65535, lastBlock.y); y += MMBLOCK_SIZE)
                for (int x = std::max(0, blockOff.x); x <= std::min(65535, lastBlock.x); x += MMBLOCK_SIZE)
                    drawBlock(Position(x, y, mapCenter.z));
        }
    }

    g_drawPool.setClipRect(oldClipRect);
}

void Minimap::drawFog(const Rect& screenRect, const Position& mapCenter, float scale, const PointF& offset)
{
    if (screenRect.isEmpty() || !mapCenter.isMapPosition() || scale <= 0.f)
        return;

    const auto oldClip = g_drawPool.getClipRect();
    const auto clip = oldClip.isValid() ? screenRect.intersection(oldClip) : screenRect;
    if (clip.isEmpty())
        return;
    g_drawPool.setClipRect(clip);

    const MinimapProjection projection(screenRect, mapCenter, scale, offset);
    const auto project = [&](const Point& origin, const Size& size) {
        const auto topLeft = projection.tileEdge(origin);
        const auto end = projection.tileEdge(origin + size.toPoint());
        return Rect(topLeft, Size(end.x - topLeft.x, end.y - topLeft.y));
    };

    // The mask follows world tiles through pan and zoom. Only changed blocks rebuild it.
    // Include the adjacent tile at either edge to account for pixel rounding.
    const Point pixel(1, 1);
    const auto first = getBlockOffset(projection.screenTile(clip.topLeft() - pixel));
    const auto last = projection.screenTile(clip.bottomRight() + pixel);
    constexpr int maxFogBlocks = 4096;
    const auto columns = (last.x - first.x) / MMBLOCK_SIZE + 1;
    const auto rows = (last.y - first.y) / MMBLOCK_SIZE + 1;
    if (int64_t(columns) * rows > maxFogBlocks) {
        g_drawPool.addFilledRect(clip, UnexploredFogShade);
        g_drawPool.setClipRect(oldClip);
        return;
    }
    for (int y = first.y; y <= last.y; y += MMBLOCK_SIZE) {
        for (int x = first.x; x <= last.x; x += MMBLOCK_SIZE) {
            const auto dest = project(Point(x, y), Size(MMBLOCK_SIZE, MMBLOCK_SIZE));
            if (!dest.isValid())
                continue;
            const Position pos(x, y, mapCenter.z);
            if (pos.isMapPosition()) {
                if (const auto texture = getFogTexture(pos)) {
                    g_drawPool.addTexturedRect(dest, texture, Rect(1, 1, MMBLOCK_SIZE, MMBLOCK_SIZE));
                    continue;
                }
            }
            g_drawPool.addFilledRect(dest, UnexploredFogShade);
        }
    }

    g_drawPool.setClipRect(oldClip);
}

Point Minimap::getTilePoint(const Position& pos, const Rect& screenRect, const Position& mapCenter, const float scale, const PointF& offset)
{
    if (screenRect.isEmpty() || pos.z != mapCenter.z)
        return { -1 };

    return MinimapProjection(screenRect, mapCenter, scale, offset).tileCenter(Point(pos.x, pos.y));
}

Position Minimap::getTilePosition(const Point& point, const Rect& screenRect, const Position& mapCenter, const float scale, const PointF& offset)
{
    if (screenRect.isEmpty())
        return {};

    const auto pos2d = MinimapProjection(screenRect, mapCenter, scale, offset).screenTile(point);
    return { pos2d.x, pos2d.y, mapCenter.z };
}

Rect Minimap::getTileRect(const Position& pos, const Rect& screenRect, const Position& mapCenter, const float scale, const PointF& offset)
{
    if (screenRect.isEmpty() || pos.z != mapCenter.z)
        return {};

    const int tileSize = g_gameConfig.getSpriteSize() * scale;

    Rect tileRect(0, 0, tileSize, tileSize);
    tileRect.moveCenter(getTilePoint(pos, screenRect, mapCenter, scale, offset));
    return tileRect;
}

void Minimap::revealFog(const Position& center)
{
    if (!center.isMapPosition())
        return;

    const auto range = g_map.getAwareRange();
    const int radius = std::min({ range.left, range.right, range.top, range.bottom });
    for (int dy = -radius; dy <= radius; ++dy) {
        for (int dx = -radius; dx <= radius; ++dx) {
            const Position pos(center.x + dx, center.y + dy, center.z);
            if (dx * dx + dy * dy > radius * radius || !pos.isMapPosition())
                continue;

            auto& block = getBlock(pos);
            auto tile = block.getTile(pos.x, pos.y);
            if (tile.hasFlag(MinimapTileFogExplored))
                continue;

            tile.flags |= MinimapTileFogExplored;
            block.updateTile(pos.x, pos.y, tile);
            block.justSaw();
        }
    }
}

void Minimap::updateTile(const Position& pos, const TilePtr& tile)
{
    updateHdTile(pos, tile);
    MinimapTile minimapTile;
    minimapTile.flags = MinimapTileWasSeen;
    if (tile) {
        minimapTile.color = tile->getMinimapColorByte();
        if (!tile->isWalkable(true))
            minimapTile.flags |= MinimapTileNotWalkable;
        if (!tile->isPathable())
            minimapTile.flags |= MinimapTileNotPathable;
        minimapTile.speed = std::min<int>(static_cast<int>(std::ceil(tile->getGroundSpeed() / 10.f)), UINT8_MAX);
    } else {
        minimapTile.flags |= MinimapTileNotWalkable | MinimapTileNotPathable;
    }

    MinimapBlock& block = getBlock(pos);
    minimapTile.flags |= block.getTile(pos.x, pos.y).flags & MinimapTileFogExplored;
    block.updateTile(pos.x, pos.y, minimapTile);
    block.justSaw();
}

const MinimapTile& Minimap::getTile(const Position& pos)
{
    if (pos.z <= g_gameConfig.getMapMaxZ() && hasBlock(pos)) {
        MinimapBlock& block = getBlock(pos);
        const auto& offsetPos = getBlockOffset(Point(pos.x, pos.y));
        return block.getTile(pos.x - offsetPos.x, pos.y - offsetPos.y);
    }
    return nulltile;
}

std::pair<MinimapBlock_ptr, MinimapTile> Minimap::threadGetTile(const Position& pos)
{
    SpinLock::Guard lock(m_lock);

    if (pos.z <= g_gameConfig.getMapMaxZ() && hasBlock(pos)) {
        const auto& block = m_tileBlocks[pos.z][getBlockIndex(pos)];
        if (block) {
            const auto& offsetPos = getBlockOffset(Point(pos.x, pos.y));
            return std::make_pair(block, block->getTile(pos.x - offsetPos.x, pos.y - offsetPos.y));
        }
    }
    return std::make_pair(nullptr, nulltile);
}

bool Minimap::loadImage(const std::string& fileName, const Position& topLeft, float colorFactor)
{
    // non pathable colors
    static Color nonPathableColors[] = {
       "#ffff00"sv, // yellow
    };

    // non walkable colors
    static Color nonWalkableColors[] = {
       "#000000"sv, // oil, black
       "#006600"sv, // trees, dark green
       "#ff3300"sv, // walls, red
       "#666666"sv, // mountain, grey
       "#ff6600"sv, // lava, orange
       "#00ff00"sv, // positon
       "#ccffff"sv, // ice, very light blue
    };

    if (colorFactor <= .01f)
        colorFactor = 1.f;

    try {
        const ImagePtr image = Image::load(fileName);

        const uint8_t waterc = Color::to8bit("#3300cc"sv);

        for (int_fast32_t y = -1; ++y < image->getHeight();) {
            for (int_fast32_t x = -1; ++x < image->getWidth();) {
                Color color = *(uint32_t*)image->getPixel(x, y);
                uint8_t c = Color::to8bit(color * colorFactor);
                int flags = 0;

                if (c == waterc || color.a() == 0) {
                    flags |= MinimapTileNotWalkable;
                    c = UINT8_MAX; // alpha
                }

                if (flags != 0) {
                    for (const Color& col : nonWalkableColors) {
                        if (col == color) {
                            flags |= MinimapTileNotWalkable;
                            break;
                        }
                    }
                }

                if (flags != 0) {
                    for (const Color& col : nonPathableColors) {
                        if (col == color) {
                            flags |= MinimapTileNotPathable;
                            break;
                        }
                    }
                }

                if (c == UINT8_MAX)
                    continue;

                Position pos(topLeft.x + x, topLeft.y + y, topLeft.z);
                MinimapBlock& block = getBlock(pos);
                const auto& offsetPos = getBlockOffset(Point(pos.x, pos.y));
                MinimapTile& tile = block.getTile(pos.x - offsetPos.x, pos.y - offsetPos.y);
                if (!(tile.flags & MinimapTileWasSeen)) {
                    tile.color = c;
                    tile.flags = flags;
                    block.mustUpdate();
                }
            }
        }
        return true;
    } catch (const stdext::exception& e) {
        g_logger.error("failed to load OTMM minimap: {}", e.what());
        return false;
    }
}

void Minimap::saveImage(const std::string&, const Rect&)
{
    //TODO
}

bool Minimap::loadOtmm(const std::string& fileName)
{
    return loadOtmmFile(fileName, false);
}

bool Minimap::loadBaseOtmm(const std::string& fileName)
{
    return loadOtmmFile(fileName, true);
}

bool Minimap::loadOtmmFile(const std::string& fileName, const bool base)
{
    try {
        const FileStreamPtr fin = g_resources.openFile(fileName);
        if (!fin)
            throw Exception("unable to open file");

        fin->cache();

        const uint32_t signature = fin->getU32();
        if (signature != OTMM_SIGNATURE)
            throw Exception("invalid OTMM file");

        const uint16_t start = fin->getU16();
        const uint16_t version = fin->getU16();
        const auto flags = fin->getU32();

        switch (version) {
            case 1:
            {
                fin->getString(); // description
                break;
            }
            default:
                throw Exception("OTMM version not supported");
        }

        fin->seek(start);

        constexpr uint32_t blockSize = MMBLOCK_SIZE * MMBLOCK_SIZE * sizeof(MinimapTile);
        std::vector<uint8_t> compressBuffer(compressBound(blockSize));
        OtmmTiles saved;
        decltype(m_baseBlocks) background(base ? m_tileBlocks.size() : 0);

        while (true) {
            Position pos;
            pos.x = fin->getU16();
            pos.y = fin->getU16();
            pos.z = fin->getU8();

            // end of file or file is corrupted
            if (!pos.isValid() || pos.z >= g_gameConfig.getMapMaxZ() + 1)
                break;

            const uint16_t len = fin->getU16();
            if (len == 0 || len > compressBuffer.size() || fin->read(compressBuffer.data(), 1, len) != len)
                throw Exception("invalid OTMM block length");

            // The bundled map supplies colors only, never exploration or pathfinding data.
            if (base) {
                background[pos.z][getBlockIndex(pos)].data.assign(compressBuffer.begin(), compressBuffer.begin() + len);
                continue;
            }
            if (!decodeOtmmBlock(saved, compressBuffer.data(), len))
                throw Exception("invalid OTMM block data");

            MinimapBlock& block = getBlock(pos);
            auto& tiles = block.getTiles();
            for (size_t i = 0; i < tiles.size(); ++i) {
                auto& tile = tiles[i];
                const bool explored = tile.hasFlag(MinimapTileFogExplored) ||
                    saved[i].hasFlag(MinimapTileFogExplored) ||
                    (!(flags & OtmmCircularFog) && saved[i].hasFlag(MinimapTileWasSeen));
                // A map packet may arrive before the Lua login handler loads the file.
                if (!tile.hasFlag(MinimapTileWasSeen))
                    tile = saved[i];
                if (explored)
                    tile.flags |= MinimapTileFogExplored;
            }
            block.mustUpdate();
            block.justSaw();
        }

        fin->close();
        if (base) {
            SpinLock::Guard lock(m_lock);
            m_baseBlocks.swap(background);
            for (const auto& floor : m_tileBlocks)
                for (const auto& entry : floor)
                    entry.second->mustUpdate();
        }
        return true;
    } catch (const stdext::exception& e) {
        g_logger.error("failed to load OTMM minimap: {}", e.what());
        return false;
    }
}

void Minimap::saveOtmm(const std::string& fileName)
{
    try {
        const FileStreamPtr fin = g_resources.createFile(fileName);
        fin->cache();

        // header
        fin->addU32(OTMM_SIGNATURE);
        fin->addU16(0); // data start, will be overwritten later
        fin->addU16(OTMM_VERSION);
        fin->addU32(OtmmCircularFog);

        // version 1 header
        fin->addString("OTMM 1.0"); // description

        // go back and rewrite where the map data starts
        const uint32_t start = fin->tell();
        fin->seek(4);
        fin->addU16(start);
        fin->seek(start);

        constexpr uint32_t blockSize = MMBLOCK_SIZE * MMBLOCK_SIZE * sizeof(MinimapTile);
        constexpr uint32_t COMPRESS_LEVEL = 3;
        std::vector<uint8_t> compressBuffer(compressBound(blockSize));

        for (uint_fast8_t z = 0; z <= g_gameConfig.getMapMaxZ(); ++z) {
            for (const auto& [index, block] : m_tileBlocks[z]) {
                if (!block->wasSeen())
                    continue;

                const auto& pos = getIndexPosition(index, z);
                fin->addU16(pos.x);
                fin->addU16(pos.y);
                fin->addU8(pos.z);

                unsigned long len = blockSize;
                compress2(compressBuffer.data(), &len, (uint8_t*)&block->getTiles(), blockSize, COMPRESS_LEVEL);
                fin->addU16(len);
                fin->write(compressBuffer.data(), len);
            }
        }

        // end of file
        constexpr Position invalidPos;
        fin->addU16(invalidPos.x);
        fin->addU16(invalidPos.y);
        fin->addU8(invalidPos.z);

        fin->flush();

        fin->close();
    } catch (const stdext::exception& e) {
        g_logger.error("failed to save OTMM minimap: {}", e.what());
    }
}
