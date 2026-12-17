// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// Code available from: https://verilator.org
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2001-2026 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************
///
/// \file
/// \brief Verilated timing header
///
/// This file is included automatically by Verilator in some of the C++ files
/// it generates if timing features are used.
///
/// This file is not part of the Verilated public-facing API.
/// It is only for internal use.
///
/// See the internals documentation docs/internals.rst for details.
///
//*************************************************************************
#ifndef VERILATOR_VERILATED_TIMING_H_
#define VERILATOR_VERILATED_TIMING_H_

#include "verilated.h"

#include <functional>
#include <limits>
#include <unordered_map>
#include <utility>
#include <vector>

// clang-format off
// Some preprocessor magic to support both Clang and GCC coroutines with both libc++ and libstdc++
#ifdef _LIBCPP_VERSION  // libc++
# if defined(__has_include) && !__has_include(<coroutine>) && __has_include(<experimental/coroutine>)
#  if __clang_major__ > 13  // Clang > 13 warns that coroutine types in std::experimental are deprecated
#   pragma clang diagnostic push
#   pragma clang diagnostic ignored "-Wdeprecated-experimental-coroutine"
#  endif
#  include <experimental/coroutine>
   namespace std {
       using namespace experimental;  // Bring std::experimental into the std namespace
   }
# else
#  include <coroutine>
# endif
#else
# if defined __clang__ && defined __GLIBCXX__ && !defined __cpp_impl_coroutine
#  define __cpp_impl_coroutine 1  // Clang doesn't define this, but it's needed for libstdc++
# endif
# include <coroutine>
# if __clang_major__ < 14
   namespace std {  // Bring coroutine library into std::experimental, as Clang < 14 expects it to be there
       namespace experimental {
           using namespace std;
       }
   }
# endif
#endif
// clang-format on

namespace VerilatedDpiCall {
/// Queue an aborted import for resumption after its exported coroutine is destroyed.
void enqueueAborted(std::function<void()> resume) VL_MT_SAFE;
void resumeAborted() VL_MT_UNSAFE_ONE;
}  // namespace VerilatedDpiCall

//=============================================================================
// VlCoroutineHandle is a non-copyable (but movable) coroutine handle. On resume, the handle is
// cleared, as we assume that either the coroutine has finished and deleted itself, or, if it got
// suspended, another VlCoroutineHandle was created to manage it.

class VlCoroutine;
class VlDelayScheduler;

struct VlPromise final {
    // EVALUATE_DIRECT evaluates a trigger without a post update, as 'wait fork' does
    enum class ListWait : uint8_t { ACTIVE, REACTIVE, EVALUATE, EVALUATE_DIRECT };
    static_assert(sizeof(ListWait) == sizeof(bool) && alignof(ListWait) == alignof(bool),
                  "Do not increase the coroutine frame size for event wait routing");

    std::coroutine_handle<VlPromise>
        m_continuation;  // Coroutine to resume after this one finishes
    VlCoroutine* m_corop = nullptr;  // Pointer to the coroutine return object
    bool m_forever = false;  // Coroutine suspended forever
    ListWait m_listWait = ListWait::ACTIVE;  // Destination when an event list wakes this waiter
    // Orders the coroutine among those awaiting trigger evaluation (see
    // VlDynamicTriggerScheduler::startWait)
    uint64_t m_waitKey = 0;

    ~VlPromise();

    VlCoroutine get_return_object();

    // Never suspend at the start of the coroutine
    std::suspend_never initial_suspend() const { return {}; }

    // Never suspend at the end of the coroutine (thanks to this, the coroutine will clean up
    // after itself)
    std::suspend_never final_suspend() noexcept;

    void unhandled_exception() const { std::abort(); }  // LCOV_EXCL_LINE
    void return_void() const {}
};

// A wait that may skip evaluating its trigger while the variables the trigger reads keep their
// values (see VlDynamicTriggerScheduler::evaluationSkippable). One lives in the frame of each
// coroutine suspended at such a wait; its virtual check, one indirect call per trigger
// evaluation, replaces resuming the coroutine.
class VlSkippableWait VL_NOT_FINAL {
public:
    // If the variables still have the values they had when the trigger was last evaluated
    virtual bool unchanged() const = 0;

protected:
    ~VlSkippableWait() = default;
};

// Variables a trigger reads, each with its value when the trigger was last evaluated: first the
// class and virtual interface handles on the way to the others, then the others. Each is
// compared only if those before it are unchanged, so a variable reached through a handle is only
// read while that handle refers to the same object, which its copy here keeps alive.
template <typename... T_Links>
struct VlSkippableLinks final {
    bool unchanged() const { return true; }
};
template <typename T_Link, typename... T_Links>
struct VlSkippableLinks<T_Link, T_Links...> final {
    const T_Link* const m_linkp;  // The variable
    const T_Link m_value;  // Its value when the trigger was last evaluated
    const VlSkippableLinks<T_Links...> m_rest;  // The variables after it
    explicit VlSkippableLinks(const T_Link& link, const T_Links&... links)
        : m_linkp{&link}
        , m_value{link}
        , m_rest{links...} {}
    bool unchanged() const { return *m_linkp == m_value && m_rest.unchanged(); }
};

// An element, bits or the size selected from variables a trigger reads (see V3Timing), read
// again by 'm_func' rather than through a reference, as its storage may move, or it is not
// stored. Its function is only called while the links before it are unchanged, so it reads
// through the same handles, with the same indices, as when the trigger was last evaluated.
template <typename T_Func>
struct VlComputedLink final {
    const T_Func m_func;  // Reads the value, capturing the frame of the coroutine waiting
    explicit VlComputedLink(const T_Func& func)
        : m_func{func} {}
};
// The link reading the value 'func' returns
template <typename T_Func>
VlComputedLink<T_Func> vl_computed_link(const T_Func& func) {
    return VlComputedLink<T_Func>{func};
}
template <typename T_Func, typename... T_Links>
struct VlSkippableLinks<VlComputedLink<T_Func>, T_Links...> final {
    const T_Func m_func;  // Reads the value
    const decltype(std::declval<const T_Func&>()()) m_value;  // When last evaluated
    const VlSkippableLinks<T_Links...> m_rest;  // The links after it
    explicit VlSkippableLinks(const VlComputedLink<T_Func>& link, const T_Links&... links)
        : m_func{link.m_func}
        , m_value{m_func()}
        , m_rest{links...} {}
    bool unchanged() const { return m_func() == m_value && m_rest.unchanged(); }
};

class VlCoroutineHandle final {
    VL_UNCOPYABLE(VlCoroutineHandle);

    // MEMBERS
    std::coroutine_handle<VlPromise> m_coro;  // The wrapped coroutine handle
    // Data of the suspended process, null if not needed. Not owned: the coroutine's frame owns
    // it for as long as the coroutine exists, as generated code passes awaitables only its own
    // 'vlProcess', and this is cleared once the coroutine resumes or is destroyed. So no owning
    // reference is copied at each suspension.
    VlProcess* m_processp;
#ifdef VL_DEBUG
    std::weak_ptr<VlProcess> m_processCheck;  // Checks that 'm_processp' is still owned
#endif
    VlFileLineDebug m_fileline;  // Source location, for debug
    // The wait the coroutine awaits trigger evaluation for, if it may skip that, else nullptr.
    // Kept here rather than in the frame of every coroutine, as only handles awaiting trigger
    // evaluation have one, and the scheduler checks it without touching the frame.
    VlSkippableWait* m_skipWaitp = nullptr;
    // Scheduler holding the Reactive region queue if a program thread, else nullptr. With it, the
    // handle is five pointers, so a node of the time queue of VlDelayScheduler, a std::multimap
    // node of four pointers, the 8-byte time and the handle, stays in glibc's 96-byte allocation
    // class on 64-bit hosts
    VlDelayScheduler* m_reactivep = nullptr;

    // m_reactivep of the running coroutine, inherited by the handles it suspends with
    static thread_local VlDelayScheduler* t_reactivep;

    void destroy();  // Clean up a nonempty handle, keeping the current process
    // The process, checked to be still owned
    VlProcess* liveProcessp() const {
        VL_DEBUG_IFDEF(assert(!m_processp || !m_processCheck.expired()););
        return m_processp;
    }

public:
    // CONSTRUCTORS
    // Construct with no coroutine, setting the process waiting. Without a coroutine whose frame
    // owns the process, it does not refer to the process.
    // non-explicit:
    // cppcheck-suppress noExplicitConstructor
    VlCoroutineHandle(const VlProcessRef& process)
        : m_coro{nullptr}
        , m_processp{nullptr} {
        if (process) process->state(VlProcess::WAITING);
    }
    VlCoroutineHandle(std::coroutine_handle<VlPromise> coro, VlProcess* processp,
                      VlFileLineDebug fileline, VlDelayScheduler* reactivep = t_reactivep)
        : m_coro{coro}
        , m_processp{processp}
        , m_fileline{fileline}
        , m_reactivep{reactivep} {
        if (m_processp) {
            VL_DEBUG_IFDEF(m_processCheck = m_processp->shared_from_this(););
            m_processp->state(VlProcess::WAITING);
        }
    }
    VlCoroutineHandle(std::coroutine_handle<VlPromise> coro, const VlProcessRef& process,
                      VlFileLineDebug fileline, VlDelayScheduler* reactivep = t_reactivep)
        : VlCoroutineHandle{coro, process.get(), fileline, reactivep} {}
    // Move the handle, leaving a nullptr
    // non-explicit:
    // cppcheck-suppress noExplicitConstructor
    VlCoroutineHandle(VlCoroutineHandle&& moved)
        : m_coro{std::exchange(moved.m_coro, nullptr)}
        , m_processp{std::exchange(moved.m_processp, nullptr)}
#ifdef VL_DEBUG
        , m_processCheck{std::move(moved.m_processCheck)}
#endif
        , m_fileline{moved.m_fileline}
        , m_skipWaitp{std::exchange(moved.m_skipWaitp, nullptr)}
        , m_reactivep{moved.m_reactivep} {
    }
    ~VlCoroutineHandle() {
        if (VL_UNLIKELY(m_coro)) destroy();
    }
    // METHODS
    // Move the handle, leaving a null handle
    auto& operator=(VlCoroutineHandle&& moved) {
        m_coro = std::exchange(moved.m_coro, nullptr);
        m_processp = std::exchange(moved.m_processp, nullptr);
        VL_DEBUG_IFDEF(m_processCheck = std::exchange(moved.m_processCheck, {}););
        m_fileline = moved.m_fileline;
        m_skipWaitp = std::exchange(moved.m_skipWaitp, nullptr);
        m_reactivep = moved.m_reactivep;
        return *this;
    }
    // Destroy the coroutine, if any, as one suspended forever, keeping its process state
    void destroyForever() {
        if (!m_coro) return;
        m_coro.promise().m_forever = true;
        destroy();
        m_coro = nullptr;
    }
    // Resume the coroutine if the handle isn't null and the process isn't killed
    void resume();
    // Resume now if a program thread resumed from a program thread, or a design process
    // resumed from a design process, otherwise defer to the other's region
    void resumeOrDefer();
    static VlDelayScheduler* reactivep() VL_MT_UNSAFE { return t_reactivep; }
    static void reactivep(VlDelayScheduler* reactivep) VL_MT_UNSAFE { t_reactivep = reactivep; }
    // Destroy the coroutines of killed processes in 'handles', keeping the rest in order
    static void dropKilled(std::vector<VlCoroutineHandle>& handles);
    /// Set the event wait list the coroutine waits on, or nullptr once it no longer waits there
    void waitListp(VlEventWaitLink* listp) {
        if (VlProcess* const procp = liveProcessp()) procp->waitListp(listp);
    }
    // The wait the coroutine awaits trigger evaluation for, if it may skip that, else nullptr
    VlSkippableWait* skipWaitp() const { return m_skipWaitp; }
    void skipWaitp(VlSkippableWait* waitp) { m_skipWaitp = waitp; }
    // The wrapped coroutine handle
    std::coroutine_handle<VlPromise> coro() const { return m_coro; }
    /// Frame of the coroutine, nullptr for an empty handle
    void* framep() const { return m_coro ? m_coro.address() : nullptr; }
    /// Process of the coroutine, nullptr if not needed
    VlProcess* processp() const { return liveProcessp(); }
    /// Owning reference to the process of the coroutine, null if not needed. It takes a new
    /// reference, so it is not for every suspension. shared_from_this() cannot throw, as every
    /// process is created owned by a VlProcessRef.
    VlProcessRef process() const {
        VlProcess* const procp = liveProcessp();
        return procp ? procp->shared_from_this() : nullptr;
    }
    // If its process, if any, is waiting, as evaluating a trigger leaves it
    bool waiting() const {
        const VlProcess* const procp = liveProcessp();
        return !procp || procp->state() == VlProcess::WAITING;
    }
    /// True if the process of the coroutine was killed
    bool killed() const {
        const VlProcess* const procp = liveProcessp();
        return procp && procp->state() == VlProcess::KILLED;
    }
    /// Set the slot of the handle on the event wait list the coroutine waits on
    void waitIndex(const uint64_t index) {
        if (VlProcess* const procp = liveProcessp()) procp->waitIndex(index);
    }
    /// Where to resume when this named event's wait list fires.
    VlPromise::ListWait listWait() const { return m_coro.promise().m_listWait; }
    /// Whether the coroutine waits on an event wait list to evaluate its trigger.
    bool listEvaluates() const {
        return listWait() == VlPromise::ListWait::EVALUATE
               || listWait() == VlPromise::ListWait::EVALUATE_DIRECT;
    }
    /// Order of the coroutine among those awaiting trigger evaluation
    uint64_t waitKey() const { return m_coro.promise().m_waitKey; }
#ifdef VL_DEBUG
    void dump() const;
#endif
};
#ifndef VL_DEBUG
static_assert(sizeof(VlCoroutineHandle) == 5 * sizeof(void*),
              "VlCoroutineHandle changed size, see 'm_reactivep'");
