// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// Code available from: https://verilator.org
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2003-2026 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************
///
/// \file
/// \brief Verilated common data type containers
///
/// verilated.h should be included instead of this file.
///
/// Those macro/function/variable starting or ending in _ are internal,
/// however many of the other function/macros here are also internal.
///
//*************************************************************************

#ifndef VERILATOR_VERILATED_TYPES_H_
#define VERILATOR_VERILATED_TYPES_H_

#ifndef VERILATOR_VERILATED_H_INTERNAL_
#error "verilated_types.h should only be included by verilated.h"
#endif

#include <algorithm>
#include <array>
#include <atomic>
#include <cstring>
#include <deque>
#include <functional>
#include <initializer_list>
#include <map>
#include <memory>
#include <new>
#include <set>
#include <string>
#include <type_traits>
#include <utility>
#include <vector>

template <typename T_Key, typename T_Value, typename T_KeyLess = std::less<T_Key>>
class VlAssocArray;
class VlClass;
template <typename T_Class>
class VlClassRef;
class VlProcess;
template <typename T_Value, std::size_t N_Depth>
class VlUnpacked;
template <typename T_Value, std::size_t N_Depth>
class VlUnpackedSliceRef;

//=========================================================================
// Debug functions

#ifdef VL_DEBUG
/// Evaluate statement if VL_DEBUG defined
#define VL_DEBUG_IFDEF(stmt) \
    do { stmt } while (false)
/// Evaluate statement if VL_DEBUG defined and Verilated::debug() enabled
#define VL_DEBUG_IF(stmt) \
    do { \
        if (VL_UNLIKELY(Verilated::debug())) { stmt } \
    } while (false)
#else
// We intentionally do not compile the stmt to improve compile speed
#define VL_DEBUG_IFDEF(stmt) \
    do { \
    } while (false)
#define VL_DEBUG_IF(stmt) \
    do { \
    } while (false)
#endif

//===================================================================
/// Verilog wide packed bit container.
/// Similar to std::array<EData, N>, but lighter weight, only methods needed
/// by Verilator, to help compile time.
///
/// A 'struct' as we want this to be an aggregate type that allows
/// static aggregate initialization. Consider data members private.
///
/// For example a Verilog "bit [94:0]" will become a VlWide<3> because 3*32
/// bits are needed to hold the 95 bits. The MSB (bit 96) must always be
/// zero in memory, but during intermediate operations in the Verilated
/// internals is unpredictable.

template <std::size_t N_Words>
struct VlWide final {
    static constexpr size_t Words = N_Words;

    // MEMBERS
    // This should be the only data member, otherwise generated static initializers need updating
    EData m_storage[N_Words];  // Contents of the packed array

    // CONSTRUCTORS
    // Default constructors and destructor are used. Note however that C++20 requires that
    // aggregate types do not have a user declared constructor, not even an explicitly defaulted
    // one.

    // OPERATOR METHODS
    bool operator==(const VlWide<N_Words>& that) const VL_PURE {
        return std::memcmp(m_storage, that.m_storage, N_Words * sizeof(EData)) == 0;
    }
    bool operator!=(const VlWide<N_Words>& that) const VL_PURE { return !(*this == that); }
    explicit operator bool() const VL_PURE {
        for (size_t i = 0; i < N_Words; ++i) {
            if (m_storage[i]) return true;
        }
        return false;
    }
    EData& operator[](size_t index) VL_MT_SAFE { return m_storage[index]; }
    const EData& operator[](size_t index) const VL_MT_SAFE { return m_storage[index]; }
    VlWide<N_Words>& operator&=(const VlWide& rhs) {
        VL_AND_W(N_Words, *this, *this, rhs);
        return *this;
    }
    VlWide<N_Words>& operator|=(const VlWide& rhs) {
        VL_OR_W(N_Words, *this, *this, rhs);
        return *this;
    }
    VlWide<N_Words>& operator^=(const VlWide& rhs) {
        VL_XOR_W(N_Words, *this, *this, rhs);
        return *this;
    }
    VlWide<N_Words>& operator+=(const VlWide& rhs) {
        VL_ADD_W(N_Words, *this, *this, rhs);
        return *this;
    }
    VlWide<N_Words>& operator*=(const VlWide& rhs) {
        VlWide<N_Words> out{};
        VL_MUL_W(N_Words, out, *this, rhs);
        for (size_t i = 0; i < N_Words; ++i) m_storage[i] = out.m_storage[i];
        return *this;
    }
    VlWide<N_Words> operator~() const {
        VlWide<N_Words> out;
        VL_NOT_W(N_Words, out, *this);
        return out;
    }

    // METHODS
    EData& at(size_t index) VL_MT_SAFE { return m_storage[index]; }
    const EData& at(size_t index) const VL_MT_SAFE { return m_storage[index]; }
    size_t size() const VL_PURE { return N_Words; }
    EData* data() VL_MT_SAFE { return &m_storage[0]; }
    const EData* data() const VL_MT_SAFE { return &m_storage[0]; }
    inline bool operator<(const VlWide<N_Words>& rhs) const VL_PURE;
};

// Type trait to check if a type is VlWide
template <typename>
struct VlIsVlWide : public std::false_type {};
template <std::size_t N_Words>
struct VlIsVlWide<VlWide<N_Words>> : public std::true_type {};

// Opaque handles to backing store of a VlWide, These are used to pass the
// backing store to runtime functions without having to template all the
// runtime functions on the VlWide template patameters. They created via
// implicit constructors from any VlWide, so a VlWide can be passed directly
// to functions that take one of these handles. The handles are 'opaque' in
// the sense that they are not primitive C++ types. They have necessary
// operators defined to allow them to behave like pointers to the extent
// it is necessary to implement the runtime functions. They are still only
// a single pointer underneath, so they will be passed in registers.

// Read-Write VlWide handle
class WDataOutP final {
    EData* m_datap;  // The backing store - non const as the handle is assignable

    // Use WDataOutP::external() to create a handle from a raw pointer
    explicit WDataOutP(EData* datap) VL_PURE : m_datap{datap} {}

public:
    // FACTORY METHODS
    // Create a handle from a raw pointer - only to be used in verilated*.h
    static WDataOutP external(EData* datap) VL_PURE { return WDataOutP{datap}; }

    // CONSTRUCTORS
    // Implicit conversion from 'VlWide'
    template <std::size_t N_Words>
    // cppcheck-suppress noExplicitConstructor
    /* implicit */ WDataOutP(VlWide<N_Words>& vlWide) VL_PURE : m_datap{vlWide.data()} {}
    WDataOutP(const WDataOutP& other) VL_PURE = default;
    WDataOutP(WDataOutP&& other) VL_PURE = default;
    WDataOutP& operator=(const WDataOutP& other) VL_PURE = default;

    // METHODS
    EData* datap() const VL_PURE { return m_datap; }
    operator bool() const VL_PURE { return m_datap; }
    EData& operator[](size_t index) const VL_PURE { return m_datap[index]; }
    WDataOutP operator+(size_t index) const VL_PURE { return WDataOutP(m_datap + index); }
    WDataOutP operator+(int index) const VL_PURE { return WDataOutP(m_datap + index); }
};
static_assert(sizeof(WDataOutP) == sizeof(EData*), "WDataOutP should be a single pointer");

// Read-Only VlWide handle
class WDataInP final {
    const EData* m_datap;  // The backing store - non const as the handle is assignable

    // Use WDataInP::external() to create a handle from a raw pointer
    explicit WDataInP(const EData* datap) VL_PURE : m_datap{datap} {}

public:
    // FACTORY METHODS
    // Create a handle from a raw pointer - only to be used in verilated*.h
    static WDataInP external(const EData* datap) VL_PURE { return WDataInP{datap}; }

    // CONSTRUCTORS
    // Implicit conversion from 'VlWide'
    template <std::size_t N_Words>
    // cppcheck-suppress noExplicitConstructor
    /* implicit */ WDataInP(VlWide<N_Words>& vlWide) VL_PURE : m_datap{vlWide.data()} {}
    // Implicit conversion from 'const VlWide'
    template <std::size_t N_Words>
    // cppcheck-suppress noExplicitConstructor
    /* implicit */ WDataInP(const VlWide<N_Words>& vlWide) VL_PURE : m_datap{vlWide.data()} {}
    // Implicit conversion from 'WDataOutP'
    // cppcheck-suppress noExplicitConstructor
    /* implicit */ WDataInP(const WDataOutP& owp) VL_PURE : m_datap{owp.datap()} {}
    // Initialize with 'nullptr'
    explicit WDataInP(std::nullptr_t) VL_PURE : m_datap{nullptr} {}
    WDataInP(const WDataInP& other) VL_PURE = default;
    WDataInP(WDataInP&& other) VL_PURE = default;
    WDataInP& operator=(const WDataInP& other) VL_PURE = default;

    // METHODS
    const EData* datap() const VL_PURE { return m_datap; }
    operator bool() const VL_PURE { return m_datap; }
    const EData& operator[](size_t index) const VL_PURE { return m_datap[index]; }
    WDataInP operator+(size_t index) const VL_PURE { return WDataInP(m_datap + index); }
    WDataInP operator+(int index) const VL_PURE { return WDataInP(m_datap + index); }
};
static_assert(sizeof(WDataInP) == sizeof(EData*), "WDataInP should be a single pointer");

inline int _vl_cmp_w(int words, WDataInP const lwp, WDataInP const rwp) VL_PURE;
inline int _vl_cmps_w(int lbits, WDataInP const lwp, WDataInP const rwp) VL_PURE;

template <std::size_t N_Words>
bool VlWide<N_Words>::operator<(const VlWide<N_Words>& rhs) const VL_PURE {
    return _vl_cmp_w(N_Words, *this, rhs) < 0;
}

//===================================================================
// String formatters (required by below containers)

extern std::string VL_TO_STRING_W(int words, const WDataInP obj);

extern std::string VL_TO_STRING(CData lhs);
extern std::string VL_TO_STRING(SData lhs);
extern std::string VL_TO_STRING(IData lhs);
extern std::string VL_TO_STRING(QData lhs);
extern std::string VL_TO_STRING(double lhs);
extern std::string VL_TO_STRING(const std::string& obj) VL_PURE;
template <std::size_t N_Words>
inline std::string VL_TO_STRING(const VlWide<N_Words>& obj) {
    return VL_TO_STRING_W(N_Words, obj);
}

//=========================================================================
// Declare net data types

#ifndef VL_NO_LEGACY
#define VL_SIG8(name, msb, lsb) CData name  ///< Declare signal, 1-8 bits
#define VL_SIG16(name, msb, lsb) SData name  ///< Declare signal, 9-16 bits
#define VL_SIG64(name, msb, lsb) QData name  ///< Declare signal, 33-64 bits
#define VL_SIG(name, msb, lsb) IData name  ///< Declare signal, 17-32 bits
#define VL_SIGW(name, msb, lsb, words) VlWide<words> name  ///< Declare signal, 65+ bits
#endif

#define VL_IN8(name, msb, lsb) CData name  ///< Declare input signal, 1-8 bits
#define VL_IN16(name, msb, lsb) SData name  ///< Declare input signal, 9-16 bits
#define VL_IN64(name, msb, lsb) QData name  ///< Declare input signal, 33-64 bits
#define VL_IN(name, msb, lsb) IData name  ///< Declare input signal, 17-32 bits
#define VL_INW(name, msb, lsb, words) VlWide<words> name  ///< Declare input signal, 65+ bits
#define VL_INOUT8(name, msb, lsb) CData name  ///< Declare bidir signal, 1-8 bits
#define VL_INOUT16(name, msb, lsb) SData name  ///< Declare bidir signal, 9-16 bits
#define VL_INOUT64(name, msb, lsb) QData name  ///< Declare bidir signal, 33-64 bits
#define VL_INOUT(name, msb, lsb) IData name  ///< Declare bidir signal, 17-32 bits
#define VL_INOUTW(name, msb, lsb, words) VlWide<words> name  ///< Declare bidir signal, 65+ bits
#define VL_OUT8(name, msb, lsb) CData name  ///< Declare output signal, 1-8 bits
#define VL_OUT16(name, msb, lsb) SData name  ///< Declare output signal, 9-16 bits
#define VL_OUT64(name, msb, lsb) QData name  ///< Declare output signal, 33-64 bits
#define VL_OUT(name, msb, lsb) IData name  ///< Declare output signal, 17-32 bits
#define VL_OUTW(name, msb, lsb, words) VlWide<words> name  ///< Declare output signal, 65+ bits

//===================================================================
// Functions needed here

constexpr IData VL_CLOG2_CE_Q(QData lhs) VL_PURE {
    // constexpr usage only! Recuses to meet C++11 constexpr func limitations
    return lhs <= 1 ? 0 : VL_CLOG2_CE_Q((lhs + 1) >> 1ULL) + 1;
}

//===================================================================
// Random

// Random Number Generator with internal state
class VlRNG VL_NOT_FINAL {
    std::array<uint64_t, 2> m_state;

public:
    // The default constructor simply sets state, to avoid vl_rand64()
    // having to check for construction at each call
    // Alternative: seed with zero and check on rand64() call
    VlRNG() VL_MT_SAFE;
    explicit VlRNG(uint64_t seed) VL_PURE;
    void srandom(uint64_t n) VL_MT_UNSAFE;
    std::string get_randstate() const VL_MT_UNSAFE;
    void set_randstate(const std::string& state) VL_MT_UNSAFE;
    uint64_t rand64() VL_MT_UNSAFE;
    // Threadsafe, but requires use on vl_thread_rng or vl_current_rng
    static uint64_t vl_thread_rng_rand64() VL_MT_SAFE;
    static uint64_t vl_current_rng_rand64() VL_MT_SAFE;
    static VlRNG& vl_thread_rng() VL_MT_SAFE;
};

// VlRNG that also counts how often it was reseeded, for randomize() to notice.
class VlRNGReseeds final : public VlRNG {
    uint64_t m_reseeds = 0;  // Times the state was set from outside

public:
    void srandom(uint64_t n) VL_MT_UNSAFE {
        VlRNG::srandom(n);
        ++m_reseeds;
    }
    void set_randstate(const std::string& state) VL_MT_UNSAFE {
        VlRNG::set_randstate(state);
        ++m_reseeds;
    }
    uint64_t reseeds() const VL_MT_UNSAFE { return m_reseeds; }
};

//===================================================================
// Metadata of processes
using VlProcessRef = std::shared_ptr<VlProcess>;
class VlForkSync;
class VlForkSyncState;
// Reference from a forked process to the fork..join that its kill completes. Dropping it calls
// the release function given with it, so a process can be destroyed without the timing runtime.
class VlForkSyncOnKillRef final {
    std::shared_ptr<VlForkSyncState> m_statep;  // Fork..join to complete, or nullptr
    void (*m_releasep)(VlForkSyncState*) = nullptr;  // Called once when the reference is dropped

    void reset() {
        // Clear first, as releasing may destroy coroutines
        const std::shared_ptr<VlForkSyncState> statep = std::move(m_statep);
        if (statep) m_releasep(statep.get());
    }

public:
    VlForkSyncOnKillRef() = default;
    VlForkSyncOnKillRef(std::shared_ptr<VlForkSyncState> statep,
                        void (*releasep)(VlForkSyncState*))
        : m_statep{std::move(statep)}
        , m_releasep{releasep} {}
    VL_UNCOPYABLE(VlForkSyncOnKillRef);
    VlForkSyncOnKillRef& operator=(VlForkSyncOnKillRef&& other) {
        reset();
        m_statep = std::move(other.m_statep);
        m_releasep = other.m_releasep;
        return *this;
    }
    VlForkSyncOnKillRef& operator=(std::nullptr_t) {
        reset();
        return *this;
    }
    ~VlForkSyncOnKillRef() { reset(); }
    VlForkSyncState* get() const { return m_statep.get(); }
    VlForkSyncState* operator->() const { return m_statep.get(); }
    explicit operator bool() const { return static_cast<bool>(m_statep); }
};

class VlEvent;
struct VlEventWaitLink;

// Owned through VlProcessRef, also by the frames of the coroutines running it, which is why
// VlCoroutineHandle need not own it; shared_from_this() gives a handle's owning reference
class VlProcess final : public std::enable_shared_from_this<VlProcess> {
    // MEMBERS
    int m_state;  // Current state of the process
    VlProcessRef m_parentp = nullptr;  // Parent process, if exists
    std::set<VlProcess*> m_children;  // Active child processes
    VlForkSyncOnKillRef m_forkSyncOnKillp;  // Optional fork..join counter to decrement on kill
    bool m_forkSyncOnKillDone = false;  // Ensure on-kill callback fires only once
    VlRNG m_rng;  // Per-process RNG (IEEE 1800-2023 18.14)
    VlEventWaitLink* m_waitListp = nullptr;  // Event wait list it waits on, if any
    VlProcess* m_nextKilledp = nullptr;  // Next process on the killed chain of that list
    // Slot of its handle on that list, or where its waiter of a watched value is (see
    // VlDynamicTriggerScheduler::watchSlotIndex), which needs 64 bits
    uint64_t m_waitIndex = 0;
    bool m_waitEvaluates = false;  // Waits on that list to evaluate its trigger
    std::unique_ptr<VlEvent> m_forkDonep;  // Fired as a child completes, if 'wait fork' waited

    // Thread-local current process pointer for hierarchical object seeding
    static thread_local VlProcess* t_currentp;
    // Parent left to release by the destructor releasing parents, if one runs (see ~VlProcess)
    static thread_local VlProcessRef* t_releasingp;

public:
    // std::process object of this process, not owned. Cleared by its destructor.
    VlClass* m_selfp = nullptr;

    // TYPES
    enum : int {  // Type int for compatibility with $c
        FINISHED = 0,
        RUNNING = 1,
        WAITING = 2,
        SUSPENDED = 3,
        KILLED = 4,
    };

    // CONSTRUCTORS
    // Construct independent process
    VlProcess()
        : m_state{RUNNING} {}
    // Construct child process of parent
    explicit VlProcess(VlProcessRef parentp)
        : m_state{RUNNING}
        , m_parentp{parentp} {
        m_parentp->attach(this);
    }

    inline ~VlProcess();

private:
    // Kills this process if 'kill', and its descendants that have not completed, recursing
    // while 'depth' is shallow
    void disableNested(bool kill, int depth);
    // Kills this process if 'kill', and its descendants that have not completed, without
    // recursing
    void disableTree(bool kill);

public:
    void attach(VlProcess* childp) {
        // A killed process runs on until it suspends, so it may fork after leaving its parent.
        if (m_children.empty() && completed() && m_parentp) m_parentp->attach(this);
        m_children.insert(childp);
    }
    // A finished process without children no longer matters to its parent's 'wait fork' or
    // 'disable fork', so it leaves the parent even while handles to it keep it alive, which
    // may leave the parent finished without children too, so this walks up the ancestors in a
    // loop, as a chain of nested forks may be deeper than the stack allows recursion
    void detach(VlProcess* childp) {
        for (VlProcess* procp = this; procp->m_children.erase(childp) && procp->leaves();
             procp = procp->m_parentp.get()) {
            childp = procp;
        }
    }
    void detachIfDone() {
        if (leaves()) m_parentp->detach(this);
    }
    // Whether it leaves its parent, being finished without children
    bool leaves() const { return completed() && m_children.empty() && m_parentp; }

    int state() const { return m_state; }
    void state(int s);
    // IEEE 1800-2023 9.7: killing a completed process still terminates its live
    // descendants, but leaves the process state unchanged
    void disable() { disableNested(!completed(), 0); }
    void disableFork() { disableNested(false, 0); }
    void forkSyncOnKill(std::shared_ptr<VlForkSyncState> forkSyncp);
    void forkSyncOnKillClear(VlForkSyncState* forkSyncp);
    bool completed() const { return state() == FINISHED || state() == KILLED; }
    bool completedFork() const {
        for (const VlProcess* const childp : m_children)
            if (!childp->completed()) return false;
        return true;
    }
    /// Event a 'wait fork' of this process waits on, which a child fires as it completes
    inline VlEvent& forkDoneEvent();
    // Implements std::process::self(): set 'selfRef' to the std::process object of 'processp',
    // creating it if needed.
    template <typename T_Class, typename T_Syms>
    static void self(VlClassRef<T_Class>& selfRef, const VlProcessRef& processp, T_Syms* symsp) {
        // std::process with 0 references may be waiting in VlDeleter, so don't assign it to avoid
        // use-after-free. This can happen if self() gets called after the current std::process
        // loses all references to it and gets queued for deletion.
        T_Class* const selfp = dynamic_cast<T_Class*>(processp->m_selfp);
        if (selfp && selfp->refCount() != 0) {
            selfRef = VlClassRef<T_Class>{selfp};
            return;
        }
        // As VL_NEW, but process::new() takes the process first
        selfRef = VlClassRef<T_Class>{symsp->__Vm_deleter, processp, symsp};
        processp->m_selfp = &*selfRef;
    }
    /// Set the event wait list this process waits on, or nullptr once it no longer waits there
    void waitListp(VlEventWaitLink* listp) { m_waitListp = listp; }
    /// Whether it waits on the event wait list to evaluate its trigger, not to resume
    void waitEvaluates(bool flag) { m_waitEvaluates = flag; }
    /// Slot of its handle on the event wait list it waits on
    uint64_t waitIndex() const { return m_waitIndex; }
    void waitIndex(const uint64_t index) { m_waitIndex = index; }
    /// Next process on the killed chain of the event wait list it waits on
    VlProcess* nextKilledp() const { return m_nextKilledp; }
    void nextKilledp(VlProcess* const processp) { m_nextKilledp = processp; }
    bool isKilled() const { return state() == KILLED; }

    // Random state (IEEE 1800-2023 9.7, 18.14)
    void srandom(uint64_t seed) VL_MT_UNSAFE { m_rng.srandom(seed); }
    std::string randstate() const VL_MT_UNSAFE;
    void randstate(const std::string& state) VL_MT_UNSAFE;

    // Current process tracking for hierarchical object seeding. Code that saves the current
    // process makes it current again before it returns or suspends, while the code further up
    // the stack that made it current still holds it, so it does not own the saved process.
    static VlProcess* currentp() VL_MT_UNSAFE { return t_currentp; }
    // Set the current process. A killed process is never made current, as it should run no code
    // that draws from it (IEEE 1800-2023 9.7). A finished process may be: procedures without
    // timing that run in one function share one process, which the first of them to end
    // finishes.
    static void currentp(VlProcess* processp) VL_MT_UNSAFE {
        t_currentp = processp && processp->state() == KILLED ? nullptr : processp;
    }
    // Return process RNG if in a process, else thread RNG
    static VlRNG& currentRng() VL_MT_SAFE;
};

inline std::string VL_TO_STRING(const VlProcessRef&) { return std::string("process"); }

template <typename T_Value>
class VlRefPin;

//===================================================================
/// Verilog typeless mailbox message (IEEE 1800-2023 15.4.9). Holds a message value of any
/// type, or refers to the variable that receives a message.

class VlMailboxMessage final {
    // TYPES
    struct Value VL_NOT_FINAL {
        virtual ~Value() = default;
    };
    template <typename T_Value>
    struct TypedValue final : Value {
        const T_Value m_value;  // Message value
        explicit TypedValue(const T_Value& value)
            : m_value{value} {}
    };
    // Integral values of every width up to 64 bits are stored as QData
    template <typename T_Value>
    using Stored =
        typename std::conditional<std::is_integral<T_Value>::value, QData, T_Value>::type;

    // MEMBERS
    const char* m_typeName = "";  // Type name, the same for equivalent types
    std::shared_ptr<const Value> m_valuep;  // Message value
    void* m_varp = nullptr;  // Variable that receives a message
    const char* m_filename = "";  // Source location of the receiving call
    int m_lineno = 0;  // Source location of the receiving call
    bool (*m_receivep)(void* varp, const Value& value) = nullptr;  // Assigns m_varp if not null

    // METHODS
    template <typename T_Var>
    static bool receive(void* varp, const Value& value) {
        // The type check guards against different C++ types with the same type name
        const auto* const typedp = dynamic_cast<const TypedValue<Stored<T_Var>>*>(&value);
        if (typedp && varp) *static_cast<T_Var*>(varp) = static_cast<T_Var>(typedp->m_value);
        return typedp;
    }
    // Clear the bits above width, the message expression may not be clean
    template <typename T_Value>
    static QData clean(const T_Value& value, int width, std::true_type) {
        return static_cast<QData>(value) & VL_MASK_Q(width);
    }
    template <std::size_t N_Words>
    static VlWide<N_Words> clean(VlWide<N_Words> value, int width, std::false_type) {
        value[N_Words - 1] &= VL_MASK_E(width);
        return value;
    }
    template <typename T_Value>
    static const T_Value& clean(const T_Value& value, int, std::false_type) {
        return value;
    }

public:
    // CONSTRUCTORS
    VlMailboxMessage() = default;
    VlMailboxMessage(const VlMailboxMessage&) = default;
    // Message of a put() or try_put()
    template <typename T_Value>
    static VlMailboxMessage val(const char* typeName, int width, const T_Value& value) {
        VlMailboxMessage msg;
        msg.m_typeName = typeName;
        msg.m_valuep = std::make_shared<const TypedValue<Stored<T_Value>>>(
            clean(value, width, std::is_integral<T_Value>{}));
        return msg;
    }
    // Variable of a get(), try_get(), peek() or try_peek()
    template <typename T_Var>
    static VlMailboxMessage ref(const char* typeName, T_Var& var, const char* filename,
                                int lineno) {
        VlMailboxMessage msg;
        msg.m_typeName = typeName;
        msg.m_varp = &var;
        msg.m_filename = filename;
        msg.m_lineno = lineno;
        msg.m_receivep = &receive<T_Var>;
        return msg;
    }
    // Container element of a get(), try_get(), peek() or try_peek()
    template <typename T_Var>
    static VlMailboxMessage ref(const char* typeName, const VlRefPin<T_Var>& pin,
                                const char* filename, int lineno) {
        return ref(typeName, static_cast<T_Var&>(pin), filename, lineno);
    }
    // Pass a temporary from ref() as a ref argument
    VlMailboxMessage& lvalue() { return *this; }
    // Store a message, or receive a message into the referred variable
    VlMailboxMessage& operator=(const VlMailboxMessage& that);
    // Whether the variable can receive the message (IEEE 1800-2023 15.4.9)
    static bool match(const VlMailboxMessage& var, const VlMailboxMessage& msg) {
        return !std::strcmp(var.m_typeName, msg.m_typeName)
               && var.m_receivep(nullptr, *msg.m_valuep);
    }
    // Parameterized mailbox messages always match
    template <typename T_Var, typename T_Value>
    static bool match(const T_Var&, const T_Value&) {
        return true;
    }
    const char* typeName() const { return m_typeName; }
};

inline std::string VL_TO_STRING(const VlMailboxMessage& obj) { return obj.typeName(); }

// Use process RNG if in a process, else thread RNG (IEEE 1800-2023 18.14)
inline uint64_t vl_rand64() VL_MT_SAFE { return VlRNG::vl_current_rng_rand64(); }

/// Makes a process current until destroyed, then makes the previous current process current
/// again, around code that runs in a process of its own (IEEE 1800-2023 18.14.1)
class VlProcessCurrentGuard final {
    // Previous current process. Not owned, see VlProcess::currentp()
    VlProcess* const m_prevp = VlProcess::currentp();

public:
    explicit VlProcessCurrentGuard(VlProcess* processp) VL_MT_UNSAFE {
        VlProcess::currentp(processp);
    }
    ~VlProcessCurrentGuard() VL_MT_UNSAFE { VlProcess::currentp(m_prevp); }
    VL_UNCOPYABLE(VlProcessCurrentGuard);
};

