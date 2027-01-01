// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Scheduling
//
// Code available from: https://verilator.org
//
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2003-2026 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************

#ifndef VERILATOR_V3SCHED_H_
#define VERILATOR_V3SCHED_H_

#include "config_build.h"
#include "verilatedos.h"

#include "V3Ast.h"

#include <array>
#include <functional>
#include <map>
#include <memory>
#include <set>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

class SenExprBuilder;
class SenTreeFinder;

//============================================================================

namespace V3Sched {

class VirtIfaceReads;

namespace util {
using VarScopeSet = std::unordered_set<const AstVarScope*>;

inline bool isVlForceVec(const AstVarScope* vscp) {
    const AstCDType* const dtypep = VN_CAST(vscp->dtypep()->skipRefp(), CDType);
    return dtypep && dtypep->name() == "VlForceVec";
}

inline bool isForceReadMethod(VCMethod method) {
    return method == VCMethod::FORCE_READ || method == VCMethod::FORCE_READ_INDEX
           || method == VCMethod::FORCE_READ_SEL;
}

inline void collectForceReadEdgeIgnores(const AstNodeProcedure* nodep, VarScopeSet& out) {
    VarScopeSet writtenForceVecs;
    VarScopeSet writtenVars;

    nodep->foreach([&](const AstVarRef* refp) {
        AstVarScope* const vscp = refp->varScopep();
        if (!refp->access().isWriteOrRW()) return;
        if (!refp->varp()->ignoreSchedWrite()) writtenVars.emplace(vscp);
        if (!isVlForceVec(vscp)) return;
        writtenForceVecs.emplace(vscp);
        if (!refp->varp()->ignoreSchedWrite()) out.emplace(vscp);
    });

    if (writtenForceVecs.empty() || writtenVars.empty()) return;

    nodep->foreach([&](const AstCMethodHard* callp) {
        if (!isForceReadMethod(callp->method())) return;

        const AstVarRef* const fromRefp = VN_CAST(callp->fromp(), VarRef);
        if (!fromRefp || !writtenForceVecs.count(fromRefp->varScopep())) return;

        // readSel has the variable width before the original value
        AstNode* const origp = callp->method() == VCMethod::FORCE_READ_SEL
                                   ? callp->pinsp()->nextp()
                                   : callp->pinsp();
        if (!origp) return;
        origp->foreach([&](const AstVarRef* refp) {
            AstVarScope* const vscp = refp->varScopep();
            if (refp->access().isReadOrRW() && writtenVars.count(vscp)) out.emplace(vscp);
        });
    });
}

// Whether the accesses in the body of a called function are accesses of the calling logic:
// the Verilog functions V3Task did not inline, but not tasks (IEEE 1800-2023 9.2.2.2.1)
inline bool isLogicCallee(const AstCFunc* funcp) { return funcp->verilogFunction(); }
// A variable access of logic
using LogicAccessFunc = std::function<void(AstVarScope* vscp, VAccess access)>;
// Call 'f' on each variable access in 'nodep', in tree order, and at each call of a logic
// callee (see isLogicCallee), on its accesses of non-local variables. Of a static class
// method, only its reads are accesses of the caller.
void foreachLogicAccess(AstNode* nodep, const LogicAccessFunc& f);
// A variable access of logic, by the reference
using LogicRefFunc = std::function<void(const AstVarRef* refp, VAccess access)>;
// As foreachLogicAccess, calling 'f' with the reference
void foreachLogicRef(AstNode* nodep, const LogicRefFunc& f);
// A variable access of logic, by the reference, and whether in an assertion action block
using LogicActionRefFunc
    = std::function<void(const AstVarRef* refp, VAccess access, bool inAction)>;
// As foreachLogicRef, also telling whether an access is in an assertion action block
void foreachLogicActionRef(AstNode* nodep, const LogicActionRefFunc& f);
// Call 'f' on each access of a non-local variable in the function 'callp' calls, if a logic
// callee, and in the logic callees it calls, as foreachLogicAccess
void foreachCallAccess(const AstCCall* callp, const LogicAccessFunc& f);
// Bits [first, second) of a variable
using BitRange = std::pair<int, int>;
// Variables, each with the bits of it read
using ReadRangesList = std::vector<std::pair<AstVarScope*, std::vector<BitRange>>>;
// The bits of its variable a reference may access: those of the selects of elements of an
// unpacked array and of packed selects of it, if any, with the bits of the elements of an
// unpacked array in order. '*exactp' is set to whether it accesses all those bits, as at
// constant positions.
BitRange accessedBits(const AstVarRef* refp, bool* exactp = nullptr);
// Whether the reference is to what selects the virtual interface that a member is accessed
// through, so writing the member does not write it
bool selectsVirtIface(const AstNodeExpr* refp) VL_MT_DISABLED;
// Variables and members assigned as a whole after time zero, so those that select virtual
// interfaces may then select other instances. A large model has many nodes, so this is found
// while walking it for something else too: 'add' each variable and member reference and process
// of the netlist, then 'finish'.
class VirtIfaceSetVars final {
    // Number of assignments to each, later only of those not at time zero
    std::unordered_map<const AstVar*, size_t> m_counts;
    std::vector<const AstNodeProcedure*> m_firstps;  // Processes only running at time zero

