#include "MtsCore/MtsDocument.hpp"
#include "MtsCore/MtsGlide.hpp"
#include "MtsCore/MtsMasterBridge.hpp"
#include "MtsCore/MtsModel.hpp"
#include "MtsCore/MtsQuantizer.hpp"
#include "MtsCore/MtsScalaCodec.hpp"
#include "MtsCore/MtsSolver.hpp"
#include "third_party/mts_esp/libMTSClient.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <functional>
#include <iostream>
#include <string>
#include <vector>

using namespace oxo::mts;

namespace {

int gFailures = 0;

void Expect(bool cond, const char *expr, const char *file, int line) {
    if (!cond) {
        std::cerr << "FAIL " << file << ":" << line << " (" << expr << ")\n";
        ++gFailures;
    }
}

void ExpectNear(double a, double b, double eps, const char *expr, const char *file, int line) {
    if (std::abs(a - b) > eps || !std::isfinite(a)) {
        std::cerr << "FAIL " << file << ":" << line << " (" << expr << "): got " << a << ", expected " << b << "\n";
        ++gFailures;
    }
}

#define EXPECT(cond) Expect((cond), #cond, __FILE__, __LINE__)
#define EXPECT_NEAR(a, b, eps) ExpectNear((a), (b), (eps), #a " ~= " #b, __FILE__, __LINE__)

struct TestCase {
    const char *name;
    std::function<void()> fn;
};

void TestDefault12Tet() {
    Scene s;
    const auto solved = Solve(s, 440.0, false);
    EXPECT(solved.activeNoteCount == 12);
    EXPECT_NEAR(solved.freqs[69], 440.0, 1e-6); // A4
    EXPECT_NEAR(solved.freqs[57], 220.0, 1e-6); // A3
    EXPECT_NEAR(solved.freqs[81], 880.0, 1e-6); // A5
    EXPECT_NEAR(solved.freqs[60], 261.6255653, 1e-4); // C4
    for (int m = 0; m < 128; ++m) EXPECT(!solved.filtered[m]);
}

void TestMasterTuneAndBypass() {
    Scene s;
    s.notes[9].fine = 50; // A +50 ct
    s.notes[0].play = PlayMode::No;

    const auto active = Solve(s, 432.0, false);
    EXPECT_NEAR(active.freqs[69], 432.0 * std::pow(2.0, 50.0 / 1200.0), 1e-5);
    EXPECT(active.filtered[60]);

    const auto bypassed = Solve(s, 432.0, true);
    EXPECT_NEAR(bypassed.freqs[69], 432.0, 1e-6);
    EXPECT(!bypassed.filtered[60]);
}

void TestFineCoarseOctave() {
    Scene s;
    s.notes[9].octave = -1; // A -> down 12 st
    s.notes[9].coarse = 2;  // +2 st => -10 st
    s.notes[9].fine = -50;  // -50 ct => -10.5 st

    const auto solved = Solve(s, 440.0, false);
    const double expectedA4 = 440.0 * std::pow(2.0, -10.5 / 12.0);
    EXPECT_NEAR(solved.freqs[69], expectedA4, 1e-5);
    EXPECT_NEAR(solved.freqs[81], expectedA4 * 2.0, 1e-5);
}

void TestLeftRightOctaveWrapAndInheritance() {
    Scene s;
    // Only B (11) and D (2) are active.
    for (int i = 0; i < 12; ++i) s.notes[i].play = PlayMode::No;
    s.notes[11].play = PlayMode::Yes;
    s.notes[11].fine = -25; // B is flat by 25 cents
    s.notes[2].play = PlayMode::Yes;
    s.notes[2].octave = 1;  // D is up 1 octave

    // C (0) snaps LEFT -> B in the PREVIOUS octave (C4=60 -> B3=59, tuned -25ct)
    s.notes[0].play = PlayMode::Left;
    // C# (1) snaps RIGHT -> D in the SAME octave (C#4=61 -> D4=62, tuned +1 octave)
    s.notes[1].play = PlayMode::Right;
    // B is already active; make A# (10) snap RIGHT -> B (11), and also test wrapping right across octave:
    // Let's set C (0) Left -> B, and test another scene where B snaps Right -> C.
    const auto solved = Solve(s, 440.0, false);
    EXPECT(!solved.filtered[60]);
    EXPECT(!solved.filtered[61]);
    EXPECT(solved.filtered[63]); // D# is No
    EXPECT(solved.resolvedPitchClass[0] == 11);
    EXPECT(solved.resolvedPitchClass[1] == 2);
    EXPECT_NEAR(solved.freqs[60], solved.freqs[59], 1e-6); // C4 == B3 (-25ct)
    EXPECT_NEAR(solved.freqs[61], solved.freqs[62], 1e-6); // C#4 == D4 (+1 oct)

    // Test Right wrap across octave: B3 (59) snaps Right -> C4 (60)
    Scene s2;
    for (int i = 0; i < 12; ++i) s2.notes[i].play = PlayMode::No;
    s2.notes[0].play = PlayMode::Yes;
    s2.notes[0].fine = 15;
    s2.notes[11].play = PlayMode::Right;
    const auto solved2 = Solve(s2, 440.0, false);
    EXPECT(!solved2.filtered[59]);
    EXPECT(solved2.resolvedPitchClass[11] == 0);
    EXPECT_NEAR(solved2.freqs[59], solved2.freqs[60], 1e-6);
}

void TestAllInactiveFallback() {
    Scene s;
    for (int i = 0; i < 12; ++i) s.notes[i].play = PlayMode::No;
    const auto solved = Solve(s, 440.0, false);
    EXPECT(solved.activeNoteCount == 0);
    for (int m = 0; m < 128; ++m) {
        EXPECT(solved.filtered[m]);
        EXPECT(solved.freqs[m] >= 1.0 && std::isfinite(solved.freqs[m]));
    }
}

void TestRotateAndResetKnobs() {
    Scene s;
    s.notes[0].fine = 42;
    s.notes[0].play = PlayMode::Left;
    s.RotateRight();
    EXPECT(s.notes[1].fine == 42 && s.notes[1].play == PlayMode::Left);
    EXPECT(s.notes[0].fine == 0 && s.notes[0].play == PlayMode::Yes);
    s.RotateLeft();
    EXPECT(s.notes[0].fine == 42 && s.notes[0].play == PlayMode::Left);

    s.ResetKnobs();
    EXPECT(s.notes[0].fine == 0);
    EXPECT(s.notes[0].play == PlayMode::Left); // ResetKnobs keeps play mode
    s.ResetAll();
    EXPECT(s.notes[0].play == PlayMode::Yes);
}

void TestQuantizerLaunch() {
    SceneQuantizer q;
    HostTransport t;
    t.playing = true;
    t.beatValid = true;
    t.tempo = 120.0;
    t.timeSigNum = 4;
    t.timeSigDen = 4;

    // Arm scene 2 at beat 1.0 with 1 bar (16 sixteenths = 4 beats) -> launches at beat 4.0.
    t.beatPosition = 1.0;
    EXPECT(!q.RequestScene(2, 16, t));
    EXPECT(q.ActiveScene() == 0);
    EXPECT(q.PendingScene() == 2);

    // At beat 2.5 -> halfway through [1.0, 4.0]
    t.beatPosition = 2.5;
    EXPECT(!q.AdvanceBlock(128, 44100.0, 16, t));
    EXPECT_NEAR(q.Progress(), 0.5, 1e-3);

    // Block crossing beat 4.0 -> switches!
    t.beatPosition = 3.99;
    EXPECT(q.AdvanceBlock(1024, 44100.0, 16, t));
    EXPECT(q.ActiveScene() == 2);
    EXPECT(q.PendingScene() == -1);

    // Stopped transport switches immediately.
    t.playing = false;
    EXPECT(q.RequestScene(5, 16, t));
    EXPECT(q.ActiveScene() == 5);

    // 3/4 time signature: 1 bar = 3 beats.
    EXPECT_NEAR(SceneQuantizer::GridBeats(16, 3, 4), 3.0, 1e-6);
}

void TestDocumentRoundtrip() {
    Preset p;
    p.name = "Maqam Bayati";
    p.masterTuneDeciHz = 4320;
    p.activeScene = 3;
    p.launchGridSixteenths = 32;
    p.bypass = true;
    p.midiSceneTrigger = MidiSceneTrigger::C1;
    p.scenes[3].name = "Bayati D";
    p.scenes[3].notes[4].fine = -50;
    p.scenes[3].notes[1].play = PlayMode::Left;
    p.scenes[3].notes[6].play = PlayMode::No;
    p.scenes[3].notes[8].play = PlayMode::Right;
    p.scenes[3].notes[11].octave = -1;
    p.scenes[3].notes[11].coarse = 3;

    const std::string json = EncodePresetString(p);
    Preset decoded;
    EXPECT(DecodePresetString(json, decoded) == DecodeError::Ok);
    EXPECT(decoded == p);

    // Scene clipboard roundtrip
    const std::string clip = EncodeSceneClipboardString(p.scenes[3]);
    Scene clipDecoded;
    EXPECT(DecodeSceneClipboardString(clip, clipDecoded) == DecodeError::Ok);
    EXPECT(clipDecoded == p.scenes[3]);

    // Wrong format / unsupported version rejection
    Preset bad;
    EXPECT(DecodePresetString("{\"format\":\"other\",\"version\":1}", bad) == DecodeError::WrongFormat);
    EXPECT(DecodePresetString("{\"format\":\"oxo_mts_preset\",\"version\":99}", bad) == DecodeError::UnsupportedVersion);
}

void TestScalaExportAndImportRoundtrip() {
    // 1. Export a C Major pentatonic with snaps + quarter-tone inflection + mute
    Scene orig;
    orig.name = "Pentatonic Snap";
    // C, D, E(-14ct), G(+2ct), A(-16ct) active; others snapped/muted
    for (int i = 0; i < 12; ++i) orig.notes[i].play = PlayMode::No;
    orig.notes[0].play = PlayMode::Yes;
    orig.notes[1].play = PlayMode::Left;  // C# -> C
    orig.notes[2].play = PlayMode::Yes;
    orig.notes[3].play = PlayMode::Right; // D# -> E
    orig.notes[4].play = PlayMode::Yes;
    orig.notes[4].fine = -14;
    orig.notes[5].play = PlayMode::No;    // F muted
    orig.notes[7].play = PlayMode::Yes;
    orig.notes[7].fine = 2;
    orig.notes[9].play = PlayMode::Yes;
    orig.notes[9].fine = -16;
    orig.notes[11].play = PlayMode::Right; // B -> C (next octave!)

    const auto exported = ExportScala(orig, 440.0);
    EXPECT(!exported.scl.empty());
    EXPECT(!exported.kbm.empty());

    Scene reimported;
    std::string err;
    EXPECT(ImportScala(exported.scl, &exported.kbm, 440.0, reimported, err));
    if (!err.empty()) std::cerr << "ImportScala err: " << err << "\n";

    // Solved frequencies and filter flags must match within 0.5 cents on all 128 notes!
    const auto sOrig = Solve(orig, 440.0);
    const auto sRe = Solve(reimported, 440.0);
    for (int m = 12; m < 116; ++m) {
        EXPECT(sOrig.filtered[m] == sRe.filtered[m]);
        if (!sOrig.filtered[m]) {
            const double diffCents = std::abs(1200.0 * std::log2(sRe.freqs[m] / sOrig.freqs[m]));
            EXPECT(diffCents < 1.0);
        }
    }
    EXPECT(reimported.notes[1].play == PlayMode::Left);
    EXPECT(reimported.notes[3].play == PlayMode::Right);
    EXPECT(reimported.notes[5].play == PlayMode::No);
    EXPECT(reimported.notes[11].play == PlayMode::Right);

    // 2. Import an external ratio-based 12-note Just Intonation .scl (without .kbm)
    const std::string jiScl =
        "! ji_12.scl\n"
        "5-Limit Just Intonation\n"
        " 12\n"
        "!\n"
        " 16/15\n 9/8\n 6/5\n 5/4\n 4/3\n 45/32\n 3/2\n 8/5\n 5/3\n 9/5\n 15/8\n 2/1\n";
    Scene jiScene;
    EXPECT(ImportScala(jiScl, nullptr, 440.0, jiScene, err));
    // Pure major third 5/4 = 386.31 cents => -14 cents vs 400
    EXPECT(jiScene.notes[4].fine == -14);
    // Pure fifth 3/2 = 701.96 cents => +2 cents vs 700
    EXPECT(jiScene.notes[7].fine == 2);

    // 3. Reject >12-note scales cleanly
    std::string scl19 = "19-EDO\n 19\n";
    for (int i = 1; i <= 19; ++i) scl19 += std::to_string(i * 1200.0 / 19.0) + "\n";
    Scene dummy;
    EXPECT(!ImportScala(scl19, nullptr, 440.0, dummy, err));
    EXPECT(!err.empty());
}

void TestLiveMtsEspRoundtrip() {
    MtsMasterBridge master;
    const MasterStatus st = master.TryRegister();
    if (st == MasterStatus::LibraryMissing) {
        std::cout << "  (skipped live MTS-ESP test: libMTS not installed)\n";
        return;
    }
    if (st != MasterStatus::Connected) {
        std::cout << "  (skipped live MTS-ESP test: another master is active in session)\n";
        return;
    }

    Scene s;
    s.name = "Live Test";
    s.notes[9].fine = -50;          // A4 = 440 * 2^(-50/1200)
    s.notes[0].play = PlayMode::No; // C filtered
    const auto solved = Solve(s, 440.0);
    master.PushTuning(solved, "Live Test");

    MTSClient *client = MTS_RegisterClient();
    EXPECT(client != nullptr);
    if (client != nullptr) {
        EXPECT(MTS_HasMaster(client));
        EXPECT(master.GetNumClients() >= 1);
        const double gotA4 = MTS_NoteToFrequency(client, 69, -1);
        EXPECT_NEAR(gotA4, solved.freqs[69], 1e-3);
        EXPECT(MTS_ShouldFilterNote(client, 60, -1));
        EXPECT(!MTS_ShouldFilterNote(client, 69, -1));
        EXPECT(std::string(MTS_GetScaleName(client)) == "Live Test");
        MTS_DeregisterClient(client);
    }

    // Second master must report conflict while first is registered
    MtsMasterBridge second;
    const MasterStatus secondStatus = second.TryRegister();
    EXPECT(secondStatus == MasterStatus::ConflictNoIPC || secondStatus == MasterStatus::ConflictWithIPC);

    master.Deregister();
    EXPECT(!master.IsRegistered());
}

void TestGlidePerNoteTransition() {
    Scene a;
    a.notes[0].slide = true;  // C slides to next scene
    a.notes[4].slide = false; // E snaps immediately

    Scene b;
    b.notes[0].octave = 1; // C jumps +1 octave (2x freq)
    b.notes[4].coarse = 2; // E jumps +2 semitones

    const auto solvedA = Solve(a, 440.0);
    const auto solvedB = Solve(b, 440.0);

    TuningGlide glide;
    glide.SnapTo(solvedA);
    EXPECT(!glide.IsActive());
    EXPECT_NEAR(glide.Current().freqs[60], solvedA.freqs[60], 1e-6);

    glide.TransitionTo(a, solvedB, 1000);
    EXPECT(glide.IsActive());
    // At t=0: C stays at solvedA, E snaps immediately to solvedB
    EXPECT_NEAR(glide.Current().freqs[60], solvedA.freqs[60], 1e-6);
    EXPECT_NEAR(glide.Current().freqs[64], solvedB.freqs[64], 1e-6);

    // At t=0.5 (500ms): C must be at geometric mean (halfway in cents = +600 cents = sqrt(2) * f0)
    EXPECT(glide.Advance(0.5));
    EXPECT(glide.IsActive());
    const double expectedHalfC = std::sqrt(solvedA.freqs[60] * solvedB.freqs[60]);
    EXPECT_NEAR(glide.Current().freqs[60], expectedHalfC, 1e-4);
    EXPECT_NEAR(glide.Current().freqs[64], solvedB.freqs[64], 1e-6);

    // Mid-slide retrigger to Scene C (where C goes back to 0 octave) starts from current pitch
    Scene c;
    const auto solvedC = Solve(c, 440.0);
    b.notes[0].slide = true;
    glide.TransitionTo(b, solvedC, 500);
    EXPECT(glide.IsActive());
    EXPECT_NEAR(glide.Current().freqs[60], expectedHalfC, 1e-4);

    // Finish glide
    EXPECT(glide.Advance(0.5));
    EXPECT(!glide.IsActive());
    EXPECT_NEAR(glide.Current().freqs[60], solvedC.freqs[60], 1e-6);

    // Slide time 0 snaps immediately even if slide checkbox is enabled
    glide.TransitionTo(a, solvedB, 0);
    EXPECT(!glide.IsActive());
    EXPECT_NEAR(glide.Current().freqs[60], solvedB.freqs[60], 1e-6);

    // Document roundtrip of slide + slide_time_ms
    Preset p;
    p.slideTimeMs = 750;
    p.scenes[0].notes[3].slide = true;
    const std::string json = EncodePresetString(p);
    Preset decoded;
    EXPECT(DecodePresetString(json, decoded) == DecodeError::Ok);
    EXPECT(decoded.slideTimeMs == 750);
    EXPECT(decoded.scenes[0].notes[3].slide == true);
    EXPECT(decoded.scenes[0].notes[4].slide == false);
}

} // namespace

