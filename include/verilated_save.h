// -*- mode: C++; c-file-style: "cc-mode" -*-
//=============================================================================
//
// Code available from: https://verilator.org
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2000-2026 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//=============================================================================
///
/// \file
/// \brief Verilated save-restore serialization header
///
/// This must be included in user wrapper code that wants to use
/// save/restore.
///
//=============================================================================

#ifndef VERILATOR_VERILATED_SAVE_C_H_
#define VERILATOR_VERILATED_SAVE_C_H_

#include "verilatedos.h"

#include "verilated.h"
#include "verilated_force.h"

#include <string>

//=============================================================================
// VerilatedSerialize
/// Class for writing serialization of structures to a stream representation.
///
/// User wrapper code will more typically use VerilatedSave which uses this
/// as a subclass to write a file.
///
/// This class is not thread safe, it must be called by a single thread

class VerilatedSerialize VL_NOT_FINAL {
protected:
    // MEMBERS
    // For speed, keep m_cp as the first member of this structure
    uint8_t* m_cp;  // Current pointer into m_bufp buffer
    uint8_t* m_bufp;  // Output buffer
    bool m_isOpen = false;  // True indicates open file/stream
    std::string m_filename;  // Filename, for error messages
    VerilatedAssertOneThread m_assertOne;  // Assert only called from single thread

    static constexpr size_t bufferSize() {
        return 256 * 1024L;
    }  // See below for slack calculation
    static constexpr size_t bufferInsertSize() { return 16 * 1024L; }

    void header() VL_MT_UNSAFE_ONE;
    void trailer() VL_MT_UNSAFE_ONE;

    // CONSTRUCTORS
    VL_UNCOPYABLE(VerilatedSerialize);

public:
    /// Construct
    VerilatedSerialize() {
        m_bufp = new uint8_t[bufferSize()];
        m_cp = m_bufp;
    }
    /// Flush, close, and destruct
    virtual ~VerilatedSerialize() {
        // Child classes will need to typically call closeImp() in destructors
        if (m_bufp) VL_DO_CLEAR(delete[] m_bufp, m_bufp = nullptr);
    }
    // METHODS
    /// Return true if file is open
    bool isOpen() const { return m_isOpen; }
    /// Return current filename
    std::string filename() const { return m_filename; }
    /// Close the stream
    virtual void close() VL_MT_UNSAFE_ONE { flush(); }
    /// Flush pending data to stream
    virtual void flush() VL_MT_UNSAFE_ONE {}
    /// Write data to stream
    VerilatedSerialize& write(const void* __restrict datap, size_t size) VL_MT_UNSAFE_ONE {
        const uint8_t* __restrict dp = static_cast<const uint8_t* __restrict>(datap);
        while (size) {
            bufferCheck();
            size_t blk = size;
            if (blk > bufferInsertSize()) blk = bufferInsertSize();
            const uint8_t* __restrict maxp = dp + blk;
            for (; dp < maxp; *m_cp++ = *dp++) {}
            size -= blk;
        }
        return *this;  // For function chaining
    }

    // Internal use:
    // Warn that a model saving has nonblocking updates pending, which are not saved
    void warnNbasPending(const char* modelNamep, size_t count) const VL_MT_UNSAFE_ONE;

private:
    VerilatedSerialize& bufferCheck() VL_MT_UNSAFE_ONE {
        // Flush the write buffer if there's not enough space left for new information
        // We only call this once per vector, so we need enough slop for a very wide "b###" line
        if (VL_UNLIKELY(m_cp > (m_bufp + (bufferSize() - bufferInsertSize())))) flush();
        return *this;  // For function chaining
    }
};

//=============================================================================
// VerilatedDeserialize
/// Class for loading structures from a stream representation.
///
/// User wrapper code will more typically use VerilatedRestore which uses
/// this as a subclass to a read from a file.
///
/// This class is not thread safe, it must be called by a single thread

