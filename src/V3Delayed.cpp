// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Lower non-blocking assignments (NBAs)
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
// V3Delayed's Transformations:
//
// Convert AstAssignDly ('<=') and non-blocking AstFireEvent ('->>') into
// temporaries and specially scheduled blocks.
// For the Pre/Post scheduling semantics, see V3OrderGraph.
//
// It is assumed and required in this pass that each NBA updates at
// most one variable. Earlier passes should have ensured this.
//
// There are several "Schemes" we can choose from for implementing a
// non-blocking update.
//
// The various Schemes have different costs and guarantees. Efficient
// schemes only guarantee correct behaviour e.g. if the location of
// the NBA is statically known relative to other NBAs and blocking writes.
//
// Each variable that is the target of an NBA needs to choose a scheme, which
// is used for all NBAs targeting that variable. This necessitates a global
// analysis of all code, recording NBAs, before the scheme can be chosen.
//
// Code is classified into 4 classes, based on the process that may execute it:
// - Combinational logic: processes sensitive to the values they read, such as
//   always_comb, 'always @*' and continuous assignments. Ordered by V3Order.
// - Clocked logic: processes triggered by the events explicitly listed in
//   their sensitivity list, such as clock edges. Ordered by V3Order.
// - Unordered code: suspendable processes and the branches of forks. They are
//   resumed (executed) outside of code ordered by V3Order. Hence 'unordered'.
// - Init code: static, initial and final blocks that do not suspend. They
//   run outside the eval loop.
// Furthermore, any process may contain calls to non-inlined functions. This
// means an NBA in such a function may be executed by different classes of logic.
//
// NBAs in combinational logic cannot be supported. These have either been
// converted to blocking assignments earlier in V3Active with a COMBDLY warning,
// or will be rejected in this pass with a COMBDLYCALL error if performed by a
// non-inlined function which is called from combinational logic.
//
// For the choice of the correct scheme, it is also necessary to know if the
// target of an NBA also has other blocking writes also targeting it.
//
// The algorithm proceeds in 3 steps, each implemented by a class.
// 1. DelayedRecord gathers all non-blocking assignments (NBAs) in the whole
//    design, without changing the tree. It notes the usage context of
//    variables updated by these NBAs, and builds the call graph of the
//    processes and non-inlined functions, with the writes in each.
// 2. DelayedAnalysis analyses the call graph, to find the functions that
//    may execute an NBA, and the classes of logic they are part of. Then for
//    each variable that is the target of an NBA, it decides which of the possible
//    conversion schemes to use.
// 3. DelayedRewrite converts each NBA gathered in step 1, based on the
//    scheme selected in step 2. This is implemented in the
//    'prepare*'/'convert*' methods. The 'prepare*' methods do the parts
//    common for all NBAs updating the given variable. The 'convert*'
//    methods then convert each NBA site separately.
//
// The possible NBA Schemes:
// "Shadow variable" scheme. Used for target variables in ordered code
// (clocked logic) that have no blocking writes, other than unpacked arrays
// updated only by element:
//   LHS <= RHS;
// is converted to:
//  - Add new "Pre-scheduled" logic:
//      __Vdly__LHS = LHS;
//  - In the original logic, replace the target variable 'LHS' with '__Vdly__LHS' variables:
//      __Vdly__LHS = RHS;
//  - Add new "Post-scheduled" logic:
//      LHS = __Vdly__LHS;
//
// "Synced shadow variable" scheme. Like the "Shadow variable" scheme, but
// without the "Pre-scheduled" copy, for dense updates (see "Flag array") of
// unpacked arrays that nothing else writes after the static initializers:
// no blocking writes other than static initializers, not public, so not
// written from C++, and no more bytes than a quad word per NBA site. The
// shadow variable is copied from the target once in an initial block, and
// every commit copies all of it back, so they are equal whenever no NBA is
// pending. Each NBA writes its element of the shadow variable. A
// "Pre-scheduled" copy is ordered after every clocked reader of the target
// and before every NBA site, so it releases all of them at once, which can
// make the order of the logic in different instances of a module diverge,
// so their code is not shared. Other shadow variables keep the
// "Pre-scheduled" copy, which V3LifePost needs to remove them.
//  - Add new initial block:
//      __Vdly__LHS = LHS;
//  - In the original logic, replace the target variable 'LHS' with '__Vdly__LHS' variables:
//      __Vdly__LHS[1][2] = RHS;
//  - Add new "Post-scheduled" logic:
//      LHS = __Vdly__LHS;
//
// "Shadow variable masked" scheme. Similar to the "Shadow variable" scheme,
// but allows for both blocking and non-blocking updates of packed target
// variables:
//   LHS[Index] <= RHS;
//   When there is also LHS[SomeNonOverlappingIndex] = RHS2;
// is converted to:
//  - In the original logic, replace the AstAssignDly with:
//      __Vdly__LHS[Index] = RHS;
//      __Vdly_Mask__LHS[Index] = '1;
//  - Add new "Post-scheduled" logic:
//      LHS = (__Vdly__LHS & __Vdly_Mask__LHS) | (LHS & ~__Vdly_Mask__LHS);
//      __Vdly_Mask__LHS = '0;
//
// "Shared flag" scheme. Used for unpacked arrays of basic or packed elements
// in ordered code, updated only by element, and not in a loop:
//   LHS[idxa][idxb] <= RHS
// is converted to:
//  - Add new "Pre-scheduled" logic:
//      __Vdly_Set__LHS = 0;
//  - In the original logic, replace the AstAssignDly with:
//      __Vdly_Set__LHS = 1;
//      __Vdly_Dim0__LHS = idxa;
//      __Vdly_Dim1__LHS = idxb;
//      __Vdly_Val__LHS = RHS;
//  - Add new "Post-scheduled" logic:
//      if (__Vdly_Set__LHS) LHS[__Vdly_Dim0__LHS][__Vdly_Dim1__LHS] = __Vdly_Val__LHS;
// Multiple consecutive NBAs of compatible form can share the same __Vdly_Set* flag
//
// "Flag array" scheme. Used instead of shared flags for dense, constant-index
// whole-element updates in ordered code that cannot use the "Synced shadow
// variable" scheme. One array of flags and one array of captured values
// replace the per-NBA temporaries. Dense means at least as many NBA sites as
// total array elements, and more than one site.
// The flag temporaries start zeroed, and each committed element clears its flag:
//   LHS[1][2] <= RHS
// becomes, at the original NBA:
//   __Vdly_Val__LHS[1][2] = RHS;
//   __Vdly_Set__LHS[1][2] = 1;
// and in the post block, once per written element:
//   if (__Vdly_Set__LHS[1][2]) {
//       __Vdly_Set__LHS[1][2] = 0;
//       LHS[1][2] = __Vdly_Val__LHS[1][2];
//   }
// All writes to a target must qualify; otherwise keep its existing scheme,
// so constant-index writes cannot be reordered relative to other updates.
// Sparse or single-site writes retain the shared flag scheme. As a cost heuristic,
// consecutive sites also keep that scheme: one group can share a flag set/test,
// instead of setting and testing a flag for every element. This target-wide choice
// can leave other dense sites unoptimized, e.g. alongside an adjacent reset group.
// Shared arrays can serialize their writers under --threads; fewer model members
// do not by themselves establish a simulation speedup.
//
// "Generic" scheme is the most general, and uses a queue of closures, which
// when committed performs the update to the target variable in the order they were
// enqueued. This always guarantees NBAs are committed in the order the NBA statements
// were executed in the program. Closure structures are allocated via a memory pool:
//   LHS[idxa] <= RHS
// is converted to:
//  - In the original logic, replace the AstAssignDly with an AstNbaEnqueue:
//      closure = __VnbaClosurePool_M.allocate();
//      closure.m_funcp = __VnbaClosureFunc_N;
//      closure.val0 = RHS;
//      closure.val1 = idxa;
//      queue.enqueue(&closure);
//  - A new function is added, which executes the update:
//      __VnbaClosureFunc_N(closure) {
//        LHS[closure.val1] = closure.val0;
//        __VnbaClosurePool_M.release(closure);
//      }
//  - Add new "Post-scheduled" logic, committing the queue:
//      queue.commit();
//    This calls the functions of the closures in the order they were enqueued.
//
// There are two Generic schemes, both of which use a queue of closures, the
// difference is which queue is used.
//
// The "GenericLocal" scheme uses a queue specific to the target variable.
// Used for ordered logic where the other schemes cannot capture the update. E.g.:
// - arrays updated in a loop (iterations are not statically known)
// - arrays with elements of compound types (LHS of NBA can be an arbitrary expression)
// - non-packed variables also updated by blocking assignments (only the actual
//   components assigned by an NBA in the current eval must be updated)
// - non-blocking event trigger ('->>') (update is a compound statement)
//
// The "GenericGlobal" scheme uses a single global queue, shared by all
// variables using the scheme. Used for all variables updated by NBAs outside
// clocked logic: in unordered code, init code, or non-inlined functions. Also
// for members updated through a virtual interface or class handle, where the
// target cannot be statically resolved, and for the variables such a handle
// may refer to that are also updated directly.
//
// Use of the GenericGlobal scheme is conservative in some cases, and it
// would be possible to use a separate queue for each target known not to
// alias with other targets through virtual interface or class handle. This
// is a potential future optimization.
//
// NBAs executed by reactive region logic (AstAlwaysReactive) update in the
// Re-NBA region (IEEE 1800-2023 4.4.2.8). Their targets use the GenericGlobal
// scheme, enqueuing to a second global queue, committed by reactive post logic
// once the reactive region set has no other work (see V3Sched). An NBA in a
// function or fork reactive logic may run, which other logic may also run,
// selects the queue when executed, by whether the reactive region set is
// running, also in a process continuing there after it suspends (see V3Timing).
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Delayed.h"

#include "V3CallTargets.h"
#include "V3Const.h"
#include "V3EmitCBase.h"
#include "V3Graph.h"
#include "V3LinkLValue.h"
#include "V3SharedTmps.h"
#include "V3Stats.h"
#include "V3VNUserAllocator.h"

#include <algorithm>
#include <limits>
#include <set>
#include <unordered_map>
#include <unordered_set>

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// 'DelayedBase' is a mixin class for the steps in this pass, it holds
// a reference to the State shared between the steps. It is otherwise
// stateless and exists only to help separate the code of the steps into
// logically separate classes.

class DelayedBase VL_NOT_FINAL {
protected:
    // TYPES

    // The various NBA conversion schemes
    enum class Scheme : uint8_t {
        Undecided = 0,
        ShadowVar,
        ShadowVarMasked,
        ShadowVarSynced,
        FlagArray,
        FlagShared,
        GenericLocal,
        GenericGlobal
    };

    // Vertex of the call graph, which is bipartite: code has edges to the calls it makes, and a
    // call has edges to the non-inlined functions it may call (see addEdge)
    class Vertex VL_NOT_FINAL : public V3GraphVertex {
        VL_RTTI_IMPL(Vertex, V3GraphVertex)
    public:
        std::unordered_set<const AstNodeStmt*> m_nbaps;  // The NBAs in its own code
        bool m_mayNba = false;  // May execute an NBA, its own or of a function it reaches

    protected:
        explicit Vertex(V3Graph* graphp)
            : V3GraphVertex{graphp} {}
    };
    class CallVertex final : public Vertex {
        VL_RTTI_IMPL(CallVertex, Vertex)
    public:
        AstNodeCCall* const m_callp;  // The call, nullptr for DPI imports calling DPI exports
        CallVertex(V3Graph* graphp, AstNodeCCall* callp)
            : Vertex{graphp}
            , m_callp{callp} {}
    };
    // Code, which is part of some classes of logic: combinational logic, which only has blocking
    // writes (see V3Active), clocked logic, unordered code, which V3Order does not schedule:
    // suspendable processes and forks, and init code, which runs outside the eval loop: static,
    // initial and final blocks
    class CodeVertex VL_NOT_FINAL : public Vertex {
        VL_RTTI_IMPL(CodeVertex, Vertex)
    public:
        std::vector<AstNodeExpr*> m_wrps;  // Blocking write refs (AstVarRef or AstMemberRef)
        bool m_comb = false;  // Part of combinational logic
        bool m_clocked = false;  // Part of clocked logic
        bool m_unordered = false;  // Part of unordered code
        bool m_init = false;  // Part of init code
        bool m_reactive = false;  // May be run by reactive region logic (see V3Sched)
        // Part of a process V3Active kept from being combinational, see AstAlways::keptForNba
        bool m_keptComb = false;
        std::vector<CodeVertex*> m_forkps;  // The forks this code spawns

    protected:
        explicit CodeVertex(V3Graph* graphp)
            : Vertex{graphp} {}
    };
    // A process
    class ProcVertex final : public CodeVertex {
        VL_RTTI_IMPL(ProcVertex, CodeVertex)
        // True if what 'procp' writes cannot legally be written by other processes,
        // per the standard: IEEE 1800-2023 6.5, 9.2.2.2-9.2.2.4
        static bool isExclusive(const AstNodeProcedure* procp) {
            const AstAlways* const alwaysp = VN_CAST(procp, Always);
            return alwaysp && alwaysp->keyword() != VAlwaysKwd::ALWAYS
                   && alwaysp->keyword() != VAlwaysKwd::ALWAYS_STAR;
        }

    public:
        const AstSenTree* const m_senTreep;  // Sensitivities of the AstActive it is under
        const bool m_exclusive;  // What it writes cannot legally be written by other processes
        ProcVertex(V3Graph* graphp, const AstSenTree* senTreep, const AstNodeProcedure* procp)
            : CodeVertex{graphp}
            , m_senTreep{senTreep}
            , m_exclusive{isExclusive(procp)} {
            if (procp->isSuspendable()) {
                m_unordered = true;
            } else if (VN_IS(procp, AlwaysReactive)) {
                // Its NBAs are Re-NBAs (IEEE 1800-2023 4.4.2.8)
                m_reactive = true;
            } else {
                m_comb = senTreep->hasCombo();
                m_clocked = senTreep->hasClocked();
                const AstAlways* const alwaysp = VN_CAST(procp, Always);
                m_keptComb = alwaysp && alwaysp->keptForNba();
                m_init = !m_comb && !m_clocked;  // Static, initial or final block
            }
        }
    };
    // The branches of a fork, which are processes of their own
    class ForkVertex final : public CodeVertex {
        VL_RTTI_IMPL(ForkVertex, CodeVertex)
    public:
        explicit ForkVertex(V3Graph* graphp)
            : CodeVertex{graphp} {
            m_unordered = true;
        }
    };
    // A non-inlined function, part of the logic calling it
    class FuncVertex final : public CodeVertex {
        VL_RTTI_IMPL(FuncVertex, CodeVertex)
    public:
        explicit FuncVertex(V3Graph* graphp)
            : CodeVertex{graphp} {}
    };

