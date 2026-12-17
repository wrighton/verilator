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
//=========================================================================
///
/// \file
/// \brief Verilated timing implementation code
///
/// This file must be compiled and linked against all Verilated objects
/// that use timing features.
///
/// See the internals documentation docs/internals.rst for details.
///
//=========================================================================

#include "verilated_timing.h"

#include <iterator>

#if VM_DPI
//======================================================================
// Aborted calls must resume their blocked imports before their workers can be released.
namespace VerilatedDpiCall {
static VerilatedMutex s_mutex;
static std::vector<std::function<void()>> s_aborted VL_GUARDED_BY(s_mutex);

void enqueueAborted(std::function<void()> resume) VL_MT_SAFE {
    const VerilatedLockGuard lock{s_mutex};
    s_aborted.push_back(std::move(resume));
}

// This function calls resume() which contains call to handoffWorker(), therefore it is marked
// VL_MT_UNSAFE_ONE
void resumeAborted() VL_MT_UNSAFE_ONE {
    while (true) {
        std::function<void()> resume;
        {
            const VerilatedLockGuard lock{s_mutex};
            if (s_aborted.empty()) return;
            resume = std::move(s_aborted.back());
            s_aborted.pop_back();
        }
        resume();
    }
}
}  // namespace VerilatedDpiCall
#endif

//======================================================================
// VlCoroutineHandle:: Methods

thread_local VlDelayScheduler* VlCoroutineHandle::t_reactivep = nullptr;

void VlCoroutineHandle::destroy() {
    // Usually these coroutines should get resumed; we only need to clean up if we destroy a
    // model with some coroutines suspended
    VlProcess* const procp = liveProcessp();
    if (procp && procp->state() != VlProcess::KILLED && !m_coro.promise().m_forever) {
        procp->state(VlProcess::FINISHED);
    }
    // Destroying the frame may release the process
    m_processp = nullptr;
    // Destroying may run code that sets the current process, e.g. a DPI import resumed to
    // unwind, so make the current one current again afterwards. Not owned, see
    // VlProcess::currentp().
    VlProcess* const currentProcessp = VlProcess::currentp();
    std::exchange(m_coro, nullptr).destroy();
#if VM_DPI
    // Killing a process might leak a thread if
    // it was in the middle of executing a DPI import.
    // This function resumes those threads.
    VerilatedDpiCall::resumeAborted();
#endif
    VlProcess::currentp(currentProcessp);
}

void VlCoroutineHandle::resume() {
    // Only null if we have a fork..join_any and one of the other child processes resumed the
    // main process
    if (VL_LIKELY(m_coro)) {
#ifdef VL_DEBUG
        VerilatedEvalLoop::t_lastResumed = m_fileline;
#endif
        VL_DEBUG_IF(VL_DBG_MSGF("             Resuming: "); dump(););
        VlDelayScheduler* const prevReactivep = t_reactivep;
        t_reactivep = m_reactivep;
        VlProcess* const procp = liveProcessp();
        if (procp && procp->isKilled()) {
            destroy();
        } else {
            // This may run within another process, e.g. one killing a process that is being
            // joined, so make that process current again afterwards. Not owned, see
            // VlProcess::currentp().
            VlProcess* const callerProcessp = VlProcess::currentp();
            if (procp) procp->state(VlProcess::RUNNING);
            VlProcess::currentp(procp);
            // Running the coroutine to its end may release the process
            m_processp = nullptr;
            m_coro();
            VlProcess::currentp(callerProcessp);
        }
        t_reactivep = prevReactivep;
        m_coro = nullptr;
    }
}

void VlCoroutineHandle::resumeOrDefer() {
    if (!m_coro || m_reactivep == t_reactivep) {
        resume();
    } else if (m_reactivep) {
        m_reactivep->deferReactive(std::move(*this));
    } else {
        t_reactivep->deferActive(std::move(*this));
    }
}

void VlCoroutineHandle::dropKilled(std::vector<VlCoroutineHandle>& handles) {
    size_t kept = 0;
    for (VlCoroutineHandle& handle : handles) {
        if (handle.killed()) {
            handle.resume();  // Destroys the coroutine
        } else {
            handles[kept++] = std::move(handle);
        }
    }
    handles.erase(handles.begin() + kept, handles.end());
    // Keep growth geometric when few were dropped, so repeated calls stay amortized O(1)
    if (kept > handles.capacity() / 2) handles.reserve(2 * handles.capacity());
}

#ifdef VL_DEBUG
void VlCoroutineHandle::dump() const {
    VL_PRINTF("Process waiting at %s:%d\n", m_fileline.filename(), m_fileline.lineno());
}
#endif

#ifdef VL_DEBUG
std::atomic<size_t> VlDelaySchedulerForTest::s_nbaFree{0};
#endif

//======================================================================
// VlDelayScheduler:: Methods

void VlDelayScheduler::resume() {
#ifdef VL_DEBUG
    VL_DEBUG_IF(dump(); VL_DBG_MSGF("         Resuming delayed processes\n"););
#endif
    if (VL_UNLIKELY(m_context.gotFinish())) {
        m_queue.clear();
        m_zeroDelayed.clear();
        m_zeroDelayesSwap.clear();
        m_forkStarts.clear();
        dropNbaUpdates();
        return;
    }
    bool resumed = false;

    // The updates of nonblocking assignments due now were scheduled by assignments executed
    // before now, so are enqueued before those of the coroutines resuming now, in the order they
    // were scheduled (IEEE 1800-2023 4.6, 10.4.2). None is scheduled for now while resuming,
    // as one with a zero delay is enqueued at once (see delayedNba).
    if (!m_nbaQueue.empty() && (m_nbaQueue.cbegin()->first == m_context.time())) {
        enqueueDueNbaUpdates();
        resumed = true;
    }
    while (!m_queue.empty() && (m_queue.cbegin()->first == m_context.time())) {
        VlCoroutineHandle handle = std::move(m_queue.begin()->second);
        m_queue.erase(m_queue.begin());
        handle.resumeOrDefer();
        resumed = true;
    }

    if (!resumed) {
        VL_FATAL_MT(__FILE__, __LINE__, "",
                    "%Error: Encountered process that should've been resumed at an "
                    "earlier simulation time. Missed a time slot?\n");
    }
}

void VlDelayScheduler::enqueueDueNbaUpdates() {
    const auto it = m_nbaQueue.begin();
    NbaUpdates& updates = it->second;
    if (updates.m_first.m_funcp) {
        const NbaUpdate update = updates.m_first;
        update.m_funcp(*this, update, NbaAction::PERFORM);
    }
    // Performing an update, resuming a coroutine, may schedule another due now, after these
    for (size_t i = 0; updates.m_restp && i < updates.m_restp->size(); ++i) {
        const NbaUpdate update = (*updates.m_restp)[i];
        update.m_funcp(*this, update, NbaAction::PERFORM);
    }
    if (m_nbaLastp == &updates) m_nbaLastp = nullptr;
    // Keep a few drained vectors, of updates scheduled again and again, as with constant delays,
    // not all, nor large ones, as many times or many updates due once need not recur
    constexpr size_t FREE_MAX = 8;
    constexpr size_t FREE_MAX_BYTES = 1024 * 1024;
    if (updates.m_restp && m_nbaFree.size() < FREE_MAX
        && updates.m_restp->capacity() * sizeof(NbaUpdate) <= FREE_MAX_BYTES) {
        updates.m_restp->clear();
        m_nbaFree.push_back(std::move(updates.m_restp));
        VL_DEBUG_IFDEF(
            VlDelaySchedulerForTest::s_nbaFree.fetch_add(1, std::memory_order_relaxed););
    }
    m_nbaQueue.erase(it);
}

