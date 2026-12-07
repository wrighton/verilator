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
    if (m_process && m_process->state() != VlProcess::KILLED && !m_coro.promise().m_forever) {
        m_process->state(VlProcess::FINISHED);
    }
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
        VL_DEBUG_IF(VL_DBG_MSGF("             Resuming: "); dump(););
        VlDelayScheduler* const prevReactivep = t_reactivep;
        t_reactivep = m_reactivep;
        if (m_process && m_process->isKilled()) {
            destroy();
        } else {
            // This may run within another process, e.g. one killing a process that is being
            // joined, so make that process current again afterwards. Not owned, see
            // VlProcess::currentp().
            VlProcess* const callerProcessp = VlProcess::currentp();
            if (m_process) m_process->state(VlProcess::RUNNING);
            VlProcess::currentp(m_process.get());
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
        if (handle.m_process && handle.m_process->state() == VlProcess::KILLED) {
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
        return;
    }
    bool resumed = false;

    while (!m_queue.empty() && (m_queue.cbegin()->first == m_context.time())) {
        VlCoroutineHandle handle = std::move(m_queue.begin()->second);
        m_queue.erase(m_queue.begin());
        handle.resumeOrDefer();
        resumed = true;
    }

    if (!resumed) {
        if (m_context.time() == 0) {
            // Nothing was scheduled at time 0, but resume() got called due to --x-initial-edge
            return;
        }

        VL_FATAL_MT(__FILE__, __LINE__, "",
                    "%Error: Encountered process that should've been resumed at an "
                    "earlier simulation time. Missed a time slot?\n");
    }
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

bool VlDelayScheduler::resumeReactive() {
#ifdef VL_DEBUG
    VL_DEBUG_IF(dump(); VL_DBG_MSGF("         Resuming Reactive region processes\n"););
#endif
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
    if (!m_queue.empty()) return m_queue.cbegin()->first;
    if (m_zeroDelayed.empty())
        VL_FATAL_MT(__FILE__, __LINE__, "", "There is no next time slot scheduled");
    return m_context.time();
}

#ifdef VL_DEBUG
void VlDelayScheduler::dump() const {
    if (m_queue.empty() && m_zeroDelayed.empty() && m_reactive.empty()) {
        VL_DBG_MSGF("         No delayed processes:\n");
    } else {
        VL_DBG_MSGF("         Delayed processes:\n");
        for (const auto& susp : m_reactive) {
            VL_DBG_MSGF("             Awaiting Reactive region resumption: ");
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

bool VlDynamicTriggerScheduler::evaluate() {
    if (VL_UNLIKELY(Verilated::threadContextp()->gotFinish())) {
        m_anyTriggered = false;
        m_suspended.clear();
        m_evaluated.clear();
        m_triggered.clear();
        m_post.clear();
        return false;
    }
    m_anyTriggered = false;
    VL_DEBUG_IF(dump(););
    std::swap(m_suspended, m_evaluated);
    for (auto& coro : m_evaluated) coro.resume();
    m_evaluated.clear();
    return m_anyTriggered;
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
        return;
    }
    for (auto& coro : m_post) coro.resume();
    m_post.clear();
}

void VlDynamicTriggerScheduler::resume() {
    VL_DEBUG_IF(if (!m_triggered.empty()) VL_DBG_MSGF("         Resuming processes:\n");  //
                for (const auto& susp : m_triggered) {
                    VL_DBG_MSGF("           - ");
                    susp.dump();
                });
    if (VL_UNLIKELY(Verilated::threadContextp()->gotFinish())) {
        m_triggered.clear();
        return;
    }
    for (auto& coro : m_triggered) coro.resumeOrDefer();
    m_triggered.clear();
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
    if (s == KILLED && m_forkSyncOnKillp && !m_forkSyncOnKillDone) {
        m_forkSyncOnKillDone = true;
        m_state = s;
        m_forkSyncOnKillp->done();
        m_forkSyncOnKillp = nullptr;
    }
    m_state = s;
}

void VlForkSync::onKill(VlProcessRef process) {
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