class VerilatedDeserialize VL_NOT_FINAL {
protected:
    // MEMBERS
    // For speed, keep m_cp as the first member of this structure
    uint8_t* m_cp;  // Current pointer into m_bufp buffer
    uint8_t* m_bufp;  // Output buffer
    uint8_t* m_endp = nullptr;  // Last valid byte in m_bufp buffer
    bool m_isOpen = false;  // True indicates open file/stream
    std::string m_filename;  // Filename, for error messages
    VerilatedAssertOneThread m_assertOne;  // Assert only called from single thread

    static constexpr size_t bufferSize() {
        return 256 * 1024L;
    }  // See below for slack calculation
    static constexpr size_t bufferInsertSize() { return 16 * 1024L; }

    virtual void fill() = 0;
    void header() VL_MT_UNSAFE_ONE;
    void trailer() VL_MT_UNSAFE_ONE;

    // CONSTRUCTORS
    VL_UNCOPYABLE(VerilatedDeserialize);

public:
    /// Construct
    VerilatedDeserialize() {
        m_bufp = new uint8_t[bufferSize()];
        m_cp = m_bufp;
    }
    /// Destruct
    virtual ~VerilatedDeserialize() {
        // Child classes will need to typically call closeImp() in destructors
        if (m_bufp) VL_DO_CLEAR(delete[] m_bufp, m_bufp = nullptr);
    }
    // METHODS
    /// Return true if file is open
    bool isOpen() const { return m_isOpen; }
    /// Return current filename
    std::string filename() const { return m_filename; }
    /// Close the stream
    virtual void close() VL_MT_UNSAFE_ONE { flush(); }
    /// Flush pending data to stream
    virtual void flush() VL_MT_UNSAFE_ONE {}
    /// Read data from stream
    VerilatedDeserialize& read(void* __restrict datap, size_t size) VL_MT_UNSAFE_ONE {
        uint8_t* __restrict dp = static_cast<uint8_t* __restrict>(datap);
        while (size) {
            bufferCheck();
            size_t blk = size;
            if (blk > bufferInsertSize()) blk = bufferInsertSize();
            const uint8_t* __restrict maxp = dp + blk;
            for (; dp < maxp; *dp++ = *m_cp++) {}
            size -= blk;
        }
        return *this;  // For function chaining
    }

    // Internal use:
    // Read a datum and compare with expected value
    VerilatedDeserialize& readAssert(const void* __restrict datap, size_t size) VL_MT_UNSAFE_ONE;
    VerilatedDeserialize& readAssert(uint64_t data) VL_MT_UNSAFE_ONE {
        return readAssert(&data, sizeof(data));
    }

private:
    bool readDiffers(const void* __restrict datap, size_t size) VL_MT_UNSAFE_ONE;
    VerilatedDeserialize& bufferCheck() VL_MT_UNSAFE_ONE {
        // Flush the write buffer if there's not enough space left for new information
        // We only call this once per vector, so we need enough slop for a very wide "b###" line
        if (VL_UNLIKELY((m_cp + bufferInsertSize()) > m_endp)) fill();
        return *this;  // For function chaining
    }
};

//=============================================================================
// VerilatedSave
/// Stream-like object that serializes Verilated model to a file.
///
/// This class is not thread safe, it must be called by a single thread

class VerilatedSave final : public VerilatedSerialize {
private:
    int m_fd = -1;  // File descriptor we're writing to

    void closeImp() VL_MT_UNSAFE_ONE;
    void flushImp() VL_MT_UNSAFE_ONE;

public:
    // CONSTRUCTORS
    /// Construct new object
    VerilatedSave() = default;
    /// Flush, close and destruct
    ~VerilatedSave() override { closeImp(); }
    // METHODS
    /// Open the file; call isOpen() to see if errors
    void open(const char* filenamep) VL_MT_UNSAFE_ONE;
    /// Open the file; call isOpen() to see if errors
    void open(const std::string& filename) VL_MT_UNSAFE_ONE { open(filename.c_str()); }
    /// Flush and close the file
    void close() override VL_MT_UNSAFE_ONE { closeImp(); }
    /// Flush data to file
    void flush() override VL_MT_UNSAFE_ONE { flushImp(); }
};