    // The variable or member that 'nodep' assigns, if it is such a reference
    static const AstVar* assigned(const AstNode* nodep) VL_MT_DISABLED;

public:
    void add(const AstNode* nodep) VL_MT_DISABLED;
    void finish() VL_MT_DISABLED;
    bool empty() const { return m_counts.empty(); }
    bool isSet(const AstVar* varp) const { return m_counts.count(varp) != 0; }
};
// New expressions of the virtual interfaces that a process assigns members through, of those that
// may be set to other instances. It must run again then, though it does not read them otherwise.
std::vector<AstNodeExpr*> assignedThrough(AstNodeProcedure* procp,
                                          const VirtIfaceSetVars& setVars) VL_MT_DISABLED;
// Whether a write through the reference hides later reads of the bits accessedBits gave it:
// not if it writes some of a value without a flat bit layout, such as an unpacked structure
bool writeCoversReads(const AstVarRef* refp, bool exact);
// The number of sensitivities changeSenTree makes of the bits 'ranges' of a variable, counted
// only up to just over 'limit'
size_t bitsSenItemCount(const AstVarScope* vscp, const std::vector<BitRange>& ranges,
                        size_t limit);
// Disjoint bit ranges of a variable, in order
class BitRanges final {
    std::map<int, int> m_ranges;  // Disjoint, not adjacent ranges, by first bit

public:
    std::vector<BitRange> ranges() const { return {m_ranges.begin(), m_ranges.end()}; }
    bool empty() const { return m_ranges.empty(); }
    void add(BitRange range) {
        auto it = m_ranges.upper_bound(range.first);
        if (it != m_ranges.begin() && std::prev(it)->second >= range.first) {
            --it;
            range = {it->first, std::max(it->second, range.second)};
            it = m_ranges.erase(it);
        }
        while (it != m_ranges.end() && it->first <= range.second) {
            range.second = std::max(range.second, it->second);
            it = m_ranges.erase(it);
        }
        m_ranges.emplace(range);
    }
    bool covers(const BitRange& range) const {
        const auto it = m_ranges.upper_bound(range.first);
        return it != m_ranges.begin() && std::prev(it)->second >= range.second;
    }
    // The parts of 'range' not covered
    std::vector<BitRange> uncovered(const BitRange& range) const {
        std::vector<BitRange> result;
        int lo = range.first;
        auto it = m_ranges.upper_bound(lo);
        if (it != m_ranges.begin()) --it;
        for (; it != m_ranges.end() && it->first < range.second; ++it) {
            if (it->first > lo) result.emplace_back(lo, it->first);
            lo = std::max(lo, it->second);
        }
        if (lo < range.second) result.emplace_back(lo, range.second);
        return result;
    }
    bool intersects(const BitRanges& other) const {
        auto it = m_ranges.begin();
        auto oit = other.m_ranges.begin();
        while (it != m_ranges.end() && oit != other.m_ranges.end()) {
            if (it->first < oit->second && oit->first < it->second) return true;
            if (it->second <= oit->second) {
                ++it;
            } else {
                ++oit;
            }
        }
        return false;
    }
};
// The sensitivity tree, from 'finder', of a process run by a change of any of 'vscps', in the
// order 'procp' reads them, of the bits 'triggers' lists, or of 'exprps', which are consumed: a
// hybrid one, also run at time zero, or for 'edge' ET_CHANGED, a clocked one
AstSenTree* changeSenTree(SenTreeFinder& finder, AstNodeProcedure* procp,
                          const std::unordered_set<const AstVarScope*>& vscps,
                          const ReadRangesList& triggers, VEdgeType edge = VEdgeType::ET_HYBRID,
                          const std::vector<AstNodeExpr*>& exprps = {});

// Call 'f' with each scope. V3Scope puts each in the statements of its module, the top one in
// the AstTopScope there, so its logic is found without walking the bodies of the logic.
template <typename T_Callable>
void foreachScope(AstNetlist* netlistp, T_Callable&& f) {
    for (AstNodeModule* const modp : netlistp->modulespList()) {
        for (AstNode* const nodep : modp->stmtspList()) {
            if (AstScope* const scopep = VN_CAST(nodep, Scope)) {
                f(scopep);
            } else if (AstTopScope* const topScopep = VN_CAST(nodep, TopScope)) {
                f(topScopep->scopep());
            }
        }
    }
}

// The only process writing each variable, or nullptr if it has other writers
using SoleWriterMap = std::unordered_map<const AstVarScope*, const AstNodeProcedure*>;
SoleWriterMap computeSoleWriters(AstNetlist* netlistp);
// Limit on running through the loops of processes, see SchedReadFirstVisitor
struct LoopSteps final {
    size_t m_left = 20000000;  // Steps left for all processes, about a second
    size_t m_exceeded = 0;  // Processes this was not enough for
};
// Compute the implicit sensitivities of the given combinational process. If 'loopStepsp' is given,
// not those of variables proven to be only read after written, for which it limits running
// through loops. Without, these may be among them. 'excludedr' counts
// the variables excluded as written by a user's always_comb. A variable the process writes bits
// of, but of which it reads only bits it does not write, would be a combinational cycle through
// the process itself that is not one: it goes in 'triggersr' instead, with the bits read, and
// the process is to be run by changes of those bits. Given 'vifReadsp', 'excludedr' does not count
// variables whose exclusion lets a process reading through virtual interfaces stay combinational.
std::unordered_set<const AstVarScope*>
computeImplicitSensitivities(AstNodeProcedure* procp, const SoleWriterMap& soleWriters,
                             size_t& excludedr, ReadRangesList& triggersr,
                             LoopSteps* loopStepsp = nullptr,
                             const VirtIfaceReads* vifReadsp = nullptr);
// Whether the node accesses state of the runtime that processes share, other than variables:
// output streams and files ($display, $fopen, $fgets, ...), the time format ($timeformat, and
// '%t' formatting reading it), random number generators, the command line arguments (C code
// may add to them), or anything through C code. A node reading or writing such state that is
// not an outputter must be added here, or the partitioning around #0 delays misses it.
inline bool accessesRuntimeState(AstNode* nodep) {
    if (nodep->isOutputter()) return true;
    if (VN_IS(nodep, SFormatF)) return true;
    if (VN_IS(nodep, TestPlusArgs) || VN_IS(nodep, ValuePlusArgs)) return true;
    if (VN_IS(nodep, Rand) || VN_IS(nodep, RandRNG) || VN_IS(nodep, URandomRange)
        || VN_IS(nodep, NodeDistBiop) || VN_IS(nodep, NodeDistTriop)) {
        return true;
    }
    if (VN_IS(nodep, FError) || VN_IS(nodep, FGetS) || VN_IS(nodep, FUngetC) || VN_IS(nodep, FEof)
        || VN_IS(nodep, FGetC)) {
        return true;
    }
    if (const AstCMethodHard* const methodp = VN_CAST(nodep, CMethodHard)) {
        const AstBasicDType* const basicp = methodp->fromp()->dtypep()->basicp();
        if (basicp && (basicp->isRandomGenerator() || basicp->isStdRandomGenerator())) {
            return true;
        }
    }
    return false;
}

// Record the zero-delay partitioning effects of calling a DPI import wrapper. 'isPublic' is set
// if the call evaluates a library with variables public to VPI, 'endsTimeStep' if it evaluates
// one that may end the time step before the 'inact' region would run, 'late' if it evaluates
// one with effects after that region, 'assertCtl' if it evaluates one reading the assertion
// controls before that region.
// Returns true iff funcp is a generated verilator_lib eval wrapper with a known summary.
bool addDpiImportEffects(const AstCFunc* funcp, bool& sideEffect, bool& foreign, bool& contextDpi,
                         bool& isPublic, bool& endsTimeStep, bool& late, bool& assertCtl);

// Remove from 'varps' the variables 'procp' may read a bit of before writing it. 'loopStepsr' is
// the steps left to run through loops, see computeImplicitSensitivities.
void keepOnlyWrittenFirst(AstNodeProcedure* procp, std::unordered_set<const AstVarScope*>& varps,
                          LoopSteps& loopStepsr);
// The number of bits of a value of the data type, or 0 if it is not packed or an unpacked array
// of packed elements
int flatWidth(const AstNodeDType* dtypep);

}  // namespace util

using VarScopes = std::vector<AstVarScope*>;

//============================================================================
// A process being scheduled, with the AstScope it is under, and its sensitivities

// What it takes to skip a large process computing variables from others while the ones it reads
// keep their values, see markSkippable. All copies of the process write the same variables, so
// share this.
struct UnchangedSkip final {
    AstVarScope* m_ranp;  // Set once the process ran
    // Each variable read, with the variable holding its value when the process last ran
    std::vector<std::pair<AstVarScope*, AstVarScope*>> m_prevps;
};

struct Process final {
    AstScope* m_scopep;  // The scope the process is under
    AstSenTree* m_senTreep;  // The sensitivities of the process
    AstNodeProcedure* m_procp;  // The process
    // Variables m_procp is implicitly sensitive to
    std::unordered_set<const AstVarScope*> m_implicitSen;
    // Variables updated by other than clocked logic that m_procp may access in the functions it
    // calls, or through class handles (see util::findCalleeAccesses)
    std::vector<std::shared_ptr<const VarScopes>> m_indirectAccesses{};
    // Set if the process is to be skipped while what it reads is unchanged, else nullptr
    std::shared_ptr<const UnchangedSkip> m_skipp{};
};

//============================================================================
// Throughout scheduling, we need to keep hold of processes, together with the
// trigger indices of their sensitivities. ProcessList is simply a list of such
// processes, with some additional convenience methods. It owns the processes,
// which are not linked into the tree.

class ProcessList final {
    // STATE
    std::vector<Process> m_processes;  // The processes held
    // Trigger indices each AstSenTree of the processes is sensitive to
    std::unordered_map<const AstSenTree*, std::set<uint32_t>> m_triggers;

public:
    // TYPES
    using iterator = std::vector<Process>::iterator;
    using const_iterator = std::vector<Process>::const_iterator;