#endif

// Where a delayed coroutine waits: the time queue, the #0 queue, forever, for a delay past the
// maximum simulation time, or for a program thread, the Reactive or the Re-Inactive region queue
enum class VlDelayPhase : uint8_t { ACTIVE, INACTIVE, NEVER, FORK_START, REACTIVE, RE_INACTIVE };

#ifdef VL_DEBUG
// Drained vectors of pending updates every VlDelayScheduler keeps to reuse, for tests
class VlDelaySchedulerForTest final {
    friend class VlDelayScheduler;
    static std::atomic<size_t> s_nbaFree;

public:
    static size_t nbaFree() { return s_nbaFree.load(std::memory_order_relaxed); }
};
#endif

//=============================================================================
// VlDelayScheduler stores coroutines to be resumed at a certain simulation time. If the current
// time is equal to a coroutine's resume time, the coroutine gets resumed.

class VlDelayScheduler final {
    // TYPES
    // Time-sorted queue of timestamps and handles
    using VlDelayedCoroutineQueue = std::multimap<uint64_t, VlCoroutineHandle>;
    // Awaitable of delay() and forkStart()
    struct DelayAwaitable final {
        VlDelayScheduler& sched;  // Scheduler to suspend in
        VlProcess* const processp;  // Data of the suspended process, null if not needed
        const uint64_t time;  // Resumption time, for the ACTIVE phase
        const VlDelayPhase phase;
        const VlFileLineDebug fileline;

        bool await_ready() const { return false; }  // Always suspend
        void await_suspend(std::coroutine_handle<VlPromise> coro) {
            if (phase == VlDelayPhase::ACTIVE) {
                sched.m_queue.emplace(time, VlCoroutineHandle{coro, processp, fileline});
            } else if (VL_UNLIKELY(phase == VlDelayPhase::FORK_START)) {
                sched.m_forkStarts.push_back(
                    sched.m_queue.emplace(time, VlCoroutineHandle{coro, processp, fileline}));
            } else if (phase == VlDelayPhase::INACTIVE) {
                sched.m_zeroDelayed.emplace_back(VlCoroutineHandle{coro, processp, fileline});
            } else if (phase == VlDelayPhase::REACTIVE) {
                sched.deferReactive(VlCoroutineHandle{coro, processp, fileline});
            } else if (phase == VlDelayPhase::RE_INACTIVE) {
                sched.m_reInactive.emplace_back(VlCoroutineHandle{coro, processp, fileline});
            } else {
                coro.promise().m_forever = true;
                sched.m_forevered.emplace_back(VlCoroutineHandle{coro, processp, fileline});
            }
        }
        void await_resume() const {}
    };

    // What to do with a pending update of a nonblocking assignment: perform it when due, release
    // it when dropped at $finish, or free it with the scheduler, after the closure pools may be
    // freed, which free the closures themselves
    enum class NbaAction : uint8_t { PERFORM, RELEASE, FREE };
    // The pending update of a nonblocking assignment with an intra-assignment delay: its closure,
    // to enqueue to its NBA queue when due (see delayedNba), or the coroutine of the update, to
    // resume when due (see delayNba)
    struct NbaUpdate final {
        // Acts on the update, of the scheduler
        void (*m_funcp)(VlDelayScheduler& sched, const NbaUpdate& update, NbaAction action);
        void* m_queuep;  // The NBA queue of the closure
        void* m_poolp;  // The pool the closure was taken from
        void* m_closurep;  // The closure, or the VlCoroutineHandle of the coroutine
    };
    // The pending updates due at a time, in the order they were scheduled: the first held here,
    // as many times have just one, then the rest
    struct NbaUpdates final {
        NbaUpdate m_first{};  // The first, if m_funcp is set
        std::unique_ptr<std::vector<NbaUpdate>> m_restp;  // The rest, if any
    };
    // Awaitable of delayNba()
    struct NbaDelayAwaitable final {
        VlDelayScheduler& sched;  // Scheduler to suspend in
        VlProcess* const processp;  // Data of the suspended process, null if not needed
        const uint64_t time;  // Due time
        const VlDelayPhase phase;
        const VlFileLineDebug fileline;

        // Not suspending for a zero delay with no update due now still pending
        bool await_ready() const {
            return phase == VlDelayPhase::INACTIVE && !sched.nbaUpdatesDue();
        }
        void await_suspend(std::coroutine_handle<VlPromise> coro) {
            if (VL_UNLIKELY(phase == VlDelayPhase::NEVER)) {
                coro.promise().m_forever = true;
                sched.m_forevered.emplace_back(VlCoroutineHandle{coro, processp, fileline});
                return;
            }
            VlCoroutineHandle* const handlep = new VlCoroutineHandle{coro, processp, fileline};
            sched.scheduleNba(time, NbaUpdate{&coroutineNba, nullptr, nullptr, handlep});
        }
        void await_resume() const {}
    };

    // MEMBERS
    VerilatedContext& m_context;  // Context to get current time from
    VlDelayedCoroutineQueue m_queue;  // Coroutines to be restored at a certain simulation time
    // Pending updates of nonblocking assignments by the time they are due, each time in the order
    // they were scheduled, also those keeping a coroutine. A time with none keeps its time slot
    // (see keepNbaTimeSlot).
    std::map<uint64_t, NbaUpdates> m_nbaQueue;
    // The updates of m_nbaQueue due at m_nbaLastTime, where most are scheduled, or nullptr
    NbaUpdates* m_nbaLastp = nullptr;
    uint64_t m_nbaLastTime = 0;
    // A few drained vectors of m_nbaQueue, to reuse their storage (see enqueueDueNbaUpdates)
    std::vector<std::unique_ptr<std::vector<NbaUpdate>>> m_nbaFree;
    // The delays in ticks, by their index, of the time slots to keep at the end of this evaluation
    // (see keepNbaTimeSlot), the bits of their indices set in m_keptNbaSlots
    uint32_t m_keptNbaSlots = 0;
    static_assert(VL_NBA_KEPT_DELAYS <= 32, "A bit of m_keptNbaSlots for each kept delay");
    std::array<uint64_t, VL_NBA_KEPT_DELAYS> m_keptNbaTicks;
    std::vector<VlCoroutineHandle> m_zeroDelayed;  // Coroutines waiting for #0
    // Forked processes queued to start when the process forking them returns
    std::vector<VlDelayedCoroutineQueue::iterator> m_forkStarts;
    bool m_collectForkStarts = false;  // Forked processes start when the forking one returns
    std::vector<VlDelayedCoroutineQueue::iterator> m_forkStartsSwap;  // Being started now
    // Coroutines that waited for #0 and are being resumed now. As member to avoid reallocations
    std::vector<VlCoroutineHandle> m_zeroDelayesSwap;
    std::vector<VlCoroutineHandle> m_reactive;  // Program threads to resume in Reactive region
    // Program threads to resume after a #0, once promoted to the Reactive region with the
    // events of the Re-Inactive region
    std::vector<VlCoroutineHandle> m_reInactive;
    // Program threads being resumed in the Reactive region. As member to avoid reallocations
    std::vector<VlCoroutineHandle> m_reactiveSwap;
    // The Re-NBA queue a delayed update was enqueued to when due, outside the reactive region
    // set, and the function to set its commit trigger again there (see reClosureNba)
    void* m_reNbaQueuep = nullptr;
    void (*m_reNbaRearmp)(void* queuep) = nullptr;
    std::vector<VlCoroutineHandle>
        m_forevered;  // Coroutines that never resume (wait(0), delay past max time), to be freed.
    // Their callers are freed recursively through m_continuation.
    //
    // NOTE: it would be possible to clean up forevered coroutines immedietely without storing
    // them, but it involves a lot of nasty edge cases. Defering cleanup to end of eval step
    // simplifies logic a lot by ensuring that whole "coroutine stack" was already suspended.
public:
    // CONSTRUCTORS
    explicit VlDelayScheduler(VerilatedContext& context)
        : m_context{context} {}
    ~VlDelayScheduler();
    // METHODS
    // Resume coroutines waiting for the current simulation time
    void resume();
    // Resume coroutines waiting for #0
    void resumeZeroDelay();
    // Resume program threads pending in the Reactive region, returns if any
    bool resumeReactive();
    // Defer a program thread to the Reactive region
    void deferReactive(VlCoroutineHandle&& handle) { m_reactive.emplace_back(std::move(handle)); }
    // Promote the program threads waiting after a #0 to the Reactive region, in order
    void promoteReInactive();
    // Defer a design process resumed by a program thread to the Active region
    void deferActive(VlCoroutineHandle&& handle) {
        m_queue.emplace(m_context.time(), std::move(handle));
    }
    // Returns the simulation time of the next time slot (aborts if there are no delayed
    // coroutines or pending NBA updates)
    uint64_t nextTimeSlot() const;
    // Are there no delayed coroutines awaiting, nor pending NBA updates?
    bool empty() const { return m_queue.empty() && m_zeroDelayed.empty() && m_nbaQueue.empty(); }
    // Are there coroutines to resume, or NBA updates due, at the current simulation time?
    bool awaitingCurrentTime() const {
        return !m_context.gotFinish()
               && ((!m_queue.empty() && (m_queue.cbegin()->first <= m_context.time()))
                   || (!m_nbaQueue.empty() && (m_nbaQueue.cbegin()->first <= m_context.time())));
    }
    // Are there coroutines to resume in the inactive region after a #0 delay?
    bool awaitingZeroDelay() const { return !m_context.gotFinish() && !m_zeroDelayed.empty(); }
    // Are there program threads to resume in the Reactive region?
    bool awaitingReactive() const { return !m_context.gotFinish() && !m_reactive.empty(); }
    // Are there program threads waiting after a #0 for the Re-Inactive region?
    bool awaitingReInactive() const { return !m_context.gotFinish() && !m_reInactive.empty(); }
    // Free the coroutines that never resume, and once $finish was called, the pending NBA updates
    void cleanupForevered() {
        m_forevered.clear();
        if (m_keptNbaSlots) keepNbaTimeSlots();
        if (VL_UNLIKELY(m_context.gotFinish()) && (!m_nbaQueue.empty() || !m_nbaFree.empty())) {
            dropNbaUpdates();
        }
    };
#ifdef VL_DEBUG
    void dump() const;
#endif
private:
    // The phase of a delay of 'value' units of 'ticksPerUnit' ticks each, and its time for the
    // ACTIVE phase
    VlDelayPhase delayPhase(uint64_t value, uint64_t ticksPerUnit, uint64_t& time) const {
        constexpr uint64_t MAX_TIME = std::numeric_limits<uint64_t>::max();
        const uint64_t now = m_context.time();
        const uint64_t ticks = value * ticksPerUnit;
        time = now + ticks;
        if (value == 0) return VlDelayPhase::INACTIVE;
        if (VL_UNLIKELY((ticksPerUnit != 1 && value > MAX_TIME / ticksPerUnit)
                        || ticks > MAX_TIME - now)) {
            // Resumption time not representable in 64-bit time (IEEE 1800-2023 9.4.1)
            return VlDelayPhase::NEVER;
        }
        return VlDelayPhase::ACTIVE;
    }
    // Enqueue the NBA updates due at the current simulation time. Not inlined, so the loop of
    // resume() resuming coroutines compiles as without it.
    VL_ATTR_NOINLINE void enqueueDueNbaUpdates();
    // Release the pending NBA updates, as they are dropped at $finish
    void dropNbaUpdates();
    // Are there NBA updates due at the current simulation time still pending, as the delay
    // scheduler did not resume yet?
    bool nbaUpdatesDue() const {
        return !m_nbaQueue.empty() && m_nbaQueue.cbegin()->first <= m_context.time();
    }
    template <typename T_Queue, typename T_Pool, typename T_Closure>
    static void closureNba(VlDelayScheduler&, const NbaUpdate& update, NbaAction action) {
        T_Closure* const closurep = static_cast<T_Closure*>(update.m_closurep);
        if (action == NbaAction::PERFORM) {
            static_cast<T_Queue*>(update.m_queuep)->enqueue(closurep);
        } else if (action == NbaAction::RELEASE) {
            static_cast<T_Pool*>(update.m_poolp)->release(*closurep);
        }
    }
    // A Re-NBA closure is enqueued when due, as the others, before the reactive region set
    // executes any Re-NBA in that time slot. The queue then commits it in the reactive region
    // set, once its commit trigger, noted then in the active region set, is set again there.
    template <typename T_Queue, typename T_Pool, typename T_Closure>
    static void reClosureNba(VlDelayScheduler& sched, const NbaUpdate& update, NbaAction action) {
        closureNba<T_Queue, T_Pool, T_Closure>(sched, update, action);
        if (action == NbaAction::PERFORM) {
            sched.m_reNbaQueuep = update.m_queuep;
            sched.m_reNbaRearmp = &rearmReNbaQueue<T_Queue>;
        }
    }
    template <typename T_Queue>
    static void rearmReNbaQueue(void* queuep) {
        static_cast<T_Queue*>(queuep)->rearmCommitTrigger();
    }
    static void coroutineNba(VlDelayScheduler& sched, const NbaUpdate& update, NbaAction action);
    // See delayedNba, enqueueing 'closure' to 'queue' when due, then acted on by 'funcp'
    template <typename T_Queue, typename T_Pool, typename T_Closure>
    void delayClosure(uint64_t value, uint64_t ticksPerUnit, T_Queue& queue, T_Pool& pool,
                      T_Closure& closure,
                      void (*funcp)(VlDelayScheduler& sched, const NbaUpdate& update,
                                    NbaAction action)) VL_MT_UNSAFE_ONE {
        uint64_t time;
        const VlDelayPhase phase = delayPhase(value, ticksPerUnit, time);
        if (VL_UNLIKELY(phase == VlDelayPhase::NEVER)) {
            pool.release(closure);
            return;
        }
        if (phase == VlDelayPhase::INACTIVE && !nbaUpdatesDue()) {
            queue.enqueue(&closure);
            return;
        }
        scheduleNba(time, NbaUpdate{funcp, &queue, &pool, &closure});
    }
    // The updates due at 'time', created empty if none
    NbaUpdates& nbaUpdatesAt(uint64_t time) {
        if (VL_LIKELY(m_nbaLastp && m_nbaLastTime == time)) return *m_nbaLastp;
        return newNbaUpdatesAt(time);
    }
    NbaUpdates& newNbaUpdatesAt(uint64_t time);
    // Keep the time slots of keepNbaTimeSlot in this evaluation
    void keepNbaTimeSlots();
    void scheduleNba(uint64_t time, const NbaUpdate& update) {
        NbaUpdates& updates = nbaUpdatesAt(time);
        if (VL_LIKELY(updates.m_restp)) {
            updates.m_restp->push_back(update);
        } else if (!updates.m_first.m_funcp) {
            updates.m_first = update;
        } else {
            newNbaRest(updates).push_back(update);
        }
    }
    // The vector holding the rest of 'updates', after the first
    std::vector<NbaUpdate>& newNbaRest(NbaUpdates& updates);

public:
    // Used by coroutines for co_awaiting a delay of 'value' units of 'ticksPerUnit' ticks each
    auto delay(uint64_t value, uint64_t ticksPerUnit, const VlProcessRef& process,
               const char* filename = VL_UNKNOWN_FILENAME, int lineno = 0) {
        uint64_t time;
        VlDelayPhase phase = delayPhase(value, ticksPerUnit, time);
        // A program thread resumes from #0 in the Re-Inactive region, in order
        if (phase == VlDelayPhase::INACTIVE && VlCoroutineHandle::reactivep()) {
            phase = VlDelayPhase::RE_INACTIVE;
        }
        return DelayAwaitable{*this, process.get(), time, phase,
                              VlFileLineDebug{filename, lineno}};
    }
    // Enqueue 'closure', taken from 'pool', to the NBA queue 'queue' after a delay of 'value'
    // units of 'ticksPerUnit' ticks each: the update of a nonblocking assignment with an
    // intra-assignment delay (IEEE 1800-2023 9.4.5). Updates are enqueued in the order their
    // assignments executed (IEEE 1800-2023 4.6): one due later before the coroutines resuming
    // then (see resume), and one with a zero delay, due in the current time step, at once
    // (IEEE 1800-2023 4.9.4), unless updates due now are still pending, then after them. One
    // never due is released.
    template <typename T_Queue, typename T_Pool, typename T_Closure>
    void delayedNba(uint64_t value, uint64_t ticksPerUnit, T_Queue& queue, T_Pool& pool,
                    T_Closure& closure) VL_MT_UNSAFE_ONE {
        delayClosure(value, ticksPerUnit, queue, pool, closure,
                     &closureNba<T_Queue, T_Pool, T_Closure>);
    }
    // The same, for an update that is a Re-NBA if 'reNba' (see V3Delayed), enqueued to the Re-NBA
    // queue 'reQueue' then, so committed after the Reactive region of the time slot it is due
    // in, with the other Re-NBAs, in the order they were executed (IEEE 1800-2023 4.4.2.8, 4.6)
    template <typename T_Queue, typename T_Pool, typename T_Closure>
    void delayedNba(uint64_t value, uint64_t ticksPerUnit, T_Queue& reQueue, bool reNba,
                    T_Queue& queue, T_Pool& pool, T_Closure& closure) VL_MT_UNSAFE_ONE {
        if (reNba) {
            delayClosure(value, ticksPerUnit, reQueue, pool, closure,
                         &reClosureNba<T_Queue, T_Pool, T_Closure>);
        } else {
            delayClosure(value, ticksPerUnit, queue, pool, closure,
                         &closureNba<T_Queue, T_Pool, T_Closure>);
        }
    }
    // Is a program thread running, whose nonblocking assignments are Re-NBAs?
    static bool inProgram() VL_MT_UNSAFE { return VlCoroutineHandle::reactivep(); }
    // An update of a nonblocking assignment with an intra-assignment delay of 'ticks' ticks, the
    // delay of index 'index' (see V3Timing), is due later, but may not be scheduled, as it would
    // not change the value of its target. The time slot it is due in is kept at the end of the
    // evaluation, as the update may be all that makes that time slot, which is observable, e.g.
    // as the time simulation ends.
    void keepNbaTimeSlot(uint32_t index, uint64_t ticks) VL_MT_UNSAFE_ONE {
        m_keptNbaTicks[index] = ticks;
        m_keptNbaSlots |= uint32_t{1} << index;
    }
    // Used by the coroutine of the update of a nonblocking assignment for co_awaiting its delay
    // of 'value' units of 'ticksPerUnit' ticks each, ordered with the other updates as by
    // delayedNba
    auto delayNba(uint64_t value, uint64_t ticksPerUnit, const VlProcessRef& process,
                  const char* filename = VL_UNKNOWN_FILENAME, int lineno = 0) {
        uint64_t time;
        const VlDelayPhase phase = delayPhase(value, ticksPerUnit, time);
        return NbaDelayAwaitable{*this, process.get(), time, phase,
                                 VlFileLineDebug{filename, lineno}};
    }
    // Used by coroutines for co_awaiting the start of a forked process, which resumes in the
    // active region of the current time slot, or forked by a program thread, in the Reactive
    // region in order
    auto forkStart(const VlProcessRef& process, const char* filename = VL_UNKNOWN_FILENAME,
                   int lineno = 0) {
        const VlDelayPhase phase = m_collectForkStarts              ? VlDelayPhase::FORK_START
                                   : VlCoroutineHandle::reactivep() ? VlDelayPhase::REACTIVE
                                                                    : VlDelayPhase::ACTIVE;
        return DelayAwaitable{*this, process.get(), m_context.time(), phase,
                              VlFileLineDebug{filename, lineno}};
    }