VlDelayScheduler::NbaUpdates& VlDelayScheduler::newNbaUpdatesAt(uint64_t time) {
    auto it = m_nbaQueue.lower_bound(time);
    if (it == m_nbaQueue.end() || it->first != time) {
        it = m_nbaQueue.emplace_hint(it, time, NbaUpdates{});
    }
    m_nbaLastTime = time;
    m_nbaLastp = &it->second;
    return *m_nbaLastp;
}

std::vector<VlDelayScheduler::NbaUpdate>& VlDelayScheduler::newNbaRest(NbaUpdates& updates) {
    if (m_nbaFree.empty()) {
        updates.m_restp.reset(new std::vector<NbaUpdate>);
    } else {
        updates.m_restp = std::move(m_nbaFree.back());
        m_nbaFree.pop_back();
        VL_DEBUG_IFDEF(
            VlDelaySchedulerForTest::s_nbaFree.fetch_sub(1, std::memory_order_relaxed););
    }
    return *updates.m_restp;
}

void VlDelayScheduler::keepNbaTimeSlots() {
    for (uint32_t index = 0; index < m_keptNbaTicks.size(); ++index) {
        if (!(m_keptNbaSlots & (uint32_t{1} << index))) continue;
        uint64_t time;
        if (delayPhase(m_keptNbaTicks[index], 1, time) == VlDelayPhase::ACTIVE) nbaUpdatesAt(time);
    }
    m_keptNbaSlots = 0;
}

void VlDelayScheduler::dropNbaUpdates() {
    for (const auto& pair : m_nbaQueue) {
        const NbaUpdates& updates = pair.second;
        if (updates.m_first.m_funcp) {
            updates.m_first.m_funcp(*this, updates.m_first, NbaAction::RELEASE);
        }
        if (!updates.m_restp) continue;
        for (const NbaUpdate& update : *updates.m_restp) {
            update.m_funcp(*this, update, NbaAction::RELEASE);
        }
    }
    m_nbaQueue.clear();
    for (const NbaUpdate& update : m_reactiveNbas) {
        update.m_funcp(*this, update, NbaAction::RELEASE);
    }
    m_reactiveNbas.clear();
    m_nbaLastp = nullptr;
    VL_DEBUG_IFDEF(VlDelaySchedulerForTest::s_nbaFree.fetch_sub(m_nbaFree.size(),
                                                                std::memory_order_relaxed););
    std::vector<std::unique_ptr<std::vector<NbaUpdate>>>{}.swap(m_nbaFree);
}

void VlDelayScheduler::coroutineNba(VlDelayScheduler&, const NbaUpdate& update, NbaAction action) {
    VlCoroutineHandle* const handlep = static_cast<VlCoroutineHandle*>(update.m_closurep);
    // One a program thread forked resumes in the Reactive region (see reactiveClosureNba)
    if (action == NbaAction::PERFORM) handlep->resumeOrDefer();
    delete handlep;  // Destroys the coroutine if not resumed
}

VlDelayScheduler::~VlDelayScheduler() {
    for (const auto& pair : m_nbaQueue) {
        const NbaUpdates& updates = pair.second;
        if (updates.m_first.m_funcp) {
            updates.m_first.m_funcp(*this, updates.m_first, NbaAction::FREE);
        }
        if (!updates.m_restp) continue;
        for (const NbaUpdate& update : *updates.m_restp) {
            update.m_funcp(*this, update, NbaAction::FREE);
        }
    }
    for (const NbaUpdate& update : m_reactiveNbas) update.m_funcp(*this, update, NbaAction::FREE);
    VL_DEBUG_IFDEF(VlDelaySchedulerForTest::s_nbaFree.fetch_sub(m_nbaFree.size(),
                                                                std::memory_order_relaxed););
}

void VlDelayScheduler::resumeForkStarts() {
    while (!m_forkStarts.empty()) {
        m_forkStartsSwap.swap(m_forkStarts);
        for (const VlDelayedCoroutineQueue::iterator& it : m_forkStartsSwap) {
            // After $finish, they do not start, as resume() then drops what waits
            if (VL_UNLIKELY(m_context.gotFinish())) {
                m_queue.erase(it);
                continue;
            }
            VlCoroutineHandle handle = std::move(it->second);
            m_queue.erase(it);
            handle.resume();
        }
        m_forkStartsSwap.clear();
    }
    m_collectForkStarts = false;
}

void VlDelayScheduler::resumeZeroDelay() {
    if (VL_UNLIKELY(m_context.gotFinish())) {
        m_zeroDelayed.clear();
        m_zeroDelayesSwap.clear();
        return;
    }
    m_zeroDelayesSwap.swap(m_zeroDelayed);
    for (VlCoroutineHandle& handle : m_zeroDelayesSwap) handle.resume();
    m_zeroDelayesSwap.clear();
}

void VlDelayScheduler::promoteReInactive() {
    for (VlCoroutineHandle& handle : m_reInactive) m_reactive.emplace_back(std::move(handle));
    m_reInactive.clear();
}

bool VlDelayScheduler::resumeReactive() {
#ifdef VL_DEBUG
    VL_DEBUG_IF(dump(); VL_DBG_MSGF("         Resuming Reactive region processes\n"););
#endif
    // The updates of program threads due now, enqueued before the nonblocking assignments the
    // threads resuming now execute, as they were executed before them (IEEE 1800-2023 4.6)
    if (VL_UNLIKELY(!m_reactiveNbas.empty())) {
        if (VL_UNLIKELY(m_context.gotFinish())) return false;
        for (const NbaUpdate& update : m_reactiveNbas) {
            update.m_funcp(*this, update, NbaAction::PERFORM);
        }
        m_reactiveNbas.clear();
    }
    m_reactiveSwap.swap(m_reactive);
    const bool resumed = !m_reactiveSwap.empty();
    for (VlCoroutineHandle& handle : m_reactiveSwap) {
        // Also called when only 'react' logic triggered, and threads may call $finish
        if (VL_UNLIKELY(m_context.gotFinish())) break;
        handle.resume();
    }
    m_reactiveSwap.clear();
    return resumed;
}

uint64_t VlDelayScheduler::nextTimeSlot() const {
    if (!m_nbaQueue.empty()
        && (m_queue.empty() || m_nbaQueue.cbegin()->first < m_queue.cbegin()->first)) {
        return m_nbaQueue.cbegin()->first;
    }
    if (!m_queue.empty()) return m_queue.cbegin()->first;
    if (m_zeroDelayed.empty())
        VL_FATAL_MT(__FILE__, __LINE__, "", "There is no next time slot scheduled");
    return m_context.time();
}

#ifdef VL_DEBUG
void VlDelayScheduler::dump() const {
    if (m_queue.empty() && m_zeroDelayed.empty() && m_nbaQueue.empty() && m_reactive.empty()
        && m_reInactive.empty()) {
        VL_DBG_MSGF("         No delayed processes:\n");
    } else {
        VL_DBG_MSGF("         Delayed processes:\n");
        for (const auto& susp : m_reactive) {
            VL_DBG_MSGF("             Awaiting Reactive region resumption: ");
            susp.dump();
        }
        for (const auto& susp : m_reInactive) {
            VL_DBG_MSGF("             Awaiting Re-Inactive region resumption: ");
            susp.dump();
        }
        for (const auto& susp : m_zeroDelayed) {
            VL_DBG_MSGF("             Awaiting #0-delayed resumption, "
                        "time () %" PRIu64 ": ",
                        m_context.time());
            susp.dump();
        }
        for (const auto& susp : m_queue) {
            VL_DBG_MSGF("             Awaiting time %" PRIu64 ": ", susp.first);
            susp.second.dump();
        }
        for (const auto& pair : m_nbaQueue) {
            VL_DBG_MSGF("             Awaiting time %" PRIu64
                        ": %zu pending updates of nonblocking assignments\n",
                        pair.first,
                        (pair.second.m_first.m_funcp ? 1 : 0)
                            + (pair.second.m_restp ? pair.second.m_restp->size() : 0));
        }
    }
}
#endif

