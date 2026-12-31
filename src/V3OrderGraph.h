// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Ordering constraint graph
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
// OrderGraph is a bipartite graph, with the two parts being formed of only OrderLogicVertex and
// OrderVarVertex vertices respectively (i.e.: edges are always between OrderLogicVertex and
// OrderVarVertex, and never between two OrderLogicVertex or OrderVarVertex). The graph represents
// both fine-grained dependencies, and additional ordering constraints between logic blocks and
// variables. The fact that OrderGraph is bipartite is important and we take advantage of this fact
// in various algorithms, so this property must be maintained.
//
// Both OrderLogicVertex and OrderVarVertex derives from OrderEitherVertex, so OrderGraph is
// composed only of OrderEitherVertex vertices.
//
// OrderLogicVertex holds a 'logic block', which is just some computational construct that is
// ordered as a single unit. Ordering of these logic blocks is determined by the variables they
// read and write, which is represented by the edges between OrderLogicVertex and OrderVarVertex
// instances (and hence the graph is bipartite).
//
// OrderVarVertex is abstract, and has various concrete subtypes that represent various ordering
// constraints imposed by variables accessed by logic blocks. The concrete subtypes and their
// roles are:
//
// OrderVarStdVertex:   Data dependencies for combinational logic and delayed assignment
//                      updates (AlwaysPost).
// OrderVarPostVertex:  Ensures all sequential logic blocks reading a signal do so before any
//                      combinational or delayed assignments update that signal.
// OrderVarPordVertex:  Ensures a _d = _q AlwaysPre used to implement delayed (non-blocking)
//                      assignments is the first write of a _d, before any sequential blocks
//                      write to that _d.
// OrderVarPreVertex:   This is an optimization. Try to ensure that a _d = _q AlwaysPre is the
//                      last read of a _q, after all reads of that _q by sequential logic. The
//                      model is still correct if we cannot satisfy this due to other interfering
//                      constraints. If respecting this constraint is possible, then combined
//                      with the OrderVarPordVertex constraint we get that all writes to _d are
//                      after all reads of a _q, which then allows us to eliminate the _d
//                      completely and assign to the _q directly. This means these delayed
//                      assignments can be implemented without temporary storage (the redundant
//                      storage is eliminated in V3LifePost).
// OrderVarBarrierVertex: Stands for the PRE and POST vertices of an interface member, in every
//                      instance, read through a virtual interface by sequential logic, or for
//                      the commits of the members read through one by combinational logic.
//                      Likewise for a set of variables that logic accesses in functions it
//                      calls, or through class handles.
//
// Ordering constraints are represented by directed edges, where the source of an edge needs to be
// ordered before the sink of an edge. A constraint can be either hard (must be satisfied),
// represented by a non-cutable edge, or a constraint can be soft (ideally should be satisfied, but
// is ok not to if other hard constraints interfere), represented by a cutable edge. Edges
// otherwise carry no additional information. TODO: what about weight?
//
// Note: It is required for hard (non-cutable) constraints to form a DAG, but together with the
// soft constraints the graph can be arbitrary so long as it remains bipartite.
//
//*************************************************************************

#ifndef VERILATOR_V3ORDERGRAPH_H_
#define VERILATOR_V3ORDERGRAPH_H_

#include "config_build.h"
#include "verilatedos.h"

#include "V3Ast.h"
#include "V3Graph.h"
#include "V3Sched.h"

#include <memory>
#include <set>
#include <unordered_map>
#include <vector>

class OrderLogicVertex;
class OrderVarVertex;

//======================================================================

enum OrderWeights : uint8_t {
    WEIGHT_COMBO = 1,  // Breakable combo logic
    WEIGHT_POST = 2,  // Post-delayed used var
    WEIGHT_PRE = 3,  // Breakable pre-delayed used var
    WEIGHT_MEDIUM = 8,  // Medium weight just so dot graph looks nice
    WEIGHT_NORMAL = 32  // High weight just so dot graph looks nice
};

//======================================================================
// Graph type

// A set of trigger indices, as a bit set of the words from the first holding an index to the
// last, so equal sets have equal words. Sets of many triggers, as the domains of logic after the
// commit of the global NBA queue, take a bit for each, and unite word by word.
class OrderTriggerSet final {
    uint32_t m_firstWord = 0;  // Index of the first word in m_words
    std::vector<uint64_t> m_words;  // The words from m_firstWord, none zero at either end