    // All info associated with an NBA target during the pass
    class TargetInfo final {
    public:
        bool m_whole = false;  // Used on LHS of NBA directly via VarRef
        bool m_inLoop = false;  // Used on LHS of NBA in a loop
        bool m_event = false;  // Fired by a non-blocking event trigger ('->>')
        bool m_nonClocked = false;  // Used on LHS of NBA in init or unordered code, or a function
        bool m_mixed = false;  // Also written by blocking assignments outside init code
        // Also written in init code other than static initializers, or in uncalled functions
        bool m_initWritten = false;
        bool m_reactive = false;  // Used on LHS of NBA reactive region logic may execute
        // All NBAs write whole elements at constant indices, without consecutive target sites
        bool m_constElems = true;
        uint32_t m_nNbas = 0;  // Number of NBAs to the target
        Scheme m_scheme = Scheme::Undecided;  // Conversion scheme to use for this variable
        std::vector<AstNodeExpr*> m_nbaRefps;  // NBA write references
        std::vector<AstNodeExpr*> m_combBlkRefps;  // Racy blocking write references in comb. logic
        // Blocking write references in logic V3Active kept from being combinational, each with
        // the number of m_combBlkRefps before it, see reportBlkRefps
        std::vector<std::pair<size_t, AstNodeExpr*>> m_keptBlkRefps;

    private:
        // Combined sensitivities of all NBAs targeting this variable
        AstSenTree* m_senTreep = nullptr;
        const AstSenTree* m_lastSenTreep = nullptr;  // Sensitivity last added

        // Union of stuff needed for the various schemes - use accessors below!
        union {
            struct {  // Stuff needed for Scheme::ShadowVar/Scheme::ShadowVarSynced
                AstVarScope* vscp;  // The shadow variable
            } m_shadowVariableKit;
            struct {  // Stuff needed for Scheme::ShadowVarMasked
                AstVarScope* vscp;  // The shadow variable
                AstVarScope* maskp;  // The mask variable
            } m_shadowVarMaskedKit;
            struct {  // Stuff needed for Scheme::FlagArray
                AstAlwaysPost* postp;  // The post block committing elements
                AstVarScope* flagsp;  // Array of pending flags, shaped like the target
                AstVarScope* valuesp;  // Array of captured values, shaped like the target
            } m_flagArrayKit;
            struct {  // Stuff needed for Scheme::FlagShared
                AstActive* activep;  // The active block for the Pre/Post logic
                AstAlwaysPost* postp;  // The post block for commiting results
                AstVarScope* commitFlagp;  // The commit flag variable, for reuse
                AstIf* commitIfp;  // The previous if statement for committing, for reuse
            } m_flagSharedKit;
            struct {  // Stuff needed for Scheme::GenericLocal/Scheme::GenericGlobal
                AstVarScope* queueVscp;  // The queue the closures are enqueued to
            } m_genericKit;
        } m_kitUnion;

    public:
        TargetInfo() = default;
        ~TargetInfo() {
            // Not linked if there was an error, or with Scheme::GenericGlobal, which copies it
            if (m_senTreep && !m_senTreep->backp()) {
                VL_DO_DANGLING(m_senTreep->deleteTree(), m_senTreep);
            }
        }
        // Accessors for the above union fields
        auto& shadowVariableKit() {
            UASSERT(m_scheme == Scheme::ShadowVar || m_scheme == Scheme::ShadowVarSynced,
                    "Inconsistent Scheme");
            return m_kitUnion.m_shadowVariableKit;
        }
        auto& shadowVarMaskedKit() {
            UASSERT(m_scheme == Scheme::ShadowVarMasked, "Inconsistent Scheme");
            return m_kitUnion.m_shadowVarMaskedKit;
        }
        auto& flagArrayKit() {
            UASSERT(m_scheme == Scheme::FlagArray, "Inconsistent Scheme");
            return m_kitUnion.m_flagArrayKit;
        }
        auto& flagSharedKit() {
            UASSERT(m_scheme == Scheme::FlagShared, "Inconsistent Scheme");
            return m_kitUnion.m_flagSharedKit;
        }
        auto& genericKit() {
            UASSERT(m_scheme == Scheme::GenericLocal || m_scheme == Scheme::GenericGlobal,
                    "Inconsistent Scheme");
            return m_kitUnion.m_genericKit;
        }

        // Accessor
        AstSenTree* senTreep() const { return m_senTreep; }

        // Add sensitivities, duplicates removed by 'mergeSensitivities' once all are added, as
        // doing so on each addition would be quadratic in the number of distinct sensitivities
        void addSensitivity(const AstSenTree* nodep) {
            // Successive NBAs are often under the same sensitivity
            if (nodep == m_lastSenTreep) return;
            m_lastSenTreep = nodep;
            if (!m_senTreep) m_senTreep = new AstSenTree{nodep->fileline(), nullptr};
            // Add a copy of each term
            m_senTreep->addSensesp(nodep->sensesp()->cloneTree(true));
        }
        void mergeSensitivities() {
            if (m_senTreep) V3Const::constifyExpensiveEdit(m_senTreep);
        }
    };

    // Data required to lower an NBA later
    struct NBA final {
        AstNodeStmt* nodep;  // The AstAssignDly, or the non-blocking AstFireEvent
        AstNodeExpr* targetp;  // The AstVarRef it updates, or the AstMemberRef via a handle
        AstScope* scopep;  // The scope the NBA is in
        const CodeVertex* vtxp;  // The process or function executing the NBA
    };

public:
    // The state of the pass, shared by the steps
    class State final {
        // NODE STATE
        //  AstVarScope::user1p()   -> TargetInfo via targetInfo
        //  AstVar::user1p()        -> TargetInfo via targetInfo, of a Var updated via a handle
        const VNUser1InUse m_user1InUse;

    public:
        VNUser1Allocator<AstNode, TargetInfo> targetInfo;  // See TargetInfo
        std::vector<AstVarScope*> nbaVscps;  // Variables updated by NBAs
        std::vector<AstVar*> nbaVarps;  // Members updated by NBAs via a handle, in any instance
        // NBA write references, and the code they are in
        std::vector<std::pair<const AstNodeExpr*, const CodeVertex*>> nbaRefVtxps;
        // Variables of each member of an interface, in all instances
        std::unordered_map<const AstVar*, std::vector<AstVarScope*>> ifaceVscps;
        std::vector<NBA> nbas;  // NBAs to lower
        V3Graph graph;  // The call graph
    };

protected:
    // STATE
    State& m_state;  // The state of the pass

    // CONSTRUCTORS
    explicit DelayedBase(State& state)
        : m_state{state} {}
};

//######################################################################
// Record the NBAs, writes and calls, without changing the tree

class DelayedRecord final : public VNVisitorConst, public DelayedBase {
    // NODE STATE
    //  AstVarScope::user2()    -> bool: True if seen an NBA to this target before
    //  AstVar::user2()         -> bool: True if seen an NBA to this target before
    //  AstCFunc::user3p()      -> FuncVertex*: FuncVertex of the function
    const VNUser2InUse m_user2InUse;
    const VNUser3InUse m_user3InUse;

    // STATE
    // To get the functions a virtual call may call
    const std::unique_ptr<V3CallTargets> m_callTargetsp = V3CallTargets::build();

    // Calls of all DPI exports, made by context DPI imports
    CallVertex* const m_dpiExportCallVtxp = new CallVertex{&m_state.graph, nullptr};
    // The vertex of each list of functions a call may call, if more than one, see dispatchVtxp
    std::unordered_map<const std::vector<AstCFunc*>*, FuncVertex*> m_dispatchVtxps;

    // STATE - for current visit position (use VL_RESTORER)
    AstScope* m_scopep = nullptr;  // Current scope
    AstActive* m_activep = nullptr;  // Current activate
    CodeVertex* m_vtxp = nullptr;  // Vertex of the current process or function
    bool m_inLoop = false;  // True in loops
    bool m_inTarget = false;  // True under the target of an NBA or event trigger

    // METHODS

    // Get the call graph vertex of the given function
    FuncVertex* funcVtxp(AstCFunc* funcp) {
        if (!funcp->user3p()) funcp->user3p(new FuncVertex{&m_state.graph});
        return funcp->user3u().to<FuncVertex*>();
    }

    // Add an edge of the call graph
    void addEdge(CodeVertex* fromp, CallVertex* top) {
        new V3GraphEdge{&m_state.graph, fromp, top, 1};
    }
    void addEdge(CallVertex* fromp, FuncVertex* top) {
        new V3GraphEdge{&m_state.graph, fromp, top, 1};
    }

    // The vertex of a function without code calling all of the given functions a dynamically
    // dispatched call may call, made once. Each call calls it, not every function, as a call of
    // a method overridden in many classes from many places would otherwise give an edge for
    // each place and each class. What reaches a function and a call is the same: a function
    // gets the kinds of logic of every call that may call it, and a call the NBAs of every
    // function it may call.
    FuncVertex* dispatchVtxp(const std::vector<AstCFunc*>& cfuncps) {
        FuncVertex*& vtxpr = m_dispatchVtxps[&cfuncps];
        if (!vtxpr) {
            vtxpr = new FuncVertex{&m_state.graph};
            CallVertex* const callVtxp = new CallVertex{&m_state.graph, nullptr};
            addEdge(vtxpr, callVtxp);
            for (AstCFunc* const cfuncp : cfuncps) addEdge(callVtxp, funcVtxp(cfuncp));
        }
        return vtxpr;
    }

    // The expression identifying the target of the LValue expression 'lhsp'
    static AstNodeExpr* targetRefp(AstNodeExpr* lhsp) {
        while (true) {
            if (AstVarRef* const refp = VN_CAST(lhsp, VarRef)) {
                return refp;
            } else if (AstMemberRef* const memberRefp = VN_CAST(lhsp, MemberRef)) {
                return memberRefp;
            } else if (const AstSel* const selp = VN_CAST(lhsp, Sel)) {
                lhsp = selp->fromp();
            } else if (const AstNodeSel* const selp = VN_CAST(lhsp, NodeSel)) {
                lhsp = selp->fromp();
            } else if (const AstStructSel* const selp = VN_CAST(lhsp, StructSel)) {
                lhsp = selp->fromp();
            } else if (const AstCMethodHard* const callp = VN_CAST(lhsp, CMethodHard)) {
                // Slice of an unpacked array, with constant bounds
                UASSERT_OBJ(callp->method() == VCMethod::ARRAY_SLICE_REF, callp,
                            "Unexpected method as target of NBA");
                lhsp = callp->fromp();
            } else {
                lhsp->v3fatalSrc("Unexpected LHS expression of NBA");
            }
        }
    }

    // Return whether 'lhsp' selects a whole unpacked array element at constant indices.
    static bool isConstElement(const AstNodeExpr* lhsp) {
        if (!VN_IS(lhsp, ArraySel) || VN_IS(lhsp->dtypep()->skipRefp(), UnpackArrayDType)) {
            return false;
        }
        while (const AstArraySel* const selp = VN_CAST(lhsp, ArraySel)) {
            if (!VN_IS(selp->bitp(), Const)) return false;
            lhsp = selp->fromp();
        }
        return VN_IS(lhsp, VarRef);
    }

    // Record the NBA 'nodep' updating 'lhsp'
    void recordNba(AstNodeStmt* nodep, AstNodeExpr* lhsp) {
        UASSERT_OBJ(m_vtxp, nodep, "<= not under sensitivity block");
        UASSERT_OBJ(m_scopep, nodep, "<= not under scope");
        UASSERT_OBJ(!m_vtxp->m_comb, nodep, "V3Active failed to convert NBA in comb process");

        // Grab the target reference of this NBA
        AstNodeExpr* const nbaRefp = targetRefp(lhsp);

        // Get the target info structure, record target on first encounter
        TargetInfo& targetInfo = [&]() -> TargetInfo& {
            if (AstVarRef* const refp = VN_CAST(nbaRefp, VarRef)) {
                AstVarScope* const vscp = refp->varScopep();
                TargetInfo& info = m_state.targetInfo(vscp);
                if (!vscp->user2SetOnce()) m_state.nbaVscps.emplace_back(vscp);
                return info;
            }
            if (AstMemberRef* const memberRefp = VN_CAST(nbaRefp, MemberRef)) {
                AstVar* const varp = memberRefp->varp();
                TargetInfo& info = m_state.targetInfo(varp);
                if (!varp->user2SetOnce()) m_state.nbaVarps.emplace_back(varp);
                return info;
            }
            v3fatalSrc("Unexpected NBA target");
        }();

        // Note usage context
        targetInfo.m_whole |= VN_IS(lhsp, VarRef);  // At least one whole access
        targetInfo.m_inLoop |= m_inLoop;
        targetInfo.m_event |= VN_IS(nodep, FireEvent);
        ++targetInfo.m_nNbas;
        // Conservatively retain the old scheme for consecutive NBAs to this target.
        const bool afterSameTarget = !m_state.nbas.empty()
                                     && m_state.nbas.back().targetp->sameTree(nbaRefp)
                                     && m_state.nbas.back().nodep->nextp() == nodep;
        targetInfo.m_constElems &= !afterSameTarget && isConstElement(lhsp);

        // Record the sensitivities updating this variable, or that it's updated outside them
        const ProcVertex* const procVtxp = m_vtxp->cast<ProcVertex>();
        if (procVtxp && procVtxp->m_clocked) {
            targetInfo.addSensitivity(m_activep->sentreep());
        } else {
            targetInfo.m_nonClocked = true;
        }

        // Record the NBA to the vertex for later analysis
        m_vtxp->m_nbaps.insert(nodep);
        // Record the NBA for later conversion
        m_state.nbas.push_back({nodep, nbaRefp, m_scopep, m_vtxp});

        // Record write reference
        targetInfo.m_nbaRefps.push_back(nbaRefp);
        m_state.nbaRefVtxps.emplace_back(nbaRefp, m_vtxp);
    }

    // Visit the target of an NBA or event trigger, for calls V3LiftExpr did not lift, those in a
    // 'with' clause. What it writes is the target, not a blocking write.
    void iterateTarget(AstNodeExpr* nodep) {
        VL_RESTORER(m_inTarget);
        m_inTarget = true;
        iterateConst(nodep);
    }

    // VISITORS
    void visit(AstScope* nodep) override {
        UASSERT_OBJ(!m_scopep, nodep, "Should not nest");
        VL_RESTORER(m_scopep);
        m_scopep = nodep;
        iterateChildrenConst(nodep);
    }
    void visit(AstVarScope* nodep) override {
        // A virtual interface may select any instance of an interface, record for consideration
        const AstIface* const ifacep = VN_CAST(m_scopep->modp(), Iface);
        if (ifacep && ifacep->hasVirtualRef()) m_state.ifaceVscps[nodep->varp()].push_back(nodep);
    }
    void visit(AstActive* nodep) override {
        UASSERT_OBJ(!m_activep, nodep, "Should not nest");
        VL_RESTORER(m_activep);
        m_activep = nodep;
        iterateChildrenConst(nodep);
    }

