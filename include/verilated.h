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
/// \brief Verilated common header, include for all Verilated C files
///
/// This file is included automatically by Verilator at the top of all C++
/// files it generates.  It contains standard macros and classes required
/// by the Verilated code.
///
/// User wrapper code may need to include this to get appropriate
/// structures, however they would generally just include the
/// Verilated-model's header instead (which then includes this).
///
/// Those macro/function/variable starting or ending in _ are internal,
/// however many of the other function/macros here are also internal.
///
//*************************************************************************

#ifndef VERILATOR_VERILATED_H_
#define VERILATOR_VERILATED_H_
#define VERILATOR_VERILATED_H_INTERNAL_
#ifdef VERILATOR_INTERNAL_
// This file contains definition of VerilationMutex that should
// only be used by verilated code. Verilator itself should use
// mutex from V3Mutex.h. Make sure this file isn't included in
// verilator code.
#error "verilated.h should only be included in verilated code"
#endif

// clang-format off
#include "verilated_config.h"
#include "verilatedos.h"
#if VM_SC
# include "verilated_sc.h"  // Get SYSTEMC_VERSION and time declarations
#endif

#include <algorithm>
#include <array>
#include <cassert>
#include <cmath>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <initializer_list>
#include <limits>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <unordered_set>
#include <vector>
// <iostream> avoided to reduce compile time
#include <atomic>
#include <mutex>
#include <thread>

// Allow user to specify their own include file
#ifdef VL_VERILATED_INCLUDE
// cppcheck-suppress preprocessorErrorDirective
# include VL_VERILATED_INCLUDE
#endif
// clang-format on

using namespace std::literals;  // "<std::string literal>"s; see SF.7 core guideline

//=============================================================================
// Switches

// clang-format off
#if VM_TRACE  // Verilator tracing requested
# define WAVES 1  // Set backward compatibility flag
#endif

// Version check
#if defined(SYSTEMC_VERSION) && (SYSTEMC_VERSION < 20111121)
# warning "Verilator requires SystemC 2.3.* or newer."
#endif
// clang-format on

class VerilatedContext;
class VerilatedContextImp;
class VerilatedContextImpData;
class VerilatedCovContext;
class VerilatedEvalMsgQueue;
class VerilatedFst;
class VerilatedFstC;
class VerilatedFstSc;
class VerilatedScope;
class VerilatedScopeNameMap;
class VerilatedIfaceRef;
struct VlIfaceRefTableEntry;
template <typename, typename>
class VerilatedTrace;
class VerilatedTraceBaseC;
class VerilatedVar;
class VerilatedVarNameMap;
class VerilatedVcd;
class VerilatedVcdC;
class VerilatedVcdSc;
class VlCovRegistry;
class VlRtmd;

//=========================================================================
// Basic types

// Type letters
// clang-format off
//    P                     // Packed data of bit type (C/S/I/Q/W)
using CData = uint8_t;    ///< Data representing 'bit' of 1-8 packed bits
using SData = uint16_t;   ///< Data representing 'bit' of 9-16 packed bits
using IData = uint32_t;   ///< Data representing 'bit' of 17-32 packed bits
using QData = uint64_t;   ///< Data representing 'bit' of 33-64 packed bits
using EData = uint32_t;   ///< Data representing one element of VlWide
//    F     = float;        // No typedef needed; Verilator uses float
//    D     = double;       // No typedef needed; Verilator uses double
//    N     = std::string;  // No typedef needed; Verilator uses string
//    U     = VlUnpacked;
//    R     = VlQueue;
// clang-format on

enum VerilatedVarType : uint8_t {
    VLVT_UNKNOWN = 0,
    VLVT_PTR,  // Pointer to something
    VLVT_UINT8,  // AKA CData
    VLVT_UINT16,  // AKA SData
    VLVT_UINT32,  // AKA IData
    VLVT_UINT64,  // AKA QData
    VLVT_WDATA,  // AKA VlWide
    VLVT_STRING,  // C++ string
    VLVT_REAL,  // AKA double
    VLVT_STRUCT,  // SystemVerilog unpacked struct
    VLVT_UNION  // SystemVerilog unpacked union
};

enum VerilatedVarFlags : uint32_t {
    VLVD_0 = 0,  // None
    VLVD_IN = 1,  // == vpiInput
    VLVD_OUT = 2,  // == vpiOutput
    VLVD_INOUT = 3,  // == vpiInOut
    VLVD_NODIR = 5,  // == vpiNoDirection
    VLVF_MASK_DIR = 7,  // Bit mask for above directions
    // Flags
    VLVF_PUB_RD = (1 << 8),  // Public readable
    VLVF_PUB_RW = (1 << 9),  // Public writable
    VLVF_DPI_CLAY = (1 << 10),  // DPI compatible C standard layout
    VLVF_CONTINUOUSLY = (1 << 11),  // Is continously assigned
    VLVF_FORCEABLE = (1 << 12),  // Forceable
    VLVF_SIGNED = (1 << 13),  // Signed integer
    VLVF_BITVAR = (1 << 14),  // Four state bit (vs two state logic)
    VLVF_NET = (1 << 15),  // Net object
    VLVF_PACKED_AGG = (1 << 16),  // Element type is a packed struct or union
    VLVF_PACKED_UNION = (1 << 17),  // With VLVF_PACKED_AGG, element type is a packed union
    VLVF_MEMBER = (1 << 18),  // Is a struct/union member, reached through its parent
    VLVF_PACKED_NEEDS_INDEX = (1 << 19),  // With VLVF_MEMBER, an ancestor is an array of
                                          // packed structs/unions, so needs an element index
    VLVF_DYNAMIC = (1 << 20)  // Unpacked dimension 1 is of a dynamic array or queue
};

// One VPI-visible variable, a row for VerilatedScope::varsInsertFromTable() or
// paramsInsertFromTable(); replaces per-variable varInsert() calls, which compiles faster.
struct VlVarTableEntry final {
    const char* namep;  // VPI-facing (protected) variable name, string literal
    // offsetof from the instance base, 0 for a packed member; for a parameter, being static,
    // an index into paramPtrsp
    size_t byteOffset;
    // (left,right) pairs in a shared per-model array, unpacked dims first, then packed;
    // nullptr if none. int32_t since large unpacked memories exceed int16 range.
    const int32_t* dimsp;
    uint32_t vlflags;  // Direction + flags (VLVD_*/VLVF_*)
    VerilatedVarType vltype;
    uint8_t udims;
    uint8_t pdims;
    // Only packed member rows set these
    uint32_t bitOffset = 0;  // Bit offset within the parent's element 0
    uint32_t entSize = 0;  // Element size in bytes, or 0 to derive from vltype
};

// IEEE 1800-2023 Table 20-6
enum class VerilatedAssertType : uint8_t {
    ASSERT_TYPE_CONCURRENT = (1 << 0),
    ASSERT_TYPE_SIMPLE_IMMEDIATE = (1 << 1),
    ASSERT_TYPE_OBSERVED_DEFERRED_IMMEDIATE = (1 << 2),
    ASSERT_TYPE_FINAL_DEFERRED_IMMEDIATE = (1 << 3),
    ASSERT_TYPE_EXPECT = (1 << 4),
    ASSERT_TYPE_UNIQUE = (1 << 5),
    ASSERT_TYPE_UNIQUE0 = (1 << 6),
    ASSERT_TYPE_PRIORITY = (1 << 7),
};

// IEEE 1800-2023 Table 20-7
enum class VerilatedAssertDirectiveType : uint8_t {
    DIRECTIVE_TYPE_ASSERT = (1 << 0),
    DIRECTIVE_TYPE_COVER = (1 << 1),
    DIRECTIVE_TYPE_ASSUME = (1 << 2),
};

/// Runtime query selector for assertion-control state
enum class VerilatedAssertCtlQuery : uint8_t {
    ASSERT_CTL_ON,
    ASSERT_CTL_KILL,
    ASSERT_CTL_PASS_ON_VACUOUS,
    ASSERT_CTL_PASS_ON_NONVACUOUS,
    ASSERT_CTL_FAIL_ON,
};

/// Which component samples randomize() results (+verilator+rand+sampler+<name>)
enum class VerilatedRandSampler : uint8_t {
    SAMPLER_DEFAULT = 0,  // Verilator samples over the solver: UniGen2 cells, diversity queries
    SAMPLER_SOLVER = 1,  // The solver's seeded model is the result
};

using VerilatedAssertType_t = std::underlying_type<VerilatedAssertType>::type;
using VerilatedAssertDirectiveType_t = std::underlying_type<VerilatedAssertDirectiveType>::type;

class VerilatedSerialize;
class VerilatedDeserialize;
class VerilatedMutex;

/// Internal per-assertion state, owned by a generated model instance.
/// Registration is construction-time only; the context must outlive the model.
class VlAssertControl final {
    friend class VerilatedContext;
    friend VerilatedSerialize& operator<<(VerilatedSerialize&, const VlAssertControl&);
    friend VerilatedDeserialize& operator>>(VerilatedDeserialize&, VlAssertControl&);
    static constexpr uint32_t ON = 1;
    static constexpr uint32_t PASS_VACUOUS = 2;
    static constexpr uint32_t PASS_NONVACUOUS = 4;
    static constexpr uint32_t FAIL = 8;
    static constexpr uint32_t LOCK = 16;
    static constexpr uint32_t KILL = 32;
    static constexpr uint32_t BOOL_FLAGS = ON | PASS_VACUOUS | PASS_NONVACUOUS | FAIL | LOCK;
    static constexpr uint32_t OWN_SHIFT = 8;  // One ownership bit per field, including Kill
    VerilatedContext* m_contextp = nullptr;  // Owning context; null before registration
    uint32_t m_mask = 0;  // One known assertion-type/directive bit
    std::atomic<uint32_t> m_flags{0};  // Boolean values and per-field ownership
    std::atomic<uint32_t> m_kill{0};  // Generation aborting this assertion's active attempts
    void control(uint32_t controlType, bool contextApplies, VerilatedMutex& mutex)
        VL_REQUIRES(mutex);
    VL_UNCOPYABLE(VlAssertControl);

public:
    VlAssertControl() = default;
    ~VlAssertControl();
    /// Register before any user static initialization or assertion evaluation.
    void configure(VerilatedContext* contextp, uint32_t mask) VL_MT_SAFE;
    /// Read only this assertion's atomics; no lock or registry lookup on the hot path.
    VL_ATTR_ALWINLINE uint32_t get(VerilatedAssertCtlQuery query) const VL_MT_SAFE {
        if (query == VerilatedAssertCtlQuery::ASSERT_CTL_KILL) return m_kill.load();
        static constexpr uint32_t flags[] = {ON, 0, PASS_VACUOUS, PASS_NONVACUOUS, FAIL};
        const uint32_t index = static_cast<uint32_t>(query);
        assert(index < sizeof(flags) / sizeof(flags[0]));
        return (m_flags.load() & flags[index]) != 0;
    }
};

// A table belongs to a concrete model instance and is bound under the context lock.
class VlAssertCtlTable final {
    friend class VerilatedContext;

public:
    struct Target final {
        VlAssertControl* statep;
        uint32_t depth;
        uint32_t ordinal = 0;  // Position in the original selector target order
    };

private:
    std::vector<Target> m_targets;
    std::vector<uint32_t> m_skipShared;  // Slots replaced by this caller's mixed targets
    uint32_t m_minDepth = std::numeric_limits<uint32_t>::max();  // Cached under the context lock