    // CONSTRUCTORS
    ProcessList() = default;
    VL_UNCOPYABLE(ProcessList);
    ProcessList(ProcessList&&) = default;
    ProcessList& operator=(ProcessList&&) = default;

    // METHODS

    // Iteration and access
    iterator begin() { return m_processes.begin(); }
    iterator end() { return m_processes.end(); }
    const_iterator begin() const { return m_processes.begin(); }
    const_iterator end() const { return m_processes.end(); }
    bool empty() const { return m_processes.empty(); }

    // Add a process
    void add(Process process) {
        UASSERT_OBJ(!process.m_procp->backp(), process.m_procp, "Already linked");
        m_processes.push_back(std::move(process));
    }

    // The trigger indices the given AstSenTree is sensitive to
    const std::set<uint32_t>& triggers(const AstSenTree* senTreep) const {
        const auto it = m_triggers.find(senTreep);
        UASSERT_OBJ(it != m_triggers.end(), senTreep, "Triggers not set");
        return it->second;
    }
    // Set the trigger indices the given AstSenTree is sensitive to
    void triggers(const AstSenTree* senTreep, std::set<uint32_t> triggers) {
        m_triggers[senTreep] = std::move(triggers);
    }

    // Create copy, with the processes cloned
    ProcessList clone() const {
        ProcessList result;
        for (const Process& process : m_processes) {
            result.add({process.m_scopep, process.m_senTreep, process.m_procp->cloneTree(false),
                        process.m_implicitSen});
        }
        return result;
    }