//======================================================================
// VlTriggerScheduler:: Methods

void VlTriggerScheduler::resume(const char* eventDescription) {
#ifdef VL_DEBUG
    VL_DEBUG_IF(dump(eventDescription);
                VL_DBG_MSGF("         Resuming processes waiting for %s\n", eventDescription););
#endif
    if (VL_UNLIKELY(Verilated::threadContextp()->gotFinish())) {
        m_toResume.clear();
        m_fired.clear();
        m_awaiting.clear();
        return;
    }
    for (VlCoroutineHandle& coro : m_toResume) coro.resumeOrDefer();
    m_toResume.clear();
}

void VlTriggerScheduler::moveToResumeQueue(const char* eventDescription) {
#ifdef VL_DEBUG
    if (!m_fired.empty()) {
        VL_DEBUG_IF(VL_DBG_MSGF("         Moving to resume queue processes waiting for %s:\n",
                                eventDescription);
                    for (const auto& susp : m_fired) {
                        VL_DBG_MSGF("           - ");
                        susp.dump();
                    });
    }
#endif
    if (VL_UNLIKELY(Verilated::threadContextp()->gotFinish())) {
        m_toResume.clear();
        m_fired.clear();
        return;
    }
    std::swap(m_fired, m_toResume);
}

void VlTriggerScheduler::ready(const char* eventDescription) {
#ifdef VL_DEBUG
    if (!m_awaiting.empty()) {
        VL_DEBUG_IF(
            VL_DBG_MSGF("         Committing processes waiting for %s:\n", eventDescription);
            for (const auto& susp : m_awaiting) {
                VL_DBG_MSGF("           - ");
                susp.dump();
            });
    }
#endif
    if (VL_UNLIKELY(Verilated::threadContextp()->gotFinish())) {
        m_fired.clear();
        m_awaiting.clear();
        return;
    }
    const size_t expectedSize = m_fired.size() + m_awaiting.size();
    if (m_fired.capacity() < expectedSize) m_fired.reserve(expectedSize * 2);
    m_fired.insert(m_fired.end(), std::make_move_iterator(m_awaiting.begin()),
                   std::make_move_iterator(m_awaiting.end()));
    m_awaiting.clear();
}

#ifdef VL_DEBUG
void VlTriggerScheduler::dump(const char* eventDescription) const {
    if (m_toResume.empty()) {
        VL_DBG_MSGF("         No process to resume waiting for %s\n", eventDescription);
    } else {
        for (const auto& susp : m_toResume) {
            VL_DBG_MSGF("         Processes to resume waiting for %s:\n", eventDescription);
            VL_DBG_MSGF("           - ");
            susp.dump();
        }
    }
    if (!m_fired.empty()) {
        VL_DBG_MSGF("         Triggered processes waiting for %s:\n", eventDescription);
        for (const auto& susp : m_awaiting) {
            VL_DBG_MSGF("           - ");
            susp.dump();
        }
    }
    if (!m_awaiting.empty()) {
        VL_DBG_MSGF("         Not triggered processes waiting for %s:\n", eventDescription);
        for (const auto& susp : m_awaiting) {
            VL_DBG_MSGF("           - ");
            susp.dump();
        }
    }
}
#endif

//======================================================================
// VlDynamicTriggerScheduler:: Methods

#ifdef VL_DEBUG
std::atomic<size_t> VlWaitQueue::s_maxSlotsForTest{0};
std::atomic<size_t> VlDynamicTriggerScheduler::s_evaluatedForTest{0};
std::atomic<size_t> VlDynamicTriggerScheduler::s_watchedForTest{0};
#endif

bool VlDynamicTriggerScheduler::evaluate() {
    if (VL_UNLIKELY(Verilated::threadContextp()->gotFinish())) {
        m_anyTriggered = false;
        shutdown();
        m_suspended.clear();
        m_evaluated.clear();
        m_triggered.clear();
        m_selectedWaiters.clear();
        m_post.clear();
        return false;
    }
    ++m_evals;
    // As the trigger of an evaluated named-event wait (see V3SenExprBuilder), resume no waiter
    // once $finish is pending
    bool woken = false;
    if (VL_UNLIKELY(m_pendingHeadp.load(std::memory_order_relaxed)
                    && !Verilated::threadContextp()->finishPending())) {
        VlCoroutineVec killed;  // Destroyed after the wait lists are released
        woken = wakePending(killed);
        VlCoroutineHandle::dropKilled(killed);
    }
    // The waits through a handle written since may now refer to another event, or none. Not once
    // $finish is pending, as the pending wait lists were not drained then, and event triggers
    // are not set then anyway.
    if (VL_UNLIKELY(m_handlesWritten.load(std::memory_order_relaxed)
                    && !Verilated::threadContextp()->finishPending())) {
        m_handlesWritten.store(false, std::memory_order_relaxed);
        takeHandleWaiters();
    }
    // The waits watching values that changed since may now have their triggers set. Not once
    // $finish is pending, as for the wait lists above.
    const bool watchWoken = VL_UNLIKELY(m_watchingp)
                            && !Verilated::threadContextp()->finishPending()
                            && m_watchingp->m_opsp->m_compare(*this);
    m_anyTriggered = false;
    VL_DEBUG_IF(dump(););
    std::swap(m_suspended, m_evaluated);
#ifdef VL_DEBUG
    s_evaluatedForTest.fetch_add(m_evaluated.size() + m_listWoken.size()
                                     + (m_watchingp ? m_watchingp->m_watchWoken.size() : 0),
                                 std::memory_order_relaxed);
#endif
    m_evaluating = true;
    m_step = Step::EVALUATE;
    if (m_listWoken.empty() && !watchWoken) {
        // In a design with wait queues, evaluating a trigger changes no mailbox (see V3Timing),
        // so a waiter selected above would have seen the same had it tested its condition here
        if (VL_LIKELY(!m_skippable)) {
            for (auto& coro : m_evaluated) coro.resume();
        } else {
            m_skippable = false;  // Until a coroutine awaits a skippable evaluation again
            for (auto& coro : m_evaluated) resumeOrSkip(coro);
        }
    } else {
        m_skippable = false;  // Until a coroutine awaits a skippable evaluation again
        if (VL_UNLIKELY(watchWoken)) {
            m_watchingp->m_opsp->m_evaluateWoken(*this);
        } else {
            evaluateWithListWoken();
        }
    }
    m_step = Step::OTHER;
    m_evaluating = false;
    m_evaluated.clear();
    m_seqAtEvaluate = m_lastWaitSeq;
    return m_anyTriggered || woken;
}