//===================================================================
// SystemVerilog event type

struct VlNull;

class VlEventBase VL_NOT_FINAL {
public:
    virtual ~VlEventBase() = default;

    // 'evalStamp' is the stamp of the model's current evaluation, see VlEvent
    virtual void fire(QData evalStamp) = 0;
    virtual bool isFired() const = 0;
    virtual bool isTriggered(QData evalStamp) const = 0;
    virtual void clearFired() = 0;
};

/// Wait list of the processes waiting on one event, or on a wait queue of the std package (see
/// VlWaitQueue), as seen by them and by its waiting processes. The timing scheduler owns the
/// list. In a model with parallel MTasks, logic in any MTask may fire an event or wake a wait
/// queue, so notify() and notifyOne() only use the atomics here, and the next pointer that only
/// the one pusher writes before a release CAS publishes it: the first fire, wake or kill of a
/// waiter since the last trigger evaluation pushes the list onto the scheduler's pending chain.
/// Starting a wait, killing a waiter, trigger evaluation and finishing only happen while no
/// MTask runs in parallel: in the serial scheduling steps, or in an MTask that controls
/// processes, which runs alone (see V3OrderMTaskFixHazards).
struct VlEventWaitLink VL_NOT_FINAL {
    // Event waited on, while the list is live. It outlives the list while it has waiters: as
    // static storage, as a member of the class object of its waiters, which keep it alive, or
    // as an assignable event the list keeps alive. As a member of a class object reached
    // through tracked handles (see V3Timing), it may die once one is written, before the next
    // trigger evaluation takes its waiters. Whichever of the event and the list goes first then
    // unlinks the other (see ~VlEvent), as when the model finishes.
    VlEvent* m_eventp = nullptr;
    std::atomic<bool> m_pending{false};  // On the pending chain, or about to be pushed onto it
    std::atomic<bool> m_fired{false};  // Fired, so its waiters resume, and it takes no new ones
    std::atomic<bool> m_wokenOne{false};  // Woken, so its first waiter resumes (wait queues)
    bool m_isQueue = false;  // Waited on as a wait queue (see VlWaitQueue)
    size_t m_live = 0;  // Waiting processes not killed, counted for wait queues only
    VlEventWaitLink* m_nextp = nullptr;  // Next list on the pending chain
    std::atomic<VlEventWaitLink*>* m_headpp = nullptr;  // Head of the pending chain
    std::atomic<bool>* m_reevaluatep = nullptr;  // Flag to evaluate the waiters to evaluate
    VlProcess* m_killedHeadp = nullptr;  // Killed waiters to drop, in any order
    /// Resume the waiters at the next trigger evaluation. A fired list takes no new waiters
    /// (IEEE 1800-2023 15.5.2). Called by logic in any MTask: it is thread safe only against
    /// other notify() calls, as under the MTask scheduling nothing else on the list runs in
    /// parallel with it (see above).
    void notify() VL_MT_SAFE {
        m_fired.store(true, std::memory_order_relaxed);
        push();
    }
    /// Resume the first waiter of a wait queue at the next trigger evaluation. Called like
    /// notify(), and thread safe in the same way.
    void notifyOne() VL_MT_SAFE {
        m_wokenOne.store(true, std::memory_order_relaxed);
        push();
    }
    /// Drop this killed waiter from its slot at the next trigger evaluation that drains the
    /// pending lists (see VlDynamicTriggerScheduler::evaluate), where its handle keeps it alive,
    /// and the list is not freed before that drain. A waiter selected to resume from it is
    /// dropped when it would resume instead (see VlDynamicTriggerScheduler::resumeSelected).
    /// Called once per process: by its kill, or when it starts waiting already killed.
    void noteKilled(VlProcess& process) {
        // A waiter selected to resume no longer counts as waiting (see SELECTED)
        if (m_isQueue && process.waitIndex() != SELECTED) --m_live;
        process.nextKilledp(m_killedHeadp);
        m_killedHeadp = &process;
        push();
    }
    // Slot index of a process selected to resume from a wait queue, which keeps its link to the
    // list until it resumes (see VlDynamicTriggerScheduler::selectFirst)
    static constexpr size_t SELECTED = ~static_cast<size_t>(0);
    /// Evaluate the triggers of the waiters to evaluate at the next trigger evaluation, as
    /// one of them changed the state of its process, which evaluating its trigger as when
    /// polling sets back to waiting (see VlProcess::state)
    void noteStateChanged() VL_MT_SAFE { m_reevaluatep->store(true, std::memory_order_relaxed); }
    /// Take the killed waiters to drop
    VlProcess* takeKilled() {
        VlProcess* const headp = m_killedHeadp;
        m_killedHeadp = nullptr;
        return headp;
    }

private:
    // Only the caller that sets 'm_pending' writes 'm_nextp', before the release CAS publishes it
    void push() VL_MT_SAFE {
        if (m_pending.exchange(true, std::memory_order_acq_rel)) return;
        m_nextp = m_headpp->load(std::memory_order_relaxed);
        while (!m_headpp->compare_exchange_weak(m_nextp, this, std::memory_order_release,
                                                std::memory_order_relaxed)) {}
    }
};

class VlEvent final : public VlEventBase {
    // MEMBERS
    // Bit 0: fired on this scheduling iteration. Other bits: stamp of the model evaluation it was
    // last fired in. The model increases the stamp by 2 at the start of each evaluation, so the
    // event is triggered until then, while its stamp is not less than the current one. Clearing
    // visits no event, and a copy keeps the triggered state. MTasks running in parallel may
    // fire, copy or read the triggered state of the same event, reached through class handles,
    // all firing it with the same stamp, so those are relaxed atomic accesses. Only clearing and
    // reading the fired bit happen in the serial scheduling steps alone.
    alignas(8) QData m_state = 0;
    VlEventWaitLink* m_waitp = nullptr;  // Wait list of processes waiting, if any
    // The model's wait sequence when last fired, see firedSince(). Atomic, as processes running
    // in parallel may fire the event, also without compiler support for VL_ATOMIC_*.
    std::atomic<QData> m_waitSeq{0};

public:
    // CONSTRUCTORS
    VlEvent() = default;
    // A copy does not take over the wait list of the original. Sharing the waiters of the
    // original, as a shallow copy of an object does (IEEE 1800-2023 8.12, 15.5.5), needs a
    // VlAssignableEvent.
    VlEvent(const VlEvent& other)
        : m_state{VL_ATOMIC_LOAD_RELAXED(other.m_state)}
        , m_waitSeq{other.m_waitSeq.load(std::memory_order_relaxed)} {}
    VlEvent& operator=(const VlEvent& other) {
        // The wait list stays the event's own, as in a copy
        VL_ATOMIC_STORE_RELAXED(m_state, VL_ATOMIC_LOAD_RELAXED(other.m_state));
        m_waitSeq.store(other.m_waitSeq.load(std::memory_order_relaxed),
                        std::memory_order_relaxed);
        return *this;
    }
    ~VlEvent() override {
        if (VL_UNLIKELY(m_waitp)) m_waitp->m_eventp = nullptr;
    }

    friend class VlAssignableEvent;
    // METHODS
    VL_ATTR_ALWINLINE void fire(QData evalStamp) override {
        VL_ATOMIC_STORE_RELAXED(m_state, evalStamp | 1);
        if (VL_UNLIKELY(m_waitp)) m_waitp->notify();
    }
    /// Wait list of the timing scheduler that firing notifies, if any
    VlEventWaitLink* waitp() const { return m_waitp; }
    void waitp(VlEventWaitLink* waitp) { m_waitp = waitp; }
    VL_ATTR_ALWINLINE bool isFired() const override { return m_state & 1; }
    VL_ATTR_ALWINLINE bool isTriggered(QData evalStamp) const override {
        return VL_ATOMIC_LOAD_RELAXED(m_state) >= evalStamp;
    }
    VL_ATTR_ALWINLINE void clearFired() override { m_state &= ~static_cast<QData>(1); }
    // A dynamic wait takes the model's wait sequence, which then increases, when it starts and
    // each time it evaluates its trigger, and so does each trigger evaluation of the dynamic
    // waits when it starts. Firing stamps the event with the current sequence, so a wait wakes
    // on exactly the fires after it started or last evaluated its trigger, and a wait woken on a
    // wait list, which evaluates its trigger only then, on the fires after the trigger
    // evaluation before the last, as if it evaluated its trigger at each. The event is not
    // changed: waits started before a fire all see it, and none started after it
    // (IEEE 1800-2023 15.5.2).
    VL_ATTR_ALWINLINE void stampWaitSeq(QData seq) {
        m_waitSeq.store(seq, std::memory_order_relaxed);
    }
    VL_ATTR_ALWINLINE bool firedSince(QData consumedSeq, QData evaluatedSeq) const {
        const QData seq = m_waitSeq.load(std::memory_order_relaxed);
        return seq > consumedSeq && seq > evaluatedSeq;
    }
    // The sequence of the last fire
    VL_ATTR_ALWINLINE QData waitSeq() const { return m_waitSeq.load(std::memory_order_relaxed); }
    // Not assignable, so never null, and equal only to itself (IEEE 1800-2023 15.5.5.3)
    bool isNull() const { return false; }
    bool isSame(const VlEvent& other) const { return this == &other; }
    // Make it a new event, as an automatic event is on each entry of its scope
    VL_ATTR_ALWINLINE void renew() { VL_ATOMIC_STORE_RELAXED(m_state, 0); }
    // As renew(), where no other handle, so no other thread, can refer to the event
    VL_ATTR_ALWINLINE void renewUnshared() { m_state = 0; }
};

class VlAssignableEvent final : public std::shared_ptr<VlEvent>, public VlEventBase {
public:
    // Constructor
    VlAssignableEvent()
        : std::shared_ptr<VlEvent>(new VlEvent) {}
    // Null, with no synchronization object (IEEE 1800-2023 6.17)
    VlAssignableEvent(const VlNull&) {}
    ~VlAssignableEvent() override = default;
    VlAssignableEvent& operator=(const VlNull&) {
        std::shared_ptr<VlEvent>::reset();
        return *this;
    }

    // METHODS
    // Firing a null event has no effect, and it is never triggered (IEEE 1800-2023 15.5.3,
    // 15.5.5.2)
    VL_ATTR_ALWINLINE void fire(QData evalStamp) override {
        if (VL_LIKELY(get())) (*this)->fire(evalStamp);
    }
    VL_ATTR_ALWINLINE bool isFired() const override { return get() && ((*this)->m_state & 1); }
    VL_ATTR_ALWINLINE bool isTriggered(QData evalStamp) const override {
        return get() && (*this)->isTriggered(evalStamp);
    }
    VL_ATTR_ALWINLINE void clearFired() override {
        if (VL_LIKELY(get())) (*this)->m_state &= ~static_cast<QData>(1);
    }
    VL_ATTR_ALWINLINE void stampWaitSeq(QData seq) {
        if (VL_LIKELY(get())) (*this)->stampWaitSeq(seq);
    }
    VL_ATTR_ALWINLINE bool firedSince(QData consumedSeq, QData evaluatedSeq) const {
        return get() && (*this)->firedSince(consumedSeq, evaluatedSeq);
    }
    VL_ATTR_ALWINLINE QData waitSeq() const { return get() ? (*this)->waitSeq() : 0; }
    bool isNull() const { return !get(); }
    bool isSame(const VlAssignableEvent& other) const { return get() == other.get(); }
    // The event waited on: a null one waits on an event nothing fires (IEEE 1800-2023 15.5.5.2
    // leaves the outcome undefined)
    std::shared_ptr<VlEvent> waited() const {
        return VL_LIKELY(get()) ? std::shared_ptr<VlEvent>{*this} : std::make_shared<VlEvent>();
    }
    // Make it a new event, as an automatic event is on each entry of its scope: in place, unless
    // another handle refers to the old one, which keeps it. Only copies of this handle refer to
    // an event (the model makes no weak references), so a count of one means no other does.
    VL_ATTR_ALWINLINE void renew() {
        if (VL_LIKELY(use_count() == 1)) {
            (*this)->renew();
        } else {
            referToNew();
        }
    }
    // As renew(), where no other handle can refer to the event
    VL_ATTR_ALWINLINE void renewUnshared() { (*this)->renewUnshared(); }

private:
    VL_ATTR_NOINLINE void referToNew() { std::shared_ptr<VlEvent>::reset(new VlEvent); }
};

// Type trait: whether T is an event, or an unpacked array of events
template <typename T_Element>
struct VlIsEvent final : std::is_base_of<VlEventBase, T_Element> {};
template <typename T_Element, std::size_t N_Depth>
struct VlIsEvent<VlUnpacked<T_Element, N_Depth>> final
    : std::integral_constant<bool, VlIsEvent<T_Element>::value> {};

inline VlProcess::~VlProcess() {
    if (m_parentp) m_parentp->detach(this);
    if (t_currentp == this) currentp(m_parentp.get());
    // Releasing the last reference to the parent destroys it, which releases its own parent, and
    // so on up a chain of nested forks, so the outermost destructor releasing a last reference
    // releases them in turn
    if (!m_parentp || m_parentp.use_count() > 1) return;
    if (t_releasingp) {
        if (!*t_releasingp) *t_releasingp = std::move(m_parentp);
        return;
    }
    VlProcessRef releasing = std::move(m_parentp);
    t_releasingp = &releasing;
    while (releasing) {
        // reset() empties 'releasing' before dropping the parent, so the parent's destructor,
        // if this destroys it, refills 'releasing'
        releasing.reset();
    }
    t_releasingp = nullptr;
}
VlEvent& VlProcess::forkDoneEvent() {
    if (!m_forkDonep) m_forkDonep.reset(new VlEvent);
    return *m_forkDonep;
}

// The triggered state is relative to the evaluation of the model, which is not known here
inline std::string VL_TO_STRING(const VlEventBase&) { return "event"s; }

// RNG for shuffle()
class VlURNG final {
public:
    using result_type = size_t;
    static constexpr size_t min() { return 0; }
    static constexpr size_t max() { return 1ULL << 31; }
    size_t operator()() { return VL_MASK_I(31) & vl_rand64(); }
};

// The randomize() calls user code began on this thread, so a static randc variable, one for all
// the objects of its class, takes one value of its cycle in a call randomizing several of them
inline uint64_t& vlRandcCalls() VL_MT_SAFE {
    static thread_local uint64_t s_calls = 0;
    return s_calls;
}

template <typename T_Value, uint64_t N_NumValues>
class VlRandC final {
    T_Value m_remaining = 0;  // Number of values to pull before re-randomize
    T_Value m_lfsr = 1;  // LFSR state
    uint64_t m_call = 0;  // vlRandcCalls() of the call randomizeOnce() took m_value in
    T_Value m_value = 0;  // Value randomizeOnce() took

public:
    // CONSTRUCTORS
    VlRandC() {
        static_assert(N_NumValues >= 1, "");
        static_assert(sizeof(T_Value) == 8 || (N_NumValues < (1ULL << (8 * sizeof(T_Value)))), "");
    }
    // METHODS
    T_Value randomize(VlRNG& rngr) {
        if (VL_UNLIKELY(!m_remaining)) reseed(rngr);
        // Polynomials are first listed at https://users.ece.cmu.edu/~koopman/lfsr/
        static constexpr uint64_t s_polynomials[] = {
            0x0ULL,  // 0 never used (constant, no randomization)
            0x0ULL,  // 1
            0x3ULL,        0x5ULL,       0x9ULL,        0x12ULL,       0x21ULL,
            0x41ULL,       0x8eULL,      0x108ULL,      0x204ULL,      0x402ULL,
            0x829ULL,      0x100dULL,    0x2015ULL,     0x4001ULL,
            0x8016ULL,  // 16
            0x10004ULL,    0x20040ULL,   0x40013ULL,    0x80004ULL,    0x100002ULL,
            0x200001ULL,   0x400010ULL,  0x80000dULL,   0x1000004ULL,  0x2000023ULL,
            0x4000013ULL,  0x8000004ULL, 0x10000002ULL, 0x20000029ULL, 0x40000004ULL,
            0x80000057ULL,  // 32
            0x100000029ULL  // 33
        };
        constexpr uint32_t clogWidth = VL_CLOG2_CE_Q(N_NumValues) + 1;
        constexpr uint32_t lfsrWidth = (clogWidth < 2) ? 2 : clogWidth;
        constexpr T_Value polynomial = static_cast<T_Value>(s_polynomials[lfsrWidth]);
        // printf("  numV=%ld w=%d poly=%x\n", N_NumValues, lfsrWidth, polynomial);
        //  Loop until get reasonable value. Because we picked a LFSR of at most one
        //  extra bit in width, this will only require at most on average 1.5 loops
        do {
            m_lfsr = (m_lfsr & 1ULL) ? ((m_lfsr >> 1ULL) ^ polynomial) : (m_lfsr >> 1ULL);
        } while (m_lfsr > N_NumValues);  // Note if == then output value 0
        --m_remaining;
        T_Value result = (m_lfsr == N_NumValues) ? 0 : m_lfsr;
        // printf("    result=%x  (numv=%ld, rem=%d)\n", result, N_NumValues, m_remaining);
        return result;
    }
    // The value of a static randc variable in randomize() call 'call', the next of its cycle
    // only in the first randomization of the call
    T_Value randomizeOnce(VlRNG& rngr, uint64_t call) {
        if (call != m_call) {
            m_call = call;
            m_value = randomize(rngr);
        }
        return m_value;
    }
    void reseed(VlRNG& rngr) {
        constexpr uint32_t lfsrWidth = VL_CLOG2_CE_Q(N_NumValues) + 1;
        m_remaining = N_NumValues;
        do {
            m_lfsr = rngr.rand64() & VL_MASK_Q(lfsrWidth);
            // printf("    lfsr.reseed=%x\n", m_lfsr);
        } while (!m_lfsr);  // 0 not a legal seed
    }
};

// The randc cycles of the elements of a randc array, one per element (IEEE 1800-2023 18.4), by
// the key of the element: its key in an associative array of values, else its position
template <typename T_Value, uint64_t N_NumValues, typename T_Key = uint64_t>
class VlRandCArray final {
    std::map<T_Key, VlRandC<T_Value, N_NumValues>> m_cycles;  // The cycle of each element

public:
    // METHODS
    T_Value randomize(VlRNG& rngr, const T_Key& key) { return m_cycles[key].randomize(rngr); }
    // Of a static randc array, the value of element 'key' in randomize() call 'call': taken in
    // the call's first randomization of the element, then kept (see VlRandC::randomizeOnce)
    T_Value randomizeOnce(VlRNG& rngr, const T_Key& key, uint64_t call) {
        return m_cycles[key].randomizeOnce(rngr, call);
    }
};

// These require the class object to have the thread safety lock
inline IData VL_RANDOM_RNG_I(VlRNG& rngr) VL_MT_UNSAFE { return rngr.rand64(); }
inline QData VL_RANDOM_RNG_Q(VlRNG& rngr) VL_MT_UNSAFE { return rngr.rand64(); }
extern double VL_RANDOM_RNG_D(VlRNG& rngr) VL_MT_UNSAFE;
extern WDataOutP VL_RANDOM_RNG_W(VlRNG& rngr, int obits, WDataOutP outwp) VL_MT_UNSAFE;

//===================================================================
// Readmem/Writemem operation classes

class VlReadMem final {
    const bool m_hex;  // Hex format
    const int m_bits;  // Bit width of values
    const std::string& m_filename;  // Filename
    const QData m_start;  // Start address (as specified by user)
    const QData m_end;  // End address (as specified by user), or ~0 when not specified
    const bool m_descending;  // Start address is above end, so addresses decrement
    FILE* m_fp = nullptr;  // File handle for filename
    QData m_addr = 0;  // Next address to read
    int m_linenum = 0;  // Line number last read from file
    bool m_anyAddr = false;  // Had address directive in the file
    bool checkRange(QData addr) const;

public:
    VlReadMem(bool hex, int bits, const std::string& filename, QData start, QData end);
    ~VlReadMem();
    bool isOpen() const { return m_fp != nullptr; }
    int linenum() const { return m_linenum; }
    bool get(QData& addrr, std::string& valuer);
    void setData(void* valuep, const std::string& rhs);
};

class VlWriteMem final {
    const bool m_hex;  // Hex format
    const int m_bits;  // Bit width of values
    const bool m_descending;  // Start address is above end, so addresses decrement
    FILE* m_fp = nullptr;  // File handle for filename
    QData m_addr = 0;  // Next address to write
public:
    VlWriteMem(bool hex, int bits, const std::string& filename, QData start, QData end);
    ~VlWriteMem();
    bool isOpen() const { return m_fp != nullptr; }
    void print(QData addr, bool addrstamp, const void* valuep);
};

template <typename T_Class>
class VlClassRef;

// Whether 'value' is a NaN, which unique() and unique_index() take as equal to no value, so as
// always new
template <typename T_Value>
inline bool vl_unique_nan(const T_Value&) {
    return false;
}
template <>
inline bool vl_unique_nan(const double& value) {
    // By its bits, as a floating-point comparison of a signaling NaN raises an exception
    uint64_t bits;
    std::memcpy(&bits, &value, sizeof(bits));
    return (bits & 0x7fffffffffffffffULL) > 0x7ff0000000000000ULL;
}

// A 'with' clause that may change its array, as it calls a task or function or writes a variable.
// The array methods of such a clause walk the array as below; those of other clauses as before.
template <typename T_Func>
struct VlWithMayChange final {
    T_Func m_func;  // The clause
    template <typename T_Index, typename T_Item>
    auto operator()(const T_Index& index, const T_Item& item) const
        -> decltype(m_func(index, item)) {
        return m_func(index, item);
    }
};
template <typename T_Func>
VlWithMayChange<T_Func> vlWithMayChange(T_Func func) {
    return VlWithMayChange<T_Func>{func};
}

// Call 'body' with the index and a copy of each element of a queue's or a dynamic array's
// 'array', in order (or in reverse), until it returns true. A 'with' clause called by 'body' may
// grow or shrink the array, so each element is indexed, up to the smaller of the size the array
// had first and the size it has at each step (or, in reverse, from below that size).
template <typename T_Array, typename T_Body>
void vl_with_each(const T_Array& array, bool reverse, T_Body body) {
    const size_t firstSize = array.size();
    for (size_t n = 0; n < firstSize; ++n) {
        const size_t i = reverse ? firstSize - 1 - n : n;
        if (i >= array.size()) {
            if (reverse) continue;
            return;
        }
        const auto value = array[i];
        if (body(static_cast<IData>(i), value)) return;
    }
}
// Call 'body' with the key and a copy of the value of each element of an associative array's
// 'map', in order of key (or in reverse), until it returns true. A 'with' clause called by
// 'body' may add or remove keys, so the keys the map has first are visited, unless removed.
template <typename T_Map, typename T_Body>
void vl_with_each_assoc(const T_Map& map, bool reverse, T_Body body) {
    std::vector<typename T_Map::key_type> keys;
    keys.reserve(map.size());
    for (const auto& i : map) keys.push_back(i.first);
    if (reverse) std::reverse(keys.begin(), keys.end());
    for (const auto& key : keys) {
        const auto it = map.find(key);
        if (it == map.end()) continue;
        const auto value = it->second;
        if (body(key, value)) return;
    }
}

// Type-erased backing storage for VlDeque
class VlDequeImpl final {
public:
    using size_type = std::size_t;
    using difference_type = std::ptrdiff_t;
    struct Ops final {
        void (*construct)(void*);
        void (*copyConstruct)(void*, const void*);
        void (*moveConstruct)(void*, void*);
        void (*copyAssign)(void*, const void*);
        void (*moveAssign)(void*, void*);
        void (*destroy)(void*);
    };

private:
    struct VlBlock final {
        const size_type m_elementSize;  // Element size in bytes
        const size_type m_capacity;  // Elements per block
        unsigned char* const m_storagep;  // Aligned elements storage

        static VlBlock* construct(size_type elementSize, size_type elementAlignment,
                                  size_type capacity);
        static void destroy(VlBlock* blockp);

    private:
        VlBlock(size_type elementSize, size_type capacity, unsigned char* storagep);
        VlBlock(const VlBlock&) = delete;
        ~VlBlock() = default;
    };

public:
    class iterator final {
        friend class VlDequeImpl;
        VlBlock* const* m_blockpp = nullptr;  // Current block
        unsigned char* m_currentp = nullptr;  // Current element address
        iterator(VlBlock* const* blockpp, unsigned char* currentp)
            : m_blockpp{blockpp}
            , m_currentp{currentp} {}

    public:
        iterator() = default;
        void* datap() const VL_PURE { return m_currentp; }
        iterator& operator++();
        iterator& operator--();
        iterator& operator+=(difference_type offset);
        difference_type operator-(const iterator& rhs) const;
        bool operator==(const iterator& rhs) const {
            return m_blockpp == rhs.m_blockpp && m_currentp == rhs.m_currentp;
        }
    };

private:
    static constexpr size_type INITIAL_MAP_CAPACITY = 8;
    static constexpr size_type BLOCK_BYTES = 512;
    size_type m_elementSize;  // Element size in bytes
    size_type m_elementAlignment;  // Element alignment in bytes
    size_type m_blockSizeLog2;  // Log2 of the number of elements per block
    const Ops* m_opsp;  // Element operations
    VlBlock** m_blocksp = nullptr;  // Array of blocks
    size_type m_mapCapacity = 0;  // Size of m_blocksp
    size_type m_allocatedBlocks = 0;  // Allocated blocks
    size_type m_firstBlock = 0;  // First allocated and used block
    size_type m_frontOffset = 0;  // Offset of the first used slot in its block
    size_type m_size = 0;  // Used slots

    size_type blockSize() const { return size_type{1} << m_blockSizeLog2; }
    size_type blockIndex(size_type slot) const { return m_firstBlock + (slot >> m_blockSizeLog2); }
    unsigned char* slotp(size_type index) const;
    void reserveMap(bool atFront, size_type blocks = 1);
    void ensureBackSlot(size_type slots = 1);
    void ensureFrontSlot();
    void swap(VlDequeImpl& rhs) noexcept;

public:
    VlDequeImpl(size_type elementSize, size_type elementAlignment, const Ops& ops);
    VlDequeImpl(const VlDequeImpl& rhs);
    VlDequeImpl(VlDequeImpl&& rhs) noexcept;
    ~VlDequeImpl();
    template <typename T_Value, typename T_Iterator>
    void assign(T_Iterator begin_it, T_Iterator end_it) {
        const size_type new_size = std::distance(begin_it, end_it);
        clear(new_size);
        ensureBackSlot(new_size);
        for (; begin_it != end_it; ++begin_it) {
            new (slotp(m_size)) T_Value(*begin_it);
            ++m_size;
        }
    }
    VlDequeImpl& operator=(const VlDequeImpl& rhs);
    VlDequeImpl& operator=(VlDequeImpl&& rhs) noexcept;
    size_type size() const { return m_size; }
    bool empty() const { return !m_size; }
    void clear(size_type keep_slots = 1);
    void* at(size_type index) { return slotp(index); }
    const void* at(size_type index) const { return slotp(index); }
    void push_front(const void* valuep);
    void push_front_move(void* valuep);
    void push_back(const void* valuep);
    void push_back_move(void* valuep);
    void pop_front();
    void pop_back();
    void resize(size_type size);
    void resize(size_type size, const void* valuep);
    iterator insert(iterator position, const void* valuep);
    iterator erase(iterator position);
    iterator begin() const;
    iterator end() const;
};

