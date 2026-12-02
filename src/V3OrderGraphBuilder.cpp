// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Block code ordering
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
//
//  Initial graph dependency builder for ordering
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Graph.h"
#include "V3OrderGraph.h"
#include "V3OrderInternal.h"
#include "V3Sched.h"
#include "V3Stats.h"
#include "V3VNUserAllocator.h"

#include <array>
#include <deque>
#include <unordered_map>
#include <unordered_set>

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################
// Order information stored under each AstNode::user1p()...

class OrderUser final {
    // Stored in AstVarScope::user1p, a list of all the various vertices
    // that can exist for one given scoped variable
public:
    // TYPES
    enum class VarVertexType : uint8_t {  // Types of vertices we can create
        STD = 0,
        PRE = 1,
        PORD = 2,
        POST = 3
    };

private:
    // Vertex of each type (if non-nullptr)
    std::array<OrderVarVertex*, static_cast<size_t>(VarVertexType::POST) + 1> m_vertexps;

public:
    // METHODS
    OrderVarVertex* getVarVertex(OrderGraph* graphp, AstVarScope* varscp, VarVertexType type) {
        const unsigned idx = static_cast<unsigned>(type);
        OrderVarVertex* vertexp = m_vertexps[idx];
        if (!vertexp) {
            switch (type) {
            case VarVertexType::STD: vertexp = new OrderVarStdVertex{graphp, varscp}; break;
            case VarVertexType::PRE: vertexp = new OrderVarPreVertex{graphp, varscp}; break;
            case VarVertexType::PORD: vertexp = new OrderVarPordVertex{graphp, varscp}; break;
            case VarVertexType::POST: vertexp = new OrderVarPostVertex{graphp, varscp}; break;
            }
            m_vertexps[idx] = vertexp;
        }
        return vertexp;
    }

    // CONSTRUCTORS
    OrderUser() { m_vertexps.fill(nullptr); }
    ~OrderUser() = default;
};

//######################################################################
// The members of class objects that logic, or a function it calls, accesses, through handles or
// in its own object, for the multi-threaded data hazard fixer. No variable that the ordering
// sees stands for them, so each is represented by the scoped variable of the member.

class OrderClassMemberAccesses final {
public:
    using Accesses = std::vector<std::pair<AstVarScope*, VAccess>>;

private:
    // TYPES
    // An entry of the call graph: a function, or a call of a function, which may run the function
    // or an override of it. Calls of the same function share one entry, so a virtual function
    // with many callers and many overrides adds edges to and from one entry only.
    struct Entry final {
        AstCFunc* m_funcp = nullptr;  // Function, for a function entry
        std::vector<AstCFunc*> m_calleeps;  // Functions it may run, for a call entry
        Accesses m_accesses;  // Member accesses of the function itself, for a function entry
        std::vector<size_t> m_succs;  // Entries of the calls, or of the functions it may run
        bool m_succsFound = false;  // Whether 'm_succs' is filled
        size_t m_component = 0;  // Its strongly connected component
        uint32_t m_index = 0;  // Visit index in the strongly connected components search
        uint32_t m_lowlink = 0;  // Lowest index reachable, in that search
        bool m_onStack = false;  // On the stack of that search
    };
    // Bit set of members, by index
    using MemberSet = std::vector<uint64_t>;
    static constexpr size_t WORD_BITS = 64;  // Bits in each word of a MemberSet
    // Entries reaching each other, as one entry of the acyclic graph of components
    struct Component final {
        MemberSet m_reads;  // Members it, and the components it reaches, read
        MemberSet m_writes;  // Members it, and the components it reaches, write
    };

    // MEMBERS
    std::unordered_map<const AstVar*, AstVarScope*> m_memberVscps;  // Scoped member variables
    // Scoped member variables of each class, including those of its base classes
    std::unordered_map<const AstClass*, std::vector<AstVarScope*>> m_classMemberps;
    // Virtual functions of classes by name, as a call may run any override of its function
    std::unordered_map<std::string, std::vector<AstCFunc*>> m_virtualps;
    std::deque<Entry> m_entries{Entry{}};  // Entries, by number from 1; a deque keeps references
    std::unordered_map<const AstCFunc*, size_t> m_funcEntries;  // Entry of each function
    // Entry of the calls of each function, for calls without and with 'super'
    std::array<std::unordered_map<const AstCFunc*, size_t>, 2> m_callEntries;
    std::vector<Component> m_components{Component{}};  // Components, by number from 1
    std::unordered_map<AstVarScope*, size_t> m_memberIndices;  // Index of each member accessed
    std::vector<AstVarScope*> m_memberps;  // Members accessed, by index
    // Accesses of each call entry called by logic
    std::unordered_map<size_t, Accesses> m_callAccesses;
    uint32_t m_nextIndex = 1;  // Next visit index of the strongly connected components search
    std::vector<size_t> m_stack;  // Stack of the strongly connected components search