    void cacheMinDepth(VerilatedMutex& mutex) VL_REQUIRES(mutex) {
        (void)mutex;
        for (const Target& target : m_targets) m_minDepth = std::min(m_minDepth, target.depth);
    }
};

// The arguments of the previous call of a DPI import marked /*verilator dpi_cache*/ from one
// instance, its inputs then its outputs, as bytes. A call with the same inputs reuses the outputs.
// Not synchronized: scheduling never runs the calls of one wrapper at the same time.
class VlDpiCache final {
    std::vector<uint8_t> m_data;  // Arguments of the previous call
    uint64_t m_skipped = 0;  // Calls that reused the outputs
    bool m_valid = false;  // m_data holds the arguments of a call

public:
    bool valid() const VL_MT_UNSAFE { return m_valid; }
    // Whether the 'size' bytes at 'datap' equal those at 'pos', moving 'pos' past them
    bool same(size_t& pos, const void* datap, size_t size) const VL_MT_UNSAFE {
        const bool same = std::memcmp(m_data.data() + pos, datap, size) == 0;
        pos += size;
        return same;
    }
    // Copy the 'size' bytes at 'pos' to 'datap', moving 'pos' past them
    void load(size_t& pos, void* datap, size_t size) const VL_MT_UNSAFE {
        std::memcpy(datap, m_data.data() + pos, size);
        pos += size;
    }
    // Copy the 'size' bytes at 'datap' to 'pos', moving 'pos' past them
    void save(size_t& pos, const void* datap, size_t size) VL_MT_UNSAFE {
        if (m_data.size() < pos + size) m_data.resize(pos + size);
        std::memcpy(m_data.data() + pos, datap, size);
        pos += size;
    }
    void validate() VL_MT_UNSAFE { m_valid = true; }
    void invalidate() VL_MT_UNSAFE { m_valid = false; }
    void skipped() VL_MT_UNSAFE { ++m_skipped; }
    uint64_t skippedCount() const VL_MT_UNSAFE { return m_skipped; }
};

// Type trait: whether T is a user-defined custom struct
template <typename>
struct VlIsCustomStruct : public std::false_type {};

// Type trait: used to detect if array element is a custom struct (e.g. for struct arrays)
template <typename T>
struct VlContainsCustomStruct : VlIsCustomStruct<T> {};

//=========================================================================
// Mutex and threading support

// Return current thread ID (or 0), not super fast, cache if needed
extern uint32_t VL_THREAD_ID() VL_MT_SAFE;

#ifndef VL_LOCK_SPINS
#define VL_LOCK_SPINS 50000  /// Number of times to spin for a mutex before yielding
#endif

/// Mutex, wrapped to allow -fthread_safety checks
class VL_CAPABILITY("mutex") VerilatedMutex final {
private:
    std::mutex m_mutex;  // Mutex

public:
    /// Construct mutex (without locking it)
    VerilatedMutex() = default;
    ~VerilatedMutex() = default;
    VL_UNCOPYABLE(VerilatedMutex);
    const VerilatedMutex& operator!() const { return *this; }  // For -fthread_safety
    /// Acquire/lock mutex
    void lock() VL_ACQUIRE() VL_MT_SAFE {
        // Try to acquire the lock by spinning.  If the wait is short,
        // avoids a trap to the OS plus OS scheduler overhead.
        if (VL_LIKELY(try_lock())) return;  // Short circuit loop
        for (int i = 0; i < VL_LOCK_SPINS; ++i) {
            if (VL_LIKELY(try_lock())) return;
            VL_CPU_RELAX();
        }
        // Spinning hasn't worked, pay the cost of blocking.
        m_mutex.lock();
    }
    /// Release/unlock mutex
    void unlock() VL_RELEASE() VL_MT_SAFE { m_mutex.unlock(); }
    /// Try to acquire mutex.  Returns true on success, and false on failure.
    bool try_lock() VL_TRY_ACQUIRE(true) VL_MT_SAFE { return m_mutex.try_lock(); }
};

/// Lock guard for mutex (ala std::unique_lock), wrapped to allow -fthread_safety checks
class VL_SCOPED_CAPABILITY VerilatedLockGuard final {
    VL_UNCOPYABLE(VerilatedLockGuard);

private:
    VerilatedMutex& m_mutexr;  // Mutex protecting the guard

public:
    /// Construct and hold given mutex lock until destruction or unlock()
    explicit VerilatedLockGuard(VerilatedMutex& mutexr) VL_ACQUIRE(mutexr) VL_MT_SAFE
        : m_mutexr(mutexr) {  // Need () or GCC 4.8 false warning
        mutexr.lock();
    }
    /// Destruct and unlock the mutex
    ~VerilatedLockGuard() VL_RELEASE() { m_mutexr.unlock(); }
};

// Internals: Remember the calling thread at construction time, and make
// sure later calls use same thread

class VerilatedAssertOneThread final {
    // MEMBERS
#ifdef VL_DEBUG
    uint32_t m_threadid;  // Thread that is legal
public:
    // CONSTRUCTORS
    // The constructor establishes the thread id for all later calls.
    // If necessary, a different class could be made that inits it otherwise.
    VerilatedAssertOneThread()
        : m_threadid{VL_THREAD_ID()} {}
    ~VerilatedAssertOneThread() { check(); }
    // METHODS
    // Check that the current thread ID is the same as the construction thread ID
    void check() VL_MT_UNSAFE_ONE {
        if (VL_UNCOVERABLE(m_threadid != VL_THREAD_ID())) {
            if (m_threadid == 0) {
                m_threadid = VL_THREAD_ID();
            } else {
                fatal_different();  // LCOV_EXCL_LINE
            }
        }
    }
    static void fatal_different() VL_MT_SAFE;
#else  // !VL_DEBUG
public:
    void check() {}
#endif
};

// Internals: VlFileLine and VlFileLineDebug store a SystemVerilog source code location.
// VlFileLineDebug is used in VlCoroutineHandle for debugging purposes, and to locate covergroup
// weight errors.

class VlFileLine final {
    // MEMBERS
    const char* m_filename = nullptr;  // Filename from sources, nullptr for unknown
    int m_lineno = 0;  // Line number from sources

public:
    // CONSTRUCTORS
    VlFileLine() = default;
    VlFileLine(const char* filename, int lineno)
        : m_filename{filename}
        , m_lineno{lineno} {}

    // METHODS
    const char* filename() const { return m_filename; }
    int lineno() const { return m_lineno; }
    void filename(const char* filename) { m_filename = filename; }
    void lineno(int lineno) { m_lineno = lineno; }
};

#ifdef VL_DEBUG
using VlFileLineDebug = VlFileLine;
#else
class VlFileLineDebug final {
public:
    VlFileLineDebug() = default;
    VlFileLineDebug(const char*, int) {}
};
#endif

class VlExecutionProfilerBase;

//=========================================================================
/// Base class of a Verilator generated (Verilated) model.
///
/// VerilatedModel is a base class of the user facing primary class generated
/// by Verilator.

class VerilatedModel VL_NOT_FINAL {
    VL_UNCOPYABLE(VerilatedModel);

    VerilatedContext& m_context;  // The VerilatedContext this model is instantiated under
    uint32_t m_id = ~0U;  // Unique id of the model in its context

protected:
    const VlRtmd* m_rtmdp = nullptr;  // The run time model descriptors, iff generated
    bool m_didInit = false;  // Time 0 initialization has run
    bool m_didDump = false;  // Traced since the last evaluation

    explicit VerilatedModel(VerilatedContext& context);
    virtual ~VerilatedModel();

public:
    /// Returns the VerilatedContext this model is instantiated under
    /// Used to get to e.g. simulation time via contextp()->time()
    VerilatedContext* contextp() const VL_MT_SAFE { return &m_context; }
    /// Returns the hierarchical name of this module instance.
    virtual const char* hierName() const = 0;
    /// Returns the name of this model (the name of the generated model class).
    virtual const char* modelName() const = 0;
    /// Returns the thread level parallelism, this model was Verilated with. Always 1 or higher.
    virtual unsigned threads() const = 0;
    // Orders models in the order they were added to their context
    bool operator<(const VerilatedModel& other) const { return m_id < other.m_id; }

    // Public, but for internal use only. Rtmd of this model, if any
    const VlRtmd* rtmd() const { return m_rtmdp; }

private:
    // The following are for use by Verilator internals only
    template <typename, typename>
    friend class VerilatedTrace;
    friend class VerilatedContext;
    friend class VerilatedEvalLoop;

    // Entry points called by VerilatedEvalLoop
    virtual void evalBegin() = 0;
    virtual void evalEnd() = 0;
    virtual void evalStatic() = 0;
    virtual void evalInitial() = 0;
    virtual void evalSample() = 0;
    virtual bool evalStl(bool firstIteration) = 0;
    virtual bool evalIco(bool firstIteration) = 0;
    virtual bool evalAct() = 0;
    virtual bool evalInact() = 0;
    virtual bool evalNba() = 0;
    virtual bool evalObs() = 0;
    virtual bool evalReact() = 0;
    virtual void evalPostponed() = 0;
    virtual void dumpTriggersStl() = 0;
    virtual void dumpTriggersIco() = 0;
    virtual void dumpTriggersAct() = 0;
    virtual void dumpTriggersNba() = 0;
    virtual void dumpTriggersObs() = 0;
    virtual void dumpTriggersReact() = 0;

    // Runs 'final' blocks at the end of the simulation
    virtual void evalFinal() = 0;

    // Computes combinational values only read via the RTMD
    virtual void evalRtmdcomb() = 0;
};

//=========================================================================
/// Evaluation loop calling a VerilatedModel's entry points

class VerilatedEvalLoop final {
    VL_UNCOPYABLE(VerilatedEvalLoop);

    // MEMBERS
    VerilatedModel& m_model;  // The model this loop evaluates
    const uint32_t m_defaultConvergeLimit;  // --converge-limit from compiler command line
    uint32_t m_convergeLimit;  // Limit in effect, the context may override the default
    bool m_started = false;  // Evaluated since construction or the last restore
    // Where to record --prof-exec sections, or null if not profiling
    VlExecutionProfilerBase* m_profilerp = nullptr;
    bool m_profTopLevel = false;  // Top level model during profiling

public:
    // CONSTRUCTORS
    VerilatedEvalLoop(VerilatedModel& model, uint32_t convergeLimit)
        : m_model{model}
        , m_defaultConvergeLimit{convergeLimit}
        , m_convergeLimit{convergeLimit} {}

