#pragma once

#include "MtsModel.hpp"
#include "MtsSolver.hpp"

#include <algorithm>
#include <cmath>
#include <iomanip>
#include <sstream>
#include <string>
#include <vector>

namespace oxo::mts {

namespace detail {

inline std::string Trim(const std::string &s) {
    const auto first = s.find_first_not_of(" \t\r\n");
    if (first == std::string::npos) return {};
    const auto last = s.find_last_not_of(" \t\r\n");
    return s.substr(first, last - first + 1);
}

inline bool ParseScalaPitchCents(const std::string &line, double &outCents) {
    std::string tok = Trim(line);
    if (tok.empty()) return false;
    // Scala allows trailing comment/whitespace after the first token.
    const auto sep = tok.find_first_of(" \t");
    if (sep != std::string::npos) tok = tok.substr(0, sep);

    const auto slash = tok.find('/');
    if (slash != std::string::npos) {
        try {
            const double num = std::stod(tok.substr(0, slash));
            const double den = std::stod(tok.substr(slash + 1));
            if (num <= 0.0 || den <= 0.0) return false;
            outCents = 1200.0 * std::log2(num / den);
            return std::isfinite(outCents);
        } catch (...) {
            return false;
        }
    }

    if (tok.find('.') != std::string::npos) {
        try {
            outCents = std::stod(tok);
            return std::isfinite(outCents);
        } catch (...) {
            return false;
        }
    }

    // Integer ratio (e.g. "2" means 2/1).
    try {
        const double val = std::stod(tok);
        if (val <= 0.0) return false;
        outCents = 1200.0 * std::log2(val);
        return std::isfinite(outCents);
    } catch (...) {
        return false;
    }
}

inline void DecomposeCentsToKnobs(double totalCents, NoteTuning &out) {
    // Round to nearest integer cent, then split into octave (-2..+2),
    // coarse (-12..+12), fine (-100..+100) keeping fine in [-50, +50] where possible.
    const int roundedCents = static_cast<int>(std::lround(totalCents));
    int totalSemitones = static_cast<int>(std::lround(static_cast<double>(roundedCents) / 100.0));
    int fine = roundedCents - totalSemitones * 100;

    int octave = 0;
    while (totalSemitones > kCoarseMax && octave < kOctaveMax) {
        totalSemitones -= 12;
        ++octave;
    }
    while (totalSemitones < kCoarseMin && octave > kOctaveMin) {
        totalSemitones += 12;
        --octave;
    }
    const int coarse = std::clamp(totalSemitones, kCoarseMin, kCoarseMax);
    fine = std::clamp(roundedCents - (octave * 12 + coarse) * 100, kFineMin, kFineMax);

    out.octave = octave;
    out.coarse = coarse;
    out.fine = fine;
    out.Clamp();
}

} // namespace detail

struct ScalaExport {
    std::string scl;
    std::string kbm;
};

// Export a scene to standard Scala .scl + .kbm pair.
// Active ("Yes") keys become the N scale degrees in .scl (with 2/1 octave
// period); .kbm maps all 12 pitch classes starting at the first active key,
// with 'x' for No and the target scale degree for Left/Right.
inline ScalaExport ExportScala(const Scene &scene, double masterTuneHz, const std::string &fallbackName = "Oxo MTS") {
    const double a4 = std::clamp(masterTuneHz, 400.0, 480.0);
    const SolvedTuning solved = Solve(scene, a4, false);
    const std::string desc = scene.name.empty() ? fallbackName : scene.name;

    std::vector<int> activePcs;
    std::array<int, kNoteCount> pcToDegree{};
    pcToDegree.fill(-1);
    for (int pc = 0; pc < kNoteCount; ++pc) {
        if (scene.notes[pc].play == PlayMode::Yes) {
            pcToDegree[pc] = static_cast<int>(activePcs.size());
            activePcs.push_back(pc);
        }
    }

    std::ostringstream scl;
    std::ostringstream kbm;
    scl << std::fixed << std::setprecision(4);
    kbm << std::fixed << std::setprecision(4);

    if (activePcs.empty()) {
        scl << "! Exported by Oxo MTS\n"
            << desc << "\n"
            << " 12\n"
            << "!\n";
        for (int i = 1; i <= 11; ++i) {
            scl << " " << (i * 100.0) << "\n";
        }
        scl << " 2/1\n";

        kbm << "! Exported by Oxo MTS\n"
            << "12\n0\n127\n60\n69\n" << a4 << "\n12\n";
        for (int i = 0; i < 12; ++i) kbm << "x\n";
        return {scl.str(), kbm.str()};
    }

    const int n = static_cast<int>(activePcs.size());
    const int refPc = activePcs[0];
    const int refMidi = 60 + refPc;
    const double refFreq = solved.freqs[refMidi];

    scl << "! Exported by Oxo MTS\n"
        << desc << "\n"
        << " " << n << "\n"
        << "!\n";
    for (int i = 1; i < n; ++i) {
        const double f = solved.freqs[60 + activePcs[i]];
        const double cents = 1200.0 * std::log2(f / refFreq);
        scl << " " << cents << "\n";
    }
    scl << " 2/1\n";

    kbm << "! Exported by Oxo MTS\n"
        << "! Size of map\n" << 12 << "\n"
        << "! First MIDI note number to retune\n" << 0 << "\n"
        << "! Last MIDI note number to retune\n" << 127 << "\n"
        << "! Middle note where the first entry of the mapping is mapped to\n" << refMidi << "\n"
        << "! Reference note for which frequency is given\n" << refMidi << "\n"
        << "! Frequency to tune the above note to\n" << refFreq << "\n"
        << "! Scale degree to consider as formal octave\n" << n << "\n"
        << "! Mapping\n";

    for (int offset = 0; offset < kNoteCount; ++offset) {
        const int pc = (refPc + offset) % kNoteCount;
        const PlayMode mode = scene.notes[pc].play;
        if (mode == PlayMode::No) {
            kbm << "x\n";
        } else if (mode == PlayMode::Yes) {
            kbm << pcToDegree[pc] << "\n";
        } else if (mode == PlayMode::Left) {
            // Because offset 0 is active (refPc), every Left key in offset 1..11
            // resolves to an active key within the same 0..offset-1 cycle.
            const int targetPc = solved.resolvedPitchClass[pc];
            kbm << pcToDegree[targetPc] << "\n";
        } else { // PlayMode::Right
            const int targetPc = solved.resolvedPitchClass[pc];
            const int targetOffset = (targetPc - refPc + kNoteCount) % kNoteCount;
            if (targetOffset == 0 && offset > 0) {
                // Wrapped up to refPc in the next octave -> degree N (2/1).
                kbm << n << "\n";
            } else {
                kbm << pcToDegree[targetPc] << "\n";
            }
        }
    }

    return {scl.str(), kbm.str()};
}

// Import a Scala .scl file (up to 12 notes per octave) and optional .kbm file
// into an Oxo MTS Scene.
inline bool ImportScala(const std::string &sclText,
                        const std::string *kbmText,
                        double masterTuneHz,
                        Scene &outScene,
                        std::string &outError) {
    const double a4 = std::clamp(masterTuneHz, 400.0, 480.0);

    // ---- Parse .scl ----
    std::vector<std::string> sclLines;
    {
        std::istringstream iss(sclText);
        std::string line;
        while (std::getline(iss, line)) {
            const std::string t = detail::Trim(line);
            if (!t.empty() && t[0] == '!') continue;
            sclLines.push_back(t);
        }
    }
    if (sclLines.size() < 2) {
        outError = "Invalid .scl file (missing header)";
        return false;
    }

    const std::string description = sclLines[0];
    int degreeCount = 0;
    try {
        degreeCount = std::stoi(sclLines[1]);
    } catch (...) {
        outError = "Invalid .scl note count";
        return false;
    }
    if (degreeCount <= 0 || degreeCount > kNoteCount) {
        outError = "Only scales with 1 to 12 notes per octave are supported (got " + std::to_string(degreeCount) + ")";
        return false;
    }

    // Collect non-empty pitch lines after count.
    std::vector<double> degrees;
    degrees.reserve(static_cast<size_t>(degreeCount) + 1);
    degrees.push_back(0.0); // degree 0 = unison
    for (size_t i = 2; i < sclLines.size() && static_cast<int>(degrees.size()) <= degreeCount; ++i) {
        if (sclLines[i].empty()) continue;
        double cents = 0.0;
        if (!detail::ParseScalaPitchCents(sclLines[i], cents)) {
            outError = "Failed to parse .scl pitch: " + sclLines[i];
            return false;
        }
        degrees.push_back(cents);
    }
    if (static_cast<int>(degrees.size()) != degreeCount + 1) {
        outError = "Incomplete .scl file (expected " + std::to_string(degreeCount) + " pitches)";
        return false;
    }
    const double periodCents = degrees.back();

    // ---- Parse optional .kbm ----
    int mapSize = kNoteCount;
    int middleNote = 60;
    int refNote = 69;
    double refFreq = a4;
    int formalOctave = degreeCount;
    std::vector<int> mapping; // -1 for unmapped ('x'), else degree index
    bool hasKbm = false;

    if (kbmText != nullptr && !kbmText->empty()) {
        std::vector<std::string> kbmLines;
        std::istringstream iss(*kbmText);
        std::string line;
        while (std::getline(iss, line)) {
            const std::string t = detail::Trim(line);
            if (t.empty() || t[0] == '!') continue;
            kbmLines.push_back(t);
        }
        if (kbmLines.size() < 7) {
            outError = "Invalid .kbm file (header too short)";
            return false;
        }
        try {
            mapSize = std::stoi(kbmLines[0]);
            // kbmLines[1] = firstNote, kbmLines[2] = lastNote
            middleNote = std::stoi(kbmLines[3]);
            refNote = std::stoi(kbmLines[4]);
            refFreq = std::stod(kbmLines[5]);
            formalOctave = std::stoi(kbmLines[6]);
        } catch (...) {
            outError = "Invalid .kbm header values";
            return false;
        }
        if (mapSize <= 0) mapSize = degreeCount;
        if (mapSize != kNoteCount) {
            outError = "Only 12-key .kbm mappings are supported (got size " + std::to_string(mapSize) + ")";
            return false;
        }
        if (formalOctave <= 0 || formalOctave > degreeCount) formalOctave = degreeCount;
        for (size_t i = 7; i < kbmLines.size() && static_cast<int>(mapping.size()) < mapSize; ++i) {
            const std::string &tok = kbmLines[i];
            if (tok == "x" || tok == "X") {
                mapping.push_back(-1);
            } else {
                try {
                    mapping.push_back(std::stoi(tok));
                } catch (...) {
                    mapping.push_back(-1);
                }
            }
        }
        while (static_cast<int>(mapping.size()) < mapSize) {
            mapping.push_back(-1);
        }
        hasKbm = true;
    }

    // ---- Build 12-note Scene ----
    Scene result;
    result.name = description.substr(0, 32);

    if (!hasKbm) {
        // Default mapping without .kbm: C = degree 0 (unshifted relative to 12-TET C4),
        // degrees 1..N-1 on keys 1..N-1, remaining keys muted (No).
        for (int pc = 0; pc < kNoteCount; ++pc) {
            if (pc < degreeCount) {
                const double expected12TetCents = pc * 100.0;
                const double deltaCents = degrees[pc] - expected12TetCents;
                result.notes[pc].play = PlayMode::Yes;
                detail::DecomposeCentsToKnobs(deltaCents, result.notes[pc]);
            } else {
                result.notes[pc].ResetAll();
                result.notes[pc].play = PlayMode::No;
            }
        }
        outScene = std::move(result);
        return true;
    }

    // Helper: scale cents for an arbitrary degree index (can be >= formalOctave).
    const double formalPeriod = degrees[formalOctave];
    auto degreeCents = [&](int deg) -> double {
        int oct = 0;
        int rem = deg;
        while (rem < 0) { rem += formalOctave; --oct; }
        while (rem >= formalOctave) { rem -= formalOctave; ++oct; }
        return oct * formalPeriod + degrees[rem];
    };

    // Determine degree offset at refNote so refNote sounds at refFreq.
    auto noteMapDegree = [&](int midiNote, bool &mapped) -> double {
        const int rel = midiNote - middleNote;
        int oct = rel / mapSize;
        int idx = rel % mapSize;
        if (idx < 0) { idx += mapSize; --oct; }
        const int entry = mapping[idx];
        if (entry < 0) {
            mapped = false;
            return 0.0;
        }
        mapped = true;
        return oct * formalPeriod + degreeCents(entry);
    };

    bool refMapped = false;
    double refScaleCents = noteMapDegree(refNote, refMapped);
    if (!refMapped) {
        refScaleCents = 0.0;
    }
    const double refMidiCentsFromA4 = 1200.0 * std::log2(std::max(refFreq, 1.0) / a4);
    (void)periodCents;

    // First pass: decode exact pitch & identify which pitch classes are primary Yes vs No.
    std::array<double, kNoteCount> pcFreqCentsFromA4{};
    std::array<int, kNoteCount> pcRawEntry{};
    pcRawEntry.fill(-1);

    for (int offset = 0; offset < kNoteCount; ++offset) {
        const int midi = middleNote + offset;
        const int pc = ((midi % kNoteCount) + kNoteCount) % kNoteCount;
        const int entry = mapping[offset];
        pcRawEntry[pc] = entry;
        if (entry < 0) {
            result.notes[pc].ResetAll();
            result.notes[pc].play = PlayMode::No;
            continue;
        }
        bool mapped = false;
        const double sc = noteMapDegree(midi, mapped);
        const double noteCentsFromA4 = refMidiCentsFromA4 + (sc - refScaleCents);
        const double stdCentsFromA4 = (midi - 69) * 100.0;
        pcFreqCentsFromA4[pc] = noteCentsFromA4;
        result.notes[pc].play = PlayMode::Yes;
        detail::DecomposeCentsToKnobs(noteCentsFromA4 - stdCentsFromA4, result.notes[pc]);
    }

    // Second pass: for each scale degree referenced by multiple keys in the
    // .kbm, pick the canonical "Yes" key as the one closest to standard 12-TET
    // (smallest |deltaCents|), so a key snapped Right (e.g. D# -> E) doesn't
    // steal canonical status from E just because it appears earlier in the map.
    std::array<bool, kNoteCount> isCanonicalYes{};
    for (int deg = 0; deg < formalOctave; ++deg) {
        int bestPc = -1;
        double bestAbsDelta = 1e9;
        for (int offset = 0; offset < kNoteCount; ++offset) {
            if (mapping[offset] != deg) continue;
            const int midi = middleNote + offset;
            const int pc = ((midi % kNoteCount) + kNoteCount) % kNoteCount;
            const double stdCents = (midi - 69) * 100.0;
            const double absDelta = std::abs(pcFreqCentsFromA4[pc] - stdCents);
            if (absDelta < bestAbsDelta - 1e-6) {
                bestAbsDelta = absDelta;
                bestPc = pc;
            }
        }
        if (bestPc >= 0) {
            isCanonicalYes[bestPc] = true;
        }
    }

    for (int offset = 0; offset < kNoteCount; ++offset) {
        const int midi = middleNote + offset;
        const int pc = ((midi % kNoteCount) + kNoteCount) % kNoteCount;
        const int entry = mapping[offset];
        if (entry < 0 || isCanonicalYes[pc]) continue;

        // Check if nearest canonical Yes to the left produces this exact frequency.
        bool matchedLeft = false;
        for (int d = 1; d <= kNoteCount; ++d) {
            const int cand = (pc - d + kNoteCount) % kNoteCount;
            if (!isCanonicalYes[cand]) continue;
            const double candHz = TunedNoteHz(midi - d, result.notes[cand], a4);
            const double thisHz = a4 * std::pow(2.0, pcFreqCentsFromA4[pc] / 1200.0);
            if (std::abs(1200.0 * std::log2(candHz / thisHz)) < 0.6) {
                result.notes[pc].ResetKnobs();
                result.notes[pc].play = PlayMode::Left;
                matchedLeft = true;
            }
            break;
        }
        if (matchedLeft) continue;

        // Check nearest canonical Yes to the right.
        for (int d = 1; d <= kNoteCount; ++d) {
            const int cand = (pc + d) % kNoteCount;
            if (!isCanonicalYes[cand]) continue;
            const double candHz = TunedNoteHz(midi + d, result.notes[cand], a4);
            const double thisHz = a4 * std::pow(2.0, pcFreqCentsFromA4[pc] / 1200.0);
            if (std::abs(1200.0 * std::log2(candHz / thisHz)) < 0.6) {
                result.notes[pc].ResetKnobs();
                result.notes[pc].play = PlayMode::Right;
            }
            break;
        }
    }

    outScene = std::move(result);
    return true;
}

} // namespace oxo::mts