    // Used by program threads for starting in the Reactive region, which they inherit from then
    auto reactive(const VlProcessRef& process, const char* filename = VL_UNKNOWN_FILENAME,
                  int lineno = 0) {
        struct Awaitable final {
            VlProcess* const processp;  // Data of the suspended process, null if not needed
            VlDelayScheduler& sched;
            VlFileLineDebug fileline;

            bool await_ready() const { return false; }  // Always suspend
            void await_suspend(std::coroutine_handle<VlPromise> coro) {
                sched.deferReactive(VlCoroutineHandle{coro, processp, fileline, &sched});
            }
            void await_resume() const {}
        };
        return Awaitable{process.get(), *this, VlFileLineDebug{filename, lineno}};
    }
    // Make the processes forked from now on start when the forking process returns, which
    // calls resumeForkStarts
    void collectForkStarts() { m_collectForkStarts = true; }
    // Start the processes forked since collectForkStarts, and those they fork before suspending
    void resumeForkStarts();

    // Helper awaitable func for suspending coroutines forever.
    // Used for constant wait statements.
    auto waitForever(const VlProcessRef& process, const char* filename = VL_UNKNOWN_FILENAME,
                     int lineno = 0) {
        VL_DEBUG_IF(
            VL_DBG_MSGF("             Awaiting join of fork at: %s:%d\n", filename, lineno););
        struct Awaitable final {
            VlProcess* const processp;  // Data of the suspended process, null if not needed
            std::vector<VlCoroutineHandle>& forevered;
            VlFileLineDebug fileline;

            bool await_ready() { return false; }
            void await_suspend(std::coroutine_handle<VlPromise> coro) {
                coro.promise().m_forever = true;
                forevered.emplace_back(VlCoroutineHandle{coro, processp, fileline});
            }
            void await_resume() const {}  // LCOV_EXCL_LINE
        };
        return Awaitable{process.get(), m_forevered, VlFileLineDebug{filename, lineno}};
    }
};

//=============================================================================
// VlTriggerScheduler stores coroutines to be resumed by a trigger. It does not keep track of its
// trigger, relying on calling code to resume when appropriate. Coroutines are kept in three stages
// - 'awaiting', 'fired' and 'toResume'. Whenever a coroutine is suspended, it lands in the
// 'awaiting' stage. Only when ready() is called, these coroutines get moved to the 'fired' stage.
// When moveToResumeQueue() is begin called all coroutines from 'ready' are moved to 'toResume'.
// That's when they can be resumed. This is done to avoid resuming processes before they start
// waiting.

class VlTriggerScheduler final {
    friend class VlDynamicTriggerScheduler;

    // TYPES
    using VlCoroutineVec = std::vector<VlCoroutineHandle>;

    // MEMBERS
    VlCoroutineVec m_awaiting;  // Coroutines suspended before ready() was called
                                // (not resumable)
    VlCoroutineVec m_fired;  // Coroutines that were triggered (all coros from m_awaiting are moved
                             // here in ready())
    VlCoroutineVec m_toResume;  // Coroutines to resume in next resumePrep()
                                // - moved here in commit()

public:
    // METHODS
    // Resumes all coroutines from the m_toResume
    void resume(const char* eventDescription = VL_UNKNOWN_FILENAME);
    // Moves all coroutines from m_fired to m_toResume
    void moveToResumeQueue(const char* eventDescription = VL_UNKNOWN_FILENAME);
    // Moves all coroutines from m_awaiting to m_fired
    void ready(const char* eventDescription = VL_UNKNOWN_FILENAME);
    // Are there no coroutines awaiting?
    bool empty() const { return m_fired.empty() && m_awaiting.empty(); }
#ifdef VL_DEBUG
    void dump(const char* eventDescription) const;
#endif
    // Used by coroutines for co_awaiting a certain trigger
    auto trigger(bool ready, const VlProcessRef& process,
                 const char* eventDescription = VL_UNKNOWN_FILENAME,
                 const char* filename = VL_UNKNOWN_FILENAME, int lineno = 0) {
        VL_DEBUG_IF(VL_DBG_MSGF("         Suspending process waiting for %s at %s:%d\n",
                                eventDescription, filename, lineno););
        struct Awaitable final {
            VlCoroutineVec& suspended;  // Coros waiting on trigger
            VlProcess* const processp;  // Data of the suspended process, null if not needed
            VlFileLineDebug fileline;

            bool await_ready() const { return false; }  // Always suspend
            void await_suspend(std::coroutine_handle<VlPromise> coro) {
                // Killed processes stay here until the event fires, which may never happen
                if (suspended.size() == suspended.capacity()) {
                    VlCoroutineHandle::dropKilled(suspended);
                }
                suspended.emplace_back(coro, processp, fileline);
            }
            void await_resume() const {}
        };
        // A program thread suspends after this 'act' iteration's triggers were evaluated, so
        // only resume it when they fire, else resuming it would be the next iteration's cause
        const bool commit = ready && !VlCoroutineHandle::reactivep();
        return Awaitable{commit ? m_fired : m_awaiting, process.get(),
                         VlFileLineDebug{filename, lineno}};
    }
};

//=============================================================================
// VlDynamicTriggerScheduler is used for cases where triggers cannot be statically referenced and
// evaluated. Coroutines that make use of this scheduler must adhere to a certain procedure:
//     __Vtrigger = 0;
//     <locals and inits required for trigger eval>
//     while (!__Vtrigger) {
//         co_await __VdynSched.evaluation();
//         <pre updates>;
//         __Vtrigger = <trigger eval>;
//         __VdynShed.anyTriggered(__Vtrigger);
//         [optionally] co_await __VdynSched.postUpdate();
//         <post updates>;
//     }
//    co_await __VdynSched.resumption();
// The coroutines get resumed at trigger evaluation time, evaluate their local triggers, optionally
// await the post update step, and if the trigger is set, await proper resumption in the 'act' eval
// step.
// A coroutine waiting only on a named event instead waits on the event's wait list via
// co_await __VdynSched.eventTrigger(event) (IEEE 1800-2023 15.5). It is not resumed before the
// event fires; the next evaluate() after that moves the waiters to the resumption step, in the
// order they started waiting.
// A std::mailbox waits on its wait queues the same way, via co_await
// __VdynSched.queueWait(queue), but each wake resumes only the first waiter (see VlWaitQueue).
// A 'wait fork' awaits co_await __VdynSched.forkEvaluation(vlProcess->forkDoneEvent()) instead
// of evaluation(), as its trigger can only be set after a child of its process completes, which
// fires that event, and is then resumed as eventEvaluation() resumes its waiters.
// A coroutine waiting only on a clocking block event of a virtual interface, or on an event of a
// class object, through tracked handles (see V3Timing), awaits co_await
// __VdynSched.eventEvaluation(event) instead of evaluation() while the handles are set. Its
// trigger can only be set after the event fires, or after a tracked handle is written, which calls
// handlesWritten(). So only the next evaluate() after either resumes it to evaluate its trigger as
// usual, among the coroutines awaiting evaluation() in the order it would have been resumed in had
// it awaited evaluation() (see startWait), so all triggers are evaluated, and all coroutines
// resumed, in the same order.
// A coroutine whose trigger reads one value that stays in place, an element of an unpacked array
// or a variable, and otherwise only tracked variables, calls __VdynSched.evaluationWatched(...)
// instead once it evaluated its trigger, then awaits co_await __VdynSched.stagedAwait(). Its
// trigger can only be set after the value changed, or after a tracked variable it reads changed.
// So only the next evaluate() after either, which compares the value with its copy (see
// compareWatches), resumes it to evaluate its trigger, as above.

class VlDynamicTriggerScheduler;
class VlWaitQueue;