    // METHODS
    // Evaluate a single time step of the SV scheduling model
    void eval() {
        if (VL_UNLIKELY(m_profilerp)) {
            evalImpl<true>();
        } else {
            evalImpl<false>();
        }
    }
    // Set --prof-exec profiler
    void profiler(VlExecutionProfilerBase* profilerp, bool topLevel) {
        m_profilerp = profilerp;
        m_profTopLevel = topLevel;
    }
    // The model was restored from a checkpoint, so its next eval is as its first
    void restored() { m_started = false; }
#ifdef VL_DEBUG
    // Where the process last resumed on this thread was waiting, reported on non-convergence
    static thread_local VlFileLine t_lastResumed;
#endif

private:
    // Evaluate a time step, recording --prof-exec sections iff 'Profiling'.
    template <bool Profiling>
    void evalImpl();
    // Evaluate the regions of the time step, or give up when one does not converge.
    // Return the number of --prof-exec sections left open.
    template <bool Profiling>
    uint32_t evalRegions();
    // Iterate the 'Settle' region until it converges, false if it does not
    bool settle();
    // Check the iteration convergence, false to give up evaluating
    bool checkConvergence(uint32_t iterCount, const char* namep,
                          void (VerilatedModel::*dumpTriggersp)() = nullptr) {
        if (VL_LIKELY(iterCount <= m_convergeLimit)) return true;
        didNotConverge(namep, dumpTriggersp);
        return false;
    }
    // Dump the region's triggers, if it has any, then report non-convergence and abort,
    // or return if this thread cannot end the simulation
    void didNotConverge(const char* namep, void (VerilatedModel::*dumpTriggersp)());
};

//=========================================================================
// Functions overridable by user defines
// (Internals however must use VL_PRINTF_MT, which calls these.)

// clang-format off
#ifndef VL_PRINTF
# define VL_PRINTF printf  ///< Print ala printf, called from main thread; redefine if desired
#endif
// clang-format on

//===========================================================================
// Internal: Base class to allow virtual destruction

class VerilatedVirtualBase VL_NOT_FINAL {
public:
    VerilatedVirtualBase() = default;
    virtual ~VerilatedVirtualBase() = default;
};

//===========================================================================
// Internal: Base of the '--prof-exec' execution profiler
//
// Implemented by VlExecutionProfiler, see verilated_profiler.h. Declared here
// so the evaluation loop can drive the profiler without naming it, as it is
// only linked when Verilated with --prof-exec.

class VlExecutionProfilerBase VL_NOT_FINAL : public VerilatedVirtualBase {
public:
    // Mark the beginning of a section of execution
    virtual void sectionPush(const char* namep) = 0;
    // Mark the end of the innermost open section
    virtual void sectionPop() = 0;
    // Advance the profiling window at the start of a time step
    virtual void configure() = 0;
};

//===========================================================================
/// Verilator simulation context
///
/// The VerilatedContext contains the information common across all models
/// that are interconnected, for example this contains the simulation time
/// and if $finish was executed.
///
/// VerilatedContexts maybe created by the user wrapper code and passed
/// when a model is created.  If this is not done, then Verilator will use
/// the Verilated::defaultContextp()'s global context.

class VerilatedContext VL_NOT_FINAL {
    friend class VerilatedContextImp;

private:
    // MEMBERS
    // Numer of assertion directive type members. Then each of them will represented as 1-bit in a
    // mask.
    static constexpr size_t ASSERT_DIRECTIVE_TYPE_MASK_WIDTH = 3;
    // Specifies how many groups of directive type bit groups there are based on a number of
    // assertion types.
    // Note: we add one bit to store information whether Verilator's internal
    // directive types are enabled, for example `violation if`s.
    static constexpr size_t ASSERT_ON_WIDTH
        = ASSERT_DIRECTIVE_TYPE_MASK_WIDTH * std::numeric_limits<VerilatedAssertType_t>::digits
          + 1;
    // Build the assertion-control bit mask for the given assertion x directive types.
    static constexpr uint32_t assertOnMask(VerilatedAssertType_t types,
                                           VerilatedAssertDirectiveType_t directives) VL_PURE;
    static constexpr size_t ASSERT_CONTROL_SLOT_COUNT = ASSERT_ON_WIDTH - 1;
    // No termination request has stamped m_finishPendingTime yet
    static constexpr uint64_t TIME_UNSET = ~0ULL;

protected:
    // MEMBERS
    // Slow path variables
    mutable VerilatedMutex m_mutex;  // Mutex for most s_s/s_ns members

    struct Serialized final {  // All these members serialized/deserialized
        // No std::strings or pointers or will serialize badly!
        // Fast path
        uint64_t m_time = 0;  // Current $time (unscaled), 0=at zero, or legacy
        // Enabled assertions, for each VerilatedAssertType we store 3-bits, one for each directive
        // type. Last bit guards internal directive types.
        std::atomic<uint32_t> m_assertOn{std::numeric_limits<uint32_t>::max()};
        std::atomic<uint32_t> m_assertLock{0};  // Locked assertion bits (IEEE 1800-2023 20.11
                                                // Lock/Unlock); same layout as m_assertOn. While
                                                // a bit is locked, On/Off/Kill leave it unchanged.
        // Enabled vacuous pass actions
        std::atomic<uint32_t> m_assertPassOnVacuous{std::numeric_limits<uint32_t>::max()};
        // Enabled nonvacuous pass actions
        std::atomic<uint32_t> m_assertPassOnNonvacuous{std::numeric_limits<uint32_t>::max()};
        // Enabled fail actions
        std::atomic<uint32_t> m_assertFailOn{std::numeric_limits<uint32_t>::max()};
        std::array<std::atomic<uint32_t>, ASSERT_CONTROL_SLOT_COUNT> m_assertKill{};
        bool m_calcUnusedSigs = false;  // Waves file on, need all signals calculated
        bool m_fatalOnError = true;  // Fatal on $stop/non-fatal error
        bool m_fatalOnVpiError = true;  // Fatal on vpi error/unsupported
        // Read by worker threads while another thread sets them. Not std::atomic<bool>, as g++ -Os
        // calls its load(), but inlines that of the integers.
        std::atomic<uint8_t> m_gotError{false};  // A $stop statement or error executed
        std::atomic<uint8_t> m_gotFinish{false};  // A $finish or $stop statement executed
        bool m_quiet = false;  // Quiet, no summary report
        // Slow path
        int8_t m_timeunit;  // Time unit as 0..15
        int8_t m_timeprecision;  // Time precision as 0..15
        std::atomic<int> m_errorCount{0};  // Number of errors, read as m_gotError is
        int m_errorLimit = 1;  // Stop on error number
        // Most elements randomize() may give a dynamic array or queue; see randArrayMax()
        int m_randArrayMax = 1 << 20;
        int m_randReset = 0;  // Random reset: 0=all 0s, 1=all 1s, 2=random
        int m_randSeed = 1;  // Random seed (default 1; +verilator+seed+0 picks at parse time)
        static constexpr int UNITS_NONE = 99;  // Default based on precision
        int m_timeFormatUnits = UNITS_NONE;  // $timeformat units
        int m_timeFormatPrecision = 0;  // $timeformat number of decimal places
        int m_timeFormatWidth = 20;  // $timeformat character width
        // CONSTRUCTORS
        Serialized();
        ~Serialized() = default;
    } m_s;

    friend class VlAssertControl;
    friend VerilatedDeserialize& operator>>(VerilatedDeserialize&, VerilatedContext*);
    mutable VerilatedMutex m_assertCtlMutex;  // Protect assertion control registration and updates
    std::unordered_set<VlAssertControl*> m_assertControls VL_GUARDED_BY(m_assertCtlMutex);
    void assertCtlRefresh(VlAssertControl& state) VL_REQUIRES(m_assertCtlMutex);
    void assertOnForce(bool flag) VL_MT_SAFE_EXCLUDES(m_assertCtlMutex);
    void assertCtlApplyTable(uint32_t effect, VerilatedAssertType_t types,
                             VerilatedAssertDirectiveType_t directives, uint32_t depthLimit,
                             const VlAssertCtlTable& table) VL_REQUIRES(m_assertCtlMutex);
    void assertCtlApplyMixedTable(uint32_t effect, VerilatedAssertType_t types,
                                  VerilatedAssertDirectiveType_t directives, uint32_t depthLimit,
                                  const VlAssertCtlTable& shared, const VlAssertCtlTable& local)
        VL_REQUIRES(m_assertCtlMutex);
    mutable VerilatedMutex m_timeDumpMutex;  // Protect misc slow strings
    std::string m_timeFormatSuffix VL_GUARDED_BY(m_timeDumpMutex);  // $timeformat printf format
    std::string m_dumpfile VL_GUARDED_BY(m_timeDumpMutex);  // $dumpfile setting

    struct FinishError final {  // An error in the time step of a $finish
        std::string m_filename;  // Source file
        int m_linenum;  // Source line
        std::string m_hier;  // Hierarchy
    };
    struct NonSerialized final {  // Non-serialized information
        // These are reloaded from on command-line settings, so do not need to persist
        // Fast path
        // A worker queues $finish before the main thread callback can set m_gotFinish.
        std::atomic<uint32_t> m_finishPending{0};  // Number of queued $finish callbacks
        std::atomic<uint64_t> m_finishPendingTime{TIME_UNSET};  // Time of the first callback
        bool m_finishEvaluated = false;  // Evaluation of a $finish at time zero ended
        std::vector<uint32_t> m_finishProcesses;  // Processes that executed a $finish
        std::unique_ptr<FinishError> m_finishErrorp;  // First of these, see gotFinishError
        // Running program initial blocks + models not yet initial
        std::atomic<uint32_t> m_programPending{0};
        std::atomic<bool> m_assertCtlsLocked{false};  // All assertion-control updates are ignored
        int m_stopReserved = 0;  // Posted $stop requests not yet executed
        bool m_stopHeld = false;  // Held a $stop that came before any $finish, see holdStop
        bool m_executingFinal = false;  // Running generated final() code
        uint64_t m_profExecStart = 1;  // +prof+exec+start time
        uint32_t m_profExecWindow = 2;  // +prof+exec+window size
        // Slow path
        uint32_t m_convergeLimit = 0;  // +converge+limit, 0 = each model's --converge-limit
        std::string m_coverageFilename;  // +coverage+file filename
        std::string m_logFilename;  // +log+file filename
        std::string m_profExecFilename;  // +prof+exec+file filename
        std::string m_profVltFilename;  // +prof+vlt filename
        std::string m_solverLogFilename;  // SMT solver log filename
        std::string m_solverProgram;  // SMT solver program
        VerilatedRandSampler m_randSampler
            = VerilatedRandSampler::SAMPLER_DEFAULT;  // Who samples randomize() results
        bool m_solverPersist = false;  // +verilator+solver+persist
        bool m_solverPersistCheck = false;  // +verilator+solver+persist+check
        bool m_solverSoftFail = false;  // +verilator+solver+soft+fail
        bool m_warnUnsatConstr = true;  // Warn on unsatisfied constraints
        VlOs::DeltaCpuTime m_cpuTimeStart{false};  // CPU time, starts when create first model
        VlOs::DeltaWallTime m_wallTimeStart{false};  // Wall time, starts when create first model
        int m_stdoutFD;  // Duplicated stdout file descriptor
        int m_stderrFD;  // Duplicated stderr file descriptor
        int m_logFD;  // Log file descriptor
    } m_ns;

    /// Callback typedef for addEndContextCb
    using VoidPCb = void (*)(void*);
    mutable VerilatedMutex m_endContextMutex;  // Protect m_endContextCbs
    std::vector<std::pair<VoidPCb, void*>> m_endContextCbs
        VL_GUARDED_BY(m_endContextMutex);  // Callbacks to run when context is destroyed