void VlDynamicTriggerScheduler::takeHandleWaiters() {
    // The killed waiters of every list were dropped just before, as killing a waiter makes its
    // list pending (see evaluate), so each waiter left has its slot. Lists with waiters to
    // evaluate are live, as fired ones were drained just before. A handle write takes the
    // waiters to evaluate whose handles may have changed: those given with their handles stay
    // in their slots while the handles keep the values they had when they started waiting, so
    // they still reach the same event, and their processes still wait, else they evaluate their
    // triggers, after a pass over the slots of the lists that have had waiters to evaluate since
    // the last time, and the sort of the waiters taken. The waiters to resume stay in their
    // slots.
    size_t keptLists = 0;
    for (VlEventWaitList* const listp : m_evaluatorLists) {
        VlEventWaitList& list = *listp;
        VlCoroutineVec& waiters = list.m_waiters;
        const size_t emptySlots = list.m_emptySlots;
        size_t kept = 0;
        for (const size_t index : list.m_evaluatorSlots) {
            VlCoroutineHandle& coro = waiters[index];
            if (!coro.framep()) continue;
            const VlSkippableWait* const waitp = coro.skipWaitp();
            if (waitp && coro.waiting() && waitp->unchanged()) {
                list.m_evaluatorSlots[kept++] = index;
                continue;
            }
            coro.waitListp(nullptr);
            m_listWoken.push_back(std::move(coro));
            ++list.m_emptySlots;
        }
        if (kept) {
            // Its slots of the waiters kept stay, in order, though compacting may move them
            list.m_evaluatorSlots.resize(kept);
            m_evaluatorLists[keptLists++] = listp;
        } else {
            list.m_evaluatorsListed = false;
            releaseEvaluatorSlots(list);
        }
        if (list.m_emptySlots == emptySlots) continue;
        if (list.m_emptySlots >= waiters.size() - list.m_emptySlots) compact(list);
        if (waiters.empty()) {
            // The event may have died, as a member of a class object reached through a handle
            // written since (see VlEventWaitLink)
            detach(list);
            recycle(list);
        }
    }
    m_evaluatorLists.resize(keptLists);
    if (VL_UNLIKELY(m_watchingp)) m_watchingp->m_opsp->m_takeHandleWaiters(*this);
}

uint64_t VlDynamicTriggerScheduler::listWokenKey(const VlCoroutineHandle& coro) const {
    // A wait that started before the last evaluate() would have awaited trigger evaluation
    // again when resumed for its post update, as waits on events have one, or else right after
    // evaluating its trigger
    const uint64_t key = coro.waitKey();
    if ((key & ~WAIT_KEY_SEQ) == WAIT_KEY_STARTED && (key & WAIT_KEY_SEQ) <= m_seqAtEvaluate) {
        const bool direct = coro.listWait() == VlPromise::ListWait::EVALUATE_DIRECT;
        return (key & WAIT_KEY_SEQ) | (direct ? WAIT_KEY_EVALUATED : WAIT_KEY_POST_UPDATED);
    }
    return key;
}

void VlDynamicTriggerScheduler::evaluateWithListWoken() {
    // The coroutines awaiting trigger evaluation are in the order of their keys (see
    // startWait). Resume each coroutine woken on a wait list among them at its key, so all
    // triggers are evaluated in the same order as if all had been evaluated at every
    // evaluate(), with the same side effects, and the post updates follow that order.
    m_listOrder.clear();
    m_listOrder.reserve(m_listWoken.size());
    for (size_t i = 0; i < m_listWoken.size(); ++i) {
        m_listOrder.emplace_back(listWokenKey(m_listWoken[i]), i);
    }
    std::sort(m_listOrder.begin(), m_listOrder.end());
    // Only the coroutines not resumed yet are searched, as resuming one rekeys it
    auto nextIt = m_evaluated.begin();
    for (const std::pair<uint64_t, size_t>& keySlot : m_listOrder) {
        const auto endIt = std::upper_bound(
            nextIt, m_evaluated.end(), keySlot.first,
            [](uint64_t key, const VlCoroutineHandle& coro) { return key < coro.waitKey(); });
        for (; nextIt != endIt; ++nextIt) resumeOrSkip(*nextIt);
        m_listWoken[keySlot.second].resume();
    }
    for (; nextIt != m_evaluated.end(); ++nextIt) resumeOrSkip(*nextIt);
    m_listWoken.clear();
}

void VlDynamicTriggerScheduler::resumeOrSkip(VlCoroutineHandle& coro) {
    // Checked at its turn, so it sees what evaluating the triggers before it did
    VlSkippableWait* const waitp = coro.skipWaitp();
    if (waitp && coro.waiting() && waitp->unchanged()) {
        // It awaits trigger evaluation again in place, as it would have after evaluating it
        startWait(coro.coro());
        m_skippable = true;
        m_suspended.push_back(std::move(coro));
    } else {
        coro.resume();
    }
}

void VlDynamicTriggerScheduler::shutdown() {
    // Only the newest wait list of an event refers to it (see waitListOf), and the two unlink
    // each other, so the scheduler and the events may be destroyed in either order.
    // The coroutines are destroyed after every wait list is released, and every process is
    // unlinked from its list.
    VlCoroutineVec waiters;
    m_pendingHeadp.store(nullptr, std::memory_order_relaxed);
    m_passedTo.clear();
    for (VlEventWaitList& list : m_waitLists) {
        // A free list has neither an event, a wait queue nor waiters. A fired list that a newer
        // one replaced on its event has only waiters (see waitListOf).
        if (!list.m_eventp && !list.m_queuep && list.m_waiters.empty()
            && !list.m_selectedProcess) {
            continue;
        }
        detach(list);
        // A waiter selected on a wait queue is linked to the list until it resumes
        if (list.m_selectedProcess) list.m_selectedProcess->waitListp(nullptr);
        for (VlCoroutineHandle& coro : list.m_waiters) {
            coro.waitListp(nullptr);
            waiters.push_back(std::move(coro));
        }
        recycle(list);
    }
    for (VlEventWaitList* const listp : m_evaluatorLists) listp->m_evaluatorsListed = false;
    m_evaluatorLists.clear();
    m_firedEventps.clear();
    m_firedKeepps.clear();
    // The coroutines awaiting trigger evaluation are destroyed once every list is released, and
    // before the waits watching values, whose storage holds the links of the waits reading
    // elements or sizes (see evaluationSelects)
    m_suspended.clear();
    m_evaluated.clear();
    // The waiters of watched values are destroyed once every list is released
    if (VL_UNLIKELY(m_watchingp)) m_watchingp->m_opsp->m_shutdown(*this);
}

VlEventWaitList& VlDynamicTriggerScheduler::takeWaitList() {
    VlEventWaitList* listp;
    if (m_freeWaitLists.empty()) {
        m_waitLists.emplace_back();
        listp = &m_waitLists.back();
        listp->m_headpp = &m_pendingHeadp;
        listp->m_reevaluatep = &m_handlesWritten;
        listp->m_schedp = this;
    } else {
        listp = m_freeWaitLists.back();
        m_freeWaitLists.pop_back();
    }
    return *listp;
}

VlEventWaitList& VlDynamicTriggerScheduler::waitListOf(VlEvent& event) {
    VlEventWaitList* listp = static_cast<VlEventWaitList*>(event.waitp());
    // A fire only unblocks processes that were already waiting (IEEE 1800-2023 15.5.2), so a
    // fired wait list takes no new waiters
    if (!listp || listp->m_fired.load(std::memory_order_relaxed)) {
        if (listp) {
            // Only the list the event refers to refers to the event, so whichever of the two
            // goes first unlinks the other (see ~VlEvent). The fired list keeps its waiters
            // until it drains; the fired state of the event is retired as if it had drained.
            if (listp->m_resumers) {
                m_firedEventps.push_back(&event);
                if (listp->m_keepp) m_firedKeepps.push_back(std::move(listp->m_keepp));
            }
            listp->m_eventp = nullptr;
        }
        listp = &takeWaitList();
        listp->m_eventp = &event;
        event.waitp(listp);
    }
    return *listp;
}