/// Processes waiting on one named event, or on one wait queue. A wait list is live while
/// 'm_eventp' or 'm_queuep' is set. Logic in parallel MTasks only uses notify() and
/// notifyOne() (see VlEventWaitLink), and writes what a wait queue has available (see
/// 'm_available').
struct VlEventWaitList final : public VlEventWaitLink {
    std::shared_ptr<VlEvent> m_keepp;  // Keeps an assignable event's storage alive
    std::vector<VlCoroutineHandle> m_waiters;  // Waiting coroutines in order, or empty slots
    size_t m_emptySlots = 0;  // Slots left empty by dropped killed or selected waiters
    // Order in which the list got its first waiter to resume (see addWaiter, wakePending)
    uint64_t m_seq = 0;
    size_t m_resumers = 0;  // Waiters in its slots to resume, not to evaluate, when it fires
    bool m_evaluatorsListed = false;  // In the scheduler's 'm_evaluatorLists'
    // Slots of the waiters to evaluate, which may have been left empty since, in order
    std::vector<size_t> m_evaluatorSlots;
    // Wait queue waited on, while the list is live; its waiters keep the class object owning
    // it alive, and whichever of the two goes first unlinks the other (see ~VlWaitQueue)
    const VlWaitQueue* m_queuep = nullptr;
    VlDynamicTriggerScheduler* m_schedp = nullptr;  // Scheduler owning the list
    size_t m_headSlot = 0;  // Slots before this one are empty, or have killed waiters
    void* m_selectedFramep = nullptr;  // Frame of the waiter selected to resume, if any
    size_t m_selectedSlot = 0;  // Slot the selected waiter takes back if it waits again
    VlProcessRef m_selectedProcess;  // The selected waiter's process, unlinked when finishing
    // Messages or room the wait queue has, as its mailbox last told, with 'm_availTag' and
    // 'm_availAtEval'. Written by logic in parallel MTasks too, but for different mailboxes,
    // with lists of their own, and read once the MTasks finished (see VlWaitQueue::wake).
    IData m_available = 0;
    // Of each slot of a wait queue, the trigger evaluation that started last before the waiter
    // in it started waiting (see VlDynamicTriggerScheduler::queueEligible)
    std::vector<uint64_t> m_enrolledAt;
    uint64_t m_availTag = 0;  // Trigger evaluation that 'm_availAtEval' is for
    bool m_availAtEval = false;  // If something was available at that trigger evaluation
};

/// The tracked variables a waiter of a watched value read (see VlSkippableLinks), kept out of
/// its frame while it waits
struct VlWatchLinksBase VL_NOT_FINAL : public VlSkippableWait {
    virtual ~VlWatchLinksBase() = default;
    virtual size_t bytes() const = 0;  // Size of the object
};
template <typename... T_Links>
struct VlWatchLinks final : public VlWatchLinksBase {
    const VlSkippableLinks<T_Links...> m_links;  // The tracked variables read
    explicit VlWatchLinks(const T_Links&... links)
        : m_links{links...} {}
    bool unchanged() const override { return m_links.unchanged(); }
    size_t bytes() const override { return sizeof(VlWatchLinks); }
};

/// A waiter of a watched value
struct VlWatchWaiter final {
    VlCoroutineHandle m_coro{VlProcessRef{}};  // The coroutine, whose skipWaitp() is its links
    uint64_t m_key = 0;  // Its wait key (see startWait), so waking it does not read its frame
    IData* m_pollsp = nullptr;  // Its evaluations left to poll plus one, in its frame
    QData* m_sitep = nullptr;  // The evaluation the waits of its site poll until (see watchPolls)
};

/// A waiter taken from a watched value
struct VlWatchWoken final {
    VlCoroutineHandle m_coro;  // The coroutine
    uint64_t m_key;  // Its wait key
    size_t m_from;  // The index of the watch it was taken from
};

/// A value waited on through evaluationWatched(): an element of an unpacked array, or a
/// variable, which stays in place while watched. At each trigger evaluation it is compared with
/// the value its waiters read, so they only evaluate their triggers once it changed (see
/// VlDynamicTriggerScheduler::compareWatches). Its waiters are kept in it, the first in place.
struct VlValueWatch final {
    const void* m_valuep = nullptr;  // The value
    uint64_t m_copy = 0;  // The value its waiters read
    uint8_t m_bytes = 0;  // Bytes of the value: 1, 2, 4 or 8
    uint32_t m_count = 0;  // Waiters
    uint64_t m_waitedAt = 0;  // The last trigger evaluation a waiter started waiting on it
    VlWatchWaiter m_first;  // The first waiter
    std::vector<VlWatchWaiter> m_more;  // The others
    // A value changed within POLL_AGE trigger evaluations after a waiter started waiting on it
    // changes too often for watching to cost less than evaluating the trigger at each one, so
    // its waiters evaluate their triggers at the next POLL_EVALS trigger evaluations
    static constexpr uint64_t POLL_AGE = 4;
    // As POLL_AGE, for waiters whose links changed: they wait on another value next, which
    // costs more than waiting on the same one again
    static constexpr uint64_t POLL_AGE_LINKS = 16;
    static constexpr IData POLL_EVALS = 4096;

    VlWatchWaiter& waiter(size_t slot) { return slot ? m_more[slot - 1] : m_first; }
    // The value at 'valuep' of 'bytes' bytes, of the integral type of that size
    static uint64_t valueOf(const void* valuep, uint8_t bytes) {
        switch (bytes) {
        case 1: return *static_cast<const CData*>(valuep);
        case 2: return *static_cast<const SData*>(valuep);
        case 4: return *static_cast<const IData*>(valuep);
        default: return *static_cast<const QData*>(valuep);
        }
    }
};

/// A waiting queue of a std::mailbox, internal to the std package (see verilated_std.sv). Its
/// processes wait their turn in arrival order on a wait list of the timing scheduler. A wake
/// selects only the first waiter to resume, and no other until the selected one waits again or
/// releases its turn, so the waiters keep their order, as the waiting queue of a mailbox is
/// first-in first-out (IEEE 1800-2023 15.4.5). The wait list is runtime state of the
/// scheduler, not of the design, so the methods are const. A copy has no waiters.
class VlWaitQueue final {
    friend class VlDynamicTriggerScheduler;
    mutable VlEventWaitList* m_listp = nullptr;  // Wait list of the waiting processes, if any
#ifdef VL_DEBUG
    static std::atomic<size_t> s_maxSlotsForTest;  // See maxSlotsForTest()
#endif

public:
    // CONSTRUCTORS
    VlWaitQueue() = default;
    VlWaitQueue(const VlWaitQueue&) {}
    VlWaitQueue& operator=(const VlWaitQueue&) = delete;
    ~VlWaitQueue() {
        if (VL_UNLIKELY(m_listp)) m_listp->m_queuep = nullptr;
    }

    // METHODS
    /// If the queue has a wait list, which then needs to be told what is available. It is
    /// created when nothing is.
    bool listed() const { return m_listp; }
#ifdef VL_DEBUG
    // Most slots that the wait list of any wait queue had, of the waiting processes and of the
    // ones that took their turn and were not compacted yet, once a waiter was added, in any
    // model of the process, which may run on other threads. For tests only.
    static size_t maxSlotsForTest() { return s_maxSlotsForTest.load(std::memory_order_relaxed); }
#endif
    /// Wake the first waiter, for a message or room added, leaving 'available', unless one
    /// selected before has not taken its turn yet. Called only if listed(), as take(). Logic
    /// in parallel MTasks may call it, like VlEvent::fire(), as the scheduler then only reads
    /// the state of the queue, apart from its availability bookkeeping, which is of the queue,
    /// and calls notifyOne() of its list, which is thread safe (see
    /// VlDynamicTriggerScheduler::queueWake). Concurrent accesses to one mailbox are not safe.
    inline void wake(IData available) const;
    /// Tell a message or room taken without waiting, leaving 'available'. Called like wake().
    inline void take(IData available) const;
    /// End the turn of the selected waiter, a process that waited, as it proceeds, and pass
    /// it on to the next waiter if 'remaining' messages or room are left. Called only by that
    /// waiter, so the queue has a wait list, while resuming, as no MTask runs in parallel.
    inline void release(IData remaining) const;
};

class VlDynamicTriggerScheduler final {
    friend class VlWaitQueue;

    // TYPES
    using VlCoroutineVec = std::vector<VlCoroutineHandle>;

    // MEMBERS
    bool m_anyTriggered = false;  // If true, at least one trigger was set
    bool m_skippable = false;  // A coroutine awaits trigger evaluation it may skip
    bool m_resuming = false;  // Resuming the coroutines whose triggers were set (see resume)
    bool m_evaluating = false;  // Evaluating the triggers (see evaluate)
    // Set only when registering a wait, and used only when draining events. Both happen
    // with no parallel MTasks; notification from parallel MTasks never reads this pointer.
    VlTriggerScheduler* m_reactiveSchedp = nullptr;
    uint64_t m_evals = 0;  // Trigger evaluations, which tag the state of wait queues
    // Waiters a turn was passed to in this resume(), and their lists, which resume right
    // after the coroutine passing it, in order
    std::deque<std::pair<VlCoroutineHandle, VlEventWaitList*>> m_passedTo;
    // Index in 'm_triggered' of each waiter selected on a wait queue, and its list, in order
    std::vector<std::pair<size_t, VlEventWaitList*>> m_selectedWaiters;
    VlCoroutineVec m_suspended;  // Suspended coroutines awaiting trigger evaluation
    VlCoroutineVec m_evaluated;  // Coroutines currently being evaluated (for evaluate())
    VlCoroutineVec m_triggered;  // Coroutines whose triggers were set, and are awaiting resumption
    VlCoroutineVec m_post;  // Coroutines awaiting the post update step (only relevant for triggers
                            // with destructive post updates, e.g. named events)
    // The wait lists are only changed while no MTask runs in parallel; only the pending chain
    // is pushed onto in parallel (see VlEventWaitLink)
    std::deque<VlEventWaitList> m_waitLists;  // All event wait lists, live or free (stable)
    std::vector<VlEventWaitList*> m_freeWaitLists;  // Event wait lists that are not live
    // Wait lists that have had waiters to evaluate since the last takeHandleWaiters(), or kept
    // some then, so only these are scanned after a handle write
    std::vector<VlEventWaitList*> m_evaluatorLists;
    // Wait lists fired, or with waiters killed, since evaluate()
    std::atomic<VlEventWaitLink*> m_pendingHeadp{nullptr};
    std::vector<VlEventWaitList*> m_drainedLists;  // Pending lists being drained (wakePending)
    uint64_t m_nextSeq = 0;  // Order of the next wait list to get its first waiter to resume
    // Events whose wait lists fired at the last evaluate(), their fired state to retire at the
    // post update step (see doPostUpdates)
    std::vector<VlEvent*> m_firedEventps;
    std::vector<std::shared_ptr<VlEvent>> m_firedKeepps;  // Keeps the assignable ones alive
    VlCoroutineVec m_listWoken;  // Coroutines woken on wait lists to evaluate their triggers
    std::vector<std::pair<uint64_t, size_t>> m_listOrder;  // Their wait keys and slots, sorted
    uint64_t m_lastWaitSeq = 0;  // Order of the last dynamic trigger wait that started
    uint64_t m_seqAtEvaluate = 0;  // 'm_lastWaitSeq' at the end of the last evaluate()
    QData m_evaluateWaitSeq = 0;  // Wait sequence taken by the last evaluate(), see VlEvent
    // Steps resuming coroutines that may await trigger evaluation again (see startWait)
    enum class Step : uint8_t { OTHER, EVALUATE, POST_UPDATE };
    Step m_step = Step::OTHER;  // Step resuming coroutines now
    // A tracked handle was written, or the process of a waiter to evaluate changed state, since
    // the last evaluate(). Written by logic in any MTask.
    mutable std::atomic<bool> m_handlesWritten{false};
    // Wait list the processes waiting on watched values are linked to, to relay their kills
    // and state changes (see VlProcess::state), taken when the first waiting process is linked,
    // until shutdown
    VlEventWaitList* m_watchRelayp = nullptr;
    // The functions for waits watching values, which verilated_timing.cpp calls once a wait
    // watched a value (see suspendStaged). Defined in this header and reached only through this
    // table, so models without such waits build none of them.
    struct WatchOps final {
        // Returns whether any waiter of a watched value was woken since the last evaluate()
        bool (*m_compare)(VlDynamicTriggerScheduler&);
        void (*m_takeHandleWaiters)(VlDynamicTriggerScheduler&);
        // As evaluateWithListWoken(), also resuming the waiters of watched values woken
        void (*m_evaluateWoken)(VlDynamicTriggerScheduler&);
        void (*m_takeKilled)(VlDynamicTriggerScheduler&);
        void (*m_destroyKilled)(VlDynamicTriggerScheduler&);
        void (*m_shutdown)(VlDynamicTriggerScheduler&);
    };
    static const WatchOps& watchOps();
    // Storage of the links of waiters of watched values, by size in LINKS_GRAIN bytes
    static constexpr size_t LINKS_GRAIN = 16;
    static constexpr size_t LINKS_CHUNK = 16384;
    // Marks the slots of the woken waiters of watched values in 'm_listOrder'
    static constexpr size_t WATCH_WOKEN = static_cast<size_t>(1) << (sizeof(size_t) * 8 - 1);
    struct Watching;
    // The state of the waits watching values, from the first staged to shutdown (see
    // takeLinksStorage)
    std::unique_ptr<Watching> m_watchingp;

#ifdef VL_DEBUG
    static std::atomic<size_t> s_evaluatedForTest;  // See evaluatedForTest()
    static std::atomic<size_t> s_watchedForTest;  // See watchedForTest()
#endif