template <typename T_Value>
class VlDeque final {
    VlDequeImpl m_deque;  // Type-erased backing storage
    static const VlDequeImpl::Ops& ops() {
        static const VlDequeImpl::Ops s_ops{
            [](void* p) { new (p) T_Value{}; },
            [](void* p, const void* valuep) {
                new (p) T_Value{*static_cast<const T_Value*>(valuep)};
            },
            [](void* p, void* valuep) {
                new (p) T_Value{std::move(*static_cast<T_Value*>(valuep))};
            },
            [](void* p, const void* valuep) {
                *static_cast<T_Value*>(p) = *static_cast<const T_Value*>(valuep);
            },
            [](void* p, void* valuep) {
                *static_cast<T_Value*>(p) = std::move(*static_cast<T_Value*>(valuep));
            },
            [](void* p) { static_cast<T_Value*>(p)->~T_Value(); }};
        return s_ops;
    }

public:
    using value_type = T_Value;
    using size_type = std::size_t;
    using difference_type = std::ptrdiff_t;
    template <bool N_Const>
    class Iterator final {
        friend class VlDeque;
        template <bool>
        friend class Iterator;
        VlDequeImpl::iterator m_iterator;  // Type-erased iterator
        explicit Iterator(VlDequeImpl::iterator iterator)
            : m_iterator{iterator} {}

    public:
        using iterator_category = std::random_access_iterator_tag;
        using value_type = T_Value;
        using difference_type = std::ptrdiff_t;
        using pointer = typename std::conditional<N_Const, const T_Value*, T_Value*>::type;
        using reference = typename std::conditional<N_Const, const T_Value&, T_Value&>::type;
        Iterator() = default;
        template <bool M_Const, typename std::enable_if<N_Const && !M_Const, int>::type = 0>
        Iterator(const Iterator<M_Const>& rhs)
            : m_iterator{rhs.m_iterator} {}
        reference operator*() const VL_PURE { return *static_cast<pointer>(m_iterator.datap()); }
        pointer operator->() const { return static_cast<pointer>(m_iterator.datap()); }
        reference operator[](difference_type offset) const { return *(*this + offset); }
        Iterator& operator++() {
            ++m_iterator;
            return *this;
        }
        Iterator& operator--() {
            --m_iterator;
            return *this;
        }
        Iterator operator++(int) {
            Iterator old = *this;
            ++*this;
            return old;
        }
        Iterator operator--(int) {
            Iterator old = *this;
            --*this;
            return old;
        }
        Iterator& operator+=(difference_type offset) {
            m_iterator += offset;
            return *this;
        }
        Iterator& operator-=(difference_type offset) { return *this += -offset; }
        Iterator operator+(difference_type offset) const {
            Iterator out = *this;
            return out += offset;
        }
        Iterator operator-(difference_type offset) const {
            Iterator out = *this;
            return out -= offset;
        }
        friend Iterator operator+(difference_type offset, Iterator rhs) { return rhs += offset; }
        template <bool M_Const>
        difference_type operator-(const Iterator<M_Const>& rhs) const {
            return m_iterator - rhs.m_iterator;
        }
        template <bool M_Const>
        bool operator==(const Iterator<M_Const>& rhs) const {
            return m_iterator == rhs.m_iterator;
        }
        template <bool M_Const>
        bool operator!=(const Iterator<M_Const>& rhs) const {
            return !(*this == rhs);
        }
        template <bool M_Const>
        bool operator<(const Iterator<M_Const>& rhs) const {
            return (*this - rhs) < 0;
        }
        template <bool M_Const>
        bool operator<=(const Iterator<M_Const>& rhs) const {
            return (*this - rhs) <= 0;
        }
        template <bool M_Const>
        bool operator>(const Iterator<M_Const>& rhs) const {
            return (*this - rhs) > 0;
        }
        template <bool M_Const>
        bool operator>=(const Iterator<M_Const>& rhs) const {
            return (*this - rhs) >= 0;
        }
    };
    using iterator = Iterator<false>;
    using const_iterator = Iterator<true>;

    VlDeque()
        : m_deque{sizeof(T_Value), alignof(T_Value), ops()} {}
    template <typename T_Iterator>
    VlDeque(T_Iterator begin_it, T_Iterator end_it)
        : VlDeque{} {
        assign(begin_it, end_it);
    }
    template <typename T_Iterator>
    void assign(T_Iterator begin_it, T_Iterator end_it) {
        m_deque.assign<T_Value>(begin_it, end_it);
    }
    size_type size() const { return m_deque.size(); }
    bool empty() const { return m_deque.empty(); }
    void clear() { m_deque.clear(); }
    T_Value& operator[](size_type index) { return *static_cast<T_Value*>(m_deque.at(index)); }
    const T_Value& operator[](size_type index) const {
        return *static_cast<const T_Value*>(m_deque.at(index));
    }
    T_Value& front() { return (*this)[0]; }
    const T_Value& front() const { return (*this)[0]; }
    T_Value& back() { return (*this)[size() - 1]; }
    const T_Value& back() const { return (*this)[size() - 1]; }
    void push_front(const T_Value& value) { m_deque.push_front(std::addressof(value)); }
    void push_front(T_Value&& value) { m_deque.push_front_move(std::addressof(value)); }
    void push_back(const T_Value& value) { m_deque.push_back(std::addressof(value)); }
    void push_back(T_Value&& value) { m_deque.push_back_move(std::addressof(value)); }
    void pop_front() { m_deque.pop_front(); }
    void pop_back() { m_deque.pop_back(); }
    void resize(size_type size) { m_deque.resize(size); }
    void resize(size_type size, const T_Value& value) {
        m_deque.resize(size, std::addressof(value));
    }
    iterator insert(iterator position, const T_Value& value) {
        if (position != begin() && position != end()) {
            const T_Value copy{value};
            return iterator{m_deque.insert(position.m_iterator, std::addressof(copy))};
        }
        return iterator{m_deque.insert(position.m_iterator, std::addressof(value))};
    }
    iterator erase(iterator position) { return iterator{m_deque.erase(position.m_iterator)}; }
    iterator begin() { return iterator{m_deque.begin()}; }
    iterator end() { return iterator{m_deque.end()}; }
    const_iterator begin() const { return const_iterator{m_deque.begin()}; }
    const_iterator end() const { return const_iterator{m_deque.end()}; }
    const_iterator cbegin() const { return begin(); }
    const_iterator cend() const { return end(); }
    bool operator==(const VlDeque& rhs) const {
        return size() == rhs.size() && std::equal(begin(), end(), rhs.begin());
    }
    bool operator!=(const VlDeque& rhs) const { return !(*this == rhs); }
};

// Return index of the first element with the smallest (or largest) 'with' value
template <typename T_Array, typename T_Func>
IData vl_with_extreme_index(const T_Array& array, IData size, T_Func with_func, bool largest) {
    // 'array' is not empty; 'with_func' gets each element's index and value
    IData bestIndex = 0;
    auto bestValue = with_func(0, array[0]);
    for (IData i = 1; i < size; ++i) {
        const auto value = with_func(i, array[i]);
        if (largest ? bestValue < value : value < bestValue) {
            bestIndex = i;
            bestValue = value;
        }
    }
    return bestIndex;
}

//===================================================================
// Elements of dynamically sized containers passed to ref arguments
//
// IEEE 1800-2023 13.5.2 requires such a reference to stay bound to its element: the element
// continues to exist until the call completes, also when it is removed from the container,
// as an outdated reference whose changes are not seen in the container. The call passes a
// VlRefPin, a temporary of the call's full-expression, so it lives until the call completes,
// across any suspension, and it links the element to its container's VlRefList. Before an
// operation destroys or moves a pinned element, the container gives what holds the element
// to a VlRefKept shared by the element's pins:
// - VlRefSlot: an element removed from an end of a queue, constructed again in its slot, and
//   the deque node holding the slot, which VlRefAlloc keeps when the deque deallocates it;
// - VlRefStorage: the whole storage, for an operation that replaces or shifts all of it.
// Slots rely on libstdc++'s std::deque, which deallocates a node when its last element is
// removed and otherwise constructs only next to an end; other libraries keep and reuse nodes
// themselves, so there removing a pinned element from an end gives the pins the whole storage.
// The work for elements passed by reference is in functions of the container that the pins
// refer to; only pins create references to them, so they are compiled only for the types of
// the containers whose elements a model passes by reference. Work that does not depend on the
// type is in verilated.cpp.

#ifdef __GLIBCXX__
#define VL_REF_SLOTS 1
#else
#define VL_REF_SLOTS 0
#endif

class VlRefIndex;
class VlRefList;

// What keeps outdated elements alive; deleted with the last pin referring to it
class VlRefKept VL_NOT_FINAL {
public:
    size_t m_pins = 0;  // Pins referring to it
    virtual ~VlRefKept() = default;
};

// Element passed to a ref argument, see VlRefPin
class VlRefPinBase VL_NOT_FINAL {
    friend class VlRefList;
    void* const m_elemp;  // Element passed by reference
    const void* const m_opsp;  // Functions of the container for elements passed by reference
    VlRefList* m_listp;  // Container's list, nullptr once outdated
    VlRefPinBase* m_prevp = nullptr;  // Previous pin of the list, nullptr if the first
    VlRefPinBase* m_nextp = nullptr;  // Next pin of the list
    VlRefPinBase* m_prevSamep = nullptr;  // Previous pin of the same element, while indexed
    VlRefPinBase* m_nextSamep = nullptr;  // Next pin of the same element, while indexed
    VlRefKept* m_keptp = nullptr;  // What keeps the element alive, once outdated
    void release() VL_MT_UNSAFE;

protected:
    VL_ATTR_ALWINLINE VlRefPinBase(VlRefList& list, void* elemp, const void* opsp);
    // Not of a container's element, but of a value the pin holds
    explicit VlRefPinBase(void* elemp)
        : m_elemp{elemp}
        , m_opsp{nullptr}
        , m_listp{nullptr} {}
    VL_ATTR_ALWINLINE ~VlRefPinBase();
    void* elemp() const { return m_elemp; }

public:
    VlRefPinBase(const VlRefPinBase&) = delete;
    VlRefPinBase& operator=(const VlRefPinBase&) = delete;
};

// Element passed to a ref argument
template <typename T_Value>
class VlRefPin final : public VlRefPinBase {
public:
    VL_ATTR_ALWINLINE VlRefPin(VlRefList& list, T_Value& elem, const void* opsp)
        : VlRefPinBase{list, &elem, opsp} {}
    VL_ATTR_ALWINLINE ~VlRefPin() {}
    operator T_Value&() const { return *static_cast<T_Value*>(elemp()); }
    // The element, for a select within it, e.g. of a member of a struct element
    T_Value& elem() const { return *static_cast<T_Value*>(elemp()); }
};

// Element only read, passed to a const ref argument; or a copy of a value passed instead, as
// the default value for a missing associative array element or an index out of range, which
// the pin holds itself if small, so a pin takes little stack, else allocates
template <typename T_Value>
class VlRefReadPin final : public VlRefPinBase {
    static constexpr size_t MAX_HELD_SIZE = 64;  // Size of the largest copy held by the pin
    static constexpr bool HELD = sizeof(T_Value) <= MAX_HELD_SIZE;  // A copy is held
    static_assert(alignof(T_Value) <= alignof(std::max_align_t), "Copies are from operator new");
    alignas(T_Value) unsigned char m_copy[HELD ? sizeof(T_Value) : 1];  // Storage of a copy held
    const bool m_isCopy;  // Whether the copy is passed
    // Storage of the copy
    static void* copyStoragep(unsigned char* heldp) {
        return HELD ? heldp : ::operator new(sizeof(T_Value));
    }

public:
    // The storage of a copy is constructed only when a copy is passed
    // cppcheck-suppress uninitMemberVar
    VL_ATTR_ALWINLINE VlRefReadPin(VlRefList& list, T_Value& elem, const void* opsp)
        : VlRefPinBase{list, &elem, opsp}
        , m_isCopy{false} {}
    // cppcheck-suppress noExplicitConstructor
    // cppcheck-suppress uninitMemberVar
    VlRefReadPin(const T_Value& value)
        : VlRefPinBase{copyStoragep(m_copy)}
        , m_isCopy{true} {
        new (elemp()) T_Value(value);
    }
    VL_ATTR_ALWINLINE ~VlRefReadPin() {
        if (VL_UNLIKELY(m_isCopy)) {
            elem().~T_Value();
            if (!HELD) ::operator delete(elemp());
        }
    }
    operator T_Value&() const { return elem(); }
    // The element, for a select within it, e.g. of a member of a struct element
    T_Value& elem() const { return *static_cast<T_Value*>(elemp()); }
};

// Node of a storage given to the slots in it when the storage deallocated it
class VlRefNode final {
public:
    void* const m_p;  // The node, from ::operator new
    size_t m_slots;  // Slots in it
    VlRefNode(void* p, size_t slots)
        : m_p{p}
        , m_slots{slots} {}
};

// Slot of an element removed from an end of a queue while pinned
class VlRefSlot VL_NOT_FINAL : public VlRefKept {
    friend class VlRefList;
    VlRefList* m_listp = nullptr;  // List of the storage holding the node, while it does
    VlRefNode* m_nodep = nullptr;  // Node holding the slot, once the storage deallocated it
    bool m_atEnd = false;  // First in a node that the storage keeps beyond its last element

protected:
    const char* const m_slotp;  // Address of the element
    const void* const m_opsp;  // As VlRefPinBase::m_opsp
    VlRefSlot(const void* slotp, const void* opsp)
        : m_slotp{static_cast<const char*>(slotp)}
        , m_opsp{opsp} {}

public:
    ~VlRefSlot() override;
};

// The element of a VlRefSlot
template <typename T_Value>
class VlRefSlotOf final : public VlRefSlot {
    T_Value m_value;  // Value of the element while it is removed

public:
    VlRefSlotOf(T_Value& elem, const void* opsp)
        : VlRefSlot{&elem, opsp}
        , m_value{std::move(elem)} {}
    T_Value* elemp() const { return reinterpret_cast<T_Value*>(const_cast<char*>(m_slotp)); }
    // Construct the element again in its slot, once removed from the storage
    void restore() { new (elemp()) T_Value{std::move(m_value)}; }
    ~VlRefSlotOf() override { elemp()->~T_Value(); }
};

// Pins and slots of a container; a copied or moved-to container starts with none
class VlRefList final {
    friend class VlRefPinBase;
    friend class VlRefSlot;
    // Pins found by walking the list; with more, the pins of each element are indexed
    static constexpr uint32_t MAX_WALKED_PINS = 8;
    VlRefPinBase* m_pinsp = nullptr;  // Most recent pin
    VlRefIndex* m_indexp = nullptr;  // Pins of each element, while indexed, and slots by address
    uint32_t m_pins = 0;  // Number of pins
    uint32_t m_slots = 0;  // Number of slots in nodes of the container's storage

    void link(VlRefPinBase* pinp) VL_MT_UNSAFE {
        pinp->m_nextp = m_pinsp;
        if (m_pinsp) m_pinsp->m_prevp = pinp;
        m_pinsp = pinp;
        if (VL_UNLIKELY(++m_pins > MAX_WALKED_PINS)) indexPin(pinp);
    }
    void unlink(VlRefPinBase* pinp) VL_MT_UNSAFE {
        if (VL_UNLIKELY(m_pins > MAX_WALKED_PINS)) unindexPin(pinp);
        detach(pinp);
    }
    // Remove a pin from the list, leaving the index
    void detach(VlRefPinBase* pinp) VL_MT_UNSAFE {
        if (pinp->m_prevp) {
            pinp->m_prevp->m_nextp = pinp->m_nextp;
        } else {
            m_pinsp = pinp->m_nextp;
        }
        if (pinp->m_nextp) pinp->m_nextp->m_prevp = pinp->m_prevp;
        --m_pins;
    }
    void indexPin(VlRefPinBase* pinp) VL_MT_UNSAFE;
    void unindexPin(VlRefPinBase* pinp) VL_MT_UNSAFE;
    bool indexed(const void* elemp) const VL_MT_UNSAFE;
    VlRefIndex& index() VL_MT_UNSAFE;
    void removeSlot(VlRefSlot* slotp) VL_MT_UNSAFE;
    const void* slotsOpsp() const VL_MT_UNSAFE;

public:
    VlRefList() = default;
    VlRefList(const VlRefList&) {}
    // Pins and slots belong to the storage they are in, so they are not copied
    // cppcheck-suppress operatorEqVarError
    VlRefList& operator=(const VlRefList&) { return *this; }
    ~VlRefList();
    bool any() const { return hasPins() | hasSlots(); }
    bool hasPins() const { return m_pinsp; }
    bool hasSlots() const { return m_slots; }
    // The container functions of the pins or slots, if any()
    const void* opsp() const { return m_pinsp ? m_pinsp->m_opsp : slotsOpsp(); }
    bool has(const void* elemp) const {
        if (VL_UNLIKELY(m_pins > MAX_WALKED_PINS)) return indexed(elemp);
        for (const VlRefPinBase* pinp = m_pinsp; pinp; pinp = pinp->m_nextp) {
            if (pinp->m_elemp == elemp) return true;
        }
        return false;
    }
    // Outdate the pins of an element, or with elemp nullptr all pins, giving them keptp
    void outdate(const void* elemp, VlRefKept* keptp);
    void addSlot(VlRefSlot* slotp, bool atEnd);
    // Whether a slot is in a node beyond the last element, where push_back may construct
    bool slotAtEnd() const;
    // Whether a slot is in [p, p + bytes)
    bool slotIn(const void* p, size_t bytes) const;
    // Give a node being deallocated to the slots in it; false if there are none
    bool keepNode(void* p, size_t bytes);
    void takeSlots(VlRefList& from);
};

VL_ATTR_ALWINLINE VlRefPinBase::VlRefPinBase(VlRefList& list, void* elemp, const void* opsp)
    : m_elemp{elemp}
    , m_opsp{opsp}
    , m_listp{&list} {
    list.link(this);
}

VL_ATTR_ALWINLINE VlRefPinBase::~VlRefPinBase() {
    if (VL_LIKELY(m_listp)) {
        m_listp->unlink(this);
    } else {
        release();
    }
}

// Allocator of queue storage, keeping deallocated nodes that hold slots
template <typename T>
class VlRefAlloc VL_NOT_FINAL {  // Not final, as std::deque derives from it
    static_assert(alignof(T) <= alignof(std::max_align_t), "Nodes are from ::operator new");

public:
    using value_type = T;
    using propagate_on_container_copy_assignment = std::false_type;
    using propagate_on_container_move_assignment = std::false_type;
    using propagate_on_container_swap = std::false_type;
    using is_always_equal = std::true_type;
    VlRefList* m_listp;  // Pins and slots of the storage, nullptr if it can hold none
    explicit VlRefAlloc(VlRefList* listp = nullptr)
        : m_listp{listp} {}
    // Implicit, as containers convert the allocator to that of their nodes
    template <typename U>
    // cppcheck-suppress noExplicitConstructor
    VlRefAlloc(const VlRefAlloc<U>& that)
        : m_listp{that.m_listp} {}
    VlRefAlloc select_on_container_copy_construction() const { return VlRefAlloc{}; }
    T* allocate(size_t n) { return static_cast<T*>(::operator new(n * sizeof(T))); }
    void deallocate(T* p, size_t n) {
        if (VL_UNLIKELY(m_listp && m_listp->hasSlots()) && m_listp->keepNode(p, n * sizeof(T))) {
            return;
        }
        ::operator delete(p);
    }
    template <typename U>
    bool operator==(const VlRefAlloc<U>&) const {
        return true;
    }
    template <typename U>
    bool operator!=(const VlRefAlloc<U>&) const {
        return false;
    }
};

// Storage of outdated elements
template <typename T_Storage>
class VlRefStorage final : public VlRefKept {
public:
    VlRefList m_list;  // Slots in nodes of m_storage
    T_Storage m_storage;  // The storage
    VlRefStorage(T_Storage& from, VlRefList& fromList)
        : m_storage{std::move(from), typename T_Storage::allocator_type{&m_list}} {
        m_list.takeSlots(fromList);
    }
};

// Map of outdated associative array elements
template <typename T_Map>
class VlRefMap final : public VlRefKept {
public:
    T_Map m_map;  // The map, moved, so its elements stay in place
    explicit VlRefMap(T_Map& from)
        : m_map{std::move(from)} {
        from.clear();
    }
};

#if __cplusplus >= 201703L
// Node of a removed associative array element
template <typename T_Map>
class VlRefMapNode final : public VlRefKept {
public:
    typename T_Map::node_type m_node;  // The node, extracted, so its element stays in place
    explicit VlRefMapNode(typename T_Map::node_type&& node)
        : m_node{std::move(node)} {}
};
#endif

//===================================================================
// Default values of containers of containers: an element without a variable's default, as of
// a literal, takes that of the element type of the container holding it (IEEE 1800-2023 7.4.6)

// Whether T_Value is a container with a default, VlQueue or VlAssocArray, or a VlUnpacked of one
template <typename T_Value>
struct VlHasDefault : std::false_type {};
template <typename T_Value>
inline void vlAdoptDefault(T_Value&, const T_Value&) {}

// The value an element of the type reads at an invalid index (IEEE 1800-2023 7.4.6): its
// default, but null for an assignable event, also in an unpacked array (see the specializations)
template <typename T_Value>
struct VlInvalidRead final {
    static T_Value value() { return T_Value{}; }
};

//===================================================================
// Array method helpers

// Multiply out by a value, as the product() array method does. A 16-bit value is promoted to
// a signed int, whose product can overflow, so multiply these as unsigned
template <typename T>
inline void vl_array_mul(T& out, const T& value) {
    out *= value;
}
inline void vl_array_mul(SData& out, SData value) {
    out = static_cast<SData>(static_cast<IData>(out) * value);
}

//===================================================================
// Verilog queue and dynamic array container
// There are no multithreaded locks on this; the base variable must
// be protected by other means
//
// Bound here is the maximum size() allowed, e.g. 1 + SystemVerilog bound
// For dynamic arrays it is always zero
template <typename T_Value, size_t N_MaxSize = 0>
class VlQueue;

template <typename T_Value>
class VlQueue<T_Value, 0> VL_NOT_FINAL {
public:
    using Deque = std::deque<T_Value, VlRefAlloc<T_Value>>;
    using const_iterator = typename Deque::const_iterator;
    template <typename T_Func>
    using WithFuncReturnType = decltype(std::declval<T_Func>()(0, std::declval<T_Value>()));
    // Enables an overload for an element that converts to T_Value only explicitly
    template <typename T_Arg>
    using ConvertedElem =
        typename std::enable_if<!std::is_convertible<const T_Arg&, T_Value>::value
                                && std::is_constructible<T_Value, const T_Arg&>::value>::type;

protected:
    // MEMBERS
    // Elements passed by reference; before m_deque, whose nodes may hold slots. Mutable as a
    // const ref pins an element of a const queue; like the queue, not thread safe.
    mutable VlRefList m_refs;
    Deque m_deque{VlRefAlloc<T_Value>{&m_refs}};  // State of the assoc array
    T_Value m_defaultValue = VlInvalidRead<T_Value>::value();  // Default value
    bool m_defaultSet = false;  // Whether m_defaultValue is a variable's, see atDefaultInit