    // Gathers the member accesses of a function, and the entries of the calls it makes
    class OrderClassMemberFuncVisitor final : public VNVisitorConst {
        OrderClassMemberAccesses& m_parent;  // Summary the function's entry belongs to
        Accesses& m_accesses;  // Member accesses of the function, being gathered
        std::vector<size_t>& m_succs;  // Entries of the calls it makes, being gathered
        void visit(AstMemberRef* nodep) override {
            if (AstVarScope* const vscp = m_parent.memberVscp(nodep->varp())) {
                m_accesses.emplace_back(vscp, nodep->access());
            }
            iterateChildrenConst(nodep);
        }
        void visit(AstNodeVarRef* nodep) override {
            if (nodep->varp()->isClassMember()) {
                m_accesses.emplace_back(nodep->varScopep(), nodep->access());
            }
        }
        void visit(AstNewCopy* nodep) override {
            iterateChildrenConst(nodep);
            for (AstVarScope* const vscp : m_parent.copyAccesses(nodep)) {
                m_accesses.emplace_back(vscp, VAccess::READ);
            }
        }
        void visit(AstNodeCCall* nodep) override {
            iterateChildrenConst(nodep);
            m_succs.push_back(m_parent.callEntry(nodep));
        }
        void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    public:
        OrderClassMemberFuncVisitor(OrderClassMemberAccesses& parent, AstCFunc* funcp,
                                    Accesses& accesses, std::vector<size_t>& succs)
            : m_parent{parent}
            , m_accesses{accesses}
            , m_succs{succs} {
            iterateChildrenConst(funcp);
        }
    };