    mutable VerilatedMutex m_argMutex;  // Protect m_argVec, m_argVecLoaded
    // no need to be save-restored (serialized) the
    // assumption is that the restore is allowed to pass different arguments
    struct NonSerializedCommandArgs final {
        // Medium speed
        std::vector<std::string> m_argVec;  // Argument list
        bool m_argVecLoaded = false;  // Ever loaded argument list
    } m_args VL_GUARDED_BY(m_argMutex);

    // Implementation details
    const std::unique_ptr<VerilatedContextImpData> m_impdatap;
    // Number of threads to use for simulation (size of m_threadPool + 1 for main thread)
    unsigned m_threads = VlOs::getProcessDefaultParallelism();
    // True if m_threads was set by the user, rather than being the default
    bool m_threadsSet = false;
    // Use numa automatic CPU-to-thread assignment
    bool m_useNumaAssign = false;
    // Number of threads in added models
    unsigned m_threadsInModels = 0;
    // The thread pool shared by all models added to this context
    std::unique_ptr<VerilatedVirtualBase> m_threadPool;
    // The execution profiler shared by all models added to this context
    std::unique_ptr<VerilatedVirtualBase> m_executionProfiler;
    // Coverage access
    std::unique_ptr<VerilatedVirtualBase> m_coveragep;  // Pointer for coveragep()
    // Covergroup type/instance nodes. Covergroup data is always collected,
    // independent of whether coverage data is recorded (--coverage).
    std::unique_ptr<VerilatedVirtualBase> m_covergroupsp;  // Pointer for covergroupRegistryp()

    // File I/O
    // Not serialized
    mutable VerilatedMutex m_fdMutex;  // Protect m_fdps, m_fdFree
    std::vector<FILE*> m_fdps VL_GUARDED_BY(m_fdMutex);  // File descriptors
    // List of free descriptors (SLOW - FOPEN/CLOSE only)
    std::vector<IData> m_fdFree VL_GUARDED_BY(m_fdMutex);
    // List of free descriptors in the MCT region [4, 32)
    std::vector<IData> m_fdFreeMct VL_GUARDED_BY(m_fdMutex);

    static constexpr uint64_t MAGIC = 0xC35F9A6E5298EE6EULL;  // SHA256 "VerilatedContext"
    uint64_t m_magic = MAGIC;  // Magic to check for bad construction

private:
    // CONSTRUCTORS
    VL_UNCOPYABLE(VerilatedContext);

public:
    /// Construct context. Also sets Verilated::threadContextp to the created context.
    VerilatedContext();
    ~VerilatedContext();

    // METHODS - User called

    /// Return if assertions enabled
    bool assertOn() const VL_MT_SAFE;
    /// Enable all assertion types
    void assertOn(bool flag) VL_MT_SAFE;
    /// Apply assertion control for given control, assertion, and directive types
    void assertCtl(uint32_t controlType, VerilatedAssertType_t types,
                   VerilatedAssertDirectiveType_t directives) VL_MT_SAFE;
    /// Internal: validate the effect once, even if static selection is empty.
    bool assertCtlValid(uint32_t controlType) VL_MT_SAFE;
    // Apply a scoped effect to a table bound on its first use. Depth is exclusive.
    template <typename T_Bind>
    void assertCtlTable(uint32_t effect, VerilatedAssertType_t types,
                        VerilatedAssertDirectiveType_t directives, uint32_t depthLimit,
                        VlAssertCtlTable& table, const T_Bind& bind)
        VL_MT_SAFE_EXCLUDES(m_assertCtlMutex) {
        if (!assertCtlValid(effect) || !depthLimit) return;
        const VerilatedLockGuard lock{m_assertCtlMutex};
        if (table.m_targets.empty()) {
            bind(table.m_targets);
            table.cacheMinDepth(m_assertCtlMutex);
        }
        if (depthLimit > table.m_minDepth) {
            assertCtlApplyTable(effect, types, directives, depthLimit, table);
        }
    }
    // Apply the caller-independent part and sparse caller-local entries as one selection.
    template <typename T_Bind, typename T_BindLocal>
    void assertCtlMixedTable(uint32_t effect, VerilatedAssertType_t types,
                             VerilatedAssertDirectiveType_t directives, uint32_t depthLimit,
                             VlAssertCtlTable& shared, const T_Bind& bindShared,
                             VlAssertCtlTable& local, const T_BindLocal& bindLocal)
        VL_MT_SAFE_EXCLUDES(m_assertCtlMutex) {
        if (!assertCtlValid(effect) || !depthLimit) return;
        const VerilatedLockGuard lock{m_assertCtlMutex};
        if (shared.m_targets.empty()) {
            bindShared(shared.m_targets);
            shared.cacheMinDepth(m_assertCtlMutex);
        }
        if (local.m_targets.empty()) {
            bindLocal(local.m_targets, local.m_skipShared);
            local.cacheMinDepth(m_assertCtlMutex);
        }
        if (depthLimit <= shared.m_minDepth) {
            if (depthLimit > local.m_minDepth) {
                assertCtlApplyTable(effect, types, directives, depthLimit, local);
            }
        } else {
            assertCtlApplyMixedTable(effect, types, directives, depthLimit, shared, local);
        }
    }
    /// Return if calculating of unused signals (for traces)
    bool calcUnusedSigs() const VL_MT_SAFE { return m_s.m_calcUnusedSigs; }
    /// Enable calculation of unused signals (for traces)
    void calcUnusedSigs(bool flag) VL_MT_SAFE;
    /// Record command-line arguments, for retrieval by $test$plusargs/$value$plusargs,
    /// and for parsing +verilator+ run-time arguments.
    /// This should be called before the first model is created.
    void commandArgs(int argc, const char** argv) VL_MT_SAFE_EXCLUDES(m_argMutex);
    void commandArgs(int argc, char** argv) VL_MT_SAFE {
        commandArgs(argc, const_cast<const char**>(argv));
    }
    /// Add a command-line argument to existing arguments
    void commandArgsAdd(int argc, const char** argv) VL_MT_SAFE_EXCLUDES(m_argMutex);
    /// Match plusargs with a given prefix. Returns static char* valid only for a single call
    const char* commandArgsPlusMatch(const char* prefixp) VL_MT_SAFE_EXCLUDES(m_argMutex);
    /// Return the convergence limit override, 0 if none
    uint32_t convergeLimit() const VL_MT_SAFE;
    /// Override the --converge-limit of the models under this context, 1 to 2147483647, or 0
    /// for no override. Each model reads it on its first eval(), and on its first eval() after
    /// being restored from a checkpoint.
    void convergeLimit(uint32_t val) VL_MT_SAFE;
    /// Return VerilatedCovContext, allocate if needed
    /// Note if get unresolved reference then likely forgot to link verilated_cov.cpp
    VerilatedCovContext* coveragep() VL_MT_SAFE;
    /// Returns VlCovRegistry. Allocated on-demand
    VlCovRegistry* covergroupRegistryp() VL_MT_SAFE;
    /// Return debug level
    static inline int debug() VL_MT_SAFE;  /// Set debug level
    /// Debug is currently global, but for forward compatibility have a per-context method
    static inline void debug(int val) VL_MT_SAFE;
    /// Return current number of errors/assertions
    int errorCount() const VL_MT_SAFE { return m_s.m_errorCount.load(std::memory_order_relaxed); }
    /// Set current number of errors/assertions
    void errorCount(int val) VL_MT_SAFE;
    /// Increment current number of errors/assertions
    void errorCountInc() VL_MT_SAFE;
    /// Return most elements randomize() may give a dynamic array or queue
    int randArrayMax() const VL_MT_SAFE { return m_s.m_randArrayMax; }
    /// Set most elements randomize() may give a dynamic array or queue. Like the other
    /// +verilator+ arguments, set before the model runs, as it is read without a lock.
    void randArrayMax(int val) VL_MT_SAFE;
    /// Return number of errors/assertions before stop
    int errorLimit() const VL_MT_SAFE { return m_s.m_errorLimit; }
    /// Set number of errors/assertions before stop
    void errorLimit(int val) VL_MT_SAFE;
    /// Return if to throw fatal error on $stop/non-fatal
    bool fatalOnError() const VL_MT_SAFE { return m_s.m_fatalOnError; }
    /// Set to throw fatal error on $stop/non-fatal error
    void fatalOnError(bool flag) VL_MT_SAFE;
    /// Return if to throw fatal error on VPI errors
    bool fatalOnVpiError() const VL_MT_SAFE { return m_s.m_fatalOnVpiError; }
    /// Set to throw fatal error on VPI errors
    void fatalOnVpiError(bool flag) VL_MT_SAFE;
    /// Return if got a $stop or non-fatal error
    bool gotError() const VL_MT_SAFE { return m_s.m_gotError.load(std::memory_order_relaxed); }
    /// Set if got a $stop or non-fatal error
    void gotError(bool flag) VL_MT_SAFE;
    /// Return if got a $finish or $stop/error. Always inlined, as read several times each
    /// evaluation.
    VL_ATTR_ALWINLINE bool gotFinish() const VL_MT_SAFE {
        return m_s.m_gotFinish.load(std::memory_order_relaxed);
    }
    /// Set if got a $finish or $stop/error
    void gotFinish(bool flag) VL_MT_SAFE;
    /// Return if got an error in the time step of a $finish, but after it, that would else have
    /// stopped the simulation. gotError() is true then too, but the simulation ends by the
    /// $finish.
    bool gotFinishError() const VL_MT_SAFE;
    /// Stop as by such an error, if gotFinishError(). Call after final(), as the main() of --main
    /// does, to end the program with an error status.
    void stopOnFinishError() VL_MT_SAFE;
    /// Check if generated final() code is executing
    bool executingFinal() const VL_MT_SAFE;
    /// Set if generated final() code is executing
    void executingFinal(bool flag) VL_MT_SAFE;
    /// Return if quiet enabled
    bool quiet() const VL_MT_SAFE { return m_s.m_quiet; }
    /// Enable quiet (also prevents need for OS calls to get CPU time)
    void quiet(bool flag) VL_MT_SAFE;
    /// Return randReset value
    int randReset() const VL_MT_SAFE { return m_s.m_randReset; }
    /// Select initial value of otherwise uninitialized signals.
    /// 0 = Set to zeros
    /// 1 = Set all bits to one
    /// 2 = Randomize all bits
    void randReset(int val) VL_MT_SAFE;
    /// Return which component samples randomize() results
    VerilatedRandSampler randSampler() const VL_MT_SAFE { return m_ns.m_randSampler; }
    /// Select which component samples randomize() results; default from
    /// $VERILATOR_RAND_SAMPLER, else as configured at build time, else `default`
    void randSampler(VerilatedRandSampler sampler) VL_MT_SAFE { m_ns.m_randSampler = sampler; }
    /// Return whether randomize() keeps the constraints shared by its calls asserted in the
    /// solver across calls (+verilator+solver+persist), with z3, in a run with one randomizing
    /// thread. A call's results then depend on the calls before it.
    bool solverPersist() const VL_MT_SAFE;
    /// Select whether randomize() keeps shared constraints asserted across calls
    void solverPersist(bool flag) VL_MT_SAFE;
    /// Return whether solverPersist() also checks each solve against a fresh solver, for testing
    bool solverPersistCheck() const VL_MT_SAFE;
    /// Select whether solverPersist() also checks each solve, for testing
    void solverPersistCheck(bool flag) VL_MT_SAFE;
    /// Return whether randomize() returns 0 for a soft constraint the solver cannot decide within
    /// its resource limit (+verilator+solver+soft+fail), rather than drop it
    bool solverSoftFail() const VL_MT_SAFE;
    /// Select whether randomize() returns 0 for a soft constraint the solver cannot decide
    void solverSoftFail(bool flag) VL_MT_SAFE;
    /// Return default random seed
    int randSeed() const VL_MT_SAFE { return m_s.m_randSeed; }
    /// Set default random seed, 0 = seed it automatically
    void randSeed(int val) VL_MT_SAFE;