    void visit(AstNodeProcedure* nodep) override {
        VL_RESTORER(m_vtxp);
        m_vtxp = new ProcVertex{&m_state.graph, m_activep->sentreep(), nodep};
        iterateChildrenConst(nodep);
    }
    void visit(AstCFunc* nodep) override {
        VL_RESTORER(m_vtxp);
        FuncVertex* const vtxp = funcVtxp(nodep);
        // Context imports may call any export. Their wrappers invoke the import prototypes
        // indirectly through runtime helpers, so record the callback edge at the wrapper.
        if (nodep->dpiImportWrapper() && nodep->dpiContext()) addEdge(vtxp, m_dpiExportCallVtxp);
        if (nodep->dpiExportImpl()) addEdge(m_dpiExportCallVtxp, vtxp);
        m_vtxp = vtxp;
        iterateChildrenConst(nodep);
    }
    void visit(AstFork* nodep) override {
        VL_RESTORER(m_vtxp);
        CodeVertex* const parentp = m_vtxp;
        m_vtxp = new ForkVertex{&m_state.graph};
        parentp->m_forkps.push_back(m_vtxp);
        UASSERT_OBJ(!nodep->declsp(), nodep, "Should have been moved by V3Begin");
        UASSERT_OBJ(!nodep->stmtsp(), nodep, "Should have been moved by V3Begin");
        iterateChildrenConst(nodep);
    }

    void visit(AstLoop* nodep) override {
        VL_RESTORER(m_inLoop);
        m_inLoop = true;
        iterateChildrenConst(nodep);
    }

    void visit(AstNodeCCall* nodep) override {
        iterateChildrenConst(nodep);
        // Made by the current process or function
        UASSERT_OBJ(m_vtxp, nodep, "Call not in a process or function");
        CallVertex* const callVtxp = new CallVertex{&m_state.graph, nodep};
        addEdge(m_vtxp, callVtxp);
        // Add an edge to the function called, or for a virtual call, which may call any of
        // several functions, to the vertex calling all of them
        const std::vector<AstCFunc*>& cfuncps = m_callTargetsp->getTargets(nodep);
        addEdge(callVtxp, cfuncps.size() == 1 ? funcVtxp(cfuncps.front()) : dispatchVtxp(cfuncps));
    }

    void visit(AstAssignDly* nodep) override {
        recordNba(nodep, nodep->lhsp());
        iterateTarget(nodep->lhsp());
        iterateConst(nodep->rhsp());
    }
    void visit(AstFireEvent* nodep) override {
        UASSERT_OBJ(v3Global.hasEvents(), nodep, "Inconsistent");
        // Blocking event trigger does not assign the event, so can't race with an NBA, no need
        // to record it for BLKANDNBLK check.
        if (nodep->isDelayed()) recordNba(nodep, nodep->operandp());
        iterateTarget(nodep->operandp());
    }

    void visit(AstVarRef* nodep) override {
        // Only care about write refs, other than of NBA targets
        if (!nodep->access().isWriteOrRW() || m_inTarget) return;
        // Record write reference
        UASSERT_OBJ(m_vtxp, nodep, "Write not in a process or function");
        m_vtxp->m_wrps.push_back(nodep);
    }
    void visit(AstMemberRef* nodep) override {
        iterateChildrenConst(nodep);
        // Only care about write refs, other than of NBA targets
        if (!nodep->access().isWriteOrRW() || m_inTarget) return;
        // Record write reference
        UASSERT_OBJ(m_vtxp, nodep, "Write not in a process or function");
        m_vtxp->m_wrps.push_back(nodep);
    }

    // Post logic needs no conversion
    void visit(AstAlwaysPost*) override {}
    // Sensitivity lists are not part of any process or function.
    // They may contain writes we failed to error on/fix up earlier, so ignore them
    void visit(AstSenTree*) override {}

    //--------------------
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    // CONSTRUCTORS
    DelayedRecord(State& state, AstNetlist* netlistp)
        : DelayedBase{state} {
        iterateConst(netlistp);
        if (v3Global.opt.stats()) {
            size_t nEdges = 0;
            for (const V3GraphVertex& vtx : m_state.graph.vertices()) {
                nEdges += vtx.outEdges().size();
            }
            V3Stats::addStat("NBA, call graph edges", nEdges);
        }
    }

public:
    static void apply(State& state, AstNetlist* netlistp) { DelayedRecord{state, netlistp}; }
};

//######################################################################
// Decide how to convert the NBAs, analysing all the recorded info

class DelayedAnalysis final : public DelayedBase {
    // STATE
    size_t m_statPropagationSteps = 0;  // Edges followed propagating NBAs, for complexity

    // METHODS

    // Propagate up the graph whether NBAs are reachable: a caller may execute those of its
    // callees. Only whether any are is propagated, as each of many calls may reach many; the
    // NBAs of a call are gathered when reported, see reachableNbas.
    void propagateNbas() {
        std::vector<Vertex*> workList;
        for (V3GraphVertex& vtx : m_state.graph.vertices()) {
            Vertex* const vtxp = vtx.as<Vertex>();
            if (vtxp->m_nbaps.empty()) continue;
            vtxp->m_mayNba = true;
            workList.push_back(vtxp);
        }
        while (!workList.empty()) {
            const Vertex* const vtxp = workList.back();
            workList.pop_back();
            for (const V3GraphEdge& edge : vtxp->inEdges()) {
                ++m_statPropagationSteps;
                Vertex* const callerp = edge.fromp()->as<Vertex>();
                if (callerp->m_mayNba) continue;
                callerp->m_mayNba = true;
                workList.push_back(callerp);
            }
        }
    }

    // The NBAs the given call may execute: those of the functions it reaches
    static std::vector<const AstNodeStmt*> reachableNbas(const CallVertex* callVtxp) {
        std::vector<const AstNodeStmt*> nbaps;
        std::unordered_set<const V3GraphVertex*> visited{callVtxp};
        std::vector<const V3GraphVertex*> stack{callVtxp};
        while (!stack.empty()) {
            const Vertex* const vtxp = stack.back()->as<Vertex>();
            stack.pop_back();
            nbaps.insert(nbaps.end(), vtxp->m_nbaps.begin(), vtxp->m_nbaps.end());
            for (const V3GraphEdge& edge : vtxp->outEdges()) {
                if (visited.insert(edge.top()).second) stack.push_back(edge.top());
            }
        }
        return nbaps;
    }

    // Propagate the kind of logic that can reach a function, down the graph
    void propagateKind() {
        std::vector<const CodeVertex*> workList;
        for (const V3GraphVertex& vtx : m_state.graph.vertices()) {
            const CodeVertex* const vtxp = vtx.cast<CodeVertex>();
            if (vtxp
                && (vtxp->m_comb || vtxp->m_clocked || vtxp->m_unordered || vtxp->m_init
                    || vtxp->m_reactive)) {
                workList.push_back(vtxp);
            }
        }
        while (!workList.empty()) {
            const CodeVertex* const callerp = workList.back();
            workList.pop_back();
            // A process forked by reactive logic starts in it, as an immediately started fork
            // made by V3Assert, and continues in the reactive region set if it suspends (see
            // V3Timing) (a caller is only visited again when it gains a kind of logic)
            if (callerp->m_reactive) {
                for (CodeVertex* const forkp : callerp->m_forkps) {
                    if (forkp->m_reactive) continue;
                    forkp->m_reactive = true;
                    workList.push_back(forkp);
                }
            }
            for (const V3GraphEdge& caller2Call : callerp->outEdges()) {
                const CallVertex* const callp = caller2Call.top()->as<CallVertex>();
                for (const V3GraphEdge& call2Callee : callp->outEdges()) {
                    FuncVertex* const calleep = call2Callee.top()->as<FuncVertex>();
                    const bool newComb = callerp->m_comb && !calleep->m_comb;
                    const bool newClocked = callerp->m_clocked && !calleep->m_clocked;
                    const bool newUnordered = callerp->m_unordered && !calleep->m_unordered;
                    const bool newInit = callerp->m_init && !calleep->m_init;
                    const bool newReactive = callerp->m_reactive && !calleep->m_reactive;
                    if (!newComb && !newClocked && !newUnordered && !newInit && !newReactive) {
                        continue;
                    }
                    calleep->m_comb |= callerp->m_comb;
                    calleep->m_clocked |= callerp->m_clocked;
                    calleep->m_unordered |= callerp->m_unordered;
                    calleep->m_init |= callerp->m_init;
                    calleep->m_reactive |= callerp->m_reactive;
                    workList.push_back(calleep);
                }
            }
        }
        // Logic V3Active kept from being combinational is rare, so propagated separately
        for (const V3GraphVertex& vtx : m_state.graph.vertices()) {
            const CodeVertex* const vtxp = vtx.cast<CodeVertex>();
            if (vtxp && vtxp->m_keptComb) workList.push_back(vtxp);
        }
        while (!workList.empty()) {
            const CodeVertex* const callerp = workList.back();
            workList.pop_back();
            for (const V3GraphEdge& caller2Call : callerp->outEdges()) {
                for (const V3GraphEdge& call2Callee : caller2Call.top()->outEdges()) {
                    FuncVertex* const calleep = call2Callee.top()->as<FuncVertex>();
                    if (calleep->m_keptComb) continue;
                    calleep->m_keptComb = true;
                    workList.push_back(calleep);
                }
            }
        }
    }

    // NBAs from combinational logic are not supported. V3Active already rejected/converted
    // those directly in combinational logic, but there might still be NBAs in functions
    // called from combinational logic. Report these as COMBDLYCALL at the call sites.
    void reportNbasFromComb() {
        for (const V3GraphVertex& vtx : m_state.graph.vertices()) {
            const ProcVertex* const procVtxp = vtx.cast<ProcVertex>();
            if (!procVtxp || !procVtxp->m_comb) continue;

            for (const V3GraphEdge& edge : procVtxp->outEdges()) {
                const CallVertex* const callVtxp = edge.top()->as<CallVertex>();
                if (!callVtxp->m_mayNba) continue;

                // Report all NBAs the call may execute, in source order
                std::vector<const AstNodeStmt*> nbaps = reachableNbas(callVtxp);
                std::sort(nbaps.begin(), nbaps.end(), [](const AstNode* ap, const AstNode* bp) {
                    return ap->fileline()->operatorCompare(*bp->fileline()) < 0;
                });
                std::ostringstream locations;
                for (const AstNodeStmt* const nbap : nbaps) {
                    locations << nbap->warnOther()
                              << "... Location of reachable non-blocking assignment\n"
                              << nbap->warnContextSecondary();
                }
                AstNodeCCall* const callp = callVtxp->m_callp;
                callp->v3warn(COMBDLYCALL, "Unsupported: Non-blocking assignment in a function "
                                           "called from combinational logic\n"
                                               << callp->warnContextPrimary() << '\n'
                                               << locations.str());
            }
        }
    }

    // Note the targets of NBAs written by 'vtxp', which is init code or a function not called
    // from other code
    static void noteInitWrites(
        const CodeVertex* const vtxp,
        const std::unordered_map<const AstVar*, std::vector<TargetInfo*>>& var2TargetInfops) {
        const ProcVertex* const procVtxp = vtxp->cast<ProcVertex>();
        if (procVtxp && procVtxp->m_senTreep->hasStatic()) return;
        for (AstNodeExpr* const refp : vtxp->m_wrps) {
            const AstVarRef* const vrefp = VN_CAST(refp, VarRef);
            const AstVar* const varp = vrefp ? vrefp->varp() : VN_AS(refp, MemberRef)->varp();
            // Mark all instances together: a MemberRef may select any of them, and for a VarRef
            // this keeps their schemes from splitting, so their code can be shared. One marked
            // means all are, which bounds the work by the writes plus the instances.
            const auto it = var2TargetInfops.find(varp);
            if (it == var2TargetInfops.end() || it->second.front()->m_initWritten) continue;
            for (TargetInfo* const targetInfop : it->second) targetInfop->m_initWritten = true;
        }
    }

    // The parts of variable 'varp' the write 'refp' updates, as the BLKANDNBLK check considers
    // them: bits of a packed variable, or elements of an unpacked array, all of them unless
    // selected by a constant. An element of an array is considered accessed whole, even if only
    // some of its bits are selected. This is imprecise, but doing a proper static prefix check
    // is complicated. Anything else is updated whole.
    // What partRange needs of the type of a variable, found once for many writes
    struct PartShape final {
        bool m_array;  // An unpacked array, of elements
        bool m_packed;  // A packed variable, of bits
        int m_size;  // Number of elements or bits
        explicit PartShape(const AstVar* varp) {
            const AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
            const AstUnpackArrayDType* const arrayp = VN_CAST(dtypep, UnpackArrayDType);
            m_array = arrayp;
            m_packed = !arrayp && dtypep->isIntegralOrPacked();
            m_size = arrayp ? arrayp->elementsConst() : m_packed ? varp->width() : 0;
        }
    };
    static std::pair<int, int> partRange(const AstNodeExpr* refp, const PartShape& shape) {
        if (shape.m_array) {
            if (const AstArraySel* const selp = VN_CAST(refp->backp(), ArraySel)) {
                if (const AstConst* const idxp = VN_CAST(selp->bitp(), Const)) {
                    const int idx = idxp->toSInt();
                    return {idx, idx};
                }
            }
            return {0, shape.m_size - 1};
        }
        if (!shape.m_packed) return {0, std::numeric_limits<int>::max()};
        if (const AstSel* const selp = VN_CAST(refp->backp(), Sel)) {
            if (VN_IS(selp->lsbp(), Const)) {
                const int lsb = selp->lsbConst();
                const int msb = selp->msbConst();
                return {lsb, msb};
            }
        }
        return {0, shape.m_size - 1};
    }
    static std::pair<int, int> partRange(const AstNodeExpr* refp, const AstVar* varp) {
        return partRange(refp, PartShape{varp});
    }

    struct NbaRange final {
        int m_lo;  // Low end of the range an NBA writes
        int m_hi;  // High end of the range an NBA writes
        const CodeVertex* m_vtxp;  // The code the NBA is in
    };
    struct NbaRanges final {
        std::vector<NbaRange> m_ranges;  // The NBA write ranges of a target, by low end
        // For each prefix of m_ranges, the index of the range in it reaching highest, and of the
        // range reaching highest of those in other code than that one, or -1
        std::vector<std::pair<int, int>> m_highests;
    };