void VlDynamicTriggerScheduler::addWaiter(VlEvent& event, std::shared_ptr<VlEvent>&& keepp,
                                          std::coroutine_handle<VlPromise> coro,
                                          VlProcess* const processp, VlFileLineDebug fileline,
                                          VlSkippableWait* skipWaitp) VL_MT_UNSAFE_ONE {
    VlEventWaitList& list = waitListOf(event);
    if (keepp && !list.m_keepp) list.m_keepp = std::move(keepp);
    // A waiter that evaluates its trigger retires the fired state of the event by its own post
    // update, as when evaluating its trigger at every evaluate()
    const size_t index = list.m_waiters.size();
    const bool evaluates = coro.promise().m_listWait == VlPromise::ListWait::EVALUATE
                           || coro.promise().m_listWait == VlPromise::ListWait::EVALUATE_DIRECT;
    if (!evaluates) {
        // The waiters to resume are resumed in the order their lists got their first such
        // waiter, as when only they were on wait lists, whatever waiters to evaluate the lists
        // got before (see wakePending)
        if (!list.m_resumers) list.m_seq = m_nextSeq++;
        ++list.m_resumers;
    } else {
        list.m_evaluatorSlots.push_back(index);
        if (!list.m_evaluatorsListed) {
            list.m_evaluatorsListed = true;
            m_evaluatorLists.push_back(&list);
        }
    }
    list.m_waiters.emplace_back(coro, processp, fileline);
    list.m_waiters[index].skipWaitp(skipWaitp);
    // A killed process runs on until it waits, which only leaves its destruction
    if (processp) {
        processp->waitIndex(index);
        processp->waitEvaluates(evaluates);
        processp->waitListp(&list);
        if (VL_UNLIKELY(processp->state() == VlProcess::KILLED)) list.noteKilled(*processp);
    }
}

void VlDynamicTriggerScheduler::addQueueWaiter(const VlWaitQueue& queue,
                                               std::coroutine_handle<VlPromise> coro,
                                               VlProcess* const processp,
                                               VlFileLineDebug fileline) {
    if (!queue.m_listp) {
        VlEventWaitList& list = takeWaitList();
        // All its waiters resume (see addWaiter)
        list.m_seq = m_nextSeq++;
        list.m_isQueue = true;
        list.m_queuep = &queue;
        queue.m_listp = &list;
    }
    VlEventWaitList& list = *queue.m_listp;
    VlCoroutineVec& waiters = list.m_waiters;
    size_t index;
    // A killed selected waiter ends its turn before it is destroyed (see resumeSelected), so no
    // other frame in the storage of its frame is taken for it
    if (list.m_selectedFramep == coro.address()) {
        // The selected waiter may not proceed yet, so it takes back its slot, ahead of the later
        // waiters, and ends its turn
        index = list.m_selectedSlot;
        waiters[index] = VlCoroutineHandle{coro, processp, fileline};
        list.m_selectedFramep = nullptr;
        list.m_selectedProcess.reset();
        --list.m_emptySlots;
        if (index < list.m_headSlot) list.m_headSlot = index;
    } else {
        index = waiters.size();
        waiters.emplace_back(coro, processp, fileline);
        list.m_enrolledAt.emplace_back();
    }
    // A waiter that starts waiting now would test its condition at the next trigger evaluation
    list.m_enrolledAt[index] = m_evals;
    ++list.m_live;
    // A killed process runs on until it waits, which only leaves its destruction
    if (processp) {
        processp->waitIndex(index);
        processp->waitEvaluates(false);
        processp->waitListp(&list);
        if (VL_UNLIKELY(processp->state() == VlProcess::KILLED)) list.noteKilled(*processp);
    }
    // Compact once half the slots are empty, so each served waiter costs O(1) amortized, unless
    // a slot is kept for a selected waiter
    if (!list.m_selectedFramep && list.m_emptySlots >= waiters.size() - list.m_emptySlots) {
        compact(list);
    }
#ifdef VL_DEBUG
    size_t most = VlWaitQueue::s_maxSlotsForTest.load(std::memory_order_relaxed);
    while (most < waiters.size()
           && !VlWaitQueue::s_maxSlotsForTest.compare_exchange_weak(most, waiters.size(),
                                                                    std::memory_order_relaxed)) {}
#endif
}

size_t VlDynamicTriggerScheduler::firstWaiterSlot(VlEventWaitList& list) {
    VlCoroutineVec& waiters = list.m_waiters;
    size_t& slot = list.m_headSlot;
    // Empty, or with a killed waiter, which the next drain of the list drops
    while (slot < waiters.size() && (!waiters[slot].framep() || waiters[slot].killed())) ++slot;
    return slot;
}

bool VlDynamicTriggerScheduler::selectFirst(VlEventWaitList& list) {
    VlCoroutineVec& waiters = list.m_waiters;
    size_t& slot = list.m_headSlot;
    if (firstWaiterSlot(list) < waiters.size()) {
        VlCoroutineHandle& coro = waiters[slot];
        list.m_selectedFramep = coro.framep();
        list.m_selectedSlot = slot;
        // The process stays linked to the list until it resumes, so that killing it before
        // then passes its turn on (see resumeSelected).
        if (VlProcess* const processp = coro.processp()) {
            processp->waitIndex(VlEventWaitLink::SELECTED);
            list.m_selectedProcess = coro.process();
        }
        --list.m_live;
        ++list.m_emptySlots;
        if (m_resuming) {
            // Passed the turn while resuming (see queuePassTurn)
            m_passedTo.emplace_back(std::move(coro), &list);
        } else {
            // Resumed only if not finishing by then (see resume)
            m_selectedWaiters.emplace_back(m_triggered.size(), &list);
            m_triggered.push_back(std::move(coro));
        }
        ++slot;
        return true;
    }
    return false;
}

void VlDynamicTriggerScheduler::queueWake(VlEventWaitList& list, IData available) {
    // Logic in parallel MTasks may call this. 'm_resuming' is false then, so apart from its
    // availability bookkeeping it only reads the state of the list, which nothing writes while
    // they run, and notifies the list (see VlEventWaitLink). It does not make concurrent
    // accesses to one mailbox safe.
    setAvailable(list, available);
    // A selected waiter takes its turn, or waits again, before another one is selected
    if (!list.m_live || list.m_selectedFramep) return;
    // Added while resuming, else by logic in an MTask, or before the trigger evaluation
    if (m_resuming) {
        queuePassTurn(list);
    } else {
        list.notifyOne();
    }
}

void VlDynamicTriggerScheduler::setAvailable(VlEventWaitList& list, IData available) {
    // Called like queueWake()
    VL_DEBUG_IFDEF(assert(!m_evaluating););
    // The first change since the last trigger evaluation notes what was available then
    if (list.m_availTag != m_evals) {
        list.m_availTag = m_evals;
        list.m_availAtEval = list.m_available;
    }
    list.m_available = available;
}

bool VlDynamicTriggerScheduler::queueEligible(const VlEventWaitList& list, size_t slot) const {
    // Had it tested its condition at the last trigger evaluation, the waiter would resume in
    // this resume() if it waited then, and its mailbox had a message or room then
    const bool availAtEval
        = list.m_availTag == m_evals ? list.m_availAtEval : list.m_available != 0;
    return list.m_enrolledAt[slot] < m_evals && availAtEval;
}