    // METHODS
    // Functions for elements passed by reference, called through the pins instead of directly
    // so that only the queue types whose elements are passed by reference compile them
    struct RefOps final {
        void (*outdate)(VlQueue& q, bool keepContents);  // Before storage is freed or moved
        void (*push)(VlQueue& q, const T_Value& value, bool front);
        T_Value (*pop)(VlQueue& q, bool front);
        void (*erase)(VlQueue& q, int32_t index);
        void (*insert)(VlQueue& q, int32_t index, const T_Value& value);
        void (*resize)(VlQueue& q, size_t size);
    };
    static const RefOps s_refOps;
    const RefOps& refOps() const { return *static_cast<const RefOps*>(m_refs.opsp()); }
    void outdateRefs(bool keepContents) {
        if (VL_UNLIKELY(m_refs.any())) refOutdating(keepContents);
    }
    // Calls of the functions for elements passed by reference, not inlined into the operations
    VL_ATTR_NOINLINE void refOutdating(bool keepContents) {
        refOps().outdate(*this, keepContents);
    }
    VL_ATTR_NOINLINE void refPushing(const T_Value& value, bool front) {
        refOps().push(*this, value, front);
    }
    VL_ATTR_NOINLINE T_Value refPopping(bool front) { return refOps().pop(*this, front); }
    VL_ATTR_NOINLINE void refErasing(int32_t index) { refOps().erase(*this, index); }
    VL_ATTR_NOINLINE void refInserting(int32_t index, const T_Value& value) {
        refOps().insert(*this, index, value);
    }
    VL_ATTR_NOINLINE void refResizing(size_t size) { refOps().resize(*this, size); }
    // Keep the storage for the pins, outdating them, and leave a copy of it, or nothing
    static void refOutdate(VlQueue& q, bool keepContents) {
        if (!q.m_refs.hasPins()) {
            const Deque old{std::move(q.m_deque), VlRefAlloc<T_Value>{&q.m_refs}};
            if (keepContents) q.m_deque = old;  // The slots keep the nodes of old
            return;
        }
        VlRefStorage<Deque>* const keptp = new VlRefStorage<Deque>{q.m_deque, q.m_refs};
        if (keepContents) q.m_deque = keptp->m_storage;
        q.m_refs.outdate(nullptr, keptp);
    }
    // The functions for elements passed by reference walk the storage with const_iterator, so
    // that they share no iterator functions with the operations, which -Os then still inlines
    const_iterator constAt(size_t index) const {
        const_iterator it = m_deque.cbegin();
        it += index;
        return it;
    }
    static T_Value& elemAt(const_iterator it) { return const_cast<T_Value&>(*it); }
    size_t constSize() const { return m_deque.cend() - m_deque.cbegin(); }
    // Before constructing 'count' elements beyond the front or the back, release slots that the
    // construction would reuse: std::deque constructs next to that end, or in a new node. An
    // empty deque holds no pinned element, so its storage is given to the slots. Beyond the
    // back, the construction may start in a node kept beyond the last element, which only a
    // single element can be checked for (see refPop), so constructing more releases any slot.
    void guardEnd(bool front, size_t count = 1) {
        if (!m_refs.hasSlots()) return;
        if (m_deque.empty()) return refOutdate(*this, true);
        const size_t bytes = count * sizeof(T_Value);
        const char* const endp
            = front ? reinterpret_cast<const char*>(&*m_deque.cbegin()) - bytes
                    : reinterpret_cast<const char*>(&*(m_deque.cend() - 1)) + sizeof(T_Value);
        if (m_refs.slotIn(endp, bytes) || (!front && (count > 1 || m_refs.slotAtEnd()))) {
            refOutdate(*this, true);
        }
    }
    static void refPush(VlQueue& q, const T_Value& value, bool front) {
        q.guardEnd(front);
        if (front) {
            q.m_deque.push_front(value);
        } else {
            q.m_deque.push_back(value);
        }
    }
    // Remove an end element; if pinned, keep it in its slot
    static T_Value refPop(VlQueue& q, bool front) {
        T_Value& elem = elemAt(q.constAt(front ? 0 : q.constSize() - 1));
        T_Value value = elem;
        if (!VL_REF_SLOTS && q.m_refs.has(&elem)) refOutdate(q, true);
        VlRefSlotOf<T_Value>* const slotp
            = q.m_refs.has(&elem) ? new VlRefSlotOf<T_Value>{elem, &s_refOps} : nullptr;
        // libstdc++ keeps a node emptied by pop_back as the one beyond the last element
        if (slotp) {
            q.m_refs.addSlot(slotp, !front && q.constSize() > 1
                                        && &*q.constAt(q.constSize() - 2) + 1 != &elem);
        }
        if (front) {
            q.m_deque.pop_front();
        } else {
            q.m_deque.pop_back();
        }
        if (slotp) {
            slotp->restore();
            q.m_refs.outdate(&elem, slotp);
        }
        return value;
    }
    // Whether an element passed by reference is at an index in [first, last); linear in the
    // range times the pins, which are few, as is erase() or insert() shifting the range
    bool refPinnedIn(size_t first, size_t last) const {
        const_iterator it = constAt(first);
        for (size_t i = first; i < last; ++i, ++it) {
            if (m_refs.has(&*it)) return true;
        }
        return false;
    }
    // Move the element at index 'from' to index 'to', shifting the elements between
    void refMove(size_t from, size_t to) {
        const_iterator it = constAt(from);
        T_Value value{std::move(elemAt(it))};
        for (; from > to; --from, --it) elemAt(it) = std::move(elemAt(it - 1));
        for (; from < to; ++from, ++it) elemAt(it) = std::move(elemAt(it + 1));
        elemAt(it) = std::move(value);
    }
    // Erase or insert, shifting the side holding no element passed by reference, so references
    // stay bound
    static void refErase(VlQueue& q, int32_t index) {
        const size_t size = q.constSize();
        const bool pinned = q.m_refs.has(&*q.constAt(index));
        if (pinned ? index == 0 : !q.refPinnedIn(0, index)) {
            q.refMove(index, 0);
            refPop(q, true);
        } else if (pinned ? index == size - 1 : !q.refPinnedIn(index + 1, size)) {
            q.refMove(index, size - 1);
            refPop(q, false);
        } else {
            refOutdate(q, true);
            q.m_deque.erase(q.m_deque.begin() + index);
        }
    }
    static void refInsert(VlQueue& q, int32_t index, const T_Value& value) {
        const size_t size = q.constSize();
        if (!q.m_refs.hasPins()) {
            // As libstdc++'s insert(), which constructs at the end nearer the index
            q.guardEnd(index != size && (index == 0 || index < size / 2));
            q.m_deque.insert(q.m_deque.begin() + index, value);
        } else if (!q.refPinnedIn(0, index)) {
            q.guardEnd(true);
            q.m_deque.push_front(value);
            q.refMove(0, index);
        } else if (!q.refPinnedIn(index, size)) {
            q.guardEnd(false);
            q.m_deque.push_back(value);
            q.refMove(size, index);
        } else {
            refOutdate(q, true);
            q.m_deque.insert(q.m_deque.begin() + index, value);
        }
    }
    // Resize the storage. A new element holding an event has its own, not a copy of the
    // default's, which would share its state.
    void resizeStorage(size_t size) {
        if (VlIsEvent<T_Value>::value) {
            m_deque.resize(size);
        } else {
            m_deque.resize(size, atDefault());
        }
    }
    // Resize, removing elements from the back as pop_back does
    static void refResize(VlQueue& q, size_t size) {
        while (q.m_refs.hasPins() && size < q.constSize()) refPop(q, false);
        if (size > q.constSize()) q.guardEnd(false, size - q.constSize());
        q.resizeStorage(size);
    }
    // An element without a variable's default takes this queue's element default
    void adoptElemDefault(T_Value& elem) { adoptElemDefault(elem, VlHasDefault<T_Value>{}); }
    void adoptElemDefault(T_Value&, std::false_type) {}
    void adoptElemDefault(T_Value& elem, std::true_type) {
        if (m_defaultSet) vlAdoptDefault(elem, m_defaultValue);
    }
    void adoptElemDefaults() { adoptElemDefaults(VlHasDefault<T_Value>{}); }
    void adoptElemDefaults(std::false_type) {}
    void adoptElemDefaults(std::true_type) {
        if (!m_defaultSet) return;
        for (T_Value& elem : m_deque) vlAdoptDefault(elem, m_defaultValue);
    }
    // Push or insert while elements are passed by reference, of an element that takes this
    // queue's element default first
    void refPushingAdopted(const T_Value& value, bool front) {
        refPushingAdopted(value, front, VlHasDefault<T_Value>{});
    }
    void refPushingAdopted(const T_Value& value, bool front, std::false_type) {
        refPushing(value, front);
    }
    void refPushingAdopted(const T_Value& value, bool front, std::true_type) {
        T_Value elem{value};
        adoptElemDefault(elem);
        refPushing(elem, front);
    }
    void refInsertingAdopted(int32_t index, const T_Value& value) {
        refInsertingAdopted(index, value, VlHasDefault<T_Value>{});
    }
    void refInsertingAdopted(int32_t index, const T_Value& value, std::false_type) {
        refInserting(index, value);
    }
    void refInsertingAdopted(int32_t index, const T_Value& value, std::true_type) {
        T_Value elem{value};
        adoptElemDefault(elem);
        refInserting(index, elem);
    }
    // Discard elements beyond the bound, with the warning IEEE 1800-2023 7.10.5 requires
    void applyBound(size_t maxSize = 0) {
        if (VL_UNLIKELY(maxSize && maxSize < m_deque.size())) {
            Verilated::queueBoundError(maxSize, m_deque.size());
            while (m_refs.hasPins() && maxSize < m_deque.size()) refPop(*this, false);
            m_deque.resize(maxSize);
        }
    }
    VL_ATTR_NOINLINE void sliceInto(VlQueue& out, int32_t lsb, int32_t msb, size_t maxSize) const {
        if (VL_UNLIKELY(lsb < 0)) lsb = 0;
        if (VL_UNLIKELY(msb >= static_cast<int32_t>(m_deque.size()))) msb = m_deque.size() - 1;
        for (int32_t i = lsb; i <= msb; ++i) out.push_back(m_deque[i], maxSize);
    }
    // Helpers for the variadic constructor, which applies the bound once all are appended
    void append(const T_Value& value) { m_deque.push_back(value); }
    template <size_t N_RhsMaxSize>
    void append(const VlQueue<T_Value, N_RhsMaxSize>& rhs) {
        for (const T_Value& value : rhs.privateDeque()) m_deque.push_back(value);
    }
    template <std::size_t N_Depth>
    void append(const VlUnpacked<T_Value, N_Depth>& rhs) {
        for (std::size_t i = 0; i < N_Depth; ++i) m_deque.push_back(rhs[i]);
    }
    // An associative array gives its values in foreach order (IEEE 1800-2023 10.10, 7.8)
    template <typename T_Key, typename T_KeyLess>
    void append(const VlAssocArray<T_Key, T_Value, T_KeyLess>& rhs) {
        for (const auto& item : rhs) m_deque.push_back(item.second);
    }
    template <typename T_Subclass, size_t N_RhsMaxSize,
              typename = typename std::enable_if<
                  std::is_convertible<VlClassRef<T_Subclass>, T_Value>::value>::type>
    void append(const VlQueue<VlClassRef<T_Subclass>, N_RhsMaxSize>& rhs) {
        for (const VlClassRef<T_Subclass>& value : rhs.privateDeque()) m_deque.push_back(value);
    }
    template <typename T_Subclass, std::size_t N_Depth,
              typename = typename std::enable_if<
                  std::is_convertible<VlClassRef<T_Subclass>, T_Value>::value>::type>
    void append(const VlUnpacked<VlClassRef<T_Subclass>, N_Depth>& rhs) {
        for (std::size_t i = 0; i < N_Depth; ++i) m_deque.push_back(rhs[i]);
    }
    template <typename T_Key, typename T_Subclass, typename T_KeyLess,
              typename = typename std::enable_if<
                  std::is_convertible<VlClassRef<T_Subclass>, T_Value>::value>::type>
    void append(const VlAssocArray<T_Key, VlClassRef<T_Subclass>, T_KeyLess>& rhs) {
        for (const auto& item : rhs) m_deque.push_back(item.second);
    }
    // An element given as another kind of array, e.g. a fixed-size array in a queue of queues
    template <typename T_Arg,
              typename
              = typename std::enable_if<!std::is_convertible<T_Arg, T_Value>::value>::type>
    void append(const T_Arg& value) {
        m_deque.push_back(T_Value{value});
    }
    // Append the values or arrays of values in order
    template <typename... T_Args>
    void appendAll(const T_Args&... args) {
        // Not recursively, which exceeds the template depth limit on long lists
        (void)std::initializer_list<int>{(append(args), 0)...};
    }

public:
    // CONSTRUCTORS
    // cppcheck-suppress uninitMemberVar // m_defaultValue isn't defaulted, caller must
    VlQueue() = default;
    ~VlQueue() {
        if (VL_UNLIKELY(m_refs.hasPins())) refOutdating(false);
    }
    VlQueue(const VlQueue& rhs)
        : m_deque{rhs.m_deque, VlRefAlloc<T_Value>{&m_refs}}
        , m_defaultValue{rhs.m_defaultValue}
        , m_defaultSet{rhs.m_defaultSet} {}
    // Elements passed by reference stay in the outdated storage of the source
    VlQueue(VlQueue&& rhs) noexcept
        : m_defaultValue{std::move(rhs.m_defaultValue)}
        , m_defaultSet{rhs.m_defaultSet} {
        rhs.outdateRefs(true);
        m_deque = std::move(rhs.m_deque);
    }
    // A value without a variable's default, such as a literal, leaves this one's
    VlQueue& operator=(const VlQueue& rhs) {
        if (this != &rhs) {
            outdateRefs(false);
            m_deque = rhs.m_deque;
            if (rhs.m_defaultSet) {
                m_defaultValue = rhs.m_defaultValue;
                m_defaultSet = true;
            }
        }
        // The elements of a value with a variable's default took it as they entered it
        if (!rhs.m_defaultSet) adoptElemDefaults();
        return *this;
    }
    VlQueue& operator=(VlQueue&& rhs) noexcept {
        if (this != &rhs) {
            outdateRefs(false);
            rhs.outdateRefs(true);
            m_deque = std::move(rhs.m_deque);
            if (rhs.m_defaultSet) {
                m_defaultValue = std::move(rhs.m_defaultValue);
                m_defaultSet = true;
            }
        }
        if (!rhs.m_defaultSet) adoptElemDefaults();
        return *this;
    }

    // Template constructors that construct from containers holding sub-classes, if their handles
    // convert to the elements; a queue of such queues takes such a container as one element
    template <typename T_Subclass, typename = typename std::enable_if<std::is_convertible<
                                       VlClassRef<T_Subclass>, T_Value>::value>::type>
    VL_ATTR_NOINLINE VlQueue(const VlQueue<VlClassRef<T_Subclass>, 0>&);
    template <typename T_Subclass, typename = typename std::enable_if<std::is_convertible<
                                       VlClassRef<T_Subclass>, T_Value>::value>::type>
    VL_ATTR_NOINLINE VlQueue(VlQueue<VlClassRef<T_Subclass>, 0>&&);

    // Conversion from a queue of another bound, e.g. a bounded queue pushed into a queue of
    // queues; explicit, so that operators taking a queue do not convert and truncate operands
    template <size_t N_RhsMaxSize>
    explicit VlQueue(const VlQueue<T_Value, N_RhsMaxSize>& rhs)
        : m_deque{rhs.privateDeque(), VlRefAlloc<T_Value>{&m_refs}}
        , m_defaultValue{rhs.atDefault()} {
        applyBound();
    }

    // Verilog: '{a, b} or {a, q}
    template <typename... T_Args>
    explicit VlQueue(const T_Args&... args) {
        appendItems(args...);
    }
    // Verilog: '{index: value, default: value}, sized by new[size], else by the largest index
    explicit VlQueue(size_t size, const T_Value& defaultValue,
                     std::initializer_list<std::pair<QData, T_Value>> items) {
        m_deque.resize(size, defaultValue);
        addItems(items);
        applyBound();
    }
    // Verilog: '{index: value}, sized by new[size], else by the largest index
    explicit VlQueue(size_t size, std::initializer_list<std::pair<QData, T_Value>> items) {
        resize(size);
        for (const auto& item : items) {
            if (item.first < size) m_deque[item.first] = item.second;
        }
    }

    // Append items as the '{a, b} constructor does, e.g. for a long constant in parts
    template <typename... T_Args>
    void appendItems(const T_Args&... args) {
        appendAll(args...);
        applyBound();
    }
    // Set '{index: value} items within the size, e.g. for a long constant in parts
    void addItems(std::initializer_list<std::pair<QData, T_Value>> items) {
        for (const auto& item : items) {
            if (item.first < m_deque.size()) m_deque[item.first] = item.second;
        }
    }

    template <typename T_Rhs, size_t N_RhsMaxSize>
    bool operator==(const VlQueue<T_Rhs, N_RhsMaxSize>& rhs) const {
        return std::equal(m_deque.begin(), m_deque.end(),
                          rhs.privateDeque().begin(),  // lintok-begin-on-ref
                          rhs.privateDeque().end());  // lintok-begin-on-ref
    }
    template <typename T_Rhs, size_t N_RhsMaxSize>
    bool operator!=(const VlQueue<T_Rhs, N_RhsMaxSize>& rhs) const {
        return !(*this == rhs);
    }
    // Lexicographic, a strict weak ordering consistent with operator==
    bool operator<(const VlQueue& rhs) const { return m_deque < rhs.m_deque; }

    // Comparison with a queue of another bound (IEEE 1800-2023 6.22.2)
    template <size_t N_RhsMaxSize>
    bool operator==(const VlQueue<T_Value, N_RhsMaxSize>& rhs) const {
        return m_deque == rhs.privateDeque();
    }
    template <size_t N_RhsMaxSize>
    bool operator!=(const VlQueue<T_Value, N_RhsMaxSize>& rhs) const {
        return m_deque != rhs.privateDeque();
    }

    // Standard copy constructor works. Verilog: assoca = assocb
    // Also must allow conversion from a different N_MaxSize queue
    template <size_t N_RhsMaxSize = 0>
    VlQueue operator=(const VlQueue<T_Value, N_RhsMaxSize>& rhs) {
        outdateRefs(false);
        m_deque = rhs.privateDeque();
        applyBound();
        return *this;
    }

    // METHODS
    // Save or restore the bound, default and elements, for --savable. A model with another bound
    // is another model, so its save is refused as one.
    template <typename T_Os>
    void save(T_Os& os, size_t maxSize = 0) const {
        os << static_cast<uint64_t>(maxSize) << m_defaultValue << m_defaultSet;
        const uint32_t len = m_deque.size();
        os << len;
        for (const T_Value& value : m_deque) os << value;
    }
    template <typename T_Is>
    void restore(T_Is& is, size_t maxSize = 0) {
        is.readAssert(static_cast<uint64_t>(maxSize));
        is >> m_defaultValue >> m_defaultSet;
        uint32_t len = 0;
        is >> len;
        renew(len);
        for (T_Value& value : m_deque) is >> value;
    }
    T_Value& atDefault() { return m_defaultValue; }
    const T_Value& atDefault() const { return m_defaultValue; }
    // The default of a variable, the value of its element type read past the end (IEEE
    // 1800-2023 7.4.6), which an assigned value without one keeps. Set while the variable is
    // empty, so its elements, which take it as they enter, all have it (see adoptDefault).
    T_Value& atDefaultInit() {
        m_defaultSet = true;
        return m_defaultValue;
    }
    // Take the default of rhs, an element default of a container holding this one, if this
    // has none of a variable
    void adoptDefault(const VlQueue& rhs) {
        // One of a variable, which its elements took as they entered it, is kept
        if (m_defaultSet || !rhs.m_defaultSet) return;
        m_defaultValue = rhs.m_defaultValue;
        m_defaultSet = true;
        adoptElemDefaults();
    }
    const Deque& privateDeque() const { return m_deque; }
    Deque& privateDeque() { return m_deque; }

    // Size. Verilog: function int size(), or int num()
    int size() const { return m_deque.size(); }
    bool empty() const { return m_deque.empty(); }
    // Clear array. Verilog: function void delete([input index])
    void clear() {
        // Also with only slots, as the deque may keep a node holding one for new elements
        if (VL_UNLIKELY(m_refs.any())) refOutdating(false);
        m_deque.clear();
    }
    void erase(int32_t index) {
        if (VL_UNLIKELY(index < 0 || index >= m_deque.size())) return;
        if (VL_UNLIKELY(m_refs.hasPins())) return refErasing(index);
        m_deque.erase(m_deque.begin() + index);
    }

    // Dynamic array new[] becomes a renew()
    VL_ATTR_NOINLINE void renew(size_t size) {
        clear();
        resize(size);
    }

    // Dynamic array new[]() becomes a renew_copy()
    VL_ATTR_NOINLINE void renew_copy(size_t size, const VlQueue& rhs) {
        if (size == 0) {
            clear();
        } else {
            outdateRefs(&rhs == this);
            *this = rhs;
            resize(size);
        }
    }
    // Unpacked array new[]() becomes a renew_copy()
    template <typename T_UnpackedValue, std::size_t N_UnpackedDepth>
    VL_ATTR_NOINLINE void renew_copy(size_t size,
                                     const VlUnpacked<T_UnpackedValue, N_UnpackedDepth>& rhs);

    void resize(size_t size) {
        if (VL_UNLIKELY(m_refs.any())) return refResizing(size);
        resizeStorage(size);
    }
    // Assign the elements of a range, as DPI does from a C layout copy
    template <typename T_Iterator>
    void assign(const T_Iterator& first, const T_Iterator& last) {
        outdateRefs(false);
        m_deque.assign(first, last);
    }

    // function void q.push_front(value)
    void push_front(const T_Value& value, size_t maxSize = 0) {
        if (VL_UNLIKELY(m_refs.any())) {
            refPushingAdopted(value, true);
        } else {
            m_deque.push_front(value);
            adoptElemDefault(m_deque.front());
        }
        applyBound(maxSize);
    }
    // function void q.push_back(value)
    void push_back(const T_Value& value, size_t maxSize = 0) {
        if (VL_UNLIKELY(m_refs.any())) {
            refPushingAdopted(value, false);
        } else {
            m_deque.push_back(value);
            adoptElemDefault(m_deque.back());
        }
        applyBound(maxSize);
    }
    // An element given as a queue of another bound, converted to the element type
    template <typename T_Elem, size_t N_ElemMaxSize,
              typename = ConvertedElem<VlQueue<T_Elem, N_ElemMaxSize>>>
    void push_front(const VlQueue<T_Elem, N_ElemMaxSize>& value) {
        push_front(T_Value{value});
    }
    template <typename T_Elem, size_t N_ElemMaxSize,
              typename = ConvertedElem<VlQueue<T_Elem, N_ElemMaxSize>>>
    void push_back(const VlQueue<T_Elem, N_ElemMaxSize>& value) {
        push_back(T_Value{value});
    }
    // function value_t q.pop_front();
    VL_ATTR_NOINLINE T_Value pop_front() {
        if (m_deque.empty()) return m_defaultValue;
        if (VL_UNLIKELY(m_refs.hasPins())) return refPopping(true);
        T_Value v = m_deque.front();
        m_deque.pop_front();
        return v;
    }
    // function value_t q.pop_back();
    VL_ATTR_NOINLINE T_Value pop_back() {
        if (m_deque.empty()) return m_defaultValue;
        if (VL_UNLIKELY(m_refs.hasPins())) return refPopping(false);
        T_Value v = m_deque.back();
        m_deque.pop_back();
        return v;
    }

    // Setting. Verilog: assoc[index] = v (should only be used by dynamic arrays)
    VL_ATTR_NOINLINE T_Value& atWrite(int32_t index) {
        // cppcheck-suppress variableScope
        static thread_local T_Value t_throwAway;
        // Needs to work for dynamic arrays, so does not use N_MaxSize
        if (VL_UNLIKELY(index < 0 || index >= m_deque.size())) {
            t_throwAway = atDefault();
            return t_throwAway;
        }
        return m_deque[index];
    }
    // Setting. Verilog: assoc[index] = v (should only be used by queues)
    VL_ATTR_NOINLINE T_Value& atWriteAppend(int32_t index, size_t maxSize = 0) {
        // cppcheck-suppress variableScope
        static thread_local T_Value t_throwAway;
        if (index == m_deque.size()) {
            resize(m_deque.size() + 1);
            applyBound(maxSize);
        }
        if (VL_UNLIKELY(index < 0 || index >= m_deque.size())) {
            t_throwAway = atDefault();
            return t_throwAway;
        }
        return m_deque[index];
    }
    // Accessing. Verilog: v = assoc[index]
    const T_Value& at(int32_t index) const {
        // Needs to work for dynamic arrays, so does not use N_MaxSize
        if (VL_UNLIKELY(index < 0 || index >= m_deque.size())) return atDefault();
        return m_deque[index];
    }
    // Access with an index counted from end (e.g. q[$])
    T_Value& atWriteAppendBack(int32_t index, size_t maxSize = 0) {
        return atWriteAppend(m_deque.size() - 1 - index, maxSize);
    }
    // Element passed to a ref argument
    VlRefPin<T_Value> atWriteRef(int32_t index) { return {m_refs, atWrite(index), &s_refOps}; }
    VlRefPin<T_Value> atWriteAppendRef(int32_t index, size_t maxSize = 0) {
        return {m_refs, atWriteAppend(index, maxSize), &s_refOps};
    }
    VlRefPin<T_Value> atWriteAppendBackRef(int32_t index, size_t maxSize = 0) {
        return {m_refs, atWriteAppendBack(index, maxSize), &s_refOps};
    }
    // Element only read, passed to a const ref argument; an element out of range is passed as a
    // copy of the default value
    VlRefReadPin<T_Value> atRef(int32_t index) const {
        if (VL_UNLIKELY(index < 0 || index >= m_deque.size())) return {atDefault()};
        return {m_refs, const_cast<T_Value&>(m_deque[index]), &s_refOps};
    }
    // Likewise counted from the end
    VlRefReadPin<T_Value> atBackRef(int32_t index) const {
        const int32_t fromFront = m_deque.size() - 1 - index;
        if (VL_UNLIKELY(fromFront < 0 || fromFront >= m_deque.size())) return {atDefault()};
        return {m_refs, const_cast<T_Value&>(m_deque[fromFront]), &s_refOps};
    }
    const T_Value& atBack(int32_t index) const { return at(m_deque.size() - 1 - index); }

    // function void q.insert(index, value);
    VL_ATTR_NOINLINE void insert(int32_t index, const T_Value& value, size_t maxSize = 0) {
        if (VL_UNLIKELY(index < 0 || index > m_deque.size())) return;
        if (VL_UNLIKELY(m_refs.any())) {
            refInsertingAdopted(index, value);
        } else {
            adoptElemDefault(*m_deque.insert(m_deque.begin() + index, value));
        }
        applyBound(maxSize);
    }

    template <typename T_Elem, size_t N_ElemMaxSize,
              typename = ConvertedElem<VlQueue<T_Elem, N_ElemMaxSize>>>
    void insert(int32_t index, const VlQueue<T_Elem, N_ElemMaxSize>& value) {
        insert(index, T_Value{value});
    }

    // inside (set membership operator)
    bool inside(const T_Value& value) const {
        return std::find(m_deque.cbegin(), m_deque.cend(), value) != m_deque.cend();
    }