    // The NBA write ranges of target 'targetInfop' of variable 'varp', built once
    const NbaRanges& nbaRangesOf(const TargetInfo* targetInfop, const AstVar* varp) {
        const auto pair = m_nbaRanges.emplace(targetInfop, NbaRanges{});
        NbaRanges& nbaRanges = pair.first->second;
        if (!pair.second) return nbaRanges;
        for (const AstNodeExpr* const nbaRefp : targetInfop->m_nbaRefps) {
            const std::pair<int, int> range = partRange(nbaRefp, varp);
            nbaRanges.m_ranges.push_back({range.first, range.second, m_nbaRefVtxps.at(nbaRefp)});
        }
        std::stable_sort(nbaRanges.m_ranges.begin(), nbaRanges.m_ranges.end(),
                         [](const NbaRange& a, const NbaRange& b) { return a.m_lo < b.m_lo; });
        int highest = -1;
        int otherHighest = -1;
        for (int i = 0; i < static_cast<int>(nbaRanges.m_ranges.size()); ++i) {
            const NbaRange& nbaRange = nbaRanges.m_ranges[i];
            if (highest < 0 || nbaRange.m_hi > nbaRanges.m_ranges[highest].m_hi) {
                if (highest >= 0 && nbaRanges.m_ranges[highest].m_vtxp != nbaRange.m_vtxp) {
                    otherHighest = highest;
                }
                highest = i;
            } else if (nbaRange.m_vtxp != nbaRanges.m_ranges[highest].m_vtxp
                       && (otherHighest < 0
                           || nbaRange.m_hi > nbaRanges.m_ranges[otherHighest].m_hi)) {
                otherHighest = i;
            }
            nbaRanges.m_highests.emplace_back(highest, otherHighest);
        }
        return nbaRanges;
    }

    // Note the blocking write 'refp' in 'vtxp' may update the NBA target of 'targetInfop', if any
    void noteBlockingWrite(TargetInfo* targetInfop, const CodeVertex* vtxp, AstNodeExpr* refp) {
        if (!targetInfop) return;  // Not a target of an NBA
        targetInfop->m_mixed = true;
        // Only blocking writes in combinational logic are racy with respect to NBAs. A release
        // or deassign keeping the value is of a procedural continuous assignment, which ends
        // there, not a blocking assignment (IEEE 1800-2023 10.6), so an NBA after it updates
        // the variable.
        const AstNodeVarRef* const vrefp = VN_CAST(refp, NodeVarRef);
        if (vrefp && vrefp->releaseWrite()) return;
        if (vtxp->m_comb) targetInfop->m_combBlkRefps.push_back(refp);
        if (vtxp->m_keptComb) {
            targetInfop->m_keptBlkRefps.emplace_back(targetInfop->m_combBlkRefps.size(), refp);
            ++m_statKeptBlkRefs;
        }
        if (vtxp->m_clocked) noteClockedBlockingWrite(targetInfop, vtxp, refp);
    }
    // V3Order must order a blocking write in clocked logic before the commit of an NBA it may
    // overlap
    VL_ATTR_NOINLINE
    void noteClockedBlockingWrite(const TargetInfo* targetInfop, const CodeVertex* vtxp,
                                  AstNodeExpr* refp) {
        const AstVarRef* const wrefp = VN_CAST(refp, VarRef);
        if (!wrefp || wrefp->varp()->blkAndNba()) return;
        // V3Order sees only the writes of processes, and must see all of a process's writes
        if (!vtxp->is<ProcVertex>() || m_opaqueVtxps.count(vtxp)) return;
        const std::pair<int, int> range = partRange(wrefp, wrefp->varp());
        const NbaRanges& nbaRanges = nbaRangesOf(targetInfop, wrefp->varp());
        // The NBA ranges starting at or below the high end of 'range' overlap it if any of them
        // reaches its low end. The commit of an NBA in the same code is ordered after it already,
        // so only those in other code matter.
        const auto startsAfter = [](int value, const NbaRange& nbaRange) {  //
            return value < nbaRange.m_lo;
        };
        ++m_statOverlapQueries;
        size_t n = 0;  // Number of ranges starting at or below the high end, by binary search
        for (size_t count = nbaRanges.m_ranges.size(); count > 0;) {
            ++m_statOverlapSteps;
            const size_t half = count / 2;
            if (!startsAfter(range.second, nbaRanges.m_ranges[n + half])) {
                n += half + 1;
                count -= half + 1;
            } else {
                count = half;
            }
        }
        if (n == 0) return;
        int highest = nbaRanges.m_highests[n - 1].first;
        if (nbaRanges.m_ranges[highest].m_vtxp == vtxp) {
            highest = nbaRanges.m_highests[n - 1].second;
            if (highest < 0) return;
        }
        if (nbaRanges.m_ranges[highest].m_hi < range.first) return;
        wrefp->varp()->setBlkAndNba();
        ++m_nBlkAndNba;
    }

    // Note the targets of NBAs also written by blocking assignments in combinational, clocked or
    // unordered code, which may run while the NBAs are pending. Those only in init code, which
    // runs outside the eval loop, are safe, but are noted for Scheme::ShadowVarSynced, unless
    // in static initializers, which run before all initial blocks. Those in functions not called
    // from other code, e.g. DPI exports called only externally, are noted too.
    // Note in m_opaqueVtxps the code reaching functions with blocking writes of NBA targets.
    // V3Order does not see writes in functions, so would order only some of the writes of such
    // code. It gets no ordering edges, as before, as those for some writes may reorder others.
    void noteOpaque() {
        std::unordered_set<const AstVar*> vscpVarps;  // Variables with instances NBA targets
        for (const AstVarScope* const vscp : m_state.nbaVscps) vscpVarps.insert(vscp->varp());
        const auto writesTarget = [&](const AstNodeExpr* refp) {
            if (const AstVarRef* const vrefp = VN_CAST(refp, VarRef)) {
                return m_state.targetInfo.tryGet(vrefp->varScopep()) != nullptr
                       || m_state.targetInfo.tryGet(vrefp->varp()) != nullptr;
            }
            const AstMemberRef* const memberRefp = VN_AS(refp, MemberRef);
            return m_state.targetInfo.tryGet(memberRefp->varp()) != nullptr
                   || vscpVarps.count(memberRefp->varp());
        };
        std::vector<const V3GraphVertex*> workList;
        for (const V3GraphVertex& vtx : m_state.graph.vertices()) {
            const FuncVertex* const funcVtxp = vtx.cast<FuncVertex>();
            if (!funcVtxp) continue;
            for (const AstNodeExpr* const refp : funcVtxp->m_wrps) {
                if (!writesTarget(refp)) continue;
                m_opaqueVtxps.insert(funcVtxp);
                workList.push_back(funcVtxp);
                break;
            }
        }
        // Each call vertex is expanded once, as one may call many functions (as the one through
        // which context DPI imports call DPI exports)
        std::unordered_set<const V3GraphVertex*> callVtxps;
        while (!workList.empty()) {
            const V3GraphVertex* const calleep = workList.back();
            workList.pop_back();
            for (const V3GraphEdge& call2Callee : calleep->inEdges()) {
                if (!callVtxps.insert(call2Callee.fromp()).second) continue;
                for (const V3GraphEdge& caller2Call : call2Callee.fromp()->inEdges()) {
                    ++m_statOpaqueVisits;
                    const CodeVertex* const callerp = caller2Call.fromp()->as<CodeVertex>();
                    if (m_opaqueVtxps.insert(callerp).second) workList.push_back(callerp);
                }
            }
        }
    }

    void noteBlockingWrites() {
        // Need a map from AstVar to all TargetInfos associated with the corresponding AstVarScopes
        std::unordered_map<const AstVar*, std::vector<TargetInfo*>> var2TargetInfops;
        for (AstVarScope* const vscp : m_state.nbaVscps) {
            var2TargetInfops[vscp->varp()].push_back(&m_state.targetInfo(vscp));
        }
        for (const V3GraphVertex& vtx : m_state.graph.vertices()) {
            const CodeVertex* const vtxp = vtx.cast<CodeVertex>();
            if (!vtxp) continue;
            if (!vtxp->m_comb && !vtxp->m_clocked && !vtxp->m_unordered && !vtxp->m_reactive) {
                noteInitWrites(vtxp, var2TargetInfops);
                continue;
            }
            for (AstNodeExpr* const refp : vtxp->m_wrps) {
                if (const AstVarRef* const vrefp = VN_CAST(refp, VarRef)) {
                    noteBlockingWrite(m_state.targetInfo.tryGet(vrefp->varScopep()), vtxp, refp);
                    // It might be the instance of an AstVar that is updated via a MemberRef.
                    // Record unless no other process can legally write it by IEEE.
                    // The legality restriction is to avoid excessive warnings on common use cases
                    // where e.g. one interface instance is written directly, another through a
                    // virtual interface handle.
                    const ProcVertex* const procVtxp = vtxp->cast<ProcVertex>();
                    if (!procVtxp || !procVtxp->m_exclusive) {
                        noteBlockingWrite(m_state.targetInfo.tryGet(vrefp->varp()), vtxp, refp);
                    }
                } else if (const AstMemberRef* const memberRefp = VN_CAST(refp, MemberRef)) {
                    noteBlockingWrite(m_state.targetInfo.tryGet(memberRefp->varp()), vtxp, refp);
                    // The handle may select the variable of any instance
                    const auto it = var2TargetInfops.find(memberRefp->varp());
                    if (it == var2TargetInfops.end()) continue;
                    for (TargetInfo* const targetInfop : it->second) {
                        noteBlockingWrite(targetInfop, vtxp, refp);
                    }
                } else {
                    refp->v3fatalSrc("Unexpected write reference");
                }
            }
        }
    }

    // The blocking write references in combinational logic and in logic V3Active kept from being
    // combinational, in the order they were found, so in the order of those in combinational
    // logic were V3Active not to keep any
    static std::vector<AstNodeExpr*> reportBlkRefps(const TargetInfo& targetInfo) {
        std::vector<AstNodeExpr*> refps;
        auto keptIt = targetInfo.m_keptBlkRefps.begin();
        const auto keptEnd = targetInfo.m_keptBlkRefps.end();
        for (size_t i = 0; i <= targetInfo.m_combBlkRefps.size(); ++i) {
            for (; keptIt != keptEnd && keptIt->first == i; ++keptIt) {
                refps.push_back(keptIt->second);
            }
            if (i < targetInfo.m_combBlkRefps.size()) {
                refps.push_back(targetInfo.m_combBlkRefps[i]);
            }
        }
        return refps;
    }

    // Issue BLKANDNBLK error if it cannot be proven statically that the racy mixed blocking and
    // non-blocking assignments to a variable are to independent parts, as this cannot be
    // implemented safely.
    void checkMixedUsage(const AstNode* targetp) {
        const TargetInfo& targetInfo = m_state.targetInfo(targetp);

        // We only run this function on targets of NBAs, so there should be at least one...
        UASSERT_OBJ(!targetInfo.m_nbaRefps.empty(), targetp, "Did not record NBA write");

        // If the blocking assignments are in clocked or unordered logic, then we can safely
        // implement it (there is no race between clocked logic and post scheduled logic),
        // so need not error
        if (targetInfo.m_combBlkRefps.empty()) return;

        const AstVarScope* const vscp = VN_CAST(targetp, VarScope);
        const AstVar* const varp = vscp ? vscp->varp() : VN_AS(targetp, Var);
        const AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
        const AstUnpackArrayDType* const arrayp = VN_CAST(dtypep, UnpackArrayDType);

        // If not a packed variable or unpacked array, warn here as we can't prove independence
        if (!dtypep->isIntegralOrPacked() && !arrayp) {
            // Reported as it was before V3Active kept procedures from being combinational
            const AstNodeExpr* const blkRefp = targetInfo.m_keptBlkRefps.empty()
                                                   ? targetInfo.m_combBlkRefps.front()
                                                   : reportBlkRefps(targetInfo).front();
            const AstNodeExpr* const nbaRefp = targetInfo.m_nbaRefps.front();
            targetp->v3warn(
                BLKANDNBLK,
                "Unsupported: Blocking and non-blocking assignments to same non-packed variable: "
                    << varp->prettyNameQ() << '\n'
                    << targetp->warnContextPrimary() << '\n'
                    << blkRefp->warnOther() << "... Location of blocking assignment\n"
                    << blkRefp->warnContextSecondary() << '\n'
                    << nbaRefp->warnOther() << "... Location of nonblocking assignment\n"
                    << nbaRefp->warnContextSecondary());
            return;
        }

        struct Ref final {
            AstNodeExpr* m_refp;  // The reference
            int m_lo;  // Low end of the accessed range
            int m_hi;  // High end of the accessed range
        };

        // The ranges accessed by the given references
        const PartShape shape{varp};
        const auto toRefs = [&shape](const std::vector<AstNodeExpr*>& refps) {
            std::vector<Ref> refs;
            refs.reserve(refps.size());
            for (AstNodeExpr* const refp : refps) {
                const std::pair<int, int> range = partRange(refp, shape);
                refs.push_back({refp, range.first, range.second});
            }
            return refs;
        };
        std::vector<Ref> nbaRefs = toRefs(targetInfo.m_nbaRefps);  // Non-blocking writes

        // We need to error if we can't prove the written parts are independent

        // Sort refs by interval
        const auto lessThanRef = [](const Ref& a, const Ref& b) {
            if (a.m_lo != b.m_lo) return a.m_lo < b.m_lo;
            return a.m_hi < b.m_hi;
        };
        std::stable_sort(nbaRefs.begin(), nbaRefs.end(), lessThanRef);
        // The first overlapping blocking and non-blocking write, iterating both vectors, if any
        const auto findOverlap = [&](std::vector<Ref>& blkRefs) -> std::pair<Ref*, Ref*> {
            std::stable_sort(blkRefs.begin(), blkRefs.end(), lessThanRef);
            auto bIt = blkRefs.begin();
            auto nIt = nbaRefs.begin();
            while (bIt != blkRefs.end() && nIt != nbaRefs.end()) {
                if (lessThanRef(*bIt, *nIt)) {
                    if (nIt->m_lo <= bIt->m_hi) return {&*bIt, &*nIt};  // Stop on Overlap
                    ++bIt;
                } else {
                    if (bIt->m_lo <= nIt->m_hi) return {&*bIt, &*nIt};  // Stop on Overlap
                    ++nIt;
                }
            }
            return {nullptr, nullptr};
        };

        // Warn if a blocking write in combinational logic overlaps
        std::vector<Ref> blkRefs = toRefs(targetInfo.m_combBlkRefps);  // Blocking writes
        std::pair<Ref*, Ref*> overlap = findOverlap(blkRefs);
        if (overlap.first) {
            // Reported as it was before V3Active kept procedures from being combinational, which
            // keeps waivers of that applying: found again among the blocking writes in kept
            // logic too, if any
            if (!targetInfo.m_keptBlkRefps.empty()) {
                ++m_statKeptReportPasses;
                blkRefs = toRefs(reportBlkRefps(targetInfo));
                overlap = findOverlap(blkRefs);
                UASSERT_OBJ(overlap.first, targetp, "Overlap not found again");
            }
            const Ref& blkRef = *overlap.first;
            const Ref& nbaRef = *overlap.second;
            const char* const partsp = arrayp ? "elements" : "bits";
            const char* const objectp = arrayp ? "unpacked array" : "packed variable";
            targetp->v3warn(BLKANDNBLK, "Unsupported: Blocking and non-blocking assignments to "
                                        "potentially overlapping "
                                            << partsp << " of same " << objectp << ": "
                                            << varp->prettyNameQ() << '\n'
                                            << targetp->warnContextPrimary() << '\n'
                                            << blkRef.m_refp->warnOther()
                                            << "... Location of blocking assignment (" << partsp
                                            << " [" << blkRef.m_hi << ":" << blkRef.m_lo << "])\n"
                                            << blkRef.m_refp->warnContextSecondary() << '\n'
                                            << nbaRef.m_refp->warnOther()
                                            << "... Location of nonblocking assignment (" << partsp
                                            << " [" << nbaRef.m_hi << ":" << nbaRef.m_lo << "])\n"
                                            << nbaRef.m_refp->warnContextSecondary());
        }
    }