    /// Return statistic: CPU time delta from model created until now
    double statCpuTimeSinceStart() const VL_MT_SAFE_EXCLUDES(m_mutex);
    /// Return statistic: Wall time delta from model created until now
    double statWallTimeSinceStart() const VL_MT_SAFE_EXCLUDES(m_mutex);
    /// Print statistics summary (if not quiet)
    void statsPrintSummary() VL_MT_UNSAFE;

    // Time handling
    /// Returns current simulation time in units of timeprecision().
    ///
    /// How Verilator runtime gets the current simulation time:
    ///
    /// * If using SystemC, time comes from the SystemC kernel-defined
    /// sc_time_stamp64(). User's wrapper must not call
    /// SimulationContext::time(value) nor timeInc(value).
    ///
    /// * Else, if SimulationContext::time(value) or
    /// SimulationContext::timeInc(value) is ever called with non-zero,
    /// then time will come via the context.  This allows multiple contexts
    /// to exist and have different simulation times. This must not be used
    /// with SystemC.  Note Verilated::time(value) and
    /// Verilated::timeInc(value) call into SimulationContext::time and
    /// timeInc, operating on the thread's context.
    ///
    /// * Else, if VL_TIME_STAMP64 is defined, time comes from the legacy
    /// 'uint64_t vl_time_stamp64()' which must a function be defined by
    /// the user's wrapper.
    ///
    /// * Else, time comes from the legacy 'double sc_time_stamp()' which
    /// must be a function defined by the user's wrapper.
    inline uint64_t time() const VL_MT_SAFE;
    /// Set current simulation time. See time() for side effect details
    void time(uint64_t value) VL_MT_SAFE { m_s.m_time = value; }
    /// Advance current simulation time. See time() for side effect details
    void timeInc(uint64_t add) VL_MT_UNSAFE { m_s.m_time += add; }
    /// Return time as unit string
    std::string timeWithUnitString() const VL_MT_SAFE;
    /// Return time units as power-of-ten
    int timeunit() const VL_MT_SAFE { return -m_s.m_timeunit; }
    /// Set time units as power-of-ten
    void timeunit(int value) VL_MT_SAFE;
    /// Return time units as IEEE-standard text
    const char* timeunitString() const VL_MT_SAFE;
    /// Get time precision as power-of-ten
    int timeprecision() const VL_MT_SAFE { return -m_s.m_timeprecision; }
    /// Return time precision as power-of-ten
    inline void timeprecision(int value) VL_MT_SAFE;
    /// Get time precision as IEEE-standard text
    const char* timeprecisionString() const VL_MT_SAFE;

    /// Get number of threads used for simulation (including the main thread)
    unsigned threads() const { return m_threads; }
    /// Get number of threads in added models (for statistical use only)
    unsigned threadsInModels() const { return m_threadsInModels; }
    /// Set number of threads used for simulation (including the main thread)
    /// Can only be called before the thread pool is created (before first model is added).
    void threads(unsigned n);

    /// Use numa automatic CPU-to-thread assignment.
    bool useNumaAssign() const VL_MT_SAFE { return m_useNumaAssign; }
    /// Set numa assignment of threads to cores
    /// Defaults false; set true automatically when threads() called;
    /// call this to override back to false if numa assignment not wanted.
    void useNumaAssign(bool flag);

    /// Trace signals in models within the context; called by application code
    void trace(VerilatedTraceBaseC* tfp, int levels, int options = 0);
    /// Allow traces to at some point be enabled (disables some optimizations)
    void traceEverOn(bool flag) VL_MT_SAFE {
        if (flag) calcUnusedSigs(true);
    }

    /// For debugging, print much of the Verilator internal state.
    /// The output of this function may change in future
    /// releases - contact the authors before production use.
    void internalsDump() const VL_MT_SAFE;

    /// For debugging, print text list of all scope names with
    /// dpiImport/Export context.  This function may change in future
    /// releases - contact the authors before production use.
    void scopesDump() const VL_MT_SAFE;

    // METHODS - public but for internal use only

    // Internal: Track $finish/$stop callbacks queued by worker threads
    bool finishPending() const VL_MT_SAFE { return m_ns.m_finishPending.load() != 0; }
    void finishPendingInc() VL_MT_SAFE {
        ++m_ns.m_finishPending;
        uint64_t unset = TIME_UNSET;
        m_ns.m_finishPendingTime.compare_exchange_strong(unset, time());
    }
    void finishPendingDec() VL_MT_SAFE {
        const uint32_t previous = m_ns.m_finishPending.fetch_sub(1);
        assert(previous > 0);
        if (previous == 1 && !gotFinish()) m_ns.m_finishPendingTime = TIME_UNSET;
    }
    // Internal: Whether the first termination request came in the current time step
    bool finishedNow() const VL_MT_SAFE {
        return m_ns.m_finishPendingTime.load() == time() && !m_ns.m_finishEvaluated;
    }
    // Internal: Whether a process, or one it may be, executed a $finish. A process is zero if not
    // known, as of a class method, else PROCESS_KNOWN, PROCESS_CALLS if it calls code of which it
    // is not known, and above these a number if it has both a $finish and an error.
    static constexpr uint32_t PROCESS_CALLS = 1;
    static constexpr uint32_t PROCESS_KNOWN = 2;
    bool finishedBy(uint32_t process) const VL_MT_SAFE;
    void finishedByAdd(uint32_t process) VL_MT_SAFE;
    // Internal: Note an error for gotFinishError
    void finishErrorSet(const std::string& filename, int linenum,
                        const std::string& hier) VL_MT_SAFE;
    // Internal: An evaluation ended after a $finish. A time of zero may be a host giving the model
    // no time, so each evaluation at time zero ends a time step.
    void finishEvaluated() VL_MT_SAFE {
        if (time() == 0) m_ns.m_finishEvaluated = true;
    }
    // Internal: Time of the first termination request, else the current time
    uint64_t finishPendingTime() const VL_MT_SAFE {
        const uint64_t stamped = m_ns.m_finishPendingTime.load();
        return stamped == TIME_UNSET ? time() : stamped;
    }
    // Internal: Program initial block running or blocking
    void programPendingAdd() VL_MT_SAFE { ++m_ns.m_programPending; }
    // Internal: Release count, finishing if it was the last
    void programPendingEnd() VL_MT_SAFE;
    // Internal: Release count without finishing; initial or model was destroyed
    uint32_t programPendingRelease() VL_MT_SAFE {
        const uint32_t previous = m_ns.m_programPending.fetch_sub(1);
        assert(previous > 0);
        return previous;
    }
    // Internal: Reserve a posted $stop, returning true if it reaches the termination limit
    bool stopRequestReserve(bool maybe) VL_MT_SAFE;
    void stopRequestRelease() VL_MT_SAFE;
    // Internal: A $stop waits for the main thread, so a $finish until then must not cancel it
    void holdStop() VL_MT_SAFE;
    // Internal: Return whether a $stop was held, once
    bool takeHeldStop() VL_MT_SAFE;

    // Internal: assertCtlGet() for generated code, with constant type and directive
    template <VerilatedAssertType_t T_Type, VerilatedAssertDirectiveType_t T_Directive>
    VL_ATTR_ALWINLINE uint32_t assertCtlGet(VerilatedAssertCtlQuery query) const VL_MT_SAFE;

    // Internal: access to implementation class
    VerilatedContextImp* impp() VL_MT_SAFE { return reinterpret_cast<VerilatedContextImp*>(this); }
    const VerilatedContextImp* impp() const VL_MT_SAFE {
        return reinterpret_cast<const VerilatedContextImp*>(this);
    }

    /// Add callback to run once when the context is destroyed, after final blocks and any
    /// coverage write. Adding or removing one while another thread destroys the context is
    /// a user error. The default context is never destroyed, but runs its callbacks at exit
    /// where it would have been destroyed.
    void addEndContextCb(void (*cb)(void*), void* datap) VL_MT_SAFE_EXCLUDES(m_endContextMutex);
    /// Remove a callback added by addEndContextCb, if it has not run
    void removeEndContextCb(void (*cb)(void*), void* datap) VL_MT_SAFE_EXCLUDES(m_endContextMutex);
    // Internal: Run the end callbacks and restore output, as when destroyed
    void endContext() VL_MT_SAFE_EXCLUDES(m_endContextMutex);

    // Internal: Model and thread setup
    void addModel(VerilatedModel* modelp);
    // Internal: Remove a model being destroyed
    void removeModel(const VerilatedModel* modelp);
    // Internal: Retrieve all models in the context, indexed by their hierarchical path
    std::map<std::string, VerilatedModel*> models() const VL_MT_SAFE;
    // Internal: Count of models removed so far
    uint32_t modelsRemoved() const VL_MT_SAFE;

    // Get the thread pool, creating it if needed. 'modelThreads' is the parallelism of the model
    // being constructed, so that the context can grow to the number of threads it requires.
    VerilatedVirtualBase* threadPoolp(unsigned modelThreads = 1);
    void prepareClone();
    void threadPoolShutdown();
    VerilatedVirtualBase* threadPoolpOnClone();
    VerilatedVirtualBase*
    enableExecutionProfiler(VerilatedVirtualBase* (*construct)(VerilatedContext&));

    // Internal: coverage
    std::string coverageFilename() const VL_MT_SAFE;
    void coverageFilename(const std::string& flag) VL_MT_SAFE;

    // Internal: logfile
    std::string logFilename() const VL_MT_SAFE;
    void logFilename(const std::string& flag) VL_MT_SAFE;
    bool logOutputToFile() const VL_MT_SAFE;
    void logOutputToFile(bool append) VL_MT_SAFE;
    void logRestoreOutput() VL_MT_SAFE;

    // Internal: $dumpfile
    std::string dumpfile() const VL_MT_SAFE_EXCLUDES(m_timeDumpMutex);
    void dumpfile(const std::string& flag) VL_MT_SAFE_EXCLUDES(m_timeDumpMutex);
    std::string dumpfileCheck() const VL_MT_SAFE_EXCLUDES(m_timeDumpMutex);

    // Internal: --prof-exec related settings
    uint64_t profExecStart() const VL_MT_SAFE { return m_ns.m_profExecStart; }
    void profExecStart(uint64_t flag) VL_MT_SAFE;
    uint32_t profExecWindow() const VL_MT_SAFE { return m_ns.m_profExecWindow; }
    void profExecWindow(uint64_t flag) VL_MT_SAFE;
    std::string profExecFilename() const VL_MT_SAFE;
    void profExecFilename(const std::string& flag) VL_MT_SAFE;
    std::string profVltFilename() const VL_MT_SAFE;
    void profVltFilename(const std::string& flag) VL_MT_SAFE;