    // METHODS
    // The functions a call may run: the function, or an override of it in a derived class
    std::vector<AstCFunc*> callees(const AstNodeCCall* callp) const {
        AstCFunc* const funcp = callp->funcp();
        std::vector<AstCFunc*> calleeps{funcp};
        // A call with 'super' runs that function only
        if (!funcp->isVirtual() || callp->superReference()) return calleeps;
        const auto it = m_virtualps.find(funcp->name());
        UASSERT_OBJ(it != m_virtualps.end(), funcp, "Virtual function not in a class scope");
        const AstClass* const classp = VN_AS(funcp->scopep()->modp(), Class);
        // A method of an interface class may be implemented in a base class of a class that
        // implements it, so any virtual function of the same name may run
        const bool anyOverride = classp->isInterfaceClass();
        for (AstCFunc* const overridep : it->second) {
            if (overridep == funcp) continue;
            const AstClass* const overrideClassp = VN_AS(overridep->scopep()->modp(), Class);
            if (anyOverride || AstClass::isClassExtendedFrom(overrideClassp, classp)) {
                calleeps.push_back(overridep);
            }
        }
        return calleeps;
    }
    size_t callEntry(const AstNodeCCall* callp) {
        const auto pair = m_callEntries[callp->superReference()].emplace(callp->funcp(), 0);
        if (pair.second) {
            pair.first->second = m_entries.size();
            m_entries.emplace_back();
            m_entries.back().m_calleeps = callees(callp);
        }
        return pair.first->second;
    }
    size_t funcEntry(AstCFunc* funcp) {
        const auto pair = m_funcEntries.emplace(funcp, 0);
        if (pair.second) {
            pair.first->second = m_entries.size();
            m_entries.emplace_back();
            m_entries.back().m_funcp = funcp;
        }
        return pair.first->second;
    }
    // The successors of an entry, found when the search first visits it
    const std::vector<size_t>& succs(size_t number) {
        Entry& entry = m_entries[number];
        if (entry.m_succsFound) return entry.m_succs;
        entry.m_succsFound = true;
        if (entry.m_funcp) {
            OrderClassMemberFuncVisitor{*this, entry.m_funcp, entry.m_accesses, entry.m_succs};
        } else {
            for (AstCFunc* const calleep : entry.m_calleeps) {
                entry.m_succs.push_back(funcEntry(calleep));
            }
        }
        return entry.m_succs;
    }
    // The scoped member variables of a class and of its base classes
    const std::vector<AstVarScope*>& classMembers(const AstClass* classp) {
        const auto pair = m_classMemberps.emplace(classp, std::vector<AstVarScope*>{});
        // References to the elements of the map stay valid when the recursion adds others
        std::vector<AstVarScope*>& vscps = pair.first->second;
        if (!pair.second) return vscps;
        for (const AstNode* itemp = classp->membersp(); itemp; itemp = itemp->nextp()) {
            const AstScope* const scopep = VN_CAST(itemp, Scope);
            if (!scopep) continue;
            for (AstVarScope* vscp = scopep->varsp(); vscp;
                 vscp = VN_AS(vscp->nextp(), VarScope)) {
                vscps.push_back(vscp);
            }
        }
        // Only the class extended has members, not interface classes implemented
        if (const AstClassExtends* const extp = classp->extendsp()) {
            const AstClass* const basep = extp->classp();
            if (!basep->isInterfaceClass()) {
                const std::vector<AstVarScope*>& baseVscps = classMembers(basep);
                vscps.insert(vscps.end(), baseVscps.begin(), baseVscps.end());
            }
        }
        return vscps;
    }
    static void setBit(MemberSet& set, size_t index) {
        if (set.size() <= index / WORD_BITS) set.resize(index / WORD_BITS + 1);
        set[index / WORD_BITS] |= uint64_t{1} << (index % WORD_BITS);
    }
    static void addSet(MemberSet& tgt, const MemberSet& src) {
        if (tgt.size() < src.size()) tgt.resize(src.size());
        for (size_t i = 0; i < src.size(); ++i) tgt[i] |= src[i];
    }
    size_t memberIndex(AstVarScope* vscp) {
        const auto pair = m_memberIndices.emplace(vscp, m_memberps.size());
        if (pair.second) m_memberps.push_back(vscp);
        return pair.first->second;
    }
    // Find the strongly connected components reachable from an entry (Tarjan's algorithm), and
    // the members each reaches, as bit sets. Each entry and edge is visited once, and the bit set
    // of each component reached is added to each component reaching it directly, so the time is
    // the size of the call graph times the number of members accessed, over 64, and the memory
    // the number of components times that.
    void findComponents(size_t number) {
        Entry& entry = m_entries[number];
        entry.m_index = entry.m_lowlink = m_nextIndex++;
        m_stack.push_back(number);
        entry.m_onStack = true;
        for (const size_t succ : succs(number)) {
            const Entry& succEntry = m_entries[succ];
            if (!succEntry.m_index) {
                findComponents(succ);
                entry.m_lowlink = std::min(entry.m_lowlink, succEntry.m_lowlink);
            } else if (succEntry.m_onStack) {
                entry.m_lowlink = std::min(entry.m_lowlink, succEntry.m_index);
            }
        }
        if (entry.m_lowlink != entry.m_index) return;
        // The entry roots a component: pop its entries, then gather their own accesses, and the
        // components they reach, all found before
        const size_t componentNumber = m_components.size();
        m_components.emplace_back();
        std::vector<size_t> members;
        while (true) {
            const size_t member = m_stack.back();
            m_stack.pop_back();
            m_entries[member].m_onStack = false;
            m_entries[member].m_component = componentNumber;
            members.push_back(member);
            if (member == number) break;
        }
        Component& component = m_components[componentNumber];
        std::unordered_set<size_t> succComponents{componentNumber};
        for (const size_t member : members) {
            const Entry& memberEntry = m_entries[member];
            for (const std::pair<AstVarScope*, VAccess>& acc : memberEntry.m_accesses) {
                const size_t index = memberIndex(acc.first);
                if (acc.second.isReadOrRW()) setBit(component.m_reads, index);
                if (acc.second.isWriteOrRW()) setBit(component.m_writes, index);
            }
            for (const size_t succ : memberEntry.m_succs) {
                const size_t succComponent = m_entries[succ].m_component;
                if (!succComponents.insert(succComponent).second) continue;
                // Found before, so complete
                addSet(component.m_reads, m_components[succComponent].m_reads);
                addSet(component.m_writes, m_components[succComponent].m_writes);
            }
        }
    }

public:
    // CONSTRUCTORS
    OrderClassMemberAccesses() {
        for (AstNode* modp = v3Global.rootp()->modulesp(); modp; modp = modp->nextp()) {
            const AstClass* const classp = VN_CAST(modp, Class);
            if (!classp) continue;
            for (AstNode* itemp = classp->membersp(); itemp; itemp = itemp->nextp()) {
                const AstScope* const scopep = VN_CAST(itemp, Scope);
                if (!scopep) continue;
                for (AstVarScope* vscp = scopep->varsp(); vscp;
                     vscp = VN_AS(vscp->nextp(), VarScope)) {
                    m_memberVscps.emplace(vscp->varp(), vscp);
                }
                for (AstNode* blockp = scopep->blocksp(); blockp; blockp = blockp->nextp()) {
                    AstCFunc* const funcp = VN_CAST(blockp, CFunc);
                    if (funcp && funcp->isVirtual()) m_virtualps[funcp->name()].push_back(funcp);
                }
            }
        }
    }