    // Delete processes (they should all be empty)
    void deleteProcesses() {
        for (const Process& process : m_processes) {
            AstNodeProcedure* const procp = process.m_procp;
            UASSERT_OBJ(!procp->stmtsp(), procp, "Leftover logic");
            VL_DO_DANGLING(procp->deleteTree(), procp);
        }
        m_processes.clear();
        m_triggers.clear();
    }
};

// Logic in the design is classified based on what can trigger its execution.
// For details see the internals documentation.
struct LogicClasses final {
    ProcessList m_static;  // Static variable initializers
    ProcessList m_initial;  // initial blocks
    ProcessList m_final;  // final blocks
    ProcessList m_comb;  // Combinational logic (logic with implicit sensitivities)
    ProcessList m_clocked;  // Clocked (or sequential) logic (logic with explicit sensitivities)
    ProcessList m_hybrid;  // Hybrid logic (combinational logic with some explicit sensitivities)
    ProcessList m_changed;  // Hybrid logic run only by changes, not settled in 'stl'
    ProcessList m_postponed;  // Postponed logic ($strobe)
    ProcessList m_observed;  // Observed logic (contains AstAlwaysObserved)
    ProcessList m_reactive;  // Reactive logic (contains AstAlwaysReactive)
    ProcessList m_rtmdComb;  // Combinational logic only read by the RTMD (rtmdOnlyComb)
};

// Combinational (including hybrid) logic, and clocked logic in partitioned to compute all clock
// signals in the 'act' region. For details see the internals documentation.
struct LogicRegions final {
    ProcessList m_pre;  // AstAlwaysPre logic in 'act' region
    ProcessList m_act;  // 'act' region logic
    ProcessList m_nba;  // 'nba' region logic
    ProcessList m_obs;  // AstAlwaysObserved logic in 'obs' region
    ProcessList m_react;  // AstAlwaysReactive logic in 're' region
};

// Combinational (including hybrid) logic is replicated into the various scheduling regions.
// For details see the internals documentation.
struct LogicReplicas final {
    ProcessList m_ico;  // Logic replicated into the 'ico' (Input Combinational) region
    ProcessList m_act;  // Logic replicated into the 'act' region
    ProcessList m_nba;  // Logic replicated into the 'nba' region
    ProcessList m_obs;  // Logic replicated into the 'obs' region
    ProcessList m_react;  // Logic replicated into the 're' region
};

// With trigger gating, what may write variables other than the statements of the netlist,
// collected while all logic is in the netlist (see 'Trigger gating' in V3SchedTrigger.cpp). A
// pointer left by a deleted node can only make what reuses its address always computed.
struct TriggerGatingWrites final {
    bool m_allowed = false;  // Whether triggers may be gated
    // Variables written through calls, or while the triggers are computed
    std::unordered_set<const AstVarScope*> m_vscps;
    std::unordered_set<const AstVar*> m_varps;  // Their variables, and members so written
    // Calls evaluating dynamic triggers: the function called, and whether it is a super call
    std::vector<std::pair<AstCFunc*, bool>> m_evalCalls;
    explicit TriggerGatingWrites(AstNetlist* netlistp);
};

// A TriggerKit holds all the components related to a scheduling region triggers
//
// Each piece of code is executed when some trigger bits are set. There is no
// code after scheduling which is not conditional on at least one trigger bit.
//
// There are 3 different kinds of triggers
// 1. "Sense" triggers, which correspond to a unique SenItem in the design
// 2. "Extra" triggers, which represent non-SenItem based conditions
// 3. "Pre" triggers, which are only used in the 'act' region. These are a copy
//    of some of the "Sense" triggers but only ever fire during one evaluation
//    of the 'act' loop. They are used for executing AlwaysPre block that
//    reside in the 'act' region. (AlwaysPre in 'nba' use the "Sense" triggers.)
//
// All trigger bits are stored in an unpacked array of fixed sized words, which
// is informally referred to in various places as the "trigger vector".
// There is only one trigger vector for each eval loop (~scheduling region).
//
// The organization of the trigger vector (array) is shown here, LSB on the
// right, MSB on the left. There are 4 main sections:
//
// | <- bit N-1                                                                         bit 0 -> |
// +--------------------+----------------+----------------------------------+--------------------+
// | Pre triggers       | Extra triggers | Sense triggers                   | Pre Sense triggers |
// +--------------------+----------------+----------------------------------+--------------------+
// |        'pre'       |                                 'vec'                                  |
//
// The section labelled "Pre Sense triggers" contains regular "Sense" triggers
// that are also duplicated in the "Pre triggers" section the first time they
// fire.
//
// The "Sense triggers" section contains the rest of the "Sense" triggers that
// do not need a copy in "Pre triggers".
//
// The "Sense triggers" and "Pre Sense triggers" together contain all "Sense"
// triggers described in point 1 above. "Extra triggers" contains the
// non-SenItem based additional conditions described in point 2, and the
// "Per triggers" section contains the "Pre" triggers described in point 3.
//
// All 4 sections in the trigger vector are padded to contain a whole word
// worth of bits (padding bits are always zero). Any one of the 4 sections
// can be empty, but "Pre triggers" and "Pre Sense triggers" are always the
// same size.
//
// The portion holding the Sense triggers and Extra triggers is referred to
// in various places as the 'vec' part, and is also informally referred to as
// the trigger vector.
//
// The portion holding the Pre trigger is named 'pre'
//
// The combination of 'pre' + 'vec' is the "extended trigger vector" referred
// to as 'ext' in various places.
//
// In realistic designs there are often no "Pre" triggers, and only a few
// "Extra" triggers, with "Sense" triggers taking up the bulk of the bits.
//
class TriggerKit final {
    friend class TriggerGating;
    friend class TriggerGatingMarksVisitor;

public:
    // Triggers are storead as an UnpackedArray with a fixed word size
    static constexpr uint32_t WORD_SIZE_LOG2 = 6;  // 64-bits / VL_QUADSIZE
    static constexpr uint32_t WORD_SIZE = 1 << WORD_SIZE_LOG2;
    // With trigger gating, an input of more gated words than this has a flag of its own
    static constexpr size_t SHARED_FLAG_WORDS = 4;

private:
    const std::string m_name;  // TriggerKit name
    const bool m_slow;  // TriggerKit is for schedulign 'slow' code
    const uint32_t m_nSenseWords;  // Number of words for Sense triggers
    const uint32_t m_nExtraWords;  // Number of words for Extra triggers
    const uint32_t m_nPreWords;  // Number of words for 'pre' part
    const uint32_t m_nVecWords = m_nSenseWords + m_nExtraWords;  // Number of words in 'vec' part

