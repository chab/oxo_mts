#pragma once

#include "MtsModel.hpp"

#include <nlohmann/json.hpp>

#include <string>

namespace oxo::mts {

inline constexpr const char *kPresetFormat = "oxo_mts_preset";
inline constexpr const char *kSceneFormat = "oxo_mts_scene";
inline constexpr int kDocumentVersion = 1;

enum class DecodeError {
    Ok = 0,
    InvalidJson,
    WrongFormat,
    UnsupportedVersion,
};

inline nlohmann::json EncodeNote(const NoteTuning &n) {
    return nlohmann::json{
        {"fine", n.fine},
        {"coarse", n.coarse},
        {"octave", n.octave},
        {"play", PlayModeToString(n.play)},
        {"slide", n.slide},
    };
}

inline NoteTuning DecodeNote(const nlohmann::json &j) {
    NoteTuning n;
    if (!j.is_object()) return n;
    if (j.contains("fine") && j["fine"].is_number()) n.fine = j["fine"].get<int>();
    if (j.contains("coarse") && j["coarse"].is_number()) n.coarse = j["coarse"].get<int>();
    if (j.contains("octave") && j["octave"].is_number()) n.octave = j["octave"].get<int>();
    if (j.contains("play") && j["play"].is_string()) {
        n.play = PlayModeFromString(j["play"].get<std::string>());
    } else if (j.contains("play") && j["play"].is_number_integer()) {
        n.play = ClampPlayMode(j["play"].get<int>());
    }
    if (j.contains("slide") && j["slide"].is_boolean()) {
        n.slide = j["slide"].get<bool>();
    }
    n.Clamp();
    return n;
}

inline nlohmann::json EncodeScene(const Scene &s) {
    nlohmann::json notes = nlohmann::json::array();
    for (int i = 0; i < kNoteCount; ++i) {
        notes.push_back(EncodeNote(s.notes[i]));
    }
    return nlohmann::json{
        {"name", s.name},
        {"notes", std::move(notes)},
    };
}

inline Scene DecodeScene(const nlohmann::json &j) {
    Scene s;
    if (!j.is_object()) return s;
    if (j.contains("name") && j["name"].is_string()) {
        s.name = j["name"].get<std::string>();
    }
    if (j.contains("notes") && j["notes"].is_array()) {
        const auto &arr = j["notes"];
        const int count = std::min<int>(static_cast<int>(arr.size()), kNoteCount);
        for (int i = 0; i < count; ++i) {
            s.notes[i] = DecodeNote(arr[i]);
        }
    }
    s.Clamp();
    return s;
}

inline nlohmann::json EncodePresetJson(const Preset &preset) {
    nlohmann::json scenes = nlohmann::json::array();
    for (int i = 0; i < kSceneCount; ++i) {
        scenes.push_back(EncodeScene(preset.scenes[i]));
    }
    return nlohmann::json{
        {"format", kPresetFormat},
        {"version", kDocumentVersion},
        {"name", preset.name},
        {"master_tune_deci_hz", preset.masterTuneDeciHz},
        {"slide_time_ms", preset.slideTimeMs},
        {"active_scene", preset.activeScene},
        {"launch_grid_sixteenths", preset.launchGridSixteenths},
        {"bypass", preset.bypass},
        {"midi_scene_trigger", static_cast<int>(preset.midiSceneTrigger)},
        {"scenes", std::move(scenes)},
    };
}

inline std::string EncodePresetString(const Preset &preset, bool pretty = true) {
    return EncodePresetJson(preset).dump(pretty ? 2 : -1);
}

inline DecodeError DecodePresetJson(const nlohmann::json &j, Preset &out) {
    if (!j.is_object()) return DecodeError::InvalidJson;
    if (!j.contains("format") || !j["format"].is_string() ||
        j["format"].get<std::string>() != kPresetFormat) {
        return DecodeError::WrongFormat;
    }
    if (j.contains("version") && j["version"].is_number_integer() &&
        j["version"].get<int>() > kDocumentVersion) {
        return DecodeError::UnsupportedVersion;
    }

    Preset p;
    if (j.contains("name") && j["name"].is_string()) {
        p.name = j["name"].get<std::string>();
    }
    if (j.contains("master_tune_deci_hz") && j["master_tune_deci_hz"].is_number()) {
        p.masterTuneDeciHz = j["master_tune_deci_hz"].get<int>();
    } else if (j.contains("master_tune_hz") && j["master_tune_hz"].is_number()) {
        p.masterTuneDeciHz = static_cast<int>(std::lround(j["master_tune_hz"].get<double>() * 10.0));
    }
    if (j.contains("slide_time_ms") && j["slide_time_ms"].is_number()) {
        p.slideTimeMs = j["slide_time_ms"].get<int>();
    }
    if (j.contains("active_scene") && j["active_scene"].is_number_integer()) {
        p.activeScene = j["active_scene"].get<int>();
    }
    if (j.contains("launch_grid_sixteenths") && j["launch_grid_sixteenths"].is_number_integer()) {
        p.launchGridSixteenths = j["launch_grid_sixteenths"].get<int>();
    }
    if (j.contains("bypass") && j["bypass"].is_boolean()) {
        p.bypass = j["bypass"].get<bool>();
    }
    if (j.contains("midi_scene_trigger") && j["midi_scene_trigger"].is_number_integer()) {
        p.midiSceneTrigger = ClampMidiSceneTrigger(j["midi_scene_trigger"].get<int>());
    }
    if (j.contains("scenes") && j["scenes"].is_array()) {
        const auto &arr = j["scenes"];
        const int count = std::min<int>(static_cast<int>(arr.size()), kSceneCount);
        for (int i = 0; i < count; ++i) {
            p.scenes[i] = DecodeScene(arr[i]);
        }
    }
    p.Clamp();
    out = std::move(p);
    return DecodeError::Ok;
}

inline DecodeError DecodePresetString(const std::string &text, Preset &out) {
    const auto parsed = nlohmann::json::parse(text, nullptr, false);
    if (parsed.is_discarded()) return DecodeError::InvalidJson;
    return DecodePresetJson(parsed, out);
}

inline std::string EncodeSceneClipboardString(const Scene &scene) {
    nlohmann::json j{
        {"format", kSceneFormat},
        {"version", kDocumentVersion},
        {"scene", EncodeScene(scene)},
    };
    return j.dump(2);
}

inline DecodeError DecodeSceneClipboardString(const std::string &text, Scene &out) {
    const auto parsed = nlohmann::json::parse(text, nullptr, false);
    if (parsed.is_discarded() || !parsed.is_object()) return DecodeError::InvalidJson;
    if (!parsed.contains("format") || !parsed["format"].is_string() ||
        parsed["format"].get<std::string>() != kSceneFormat) {
        return DecodeError::WrongFormat;
    }
    if (parsed.contains("version") && parsed["version"].is_number_integer() &&
        parsed["version"].get<int>() > kDocumentVersion) {
        return DecodeError::UnsupportedVersion;
    }
    if (!parsed.contains("scene") || !parsed["scene"].is_object()) {
        return DecodeError::InvalidJson;
    }
    out = DecodeScene(parsed["scene"]);
    return DecodeError::Ok;
}

} // namespace oxo::mts