    // METHODS
    AstVarScope* memberVscp(const AstVar* varp) const {
        const auto it = m_memberVscps.find(varp);
        return it == m_memberVscps.end() ? nullptr : it->second;
    }
    // The member accesses of a shallow copy of an object: reads of all its members
    const std::vector<AstVarScope*>& copyAccesses(const AstNewCopy* nodep) {
        return classMembers(VN_AS(nodep->dtypep()->skipRefp(), ClassRefDType)->classp());
    }
    // The member accesses of a call by logic: of the functions it may run, and those they may
    // call, from the bit sets of its component, in time the number of members over 64, plus 64
    // for each word holding a member accessed. Only calls by logic are listed, so their memory is
    // at most that of recording the accesses for the logic.
    const Accesses& callAccesses(const AstNodeCCall* nodep) {
        const size_t number = callEntry(nodep);
        const auto pair = m_callAccesses.emplace(number, Accesses{});
        Accesses& result = pair.first->second;
        if (!pair.second) return result;
        if (!m_entries[number].m_index) findComponents(number);
        const Component& component = m_components[m_entries[number].m_component];
        const size_t words = std::max(component.m_reads.size(), component.m_writes.size());
        for (size_t word = 0; word < words; ++word) {
            const uint64_t reads = word < component.m_reads.size() ? component.m_reads[word] : 0;
            const uint64_t writes
                = word < component.m_writes.size() ? component.m_writes[word] : 0;
            if (!(reads | writes)) continue;
            for (size_t bit = 0; bit < WORD_BITS; ++bit) {
                const uint64_t mask = uint64_t{1} << bit;
                if (!((reads | writes) & mask)) continue;
                const VAccess access = !(writes & mask)  ? VAccess::READ
                                       : !(reads & mask) ? VAccess::WRITE
                                                         : VAccess::READWRITE;
                result.emplace_back(m_memberps[word * WORD_BITS + bit], access);
            }
        }
        return result;
    }
};

//######################################################################
// OrderBuildVisitor builds the ordering graph of the entire netlist, and
// removes any nodes that are no longer required once the graph is built

class OrderGraphBuilder final : public VNVisitorConst {
    // TYPES
    enum VarUsage : uint8_t { VU_CON = 0x1, VU_GEN = 0x2 };
    enum VarAccess : uint8_t { VA_READ = 0x1, VA_WRITE = 0x2 };
    using VarVertexType = OrderUser::VarVertexType;

    // NODE STATE
    //  AstVarScope::user1    -> OrderUser instance for variable (via m_orderUser)
    //  AstVarScope::user2    -> VarUsage within logic blocks
    //  AstVarScope::user4    -> VarAccess within logic blocks
    const VNUser1InUse user1InUse;
    const VNUser2InUse user2InUse;
    const VNUser4InUse user4InUse;
    VNUser1Allocator<AstVarScope, OrderUser> m_orderUser;

    // STATE
    OrderGraph* const m_graphp;  // The ordering graph built by this visitor
    OrderLogicVertex* m_logicVxp = nullptr;  // Current logic block being analyzed
    std::vector<AstVarScope*> m_accessedVscps;  // Variables accessed by the current logic block

    // The process being analyzed
    const V3Sched::Process* m_processp = nullptr;
    // Sensitivity list for clocked logic, nullptr for combinational and hybrid logic
    const OrderDomain* m_domainp = nullptr;
    // Sensitivity list for hybrid logic, nullptr for everything else
    const OrderDomain* m_hybridp = nullptr;

    bool m_inClocked = false;  // Processing clocked logic
    bool m_inPre = false;  // Underneath AlwaysPre
    bool m_inPost = false;  // Underneath AstAlwaysPost
    const bool m_parallel;  // Ordering for multi-threaded execution (record variable accesses)

    // The members of class objects accessed, when ordering for multi-threaded execution
    std::unique_ptr<OrderClassMemberAccesses> m_memberAccessesp;
    size_t m_memberAccessCount = 0;  // Number of class member accesses recorded

    // What covergroup reference formal arguments are bound to at construction
    const V3Sched::CovergroupRefBindings& m_cgRefBindings;
    // Bindings reachable from the covergroup sample() being walked, nullptr when not in one
    const V3Sched::CovergroupRefBindings::Bindings* m_cgRefBoundps = nullptr;