    // SenItems to corresponding bit indexes
    std::unordered_map<VNRef<const AstSenItem>, size_t> m_senItem2TrigIdx;
    // Bit index to corresponding SenItem, nullptr for padding and Extra triggers
    std::vector<const AstSenItem*> m_trigIdx2SenItem;
    // 'pre' SenTrees of several SenItems, the logic of which runs once before the 'nba' region.
    // Each has a trigger index past the end of the extended trigger vector, so without a bit
    // there, which 'lowerPreTreeTriggers' replaces. 'm_trigIdx2SenItem' has a null entry for it.
    std::vector<const AstSenTree*> m_preTreeps;
    std::unordered_map<const AstSenTree*, uint32_t> m_preTree2TrigIdx;
    // Data type of a single trigger word
    AstNodeDType* m_wordDTypep = nullptr;
    // Data type of a trigger vector holding one copy of all triggers
    AstUnpackArrayDType* m_trigVecDTypep = nullptr;
    // Data type of an extended trigger vector holding one copy of all triggers
    // + additional copy of 'pre' triggers
    AstUnpackArrayDType* m_trigExtDTypep = nullptr;
    // The AstVarScope representing the extended trigger vector
    AstVarScope* m_vscp = nullptr;
    // The AstVarScope representing the trigger accumulator vector
    // It is used to accumulate triggers that were found fired and cleared in beforeTrigger's
    // in current 'act' region iteration
    AstVarScope* m_vscAccp = nullptr;
    // The wait sequence the last computation of the triggers took, if they test events (see
    // VlEvent::firedSince)
    AstVarScope* m_eventSeqp = nullptr;
    // The AstCFunc that computes the current active base triggers
    AstCFunc* m_compVecp = nullptr;
    // The AstCFunc that computes the current active extended triggers
    AstCFunc* m_compExtp = nullptr;
    // The AstCFunc that dumps a trigger vector
    AstCFunc* m_dumpp = nullptr;
    // The AstCFunc that dumps an exended trigger vector - create lazily
    mutable AstCFunc* m_dumpExtp = nullptr;
    // The AstCFunc testing if a trigger vector has any bits set - create lazily
    mutable AstCFunc* m_anySetVecp = nullptr;
    mutable AstCFunc* m_anySetExtp = nullptr;  // Function testing if extra trigger bits are set
    // The AstCFunc setting bits in a trigger vector that are set in another - create lazily
    mutable std::array<AstCFunc*, 4> m_orIntoVecps = {nullptr};
    // The AstCFunc setting a trigger vector to all zeroes - create lazily
    mutable AstCFunc* m_clearp = nullptr;
    // With trigger gating, the last 'm_nGatedWords' sense words hold triggers that can only be
    // set once an input of theirs, a variable or a member of an interface they read, was written
    // since they were last computed, so they are computed only then. The writes of those inputs
    // set dirty flags the words test.
    uint32_t m_nGatedWords = 0;  // Gated words, the last of the sense words
    // The dirty flags each write of a variable sets
    std::unordered_map<const AstVarScope*, std::vector<uint32_t>> m_vscFlags;
    // The dirty flags each write of a member of an interface, or variable of one, sets, as its
    // writes through virtual interfaces name only the member variable
    std::unordered_map<const AstVar*, std::vector<uint32_t>> m_varFlags;
    // A dirty flag per gated word, then one per input of more than SHARED_FLAG_WORDS words
    AstVarScope* m_dirtyVscp = nullptr;
    AstVarScope* m_computedVscp = nullptr;  // A flag per gated word: computed now
    bool m_gating = false;  // With trigger gating, for a region that may gate triggers
    // What may write variables other than the statements of the netlist, if gating
    const TriggerGatingWrites* m_gatingWritesp = nullptr;
    // The value-change triggers of the members of interfaces that virtual interfaces reach, by
    // member variable, each group computed only once the member was written in an instance
    mutable std::unordered_map<const AstVar*, uint32_t> m_vifGroups;
    mutable AstVarScope* m_vifDirtyVscp = nullptr;  // A byte per group: a member was written

    // Indices of the triggers of the SenItems of the given SenTree, either of the 'pre' copy, or
    // of the regular triggers
    std::set<uint32_t> itemTriggerIndices(const AstSenTree* senTreep, bool pre) const;

    // Methods to lazy construct functions processing trigger vectors
    AstCFunc* createDumpExtFunc() const;
    AstCFunc* createAnySetFunc(AstUnpackArrayDType* const dtypep) const;
    AstCFunc* createClearFunc() const;
    AstCFunc* createOrIntoFunc(AstUnpackArrayDType* const oDtypep,
                               AstUnpackArrayDType* const iDtypep) const;

    TriggerKit(const std::string& name, bool slow, uint32_t nSenseWords, uint32_t nExtraWords,
               uint32_t nPreWords,
               std::unordered_map<VNRef<const AstSenItem>, size_t> senItem2TrigIdx,
               const std::vector<const AstSenItem*>& senItemps, bool useAcc);
    VL_UNCOPYABLE(TriggerKit);

public:
    // Move constructible
    TriggerKit(TriggerKit&&) = default;
    ~TriggerKit() = default;
    TriggerKit& operator=(TriggerKit&&) = delete;

    // Utility for extra trigger allocation
    class ExtraTriggers final {
        friend class TriggerKit;
        std::vector<string> m_descriptions;  // Human readable description of extra triggers

    public:
        ExtraTriggers() = default;
        ~ExtraTriggers() = default;

        uint32_t allocate(const string& description) {
            m_descriptions.push_back(description);
            return m_descriptions.size() - 1;
        }
        uint32_t size() const { return m_descriptions.size(); }
    };
    // Generates list of assignments that fills the words of 'targetp' from 'firstWord' on
    static AstAssign* createSenTrigVecAssignment(AstVarScope* const targetp,
                                                 std::vector<AstNodeExpr*>& trigps,
                                                 const size_t firstWord = 0);

    // Create a TriggerKit for the given AstSenTree vector. The trigger computation function is
    // not split, as the caller might add to it, so the caller splits it when it is complete.
    static TriggerKit create(AstNetlist* netlistp,  //
                             AstCFunc* const initFuncp,  //
                             SenExprBuilder& senExprBuilder,  //
                             const std::vector<const AstSenTree*>& preTreeps,  //
                             const std::vector<const AstSenTree*>& senTreeps,  //
                             const string& name,  //
                             const ExtraTriggers& extraTriggers,  //
                             bool slow,  //
                             bool useAcc,  //
                             TriggerGatingWrites* gatingWritesp = nullptr);

    // ACCESSORS
    AstVarScope* vscp() const { return m_vscp; }
    AstVarScope* vscAccp() const { return m_vscAccp; }
    AstVarScope* eventSeqp() const { return m_eventSeqp; }
    size_t senItem2TrigIdx(const AstSenItem* senItemp) const {
        return m_senItem2TrigIdx.at(*senItemp);
    }
    uint32_t nSenses() const { return m_nSenseWords * WORD_SIZE; }
    const std::vector<const AstSenItem*>& trigIdx2SenItem() const { return m_trigIdx2SenItem; }
    AstCFunc* compBasep() const { return m_compVecp; }
    AstCFunc* compExtp() const { return m_compExtp; }
    const std::string& name() const { return m_name; }

    // Helpers for code generation - lazy construct relevant functions
    AstNodeStmt* newAndNotCall(AstVarScope* op, AstVarScope* ap, AstVarScope* bp) const;
    AstNodeExpr* newAnySetCall(AstVarScope* vscp) const;
    AstNodeStmt* newClearCall(AstVarScope* vscp) const;
    AstNodeStmt* newOrIntoCall(AstVarScope* op, AstVarScope* ip) const;
    // Helpers for code generation
    AstNodeStmt* newCompBaseCall() const;
    AstNodeStmt* newCompExtCall(AstVarScope* vscp) const;
    AstNodeStmt* newDumpCall(AstVarScope* vscp, const std::string& tag, bool debugOnly) const;
    // Create a new (non-extended) trigger vector - might return nullptr if there are no triggers
    AstVarScope* newTrigVec(const std::string& name) const;