    // Whether full arrays fit within the number of NBA sites they replace. Divide the
    // remaining budget per dimension rather than multiplying dimensions, which can overflow.
    static bool flagArraysFit(const AstUnpackArrayDType* dtypep, uint32_t nNbas) {
        for (; dtypep; dtypep = VN_CAST(dtypep->subDTypep()->skipRefp(), UnpackArrayDType)) {
            nNbas /= dtypep->elementsConst();
        }
        return nNbas != 0;
    }

    // Whether one copy of the whole array has no more than a quad word per NBA site, so the
    // commit copying it after its updates costs about as much as the per-site flag clears of
    // the shared flag scheme. Strings have no fixed size, so their copies are not bounded.
    // Divide the budget per dimension rather than multiplying dimensions, which can overflow.
    static bool shadowCopyFits(const AstUnpackArrayDType* dtypep, uint32_t nNbas) {
        static constexpr uint64_t COPY_BYTES_PER_NBA = sizeof(uint64_t);
        if (dtypep->basicp()->isString()) return false;
        uint64_t budget = nNbas * COPY_BYTES_PER_NBA;
        const AstNodeDType* elemp = dtypep;
        while (const AstUnpackArrayDType* const arrayp = VN_CAST(elemp, UnpackArrayDType)) {
            budget /= arrayp->elementsConst();
            elemp = arrayp->subDTypep()->skipRefp();
        }
        return static_cast<uint64_t>(elemp->widthTotalBytes()) <= budget;
    }

    // Whether only the NBAs write 'varp' after its static initializers, so a shadow copy taken
    // in an initial block stays equal to it whenever no NBA is pending
    static bool onlyNbasWrite(const AstVar* const varp, const TargetInfo& targetInfo) {
        return !targetInfo.m_mixed && !targetInfo.m_initWritten && !varp->isSigPublic();
    }

    // Choose the NBA scheme used for the given variable.
    Scheme chooseScheme(const AstVarScope* vscp, const TargetInfo& targetInfo) {
        UASSERT_OBJ(targetInfo.m_scheme == Scheme::Undecided, vscp, "NBA scheme already decided");

        // NBAs outside clocked logic need to stay in program order, so use generic
        if (targetInfo.m_nonClocked) return Scheme::GenericGlobal;
        // NBAs to a variable also updated via a MemberRef use the global queue
        // to preserve program order
        if (m_state.targetInfo.tryGet(vscp->varp())) return Scheme::GenericGlobal;
        // Events fired by NBAs, also members of a struct, use generic, as the other schemes commit
        // values. They are rare and Generic means they need no special casing
        if (targetInfo.m_event) return Scheme::GenericLocal;

        const AstNodeDType* const dtypep = vscp->dtypep()->skipRefp();

        // Unpacked arrays, updated only element-wise have some more efficient schemes
        const AstUnpackArrayDType* const uaDTypep = VN_CAST(dtypep, UnpackArrayDType);
        if (uaDTypep && !targetInfo.m_whole) {
            // How many times a loop executes is not known, so must use a dynamic queue
            if (targetInfo.m_inLoop) return Scheme::GenericLocal;
            // Dense constant-index whole-element updates have no more array elements than
            // NBA sites. If nothing else writes the target, a shadow copy needs no flags, when
            // copying the array per trigger is cheap. Otherwise bound the number of model
            // members with arrays of flags and values. Sparse updates retain shared flags.
            if (uaDTypep->basicp()) {
                if (targetInfo.m_constElems && targetInfo.m_nNbas > 1
                    && flagArraysFit(uaDTypep, targetInfo.m_nNbas)) {
                    if (onlyNbasWrite(vscp->varp(), targetInfo)
                        && shadowCopyFits(uaDTypep, targetInfo.m_nNbas)) {
                        return Scheme::ShadowVarSynced;
                    }
                    return Scheme::FlagArray;
                }
                return Scheme::FlagShared;
            }
            // Finally use generic, which can handle any LHS expressions,
            // e.g. for arrays of structs updated member-wise
            return Scheme::GenericLocal;
        }

        // Other variables/unpacked arrays that are updated whole (array <= ...)
        if (targetInfo.m_mixed) {
            // When updated by both blocking and non-blocking assignments, those updates
            // must be ordered. For packed variables, the updates can be masked.
            if (dtypep->isIntegralOrPacked()) return Scheme::ShadowVarMasked;
            // Otherwise only the Generic scheme is safe to preserve program order
            return Scheme::GenericLocal;
        }

        // Variables only updated by non-blocking assignments use the simple
        // shadow variable scheme. This is by far the most common case.
        return Scheme::ShadowVar;
    }

    // STATE
    VDouble0 m_nBlkAndNba;  // Variables with blocking writes ordered before the NBA commit
    VDouble0 m_statOverlapQueries;  // Blocking writes checked for overlapping NBAs
    VDouble0 m_statOverlapSteps;  // NBA ranges examined checking those
    VDouble0 m_statKeptBlkRefs;  // Blocking write references noted in kept logic for reports
    VDouble0 m_statOpaqueVisits;  // Callers visited finding code reaching functions (noteOpaque)
    VDouble0 m_statKeptReportPasses;  // Overlaps found again among writes in kept logic too
    // The code each NBA write reference is in
    std::unordered_map<const AstNodeExpr*, const CodeVertex*> m_nbaRefVtxps;
    // Code reaching functions with blocking writes of NBA targets (see noteOpaque)
    std::unordered_set<const V3GraphVertex*> m_opaqueVtxps;
    // The NBA write ranges of each target clocked logic writes by blocking assignments
    std::unordered_map<const TargetInfo*, NbaRanges> m_nbaRanges;

    // CONSTRUCTORS
    explicit DelayedAnalysis(State& state)
        : DelayedBase{state} {
        // Analyze the call graph
        propagateNbas();
        propagateKind();

        // Note the targets of NBAs reactive logic may execute, which also need a Re-NBA commit
        for (const NBA& nba : m_state.nbas) {
            if (!nba.vtxp->m_reactive) continue;
            const AstMemberRef* const memberRefp = VN_CAST(nba.targetp, MemberRef);
            TargetInfo& targetInfo
                = memberRefp ? m_state.targetInfo(memberRefp->varp())
                             : m_state.targetInfo(VN_AS(nba.targetp, VarRef)->varScopep());
            targetInfo.m_reactive = true;
        }

        // Report unsupported NBAs
        reportNbasFromComb();

        // Record blocking writes that might race with NBAs in ordered code
        for (const auto& pair : m_state.nbaRefVtxps) m_nbaRefVtxps.emplace(pair);
        noteOpaque();
        noteBlockingWrites();

        // Report racy blocking writes
        for (AstVarScope* const vscp : m_state.nbaVscps) checkMixedUsage(vscp);
        for (AstVar* const varp : m_state.nbaVarps) checkMixedUsage(varp);

        // Choose the scheme for each variable
        // Targets updated via a MemberRef use the GenericGlobal scheme. This is the only one
        // that both respects program order and can capture arbitrary LHS expressions.
        for (AstVar* const varp : m_state.nbaVarps) {
            m_state.targetInfo(varp).mergeSensitivities();
            m_state.targetInfo(varp).m_scheme = Scheme::GenericGlobal;
        }
        // Targets updated directly via an AstVarRef have more choices
        for (AstVarScope* const vscp : m_state.nbaVscps) {
            TargetInfo& targetInfo = m_state.targetInfo(vscp);
            targetInfo.mergeSensitivities();
            targetInfo.m_scheme = chooseScheme(vscp, targetInfo);
        }
    }

public:
    ~DelayedAnalysis() {
        V3Stats::addStat("NBA, call graph propagation steps", m_statPropagationSteps);
        V3Stats::addStat("NBA, variables with blocking writes ordered before commit",
                         m_nBlkAndNba);
        V3Stats::addStat("NBA, overlap queries", m_statOverlapQueries);
        V3Stats::addStat("NBA, overlap search steps", m_statOverlapSteps);
        V3Stats::addStat("NBA, callers visited finding writes in functions", m_statOpaqueVisits);
        V3Stats::addStat("NBA, overlaps reported found again with kept writes",
                         m_statKeptReportPasses);
        V3Stats::addStat("NBA, blocking writes in kept logic noted for reports",
                         m_statKeptBlkRefs);
    }

    static void apply(State& state) { DelayedAnalysis{state}; }
};

//######################################################################
// Rewrite, converting the NBAs

class DelayedRewrite final : public VNDeleter, public DelayedBase {
    // STATE
    V3SharedTmps m_dlyTmps{"__Vdly", VVarType::BLOCKTEMP};  // Temporary variables
    AstNbaCommit* m_globalNbaCommitp = nullptr;  // Commit of the Scheme::GenericGlobal queue
    AstSenTree* m_globalNbaCommitSenTreep = nullptr;  // Sensitivities of m_globalNbaCommitp
    // The terms added to m_globalNbaCommitSenTreep, before merging them, only looked up
    std::unordered_set<VNRef<AstSenItem>> m_globalNbaCommitItems;
    bool m_globalNbaCommitAdded = false;  // Whether any sensitivity was added to it
    AstNbaCommit* m_reNbaCommitp = nullptr;  // Commit of the Re-NBA queue
    // Closure types, by the types of the values they capture
    std::map<std::vector<AstNodeDType*>, AstStructDType*> m_closureDTypeps;
    // Closure pools, by closure type and queue. Committing a queue releases its closures to their
    // pools, so a pool is only used with one queue, to be ordered by V3Order like that queue.
    std::map<std::pair<const AstStructDType*, const AstVarScope*>, AstVarScope*>
        m_closurePoolVscps;
    // Type of 'this' captured by closures, by class, so they can share closure types
    std::unordered_map<const AstClass*, AstClassRefDType*> m_thisDTypeps;
    size_t m_nClosureFuncs = 0;  // Number of closure functions, for unique names
    AstAssignDly* m_nextDlyp = nullptr;  // The nextp of the previous AstAssignDly
    AstVarScope* m_prevVscp = nullptr;  // The target of the previous AstAssignDly
    // Shared flag array types preserve temporary sharing between instances.
    std::map<const AstNodeDType*, AstNodeDType*> m_flagArrayDTypeps;
    // Commit each element once. Index tuples avoid overflow when flattening dimensions.
    std::set<std::pair<const AstVarScope*, std::vector<uint32_t>>> m_flagArrayElems;

    // STATE - Statistic tracking
    VDouble0 m_nSchemeShadowVar;  // Number of variables using Scheme::ShadowVar
    VDouble0 m_nSchemeShadowVarMasked;  // Number of variables using Scheme::ShadowVarMasked
    VDouble0 m_nSchemeShadowVarSynced;  // Number of variables using Scheme::ShadowVarSynced
    VDouble0 m_nSchemeFlagArray;  // Number of variables using Scheme::FlagArray
    VDouble0 m_nSchemeFlagShared;  // Number of variables using Scheme::FlagShared
    VDouble0 m_nSchemeGenericLocal;  // Number of variables using Scheme::GenericLocal
    VDouble0 m_nSchemeGenericGlobal;  // Number of variables using Scheme::GenericGlobal
    VDouble0 m_nSharedSetFlags;  // "Set" flags actually shared by Scheme::FlagShared variables
    VDouble0 m_nGlobalNbaCommitItems;  // Sensitivity terms of the global commit merged

    // METHODS