void VlDynamicTriggerScheduler::queuePassTurn(VlEventWaitList& list) {
    const size_t slot = firstWaiterSlot(list);
    VL_DEBUG_IFDEF(assert(slot < list.m_waiters.size()););
    // No waiter on a wait list resumes once $finish is pending
    const VerilatedContext* const contextp = Verilated::threadContextp();
    if (!queueEligible(list, slot) || contextp->gotFinish() || contextp->finishPending()) {
        list.notifyOne();
        return;
    }
    selectFirst(list);
}

void VlDynamicTriggerScheduler::queueRelease(VlEventWaitList& list, IData remaining) {
    setAvailable(list, remaining);
    // Only the selected waiter releases its turn (see verilated_std.sv)
    VL_DEBUG_IFDEF(assert(list.m_selectedFramep););
    list.m_selectedFramep = nullptr;
    list.m_selectedProcess.reset();
    // Waiters that arrived while one was selected were added without compacting the list (see
    // addQueueWaiter), so compact here
    if (list.m_emptySlots >= list.m_waiters.size() - list.m_emptySlots) compact(list);
    // The selected waiter resumes only while resuming
    VL_DEBUG_IFDEF(assert(m_resuming););
    if (remaining && list.m_live) queuePassTurn(list);
    freeIfIdle(list);
}

void VlDynamicTriggerScheduler::dropSelected(VlEventWaitList& list, VlCoroutineHandle& coro) {
    // Its kill put a killed one on the killed chain of the list, which only holds the kills since
    // the last drain, so finding it is linear in those
    if (VlProcess* const killedp = coro.killed() ? coro.processp() : nullptr) {
        VlProcess* prevp = nullptr;
        for (VlProcess* processp = list.m_killedHeadp; processp != killedp;
             processp = processp->nextKilledp()) {
            prevp = processp;
        }
        if (prevp) {
            prevp->nextKilledp(killedp->nextKilledp());
        } else {
            list.m_killedHeadp = killedp->nextKilledp();
        }
    }
    coro.waitListp(nullptr);
    list.m_selectedFramep = nullptr;
    list.m_selectedProcess.reset();
}

void VlDynamicTriggerScheduler::freeIfIdle(VlEventWaitList& list) {
    // A list on the pending chain is freed by its drain
    if (list.m_selectedFramep || list.m_emptySlots != list.m_waiters.size()
        || list.m_pending.load(std::memory_order_relaxed)) {
        return;
    }
    detach(list);
    recycle(list);
}

bool VlDynamicTriggerScheduler::drainQueue(VlEventWaitList& list, VlCoroutineVec& killed) {
    VlCoroutineVec& waiters = list.m_waiters;
    bool wake = list.m_wokenOne.exchange(false, std::memory_order_relaxed);
    // The first waiter, killed or not, which may have waited again with something available
    // for the ones after it, as a semaphore waiter needing more keys than there are
    size_t head = list.m_headSlot;
    while (head < waiters.size() && !waiters[head].framep()) ++head;
    for (VlProcess* processp = list.takeKilled(); processp;) {
        VlProcess* const nextp = processp->nextKilledp();
        const size_t index = processp->waitIndex();
        if (index == head) wake = true;
        // A selected waiter killed before it resumed passed its turn on where it would have
        // resumed (see resumeSelected)
        VL_DEBUG_IFDEF(assert(index < waiters.size() && waiters[index].processp() == processp););
        waiters[index].waitListp(nullptr);
        killed.push_back(std::move(waiters[index]));
        ++list.m_emptySlots;
        processp = nextp;
    }
    // A selected waiter resumes before the next drain, which clears a killed one
    VL_DEBUG_IFDEF(assert(!list.m_selectedFramep););
    if (list.m_emptySlots >= waiters.size() - list.m_emptySlots) compact(list);
    // Only if there is something to take, as what woke it may have been taken since, which a
    // later message or room notifies again
    if (wake && list.m_available && selectFirst(list)) return true;
    // A list whose wait queue was destroyed has no waiters, as they keep its class object alive
    freeIfIdle(list);
    return false;
}

void VlDynamicTriggerScheduler::compact(VlEventWaitList& list) {
    VlCoroutineVec& waiters = list.m_waiters;
    const bool ordered = !list.m_enrolledAt.empty();
    list.m_evaluatorSlots.clear();
    size_t kept = 0;
    for (size_t i = 0; i < waiters.size(); ++i) {
        if (!waiters[i].framep()) continue;
        if (kept != i) {
            waiters[kept] = std::move(waiters[i]);
            if (ordered) list.m_enrolledAt[kept] = list.m_enrolledAt[i];
        }
        waiters[kept].waitIndex(kept);
        if (waiters[kept].listEvaluates()) list.m_evaluatorSlots.push_back(kept);
        ++kept;
    }
    waiters.erase(waiters.begin() + kept, waiters.end());
    if (ordered) list.m_enrolledAt.resize(kept);
    // Release most of the storage of a list left with few waiters, so a list does not keep the
    // storage for the waiters to evaluate that once moved through it, for example while a
    // waiter to resume keeps it live
    shrinkStorage(waiters);
    shrinkStorage(list.m_evaluatorSlots);
    list.m_emptySlots = 0;
    list.m_headSlot = 0;
}

template <typename T>
void VlDynamicTriggerScheduler::shrinkStorage(std::vector<T>& vec) {
    // Only below a quarter, so the storage still grows in amortized constant time. Not by
    // shrink_to_fit(), which the library may ignore, as it does without exceptions.
    if (vec.capacity() > MAX_FREE_CAPACITY && vec.capacity() / 4 > vec.size()) {
        std::vector<T>{std::make_move_iterator(vec.begin()), std::make_move_iterator(vec.end())}
            .swap(vec);
    }
}

void VlDynamicTriggerScheduler::releaseEvaluatorSlots(VlEventWaitList& list) {
    // The waiters to evaluate come back to the list only if their handles still reach its event,
    // so its storage for their slots is released, as for the storage of its waiters (see recycle)
    if (list.m_evaluatorSlots.capacity() > MAX_FREE_CAPACITY) {
        std::vector<size_t>{}.swap(list.m_evaluatorSlots);
    } else {
        list.m_evaluatorSlots.clear();
    }
}

void VlDynamicTriggerScheduler::detach(VlEventWaitList& list) {
    // The waiters still keep the event's storage alive. A newer wait list may already have
    // replaced this one on the event.
    if (list.m_eventp) {
        if (list.m_eventp->waitp() == &list) list.m_eventp->waitp(nullptr);
        list.m_eventp = nullptr;
    }
    if (list.m_queuep) {
        list.m_queuep->m_listp = nullptr;
        list.m_queuep = nullptr;
    }
}

void VlDynamicTriggerScheduler::recycle(VlEventWaitList& list) {
    if (list.m_waiters.capacity() > MAX_FREE_CAPACITY) {
        VlCoroutineVec{}.swap(list.m_waiters);
    } else {
        list.m_waiters.clear();
    }
    list.m_pending.store(false, std::memory_order_relaxed);
    list.m_fired.store(false, std::memory_order_relaxed);
    list.m_wokenOne.store(false, std::memory_order_relaxed);
    list.m_live = 0;
    list.m_keepp.reset();
    list.m_resumers = 0;
    releaseEvaluatorSlots(list);
    // Its killed chain is dropped unread: its waiters are gone, or the model finished
    list.m_killedHeadp = nullptr;
    list.m_emptySlots = 0;
    list.m_isQueue = false;
    list.m_headSlot = 0;
    list.m_selectedFramep = nullptr;
    list.m_selectedSlot = 0;
    list.m_selectedProcess.reset();
    list.m_available = 0;
    if (list.m_enrolledAt.capacity() > MAX_FREE_CAPACITY) {
        std::vector<uint64_t>{}.swap(list.m_enrolledAt);
    } else {
        list.m_enrolledAt.clear();
    }
    list.m_availTag = 0;
    m_freeWaitLists.push_back(&list);
}