    // Index of the lowest bit set in a word not zero
    static uint32_t lowestBit(uint64_t word) {
#if defined(__GNUC__) && !defined(VL_NO_BUILTINS)
        return static_cast<uint32_t>(__builtin_ctzll(word));
#else
        uint32_t bit = 0;
        while (!(word & 1)) {
            ++bit;
            word >>= 1;
        }
        return bit;
#endif
    }

public:
    void clear() {
        m_firstWord = 0;
        m_words.clear();
    }
    bool empty() const { return m_words.empty(); }
    // Add a trigger index, not below those already added, as when adding those of an ordered
    // set. Returns the number of words written, for complexity statistics.
    size_t insert(uint32_t index) {
        const uint32_t word = index / 64;
        if (m_words.empty()) {
            m_firstWord = word;
            m_words.push_back(0);
        } else {
            UASSERT(word >= m_firstWord + m_words.size() - 1, "Trigger index added out of order");
            m_words.resize(word - m_firstWord + 1, 0);
        }
        m_words[word - m_firstWord] |= uint64_t{1} << (index % 64);
        return 1;
    }
    // Add the indices of another set. Returns the number of words written, for complexity
    // statistics.
    size_t insert(const OrderTriggerSet& other) {
        if (other.m_words.empty()) return 0;
        if (m_words.empty()) {
            *this = other;
            return m_words.size();
        }
        if (other.m_firstWord < m_firstWord) {
            m_words.insert(m_words.begin(), m_firstWord - other.m_firstWord, 0);
            m_firstWord = other.m_firstWord;
        }
        const size_t end = other.m_firstWord + other.m_words.size();
        if (end > m_firstWord + m_words.size()) m_words.resize(end - m_firstWord, 0);
        uint64_t* const wordsp = &m_words[other.m_firstWord - m_firstWord];
        for (size_t i = 0; i < other.m_words.size(); ++i) wordsp[i] |= other.m_words[i];
        return other.m_words.size();
    }
    // Number of indices
    size_t count() const {
        size_t result = 0;
        for (uint64_t word : m_words) {
#if defined(__GNUC__) && !defined(VL_NO_BUILTINS)
            result += static_cast<size_t>(__builtin_popcountll(word));
#else
            for (; word; word &= word - 1) ++result;
#endif
        }
        return result;
    }
    // Whether the set holds exactly one index
    bool isSingle() const { return m_words.size() == 1 && !(m_words[0] & (m_words[0] - 1)); }
    // Call 'f' with each index, in ascending order
    template <typename T_Func>
    void foreach(T_Func&& f) const {
        for (size_t i = 0; i < m_words.size(); ++i) {
            for (uint64_t word = m_words[i]; word; word &= word - 1) {
                f(static_cast<uint32_t>((m_firstWord + i) * 64 + lowestBit(word)));
            }
        }
    }
    // The indices, in ascending order
    std::vector<uint32_t> indices() const {
        std::vector<uint32_t> result;
        foreach([&](uint32_t index) { result.push_back(index); });
        return result;
    }
    // The lowest index, of a set not empty
    uint32_t front() const { return m_firstWord * 64 + lowestBit(m_words.front()); }
    size_t hash() const {
        uint64_t result = m_firstWord;
        for (const uint64_t word : m_words) result = (result ^ word) * 0x100000001b3ULL + 1;
        return static_cast<size_t>(result ^ (result >> 32));
    }
    bool operator==(const OrderTriggerSet& other) const {
        return m_firstWord == other.m_firstWord && m_words == other.m_words;
    }
};

// The sensitivity domain of a vertex: the set of trigger indices,
// any of which being set means the logic needs to be executed.
// Instances are interned in the OrderGraph, so can compare pointers.
class OrderDomain final {
    const OrderTriggerSet m_triggers;  // The trigger indices

public:
    explicit OrderDomain(const OrderTriggerSet& triggers)
        : m_triggers{triggers} {}

    const OrderTriggerSet& triggers() const { return m_triggers; }
};