    // Return a statement enqueuing a closure to the queue 'queueVscp', to make the update
    // 'updatep'. The closure captures the values of the expressions 'captureps' in it at this
    // point (see 'captureVal'), which are replaced in the update with the members holding them.
    AstNbaEnqueue* newEnqueue(FileLine* flp, AstVarScope* queueVscp, AstNodeStmt* updatep,
                              const std::vector<AstNodeExpr*>& captureps) {
        AstTopScope* const topScopep = v3Global.rootp()->topScopep();
        AstScope* const scopep = topScopep->scopep();
        // The struct type of the closure, shared by closures capturing values of the same types
        AstStructDType* const dtypep = [&]() {
            std::vector<AstNodeDType*> memberDTypeps;
            for (AstNodeExpr* const exprp : captureps) {
                memberDTypeps.push_back(exprp->dtypep()->skipRefp());
            }
            AstStructDType*& dtypepr = m_closureDTypeps[memberDTypeps];
            if (dtypepr) return dtypepr;
            const std::string name
                = "__VnbaClosureType_" + std::to_string(m_closureDTypeps.size() - 1);
            dtypepr = new AstStructDType{flp, VSigning::NOSIGN};
            dtypepr->name(name);
            dtypepr->isClosure(true);
            dtypepr->classOrPackagep(scopep->modp());
            dtypepr->dtypep(dtypepr);
            dtypepr->widthForce(1, 1);  // Same as what V3Width does
            int index = 0;
            for (AstNodeDType* const memberDTypep : memberDTypeps) {
                const std::string memberName = "val" + std::to_string(index);
                dtypepr->addMembersp(
                    new AstMemberDType{flp, dtypepr, index++, memberName, memberDTypep});
            }
            v3Global.rootp()->typeTablep()->addTypesp(dtypepr);
            // Typedef needed for V3Emit to actually emit the struct
            scopep->modp()->addStmtsp(new AstTypedef{flp, name, dtypepr, false});
            return dtypepr;
        }();
        // The runtime allocator pool of closures of this type enqueued to this queue
        AstVarScope* const poolVscp = [&]() {
            AstVarScope*& vscpr = m_closurePoolVscps[{dtypep, queueVscp}];
            if (vscpr) return vscpr;
            AstClosurePoolDType* const poolDTypep = new AstClosurePoolDType{flp, dtypep};
            v3Global.rootp()->typeTablep()->addTypesp(poolDTypep);
            const std::string name
                = "__VnbaClosurePool_" + std::to_string(m_closurePoolVscps.size() - 1);
            vscpr = topScopep->createTemp(name, poolDTypep);
            vscpr->varp()->noReset(true);
            // Like for the queue, taking a closure from the pool is not a data dependency. Used
            // only with the queue, its uses are ordered and serialized like those of the queue.
            vscpr->varp()->setIgnoreSchedWrite();
            return vscpr;
        }();
        // The function doing the update, then returning the closure to the pool
        AstCFunc* const funcp = [&]() {
            const std::string name = "__VnbaClosureFunc_" + std::to_string(m_nClosureFuncs++);
            AstCFunc* const funcp = new AstCFunc{flp, name, scopep};
            funcp->isStatic(true);
            funcp->isLoose(true);
            funcp->argTypes(EmitCUtil::symClassVar());
            scopep->addBlocksp(funcp);
            return funcp;
        }();
        // The argument to the function is a reference to the closure
        AstVarScope* const argVscp = [&]() {
            AstVar* const varp = new AstVar{flp, VVarType::BLOCKTEMP, "__Vclosure", dtypep};
            varp->funcLocal(true);
            varp->direction(VDirection::REF);
            funcp->addArgsp(varp);
            AstVarScope* const vscp = new AstVarScope{flp, scopep, varp};
            scopep->addVarsp(vscp);
            return vscp;
        }();
        // The enqueue statement, setting the members to the captured values
        AstVarRef* const queueRefp = new AstVarRef{flp, queueVscp, VAccess::READWRITE};
        AstVarRef* const poolRefp = new AstVarRef{flp, poolVscp, VAccess::READWRITE};
        AstNbaEnqueue* const enqueuep = new AstNbaEnqueue{flp, queueRefp, poolRefp, funcp};
        AstMemberDType* memberp = dtypep->membersp();
        for (AstNodeExpr* const exprp : captureps) {
            AstVarRef* const argRefp = new AstVarRef{flp, argVscp, VAccess::READ};
            AstStructSel* const selp = new AstStructSel{flp, argRefp, memberp};
            exprp->replaceWith(selp);
            enqueuep->addArgsp(exprp);
            memberp = VN_AS(memberp->nextp(), MemberDType);
        }
        // The function makes the update, then returns the closure to the pool
        funcp->addStmtsp(updatep);
        funcp->addStmtsp([&]() {
            AstVarRef* const poolRefp = new AstVarRef{flp, poolVscp, VAccess::READWRITE};
            AstVarRef* const argRefp = new AstVarRef{flp, argVscp, VAccess::WRITE};
            AstCMethodHard* const releasep
                = new AstCMethodHard{flp, poolRefp, VCMethod::CLOSURE_POOL_RELEASE, argRefp};
            releasep->dtypeSetVoid();
            return releasep->makeStmt();
        }());
        return enqueuep;
    }

    // Given an expression 'exprp', return a new expression that always evaluates to the
    // value of the given expression at this point in the program and can be used in the
    // NBA commit block. That is:
    // - If given a constant, just return that constant.
    // - If capturing via a closure, add the expression to 'captureps', and return it, to be
    //   replaced with the member of the closure holding its value (see 'newEnqueue').
    // - Otherwise create a new temporary AstVarScope under the given 'scopep', with the given
    //   'name', assign the expression to it before 'insertp', and return a read reference to
    //   the new AstVarScope.
    AstNodeExpr* captureVal(AstScope* const scopep, AstNodeStmt* const insertp,
                            AstNodeExpr* const exprp, const std::string& name,
                            std::vector<AstNodeExpr*>* captureps = nullptr) {
        UASSERT_OBJ(!exprp->backp(), exprp, "Should have been unlinked");
        if (VN_IS(exprp, Const)) return exprp;
        // TODO: there are some const variables that could be simply referenced here
        if (captureps) {
            captureps->push_back(exprp);
            return exprp;
        }
        FileLine* const flp = exprp->fileline();
        AstVarScope* const tmpVscp = m_dlyTmps.make(flp, scopep, exprp->dtypep(), name);
        insertp->addHereThisAsNext(
            new AstAssign{flp, new AstVarRef{flp, tmpVscp, VAccess::WRITE}, exprp});
        return new AstVarRef{flp, tmpVscp, VAccess::READ};
    };

    // Similar to 'captureVal', but captures an LValue expression. That is, the returned
    // expression will reference the same location as the input expression at this point
    // in the program and can be used in the NBA commit block.
    AstNodeExpr* captureLhs(AstScope* const scopep, AstNodeStmt* const insertp,
                            AstNodeExpr* const lhsp, const std::string& baseName,
                            std::vector<AstNodeExpr*>* captureps = nullptr) {
        UASSERT_OBJ(!lhsp->backp(), lhsp, "Should have been unlinked");
        // Capture the indices of the selects, down to the target, through the same forms as
        // 'targetRefp'. If a handle selects the instance the target is a member of, capture the
        // handle instead, as it is only read, to select the target when the NBA is executed
        // (IEEE 1800-2023 10.4.2).
        size_t nIndices = 0;  // For unique names
        const auto capture = [&](AstNodeExpr* exprp, const std::string& prefix) {
            if (exprp->backp()) exprp->unlinkFrBack();
            return captureVal(scopep, insertp, exprp,
                              prefix + std::to_string(nIndices++) + baseName, captureps);
        };
        AstNodeExpr* nodep = lhsp;
        while (!VN_IS(nodep, VarRef)) {
            if (AstMemberRef* const memberRefp = VN_CAST(nodep, MemberRef)) {
                V3LinkLValue::linkLValueSet(memberRefp->fromp(), VAccess::READ);
                memberRefp->fromp(capture(memberRefp->fromp(), "Handle"));
                return lhsp;
            } else if (AstSel* const selp = VN_CAST(nodep, Sel)) {
                selp->lsbp(capture(selp->lsbp(), "Lsb"));
                nodep = selp->fromp();
            } else if (AstNodeSel* const selp = VN_CAST(nodep, NodeSel)) {
                selp->bitp(capture(selp->bitp(), "Dim"));
                nodep = selp->fromp();
            } else if (const AstStructSel* const selp = VN_CAST(nodep, StructSel)) {
                nodep = selp->fromp();
            } else if (const AstCMethodHard* const callp = VN_CAST(nodep, CMethodHard)) {
                // Slice of an unpacked array, bounds are constant so nothing to capture
                nodep = callp->fromp();
            } else {
                nodep->v3fatalSrc("Unexpected LHS expression of NBA");
            }
        }

        // The function of a closure is not a method, so it needs to capture 'this'
        // for class member references.
        if (!captureps) return lhsp;
        AstVarRef* const refp = VN_AS(nodep, VarRef);
        AstClass* const classp = VN_CAST(refp->varScopep()->scopep()->modp(), Class);
        if (!classp) return lhsp;

        FileLine* const flp = refp->fileline();
        AstClassRefDType*& dtypepr = m_thisDTypeps[classp];
        if (!dtypepr) {
            dtypepr = new AstClassRefDType{flp, classp, nullptr};
            v3Global.rootp()->typeTablep()->addTypesp(dtypepr);
        }
        AstNodeExpr* const thisp = capture(new AstThisRef{flp, dtypepr}, "This");
        AstMemberRef* const memberRefp = new AstMemberRef{flp, thisp, refp->varp()};
        memberRefp->access(refp->access());
        pushDeletep(refp);
        if (refp == lhsp) return memberRefp;
        refp->replaceWith(memberRefp);
        return lhsp;
    }

    // Return the commit of the global Scheme::GenericGlobal queue, creating it on first use
    AstNbaCommit* getGlobalNbaCommit() {
        if (m_globalNbaCommitp) return m_globalNbaCommitp;
        AstTopScope* const topScopep = v3Global.rootp()->topScopep();
        FileLine* const flp = topScopep->fileline();
        // Create the queue
        AstBasicDType* const dtypep = v3Global.rootp()->typeTablep()->findBasicDType(
            flp, VBasicDTypeKwd::NBA_GENERIC_QUEUE);
        AstVarScope* const queueVscp = topScopep->createTemp("__VNbaGlobalQueue", dtypep);
        v3Global.rootp()->nbaQueuep(queueVscp);
        // Enqueuing an update must not put the logic in the 'act' region, as it would for feeding
        // the trigger of the commit below. V3OrderGraphBuilder still orders the commit after it.
        queueVscp->varp()->setIgnoreSchedWrite();
        // Create the AstActive for the commit, explicitly triggered when an update is pending
        // during the trigger test (e.g. enqueue while in 'act'). Lowering specific NBAs in
        // clocked logic will also add the sensitivities of those blocks.
        AstCMethodHard* const triggerp
            = new AstCMethodHard{flp, new AstVarRef{flp, queueVscp, VAccess::READ},
                                 VCMethod::NBA_GENERIC_QUEUE_COMMIT_TRIGGER};
        triggerp->dtypeSetBit();
        m_globalNbaCommitSenTreep
            = new AstSenTree{flp, new AstSenItem{flp, VEdgeType::ET_TRUE, triggerp}};
        AstActive* const activep = new AstActive{flp, "nba-enqueued", m_globalNbaCommitSenTreep};
        activep->senTreeStorep(m_globalNbaCommitSenTreep);
        topScopep->scopep()->addBlocksp(activep);
        // Add 'Post' scheduled process for the commit
        AstAlwaysPost* const postp = new AstAlwaysPost{flp};
        activep->addProcsp(postp);
        m_globalNbaCommitp
            = new AstNbaCommit{flp, new AstVarRef{flp, queueVscp, VAccess::READWRITE}};
        postp->addStmtsp(m_globalNbaCommitp);
        return m_globalNbaCommitp;
    }
    // Return the commit of the global queue of Re-NBAs, the NBAs executed in the reactive region
    // set (IEEE 1800-2023 4.4.2.8), creating it on first use. V3Sched schedules it as reactive
    // logic, committing the Re-NBAs once the Reactive and Re-Inactive regions are empty.
    AstNbaCommit* getReNbaCommit() {
        if (m_reNbaCommitp) return m_reNbaCommitp;
        AstTopScope* const topScopep = v3Global.rootp()->topScopep();
        FileLine* const flp = topScopep->fileline();
        AstBasicDType* const dtypep = v3Global.rootp()->typeTablep()->findBasicDType(
            flp, VBasicDTypeKwd::NBA_GENERIC_QUEUE);
        AstVarScope* const queueVscp = topScopep->createTemp("__VReNbaGlobalQueue", dtypep);
        v3Global.rootp()->reNbaQueuep(queueVscp);
        queueVscp->varp()->setIgnoreSchedWrite();  // As for the NBA queue
        AstCMethodHard* const triggerp
            = new AstCMethodHard{flp, new AstVarRef{flp, queueVscp, VAccess::READ},
                                 VCMethod::NBA_GENERIC_QUEUE_COMMIT_TRIGGER};
        triggerp->dtypeSetBit();
        AstSenTree* const senTreep
            = new AstSenTree{flp, new AstSenItem{flp, VEdgeType::ET_TRUE, triggerp}};
        AstActive* const activep = new AstActive{flp, "re-nba-enqueued", senTreep};
        activep->senTreeStorep(senTreep);
        topScopep->scopep()->addBlocksp(activep);
        AstAlwaysPost* const postp = new AstAlwaysPost{flp};
        activep->addProcsp(postp);
        m_reNbaCommitp = new AstNbaCommit{flp, new AstVarRef{flp, queueVscp, VAccess::READWRITE}};
        postp->addStmtsp(m_reNbaCommitp);
        return m_reNbaCommitp;
    }
    // Return the flag V3Sched sets while running reactive logic, creating it on first use,
    // unless V3Timing did
    AstVarScope* getInReactive() {
        AstNetlist* const netlistp = v3Global.rootp();
        if (!netlistp->inReactivep()) {
            netlistp->inReactivep(netlistp->topScopep()->createTemp("__VinReactive", 1));
        }
        return netlistp->inReactivep();
    }
    // Add the variables updated by the NBAs to 'targetp' to those 'commitp' updates
    void addCommitTargets(AstNbaCommit* commitp, AstNode* targetp) {
        if (AstVarScope* const vscp = VN_CAST(targetp, VarScope)) {
            commitp->addTargetsp(new AstVarRef{vscp->fileline(), vscp, VAccess::WRITE});
            return;
        }
        // A MemberRef via a virtual interface may select any instance of that interface
        for (AstVarScope* const vscp : m_state.ifaceVscps[VN_AS(targetp, Var)]) {
            // Avoid adding it twice if the instance is also the target of an explicit NBA,
            // which adds it to the commits of its own NBAs
            const TargetInfo* const infop = m_state.targetInfo.tryGet(vscp);
            if (infop && (commitp != m_reNbaCommitp || infop->m_reactive)) continue;
            commitp->addTargetsp(new AstVarRef{vscp->fileline(), vscp, VAccess::WRITE});
        }
    }

    // Add the sensitivities to the global NBA commit, once each. They are merged once all are
    // added (see mergeGlobalNbaCommitSensitivities), as merging them on each addition, sorting
    // all added so far, would be quadratic in the number of variables using the global queue.
    void addGlobalNbaCommitSensitivity(const AstSenTree* senTreep) {
        getGlobalNbaCommit();  // Creates m_globalNbaCommitSenTreep
        for (AstSenItem* itemp = senTreep->sensesp(); itemp;
             itemp = VN_AS(itemp->nextp(), SenItem)) {
            // Each identical term is added once, as merging would remove the copies
            if (m_globalNbaCommitItems.count(*itemp)) continue;
            AstSenItem* const clonep = itemp->cloneTree(false);
            m_globalNbaCommitSenTreep->addSensesp(clonep);
            m_globalNbaCommitItems.emplace(*clonep);
        }
        m_globalNbaCommitAdded = true;
    }
    // Merge the sensitivities added to the global NBA commit
    void mergeGlobalNbaCommitSensitivities() {
        if (!m_globalNbaCommitAdded) return;
        m_globalNbaCommitItems.clear();
        size_t items = 0;
        for (const AstSenItem* itemp = m_globalNbaCommitSenTreep->sensesp(); itemp;
             itemp = VN_AS(itemp->nextp(), SenItem)) {
            ++items;
        }
        m_nGlobalNbaCommitItems += items;
        // Remove duplicates. Merging 'posedge x' and 'negedge x' next to 'edge x' makes a copy
        // of 'edge x', which a second merge removes.
        V3Const::constifyExpensiveEdit(m_globalNbaCommitSenTreep);
        V3Const::constifyExpensiveEdit(m_globalNbaCommitSenTreep);
    }