    // Internal: Solver log filename
    std::string solverLogFilename() const VL_MT_SAFE;
    void solverLogFilename(const std::string& flag) VL_MT_SAFE;
    // Internal: SMT solver program
    std::string solverProgram() const VL_MT_SAFE;
    void solverProgram(const std::string& flag) VL_MT_SAFE;
    // Internal: Control display of unsatisfied constraints
    bool warnUnsatConstr() const VL_MT_SAFE { return m_ns.m_warnUnsatConstr; }
    void warnUnsatConstr(bool flag) VL_MT_SAFE { m_ns.m_warnUnsatConstr = flag; }

    // Internal: Find scope
    const VerilatedScope* scopeFind(const char* namep) const VL_MT_SAFE;
    const VerilatedScopeNameMap* scopeNameMap() VL_MT_SAFE;

    // Internal: Find interface reference by fully qualified path
    const VerilatedIfaceRef* ifaceRefFind(const char* namep) const VL_MT_SAFE_POSTINIT;

    // Internal: Serialization setup
    static constexpr size_t serialized1Size() VL_PURE { return sizeof(m_s); }
    void* serialized1Ptr() VL_MT_UNSAFE { return &m_s; }

    // Internal: Check magic number
    static void checkMagic(const VerilatedContext* contextp);
    bool magicOk() const VL_MT_SAFE { return m_magic == MAGIC; }
    void selfTestClearMagic() { m_magic = 0x2; }
};

//===========================================================================
// Verilator symbol table base class
// Used for internal VPI implementation, and introspection into scopes

class VerilatedSyms VL_NOT_FINAL {
public:  // But for internal use only
    // MEMBERS
    // Keep first so is at zero offset for fastest code
    VerilatedContext* const _vm_contextp__;  // Context for current model
    VerilatedEvalMsgQueue* __Vm_evalMsgQp;
    // An evaluation made a concurrent assertion action pending, for the Reactive region to run
    std::atomic<bool> __Vm_assertActionPending{false};
    // Called with this model when its first scope is destroyed, if set, which it is while VPI
    // callbacks or delayed puts refer to the model, to remove them
    void (*__Vm_vpiEraseCbp)(VerilatedSyms*) = nullptr;
    uint32_t __Vm_vpiRefs = 0;  // Number of VPI callbacks and delayed puts referring to the model
    // Next __Vm_generation; 0 means no model
    static std::atomic<uint64_t> s_nextGeneration;
    // Identifies this model, as no other model of the process has it, unlike its address
    const uint64_t __Vm_generation = s_nextGeneration++;
    // Called with __Vm_vpiWriteCbDatap after a write through the VPI into a variable of the
    // model, if set, so the model using this library instance evaluates it again
    void (*__Vm_vpiWriteCbp)(void*) = nullptr;
    void* __Vm_vpiWriteCbDatap = nullptr;  // Argument of __Vm_vpiWriteCbp
    // Count of writes through the VPI into this model, or into a library instance it uses
    QData __Vm_vpiWriteEpoch = 0;
    explicit VerilatedSyms(VerilatedContext* contextp);  // Pass null for default context
    ~VerilatedSyms();
    VL_UNCOPYABLE(VerilatedSyms);

    virtual const char* name() const = 0;
};

// An interface reference port, and the concrete interface it is connected to.
// Used for VPI; references are not scopes, so are not in VerilatedScopeNameMap.
class VerilatedIfaceRef final {
    const VerilatedScope* m_scopep = nullptr;  // Concrete interface referred to
    const char* m_namep = "";  // Name of the reference port
    // Fully qualified path; owned, as the instance name prefix is set at construction
    std::string m_fullname;
    const char* m_modportp = "";  // Modport name, or "" if none
public:
    VerilatedIfaceRef() = default;
    VerilatedIfaceRef(const VerilatedScope* scopep, const char* namep, const std::string& fullname,
                      const char* modportp)
        : m_scopep{scopep}
        , m_namep{namep}
        , m_fullname{fullname}
        , m_modportp{modportp} {}
    ~VerilatedIfaceRef() = default;
    // ACCESSORS
    const VerilatedScope* scopep() const VL_MT_SAFE_POSTINIT { return m_scopep; }
    const char* name() const VL_MT_SAFE_POSTINIT { return m_namep; }
    const char* fullname() const VL_MT_SAFE_POSTINIT { return m_fullname.c_str(); }
    const char* modport() const VL_MT_SAFE_POSTINIT { return m_modportp; }
    bool hasModport() const VL_MT_SAFE_POSTINIT { return m_modportp[0] != '\0'; }
    void ifaceRefDump() const VL_MT_SAFE_POSTINIT;
};

//===========================================================================
// Verilator scope information class
// Used for internal VPI implementation, and introspection into scopes

struct VlScopeTableEntry;  // Defined below VerilatedScope; used by scopesConstructFromTable()

class VerilatedScope final {
public:
    enum Type : uint8_t {
        SCOPE_MODULE,
        SCOPE_OTHER,
        SCOPE_PACKAGE,
        SCOPE_INTERFACE
    };  // Type of a scope, currently only module, package and interface are interesting
private:
    // Fastpath:
    VerilatedSyms* const m_symsp;  // Symbol table
    void** m_callbacksp = nullptr;  // Callback table pointer (Fastpath)
    int m_funcnumMax = 0;  // Maximum function number stored (Fastpath)
    // 4 bytes padding (on -m64), for rent.
    VerilatedVarNameMap* m_varsp = nullptr;  // Variable map
    // Non-owning pointers into the context map, for VPI iteration (Slowpath)
    std::vector<const VerilatedIfaceRef*>* m_ifaceRefsp = nullptr;
    const char* const m_namep;  // Scope name (Slowpath)
    const char* const m_identifierp;  // Identifier of scope (with escapes removed)
    const char* const m_defnamep;  // Definition name (SCOPE_MODULE only)
    const int8_t m_timeunit;  // Timeunit in negative power-of-10
    const Type m_type;  // Type of the scope

    void varInsertFromRow(const VlVarTableEntry& e, void* datap, bool isParam) VL_MT_UNSAFE;

public:  // But internals only - called from verilated modules, VerilatedSyms
    VerilatedScope(VerilatedSyms* symsp, const char* prefixp, const char* suffixp,
                   const char* identifier, const char* defnamep, int8_t timeunit, Type type);
    ~VerilatedScope();

    void exportInsert(int finalize, const char* namep, void* cbp) VL_MT_UNSAFE;
    VerilatedVar* varInsert(const char* namep, void* datap, bool isParam, VerilatedVarType vltype,
                            int vlflags, int udims, int pdims, ...) VL_MT_UNSAFE;
    VerilatedVar* varInsertSized(const char* namep, void* datap, bool isParam,
                                 VerilatedVarType vltype, int vlflags, int udims, uint32_t entSize,
                                 ...) VL_MT_UNSAFE;
    VerilatedVar* forceableVarInsert(const char* namep, void* datap, bool isParam,
                                     VerilatedVarType vltype, int vlflags,
                                     void* forceReadSignalDatap, const char* forceReadSignalName,
                                     std::pair<VerilatedVar*, VerilatedVar*> forceControlSignals,
                                     VerilatedVar* forceVpiSignalp, int udims, int pdims,
                                     ...) VL_MT_UNSAFE;
    void varsInsertFromTable(const VlVarTableEntry* entp, size_t n, void* basep) VL_MT_UNSAFE;
    void paramsInsertFromTable(const VlVarTableEntry* entp, size_t n,
                               const void* const* paramPtrsp) VL_MT_UNSAFE;
    void ifaceRefInsert(const VerilatedIfaceRef* ifaceRefp) VL_MT_UNSAFE;
    static void scopesConstructFromTable(const VlScopeTableEntry* entp, size_t n,
                                         VerilatedSyms* symsp,
                                         const std::string* topNamesp) VL_MT_UNSAFE;
    static void ifaceRefsInsertFromTable(const VlIfaceRefTableEntry* entp, size_t n,
                                         VerilatedSyms* symsp,
                                         const std::string* topNamesp) VL_MT_UNSAFE;
    static void ifaceRefsEraseFromTable(const VlIfaceRefTableEntry* entp, size_t n,
                                        const VerilatedSyms* symsp,
                                        const std::string* topNamesp) VL_MT_UNSAFE;
    // ACCESSORS
    const char* name() const VL_MT_SAFE_POSTINIT { return m_namep; }
    const char* identifier() const VL_MT_SAFE_POSTINIT { return m_identifierp; }
    const char* defname() const VL_MT_SAFE_POSTINIT { return m_defnamep; }
    int8_t timeunit() const VL_MT_SAFE_POSTINIT { return m_timeunit; }
    VerilatedSyms* symsp() const VL_MT_SAFE_POSTINIT { return m_symsp; }
    VerilatedVar* varFind(const char* namep) const VL_MT_SAFE_POSTINIT;
    VerilatedVarNameMap* varsp() const VL_MT_SAFE_POSTINIT { return m_varsp; }
    // Interface references declared in this scope, in table order; nullptr if none
    const std::vector<const VerilatedIfaceRef*>* ifaceRefsp() const VL_MT_SAFE_POSTINIT {
        return m_ifaceRefsp;
    }
    void scopeDump() const;
    void* exportFindError(int funcnum) const VL_MT_SAFE;
    static void* exportFindNullError(int funcnum) VL_MT_SAFE;
    static void* exportFind(const VerilatedScope* scopep, int funcnum) VL_MT_SAFE;
    Type type() const VL_MT_SAFE_POSTINIT { return m_type; }
    VerilatedContext* contextp() const { return m_symsp->_vm_contextp__; }
};

/// Sentinel parent offset for an interface reference whose declaring scope is not in the scope
/// table
constexpr uint32_t VL_IFACEREF_NO_PARENT = ~0U;

// One interface reference, consumed by VerilatedScope::ifaceRefsInsertFromTable()
struct VlIfaceRefTableEntry final {
    uint32_t ptrOffset;  // offsetof of the referred-to scope pointer within the Syms object
    // offsetof of the enclosing scope's pointer, or VL_IFACEREF_NO_PARENT
    uint32_t parentPtrOffset;
    const char* namep;  // Name of the reference port
    // Path below the name selected by topIndex, which is prepended at construction
    const char* suffixp;
    const char* modportp;  // Modport name, or "" if none
    uint32_t topIndex;  // As VlScopeTableEntry::topIndex
};

// One scope, consumed by VerilatedScope::scopesConstructFromTable(); replaces
// per-scope 'new VerilatedScope{...}' statements, which compiles faster at scale.
struct VlScopeTableEntry final {
    // offsetof of the target scope pointer (a __Vscopep_* member or a __Vscopesp element)
    // within the Syms object
    size_t ptrOffset;
    const char* namep;  // Scope suffix name (protected), string literal
    const char* identp;  // Identifier with escapes removed (protected)
    const char* defnamep;  // Definition name (SCOPE_MODULE only), else "<null>"
    // Run-time name namep is below: 0 for the model, else 1 + index of a top module instance
    uint32_t topIndex;
    int8_t timeunit;  // Timeunit in negative power-of-10
    VerilatedScope::Type type;
};

// One VPI scope hierarchy edge, consumed by VerilatedHierarchy::addFromTable()
struct VlHierTableEntry final {
    // offsetof of the parent's __Vscopep_* member within the Syms object, or 0 for top level
    uint32_t fromOffset;
    uint32_t toOffset;  // Likewise, of the child's
};