    // Index of $, signed so $-relative indices do not wrap
    int32_t lastIndex() const { return static_cast<int32_t>(m_deque.size()) - 1; }
    // Return slice q[lsb:msb]
    VL_ATTR_NOINLINE VlQueue slice(int32_t lsb, int32_t msb, size_t maxSize = 0) const {
        VlQueue out;
        sliceInto(out, lsb, msb, maxSize);
        return out;
    }
    // Index 'offset' from the back, saturated so a large negative offset stays past the end
    int32_t backIndex(int32_t offset) const {
        return static_cast<int32_t>(std::min<int64_t>(static_cast<int64_t>(lastIndex()) - offset,
                                                      std::numeric_limits<int32_t>::max()));
    }
    VlQueue sliceFrontBack(int32_t lsb, int32_t msb, size_t maxSize = 0) const {
        return slice(lsb, backIndex(msb), maxSize);
    }
    VlQueue sliceBackBack(int32_t lsb, int32_t msb, size_t maxSize = 0) const {
        return slice(backIndex(lsb), backIndex(msb), maxSize);
    }
    // Last index of q[lsb+:width] within the queue, computed without overflow
    int32_t plusMsb(int32_t lsb, int32_t width) const {
        return static_cast<int32_t>(
            std::min<int64_t>(static_cast<int64_t>(lsb) + width - 1, lastIndex()));
    }
    // Return slice q[lsb+:width]
    VlQueue slicePlus(int32_t lsb, int32_t width) const { return slice(lsb, plusMsb(lsb, width)); }
    // Return slice q[$-offset+:width]
    VlQueue slicePlusBack(int32_t offset, int32_t width) const {
        return slicePlus(backIndex(offset), width);
    }
    // Return count items from lsb, an index outside the array reading the default value, as a
    // dynamic array slice does (IEEE 1800-2023 7.4.5). The result is unbounded: the bound of a
    // queue limits the variable, not the values selected from it.
    // A count too large for an int, as positions that do not fit the runtime's 32 bits give,
    // is limited to the array, as such a constant slice is.
    VlQueue<T_Value> slicePadCount(int64_t lsb, int64_t count) const {
        VlQueue<T_Value> out;
        const int64_t sz = static_cast<int64_t>(m_deque.size());
        int64_t first = lsb;
        int64_t end = lsb + count;
        if (VL_UNLIKELY(count > std::numeric_limits<int32_t>::max())) {
            first = std::max<int64_t>(first, 0);
            end = std::min(end, sz);
        }
        for (int64_t i = first; i < end; ++i) {
            if (i >= 0 && i < sz) {
                out.push_back(m_deque[i]);
            } else if (VlIsEvent<T_Value>::value) {
                out.push_back(T_Value{});  // A new event, not one shared with the default's
            } else {
                out.push_back(m_defaultValue);
            }
        }
        return out;
    }
    VlQueue<T_Value> slicePad(int32_t lsb, int32_t msb) const {
        return slicePadCount(lsb, static_cast<int64_t>(msb) - lsb + 1);
    }
    VlQueue<T_Value> slicePadFrontBack(int32_t lsb, int32_t msb) const {
        return slicePadCount(lsb, static_cast<int64_t>(lastIndex()) - msb - lsb + 1);
    }
    VlQueue<T_Value> slicePadBackBack(int32_t lsb, int32_t msb) const {
        return slicePadCount(static_cast<int64_t>(lastIndex()) - lsb,
                             static_cast<int64_t>(lsb) - msb + 1);
    }
    VlQueue<T_Value> slicePlusPad(int32_t lsb, int32_t width) const {
        return slicePadCount(lsb, width);
    }
    // Whether src can be assigned to a slice of count elements: an array src must have as many
    // elements (IEEE 1800-2023 7.6), a bit-stream src (stream) no more (IEEE 1800-2023 11.4.14)
    static bool sliceAssignFits(int64_t count, const VlQueue& src, bool stream) {
        const int64_t srcCount = static_cast<int64_t>(src.m_deque.size());
        return stream ? srcCount <= count : srcCount == count;
    }
    // Assign elements [first, last) of src, past its end filled with zeros as a stream is
    // (IEEE 1800-2023 11.4.14), to the elements of the queue from index 'to'
    void sliceAssignElements(int64_t to, const VlQueue& src, int64_t first, int64_t last) {
        if (first >= last) return;  // Nothing to assign, and 'to' may be past the end
        const int64_t copyLast = std::max(first, std::min<int64_t>(last, src.m_deque.size()));
        const auto toIt = m_deque.begin() + to;
        if (first < copyLast) {
            std::copy(src.m_deque.begin() + first, src.m_deque.begin() + copyLast, toIt);
        }
        std::fill(toIt + (copyLast - first), toIt + (last - first), T_Value{});
    }
    // Assign src elements to q[lsb:msb]. A slice ending at $+1 of the size of src writes its
    // elements and appends the last, as a write at $+1 does (IEEE 1800-2023 7.10.1). Else the
    // bounds are limited to the queue, as a queue slice's are (IEEE 1800-2023 7.10.1); if src
    // then does not fit, the write is ignored with a warning if a bound is outside the queue,
    // as a write at an invalid index is (IEEE 1800-2023 7.10.1), else is an error
    // (IEEE 1800-2023 7.6).
    void sliceAssignRange(int64_t lsb, int64_t msb, const VlQueue& src, bool stream) {
        const int64_t last = lastIndex();
        const int64_t srcCount = static_cast<int64_t>(src.m_deque.size());
        if (VL_LIKELY(lsb >= 0 && msb <= last && msb - lsb + 1 == srcCount)) {
            // Inside the queue, of the size of src
            if (srcCount) std::copy(src.m_deque.begin(), src.m_deque.end(), m_deque.begin() + lsb);
            return;
        }
        if (srcCount && lsb >= 0 && msb == last + 1 && msb - lsb + 1 == srcCount) {
            // Copied first and backward, as src may be this queue
            const auto appended = src.m_deque.back();
            std::copy_backward(src.m_deque.begin(), src.m_deque.end() - 1, m_deque.end());
            push_back(appended);
            return;
        }
        const int64_t lo = std::max<int64_t>(lsb, 0);
        const int64_t count = std::max<int64_t>(std::min(msb, last) - lo + 1, 0);
        if (VL_UNLIKELY(!sliceAssignFits(count, src, stream))) {
            if (lsb < 0 || lsb > last || msb > last) {
                Verilated::sliceAssignIgnoredWarning(lsb, msb, m_deque.size(), count,
                                                     src.m_deque.size(), stream);
                return;
            }
            Verilated::sliceSizeMismatchError(count, src.m_deque.size(), stream);
        }
        sliceAssignElements(lo, src, 0, count);
    }
    // Assign the elements of src to those from lo, growing to hold them, as a stream target
    // 'with [...]' is unpacked into (IEEE 1800-2023 11.4.14.4); a bounded queue discards those
    // beyond its bound, with a warning (IEEE 1800-2023 7.10.5)
    template <std::size_t N_SrcMaxSize>
    void assignFromGrow(int32_t lo, const VlQueue<T_Value, N_SrcMaxSize>& src) {
        this->assignFromGrowImpl(lo, src, 0);
    }
    template <std::size_t N_SrcMaxSize>
    void assignFromGrowImpl(int32_t lo, const VlQueue<T_Value, N_SrcMaxSize>& src, size_t maxSize) {
        const Deque& srcDeque = src.privateDeque();
        if (VL_UNLIKELY(lo < 0 || srcDeque.empty())) return;
        const size_t end = static_cast<size_t>(lo) + srcDeque.size();
        if (end > m_deque.size()) resize(end);
        std::copy(srcDeque.begin(), srcDeque.end(), m_deque.begin() + lo);
        applyBound(maxSize);
    }
    void sliceAssign(int32_t lsb, int32_t msb, const VlQueue& src, bool stream) {
        sliceAssignRange(lsb, msb, src, stream);
    }
    void sliceAssignFrontBack(int32_t lsb, int32_t msb, const VlQueue& src, bool stream) {
        sliceAssignRange(lsb, static_cast<int64_t>(lastIndex()) - msb, src, stream);
    }
    void sliceAssignBackBack(int32_t lsb, int32_t msb, const VlQueue& src, bool stream) {
        sliceAssignRange(static_cast<int64_t>(lastIndex()) - lsb,
                         static_cast<int64_t>(lastIndex()) - msb, src, stream);
    }
    // Assign src elements to q[lsb+:width]
    void sliceAssignPlus(int32_t lsb, int32_t width, const VlQueue& src, bool stream) {
        sliceAssignRange(lsb, static_cast<int64_t>(lsb) + width - 1, src, stream);
    }
    // Assign src elements to q[$-offset+:width]
    void sliceAssignPlusBack(int32_t offset, int32_t width, const VlQueue& src, bool stream) {
        sliceAssignPlus(backIndex(offset), width, src, stream);
    }
    // Assign src elements to q[lsb+:width], a slice of width elements, skipping an index outside
    // the array, as writing a dynamic array slice does (IEEE 1800-2023 7.4.5)
    void sliceAssignPlusPad(int32_t lsb, int32_t width, const VlQueue& src, bool stream) {
        if (VL_LIKELY(lsb >= 0 && static_cast<int64_t>(lsb) + width <= lastIndex() + 1
                      && static_cast<size_t>(width) == src.m_deque.size())) {
            // Inside the array, of the size of src
            std::copy(src.m_deque.begin(), src.m_deque.end(), m_deque.begin() + lsb);
            return;
        }
        if (VL_UNLIKELY(!sliceAssignFits(width, src, stream))) {
            Verilated::sliceSizeMismatchError(width, src.m_deque.size(), stream);
        }
        const int64_t first = std::max<int64_t>(0, -static_cast<int64_t>(lsb));
        const int64_t last = std::min<int64_t>(width, static_cast<int64_t>(m_deque.size()) - lsb);
        if (first < last) sliceAssignElements(lsb + first, src, first, last);
    }

    // For save/restore and range iteration
    typename Deque::iterator begin() { return m_deque.begin(); }
    const_iterator begin() const { return m_deque.begin(); }
    typename Deque::iterator end() { return m_deque.end(); }
    const_iterator end() const { return m_deque.end(); }

    // Methods
    VL_ATTR_NOINLINE void sort() { std::sort(m_deque.begin(), m_deque.end()); }

    template <typename T_Func>
    void sort(T_Func with_func) {
        // with_func returns arbitrary type to use for the sort comparison
        std::sort(m_deque.begin(), m_deque.end(), [=](const T_Value& a, const T_Value& b) {
            // index number is meaningless with sort, as it changes
            return with_func(0, a) < with_func(0, b);
        });
    }

    VL_ATTR_NOINLINE void rsort() {
        std::sort(m_deque.begin(), m_deque.end(),
                  [](const T_Value& a, const T_Value& b) { return b < a; });
    }

    template <typename T_Func>
    void rsort(T_Func with_func) {
        // with_func returns arbitrary type to use for the sort comparison
        std::sort(m_deque.begin(), m_deque.end(), [=](const T_Value& a, const T_Value& b) {
            // index number is meaningless with sort, as it changes
            return with_func(0, b) < with_func(0, a);
        });
    }

    VL_ATTR_NOINLINE void reverse() { std::reverse(m_deque.begin(), m_deque.end()); }
    VL_ATTR_NOINLINE void shuffle() { std::shuffle(m_deque.begin(), m_deque.end(), VlURNG{}); }
    VL_ATTR_NOINLINE VlQueue<T_Value, 0> unique() const {
        VlQueue out;
        std::set<T_Value> saw;
        for (const auto& i : m_deque) {
            if (vl_unique_nan(i)) {
                out.push_back(i);
            } else {
                const auto it = saw.find(i);
                if (it == saw.end()) {
                    saw.insert(it, i);
                    out.push_back(i);
                }
            }
        }
        return out;
    }
    template <typename T_Func>
    VlQueue unique(T_Func with_func) const {
        VlQueue out;
        IData index = 0;
        std::set<decltype(with_func(0, m_deque[0]))> saw;
        for (const auto& i : m_deque) {
            const auto i_mapped = with_func(index++, i);
            if (vl_unique_nan(i_mapped)) {
                out.push_back(i);
            } else {
                const auto it = saw.find(i_mapped);
                if (it == saw.end()) {
                    saw.insert(it, i_mapped);
                    out.push_back(i);
                }
            }
        }
        return out;
    }
    VL_ATTR_NOINLINE VlQueue<IData, 0> unique_index() const {
        VlQueue<IData, 0> out;
        IData index = 0;
        std::set<T_Value> saw;
        for (const auto& i : m_deque) {
            if (vl_unique_nan(i)) {
                out.push_back(index);
            } else {
                const auto it = saw.find(i);
                if (it == saw.end()) {
                    saw.insert(it, i);
                    out.push_back(index);
                }
            }
            ++index;
        }
        return out;
    }

    template <typename T_Func>
    VlQueue<IData, 0> unique_index(T_Func with_func) const {
        VlQueue<IData, 0> out;
        IData index = 0;
        std::set<decltype(with_func(0, m_deque[0]))> saw;
        for (const auto& i : m_deque) {
            const auto i_mapped = with_func(index, i);
            if (vl_unique_nan(i_mapped)) {
                out.push_back(index);
            } else {
                const auto it = saw.find(i_mapped);
                if (it == saw.end()) {
                    saw.insert(it, i_mapped);
                    out.push_back(index);
                }
            }
            ++index;
        }
        return out;
    }
    template <typename T_Func>
    VlQueue find(T_Func with_func) const {
        VlQueue out;
        IData index = 0;
        for (const auto& i : m_deque) {
            if (with_func(index, i)) out.push_back(i);
            ++index;
        }
        return out;
    }
    template <typename T_Func>
    VlQueue<IData, 0> find_index(T_Func with_func) const {
        VlQueue<IData, 0> out;
        IData index = 0;
        for (const auto& i : m_deque) {
            if (with_func(index, i)) out.push_back(index);
            ++index;
        }
        return out;
    }
    template <typename T_Func>
    VlQueue find_first(T_Func with_func) const {
        // Can't use std::find_if as need index number
        IData index = 0;
        for (const auto& i : m_deque) {
            if (with_func(index, i)) return VlQueue{i};
            ++index;
        }
        return VlQueue{};
    }
    template <typename T_Func>
    VlQueue<IData, 0> find_first_index(T_Func with_func) const {
        IData index = 0;
        for (const auto& i : m_deque) {
            if (with_func(index, i)) return VlQueue<IData, 0>{index};
            ++index;
        }
        return VlQueue<IData, 0>{};
    }
    template <typename T_Func>
    VlQueue find_last(T_Func with_func) const {
        for (IData index = m_deque.size(); index > 0;) {
            --index;
            const auto& item = m_deque[index];
            if (with_func(index, item)) return VlQueue{item};
        }
        return VlQueue{};
    }
    template <typename T_Func>
    VlQueue<IData, 0> find_last_index(T_Func with_func) const {
        for (IData index = m_deque.size(); index > 0;) {
            --index;
            const auto& item = m_deque[index];
            if (with_func(index, item)) return VlQueue<IData, 0>{index};
        }
        return VlQueue<IData, 0>{};
    }
    // Map method (IEEE 1800-2023 7.12.5)
    template <typename T_Func>
    VlQueue<WithFuncReturnType<T_Func>, 0> map(T_Func with_func) const {
        VlQueue<WithFuncReturnType<T_Func>, 0> out;
        IData index = 0;
        for (const auto& i : m_deque) {
            out.push_back(with_func(index, i));
            ++index;
        }
        return out;
    }