class OrderGraph final : public V3Graph {
    // The TriggerKit of the triggers, nullptr if all logic runs unconditionally
    const V3Sched::TriggerKit* const m_trigKitp;
    AstVarScope* const m_trigVscp;  // The trigger vector for this graph
    // The interned domains, by the hash of their triggers, only looked up
    std::unordered_map<size_t, std::vector<std::unique_ptr<OrderDomain>>> m_domains;
    size_t m_nDomainTriggers = 0;  // Indices in the interned domains, for complexity statistics
    uint32_t m_nLogicVertices = 0;  // Number of OrderLogicVertex created

public:
    // CONSTRUCTOR
    OrderGraph(const V3Sched::TriggerKit* trigKitp, AstVarScope* trigVscp)
        : m_trigKitp{trigKitp}
        , m_trigVscp{trigVscp} {}

    // METHODS
    AstVarScope* trigVscp() const { return m_trigVscp; }
    uint32_t nextLogicSeqNum() { return m_nLogicVertices++; }
    bool isTriggered() const { return m_trigKitp; }

    // The AstSenItem the given trigger index stands for, nullptr if none
    const AstSenItem* trigSenItemp(uint32_t index) const {
        return m_trigKitp->trigIdx2SenItem().at(index);
    }

    // Get the interned instance of the given domain
    const OrderDomain* domainp(const OrderTriggerSet& triggers) {
        std::vector<std::unique_ptr<OrderDomain>>& domainps = m_domains[triggers.hash()];
        for (const std::unique_ptr<OrderDomain>& internedp : domainps) {
            if (internedp->triggers() == triggers) return internedp.get();
        }
        domainps.emplace_back(new OrderDomain{triggers});
        m_nDomainTriggers += triggers.count();
        return domainps.back().get();
    }
    size_t nDomainTriggers() const { return m_nDomainTriggers; }
    const OrderDomain* domainp(const std::set<uint32_t>& triggers) {
        OrderTriggerSet set;
        for (const uint32_t index : triggers) set.insert(index);
        return domainp(set);
    }

    // Methods to add edges representing constraints, utilizing the type system to help us ensure
    // the graph remains bipartite.
    inline void addHardEdge(OrderLogicVertex* fromp, OrderVarVertex* top,
                            int weight) VL_MT_DISABLED;
    inline void addHardEdge(OrderVarVertex* fromp, OrderLogicVertex* top,
                            int weight) VL_MT_DISABLED;
    inline void addSoftEdge(OrderLogicVertex* fromp, OrderVarVertex* top,
                            int weight) VL_MT_DISABLED;
    inline void addSoftEdge(OrderVarVertex* fromp, OrderLogicVertex* top,
                            int weight) VL_MT_DISABLED;
};

//======================================================================
// Vertex types

class OrderEitherVertex VL_NOT_FINAL : public V3GraphVertex {
    VL_RTTI_IMPL(OrderEitherVertex, V3GraphVertex)
    // Event domain of vertex. For OrderLogicVertex this represents the conditions when the logic
    // block must be executed. For OrderVarVertex, this is the union of the domains of all the
    // OrderLogicVertex vertices that drive the variable. If initially set to nullptr (e.g.: all
    // OrderVarVertex and those OrderLogicVertices that represent combinational logic), then the
    // ordering algorithm will compute the domain automatically based on the edges representing
    // data-flow (those between OrderLogicVertex and OrderVarStdVertex), otherwise the domain is
    // as given (e.g.: for those OrderLogicVertices that represent clocked logic).
    const OrderDomain* m_domainp;

protected:
    // CONSTRUCTOR
    OrderEitherVertex(OrderGraph* graphp, const OrderDomain* domainp) VL_MT_DISABLED
        : V3GraphVertex{graphp},
          m_domainp{domainp} {}
    ~OrderEitherVertex() override = default;

public:
    // METHODS
    virtual bool domainMatters() = 0;

    // ACCESSORS
    const OrderDomain* domainp() const VL_MT_STABLE { return m_domainp; }
    void domainp(const OrderDomain* domainp) VL_MT_DISABLED {
#if VL_DEBUG
        UASSERT(!m_domainp, "Domain should only be set once");
#endif
        m_domainp = domainp;
    }
};