    // METHODS

    void iterateLogic(AstNodeProcedure* nodep) {
        UASSERT_OBJ(!m_logicVxp, nodep, "Should not nest");
        // Reset VarUsage and VarAccess
        AstNode::user2ClearTree();
        AstNode::user4ClearTree();
        // Create LogicVertex for this logic node
        m_logicVxp
            = new OrderLogicVertex{m_graphp, m_processp->m_scopep, m_domainp, m_hybridp, nodep};
        // Gather variable dependencies based on usage
        iterateChildrenConst(nodep);
        if (m_parallel) {
            // Emit one access record for each variable this logic block accessed
            for (AstVarScope* const vscp : m_accessedVscps) {
                const int recorded = vscp->user4();
                const VAccess access = recorded == (VA_READ | VA_WRITE) ? VAccess::READWRITE
                                       : recorded == VA_WRITE           ? VAccess::WRITE
                                                                        : VAccess::READ;
                m_logicVxp->addVarAccess(vscp, access);
            }
            m_accessedVscps.clear();
        }
        // Finished with this logic
        m_logicVxp = nullptr;
    }

    OrderVarVertex* getVarVertex(AstVarScope* varscp, VarVertexType type) {
        return m_orderUser(varscp).getVarVertex(m_graphp, varscp, type);
    }

    // VISITORS
    void visit(AstNodeVarRef* nodep) override {
        // As we explicitly not visit (see ignored nodes below) any subtree that is not relevant
        // for ordering, we should be able to assert this:
        UASSERT_OBJ(m_logicVxp, nodep, "AstVarRef not under logic");
        AstVarScope* const varscp = nodep->varScopep();
        UASSERT_OBJ(varscp, nodep, "Var didn't get varscoped in V3Scope.cpp");
        // Reading a covergroup 'ref' formal reads whatever it was bound to at construction.
        // The formal itself is a pointer member fixed at construction, so it is not itself
        // interesting to ordering.
        const AstVar* const varp = nodep->varp();
        if (m_cgRefBoundps && varp->covergroupRefMember()) {
            // Covergroup params are considered const-ref
            UASSERT_OBJ(nodep->access().isReadOnly(), nodep, "covergroup ref argument is written");
            for (AstVarScope* const boundp : *m_cgRefBoundps) {
                accountVarAccess(boundp, VAccess::READ, nodep);
            }
        } else {
            accountVarAccess(varscp, nodep->access(), nodep);
        }
    }

    // Record the raw access of a class member for the multi-threaded data hazard fixer
    void recordMemberAccess(AstVarScope* vscp, const VAccess& access, AstNode* nodep) {
        ++m_memberAccessCount;
        recordRawAccess(vscp, access, nodep);
    }
    // Record the raw access for the multi-threaded data hazard fixer
    void recordRawAccess(AstVarScope* varscp, const VAccess& access, AstNode* nodep) {
        if (!m_parallel) return;
        uint8_t recorded = 0;
        if (access.isWriteOrRW()) recorded |= VA_WRITE;
        if (access.isReadOrRW()) recorded |= VA_READ;
        UASSERT_OBJ(recorded, nodep, "Unknown variable access type");
        // Accumulate access type, record the variable on first access only
        if (!varscp->user4Or(recorded)) m_accessedVscps.push_back(varscp);
    }