    // CONSTANTS
    // Largest storage a free wait list keeps for its waiters, so a list reused for another
    // event does not hold on to the largest number of waiters it ever had
    static constexpr size_t MAX_FREE_CAPACITY = 64;

    // METHODS
    auto awaitable(const VlProcessRef& process, VlCoroutineVec& queue, const char* filename,
                   int lineno) {
        struct Awaitable final {
            VlProcess* const processp;  // Data of the suspended process, null if not needed
            VlCoroutineVec& suspended;  // Coros waiting on trigger
            VlFileLineDebug fileline;

            bool await_ready() const { return false; }  // Always suspend
            void await_suspend(std::coroutine_handle<VlPromise> coro) {
                suspended.emplace_back(coro, processp, fileline);
            }
            void await_resume() const {}
        };
        return Awaitable{process.get(), queue, VlFileLineDebug{filename, lineno}};
    }
    // Returns a free wait list, live for the next order
    VlEventWaitList& takeWaitList();
    // Returns the live wait list new waiters of 'event' join, creating it if needed
    VlEventWaitList& waitListOf(VlEvent& event);
    // Adds a coroutine to the waiters of 'queue', in the slot it had if it was selected last
    void addQueueWaiter(const VlWaitQueue& queue, std::coroutine_handle<VlPromise> coro,
                        VlProcess* processp, VlFileLineDebug fileline);
    // Selects the first waiter of a wait queue to resume, if any. Returns if there was one.
    bool selectFirst(VlEventWaitList& list);
    // Wakes the first waiter of a wait queue (see VlWaitQueue::wake)
    void queueWake(VlEventWaitList& list, IData available);
    // Tells what a wait queue has available, noting what it had at the last trigger evaluation
    // (see queueEligible)
    void setAvailable(VlEventWaitList& list, IData available);
    // Returns the slot of the first waiter of a wait queue, if any, else the number of slots
    size_t firstWaiterSlot(VlEventWaitList& list);
    // Returns if the first waiter of a wait queue may proceed in this resume()
    bool queueEligible(const VlEventWaitList& list, size_t slot) const VL_MT_UNSAFE_ONE;
    // Passes the turn on a wait queue to its first waiter, to resume right after the coroutine
    // passing it, in this resume(), which runs while no MTask runs in parallel, if it may
    // proceed in it and not finishing, else at the next trigger evaluation
    void queuePassTurn(VlEventWaitList& list) VL_MT_UNSAFE_ONE;
    // Ends the turn of the selected waiter of a wait queue (see VlWaitQueue::release)
    void queueRelease(VlEventWaitList& list, IData remaining) VL_MT_UNSAFE_ONE;
    // Resumes a coroutine selected from wait list 'listp', unless finishing
    void resumeSelected(VlCoroutineHandle& coro, VlEventWaitList* listp);
    // Ends the turn of a waiter selected on a wait queue that does not resume, as it was killed,
    // or as $finish is pending, so it is destroyed instead
    static void dropSelected(VlEventWaitList& list, VlCoroutineHandle& coro) VL_MT_UNSAFE_ONE;
    // Detaches and frees a wait queue's list if it has no waiters, selected or not
    void freeIfIdle(VlEventWaitList& list);
    // Drops the killed waiters of a pending wait queue's list, and selects its first waiter to
    // resume if woken. Returns if one was selected.
    bool drainQueue(VlEventWaitList& list, VlCoroutineVec& killed);
    // Adds a coroutine to the waiters of 'event', with the wait it may skip trigger evaluation
    // for after a handle write if any (see takeHandleWaiters)
    void addWaiter(VlEvent& event, std::shared_ptr<VlEvent>&& keepp,
                   std::coroutine_handle<VlPromise> coro, VlProcess* processp,
                   VlFileLineDebug fileline,
                   VlSkippableWait* skipWaitp = nullptr) VL_MT_UNSAFE_ONE;
    // A value a wait may watch, nullptr if out of range, and its size
    struct WatchedValue final {
        const void* m_valuep;  // The value
        uint8_t m_bytes;  // Its size
    };
    // A wait that may watch its value, being suspended (see evaluationWatched)
    struct WatchedStage final {
        VlProcess* m_processp = nullptr;  // Data of the suspended process, null if not needed
        VlFileLineDebug m_fileline;  // Location of the wait
        IData* m_pollsp = nullptr;  // The evaluations left to poll plus one, if watching
        QData* m_sitep = nullptr;  // The evaluation the waits of its site poll until
        WatchedValue m_value{};  // The value read, if watching
        VlWatchLinksBase* m_linksp = nullptr;  // Its links, if watching
    } m_stage;
    // The state of the waits watching values, so a scheduler without such waits holds little
    struct Watching final {
        const WatchOps* const m_opsp;  // The functions verilated_timing.cpp calls
        // Watches of the values waited on, compared at each trigger evaluation (see
        // evaluationWatched), and the index of the watch of each value
        std::vector<VlValueWatch> m_watches;
        std::unordered_map<const void*, size_t> m_watchOf;
        // Waiters of watched values woken to evaluate their triggers. Not a VlCoroutineVec,
        // so verilated_timing.cpp moves no more handles into those, which it inlines on hot
        // paths.
        std::vector<VlWatchWoken> m_watchWoken;
        std::vector<VlWatchWoken> m_watchKilled;  // Killed waiters of watched values to destroy
        // Storage of the links of waiters, by size in LINKS_GRAIN bytes: those released, for
        // the next ones, as each wake of a waiter releases its links and its next wait takes the
        // same size again, else the rest of the last chunk of LINKS_CHUNK bytes. The chunks keep
        // the links apart from the frames of the coroutines, which they would otherwise
        // interleave with.
        struct LinksStorage final {
            std::vector<void*> m_freeps;  // Released
            char* m_nextp = nullptr;  // Next not taken yet, in the last chunk
            char* m_endp = nullptr;  // End of the last chunk
        };
        std::vector<LinksStorage> m_links;
        std::vector<std::unique_ptr<char[]>> m_linksChunks;  // The chunks
        // The watch the coroutine resuming was woken from, so it finds it if it waits on it
        // again
        size_t m_resumingWatch = ~static_cast<size_t>(0);

        explicit Watching(const WatchOps* opsp)
            : m_opsp{opsp} {}
        VL_UNCOPYABLE(Watching);
    };
    // Element 'index' of the unpacked array
    template <typename T_Value, std::size_t N_Depth>
    static WatchedValue watchedValue(const VlUnpacked<T_Value, N_Depth>& storage, QData index) {
        static_assert(std::is_integral<T_Value>::value && sizeof(T_Value) <= sizeof(QData),
                      "Watched values are integral");
        return {index < N_Depth ? &storage[static_cast<size_t>(index)] : nullptr, sizeof(T_Value)};
    }
    // Suspends the coroutine of the wait staged in 'm_stage': as a waiter of its value if
    // watching, else to evaluate its trigger at the next evaluate()
    inline void suspendStaged(std::coroutine_handle<VlPromise> coro) VL_MT_UNSAFE_ONE;
    // Releases the watch at 'index' left without waiters, moving the last watch into its place
    inline void releaseWatch(size_t index);
    // Takes the waiter in 'slot' of the watch at 'index', moving its last waiter into its place,
    // and releasing its links
    inline VlCoroutineHandle takeWatchWaiter(size_t index, size_t slot);
    // Moves a waiter taken from a watch to the coroutines to evaluate their triggers
    inline void wakeWatchWaiter(VlCoroutineHandle&& coro, uint64_t key, size_t index);
    // Moves the waiters of the watched values changed since their waiters read them to
    // 'm_watchWoken', releasing the watches left without waiters since the last time
    inline bool compareWatches();
    // Moves the waiters of watched values whose links changed, or whose processes do not wait,
    // to 'm_watchWoken' (see takeHandleWaiters)
    inline void takeWatchHandleWaiters();
    // As evaluateWithListWoken(), also resuming the woken waiters of watched values
    inline void evaluateWatchWoken();
    // Takes the killed waiters of watched values to 'm_watchKilled' (see wakePending)
    inline void takeWatchKilled();
    // Destroys the killed waiters of watched values taken, once every wait list is drained
    inline void destroyWatchKilled();
    // Takes and destroys the waiters of watched values, releasing the watches (see shutdown)
    inline void shutdownWatches();
    // Storage for links of 'bytes' bytes (see Watching::m_links)
    inline void* takeLinksStorage(size_t bytes);
    // Destroys links, keeping their storage
    inline void releaseLinks(VlWatchLinksBase* linksp);
    // A waiter found waiting on a value changing too often evaluates its trigger at the next
    // POLL_EVALS trigger evaluations, as do the next waits at its site (see watchPolls)
    void pollWaits(const VlWatchWaiter& waiter) {
        *waiter.m_pollsp = VlValueWatch::POLL_EVALS + 1;
        *waiter.m_sitep = m_evals + VlValueWatch::POLL_EVALS;
    }
    // Links processes waiting on watched values to the watch of their waiter
    static uint64_t watchSlotIndex(size_t index, size_t slot) {
        return (static_cast<uint64_t>(index) << 32) | slot;
    }
    // Removes the empty slots of a wait list, keeping the order and slots of its waiters
    void compact(VlEventWaitList& list);
    // Detaches a wait list from its event or wait queue, while its storage is still alive
    static void detach(VlEventWaitList& list);
    // Clear the slots of the waiters to evaluate of a list, releasing most of their storage
    static void releaseEvaluatorSlots(VlEventWaitList& list);
    // Release most of the storage of a vector left with few elements
    template <typename T>
    static void shrinkStorage(std::vector<T>& vec);
    // Frees a detached wait list without waiters
    void recycle(VlEventWaitList& list);
    // Moves the waiters of the fired wait lists to the resumption step, and the killed waiters
    // of the others to 'killed', freeing lists left without waiters. Returns if any list fired.
    bool wakePending(VlCoroutineVec& killed);
    // Moves the waiters to evaluate of all wait lists to 'm_listWoken', but those whose handles
    // are unchanged and whose processes still wait (see handlesWritten)
    void takeHandleWaiters();
    // Resumes the coroutines awaiting trigger evaluation, with those woken on wait lists in the
    // order they would have been resumed in had they awaited trigger evaluation instead
    void evaluateWithListWoken();
    // Resumes a coroutine awaiting trigger evaluation, unless it may skip that (see
    // evaluationSkippable), as its trigger can only be found not set
    void resumeOrSkip(VlCoroutineHandle& coro);
    // The wait key of a coroutine woken on a wait list, as if it had awaited trigger evaluation
    // since its wait started
    uint64_t listWokenKey(const VlCoroutineHandle& coro) const;
    // Keys of coroutines awaiting trigger evaluation, which evaluate() resumes in the order
    // they await it in: first those that awaited it again when resumed by the last evaluate(),
    // then those that did when resumed for their post updates, then those whose waits started
    // since, each in the order their waits started (see startWait)
    static constexpr uint64_t WAIT_KEY_EVALUATED = 0;
    static constexpr uint64_t WAIT_KEY_POST_UPDATED = 1ULL << 62;
    static constexpr uint64_t WAIT_KEY_STARTED = 2ULL << 62;
    static constexpr uint64_t WAIT_KEY_SEQ = WAIT_KEY_POST_UPDATED - 1;
    // Keys a coroutine awaiting trigger evaluation, or a wait list to evaluate its trigger. Waits
    // only start while no MTask runs in parallel, as for the wait lists.
    void startWait(std::coroutine_handle<VlPromise> coro) {
        VlPromise& promise = coro.promise();
        if (m_step == Step::OTHER) {
            promise.m_waitKey = WAIT_KEY_STARTED | ++m_lastWaitSeq;
            return;
        }
        const uint64_t key
            = (promise.m_waitKey & WAIT_KEY_SEQ)
              | (m_step == Step::EVALUATE ? WAIT_KEY_EVALUATED : WAIT_KEY_POST_UPDATED);
        // Unchanged when awaiting trigger evaluation again, so the frame is not written then
        const bool changed = promise.m_waitKey != key;
        if (changed) promise.m_waitKey = key;
    }
    // Releases all wait lists, unlinking their events and processes before destroying the
    // coroutines waiting on them. Called once the model finished, and again when the scheduler
    // is destroyed, which may happen without any evaluation after finishing.
    void shutdown();
    auto eventAwaitable(VlEvent& event, std::shared_ptr<VlEvent>&& keepp, VlPromise::ListWait kind,
                        const VlProcessRef& process, const char* filename, int lineno) {
        struct Awaitable final {
            VlDynamicTriggerScheduler& sched;
            VlEvent& event;
            std::shared_ptr<VlEvent> keepp;  // Keeps an assignable event's storage alive
            VlPromise::ListWait kind;
            VlProcess* const processp;  // Data of the suspended process, null if not needed
            VlFileLineDebug fileline;

            bool await_ready() const { return false; }  // Always suspend
            void await_suspend(std::coroutine_handle<VlPromise> coro) {
                if (kind == VlPromise::ListWait::EVALUATE
                    || kind == VlPromise::ListWait::EVALUATE_DIRECT) {
                    sched.startWait(coro);
                }
                coro.promise().m_listWait = kind;
                sched.addWaiter(event, std::move(keepp), coro, processp, fileline);
            }
            void await_resume() const {}
        };
        return Awaitable{*this, event,         std::move(keepp),
                         kind,  process.get(), VlFileLineDebug{filename, lineno}};
    }
    auto namedEventAwaitable(VlEvent& event, const VlProcessRef& process,
                             const char* eventDescription, const char* filename, int lineno,
                             VlPromise::ListWait kind) {
        VL_DEBUG_IF(VL_DBG_MSGF("         Suspending process waiting for %s at %s:%d\n",
                                eventDescription, filename, lineno););
        return eventAwaitable(event, nullptr, kind, process, filename, lineno);
    }
    auto namedEventAwaitable(VlAssignableEvent& event, const VlProcessRef& process,
                             const char* eventDescription, const char* filename, int lineno,
                             VlPromise::ListWait kind) {
        VL_DEBUG_IF(VL_DBG_MSGF("         Suspending process waiting for %s at %s:%d\n",
                                eventDescription, filename, lineno););
        std::shared_ptr<VlEvent> keepp = event.waited();
        VlEvent& waitedr = *keepp;
        return eventAwaitable(waitedr, std::move(keepp), kind, process, filename, lineno);
    }
    // Awaitable of trigger evaluation on the wait list of 'event', reached through the handles
    // 'links' (see VlSkippableLinks), which a handle write only wakes if one of them changed
    template <typename... T_Links>
    auto linkedEventAwaitable(VlEvent& event, std::shared_ptr<VlEvent>&& keepp,
                              const VlProcessRef& process, VlFileLineDebug fileline,
                              const T_Links&... links) VL_MT_UNSAFE_ONE {
        struct Awaitable final : public VlSkippableWait {
            VlDynamicTriggerScheduler& m_sched;  // The scheduler to suspend the coroutine in
            VlEvent& m_event;  // The event waited on
            std::shared_ptr<VlEvent> m_keepp;  // Keeps an assignable event's storage alive
            VlProcess* const m_processp;  // Data of the suspended process, null if not needed
            const VlFileLineDebug m_fileline;  // Location of the wait
            const VlSkippableLinks<T_Links...> m_links;  // The handles reaching the event

            Awaitable(VlDynamicTriggerScheduler& sched, VlEvent& event,
                      std::shared_ptr<VlEvent>&& keepp, VlProcess* processp,
                      VlFileLineDebug fileline, const T_Links&... links)
                : m_sched{sched}
                , m_event{event}
                , m_keepp{std::move(keepp)}
                , m_processp{processp}
                , m_fileline{fileline}
                , m_links{links...} {}
            bool unchanged() const override { return m_links.unchanged(); }
            bool await_ready() const { return false; }  // Always suspend
            void await_suspend(std::coroutine_handle<VlPromise> coro) VL_MT_UNSAFE_ONE {
                m_sched.startWait(coro);
                coro.promise().m_listWait = VlPromise::ListWait::EVALUATE;
                m_sched.addWaiter(m_event, std::move(m_keepp), coro, m_processp, m_fileline, this);
            }
            void await_resume() const {}
        };
        return Awaitable{*this, event, std::move(keepp), process.get(), fileline, links...};
    }
    auto queueAwaitable(const VlWaitQueue& queue, const VlProcessRef& process,
                        const char* filename, int lineno) {
        struct Awaitable final {
            VlDynamicTriggerScheduler& sched;
            const VlWaitQueue& queue;
            VlProcess* const processp;  // Data of the suspended process, null if not needed
            VlFileLineDebug fileline;

            bool await_ready() const { return false; }  // Always suspend
            void await_suspend(std::coroutine_handle<VlPromise> coro) {
                // It resumes when woken, as do the other waiters on wait queues
                coro.promise().m_listWait = VlPromise::ListWait::ACTIVE;
                sched.addQueueWaiter(queue, coro, processp, fileline);
            }
            // A selected waiter is linked to the list until it resumes (see selectFirst)
            void await_resume() const {
                if (processp) processp->waitListp(nullptr);
            }
        };
        return Awaitable{*this, queue, process.get(), VlFileLineDebug{filename, lineno}};
    }

public:
    // CONSTRUCTORS
    VlDynamicTriggerScheduler() = default;
    ~VlDynamicTriggerScheduler() { shutdown(); }
    VL_UNCOPYABLE(VlDynamicTriggerScheduler);