class VerilatedHierarchy final {
public:
    // The top level scopes other than packages are under 'abovep', nullptr for the top level
    static void addFromTable(const VlHierTableEntry* entp, size_t n, const VerilatedSyms* symsp,
                             const VerilatedScope* abovep = nullptr);
    static void removeFromTable(const VlHierTableEntry* entp, size_t n, const VerilatedSyms* symsp,
                                const VerilatedScope* abovep = nullptr);
};

//===========================================================================
/// Verilator global static information class

class Verilated final {
    // MEMBERS

    // Internal Note: There should be no Serialized state in Verilated::,
    // instead serialized state should all be in VerilatedContext:: as by
    // definition it needs to vary per-simulation

    // Internal note: Globals may multi-construct, see verilated.cpp top.

    // Debug is reloaded from on command-line settings, so do not need to persist
    static int s_debug;  // See accessors... only when VL_DEBUG set

    // Last context constructed/attached; atomic, as each thread may attach its own context
    static std::atomic<VerilatedContext*> s_lastContextp;

    // Not covered by mutex, as per-thread
    static thread_local struct ThreadLocal {
        // No non-POD objects here due to this:
        // Internal note: Globals may multi-construct, see verilated.cpp top.

        // Fast path
        VerilatedContext* t_contextp = nullptr;  // Thread's context
        uint32_t t_mtaskId = 0;  // mtask# executing on this thread
        bool t_lateAssertAction = false;  // See lateAssertAction
        uint32_t t_execGraphDepth = 0;  // Mtask graphs, nested, that this thread runs a part of
        VerilatedContext* t_execGraphContextp = nullptr;  // Context of the innermost of these
        // Messages maybe pending on thread, needs end-of-eval calls
        uint32_t t_endOfEvalReqd = 0;
        const VerilatedScope* t_dpiScopep = nullptr;  // DPI context scope
        // __Vm_generation of the model of t_dpiScopep, or 0 if unknown
        uint64_t t_dpiGeneration = 0;
        const char* t_dpiFilename = nullptr;  // DPI context filename
        int t_dpiLineno = 0;  // DPI context line number

        ThreadLocal() = default;
        ~ThreadLocal() = default;
    } t_s;

    friend struct VerilatedInitializer;
    friend class VlDpiCall;  // Copies t_s between threads on DPI thread handoff

    // CONSTRUCTORS
    VL_UNCOPYABLE(Verilated);

public:
    // METHODS - User called

#ifdef VL_DEBUG
    /// Return debug level
    /// When multithreaded this may not immediately react to another thread
    /// changing the level (no mutex)
    static int debug() VL_MT_SAFE { return s_debug; }
#else
    /// Return constant 0 debug level, so C++'s optimizer rips up
    static constexpr int debug() VL_PURE { return 0; }
#endif
    /// Enable debug of internal verilated code
    static void debug(int level) VL_MT_SAFE;

    /// Set the VerilatedContext used by the current thread
    /// If using multiple contexts, and threads are created by the user's
    /// wrapper (not Verilator itself) then this must be called to set the
    /// context that applies to each thread
    static void threadContextp(VerilatedContext* contextp) VL_MT_SAFE {
        t_s.t_contextp = contextp;
        // The atomic slot makes recording it race-free; a thread with no context of its own
        // falls back to it, and must ensure the context it selects is initialized and alive
        lastContextp(contextp);
    }
    /// Return the VerilatedContext for the current thread
    static VerilatedContext* threadContextp() VL_MT_SAFE_PRETEND {
        // Generally VL_MT_SAFE if called after a threadContextp(setter).
        // If called from DPI may be unsafe, as uses lastContextp()
        if (VL_UNLIKELY(!t_s.t_contextp)) t_s.t_contextp = lastContextp();
        return t_s.t_contextp;
    }
    /// Return the global VerilatedContext, used if none created by user.
    /// It is never destroyed, as models using it may be destroyed by any static destructor.
    static VerilatedContext* defaultContextp() VL_MT_SAFE;

#ifndef VL_NO_LEGACY
    /// Return VerilatedContext::assertOn() using current thread's VerilatedContext
    static bool assertOn() VL_MT_SAFE { return Verilated::threadContextp()->assertOn(); }
    /// Call VerilatedContext::assertOn using current thread's VerilatedContext
    static void assertOn(bool flag) VL_MT_SAFE { Verilated::threadContextp()->assertOn(flag); }
    /// Return VerilatedContext::calcUnusedSigs using current thread's VerilatedContext
    static bool calcUnusedSigs() VL_MT_SAFE {
        return Verilated::threadContextp()->calcUnusedSigs();
    }
    /// Call VerilatedContext::calcUnusedSigs using current thread's VerilatedContext
    static void calcUnusedSigs(bool flag) VL_MT_SAFE {
        Verilated::threadContextp()->calcUnusedSigs(flag);
    }
    /// Call VerilatedContext::commandArgs using current thread's VerilatedContext
    static void commandArgs(int argc, const char** argv) VL_MT_SAFE {
        Verilated::threadContextp()->commandArgs(argc, argv);
    }
    static void commandArgs(int argc, char** argv) VL_MT_SAFE {
        commandArgs(argc, const_cast<const char**>(argv));
    }
    /// Call VerilatedContext::commandArgsAdd using current thread's VerilatedContext
    static void commandArgsAdd(int argc, const char** argv) {
        Verilated::threadContextp()->commandArgsAdd(argc, argv);
    }
    /// Return VerilatedContext::commandArgsPlusMatch using current thread's VerilatedContext
    static const char* commandArgsPlusMatch(const char* prefixp) VL_MT_SAFE {
        return Verilated::threadContextp()->commandArgsPlusMatch(prefixp);
    }
    /// Return VerilatedContext::errorLimit using current thread's VerilatedContext
    static int errorLimit() VL_MT_SAFE { return Verilated::threadContextp()->errorLimit(); }
    /// Call VerilatedContext::errorLimit using current thread's VerilatedContext
    static void errorLimit(int val) VL_MT_SAFE { Verilated::threadContextp()->errorLimit(val); }
    /// Return VerilatedContext::fatalOnError using current thread's VerilatedContext
    static bool fatalOnError() VL_MT_SAFE { return Verilated::threadContextp()->fatalOnError(); }
    /// Call VerilatedContext::fatalOnError using current thread's VerilatedContext
    static void fatalOnError(bool flag) VL_MT_SAFE {
        Verilated::threadContextp()->fatalOnError(flag);
    }
    /// Return VerilatedContext::fatalOnVpiError using current thread's VerilatedContext
    static bool fatalOnVpiError() VL_MT_SAFE {
        return Verilated::threadContextp()->fatalOnVpiError();
    }
    /// Call VerilatedContext::fatalOnVpiError using current thread's VerilatedContext
    static void fatalOnVpiError(bool flag) VL_MT_SAFE {
        Verilated::threadContextp()->fatalOnVpiError(flag);
    }
    /// Return VerilatedContext::gotError using current thread's VerilatedContext
    static bool gotError() VL_MT_SAFE { return Verilated::threadContextp()->gotError(); }
    /// Call VerilatedContext::gotError using current thread's VerilatedContext
    static void gotError(bool flag) VL_MT_SAFE { Verilated::threadContextp()->gotError(flag); }
    /// Return VerilatedContext::gotFinish using current thread's VerilatedContext
    static bool gotFinish() VL_MT_SAFE { return Verilated::threadContextp()->gotFinish(); }
    /// Call VerilatedContext::gotFinish using current thread's VerilatedContext
    static void gotFinish(bool flag) VL_MT_SAFE { Verilated::threadContextp()->gotFinish(flag); }
    /// Return VerilatedContext::randReset using current thread's VerilatedContext
    static int randReset() VL_MT_SAFE { return Verilated::threadContextp()->randReset(); }
    /// Call VerilatedContext::randReset using current thread's VerilatedContext
    static void randReset(int val) VL_MT_SAFE { Verilated::threadContextp()->randReset(val); }
    /// Return VerilatedContext::randSeed using current thread's VerilatedContext
    static int randSeed() VL_MT_SAFE { return Verilated::threadContextp()->randSeed(); }
    /// Call VerilatedContext::randSeed using current thread's VerilatedContext
    static void randSeed(int val) VL_MT_SAFE { Verilated::threadContextp()->randSeed(val); }
    /// Return VerilatedContext::time using current thread's VerilatedContext
    static uint64_t time() VL_MT_SAFE { return Verilated::threadContextp()->time(); }
    /// Call VerilatedContext::time using current thread's VerilatedContext
    static void time(uint64_t val) VL_MT_SAFE { Verilated::threadContextp()->time(val); }
    /// Call VerilatedContext::timeInc using current thread's VerilatedContext
    static void timeInc(uint64_t add) VL_MT_UNSAFE { Verilated::threadContextp()->timeInc(add); }
    // Deprecated
    static int timeunit() VL_MT_SAFE { return Verilated::threadContextp()->timeunit(); }
    static int timeprecision() VL_MT_SAFE { return Verilated::threadContextp()->timeprecision(); }
    /// Call VerilatedContext::tracesEverOn using current thread's VerilatedContext
    static void traceEverOn(bool flag) VL_MT_SAFE {
        Verilated::threadContextp()->traceEverOn(flag);
    }
#endif

    /// Callback typedef for addFlushCb, addExitCb
    using VoidPCb = void (*)(void*);
    /// Add callback to run on global flush
    static void addFlushCb(VoidPCb cb, void* datap) VL_MT_SAFE;
    /// Remove callback to run on global flush
    static void removeFlushCb(VoidPCb cb, void* datap) VL_MT_SAFE;
    /// Run flush callbacks registered with addFlushCb
    static void runFlushCallbacks() VL_MT_SAFE;
#ifndef VL_NO_LEGACY
    static void flushCall() VL_MT_SAFE { runFlushCallbacks(); }  // Deprecated
#endif
    /// Add callback to run prior to exit termination
    static void addExitCb(VoidPCb cb, void* datap) VL_MT_SAFE;
    /// Remove callback to run prior to exit termination
    static void removeExitCb(VoidPCb cb, void* datap) VL_MT_SAFE;
    /// Run exit callbacks registered with addExitCb
    static void runExitCallbacks() VL_MT_SAFE;

    /// Return product name for (at least) VPI
    static const char* productName() VL_PURE;
    /// Return product version for (at least) VPI
    static const char* productVersion() VL_PURE;

    /// Call OS to make a directory
    static void mkdir(const char* dirname) VL_MT_UNSAFE;

    /// When multithreaded, quiesce the model to prepare for trace/saves/coverage
    /// This may only be called when no locks are held.
    static void quiesce() VL_MT_SAFE;

#ifndef VL_NO_LEGACY
    /// For debugging, print much of the Verilator internal state.
    /// The output of this function may change in future
    /// releases - contact the authors before production use.
    static void internalsDump() VL_MT_SAFE { Verilated::threadContextp()->internalsDump(); }
    /// For debugging, print text list of all scope names with
    /// dpiImport/Export context.  This function may change in future
    /// releases - contact the authors before production use.
    static void scopesDump() VL_MT_SAFE { Verilated::threadContextp()->scopesDump(); }
    // Internal: Find scope
    static const VerilatedScope* scopeFind(const char* namep) VL_MT_SAFE {
        return Verilated::threadContextp()->scopeFind(namep);
    }
    static const VerilatedScopeNameMap* scopeNameMap() VL_MT_SAFE {
        return Verilated::threadContextp()->scopeNameMap();
    }
#endif

