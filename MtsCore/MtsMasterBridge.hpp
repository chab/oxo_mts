#pragma once

#include "MtsSolver.hpp"

#include <atomic>
#include <string>

#ifndef OXO_MTS_NO_LIBMTS
#include "third_party/mts_esp/libMTSMaster.h"
#endif

namespace oxo::mts {

enum class MasterStatus : int {
    Disconnected = 0,
    Connected = 1,
    ConflictNoIPC = 2,
    ConflictWithIPC = 3,
    LibraryMissing = 4,
};

// Thin RAII wrapper over ODDSound's libMTSMaster.
// Enforces the single-master rule, handles IPC crash-recovery reinit,
// and pushes 128-note frequencies, note filters, and scale metadata.
class MtsMasterBridge {
public:
    MtsMasterBridge() = default;
    ~MtsMasterBridge() { Deregister(); }

    MtsMasterBridge(const MtsMasterBridge &) = delete;
    MtsMasterBridge &operator=(const MtsMasterBridge &) = delete;

    MasterStatus TryRegister() {
        if (registered_.load(std::memory_order_acquire)) {
            return MasterStatus::Connected;
        }
#ifdef OXO_MTS_NO_LIBMTS
        status_.store(MasterStatus::Disconnected, std::memory_order_release);
        return MasterStatus::Disconnected;
#else
        if (MTS_CanRegisterMaster()) {
            MTS_RegisterMaster();
            // If libMTS.dylib isn't installed, MTS_CanRegisterMaster returns
            // true (default) and MTS_RegisterMaster is a no-op; detect via
            // MTS_CanRegisterMaster still returning true after registering.
            if (MTS_CanRegisterMaster()) {
                status_.store(MasterStatus::LibraryMissing, std::memory_order_release);
                return MasterStatus::LibraryMissing;
            }
            registered_.store(true, std::memory_order_release);
            status_.store(MasterStatus::Connected, std::memory_order_release);
            MTS_SetPeriodRatio(2.0);
            MTS_SetMapSize(12);
            MTS_SetMapStartKey(60);
            MTS_SetRefKey(69);
            return MasterStatus::Connected;
        }
        const MasterStatus s = MTS_HasIPC() ? MasterStatus::ConflictWithIPC
                                            : MasterStatus::ConflictNoIPC;
        status_.store(s, std::memory_order_release);
        return s;
#endif
    }

    MasterStatus ReinitializeAndRegister() {
#ifdef OXO_MTS_NO_LIBMTS
        return MasterStatus::Disconnected;
#else
        if (registered_.load(std::memory_order_acquire)) {
            return MasterStatus::Connected;
        }
        if (!MTS_CanRegisterMaster() && MTS_HasIPC()) {
            MTS_Reinitialize();
        }
        return TryRegister();
#endif
    }

    void Deregister() {
        if (!registered_.exchange(false, std::memory_order_acq_rel)) {
            return;
        }
#ifndef OXO_MTS_NO_LIBMTS
        MTS_ClearNoteFilter();
        MTS_DeregisterMaster();
#endif
        status_.store(MasterStatus::Disconnected, std::memory_order_release);
    }

    bool IsRegistered() const {
        return registered_.load(std::memory_order_acquire);
    }

    MasterStatus Status() const {
        return status_.load(std::memory_order_acquire);
    }

    int GetNumClients() const {
#ifdef OXO_MTS_NO_LIBMTS
        return 0;
#else
        if (!registered_.load(std::memory_order_acquire)) return 0;
        return MTS_GetNumClients();
#endif
    }

    bool ShouldUpdateLibrary() const {
#ifdef OXO_MTS_NO_LIBMTS
        return false;
#else
        if (!registered_.load(std::memory_order_acquire)) return false;
        return MTS_Master_ShouldUpdateLibrary();
#endif
    }

    void PushTuning(const SolvedTuning &solved, const std::string &scaleName) {
        if (!registered_.load(std::memory_order_acquire)) return;
#ifndef OXO_MTS_NO_LIBMTS
        MTS_SetNoteTunings(solved.freqs.data());
        for (int m = 0; m < kMidiNoteCount; ++m) {
            MTS_FilterNote(solved.filtered[m], static_cast<char>(m), -1);
        }
        MTS_SetScaleName(scaleName.c_str());
#else
        (void)solved;
        (void)scaleName;
#endif
    }

    void PushFrequenciesOnly(const std::array<double, kMidiNoteCount> &freqs) {
        if (!registered_.load(std::memory_order_acquire)) return;
#ifndef OXO_MTS_NO_LIBMTS
        MTS_SetNoteTunings(freqs.data());
#else
        (void)freqs;
#endif
    }

private:
    std::atomic<bool> registered_{false};
    std::atomic<MasterStatus> status_{MasterStatus::Disconnected};
};

} // namespace oxo::mts