    // Add the graph edges, and record the raw access, for one access of one variable
    void accountVarAccess(AstVarScope* varscp, const VAccess& access, AstNode* nodep) {
        // Variable reference in logic. Add data dependency.
        recordRawAccess(varscp, access, nodep);

        // Check whether this variable was already generated/consumed in the same logic. We
        // don't want to add extra edges if the logic has many usages of the same variable,
        // so only proceed on first encounter.
        const bool prevGen = varscp->user2() & VU_GEN;
        const bool prevCon = varscp->user2() & VU_CON;

        // Compute whether the variable is produced (written) here
        const bool gen = !prevGen && access.isWriteOrRW() && !varscp->varp()->ignoreSchedWrite();

        // Compute whether the value is consumed (read) here
        bool con = false;
        if (!prevCon && access.isReadOrRW()) {
            con = true;
            if (!m_inClocked) {
                // Only its implicit sensitivities trigger combinational logic
                if (!m_processp->m_implicitSen.count(varscp)) con = false;
                // References from within covergroups do not add to the combinational
                // sensitivity of the block
                if (m_cgRefBoundps) con = false;
            }
        }

        // Note: See V3OrderGraph.h about the roles of the various vertex types

        // Variable is produced
        if (gen) {
            // Update VarUsage
            varscp->user2Or(VU_GEN);
            // Add edges for produced variables
            if (m_inPost) {
                if (!varscp->varp()->ignorePostWrite()) {
                    // Add edge from producing LogicVertex -> produced VarStdVertex
                    OrderVarVertex* const varVxp = getVarVertex(varscp, VarVertexType::STD);
                    m_graphp->addHardEdge(m_logicVxp, varVxp, WEIGHT_NORMAL);
                }
                OrderVarVertex* const postVxp = getVarVertex(varscp, VarVertexType::POST);
                // Add edge from produced VarPostVertex -> to producing LogicVertex
                m_graphp->addHardEdge(postVxp, m_logicVxp, WEIGHT_POST);
            } else if (!m_inClocked) {  // Combinational logic
                // Add edge from producing LogicVertex -> produced VarStdVertex
                OrderVarVertex* const varVxp = getVarVertex(varscp, VarVertexType::STD);
                m_graphp->addHardEdge(m_logicVxp, varVxp, WEIGHT_NORMAL);
                // Add edge from produced VarPostVertex -> to producing LogicVertex
                OrderVarVertex* const postVxp = getVarVertex(varscp, VarVertexType::POST);
                m_graphp->addHardEdge(postVxp, m_logicVxp, WEIGHT_POST);
            } else if (m_inPre) {  // AstAlwaysPre
                // Add edge from producing LogicVertex -> produced VarPordVertex
                OrderVarVertex* const ordVxp = getVarVertex(varscp, VarVertexType::PORD);
                m_graphp->addHardEdge(m_logicVxp, ordVxp, WEIGHT_NORMAL);
                // Add edge from producing LogicVertex -> produced VarStdVertex
                OrderVarVertex* const varVxp = getVarVertex(varscp, VarVertexType::STD);
                m_graphp->addHardEdge(m_logicVxp, varVxp, WEIGHT_NORMAL);
            } else {
                // Sequential (clocked) logic
                // Add edge from produced VarPordVertex -> to producing LogicVertex
                OrderVarVertex* const ordVxp = getVarVertex(varscp, VarVertexType::PORD);
                m_graphp->addHardEdge(ordVxp, m_logicVxp, WEIGHT_NORMAL);
                // Add edge from producing LogicVertex-> to produced VarStdVertex
                OrderVarVertex* const varVxp = getVarVertex(varscp, VarVertexType::STD);
                m_graphp->addHardEdge(m_logicVxp, varVxp, WEIGHT_NORMAL);
            }
        }

        // Variable is consumed
        if (con) {
            // Update VarUsage
            varscp->user2Or(VU_CON);
            // Add edges
            if (m_inPost) {
                // Combinational logic
                if (!varscp->varp()->ignorePostRead()) {
                    OrderVarVertex* const varVxp = getVarVertex(varscp, VarVertexType::STD);
                    // Add edge from consumed VarStdVertex -> to consuming LogicVertex
                    m_graphp->addHardEdge(varVxp, m_logicVxp, WEIGHT_MEDIUM);
                }
            } else if (!m_inClocked) {  // Combinational logic
                OrderVarVertex* const varVxp = getVarVertex(varscp, VarVertexType::STD);
                // Add edge from consumed VarStdVertex -> to consuming LogicVertex
                m_graphp->addHardEdge(varVxp, m_logicVxp, WEIGHT_MEDIUM);
            } else if (m_inPre) {
                // AstAlwaysPre logic
                // Add edge from consumed VarPreVertex -> to consuming LogicVertex
                // This one is cutable (vs the producer) as there's only one such consumer,
                // but may be many producers
                OrderVarVertex* const preVxp = getVarVertex(varscp, VarVertexType::PRE);
                m_graphp->addSoftEdge(preVxp, m_logicVxp, WEIGHT_PRE);
            } else {
                // Sequential (clocked) logic
                // Add edge from consuming LogicVertex -> to consumed VarPreVertex
                // Generation of 'pre' because we want to indicate it should be before
                // AstAlwaysPre
                OrderVarVertex* const preVxp = getVarVertex(varscp, VarVertexType::PRE);
                m_graphp->addHardEdge(m_logicVxp, preVxp, WEIGHT_NORMAL);
                // Add edge from consuming LogicVertex -> to consumed VarPostVertex
                OrderVarVertex* const postVxp = getVarVertex(varscp, VarVertexType::POST);
                m_graphp->addHardEdge(m_logicVxp, postVxp, WEIGHT_POST);
            }
        }
    }
    // A call enqueuing an NBA in the function called accesses the global queue of NBAs (see
    // V3Delayed), ordering it before its commit, and serializing it with the others
    void accountEnqueuingCall(AstNodeCCall* nodep) {
        if (!nodep->mayEnqueueGlobalNBA()) return;
        accountVarAccess(v3Global.rootp()->nbaQueuep(), VAccess::READWRITE, nodep);
    }