//=============================================================================
// VerilatedRestore
/// Stream-like object that serializes Verilated model from a file.
///
/// This class is not thread safe, it must be called by a single thread

class VerilatedRestore final : public VerilatedDeserialize {
private:
    int m_fd = -1;  // File descriptor we're writing to

    void closeImp() VL_MT_UNSAFE_ONE;
    void flushImp() VL_MT_UNSAFE_ONE {}

public:
    // CONSTRUCTORS
    /// Construct new object
    VerilatedRestore() = default;
    /// Flush, close and destruct
    ~VerilatedRestore() override { closeImp(); }

    // METHODS
    /// Open the file; call isOpen() to see if errors
    void open(const char* filenamep) VL_MT_UNSAFE_ONE;
    /// Open the file; call isOpen() to see if errors
    void open(const std::string& filename) VL_MT_UNSAFE_ONE { open(filename.c_str()); }
    /// Close the file
    void close() override VL_MT_UNSAFE_ONE { closeImp(); }
    void flush() override VL_MT_UNSAFE_ONE { flushImp(); }
    void fill() override VL_MT_UNSAFE_ONE;
};

//=============================================================================

inline VerilatedSerialize& operator<<(VerilatedSerialize& os, const uint64_t& rhs) {
    return os.write(&rhs, sizeof(rhs));
}
inline VerilatedDeserialize& operator>>(VerilatedDeserialize& os, uint64_t& rhs) {
    return os.read(&rhs, sizeof(rhs));
}
inline VerilatedSerialize& operator<<(VerilatedSerialize& os, const uint32_t& rhs) {
    return os.write(&rhs, sizeof(rhs));
}
inline VerilatedDeserialize& operator>>(VerilatedDeserialize& os, uint32_t& rhs) {
    return os.read(&rhs, sizeof(rhs));
}
inline VerilatedSerialize& operator<<(VerilatedSerialize& os, const uint16_t& rhs) {
    return os.write(&rhs, sizeof(rhs));
}
inline VerilatedDeserialize& operator>>(VerilatedDeserialize& os, uint16_t& rhs) {
    return os.read(&rhs, sizeof(rhs));
}
inline VerilatedSerialize& operator<<(VerilatedSerialize& os, const uint8_t& rhs) {
    return os.write(&rhs, sizeof(rhs));
}
inline VerilatedDeserialize& operator>>(VerilatedDeserialize& os, uint8_t& rhs) {
    return os.read(&rhs, sizeof(rhs));
}
inline VerilatedSerialize& operator<<(VerilatedSerialize& os, const bool& rhs) {
    return os.write(&rhs, sizeof(rhs));
}
inline VerilatedDeserialize& operator>>(VerilatedDeserialize& os, bool& rhs) {
    return os.read(&rhs, sizeof(rhs));
}
inline VerilatedSerialize& operator<<(VerilatedSerialize& os, const double& rhs) {
    return os.write(&rhs, sizeof(rhs));
}
inline VerilatedDeserialize& operator>>(VerilatedDeserialize& os, double& rhs) {
    return os.read(&rhs, sizeof(rhs));
}
inline VerilatedSerialize& operator<<(VerilatedSerialize& os, const float& rhs) {
    return os.write(&rhs, sizeof(rhs));
}
inline VerilatedDeserialize& operator>>(VerilatedDeserialize& os, float& rhs) {
    return os.read(&rhs, sizeof(rhs));
}
inline VerilatedSerialize& operator<<(VerilatedSerialize& os, const std::string& rhs) {
    const uint32_t len = rhs.length();
    os << len;
    return os.write(rhs.data(), len);
}
inline VerilatedDeserialize& operator>>(VerilatedDeserialize& os, std::string& rhs) {
    uint32_t len = 0;
    os >> len;
    rhs.resize(len);
    // cppcheck-suppress cstyleCast  // NOLINTNEXTLINE(google-readability-casting)
    return os.read((void*)(rhs.data()), len);
}
// Save only semantic state (including field ownership in the flags word). The
// known mask and live context registration belong to the constructed model.
inline VerilatedSerialize& operator<<(VerilatedSerialize& os, const VlAssertControl& rhs) {
    const uint32_t flags = rhs.m_flags.load();
    const uint32_t kill = rhs.m_kill.load();
    return os << flags << kill;
}
inline VerilatedDeserialize& operator>>(VerilatedDeserialize& os, VlAssertControl& rhs) {
    uint32_t flags = 0;
    uint32_t kill = 0;
    os >> flags >> kill;
    rhs.m_flags.store(flags);
    rhs.m_kill.store(kill);
    return os;
}

