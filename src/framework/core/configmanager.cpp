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

#include "configmanager.h"
#include <INIReader.h>
#include <fstream>
#include <vector>
#include "resourcemanager.h"

ConfigManager g_configs;

void ConfigManager::init() {
    m_settings = std::make_shared<Config>();

    // Comment out or remove this line to skip loading config.ini.
    loadPublicConfig(g_resources.isPacked() && !g_resources.fileExists("/config.ini")
                         ? "/defaults/config.ini" : "config.ini");
}

void ConfigManager::terminate()
{
    if (m_settings) {
        // ensure settings are saved
        m_settings->save();

        m_settings->unload();
        m_settings = nullptr;
    }

    for (auto config : m_configs) {
        config->unload();
        config = nullptr;
    }

    m_configs.clear();
}

ConfigPtr ConfigManager::getSettings()
{
    return m_settings;
}

ConfigPtr ConfigManager::get(const std::string& file)
{
    for (const auto& config : m_configs) {
        if (config->getFileName() == file) {
            return config;
        }
    }
    return nullptr;
}

ConfigPtr ConfigManager::loadSettings(const std::string& file)
{
    if (file.empty()) {
        g_logger.error("Must provide a configuration file to load.");
    } else {
        if (m_settings->load(file)) {
            return m_settings;
        }
    }
    return nullptr;
}

ConfigPtr ConfigManager::create(const std::string& file)
{
    auto config = load(file);
    if (!config) {
        config = std::make_shared<Config>();

        config->load(file);
        config->save();

        m_configs.emplace_back(config);
    }
    return config;
}

ConfigPtr ConfigManager::load(const std::string& file)
{
    if (file.empty()) {
        g_logger.error("Must provide a configuration file to load.");
        return nullptr;
    }
    auto config = get(file);
    if (!config) {
        config = std::make_shared<Config>();

        if (config->load(file)) {
            m_configs.emplace_back(config);
        } else {
            // cannot load config
            config = nullptr;
        }
    }
    return config;
}

bool ConfigManager::unload(const std::string& file)
{
    if (auto config = get(file)) {
        config->unload();
        remove(config);
        config = nullptr;
        return true;
    }
    return false;
}

void ConfigManager::setRenderBackend(const std::string& backend)
{
    if (backend != "gl" && backend != "vulkan") {
        g_logger.warning("[config] unknown render backend '{}' - ignoring", backend);
        return;
    }

    m_publicConfig.graphics.renderBackend = backend;

    // Resolve the on-disk config.ini (CWD is unreliable; use absolute VFS path).
    std::string path;
    const std::string realDir = g_resources.getRealDir("/config.ini");
    if (!realDir.empty()) {
        path = realDir;
        if (!path.empty() && path.back() != '/' && path.back() != '\\')
            path.push_back('/');
        path += "config.ini";
    } else if (!g_resources.getWorkDir().empty()) {
        path = g_resources.getWorkDir() + "config.ini";
    } else {
        path = g_resources.getBinaryPath();
        const auto slash = path.find_last_of("/\\");
        path = (slash == std::string::npos) ? "config.ini" : path.substr(0, slash + 1) + "config.ini";
    }

    // Materialize the editable settings only when the player changes backend.
    if (g_resources.isPacked() && !g_resources.fileExists("/config.ini")) {
        std::ofstream defaults(path, std::ios::binary);
        defaults << g_resources.readFileContents("/defaults/config.ini");
        if (!defaults) {
            g_logger.warning("[config] cannot create {}", path);
            return;
        }
    }
    std::ifstream in(path);
    if (!in.is_open()) {
        g_logger.warning("[config] cannot open {} to write the backend", path);
        return;
    }

    std::vector<std::string> lines;
    std::string line;
    bool replaced = false;
    bool inGraphics = false;
    int graphicsInsertAt = -1;

    while (std::getline(in, line)) {
        const auto trimmedStart = line.find_first_not_of(" \t");
        const std::string view = trimmedStart == std::string::npos ? line : line.substr(trimmedStart);

        if (!view.empty() && view.front() == '[') {
            inGraphics = (view.rfind("[graphics]", 0) == 0);
            if (inGraphics)
                graphicsInsertAt = static_cast<int>(lines.size()) + 1;
        }

        if (view.rfind("renderBackend", 0) == 0) {
            lines.push_back("renderBackend = " + backend);
            replaced = true;
        } else {
            lines.push_back(line);
        }
    }
    in.close();

    if (!replaced) {
        const std::string entry = "renderBackend = " + backend;
        if (graphicsInsertAt >= 0 && graphicsInsertAt <= static_cast<int>(lines.size()))
            lines.insert(lines.begin() + graphicsInsertAt, entry);
        else {
            lines.emplace_back("[graphics]");
            lines.push_back(entry);
        }
    }

    std::ofstream out(path, std::ios::trunc);
    if (!out.is_open()) {
        g_logger.warning("[config] cannot write {}", path);
        return;
    }

    for (const auto& l : lines)
        out << l << '\n';

    g_logger.info("[config] render backend set to '{}' ({}) - takes effect after a client restart", backend, path);
}

void ConfigManager::remove(const ConfigPtr& config) { m_configs.remove(config); }

void ConfigManager::saveSettings()
{
    if (m_settings)
        m_settings->save();
}

void ConfigManager::loadPublicConfig(const std::string& fileName) {
    try {
        auto content = g_resources.readFileContents(fileName);
        INIReader reader(content.c_str(), content.size());

        if (reader.ParseError() < 0) {
            g_logger.error("Failed to read config otml '{}''", fileName);
            return;
        }

        m_publicConfig.graphics.maxAtlasSize = std::max<int>(2048, reader.GetInteger("graphics", "maxAtlasSize", m_publicConfig.graphics.maxAtlasSize));
        m_publicConfig.graphics.mapAtlasSize = reader.GetInteger("graphics", "mapAtlasSize", m_publicConfig.graphics.mapAtlasSize);
        m_publicConfig.graphics.foregroundAtlasSize = reader.GetInteger("graphics", "foregroundAtlasSize", m_publicConfig.graphics.foregroundAtlasSize);
        m_publicConfig.graphics.renderBackend = reader.Get("graphics", "renderBackend", m_publicConfig.graphics.renderBackend);

        m_publicConfig.font.widget = reader.Get("font", "widget", m_publicConfig.font.widget);
        m_publicConfig.font.staticText = reader.Get("font", "static-text", m_publicConfig.font.staticText);
        m_publicConfig.font.animatedText = reader.Get("font", "animated-text", m_publicConfig.font.animatedText);
        m_publicConfig.font.creatureText = reader.Get("font", "creature-text", m_publicConfig.font.creatureText);
    } catch (const std::exception& e) {
        g_logger.error("Failed to parse public config '{}': {}", fileName, e.what());
    }
}