    // METHODS - INTERNAL USE ONLY (but public due to what uses it)
    // Internal: Create a new module name by concatenating two strings, with the delimiter
    // between them if neither is empty
    // Returns pointer to thread-local static data (overwritten on next call)
    static const char* catName(const char* n1, const char* n2,
                               const char* delimiter = ".") VL_MT_SAFE;

    // Internal: Warn of a missing associative array element passed to a const ref argument
    static void constRefCopyWarning(const char* filename, int linenum) VL_MT_SAFE;
    // Internal: Throw signal assertion
    [[noreturn]] static void nullPointerError(const char* filename, int linenum) VL_MT_SAFE;
    [[noreturn]] static void overWidthError(const char* signame) VL_MT_SAFE;
    static void queueBoundError(size_t maxSize, size_t attemptedSize) VL_MT_SAFE;
    static void streamCastError(const char* filename, int linenum, uint64_t bits,
                                uint64_t unitBits, uint64_t sizeBits) VL_MT_SAFE;
    static void streamSizeWarning(const char* filename, int linenum, uint64_t bits,
                                  uint64_t minBits, uint64_t maxBits,
                                  uint64_t unitBits) VL_MT_SAFE;
    [[noreturn]] static void scTimePrecisionError(int sc_prec, int vl_prec) VL_MT_SAFE;
    [[noreturn]] static void scTraceBeforeElaborationError() VL_MT_SAFE;
    [[noreturn]] static void sizeMismatchError() VL_MT_SAFE;
    static void sliceAssignIgnoredWarning(int64_t lsb, int64_t msb, size_t size, size_t sliceSize,
                                          size_t srcSize, bool stream) VL_MT_SAFE;
    [[noreturn]] static void sliceSizeMismatchError(size_t sliceSize, size_t srcSize,
                                                    bool stream) VL_MT_SAFE;
    static void stackCheck(QData needSize) VL_MT_UNSAFE;

    // Internal: Load a VPI shared library (+verilator+vpi+<lib>[:<bootstrap>])
    static void loadVpiLib(const std::string& arg) VL_MT_UNSAFE;

    // Internal: Get and set DPI context
    static const VerilatedScope* dpiScope() VL_MT_SAFE { return t_s.t_dpiScopep; }
    static uint64_t dpiGeneration() VL_MT_SAFE { return t_s.t_dpiGeneration; }
    static void dpiScope(const VerilatedScope* scopep, uint64_t generation) VL_MT_SAFE {
        t_s.t_dpiScopep = scopep;
        t_s.t_dpiGeneration = generation;
    }
    // For the scope of a DPI import, which is valid
    static void dpiContext(const VerilatedScope* scopep, const char* filenamep,
                           int lineno) VL_MT_SAFE {
        dpiContext(scopep, scopep->symsp()->__Vm_generation, filenamep, lineno);
    }
    static void dpiContext(const VerilatedScope* scopep, uint64_t generation,
                           const char* filenamep, int lineno) VL_MT_SAFE {
        t_s.t_dpiScopep = scopep;
        t_s.t_dpiGeneration = generation;
        t_s.t_dpiFilename = filenamep;
        t_s.t_dpiLineno = lineno;
    }
    static void dpiClearContext() VL_MT_SAFE { dpiScope(nullptr, 0); }
    static bool dpiInContext() VL_MT_SAFE { return t_s.t_dpiScopep != nullptr; }
    static const char* dpiFilenamep() VL_MT_SAFE { return t_s.t_dpiFilename; }
    static int dpiLineno() VL_MT_SAFE { return t_s.t_dpiLineno; }
    static int exportFuncNum(const char* namep) VL_MT_SAFE;

    // Internal: Set the mtaskId, called when an mtask starts
    // Per thread, so no need to be in VerilatedContext
    static uint32_t mtaskId() VL_MT_SAFE { return t_s.t_mtaskId; }
    static void mtaskId(uint32_t id) VL_MT_SAFE { t_s.t_mtaskId = id; }
    // Internal: Whether running an action of an assertion that its process came to only after a
    // $finish of its own, so that an error of it does not count
    static bool lateAssertAction() VL_MT_SAFE { return t_s.t_lateAssertAction; }
    static void lateAssertAction(bool flag) VL_MT_SAFE { t_s.t_lateAssertAction = flag; }
    // Internal: Exists while a thread runs its part of an mtask graph
    class ExecGraphGuard final {
        ThreadLocal& m_tls;  // Of this thread, as each access may be a call
        VerilatedContext* const m_outerContextp;  // Context of the enclosing graph, if any
        VL_UNCOPYABLE(ExecGraphGuard);

    public:
        explicit ExecGraphGuard(VerilatedContext* contextp) VL_MT_SAFE
            : m_tls(t_s)  // Need () or GCC 4.8 false warning
            ,
              m_outerContextp{m_tls.t_execGraphContextp} {
            m_tls.t_execGraphContextp = contextp;
            ++m_tls.t_execGraphDepth;
        }
        ~ExecGraphGuard() {
            --m_tls.t_execGraphDepth;
            m_tls.t_execGraphContextp = m_outerContextp;
        }
    };
    static uint32_t execGraphDepth() VL_MT_SAFE { return t_s.t_execGraphDepth; }
    // Whether in an mtask of a graph run by several threads, of a model of the current context.
    // A model with another context, evaluated in such an mtask, ends only its own simulation.
    static bool inExecGraph() VL_MT_SAFE {
        return t_s.t_execGraphContextp && t_s.t_execGraphContextp == threadContextp();
    }
    static void endOfEvalReqdInc() VL_MT_SAFE { ++t_s.t_endOfEvalReqd; }
    static void endOfEvalReqdDec() VL_MT_SAFE { --t_s.t_endOfEvalReqd; }

    // Internal: Called at end of each thread mtask, before finishing eval
    static void endOfThreadMTask(VerilatedEvalMsgQueue* evalMsgQp) VL_MT_SAFE {
        mtaskId(0);
        if (VL_UNLIKELY(t_s.t_endOfEvalReqd)) endOfThreadMTaskGuts(evalMsgQp);
    }
    // Internal: Called at end of each mtask graph and of the eval loop
    static void endOfEval(VerilatedEvalMsgQueue* evalMsgQp) VL_MT_SAFE;

private:
    friend class VerilatedContext;

    static void endOfThreadMTaskGuts(VerilatedEvalMsgQueue* evalMsgQp) VL_MT_SAFE;

    // Set the last VerilatedContext accessed
    static void lastContextp(VerilatedContext* const contextp) VL_MT_SAFE {
        // Record last access, only for DPI and initial non-threaded contexts
        s_lastContextp.store(contextp, std::memory_order_relaxed);
    }
    // Return the last VerilatedContext accessed
    // Only for when no threaded context due to DPI and initial non-threaded contexts
    // Generally threadContextp() should be called instead
    // The relaxed accesses make the slot race-free, not the context it points to: another
    // thread may change the slot between the two loads below, and a context's constructor
    // records the context before it is fully constructed.
    static VerilatedContext* lastContextp() VL_MT_SAFE_PRETEND {
        // Marked VL_MT_SAFE_PRETEND due to call tree, and use only when non-threaded
        if (VL_UNLIKELY(!s_lastContextp.load(std::memory_order_relaxed))) {
            lastContextp(defaultContextp());
        }
        return s_lastContextp.load(std::memory_order_relaxed);
    }
};

void VerilatedContext::debug(int val) VL_MT_SAFE { Verilated::debug(val); }
int VerilatedContext::debug() VL_MT_SAFE { return Verilated::debug(); }

//=========================================================================
// Data Types

#include "verilated_types.h"

//=========================================================================
// Functions

#include "verilated_funcs.h"

//======================================================================

void VerilatedContext::timeprecision(int value) VL_MT_SAFE {
    if (value < 0) value = -value;  // Stored as 0..15
#if VM_SC
    int sc_prec = 99;
#endif
    {
        const VerilatedLockGuard lock{m_mutex};
        m_s.m_timeprecision = value;
#if VM_SC
        const sc_core::sc_time sc_res = sc_core::sc_get_time_resolution();
        double mult = 1.0;
        for (int i = 0; i < 16; i++) {
            if (sc_res == sc_core::sc_time(mult, sc_core::SC_FS)) {
                sc_prec = 15 - i;
                break;
            }
            mult *= 10.0;
        }
        // SC_AS, SC_ZS, SC_YS not supported as no Verilog equivalent; will error below
#endif
    }
#if VM_SC
    if (VL_UNLIKELY(value != sc_prec)) Verilated::scTimePrecisionError(sc_prec, value);
#endif
}

// Defined here, not in-class: VL_CLOG2_I / VL_FATAL_MT (verilated_funcs.h) are not yet in scope
constexpr uint32_t
VerilatedContext::assertOnMask(VerilatedAssertType_t types,
                               VerilatedAssertDirectiveType_t directives) VL_PURE {
    // Place the directive bits at each selected assertion type's 3-bit group.
    uint32_t mask = 0;
    for (int i = 0; i < std::numeric_limits<VerilatedAssertType_t>::digits; ++i) {
        if (VL_BITISSET_I(types, i)) mask |= directives << (i * ASSERT_DIRECTIVE_TYPE_MASK_WIDTH);
    }
    return mask;
}
template <VerilatedAssertType_t T_Type, VerilatedAssertDirectiveType_t T_Directive>
uint32_t VerilatedContext::assertCtlGet(VerilatedAssertCtlQuery query) const VL_MT_SAFE {
    // A constexpr local forces compile-time evaluation of the mask, which a plain
    // assertOnMask() call does not get from GCC at -Os
    constexpr uint32_t mask = assertOnMask(T_Type, T_Directive);
    if (!mask) return 0;
    // Explicit load(): G++ -Os inlines it but not the implicit conversion.
    switch (query) {  // LCOV_EXCL_BR_LINE
    case VerilatedAssertCtlQuery::ASSERT_CTL_ON: return (m_s.m_assertOn.load() & mask) != 0;
    case VerilatedAssertCtlQuery::ASSERT_CTL_KILL:
        assert(mask && (mask & (mask - 1)) == 0);
        return m_s.m_assertKill[VL_CLOG2_I(mask)].load();
    case VerilatedAssertCtlQuery::ASSERT_CTL_PASS_ON_VACUOUS:
        return (m_s.m_assertPassOnVacuous.load() & mask) != 0;
    case VerilatedAssertCtlQuery::ASSERT_CTL_PASS_ON_NONVACUOUS:
        return (m_s.m_assertPassOnNonvacuous.load() & mask) != 0;
    case VerilatedAssertCtlQuery::ASSERT_CTL_FAIL_ON:
        return (m_s.m_assertFailOn.load() & mask) != 0;
    default:  // LCOV_EXCL_START
        VL_FATAL_MT("", 0, "", "Internal: Bad assertCtlGet query");
        VL_UNREACHABLE;
    }  // LCOV_EXCL_STOP
}

#undef VERILATOR_VERILATED_H_INTERNAL_
#endif  // Guard