// A loop's position is not state; a restored loop finds its next element by index
inline VerilatedSerialize& operator<<(VerilatedSerialize& os, const VlAssocCursor&) { return os; }
inline VerilatedDeserialize& operator>>(VerilatedDeserialize& os, VlAssocCursor& rhs) {
    rhs = VlAssocCursor{};
    return os;
}

// Cached target pointers belong to the constructed model, not to the saved state.
inline VerilatedSerialize& operator<<(VerilatedSerialize& os, const VlAssertCtlTable&) {
    return os;
}
inline VerilatedDeserialize& operator>>(VerilatedDeserialize& os, VlAssertCtlTable&) { return os; }

// The step caches belong to the constructed model, not to the saved state
inline VerilatedSerialize& operator<<(VerilatedSerialize& os, const VlAssertAttempts& rhs) {
    const uint32_t groups = static_cast<uint32_t>(rhs.m_groups.size());
    os << groups;
    for (const VlAssertAttempts::Group& group : rhs.m_groups) {
        os << group.m_count << group.m_antecedent << group.m_first << group.m_obligations
           << group.m_matched << group.m_failOffCount;
    }
    const uint32_t threads = static_cast<uint32_t>(rhs.m_threads.size());
    os << threads;
    for (const QData obligation : rhs.m_threads) os << obligation;
    return os << rhs.m_fails << rhs.m_passes << rhs.m_nonvacuousPasses << rhs.m_overflow
              << rhs.m_warned << rhs.m_commits;
}
inline VerilatedDeserialize& operator>>(VerilatedDeserialize& os, VlAssertAttempts& rhs) {
    uint32_t groups = 0;
    os >> groups;
    rhs.m_groups.resize(groups);
    for (VlAssertAttempts::Group& group : rhs.m_groups) {
        os >> group.m_count >> group.m_antecedent >> group.m_first >> group.m_obligations
            >> group.m_matched >> group.m_failOffCount;
    }
    uint32_t threads = 0;
    os >> threads;
    rhs.m_threads.resize(threads);
    for (QData& obligation : rhs.m_threads) os >> obligation;
    os >> rhs.m_fails >> rhs.m_passes >> rhs.m_nonvacuousPasses >> rhs.m_overflow >> rhs.m_warned
        >> rhs.m_commits;
    rhs.m_stepCurp = nullptr;
    rhs.m_tickTablep = nullptr;
    return os;
}

// The RHS storage pointed to is in the same object, whose address is of the constructed model
inline VerilatedSerialize& operator<<(VerilatedSerialize& os, const VlForceVec& rhs) {
    const uint32_t entries = static_cast<uint32_t>(rhs.m_entries.size());
    os << entries;
    for (const VlForceVec::Entry& entry : rhs.m_entries) {
        for (const int value :
             {entry.m_lsb, entry.m_msb, entry.m_rhsLsb, entry.m_rhsWidth, entry.m_bitLsb,
              entry.m_bitMsb, entry.m_elemWidth, entry.m_forceId}) {
            os << static_cast<uint32_t>(value);
        }
        const uint64_t offset
            = reinterpret_cast<uintptr_t>(entry.m_rhsDatap) - reinterpret_cast<uintptr_t>(&rhs);
        os << offset;
    }
    return os;
}
inline VerilatedDeserialize& operator>>(VerilatedDeserialize& os, VlForceVec& rhs) {
    uint32_t entries = 0;
    os >> entries;
    rhs.m_entries.resize(entries);
    for (VlForceVec::Entry& entry : rhs.m_entries) {
        for (int* const valuep :
             {&entry.m_lsb, &entry.m_msb, &entry.m_rhsLsb, &entry.m_rhsWidth, &entry.m_bitLsb,
              &entry.m_bitMsb, &entry.m_elemWidth, &entry.m_forceId}) {
            uint32_t value = 0;
            os >> value;
            *valuep = static_cast<int>(value);
        }
        uint64_t offset = 0;
        os >> offset;
        entry.m_rhsDatap
            = reinterpret_cast<const void*>(reinterpret_cast<uintptr_t>(&rhs) + offset);
    }
    return os;
}
// Holds nothing
inline VerilatedSerialize& operator<<(VerilatedSerialize& os, const VlForceDeps&) { return os; }
inline VerilatedDeserialize& operator>>(VerilatedDeserialize& os, VlForceDeps&) { return os; }