bool VlDynamicTriggerScheduler::wakePending(VlCoroutineVec& killed) {
    // Any thread may have fired an event or killed a waiter, but all have finished before trigger
    // evaluation. Parallel MTasks push in any order, so the lists are drained in the order they
    // got their first waiter to resume, and their waiters resume in the same order on any number
    // of threads.
    VlEventWaitLink* linkp = m_pendingHeadp.exchange(nullptr, std::memory_order_acquire);
    m_drainedLists.clear();
    for (; linkp; linkp = linkp->m_nextp) {
        m_drainedLists.push_back(static_cast<VlEventWaitList*>(linkp));
    }
    std::sort(m_drainedLists.begin(), m_drainedLists.end(),
              [](const VlEventWaitList* ap, const VlEventWaitList* bp) {  //
                  return ap->m_seq < bp->m_seq;
              });
    bool woken = false;
    for (VlEventWaitList* const listp : m_drainedLists) {
        VlEventWaitList& list = *listp;
        list.m_pending.store(false, std::memory_order_relaxed);
        if (listp == m_watchRelayp) {
            m_watchingp->m_opsp->m_takeKilled(*this);
            continue;
        }
        if (list.m_isQueue) {
            woken |= drainQueue(list, killed);
            continue;
        }
        VlCoroutineVec& waiters = list.m_waiters;
        if (list.m_fired.load(std::memory_order_relaxed)) {
            woken = woken || list.m_resumers;
            // A fired list takes no new waiters, so it is freed. Resuming destroys the killed
            // waiters, so its killed chain is dropped unread.
            list.takeKilled();
            for (VlCoroutineHandle& coro : waiters) {
                if (!coro.framep()) continue;  // Left empty by a dropped killed waiter
                coro.waitListp(nullptr);
                switch (coro.listWait()) {
                case VlPromise::ListWait::ACTIVE: m_triggered.push_back(std::move(coro)); break;
                case VlPromise::ListWait::REACTIVE:
                    // Transfer ownership after unlinking the waiter, just as for Active.
                    // Trigger evaluation is serialized with the Reactive scheduler's resume.
                    m_reactiveSchedp->m_fired.push_back(std::move(coro));
                    break;
                case VlPromise::ListWait::EVALUATE:
                case VlPromise::ListWait::EVALUATE_DIRECT:
                    m_listWoken.push_back(std::move(coro));
                    break;
                }
            }
            // The waiters keep the event alive until the post update step, but not an
            // assignable event, which the list keeps alive. A list replaced on its event
            // handed these over already (see waitListOf).
            if (list.m_eventp) {
                if (list.m_resumers) {
                    m_firedEventps.push_back(list.m_eventp);
                    if (list.m_keepp) m_firedKeepps.push_back(std::move(list.m_keepp));
                }
                detach(list);
            }
            recycle(list);
            continue;
        }
        // Drop each killed waiter from its slot, leaving the slot empty, and compact once half
        // the slots are empty: each kill costs O(1) amortized. In ordinary evaluation this is the
        // first trigger evaluation after the kill; while $finish is pending this drain waits, and
        // finishing removes the waiter instead. A process on the killed chain has its handle in
        // its slot on this list, as it is noted only while it waits here, and never waits again.
        for (VlProcess* processp = list.takeKilled(); processp;) {
            VlProcess* const nextp = processp->nextKilledp();
            const size_t index = processp->waitIndex();
            VL_DEBUG_IFDEF(
                assert(index < waiters.size() && waiters[index].processp() == processp););
            waiters[index].waitListp(nullptr);
            if (!waiters[index].listEvaluates()) --list.m_resumers;
            killed.push_back(std::move(waiters[index]));
            ++list.m_emptySlots;
            processp = nextp;
        }
        // Each empty slot was a waiter's, so they are no more than the slots
        if (list.m_emptySlots >= waiters.size() - list.m_emptySlots) compact(list);
        // Waiters left keep the event's storage alive, else detach while the killed ones do
        if (waiters.empty()) {
            detach(list);
            recycle(list);
        }
    }
    // Destroyed once every list is drained, as those killed on lists are (see evaluate)
    if (VL_UNLIKELY(m_watchingp)) m_watchingp->m_opsp->m_destroyKilled(*this);
    return woken;
}

void VlDynamicTriggerScheduler::doPostUpdates() {
    VL_DEBUG_IF(if (!m_post.empty())
                    VL_DBG_MSGF("         Doing post updates for processes:\n");  //
                for (const auto& susp : m_post) {
                    VL_DBG_MSGF("           - ");
                    susp.dump();
                });
    if (VL_UNLIKELY(Verilated::threadContextp()->gotFinish())) {
        m_post.clear();
        m_firedEventps.clear();
        m_firedKeepps.clear();
        return;
    }
    m_step = Step::POST_UPDATE;
    for (auto& coro : m_post) coro.resume();
    m_step = Step::OTHER;
    m_post.clear();
    // Retire the fired state of the events whose wait lists fired, as the post update of a
    // waiter evaluating its trigger would, so a later wait evaluating its trigger, for example
    // through a handle that comes to refer to the event, does not see this fire
    // (IEEE 1800-2023 15.5.2). All triggers have been sampled by now.
    for (VlEvent* const eventp : m_firedEventps) eventp->clearFired();
    m_firedEventps.clear();
    m_firedKeepps.clear();
}

void VlDynamicTriggerScheduler::resume() {
    VL_DEBUG_IF(if (!m_triggered.empty()) VL_DBG_MSGF("         Resuming processes:\n");  //
                for (const auto& susp : m_triggered) {
                    VL_DBG_MSGF("           - ");
                    susp.dump();
                });
    if (VL_UNLIKELY(Verilated::threadContextp()->gotFinish())) {
        for (const std::pair<size_t, VlEventWaitList*>& selected : m_selectedWaiters) {
            dropSelected(*selected.second, m_triggered[selected.first]);
        }
        m_triggered.clear();
        m_selectedWaiters.clear();
        return;
    }
    // Each waiter a coroutine passes the turn of a wait queue to resumes right after it, before
    // the next coroutine
    m_resuming = true;
    size_t nextSelected = 0;
    for (size_t i = 0; i < m_triggered.size(); ++i) {
        VlCoroutineHandle coro = std::move(m_triggered[i]);
        VlEventWaitList* listp = nullptr;
        if (nextSelected < m_selectedWaiters.size()
            && m_selectedWaiters[nextSelected].first == i) {
            listp = m_selectedWaiters[nextSelected++].second;
        }
        resumeSelected(coro, listp);
        while (!m_passedTo.empty()) {
            std::pair<VlCoroutineHandle, VlEventWaitList*> passedTo
                = std::move(m_passedTo.front());
            m_passedTo.pop_front();
            resumeSelected(passedTo.first, passedTo.second);
        }
    }
    m_resuming = false;
    m_triggered.clear();
    m_selectedWaiters.clear();
}