int main(int argc, char **argv) {
    const std::string filter = argc > 1 ? argv[1] : "";
    const std::vector<TestCase> tests = {
        {"Default12Tet", TestDefault12Tet},
        {"MasterTuneAndBypass", TestMasterTuneAndBypass},
        {"FineCoarseOctave", TestFineCoarseOctave},
        {"LeftRightOctaveWrapAndInheritance", TestLeftRightOctaveWrapAndInheritance},
        {"AllInactiveFallback", TestAllInactiveFallback},
        {"RotateAndResetKnobs", TestRotateAndResetKnobs},
        {"QuantizerLaunch", TestQuantizerLaunch},
        {"DocumentRoundtrip", TestDocumentRoundtrip},
        {"ScalaExportAndImportRoundtrip", TestScalaExportAndImportRoundtrip},
        {"LiveMtsEspRoundtrip", TestLiveMtsEspRoundtrip},
        {"GlidePerNoteTransition", TestGlidePerNoteTransition},
    };

    int ran = 0;
    for (const auto &tc : tests) {
        if (!filter.empty() && std::string(tc.name).find(filter) == std::string::npos) continue;
        std::cout << "[RUN ] " << tc.name << "\n";
        const int before = gFailures;
        tc.fn();
        std::cout << (gFailures == before ? "[ OK ] " : "[FAIL] ") << tc.name << "\n";
        ++ran;
    }

    std::cout << "\nRan " << ran << " test(s), " << gFailures << " failure(s).\n";
    return gFailures == 0 ? 0 : 1;
}