    // Index in the trigger vector of the given Extra trigger
    uint32_t extraTriggerIndex(uint32_t index) const;

    // Indices of the triggers the logic under the given SenTree runs on, either 'pre' logic, or
    // regular logic
    std::set<uint32_t> triggerIndices(const AstSenTree* senTreep, bool pre) const;

    // Whether any 'pre' logic runs once before the 'nba' region for all its SenItems
    bool hasPreTreeTriggers() const { return !m_preTreeps.empty(); }
    // Replace the tests of the triggers of such logic in 'funcp', the ordered 'act' logic.
    // 'latchedp' is the vector the 'act' triggers are latched in for the 'nba' region.
    void lowerPreTreeTriggers(AstCFunc* funcp, AstVarScope* latchedp) const;

    // Statement setting the extra trigger bit at 'index' to the value of 'vscp'
    AstNodeStmt* newExtraTriggerAssignment(AstVarScope* vscp, uint32_t index) const;

    // Set the extra trigger bit at 'index' to the value of 'vscp', then set 'vscp' to 0.
    // Prepended to the trigger computation function.
    void addExtraTriggerAssignment(AstVarScope* vscp, uint32_t index) const;

    // Whether a variable of the given type can have a value-change trigger
    static bool supportsValueChange(const AstNodeDType* dtypep);
    // With trigger gating, set the dirty flags of the inputs each statement of the netlist
    // writes
    void addGatingMarks(AstNetlist* netlistp) const;
    // Set trigger bit at 'index' when vscp's value changes from previous evaluation.
    // Creates a prev variable: trigger[bit] = (vscp != prev); prev = vscp
    void addValueChangeTriggerAssignment(AstNetlist* netlistp, AstCFunc* initFuncp,
                                         AstVarScope* vscp, uint32_t index) const;
    // Statements setting the trigger bit as above
    AstNodeStmt* newValueChangeTriggerAssignment(AstNetlist* netlistp, AstCFunc* initFuncp,
                                                 AstVarScope* vscp, uint32_t index) const;
    bool gating() const { return m_gating; }
    // With trigger gating, add the value-change triggers of 'vscps', from 'firstIndex', in
    // groups by member variable, each computed only once its member was written
    void addGatedValueChangeTriggerAssignments(AstNetlist* netlistp, AstCFunc* initFuncp,
                                               const std::vector<AstVarScope*>& vscps,
                                               uint32_t firstIndex) const;
};

// Body of suspendable code (a process, coroutine, fork or function called from these, or a
// group of them calling each other), with what decides whether it can run after a #0 delay
// in the 'inact' region of a time step: before the clocked processes run in 'nba'
struct SuspendableCode final {
    std::unordered_set<const AstVarScope*> m_reads;  // Variables read
    std::unordered_set<const AstVarScope*> m_writes;  // Variables written
    std::unordered_set<const AstVar*> m_memberReads;  // Class members read
    std::unordered_set<const AstVar*> m_memberWrites;  // Class members written
    // Variables in awaited sensitivities, shared by the code with the same
    std::shared_ptr<const std::unordered_set<const AstVarScope*>> m_triggersp;
    bool m_zeroDelay = false;  // Runs, calls or is called with a delay that may be zero
    bool m_wakeAny = false;  // Awaits something else, e.g. a join, that anything may complete
    bool m_sideEffect = false;  // Has an output or DPI effect ordered against other processes
    bool m_assertCtl = false;  // Changes the assertion controls
    bool m_contextDpi = false;  // Calls a context DPI import, which may call DPI exports
    bool m_foreign = false;  // Runs user C code or a DPI import, which may access through VPI
    // May resume after a zero delay again in a loop without waiting for an event or time, so
    // after a #0 may not end before the 'nba' region
    bool m_spins = false;
};

// The external domains of the variables written by suspendables, the sentrees they may wait
// on. Many variables have the same, often large, set, which is stored once.
struct ExternalDomains final {
    std::set<std::set<AstSenTree*>> m_sets;  // Each distinct set of sentrees
    std::map<const AstVarScope*, const std::set<AstSenTree*>*> m_domainps;  // Into m_sets
    ExternalDomains() = default;
    VL_UNCOPYABLE(ExternalDomains);
    ExternalDomains(ExternalDomains&&) = default;
    ExternalDomains& operator=(ExternalDomains&&) = default;
};

// The trigger indices of the external domains of the variables, made once for each set
struct ExternalTriggers final {
    std::map<const std::set<AstSenTree*>*, std::set<uint32_t>> m_sets;  // Of each set of domains
    std::map<const AstVarScope*, const std::set<uint32_t>*> m_triggersps;  // Into m_sets
    ExternalTriggers() = default;
    VL_UNCOPYABLE(ExternalTriggers);
    ExternalTriggers(ExternalTriggers&&) = default;
    ExternalTriggers& operator=(ExternalTriggers&&) = default;
};

// Everything needed for combining timing with static scheduling.
class TimingKit final {
    AstCFunc* m_resumeFuncp = nullptr;  // Global timing resume function
    AstCFunc* m_readyFuncp = nullptr;  // Global timing ready function

    // Additional var sensitivities for V3Order
    ExternalDomains m_externalDomains;

public:
    std::vector<SuspendableCode> m_suspendables;  // Bodies of suspendable code
    ProcessList m_procList;  // Processes that resume timing schedulers
    AstNodeStmt* m_postUpdatesp = nullptr;  // Post updates for the trigger eval function
    // Flag set by writes after a zero delay that logic reads, see createEval
    AstVarScope* m_zeroDelayDirtyp = nullptr;
    std::set<uint32_t> m_delayTriggers;  // Triggers of the delay scheduler, set by createResume
    // Resumes of the schedulers of the reactive region set, made by createResume
    AstNodeStmt* m_reactResumesp = nullptr;
    std::set<uint32_t> m_reactTriggers;  // Their triggers, set by createResume
    std::set<const AstVarScope*> m_reactSchedps;  // These schedulers, set by createResume
    // Set when an await readies one of them outside a trigger computation (see V3SchedTrigger)
    AstVarScope* m_reactReadyp = nullptr;