    // METHODS
#ifdef VL_DEBUG
    // Coroutines resumed to evaluate their triggers, in any model of the process. For tests only.
    static size_t evaluatedForTest() { return s_evaluatedForTest.load(std::memory_order_relaxed); }
    // Times a waiter started watching a value (see suspendStaged), for tests
    static size_t watchedForTest() { return s_watchedForTest.load(std::memory_order_relaxed); }
#endif
    // Evaluates all dynamic triggers (resumed coroutines that co_await evaluation())
    bool evaluate();
    // As evaluate(), taking the wait sequence first, and making the one taken by the evaluation
    // before the trigger evaluations compare with (see VlEvent::firedSince)
    bool evaluate(QData& waitSeq, QData& evaluatedSeq) {
        evaluatedSeq = m_evaluateWaitSeq;
        m_evaluateWaitSeq = waitSeq++;
        return evaluate();
    }
    // Called by coroutines that evaluate triggers to notify the scheduler if any triggers were set
    void anyTriggered(bool triggered) { m_anyTriggered = m_anyTriggered || triggered; }
    // Runs post updates for all dynamic triggers (resumes coroutines that co_await postUpdate())
    void doPostUpdates();
    // Resumes all coroutines whose triggers are set (those that co_await resumption())
    void resume();
#ifdef VL_DEBUG
    void dump() const;
#endif
    // Used by coroutines for co_awaiting trigger evaluation
    auto evaluation(const VlProcessRef& process, const char* eventDescription,
                    const char* filename, int lineno) {
        VL_DEBUG_IF(VL_DBG_MSGF("         Suspending process waiting for %s at %s:%d\n",
                                eventDescription, filename, lineno););
        return awaitable(process, m_suspended, filename, lineno);
    }
    /// Used by coroutines for co_awaiting trigger evaluation in a model with coroutines awaiting
    /// event wait lists to evaluate their triggers, which are ordered among them (see startWait)
    auto evaluationKeyed(const VlProcessRef& process, const char* eventDescription,
                         const char* filename, int lineno) {
        VL_DEBUG_IF(VL_DBG_MSGF("         Suspending process waiting for %s at %s:%d\n",
                                eventDescription, filename, lineno););
        struct Awaitable final {
            VlDynamicTriggerScheduler& sched;
            VlProcess* const processp;  // Data of the suspended process, null if not needed
            VlFileLineDebug fileline;

            bool await_ready() const { return false; }  // Always suspend
            void await_suspend(std::coroutine_handle<VlPromise> coro) {
                sched.startWait(coro);
                sched.m_suspended.emplace_back(coro, processp, fileline);
            }
            void await_resume() const {}
        };
        return Awaitable{*this, process.get(), VlFileLineDebug{filename, lineno}};
    }
    /// Used by coroutines for co_awaiting trigger evaluation for a trigger that only reads the
    /// variables 'links' (see VlSkippableLinks), whose evaluation may be skipped while they keep
    /// the values they have now
    template <typename... T_Links>
    auto evaluationSkippable(const VlProcessRef& process, const char* eventDescription,
                             const char* filename, int lineno, const T_Links&... links) {
        VL_DEBUG_IF(VL_DBG_MSGF("         Suspending process waiting for %s at %s:%d\n",
                                eventDescription, filename, lineno););
        struct Awaitable final : public VlSkippableWait {
            VlDynamicTriggerScheduler& m_sched;  // The scheduler to suspend the coroutine in
            VlProcess* const m_processp;  // Data of the suspended process, null if not needed
            const VlFileLineDebug m_fileline;  // Location of the wait
            const VlSkippableLinks<T_Links...> m_links;  // The variables the trigger reads

            Awaitable(VlDynamicTriggerScheduler& sched, VlProcess* processp,
                      VlFileLineDebug fileline, const T_Links&... links)
                : m_sched{sched}
                , m_processp{processp}
                , m_fileline{fileline}
                , m_links{links...} {}
            bool unchanged() const override { return m_links.unchanged(); }
            bool await_ready() const { return false; }  // Always suspend
            void await_suspend(std::coroutine_handle<VlPromise> coro) {
                m_sched.startWait(coro);
                m_sched.m_skippable = true;
                m_sched.m_suspended.emplace_back(coro, m_processp, m_fileline);
                m_sched.m_suspended.back().skipWaitp(this);
            }
            void await_resume() const {}
        };
        return Awaitable{*this, process.get(), VlFileLineDebug{filename, lineno}, links...};
    }
    // A wait reading elements, bits or sizes again (see evaluationSelects) stops skipping once
    // SELECT_MISSES of its evaluations in a row, at its site in its process, found its links
    // changed within VlValueWatch::POLL_AGE evaluations of copying them, as what it reads changes
    // about as often as it is evaluated. Its trigger is then evaluated at each of the next
    // SELECT_POLLS evaluations before it skips again. So a wait whose links change at each
    // evaluation copies them at most SELECT_MISSES times more per SELECT_POLLS evaluations than
    // when evaluating at each step, and one whose links rarely change keeps skipping.
    static constexpr IData SELECT_MISSES = 4;
    static constexpr IData SELECT_POLLS = 256;

    /// Whether a wait reading elements, bits or sizes again may skip its trigger evaluations
    /// (see evaluationSelects), else its trigger is evaluated at each step: while 'misses'
    /// counts the evaluations at each step it takes, which it counts here
    static bool selectsSkip(IData& misses) {
        if (VL_LIKELY(misses < SELECT_MISSES)) return true;
        if (++misses == SELECT_MISSES + SELECT_POLLS) {
            misses = 0;
            VL_DEBUG_IF(VL_DBG_MSGF("         Skipping trigger evaluations again\n"););
        }
        return false;
    }

    /// Used by coroutines for co_awaiting trigger evaluation for a trigger that reads elements,
    /// bits or sizes again (see VlComputedLink), as evaluationSkippable(), while selectsSkip()
    /// lets it. The links are kept out of the frame of the coroutine, in the storage of the links
    /// of watched values, so the frame stays small however many such waits it has. 'misses'
    /// counts the evaluations in a row that found the links of the waits here of the process
    /// changed soon after copying them, up to SELECT_MISSES.
    template <typename... T_Links>
    auto evaluationSelects(const VlProcessRef& process, const char* eventDescription,
                           const char* filename, int lineno, IData& misses,
                           const T_Links&... links) {
        VL_DEBUG_IF(VL_DBG_MSGF("         Suspending process waiting for %s at %s:%d\n",
                                eventDescription, filename, lineno););
        using Links = VlWatchLinks<T_Links...>;
        static_assert(alignof(Links) <= LINKS_GRAIN,
                      "Links are stored at multiples of LINKS_GRAIN");
        struct Awaitable final {
            VlDynamicTriggerScheduler& m_sched;  // The scheduler to suspend the coroutine in
            VlProcess* const m_processp;  // Data of the suspended process, null if not needed
            const VlFileLineDebug m_fileline;  // Location of the wait
            IData& m_misses;  // See evaluationSelects
            const uint64_t m_waitedAt;  // The trigger evaluation it started waiting after
            Links* const m_linksp;  // The variables the trigger reads (see takeLinksStorage)

            Awaitable(VlDynamicTriggerScheduler& sched, VlProcess* processp,
                      VlFileLineDebug fileline, IData& misses, const T_Links&... links)
                : m_sched{sched}
                , m_processp{processp}
                , m_fileline{fileline}
                , m_misses{misses}
                , m_waitedAt{sched.m_evals}
                , m_linksp{new (sched.takeLinksStorage(sizeof(Links))) Links{links...}} {}
            VL_UNCOPYABLE(Awaitable);
            // Once the coroutine resumes, or is destroyed waiting (see shutdown)
            ~Awaitable() { m_sched.releaseLinks(m_linksp); }
            bool await_ready() const { return false; }  // Always suspend
            void await_suspend(std::coroutine_handle<VlPromise> coro) VL_MT_UNSAFE_ONE {
                m_sched.startWait(coro);
                m_sched.m_skippable = true;
                m_sched.m_suspended.emplace_back(coro, m_processp, m_fileline);
                m_sched.m_suspended.back().skipWaitp(m_linksp);
            }
            void await_resume() const {
                if (m_sched.m_evals - m_waitedAt > VlValueWatch::POLL_AGE) {
                    m_misses = 0;
                } else if (++m_misses == SELECT_MISSES) {
                    VL_DEBUG_IF(
                        VL_DBG_MSGF("         Evaluating trigger at each step at %s:%d, as "
                                    "what it reads changes as often\n",
                                    m_fileline.filename(), m_fileline.lineno()););
                }
            }
        };
        return Awaitable{*this, process.get(), VlFileLineDebug{filename, lineno}, misses,
                         links...};
    }