    // A member of a class object accessed through a handle, or by a function called, may be
    // accessed by other logic through another handle, which no variable shows, so record the
    // access for the data hazard fixer, as of the scoped member variable
    void visit(AstMemberRef* nodep) override {
        if (m_memberAccessesp) {
            if (AstVarScope* const vscp = m_memberAccessesp->memberVscp(nodep->varp())) {
                recordMemberAccess(vscp, nodep->access(), nodep);
            }
        }
        iterateChildrenConst(nodep);
    }
    void recordCalledMemberAccesses(AstNodeCCall* nodep) {
        if (!m_memberAccessesp) return;
        for (const std::pair<AstVarScope*, VAccess>& acc :
             m_memberAccessesp->callAccesses(nodep)) {
            recordMemberAccess(acc.first, acc.second, nodep);
        }
    }
    // A shallow copy of an object reads all its members
    void visit(AstNewCopy* nodep) override {
        iterateChildrenConst(nodep);
        if (!m_memberAccessesp) return;
        for (AstVarScope* const vscp : m_memberAccessesp->copyAccesses(nodep)) {
            recordMemberAccess(vscp, VAccess::READ, nodep);
        }
    }

    void visit(AstNodeCCall* nodep) override {
        iterateChildrenConst(nodep);
        accountEnqueuingCall(nodep);
        recordCalledMemberAccesses(nodep);
    }
    // A covergroup sample() is not inlined and may read design signals through cross-scope
    // references held by the covergroup. This attributes those references to the calling block.
    void visit(AstCMethodCall* nodep) override {
        iterateChildrenConst(nodep);
        accountEnqueuingCall(nodep);
        recordCalledMemberAccesses(nodep);
        AstCFunc* const funcp = nodep->funcp();
        if (!funcp->isCovergroupSample()) return;
        // Since sample is a built-in, we never expect recursion.
        UASSERT_OBJ(!m_cgRefBoundps, nodep, "Covergroup sample() calls another sample()");
        VL_RESTORER(m_cgRefBoundps);
        // Reference formals are bound per covergroup object. If the call handle matches
        // one that we recorded, use that info. If the call handle isn't something we
        // recorded (eg array-element construction), use the union of references across
        // the covergroup type.
        const AstVarScope* instp = nullptr;
        if (const AstVarRef* const fromRefp = VN_CAST(nodep->fromp(), VarRef)) {
            instp = fromRefp->varScopep();
        }
        m_cgRefBoundps = &m_cgRefBindings.forSample(instp, VN_AS(funcp->scopep()->modp(), Class));
        iterateChildrenConst(funcp);
    }

    //--- Logic akin to SystemVerilog Processes (AstNodeProcedure)
    void visit(AstInitial* nodep) override {  // LCOV_EXCL_START
        nodep->v3fatalSrc("AstInitial should not need ordering");
    }  // LCOV_EXCL_STOP
    void visit(AstInitialStatic* nodep) override {  // LCOV_EXCL_START
        nodep->v3fatalSrc("AstInitialStatic should not need ordering");
    }  // LCOV_EXCL_STOP
    void visit(AstInitialAutomatic* nodep) override {  //
        iterateLogic(nodep);
    }
    void visit(AstAlways* nodep) override {  //
        iterateLogic(nodep);
    }
    void visit(AstAlwaysPre* nodep) override {
        UASSERT_OBJ(!m_inPre, nodep, "Should not nest");
        VL_RESTORER(m_inPre);
        m_inPre = true;
        iterateLogic(nodep);
    }
    void visit(AstAlwaysPost* nodep) override {
        UASSERT_OBJ(!m_inPost, nodep, "Should not nest");
        VL_RESTORER(m_inPost);
        m_inPost = true;
        iterateLogic(nodep);
    }
    void visit(AstAlwaysObserved* nodep) override {  //
        iterateLogic(nodep);
    }
    void visit(AstAlwaysReactive* nodep) override {  //
        iterateLogic(nodep);
    }
    void visit(AstFinal* nodep) override {  // LCOV_EXCL_START
        nodep->v3fatalSrc("AstFinal should not need ordering");
    }  // LCOV_EXCL_STOP