class OrderLogicVertex final : public OrderEitherVertex {
    VL_RTTI_IMPL(OrderLogicVertex, OrderEitherVertex)

public:
    // Variable access record
    struct VarAccess final {
        AstVarScope* m_vscp;  // The variable accessed
        VAccess m_access;  // The kind of access, as in the AST
    };

private:
    AstNodeProcedure* const m_nodep;  // The process this vertex represents
    AstScope* const m_scopep;  // Scope the logic is under
    const OrderDomain* const m_hybridp;  // Additional sensitivities for hybrid combinational logic
    const bool m_comb;  // Is from combinational logic
    const uint32_t m_seqNum;  // Position in input order
    // Every variable accessed by this logic, in order of first access, at most one record per
    // variable. Only populated for multi-threaded ordering.
    std::vector<VarAccess> m_varAccesses;

public:
    // CONSTRUCTOR
    OrderLogicVertex(OrderGraph* graphp, AstScope* scopep, const OrderDomain* domainp,
                     const OrderDomain* hybridp, AstNodeProcedure* nodep) VL_MT_DISABLED
        : OrderEitherVertex{graphp, domainp},
          m_nodep{nodep},
          m_scopep{scopep},
          m_hybridp{hybridp},
          m_comb{!domainp && !hybridp},
          m_seqNum{graphp->nextLogicSeqNum()} {
        UASSERT_OBJ(scopep, nodep, "Must not be null");
        UASSERT_OBJ(!(domainp && hybridp), nodep, "Cannot have bot domainp and hybridp set");
    }
    ~OrderLogicVertex() override = default;

    // METHODS
    bool domainMatters() override { return true; }

    // ACCESSORS
    AstNodeProcedure* nodep() const VL_MT_STABLE { return m_nodep; }
    AstScope* scopep() const VL_MT_STABLE { return m_scopep; }
    const OrderDomain* hybridp() const { return m_hybridp; }
    bool comb() const { return m_comb; }
    uint32_t seqNum() const { return m_seqNum; }
    const std::vector<VarAccess>& varAccesses() const { return m_varAccesses; }
    void addVarAccess(AstVarScope* vscp, VAccess access) {
        m_varAccesses.push_back({vscp, access});
    }

    // LCOV_EXCL_START // Debug code
    string name() const override VL_MT_STABLE {
        return (cvtToHex(m_nodep) + "\\n " + cvtToStr(nodep()->typeName()));
    }
    string dotShape() const override { return "rect"; }
    // LCOV_EXCL_STOP
};

class OrderVarVertex VL_NOT_FINAL : public OrderEitherVertex {
    VL_RTTI_IMPL(OrderVarVertex, OrderEitherVertex)
    AstVarScope* const m_vscp;  // Variable scope vertex represents

public:
    // CONSTRUCTOR
    OrderVarVertex(OrderGraph* graphp, AstVarScope* vscp) VL_MT_DISABLED
        : OrderEitherVertex{graphp, nullptr},
          m_vscp{vscp} {}
    ~OrderVarVertex() override = default;

    // ACCESSORS
    AstVarScope* vscp() const { return m_vscp; }

    // LCOV_EXCL_START // Debug code
    string dotShape() const override final { return "ellipse"; }
    virtual string nameSuffix() const VL_MT_SAFE = 0;
    string name() const override final VL_MT_STABLE {
        return cvtToHex(m_vscp) + " " + nameSuffix() + "\\n " + m_vscp->name();
    }
    // LCOV_EXCL_STOP
};

class OrderVarStdVertex final : public OrderVarVertex {
    VL_RTTI_IMPL(OrderVarStdVertex, OrderVarVertex)
public:
    // CONSTRUCTOR
    OrderVarStdVertex(OrderGraph* graphp, AstVarScope* vscp) VL_MT_DISABLED
        : OrderVarVertex{graphp, vscp} {}
    ~OrderVarStdVertex() override = default;

    // METHODS
    bool domainMatters() override { return true; }

    // LCOV_EXCL_START // Debug code
    string nameSuffix() const override VL_MT_SAFE { return ""; }
    string dotColor() const override { return "grey"; }
    // LCOV_EXCL_STOP
};

class OrderVarPreVertex final : public OrderVarVertex {
    VL_RTTI_IMPL(OrderVarPreVertex, OrderVarVertex)
public:
    // CONSTRUCTOR
    OrderVarPreVertex(OrderGraph* graphp, AstVarScope* vscp) VL_MT_DISABLED
        : OrderVarVertex{graphp, vscp} {}
    ~OrderVarPreVertex() override = default;

    // METHODS
    bool domainMatters() override { return false; }