VerilatedSerialize& operator<<(VerilatedSerialize& os, VerilatedContext* rhsp);
VerilatedDeserialize& operator>>(VerilatedDeserialize& os, VerilatedContext* rhsp);

template <std::size_t N_Words>
VerilatedSerialize& operator<<(VerilatedSerialize& os, const VlWide<N_Words>& rhs) {
    return os.write(rhs.data(), N_Words * sizeof(EData));
}
template <std::size_t N_Words>
VerilatedDeserialize& operator>>(VerilatedDeserialize& os, VlWide<N_Words>& rhs) {
    return os.read(rhs.data(), N_Words * sizeof(EData));
}

template <typename T_Value, size_t N_MaxSize>
VerilatedSerialize& operator<<(VerilatedSerialize& os, const VlQueue<T_Value, N_MaxSize>& rhs) {
    rhs.save(os);
    return os;
}
template <typename T_Value, size_t N_MaxSize>
VerilatedDeserialize& operator>>(VerilatedDeserialize& os, VlQueue<T_Value, N_MaxSize>& rhs) {
    rhs.restore(os);
    return os;
}

// A class handle is null, as --savable rejects 'new', so nothing is saved
template <typename T_Class>
VerilatedSerialize& operator<<(VerilatedSerialize& os, const VlClassRef<T_Class>&) {
    return os;
}
template <typename T_Class>
VerilatedDeserialize& operator>>(VerilatedDeserialize& os, VlClassRef<T_Class>&) {
    return os;
}

// A fixed array held in a queue or associative array, with its size, which the model checksum,
// of the variables alone, does not cover
template <typename T_Value, std::size_t N_Depth>
VerilatedSerialize& operator<<(VerilatedSerialize& os, const VlUnpacked<T_Value, N_Depth>& rhs) {
    os << static_cast<uint64_t>(N_Depth);
    for (std::size_t i = 0; i < N_Depth; ++i) os << rhs[i];
    return os;
}
template <typename T_Value, std::size_t N_Depth>
VerilatedDeserialize& operator>>(VerilatedDeserialize& os, VlUnpacked<T_Value, N_Depth>& rhs) {
    os.readAssert(static_cast<uint64_t>(N_Depth));
    for (std::size_t i = 0; i < N_Depth; ++i) os >> rhs[i];
    return os;
}

template <typename T_Key, typename T_Value, typename T_KeyLess>
VerilatedSerialize& operator<<(VerilatedSerialize& os,
                               const VlAssocArray<T_Key, T_Value, T_KeyLess>& rhs) {
    rhs.saveDefaults(os);
    const uint32_t len = rhs.size();
    os << len;
    for (const auto& i : rhs) os << i.first << i.second;
    return os;
}
template <typename T_Key, typename T_Value, typename T_KeyLess>
VerilatedDeserialize& operator>>(VerilatedDeserialize& os,
                                 VlAssocArray<T_Key, T_Value, T_KeyLess>& rhs) {
    rhs.restoreDefaults(os);
    uint32_t len = 0;
    os >> len;
    rhs.clear();
    for (uint32_t i = 0; i < len; ++i) {
        T_Key index;
        T_Value value;
        os >> index;
        os >> value;
        rhs.atWrite(index) = value;
    }
    return os;
}

#endif  // Guard