    //--- Verilator concoctions
    void visit(AstNbaCommit* nodep) override {
        UASSERT_OBJ(m_inPost, nodep, "AstNbaCommit should be in AstAlwaysPost");
        // Commit the NBAs enqueued by clocked logic in the same pass, with the other NBAs. Like
        // any clocked reader, that logic is ordered before the post vertex of the queue. The
        // writes of the queue are ignored so V3SchedPartition does not pull every referencing
        // block into the 'act' region, so add the edge writing it would have here.
        OrderVarVertex* const postVxp
            = getVarVertex(nodep->queuep()->varScopep(), VarVertexType::POST);
        m_graphp->addHardEdge(postVxp, m_logicVxp, WEIGHT_POST);
        // Record edges for the variables that the commit might update
        iterateAndNextConstNull(nodep->targetsp());
    }

    //--- Ignored nodes
    void visit(AstVar*) override {}
    void visit(AstVarScope* nodep) override { nodep->v3fatalSrc("Should not reach V3Order"); }
    void visit(AstCell* nodep) override { nodep->v3fatalSrc("Should not reach V3Order"); }
    void visit(AstTypeTable* nodep) override { nodep->v3fatalSrc("Should not reach V3Order"); }
    void visit(AstClass* nodep) override { nodep->v3fatalSrc("Should not reach V3Order"); }
    void visit(AstCFunc*) override {
        // Calls to DPI exports handled with AstCCall. /* verilator public */ functions are
        // ignored for now (and hence potentially mis-ordered), but could use the same or
        // similar mechanism as DPI exports. Every other impure function (including those
        // that may set a non-local variable) must have been inlined in V3Task.
    }

    //---
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    // CONSTRUCTOR
    OrderGraphBuilder(const std::vector<V3Sched::ProcessList*>& coll,
                      const V3Sched::TriggerKit& trigKit, AstVarScope* trigVscp,
                      const V3Sched::CovergroupRefBindings& cgRefBindings, bool parallel)
        : m_graphp{new OrderGraph{trigKit, trigVscp}}
        , m_parallel{parallel}
        , m_cgRefBindings{cgRefBindings} {
        if (m_parallel) {
            m_memberAccessesp
                = std::unique_ptr<OrderClassMemberAccesses>{new OrderClassMemberAccesses};
        }
        // Build the graph
        for (const V3Sched::ProcessList* const procListp : coll) {
            for (const V3Sched::Process& process : *procListp) {
                VL_RESTORER(m_processp);
                VL_RESTORER(m_domainp);
                VL_RESTORER(m_hybridp);
                VL_RESTORER(m_inClocked);

                const AstSenTree* const senTreep = process.m_senTreep;

                m_processp = &process;
                m_inClocked = senTreep->hasClocked();

                // Combinational and hybrid logic will have it's domain assigned based on the
                // driver domains. For clocked logic, we already know its domain. Hybrid logic also
                // includes additional sensitivities.
                if (senTreep->hasHybrid()) {
                    m_hybridp = m_graphp->domainp(procListp->triggers(senTreep));
                } else if (!senTreep->hasCombo()) {
                    m_domainp = m_graphp->domainp(procListp->triggers(senTreep));
                }

                // Analyze the logic
                iterateConst(process.m_procp);
            }
        }
        if (m_memberAccessesp) {
            V3Stats::addStatSum("Scheduling, class member accesses for data hazards",
                                m_memberAccessCount);
        }
    }
    ~OrderGraphBuilder() override = default;

public:
    // Process the netlist and return the constructed ordering graph. It's 'process' because
    // this visitor does change the tree (removes some nodes related to DPI export trigger).
    static std::unique_ptr<OrderGraph> apply(const std::vector<V3Sched::ProcessList*>& coll,
                                             const V3Sched::TriggerKit& trigKit,
                                             AstVarScope* trigVscp,
                                             const V3Sched::CovergroupRefBindings& cgRefBindings,
                                             bool parallel) {
        return std::unique_ptr<OrderGraph>{
            OrderGraphBuilder{coll, trigKit, trigVscp, cgRefBindings, parallel}.m_graphp};
    }
};

std::unique_ptr<OrderGraph>
V3Order::buildOrderGraph(const V3Sched::TriggerKit& trigKit,  //
                         AstVarScope* trigVscp,  //
                         const std::vector<V3Sched::ProcessList*>& coll,  //
                         const V3Sched::CovergroupRefBindings& cgRefBindings,  //
                         bool parallel) {
    return OrderGraphBuilder::apply(coll, trigKit, trigVscp, cgRefBindings, parallel);
}