    // Trigger indices of the external domains of each variable
    ExternalTriggers externalTriggerIndices(const TriggerKit& trigKit) const VL_MT_DISABLED;
    // Get the delay scheduler variable
    static AstVarScope* getDelayScheduler(AstNetlist* const netlistp) VL_MT_DISABLED;
    // Creates a timing resume call (if needed, else returns null)
    AstCCall* createResume(AstVarScope* trigVscp) VL_MT_DISABLED;
    // Creates a timing ready call (if needed, else returns null)
    AstCCall* createReady(AstVarScope* trigVscp) VL_MT_DISABLED;

    TimingKit() = default;
    TimingKit(ProcessList&& procList, AstNodeStmt* postUpdatesp, ExternalDomains&& externalDomains,
              AstVarScope* zeroDelayDirtyp, std::vector<SuspendableCode>&& suspendables)
        : m_externalDomains{std::move(externalDomains)}
        , m_suspendables{std::move(suspendables)}
        , m_procList{std::move(procList)}
        , m_postUpdatesp{postUpdatesp}
        , m_zeroDelayDirtyp{zeroDelayDirtyp} {}
    VL_UNCOPYABLE(TimingKit);
    TimingKit(TimingKit&&) = default;
    TimingKit& operator=(TimingKit&&) = default;
};

// Interface members logic may read through a virtual interface.
//
// Such a read references the virtual interface variable, not the member, so V3Order has to be
// told which member variables it may read, to order it against the commit of the nonblocking
// assignments to them (IEEE 1800-2023 4.9.4), as it does a direct read: clocked logic before it,
// and combinational logic after it.
class VirtIfaceReads final {
public:
    using Sets = std::vector<size_t>;  // Indices of sets of VarScopes

private:
    static const Sets s_none;  // Empty result
    // Sets of VarScopes, one per member read through a virtual interface, in every instance,
    // directly or in the functions called. V3OrderGraphBuilder orders them with barriers.
    std::vector<VarScopes> m_sets;
    // Member variable read through a virtual interface -> its set
    std::unordered_map<const AstVar*, Sets> m_memberReads;
    // Method called through a virtual interface, or of a class -> the sets of the members it may
    // read through a virtual interface, including in the functions it calls, transitively
    std::unordered_map<const AstCFunc*, Sets> m_methodCallReads;
    // Function called directly -> the sets of the members it may read through a virtual interface,
    // including in the functions it calls, transitively
    std::unordered_map<const AstCFunc*, Sets> m_callReads;

    // The sets in 'map' for 'keyp', if any
    template <typename T_Key>
    static const Sets& setsFor(const std::unordered_map<T_Key, Sets>& map, T_Key keyp) {
        const auto it = map.find(keyp);
        return it == map.end() ? s_none : it->second;
    }

public:
    static bool isVirtIfaceRead(const AstMemberRef* nodep);
    // Add a set, returning its index
    size_t addSet(VarScopes&& vscps) {
        m_sets.push_back(std::move(vscps));
        return m_sets.size() - 1;
    }
    const VarScopes& set(size_t index) const { return m_sets[index]; }
    void setMember(const AstVar* varp, Sets&& sets) { m_memberReads[varp] = std::move(sets); }
    void setMethodCall(const AstCFunc* funcp, Sets&& sets) {
        m_methodCallReads[funcp] = std::move(sets);
    }
    void setCall(const AstCFunc* funcp, Sets&& sets) { m_callReads[funcp] = std::move(sets); }
    // The sets a read through a virtual interface may read, if it is one
    const Sets& forMemberRef(const AstMemberRef* nodep) const;
    // The sets a call of a method through a virtual interface, or of a class, may read
    const Sets& forMethodCall(const AstCFunc* funcp) const {
        return setsFor<const AstCFunc*>(m_methodCallReads, funcp);
    }
    // The sets a direct call may read through a virtual interface
    const Sets& forCall(const AstCFunc* funcp) const {
        return setsFor<const AstCFunc*>(m_callReads, funcp);
    }
};

class VirtIfaceTriggers final {
public:
    // One entry per VarScope of an interface member that may be written through a virtual
    // interface, or read through one by combinational logic. Each gets its own extra trigger
    // bit with value-change detection.
    struct TriggerEntry final {
        // Interface types of the virtual interfaces it is reached through, in order found. A
        // member of a nested interface instance may be reached through several.
        std::vector<const AstIface*> m_ifaceps;
        const AstVar* m_memberp;  // Member variable in the interface definition
        AstVarScope* m_vscp;  // VarScope to monitor
    };

    std::vector<TriggerEntry> m_triggers;
    std::unordered_map<const AstVarScope*, size_t> m_triggerIndices;  // Index in m_triggers
    // Interface to the interfaces of the virtual interface variables declared in it
    std::map<const AstIface*, std::set<const AstIface*>> m_memberIfaces;
    // Variables in the expressions by which combinational logic selects a virtual interface it
    // reads through, other than virtual interface variables -- such as arrays of them, class
    // handles holding them, and the arguments of functions reading through their formals --
    // with the interfaces read. They are sensitive to the triggers of those interfaces.
    std::unordered_map<const AstVarScope*, std::set<const AstIface*>> m_combReadRoots;
    VirtIfaceReads m_reads;  // Members logic may read through a VIF
    util::VirtIfaceSetVars m_setVars;  // What may select another VIF after time zero

    // Return the interfaces whose members a read through a virtual interface may reach
    std::set<const AstIface*> reachableIfaces(const AstIface* ifacep) const;

    void addTrigger(const AstIface* ifacep, const AstVar* memberp, AstVarScope* vscp) {
        const auto pair = m_triggerIndices.emplace(vscp, m_triggers.size());
        if (pair.second) {
            m_triggers.push_back(TriggerEntry{{ifacep}, memberp, vscp});
        } else {
            m_triggers[pair.first->second].m_ifaceps.push_back(ifacep);
        }
    }

    // Maps each triggered VarScope to its trigger index. addTriggeredIface() uses this
    // to look up triggers -- by specific VarScope for non-virtual reads, or by iterating
    // all entries of the same interface type for virtual interface reads.
    using VscpTrigMap = std::map<const AstVarScope*, uint32_t>;
    VscpTrigMap makeVscpToTrigMap(const TriggerKit& trigKit, uint32_t firstIndex) const;
    // Maps each interface type to the trigger indices of its members, for virtual interface
    // reads to look up in constant time
    using IfaceTrigMap = std::unordered_map<const AstIface*, std::vector<uint32_t>>;
    IfaceTrigMap makeIfaceToTrigMap(const TriggerKit& trigKit, uint32_t firstIndex) const;