    // Scheme::ShadowVar and Scheme::ShadowVarSynced
    void prepareSchemeShadowVar(AstVarScope* vscp, TargetInfo& targetInfo) {
        const bool synced = targetInfo.m_scheme == Scheme::ShadowVarSynced;
        UASSERT_OBJ(synced || targetInfo.m_scheme == Scheme::ShadowVar, vscp,
                    "Inconsistent NBA scheme");
        FileLine* const flp = vscp->fileline();
        AstScope* const scopep = vscp->scopep();
        // Create the shadow variable
        const std::string name = "_" + vscp->varp()->shortName();
        AstVarScope* const shadowVscp = m_dlyTmps.make(flp, scopep, vscp->dtypep(), name);
        targetInfo.shadowVariableKit().vscp = shadowVscp;
        // Create the AstActive for the Post logic, and the Pre logic of Scheme::ShadowVar
        AstActive* const activep = new AstActive{flp, "", targetInfo.senTreep()};
        activep->senTreeStorep(targetInfo.senTreep());
        scopep->addBlocksp(activep);
        // The 'shadowVariable = originalVariable' assignment
        AstAssign* const copyp = new AstAssign{flp, new AstVarRef{flp, shadowVscp, VAccess::WRITE},
                                               new AstVarRef{flp, vscp, VAccess::READ}};
        if (synced) {
            // Copy once, after the static initializers
            AstActive* const initActivep
                = new AstActive{flp, "nba-shadow-init",
                                new AstSenTree{flp, new AstSenItem{flp, AstSenItem::Initial{}}}};
            initActivep->senTreeStorep(initActivep->sentreep());
            scopep->addBlocksp(initActivep);
            initActivep->addProcsp(new AstInitial{flp, copyp});
        } else {
            // Mark both for V3LifePost, which needs the complete 'Pre' write synced shadows lack
            vscp->optimizeLifePost(true);
            shadowVscp->optimizeLifePost(true);
            // Copy 'Pre' scheduled
            AstAlwaysPre* const prep = new AstAlwaysPre{flp};
            activep->addProcsp(prep);
            prep->addStmtsp(copyp);
        }
        // Add 'Post' scheduled 'originalVariable = shadowVariable' assignment
        AstAlwaysPost* const postp = new AstAlwaysPost{flp};
        activep->addProcsp(postp);
        postp->addStmtsp(new AstAssign{flp, new AstVarRef{flp, vscp, VAccess::WRITE},
                                       new AstVarRef{flp, shadowVscp, VAccess::READ}});
    }
    void convertSchemeShadowVar(const NBA& nba, TargetInfo& targetInfo) {
        AstAssignDly* const nodep = VN_AS(nba.nodep, AssignDly);
        AstVarScope* const vscp = VN_AS(nba.targetp, VarRef)->varScopep();
        UASSERT_OBJ(targetInfo.m_scheme == Scheme::ShadowVar
                        || targetInfo.m_scheme == Scheme::ShadowVarSynced,
                    vscp, "Inconsistent NBA scheme");
        AstVarScope* const shadowVscp = targetInfo.shadowVariableKit().vscp;

        // Replace the write ref on the LHS with the shadow variable
        nodep->lhsp()->foreach([&](AstVarRef* const refp) {
            if (!refp->access().isWriteOnly()) return;
            UASSERT_OBJ(refp->varScopep() == vscp, nodep, "NBA not setting expected variable");
            refp->varScopep(shadowVscp);
            refp->varp(shadowVscp->varp());
        });
    }

    // Scheme::ShadowVarMasked
    void prepareSchemeShadowVarMasked(AstVarScope* vscp, TargetInfo& targetInfo) {
        UASSERT_OBJ(targetInfo.m_scheme == Scheme::ShadowVarMasked, vscp,
                    "Inconsistent NBA scheme");
        FileLine* const flp = vscp->fileline();
        AstScope* const scopep = vscp->scopep();
        // Create the shadow variable
        const std::string shadowName = "_" + vscp->varp()->shortName();
        AstVarScope* const shadowVscp = m_dlyTmps.make(flp, scopep, vscp->dtypep(), shadowName);
        targetInfo.shadowVarMaskedKit().vscp = shadowVscp;
        // Create the mask variable
        const std::string maskName = "Mask__" + vscp->varp()->shortName();
        AstVarScope* const maskVscp = m_dlyTmps.make(flp, scopep, vscp->dtypep(), maskName);
        maskVscp->varp()->setIgnorePostWrite();
        targetInfo.shadowVarMaskedKit().maskp = maskVscp;
        // Create the AstActive for the Post logic
        AstActive* const activep = new AstActive{flp, "", targetInfo.senTreep()};
        activep->senTreeStorep(targetInfo.senTreep());
        scopep->addBlocksp(activep);
        // Add 'Post' scheduled process for the commit and mask clear
        AstAlwaysPost* const postp = new AstAlwaysPost{flp};
        activep->addProcsp(postp);
        // Add the commit - vscp = (shadowVscp & maskVscp) | (vscp & ~maskVscp);
        postp->addStmtsp(new AstAssign{
            flp, new AstVarRef{flp, vscp, VAccess::WRITE},
            new AstOr{flp,
                      new AstAnd{flp, new AstVarRef{flp, shadowVscp, VAccess::READ},
                                 new AstVarRef{flp, maskVscp, VAccess::READ}},
                      new AstAnd{flp, new AstVarRef{flp, vscp, VAccess::READ},
                                 new AstNot{flp, new AstVarRef{flp, maskVscp, VAccess::READ}}}}});
        vscp->varp()->setIgnorePostRead();
        // Clear the mask - maskVscp = '0;
        postp->addStmtsp(
            new AstAssign{flp, new AstVarRef{flp, maskVscp, VAccess::WRITE},
                          new AstConst{flp, AstConst::WidthedValue{}, maskVscp->width(), 0}});
    }
    void convertSchemeShadowVarMasked(const NBA& nba, TargetInfo& targetInfo) {
        AstAssignDly* const nodep = VN_AS(nba.nodep, AssignDly);
        AstVarScope* const vscp = VN_AS(nba.targetp, VarRef)->varScopep();
        UASSERT_OBJ(targetInfo.m_scheme == Scheme::ShadowVarMasked, vscp,
                    "Inconsistent NBA scheme");
        AstVarScope* const shadowVscp = targetInfo.shadowVarMaskedKit().vscp;
        AstVarScope* const maskVscp = targetInfo.shadowVarMaskedKit().maskp;

        AstNodeExpr* lhsClonep = nodep->lhsp()->cloneTree(false);

        // Replace the write ref on the LHS with the shadow variable
        nodep->lhsp()->foreach([&](AstVarRef* const refp) {
            if (!refp->access().isWriteOnly()) return;
            UASSERT_OBJ(refp->varScopep() == vscp, nodep, "NBA not setting expected variable");
            refp->varScopep(shadowVscp);
            refp->varp(shadowVscp->varp());
        });
        // Set the same bits in the mask to 1
        lhsClonep->foreach([&](AstVarRef* const refp) {
            if (!refp->access().isWriteOnly()) return;
            UASSERT_OBJ(refp->varScopep() == vscp, nodep, "NBA not setting expected variable");
            refp->varScopep(maskVscp);
            refp->varp(maskVscp->varp());
        });
        FileLine* const flp = nodep->fileline();
        AstConst* const onesp = new AstConst{flp, AstConst::DTyped{}, lhsClonep->dtypep()};
        onesp->num().setAllBits1();
        nodep->addNextHere(new AstAssign{flp, lhsClonep, onesp});
    }

    // Scheme::FlagArray
    // Return an unpacked array of bits with the same dimensions as 'dtypep'.
    AstNodeDType* flagArrayDType(AstUnpackArrayDType* dtypep) {
        AstNodeDType*& resultpr = m_flagArrayDTypeps[dtypep];
        if (!resultpr) {
            AstUnpackArrayDType* const subp
                = VN_CAST(dtypep->subDTypep()->skipRefp(), UnpackArrayDType);
            AstNodeDType* const elemp
                = subp ? flagArrayDType(subp) : dtypep->findBitDType(1, 1, VSigning::UNSIGNED);
            resultpr = new AstUnpackArrayDType{dtypep->fileline(), elemp,
                                               dtypep->rangep()->cloneTree(false)};
            v3Global.rootp()->typeTablep()->addTypesp(resultpr);
        }
        return resultpr;
    }
    // Return the element of 'arrayp' at the constant indices of 'selp'. Indices are already
    // normalized by V3Width, so copying the original dimensions and selectors preserves bounds.
    static AstNodeExpr* sameElement(const AstNodeExpr* selp, AstVarScope* arrayp, VAccess access) {
        FileLine* const flp = selp->fileline();
        if (const AstArraySel* const aselp = VN_CAST(selp, ArraySel)) {
            return new AstArraySel{flp, sameElement(aselp->fromp(), arrayp, access),
                                   aselp->bitp()->cloneTree(false)};
        }
        UASSERT_OBJ(VN_IS(selp, VarRef), selp, "Expected constant-index whole element");
        return new AstVarRef{flp, arrayp, access};
    }
    void prepareSchemeFlagArray(AstVarScope* vscp, TargetInfo& targetInfo) {
        UASSERT_OBJ(targetInfo.m_scheme == Scheme::FlagArray, vscp, "Inconsistent NBA scheme");
        FileLine* const flp = vscp->fileline();
        AstScope* const scopep = vscp->scopep();
        const std::string baseName = "__" + vscp->varp()->shortName();
        AstUnpackArrayDType* const dtypep = VN_AS(vscp->dtypep()->skipRefp(), UnpackArrayDType);
        AstVarScope* const flagsp
            = m_dlyTmps.make(flp, scopep, flagArrayDType(dtypep), "Set" + baseName);
        // BLOCKTEMP flags are zero-initialized even with --x-initial unique. The post clear
        // must not feed combinational scheduling; V3Order still records the raw MT accesses.
        flagsp->varp()->setIgnorePostWrite();
        targetInfo.flagArrayKit().flagsp = flagsp;
        targetInfo.flagArrayKit().valuesp
            = m_dlyTmps.make(flp, scopep, vscp->dtypep(), "Val" + baseName);
        AstActive* const activep = new AstActive{flp, "nba-flag-array", targetInfo.senTreep()};
        activep->senTreeStorep(targetInfo.senTreep());
        scopep->addBlocksp(activep);
        AstAlwaysPost* const postp = new AstAlwaysPost{flp};
        activep->addProcsp(postp);
        targetInfo.flagArrayKit().postp = postp;
    }
    void convertSchemeFlagArray(const NBA& nba, TargetInfo& targetInfo) {
        AstAssignDly* nodep = VN_AS(nba.nodep, AssignDly);
        AstVarScope* const vscp = VN_AS(nba.targetp, VarRef)->varScopep();
        UASSERT_OBJ(targetInfo.m_scheme == Scheme::FlagArray, vscp, "Inconsistent NBA scheme");
        FileLine* const flp = nodep->fileline();
        AstVarScope* const flagsp = targetInfo.flagArrayKit().flagsp;
        AstVarScope* const valuesp = targetInfo.flagArrayKit().valuesp;
        AstNodeExpr* const lhsp = nodep->lhsp()->unlinkFrBack();
        // Evaluate the RHS once at the original NBA. Later writes to the same element replace
        // the captured value in execution order; all indices are constant.
        nodep->addHereThisAsNext(new AstAssign{flp, sameElement(lhsp, valuesp, VAccess::WRITE),
                                               nodep->rhsp()->unlinkFrBack()});
        nodep->addHereThisAsNext(new AstAssign{flp, sameElement(lhsp, flagsp, VAccess::WRITE),
                                               new AstConst{flp, AstConst::BitTrue{}}});
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
        std::vector<uint32_t> indices;
        for (const AstArraySel* selp = VN_CAST(lhsp, ArraySel); selp;
             selp = VN_CAST(selp->fromp(), ArraySel)) {
            indices.push_back(VN_AS(selp->bitp(), Const)->toUInt());
        }
        if (!m_flagArrayElems.emplace(vscp, indices).second) {
            VL_DO_DANGLING(pushDeletep(lhsp), lhsp);
            return;
        }
        // Commit and clear once per element, so disabled writes leave the target untouched.
        AstIf* const ifp = new AstIf{flp, sameElement(lhsp, flagsp, VAccess::READ)};
        ifp->addThensp(new AstAssign{flp, sameElement(lhsp, flagsp, VAccess::WRITE),
                                     new AstConst{flp, AstConst::BitFalse{}}});
        ifp->addThensp(new AstAssign{flp, lhsp, sameElement(lhsp, valuesp, VAccess::READ)});
        targetInfo.flagArrayKit().postp->addStmtsp(ifp);
    }