    // Methods of a 'with_func' that may change the queue, see vl_with_each()
    template <typename T_Func>
    VlQueue unique(VlWithMayChange<T_Func> with_func) const {
        VlQueue out;
        std::set<WithFuncReturnType<T_Func>> saw;
        vl_with_each(m_deque, false, [&](IData index, const T_Value& i) {
            const auto mapped = with_func(index, i);
            if (vl_unique_nan(mapped) || saw.insert(mapped).second) out.push_back(i);
            return false;
        });
        return out;
    }
    template <typename T_Func>
    VlQueue<IData> unique_index(VlWithMayChange<T_Func> with_func) const {
        VlQueue<IData> out;
        std::set<WithFuncReturnType<T_Func>> saw;
        vl_with_each(m_deque, false, [&](IData index, const T_Value& i) {
            const auto mapped = with_func(index, i);
            if (vl_unique_nan(mapped) || saw.insert(mapped).second) out.push_back(index);
            return false;
        });
        return out;
    }
    template <typename T_Func>
    VlQueue find(VlWithMayChange<T_Func> with_func) const {
        return findChanging(with_func, false, false);
    }
    template <typename T_Func>
    VlQueue<IData> find_index(VlWithMayChange<T_Func> with_func) const {
        return findIndexChanging(with_func, false, false);
    }
    template <typename T_Func>
    VlQueue find_first(VlWithMayChange<T_Func> with_func) const {
        return findChanging(with_func, true, false);
    }
    template <typename T_Func>
    VlQueue<IData> find_first_index(VlWithMayChange<T_Func> with_func) const {
        return findIndexChanging(with_func, true, false);
    }
    template <typename T_Func>
    VlQueue find_last(VlWithMayChange<T_Func> with_func) const {
        return findChanging(with_func, true, true);
    }
    template <typename T_Func>
    VlQueue<IData> find_last_index(VlWithMayChange<T_Func> with_func) const {
        return findIndexChanging(with_func, true, true);
    }
    // The elements (or the first or last one) for which 'with_func' is true
    template <typename T_Func>
    VlQueue findChanging(VlWithMayChange<T_Func> with_func, bool one, bool last) const {
        VlQueue out;
        vl_with_each(m_deque, last, [&](IData index, const T_Value& i) {
            if (!with_func(index, i)) return false;
            out.push_back(i);
            return one;
        });
        return out;
    }
    template <typename T_Func>
    VlQueue<IData> findIndexChanging(VlWithMayChange<T_Func> with_func, bool one,
                                     bool last) const {
        VlQueue<IData> out;
        vl_with_each(m_deque, last, [&](IData index, const T_Value& i) {
            if (!with_func(index, i)) return false;
            out.push_back(index);
            return one;
        });
        return out;
    }
    template <typename T_Func>
    VlQueue<WithFuncReturnType<T_Func>> map(VlWithMayChange<T_Func> with_func) const {
        VlQueue<WithFuncReturnType<T_Func>> out;
        vl_with_each(m_deque, false, [&](IData index, const T_Value& i) {
            out.push_back(with_func(index, i));
            return false;
        });
        return out;
    }
    // Min and max, evaluating 'with_func' once for each element; none if it removed the one found
    template <typename T_Func>
    VlQueue min(VlWithMayChange<T_Func> with_func) const {
        return extremeChanging(with_func, false);
    }
    template <typename T_Func>
    VlQueue max(VlWithMayChange<T_Func> with_func) const {
        return extremeChanging(with_func, true);
    }
    template <typename T_Func>
    VlQueue extremeChanging(VlWithMayChange<T_Func> with_func, bool largest) const {
        bool found = false;
        IData bestIndex = 0;
        WithFuncReturnType<T_Func> bestValue{};
        vl_with_each(m_deque, false, [&](IData index, const T_Value& item) {
            const auto value = with_func(index, item);
            if (!found || (largest ? bestValue < value : value < bestValue)) {
                found = true;
                bestIndex = index;
                bestValue = value;
            }
            return false;
        });
        if (!found || bestIndex >= m_deque.size()) return VlQueue{};
        return VlQueue{m_deque[bestIndex]};
    }
    // Sort and rsort, taking each element's key once, before sorting the elements the queue still
    // has
    template <typename T_Func>
    void sort(VlWithMayChange<T_Func> with_func) {
        sortChanging(with_func, false);
    }
    template <typename T_Func>
    void rsort(VlWithMayChange<T_Func> with_func) {
        sortChanging(with_func, true);
    }
    template <typename T_Func>
    void sortChanging(VlWithMayChange<T_Func> with_func, bool largest) {
        using Pair = std::pair<WithFuncReturnType<T_Func>, IData>;
        std::vector<Pair> keys;
        vl_with_each(m_deque, false, [&](IData index, const T_Value& i) {
            keys.emplace_back(with_func(index, i), index);
            return false;
        });
        while (!keys.empty() && keys.back().second >= m_deque.size()) keys.pop_back();
        std::stable_sort(keys.begin(), keys.end(), [largest](const Pair& a, const Pair& b) {
            return largest ? b.first < a.first : a.first < b.first;
        });
        std::vector<T_Value> sorted;
        sorted.reserve(keys.size());
        for (const Pair& key : keys) sorted.push_back(m_deque[key.second]);
        IData index = 0;
        for (auto& value : sorted) m_deque[index++] = std::move(value);
    }
    // A reduction with 'op' of the values of 'with_func', from 'init'
    template <typename T_Func, typename T_Op>
    WithFuncReturnType<T_Func> reduceChanging(VlWithMayChange<T_Func> with_func,
                                              WithFuncReturnType<T_Func> init, T_Op op) const {
        vl_with_each(m_deque, false, [&](IData index, const T_Value& i) {
            op(init, with_func(index, i));
            return false;
        });
        return init;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_sum(VlWithMayChange<T_Func> with_func) const {
        using R = WithFuncReturnType<T_Func>;
        return reduceChanging(with_func, R{}, [](R& out, const R& v) { out += v; });
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_product(VlWithMayChange<T_Func> with_func) const {
        using R = WithFuncReturnType<T_Func>;
        if (m_deque.empty()) return R{};  // The big three do it this way
        return reduceChanging(with_func, R{1}, [](R& out, const R& v) { out *= v; });
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_and(VlWithMayChange<T_Func> with_func) const {
        using R = WithFuncReturnType<T_Func>;
        if (m_deque.empty()) return R{};  // The big three do it this way
        return reduceChanging(with_func, ~R{}, [](R& out, const R& v) { out &= v; });
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_or(VlWithMayChange<T_Func> with_func) const {
        using R = WithFuncReturnType<T_Func>;
        return reduceChanging(with_func, R{}, [](R& out, const R& v) { out |= v; });
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_xor(VlWithMayChange<T_Func> with_func) const {
        using R = WithFuncReturnType<T_Func>;
        return reduceChanging(with_func, R{}, [](R& out, const R& v) { out ^= v; });
    }

    // Reduction operators
    VL_ATTR_NOINLINE VlQueue<T_Value, 0> min() const {
        if (m_deque.empty()) return VlQueue{};
        const auto it = std::min_element(m_deque.cbegin(), m_deque.cend());
        return VlQueue{*it};
    }
    template <typename T_Func>
    VlQueue min(T_Func with_func) const {
        if (m_deque.empty()) return VlQueue{};
        return VlQueue{m_deque[vl_with_extreme_index(m_deque, m_deque.size(), with_func, false)]};
    }

    VL_ATTR_NOINLINE VlQueue<T_Value, 0> max() const {
        if (m_deque.empty()) return VlQueue{};
        const auto it = std::max_element(m_deque.cbegin(), m_deque.cend());
        return VlQueue{*it};
    }
    template <typename T_Func>
    VlQueue max(T_Func with_func) const {
        if (m_deque.empty()) return VlQueue{};
        return VlQueue{m_deque[vl_with_extreme_index(m_deque, m_deque.size(), with_func, true)]};
    }

    T_Value r_sum() const {
        T_Value out{};  // Type must have assignment operator
        for (const auto& i : m_deque) out += i;
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_sum(T_Func with_func) const {
        WithFuncReturnType<T_Func> out = WithFuncReturnType<T_Func>{};
        IData index = 0;
        for (const auto& i : m_deque) out += with_func(index++, i);
        return out;
    }
    T_Value r_product() const {
        if (m_deque.empty()) return T_Value{};  // The big three do it this way
        T_Value out = T_Value{1};
        for (const auto& i : m_deque) vl_array_mul(out, i);
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_product(T_Func with_func) const {
        if (m_deque.empty()) return WithFuncReturnType<T_Func>{};  // The big three do it this way
        WithFuncReturnType<T_Func> out = WithFuncReturnType<T_Func>{1};
        IData index = 0;
        for (const auto& i : m_deque) vl_array_mul(out, with_func(index++, i));
        return out;
    }
    T_Value r_and() const {
        if (m_deque.empty()) return T_Value{};  // The big three do it this way
        T_Value out = ~T_Value{};
        for (const auto& i : m_deque) out &= i;
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_and(T_Func with_func) const {
        if (m_deque.empty()) return WithFuncReturnType<T_Func>{};  // The big three do it this way
        IData index = 0;
        WithFuncReturnType<T_Func> out = ~WithFuncReturnType<T_Func>{};
        for (const auto& i : m_deque) out &= with_func(index++, i);
        return out;
    }
    T_Value r_or() const {
        T_Value out = T_Value{};
        for (const auto& i : m_deque) out |= i;
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_or(T_Func with_func) const {
        WithFuncReturnType<T_Func> out = WithFuncReturnType<T_Func>{};
        IData index = 0;
        for (const auto& i : m_deque) out |= with_func(index++, i);
        return out;
    }
    T_Value r_xor() const {
#ifdef VERILATOR_BIG3_NULLARY_ARITHMETICS_QUIRKS
        if (m_deque.empty()) return T_Value{};
#endif
        T_Value out = T_Value{};
        for (const auto& i : m_deque) out ^= i;
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_xor(T_Func with_func) const {
        WithFuncReturnType<T_Func> out = WithFuncReturnType<T_Func>{};
        IData index = 0;
        for (const auto& i : m_deque) out ^= with_func(index++, i);
        return out;
    }

    // Dumping. Verilog: str = $sformatf("%p", assoc)
    std::string to_string() const {
        return to_string([](const T_Value& value) { return VL_TO_STRING(value); });
    }
    // Dumping, converting each element with elemToString
    template <typename T_Func>
    std::string to_string(T_Func elemToString) const {
        if (m_deque.empty()) return "'{}";  // No trailing space
        std::string out = "'{";
        std::string comma;
        for (const auto& i : m_deque) {
            out += comma + elemToString(i);
            comma = ", ";
        }
        return out + "}";
    }
};

template <typename T_Value, size_t N_MaxSize>
class VlQueue final : public VlQueue<T_Value, 0> {
private:
    using Base = VlQueue<T_Value, 0>;

public:
    // CONSTRUCTORS
    VL_ATTR_ALWINLINE VlQueue() = default;
    VL_ATTR_ALWINLINE ~VlQueue() = default;
    VL_ATTR_ALWINLINE VlQueue(const VlQueue&) = default;
    VL_ATTR_ALWINLINE VlQueue(VlQueue&&) = default;
    VL_ATTR_ALWINLINE VlQueue& operator=(const VlQueue&) = default;
    VL_ATTR_ALWINLINE VlQueue& operator=(VlQueue&&) = default;
    VL_ATTR_ALWINLINE VlQueue& operator=(const Base& rhs) {
        Base::operator=(rhs);
        this->applyBound(N_MaxSize);
        return *this;
    }

    template <typename T_Subclass, size_t N_RhsMaxSize>
    VL_ATTR_ALWINLINE VlQueue&
    operator=(const VlQueue<VlClassRef<T_Subclass>, N_RhsMaxSize>& rhs) {
        Base::operator=(rhs);
        this->applyBound(N_MaxSize);
        return *this;
    }

    // Template constructors that construct from containers holding sub-classes
    template <typename T_Subclass>
    VL_ATTR_ALWINLINE VlQueue(const VlQueue<VlClassRef<T_Subclass>, 0>& that)
        : Base{that} {
        this->applyBound(N_MaxSize);
    }
    template <typename T_Subclass>
    VL_ATTR_ALWINLINE VlQueue(VlQueue<VlClassRef<T_Subclass>, 0>&& that)
        : Base{std::move(that)} {
        this->applyBound(N_MaxSize);
    }

    // Verilog: '{a, b} or {a, q}
    template <typename... T_Args>
    explicit VlQueue(const T_Args&... args)
        : Base{args...} {
        this->applyBound(N_MaxSize);
    }
    // Verilog: '{index: value, default: value}, sized by new[size], else by the largest index
    explicit VlQueue(size_t size, const T_Value& defaultValue,
                     std::initializer_list<std::pair<QData, T_Value>> items)
        : Base{size, defaultValue, items} {
        this->applyBound(N_MaxSize);
    }
    // Verilog: '{index: value}, sized by new[size], else by the largest index
    explicit VlQueue(size_t size, std::initializer_list<std::pair<QData, T_Value>> items)
        : VlQueue{size, T_Value{}, items} {
        this->applyBound(N_MaxSize);
    }

    // METHODS
    template <typename T_Iterator>
    void assign(const T_Iterator& first, const T_Iterator& last) {
        Base::assign(first, last);
        this->applyBound(N_MaxSize);
    }
    template <typename T_Os>
    void save(T_Os& os) const {
        Base::save(os, N_MaxSize);
    }
    template <typename T_Is>
    void restore(T_Is& is) {
        Base::restore(is, N_MaxSize);
    }
    VL_ATTR_ALWINLINE void push_front(const T_Value& value) { Base::push_front(value, N_MaxSize); }
    VL_ATTR_ALWINLINE void push_back(const T_Value& value) { Base::push_back(value, N_MaxSize); }
    VL_ATTR_ALWINLINE void insert(int32_t index, const T_Value& value) {
        Base::insert(index, value, N_MaxSize);
    }
    VlRefPin<T_Value> atWriteAppendRef(int32_t index) {
        return Base::atWriteAppendRef(index, N_MaxSize);
    }
    VL_ATTR_ALWINLINE T_Value& atWriteAppend(int32_t index) {
        return Base::atWriteAppend(index, N_MaxSize);
    }
    VlRefPin<T_Value> atWriteAppendBackRef(int32_t index) {
        return Base::atWriteAppendBackRef(index, N_MaxSize);
    }
    VL_ATTR_ALWINLINE T_Value& atWriteAppendBack(int32_t index) {
        return Base::atWriteAppendBack(index, N_MaxSize);
    }
    VL_ATTR_ALWINLINE VlQueue slice(int32_t lsb, int32_t msb) const {
        VlQueue out;
        this->sliceInto(out, lsb, msb, N_MaxSize);
        return out;
    }
    VL_ATTR_ALWINLINE VlQueue sliceFrontBack(int32_t lsb, int32_t msb) const {
        return slice(lsb, this->backIndex(msb));
    }
    VL_ATTR_ALWINLINE VlQueue sliceBackBack(int32_t lsb, int32_t msb) const {
        return slice(this->backIndex(lsb), this->backIndex(msb));
    }
    void sliceAssign(int32_t lsb, int32_t msb, const VlQueue<T_Value>& src, bool stream) {
        Base::sliceAssign(lsb, msb, src, stream);
        this->applyBound(N_MaxSize);
    }
    void sliceAssignFrontBack(int32_t lsb, int32_t msb, const VlQueue<T_Value>& src, bool stream) {
        Base::sliceAssignFrontBack(lsb, msb, src, stream);
        this->applyBound(N_MaxSize);
    }
    void sliceAssignBackBack(int32_t lsb, int32_t msb, const VlQueue<T_Value>& src, bool stream) {
        Base::sliceAssignBackBack(lsb, msb, src, stream);
        this->applyBound(N_MaxSize);
    }
    void sliceAssignPlus(int32_t lsb, int32_t width, const VlQueue<T_Value>& src, bool stream) {
        Base::sliceAssignPlus(lsb, width, src, stream);
        this->applyBound(N_MaxSize);
    }
    void sliceAssignPlusBack(int32_t offset, int32_t width, const VlQueue<T_Value>& src,
                             bool stream) {
        sliceAssignPlus(this->backIndex(offset), width, src, stream);
    }
    void assignFromGrow(int32_t lo, const VlQueue<T_Value>& src) {
        this->assignFromGrowImpl(lo, src, N_MaxSize);
    }
};

template <typename T_Value, size_t N_MaxSize>
struct VlHasDefault<VlQueue<T_Value, N_MaxSize>> : std::true_type {};
template <typename T_Value, size_t N_MaxSize>
inline void vlAdoptDefault(VlQueue<T_Value, N_MaxSize>& elem,
                           const VlQueue<T_Value, N_MaxSize>& dflt) {
    elem.adoptDefault(dflt);
}

template <typename T_Value, size_t N_MaxSize>
std::string VL_TO_STRING(const VlQueue<T_Value, N_MaxSize>& obj) {
    return obj.to_string();
}

template <typename T_Value, size_t N_MaxSize>
struct VlContainsCustomStruct<VlQueue<T_Value, N_MaxSize>> : VlContainsCustomStruct<T_Value> {};

//===================================================================
// Verilog associative array container
// There are no multithreaded locks on this; the base variable must
// be protected by other means
//
/// Ordering of associative array keys of a signed type N_Width bits wide
template <int N_Width>
struct VlSignedKeyLess final {
    template <typename T_Key>
    bool operator()(T_Key lhs, T_Key rhs) const VL_PURE {
        // Flipping the sign bit maps signed order onto unsigned order
        return (lhs ^ (1ULL << (N_Width - 1))) < (rhs ^ (1ULL << (N_Width - 1)));
    }
    template <std::size_t N_Words>
    bool operator()(const VlWide<N_Words>& lhs, const VlWide<N_Words>& rhs) const VL_PURE {
        return _vl_cmps_w(N_Width, lhs, rhs) < 0;
    }
};

/// Ordering of wildcard associative array keys, which are numerical
struct VlWildcardKeyLess final {
    bool operator()(const std::string& lhs, const std::string& rhs) const VL_PURE {
        // A key has no leading zero bytes, so a longer key is larger
        return lhs.size() != rhs.size() ? lhs.size() < rhs.size() : lhs < rhs;
    }
};

// Position of a foreach loop in an associative array: the map iterator at the loop index. It is
// valid only while the array still names this cursor; see VlAssocArray::next(index, cursor).
class VlAssocCursor final {
    template <typename, typename, typename>
    friend class VlAssocArray;
    const void* m_arrayp = nullptr;  // Array the iterator is into
    alignas(void*) unsigned char m_iter[sizeof(void*)]{};  // The iterator, copied bytewise
};

// The cursor whose iterator into an associative array is valid, if any. Atomic, as concurrent
// loops only reading the array set it. A copy of an array has none.
class VlAssocCursorSlot final {
    std::atomic<const VlAssocCursor*> m_cursorp{nullptr};

public:
    VlAssocCursorSlot() = default;
    VlAssocCursorSlot(const VlAssocCursorSlot&) {}
    VlAssocCursorSlot& operator=(const VlAssocCursorSlot&) = delete;
    bool holds(const VlAssocCursor& cursor) const {
        return m_cursorp.load(std::memory_order_relaxed) == &cursor;
    }
    void set(const VlAssocCursor& cursor) { m_cursorp.store(&cursor, std::memory_order_relaxed); }
    void clear() { m_cursorp.store(nullptr, std::memory_order_relaxed); }
};

template <typename T_Key, typename T_Value, typename T_KeyLess>
class VlAssocArray final {
private:
    // TYPES
    using Map = std::map<T_Key, T_Value, T_KeyLess>;

public:
    using const_iterator = typename Map::const_iterator;
    template <typename T_Func>
    using WithFuncReturnType
        = decltype(std::declval<T_Func>()(std::declval<T_Key>(), std::declval<T_Value>()));

private:
    // MEMBERS
    Map m_map;  // State of the assoc array
    T_Value m_defaultValue;  // Default value given by the user, if m_hasExplicitDefault
    bool m_hasExplicitDefault = false;  // m_defaultValue is given by the user, e.g. '{default: x}
    // The value of the variable's element type read for a nonexistent entry (IEEE 1800-2023
    // 7.4.6), if m_typeDefaultSet, see atDefaultInit
    T_Value m_typeDefault = VlInvalidRead<T_Value>::value();
    bool m_typeDefaultSet = false;  // Whether m_typeDefault is a variable's
    mutable VlRefList m_refs;  // Elements passed by reference

    // METHODS
    // Functions for elements passed by reference, as for VlQueue
    struct RefOps final {
        void (*outdate)(VlAssocArray& a, bool keepContents);  // Before storage is freed
        void (*erase)(VlAssocArray& a, typename Map::iterator it);
    };
    static const RefOps s_refOps;
    const RefOps& refOps() const { return *static_cast<const RefOps*>(m_refs.opsp()); }
    void outdateRefs(bool keepContents) {
        if (VL_UNLIKELY(m_refs.hasPins())) refOutdating(keepContents);
    }
    // Calls of the functions for elements passed by reference, not inlined into the operations
    VL_ATTR_NOINLINE void refOutdating(bool keepContents) {
        refOps().outdate(*this, keepContents);
    }
    VL_ATTR_NOINLINE void refErasing(typename Map::iterator it) { refOps().erase(*this, it); }
    // Keep the storage for the pins, outdating them, and leave a copy of it, or nothing
    static void refOutdate(VlAssocArray& a, bool keepContents) {
        VlRefMap<Map>* const keptp = new VlRefMap<Map>{a.m_map};
        if (keepContents) a.m_map = keptp->m_map;
        a.m_refs.outdate(nullptr, keptp);
    }
    // Erase an element; if pinned, keep it for its pins only
    static void refErase(VlAssocArray& a, typename Map::iterator it) {
        const T_Value* const elemp = &it->second;
        if (!a.m_refs.has(elemp)) {
            a.m_map.erase(it);
            return;
        }
#if __cplusplus >= 201703L
        a.m_refs.outdate(elemp, new VlRefMapNode<Map>{a.m_map.extract(it)});
#else
        // Without node extraction, every reference to the array becomes outdated
        const T_Key index = it->first;
        refOutdate(a, true);
        a.m_map.erase(index);
#endif
    }
    // Cursor whose iterator is valid; cleared by every change that can invalidate iterators
    mutable VlAssocCursorSlot m_cursorSlot;

public:
    // CONSTRUCTORS
    VlAssocArray()
        : m_map{}
        , m_defaultValue{} {}
    // Construct with the given entries
    explicit VlAssocArray(std::initializer_list<std::pair<const T_Key, T_Value>> init)
        : m_map{init}
        , m_defaultValue{} {}
    // Construct with the given default value and entries
    explicit VlAssocArray(const T_Value& defaultValue,
                          std::initializer_list<std::pair<const T_Key, T_Value>> init)
        : m_map{init}
        , m_defaultValue{defaultValue}
        , m_hasExplicitDefault{true} {}
    template <typename, typename, typename>
    friend class VlAssocArray;
    // Construct from an array with differently ordered keys, e.g. of the other signedness
    template <typename T_OtherKeyLess>
    VlAssocArray(const VlAssocArray<T_Key, T_Value, T_OtherKeyLess>& other)
        : m_map{other.begin(), other.end()}
        , m_defaultValue{other.m_defaultValue}
        , m_hasExplicitDefault{other.m_hasExplicitDefault}
        , m_typeDefault{other.m_typeDefault}
        , m_typeDefaultSet{other.m_typeDefaultSet} {}
    ~VlAssocArray() { outdateRefs(false); }
    VlAssocArray(const VlAssocArray&) = default;
    // Elements passed by reference stay in the outdated storage of the source
    VlAssocArray(VlAssocArray&& rhs) noexcept
        : m_defaultValue{rhs.m_defaultValue}
        , m_hasExplicitDefault{rhs.m_hasExplicitDefault}
        , m_typeDefault{std::move(rhs.m_typeDefault)}
        , m_typeDefaultSet{rhs.m_typeDefaultSet} {
        rhs.outdateRefs(true);
        rhs.m_cursorSlot.clear();
        m_map = std::move(rhs.m_map);
    }
    // An assigned value without a variable's type default, such as a literal, leaves this one's
    VlAssocArray& operator=(const VlAssocArray& rhs) {
        if (this != &rhs) {
            outdateRefs(false);
            m_cursorSlot.clear();
            m_map = rhs.m_map;
            assignDefaults(rhs);
        }
        return *this;
    }
    VlAssocArray& operator=(VlAssocArray&& rhs) noexcept {
        if (this != &rhs) {
            outdateRefs(false);
            rhs.outdateRefs(true);
            m_cursorSlot.clear();
            rhs.m_cursorSlot.clear();
            m_map = std::move(rhs.m_map);
            assignDefaults(std::move(rhs));
        }
        return *this;
    }
    // Insert entries as the constructor does, e.g. for a long constant in parts
    void addItems(std::initializer_list<std::pair<const T_Key, T_Value>> init) {
        m_map.insert(init);
    }
    // Save or restore the defaults, for --savable
    template <typename T_Os>
    void saveDefaults(T_Os& os) const {
        os << m_defaultValue << m_hasExplicitDefault << m_typeDefault << m_typeDefaultSet;
    }
    template <typename T_Is>
    void restoreDefaults(T_Is& is) {
        is >> m_defaultValue >> m_hasExplicitDefault >> m_typeDefault >> m_typeDefaultSet;
    }
    // Take the type default of rhs, an element default of a container holding this one, if
    // this has none of a variable
    void adoptDefault(const VlAssocArray& rhs) {
        // One of a variable, which its entries and explicit default took, is kept
        if (m_typeDefaultSet || !rhs.m_typeDefaultSet) return;
        m_typeDefault = rhs.m_typeDefault;
        m_typeDefaultSet = true;
        adoptElemDefaults();
        adoptExplicitDefault();
    }

private:
    // Copy or move (T_Rhs) the defaults of rhs
    template <typename T_Rhs>
    void assignDefaults(T_Rhs&& rhs) {
        m_defaultValue = std::forward<T_Rhs>(rhs).m_defaultValue;
        m_hasExplicitDefault = rhs.m_hasExplicitDefault;
        if (rhs.m_typeDefaultSet) {
            m_typeDefault = std::forward<T_Rhs>(rhs).m_typeDefault;
            m_typeDefaultSet = true;
        }
        // The elements of a value with a variable's default took it as they entered it
        if (!rhs.m_typeDefaultSet) adoptElemDefaults();
        adoptExplicitDefault();
    }
    // A user's default, as of a literal, of a container type takes the default of that type of a
    // variable, so the entries it gives have it
    void adoptExplicitDefault() {
        if (m_hasExplicitDefault && m_typeDefaultSet)
            vlAdoptDefault(m_defaultValue, m_typeDefault);
    }
    void adoptElemDefaults() { adoptElemDefaults(VlHasDefault<T_Value>{}); }
    void adoptElemDefaults(std::false_type) {}
    void adoptElemDefaults(std::true_type) {
        if (!m_typeDefaultSet) return;
        for (auto& pair : m_map) vlAdoptDefault(pair.second, m_typeDefault);
    }

public:
    bool operator==(const VlAssocArray& rhs) const { return m_map == rhs.m_map; }
    bool operator!=(const VlAssocArray& rhs) const { return m_map != rhs.m_map; }
    bool operator<(const VlAssocArray& rhs) const { return m_map < rhs.m_map; }
    // METHODS
    T_Value& atDefault() { return m_hasExplicitDefault ? m_defaultValue : m_typeDefault; }
    const T_Value& atDefault() const {
        return m_hasExplicitDefault ? m_defaultValue : m_typeDefault;
    }
    // The type default of a variable, which an assigned value without one keeps. Set while the
    // variable is empty, so its entries, which take it as they enter, all have it (see
    // adoptDefault).
    T_Value& atDefaultInit() {
        m_typeDefaultSet = true;
        return m_typeDefault;
    }
    /// Whether the default is given by the user, which a nonexistent entry reads
    /// (IEEE 1800-2023 7.9.11)
    bool hasExplicitDefault() const { return m_hasExplicitDefault; }

    // Size of array. Verilog: function int size(), or int num()
    int size() const { return m_map.size(); }
    bool empty() const { return m_map.empty(); }
    // Clear array. Verilog: function void delete([input index])
    void clear() {
        m_cursorSlot.clear();
        outdateRefs(false);
        m_map.clear();
    }
    /// Clear array and the default the user gave it, as resetting the variable does
    void clearWithDefault() {
        clear();
        m_hasExplicitDefault = false;
    }
    void erase(const T_Key& index) {
        const auto it = m_map.find(index);
        if (it == m_map.end()) return;
        m_cursorSlot.clear();
        if (VL_UNLIKELY(m_refs.hasPins())) return refErasing(it);
        m_map.erase(it);
    }
    // Return 0/1 if element exists. Verilog: function int exists(input index)
    int exists(const T_Key& index) const { return m_map.find(index) != m_map.end(); }
    // inside (set membership operator)
    bool inside(const T_Value& value) const {
        return std::any_of(m_map.cbegin(), m_map.cend(),
                           [&](const auto& pair) { return pair.second == value; });
    }
    // Return first element.  Verilog: function int first(ref index);
    int first(T_Key& indexr) const {
        const auto it = m_map.cbegin();
        if (it == m_map.end()) return 0;
        indexr = it->first;
        return 1;
    }
    // Return last element.  Verilog: function int last(ref index)
    int last(T_Key& indexr) const {
        const auto it = m_map.crbegin();
        if (it == m_map.crend()) return 0;
        indexr = it->first;
        return 1;
    }
    // Return next element. Verilog: function int next(ref index)
    int next(T_Key& indexr) const {
        // The given index need not be in the array
        const auto it = m_map.upper_bound(indexr);
        if (VL_UNLIKELY(it == m_map.end())) return 0;
        indexr = it->first;
        return 1;
    }
    // first(indexr) and next(indexr) for a foreach loop, which steps from the cursor's iterator
    // in constant time while it is valid
    int first(T_Key& indexr, VlAssocCursor& cursor) const {
        return first(indexr, cursor, CursorFits{});
    }
    int next(T_Key& indexr, VlAssocCursor& cursor) const {
        return next(indexr, cursor, CursorFits{});
    }

private:
    // Whether an iterator can be kept in a cursor; if not, loops step by index only
    using CursorFits
        = std::integral_constant<bool,
                                 std::is_trivially_copyable<const_iterator>::value
                                     && sizeof(const_iterator) <= sizeof(VlAssocCursor::m_iter)
                                     && alignof(const_iterator) <= alignof(void*)>;
    int first(T_Key& indexr, VlAssocCursor&, std::false_type) const { return first(indexr); }
    int next(T_Key& indexr, VlAssocCursor&, std::false_type) const { return next(indexr); }
    int first(T_Key& indexr, VlAssocCursor& cursor, std::true_type) const {
        const const_iterator it = m_map.cbegin();
        if (it == m_map.cend()) return 0;
        indexr = it->first;
        cursorSet(cursor, it);
        return 1;
    }
    int next(T_Key& indexr, VlAssocCursor& cursor, std::true_type) const {
        const_iterator it;
        if (VL_LIKELY(cursor.m_arrayp == this && m_cursorSlot.holds(cursor))) {
            // Nothing invalidated the iterator, which is at indexr, since it was kept, so the
            // element after it is the one upper_bound(indexr) finds
            std::memcpy(&it, cursor.m_iter, sizeof(it));
            ++it;
        } else {
            it = m_map.upper_bound(indexr);
        }
        if (VL_UNLIKELY(it == m_map.cend())) return 0;
        indexr = it->first;
        cursorSet(cursor, it);
        return 1;
    }
    void cursorSet(VlAssocCursor& cursor, const_iterator it) const {
        cursor.m_arrayp = this;
        std::memcpy(cursor.m_iter, &it, sizeof(it));
        // Concurrent loops reading the array write it only as they take the slot over
        if (!m_cursorSlot.holds(cursor)) m_cursorSlot.set(cursor);
    }

public:
    // Return prev element. Verilog: function int prev(ref index)
    int prev(T_Key& indexr) const {
        auto it = m_map.lower_bound(indexr);
        if (VL_UNLIKELY(it == m_map.begin())) return 0;
        --it;
        indexr = it->first;
        return 1;
    }
    // Setting. Verilog: assoc[index] = v
    T_Value& atWrite(const T_Key& index) {
        const auto it = m_map.find(index);
        if (it == m_map.end()) {
            // Copies of the implicit default would share its events; an explicit one is merged
            if (VlIsEvent<T_Value>::value && !m_hasExplicitDefault) return m_map[index];
            std::pair<typename Map::iterator, bool> pit = m_map.emplace(index, atDefault());
            return pit.first->second;
        }
        return it->second;
    }
    // Accessing. Verilog: v = assoc[index]
    const T_Value& at(const T_Key& index) const {
        const auto it = m_map.find(index);
        if (it == m_map.end()) return atDefault();
        return it->second;
    }
    // Changing the state, not the value, of an element, e.g. an event's fired state: a missing
    // element is not created, its state is that of the default value read for it
    VL_ATTR_ALWINLINE T_Value& atState(const T_Key& index) {
        const auto it = m_map.find(index);
        if (it == m_map.end()) return atDefault();
        return it->second;
    }
    // Element passed to a ref argument
    VlRefPin<T_Value> atWriteRef(const T_Key& index) {
        return {m_refs, atWrite(index), &s_refOps};
    }
    // Element passed to a const ref argument; a missing element is not created, but passed
    // as a copy of the default value
    VlRefReadPin<T_Value> atRef(const T_Key& index) const {
        const auto it = m_map.find(index);
        if (it == m_map.end()) return {atDefault()};
        return {m_refs, const_cast<T_Value&>(it->second), &s_refOps};
    }
    // Warn that a missing element is passed as a copy, once for each source line 'site' of a
    // model, whose warnings given 'warnedp' holds, one bit each
    static void copyWarning(std::atomic<uint32_t>* warnedp, uint32_t site, const char* filenamep,
                            int linenum) VL_MT_SAFE {
        std::atomic<uint32_t>& word = warnedp[site / 32];
        const uint32_t bit = 1U << (site % 32);
        if (VL_LIKELY(word.load(std::memory_order_relaxed) & bit)) return;
        if (word.fetch_or(bit, std::memory_order_relaxed) & bit) return;
        Verilated::constRefCopyWarning(filenamep, linenum);
    }
    // Likewise, warning of a missing element
    VlRefReadPin<T_Value> atRef(const T_Key& index, std::atomic<uint32_t>* warnedp, uint32_t site,
                                const char* filenamep, int linenum) const {
        const auto it = m_map.find(index);
        if (VL_UNLIKELY(it == m_map.end())) {
            copyWarning(warnedp, site, filenamep, linenum);
            return {atDefault()};
        }
        return {m_refs, const_cast<T_Value&>(it->second), &s_refOps};
    }
    // Element an element passed to a const ref argument is selected from; likewise a missing
    // element is read as the default value, and warned of
    const T_Value& atRefFrom(const T_Key& index, std::atomic<uint32_t>* warnedp, uint32_t site,
                             const char* filenamep, int linenum) const {
        const auto it = m_map.find(index);
        if (VL_UNLIKELY(it == m_map.end())) {
            copyWarning(warnedp, site, filenamep, linenum);
            return atDefault();
        }
        return it->second;
    }

    // For save/restore
    const_iterator begin() const { return m_map.begin(); }
    const_iterator end() const { return m_map.end(); }

    // Methods
    VlQueue<T_Value> unique() const {
        VlQueue<T_Value> out;
        std::set<T_Value> saw;
        for (const auto& i : m_map) {
            if (vl_unique_nan(i.second)) {
                out.push_back(i.second);
            } else {
                const auto it = saw.find(i.second);
                if (it == saw.end()) {
                    saw.insert(it, i.second);
                    out.push_back(i.second);
                }
            }
        }
        return out;
    }
    template <typename T_Func>
    VlQueue<T_Value> unique(T_Func with_func) const {
        VlQueue<T_Value> out;
        using WithType = decltype(with_func(m_map.begin()->first, m_map.begin()->second));
        std::set<WithType> saw;
        for (const auto& i : m_map) {
            const auto i_mapped = with_func(i.first, i.second);
            if (vl_unique_nan(i_mapped)) {
                out.push_back(i.second);
            } else {
                const auto it = saw.find(i_mapped);
                if (it == saw.end()) {
                    saw.insert(it, i_mapped);
                    out.push_back(i.second);
                }
            }
        }
        return out;
    }
    VlQueue<T_Key> unique_index() const {
        VlQueue<T_Key> out;
        std::set<T_Value> saw;
        for (const auto& i : m_map) {
            if (vl_unique_nan(i.second)) {
                out.push_back(i.first);
            } else {
                const auto it = saw.find(i.second);
                if (it == saw.end()) {
                    saw.insert(it, i.second);
                    out.push_back(i.first);
                }
            }
        }
        return out;
    }
    template <typename T_Func>
    VlQueue<T_Key> unique_index(T_Func with_func) const {
        VlQueue<T_Key> out;
        using WithType = decltype(with_func(m_map.begin()->first, m_map.begin()->second));
        std::set<WithType> saw;
        for (const auto& i : m_map) {
            const auto i_mapped = with_func(i.first, i.second);
            if (vl_unique_nan(i_mapped)) {
                out.push_back(i.first);
            } else {
                const auto it = saw.find(i_mapped);
                if (it == saw.end()) {
                    saw.insert(it, i_mapped);
                    out.push_back(i.first);
                }
            }
        }
        return out;
    }
    template <typename T_Func>
    VlQueue<T_Value> find(T_Func with_func) const {
        VlQueue<T_Value> out;
        for (const auto& i : m_map)
            if (with_func(i.first, i.second)) out.push_back(i.second);
        return out;
    }
    template <typename T_Func>
    VlQueue<T_Key> find_index(T_Func with_func) const {
        VlQueue<T_Key> out;
        for (const auto& i : m_map)
            if (with_func(i.first, i.second)) out.push_back(i.first);
        return out;
    }
    template <typename T_Func>
    VlQueue<T_Value> find_first(T_Func with_func) const {
        const auto it
            = std::find_if(m_map.cbegin(), m_map.cend(), [=](const std::pair<T_Key, T_Value>& i) {
                  return with_func(i.first, i.second);
              });
        if (it == m_map.end()) return VlQueue<T_Value>{};
        return VlQueue<T_Value>{it->second};
    }
    template <typename T_Func>
    VlQueue<T_Key> find_first_index(T_Func with_func) const {
        const auto it
            = std::find_if(m_map.cbegin(), m_map.cend(), [=](const std::pair<T_Key, T_Value>& i) {
                  return with_func(i.first, i.second);
              });
        if (it == m_map.end()) return VlQueue<T_Key>{};
        return VlQueue<T_Key>{it->first};
    }
    template <typename T_Func>
    VlQueue<T_Value> find_last(T_Func with_func) const {
        const auto it = std::find_if(
            m_map.crbegin(), m_map.crend(),
            [=](const std::pair<T_Key, T_Value>& i) { return with_func(i.first, i.second); });
        if (it == m_map.rend()) return VlQueue<T_Value>{};
        return VlQueue<T_Value>{it->second};
    }
    template <typename T_Func>
    VlQueue<T_Key> find_last_index(T_Func with_func) const {
        const auto it = std::find_if(
            m_map.crbegin(), m_map.crend(),
            [=](const std::pair<T_Key, T_Value>& i) { return with_func(i.first, i.second); });
        if (it == m_map.rend()) return VlQueue<T_Key>{};
        return VlQueue<T_Key>{it->first};
    }
    // Map method (IEEE 1800-2023 7.12.5)
    template <typename T_Func>
    VlQueue<WithFuncReturnType<T_Func>> map(T_Func with_func) const {
        VlQueue<WithFuncReturnType<T_Func>> out;
        for (const auto& i : m_map) out.push_back(with_func(i.first, i.second));
        return out;
    }
    // Methods of a 'with_func' that may change the array, see vl_with_each_assoc()
    template <typename T_Func>
    VlQueue<T_Value> unique(VlWithMayChange<T_Func> with_func) const {
        VlQueue<T_Value> out;
        std::set<WithFuncReturnType<T_Func>> saw;
        vl_with_each_assoc(m_map, false, [&](const T_Key& key, const T_Value& value) {
            const auto mapped = with_func(key, value);
            if (vl_unique_nan(mapped) || saw.insert(mapped).second) out.push_back(value);
            return false;
        });
        return out;
    }
    template <typename T_Func>
    VlQueue<T_Key> unique_index(VlWithMayChange<T_Func> with_func) const {
        VlQueue<T_Key> out;
        std::set<WithFuncReturnType<T_Func>> saw;
        vl_with_each_assoc(m_map, false, [&](const T_Key& key, const T_Value& value) {
            const auto mapped = with_func(key, value);
            if (vl_unique_nan(mapped) || saw.insert(mapped).second) out.push_back(key);
            return false;
        });
        return out;
    }
    template <typename T_Func>
    VlQueue<T_Value> find(VlWithMayChange<T_Func> with_func) const {
        return findChanging(with_func, false, false);
    }
    template <typename T_Func>
    VlQueue<T_Key> find_index(VlWithMayChange<T_Func> with_func) const {
        return findIndexChanging(with_func, false, false);
    }
    template <typename T_Func>
    VlQueue<T_Value> find_first(VlWithMayChange<T_Func> with_func) const {
        return findChanging(with_func, true, false);
    }
    template <typename T_Func>
    VlQueue<T_Key> find_first_index(VlWithMayChange<T_Func> with_func) const {
        return findIndexChanging(with_func, true, false);
    }
    template <typename T_Func>
    VlQueue<T_Value> find_last(VlWithMayChange<T_Func> with_func) const {
        return findChanging(with_func, true, true);
    }
    template <typename T_Func>
    VlQueue<T_Key> find_last_index(VlWithMayChange<T_Func> with_func) const {
        return findIndexChanging(with_func, true, true);
    }
    // The elements (or the first or last one) for which 'with_func' is true
    template <typename T_Func>
    VlQueue<T_Value> findChanging(VlWithMayChange<T_Func> with_func, bool one, bool last) const {
        VlQueue<T_Value> out;
        vl_with_each_assoc(m_map, last, [&](const T_Key& key, const T_Value& value) {
            if (!with_func(key, value)) return false;
            out.push_back(value);
            return one;
        });
        return out;
    }
    template <typename T_Func>
    VlQueue<T_Key> findIndexChanging(VlWithMayChange<T_Func> with_func, bool one,
                                     bool last) const {
        VlQueue<T_Key> out;
        vl_with_each_assoc(m_map, last, [&](const T_Key& key, const T_Value& value) {
            if (!with_func(key, value)) return false;
            out.push_back(key);
            return one;
        });
        return out;
    }
    template <typename T_Func>
    VlQueue<WithFuncReturnType<T_Func>> map(VlWithMayChange<T_Func> with_func) const {
        VlQueue<WithFuncReturnType<T_Func>> out;
        vl_with_each_assoc(m_map, false, [&](const T_Key& key, const T_Value& value) {
            out.push_back(with_func(key, value));
            return false;
        });
        return out;
    }
    // Min and max, evaluating 'with_func' once for each element; none if it removed the one found
    template <typename T_Func>
    VlQueue<T_Value> min(VlWithMayChange<T_Func> with_func) const {
        return extremeChanging(with_func, false);
    }
    template <typename T_Func>
    VlQueue<T_Value> max(VlWithMayChange<T_Func> with_func) const {
        return extremeChanging(with_func, true);
    }
    template <typename T_Func>
    VlQueue<T_Value> extremeChanging(VlWithMayChange<T_Func> with_func, bool largest) const {
        bool found = false;
        T_Key bestKey{};
        WithFuncReturnType<T_Func> bestValue{};
        vl_with_each_assoc(m_map, false, [&](const T_Key& key, const T_Value& item) {
            const auto value = with_func(key, item);
            if (!found || (largest ? bestValue < value : value < bestValue)) {
                found = true;
                bestKey = key;
                bestValue = value;
            }
            return false;
        });
        const auto it = found ? m_map.find(bestKey) : m_map.end();
        if (it == m_map.end()) return VlQueue<T_Value>{};
        return VlQueue<T_Value>{it->second};
    }
    // A reduction with 'op' of the values of 'with_func', from 'init'
    template <typename T_Func, typename T_Op>
    WithFuncReturnType<T_Func> reduceChanging(VlWithMayChange<T_Func> with_func,
                                              WithFuncReturnType<T_Func> init, T_Op op) const {
        vl_with_each_assoc(m_map, false, [&](const T_Key& key, const T_Value& value) {
            op(init, with_func(key, value));
            return false;
        });
        return init;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_sum(VlWithMayChange<T_Func> with_func) const {
        using R = WithFuncReturnType<T_Func>;
        return reduceChanging(with_func, R{}, [](R& out, const R& v) { out += v; });
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_product(VlWithMayChange<T_Func> with_func) const {
        using R = WithFuncReturnType<T_Func>;
        if (m_map.empty()) return R{};  // The big three do it this way
        return reduceChanging(with_func, R{1}, [](R& out, const R& v) { out *= v; });
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_and(VlWithMayChange<T_Func> with_func) const {
        using R = WithFuncReturnType<T_Func>;
        if (m_map.empty()) return R{};  // The big three do it this way
        return reduceChanging(with_func, ~R{}, [](R& out, const R& v) { out &= v; });
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_or(VlWithMayChange<T_Func> with_func) const {
        using R = WithFuncReturnType<T_Func>;
        return reduceChanging(with_func, R{}, [](R& out, const R& v) { out |= v; });
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_xor(VlWithMayChange<T_Func> with_func) const {
        using R = WithFuncReturnType<T_Func>;
        return reduceChanging(with_func, R{}, [](R& out, const R& v) { out ^= v; });
    }

    // Reduction operators
    VlQueue<T_Value> min() const {
        if (m_map.empty()) return VlQueue<T_Value>();
        const auto it = std::min_element(
            m_map.cbegin(), m_map.cend(),
            [](const std::pair<T_Key, T_Value>& a, const std::pair<T_Key, T_Value>& b) {
                return a.second < b.second;
            });
        return VlQueue<T_Value>{it->second};
    }
    template <typename T_Func>
    VlQueue<T_Value> min(T_Func with_func) const {
        if (m_map.empty()) return VlQueue<T_Value>();
        const auto it = std::min_element(
            m_map.cbegin(), m_map.cend(),
            [&with_func](const std::pair<T_Key, T_Value>& a, const std::pair<T_Key, T_Value>& b) {
                return with_func(a.first, a.second) < with_func(b.first, b.second);
            });
        return VlQueue<T_Value>{it->second};
    }
    VlQueue<T_Value> max() const {
        if (m_map.empty()) return VlQueue<T_Value>();
        const auto it = std::max_element(
            m_map.cbegin(), m_map.cend(),
            [](const std::pair<T_Key, T_Value>& a, const std::pair<T_Key, T_Value>& b) {
                return a.second < b.second;
            });
        return VlQueue<T_Value>{it->second};
    }
    template <typename T_Func>
    VlQueue<T_Value> max(T_Func with_func) const {
        if (m_map.empty()) return VlQueue<T_Value>();
        const auto it = std::max_element(
            m_map.cbegin(), m_map.cend(),
            [&with_func](const std::pair<T_Key, T_Value>& a, const std::pair<T_Key, T_Value>& b) {
                return with_func(a.first, a.second) < with_func(b.first, b.second);
            });
        return VlQueue<T_Value>{it->second};
    }

    T_Value r_sum() const {
        T_Value out = T_Value{};
        for (const auto& i : m_map) out += i.second;
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_sum(T_Func with_func) const {
        WithFuncReturnType<T_Func> out = WithFuncReturnType<T_Func>{};
        for (const auto& i : m_map) out += with_func(i.first, i.second);
        return out;
    }
    T_Value r_product() const {
        // The big three return 0 when assoc array is empty
        if (m_map.empty()) return T_Value{};
        T_Value out = T_Value{1};
        for (const auto& i : m_map) vl_array_mul(out, i.second);
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_product(T_Func with_func) const {
        if (m_map.empty()) return WithFuncReturnType<T_Func>{};  // The big three do it this way
        WithFuncReturnType<T_Func> out = WithFuncReturnType<T_Func>{1};
        for (const auto& i : m_map) vl_array_mul(out, with_func(i.first, i.second));
        return out;
    }
    T_Value r_and() const {
        // The big three return 0 when assoc array is empty
        if (m_map.empty()) return T_Value{};
        T_Value out = m_map.cbegin()->second;
        for (const auto& i : m_map) out &= i.second;
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_and(T_Func with_func) const {
        if (m_map.empty()) return WithFuncReturnType<T_Func>{};  // The big three do it this way
        WithFuncReturnType<T_Func> out = ~WithFuncReturnType<T_Func>{};
        for (const auto& i : m_map) out &= with_func(i.first, i.second);
        return out;
    }
    T_Value r_or() const {
        T_Value out = T_Value{};
        for (const auto& i : m_map) out |= i.second;
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_or(T_Func with_func) const {
        WithFuncReturnType<T_Func> out = WithFuncReturnType<T_Func>{};
        for (const auto& i : m_map) out |= with_func(i.first, i.second);
        return out;
    }
    T_Value r_xor() const {
        T_Value out = T_Value{};
        for (const auto& i : m_map) out ^= i.second;
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_xor(T_Func with_func) const {
        WithFuncReturnType<T_Func> out = WithFuncReturnType<T_Func>{};
        for (const auto& i : m_map) out ^= with_func(i.first, i.second);
        return out;
    }

    // Dumping. Verilog: str = $sformatf("%p", assoc)
    std::string to_string() const {
        return to_string([](const T_Value& value) { return VL_TO_STRING(value); });
    }
    // Dumping, converting each value with valueToString
    template <typename T_Func>
    std::string to_string(T_Func valueToString) const {
        if (m_map.empty()) return "'{}";  // No trailing space
        std::string out = "'{";
        std::string comma;
        for (const auto& i : m_map) {
            out += comma + VL_TO_STRING(i.first) + ":" + valueToString(i.second);
            comma = ", ";
        }
        // Default not printed - maybe random init data
        return out + "}";
    }
};

template <typename T_Key, typename T_Value, typename T_KeyLess>
struct VlHasDefault<VlAssocArray<T_Key, T_Value, T_KeyLess>> : std::true_type {};
template <typename T_Key, typename T_Value, typename T_KeyLess>
inline void vlAdoptDefault(VlAssocArray<T_Key, T_Value, T_KeyLess>& elem,
                           const VlAssocArray<T_Key, T_Value, T_KeyLess>& dflt) {
    elem.adoptDefault(dflt);
}

template <typename T_Key, typename T_Value, typename T_KeyLess>
std::string VL_TO_STRING(const VlAssocArray<T_Key, T_Value, T_KeyLess>& obj) {
    return obj.to_string();
}

template <typename T_Key, typename T_Value, typename T_KeyLess>
struct VlContainsCustomStruct<VlAssocArray<T_Key, T_Value, T_KeyLess>>
    : VlContainsCustomStruct<T_Value> {};

template <typename T_Key, typename T_Value, typename T_KeyLess>
void VL_READMEM_N(bool hex, int bits, const std::string& filename,
                  VlAssocArray<T_Key, T_Value, T_KeyLess>& obj, QData start,
                  QData end) VL_MT_SAFE {
    VlReadMem rmem{hex, bits, filename, start, end};
    if (VL_UNLIKELY(!rmem.isOpen())) return;
    while (true) {
        QData addr;
        std::string data;
        if (rmem.get(addr /*ref*/, data /*ref*/)) {
            rmem.setData(&(obj.atWrite(addr)), data);
        } else {
            break;
        }
    }
}

template <typename T_Key, typename T_Value, typename T_KeyLess>
void VL_WRITEMEM_N(bool hex, int bits, const std::string& filename,
                   const VlAssocArray<T_Key, T_Value, T_KeyLess>& obj, QData start,
                   QData end) VL_MT_SAFE {
    VlWriteMem wmem{hex, bits, filename, start, end};
    if (VL_UNLIKELY(!wmem.isOpen())) return;
    const QData lo = std::min(start, end);
    const QData hi = std::max(start, end);
    const auto printIfInRange
        = [&](const typename VlAssocArray<T_Key, T_Value, T_KeyLess>::const_iterator& it) {
              const QData addr = it->first;
              if (addr >= lo && addr <= hi) wmem.print(addr, true, &(it->second));
          };
    if (start > end) {
        for (auto it = obj.end(); it != obj.begin();) printIfInRange(--it);
    } else {
        for (auto it = obj.begin(); it != obj.end();) printIfInRange(it++);
    }
}

template <typename T_Value, size_t N_MaxSize>
void VL_READMEM_N(bool hex, int bits, const std::string& filename,
                  VlQueue<T_Value, N_MaxSize>& obj, QData start, QData end) VL_MT_SAFE {
    VlReadMem rmem{hex, bits, filename, start, end};
    if (VL_UNLIKELY(!rmem.isOpen())) return;
    while (true) {
        QData addr;
        std::string data;
        if (!rmem.get(addr /*ref*/, data /*ref*/)) break;
        // Addresses beyond the array are ignored (checked here, as atWrite's index is 32 bits)
        if (addr >= obj.size()) continue;
        rmem.setData(&obj.atWrite(addr), data);
    }
}

template <typename T_Value, size_t N_MaxSize>
void VL_WRITEMEM_N(bool hex, int bits, const std::string& filename,
                   const VlQueue<T_Value, N_MaxSize>& obj, QData start, QData end) VL_MT_SAFE {
    const QData depth = obj.size();
    const bool descending = start > end;  // IEEE 1800-2023 21.4
    start = std::min(start, depth - 1);
    end = std::min(end, depth - 1);
    VlWriteMem wmem{hex, bits, filename, start, end};
    if (VL_UNLIKELY(!wmem.isOpen())) return;
    if (VL_UNLIKELY(!depth)) return;
    const QData count = (descending ? start - end : end - start) + 1;
    for (QData i = 0; i < count; ++i) {
        const QData addr = descending ? start - i : start + i;
        wmem.print(addr, false, &obj.at(addr));
    }
}

//===================================================================
/// Verilog unpacked array container
/// For when a standard C++[] array is not sufficient, e.g. an
/// array under a queue, or methods operating on the array.
///
/// A 'struct' as we want this to be an aggregate type that allows
/// static aggregate initialization. Consider data members private.
///
/// This class may get exposed to a Verilated Model's top I/O, if the top
/// IO has an unpacked array.

template <typename T_Value, std::size_t N_Depth>
class VlUnpacked final {
    // TYPES
    using T_Key = IData;  // Index type, for uniformity with other containers
    using Unpacked = T_Value[N_Depth];

public:
    template <typename T_Func>
    using WithFuncReturnType = decltype(std::declval<T_Func>()(0, std::declval<T_Value>()));

    // MEMBERS
    // This should be the only data member, otherwise generated static initializers need updating
    Unpacked m_storage;  // Contents of the unpacked array

    // CONSTRUCTORS
    // Default constructors and destructor are used. Note however that C++20 requires that
    // aggregate types do not have a user declared constructor, not even an explicitly defaulted
    // one.

    // OPERATOR METHODS
    // Default copy assignment operators are used.

    // METHODS
    // Raw access
    T_Value* data() { return &m_storage[0]; }
    constexpr const T_Value* data() const { return &m_storage[0]; }

    constexpr std::size_t size() const { return N_Depth; }

    // Runtime slice v[loIdx +: N_Out], loIdx being an index into m_storage
    template <std::size_t N_Out>
    VlUnpacked<T_Value, N_Out> slice(int32_t loIdx) const {
        VlUnpacked<T_Value, N_Out> out;
        for (std::size_t i = 0; i < N_Out; ++i) out.m_storage[i] = m_storage[loIdx + i];
        return out;
    }

    // Runtime slice as an assignment target, v[loIdx +: N_Out] = ...
    template <std::size_t N_Out>
    VlUnpackedSliceRef<T_Value, N_Out> sliceRef(int32_t loIdx) {
        return VlUnpackedSliceRef<T_Value, N_Out>{&m_storage[loIdx]};
    }

    void fill(const T_Value& value) {
        std::fill(std::begin(m_storage), std::end(m_storage), value);
    }

    // To fit C++14
    template <std::size_t N_CurrentDimension = 0, typename U = T_Value>
    int find_length(int dimension, std::false_type) const {
        return size();
    }

    template <std::size_t N_CurrentDimension = 0, typename U = T_Value>
    int find_length(int dimension, std::true_type) const {
        if (dimension == N_CurrentDimension) return size();
        return m_storage[0].template find_length<N_CurrentDimension + 1>(dimension);
    }

    template <std::size_t N_CurrentDimension = 0>
    int find_length(int dimension) const {
        return find_length<N_CurrentDimension>(dimension, std::is_class<T_Value>{});
    }

    template <std::size_t N_CurrentDimension = 0, typename U = T_Value>
    auto& find_element(const std::vector<size_t>& indices, std::false_type) {
        return m_storage[indices[N_CurrentDimension]];
    }

    template <std::size_t N_CurrentDimension = 0, typename U = T_Value>
    auto& find_element(const std::vector<size_t>& indices, std::true_type) {
        return m_storage[indices[N_CurrentDimension]]
            .template find_element<N_CurrentDimension + 1>(indices);
    }

    template <std::size_t N_CurrentDimension = 0>
    auto& find_element(const std::vector<size_t>& indices) {
        return find_element<N_CurrentDimension>(indices, std::is_class<T_Value>{});
    }

    T_Value& operator[](size_t index) { return m_storage[index]; }
    constexpr const T_Value& operator[](size_t index) const { return m_storage[index]; }

    // *this != that, which might be used for change detection/trigger computation, but avoid
    // operator overloading in VlUnpacked for safety in other contexts.
    bool neq(const VlUnpacked<T_Value, N_Depth>& that) const { return neq(*this, that); }
    // Similar to 'neq' above, *this = that used for change detection
    void assign(const VlUnpacked<T_Value, N_Depth>& that) { *this = that; }
    // Assign the elements of src to those from offset that the array has, as a stream target
    // 'with [...]' is unpacked into (IEEE 1800-2023 11.4.14.4)
    template <std::size_t N_MaxSize>
    void assignFromClip(int32_t offset, const VlQueue<T_Value, N_MaxSize>& src) {
        for (int32_t i = 0; i < src.size(); ++i) {
            const int64_t index = static_cast<int64_t>(offset) + i;
            if (index >= 0 && index < static_cast<int64_t>(N_Depth)) m_storage[index] = src.at(i);
        }
    }
    bool operator==(const VlUnpacked<T_Value, N_Depth>& that) const { return !neq(that); }
    bool operator!=(const VlUnpacked<T_Value, N_Depth>& that) const { return neq(that); }
    // interface to C style arrays (used in ports), see issue #5125
    bool neq(const T_Value that[N_Depth]) const { return neq(*this, that); }
    void assign(const T_Value that[N_Depth]) { std::copy_n(that, N_Depth, m_storage); }
    void operator=(const T_Value that[N_Depth]) { assign(that); }
    // Lexicographic, a strict weak ordering consistent with operator==
    bool operator<(const VlUnpacked<T_Value, N_Depth>& that) const {
        return std::lexicographical_compare(std::begin(m_storage), std::end(m_storage),
                                            std::begin(that.m_storage), std::end(that.m_storage));
    }

    // inside (set membership operator)
    bool inside(const T_Value& value) const {
        return std::find(std::begin(m_storage), std::end(m_storage), value) != std::end(m_storage);
    }

    void sort() { std::sort(std::begin(m_storage), std::end(m_storage)); }
    template <typename T_Func>
    void sort(T_Func with_func) {
        // with_func returns arbitrary type to use for the sort comparison
        std::sort(std::begin(m_storage), std::end(m_storage),
                  [=](const T_Value& a, const T_Value& b) {
                      // index number is meaningless with sort, as it changes
                      return with_func(0, a) < with_func(0, b);
                  });
    }
    // std::rbegin/std::rend not available until C++14
    // Descending order compares with < and the operands swapped, as wide values have no >
    void rsort() {
        std::sort(std::begin(m_storage), std::end(m_storage),
                  [](const T_Value& a, const T_Value& b) { return b < a; });
    }
    template <typename T_Func>
    void rsort(T_Func with_func) {
        // with_func returns arbitrary type to use for the sort comparison
        std::sort(std::begin(m_storage), std::end(m_storage),
                  [=](const T_Value& a, const T_Value& b) {
                      // index number is meaningless with sort, as it changes
                      return with_func(0, b) < with_func(0, a);
                  });
    }
    void reverse() { std::reverse(std::begin(m_storage), std::end(m_storage)); }
    void shuffle() { std::shuffle(std::begin(m_storage), std::end(m_storage), VlURNG{}); }
    VlQueue<T_Value> unique() const {
        VlQueue<T_Value> out;
        std::set<T_Value> saw;
        for (const auto& i : m_storage) {
            if (vl_unique_nan(i)) {
                out.push_back(i);
            } else {
                const auto it = saw.find(i);
                if (it == saw.end()) {
                    saw.insert(it, i);
                    out.push_back(i);
                }
            }
        }
        return out;
    }
    template <typename T_Func>
    VlQueue<T_Value> unique(T_Func with_func) const {
        VlQueue<T_Value> out;
        IData index = 0;
        std::set<decltype(with_func(0, m_storage[0]))> saw;
        for (const auto& i : m_storage) {
            const auto i_mapped = with_func(index++, i);
            if (vl_unique_nan(i_mapped)) {
                out.push_back(i);
            } else {
                const auto it = saw.find(i_mapped);
                if (it == saw.end()) {
                    saw.insert(it, i_mapped);
                    out.push_back(i);
                }
            }
        }
        return out;
    }
    VlQueue<T_Key> unique_index() const {
        VlQueue<T_Key> out;
        IData index = 0;
        std::set<T_Value> saw;
        for (const auto& i : m_storage) {
            if (vl_unique_nan(i)) {
                out.push_back(index);
            } else {
                const auto it = saw.find(i);
                if (it == saw.end()) {
                    saw.insert(it, i);
                    out.push_back(index);
                }
            }
            ++index;
        }
        return out;
    }
    template <typename T_Func>
    VlQueue<T_Key> unique_index(T_Func with_func) const {
        VlQueue<T_Key> out;
        IData index = 0;
        std::set<decltype(with_func(0, m_storage[0]))> saw;
        for (const auto& i : m_storage) {
            const auto i_mapped = with_func(index, i);
            if (vl_unique_nan(i_mapped)) {
                out.push_back(index);
            } else {
                const auto it = saw.find(i_mapped);
                if (it == saw.end()) {
                    saw.insert(it, i_mapped);
                    out.push_back(index);
                }
            }
            ++index;
        }
        return out;
    }
    template <typename T_Func>
    VlQueue<T_Value> find(T_Func with_func) const {
        VlQueue<T_Value> out;
        IData index = 0;
        for (const auto& i : m_storage) {
            if (with_func(index, i)) out.push_back(i);
            ++index;
        }
        return out;
    }
    template <typename T_Func>
    VlQueue<T_Key> find_index(T_Func with_func) const {
        VlQueue<T_Key> out;
        IData index = 0;
        for (const auto& i : m_storage) {
            if (with_func(index, i)) out.push_back(index);
            ++index;
        }
        return out;
    }
    template <typename T_Func>
    VlQueue<T_Value> find_first(T_Func with_func) const {
        // Can't use std::find_if as need index number
        IData index = 0;
        for (const auto& i : m_storage) {
            if (with_func(index, i)) return VlQueue<T_Value>{i};
            ++index;
        }
        return VlQueue<T_Value>{};
    }
    template <typename T_Func>
    VlQueue<T_Key> find_first_index(T_Func with_func) const {
        IData index = 0;
        for (const auto& i : m_storage) {
            if (with_func(index, i)) return VlQueue<IData>{index};
            ++index;
        }
        return VlQueue<T_Key>{};
    }
    template <typename T_Func>
    VlQueue<T_Value> find_last(T_Func with_func) const {
        for (int i = N_Depth - 1; i >= 0; i--) {
            if (with_func(i, m_storage[i])) return VlQueue<T_Value>{m_storage[i]};
        }
        return VlQueue<T_Value>{};
    }
    template <typename T_Func>
    VlQueue<T_Key> find_last_index(T_Func with_func) const {
        for (int i = N_Depth - 1; i >= 0; i--) {
            if (with_func(i, m_storage[i])) return VlQueue<IData>{i};
        }
        return VlQueue<T_Key>{};
    }
    // Map method (IEEE 1800-2023 7.12.5)
    template <typename T_Func>
    VlQueue<WithFuncReturnType<T_Func>> map(T_Func with_func) const {
        VlQueue<WithFuncReturnType<T_Func>> out;
        for (IData i = 0; i < N_Depth; ++i) out.push_back(with_func(i, m_storage[i]));
        return out;
    }

    // Reduction operators
    VlQueue<T_Value> min() const {
        const auto it = std::min_element(std::begin(m_storage), std::end(m_storage));
        return VlQueue<T_Value>{*it};
    }
    template <typename T_Func>
    VlQueue<T_Value> min(T_Func with_func) const {
        return VlQueue<T_Value>{
            m_storage[vl_with_extreme_index(m_storage, N_Depth, with_func, false)]};
    }
    VlQueue<T_Value> max() const {
        const auto it = std::max_element(std::begin(m_storage), std::end(m_storage));
        return VlQueue<T_Value>{*it};
    }
    template <typename T_Func>
    VlQueue<T_Value> max(T_Func with_func) const {
        return VlQueue<T_Value>{
            m_storage[vl_with_extreme_index(m_storage, N_Depth, with_func, true)]};
    }

    T_Value r_sum() const {
        T_Value out{};  // Type must have assignment operator
        for (const auto& i : m_storage) out += i;
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_sum(T_Func with_func) const {
        WithFuncReturnType<T_Func> out
            = WithFuncReturnType<T_Func>{};  // Type must have assignment operator
        for (IData i = 0; i < N_Depth; ++i) out += with_func(i, m_storage[i]);
        return out;
    }
    T_Value r_product() const {
        T_Value out = T_Value{1};
        for (const auto& i : m_storage) out *= i;
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_product(T_Func with_func) const {
        WithFuncReturnType<T_Func> out = WithFuncReturnType<T_Func>{1};
        for (IData i = 0; i < N_Depth; ++i) vl_array_mul(out, with_func(i, m_storage[i]));
        return out;
    }
    T_Value r_and() const {
        if (m_storage.empty()) return T_Value{};  // The big three do it this way
        T_Value out = ~T_Value{};
        for (const auto& i : m_storage) out &= i;
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_and(T_Func with_func) const {
        WithFuncReturnType<T_Func> out = ~WithFuncReturnType<T_Func>{};
        for (IData i = 0; i < N_Depth; ++i) out &= with_func(i, m_storage[i]);
        return out;
    }
    T_Value r_or() const {
        T_Value out = T_Value{};
        for (const auto& i : m_storage) out |= i;
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_or(T_Func with_func) const {
        WithFuncReturnType<T_Func> out = WithFuncReturnType<T_Func>{};
        for (IData i = 0; i < N_Depth; ++i) out |= with_func(i, m_storage[i]);
        return out;
    }
    T_Value r_xor() const {
        T_Value out = T_Value{};
        for (const auto& i : m_storage) out ^= i;
        return out;
    }
    template <typename T_Func>
    WithFuncReturnType<T_Func> r_xor(T_Func with_func) const {
        WithFuncReturnType<T_Func> out = WithFuncReturnType<T_Func>{};
        for (IData i = 0; i < N_Depth; ++i) out ^= with_func(i, m_storage[i]);
        return out;
    }

    // Dumping. Verilog: str = $sformatf("%p", assoc)
    std::string to_string() const {
        return to_string([](const T_Value& value) { return VL_TO_STRING(value); });
    }
    // Dumping, converting each element with elemToString
    template <typename T_Func>
    std::string to_string(T_Func elemToString) const {
        std::string out = "'{";
        std::string comma;
        for (int i = 0; i < N_Depth; ++i) {
            out += comma + elemToString(m_storage[i]);
            comma = ", ";
        }
        return out + "}";
    }

private:
    template <typename T_Val, std::size_t N_Dep>
    static bool neq(const VlUnpacked<T_Val, N_Dep>& a, const VlUnpacked<T_Val, N_Dep>& b) {
        for (size_t i = 0; i < N_Dep; ++i) {
            // Recursive 'neq', in case T_Val is also a VlUnpacked<_, _>
            if (neq(a.m_storage[i], b.m_storage[i])) return true;
        }
        return false;
    }

    template <typename T_Val, std::size_t N_Dep>
    static bool neq(const VlUnpacked<T_Val, N_Dep>& a, const T_Val b[N_Dep]) {
        for (size_t i = 0; i < N_Dep; ++i) {
            // Recursive 'neq', in case T_Val is also a VlUnpacked<_, _>
            if (neq(a.m_storage[i], b[i])) return true;
        }
        return false;
    }

    template <typename T_Other>  //
    static bool neq(const T_Other& a, const T_Other& b) {
        // Base case (T_Other is not VlUnpacked<_, _>), fall back on !=
        return a != b;
    }
};

//===================================================================
// Target of an assignment to a slice of an unpacked array

template <typename T_Value, std::size_t N_Depth>
class VlUnpackedSliceRef final {
    T_Value* const m_datap;  // First element of the slice

public:
    explicit VlUnpackedSliceRef(T_Value* datap)
        : m_datap{datap} {}
    void operator=(const VlUnpacked<T_Value, N_Depth>& src) const {
        for (std::size_t i = 0; i < N_Depth; ++i) m_datap[i] = src.m_storage[i];
    }
};

// Trait to detect VlUnpacked types
template <typename T>
struct IsVlUnpacked : std::false_type {};
template <typename T, std::size_t N>
struct IsVlUnpacked<VlUnpacked<T, N>> : std::true_type {};

template <typename T_Value, std::size_t N_Depth>
std::string VL_TO_STRING(const VlUnpacked<T_Value, N_Depth>& obj) {
    return obj.to_string();
}

template <typename T_Value, std::size_t N_Depth>
struct VlContainsCustomStruct<VlUnpacked<T_Value, N_Depth>> : VlContainsCustomStruct<T_Value> {};

// An unpacked array of containers gives each its default
template <typename T_Value, std::size_t N_Depth>
struct VlHasDefault<VlUnpacked<T_Value, N_Depth>> : VlHasDefault<T_Value> {};
template <typename T_Value, std::size_t N_Depth>
inline void vlAdoptDefault(VlUnpacked<T_Value, N_Depth>& elem,
                           const VlUnpacked<T_Value, N_Depth>& dflt) {
    if (!VlHasDefault<T_Value>::value) return;
    for (std::size_t i = 0; i < N_Depth; ++i) vlAdoptDefault(elem[i], dflt[i]);
}

template <typename T_Key, typename T_Value, typename T_KeyLess>
const typename VlAssocArray<T_Key, T_Value, T_KeyLess>::RefOps
    VlAssocArray<T_Key, T_Value, T_KeyLess>::s_refOps
    = {&refOutdate, &refErase};

template <typename T_Value>
const typename VlQueue<T_Value, 0>::RefOps VlQueue<T_Value, 0>::s_refOps
    = {&refOutdate, &refPush, &refPop, &refErase, &refInsert, &refResize};

template <typename T_Value>
template <typename T_UnpackedValue, std::size_t N_UnpackedDepth>
VL_ATTR_NOINLINE void
VlQueue<T_Value, 0>::renew_copy(size_t size,
                                const VlUnpacked<T_UnpackedValue, N_UnpackedDepth>& rhs) {
    clear();
    if (size == 0) return;
    resize(size);
    for (size_t i = 0; i < std::min(size, N_UnpackedDepth); ++i) { m_deque[i] = rhs.m_storage[i]; }
}

//===================================================================
// VlAssertAttempts holds the attempts in flight of a concurrent assertion, in attempt groups
// of the attempts in one state (internal use only: generated code calls it, see V3AssertNfa).
// The state of an attempt is the set of threads of its antecedent automaton, whether that
// matched, and the set of threads of each obligation of its consequent automaton started by an
// antecedent match. Attempts of one state evolve alike, so a group keeps their count.

class VlAssertAttempts final {
public:
    // Most groups, and most obligations of a group, kept apart; beyond them, groups or
    // obligations are merged, which commit() reports, and from then on all attempts are one
    // group, see stepMerged
    static constexpr size_t MAX_GROUPS = 256;
    static constexpr size_t MAX_OBLIGATIONS = 64;
    // Most states of an automaton, a bit of a word of the threads each
    static constexpr size_t MAX_STATES = 64;

private:
    // TYPES
    struct Group final {
        QData m_count;  // Attempts in this state
        QData m_antecedent;  // Threads of the antecedent
        uint32_t m_first;  // First obligation, in the threads of the obligations
        uint32_t m_obligations;  // Number of obligations, of ascending threads
        bool m_matched;  // The antecedent matched
        // Of the attempts, those started with the fail action off, which an action control
        // applies to from their start (IEEE 1800-2023 20.11)
        QData m_failOffCount;
    };
    // The transitions of the automata on one tick
    struct Tick final {
        QData m_succps[2][MAX_STATES];  // Threads each state reaches, of each automaton
        QData m_finals[2];  // States ending a match, of the antecedent and the consequent
        QData m_consequentStart;  // Threads of a new obligation
        bool m_negated;  // The consequent is negated
        bool m_matches;  // Each match counts, of a cover sequence, see VL_ATTEMPTS_MATCHES
        QData m_accepts;  // Consequent states an accept_on accepts on, see VL_ATTEMPTS_ACCEPT
        bool m_accepting;  // Nonvacuous only by a match, see VL_ATTEMPTS_ACCEPTS
    };
    // MEMBERS
    std::vector<Group> m_groups;  // Groups in ascending order of their state
    std::vector<QData> m_threads;  // Threads of each obligation of the groups
    std::vector<Group> m_newGroups;  // Groups of a step before merging
    std::vector<QData> m_newThreads;  // Obligations of m_newGroups
    std::vector<uint32_t> m_order;  // m_newGroups in ascending order of their state
    IData m_fails = 0;  // Attempts failing on the last step
    IData m_passes = 0;  // Attempts passing on the last step
    IData m_nonvacuousPasses = 0;  // Of those, the nonvacuous ones
    bool m_overflow = false;  // The last step merged attempts of different states
    bool m_warned = false;  // Some step committed merged attempts of different states, so the
                            // attempts are stepped as one group from then on
    uint64_t m_commits = 0;  // Commits changing the groups, so a step is not repeated
    // Inputs of the last step, whose result this holds
    const VlAssertAttempts* m_stepCurp = nullptr;
    uint64_t m_stepCommits = 0;
    QData m_stepAtoms = 0;
    bool m_stepStart = false;
    bool m_stepKeep = false;
    bool m_stepFailOn = false;
    Tick m_tick{};  // Transitions on the atoms of the last step
    QData m_tickAtoms = 0;  // Atoms of m_tick
    const QData* m_tickTablep = nullptr;  // Table of m_tick, if any

    // METHODS
    void stepTable(const VlAssertAttempts& cur, const QData* tablep, QData atoms, bool start,
                   bool keep, bool failOn);
    void stepGroup(const Tick& tick, const Group& from, const QData* obligationsp);
    void stepMerged(const Tick& tick, const VlAssertAttempts& cur, QData antecedentStart,
                    bool start, bool keep);
    void addObligation(Group& groupr, QData threads);
    bool lessState(const Group& a, const Group& b) const;
    bool sameState(const Group& a, const Group& b) const;
    void mergeGroups();
    void mergeOverLimit();
    bool sameGroups(const VlAssertAttempts& other) const;
    friend VerilatedSerialize& operator<<(VerilatedSerialize& os, const VlAssertAttempts& rhs);
    friend VerilatedDeserialize& operator>>(VerilatedDeserialize& os, VlAssertAttempts& rhs);

public:
    // Set this to the attempts of cur after one tick, where the atom bits of the guards hold as
    // in atoms. The table holds the automata, see V3AssertNfa. A new attempt starts if start,
    // with the fail action on if failOn, the attempts of cur continue if keep.
    template <std::size_t N_Depth>
    void step(const VlAssertAttempts& cur, const VlUnpacked<QData, N_Depth>& table, QData atoms,
              bool start, bool keep, bool failOn) {
        stepTable(cur, table.data(), atoms, start, keep, failOn);
    }
    // Set this to the attempts of cur after a tick on which an abort ends every attempt in
    // flight and, if start, the one starting, as vacuous passes if accept, else as failures;
    // cur is not this
    void stepAbort(const VlAssertAttempts& cur, bool accept, bool start);
    // Take the attempts of next; true the first time they merge different states
    bool commit(const VlAssertAttempts& next) {
        const bool first = next.m_overflow && !m_warned;
        if (first || !sameGroups(next)) {
            ++m_commits;
            m_groups = next.m_groups;
            m_threads = next.m_threads;
        }
        m_warned = m_warned || next.m_overflow;
        return first;
    }
    IData fails() const { return m_fails; }
    IData passes() const { return m_passes; }
    IData nonvacuousPasses() const { return m_nonvacuousPasses; }
    // Attempts with an obligation pending, of those started with the fail action on, which fail
    // at the end of simulation if strong
    IData pendingObligationAttempts() const;
};

//===================================================================
// VlClosure is the base class for generated structures holding
// values captured in one execution context, together with a function
// to be executed later in a different context

template <typename T_Syms>
struct VlClosure VL_NOT_FINAL {
    union {
        // The function to execute with this closure
        void (*m_funcp)(T_Syms* symsp, VlClosure<T_Syms>* closurep);
        // The next free closure structure, while in the pool
        VlClosure<T_Syms>* m_nextp;
    };
};

#ifdef VL_DEBUG
// Closures taken from any VlClosurePool and not returned to it, for tests
class VlClosurePoolsForTest final {
    template <typename T_Closure>
    friend class VlClosurePool;
    static std::atomic<size_t> s_live;

public:
    static size_t live() { return s_live.load(std::memory_order_relaxed); }
};
#endif

// Pool of closures of type T_Closure, to allow reuse without heap churn
template <typename T_Closure>
class VlClosurePool final {
    // STATE
    std::vector<std::unique_ptr<T_Closure[]>> m_chunks;  // All allocated closures, in chunks
    T_Closure* m_freep = nullptr;  // Head of the free list

    // Add a chunk of closures to the empty free list
    void grow() {
        constexpr size_t CHUNK_SIZE = 32;  // Number of closures in a chunk
        m_chunks.emplace_back(new T_Closure[CHUNK_SIZE]);
        T_Closure* const chunkp = m_chunks.back().get();
        for (size_t i = 0; i < CHUNK_SIZE; ++i) {
            chunkp[i].m_nextp = i + 1 < CHUNK_SIZE ? &chunkp[i + 1] : nullptr;
        }
        m_freep = chunkp;
    }

public:
    // CONSTRUCTOR
    VlClosurePool() = default;
    VL_UNCOPYABLE(VlClosurePool);

    // METHODS
    // Return a free closure, it is always in default initialized state.
    T_Closure& allocate() {
        if (VL_UNLIKELY(!m_freep)) grow();
        T_Closure* const closurep = m_freep;
        m_freep = static_cast<T_Closure*>(closurep->m_nextp);
        VL_DEBUG_IFDEF(VlClosurePoolsForTest::s_live.fetch_add(1, std::memory_order_relaxed););
        return *closurep;
    }
    // Return a closure to the pool
    void release(T_Closure& closure) {
        VL_DEBUG_IFDEF(VlClosurePoolsForTest::s_live.fetch_sub(1, std::memory_order_relaxed););
        // Drop what it captured, e.g. a class handle keeping its object alive.
        if (!std::is_trivially_destructible<T_Closure>::value) {
            closure.~T_Closure();
            new (&closure) T_Closure;
        }
        closure.m_nextp = m_freep;
        m_freep = &closure;
    }
};

// Closure based commit queue for generic NBAs
template <typename T_Syms>
class VlNbaGenericQueue final {
    static_assert(std::is_trivially_destructible<VlClosure<T_Syms>>::value,
                  "VlClosure should be trivially destructible");

    // STATE
    std::vector<VlClosure<T_Syms>*> m_enqueued;  // Closures to call at the next commit
    bool m_commitTrigger = false;  // Set when enqueueing into the empty queue

public:
    // CONSTRUCTOR
    VlNbaGenericQueue() = default;
    VL_UNCOPYABLE(VlNbaGenericQueue);

    // METHODS
    // Commit trigger: whether the queue became non-empty (and still is) since the last call
    bool commitTrigger() { return std::exchange(m_commitTrigger, false); }
    // Number of closures to call at the next commit
    size_t pending() const { return m_enqueued.size(); }
    // Enqueue the closure until the next commit
    void enqueue(VlClosure<T_Syms>* closurep) {
        if (m_enqueued.empty()) m_commitTrigger = true;
        m_enqueued.push_back(closurep);
    }
    // Call the functions of the enqueued closures, in the order they were enqueued
    void commit(T_Syms* symsp) {
        // A function only makes its update, it never enqueues another
        for (VlClosure<T_Syms>* const closurep : m_enqueued) closurep->m_funcp(symsp, closurep);
        m_enqueued.clear();
        m_commitTrigger = false;
    }
};

//===================================================================
// Object that VlDeleter is capable of deleting

class VlDeletable VL_NOT_FINAL {
public:
    VlDeletable() = default;
    virtual ~VlDeletable() = default;
    // Whether its deletion requested is to happen, so not if referenced again since, nor twice
    // (see VlDeleter::deleteAll)
    virtual bool claimDeletion() VL_MT_SAFE_PRETEND = 0;
};

//===================================================================
// Class providing delayed deletion of garbage objects. Objects get deleted only when 'deleteAll()'
// is called, or the deleter itself is destroyed.

class VlDeleter final {
    // MEMBERS
    // Queue of new objects that should be deleted
    std::vector<VlDeletable*> m_newGarbage VL_GUARDED_BY(m_mutex);
    // Queue of objects currently being deleted (only for deleteAll())
    std::vector<VlDeletable*> m_deleteNow VL_GUARDED_BY(m_deleteMutex);
    mutable VerilatedMutex m_mutex;  // Mutex protecting the 'new garbage' queue
    mutable VerilatedMutex m_deleteMutex;  // Mutex protecting the delete queue
    // Whether the 'new garbage' queue is non-empty, readable without locking
    std::atomic<bool> m_hasNewGarbage{false};

public:
    // CONSTRUCTOR
    VlDeleter() = default;
    ~VlDeleter() { deleteAll(); }

private:
    VL_UNCOPYABLE(VlDeleter);

public:
    // METHODS
    // Adds a new object to the 'new garbage' queue.
    void put(VlDeletable* const objp) VL_MT_SAFE {
        const VerilatedLockGuard lock{m_mutex};
        m_newGarbage.push_back(objp);
        m_hasNewGarbage.store(true, std::memory_order_relaxed);
    }

    // Deletes all queued garbage objects. Called every scheduling iteration, usually with
    // nothing to delete, so that case does not lock.
    VL_ATTR_ALWINLINE void deleteAll() VL_EXCLUDES(m_mutex) VL_EXCLUDES(m_deleteMutex) VL_MT_SAFE {
        if (m_hasNewGarbage.load(std::memory_order_relaxed)) deleteQueued();
    }

private:
    void deleteQueued() VL_EXCLUDES(m_mutex) VL_EXCLUDES(m_deleteMutex) VL_MT_SAFE;
};

//===================================================================
// Base class for all verilated classes. Includes a reference counter, and a pointer to the deleter
// object that should destroy it after the counter reaches 0. This allows for easy construction of
// VlClassRefs from 'this'.

class VlClass VL_NOT_FINAL : public VlDeletable {
    // TYPES
    template <typename T_Class>
    friend class VlClassRef;  // Needed for access to the ref counter and deleter

    // MEMBERS
    std::atomic<size_t> m_counter{1};  // Reference count for this object
    VlDeleter* m_deleterp = nullptr;  // The deleter that will delete this object

    // METHODS
    // Atomically increments the reference counter. From zero, as when a method references 'this'
    // after dropping the last reference, the object lives on (see VlDeleter::deleteAll).
    void refCountInc() VL_MT_SAFE {
        // Not once claimed for deletion
        VL_DEBUG_IFDEF(assert(m_counter != std::numeric_limits<size_t>::max()););
        ++m_counter;
    }
    // Atomically decrements the reference counter. Assuming VlClassRef semantics are sound, it
    // should never get called at m_counter == 0.
    void refCountDec() VL_MT_SAFE {
        if (!--m_counter) m_deleterp->put(this);
    }

public:
    // CONSTRUCTORS
    VlClass() {}
    VlClass(const VlClass& /*copied*/) {}
    ~VlClass() override = default;
    // Polymorphic shallow clone. Overridden in each generated concrete class.
    virtual VlClass* clone() const { return nullptr; }
    // METHODS
    size_t refCount() const VL_MT_SAFE { return m_counter; }
    // Called by VlDeleter::deleteAll, between iterations of the scheduling loops, so while no
    // thread of the model runs
    bool claimDeletion() override VL_MT_SAFE_PRETEND {
        if (m_counter.load(std::memory_order_relaxed)) return false;
        m_counter.store(std::numeric_limits<size_t>::max(), std::memory_order_relaxed);
        return true;
    }
    virtual const char* typeName() const { return "VlClass"; }
    virtual std::string to_string() const { return ""; }
};

//===================================================================
// Represents the null pointer. Used for:
// * setting VlClassRef to null instead of via nullptr_t, to prevent the implicit conversion of 0
//   to nullptr,
// * comparing interface pointers to null.

struct VlNull final {
    operator bool() const { return false; }
    template <class T>
    operator T*() const {
        return nullptr;
    }
    template <class T>
    bool operator==(T* rhsp) const {
        return !rhsp;
    }
    template <class T>
    bool operator==(const T* rhsp) const {
        return !rhsp;
    }
};

// A null event, as an event reads at an invalid index (IEEE 1800-2023 7.4.6)
template <>
struct VlInvalidRead<VlAssignableEvent> final {
    static VlAssignableEvent value() { return VlAssignableEvent{VlNull{}}; }
};
// An unpacked array of the elements read at an invalid index
template <typename T_Value, std::size_t N_Depth>
struct VlInvalidRead<VlUnpacked<T_Value, N_Depth>> final {
    static VlUnpacked<T_Value, N_Depth> value() {
        VlUnpacked<T_Value, N_Depth> result{};
        for (std::size_t i = 0; i < N_Depth; ++i)
            result.data()[i] = VlInvalidRead<T_Value>::value();
        return result;
    }
};

struct VlClassRefNoInit final {};

template <class T>
inline bool operator==(T* lhsp, VlNull) {
    return !lhsp;
}
template <class T>
inline bool operator==(const T* lhsp, VlNull) {
    return !lhsp;
}

//===================================================================
// Verilog class reference container
// There are no multithreaded locks on this; the base variable must
// be protected by other means

template <typename T_Class>
class VlClassRef final {
private:
    // No friend template of VlClassRef (nor in VlQueue): each instantiation would redeclare it,
    // and clang walks all redeclarations on each use, quadratic with many classes

    // MEMBERS
    T_Class* m_objp = nullptr;  // Object pointed to

    // METHODS
    // Increase reference counter with null check
    void refCountInc() const VL_MT_SAFE {
        if (m_objp) m_objp->refCountInc();
    }
    // Decrease reference counter with null check
    void refCountDec() const VL_MT_SAFE {
        if (m_objp) m_objp->refCountDec();
    }

public:
    // CONSTRUCTORS
    VlClassRef() = default;
    // Init with nullptr
    // cppcheck-suppress noExplicitConstructor
    VlClassRef(VlNull) {};
    template <typename... T_Args>
    VlClassRef(VlDeleter& deleter, T_Args&&... args)
        : m_objp{new T_Class} {
        // Instantly init the object to presevrve RAII
        m_objp->init(std::forward<T_Args>(args)...);
        m_objp->m_deleterp = &deleter;
    }
    VlClassRef(VlDeleter& deleter, VlClassRefNoInit)
        : m_objp{new T_Class} {
        m_objp->m_deleterp = &deleter;
    }
    VlClassRef(VlDeleter& deleter, T_Class&& args)
        // Move constructor
        : m_objp{new T_Class{std::forward<T_Class>(args)}} {
        m_objp->m_deleterp = &deleter;
    }
    VlClassRef(VlDeleter& deleter, const T_Class& args)
        // Copy constructor
        : m_objp{new T_Class{args}} {
        m_objp->m_deleterp = &deleter;
    }
    VlClassRef(VlDeleter& deleter, T_Class& args)
        // Copy constructor - this is required since if `T_Class&`
        // will be provided a compiler will match it to the constructor
        // with variadic template instead of `T_Class&&`
        : m_objp{new T_Class{args}} {
        m_objp->m_deleterp = &deleter;
    }
    // Explicit to avoid implicit conversion from 0
    explicit VlClassRef(T_Class* objp)
        : m_objp{objp} {
        refCountInc();
    }
    // cppcheck-suppress noExplicitConstructor
    VlClassRef(const VlClassRef& copied)
        : m_objp{copied.m_objp} {
        refCountInc();
    }
    // cppcheck-suppress noExplicitConstructor
    VlClassRef(VlClassRef&& moved)
        : m_objp{std::exchange(moved.m_objp, nullptr)} {}
    template <typename T_OtherClass>
    // cppcheck-suppress noExplicitConstructor
    VlClassRef(const VlClassRef<T_OtherClass>& copied)
        : m_objp{copied.privateObjp()} {
        refCountInc();
    }
    template <typename T_OtherClass>
    // cppcheck-suppress noExplicitConstructor
    VlClassRef(VlClassRef<T_OtherClass>&& moved)
        : m_objp{moved.privateRelease()} {}
    ~VlClassRef() { refCountDec(); }

    // METHODS
    // Copy and move assignments
    VlClassRef& operator=(const VlClassRef& copied) {
        if (m_objp == copied.m_objp) return *this;
        refCountDec();
        m_objp = copied.m_objp;
        refCountInc();
        return *this;
    }
    VlClassRef& operator=(VlClassRef&& moved) {
        if (m_objp == moved.m_objp) return *this;
        refCountDec();
        m_objp = std::exchange(moved.m_objp, nullptr);
        return *this;
    }
    template <typename T_OtherClass>
    VlClassRef& operator=(const VlClassRef<T_OtherClass>& copied) {
        if (m_objp == copied.privateObjp()) return *this;
        refCountDec();
        m_objp = copied.privateObjp();
        refCountInc();
        return *this;
    }
    template <typename T_OtherClass>
    VlClassRef& operator=(VlClassRef<T_OtherClass>&& moved) {
        if (m_objp == moved.privateObjp()) return *this;
        refCountDec();
        m_objp = moved.privateRelease();
        return *this;
    }
    // Assign with nullptr
    VlClassRef& operator=(VlNull) {
        refCountDec();
        m_objp = nullptr;
        return *this;
    }
    // Dynamic caster
    template <typename T_OtherClass>
    VlClassRef<T_OtherClass> dynamicCast() const {
        return VlClassRef<T_OtherClass>{dynamic_cast<T_OtherClass*>(m_objp)};
    }
    // Polymorphic shallow clone (IEEE 1800-2023 8.7: new <handle> preserves runtime type)
    VlClassRef clone(VlDeleter& deleter) const {
        VlClass* clonedp = m_objp->clone();
        if (VL_UNLIKELY(!clonedp)) return {};
        clonedp->m_deleterp = &deleter;
        VlClassRef result;
        result.m_objp = dynamic_cast<T_Class*>(clonedp);
        return result;
    }
    // Internal object pointer, for handles of other classes
    T_Class* privateObjp() const { return m_objp; }
    // Internal release of the object without changing its reference count, for moves
    T_Class* privateRelease() { return std::exchange(m_objp, nullptr); }
    // Dereference operators
    T_Class& operator*() const { return *m_objp; }
    T_Class* operator->() const { return m_objp; }
    // For 'if (ptr)...'
    operator bool() const { return m_objp; }
    // In SV A == B iff both are handles to the same object (IEEE 1800-2023 8.4)
    template <typename T_OtherClass>
    bool operator==(const VlClassRef<T_OtherClass>& rhs) const {
        return m_objp == rhs.privateObjp();
    };
    template <typename T_OtherClass>
    bool operator!=(const VlClassRef<T_OtherClass>& rhs) const {
        return m_objp != rhs.privateObjp();
    };
    template <typename T_OtherClass>
    bool operator<(const VlClassRef<T_OtherClass>& rhs) const {
        return m_objp < rhs.privateObjp();
    };
};

template <typename T_Lhs, typename T_Out>
inline bool VL_CAST_DYNAMIC(VlClassRef<T_Lhs> in, VlClassRef<T_Out>& outr) {
    if (!in) {
        outr = VlNull{};
        return true;
    }
    VlClassRef<T_Out> casted = in.template dynamicCast<T_Out>();
    if (VL_LIKELY(casted)) {
        outr = casted;
        return true;
    }
    return false;
}

template <typename T_Lhs>
inline bool VL_CAST_DYNAMIC(VlNull, VlClassRef<T_Lhs>& outr) {
    outr = VlNull{};
    return true;
}

// For printing class references under a container, several choices:
// 1. Dump recursively the pointed-to object.  Can be huge.  Might be circular.
// 2. Print object type and pointer as C pointer.  Astable when rerun.
// 3. Print object type and pointer as an incrementing number.  Needs num storage.
// 4. Print object type alone.  Avoids above issues.
template <typename T_Lhs>
inline std::string VL_TO_STRING(const VlClassRef<T_Lhs>& obj) {
    return obj ? obj->typeName() : "null";
}
// Entry point for string conversion (called from not under a container);
// dereference VlClassRef objects to print members
template <typename T_Lhs>  // Default if no specialization
inline std::string VL_TO_STRING_DEREF(T_Lhs obj) {
    return VL_TO_STRING(obj);
}
template <typename T_Lhs>  // Specialization
inline std::string VL_TO_STRING_DEREF(const VlClassRef<T_Lhs>& obj) {
    return obj ? obj->to_string() : "null";
}
template <typename T_Lhs>  // Specialization
inline std::string VL_TO_STRING_DEREF(VlClassRef<T_Lhs>& obj) {
    return obj ? obj->to_string() : "null";
}

//=============================================================================
// VlSampleQueue stores samples for input clockvars in clocking blocks. At a clocking event,
// samples from this queue should be written to the correct input clockvar.

template <typename T_Sampled>
class VlSampleQueue final {
    // TYPES
    // Type representing a single value sample at a point in time
    struct VlSample final {
        uint64_t m_timestamp;  // Timestamp at which the value was sampled
        T_Sampled m_value;  // The sampled value
    };

    // MEMBERS
    std::deque<VlSample> m_queue;  // Queue of samples with timestamps

public:
    // METHODS
    // Push a new sample with the given timestamp to the end of the queue
    void push(uint64_t time, const T_Sampled& value) { m_queue.push_back({time, value}); }
    // Get the latest sample with its timestamp less than or equal to the given skew
    void pop(uint64_t time, uint64_t skew, T_Sampled& value) {
        if (time < skew) return;
        // Find the last element not greater than (time - skew). Do a binary search, as the queue
        // should be ordered.
        auto it = std::lower_bound(m_queue.rbegin(), m_queue.rend(), VlSample{time - skew, {}},
                                   [](const VlSample& sample, const VlSample& skewed) {
                                       return sample.m_timestamp > skewed.m_timestamp;
                                   });
        if (it != m_queue.rend()) {
            value = it->m_value;
            m_queue.erase(m_queue.begin(), it.base());
        }
    }
};

//======================================================================

#define VL_NEW(Class, ...) \
    VlClassRef<Class> { vlSymsp->__Vm_deleter, __VA_ARGS__ }

#define VL_KEEP_THIS \
    VlClassRef<std::remove_pointer<decltype(this)>::type> __Vthisref { this }

// Returns the reference itself, as a copy costs two atomic reference count updates. Deleting an
// object whose last reference is dropped waits until the next iteration of the model's scheduling
// loops begins (see VlDeleter), so the object stays alive while an expression not awaiting reads
// through it.
template <typename T>  // T typically of type VlClassRef<x>
inline const T& VL_NULL_CHECK(const T& t, const char* filename, int linenum) {
    if (VL_UNLIKELY(!t)) Verilated::nullPointerError(filename, linenum);
    return t;
}
// Returns a copy, which keeps the object alive while a call awaited reads through the reference,
// as through an argument bound to a property of the object
template <typename T>  // T typically of type VlClassRef<x>
inline T VL_NULL_CHECK_OWNED(const T& t, const char* filename, int linenum) {
    if (VL_UNLIKELY(!t)) Verilated::nullPointerError(filename, linenum);
    return t;
}

//======================================================================

template <typename T_Value>
template <typename T_Subclass, typename>
VL_ATTR_NOINLINE VlQueue<T_Value, 0>::VlQueue(const VlQueue<VlClassRef<T_Subclass>>& that)
    : m_deque{that.privateDeque().begin(),  // lintok-begin-on-ref
              that.privateDeque().end(),  // lintok-begin-on-ref
              VlRefAlloc<T_Value>{&m_refs}}
    , m_defaultValue{that.atDefault()} {}

template <typename T_Value>
template <typename T_Subclass, typename>
VL_ATTR_NOINLINE VlQueue<T_Value, 0>::VlQueue(VlQueue<VlClassRef<T_Subclass>>&& that)
    : m_deque{std::make_move_iterator(that.privateDeque().begin()),  // lintok-begin-on-ref
              std::make_move_iterator(that.privateDeque().end()),  // lintok-begin-on-ref
              VlRefAlloc<T_Value>{&m_refs}}
    , m_defaultValue{std::move(that.atDefault())} {}

#endif  // Guard