    VL_UNCOPYABLE(VirtIfaceTriggers);
    VirtIfaceTriggers() = default;
    VirtIfaceTriggers(VirtIfaceTriggers&&) = default;
    VirtIfaceTriggers& operator=(VirtIfaceTriggers&&) = default;
};

// Design variables bound to covergroup 'ref'/'const ref' formal arguments at construction.
//
// Such a formal becomes a pointer member, bound when the covergroup is constructed, so a
// sample() reading through it holds no AstVarRef naming the design variable. V3Order has to
// model those reads, but by the time it runs the constructions sit in logic it does not order,
// so they are collected before ordering and handed to it.
class CovergroupRefBindings final {
public:
    // The design variables one covergroup sample() may read through its reference formals
    using Bindings = std::vector<AstVarScope*>;

private:
    // Bindings of one covergroup handle. Exact, and so only present for a handle whose every
    // write is a construction we recognized -- see dropInstance().
    std::unordered_map<const AstVarScope*, Bindings> m_byInstance;
    // Bindings over every construction of a covergroup class, used where the handle a sample()
    // call reaches is not known. An over-approximation, which is safe.
    std::unordered_map<const AstClass*, Bindings> m_byClass;
    // How the sample() calls seen so far resolved. Statistics only, hence mutable: ordering
    // runs once per scheduling region and must hold this by const reference.
    mutable uint32_t m_numExactCalls = 0;
    mutable uint32_t m_numUnionCalls = 0;  // Statistic, sample() calls that resolved to a union
    // Returned for a covergroup with no reference formal at all.
    static const Bindings s_none;

public:
    // Record one construction of covergroup 'classp' binding reference formals to 'bindings'.
    // 'instp' is the handle assigned, or nullptr if the destination could not be identified.
    void addConstruction(const AstClass* classp, const AstVarScope* instp,
                         const Bindings& bindings);
    // Forget the exact bindings of a handle, which turned out to be written by something other
    // than a construction we recognized. Its sample() calls fall back to the class union.
    void dropInstance(const AstVarScope* instp) { m_byInstance.erase(instp); }
    // What a sample() of covergroup 'classp' may read through reference formals, when called on
    // handle 'instp' (nullptr if the call is not on a plain handle reference)
    const Bindings& forSample(const AstVarScope* instp, const AstClass* classp) const;
    // Sample calls of a covergroup with a reference formal resolved to one handle's bindings
    uint32_t numExactCalls() const { return m_numExactCalls; }
    // ... and those that had to take the class union instead
    uint32_t numUnionCalls() const { return m_numUnionCalls; }

    VL_UNCOPYABLE(CovergroupRefBindings);
    CovergroupRefBindings() = default;
    CovergroupRefBindings(CovergroupRefBindings&&) = default;
    CovergroupRefBindings& operator=(CovergroupRefBindings&&) = default;
};

// Creates trigger vars for signals driven via virtual interfaces
VirtIfaceTriggers makeVirtIfaceTriggers(AstNetlist* nodep) VL_MT_DISABLED;

// Collects what covergroup reference formal arguments are bound to at construction
const CovergroupRefBindings makeCovergroupRefBindings(AstNetlist* nodep) VL_MT_DISABLED;

// Creates the timing kit and marks variables written by suspendables
TimingKit prepareTiming(AstNetlist* const netlistp) VL_MT_DISABLED;

// Transforms fork sub-statements into separate functions
void transformForks(AstNetlist* const netlistp) VL_MT_DISABLED;

// Top level entry point to scheduling
void schedule(AstNetlist*) VL_MT_DISABLED;

// Sub-steps
void breakCycles(AstNetlist* netlistp, LogicClasses& logicClasses,
                 const VirtIfaceTriggers& virtIfaceTriggers) VL_MT_DISABLED;
LogicRegions partition(LogicClasses& logicClasses,
                       const std::vector<SuspendableCode>& suspendables) VL_MT_DISABLED;
LogicReplicas replicateLogic(LogicRegions&) VL_MT_DISABLED;

// Utility functions used by various steps in scheduling
namespace util {
// Find what logic accesses in the functions it calls, and through class handles, to order it
// against the updates of that by nonblocking assignments
void findCalleeAccesses(AstNetlist* netlistp, LogicClasses& logicClasses);
// Create a new sub function (not an entry point)
AstCFunc* makeSubFunction(AstNetlist* netlistp, const string& name, bool slow);
// Add an argument of the given type to the given function
AstVarScope* newArgument(AstCFunc* funcp, AstNodeDType* dtypep, const string& name,
                         VDirection direction);
// Create statement that sets the given 'vscp' to 'val'
AstNodeStmt* setVar(AstVarScope* vscp, uint32_t val);
// Create statement that increments the given 'vscp' by one
AstNodeStmt* incrementVar(AstVarScope* vscp);
// Create statement that calls the given 'void' returning function
AstNodeStmt* callVoidFunc(AstCFunc* funcp);
// Estimate, before V3Expand, of the emitted size of a node alone, which --output-split-cfuncs
// limits: one, or one per word for a wide node V3Expand evaluates word by word
size_t emittedNodeSizeEstimate(const AstNode* nodep);
// As emittedNodeSizeEstimate, for a node and its children
size_t emittedSizeEstimate(const AstNode* nodep);
// Split large function according to --output-split-cfuncs
void splitCheck(AstCFunc* ofuncp);
}  // namespace util

// Latch the 'iff' conditions of static event triggers at the fires of their events, see
// SenExprBuilder::newIffLatchStmtsp
void latchEventIffs(AstNetlist* netlistp, SenExprBuilder& senExprBuilder) VL_MT_DISABLED;
// The variables the 'iff' conditions of the static event triggers on each event variable read,
// which a fire of the variable also reads, as latchEventIffs makes it
std::unordered_map<const AstVarScope*, std::vector<AstVarScope*>>
eventIffReads(AstNetlist* netlistp) VL_MT_DISABLED;
void beforeTrigVisitor(AstNetlist* netlistp, SenExprBuilder& senExprBuilder,
                       const TriggerKit& trigKit, const TimingKit& timingKit);

}  // namespace V3Sched

#endif  // Guard