    // Scheme::FlagShared
    void prepareSchemeFlagShared(AstVarScope* vscp, TargetInfo& targetInfo) {
        UASSERT_OBJ(targetInfo.m_scheme == Scheme::FlagShared, vscp, "Inconsistent NBA scheme");
        FileLine* const flp = vscp->fileline();
        AstScope* const scopep = vscp->scopep();
        // Create the AstActive for the Pre/Post logic
        AstActive* const activep = new AstActive{flp, "", targetInfo.senTreep()};
        activep->senTreeStorep(targetInfo.senTreep());
        scopep->addBlocksp(activep);
        targetInfo.flagSharedKit().activep = activep;
        // Add 'Post' scheduled process to be populated later
        AstAlwaysPost* const postp = new AstAlwaysPost{flp};
        activep->addProcsp(postp);
        targetInfo.flagSharedKit().postp = postp;
        // Initialize
        targetInfo.flagSharedKit().commitFlagp = nullptr;
        targetInfo.flagSharedKit().commitIfp = nullptr;
    }
    void convertSchemeFlagShared(const NBA& nba, TargetInfo& targetInfo) {
        AstAssignDly* nodep = VN_AS(nba.nodep, AssignDly);
        AstScope* const scopep = nba.scopep;
        AstVarScope* const vscp = VN_AS(nba.targetp, VarRef)->varScopep();
        UASSERT_OBJ(targetInfo.m_scheme == Scheme::FlagShared, vscp, "Inconsistent NBA scheme");
        FileLine* const flp = vscp->fileline();

        // Base name suffix for signals constructed below
        const std::string baseName = "__" + vscp->varp()->shortName();

        // Unlink and capture the RHS value
        AstNodeExpr* const capturedRhsp
            = captureVal(scopep, nodep, nodep->rhsp()->unlinkFrBack(), "Val" + baseName);

        // Unlink and capture the LHS reference
        AstNodeExpr* const capturedLhsp
            = captureLhs(scopep, nodep, nodep->lhsp()->unlinkFrBack(), baseName);

        // Is this NBA adjacent after the previously processed NBA?
        const bool consecutive = nodep == m_nextDlyp;
        m_nextDlyp = VN_CAST(nodep->nextp(), AssignDly);

        TargetInfo* const prevTargetInfop
            = consecutive ? &m_state.targetInfo(m_prevVscp) : nullptr;

        // We can reuse the flag of the previous assignment if:
        const bool reuseTheFlag =
            // Consecutive NBAs
            consecutive
            // ... that use the same scheme
            && prevTargetInfop->m_scheme == Scheme::FlagShared
            // ... and are in the same scope as the target variable
            && scopep == vscp->scopep()
            // ... and share the same overall update domain
            && prevTargetInfop->senTreep()->sameTree(targetInfo.senTreep());

        if (!reuseTheFlag) {
            // Create new flag
            AstVarScope* const flagVscp = m_dlyTmps.make(flp, scopep, 1, "Set" + baseName);
            // Set the flag at the original NBA
            nodep->addHereThisAsNext(  //
                new AstAssign{flp, new AstVarRef{flp, flagVscp, VAccess::WRITE},
                              new AstConst{flp, AstConst::BitTrue{}}});
            // Add the 'Pre' scheduled reset for the flag
            AstAlwaysPre* const prep = new AstAlwaysPre{flp};
            targetInfo.flagSharedKit().activep->addProcsp(prep);
            prep->addStmtsp(new AstAssign{flp, new AstVarRef{flp, flagVscp, VAccess::WRITE},
                                          new AstConst{flp, AstConst::BitFalse{}}});
            // Add the 'Post' scheduled commit
            AstIf* const ifp = new AstIf{flp, new AstVarRef{flp, flagVscp, VAccess::READ}};
            targetInfo.flagSharedKit().postp->addStmtsp(ifp);
            targetInfo.flagSharedKit().commitFlagp = flagVscp;
            targetInfo.flagSharedKit().commitIfp = ifp;
        } else {
            if (vscp != m_prevVscp) {
                // Different variable, ensure the commit block exists for this variable,
                // can reuse existing one with the same flag, otherwise create a new one.
                AstVarScope* const flagVscp = prevTargetInfop->flagSharedKit().commitFlagp;
                UASSERT_OBJ(flagVscp, nodep, "Commit flag of previous assignment should exist");
                if (targetInfo.flagSharedKit().commitFlagp != flagVscp) {
                    AstIf* const ifp = new AstIf{flp, new AstVarRef{flp, flagVscp, VAccess::READ}};
                    targetInfo.flagSharedKit().postp->addStmtsp(ifp);
                    targetInfo.flagSharedKit().commitFlagp = flagVscp;
                    targetInfo.flagSharedKit().commitIfp = ifp;
                }
            } else {
                // Same variable, reuse the commit block of the previous assignment
                targetInfo.flagSharedKit().commitFlagp
                    = prevTargetInfop->flagSharedKit().commitFlagp;
                targetInfo.flagSharedKit().commitIfp = prevTargetInfop->flagSharedKit().commitIfp;
            }
            ++m_nSharedSetFlags;
        }
        // Commit the captured value to the captured destination
        targetInfo.flagSharedKit().commitIfp->addThensp(
            new AstAssign{flp, capturedLhsp, capturedRhsp});

        // Remember the variable for the next NBA
        m_prevVscp = vscp;

        // Delete original NBA
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
    }

    // Scheme::GenericLocal
    void prepareSchemeGenericLocal(AstVarScope* vscp, TargetInfo& targetInfo) {
        UASSERT_OBJ(targetInfo.m_scheme == Scheme::GenericLocal, vscp, "Inconsistent NBA scheme");
        FileLine* const flp = vscp->fileline();
        AstScope* const scopep = vscp->scopep();
        // Create the queue
        AstBasicDType* const dtypep = v3Global.rootp()->typeTablep()->findBasicDType(
            flp, VBasicDTypeKwd::NBA_GENERIC_QUEUE);
        const std::string name = "NbaLocalQueue__" + vscp->varp()->shortName();
        AstVarScope* const queueVscp = m_dlyTmps.make(flp, scopep, dtypep, name);
        // Enqueuing is not a data dependency, V3OrderGraphBuilder orders the commit after it
        queueVscp->varp()->setIgnoreSchedWrite();
        targetInfo.genericKit().queueVscp = queueVscp;
        // Create the AstActive for the Post logic
        AstActive* const activep = new AstActive{flp, "", targetInfo.senTreep()};
        activep->senTreeStorep(targetInfo.senTreep());
        scopep->addBlocksp(activep);
        // Add 'Post' scheduled process for the commit
        AstAlwaysPost* const postp = new AstAlwaysPost{flp};
        activep->addProcsp(postp);
        AstNbaCommit* const commitp
            = new AstNbaCommit{flp, new AstVarRef{flp, queueVscp, VAccess::READWRITE}};
        postp->addStmtsp(commitp);
        // Record updated variable
        commitp->addTargetsp(new AstVarRef{flp, vscp, VAccess::WRITE});
    }

    // Scheme::GenericGlobal
    void prepareSchemeGenericGlobal(AstNode* targetp, TargetInfo& targetInfo) {
        UASSERT_OBJ(targetInfo.m_scheme == Scheme::GenericGlobal, targetp,
                    "Inconsistent NBA scheme");
        AstNbaCommit* const commitp = getGlobalNbaCommit();
        // Use the global queue when converting
        targetInfo.genericKit().queueVscp = commitp->queuep()->varScopep();
        // Record additional sensitivities
        if (const AstSenTree* const senTreep = targetInfo.senTreep()) {
            addGlobalNbaCommitSensitivity(senTreep);
        }
        // Record updated variable
        addCommitTargets(commitp, targetp);
        if (targetInfo.m_reactive) addCommitTargets(getReNbaCommit(), targetp);
    }

    // Return a statement enqueuing a closure making the update of the NBA 'nodep' to
    // 'queueVscp', taking the operands of 'nodep'
    AstNbaEnqueue* newNbaEnqueue(AstNodeStmt* nodep, AstScope* scopep, AstVarScope* queueVscp) {
        FileLine* const flp = nodep->fileline();

        // The update, and the values it needs, to be captured in the closure
        std::vector<AstNodeExpr*> captureps;
        AstNodeStmt* updatep;
        if (AstFireEvent* const firep = VN_CAST(nodep, FireEvent)) {
            UASSERT_OBJ(firep->isDelayed(), firep, "Blocking fire event should not be recorded");
            // Unlink and capture the event reference
            AstNodeExpr* const capturedp
                = captureLhs(scopep, nodep, firep->operandp()->unlinkFrBack(), "", &captureps);
            updatep = new AstFireEvent{flp, capturedp, false};
        } else {
            AstAssignDly* const assignp = VN_AS(nodep, AssignDly);
            // Unlink and capture the RHS value
            AstNodeExpr* const capturedRhsp
                = captureVal(scopep, nodep, assignp->rhsp()->unlinkFrBack(), "", &captureps);
            // Unlink and capture the LHS reference
            AstNodeExpr* const capturedLhsp
                = captureLhs(scopep, nodep, assignp->lhsp()->unlinkFrBack(), "", &captureps);
            updatep = new AstAssign{flp, capturedLhsp, capturedRhsp};
        }
        return newEnqueue(flp, queueVscp, updatep, captureps);
    }
    // Scheme::GenericLocal/Scheme::GenericGlobal
    void convertSchemeGeneric(const NBA& nba, TargetInfo& targetInfo) {
        AstNodeStmt* const nodep = nba.nodep;
        AstVarScope* const queueVscp = targetInfo.genericKit().queueVscp;
        AstNodeStmt* newp;
        if (!nba.vtxp->m_reactive) {
            newp = newNbaEnqueue(nodep, nba.scopep, queueVscp);
        } else {
            // A function might also be executed outside reactive logic, and a fork may resume
            // in the active region set, so decide when executed
            FileLine* const flp = nodep->fileline();
            AstNodeStmt* const copyp = nodep->cloneTree(false);
            AstNodeStmt* const nbaEnqueuep = newNbaEnqueue(copyp, nba.scopep, queueVscp);
            VL_DO_DANGLING(pushDeletep(copyp), copyp);
            newp = new AstIf{
                flp, new AstVarRef{flp, getInReactive(), VAccess::READ},
                newNbaEnqueue(nodep, nba.scopep, getReNbaCommit()->queuep()->varScopep()),
                nbaEnqueuep};
        }
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }

    // CONSTRUCTORS
    explicit DelayedRewrite(State& state)
        : DelayedBase{state} {
        // A call in a clocked process that may enqueue a global NBA is marked, so
        // V3Order can order it before the commit of the global NBA queue,
        // and the commit is triggered by the sensitivities of the enqueueing processes.
        // Calls in combinational processes are rejected by DelayedAnalysis.
        for (const V3GraphVertex& vtx : m_state.graph.vertices()) {
            const ProcVertex* const procVtxp = vtx.cast<ProcVertex>();
            if (!procVtxp || !procVtxp->m_clocked) continue;
            for (const V3GraphEdge& edge : procVtxp->outEdges()) {
                const CallVertex* const callVtxp = edge.top()->as<CallVertex>();
                if (!callVtxp->m_mayNba) continue;
                callVtxp->m_callp->setMayEnqueueGlobalNBA();
                addGlobalNbaCommitSensitivity(procVtxp->m_senTreep);
            }
        }
        // Likewise a call in reactive logic, or a fork it immediately starts, is ordered before
        // the Re-NBA commit
        for (const V3GraphVertex& vtx : m_state.graph.vertices()) {
            const CodeVertex* const codeVtxp = vtx.cast<CodeVertex>();
            if (!codeVtxp || !codeVtxp->m_reactive || codeVtxp->is<FuncVertex>()) continue;
            for (const V3GraphEdge& edge : codeVtxp->outEdges()) {
                const CallVertex* const callVtxp = edge.top()->as<CallVertex>();
                if (callVtxp->m_mayNba) callVtxp->m_callp->setMayEnqueueGlobalNBA();
            }
        }

        // Prepare each variable updated directly
        for (AstVarScope* const vscp : m_state.nbaVscps) {
            TargetInfo& targetInfo = m_state.targetInfo(vscp);
            // Run 'prepare' step
            switch (targetInfo.m_scheme) {
            case Scheme::Undecided:  // LCOV_EXCL_START
                UASSERT_OBJ(false, vscp, "Failed to choose NBA scheme");
                break;  // LCOV_EXCL_STOP
            case Scheme::ShadowVar: {
                ++m_nSchemeShadowVar;
                prepareSchemeShadowVar(vscp, targetInfo);
                break;
            }
            case Scheme::ShadowVarMasked: {
                ++m_nSchemeShadowVarMasked;
                prepareSchemeShadowVarMasked(vscp, targetInfo);
                break;
            }
            case Scheme::ShadowVarSynced: {
                ++m_nSchemeShadowVarSynced;
                prepareSchemeShadowVar(vscp, targetInfo);
                break;
            }
            case Scheme::FlagArray: {
                ++m_nSchemeFlagArray;
                prepareSchemeFlagArray(vscp, targetInfo);
                break;
            }
            case Scheme::FlagShared: {
                ++m_nSchemeFlagShared;
                prepareSchemeFlagShared(vscp, targetInfo);
                break;
            }
            case Scheme::GenericLocal: {
                ++m_nSchemeGenericLocal;
                prepareSchemeGenericLocal(vscp, targetInfo);
                break;
            }
            case Scheme::GenericGlobal: {
                ++m_nSchemeGenericGlobal;
                prepareSchemeGenericGlobal(vscp, targetInfo);
                break;
            }
            }
        }
        // Prepare each accessed via a MemberRef
        for (AstVar* const varp : m_state.nbaVarps) {
            ++m_nSchemeGenericGlobal;
            prepareSchemeGenericGlobal(varp, m_state.targetInfo(varp));
        }
        mergeGlobalNbaCommitSensitivities();

        // Convert all NBAs
        for (const NBA& nba : m_state.nbas) {
            const AstMemberRef* const memberRefp = VN_CAST(nba.targetp, MemberRef);
            TargetInfo& targetInfo
                = memberRefp ? m_state.targetInfo(memberRefp->varp())  //
                             : m_state.targetInfo(VN_AS(nba.targetp, VarRef)->varScopep());
            // Run 'convert' step
            switch (targetInfo.m_scheme) {
            case Scheme::Undecided: {  // LCOV_EXCL_START
                UASSERT_OBJ(false, nba.targetp, "Unreachable");
                break;
            }  // LCOV_EXCL_STOP
            case Scheme::ShadowVar:
            case Scheme::ShadowVarSynced: {
                convertSchemeShadowVar(nba, targetInfo);
                break;
            }
            case Scheme::ShadowVarMasked: {
                convertSchemeShadowVarMasked(nba, targetInfo);
                break;
            }
            case Scheme::FlagArray: {
                convertSchemeFlagArray(nba, targetInfo);
                break;
            }
            case Scheme::FlagShared: {
                convertSchemeFlagShared(nba, targetInfo);
                break;
            }
            case Scheme::GenericLocal:
            case Scheme::GenericGlobal: {
                convertSchemeGeneric(nba, targetInfo);
                break;
            }
            }
        }

        V3Stats::addStat("NBA, variables using ShadowVar scheme", m_nSchemeShadowVar);
        V3Stats::addStat("NBA, variables using ShadowVarMasked scheme", m_nSchemeShadowVarMasked);
        V3Stats::addStat("NBA, variables using ShadowVarSynced scheme", m_nSchemeShadowVarSynced);
        V3Stats::addStat("NBA, variables using FlagArray scheme", m_nSchemeFlagArray);
        V3Stats::addStat("NBA, variables using FlagShared scheme", m_nSchemeFlagShared);
        V3Stats::addStat("NBA, variables using GenericLocal scheme", m_nSchemeGenericLocal);
        V3Stats::addStat("NBA, variables using GenericGlobal scheme", m_nSchemeGenericGlobal);
        V3Stats::addStat("Optimizations, NBA flags shared", m_nSharedSetFlags);
        V3Stats::addStat("NBA, global commit sensitivity terms merged", m_nGlobalNbaCommitItems);
    }

public:
    static void apply(State& state) { DelayedRewrite{state}; }
};

//######################################################################
// Delayed class functions

void V3Delayed::delayedAll(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    {
        DelayedBase::State state;
        DelayedRecord::apply(state, nodep);
        DelayedAnalysis::apply(state);
        DelayedRewrite::apply(state);
    }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("delayed", 0, dumpTreeEitherLevel() >= 3);
}