void VlDynamicTriggerScheduler::resumeSelected(VlCoroutineHandle& coro, VlEventWaitList* listp) {
    // No waiter on a wait list resumes once $finish is pending, so one selected before, for
    // example by a turn passed before a $finish in this resume(), is destroyed instead, as the
    // model then finishes. Only a $finish in this resume() gets here, as one from a parallel
    // MTask was pending before the selection (see queuePassTurn and evaluate),
    // unless the model is evaluated from an MTask of another one, which this does not cover.
    if (listp) {
        const bool finishing = Verilated::threadContextp()->gotFinish();
        if (VL_UNLIKELY(finishing || coro.killed())) {
            dropSelected(*listp, coro);
            if (finishing) return;
            // Killed since it was selected, so it is destroyed instead, and the next waiter takes
            // the turn if it would have resumed in this resume() had it tested its condition, and
            // something is still available
            if (listp->m_available && listp->m_live) queuePassTurn(*listp);
        }
        // A selected waiter takes its turn now, before the turn passes on
        coro.resume();
        return;
    }
    coro.resumeOrDefer();
}

#ifdef VL_DEBUG
void VlDynamicTriggerScheduler::dump() const {
    if (m_suspended.empty()) {
        VL_DBG_MSGF("         No suspended processes waiting for dynamic trigger evaluation\n");
    } else {
        for (const auto& susp : m_suspended) {
            VL_DBG_MSGF("         Suspended processes waiting for dynamic trigger evaluation:\n");
            VL_DBG_MSGF("           - ");
            susp.dump();
        }
    }
    bool listed = false;
    for (const VlEventWaitList& list : m_waitLists) {
        for (const auto& susp : list.m_waiters) {
            if (!susp.framep()) continue;  // Left empty by a dropped killed waiter
            if (!listed) {
                VL_DBG_MSGF("         Suspended processes waiting on event wait lists:\n");
                listed = true;
            }
            VL_DBG_MSGF("           - ");
            susp.dump();
        }
    }
}
#endif

//======================================================================
// VlForkSync:: Methods

void VlProcess::forkSyncOnKill(std::shared_ptr<VlForkSyncState> forkSyncp) {
    // Until dropped, the kill callback may call done(), so it counts as a resumer
    ++forkSyncp->m_resumers;
    m_forkSyncOnKillp
        = {std::move(forkSyncp), [](VlForkSyncState* statep) { statep->releaseResumer(); }};
    m_forkSyncOnKillDone = false;
}

void VlProcess::forkSyncOnKillClear(VlForkSyncState* forkSyncp) {
    if (m_forkSyncOnKillp.get() != forkSyncp) return;
    m_forkSyncOnKillp = nullptr;
    m_forkSyncOnKillDone = false;
}

void VlProcess::disableNested(bool kill, int depth) {
    // Shallow trees, the usual ones, are disabled recursively, the cheapest way; deeper levels
    // without recursing, as a chain of nested forks may be deeper than the stack allows
    // recursion. Recursing this deep needs well under the smallest default thread stack
    // (128 KiB), even unoptimized with sanitizers.
    static constexpr int MAX_DEPTH = 64;
    if (depth >= MAX_DEPTH) {
        disableTree(kill);
        return;
    }
    if (kill) state(KILLED);
    // childp->disableNested() may resume coroutines and mutate m_children
    const std::set<VlProcess*> children = m_children;
    for (VlProcess* const childp : children) {
        childp->disableNested(!childp->completed(), depth + 1);
    }
    if (kill) m_forkSyncOnKillp = nullptr;
}

void VlProcess::disableTree(bool kill) {
    // A process disabling its children, which it took when it started disabling them, as
    // disabling a child may resume coroutines that change them
    struct Level final {
        VlProcess* procp;  // The process
        bool killed;  // If killed here, so its fork..join on-kill counter goes once done
        size_t begin;  // Index of its first child in 'children'
        size_t next;  // Index of the next child to disable
        size_t end;  // Index after its last child
    };
    // The descendants are disabled depth first, each before its children, keeping the levels
    // of those with children on a stack rather than recursing, as a chain of nested forks may be
    // deeper than the stack allows recursion; their children share one buffer, deepest last
    std::vector<Level> levels;
    std::vector<VlProcess*> children;
    VlProcess* procp = this;  // Process to disable next, if any
    while (true) {
        if (procp) {
            if (kill) procp->state(KILLED);
            if (!procp->m_children.empty()) {
                const size_t begin = children.size();
                children.insert(children.end(), procp->m_children.begin(),
                                procp->m_children.end());
                levels.push_back(Level{procp, kill, begin, begin, children.size()});
            } else if (kill) {
                procp->m_forkSyncOnKillp = nullptr;
            }
            procp = nullptr;
        }
        if (levels.empty()) return;
        Level& level = levels.back();
        if (level.next < level.end) {
            procp = children[level.next++];
            kill = !procp->completed();
            continue;
        }
        if (level.killed) level.procp->m_forkSyncOnKillp = nullptr;
        children.resize(level.begin);
        levels.pop_back();
    }
}

void VlProcess::state(int s) {
    if (completed()) {
        // We can't change the sttaus of completed process
        return;
    }
    m_state = s;
    detachIfDone();
    // The parent's 'wait fork' may now proceed
    // Only the fired state and the waiters of this internal event are used, not its triggered
    // state, so it needs no evaluation stamp
    if (completed() && m_parentp && m_parentp->m_forkDonep) m_parentp->m_forkDonep->fire(0);
    if (s == KILLED && m_waitListp) m_waitListp->noteKilled(*this);
    // A process waiting to evaluate its trigger, set running, for example by resume(), is set
    // back to waiting when it evaluates its trigger, at every trigger evaluation when polling
    if (VL_UNLIKELY(m_waitEvaluates) && s != KILLED && m_waitListp) {
        m_waitListp->noteStateChanged();
    }
    if (s == KILLED && m_forkSyncOnKillp && !m_forkSyncOnKillDone) {
        m_forkSyncOnKillDone = true;
        m_forkSyncOnKillp->done();
        m_forkSyncOnKillp = nullptr;
    }
}

void VlForkSync::onKill(const VlProcessRef& process) {
    if (!process) return;
    process->forkSyncOnKill(m_state);
}

void VlForkSyncState::releaseResumer() {
    if (--m_resumers) return;
    // Nothing can call done() anymore, e.g. the forked processes were destroyed with the model,
    // so destroy the coroutine waiting at the join, as it owns this state through its frame
    m_susp.destroyForever();
}

void VlForkSyncState::done(const char* filename, int lineno) {
    VL_DEBUG_IF(VL_DBG_MSGF("             Process forked at %s:%d finished\n", filename, lineno););
    if (!m_inited) {
        ++m_pendingDones;
        return;
    }
    if (m_counter > 0) m_counter--;
    if (m_counter != 0) return;
    if (m_inDone) {
        m_resumePending = true;
        return;
    }
    m_inDone = true;
    do {
        m_resumePending = false;
        m_susp.resumeOrDefer();
    } while (m_resumePending && m_inited && m_counter == 0);
    m_inDone = false;
}

//======================================================================
// VlPromise:: Methods

VlCoroutine VlPromise::get_return_object() { return {this}; }

VlPromise::~VlPromise() {
    // Indicate to the return object that the coroutine has finished or been destroyed
    if (m_corop) m_corop->m_promisep = nullptr;
    // If there is a continuation, destroy it
    if (m_continuation) m_continuation.destroy();
}

std::suspend_never VlPromise::final_suspend() noexcept {
    // Indicate to the return object that the coroutine has finished
    if (m_corop) {
        m_corop->m_promisep = nullptr;
        // Forget the return value, we won't need it and it won't be able to let us know if
        // it's destroyed
        m_corop = nullptr;
    }
    // If there is a continuation, resume it
    if (m_continuation) {
        m_continuation();
        m_continuation = nullptr;
    }
    return {};
}