    // LCOV_EXCL_START // Debug code
    string nameSuffix() const override VL_MT_SAFE { return "PRE"; }
    string dotColor() const override { return "green"; }
    // LCOV_EXCL_STOP
};

class OrderVarPostVertex final : public OrderVarVertex {
    VL_RTTI_IMPL(OrderVarPostVertex, OrderVarVertex)
public:
    // CONSTRUCTOR
    OrderVarPostVertex(OrderGraph* graphp, AstVarScope* vscp) VL_MT_DISABLED
        : OrderVarVertex{graphp, vscp} {}
    ~OrderVarPostVertex() override = default;

    // METHODS
    bool domainMatters() override { return false; }

    // LCOV_EXCL_START // Debug code
    string nameSuffix() const override VL_MT_SAFE { return "POST"; }
    string dotColor() const override { return "red"; }
    // LCOV_EXCL_STOP
};

class OrderVarPordVertex final : public OrderVarVertex {
    VL_RTTI_IMPL(OrderVarPordVertex, OrderVarVertex)
public:
    // CONSTRUCTOR
    OrderVarPordVertex(OrderGraph* graphp, AstVarScope* vscp) VL_MT_DISABLED
        : OrderVarVertex{graphp, vscp} {}
    ~OrderVarPordVertex() override = default;

    // METHODS
    bool domainMatters() override { return false; }

    // LCOV_EXCL_START // Debug code
    string nameSuffix() const override VL_MT_SAFE { return "PORD"; }
    string dotColor() const override { return "blue"; }
    // LCOV_EXCL_STOP
};

// Stands for a member read through a virtual interface, in every interface instance. Clocked
// logic doing such a read, directly or in a function it calls, points to this vertex, which
// points to the logic the PRE and POST vertices of the member point to. This orders the read like
// a direct read of the member in each instance, with edges linear in the readers and instances.
// Others order the combinational logic doing such a read after the commits of nonblocking
// assignments to the member. Members with the same commits share one. The commits point to it, and
// it points to the logic reading any of these members.
class OrderVarBarrierVertex final : public OrderVarVertex {
    VL_RTTI_IMPL(OrderVarBarrierVertex, OrderVarVertex)
public:
    // CONSTRUCTOR
    OrderVarBarrierVertex(OrderGraph* graphp, AstVarScope* vscp) VL_MT_DISABLED
        : OrderVarVertex{graphp, vscp} {}
    ~OrderVarBarrierVertex() override = default;

    // METHODS
    bool domainMatters() override { return false; }

    // LCOV_EXCL_START // Debug code
    string nameSuffix() const override VL_MT_SAFE { return "BARRIER"; }
    string dotColor() const override { return "orange"; }
    // LCOV_EXCL_STOP
};

//======================================================================
// Edge type

class OrderEdge final : public V3GraphEdge {
    VL_RTTI_IMPL(OrderEdge, V3GraphEdge)
    friend class OrderGraph;  // Only the OrderGraph can create these
    // CONSTRUCTOR
    OrderEdge(OrderGraph* graphp, OrderEitherVertex* fromp, OrderEitherVertex* top, int weight,
              bool cutable) VL_MT_DISABLED : V3GraphEdge{graphp, fromp, top, weight, cutable} {}
    ~OrderEdge() override = default;

    // LCOV_EXCL_START // Debug code
    string dotColor() const override { return cutable() ? "green" : "red"; }
    // LCOV_EXCL_STOP
};

//======================================================================
// Inline methods

void OrderGraph::addHardEdge(OrderLogicVertex* fromp, OrderVarVertex* top,
                             int weight) VL_MT_DISABLED {
    new OrderEdge{this, fromp, top, weight, /* cutable: */ false};
}
void OrderGraph::addHardEdge(OrderVarVertex* fromp, OrderLogicVertex* top,
                             int weight) VL_MT_DISABLED {
    new OrderEdge{this, fromp, top, weight, /* cutable: */ false};
}
void OrderGraph::addSoftEdge(OrderLogicVertex* fromp, OrderVarVertex* top,
                             int weight) VL_MT_DISABLED {
    new OrderEdge{this, fromp, top, weight, /* cutable: */ true};
}
void OrderGraph::addSoftEdge(OrderVarVertex* fromp, OrderLogicVertex* top,
                             int weight) VL_MT_DISABLED {
    new OrderEdge{this, fromp, top, weight, /* cutable: */ true};
}

#endif  // Guard