    /// Used by coroutines for co_awaiting the wait staged by evaluationWatched() or
    /// evaluationUnwatched()
    auto stagedAwait() { return StagedAwaitable{*this}; }
    // Awaits the wait staged in the scheduler (see evaluationWatched)
    struct StagedAwaitable final {
        VlDynamicTriggerScheduler& m_sched;  // The scheduler to suspend the coroutine in
        bool await_ready() const { return false; }  // Always suspend
        void await_suspend(std::coroutine_handle<VlPromise> coro) VL_MT_UNSAFE_ONE {
            // Not watching, or an element out of range, which is not read: evaluated every time
            const WatchedStage& stage = m_sched.m_stage;
            if (!stage.m_value.m_valuep) {
                m_sched.startWait(coro);
                m_sched.m_suspended.emplace_back(coro, stage.m_processp, stage.m_fileline);
                return;
            }
            m_sched.suspendStaged(coro);
        }
        void await_resume() const {}
    };
    /// Used by coroutines for co_awaiting trigger evaluation for a trigger that reads one value,
    /// element 'index' of the unpacked array 'storage', and otherwise only tracked variables,
    /// whose writes call handlesWritten(): the trigger is only evaluated after the value changed,
    /// or one of the tracked variables, which are 'links' (see VlSkippableLinks), changed. The
    /// handles reaching the value are links, whose copies the waiter keeps, so they keep the
    /// objects holding the value alive while it is watched.
    template <typename T_Storage, typename... T_Links>
    auto evaluationWatched(const VlProcessRef& process, const char* eventDescription,
                           const char* filename, int lineno, IData& polls, QData& site,
                           const T_Storage& storage, QData index, const T_Links&... links) {
        VL_DEBUG_IF(VL_DBG_MSGF("         Suspending process waiting for %s at %s:%d\n",
                                eventDescription, filename, lineno););
        // Nothing stays in the frame while it waits, the rest is staged in the scheduler until
        // the coroutine suspends, right after
        WatchedStage& stage = m_stage;
        stage.m_processp = process.get();
        stage.m_fileline = VlFileLineDebug{filename, lineno};
        stage.m_value = watchedValue(storage, index);
        if (VL_LIKELY(stage.m_value.m_valuep)) {
            stage.m_pollsp = &polls;
            stage.m_sitep = &site;
            static_assert(alignof(VlWatchLinks<T_Links...>) <= LINKS_GRAIN,
                          "Links are stored at multiples of LINKS_GRAIN");
            stage.m_linksp = new (takeLinksStorage(sizeof(VlWatchLinks<T_Links...>)))
                VlWatchLinks<T_Links...>{links...};
        }
        return StagedAwaitable{*this};
    }
    /// The trigger evaluations left to poll, plus one, a wait that may watch its value starts
    /// with when its process has none left there ('polls' at most 1): its first evaluation, and
    /// at the first wait there of its process ('polls' 0), those its site has left (see
    /// pollWaits)
    IData watchPolls(QData site, IData polls) const {
        return 1 + (polls || site <= m_evals ? 1 : static_cast<IData>(site - m_evals));
    }
    /// Used by coroutines for co_awaiting trigger evaluation for a trigger that may watch its
    /// value (see evaluationWatched), while it evaluates its trigger at every trigger evaluation
    auto evaluationUnwatched(const VlProcessRef& process, const char* eventDescription,
                             const char* filename, int lineno) {
        VL_DEBUG_IF(VL_DBG_MSGF("         Suspending process waiting for %s at %s:%d\n",
                                eventDescription, filename, lineno););
        WatchedStage& stage = m_stage;
        stage.m_processp = process.get();
        stage.m_fileline = VlFileLineDebug{filename, lineno};
        stage.m_value.m_valuep = nullptr;
        return StagedAwaitable{*this};
    }
    // Used by coroutines for co_awaiting the trigger post update step
    auto postUpdate(const VlProcessRef& process, const char* eventDescription,
                    const char* filename, int lineno) {
        VL_DEBUG_IF(
            VL_DBG_MSGF("         Process waiting for %s at %s:%d awaiting the post update step\n",
                        eventDescription, filename, lineno););
        return awaitable(process, m_post, filename, lineno);
    }
    // Used by coroutines for co_awaiting the resumption step (in 'act' eval)
    auto resumption(const VlProcessRef& process, const char* eventDescription,
                    const char* filename, int lineno) {
        VL_DEBUG_IF(VL_DBG_MSGF("         Process waiting for %s at %s:%d awaiting resumption\n",
                                eventDescription, filename, lineno););
        return awaitable(process, m_triggered, filename, lineno);
    }
    // Used by coroutines for co_awaiting a named event on its wait list.
    template <typename T_Event>
    auto eventTrigger(T_Event& event, const VlProcessRef& process, const char* eventDescription,
                      const char* filename, int lineno) {
        return namedEventAwaitable(event, process, eventDescription, filename, lineno,
                                   VlPromise::ListWait::ACTIVE);
    }
    /// Register on the same event list as an Active waiter, but resume in Reactive.
    /// As for other event waits, registration is serialized with respect to all MTasks.
    template <typename T_Event>
    auto eventTriggerReactive(T_Event& event, const VlProcessRef& process,
                              const char* eventDescription, const char* filename, int lineno,
                              VlTriggerScheduler& reactive) {
        VL_DEBUG_IFDEF(assert(!m_reactiveSchedp || m_reactiveSchedp == &reactive););
        m_reactiveSchedp = &reactive;
        return namedEventAwaitable(event, process, eventDescription, filename, lineno,
                                   VlPromise::ListWait::REACTIVE);
    }
    /// Used by coroutines for co_awaiting trigger evaluation after a clocking block event of a
    /// virtual interface, or an event of a class object, fires, while the handles reaching it
    /// are set. Only called while no MTask runs in parallel, as waits start.
    template <typename T_Event>
    auto eventEvaluation(T_Event& event, const VlProcessRef& process, const char* eventDescription,
                         const char* filename, int lineno) {
        return namedEventAwaitable(event, process, eventDescription, filename, lineno,
                                   VlPromise::ListWait::EVALUATE);
    }
    /// As eventEvaluation(), given the handles reaching the event, outermost first: a handle
    /// write only resumes the coroutine to evaluate its trigger if one of them changed
    template <typename T_Link, typename... T_Links>
    auto eventEvaluation(VlEvent& event, const VlProcessRef& process, const char* eventDescription,
                         const char* filename, int lineno, const T_Link& link,
                         const T_Links&... links) {
        VL_DEBUG_IF(VL_DBG_MSGF("         Suspending process waiting for %s at %s:%d\n",
                                eventDescription, filename, lineno););
        return linkedEventAwaitable(event, nullptr, process, VlFileLineDebug{filename, lineno},
                                    link, links...);
    }
    template <typename T_Link, typename... T_Links>
    auto eventEvaluation(VlAssignableEvent& event, const VlProcessRef& process,
                         const char* eventDescription, const char* filename, int lineno,
                         const T_Link& link, const T_Links&... links) {
        VL_DEBUG_IF(VL_DBG_MSGF("         Suspending process waiting for %s at %s:%d\n",
                                eventDescription, filename, lineno););
        std::shared_ptr<VlEvent> keepp = event.waited();
        VlEvent& waitedr = *keepp;
        return linkedEventAwaitable(waitedr, std::move(keepp), process,
                                    VlFileLineDebug{filename, lineno}, link, links...);
    }
    /// Used by coroutines in 'wait fork' for co_awaiting trigger evaluation after a child of
    /// their process completes, which fires 'event'. Only called while no MTask runs in
    /// parallel, as waits start.
    auto forkEvaluation(VlEvent& event, const VlProcessRef& process, const char* eventDescription,
                        const char* filename, int lineno) {
        return namedEventAwaitable(event, process, eventDescription, filename, lineno,
                                   VlPromise::ListWait::EVALUATE_DIRECT);
    }
    /// Notes that a tracked handle (see V3Timing) was written, so the next evaluate() resumes the
    /// coroutines waiting through any of them to evaluate their triggers, but those given the
    /// handles reaching their events that still have the values they had when they started
    /// waiting, while their processes still wait (see takeHandleWaiters). Called by logic in any
    /// MTask.
    void handlesWritten() const VL_MT_SAFE {
        m_handlesWritten.store(true, std::memory_order_relaxed);
    }
    // Used by coroutines of the std package for co_awaiting their turn on a wait queue
    auto queueWait(const VlWaitQueue& queue, const VlProcessRef& process,
                   const char* eventDescription, const char* filename, int lineno) {
        VL_DEBUG_IF(VL_DBG_MSGF("         Suspending process waiting for %s at %s:%d\n",
                                eventDescription, filename, lineno););
        return queueAwaitable(queue, process, filename, lineno);
    }
};

void VlWaitQueue::wake(IData available) const {
    m_listp->m_schedp->queueWake(*m_listp, available);
}
void VlWaitQueue::take(IData available) const {
    m_listp->m_schedp->setAvailable(*m_listp, available);
}
void VlWaitQueue::release(IData remaining) const {
    m_listp->m_schedp->queueRelease(*m_listp, remaining);
}

//=============================================================================
// VlForkSync is used to manage fork..join and fork..join_any constructs.

// Shared fork..join state, because VlForkSync is copied into generated coroutine frames.
class VlForkSyncState final {
public:
    size_t m_counter = 0;  // When reaches 0, resume suspended coroutine
    VlCoroutineHandle m_susp;  // Coroutine to resume
    bool m_inited = false;  // Initialization complete
    size_t m_pendingDones = 0;  // done() calls seen before init() (e.g. early killed branch)
    bool m_inDone = false;  // Guard against re-entrant resume recursion from nested kills
    bool m_resumePending = false;  // Join reached zero again while inside done()
    size_t m_resumers = 0;  // Forked process frames and kill callbacks that may call done()

    VlForkSyncState()  // Construct with a null coroutine handle
        : m_susp{VlProcessRef{}} {}
    void done(const char* filename = VL_UNKNOWN_FILENAME, int lineno = 0);
    // Called when a resumer is gone; if none is left, the joining coroutine can never resume
    void releaseResumer();
};

class VlForkSync final {
    // State shared between copies of this object
    std::shared_ptr<VlForkSyncState> m_state{std::make_shared<VlForkSyncState>()};
    // Copies are passed to the forked processes, the original stays with the joining process
    const bool m_isCopy = false;

public:
    // CONSTRUCTORS
    VlForkSync() = default;
    VlForkSync(const VlForkSync& other)
        : m_state{other.m_state}
        , m_isCopy{true} {
        ++m_state->m_resumers;
    }
    // Moved into the frame of a forked process, keeping its resumer count
    VlForkSync(VlForkSync&& other) noexcept
        : m_state{std::move(other.m_state)}
        , m_isCopy{other.m_isCopy} {}
    VlForkSync& operator=(const VlForkSync&) = delete;
    ~VlForkSync() {
        if (m_isCopy && m_state) m_state->releaseResumer();
    }

    // METHODS
    // Create the join object and set the counter to the specified number
    void init(size_t count, const VlProcessRef& process) {
        const size_t pendingDones = m_state->m_pendingDones;
        m_state->m_pendingDones = 0;
        count = (pendingDones >= count) ? 0 : (count - pendingDones);
        m_state->m_counter = count;
        m_state->m_susp = {process};
        m_state->m_inited = true;
    }
    // Register process kill callback so killed fork branches still decrement join counter
    void onKill(const VlProcessRef& process);
    // Called whenever any of the forked processes finishes. If the join counter reaches 0, the
    // main process gets resumed
    void done(const char* filename = VL_UNKNOWN_FILENAME, int lineno = 0) {
        m_state->done(filename, lineno);
    }
    // Used by coroutines for co_awaiting a join. The joining coroutine must not keep the state
    // alive while suspended, as the state owns that coroutine
    auto join(const VlProcessRef& process, const char* filename = VL_UNKNOWN_FILENAME,
              int lineno = 0) {
        VL_DEBUG_IF(
            VL_DBG_MSGF("             Awaiting join of fork at: %s:%d\n", filename, lineno););
        struct Awaitable final {
            VlProcess* const processp;  // Data of the suspended process, null if not needed
            std::shared_ptr<VlForkSyncState> state;  // Join to await on
            VlFileLineDebug fileline;

            bool await_ready() { return state->m_counter == 0; }  // Suspend if join still exists
            void await_suspend(std::coroutine_handle<VlPromise> coro) {
                state->m_susp = VlCoroutineHandle{coro, processp, fileline};
                // Destroying the state destroys this coroutine, which is not safe until it has
                // finished suspending. That only happens here if no branch is left to resume it.
                if (state.use_count() > 1) state.reset();
            }
            void await_resume() const {}
        };
        return Awaitable{process.get(), std::move(m_state), VlFileLineDebug{filename, lineno}};
    }
};

//=============================================================================
// VlCoroutine
// Return value of a coroutine. Used for chaining coroutine suspension/resumption.

class VlCoroutine final {
    // MEMBERS
    // The coroutine may make its own process current, so make the caller's current again when
    // the call returns to the caller (IEEE 1800-2023 18.14.1). Not owned, see
    // VlProcess::currentp().
    VlProcess* const m_callerProcessp = VlProcess::currentp();
    // False once the caller awaits this coroutine and suspends with it: the caller is then
    // resumed, or destroyed, later, when that process may not be the caller's to make current.
    // Also false once moved from, so only one object restores.
    bool m_restoreCaller = true;

public:
    VlPromise* m_promisep;  // The promise created for this coroutine

    // TYPES
    using promise_type = VlPromise;  // promise_type has to be public

    // CONSTRUCTORS
    // Construct
    // cppcheck-suppress noExplicitConstructor
    VlCoroutine(VlPromise* promisep)
        : m_promisep{promisep} {
        m_promisep->m_corop = this;
    }
    // Move. Update the pointers each time the return object is moved
    // cppcheck-suppress noExplicitConstructor
    VlCoroutine(VlCoroutine&& other)
        : m_callerProcessp{other.m_callerProcessp}
        , m_restoreCaller{std::exchange(other.m_restoreCaller, false)}
        , m_promisep{std::exchange(other.m_promisep, nullptr)} {
        if (m_promisep) m_promisep->m_corop = this;
    }
    ~VlCoroutine() {
        // Indicate to the promise that the return object is gone
        if (m_promisep) m_promisep->m_corop = nullptr;
        if (m_restoreCaller) VlProcess::currentp(m_callerProcessp);
    }

    // METHODS
    // Suspend the awaiter if the coroutine is suspended (the promise exists)
    bool await_ready() const noexcept { return !m_promisep; }
    // Set the awaiting coroutine as the continuation of the current coroutine
    // If the current coroutine is suspended forever, propagate that to the awaiting coroutine
    // In that case, m_continuation will be used for cleaning up the whole suspended coroutine
    // stack
    void await_suspend(std::coroutine_handle<VlPromise> awaiting_coro) {
        if (m_promisep->m_forever) awaiting_coro.promise().m_forever = true;
        m_promisep->m_continuation = awaiting_coro;
        m_restoreCaller = false;
    }
    void await_resume() const noexcept {}
};

//=============================================================================
// VlDynamicTriggerScheduler methods for waits watching values. Defined here, so only models
// with such waits build them, and verilated_timing.cpp only calls them through 'watchOps()'.

void VlDynamicTriggerScheduler::suspendStaged(std::coroutine_handle<VlPromise> coro)
    VL_MT_UNSAFE_ONE {
    Watching& w = *m_watchingp;  // Allocated by takeLinksStorage()
    startWait(coro);
    WatchedStage& stage = m_stage;
    VlProcess* const processp = stage.m_processp;
    // The watches do not move while the coroutines woken resume (see compareWatches)
    size_t index = w.m_resumingWatch;
    if (index >= w.m_watches.size() || w.m_watches[index].m_valuep != stage.m_value.m_valuep) {
        const auto pair = w.m_watchOf.insert({stage.m_value.m_valuep, w.m_watches.size()});
        index = pair.first->second;
    }
    if (index == w.m_watches.size()) {
        // Its waiter evaluated its trigger at this trigger evaluation, which writes no watched
        // value (see V3Timing), so it has the value the waiter read
        w.m_watches.emplace_back();
        VlValueWatch& watch = w.m_watches.back();
        watch.m_valuep = stage.m_value.m_valuep;
        watch.m_bytes = stage.m_value.m_bytes;
        watch.m_copy = VlValueWatch::valueOf(watch.m_valuep, watch.m_bytes);
    }
    VlValueWatch& watch = w.m_watches[index];
#ifdef VL_DEBUG
    s_watchedForTest.fetch_add(1, std::memory_order_relaxed);
#endif
    watch.m_waitedAt = m_evals;
    const size_t slot = watch.m_count++;
    if (slot) watch.m_more.emplace_back();
    VlWatchWaiter& waiter = watch.waiter(slot);
    waiter.m_coro = VlCoroutineHandle{coro, processp, stage.m_fileline};
    waiter.m_coro.skipWaitp(stage.m_linksp);
    waiter.m_pollsp = stage.m_pollsp;
    waiter.m_sitep = stage.m_sitep;
    waiter.m_key = coro.promise().m_waitKey;
    stage.m_linksp = nullptr;
    if (processp) {
        // It waits on the value only after evaluating its trigger, which kills no process (see
        // V3Timing), and a killed process does not evaluate its trigger
        VL_DEBUG_IFDEF(assert(processp->state() != VlProcess::KILLED););
        if (!m_watchRelayp) m_watchRelayp = &takeWaitList();
        processp->waitIndex(watchSlotIndex(index, slot));
        processp->waitEvaluates(true);
        processp->waitListp(m_watchRelayp);
    }
}

VlCoroutineHandle VlDynamicTriggerScheduler::takeWatchWaiter(size_t index, size_t slot) {
    Watching& w = *m_watchingp;
    VlValueWatch& watch = w.m_watches[index];
    VlWatchWaiter& waiter = watch.waiter(slot);
    VlCoroutineHandle coro = std::move(waiter.m_coro);
    releaseLinks(static_cast<VlWatchLinksBase*>(coro.skipWaitp()));
    coro.skipWaitp(nullptr);
    coro.waitListp(nullptr);
    const size_t last = --watch.m_count;
    if (slot != last) {
        waiter = std::move(watch.waiter(last));
        waiter.m_coro.waitIndex(watchSlotIndex(index, slot));
    }
    if (last) watch.m_more.pop_back();
    return coro;
}

void VlDynamicTriggerScheduler::wakeWatchWaiter(VlCoroutineHandle&& coro, uint64_t key,
                                                size_t index) {
    Watching& w = *m_watchingp;
    w.m_watchWoken.push_back(VlWatchWoken{std::move(coro), key, index});
}

void* VlDynamicTriggerScheduler::takeLinksStorage(size_t bytes) {
    // The state of the waits watching values, allocated as the first is staged
    if (VL_UNLIKELY(!m_watchingp)) m_watchingp.reset(new Watching{&watchOps()});
    Watching& w = *m_watchingp;
    const size_t grains = (bytes + LINKS_GRAIN - 1) / LINKS_GRAIN;
    const size_t size = grains * LINKS_GRAIN;
    if (grains > w.m_links.size()) w.m_links.resize(grains);
    Watching::LinksStorage& storage = w.m_links[grains - 1];
    if (!storage.m_freeps.empty()) {
        void* const p = storage.m_freeps.back();
        storage.m_freeps.pop_back();
        return p;
    }
    if (static_cast<size_t>(storage.m_endp - storage.m_nextp) < size) {
        const size_t chunk = std::max(LINKS_CHUNK, size);
        w.m_linksChunks.emplace_back(new char[chunk]);
        storage.m_nextp = w.m_linksChunks.back().get();
        storage.m_endp = storage.m_nextp + chunk;
    }
    void* const p = storage.m_nextp;
    storage.m_nextp += size;
    return p;
}

void VlDynamicTriggerScheduler::releaseLinks(VlWatchLinksBase* linksp) {
    Watching& w = *m_watchingp;
    const size_t grains = (linksp->bytes() + LINKS_GRAIN - 1) / LINKS_GRAIN;
    linksp->~VlWatchLinksBase();
    w.m_links[grains - 1].m_freeps.push_back(linksp);  // Sized by takeLinksStorage()
}

void VlDynamicTriggerScheduler::releaseWatch(size_t index) {
    Watching& w = *m_watchingp;
    w.m_watchOf.erase(w.m_watches[index].m_valuep);
    const size_t last = w.m_watches.size() - 1;
    if (index != last) {
        VlValueWatch& moved = w.m_watches[index];
        moved = std::move(w.m_watches[last]);
        w.m_watchOf[moved.m_valuep] = index;
        for (size_t slot = 0; slot < moved.m_count; ++slot) {
            moved.waiter(slot).m_coro.waitIndex(watchSlotIndex(index, slot));
        }
    }
    w.m_watches.pop_back();
}

bool VlDynamicTriggerScheduler::compareWatches() {
    Watching& w = *m_watchingp;
    // The waiters of a value that changed evaluate their triggers, the others could only find
    // their triggers not set, as their values are the ones they read, and the tracked variables
    // they read did not change, or a write of one took them (see takeHandleWaiters). Killed
    // waiters were dropped by wakePending(), and evaluating a trigger kills no process (see
    // V3Timing).
    for (size_t index = 0; index < w.m_watches.size();) {
        VlValueWatch& watch = w.m_watches[index];
        if (!watch.m_count) {
            // No waiter waited on it again since it changed. Releasing it moves the last watch
            // here, which is compared next.
            releaseWatch(index);
            continue;
        }
        const uint64_t value = VlValueWatch::valueOf(watch.m_valuep, watch.m_bytes);
        ++index;
        if (value == watch.m_copy) continue;
        // The watch stays for the waiters waiting on it again
        watch.m_copy = value;
        const bool often = m_evals - watch.m_waitedAt <= VlValueWatch::POLL_AGE;
        for (size_t slot = 0; slot < watch.m_count; ++slot) {
            VlWatchWaiter& waiter = watch.waiter(slot);
            VlCoroutineHandle& coro = waiter.m_coro;
            if (often) pollWaits(waiter);
            releaseLinks(static_cast<VlWatchLinksBase*>(coro.skipWaitp()));
            coro.skipWaitp(nullptr);
            coro.waitListp(nullptr);
            wakeWatchWaiter(std::move(coro), waiter.m_key, index - 1);
        }
        watch.m_count = 0;
        watch.m_more.clear();
    }
    return !w.m_watchWoken.empty();
}

void VlDynamicTriggerScheduler::takeWatchHandleWaiters() {
    Watching& w = *m_watchingp;
    // As for the waiters to evaluate on wait lists (see takeHandleWaiters). From the last slot,
    // as taking a waiter moves the last one into its slot.
    for (size_t index = 0; index < w.m_watches.size(); ++index) {
        VlValueWatch& watch = w.m_watches[index];
        for (size_t slot = watch.m_count; slot-- > 0;) {
            const VlWatchWaiter& waiter = watch.waiter(slot);
            const VlSkippableWait* const waitp = waiter.m_coro.skipWaitp();
            if (waitp && waiter.m_coro.waiting() && waitp->unchanged()) continue;
            // Its links changing as often as a value may (see compareWatches)
            if (m_evals - watch.m_waitedAt <= VlValueWatch::POLL_AGE_LINKS) pollWaits(waiter);
            const uint64_t key = waiter.m_key;
            wakeWatchWaiter(takeWatchWaiter(index, slot), key, index);
        }
    }
}

void VlDynamicTriggerScheduler::evaluateWatchWoken() {
    // As evaluateWithListWoken(): the waiters of watched values have their keys kept, so their
    // frames are not read here
    Watching& w = *m_watchingp;
    m_listOrder.clear();
    m_listOrder.reserve(m_listWoken.size() + w.m_watchWoken.size());
    for (size_t i = 0; i < m_listWoken.size(); ++i) {
        m_listOrder.emplace_back(listWokenKey(m_listWoken[i]), i);
    }
    for (size_t i = 0; i < w.m_watchWoken.size(); ++i) {
        m_listOrder.emplace_back(w.m_watchWoken[i].m_key, i | WATCH_WOKEN);
    }
    if (!std::is_sorted(m_listOrder.begin(), m_listOrder.end())) {
        std::sort(m_listOrder.begin(), m_listOrder.end());
    }
    auto nextIt = m_evaluated.begin();
    for (const std::pair<uint64_t, size_t>& keySlot : m_listOrder) {
        const auto endIt = std::upper_bound(
            nextIt, m_evaluated.end(), keySlot.first,
            [](uint64_t key, const VlCoroutineHandle& coro) { return key < coro.waitKey(); });
        for (; nextIt != endIt; ++nextIt) resumeOrSkip(*nextIt);
        if (keySlot.second & WATCH_WOKEN) {
            const size_t i = keySlot.second & ~WATCH_WOKEN;
            w.m_resumingWatch = w.m_watchWoken[i].m_from;
            w.m_watchWoken[i].m_coro.resume();
            w.m_resumingWatch = ~static_cast<size_t>(0);
        } else {
            m_listWoken[keySlot.second].resume();
        }
    }
    for (; nextIt != m_evaluated.end(); ++nextIt) resumeOrSkip(*nextIt);
    m_listWoken.clear();
    w.m_watchWoken.clear();
}

void VlDynamicTriggerScheduler::takeWatchKilled() {
    Watching& w = *m_watchingp;
    // A process on the killed chain has its handle in its slot, as it is noted only while it
    // waits on a watched value, and never waits again
    for (VlProcess* processp = m_watchRelayp->takeKilled(); processp;) {
        VlProcess* const nextp = processp->nextKilledp();
        const uint64_t code = processp->waitIndex();
        w.m_watchKilled.push_back(
            VlWatchWoken{takeWatchWaiter(static_cast<size_t>(code >> 32),
                                         static_cast<size_t>(code & 0xffffffffULL)),
                         0, 0});
        processp = nextp;
    }
}

void VlDynamicTriggerScheduler::destroyWatchKilled() {
    Watching& w = *m_watchingp;
    for (VlWatchWoken& waiter : w.m_watchKilled) waiter.m_coro.resume();  // Destroys it
    w.m_watchKilled.clear();
}

void VlDynamicTriggerScheduler::shutdownWatches() {
    Watching& w = *m_watchingp;
    // The waiters are destroyed once taken from every watch, which are released
    std::vector<VlWatchWoken> waiters{std::move(w.m_watchWoken)};
    for (size_t index = 0; index < w.m_watches.size(); ++index) {
        const VlValueWatch& watch = w.m_watches[index];
        while (watch.m_count) {
            waiters.push_back(VlWatchWoken{takeWatchWaiter(index, watch.m_count - 1), 0, index});
        }
    }
    // Then the storage of the waits watching values is freed, that of their links included, and
    // no process is linked to the relay
    waiters.clear();
    m_watchingp.reset();
    m_watchRelayp = nullptr;
}

inline const VlDynamicTriggerScheduler::WatchOps& VlDynamicTriggerScheduler::watchOps() {
    static const WatchOps s_ops{
        [](VlDynamicTriggerScheduler& sched) { return sched.compareWatches(); },
        [](VlDynamicTriggerScheduler& sched) { sched.takeWatchHandleWaiters(); },
        [](VlDynamicTriggerScheduler& sched) { sched.evaluateWatchWoken(); },
        [](VlDynamicTriggerScheduler& sched) { sched.takeWatchKilled(); },
        [](VlDynamicTriggerScheduler& sched) { sched.destroyWatchKilled(); },
        [](VlDynamicTriggerScheduler& sched) { sched.shutdownWatches(); },
    };
    return s_ops;
}

//=============================================================================
// VlNewAwaitable
// Awaitable for 'new' of a class whose constructor is a coroutine. Used for constructors using
// kill() function

template <typename T_Class>
class VlNewAwaitable final {
    VlClassRef<T_Class> m_object;  // Object being constructed
    VlCoroutine m_init;  // Running constructor (init) of m_object

public:
    template <typename... T_Args>
    VlNewAwaitable(VlDeleter& deleter, T_Args&&... args)
        : m_object{deleter, VlClassRefNoInit{}}
        , m_init{m_object->init(std::forward<T_Args>(args)...)} {}

    bool await_ready() const noexcept { return m_init.await_ready(); }
    void await_suspend(std::coroutine_handle<VlPromise> awaiting_coro) {
        m_init.await_suspend(awaiting_coro);
    }
    VlClassRef<T_Class> await_resume() noexcept {
        m_init.await_resume();
        return std::move(m_object);
    }
};

template <typename T_Class, typename... T_Args>
VlNewAwaitable<T_Class> vlNewAsync(VlDeleter& deleter, T_Args&&... args) {
    return {deleter, std::forward<T_Args>(args)...};
}

#define VL_NEW_ASYNC(Class, ...) vlNewAsync<Class>(vlSymsp->__Vm_deleter, __VA_ARGS__)

#endif  // Guard
