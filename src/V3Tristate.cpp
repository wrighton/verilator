// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Deals with tristate logic
//
// Code available from: https://verilator.org
//
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2003-2027 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************
// V3Tristate's Transformations:
//
// Modify the design to expand tristate logic into its
// corresponding two state representation. At the lowest levels,
//
// In detail:
//
// Over each module, from child to parent:
//   Validate all net AstAlias statements for net-type compatibility and self or
//   duplicate direct bit-pair intervals (IEEE 1800-2023 10.11), and lower those
//   involving slices, concatenations, or inout ports (plus bare internal aliases
//   transitively sharing those nets) before any analysis of the netlist:
//     - Propagate slice endpoints across aligned slice pairs to partition each
//       touched net into atomic cut intervals, union aligned intervals into
//       equivalence classes, and choose one "canonical" representative slice per
//       class (IO before internal, lower declaration rank, then lower LSB).
//     - Rewrite references to non-canonical slices into canonical slices/concats,
//       delete fully merged child port pins, and record port-to-port mappings
//       for parent modules. Non-net or incompatible-net-type port connections,
//       primary IO rewrites, and AstVarXRefs to rewritten nets are reported as
//       UNSUPPORTED.
//     - After tristate insertion, emit continuous "shadow" assigns from canonical
//       slices back to rewritten internal nets so their values remain observable.
//     - Standalone bare internal aliases remain for V3LinkDot::linkDotScope
//       after validation.
//   Build a graph, connecting signals together so we can propagate tristates
//     Variable becomes tristate with
//       VAR->isInout
//       VAR->isPullup/isPulldown (converted to AstPullup/AstPulldown
//       BufIf0/1
//   All variables on the LHS need to become tristate when there is:
//       CONST-> with Z value on the RHS of an assignment
//       AstPin with lower connection a tristate
//       A tristate signal on the RHS
//       (this can't generally be determined until that signal is resolved)
//   When LHS becomes tristate, then mark all RHS nodes as tristate
//   so any tristate varrefs on the right will propagate.
//
// Walk graph's tristate indication on each logic block with tristates
// propagating downstream to every other logic block.
//
// Expressions that have Z in them are converted into two state
// drivers and corresponding output enable signals are generated.
// These enable signals get transformed and regenerated through any
// logic that they may go through until they hit the module level.  At
// the module level, all the output enable signals from what can be
// many tristate drivers are combined together to produce a single
// driver and output enable. If the signal propagates up into higher
// modules, then new ports are created for the signal with
// suffixes __en and __out. The original port is turned from an inout
// to an input and the __out port carries the output driver signal and
// the __en port carried the output enable for that driver.
//
// Interface nets: a net of an interface that other modules drive across hierarchy is resolved in
// its interface from the contributions, a value and an enable each, of the driving modules. Its
// own drivers, the continuous assignments in the interface where it is not tristate itself and the
// updates of the whole net from the clockvar of a clocking block output there, become
// contributions too when their values cannot be 'z (TristateMayZVisitor); else the net
// keeps the lowering in which the external contributions replace them.
//
// Note 1800-2012 adds user defined resolution functions. This suggests
// long term this code should be scoped-based and resolve all nodes at once
// rather than hierarchically. If/when that is done, make sure to avoid
// duplicating vars and logic that is common between each instance of a
// module.
//
//----------------------------------------------------------------------
//
// Another thing done in this phase is signal strength handling.
//
// The following legacy non-interface route supports strengths in assignments and gates parsed
// as assignments (see verilog.y) when either case occurs:
// - it is possible to statically resolve all drivers,
// - all assignments that passed the static resolution have symmetric strengths (the same strength
// is related to both 0 and 1 values).
//
// It is possible to statically resolve all drivers when the strongest assignment has RHS marked as
// non-tristate. If the RHS is equal to z, that assignment has to be skipped. Since the value may
// be not known at Verilation time, cases with tristates on RHS can't be handled statically.
//
// Static resolution is split into 2 parts.
// First part can be done before tristate propagation. It is about removing assignments that are
// weaker or equally strong as the strongest assignment with constant on RHS that has all bits
// the same (equal to 0 or 1). It is done in the following way:
// - The assignment of value 0 (size may be greater than 1), that has greatest strength (the
// one corresponding to 0) of all other assignments of 0, has to be found.
// - The same is done for value '1 and strength corresponding to value 1.
// - The greater of these two strengths is chosen. If they are equal the one that corresponds
// to 1 is taken as the greatest.
// - All assignments, that have strengths weaker or equal to the one that was found before, are
// removed. They are the assignments with constants on the RHS and also all assignments that have
// both strengths non-greater that the one was found, because they are weaker no matter what is on
// RHS.
//
// Second part of static resolution is done after tristate propagation.
// At that moment it is known that some expressions can't be equal to z. The exact value is
// unknown (except the ones with constants that were handled before), so weaker of both strengths
// has to be taken into account. All weaker assignments can be safely removed. It is done in
// similar way to the first part:
// - The assignment with non-tristate RHS with the greatest weaker strength has to be found.
// - Then all not stronger assignments can be removed.
//
// All assignments that are stronger than the strongest with non-tristate RHS are then tried to be
// handled dynamically. On this legacy route, dynamic resolution requires symmetric strengths,
// except for the continuous drivers of packed nets described below.
// In this case, the exact value of the RHS doesn't matter. It only matters if it equals z or not.
// Such assignments are handled by changing the values to z of these bits that are overwritten by
// stronger assignments. Then all assignments can be aggregated as they would have equal strengths
// (by | on them and their __en expressions). To change the value to z, the RHS should be & with
// negation of __en expression of stronger assignments. Changing RHS's __en expression is not
// needed, because it will be then aggregated with __en expression of stronger assignments using |,
// so & with the negation can be safely skipped.
// So the values of overwritten bits are actually changed to 0, which doesn't affect stronger
// assignments, because | operation was used.
//
// Dynamic handling is implemented in the following way:
// - group the assignments by their strengths,
// - handle assignments of the same strength by aggregating values with |
// - assign results to var__strength and var__strength__en variables
// - aggregate the results:
// orp = orp | (var__strength & ~enp)
// enp = enp | var__strength__en,
// where orp is aggregated value and enp is aggregated __en value.
//
// A continuous driver of a packed net with unequal strengths for 0 and 1, which the route allows
// as the net's only assignment or from an output port whose drivers all share those strengths,
// is aggregated alone into DATA/EN first. Its EN&~DATA then joins the group of strength0 and its
// EN&DATA the group of strength1, so a pull or a driver of another strength resolves with each
// of its values.
//
// Ordinary non-wired, non-I/O interface NETs also retain each driver's computed DATA/EN and
// captured strength0/strength1. Asymmetric continuous drivers first split their enable into
// EN&~DATA at strength0 and EN&DATA at strength1. Within one module/target/instance/modport
// source context, actual-rank buckets then OR DATA&EN and EN, emitting one pair per occupied rank.
// Local rank pairs live in the interface; external pairs write interface contribution slots.
// The receiver masks weaker contributions per bit with cumulative higher-rank active enables.
// Equal-rank DATA uses the existing two-state OR approximation, not general X resolution.
// An instance is identified by its path from the module as V3LinkDot resolved it, so drivers in
// different named blocks or generate iterations reaching one instance share a source context;
// repeated instances of one driving module on one target can still share template slots.
//
// There is a possible problem with equally strong assignments, because multiple assignments with
// the same strength, but different values should result in x value, but these values are
// unsupported.
//
//----------------------------------------------------------------------
//
// Force and release of tristate nets (IEEE 1800-2023 10.6.2) use these terms:
//
// A force domain is the set of names one force or release of a net affects: a forced INOUT net
// port below the design top and its whole plain-wire connection, or an eligible forced INPUT
// net port and its connections, collapsed by optional port coercion (IEEE 1800-2023 23.3.3.7).
// A domain pin shares the DATA and ENABLE of its connection instead of adding a driver.
//
// A read enable is the resolved ENABLE of a net, received through an extra input port by a
// module that does not resolve that net itself: __en of an INPUT, __ren of a forced INOUT, or
// __VpinReadEn of an INOUT relay. Readers of the port and force values taken from it use it to
// see which bits are high impedance. The __en output of an INOUT instead carries only the
// module's own drive contribution.
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3Tristate.h"

#include "V3Case.h"
#include "V3Const.h"
#include "V3Graph.h"
#include "V3Inst.h"
#include "V3Stats.h"
#include "V3VNUserAllocator.h"

#include <array>
#include <functional>
#include <map>
#include <optional>
#include <queue>
#include <set>
#include <tuple>
#include <unordered_map>

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################

class TristateBaseVisitor VL_NOT_FINAL : public VNVisitor {
public:
    // METHODS
};

//######################################################################
// Graph support classes

class TristateVertex final : public V3GraphVertex {
    VL_RTTI_IMPL(TristateVertex, V3GraphVertex)
    AstNode* const m_nodep;  // Node this vertex represents
    bool m_isTristate = false;  // Logic indicates a tristate
    bool m_feedsTri = false;  // Propagates to a tristate node (on RHS)
    bool m_processed = false;  // Tristating was cleaned up
    bool m_ifaceXrefDriver = false;  // Hierarchical reference driving an interface net
public:
    TristateVertex(V3Graph* graphp, AstNode* nodep)
        : V3GraphVertex{graphp}
        , m_nodep{nodep} {}
    ~TristateVertex() override = default;
    // ACCESSORS
    AstNode* nodep() const VL_MT_STABLE { return m_nodep; }
    const AstVar* varp() const { return VN_CAST(nodep(), Var); }
    string name() const override {
        return ((isTristate() ? "tri\\n"
                 : feedsTri() ? "feed\\n"
                              : "-\\n")
                + (nodep()->prettyTypeNameQ() + " " + cvtToHex(nodep())));
    }
    string dotColor() const override {
        return (varp() ? (isTristate() ? "darkblue"
                          : feedsTri() ? "blue"
                                       : "lightblue")
                       : (isTristate() ? "darkgreen"
                          : feedsTri() ? "green"
                                       : "lightgreen"));
    }
    FileLine* fileline() const override { return nodep()->fileline(); }
    bool isTristate() const VL_MT_SAFE { return m_isTristate; }
    void isTristate(bool flag) { m_isTristate = flag; }
    bool feedsTri() const VL_MT_SAFE { return m_feedsTri; }
    void feedsTri(bool flag) { m_feedsTri = flag; }
    bool processed() const { return m_processed; }
    void processed(bool flag) { m_processed = flag; }
    bool ifaceXrefDriver() const { return m_ifaceXrefDriver; }
    void ifaceXrefDriver(bool flag) { m_ifaceXrefDriver = flag; }
};

//######################################################################

class TristateGraph final {
    // NODE STATE
    //   AstVar::user4p         -> TristateVertex* for variable being built
    // VNUser4InUse     m_inuser4;   // In visitor below

    // TYPES
public:
    using VarVec = std::vector<AstVar*>;

private:
    // MEMBERS
    V3Graph m_graph;  // Logic graph

public:
    // CONSTRUCTORS
    TristateGraph() { clearAndCheck(); }
    virtual ~TristateGraph() { clearAndCheck(); }
    VL_UNCOPYABLE(TristateGraph);

private:
    // METHODS

    TristateVertex* makeVertex(AstNode* nodep) {
        TristateVertex* vertexp = reinterpret_cast<TristateVertex*>(nodep->user4p());
        if (!vertexp) {
            UINFO(6, "         New vertex " << nodep);
            vertexp = new TristateVertex{&m_graph, nodep};
            nodep->user4p(vertexp);
        }
        return vertexp;
    }

    // METHODS - Graph optimization
    void graphWalkRecurseFwd(TristateVertex* vtxp, int level) {
        // Propagate tristate forward to all sinks
        // For example if on a CONST, propagate through CONCATS to ASSIGN
        // to LHS VARREF of signal to tristate
        if (!vtxp->isTristate()) return;  // tristate involved
        if (vtxp->user() == 1) return;
        vtxp->user(1);  // Recursed
        UINFO(9, "  Mark tri " << level << "  " << vtxp);
        if (!vtxp->varp()) {  // not a var where we stop the recursion
            for (V3GraphEdge& edge : vtxp->outEdges()) {
                TristateVertex* const vvertexp = static_cast<TristateVertex*>(edge.top());
                // Doesn't hurt to not check if already set, but by doing so when we
                // print out the debug messages, we'll see this node at level 0 instead.
                if (!vvertexp->isTristate()) {
                    vvertexp->isTristate(true);
                    graphWalkRecurseFwd(vvertexp, level + 1);
                }
            }
        } else {
            // A variable is tristated.  Find all of the LHS VARREFs that
            // drive this signal; they now need tristate drivers
            for (V3GraphEdge& edge : vtxp->inEdges()) {
                TristateVertex* const vvertexp = static_cast<TristateVertex*>(edge.fromp());
                // A hierarchical reference driving an interface net is one of its drivers too
                const AstNodeVarRef* const refp = vvertexp->ifaceXrefDriver()
                                                      ? VN_AS(vvertexp->nodep(), NodeVarRef)
                                                      : VN_CAST(vvertexp->nodep(), VarRef);
                if (refp) {
                    if (refp->access().isWriteOrRW()
                        // Doesn't hurt to not check if already set, but by doing so when we
                        // print out the debug messages, we'll see this node at level 0 instead.
                        && !vvertexp->isTristate()) {
                        vvertexp->isTristate(true);
                        graphWalkRecurseFwd(vvertexp, level + 1);
                    }
                }
            }
        }
    }
    void graphWalkRecurseBack(TristateVertex* vtxp, int level) {
        // Called only on a tristate node; propagate a feedsTri attribute "backwards"
        // towards any driving nodes, i.e. from a LHS VARREF back to a driving RHS VARREF
        // This way if the RHS VARREF is also tristated we'll connect the
        // enables up to the LHS VARREF. Otherwise if not marked
        // feedsTri() we'll drop the LHS' enables, if any
        if (!(vtxp->isTristate() || vtxp->feedsTri())) return;  // tristate involved
        if (vtxp->user() == 3) return;
        vtxp->user(3);  // Recursed
        UINFO(9, "  Mark feedstri " << level << "  " << vtxp);
        if (!vtxp->varp()) {  // not a var where we stop the recursion
            for (V3GraphEdge& edge : vtxp->inEdges()) {
                TristateVertex* const vvertexp = static_cast<TristateVertex*>(edge.fromp());
                // Doesn't hurt to not check if already set, but by doing so when we
                // print out the debug messages, we'll see this node at level 0 instead.
                if (!vvertexp->feedsTri()) {
                    vvertexp->feedsTri(true);
                    graphWalkRecurseBack(vvertexp, level + 1);
                }
            }
        }
    }

public:
    // METHODS
    bool empty() const { return m_graph.empty(); }
    void clearAndCheck() {
        for (V3GraphVertex& vtx : m_graph.vertices()) {
            const TristateVertex& vvertex = static_cast<TristateVertex&>(vtx);
            if (vvertex.isTristate() && !vvertex.processed()) {
                // Not v3errorSrc as no reason to stop the world
                vvertex.nodep()->v3warn(E_UNSUPPORTED, "Unsupported tristate construct"
                                                       " (in graph; not converted): "
                                                           << vvertex.nodep()->prettyTypeNameQ());
            }
        }
        m_graph.clear();
        AstNode::user4ClearTree();  // Wipe all node user4p's that point to vertexes
    }
    void graphWalk(AstNodeModule* nodep) {
        UINFO(9, " Walking " << nodep);
        for (V3GraphVertex& vtx : m_graph.vertices()) {
            graphWalkRecurseFwd(static_cast<TristateVertex*>(&vtx), 0);
        }
        for (V3GraphVertex& vtx : m_graph.vertices()) {
            graphWalkRecurseBack(static_cast<TristateVertex*>(&vtx), 0);
        }
        if (dumpGraphLevel() >= 9) m_graph.dumpDotFilePrefixed("tri_pos__" + nodep->name());
    }
    void associate(AstNode* fromp, AstNode* top) {
        new V3GraphEdge{&m_graph, makeVertex(fromp), makeVertex(top), 1};
    }
    void deleteVerticesFromSubtreeRecurse(AstNode* nodep) {
        if (!nodep) return;
        // Skip vars, because they may be connected to more than one varref
        if (!VN_IS(nodep, Var)) {
            TristateVertex* const vertexp = reinterpret_cast<TristateVertex*>(nodep->user4p());
            if (vertexp) vertexp->unlinkDelete(&m_graph);
        }
        if (AstNode* const refp = nodep->op1p()) deleteVerticesFromSubtreeRecurse(refp);
        if (AstNode* const refp = nodep->op2p()) deleteVerticesFromSubtreeRecurse(refp);
        if (AstNode* const refp = nodep->op3p()) deleteVerticesFromSubtreeRecurse(refp);
        if (AstNode* const refp = nodep->op4p()) deleteVerticesFromSubtreeRecurse(refp);
    }
    void setTristate(AstNode* nodep) { makeVertex(nodep)->isTristate(true); }
    void setIfaceXrefDriver(AstNode* nodep) { makeVertex(nodep)->ifaceXrefDriver(true); }
    bool isGraphed(const AstNode* nodep) const { return nodep->user4p(); }
    bool isTristate(const AstNode* nodep) {
        const TristateVertex* const vertexp = reinterpret_cast<TristateVertex*>(nodep->user4p());
        return vertexp && vertexp->isTristate();
    }
    bool isDriven(const AstNode* nodep) {
        const TristateVertex* const vertexp = reinterpret_cast<TristateVertex*>(nodep->user4p());
        return vertexp && !vertexp->inEmpty();
    }
    bool feedsTri(const AstNode* nodep) {
        const TristateVertex* const vertexp = reinterpret_cast<TristateVertex*>(nodep->user4p());
        return vertexp && vertexp->feedsTri();
    }
    void didProcess(AstNode* nodep, bool quiet = false) {
        if (TristateVertex* const vertexp = reinterpret_cast<TristateVertex*>(nodep->user4p())) {
            // We don't warn if no vertexp->isTristate() as the creation
            // process makes midling nodes that don't have it set
            vertexp->processed(true);
        } else if (!quiet) {
            // Not v3errorSrc as no reason to stop the world
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported tristate construct (not in propagation graph): "
                              << nodep->prettyTypeNameQ());
        }
    }
    // ITERATOR METHODS
    VarVec tristateVars() {
        // Return all tristate variables
        VarVec v;
        for (const V3GraphVertex& vtx : m_graph.vertices()) {
            const TristateVertex& vvertex = static_cast<const TristateVertex&>(vtx);
            if (vvertex.isTristate()) {
                if (AstVar* const nodep = VN_CAST(vvertex.nodep(), Var)) v.push_back(nodep);
            }
        }
        return v;
    }
};

//######################################################################
// Read a packed output stream back in the child's bit order after changing it to an input.
class TristateStreamReadVisitor final : public VNVisitor {
    // VISITORS
    void visit(AstNodeStream* nodep) override {
        iterateChildren(nodep);
        if (!nodep->lhsp()->dtypep()->skipRefp()->isIntegralOrPacked()) return;
        AstNodeExpr* const fromp = V3Const::constifyEdit(nodep->lhsp()->unlinkFrBack());
        if (VN_IS(nodep, StreamL)) {
            // Reading back packs the target again, the inverse of the unpack into it
            // (IEEE 1800-2023 11.4.14.2, 11.4.14.3)
            nodep->lhsp(fromp);
        } else {
            nodep->replaceWith(fromp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

    // CONSTRUCTORS
    TristateStreamReadVisitor() = default;

public:
    // METHODS
    static void apply(AstNodeExpr* const nodep) {
        TristateStreamReadVisitor visitor;
        visitor.iterateAndNextNull(nodep);
    }
};

// Given a node, flip variable references from LValue to RValue (i.e. make it an input).
// See also V3LinkLValue::linkLValueSet.
class TristatePinVisitor final : public TristateBaseVisitor {
    TristateGraph& m_tgraph;  // Tristate graph being updated
    const bool m_lvalue;  // Flip to be an LVALUE
    // VISITORS
    // AstNodeVarRef, not just AstVarRef: a cross-hierarchy pin expression into an
    // interface (.pin(iface.net)) is an AstVarXRef and needs the same access flip.
    void visit(AstNodeVarRef* nodep) override {
        UASSERT_OBJ(!nodep->access().isRW(), nodep, "Tristate unexpected on R/W access flip");
        if (m_lvalue && !nodep->access().isWriteOrRW()) {
            UINFO(9, "  Flip-to-LValue " << nodep);
            nodep->access(VAccess::WRITE);
        } else if (!m_lvalue && !nodep->access().isReadOnly()) {
            UINFO(9, "  Flip-to-RValue " << nodep);
            nodep->access(VAccess::READ);
            // Mark the ex-output as tristated
            UINFO(9, "  setTristate-subpin " << nodep->varp());
            m_tgraph.setTristate(nodep->varp());
        }
    }
    void visit(AstArraySel* nodep) override {
        // Doesn't work because we'd set lvalue on the array index's var
        UASSERT_OBJ(!m_lvalue, nodep, "ArraySel conversion to output, under tristate node");
        iterateChildren(nodep);
    }
    void visit(AstSliceSel* nodep) override {
        // Doesn't work because we'd set lvalue on the array index's var
        UASSERT_OBJ(!m_lvalue, nodep, "SliceSel conversion to output, under tristate node");
        iterateChildren(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    TristatePinVisitor(AstNode* nodep, TristateGraph& tgraph, bool lvalue)
        : m_tgraph(tgraph)  // Need () or GCC 4.8 false warning
        , m_lvalue{lvalue} {
        iterate(nodep);
    }
    ~TristatePinVisitor() override = default;
};

//######################################################################
// Finds which of the given variables may be 'z after tristate lowering, i.e. are written from or
// connected to a value that may be 'z. Writes of clockvars are also followed in tasks, functions,
// classes and members.

class TristateMayZVisitor final : public VNVisitorConst {
    using WriteVars = std::vector<std::pair<uint32_t, uint32_t>>;  // (write, variable index)

    const std::function<bool(AstVar*)> m_isSource;  // Whether a variable may be 'z
    // Clockvars to track in all writes, and whether tristate lowering made each tristate
    const std::unordered_map<AstVar*, bool>& m_clockvarps;
    std::vector<AstVar*> m_varps;  // Variables in writes
    std::unordered_map<const AstVar*, uint32_t> m_indexes;  // Index of each in m_varps
    WriteVars m_writtenVars;  // Variables written by each write
    WriteVars m_readVars;  // Variables read by each write
    std::vector<uint32_t> m_seeds;  // Clockvars that may be 'z whatever they are written from
    std::vector<AstVar*> m_writtenCvps;  // Clockvars written by the current write
    std::vector<bool> m_mayZ;  // Per variable, whether written a value that may be 'z
    uint32_t m_writes = 0;  // Number of writes
    uint32_t m_write = 0;  // Current write
    bool m_inLhs = false;  // In the written side of the current write
    bool m_inWrite = false;  // In a write
    bool m_inHidden = false;  // In a task, function or class
    bool m_inInitial = false;  // In an initializer

    uint32_t indexOf(AstVar* varp) {
        const auto pair = m_indexes.emplace(varp, m_varps.size());
        if (pair.second) m_varps.push_back(varp);
        return pair.first->second;
    }
    void visitWrite(AstNode* lhsp, AstNode* rhsp) {
        VL_RESTORER(m_inLhs);
        VL_RESTORER(m_inWrite);
        VL_RESTORER(m_write);
        VL_RESTORER_CLEAR(m_writtenCvps);
        m_write = m_writes++;
        m_inWrite = true;
        m_inLhs = true;
        iterateAndNextConstNull(lhsp);
        m_inLhs = false;
        iterateAndNextConstNull(rhsp);
    }
    void visit(AstNodeAssign* nodep) override { visitWrite(nodep->lhsp(), nodep->rhsp()); }
    void visit(AstPin* nodep) override {
        if (nodep->modVarp()->isInput()) {
            visitWrite(nullptr, nodep->exprp());
            m_writtenVars.emplace_back(m_writes - 1, indexOf(nodep->modVarp()));
        } else {
            visitWrite(nodep->exprp(), nullptr);
            m_readVars.emplace_back(m_writes - 1, indexOf(nodep->modVarp()));
        }
    }
    void visitRef(AstVar* varp, VAccess access) {
        if (!m_inWrite) return;
        if (!m_inLhs) {
            m_readVars.emplace_back(m_write, indexOf(varp));
        } else if (access.isWriteOrRW()) {
            const auto it = m_clockvarps.find(varp);
            if (it == m_clockvarps.end() ? m_inHidden : m_inInitial) return;
            m_writtenVars.emplace_back(m_write, indexOf(varp));
            if (it == m_clockvarps.end()) return;
            m_writtenCvps.push_back(varp);
            if (it->second) m_seeds.push_back(indexOf(varp));
        }
    }
    void visit(AstNodeVarRef* nodep) override { visitRef(nodep->varp(), nodep->access()); }
    void visit(AstMemberRef* nodep) override {
        if (m_clockvarps.count(nodep->varp())
            || (m_inWrite && !m_inLhs && !m_writtenCvps.empty())) {
            visitRef(nodep->varp(), nodep->access());
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstConst* nodep) override {
        // A 'z constant left after lowering in a write of a clockvar has no enable
        if (!m_inWrite || !nodep->num().hasZ()) return;
        for (AstVar* const varp : m_writtenCvps) m_seeds.push_back(indexOf(varp));
    }
    void visitHidden(AstNode* nodep) {
        VL_RESTORER(m_inHidden);
        m_inHidden = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstClass* nodep) override { visitHidden(nodep); }
    void visit(AstNodeFTask* nodep) override { visitHidden(nodep); }
    void visit(AstInitialStatic* nodep) override {
        VL_RESTORER(m_inInitial);
        m_inInitial = true;
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    // Group the pairs by write or by variable: the others of key k are at
    // [startr[k], startr[k + 1]) in othersr
    static void group(const WriteVars& pairs, size_t keys, bool byWrite,
                      std::vector<uint32_t>& startr, std::vector<uint32_t>& othersr) {
        startr.assign(keys + 1, 0);
        for (const auto& pair : pairs) ++startr[(byWrite ? pair.first : pair.second) + 1];
        for (size_t key = 0; key < keys; ++key) startr[key + 1] += startr[key];
        std::vector<uint32_t> nexts{startr};
        othersr.resize(pairs.size());
        for (const auto& pair : pairs) {
            othersr[nexts[byWrite ? pair.first : pair.second]++]
                = byWrite ? pair.second : pair.first;
        }
    }

public:
    TristateMayZVisitor(AstNetlist* nodep, std::function<bool(AstVar*)> isSource,
                        const std::unordered_map<AstVar*, bool>& clockvarps,
                        const std::vector<AstVar*>& queryps)
        : m_isSource{isSource}
        , m_clockvarps{clockvarps} {
        iterateConst(nodep);
        const size_t vars = m_varps.size();
        // The variables the given ones depend on: read by writes of them, transitively
        std::vector<uint32_t> writesStart, writesOf;  // Writes of each variable
        std::vector<uint32_t> readStart, readOf;  // Variables read by each write
        group(m_writtenVars, vars, false, writesStart, writesOf);
        group(m_readVars, m_writes, true, readStart, readOf);
        std::vector<bool> needed(vars);
        std::vector<uint32_t> work;
        for (AstVar* const varp : queryps) {
            const auto it = m_indexes.find(varp);
            if (it == m_indexes.end() || needed[it->second]) continue;
            needed[it->second] = true;
            work.push_back(it->second);
        }
        while (!work.empty()) {
            const uint32_t var = work.back();
            work.pop_back();
            for (uint32_t i = writesStart[var]; i < writesStart[var + 1]; ++i) {
                const uint32_t write = writesOf[i];
                for (uint32_t j = readStart[write]; j < readStart[write + 1]; ++j) {
                    if (needed[readOf[j]]) continue;
                    needed[readOf[j]] = true;
                    work.push_back(readOf[j]);
                }
            }
        }
        // Propagate 'z from the sources among them through their writes
        std::vector<uint32_t> readersStart, readersOf;  // Writes reading each variable
        std::vector<uint32_t> writtenStart, writtenOf;  // Variables written by each write
        group(m_readVars, vars, false, readersStart, readersOf);
        group(m_writtenVars, m_writes, true, writtenStart, writtenOf);
        m_mayZ.assign(vars, false);
        for (const uint32_t var : m_seeds) {
            if (!needed[var] || m_mayZ[var]) continue;
            m_mayZ[var] = true;
            work.push_back(var);
        }
        for (uint32_t var = 0; var < vars; ++var) {
            if (needed[var] && m_isSource(m_varps[var])) work.push_back(var);
        }
        while (!work.empty()) {
            const uint32_t var = work.back();
            work.pop_back();
            for (uint32_t i = readersStart[var]; i < readersStart[var + 1]; ++i) {
                const uint32_t write = readersOf[i];
                for (uint32_t j = writtenStart[write]; j < writtenStart[write + 1]; ++j) {
                    const uint32_t written = writtenOf[j];
                    if (!needed[written] || m_mayZ[written]) continue;
                    m_mayZ[written] = true;
                    work.push_back(written);
                }
            }
        }
    }
    // Whether one of the given variables is written from or connected to a value that may be 'z
    bool isWrittenMayZ(AstVar* varp) const {
        const auto it = m_indexes.find(varp);
        return it != m_indexes.end() && m_mayZ[it->second];
    }
};

//######################################################################

// V3LinkLevel puts the wrapper at level 1 and the wrapped design tops at level 2. These
// retain their primary-INOUT ABI.
static constexpr int DESIGN_TOP_LEVEL = 2;

// A net, or a port declared without a port kind that is a net of the default net type
// (IEEE 1800-2023 23.2.2.3), taken as a wire unless `default_nettype is none
static bool forceIsNet(const AstVar* varp) {
    return varp->isNetOrNetPort()
           && (varp->isNet() || !varp->fileline()->warnIsOff(V3ErrorCode::I_DEF_NETTYPE_WIRE));
}

// Whether the check of the force values of portp, which relied on the variables of queriedps,
// relied on one of affectedps; each set shared by checks is looked at once, see setDepends
static bool
dependsOn(const std::unordered_map<const AstVar*, V3TristateForcePorts::VarSets>& queriedps,
          const AstVar* portp, const std::unordered_set<const AstVar*>& affectedps,
          std::unordered_map<const void*, bool>& setDepends) {
    if (affectedps.empty()) return false;
    const auto it = queriedps.find(portp);
    if (it == queriedps.end()) return true;
    for (const auto& setp : it->second) {
        const auto pair = setDepends.emplace(setp.get(), false);
        if (pair.second) {
            for (const AstVar* const varp : *setp) {
                if (affectedps.count(varp)) {
                    pair.first->second = true;
                    break;
                }
            }
        }
        if (pair.first->second) return true;
    }
    return false;
}

// Wire or tri net of instantiating module modp a pin connects whole to a wire or tri port, both
// packed and of the same type, with no delay, drive strength, or public access, the net not
// forceable or folded to a constant, else nullptr
static AstVar* forceNetp(const AstPin* pinp, const AstNodeModule* modp,
                         const AstNodeModule* cellModp) {
    // In an interface, an inout port of an interface joins only an inout port of the outer one. So
    // does in a module a port a force of an interface reaches, see joinForcedPorts. A force of
    // some with driver strengths is reported, see rejectJoinedStrengths.
    const AstVarRef* const outerRefp = VN_CAST(pinp->exprp(), VarRef);
    const bool relayed = outerRefp && outerRefp->varp()->isForceRelay();
    const bool ifaceInout
        = pinp->modVarp()->declDirection() == VDirection::INOUT
          && (VN_IS(cellModp, Iface) ? (VN_IS(modp, Iface) || relayed)
                                     : (pinp->modVarp()->isForceRelay() && relayed));
    const auto plainNet = [&](const AstVar* varp) {
        return (varp->varType().isWireNet() || varp->varType() == VVarType::TRIWIRE
                || (varp->varType().isPort() && forceIsNet(varp)))
               && !varp->delayp() && (ifaceInout || !varp->hasStrengthAssignment())
               && !varp->isSigPublic();
    };
    const AstVar* const portp = pinp->modVarp();
    const AstVarRef* const refp = VN_CAST(pinp->exprp(), VarRef);
    AstVar* const netp = refp ? refp->varp() : nullptr;
    // A port of modp, as a pin references only variables of its module, if not a design top,
    // whose inputs are driven from outside the design
    const bool inputChain = netp && netp->isInput() && netp->declDirection() == VDirection::INPUT
                            && !netp->isFuncLocalSticky() && modp->level() > DESIGN_TOP_LEVEL;
    const bool plain = netp && plainNet(netp) && plainNet(portp)
                       && (ifaceInout ? netp->declDirection() == VDirection::INOUT
                                      : !netp->isIO() || inputChain)
                       && portp->dtypep()->skipRefp()->isIntegralOrPacked()
                       && netp->dtypep()->skipRefp()->sameTree(portp->dtypep()->skipRefp())
                       && !netp->isForceable() && !netp->isConst();
    return plain ? netp : nullptr;
}

// Whether a value is a constant containing z bits, or a condition selecting one, as a tristate
// driver is
static bool drivesZ(const AstNodeExpr* exprp) {
    if (const AstConst* const constp = VN_CAST(exprp, Const)) return constp->num().hasZ();
    const AstCond* const condp = VN_CAST(exprp, Cond);
    return condp && (drivesZ(condp->thenp()) || drivesZ(condp->elsep()));
}

// Reasons a force is reported unsupported, see rejectUnmodeledForcePorts
constexpr const char* FORCE_INTO_STRENGTHS = "into a net with drivers of other strengths";
constexpr const char* FORCE_NOT_PLAIN = "through a connection that is not one plain net";
constexpr const char* FORCE_HIER_DRIVEN = "into a net a hierarchical reference also drives";
constexpr const char* FORCE_RELEASED_ELSEWHERE
    = "into a net released through a port a hierarchical reference also drives";

// Bounds of the search for ports fed from inout ports, which past any of them finds fewer ports:
// runs of a value, bits a run needs, and steps, fixed plus a number per node of the netlist.
constexpr size_t FORCE_MAX_PIECES = 4096;
constexpr size_t FORCE_MAX_REQS = 64;
constexpr size_t FORCE_WORK_FIXED = 1 << 17;
constexpr size_t FORCE_WORK_SCALE = 8;

// Steps of the search; each loop takes its steps before their work and stops once past the limit
class ForceWork final {
    size_t m_used = 0;  // Steps taken
    size_t m_limit = 0;  // Steps allowed

public:
    explicit ForceWork(size_t limit)
        : m_limit{limit} {}
    // Take n steps; false once past the limit, as is every later call
    bool charge(size_t n = 1) {
        m_used += n;
        return m_used <= m_limit;
    }
    bool over() const { return m_used > m_limit; }
    size_t used() const { return m_used; }
    size_t limit() const { return m_limit; }
};

// A run of bits lo + i of a value, carrying bit reqLo + i * step (step 1, -1, or 0 for one bit
// copied) of each requirement's variable; it carries an inout port's value when all of them do
struct ForceReq final {
    const AstVar* varp;
    uint32_t lo;
    int32_t step;
    bool operator<(const ForceReq& rhs) const {
        return std::tie(varp, lo, step) < std::tie(rhs.varp, rhs.lo, rhs.step);
    }
    bool operator==(const ForceReq& rhs) const {
        return varp == rhs.varp && lo == rhs.lo && step == rhs.step;
    }
    // Bit of the variable carried to offset `offset` of the run
    uint32_t at(uint64_t offset) const {
        return static_cast<uint32_t>(lo + static_cast<int64_t>(offset) * step);
    }
};
// Sort requirements and remove duplicates
static void forceNormalizeReqs(std::vector<ForceReq>& reqs) {
    std::sort(reqs.begin(), reqs.end());
    reqs.erase(std::unique(reqs.begin(), reqs.end()), reqs.end());
}
struct ForcePiece final {
    uint32_t lo = 0;
    uint32_t len = 0;
    std::vector<ForceReq> reqs;  // Sorted, without duplicates
};
// The runs of a value, disjoint and sorted by lo, at most FORCE_MAX_PIECES once merged, else it
// carries none; each sub-expression has an allowance of its own, which can be conservative
class ForcePieces final {
    ForceWork* m_workp;  // Steps of the search
    size_t m_budget;  // Runs that may still be added
    bool m_overflowed = false;  // Past its runs, so carries none

public:
    std::vector<ForcePiece> runs;
    explicit ForcePieces(ForceWork& work, size_t budget = FORCE_MAX_PIECES)
        : m_workp{&work}
        , m_budget{budget} {}
    // Pieces for a sub-expression, with an allowance of their own
    ForcePieces sub() const { return ForcePieces{*m_workp}; }
    ForceWork& work() const { return *m_workp; }
    // Whether no more runs can be found, by overflow or the search's limit
    bool stopped() const { return m_overflowed || m_workp->over(); }
    bool overflowed() const { return m_overflowed; }
    void overflow() { m_overflowed = true; }
    // Add a run, taking its steps unless the caller took them
    void push(ForcePiece&& piece, bool charged = false) {
        if (stopped() || (!charged && !m_workp->charge(1 + piece.reqs.size()))) return;
        if (!piece.len || piece.reqs.empty()) return;
        if (piece.reqs.size() > FORCE_MAX_REQS) return;  // Carries none
        // Merge with the previous run where it continues each requirement
        if (!runs.empty() && uint64_t{runs.back().lo} + runs.back().len == piece.lo
            && runs.back().reqs.size() == piece.reqs.size()) {
            ForcePiece& last = runs.back();
            std::vector<int32_t> steps;
            for (size_t i = 0; i < last.reqs.size(); ++i) {
                const ForceReq& a = last.reqs[i];
                const ForceReq& b = piece.reqs[i];
                const int64_t delta = int64_t{b.lo} - a.lo;
                const int32_t step = last.len > 1                ? a.step
                                     : delta == 1 || delta == -1 ? static_cast<int32_t>(delta)
                                                                 : 0;
                if (a.varp != b.varp || !step || (last.len > 1 && b.lo != a.at(last.len))
                    || (piece.len > 1 && b.step != step)) {
                    steps.clear();
                    break;
                }
                steps.push_back(step);
            }
            if (!steps.empty()) {
                for (size_t i = 0; i < steps.size(); ++i) last.reqs[i].step = steps[i];
                forceNormalizeReqs(last.reqs);
                last.len += piece.len;
                return;
            }
        }
        if (!m_budget) {
            m_overflowed = true;
            return;
        }
        --m_budget;
        runs.push_back(std::move(piece));
    }
};

// Number of bits of varp whose drive state is tracked: its packed width, else none
static uint32_t forceCarryWidth(const AstVar* varp) {
    return varp->dtypep()->skipRefp()->isIntegralOrPacked() ? varp->width() : 0;
}

// Constant LSB of a select, or false
static bool forceSelLsb(const AstSel* selp, uint64_t& lsb) {
    const AstConst* const lsbp = VN_CAST(selp->lsbp(), Const);
    if (!lsbp || lsbp->num().isFourState() || !lsbp->num().fitsInUInt()) return false;
    lsb = lsbp->toUInt();
    return true;
}

// Append to outp the parts of runs in bits [lo, lo + len), moved to start at offset
static void forceCopyPieces(const ForcePieces& pieces, uint64_t lo, uint64_t len, uint64_t offset,
                            ForcePieces& outp) {
    if (pieces.overflowed()) outp.overflow();
    const std::vector<ForcePiece>& runs = pieces.runs;
    auto it = std::upper_bound(runs.begin(), runs.end(), lo,
                               [](uint64_t bit, const ForcePiece& piece) {
                                   return bit < uint64_t{piece.lo} + piece.len;
                               });
    for (; it != runs.end() && it->lo < lo + len; ++it) {
        if (outp.stopped() || !outp.work().charge(1 + it->reqs.size())) return;
        const uint64_t start = std::max<uint64_t>(it->lo, lo);
        const uint64_t end = std::min<uint64_t>(uint64_t{it->lo} + it->len, lo + len);
        ForcePiece copy{static_cast<uint32_t>(offset + start - lo),
                        static_cast<uint32_t>(end - start), it->reqs};
        for (ForceReq& req : copy.reqs) req.lo = req.at(start - it->lo);
        outp.push(std::move(copy), true);
    }
}

// Append to outp, at [lo, lo + len), the runs of one bit in pieces, each copying its bit
static void forceFillPieces(ForcePieces& pieces, uint64_t lo, uint64_t len, ForcePieces& outp) {
    for (ForcePiece& piece : pieces.runs) {
        if (outp.stopped() || !outp.work().charge(1 + piece.reqs.size())) return;
        for (ForceReq& req : piece.reqs) req.step = 0;
        forceNormalizeReqs(piece.reqs);
        outp.push({static_cast<uint32_t>(lo), static_cast<uint32_t>(len), std::move(piece.reqs)},
                  true);
    }
}

// Append to outp, at offset, the runs of nodep's value carrying variable bits (IEEE
// 1800-2023 11.4, 11.5.1): constant selects, concatenations, replications, extensions, streams,
// conditionals
static void forceCarryPieces(const AstNode* nodep, ForcePieces& outp, uint64_t offset) {
    if (outp.stopped() || !outp.work().charge()) return;
    const uint64_t width = std::max(nodep->width(), 0);
    if (const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
        const uint64_t len = std::min<uint64_t>(width, forceCarryWidth(refp->varp()));
        outp.push(
            {static_cast<uint32_t>(offset), static_cast<uint32_t>(len), {{refp->varp(), 0, 1}}});
    } else if (const AstSel* const selp = VN_CAST(nodep, Sel)) {
        uint64_t lsb;
        if (!forceSelLsb(selp, lsb)) return;
        ForcePieces fromPieces = outp.sub();
        forceCarryPieces(selp->fromp(), fromPieces, 0);
        forceCopyPieces(fromPieces, lsb, width, offset, outp);
    } else if (const AstConcat* const concatp = VN_CAST(nodep, Concat)) {
        forceCarryPieces(concatp->rhsp(), outp, offset);
        forceCarryPieces(concatp->lhsp(), outp, offset + std::max(concatp->rhsp()->width(), 0));
    } else if (const AstReplicate* const repp = VN_CAST(nodep, Replicate)) {
        const uint64_t srcWidth = std::max(repp->srcp()->width(), 0);
        if (!srcWidth) return;
        ForcePieces srcPieces = outp.sub();
        forceCarryPieces(repp->srcp(), srcPieces, 0);
        if (srcPieces.overflowed()) outp.overflow();
        if (srcPieces.runs.empty()) return;
        if (srcWidth == 1) {
            forceFillPieces(srcPieces, offset, width, outp);
            return;
        }
        for (uint64_t start = 0; start < width; start += srcWidth) {
            if (outp.stopped() || !outp.work().charge()) return;
            forceCopyPieces(srcPieces, 0, std::min(srcWidth, width - start), offset + start, outp);
        }
    } else if (const AstExtend* const extendp = VN_CAST(nodep, Extend)) {
        forceCarryPieces(extendp->lhsp(), outp, offset);
    } else if (const AstExtendS* const extendsp = VN_CAST(nodep, ExtendS)) {
        const uint64_t lhsWidth = std::max(extendsp->lhsp()->width(), 0);
        if (!lhsWidth) return;
        ForcePieces lhsPieces = outp.sub();
        forceCarryPieces(extendsp->lhsp(), lhsPieces, 0);
        forceCopyPieces(lhsPieces, 0, lhsWidth, offset, outp);
        if (width <= lhsWidth) return;
        // The sign bits copy the MSB
        ForcePieces signPieces = outp.sub();
        forceCopyPieces(lhsPieces, lhsWidth - 1, 1, 0, signPieces);
        forceFillPieces(signPieces, offset + lhsWidth, width - lhsWidth, outp);
    } else if (const AstCond* const condp = VN_CAST(nodep, Cond)) {
        ForcePieces thenPieces = outp.sub();
        ForcePieces elsePieces = outp.sub();
        forceCarryPieces(condp->thenp(), thenPieces, 0);
        forceCarryPieces(condp->elsep(), elsePieces, 0);
        if (thenPieces.overflowed() || elsePieces.overflowed()) outp.overflow();
        // Runs where both carry, needing what both need, in one sweep of both
        auto thenIt = thenPieces.runs.begin();
        auto elseIt = elsePieces.runs.begin();
        while (thenIt != thenPieces.runs.end() && elseIt != elsePieces.runs.end()) {
            if (outp.stopped() || !outp.work().charge()) return;
            const uint64_t thenEnd = uint64_t{thenIt->lo} + thenIt->len;
            const uint64_t elseEnd = uint64_t{elseIt->lo} + elseIt->len;
            const uint64_t start = std::max(thenIt->lo, elseIt->lo);
            const uint64_t end = std::min(thenEnd, elseEnd);
            if (start < end) {
                if (!outp.work().charge(thenIt->reqs.size() + elseIt->reqs.size())) return;
                ForcePiece piece{
                    static_cast<uint32_t>(offset + start), static_cast<uint32_t>(end - start), {}};
                for (const ForceReq& req : thenIt->reqs) {
                    piece.reqs.push_back({req.varp, req.at(start - thenIt->lo), req.step});
                }
                for (const ForceReq& req : elseIt->reqs) {
                    piece.reqs.push_back({req.varp, req.at(start - elseIt->lo), req.step});
                }
                forceNormalizeReqs(piece.reqs);
                outp.push(std::move(piece), true);
            }
            if (thenEnd <= elseEnd) {
                ++thenIt;
            } else {
                ++elseIt;
            }
        }
    } else if (const AstNodeStream* const streamp = VN_CAST(nodep, NodeStream)) {
        const AstConst* const slicep = VN_CAST(streamp->rhsp(), Const);
        if (static_cast<uint64_t>(std::max(streamp->lhsp()->width(), 0)) != width) return;
        ForcePieces srcPieces = outp.sub();
        forceCarryPieces(streamp->lhsp(), srcPieces, 0);
        if (VN_IS(streamp, StreamR)) {
            forceCopyPieces(srcPieces, 0, width, offset, outp);
            return;
        }
        if (srcPieces.overflowed()) outp.overflow();
        if (!slicep || slicep->num().isFourState() || !slicep->num().fitsInUInt()) return;
        // Slices from the LSB, the last one short, in reverse order, as V3Number::opStreamL
        const uint64_t slice = std::min<uint64_t>(slicep->toUInt(), width);
        if (!slice) return;
        std::vector<ForcePiece> moved;
        for (const ForcePiece& piece : srcPieces.runs) {
            if (outp.stopped()) return;
            if (slice == 1) {
                // Reversed bits: one run reversing each requirement
                if (!outp.work().charge(1 + piece.reqs.size())) return;
                ForcePiece reversed{
                    static_cast<uint32_t>(width - piece.lo - piece.len), piece.len, {}};
                for (const ForceReq& req : piece.reqs) {
                    reversed.reqs.push_back({req.varp, req.at(piece.len - 1), -req.step});
                }
                forceNormalizeReqs(reversed.reqs);
                moved.push_back(std::move(reversed));
                continue;
            }
            // Each slice of the run moves whole
            for (uint64_t start = piece.lo / slice * slice; start < uint64_t{piece.lo} + piece.len;
                 start += slice) {
                if (moved.size() == FORCE_MAX_PIECES) {
                    outp.overflow();
                    return;
                }
                if (!outp.work().charge(1 + piece.reqs.size())) return;
                const uint64_t outStart = width >= slice + start ? width - slice - start : 0;
                const uint64_t from = std::max<uint64_t>(start, piece.lo);
                const uint64_t to = std::min<uint64_t>(std::min(start + slice, width),
                                                       uint64_t{piece.lo} + piece.len);
                ForcePiece part{static_cast<uint32_t>(outStart + from - start),
                                static_cast<uint32_t>(to - from), piece.reqs};
                for (ForceReq& req : part.reqs) req.lo = req.at(from - piece.lo);
                moved.push_back(std::move(part));
            }
        }
        if (!outp.work().charge(moved.size())) return;
        std::sort(moved.begin(), moved.end(),
                  [](const ForcePiece& a, const ForcePiece& b) { return a.lo < b.lo; });
        for (ForcePiece& piece : moved) {
            if (outp.stopped()) return;
            piece.lo += static_cast<uint32_t>(offset);
            outp.push(std::move(piece));
        }
    }
}

// Bits [lo, lo + len) of a variable a writer writes
struct ForceRun final {
    const AstVar* varp;
    uint32_t lo;
    uint32_t len;
};

// Whether nodep is a target of module variables, constant selects wholly in range, or
// concatenations; if so, the runs it writes, LSB first, into runsp if given
static bool forceTargetRuns(const AstNode* nodep, std::vector<ForceRun>* runsp,
                            ForceWork* workp = nullptr) {
    if (workp && !workp->charge()) return false;
    // A concatenation may come wrapped in a replication of one
    while (const AstReplicate* const repp = VN_CAST(nodep, Replicate)) {
        const AstConst* const countp = VN_CAST(repp->countp(), Const);
        if (!countp || countp->num().isFourState() || countp->toUInt() != 1) break;
        nodep = repp->srcp();
    }
    if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
        const uint32_t width = forceCarryWidth(refp->varp());
        if (!width) return false;
        if (runsp) runsp->push_back({refp->varp(), 0, width});
        return true;
    } else if (const AstSel* const selp = VN_CAST(nodep, Sel)) {
        const AstVarRef* const refp = VN_CAST(selp->fromp(), VarRef);
        uint64_t lsb;
        if (!refp || !forceSelLsb(selp, lsb)
            || lsb + selp->widthConst() > forceCarryWidth(refp->varp())) {
            return false;
        }
        if (runsp) {
            runsp->push_back({refp->varp(), static_cast<uint32_t>(lsb),
                              static_cast<uint32_t>(selp->widthConst())});
        }
        return true;
    } else if (const AstConcat* const concatp = VN_CAST(nodep, Concat)) {
        return forceTargetRuns(concatp->rhsp(), runsp, workp)
               && forceTargetRuns(concatp->lhsp(), runsp, workp);
    }
    return false;
}

// Disjoint, sorted ranges [first, second) of bits
using ForceRanges = std::vector<std::pair<uint32_t, uint32_t>>;

// A set of bits of one variable, as disjoint ranges. Each range visited takes a step of work.
class ForceBitSet final {
    std::map<uint32_t, uint32_t> m_ranges;  // Start of each range, and its end
    // First range ending after bit
    std::map<uint32_t, uint32_t>::const_iterator after(uint32_t bit) const {
        auto it = m_ranges.upper_bound(bit);
        if (it != m_ranges.begin() && std::prev(it)->second > bit) --it;
        return it;
    }

public:
    bool empty() const { return m_ranges.empty(); }
    // Add [lo, hi), appending to newp the ranges not already in the set
    void add(uint32_t lo, uint32_t hi, ForceRanges& newp, ForceWork& work) {
        if (lo >= hi || !work.charge()) return;
        auto it = m_ranges.upper_bound(lo);
        if (it != m_ranges.begin() && std::prev(it)->second >= lo) --it;
        uint32_t newLo = lo;
        uint32_t newHi = hi;
        uint32_t at = lo;
        while (it != m_ranges.end() && it->first <= hi && work.charge()) {
            if (it->first > at) newp.emplace_back(at, it->first);
            at = std::max(at, it->second);
            newLo = std::min(newLo, it->first);
            newHi = std::max(newHi, it->second);
            it = m_ranges.erase(it);
        }
        if (at < hi) newp.emplace_back(at, hi);
        m_ranges.emplace(newLo, newHi);
    }
    // Append to outp the parts of [lo, hi) in the set
    void intersect(uint32_t lo, uint32_t hi, ForceRanges& outp, ForceWork& work) const {
        if (!work.charge()) return;
        for (auto it = after(lo); it != m_ranges.end() && it->first < hi && work.charge(); ++it) {
            outp.emplace_back(std::max(it->first, lo), std::min(it->second, hi));
        }
    }
    // Whether every bit of [lo, hi) is in the set
    bool covers(uint32_t lo, uint32_t hi) const {
        const auto it = after(lo);
        return it != m_ranges.end() && it->first <= lo && it->second >= hi;
    }
};

// For each bit of one variable, the number of writes of it, and of those carrying a value of an
// inout port, as runs of equal counts. Each run visited takes a step of work.
class ForceBitCounts final {
    // Start of each run, its writes and carrying writes, up to the next start
    std::map<uint32_t, std::pair<uint32_t, uint32_t>> m_runs;
    void split(uint32_t at) {
        auto it = m_runs.upper_bound(at);
        --it;
        if (it->first != at) m_runs.emplace(at, it->second);
    }

public:
    ForceBitCounts() { m_runs.emplace(0, std::make_pair(0, 0)); }
    void add(uint32_t lo, uint32_t hi, uint32_t writes, uint32_t carrying, ForceWork& work) {
        if (lo >= hi || !work.charge()) return;
        split(lo);
        split(hi);
        for (auto it = m_runs.find(lo); it->first < hi && work.charge(); ++it) {
            it->second.first += writes;
            it->second.second += carrying;
        }
    }
    // Append to outp the parts of [lo, hi) written, every write of which carries one, and, if
    // writes is given, with that many writes
    void carried(uint32_t lo, uint32_t hi, std::optional<uint32_t> writes, ForceRanges& outp,
                 ForceWork& work) const {
        if (!work.charge()) return;
        auto it = m_runs.upper_bound(lo);
        --it;
        for (; it != m_runs.end() && it->first < hi && work.charge(); ++it) {
            const auto next = std::next(it);
            const uint32_t end = next == m_runs.end() ? hi : std::min(next->first, hi);
            const uint32_t start = std::max(it->first, lo);
            const std::pair<uint32_t, uint32_t>& counts = it->second;
            if (start >= end || !counts.first || counts.second != counts.first
                || (writes && counts.first != *writes)) {
                continue;
            }
            if (!outp.empty() && outp.back().second == start) {
                outp.back().second = end;
            } else {
                outp.emplace_back(start, end);
            }
        }
    }
};

//######################################################################
// Ports whose connection in some instance a force domain cannot model: a net of the
// instantiating module whose value, high impedance included, comes through continuous
// assignments from a select of a net or port by an index with a side effect, whose enable
// cannot be formed without evaluating the index again. Only the lowering without force domains
// follows their drive state.

class TristateForceUnmodeledVisitor final : public VNVisitorConst {
    // Per module: nets assigned from each variable, nets whose value a force domain cannot
    // model, and the port connections of the module's instances
    // The left-hand variables of each continuous assignment, and the assignments that read
    // each variable, so a wide assignment costs its operands, not their product
    std::vector<std::vector<const AstVar*>> m_assignLhsps;
    std::unordered_map<const AstVar*, std::vector<size_t>> m_assignedFromps;
    std::vector<bool> m_assignDone;  // Assignments whose left-hand variables are propagated
    std::unordered_set<const AstVar*> m_unmodeledps;
    std::vector<const AstVar*> m_pendingps;  // Unmodeled nets to propagate
    std::vector<const AstPin*> m_pinps;
    V3TristateForcePorts& m_blocked;  // Output: ports kept off force domains

    void unmodeled(const AstVar* varp) {
        if (m_unmodeledps.emplace(varp).second) m_pendingps.push_back(varp);
    }
    void visit(AstNodeModule* nodep) override {
        m_assignLhsps.clear();
        m_assignedFromps.clear();
        m_unmodeledps.clear();
        m_pendingps.clear();
        m_pinps.clear();
        iterateChildrenConst(nodep);
        m_assignDone.assign(m_assignLhsps.size(), false);
        for (size_t index = 0; index < m_pendingps.size(); ++index) {
            const auto it = m_assignedFromps.find(m_pendingps[index]);
            if (it == m_assignedFromps.end()) continue;
            for (const size_t assignIndex : it->second) {
                if (m_assignDone[assignIndex]) continue;
                m_assignDone[assignIndex] = true;
                for (const AstVar* const lhsp : m_assignLhsps[assignIndex]) unmodeled(lhsp);
            }
        }
        for (const AstPin* const pinp : m_pinps) {
            const bool reached = pinp->exprp()->exists([this](const AstNodeVarRef* refp) {
                return m_unmodeledps.count(refp->varp()) != 0;
            });
            if (!reached) continue;
            const AstVar* const portp = pinp->modVarp();
            if (portp->isInout()) {
                m_blocked.inoutps.emplace(portp);
            } else {
                m_blocked.inputps.emplace(portp);
            }
            m_blocked.sideps.emplace(portp);
        }
    }
    void visit(AstAssignW* nodep) override {
        bool fromUnmodeled = false;
        std::vector<const AstVar*> readps;
        nodep->rhsp()->foreach([&](const AstNode* np) {
            const AstSel* const selp = VN_CAST(np, Sel);
            if (selp && !selp->lsbp()->isPure()
                && selp->fromp()->exists([](const AstNodeVarRef* refp) {
                       return refp->varp()->isNet() || refp->varp()->isIO();
                   })) {
                fromUnmodeled = true;
            }
            if (const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef)) {
                readps.push_back(refp->varp());
            }
        });
        const size_t assignIndex = m_assignLhsps.size();
        m_assignLhsps.emplace_back();
        nodep->lhsp()->foreach([&](const AstNodeVarRef* refp) {
            if (fromUnmodeled) unmodeled(refp->varp());
            m_assignLhsps.back().push_back(refp->varp());
        });
        for (const AstVar* const readp : readps) m_assignedFromps[readp].push_back(assignIndex);
    }
    void visit(AstPin* nodep) override {
        const AstVar* const portp = nodep->modVarp();
        if (portp && nodep->exprp() && (portp->isInout() || portp->isInput())) {
            m_pinps.push_back(nodep);
        }
    }
    // A class has no continuous assignment or port connection
    void visit(AstClass*) override {}
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    TristateForceUnmodeledVisitor(AstNetlist* nodep, V3TristateForcePorts& blocked)
        : m_blocked{blocked} {
        iterateConst(nodep);
    }

public:
    static void apply(AstNetlist* nodep, V3TristateForcePorts& blocked) {
        TristateForceUnmodeledVisitor{nodep, blocked};
    }
};

//######################################################################
// Writers of force values of input ports, for when they may be one net with their connections

class TristateForceWritersVisitor final : public VNVisitorConst {
    // How code writes a variable: a continuous assignment or a process, see Code; a clocking
    // block item; an initial block; a static initializer; a function or task, or class code; as
    // an input port, by its connection; by an output or inout port connection; by a force or a
    // procedural continuous assignment, live; or otherwise
    enum class Kind : uint8_t { CODE, CLOCKING, INITIAL, STATIC, TASK, IN, OUT, LIVE, OTHER };
    struct Write final {
        Kind kind;
        // The assignment, process, clocking item, function, task, pin or reference
        const AstNode* nodep;
        const AstNodeModule* modp;  // Of the code
    };
    struct Read final {
        const AstVar* varp;
        bool local;  // By a reference that is not hierarchical
    };
    // A call: of its target, and for a virtual method called not through super, its overrides
    struct Call final {
        const AstNodeFTask* taskp;
        bool dispatch;
    };
    // Of a continuous assignment or a process
    struct Code final {
        std::vector<Read> reads;  // What it reads
        std::vector<Call> calls;  // What it calls
        bool cycles = false;  // Has a cycle delay
    };
    // What the code of a write depends on within a time step, or why it is not followed
    struct Dep final {
        std::vector<const AstVar*> varps;
        std::string why;  // Empty if followed
        const Write* causep = nullptr;  // The code not followed
    };
    // A variable depending on the domain: the variable it depends on through, else the code
    // not followed writing it, else none as it may be written by unknown code
    struct Bad final {
        // cppcheck-suppress unusedStructMember  // Read through m_badps
        const AstVar* nextp;
        // cppcheck-suppress unusedStructMember  // Read through m_badps
        const Dep* depp;
    };
    // A randomization: the class of the object it randomizes, if any, the code calling it, and
    // whether it randomizes the random variables of the object, with no list of variables
    struct RandCall final {
        const AstClass* classp;
        Write caller;
        bool members;
    };
    using VarSet = std::unordered_set<const AstVar*>;
    const VarSet& m_domainps;  // Forced input ports and the nets they may be one net with
    std::unordered_map<const AstVar*, std::vector<Write>> m_writes;  // Of each variable
    // Of each written variable, the constant every write assigns, else nullptr
    std::unordered_map<const AstVar*, const AstConst*> m_constps;
    // Of each variable with a static initializer, its constant value, else nullptr
    std::unordered_map<const AstVar*, const AstConst*> m_initps;
    std::unordered_map<const AstNode*, Code> m_codes;  // Of each continuous assignment, process
    std::unordered_map<const AstNode*, const AstClocking*> m_clockings;  // Of each clocking item
    // Of each force and procedural continuous assignment, the code installing it
    std::unordered_map<const AstNode*, Write> m_installers;
    // Of each variable, the code forcing or releasing it whole, and in part
    std::unordered_map<const AstVar*, std::vector<Write>> m_forcerps;
    std::unordered_map<const AstVar*, std::vector<Write>> m_partForcerps;
    std::unordered_set<const AstVar*> m_xrefForcedps;  // Forced or released by reference
    // Variables connected through ports, each to another of them, all to one
    std::unordered_map<const AstVar*, const AstVar*> m_connectps;
    // Up to two variables forced or released that each group may be one net with, reached going
    // up, and going only down, once found
    struct Forced final {
        std::array<const AstVar*, 2> varps{};
        // Add varp, unless present or full; whether added
        bool add(const AstVar* varp) {
            for (const AstVar*& slotp : varps) {
                if (slotp == varp) return false;
                if (!slotp) {
                    slotp = varp;
                    return true;
                }
            }
            return false;
        }
    };
    std::unordered_map<const AstVar*, Forced> m_upForcedps;
    std::unordered_map<const AstVar*, Forced> m_downForcedps;
    bool m_grouped = false;
    // Instances of each module: the module and the multiplicity of each, by their parent
    std::unordered_map<const AstNodeModule*, std::vector<std::pair<const AstNodeModule*, int>>>
        m_parentps;
    std::unordered_map<const AstNodeModule*, int> m_instances;  // Of each module, up to two
    // Ports connected to a whole variable of the same width: the port, the variable and the
    // module of the port
    struct PortJoin final {
        const AstVar* portp;
        const AstVar* actualp;
        const AstNodeModule* modp;
        int count;  // Instances of the cell: two for an instance array
    };
    std::vector<PortJoin> m_joins;
    // Of each port of a module of more instances than one, the variables it is joined with, by
    // cells of how many instances, and the reverse: these join no two of those variables
    std::unordered_map<const AstVar*, std::vector<std::pair<const AstVar*, int>>> m_upCountps;
    std::unordered_map<const AstVar*, std::vector<const AstVar*>> m_downps;
    std::unordered_map<const AstVar*, std::vector<const AstVar*>> m_memberps;  // Of each group
    const AstNodeModule* m_cellModp = nullptr;  // Module of the cell the visit is in
    int m_cellCount = 0;  // Instances of the cell the visit is in
    std::vector<RandCall> m_randCalls;  // Randomizations
    // Variables of each class, and the classes derived from each class
    std::unordered_map<const AstClass*, std::vector<const AstVar*>> m_classVarps;
    std::unordered_map<const AstClass*, std::vector<const AstClass*>> m_derivedps;
    // Of each function, the variables other than its own it reads; functions with side effects
    std::unordered_map<const AstNodeFTask*, std::vector<Read>> m_funcReads;
    std::unordered_set<const AstNodeFTask*> m_impureps;
    // Constraints of each class, run by its randomizations
    std::unordered_map<const AstClass*, std::vector<const AstNode*>> m_constraintps;
    // Methods each method immediately overrides, and those immediately overriding it
    std::unordered_map<const AstNodeFTask*, const AstNodeFTask*> m_overriddenps;
    std::unordered_map<const AstNodeFTask*, std::vector<const AstNodeFTask*>> m_overrides;
    std::vector<std::pair<Write, Call>> m_siteCalls;  // Calls of functions and tasks
    // Code that may run, keyed by a function or task, a class for its initialization, or
    // m_exportps for the DPI exports; what each may call, a method also its overrides; those
    // code of a module other than initial blocks reaches, each with the code reaching it, and
    // the design code reaching the first ones
    std::unordered_map<const void*, std::vector<const void*>> m_callees;
    std::unordered_map<const void*, const void*> m_designps;
    std::unordered_map<const void*, const AstNode*> m_rootps;
    std::unordered_map<const AstClass*, std::vector<const AstClass*>> m_basesps;  // Of each class
    std::unordered_map<const AstClass*, std::unordered_map<std::string, const AstNodeFTask*>>
        m_methodps;
    std::unordered_map<const void*, const AstNodeFTask*> m_functionps;  // Functions, by key
    std::vector<const AstNodeFTask*> m_exportps;  // DPI exports
    std::vector<const AstNodeFTask*> m_importps;  // DPI imports
    // Of the code of each write: by its node, or by the write if not followed
    std::unordered_map<const void*, Dep> m_deps;
    std::unordered_map<const AstVar*, Bad> m_badps;  // Variables depending on the domain
    struct Items final {
        std::unordered_map<std::string, const AstNode*> cellps;  // Cells, by name
        std::unordered_map<std::string, const AstNode*> blockps;  // Generate blocks, by name
    };
    std::unordered_map<const AstNode*, Items> m_itemps;  // Of each list of items, once found
    // The statements of each module, once found
    std::unordered_map<const AstNodeModule*, std::unordered_set<const AstNode*>> m_stmtps;
    // The code reading each variable, and the variables each code writes
    std::unordered_map<const AstVar*, std::vector<const void*>> m_readersps;
    std::unordered_map<const void*, std::vector<const AstVar*>> m_writtenps;
    // Where checks record their sets of variables, if anywhere, and the set being recorded in
    V3TristateForcePorts::VarSets* m_queriedp = nullptr;
    std::shared_ptr<VarSet> m_notedp;
    // The checks of force values not depending on the port forced, by variable, path and module:
    // the variables each relied on, its result and why it failed
    struct ValueCheck final {
        std::shared_ptr<const VarSet> notedp;
        bool ok = false;
        // cppcheck-suppress unusedStructMember  // Read through m_valueChecks
        std::string why;
    };
    std::map<std::tuple<const AstVar*, std::string, const AstNodeModule*>, ValueCheck>
        m_valueChecks;
    bool m_userCode = false;  // $c code may write any variable
    bool m_inStd = false;  // In the standard package, whose $c code writes no design variable
    std::string m_why;  // Why the last check failed
    Write m_where{Kind::OTHER, nullptr, nullptr};  // Of writes where the visit is
    const AstNodeAssign* m_assignp = nullptr;  // Assignment whose target the visit is in
    Code* m_codep = nullptr;  // Of the continuous assignment or process the visit is in
    const AstNodeFTask* m_funcp = nullptr;  // Function the visit is in
    const AstClocking* m_clockingp = nullptr;  // Clocking block the visit is in
    bool m_randomArgs = false;  // In the arguments of a randomization, which it writes
    bool m_handle = false;  // At the handle a member is selected through

    // The value of a constant without x or z bits, a parameter or an enumeration item
    static const AstConst* constantOf(const AstNode* exprp) {
        if (const AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
            if (refp->varp()->isParam()) exprp = refp->varp()->valuep();
        } else if (const AstEnumItemRef* const refp = VN_CAST(exprp, EnumItemRef)) {
            exprp = refp->itemp()->valuep();
        }
        const AstConst* const constp = VN_CAST(exprp, Const);
        return constp && !constp->num().isFourState() ? constp : nullptr;
    }
    void addWrite(const AstNodeExpr* refp, const AstVar* varp, Kind kind) {
        const AstConst* const constp
            = m_assignp && m_assignp->lhsp() == refp ? constantOf(m_assignp->rhsp()) : nullptr;
        if (kind == Kind::STATIC) {
            m_initps[varp] = constp;
            return;
        }
        // A function keeps no state but in its own automatic variables, arguments and result
        if (m_funcp
            && (!varp->isFuncLocal()
                || (varp->lifetime().isStatic() && !varp->isIO() && !varp->isFuncReturn()))) {
            m_impureps.emplace(m_funcp);
        }
        m_writes[varp].push_back({kind, m_where.nodep ? m_where.nodep : refp, m_where.modp});
        const AstConst*& valuepr = m_constps.emplace(varp, constp).first->second;
        if (valuepr && (!constp || !constp->num().isCaseEq(valuepr->num()))) valuepr = nullptr;
    }
    void addRead(const AstVar* varp, bool local) {
        if (m_funcp && !varp->isFuncLocal()) m_funcReads[m_funcp].push_back({varp, local});
        if (!m_codep) return;
        m_codep->reads.push_back({varp, local});
    }
    void visitAs(AstNode* nodep, Kind kind, Code* codep) {
        VL_RESTORER(m_where);
        VL_RESTORER(m_codep);
        m_where = {kind, nodep, m_where.modp};
        m_codep = codep;
        iterateChildrenConst(nodep);
    }
    // The key of the code of a write or call: its function or task, or class initialization
    static const void* keyOf(const Write& write) {
        if (VN_IS(write.nodep, NodeFTask) || VN_IS(write.nodep, Constraint)) return write.nodep;
        return write.modp;
    }
    void addDesign(const void* keyp, const AstNode* rootp) {
        if (m_designps.emplace(keyp, nullptr).second) m_rootps[keyp] = rootp;
    }
    void addCall(const Write& caller, const void* keyp) {
        if (caller.kind == Kind::TASK) {
            m_callees[keyOf(caller)].push_back(keyp);
        } else if (caller.kind != Kind::INITIAL && caller.kind != Kind::STATIC) {
            addDesign(keyp, caller.nodep ? caller.nodep : caller.modp);
        }
    }
    // How code writes what it randomizes: as testbench code writes, else not followed
    static Kind randomKind(Kind kind) {
        return kind == Kind::INITIAL || kind == Kind::STATIC || kind == Kind::TASK ? kind
                                                                                   : Kind::OTHER;
    }

    void visit(AstNodeModule* nodep) override {
        VL_RESTORER(m_where);
        VL_RESTORER(m_inStd);
        m_where = {VN_IS(nodep, Class) ? Kind::TASK : Kind::OTHER, nullptr, nodep};
        m_inStd |= nodep == v3Global.rootp()->stdPackagep();
        if (const AstClass* const classp = VN_CAST(nodep, Class)) {
            for (const AstClassExtends* extp = classp->extendsp(); extp;
                 extp = VN_AS(extp->nextp(), ClassExtends)) {
                if (!extp->classp()) continue;
                m_basesps[classp].push_back(extp->classp());
                // Initializing an object initializes its base class
                if (!extp->isImplements()) m_callees[classp].push_back(extp->classp());
            }
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeFTask* nodep) override {
        VL_RESTORER(m_funcp);
        m_funcp = VN_IS(nodep, Func) ? nodep : nullptr;
        if (VN_IS(nodep, Func)) m_functionps.emplace(nodep, nodep);
        if (nodep->dpiExport()) m_exportps.push_back(nodep);
        if (nodep->dpiImport()) {
            m_impureps.emplace(nodep);
            m_importps.push_back(nodep);
        }
        const AstClass* const classp = VN_CAST(m_where.modp, Class);
        // A covergroup samples on its event
        if (classp && classp->isCovergroup()) addDesign(nodep, classp);
        if (classp && !nodep->isStatic() && !nodep->isConstructor()) {
            m_methodps[classp][nodep->name()] = nodep;
        }
        visitAs(nodep, Kind::TASK, nullptr);
    }
    // An event assigned to another triggers with it: whoever triggers either, untraced
    static bool isEvent(const AstNodeDType* dtypep) {
        const AstBasicDType* const basicp = dtypep ? dtypep->skipRefp()->basicp() : nullptr;
        return basicp && basicp->isEvent();
    }
    void untraced(const AstVar* varp, const AstNode* nodep) {
        m_writes[varp].push_back({Kind::OTHER, nodep, m_where.modp});
    }
    void visit(AstNodeAssign* nodep) override {
        if (isEvent(nodep->lhsp()->dtypep())) {
            nodep->foreach([&](const AstNodeVarRef* refp) { untraced(refp->varp(), nodep); });
            nodep->foreach([&](const AstMemberRef* refp) {
                if (refp->varp()) untraced(refp->varp(), nodep);
            });
        }
        iterateAndNextConstNull(nodep->rhsp());
        VL_RESTORER(m_assignp);
        m_assignp = nodep;
        iterateAndNextConstNull(nodep->lhsp());
        iterateAndNextConstNull(nodep->timingControlp());
    }
    void visit(AstAssignW* nodep) override {
        VL_RESTORER(m_where);
        VL_RESTORER(m_codep);
        m_where = {Kind::CODE, nodep, m_where.modp};
        m_codep = &m_codes[nodep];
        visit(static_cast<AstNodeAssign*>(nodep));
    }
    // Record the code forcing or releasing a variable whole, or in part, and whether any does
    // so through a hierarchical reference, perhaps of another instance
    void addForcer(const AstNode* lhsp) {
        if (const AstNodeVarRef* const refp = VN_CAST(lhsp, NodeVarRef)) {
            m_forcerps[refp->varp()].push_back(m_where);
            if (VN_IS(refp, VarXRef)) m_xrefForcedps.emplace(refp->varp());
        } else {
            lhsp->foreach([&](const AstNodeVarRef* refp) {
                m_partForcerps[refp->varp()].push_back(m_where);
            });
        }
    }
    // A force or a procedural continuous assignment, once installed, writes live
    void visitLive(AstNodeAssign* nodep) {
        VL_RESTORER(m_where);
        VL_RESTORER(m_codep);
        m_installers.emplace(nodep, m_where);
        if (VN_IS(nodep, AssignForce)) addForcer(nodep->lhsp());
        m_where = {Kind::LIVE, nodep, m_where.modp};
        m_codep = &m_codes[nodep];
        visit(nodep);
    }
    void visit(AstAssignForce* nodep) override { visitLive(nodep); }
    void visit(AstAssignCont* nodep) override { visitLive(nodep); }
    void visit(AstRelease* nodep) override {
        addForcer(nodep->lhsp());
        iterateChildrenConst(nodep);
    }
    void visit(AstConstraint* nodep) override {
        m_constraintps[VN_AS(m_where.modp, Class)].push_back(nodep);
        visitAs(nodep, Kind::TASK, nullptr);
    }
    // The event of a clocking block follows its clock
    void visit(AstClocking* nodep) override {
        VL_RESTORER(m_clockingp);
        m_clockingp = nodep;
        visitAs(nodep, Kind::CODE, &m_codes[nodep]);
    }
    void visit(AstClockingItem* nodep) override {
        m_clockings[nodep] = m_clockingp;
        // An input samples into its clocking variable
        if (!nodep->direction().isWritable() && nodep->varp()) {
            m_writes[nodep->varp()].push_back({Kind::CLOCKING, nodep, m_where.modp});
        }
        visitAs(nodep, Kind::CLOCKING, nullptr);
    }
    void visit(AstAlways* nodep) override { visitAs(nodep, Kind::CODE, &m_codes[nodep]); }
    void visit(AstAlwaysObserved* nodep) override { visitAs(nodep, Kind::CODE, &m_codes[nodep]); }
    // LCOV_EXCL_START -- V3AssertPre and V3Assert create these, after this visitor runs
    void visit(AstAlwaysReactive* nodep) override { visitAs(nodep, Kind::CODE, &m_codes[nodep]); }
    // LCOV_EXCL_STOP
    void visit(AstNodeProcedure* nodep) override { visitAs(nodep, Kind::OTHER, nullptr); }
    // Initializers of automatic variables run where they are declared
    void visit(AstInitialAutomatic* nodep) override { iterateChildrenConst(nodep); }
    void visit(AstInitial* nodep) override { visitAs(nodep, Kind::INITIAL, nullptr); }
    void visit(AstInitialStatic* nodep) override { visitAs(nodep, Kind::STATIC, nullptr); }
    void visit(AstDelay* nodep) override {
        if (m_codep && nodep->isCycleDelay()) m_codep->cycles = true;
        iterateChildrenConst(nodep);
    }
    // The representative of the variables a variable is connected with through ports
    const AstVar* netOf(const AstVar* varp) {
        const AstVar*& parentpr = m_connectps.emplace(varp, varp).first->second;
        if (parentpr != varp) parentpr = netOf(parentpr);
        return parentpr;
    }
    void visit(AstCell* nodep) override {
        m_parentps[nodep->modp()].emplace_back(m_where.modp, nodep->rangep() ? 2 : 1);
        VL_RESTORER(m_cellModp);
        VL_RESTORER(m_cellCount);
        m_cellModp = nodep->modp();
        m_cellCount = nodep->rangep() ? 2 : 1;
        iterateChildrenConst(nodep);
    }
    // The elaborated instances of a module, up to two
    int instances(const AstNodeModule* modp) {
        const auto it = m_instances.find(modp);
        if (it != m_instances.end()) return it->second;
        const auto parentsIt = m_parentps.find(modp);
        int count = parentsIt == m_parentps.end() ? 1 : 0;
        if (parentsIt != m_parentps.end()) {
            for (const auto& pair : parentsIt->second) {
                count = std::min(2, count + pair.second * instances(pair.first));
            }
        }
        return m_instances[modp] = count;
    }
    void visit(AstPin* nodep) override {
        // An input or inout port is written by its connection, an output or inout connection
        // by its port
        if (nodep->modVarp() && nodep->modVarp()->isNonOutput() && nodep->exprp()) {
            m_writes[nodep->modVarp()].push_back({Kind::IN, nodep->exprp(), m_where.modp});
        }
        // A connection of a variable of its module may make one net of both
        const AstVarRef* const refp = VN_CAST(nodep->exprp(), VarRef);
        const AstVar* const actualp = refp ? refp->varp() : nullptr;
        if (nodep->modVarp() && actualp && m_cellModp
            && actualp->dtypep()->skipRefp()->isIntegralOrPacked()
            && actualp->dtypep()->width() == nodep->modVarp()->dtypep()->width()) {
            m_joins.push_back({nodep->modVarp(), actualp, m_cellModp, m_cellCount});
        }
        visitAs(nodep, Kind::OUT, nodep->exprp() ? &m_codes[nodep->exprp()] : nullptr);
        // The value of an inout port comes from its connection, which it also writes
        if (nodep->modVarp() && nodep->modVarp()->isInout() && nodep->exprp()) {
            Code& code = m_codes[nodep->exprp()];
            nodep->exprp()->foreach([&](const AstNodeVarRef* refp) {
                code.reads.push_back({refp->varp(), VN_IS(refp, VarRef)});
            });
        }
    }
    void visit(AstNodeFTaskRef* nodep) override {
        // An event passed to a task or function may be triggered there
        for (const AstNode* argp = nodep->argsp(); argp; argp = argp->nextp()) {
            const AstArg* const pinp = VN_CAST(argp, Arg);
            if (!pinp || !pinp->exprp() || !isEvent(pinp->exprp()->dtypep())) continue;
            if (const AstNodeVarRef* const refp = VN_CAST(pinp->exprp(), NodeVarRef)) {
                untraced(refp->varp(), nodep);
            } else if (const AstMemberRef* const refp = VN_CAST(pinp->exprp(), MemberRef)) {
                if (refp->varp()) untraced(refp->varp(), nodep);
            } else {
                pinp->exprp()->foreach(
                    [&](const AstNodeVarRef* refp) { untraced(refp->varp(), nodep); });
                pinp->exprp()->foreach([&](const AstMemberRef* refp) {
                    if (refp->varp()) untraced(refp->varp(), nodep);
                });
            }
        }
        const AstNodeFTask* const taskp = nodep->taskp();
        const Call call{taskp, dispatches(nodep)};
        if (m_codep) m_codep->calls.push_back(call);
        if (taskp) m_siteCalls.emplace_back(m_where, call);
        // A constructor runs the initializers of its class
        const AstClassRefDType* const classDtp
            = VN_IS(nodep, New) && nodep->dtypep()
                  ? VN_CAST(nodep->dtypep()->skipRefp(), ClassRefDType)
                  : nullptr;
        if (classDtp) addCall(m_where, classDtp->classp());
        // The built-in randomize, of the standard package or with no code: of an object, or of
        // variables
        const AstNodeModule* const pkgp = nodep->classOrPackagep();
        const bool stdPkg = pkgp && pkgp == v3Global.rootp()->stdPackagep();
        if (nodep->name() == "randomize" && (stdPkg || !taskp || !taskp->stmtsp())) {
            const AstMethodCall* const callp = VN_CAST(nodep, MethodCall);
            const AstClassRefDType* const fromDtp
                = callp ? VN_CAST(callp->fromp()->dtypep()->skipRefp(), ClassRefDType) : nullptr;
            const AstClass* classp = fromDtp ? fromDtp->classp() : nullptr;
            if (!callp && !stdPkg) classp = VN_CAST(pkgp ? pkgp : m_where.modp, Class);
            m_randCalls.push_back({classp, m_where, !nodep->argsp()});
            VL_RESTORER(m_randomArgs);
            m_randomArgs = true;
            iterateAndNextConstNull(nodep->argsp());
        }
        iterateChildrenConst(nodep);
    }
    void visit(AstVar* nodep) override {
        const AstClass* const classp = VN_CAST(m_where.modp, Class);
        if (classp && !nodep->isFuncLocal()) m_classVarps[classp].push_back(nodep);
        // An event of a class, or initialized from another, is triggered by untraced code
        if (isEvent(nodep->dtypep()) && (classp || nodep->valuep())) untraced(nodep, nodep);
        iterateChildrenConst(nodep);
    }
    void visit(AstNodeVarRef* nodep) override {
        // The handle selecting a member is read only
        if (m_handle) return addRead(nodep->varp(), VN_IS(nodep, VarRef));
        if (m_randomArgs) addWrite(nodep, nodep->varp(), randomKind(m_where.kind));
        if (nodep->access().isWriteOrRW()) addWrite(nodep, nodep->varp(), m_where.kind);
        if (nodep->access().isReadOrRW()) addRead(nodep->varp(), VN_IS(nodep, VarRef));
    }
    void visit(AstMemberRef* nodep) override {
        if (nodep->varp() && m_randomArgs)
            addWrite(nodep, nodep->varp(), randomKind(m_where.kind));
        if (nodep->varp() && nodep->access().isWriteOrRW()) {
            addWrite(nodep, nodep->varp(), m_where.kind);
        }
        if (nodep->varp() && nodep->access().isReadOrRW()) addRead(nodep->varp(), false);
        VL_RESTORER(m_randomArgs);
        VL_RESTORER(m_handle);
        m_randomArgs = false;
        m_handle = VN_IS(nodep->fromp(), NodeVarRef);
        iterateChildrenConst(nodep);
    }
    void visit(AstNode* nodep) override {
        if ((VN_IS(nodep, CExprUser) || VN_IS(nodep, CStmtUser)) && !m_inStd) m_userCode = true;
        iterateChildrenConst(nodep);
    }

    // Whether a call may run the overrides of its target: of a virtual method, not through super
    static bool dispatches(const AstNodeFTaskRef* refp) {
        const AstNodeFTask* const taskp = refp->taskp();
        return taskp && taskp->classMethod() && !taskp->isStatic() && !taskp->isConstructor()
               && !refp->superReference();
    }
    // Whether a method is virtual: declared so, or overriding a virtual method
    bool isVirtual(const AstNodeFTask* taskp) const {
        for (; taskp; taskp = overridden(taskp)) {
            if (taskp->isVirtual()) return true;
        }
        return false;
    }
    const AstNodeFTask* overridden(const AstNodeFTask* taskp) const {
        const auto it = m_overriddenps.find(taskp);
        return it == m_overriddenps.end() ? nullptr : it->second;
    }
    // The functions and tasks a call may run
    void targetsOf(const Call& call, std::vector<const AstNodeFTask*>& targetps) const {
        if (!call.taskp) return;
        targetps.push_back(call.taskp);
        if (!call.dispatch || !isVirtual(call.taskp)) return;
        for (size_t index = targetps.size() - 1; index < targetps.size(); ++index) {
            const auto it = m_overrides.find(targetps[index]);
            if (it != m_overrides.end()) {
                targetps.insert(targetps.end(), it->second.begin(), it->second.end());
            }
        }
    }
    // Add the variables other than their own functions read, false if one has side effects
    // and its overrides
    bool funcReads(const std::vector<Call>& callps, std::vector<const AstVar*>& varps,
                   std::unordered_set<const void*>& seenr) {
        for (const Call& call : callps) {
            if (!call.taskp) return false;
            std::vector<const AstNodeFTask*> targetps;
            targetsOf(call, targetps);
            for (const AstNodeFTask* const taskp : targetps) {
                if (!funcReads(taskp, varps, seenr)) return false;
            }
        }
        return true;
    }
    // Add what code a call may run reads, false unless it is functions without side effects
    bool funcReads(const void* keyp, std::vector<const AstVar*>& varps,
                   std::unordered_set<const void*>& seenr) {
        const auto it = m_functionps.find(keyp);
        if (it == m_functionps.end() || m_impureps.count(it->second)) return false;
        if (!seenr.emplace(keyp).second) return true;
        for (const Read& read : m_funcReads[it->second]) varps.push_back(read.varp);
        for (const void* const calleep : m_callees[keyp]) {
            if (!funcReads(calleep, varps, seenr)) return false;
        }
        return true;
    }
    // Whether the code of a write is testbench code: an initial block, a static initializer, or
    // class code, a function or a task no code of a module other than initial blocks reaches
    bool testbench(const Write& write) const {
        return write.kind == Kind::INITIAL || write.kind == Kind::STATIC
               || (write.kind == Kind::TASK && !m_designps.count(keyOf(write)));
    }
    static std::string nameOf(const AstNode* nodep) {
        return nodep->prettyTypeNameQ() + " at " + nodep->fileline()->ascii();
    }
    static std::string at(const Write& write) {
        return " in " + write.modp->prettyNameQ() + " at " + write.nodep->fileline()->ascii();
    }
    // Why code is not followed, with what reaches a function or task from design code
    std::string describe(const Dep& dep) {
        const Write& write = *dep.causep;
        // cppcheck-suppress shadowFunction
        std::string why = dep.why + at(write);
        if (write.kind != Kind::TASK) return why;
        why += ", reached from ";
        for (const void* keyp = keyOf(write); keyp; keyp = m_designps.at(keyp)) {
            if (keyp == &m_exportps) {
                why += "DPI exports <- ";
            } else if (keyp != keyOf(write)) {
                why += nameOf(static_cast<const AstNode*>(keyp)) + " <- ";
            }
            const auto it = m_rootps.find(keyp);
            if (it != m_rootps.end()) return why + nameOf(it->second);
        }
        return why;  // LCOV_EXCL_LINE  // Each chain of design code ends at a root
    }
    // What the code of a write depends on within a time step: what a continuous assignment or
    // process reads, and the functions without side effects it calls read; for a clocking block
    // item, its clocking event and, for an output, what the processes driving it depend on
    static const void* depKey(const Write& write) {
        return write.kind == Kind::OTHER ? static_cast<const void*>(&write) : write.nodep;
    }
    const Dep& depOf(const Write& write) {
        const auto pair = m_deps.emplace(depKey(write), Dep{});
        Dep& dep = pair.first->second;
        if (!pair.second) return dep;
        dep.causep = &write;
        if (write.kind == Kind::CODE) {
            // All it reads, wherever
            const Code& code = m_codes[write.nodep];
            std::unordered_set<const void*> seen;
            for (const Read& read : code.reads) dep.varps.push_back(read.varp);
            if (code.cycles) dep.why = "written by a process with a cycle delay";
            if (!funcReads(code.calls, dep.varps, seen)) {
                dep.why = "written by code calling a task or a function with side effects";
            }
        } else if (write.kind == Kind::LIVE) {
            // What it reads, and what the code installing it depends on
            const Code& code = m_codes[write.nodep];
            std::unordered_set<const void*> seen;
            for (const Read& read : code.reads) dep.varps.push_back(read.varp);
            if (!funcReads(code.calls, dep.varps, seen)) {
                dep.why = "written by a force calling a task or a function with side effects";
            }
            const Write& installer = m_installers.at(write.nodep);
            if (installer.kind == Kind::CODE) {
                const Dep& installDep = depOf(installer);
                dep.varps.insert(dep.varps.end(), installDep.varps.begin(),
                                 installDep.varps.end());
                if (!installDep.why.empty()) {
                    dep.why = installDep.why;
                    dep.causep = installDep.causep;
                }
            } else if (!testbench(installer)) {
                dep.why = "written by a force installed by untraced code";
                dep.causep = &installer;
            }
        } else if (write.kind == Kind::CLOCKING) {
            const AstClockingItem* const itemp = VN_AS(write.nodep, ClockingItem);
            const AstClocking* const clockingp = m_clockings[itemp];
            const Code& code = m_codes[clockingp];
            std::unordered_set<const void*> seen;
            for (const Read& read : code.reads) dep.varps.push_back(read.varp);
            for (const AstSenItem* senp = clockingp->sentreep()->sensesp(); senp;
                 senp = VN_AS(senp->nextp(), SenItem)) {
                if (!senp->edgeType().anEdge()
                    || !(VN_IS(senp->sensp(), NodeVarRef) || VN_IS(senp->sensp(), MemberRef))) {
                    dep.why = "written by a clocking block on an event not on edges of a variable";
                }
            }
            if (!funcReads(code.calls, dep.varps, seen)) {
                dep.why = "written by a clocking block on an event calling a task or a function"
                          " with side effects";
            }
            const AstConst* const skewp = VN_CAST(itemp->skewp(), Const);
            if (!itemp->direction().isWritable()
                && (!skewp || (!skewp->num().is1Step() && skewp->num().isEqZero()))) {
                dep.why = "written by a clocking input sampled within the time step";
            }
            const auto drivesIt = m_writes.find(itemp->varp());
            if (!itemp->direction().isWritable() || drivesIt == m_writes.end()) return dep;
            for (const Write& drive : drivesIt->second) {
                if (drive.kind == Kind::CODE) {
                    // As any process: on all it reads
                    const Dep& driveDep = depOf(drive);
                    dep.varps.insert(dep.varps.end(), driveDep.varps.begin(),
                                     driveDep.varps.end());
                    if (!driveDep.why.empty()) {
                        dep.why = driveDep.why;
                        dep.causep = driveDep.causep;
                    }
                } else if (!testbench(drive)) {
                    dep.why = "written by a clocking block driven by untraced code";
                    dep.causep = &drive;
                }
            }
        } else if (write.kind == Kind::IN) {
            const Code& code = m_codes[write.nodep];
            std::unordered_set<const void*> seen;
            for (const Read& read : code.reads) dep.varps.push_back(read.varp);
            if (!funcReads(code.calls, dep.varps, seen)) {
                dep.why
                    = "connected to an expression calling a task or a function with side effects";
            }
        } else if (write.kind == Kind::OUT) {
            dep.varps.push_back(VN_AS(write.nodep, Pin)->modVarp());
        } else if (!testbench(write)) {
            dep.why = "written by untraced code";
        }
        return dep;
    }
    bool fail(const std::string& why) {
        m_why = why;
        return false;
    }
    bool known(const AstVar* varp) const {
        return !m_userCode && !varp->isSigPublic() && !varp->isForceable()
               && !m_domainps.count(varp);
    }
    std::string whyNot(const AstVar* varp) const {
        return varp->prettyNameQ()
               + (m_domainps.count(varp) ? ", a forced net or its connection"
                                         : ", which unknown code may write");
    }
    // The variables depending on the domain within a time step: reaching, through what the code
    // writing them depends on, a variable of the domain, written by unknown code, or written by
    // code not followed
    void findBad() {
        // The code reading each variable, and the variables each code writes
        std::unordered_map<const AstVar*, std::vector<const void*>>& readersps = m_readersps;
        std::unordered_map<const void*, std::vector<const AstVar*>>& writtenps = m_writtenps;
        std::vector<const AstVar*> pendingps;
        for (const auto& pair : m_writes) {
            for (const Write& write : pair.second) {
                const auto it = writtenps.find(depKey(write));
                const Dep& dep = depOf(write);
                if (it == writtenps.end()) {
                    for (const AstVar* const varp : dep.varps) {
                        readersps[varp].push_back(depKey(write));
                    }
                }
                writtenps[depKey(write)].push_back(pair.first);
                if (!dep.why.empty() && m_badps.emplace(pair.first, Bad{nullptr, &dep}).second) {
                    pendingps.push_back(pair.first);
                }
            }
        }
        for (const auto& pair : readersps) {
            if (!known(pair.first) && m_badps.emplace(pair.first, Bad{nullptr, nullptr}).second) {
                pendingps.push_back(pair.first);
            }
        }
        std::unordered_set<const void*> badCodeps;
        while (!pendingps.empty()) {
            const AstVar* const varp = pendingps.back();
            pendingps.pop_back();
            for (const void* const codep : readersps[varp]) {
                if (!badCodeps.emplace(codep).second) continue;
                for (const AstVar* const writtenp : writtenps[codep]) {
                    if (m_badps.emplace(writtenp, Bad{varp, nullptr}).second) {
                        pendingps.push_back(writtenp);
                    }
                }
            }
        }
    }
    // Record a variable a check of force values relies on not depending on the domain
    void note(const AstVar* varp) {
        if (m_notedp) m_notedp->emplace(varp);
    }
    // Whether a variable does not depend on the domain within a time step
    bool independent(const AstVar* varp) {
        note(varp);
        // cppcheck-suppress knownConditionTrueFalse  // fail records why, then gives false
        if (!m_badps.count(varp)) return known(varp) || fail(whyNot(varp));
        // Described for debug output only: describing the chain for each check reaching it
        // would cost the length of the chain each time
        if (debug() < 4) return fail("depends on the domain");
        std::string chain;
        for (; m_badps.at(varp).nextp; varp = m_badps.at(varp).nextp) {
            chain += varp->prettyNameQ() + " <- ";
        }
        const Dep* const depp = m_badps.at(varp).depp;
        return fail(chain + (depp ? varp->prettyNameQ() + ", " + describe(*depp) : whyNot(varp)));
    }
    // Whether a variable keeps the constant every write assigns, its initial value or a value
    // written independently of the domain
    bool fixedValue(const AstVar* varp) {
        note(varp);
        if (varp->isIO()) return fail(varp->prettyNameQ() + ", a port");
        const auto it = m_constps.find(varp);
        if (it != m_constps.end() && !it->second) {
            return fail(varp->prettyNameQ() + ", written other than with one constant");
        }
        const auto initIt = m_initps.find(varp);
        const bool initial
            = it == m_constps.end()
              || (initIt == m_initps.end()
                      ? !varp->dtypep()->skipRefp()->isFourstate() && it->second->num().isEqZero()
                      : initIt->second && initIt->second->num().isCaseEq(it->second->num()));
        return (initial && known(varp)) || independent(varp);
    }
    // A class and its base classes, and if derived, the classes derived from it
    std::vector<const AstClass*> family(const AstClass* classp, bool derived) const {
        std::vector<const AstClass*> classps{classp};
        std::unordered_set<const AstClass*> seenps{classp};
        for (const auto* linksp : {&m_basesps, derived ? &m_derivedps : nullptr}) {
            if (!linksp) break;
            std::vector<const AstClass*> pendingps{classp};
            while (!pendingps.empty()) {
                const auto it = linksp->find(pendingps.back());
                pendingps.pop_back();
                if (it == linksp->end()) continue;
                for (const AstClass* const linkp : it->second) {
                    if (!seenps.emplace(linkp).second) continue;
                    classps.push_back(linkp);
                    pendingps.push_back(linkp);
                }
            }
        }
        return classps;
    }
    // Whether a write is by a clocking block item depending only on independent variables
    bool clockedWrite(const Write& write) {
        if (write.kind != Kind::CLOCKING) return fail("written other than by clocking blocks");
        const Dep& dep = depOf(write);
        if (!dep.why.empty()) return fail(describe(dep));
        for (const AstVar* const varp : dep.varps) {
            if (!independent(varp)) return fail("clocking block" + at(write) + ": " + m_why);
        }
        return true;
    }

public:
    TristateForceWritersVisitor(AstNetlist* netlistp, const VarSet& domainps)
        : m_domainps{domainps} {
        iterateConst(netlistp);
        // A call of a method may reach its overrides
        for (const auto& basesPair : m_basesps) {
            for (const AstClass* const basep : basesPair.second) {
                m_derivedps[basep].push_back(basesPair.first);
            }
        }
        // The method of each name a method immediately overrides: of the nearest base class
        for (const auto& classPair : m_methodps) {
            for (const auto& methodPair : classPair.second) {
                std::vector<const AstClass*> pendingps{classPair.first};
                std::unordered_set<const AstClass*> seenps{classPair.first};
                while (!pendingps.empty()) {
                    const auto basesIt = m_basesps.find(pendingps.back());
                    pendingps.pop_back();
                    if (basesIt == m_basesps.end()) continue;
                    for (const AstClass* const basep : basesIt->second) {
                        if (!seenps.emplace(basep).second) continue;
                        const auto methodsIt = m_methodps.find(basep);
                        const auto it = methodsIt == m_methodps.end()
                                            ? classPair.second.end()
                                            : methodsIt->second.find(methodPair.first);
                        if (methodsIt == m_methodps.end() || it == methodsIt->second.end()) {
                            pendingps.push_back(basep);
                            continue;
                        }
                        m_overriddenps.emplace(methodPair.second, it->second);
                        m_overrides[it->second].push_back(methodPair.second);
                    }
                }
            }
        }
        for (const auto& pair : m_siteCalls) {
            std::vector<const AstNodeFTask*> targetps;
            targetsOf(pair.second, targetps);
            for (const AstNodeFTask* const taskp : targetps) addCall(pair.first, taskp);
        }
        // A randomization of an object writes its random variables, and those of its random
        // objects, and calls their pre_randomize and post_randomize (IEEE 1800-2023 18.6.2)
        for (const RandCall& call : m_randCalls) {
            std::vector<const AstClass*> classps;
            std::unordered_set<const AstClass*> seenps;
            if (call.classp) classps.push_back(call.classp);
            for (size_t index = 0; index < classps.size(); ++index) {
                for (const AstClass* const classp : family(classps[index], true)) {
                    if (!seenps.emplace(classp).second) continue;
                    for (const AstNode* const constraintp : m_constraintps[classp]) {
                        addCall(call.caller, constraintp);
                    }
                    const auto methodsIt = m_methodps.find(classp);
                    for (const char* const namep : {"pre_randomize", "post_randomize"}) {
                        if (methodsIt == m_methodps.end()) break;
                        const auto it = methodsIt->second.find(namep);
                        if (it != methodsIt->second.end()) addCall(call.caller, it->second);
                    }
                    for (const AstVar* const varp : m_classVarps[classp]) {
                        if (!call.members || !varp->isRand()) continue;
                        m_writes[varp].push_back({randomKind(call.caller.kind),
                                                  call.caller.nodep ? call.caller.nodep : varp,
                                                  call.caller.modp});
                        m_constps[varp] = nullptr;
                        // A random object, or an array of them
                        const AstNodeDType* dtp = varp->dtypep()->skipRefp();
                        while (dtp && !VN_IS(dtp, ClassRefDType) && dtp->subDTypep()) {
                            dtp = dtp->subDTypep()->skipRefp();
                        }
                        if (VN_IS(dtp, ClassRefDType)) {
                            classps.push_back(VN_AS(dtp, ClassRefDType)->classp());
                        }
                    }
                }
            }
        }
        m_callees[&m_exportps].assign(m_exportps.begin(), m_exportps.end());
        // A DPI import may call any DPI export
        for (const AstNodeFTask* const importp : m_importps) {
            m_callees[importp].push_back(&m_exportps);
        }
        // Also what those code other than testbench code reaches call
        std::vector<const void*> pendingps;
        for (const auto& pair : m_designps) pendingps.push_back(pair.first);
        while (!pendingps.empty()) {
            const void* const keyp = pendingps.back();
            pendingps.pop_back();
            for (const void* const calleep : m_callees[keyp]) {
                if (m_designps.emplace(calleep, keyp).second) pendingps.push_back(calleep);
            }
        }
        findBad();
    }
    const std::vector<Write>& writesOf(const AstVar* varp) const {
        static const std::vector<Write> s_none;
        const auto it = m_writes.find(varp);
        return it == m_writes.end() ? s_none : it->second;
    }
    // The cell or generate block of a name among items, in unnamed generate blocks included
    const AstNode* findItem(const AstNode* itemsp, const std::string& name, bool cell) {
        // The cells and named generate blocks of each list of items, indexed once
        auto pair = m_itemps.emplace(itemsp, Items{});
        if (pair.second) indexItems(itemsp, pair.first->second);
        const auto& namesp = cell ? pair.first->second.cellps : pair.first->second.blockps;
        const auto it = namesp.find(name);
        return it == namesp.end() ? nullptr : it->second;
    }
    // Index the cells and named generate blocks of itemsp, and of its unnamed generate blocks,
    // the first of each name
    static void indexItems(const AstNode* itemsp, Items& items) {
        for (const AstNode* nodep = itemsp; nodep; nodep = nodep->nextp()) {
            const AstGenBlock* const blockp = VN_CAST(nodep, GenBlock);
            if (VN_IS(nodep, Cell)) items.cellps.emplace(nodep->name(), nodep);
            if (blockp) items.blockps.emplace(nodep->name(), nodep);
            if (blockp && blockp->name().empty()) indexItems(blockp->itemsp(), items);
        }
    }
    // Whether varp, read through the hierarchical path dotted in the generate blocks inlined of
    // modp, is a variable of each instance of modp alone: a local variable, or a variable other
    // than a port of an instance modp declares, named directly
    bool ownPath(const AstVar* varp, const std::string& dotted, const std::string& inlined,
                 const AstNodeModule* modp) {
        if (!modp) return false;
        if (dotted.empty()) return true;
        if (varp->isIO() || dotted.find('.') != std::string::npos) return false;
        const AstNode* itemsp = modp->stmtsp();
        const std::string path = inlined.empty() ? dotted : inlined + "." + dotted;
        for (size_t pos = 0;;) {
            const size_t dot = path.find('.', pos);
            const AstNode* const foundp
                = findItem(itemsp, path.substr(pos, dot - pos), dot == std::string::npos);
            if (!foundp) return false;
            if (dot == std::string::npos) {
                const AstNodeModule* const cellModp = VN_AS(foundp, Cell)->modp();
                const auto pair = m_stmtps.emplace(cellModp, std::unordered_set<const AstNode*>{});
                if (pair.second) {
                    for (const AstNode* nodep = cellModp->stmtsp(); nodep;
                         nodep = nodep->nextp()) {
                        pair.first->second.emplace(nodep);
                    }
                }
                return pair.first->second.count(varp);
            }
            itemsp = VN_AS(foundp, GenBlock)->itemsp();
            pos = dot + 1;
        }
    }
    // Whether a force value of portp, varp, read through the hierarchical path dotted, may be
    // one net with the domain: written only by clocking blocks on independent clocks, and by
    // continuous assignments to the same reference reading only fixed variables, variables
    // written only by clocking blocks, and portp when the force is in modp, the module of portp
    // if it has the force, through a reference to a variable of the same instance alone
    bool forceValueOk(const AstVar* varp, const AstVar* portp, const std::string& dotted,
                      const std::string& inlined, const AstNodeModule* modp) {
        const auto key = std::make_tuple(varp, dotted + "|" + inlined, modp);
        const auto it = m_valueChecks.find(key);
        if (it != m_valueChecks.end()) {
            if (m_queriedp) m_queriedp->push_back(it->second.notedp);
            m_why = it->second.why;
            return it->second.ok;
        }
        const std::shared_ptr<VarSet> notedp = std::make_shared<VarSet>();
        bool portRead = false;
        bool ok;
        {
            VL_RESTORER_COPY(m_notedp);
            m_notedp = notedp;
            ok = checkForceValue(varp, portp, dotted, inlined, modp, portRead);
        }
        if (m_queriedp) m_queriedp->push_back(notedp);
        if (!portRead) m_valueChecks.emplace(key, ValueCheck{notedp, ok, m_why});
        return ok;
    }
    // Whether a force value is written only as forceValueOk requires; portRead when a write
    // reads an input port it may exempt, so the result depends on portp
    bool checkForceValue(const AstVar* varp, const AstVar* portp, const std::string& dotted,
                         const std::string& inlined, const AstNodeModule* modp, bool& portRead) {
        note(varp);
        if (!known(varp)) return fail("value " + whyNot(varp));
        for (const Write& write : writesOf(varp)) {
            if (write.kind == Kind::CLOCKING) {
                if (!clockedWrite(write)) return false;
                continue;
            }
            std::vector<const AstVar*> readps;
            std::unordered_set<const void*> seen;
            if (write.kind != Kind::CODE || !VN_IS(write.nodep, AssignW)
                || !funcReads(m_codes.at(write.nodep).calls, readps, seen)) {
                return fail("value written by unsupported code" + at(write));
            }
            const AstNodeExpr* lhsp = VN_AS(write.nodep, AssignW)->lhsp();
            while (const AstSel* const selp = VN_CAST(lhsp, Sel)) lhsp = selp->fromp();
            const AstVarXRef* const xrefp = VN_CAST(lhsp, VarXRef);
            const bool same = ownPath(varp, dotted, inlined, modp)
                              && (xrefp ? xrefp->dotted() : "") == dotted
                              && (xrefp ? xrefp->inlinedDots() : "") == inlined;
            for (const Read& read : m_codes.at(write.nodep).reads) {
                if (read.local && same && read.varp->isInput()) portRead = true;
                if (read.varp != portp || !read.local || !same) readps.push_back(read.varp);
            }
            for (const AstVar* const readp : readps) {
                // An operand written by clocking blocks, else a fixed variable
                const std::vector<Write>& writes = writesOf(readp);
                const bool clocked
                    = !writes.empty()
                      && std::all_of(writes.begin(), writes.end(),
                                     [](const Write& w) { return w.kind == Kind::CLOCKING; });
                if (clocked) note(readp);
                bool ok = clocked ? known(readp) || fail(whyNot(readp)) : fixedValue(readp);
                for (size_t index = 0; ok && clocked && index < writes.size(); ++index) {
                    ok = clockedWrite(writes[index]);
                }
                if (!ok) return fail("operand" + at(write) + ": " + m_why);
            }
        }
        return true;
    }
    // Join the ports of modules of one instance with their connections; collect the variables
    // forced or released that each group may be one net with, through ports of modules of more
    // instances than one up and down, but not from one connection of such a port to another
    void groupForced() {
        m_grouped = true;
        for (const PortJoin& join : m_joins) {
            if (instances(join.modp) > 1) {
                m_downps[join.actualp].push_back(join.portp);
                m_upCountps[join.portp].emplace_back(join.actualp, join.count);
            } else {
                m_connectps[netOf(join.actualp)] = netOf(join.portp);
            }
        }
        std::unordered_set<const AstVar*> varps;
        for (const auto& pair : m_connectps) varps.emplace(pair.first);
        for (const auto& pair : m_upCountps) varps.emplace(pair.first);
        for (const auto& pair : m_downps) varps.emplace(pair.first);
        for (const AstVar* const varp : varps) m_memberps[netOf(varp)].push_back(varp);
        // Through nets up and down, entering a port of a module of more instances than one from
        // one of its connections without leaving it up to the others. Each group takes at most
        // two variables, so each is visited at most twice for each direction.
        std::vector<std::tuple<const AstVar*, bool, const AstVar*>> pendingps;
        for (const auto* forcersp : {&m_forcerps, &m_partForcerps}) {
            for (const auto& pair : *forcersp) {
                if (m_upForcedps[netOf(pair.first)].add(pair.first)) {
                    pendingps.emplace_back(netOf(pair.first), true, pair.first);
                }
            }
        }
        while (!pendingps.empty()) {
            const AstVar* const groupp = std::get<0>(pendingps.back());
            const bool up = std::get<1>(pendingps.back());
            const AstVar* const forcedp = std::get<2>(pendingps.back());
            pendingps.pop_back();
            const auto membersIt = m_memberps.find(groupp);
            if (membersIt == m_memberps.end()) continue;
            for (const AstVar* const memberp : membersIt->second) {
                const auto downIt = m_downps.find(memberp);
                if (downIt != m_downps.end()) {
                    for (const AstVar* const portp : downIt->second) {
                        if (m_downForcedps[netOf(portp)].add(forcedp)) {
                            pendingps.emplace_back(netOf(portp), false, forcedp);
                        }
                    }
                }
                const auto upIt = m_upCountps.find(memberp);
                if (!up || upIt == m_upCountps.end()) continue;
                for (const auto& actualPair : upIt->second) {
                    if (m_upForcedps[netOf(actualPair.first)].add(forcedp)) {
                        pendingps.emplace_back(netOf(actualPair.first), true, forcedp);
                    }
                }
            }
        }
    }
    // Count the instances of a port of a module of more instances than one, varp, each of count
    // instances, joined with each group; false once two are joined with one
    bool sharedNet(const AstVar* varp, int count,
                   std::unordered_map<const AstVar*, int>& countps) {
        const auto it = m_upCountps.find(varp);
        if (it == m_upCountps.end()) return true;
        for (const auto& pair : it->second) {
            const int joinedCount = std::min(2, count * pair.second);
            int& countr = countps[netOf(pair.first)];
            countr = std::min(2, countr + joinedCount);
            if (countr > 1) return false;
            if (!sharedNet(pair.first, joinedCount, countps)) return false;
        }
        return true;
    }
    // Whether the code forcing or releasing portp, only whole, is testbench code or depends only
    // on variables not depending on the domain, and nothing forces or releases another variable
    // connected with portp through ports
    bool forcersOk(const AstVar* portp, const AstNodeModule* modp) {
        if (m_partForcerps.count(portp)) return fail("forced or released in part");
        // A reference may name the port of another instance of its module
        if (m_xrefForcedps.count(portp) && instances(modp) > 1) {
            return fail("forced or released through a hierarchical reference, of a module with"
                        " more than one instance");
        }
        if (!m_grouped) groupForced();
        // Instances of the port joined with one net share its force and release
        if (instances(modp) > 1) {
            std::unordered_map<const AstVar*, int> countps;
            if (!sharedNet(portp, 1, countps)) {
                return fail("forced or released in instances of the module joined with one net");
            }
        }
        std::vector<const AstVar*> forcedps;
        for (const auto* forcedMapp : {&m_upForcedps, &m_downForcedps}) {
            const auto forcedIt = forcedMapp->find(netOf(portp));
            if (forcedIt == forcedMapp->end()) continue;
            for (const AstVar* const forcedp : forcedIt->second.varps) {
                if (forcedp) forcedps.push_back(forcedp);
            }
        }
        for (const AstVar* const forcedp : forcedps) {
            if (forcedp == portp) continue;
            const auto it = m_forcerps.find(forcedp);
            const Write& write
                = it != m_forcerps.end() ? it->second.front() : m_partForcerps.at(forcedp).front();
            return fail("connected " + forcedp->prettyNameQ() + " forced or released" + at(write));
        }
        const auto it = m_forcerps.find(portp);
        if (it == m_forcerps.end()) return true;
        for (const Write& write : it->second) {
            if (testbench(write)) continue;
            if (write.kind != Kind::CODE) return fail("forced or released by untraced code");
            const Dep& dep = depOf(write);
            if (!dep.why.empty()) return fail("forced or released by " + describe(dep));
            for (const AstVar* const varp : dep.varps) {
                if (!independent(varp)) {
                    return fail("forced or released" + at(write) + ": " + m_why);
                }
            }
        }
        return true;
    }
    const std::string& why() const { return m_why; }
    // Record in queriedp the variables the checks that follow rely on, until nullptr
    void queried(V3TristateForcePorts::VarSets* queriedp) {
        m_queriedp = queriedp;
        m_notedp = queriedp ? std::make_shared<VarSet>() : nullptr;
        if (queriedp) queriedp->push_back(m_notedp);
    }
    // Of each variable, the code depending on it, by number, and of each code, what it writes
    void dependents(std::unordered_map<const AstVar*, std::vector<size_t>>& readersps,
                    std::vector<std::vector<const AstVar*>>& writtenps) const {
        std::unordered_map<const void*, size_t> numberps;
        for (const auto& pair : m_writtenps) {
            numberps.emplace(pair.first, writtenps.size());
            writtenps.push_back(pair.second);
        }
        for (const auto& pair : m_readersps) {
            std::vector<size_t>& codeps = readersps[pair.first];
            for (const void* const codep : pair.second) {
                const auto it = numberps.find(codep);
                if (it != numberps.end()) codeps.push_back(it->second);
            }
        }
    }
};

//######################################################################
// Forced input net ports that may be one net with all their connections

// A port whose read state can be supplied by its parent without resolving local drivers.
static bool isForceRhsReadInput(const AstVar* varp) {
    return varp->isInput() && varp->declDirection() == VDirection::INPUT
           && varp->dtypep()->skipRefp()->isIntegralOrPacked() && !varp->isFuncLocalSticky()
           && !varp->isPrimaryIO() && !varp->resolveWrittenInput() && !varp->isForced()
           && !varp->isForceable() && !varp->isSigPublic();
}

// Read-only module input used as a whole force value, a candidate for Eligible::rhsInputps
static AstVar* forceInputRhsVarp(const AstNodeExpr* exprp) {
    const AstVarRef* const refp = VN_CAST(exprp, VarRef);
    return refp && isForceRhsReadInput(refp->varp()) ? refp->varp() : nullptr;
}

// Visit the variables whose value nodep passes on, through selects, concatenations,
// replications, extensions, streams and conditions, which pass a z on, but not through
// other operators, which give x for z (IEEE 1800-2023 11.4); whether nodep has a z of its
// own, a constant with a z bit or a call of a function that has one
// Also, with 'all', nets read through a virtual interface, and those read by any other expression
// that is not known to give no z.
static bool passesZ(const AstNode* nodep, const std::function<void(const AstVar*)>& readp,
                    bool all = false) {
    if (const AstConst* const constp = VN_CAST(nodep, Const)) return constp->num().hasZ();
    if (const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
        readp(refp->varp());
        return false;
    }
    if (const AstSel* const selp = VN_CAST(nodep, Sel)) return passesZ(selp->fromp(), readp, all);
    if (const AstArraySel* const aselp = VN_CAST(nodep, ArraySel)) {
        return passesZ(aselp->fromp(), readp, all);
    }
    if (const AstStructSel* const sselp = VN_CAST(nodep, StructSel)) {
        return passesZ(sselp->fromp(), readp, all);
    }
    // A call may return the value of an argument or of a variable its function reads
    if (const AstNodeFTaskRef* const callp = VN_CAST(nodep, NodeFTaskRef)) {
        callp->foreach([&](const AstNodeVarRef* refp) { readp(refp->varp()); });
        if (!callp->taskp()) return false;
        callp->taskp()->foreach([&](const AstNodeVarRef* refp) {
            if (!refp->varp()->isFuncLocal()) readp(refp->varp());
        });
        return callp->taskp()->exists([](const AstConst* constp) { return constp->num().hasZ(); });
    }
    if (const AstCond* const condp = VN_CAST(nodep, Cond)) {
        const bool thenZ = passesZ(condp->thenp(), readp, all);
        return passesZ(condp->elsep(), readp, all) || thenZ;
    }
    if (const AstConcat* const concatp = VN_CAST(nodep, Concat)) {
        const bool lhsZ = passesZ(concatp->lhsp(), readp, all);
        return passesZ(concatp->rhsp(), readp, all) || lhsZ;
    }
    if (const AstReplicate* const repp = VN_CAST(nodep, Replicate)) {
        return passesZ(repp->srcp(), readp, all);
    }
    if (const AstNodeStream* const streamp = VN_CAST(nodep, NodeStream)) {
        return passesZ(streamp->lhsp(), readp, all);
    }
    if (const AstExtend* const extendp = VN_CAST(nodep, Extend)) {
        return passesZ(extendp->lhsp(), readp, all);
    }
    if (const AstExtendS* const extendp = VN_CAST(nodep, ExtendS)) {
        return passesZ(extendp->lhsp(), readp, all);
    }
    if (!all || !VN_IS(nodep, NodeExpr)) return false;
    if (const AstMemberRef* const memberp = VN_CAST(nodep, MemberRef)) {
        if (memberp->varp()) readp(memberp->varp());
        return false;
    }
    // The z of a gate that is off
    if (const AstBufIf1* const bufp = VN_CAST(nodep, BufIf1)) {
        passesZ(bufp->rhsp(), readp, all);
        return true;
    }
    // The other operators give x for a z, or read no net
    if (VN_IS(nodep, NodeUniop) || VN_IS(nodep, NodeBiop) || VN_IS(nodep, NodeTriop)) return false;
    bool z = false;
    for (const AstNode* childp : {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
        for (; childp; childp = childp->nextp()) {
            if (VN_IS(childp, NodeExpr)) {
                z |= passesZ(childp, readp, all);
                continue;
            }
            // An item of a pattern
            for (const AstNode* itemp : {childp->op1p(), childp->op2p()}) {
                if (itemp && VN_IS(itemp, NodeExpr)) z |= passesZ(itemp, readp, all);
            }
        }
    }
    return z;
}

class TristateForcedInputVisitor final : public VNVisitorConst {
    const AstNodeModule* m_modp = nullptr;  // Current module
    // Forced input net port, and whether each connection of it is a plain wire.
    std::unordered_map<const AstVar*, bool> m_plainps;
    std::unordered_map<const AstVar*, std::vector<const AstVar*>> m_netps;  // Its connections
    // Ports of plain connections of input and inout ports, and their nets
    std::vector<std::pair<const AstVar*, const AstVar*>> m_pinNetps;
    // Input ports connected plainly to a net that cannot be one net with them, and why
    std::unordered_map<const AstVar*, const char*> m_blockedps;
    std::unordered_map<const AstVar*, std::vector<const AstVar*>> m_rhsInputps;  // Force RHS ports
    struct ForceValue final {
        const AstVar* varp;
        std::string dotted;  // Path of the hierarchical reference reading it, empty if local
        std::string inlined;  // Generate blocks of the reference
        const AstNodeModule* modp;  // Of the force
        std::string site;  // Where the force is
    };
    // RHS variables, read here or through a hierarchical reference
    std::unordered_map<const AstVar*, std::vector<ForceValue>> m_rhsVarps;
    std::unordered_set<const AstVar*> m_forcedps;  // Forced variables
    std::unordered_set<const AstVar*> m_cellOutputps;  // Variables written by instance outputs
    // Variables a continuous assignment drives with a z constant, by declaration: a variable
    // qualifies for every instance of its module when any assignment of it does
    std::unordered_set<const AstVar*> m_zDrivenps;
    // Value flow, by declaration: each step joins the variables a continuous assignment, the
    // initial value of a net, an alias or a port connection reads to those it writes, through
    // its index, so a wide step costs its operands, not their product. A procedural write
    // resolves the z of its value, so passes on no enable.
    struct FlowStep final {
        // cppcheck-suppress unusedStructMember  // Read through member pointers, see flowClosure
        std::vector<const AstVar*> srcps;  // Variables read
        // cppcheck-suppress unusedStructMember  // Read through member pointers, see flowClosure
        std::vector<const AstVar*> dstps;  // Variables written
    };
    std::vector<FlowStep> m_flowSteps;
    std::unordered_map<const AstVar*, std::vector<size_t>> m_flowOutps;  // Steps reading each
    std::unordered_map<const AstVar*, std::vector<size_t>> m_flowInps;  // Steps writing each
    // Variables V3Tristate resolves from the enables of their drivers: written with a z of the
    // value's own (see passesZ), by a gate or with a strength, and inout ports; and those whose
    // enable a case equality with z bits or a count of z bits reads
    std::unordered_set<const AstVar*> m_triSourceps;
    std::unordered_set<const AstVar*> m_enReadps;
    bool m_gateWrite = false;  // The assignment being visited is a gate's
    // Pulls on a formal propagate to the nets connected to its instances.
    std::unordered_map<const AstVar*, std::vector<const AstVar*>> m_pullActualps;
    // Written other than by a force or release, or forced with a value of an enable not known
    // before V3Tristate processes the module
    std::unordered_set<const AstVar*> m_writtenps;
    std::unordered_set<const AstVar*> m_pulledps;  // Nets with a pull
    // Written through a hierarchical reference, which a tristate net cannot resolve
    std::unordered_set<const AstVar*> m_xrefWrittenps;
    // Of the inout ports of interfaces connected in interfaces, those and all they join to
    std::unordered_set<const AstVar*> m_relayWrittenps;
    // Input or inout ports reading each variable through a connection of theirs
    std::unordered_map<const AstVar*, std::vector<const AstVar*>> m_readerps;
    // Four-state input actuals whose read state a downstream port may need.
    std::unordered_map<const AstVar*, std::vector<AstVar*>> m_readInputActualps;
    std::unordered_set<const AstVar*> m_unsafeReadps;
    std::unordered_set<const AstVar*> m_aliasedps;  // Variables of an alias
    // Whether to find the ports fed from inout ports, see findRemote
    bool m_findRemote = false;
    // A continuous assignment or a connection, whose runs are found once an inout's value reaches
    // it
    struct Writer final {
        const AstNode* nodep;  // AstAssignW or AstPin
        bool counted;  // Its writes are counted in m_bitCounts
        bool expanded;  // Its carry pieces are added
    };
    std::vector<Writer> m_writers;
    // Writers reading each variable, and writing each variable
    std::unordered_map<const AstVar*, std::vector<uint32_t>> m_varReaders;
    std::unordered_map<const AstVar*, std::vector<uint32_t>> m_varWriters;
    // A run a writer writes, or of an inout port a connection reads, and the part of it known to
    // carry a value of an inout port
    struct CarryPiece final {
        const AstVar* destp;  // Variable written, nullptr for an inout connection
        uint32_t conn = 0;  // Index of the inout connection in m_connCarried
        ForcePiece piece;  // In the bits of destp or the inout port
        ForceBitSet carried;
    };
    std::vector<CarryPiece> m_carryPieces;
    // Requirements reading each variable: carry piece and requirement indices
    std::unordered_map<const AstVar*, std::vector<std::pair<uint32_t, uint32_t>>> m_pieceReaders;
    std::unordered_map<const AstVar*, ForceBitCounts> m_bitCounts;  // Writes of each variable
    // Variables written other than by writers, a force or an inout connection
    std::unordered_set<const AstVar*> m_otherWrittenps;
    // Bits [lo, hi) of a variable an inout connection may write
    struct InoutWrite final {
        const AstPin* pinp;  // The connection
        const AstVar* varp;  // The variable
        uint32_t lo;  // First bit
        uint32_t hi;  // One past the last bit
    };
    // The bits inout connections may write, of each variable and by each connection
    std::unordered_map<const AstVar*, std::vector<InoutWrite>> m_varInoutWrites;
    std::unordered_map<const AstPin*, std::vector<InoutWrite>> m_pinInoutWrites;
    bool m_inoutPinTarget = false;  // The inout connection being visited is a target
    // Inout ports written or forced in their module other than by an inout connection, then also
    // those an inout connection of theirs to a driven inout port may drive; inout ports forced in
    // their module, and those forced only through hierarchical references, of some instances; and
    // the inout ports of each module each inout port is connected to
    std::unordered_set<const AstVar*> m_drivenInoutps;
    std::unordered_set<const AstVar*> m_localForcedps;
    std::unordered_set<const AstVar*> m_xrefForcedps;
    std::unordered_map<const AstVar*, std::vector<const AstVar*>> m_inoutParentps;
    // A run of bits of a variable that inout connections write, see findDrivenInouts
    struct DrivenRun final {
        // cppcheck-suppress unusedStructMember  // Read through the iterators of the runs
        uint32_t hi;  // One past the last bit, from the key
        const void* whop;  // The connection, or port, writing it, nullptr if more than one
    };
    using DrivenRuns = std::unordered_map<const AstVar*, std::map<uint32_t, DrivenRun>>;
    // Of each variable, the runs connections of driven inout ports write, by connection; those
    // connections of inout ports forced only through hierarchical references write, by port; and
    // the bits either write
    DrivenRuns m_drivenRuns;
    DrivenRuns m_forcedRuns;
    std::unordered_map<const AstVar*, ForceBitSet> m_drivenBits;
    std::unordered_set<const AstNodeVarRef*> m_carryWriteps;  // Writes of writers
    // Connections of each inout port an inout's value may reach, and for each its pin and the
    // number of bits of the port it carries one to
    std::unordered_map<const AstVar*, std::vector<uint32_t>> m_inoutConnps;
    std::vector<const AstPin*> m_connPins;
    std::vector<uint64_t> m_connCarried;
    std::unordered_map<const AstNodeModule*, size_t> m_cellCounts;  // Instances of each module
    const AstNodeModule* m_cellModp = nullptr;  // Module of the cell the visit is in
    bool m_ifaceForces = false;  // See V3TristateForcePorts
    // Once known, the variables that support applies to, see TristateVisitor::m_ifaceScopeps
    const std::unordered_set<const AstVar*>* m_ifaceScopep = nullptr;
    std::unordered_map<const AstVar*, const AstNodeModule*> m_portModps;  // Module of each port
    const AstPin* m_inoutPinp = nullptr;  // Connection of an inout port being visited
    ForceWork m_work{0};  // Steps of the search for ports fed from inout ports
    // Variables an inout's value may reach, those reached in order, the bits of each carrying
    // one, those not yet passed to their readers, and the variables with such bits
    std::unordered_set<const AstVar*> m_reachedps;
    std::vector<const AstVar*> m_reachedOrderps;
    // Bits carrying an inout's value, other than those an inout connection may drive; those, which
    // only inout connections may read; and those of input ports, which a force may stop
    std::unordered_map<const AstVar*, ForceBitSet> m_carriedBits;
    std::unordered_map<const AstVar*, ForceBitSet> m_heldBits;
    std::unordered_map<const AstVar*, ForceBitSet> m_inputBits;
    // Of those carried and held bits, those not yet passed on, and their variables
    std::unordered_map<const AstVar*, ForceBitSet> m_pendingBits;
    std::unordered_map<const AstVar*, ForceBitSet> m_pendingHeld;
    std::vector<const AstVar*> m_carryQueue;

    void addWriter(const AstNode* nodep, const std::vector<const AstVar*>& readps,
                   const std::vector<const AstVar*>& writtenps) {
        const uint32_t id = m_writers.size();
        m_writers.push_back({nodep, false, false});
        for (const AstVar* const varp : readps) m_varReaders[varp].push_back(id);
        for (const AstVar* const varp : writtenps) m_varWriters[varp].push_back(id);
    }
    static std::vector<const AstVar*> readVars(const AstNode* nodep) {
        std::vector<const AstVar*> varps;
        nodep->foreach([&](const AstNodeVarRef* refp) { varps.push_back(refp->varp()); });
        return varps;
    }
    static bool isFourstate(const AstVar* varp) {
        return varp->dtypep()->skipRefp()->isFourstate();
    }
    // The runs a writer writes, LSB first, and of its value the runs carrying variable bits
    void writerRuns(const Writer& writer, std::vector<ForceRun>& targetRuns,
                    ForcePieces* srcPiecesp) {
        if (const AstAssignW* const assignp = VN_CAST(writer.nodep, AssignW)) {
            forceTargetRuns(assignp->lhsp(), &targetRuns, &m_work);
            if (srcPiecesp) forceCarryPieces(assignp->rhsp(), *srcPiecesp, 0);
            return;
        }
        const AstPin* const pinp = VN_AS(writer.nodep, Pin);
        const AstVar* const portp = pinp->modVarp();
        const uint32_t width = forceCarryWidth(portp);
        if (portp->declDirection() == VDirection::OUTPUT) {
            forceTargetRuns(pinp->exprp(), &targetRuns, &m_work);
            if (!srcPiecesp || !width) return;
            // Bits of the connection beyond the port extend it, by its sign if signed
            srcPiecesp->push({0, width, {{portp, 0, 1}}});
            uint64_t targetWidth = 0;
            if (m_work.over()) return;
            // Each run took its step in forceTargetRuns
            for (const ForceRun& run : targetRuns) targetWidth += run.len;
            if (portp->isSigned() && targetWidth > width) {
                srcPiecesp->push(
                    {width, static_cast<uint32_t>(targetWidth - width), {{portp, width - 1, 0}}});
            }
            return;
        }
        if (!portp->isInout() && width) targetRuns.push_back({portp, 0, width});
        if (srcPiecesp) forceCarryPieces(pinp->exprp(), *srcPiecesp, 0);
    }
    void countWrites(Writer& writer) {
        if (writer.counted || !m_work.charge()) return;
        writer.counted = true;
        std::vector<ForceRun> targetRuns;
        writerRuns(writer, targetRuns, nullptr);
        for (const ForceRun& run : targetRuns) {
            if (m_work.over()) return;
            m_bitCounts[run.varp].add(run.lo, run.lo + run.len, 1, 0, m_work);
        }
    }
    void addCarryPiece(const AstVar* destp, uint32_t conn, ForcePiece&& piece) {
        if (!m_work.charge(1 + piece.reqs.size())) return;
        const uint32_t id = m_carryPieces.size();
        for (uint32_t index = 0; index < piece.reqs.size(); ++index) {
            m_pieceReaders[piece.reqs[index].varp].emplace_back(id, index);
        }
        m_carryPieces.push_back({destp, conn, std::move(piece), {}});
    }
    // Add the carry pieces of a writer a value of an inout port may reach, and return the
    // variables it writes
    std::vector<const AstVar*> expand(Writer& writer) {
        std::vector<const AstVar*> destps;
        if (writer.expanded) return destps;
        writer.expanded = true;
        countWrites(writer);
        std::vector<ForceRun> targetRuns;
        ForcePieces srcPieces{m_work};
        writerRuns(writer, targetRuns, &srcPieces);
        const AstPin* const pinp = VN_CAST(writer.nodep, Pin);
        if (pinp && pinp->modVarp()->isInout()) {
            const AstVar* const portp = pinp->modVarp();
            const uint32_t conn = m_connCarried.size();
            m_connPins.push_back(pinp);
            m_connCarried.push_back(0);
            m_inoutConnps[portp].push_back(conn);
            ForcePieces pieces{m_work};
            forceCopyPieces(srcPieces, 0, forceCarryWidth(portp), 0, pieces);
            if (pieces.stopped()) return destps;  // Carries none
            for (ForcePiece& piece : pieces.runs) {
                if (m_work.over()) break;
                addCarryPiece(nullptr, conn, std::move(piece));
            }
            return destps;
        }
        uint64_t position = 0;
        for (const ForceRun& run : targetRuns) {
            if (!m_work.charge()) break;
            destps.push_back(run.varp);
            // A two-state variable is never z, so carries no drive state
            if (isFourstate(run.varp)) {
                ForcePieces pieces{m_work};
                forceCopyPieces(srcPieces, position, run.len, run.lo, pieces);
                if (!pieces.stopped()) {
                    for (ForcePiece& piece : pieces.runs) {
                        if (m_work.over()) break;
                        addCarryPiece(run.varp, 0, std::move(piece));
                    }
                }
            }
            position += run.len;
        }
        return destps;
    }

    void visit(AstNodeModule* nodep) override {
        VL_RESTORER(m_modp);
        m_modp = nodep;
        iterateChildrenConst(nodep);
    }
    void visit(AstAssignForce* nodep) override {
        AstNodeExpr* lhsp = nodep->lhsp();
        while (const AstSel* const selp = VN_CAST(lhsp, Sel)) lhsp = selp->fromp();
        // A constant, or a variable or net read here or through a hierarchical reference
        const AstNodeExpr* rhsp = nodep->rhsp();
        bool constantSelect = true;
        while (const AstSel* const selp = VN_CAST(rhsp, Sel)) {
            constantSelect &= VN_IS(selp->lsbp(), Const);
            rhsp = selp->fromp();
        }
        const AstNodeVarRef* const rhsRefp = VN_CAST(rhsp, NodeVarRef);
        AstVar* const inputRhsp = forceInputRhsVarp(nodep->rhsp());
        // Inout ports this module forces, through any target
        nodep->lhsp()->foreach([&](const AstVarRef* refp) {
            if (refp->access().isWriteOrRW() && refp->varp()->isInout()) {
                m_localForcedps.emplace(refp->varp());
            }
        });
        const bool rhsVar = VN_IS(lhsp, VarRef) && rhsRefp && !rhsRefp->varp()->isIO()
                            && !rhsRefp->varp()->isForced();
        const bool known = constantSelect
                           && (VN_IS(rhsp, Const) || (VN_IS(lhsp, VarRef) && inputRhsp) || rhsVar);
        if (const AstNodeVarRef* const refp = VN_CAST(lhsp, NodeVarRef)) {
            m_forcedps.emplace(refp->varp());
            if (!known) m_writtenps.emplace(refp->varp());
            if (inputRhsp) m_rhsInputps[refp->varp()].push_back(inputRhsp);
            if (rhsVar) {
                const AstVarXRef* const xrefp = VN_CAST(rhsRefp, VarXRef);
                m_rhsVarps[refp->varp()].push_back({rhsRefp->varp(), xrefp ? xrefp->dotted() : "",
                                                    xrefp ? xrefp->inlinedDots() : "", m_modp,
                                                    nodep->fileline()->ascii()});
            }
        }
        iterateAndNextConstNull(nodep->rhsp());
    }
    void visit(AstRelease*) override {}
    // The value of srcp reaches the variables of dstps, which V3Tristate resolves from the
    // enables of their drivers when 'resolved' or the value has a z of its own
    void addFlow(const AstNode* srcp, const std::vector<const AstVar*>& dstps, bool resolved) {
        if (resolved || passesZ(srcp, [](const AstVar*) {})) {
            m_triSourceps.insert(dstps.begin(), dstps.end());
        }
        addStep(readVars(srcp), std::vector<const AstVar*>{dstps});
    }
    void addStep(std::vector<const AstVar*>&& srcps, std::vector<const AstVar*>&& dstps) {
        const size_t step = m_flowSteps.size();
        for (const AstVar* const varp : srcps) m_flowOutps[varp].push_back(step);
        for (const AstVar* const varp : dstps) m_flowInps[varp].push_back(step);
        m_flowSteps.push_back({std::move(srcps), std::move(dstps)});
    }
    void visit(AstBufIf1* nodep) override {
        m_gateWrite = true;
        iterateChildrenConst(nodep);
    }
    // A case equality with a z bit compares the enable of the other side
    void visitCaseEq(AstNodeBiop* nodep) {
        const AstConst* const lhsConstp = VN_CAST(nodep->lhsp(), Const);
        const AstConst* const rhsConstp = VN_CAST(nodep->rhsp(), Const);
        if (lhsConstp && lhsConstp->num().hasZ()) addEnReads(nodep->rhsp());
        if (rhsConstp && rhsConstp->num().hasZ()) addEnReads(nodep->lhsp());
        iterateChildrenConst(nodep);
    }
    void visit(AstEqCase* nodep) override { visitCaseEq(nodep); }
    void visit(AstNeqCase* nodep) override { visitCaseEq(nodep); }
    // A count of z bits counts the enable
    void visit(AstCountBits* nodep) override {
        for (const AstNode* const ctrlp : {nodep->rhsp(), nodep->thsp(), nodep->fhsp()}) {
            const AstConst* const constp = VN_CAST(ctrlp, Const);
            if (constp && constp->num().hasZ()) addEnReads(nodep->lhsp());
        }
        iterateChildrenConst(nodep);
    }
    void addEnReads(const AstNode* nodep) {
        for (const AstVar* const varp : readVars(nodep)) m_enReadps.emplace(varp);
    }
    void visit(AstAssignW* nodep) override {
        const AstNodeVarRef* const lhsRefp = VN_CAST(nodep->lhsp(), NodeVarRef);
        if (lhsRefp && drivesZ(nodep->rhsp())) m_zDrivenps.emplace(lhsRefp->varp());
        // A strength may drop the inout's value, so such an assignment is another writer
        if (m_findRemote && !nodep->strengthSpecp() && forceTargetRuns(nodep->lhsp(), nullptr)) {
            std::vector<const AstVar*> writtenps;
            nodep->lhsp()->foreach([&](const AstNodeVarRef* refp) {
                m_carryWriteps.emplace(refp);
                writtenps.push_back(refp->varp());
            });
            addWriter(nodep, readVars(nodep->rhsp()), writtenps);
        }
        VL_RESTORER(m_gateWrite);
        m_gateWrite = false;
        iterateChildrenConst(nodep);
        addFlow(nodep->rhsp(), readVars(nodep->lhsp()), nodep->strengthSpecp() || m_gateWrite);
    }
    void visit(AstCell* nodep) override {
        ++m_cellCounts[nodep->modp()];
        VL_RESTORER(m_cellModp);
        m_cellModp = m_ifaceForces ? nodep->modp() : nullptr;
        iterateChildrenConst(nodep);
    }
    void visit(AstAlias* nodep) override {
        nodep->foreach([&](const AstNodeVarRef* refp) { m_aliasedps.emplace(refp->varp()); });
        addStep(readVars(nodep), readVars(nodep));
        iterateChildrenConst(nodep);
    }
    void visit(AstPull* nodep) override {
        nodep->lhsp()->foreach(
            [&](const AstNodeVarRef* refp) { m_pulledps.emplace(refp->varp()); });
    }
    void visit(AstVar* nodep) override {
        visitVar(nodep);
        iterateChildrenConst(nodep);
    }
    void visitVar(const AstVar* nodep) {
        if (nodep->isPullup() || nodep->isPulldown()) m_pulledps.emplace(nodep);
        if (nodep->isIO()) m_portModps.emplace(nodep, m_modp);
        if (nodep->isInout()) m_triSourceps.emplace(nodep);
        if (nodep->isNet() && nodep->valuep()) addFlow(nodep->valuep(), {nodep}, false);
    }
    // A class has no net, port, instance or continuous assignment. So unless it has a force or
    // release, only its ports, of its functions and tasks, and its writes of inout variables or
    // of variables other than its members and locals concern the analyses: visited in the same
    // order, found in one walk, not by visiting all of the class.
    void visit(AstClass* nodep) override {
        std::vector<AstNode*> nodeps;
        const bool other = nodep->exists([&](AstNode* np) {
            if (VN_IS(np, AssignForce) || VN_IS(np, Release) || VN_IS(np, AssignW)
                || VN_IS(np, Cell) || VN_IS(np, Alias) || VN_IS(np, Pull) || VN_IS(np, Pin)) {
                return true;
            }
            if (const AstVar* const varp = VN_CAST(np, Var)) {
                if (varp->isIO() || varp->isPullup() || varp->isPulldown()) nodeps.push_back(np);
            } else if (const AstNodeVarRef* const refp = VN_CAST(np, NodeVarRef)) {
                const AstVar* const varp = refp->varp();
                if (refp->access().isWriteOrRW()
                    && (varp->isInout() || VN_IS(refp, VarXRef)
                        || !(varp->isClassMember() || varp->isFuncLocal()))) {
                    nodeps.push_back(np);
                }
            }
            return false;
        });
        if (other) {
            visit(static_cast<AstNodeModule*>(nodep));
            return;
        }
        VL_RESTORER(m_modp);
        for (AstNode* const np : nodeps) {
            if (AstVar* const varp = VN_CAST(np, Var)) {
                m_modp = findParentModule(varp);
                visitVar(varp);
            } else {
                visit(VN_AS(np, NodeVarRef));
            }
        }
    }
    void visit(AstNodeVarRef* nodep) override {
        // A connection that is not a target may write the whole of each variable it names
        if (m_findRemote && m_inoutPinp && !m_inoutPinTarget) {
            addInoutWrite({m_inoutPinp, nodep->varp(), 0,
                           std::max<uint32_t>(forceCarryWidth(nodep->varp()), 1)});
        }
        if (!nodep->access().isWriteOrRW()) return;
        if (!m_inoutPinp) {
            if (!m_carryWriteps.count(nodep)) m_otherWrittenps.emplace(nodep->varp());
            if (nodep->varp()->isInout()) m_drivenInoutps.emplace(nodep->varp());
        }
        m_writtenps.emplace(nodep->varp());
        if (VN_IS(nodep, VarXRef)) m_xrefWrittenps.emplace(nodep->varp());
    }
    void addPullActuals(const AstNodeExpr* exprp, const AstVar* portp) {
        if (const AstReplicate* const repp = VN_CAST(exprp, Replicate)) {
            // A concatenation may come wrapped in a replication of one
            const AstConst* const countp = VN_CAST(repp->countp(), Const);
            if (countp && !countp->num().isFourState() && countp->toUInt() == 1) {
                addPullActuals(repp->srcp(), portp);
            }
        } else if (const AstNodeVarRef* const refp = VN_CAST(exprp, NodeVarRef)) {
            if (forceIsNet(refp->varp())) m_pullActualps[portp].push_back(refp->varp());
        } else if (const AstSel* const selp = VN_CAST(exprp, Sel)) {
            addPullActuals(selp->fromp(), portp);
        } else if (const AstConcat* const concatp = VN_CAST(exprp, Concat)) {
            addPullActuals(concatp->lhsp(), portp);
            addPullActuals(concatp->rhsp(), portp);
        } else if (const AstNodeBiop* const streamp = VN_CAST(exprp, NodeBiop)) {
            if (VN_IS(streamp, StreamL) || VN_IS(streamp, StreamR)) {
                addPullActuals(streamp->lhsp(), portp);
            }
        }
    }
    void addPinWriter(const AstPin* nodep) {
        const AstVar* const portp = nodep->modVarp();
        if (portp->declDirection() == VDirection::OUTPUT) {
            if (!forceTargetRuns(nodep->exprp(), nullptr)) return;
            std::vector<const AstVar*> writtenps;
            nodep->exprp()->foreach([&](const AstNodeVarRef* refp) {
                m_carryWriteps.emplace(refp);
                writtenps.push_back(refp->varp());
            });
            addWriter(nodep, {portp}, writtenps);
        } else if ((portp->declDirection() == VDirection::INPUT || portp->isInout())
                   && isFourstate(portp)) {
            addWriter(nodep, readVars(nodep->exprp()),
                      portp->isInout() ? std::vector<const AstVar*>{}
                                       : std::vector<const AstVar*>{portp});
        }
    }
    void visit(AstPin* nodep) override {
        const AstVar* const portp = nodep->modVarp();
        if (portp && nodep->exprp()) {
            if (portp->isNonOutput()) addFlow(nodep->exprp(), {portp}, false);
            if (portp->declDirection().isWritable()) {
                addStep({portp}, readVars(nodep->exprp()));
                nodep->exprp()->foreach([&](const AstNodeVarRef* refp) {
                    if (refp->access().isWriteOrRW()) m_cellOutputps.emplace(refp->varp());
                });
            }
            if (m_findRemote) addPinWriter(nodep);
            addPullActuals(VN_AS(nodep->exprp(), NodeExpr), portp);
            if (portp->isNonOutput()) {
                nodep->exprp()->foreach([&](const AstNodeVarRef* refp) {
                    AstVar* const actualp = refp->varp();
                    m_readerps[actualp].push_back(portp);
                    if (!isForceRhsReadInput(portp) || !actualp->isIO()
                        || !actualp->dtypep()->skipRefp()->isFourstate()) {
                        return;
                    }
                    if (VN_IS(refp, VarRef) && isForceRhsReadInput(actualp)) {
                        m_readInputActualps[portp].push_back(actualp);
                    } else {
                        m_unsafeReadps.emplace(portp);
                    }
                });
            }
        }
        if (portp && portp->isNonOutput() && forceIsNet(portp) && !portp->isForceable()) {
            const bool scoped = !m_ifaceScopep || m_ifaceScopep->count(portp);
            const AstVar* const netp = forceNetp(nodep, m_modp, scoped ? m_cellModp : nullptr);
            if (netp) m_pinNetps.emplace_back(portp, netp);
            if (portp->isInput()) {
                const auto pair = m_plainps.emplace(portp, true);
                pair.first->second &= netp != nullptr;
                if (netp) m_netps[portp].push_back(netp);
                // A plain connection to a net code outside the design may write
                const AstVarRef* const refp = VN_CAST(nodep->exprp(), VarRef);
                if (!netp && refp
                    && (refp->varp()->isSigPublic() || refp->varp()->isForceable())) {
                    m_blockedps.emplace(portp, refp->varp()->isForceable()
                                                   ? "connected to a forceable net"
                                                   : "connected to a public net");
                }
            }
        }
        VL_RESTORER(m_inoutPinp);
        VL_RESTORER(m_inoutPinTarget);
        m_inoutPinp = portp && portp->isInout() && nodep->exprp() ? nodep : nullptr;
        m_inoutPinTarget = false;
        if (m_findRemote && m_inoutPinp) {
            // The bits of a target the connection may write, else see visit(AstNodeVarRef)
            std::vector<ForceRun> runs;
            m_inoutPinTarget = forceTargetRuns(nodep->exprp(), &runs);
            if (m_inoutPinTarget) {
                for (const ForceRun& run : runs) {
                    addInoutWrite({nodep, run.varp, run.lo, run.lo + run.len});
                }
            }
        }
        iterateChildrenConst(nodep);
    }
    void addInoutWrite(const InoutWrite& write) {
        m_varInoutWrites[write.varp].push_back(write);
        m_pinInoutWrites[write.pinp].push_back(write);
        if (write.varp->isInout()) m_inoutParentps[write.pinp->modVarp()].push_back(write.varp);
    }
    void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    // Add to reachedps the variables the flow steps 'stepsp' of a reached variable lead to, on
    // their side 'sidep'
    void flowClosure(std::unordered_set<const AstVar*>& reachedps,
                     const std::unordered_map<const AstVar*, std::vector<size_t>>& stepsp,
                     std::vector<const AstVar*> FlowStep::* sidep) const {
        std::vector<const AstVar*> pendingps{reachedps.begin(), reachedps.end()};
        std::vector<bool> doneSteps(m_flowSteps.size(), false);
        while (!pendingps.empty()) {
            const auto it = stepsp.find(pendingps.back());
            pendingps.pop_back();
            if (it == stepsp.end()) continue;
            for (const size_t step : it->second) {
                if (doneSteps[step]) continue;
                doneSteps[step] = true;
                for (const AstVar* const varp : m_flowSteps[step].*sidep) {
                    if (reachedps.emplace(varp).second) pendingps.push_back(varp);
                }
            }
        }
    }
    // The variables whose value reaches one V3Tristate reads the enable of: one it resolves from
    // the enables of its drivers, as are those a value of one reaches, or one a comparison reads
    // the enable of
    std::unordered_set<const AstVar*> enableUsers() const {
        std::unordered_set<const AstVar*> userps{m_triSourceps.begin(), m_triSourceps.end()};
        userps.insert(m_pulledps.begin(), m_pulledps.end());
        flowClosure(userps, m_flowOutps, &FlowStep::dstps);
        userps.insert(m_enReadps.begin(), m_enReadps.end());
        flowClosure(userps, m_flowInps, &FlowStep::srcps);
        return userps;
    }

    // Ports fed from inout ports, whose drive state is resolved outside their module, so a force
    // domain would read only the local one; the search stops, finding none, past m_work's limit
    V3TristateForcePorts findRemote(size_t nodes) {
        m_work = ForceWork{FORCE_WORK_FIXED + FORCE_WORK_SCALE * nodes};
        V3TristateForcePorts remote = findRemoteWithin();
        UINFO(4, "Force remote search: " << m_work.used() << " steps of " << m_work.limit()
                                         << (m_work.over() ? ", over" : ""));
        if (m_work.over()) return V3TristateForcePorts{};
        if (debug() >= 4) {
            for (const AstVar* const varp : remote.inputps) {
                UINFO(4, "Force remote port: " << m_portModps[varp]->prettyName() << "."
                                               << varp->prettyName());
            }
            for (const AstVar* const varp : remote.inoutps) {
                UINFO(4, "Force remote port: " << m_portModps[varp]->prettyName() << "."
                                               << varp->prettyName());
            }
        }
        return remote;
    }
    static bool isInput(const AstVar* varp) {
        return varp->isIO() && varp->declDirection() == VDirection::INPUT;
    }
    size_t instances(const AstVar* portp) {
        const auto it = m_portModps.find(portp);
        return it == m_portModps.end() ? 0 : m_cellCounts[it->second];
    }
    // Find the inout ports a driven or forced inout port connected to them may drive, and of each
    // variable the runs those connections write. A port forced only through hierarchical
    // references may be forced in one instance only, so does not drive the connections of its
    // other instances, see otherInoutWriter.
    void findDrivenInouts() {
        for (const auto& pair : m_portModps) {
            if (!m_work.charge()) return;
            const AstVar* const varp = pair.first;
            if (!varp->isInout() || !varp->isForced()) continue;
            (m_localForcedps.count(varp) ? m_drivenInoutps : m_xrefForcedps).emplace(varp);
        }
        std::vector<const AstVar*> drivenps{m_drivenInoutps.begin(), m_drivenInoutps.end()};
        drivenps.insert(drivenps.end(), m_xrefForcedps.begin(), m_xrefForcedps.end());
        for (size_t index = 0; index < drivenps.size(); ++index) {
            if (!m_work.charge()) return;
            const auto it = m_inoutParentps.find(drivenps[index]);
            if (it == m_inoutParentps.end()) continue;
            for (const AstVar* const parentp : it->second) {
                if (!m_work.charge()) return;
                if (m_drivenInoutps.emplace(parentp).second) drivenps.push_back(parentp);
            }
        }
        // The runs of each variable but an inout port, whose value is resolved with all of its
        // connections
        for (const auto& pair : m_varInoutWrites) {
            if (pair.first->isInout()) continue;
            std::vector<std::tuple<uint32_t, bool, const void*>> drivenEdges;
            std::vector<std::tuple<uint32_t, bool, const void*>> forcedEdges;
            ForceRanges unused;
            for (const InoutWrite& write : pair.second) {
                if (!m_work.charge()) return;
                const AstVar* const portp = write.pinp->modVarp();
                if (m_drivenInoutps.count(portp)) {
                    drivenEdges.emplace_back(write.lo, true, write.pinp);
                    drivenEdges.emplace_back(write.hi, false, write.pinp);
                } else if (m_xrefForcedps.count(portp)) {
                    forcedEdges.emplace_back(write.lo, true, portp);
                    forcedEdges.emplace_back(write.hi, false, portp);
                } else {
                    continue;
                }
                m_drivenBits[pair.first].add(write.lo, write.hi, unused, m_work);
            }
            if (!addRuns(drivenEdges, m_drivenRuns[pair.first])
                || !addRuns(forcedEdges, m_forcedRuns[pair.first])) {
                return;
            }
        }
    }
    // Add to runs those of the writes starting and ending at edges, merging adjacent runs by the
    // same writer; false past the limit
    bool addRuns(std::vector<std::tuple<uint32_t, bool, const void*>>& edges,
                 std::map<uint32_t, DrivenRun>& runs) {
        if (!m_work.charge(edges.size())) return false;
        std::sort(edges.begin(), edges.end());
        std::map<const void*, uint32_t> active;  // Writes in progress by each writer
        for (size_t index = 0; index < edges.size(); ++index) {
            if (!m_work.charge()) return false;
            const uint32_t at = std::get<0>(edges[index]);
            const void* const whop = std::get<2>(edges[index]);
            if (std::get<1>(edges[index])) {
                ++active[whop];
            } else if (!--active[whop]) {
                active.erase(whop);
            }
            if (active.empty() || index + 1 == edges.size()) continue;
            const uint32_t next = std::get<0>(edges[index + 1]);
            if (next == at) continue;
            const DrivenRun run{next, active.size() > 1 ? nullptr : active.begin()->first};
            if (!runs.empty() && runs.rbegin()->second.hi == at
                && runs.rbegin()->second.whop == run.whop) {
                runs.rbegin()->second.hi = next;
            } else {
                runs.emplace(at, run);
            }
        }
        return true;
    }
    // Whether no run of varp in runs overlapping [lo, hi) is by another writer than whop
    bool onlyWriter(const DrivenRuns& allRuns, const AstVar* varp, uint32_t lo, uint32_t hi,
                    const void* whop) {
        const auto runsIt = allRuns.find(varp);
        if (runsIt == allRuns.end()) return true;
        const std::map<uint32_t, DrivenRun>& runs = runsIt->second;
        auto it = runs.upper_bound(lo);
        if (it != runs.begin() && std::prev(it)->second.hi > lo) --it;
        for (; it != runs.end() && it->first < hi; ++it) {
            if (!m_work.charge() || it->second.whop != whop) return false;
        }
        return true;
    }
    // Whether an inout connection other than pinp may drive bits [lo, hi) of varp; one of a port
    // forced only through hierarchical references not if it is of the port of pinp
    bool otherInoutWriter(const AstVar* varp, const AstPin* pinp, uint32_t lo, uint32_t hi) {
        return !onlyWriter(m_drivenRuns, varp, lo, hi, pinp)
               || !onlyWriter(m_forcedRuns, varp, lo, hi, pinp->modVarp());
    }
    // Count the writes of the writers of a variable an inout's value may reach
    void reach(const AstVar* varp) {
        if (!m_work.charge() || !m_reachedps.emplace(varp).second) return;
        m_reachedOrderps.push_back(varp);
        const auto it = m_varWriters.find(varp);
        if (it == m_varWriters.end()) return;
        for (const uint32_t id : it->second) {
            if (!m_work.charge()) return;
            countWrites(m_writers[id]);
        }
    }
    // Add bits [lo, hi) of varp carrying an inout's value. A forced variable or input port holds
    // its forced value instead, so passes nothing on, though an input port is still classified
    // from them; a forced inout port passes them on, as it resolves its force with its other
    // drivers. Bits a driven inout connection writes are held: only inout connections read them,
    // see connCarries.
    void carry(const AstVar* varp, uint32_t lo, uint32_t hi) {
        const bool passes = !varp->isForced() || varp->isInout();
        ForceRanges held;
        const auto it = m_drivenBits.find(varp);
        if (it != m_drivenBits.end()) it->second.intersect(lo, hi, held, m_work);
        uint32_t at = lo;
        for (const auto& range : held) {
            if (m_work.over()) return;
            if (at < range.first) addCarried(varp, at, range.first, passes);
            if (passes) addPending(varp, range.first, range.second, true);
            at = range.second;
        }
        if (at < hi) addCarried(varp, at, hi, passes);
    }
    void addCarried(const AstVar* varp, uint32_t lo, uint32_t hi, bool passes) {
        if (isInput(varp)) {
            ForceRanges unused;
            m_inputBits[varp].add(lo, hi, unused, m_work);
        }
        if (passes) addPending(varp, lo, hi, false);
    }
    // Add carried or held bits [lo, hi) of varp, and the new ones to those to pass on
    void addPending(const AstVar* varp, uint32_t lo, uint32_t hi, bool held) {
        ForceRanges newRanges;
        (held ? m_heldBits : m_carriedBits)[varp].add(lo, hi, newRanges, m_work);
        if (newRanges.empty()) return;
        ForceBitSet& pending = (held ? m_pendingHeld : m_pendingBits)[varp];
        if (m_pendingBits[varp].empty() && m_pendingHeld[varp].empty()) {
            m_carryQueue.push_back(varp);
        }
        ForceRanges unused;
        for (const auto& range : newRanges) {
            if (m_work.over()) return;
            pending.add(range.first, range.second, unused, m_work);
        }
    }
    // Whether a connection is a whole inout port of an interface, which shares its net and
    // enable with the connection's own force domain
    bool isIfaceInoutRelay(uint32_t conn) const {
        if (!m_ifaceForces) return false;
        const AstPin* const pinp = m_connPins[conn];
        if (m_ifaceScopep && !m_ifaceScopep->count(pinp->modVarp())) return false;
        const AstVarRef* const refp = VN_CAST(pinp->exprp(), VarRef);
        if (!refp || refp->varp()->declDirection() != VDirection::INOUT) return false;
        const auto it = m_portModps.find(refp->varp());
        const auto cellIt = m_portModps.find(pinp->modVarp());
        return it != m_portModps.end() && cellIt != m_portModps.end()
               && !m_relayWrittenps.count(pinp->modVarp())
               && forceNetp(pinp, it->second, cellIt->second);
    }
    // Find m_relayWrittenps
    void findRelayWritten() {
        m_relayWrittenps.insert(m_xrefWrittenps.begin(), m_xrefWrittenps.end());
        for (bool changed = true; changed;) {
            changed = false;
            for (const AstPin* const pinp : m_connPins) {
                const AstVarRef* const refp = VN_CAST(pinp->exprp(), VarRef);
                if (!refp || refp->varp()->declDirection() != VDirection::INOUT) continue;
                const auto it = m_portModps.find(refp->varp());
                const auto cellIt = m_portModps.find(pinp->modVarp());
                if (it == m_portModps.end() || cellIt == m_portModps.end()
                    || !VN_IS(it->second, Iface) || !VN_IS(cellIt->second, Iface)) {
                    continue;
                }
                if (m_relayWrittenps.count(pinp->modVarp())
                    == m_relayWrittenps.count(refp->varp())) {
                    continue;
                }
                m_relayWrittenps.emplace(pinp->modVarp());
                m_relayWrittenps.emplace(refp->varp());
                changed = true;
            }
        }
    }
    // Whether an inout connection carries an inout's value to every bit of its port of width
    // bits, with no other inout connection driving the bits of its actual it may drive
    bool connCarries(uint32_t conn, uint32_t width) {
        if (m_connCarried[conn] != width) return false;
        const AstPin* const pinp = m_connPins[conn];
        const auto it = m_pinInoutWrites.find(pinp);
        if (it == m_pinInoutWrites.end()) return true;
        for (const InoutWrite& write : it->second) {
            if (!m_work.charge() || otherInoutWriter(write.varp, pinp, write.lo, write.hi)) {
                return false;
            }
        }
        return true;
    }
    // Pass newly carried bits of srcp to the runs reading them, and held bits to inout connections
    bool passOn(const AstVar* srcp) {
        const ForceBitSet newBits = std::move(m_pendingBits[srcp]);
        m_pendingBits[srcp] = ForceBitSet{};
        const ForceBitSet newHeld = std::move(m_pendingHeld[srcp]);
        m_pendingHeld[srcp] = ForceBitSet{};
        const auto readersIt = m_pieceReaders.find(srcp);
        if (readersIt == m_pieceReaders.end()) return true;
        for (const auto& reader : readersIt->second) {
            if (!m_work.charge()) return false;
            CarryPiece& carryPiece = m_carryPieces[reader.first];
            if (!passBits(carryPiece, reader.second, newBits)) return false;
            // Held bits only to an inout connection
            if (!carryPiece.destp && !newHeld.empty()
                && !passBits(carryPiece, reader.second, newHeld)) {
                return false;
            }
        }
        return true;
    }
    // Pass newBits of requirement index of a carry piece to it, where its other requirements carry
    bool passBits(CarryPiece& carryPiece, uint32_t index, const ForceBitSet& newBits) {
        const ForcePiece& piece = carryPiece.piece;
        const ForceReq& req = piece.reqs[index];
        // Offsets of the run whose bit of this requirement newly carries one, and of those
        // the offsets every other requirement carries one to
        ForceRanges offsets;
        reqOffsets(req, piece.len, newBits, offsets, {0, piece.len});
        for (const ForceReq& otherReq : piece.reqs) {
            if (offsets.empty()) break;
            if (!m_work.charge(offsets.size())) return false;
            if (&otherReq == &req) continue;
            const auto otherIt = m_carriedBits.find(otherReq.varp);
            if (otherIt == m_carriedBits.end()) {
                offsets.clear();
                break;
            }
            ForceRanges kept;
            for (const auto& range : offsets) {
                if (m_work.over()) return false;
                reqOffsets(otherReq, piece.len, otherIt->second, kept, range);
            }
            offsets = std::move(kept);
        }
        for (const auto& range : offsets) {
            if (!m_work.charge()) return false;
            ForceRanges newRanges;
            carryPiece.carried.add(piece.lo + range.first, piece.lo + range.second, newRanges,
                                   m_work);
            const AstVar* const destp = carryPiece.destp;
            for (const auto& newRange : newRanges) {
                if (!m_work.charge()) return false;
                if (!destp) {
                    m_connCarried[carryPiece.conn] += newRange.second - newRange.first;
                    continue;
                }
                // A writable public variable may also be written through VPI
                if (m_otherWrittenps.count(destp) || m_pulledps.count(destp)
                    || m_aliasedps.count(destp) || destp->isSigUserRWPublic()) {
                    continue;
                }
                ForceBitCounts& counts = m_bitCounts[destp];
                counts.add(newRange.first, newRange.second, 0, 1, m_work);
                // A bit of an input port carries one when every instance connects one
                if (isInput(destp) && !instances(destp)) continue;
                ForceRanges carriedRanges;
                counts.carried(newRange.first, newRange.second,
                               isInput(destp) ? std::optional<uint32_t>{instances(destp)}
                                              : std::nullopt,
                               carriedRanges, m_work);
                for (const auto& carriedRange : carriedRanges) {
                    if (m_work.over()) return false;
                    carry(destp, carriedRange.first, carriedRange.second);
                }
            }
        }
        return true;
    }
    // A variable bit carries an inout's value when every writer of it carries one and it has no
    // other writer, pull or alias; an input port bit when every instance connects one
    V3TristateForcePorts findRemoteWithin() {
        findDrivenInouts();
        for (const auto& pair : m_portModps) {
            if (!m_work.charge()) return {};
            if (pair.first->isInout()) reach(pair.first);
        }
        for (size_t index = 0; index < m_reachedOrderps.size(); ++index) {
            if (!m_work.charge()) return {};
            const auto it = m_varReaders.find(m_reachedOrderps[index]);
            if (it == m_varReaders.end()) continue;
            for (const uint32_t id : it->second) {
                if (!m_work.charge()) return {};
                for (const AstVar* const destp : expand(m_writers[id])) {
                    if (m_work.over()) return {};
                    reach(destp);
                }
            }
        }
        for (const auto& pair : m_portModps) {
            if (!m_work.charge()) return {};
            if (pair.first->isInout()) carry(pair.first, 0, forceCarryWidth(pair.first));
        }
        for (size_t index = 0; index < m_carryQueue.size(); ++index) {
            if (!m_work.charge() || !passOn(m_carryQueue[index])) return {};
        }
        findRelayWritten();
        V3TristateForcePorts remote;
        for (const auto& pair : m_inputBits) {
            if (!m_work.charge()) return {};
            const uint32_t width = forceCarryWidth(pair.first);
            if (width && pair.second.covers(0, width)) { remote.inputps.emplace(pair.first); }
        }
        for (const auto& pair : m_inoutConnps) {
            if (!m_work.charge(1 + pair.second.size())) return {};
            const uint32_t width = forceCarryWidth(pair.first);
            if (width && pair.second.size() == instances(pair.first)
                && std::all_of(pair.second.begin(), pair.second.end(),
                               [&](uint32_t conn) { return connCarries(conn, width); })) {
                if (std::all_of(pair.second.begin(), pair.second.end(),
                                [&](uint32_t conn) { return isIfaceInoutRelay(conn); })) {
                    remote.relayInoutps.emplace(pair.first);
                    continue;
                }
                remote.inoutps.emplace(pair.first);
            }
        }
        return remote;
    }
    // Append to outp the offsets in window, within a run of len bits, whose bit of req is in bits
    void reqOffsets(const ForceReq& req, uint32_t len, const ForceBitSet& bits, ForceRanges& outp,
                    std::pair<uint32_t, uint32_t> window) {
        const uint32_t from = window.first;
        const uint32_t to = std::min(window.second, len);
        if (from >= to || !m_work.charge()) return;
        if (!req.step) {
            if (bits.covers(req.lo, req.lo + 1)) outp.emplace_back(from, to);
            return;
        }
        // The variable bits of the window, and back
        const uint32_t first = req.at(from);
        const uint32_t last = req.at(to - 1);
        const uint32_t lo = std::min(first, last);
        const uint32_t hi = std::max(first, last) + 1;
        ForceRanges parts;
        bits.intersect(lo, hi, parts, m_work);
        // Each part took its step in intersect
        if (m_work.over()) return;
        if (req.step > 0) {
            for (const auto& part : parts) {
                outp.emplace_back(part.first - req.lo, part.second - req.lo);
            }
        } else {
            for (auto it = parts.rbegin(); it != parts.rend(); ++it) {
                outp.emplace_back(req.lo + 1 - it->second, req.lo + 1 - it->first);
            }
        }
    }

    // The number of plain connections of each port to each net
    std::map<std::pair<const AstVar*, const AstVar*>, size_t> plainPins() const {
        std::map<std::pair<const AstVar*, const AstVar*>, size_t> countps;
        for (const auto& pair : m_pinNetps) ++countps[pair];
        return countps;
    }
    // The input ports one net, through plain connections, with a plain connection more than
    // countps counted
    std::unordered_set<const AstVar*>
    foldedPorts(const std::map<std::pair<const AstVar*, const AstVar*>, size_t>& countps) const {
        std::unordered_map<const AstVar*, const AstVar*> parentps;
        const std::function<const AstVar*(const AstVar*)> find = [&](const AstVar* varp) {
            const AstVar*& parentpr = parentps.emplace(varp, varp).first->second;
            if (parentpr != varp) parentpr = find(parentpr);
            return parentpr;
        };
        for (const auto& pair : m_pinNetps) parentps[find(pair.first)] = find(pair.second);
        std::unordered_set<const AstVar*> rootps;
        for (const auto& pair : plainPins()) {
            const auto it = countps.find(pair.first);
            if (pair.second > (it == countps.end() ? 0 : it->second)) {
                rootps.emplace(find(pair.first.first));
            }
        }
        std::unordered_set<const AstVar*> portps;
        for (const auto& pair : m_plainps) {
            if (parentps.count(pair.first) && rootps.count(find(pair.first))) {
                portps.emplace(pair.first);
            }
        }
        return portps;
    }
    // The forced input ports and the nets they may be one net with, by declaration
    std::unordered_set<const AstVar*> forceDomain() const {
        std::unordered_set<const AstVar*> domainps;
        std::vector<const AstVar*> orderps;
        for (const auto& pair : m_plainps) {
            if (m_forcedps.count(pair.first) && domainps.emplace(pair.first).second) {
                orderps.push_back(pair.first);
            }
        }
        for (size_t index = 0; index < orderps.size(); ++index) {
            const auto it = m_netps.find(orderps[index]);
            if (it == m_netps.end()) continue;
            for (const AstVar* const netp : it->second) {
                if (domainps.emplace(netp).second) orderps.push_back(netp);
            }
        }
        return domainps;
    }

public:
    struct Eligible final {
        // Input net ports nothing but a force writes, each connection of which is a plain wire
        // with no pull, alias or hierarchical writer, forced in their module with a constant, a
        // variable or tristate net read there or through a hierarchical reference, or an input
        // of rhsInputps, and from another module with a constant. Collapsing them is optional
        // coercion (IEEE 1800-2023 23.3.3.1, 23.3.3.7).
        std::unordered_set<const AstVar*> inputps;
        // Whole force values of inputs nothing writes, reading no pull through any connection,
        // so their incoming enable is their drive state
        std::unordered_set<const AstVar*> rhsInputps;
        std::unordered_set<const AstVar*>
            aliasps;  // Explicit alias membership for RHS preparation
        std::unordered_map<const AstVar*, std::vector<AstVar*>> rhsInputActualps;
        std::unordered_set<const AstVar*> pulledps;  // Direct and propagated pulls for INOUT
        std::unordered_set<const AstVar*> xrefWrittenps;  // Written through a hierarchical ref
        V3TristateForcePorts remote;  // Ports fed from inout ports
    };
    // The key of a force value of portp: variable, hierarchical path and place of the force
    static std::tuple<const AstVar*, const AstVar*, std::string>
    forceValueKey(const AstVar* portp, const ForceValue& value) {
        return std::make_tuple(portp, value.varp,
                               value.dotted + "|" + value.inlined + "|" + value.site);
    }
    static Eligible eligible(AstNetlist* netlistp, const V3TristateForcePorts* knownp,
                             bool ifaceForces,
                             const std::unordered_set<const AstVar*>* ifaceScopep = nullptr) {
        TristateForcedInputVisitor visitor;
        visitor.m_ifaceForces = ifaceForces;
        visitor.m_ifaceScopep = ifaceScopep;
        visitor.m_findRemote = !knownp;
        visitor.iterateConst(netlistp);
        size_t nodes = 0;
        if (!knownp) netlistp->foreach([&](const AstNode*) { ++nodes; });
        // Visit each pulled net once; repeated instances or port chains need no rescans.
        std::vector<const AstVar*> pulledps{visitor.m_pulledps.begin(), visitor.m_pulledps.end()};
        for (size_t index = 0; index < pulledps.size(); ++index) {
            for (const AstVar* const actualp : visitor.m_pullActualps[pulledps[index]]) {
                if (visitor.m_pulledps.emplace(actualp).second) pulledps.push_back(actualp);
            }
        }
        // Pulls, aliases and locally driven inputs need resolution, not just an incoming mask.
        pulledps.insert(pulledps.end(), visitor.m_aliasedps.begin(), visitor.m_aliasedps.end());
        pulledps.insert(pulledps.end(), visitor.m_unsafeReadps.begin(),
                        visitor.m_unsafeReadps.end());
        for (const AstVar* const varp : visitor.m_writtenps) {
            if (isForceRhsReadInput(varp)) pulledps.push_back(varp);
        }
        std::unordered_set<const AstVar*> unsafeReadps{pulledps.begin(), pulledps.end()};
        for (size_t index = 0; index < pulledps.size(); ++index) {
            for (const AstVar* const portp : visitor.m_readerps[pulledps[index]]) {
                if (unsafeReadps.emplace(portp).second) pulledps.push_back(portp);
            }
        }
        // After constant folding, the ports found before it, not what their check recorded
        V3TristateForcePorts remote;
        if (knownp) {
            remote.inputps = knownp->inputps;
            remote.inoutps = knownp->inoutps;
            remote.sideps = knownp->sideps;
            remote.feedbackps = knownp->feedbackps;
        } else {
            remote = visitor.findRemote(nodes);
        }
        if (!knownp) TristateForceUnmodeledVisitor::apply(netlistp, remote);
        Eligible result;
        for (const auto& pair : visitor.m_rhsInputps) {
            for (const AstVar* const rhsp : pair.second) {
                if (!visitor.m_writtenps.count(rhsp) && !unsafeReadps.count(rhsp)) {
                    result.rhsInputps.emplace(rhsp);
                }
            }
        }
        // Decided before clocking blocks are lowered, then kept
        const std::unordered_set<const AstVar*> domainps
            = knownp ? std::unordered_set<const AstVar*>{} : visitor.forceDomain();
        // The force values are checked before constant folding, and the merge is decided after it,
        // with clocking blocks, randomization and forks lowered in between. Folding only replaces
        // expressions with simpler ones: it may make a connection or a force value a variable
        // reference, adding a join or a force value the check never saw, or make a reference a
        // constant, removing one; other code it only reads less. So the check records the plain
        // connections, the force values, the forced nets and their connections, the variables each
        // check relied on and what depends on each variable. After folding, a port with a net or
        // hierarchical force value collapses only if every plain connection one net with it and
        // each of its force values were recorded, and no variable its check relied on depends on a
        // net that is one net with a forced port only after folding.
        std::unordered_set<const AstVar*> foldedps;
        // After it, the variables depending on a net of the domain only after it
        std::unordered_set<const AstVar*> affectedps;
        if (!knownp) {
            remote.plainPins = visitor.plainPins();
            remote.forcedNets = domainps;
            for (const auto& pair : visitor.m_rhsVarps) {
                for (const auto& value : pair.second) {
                    ++remote.forceValues[forceValueKey(pair.first, value)];
                }
            }
        } else {
            foldedps = visitor.foldedPorts(knownp->plainPins);
            std::vector<const AstVar*> pendingps;
            for (const AstVar* const netp : visitor.forceDomain()) {
                if (!knownp->forcedNets.count(netp) && affectedps.emplace(netp).second) {
                    pendingps.push_back(netp);
                }
            }
            std::vector<bool> doneCodes(knownp->codeWrites.size());
            while (!pendingps.empty()) {
                const auto it = knownp->readerCodes.find(pendingps.back());
                pendingps.pop_back();
                if (it == knownp->readerCodes.end()) continue;
                for (const size_t code : it->second) {
                    if (doneCodes[code]) continue;
                    doneCodes[code] = true;
                    for (const AstVar* const varp : knownp->codeWrites[code]) {
                        if (affectedps.emplace(varp).second) pendingps.push_back(varp);
                    }
                }
            }
        }
        std::optional<TristateForceWritersVisitor> writers;  // Built when a force value needs it
        size_t valueSeparate = 0;  // Ports only their force values keep separate
        std::unordered_map<const void*, bool> setDepends;  // See dependsOn
        for (const auto& pair : visitor.m_plainps) {
            bool ok = pair.second && !visitor.m_writtenps.count(pair.first)
                      && !visitor.m_pulledps.count(pair.first)
                      && !visitor.m_aliasedps.count(pair.first)
                      && !remote.inputps.count(pair.first);
            for (const AstVar* const netp : visitor.m_netps[pair.first]) {
                const char* const whyp
                    = visitor.m_pulledps.count(netp)    ? "connected to a pulled net"
                      : visitor.m_aliasedps.count(netp) ? "connected to an aliased net"
                      : visitor.m_xrefWrittenps.count(netp)
                          ? "connected to a net written through a hierarchical"
                            " reference"
                          : nullptr;
                if (whyp) {
                    ok = false;
                    visitor.m_blockedps.emplace(pair.first, whyp);
                }
            }
            for (const AstVar* const rhsp : visitor.m_rhsInputps[pair.first]) {
                if (!result.rhsInputps.count(rhsp)) ok = false;
            }
            bool valueOk = true;
            // After constant folding, whether the check relied on a net joined only after it
            const bool relied
                = knownp && dependsOn(knownp->queried, pair.first, affectedps, setDepends);
            // After constant folding, the number of forces of the port at each place, to each
            // value; before it, the values checked
            std::map<std::tuple<const AstVar*, const AstVar*, std::string>, size_t> siteCounts;
            std::set<std::tuple<const AstVar*, std::string, const AstNodeModule*>> checkedps;
            if (knownp) {
                for (const auto& value : visitor.m_rhsVarps[pair.first]) {
                    ++siteCounts[forceValueKey(pair.first, value)];
                }
            }
            for (const auto& value : visitor.m_rhsVarps[pair.first]) {
                const AstVar* const rhsp = value.varp;
                if (rhsp->dtypep()->skipRefp()->isFourstate()
                    && visitor.m_cellOutputps.count(rhsp)) {
                    ok = false;
                }
                // A net has the enable of its drivers when one of them is tristate and it has
                // no pull
                if (rhsp->isNet()
                    && (!visitor.m_zDrivenps.count(rhsp) || visitor.m_pulledps.count(rhsp))) {
                    ok = false;
                }
                if (!rhsp->isNet() && value.dotted.empty()) continue;
                // After constant folding, what the check saw must be unchanged
                if (knownp) {
                    // No more forces of the port at the place of this one, to the same value
                    const auto key = forceValueKey(pair.first, value);
                    const auto recordedIt = knownp->forceValues.find(key);
                    const bool valuesSame = recordedIt != knownp->forceValues.end()
                                            && siteCounts[key] <= recordedIt->second;
                    const char* const whyp
                        = foldedps.count(pair.first)
                              ? "one net through a connection that was not a variable when its"
                                " force values were checked"
                          : !valuesSame
                              ? "forced to a value that was not a variable when its force values"
                                " were checked"
                          : relied
                              ? "its force value depends on a net one net with a forced port only"
                                " after constant folding"
                              : nullptr;
                    if (whyp) {
                        UINFO(4, "Forced input '" << visitor.m_portModps[pair.first]->prettyName()
                                                  << "." << pair.first->prettyName()
                                                  << "' kept separate: " << whyp);
                        ok = false;
                    }
                }
                if (knownp || !valueOk) continue;
                if (!writers) {
                    writers.emplace(netlistp, domainps);
                    writers->dependents(remote.readerCodes, remote.codeWrites);
                }
                const AstNodeModule* const portModp = visitor.m_portModps[pair.first];
                const AstNodeModule* const ownModp = value.modp == portModp ? portModp : nullptr;
                // Each value is checked once, and the forces of the port once
                if (!checkedps.emplace(rhsp, value.dotted + "|" + value.inlined, ownModp).second) {
                    continue;
                }
                writers->queried(&remote.queried[pair.first]);
                if (!writers->forceValueOk(rhsp, pair.first, value.dotted, value.inlined, ownModp)
                    || (checkedps.size() == 1 && !writers->forcersOk(pair.first, portModp))) {
                    UINFO(4, "Force value " << rhsp->prettyNameQ() << " keeps '"
                                            << visitor.m_portModps[pair.first]->prettyName() << "."
                                            << pair.first->prettyName()
                                            << "' separate: " << writers->why());
                    remote.feedbackps.emplace(pair.first);
                    valueOk = false;
                    if (ok) ++valueSeparate;
                }
                writers->queried(nullptr);
            }
            if (remote.feedbackps.count(pair.first)) ok = false;
            if (ok) result.inputps.emplace(pair.first);
        }
        // A port forced to a net or through a hierarchical reference takes the enable of its
        // value from the port it is one net with, as do the eligible ports above it. Under a
        // wrapper port kept separate as its plain connection is a net that cannot be one net with
        // it, the wrapper port would be left with no enable from its connection: such a port and
        // the eligible ports below it on that chain stay separate.
        std::unordered_set<const AstVar*> enabledps;
        std::vector<const AstVar*> upps;
        for (const AstVar* const portp : result.inputps) {
            for (const auto& value : visitor.m_rhsVarps[portp]) {
                if ((value.varp->isNet() || !value.dotted.empty())
                    && enabledps.emplace(portp).second) {
                    upps.push_back(portp);
                }
            }
        }
        while (!upps.empty()) {
            const AstVar* const portp = upps.back();
            upps.pop_back();
            for (const AstVar* const netp : visitor.m_netps[portp]) {
                if (result.inputps.count(netp) && enabledps.emplace(netp).second) {
                    upps.push_back(netp);
                }
            }
        }
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> belowps;
        for (const AstVar* const portp : enabledps) {
            for (const AstVar* const netp : visitor.m_netps[portp]) {
                belowps[netp].push_back(portp);
            }
        }
        // A port taking its enable from its force value hands a port of an instance below it
        // only its value, so where V3Tristate reads that port's enable, the port and the
        // eligible ports below it stay separate
        std::vector<const AstVar*> seedps;
        if (!enabledps.empty()) {
            const std::unordered_set<const AstVar*> enUserps = visitor.enableUsers();
            for (const AstVar* const portp : enabledps) {
                for (const AstVar* const readerp : visitor.m_readerps[portp]) {
                    if (!enabledps.count(readerp) && enUserps.count(readerp)) {
                        seedps.push_back(portp);
                        break;
                    }
                }
            }
        }
        size_t wrapperSeparate = 0;
        // Separate the eligible ports below seedp, which is separate as whyp says
        const auto separateBelow = [&](const AstVar* seedp, const char* whyp) {
            std::vector<const AstVar*> separateps{seedp};
            while (!separateps.empty()) {
                const auto it = belowps.find(separateps.back());
                separateps.pop_back();
                if (it == belowps.end()) continue;
                for (const AstVar* const portp : it->second) {
                    if (!result.inputps.erase(portp)) continue;
                    ++wrapperSeparate;
                    UINFO(4, "Forced input '" << visitor.m_portModps[portp]->prettyName() << "."
                                              << portp->prettyName() << "' kept separate: under '"
                                              << visitor.m_portModps[seedp]->prettyName() << "."
                                              << seedp->prettyName() << "', " << whyp);
                    separateps.push_back(portp);
                }
            }
        };
        for (const auto& seed : visitor.m_blockedps) {
            if (!belowps.count(seed.first)) continue;
            UINFO(4, "Input '" << visitor.m_portModps[seed.first]->prettyName() << "."
                               << seed.first->prettyName() << "' separate from its connection: "
                               << seed.second << ", over forced input ports");
            ++wrapperSeparate;
            separateBelow(seed.first, seed.second);
        }
        // Every reader seed first, so the counts do not depend on the order of the seeds
        size_t readerSeparate = 0;
        const char* const readerWhyp = "read by a port of an instance below reading its enable";
        for (const AstVar* const seedp : seedps) {
            if (!result.inputps.erase(seedp)) continue;
            UINFO(4, "Forced input '" << visitor.m_portModps[seedp]->prettyName() << "."
                                      << seedp->prettyName() << "' kept separate: " << readerWhyp);
            ++readerSeparate;
        }
        // A seed separated already had the ports below it separated with it
        for (const AstVar* const seedp : seedps) separateBelow(seedp, readerWhyp);
        if (readerSeparate) {
            V3Stats::addStatSum(
                "Tristate, Forced input ports kept separate for ports reading them",
                readerSeparate);
        }
        // Counted in both passes, as folding may make a connection plain and seed another
        if (wrapperSeparate) {
            V3Stats::addStatSum("Tristate, Forced input ports kept separate under a wrapper port",
                                wrapperSeparate);
        }
        if (!knownp) {
            V3Stats::addStat("Tristate, Forced input ports kept separate for their force values",
                             valueSeparate);
        }
        result.remote = std::move(remote);
        result.aliasps = std::move(visitor.m_aliasedps);
        result.rhsInputActualps = std::move(visitor.m_readInputActualps);
        result.pulledps = std::move(visitor.m_pulledps);
        result.xrefWrittenps = std::move(visitor.m_xrefWrittenps);
        return result;
    }
};

//######################################################################
// Preserve typed force-domain connections before constants erase net identities.
class TristatePrepareForceVisitor final : public VNVisitor {
    const TristateForcedInputVisitor::Eligible& m_eligible;  // INPUT eligibility, INOUT pulls
    const std::unordered_set<AstVar*>& m_markedps;  // Marked forced only by an earlier marking
    const bool m_ifaceForces;  // See V3TristateForcePorts
    // Once known, the variables that support applies to, see TristateVisitor::m_ifaceScopeps
    const std::unordered_set<const AstVar*>* const m_ifaceScopep;
    const AstNodeModule* m_modp = nullptr;  // Current module
    const AstNodeModule* m_cellModp = nullptr;  // Module of the cell the visit is in
    std::unordered_map<AstVar*, std::vector<AstVar*>> m_actualps;  // Typed port-to-actual edges
    std::vector<AstVar*> m_pendingps;  // Force propagation worklist
    std::unordered_set<AstVar*> m_forcedps;  // Connections a force reaches

    // A class has no instance
    void visit(AstClass*) override {}
    void visit(AstCell* nodep) override {
        VL_RESTORER(m_cellModp);
        m_cellModp = m_ifaceForces ? nodep->modp() : nullptr;
        iterateChildren(nodep);
    }
    void visit(AstPin* nodep) override {
        AstVar* const portp = nodep->modVarp();
        if (portp && !portp->isForceable()
            && ((portp->isInout() && !m_eligible.remote.inoutps.count(portp))
                || m_eligible.inputps.count(portp))) {
            const AstNodeModule* const cellModp
                = !m_ifaceScopep || m_ifaceScopep->count(portp) ? m_cellModp : nullptr;
            if (AstVar* const actualp = forceNetp(nodep, m_modp, cellModp)) {
                if (!portp->isInout() || !m_eligible.pulledps.count(actualp)) {
                    m_actualps[portp].push_back(actualp);
                    if (portp->isForced() && !m_markedps.count(portp)) {
                        m_pendingps.push_back(portp);
                    }
                    if (VN_IS(cellModp, Iface) && portp->isInout()) {
                        // An inout port of an interface shares the force state of its net, once
                        // a force of such a port reaches it
                        m_actualps[actualp].push_back(portp);
                        if (VN_IS(m_modp, Iface) && actualp->isForced()
                            && !m_markedps.count(actualp)) {
                            m_pendingps.push_back(actualp);
                        }
                    }
                }
            }
        }
        iterateChildren(nodep);
    }
    void visit(AstNodeModule* nodep) override {
        VL_RESTORER(m_modp);
        m_modp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

    TristatePrepareForceVisitor(AstNetlist* nodep,
                                const TristateForcedInputVisitor::Eligible& eligible,
                                const std::unordered_set<AstVar*>& markedps, bool ifaceForces,
                                const std::unordered_set<const AstVar*>* ifaceScopep)
        : m_eligible{eligible}
        , m_markedps{markedps}
        , m_ifaceForces{ifaceForces}
        , m_ifaceScopep{ifaceScopep} {
        iterate(nodep);
        // Under a force or release of an interface's inout port, reads of every such port take
        // the enable a force domain gives, not only those a force reaches
        if (ifaceForces && !inlineIfaceInouts(nodep).empty()) {
            for (AstNode* modp = nodep->modulesp(); modp; modp = modp->nextp()) {
                if (!VN_IS(modp, Iface)) continue;
                for (AstNode* stmtp = VN_AS(modp, Iface)->stmtsp(); stmtp;
                     stmtp = stmtp->nextp()) {
                    AstVar* const portp = VN_CAST(stmtp, Var);
                    if (!portp || portp->declDirection() != VDirection::INOUT
                        || portp->isForceable() || m_eligible.remote.inoutps.count(portp)
                        || (m_ifaceScopep && !m_ifaceScopep->count(portp))) {
                        continue;
                    }
                    m_forcedps.emplace(portp);
                    m_pendingps.push_back(portp);
                }
            }
        }
        std::unordered_set<AstVar*> expandedps;
        for (size_t index = 0; index < m_pendingps.size(); ++index) {
            AstVar* const portp = m_pendingps[index];
            if (!expandedps.emplace(portp).second) continue;
            for (AstVar* const actualp : m_actualps[portp]) {
                m_forcedps.emplace(actualp);
                m_pendingps.push_back(actualp);
            }
        }
    }

public:
    // The inout ports of interfaces a force or release other than in a task or function names
    static std::unordered_set<const AstVar*> inlineIfaceInouts(AstNetlist* nodep) {
        std::unordered_set<const AstVar*> portps;
        for (AstNode* modp = nodep->modulesp(); modp; modp = modp->nextp()) {
            if (!VN_IS(modp, Iface)) continue;
            for (AstNode* stmtp = VN_AS(modp, Iface)->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                const AstVar* const varp = VN_CAST(stmtp, Var);
                if (varp && varp->declDirection() == VDirection::INOUT) portps.emplace(varp);
            }
        }
        if (portps.empty()) return portps;
        std::unordered_set<const AstNodeStmt*> ftaskStmtps;
        nodep->foreach([&](const AstNodeFTask* ftaskp) {
            ftaskp->foreach([&](const AstNodeStmt* stmtp) {
                if (VN_IS(stmtp, AssignForce) || VN_IS(stmtp, Release)) ftaskStmtps.emplace(stmtp);
            });
        });
        std::unordered_set<const AstVar*> namedps;
        nodep->foreach([&](AstNodeStmt* stmtp) {
            AstNodeExpr* lhsp = nullptr;
            if (AstAssignForce* const forcep = VN_CAST(stmtp, AssignForce)) lhsp = forcep->lhsp();
            if (AstRelease* const releasep = VN_CAST(stmtp, Release)) lhsp = releasep->lhsp();
            if (!lhsp || ftaskStmtps.count(stmtp)) return;
            while (const AstSel* const selp = VN_CAST(lhsp, Sel)) lhsp = selp->fromp();
            const AstNodeVarRef* const refp = VN_CAST(lhsp, NodeVarRef);
            if (refp && portps.count(refp->varp())) namedps.emplace(refp->varp());
        });
        return namedps;
    }
    // Before constant folding, mark forced the connections the forces of eligible ports reach
    static void apply(AstNetlist* nodep, V3TristateForcePorts& forcePorts, bool ifaceForces) {
        const TristateForcedInputVisitor::Eligible eligible
            = TristateForcedInputVisitor::eligible(nodep, nullptr, ifaceForces);
        forcePorts = eligible.remote;
        forcePorts.ifaceForces = ifaceForces;
        const TristatePrepareForceVisitor visitor{nodep, eligible, {}, ifaceForces, nullptr};
        for (AstVar* const varp : visitor.m_forcedps) {
            if (!varp->isForced()) forcePorts.markedps.emplace(varp);
            varp->setForcedByCode();
        }
    }
    // After it, mark exactly the connections the forces of the ports eligible then reach, of
    // those not forced by code, recorded in markedps; whether any mark changed
    static bool remark(AstNetlist* nodep, const TristateForcedInputVisitor::Eligible& eligible,
                       std::unordered_set<AstVar*>& markedps, bool ifaceForces,
                       const std::unordered_set<const AstVar*>* ifaceScopep) {
        const TristatePrepareForceVisitor visitor{nodep, eligible, markedps, ifaceForces,
                                                  ifaceScopep};
        bool changed = false;
        for (AstVar* const varp : markedps) {
            if (varp->isForced() && !visitor.m_forcedps.count(varp)) {
                varp->clearForcedByCode();
                changed = true;
            }
        }
        for (AstVar* const varp : visitor.m_forcedps) {
            if (varp->isForced()) continue;
            varp->setForcedByCode();
            markedps.emplace(varp);
            changed = true;
        }
        return changed;
    }
};

//######################################################################

//######################################################################
// The nodes of each kind the analyses before TristateVisitor's iteration look for, in the order
// AstNode::foreach finds them, found in one walk of the netlist, not one per analysis. Nodes
// added later are not in it.

class TristateNodeIndex final {
    std::vector<AstNode*> m_aliasps;  // AstAlias
    std::vector<AstNode*> m_assignps;  // AstNodeAssign
    std::vector<AstNode*> m_assignWps;  // AstAssignW
    std::vector<AstNode*> m_caseps;  // AstCase
    std::vector<AstNode*> m_cellps;  // AstCell
    std::vector<AstNode*> m_forceps;  // AstAssignForce
    std::vector<AstNode*> m_ftaskps;  // AstNodeFTask
    std::vector<AstNode*> m_ftaskRefps;  // AstNodeFTaskRef
    std::vector<AstNode*> m_ifaceps;  // AstIface
    std::vector<AstNode*> m_moduleps;  // AstModule
    std::vector<AstNode*> m_pinps;  // AstPin
    std::vector<AstNode*> m_pullps;  // AstPull
    std::vector<AstNode*> m_selps;  // AstSel
    std::vector<AstNode*> m_varps;  // AstVar

    // The nodes of kind T_Node, specialized below for each kind indexed
    template <typename T_Node>
    const std::vector<AstNode*>& nodesOf() const = delete;

public:
    explicit TristateNodeIndex(AstNetlist* netlistp) {
        netlistp->foreach([this](AstNode* nodep) {
            if (VN_IS(nodep, NodeAssign)) {
                m_assignps.push_back(nodep);
                if (VN_IS(nodep, AssignW)) m_assignWps.push_back(nodep);
                if (VN_IS(nodep, AssignForce)) m_forceps.push_back(nodep);
            } else if (VN_IS(nodep, Alias)) {
                m_aliasps.push_back(nodep);
            } else if (VN_IS(nodep, Case)) {
                m_caseps.push_back(nodep);
            } else if (VN_IS(nodep, Cell)) {
                m_cellps.push_back(nodep);
            } else if (VN_IS(nodep, NodeFTask)) {
                m_ftaskps.push_back(nodep);
            } else if (VN_IS(nodep, NodeFTaskRef)) {
                m_ftaskRefps.push_back(nodep);
            } else if (VN_IS(nodep, Iface)) {
                m_ifaceps.push_back(nodep);
            } else if (VN_IS(nodep, Module)) {
                m_moduleps.push_back(nodep);
            } else if (VN_IS(nodep, Pin)) {
                m_pinps.push_back(nodep);
            } else if (VN_IS(nodep, Pull)) {
                m_pullps.push_back(nodep);
            } else if (VN_IS(nodep, Sel)) {
                m_selps.push_back(nodep);
            } else if (VN_IS(nodep, Var)) {
                m_varps.push_back(nodep);
            }
        });
    }
    // Call f on each node of the kind it takes, as AstNode::foreach of the netlist would
    template <typename T_Callable>
    void foreach(T_Callable&& f) const {
        using T_Node = typename FunctionArgNoPointerNoCV<T_Callable, 0>::type;
        for (AstNode* const nodep : nodesOf<T_Node>()) f(static_cast<T_Node*>(nodep));
    }
};
template <>
const std::vector<AstNode*>& TristateNodeIndex::nodesOf<AstAlias>() const {
    return m_aliasps;
}
template <>
const std::vector<AstNode*>& TristateNodeIndex::nodesOf<AstNodeAssign>() const {
    return m_assignps;
}
template <>
const std::vector<AstNode*>& TristateNodeIndex::nodesOf<AstAssignW>() const {
    return m_assignWps;
}
template <>
const std::vector<AstNode*>& TristateNodeIndex::nodesOf<AstCase>() const {
    return m_caseps;
}
template <>
const std::vector<AstNode*>& TristateNodeIndex::nodesOf<AstCell>() const {
    return m_cellps;
}
template <>
const std::vector<AstNode*>& TristateNodeIndex::nodesOf<AstAssignForce>() const {
    return m_forceps;
}
template <>
const std::vector<AstNode*>& TristateNodeIndex::nodesOf<AstNodeFTask>() const {
    return m_ftaskps;
}
template <>
const std::vector<AstNode*>& TristateNodeIndex::nodesOf<AstNodeFTaskRef>() const {
    return m_ftaskRefps;
}
template <>
const std::vector<AstNode*>& TristateNodeIndex::nodesOf<AstIface>() const {
    return m_ifaceps;
}
template <>
const std::vector<AstNode*>& TristateNodeIndex::nodesOf<AstModule>() const {
    return m_moduleps;
}
template <>
const std::vector<AstNode*>& TristateNodeIndex::nodesOf<AstPin>() const {
    return m_pinps;
}
template <>
const std::vector<AstNode*>& TristateNodeIndex::nodesOf<AstPull>() const {
    return m_pullps;
}
template <>
const std::vector<AstNode*>& TristateNodeIndex::nodesOf<AstSel>() const {
    return m_selps;
}
template <>
const std::vector<AstNode*>& TristateNodeIndex::nodesOf<AstVar>() const {
    return m_varps;
}

//######################################################################

class TristateVisitor final : public TristateBaseVisitor {
    // NODE STATE
    //   *::user1p              -> pointer to output enable __en expressions
    //   *::user2               -> int - visit and diagnostic flags, see U2_ enum
    //   AstVar::user3p         -> See AuxAstVar via m_varAux
    //   AstNodeModule::user3p  -> PortAlias vector via m_modPortAliases
    // See TristateGraph:
    //   AstVar::user4p         -> TristateVertex* for variable being built
    //   AstStmt::user4p        -> TristateVertex* for this statement
    const VNUser1InUse m_inuser1;
    const VNUser2InUse m_inuser2;
    const VNUser3InUse m_inuser3;
    const VNUser4InUse m_inuser4;
    // Input ports an instance connects to a constant with Z bits. Tristate in their module,
    // with only an enable input from the connections (see visit(AstPin)).
    std::unordered_set<const AstVar*> m_zInputs;
    // Wired-AND nets an input of m_zInputs drives, tristate so a z of the input is resolved
    std::unordered_set<const AstVar*> m_zInputWiredps;

    struct AuxAstVar final {
        AstPull* pullp = nullptr;  // pullup/pulldown direction (whole variable)
        AstVar* outVarp = nullptr;  // output __out var
        bool ifaceTristate = false;  // Interface var known to be tristate (set when the
                                     // interface module is processed). Lets a module that
                                     // drives this var across hierarchy with a plain (non-Z)
                                     // assign be recognised as a tristate contributor even
                                     // though that module's own graph has no Z on the net.
        // A source of 'z where read: tristate in its module, or a port connected to such a value
        bool zSource = false;
        bool portContrib = false;  // Input port of a module driven across hierarchy: its
                                   // connection is one more driver, resolved with the others
                                   // as an interface net's (combineIfaceContribs)
        std::map<int, int> bitPulls;  // Per-bit pull: bit_index -> direction (1=up, 0=down)
        VStrength pullStrength = VStrength::PULL;  // Weakest strength of the pulls
        VStrength outStrength = VStrength::STRONG;  // Strength of a port's drivers, for the
                                                    // connection driving the outside net
        VStrength outStrength0 = VStrength::STRONG;  // Its strength for 0s, if unequal
        VStrength outStrength1 = VStrength::STRONG;  // Its strength for 1s, if unequal
        bool strongDrivers = true;  // A port whose own drivers all drive with strong strength
        bool wiredConnection = false;  // A port an instance connects to a wired net
        bool unequalNet = false;  // On a net with drivers that are no equals, see markUnequalNets
        AstAssignW* resolvedAssignp = nullptr;  // Assignment of its resolved value or enable
        VStrength cellStrength = VStrength::HIGHZ;  // Strength of the cells' ports writing it
        bool cellStrengthMixed = false;  // Cells' ports write it with differing strengths
        bool assigned = false;  // Written as a whole other than by a cell's port connection
        bool hasLocalInoutDriver = false;  // INOUT has a driver before adding a floating default
        std::vector<bool> selBits;  // Bits written by constant selects
        int selBitCount = 0;  // Number of bits set in selBits
        bool cellOutput = false;  // Written by a cell's port connection, so may carry a z the
                                  // cell's module did not recognise as tristate
        bool resolvedTristate = false;  // This variable has undergone tristate resolution
        bool elemZ = false;  // An element or member procedurally written with z, stored as x
        AstVar* renVarp = nullptr;  // Input __ren: enable of the net an input port connects to
        bool xrefRead = false;  // A port read through a hierarchical reference
        bool drivenInside
            = false;  // An unconnected input port its module drives, see readsConnectionEn
        bool xrefWritten = false;  // Written through a hierarchical reference
        bool caseEnBeforeGraph = false;  // A comparison requested an enable before graphing
        // A hierarchical case comparison or force value reads the resolved enable
        bool hierReadEn = false;
        bool pulled = false;  // Has a pull, known once graphed
        // Bits a pull in this module pulls, known once graphed, so before any read takes them
        std::vector<bool> graphedPullBits;
        bool inIface = false;  // Variable of an interface
        bool forceRhsReadEn = false;  // Direct force RHS whose resolved read enable is prepared
        AstVar* forcedPortEnVarp = nullptr;  // Of a forced port, see makeForcedPortEn
        AstVar* renPortp = nullptr;  // Of a __ren, its input port
        bool xrefNetCaseEn = false;  // A net of a module compared through a hierarchical reference
        AstVar* xrefReadEnVarp = nullptr;  // Its enable, driven in its module
        // The enable of the value of the only driver of a net, through a hierarchical reference
        // from another module, which that module drives, see visitXrefWriterEn
        AstVar* xrefWriterEnVarp = nullptr;
        AstVar* drivenEnVarp = nullptr;  // Enable formed from its drivers, see newDrivenNetEnp
        // Forced port: the enable of the net it connects to, which its force also forces
        AstVar* resolvedEnVarp = nullptr;
        // Ordinary INOUT relays read the parent resolver for a downstream prepared pin.
        AstVar* inoutReadRelayp = nullptr;
        // Pull-aware read enable of a pulled net read by INOUT pins or, forced, by case
        // equality, forced with the net
        AstVar* pullReadEnVarp = nullptr;
    };

    VNUser3Allocator<AstVar, AuxAstVar> m_varAux;
    // __ren pins whose enable is yet to be formed -> __en of the instance's input, if any
    std::unordered_map<AstPin*, AstVar*> m_renPins;
    // Continuous drivers of each variable of m_netDriversModp, see newDrivenNetEnp
    std::unordered_map<const AstVar*, std::vector<AstAssignW*>> m_netDriverps;
    const AstNodeModule* m_netDriversModp = nullptr;  // Module m_netDriverps is of
    // Nets of m_netDriversModp an alias joins to a driven net
    std::unordered_set<const AstVar*> m_aliasDrivenps;
    // The drivers of each net an alias joins, shared by its group, see netDrivers
    std::unordered_map<const AstVar*, std::shared_ptr<const std::vector<AstAssignW*>>>
        m_aliasDriverps;
    std::unordered_set<const AstVar*> m_followedNetps;  // Nets newDrivenNetEnp is following
    bool m_inDrivenNetPrepass = false;  // In formDrivenNetDeps
    const AstNodeModule* m_hierReadsModp = nullptr;  // Module m_hierReadps is of
    std::unordered_set<const AstVar*> m_hierReadps;  // See readsHierWritten
    // Nets of this module whose driven enable newDrivenNetEnp declined, not in a loop
    std::unordered_set<const AstVar*> m_drivenNetDeclinedps;
    std::unordered_set<const AstVar*> m_drivenNetProvenps;  // Whose drivers were found never z
    size_t m_drivenNetLoops = 0;  // Loops of nets newDrivenNetEnp met, see m_drivenNetDeclinedps
    // The pin of m_cellp connecting each port, see cellPinp
    std::unordered_map<const AstVar*, AstPin*> m_cellPinps;
    // Each net newDrivenNetEnp formed an enable of, and the variable holding that enable
    std::unordered_map<const AstVar*, AstVar*> m_drivenNetEnVarps;
    bool m_inDriverEn = false;  // Forming the enable of a driver's value
    bool m_inScopeWriterEn = false;  // Forming that of the driver of a net of the scope
    // Output port -> the port whose value, with its connection's drive state, it carries
    std::unordered_map<const AstVar*, const AstVar*> m_forwardedOutps;
    // Outputs that forward a port of another instance, each with that reference
    std::unordered_map<const AstVar*, AstVarXRef*> m_forwardedXrefOutps;

    // TYPES
    struct RefStrength final {
        AstNodeVarRef* m_varrefp;  // Variable reference this strength/enable info was found on
        AstNodeAssign* m_assignp;  // Assignment containing m_varrefp
        const AstNodeProcedure* m_procedurep;  // Process containing m_assignp, if procedural
        AstNodeExpr* m_enLhsp;  // Procedural enable LHS with same footprint as m_varrefp
        AstNodeVarRef* m_enVarrefp;  // Variable reference within m_enLhsp to retarget
        AstNodeExpr* m_enRhsp;  // Procedural enable value matching m_enLhsp
        VStrength m_strength;  // Drive strength of the assignment/procedural write
        VStrength m_strength0;  // Source strength for zero, before retargeting
        VStrength m_strength1;  // Source strength for one, before retargeting
        AstDelay* m_delayp;  // Explicit delay on the continuous assignment
        RefStrength(AstNodeVarRef* varrefp, AstNodeAssign* assignp,
                    const AstNodeProcedure* procedurep, AstNodeExpr* enLhsp,
                    AstNodeVarRef* enVarrefp, AstNodeExpr* enRhsp, VStrength strength,
                    AstDelay* delayp)
            : m_varrefp{varrefp}
            , m_assignp{assignp}
            , m_procedurep{procedurep}
            , m_enLhsp{enLhsp}
            , m_enVarrefp{enVarrefp}
            , m_enRhsp{enRhsp}
            , m_strength{strength}
            , m_strength0{strength}
            , m_strength1{strength}
            , m_delayp{delayp} {
            if (AstAssignW* const assignWp = VN_CAST(assignp, AssignW)) {
                if (AstStrengthSpec* const specp = assignWp->strengthSpecp()) {
                    m_strength0 = specp->strength0();
                    m_strength1 = specp->strength1();
                }
            }
        }
    };
    struct StrengthTerm final {
        VStrength m_strength;  // Strength the term drives with
        AstVar* m_datap;  // Value, z bits 0, or nullptr if it drives 0s only; for the 1s of a
                          // driver also its enable
        AstNodeExpr* m_enp;  // Enable
    };
    struct PortAlias final {
        AstVar* m_port1p = nullptr;  // Canonical module inout port variable
        AstVar* m_port2p = nullptr;  // Aliased module inout port variable
        int m_lsb1 = 0;  // LSB bit offset within m_port1p
        int m_lsb2 = 0;  // LSB bit offset within m_port2p
        int m_width = 0;  // Aliased slice width in bits
    };
    struct SlicePiece final {
        AstVar* m_varp = nullptr;  // Target variable for this bit slice
        int m_lsb = 0;  // LSB bit offset within m_varp
        int m_width = 0;  // Slice width in bits
    };
    struct SlicePair final {
        AstAlias* m_aliasp = nullptr;  // Source AstAlias, or nullptr for child port aliases
        SlicePiece m_a;  // First aligned variable slice
        SlicePiece m_b;  // Second aligned variable slice
    };
    struct AliasMapping final {
        SlicePiece m_local;  // Local variable slice being replaced
        SlicePiece m_canon;  // Canonical variable slice it maps to
    };
    struct CutEdge final {
        size_t m_dstVar;  // Destination variable index
        int m_srcLsb;  // Source slice LSB
        int m_srcEnd;  // Source slice exclusive MSB
        int m_dstLsb;  // Destination slice LSB
    };
    struct CutEdgeTree final {
        std::vector<CutEdge> m_edges;  // Edges sorted by m_srcLsb
        std::vector<int> m_maxEnd;  // Maximum m_srcEnd in subtree

        void buildNodeRecurse(size_t node, size_t l, size_t r) {
            if (l + 1 == r) {
                m_maxEnd[node] = m_edges[l].m_srcEnd;
                return;
            }
            const size_t mid = l + (r - l) / 2;
            buildNodeRecurse(node * 2, l, mid);
            buildNodeRecurse(node * 2 + 1, mid, r);
            m_maxEnd[node] = std::max(m_maxEnd[node * 2], m_maxEnd[node * 2 + 1]);
        }
        static bool cmpEdgeLsb(const CutEdge& a, const CutEdge& b) {
            return a.m_srcLsb < b.m_srcLsb;
        }
        void build() {
            UASSERT(!m_edges.empty(), "Empty cut edge tree");
            std::stable_sort(m_edges.begin(), m_edges.end(), cmpEdgeLsb);
            m_maxEnd.resize(4 * m_edges.size());
            buildNodeRecurse(1, 0, m_edges.size());
        }
        void propagateNodeRecurse(size_t node, size_t l, size_t r, int pos,
                                  std::vector<std::set<int>>& cuts,
                                  std::vector<std::pair<size_t, int>>& worklist) const {
            if (m_edges[l].m_srcLsb >= pos || m_maxEnd[node] <= pos) return;
            if (l + 1 == r) {
                const CutEdge& edge = m_edges[l];
                const int dstPos = edge.m_dstLsb + (pos - edge.m_srcLsb);
                if (cuts[edge.m_dstVar].emplace(dstPos).second) {
                    worklist.emplace_back(edge.m_dstVar, dstPos);
                }
                return;
            }
            const size_t mid = l + (r - l) / 2;
            propagateNodeRecurse(node * 2, l, mid, pos, cuts, worklist);
            propagateNodeRecurse(node * 2 + 1, mid, r, pos, cuts, worklist);
        }
        void propagate(int pos, std::vector<std::set<int>>& cuts,
                       std::vector<std::pair<size_t, int>>& worklist) const {
            propagateNodeRecurse(1, 0, m_edges.size(), pos, cuts, worklist);
        }
    };
    struct LhsProjection final {
        AstNodeExpr* m_lhsp;  // LHS giving the enable assign
        AstNodeVarRef* m_varrefp;  // Variable reference within m_lhsp to retarget to enable var
        AstNodeExpr* m_enp;  // Procedural enable value to assign through m_lhsp
    };
    struct ProceduralEnable final {
        AstNodeExpr* m_lhsp;  // Enable LHS piece to concat onto the combined assignment LHS
        AstNodeExpr* m_rhsp;  // Enable value piece to concat onto the combined assignment RHS
    };
    using RefStrengthVec = std::vector<RefStrength>;
    using VarMap = std::map<AstVar*, RefStrengthVec*>;
    using Assigns = std::vector<AstAssignW*>;
    using VarToAssignsMap = std::map<AstVar*, Assigns>;
    using AssignEnableMap = std::map<AstNodeAssign*, AstNodeExpr*>;
    using ProceduralEnableMap = std::map<AstNodeAssign*, std::vector<ProceduralEnable>>;
    enum : uint8_t {
        U2_GRAPHING = 1,  // bit[0] if did m_graphing visit
        U2_NONGRAPH = 2,  // bit[1] if did !m_graphing visit
        U2_BOTH = 3,  // Both visit bits set
        U2_PULL_UNSUPPORTED = 4,  // Pull propagation already diagnosed this node
        U2_PIN_ASSIGN = 8,  // Assignment of a port connection's output
        U2_IFACE_CASE = 16,  // Comparison recorded in m_ifaceCaseVarps
        U2_WIRED_MERGE = 32,  // '&' or '|' merging the drivers of a wired net
        U2_WIRED_PART = 64  // Placing a driver of part of a wired net, see visitWiredPart
    };

    // MEMBERS
    bool m_graphing = false;  // Major mode - creating graph
    //
    AstNodeModule* m_modp = nullptr;  // Current module
    std::unordered_set<const AstVar*> m_modVarps;  // Variables of the current module
    // Temporaries the current module made, see reconnectPin and modAddStmtp. Not in
    // m_modVarps, which also selects the nets that the drive state checks treat as its own.
    std::unordered_set<const AstVar*> m_modTempps;
    AstCell* m_cellp = nullptr;  // current cell
    VarMap m_lhsmap;  // Tristate left-hand-side driver map
    VarToAssignsMap m_assigns;  // Assigns in current module
    // Variables the assignments in current module forward each variable's value to
    std::unordered_map<const AstVar*, std::vector<AstVar*>> m_valueReaders;
    // Ordinary INOUT read-enable leaves receive pull masks after pull propagation.
    std::vector<std::pair<AstVar*, AstNodeExpr*>> m_inoutReadEnps;
    // Pulled actuals cannot share the raw driver enable of an INOUT force alias.
    std::unordered_set<const AstVar*> m_inoutPulledps;
    // Nets with an alias or a hierarchical writer, which tristate resolution cannot represent
    std::unordered_set<const AstVar*> m_unresolvedWriterps;
    // Inout ports kept off force domains, see TristateForcedInputVisitor::findRemote
    std::unordered_set<const AstVar*> m_remoteInoutps;
    // Forced input ports fed from an inout port, lowered as without force domains
    std::unordered_set<const AstVar*> m_remoteInputps;
    // Ports kept off force domains by a select with a side effect feeding one of their
    // connections, see TristateForceUnmodeledVisitor
    std::unordered_set<const AstVar*> m_sideBlockedps;
    // Of those, the forced ones every connection of which has an enable newConnectionEnp forms
    std::unordered_set<const AstVar*> m_formedRemoteps;
    // Forced input ports of no force domain of their own whose connection may carry a z
    // through drivers whose enables are not formed, which read their connection's enable as an
    // input that is not forced does, see findFormedRemotes
    std::unordered_set<const AstVar*> m_unformedForcedps;
    // Nets such connections read that only a forwarded output drives, see setForwardedOutputEn
    std::unordered_set<const AstVar*> m_forwardedNetps;
    // Of those, the ones of the current module whose enable is read, in the order first read,
    // and the ones whose enable setForwardedOutputEn drove
    std::vector<AstVar*> m_forwardedNetReadps;
    std::unordered_set<const AstVar*> m_forwardedNetSeenps;
    std::unordered_set<const AstVar*> m_forwardedNetDrivenps;
    // Variables forced with a value that may be z
    std::unordered_set<const AstVar*> m_zForcedps;
    // Variables a force targets with a value that is not a constant
    std::unordered_set<const AstVar*> m_varForcedps;
    // Variables a force that may run targets: not one only in a task or function never called
    std::unordered_set<const AstVar*> m_liveForcedps;
    // Inout ports of interfaces a release that may run targets, each with the first such release
    std::unordered_map<const AstVar*, const AstRelease*> m_liveReleasedps;
    // Variables whose value may hold a z, see findZCapable
    std::unordered_set<const AstVar*> m_zCapableps;
    // Forming the enables of the operands whose value a condition, select, concatenation,
    // replication or stream passes on
    bool m_inValueEn = false;
    // Forming the enables within a gate's input, whose z the gate drives as x (IEEE 1800-2023
    // 28.6), so a port read there keeps its value-only path
    bool m_inGateInput = false;
    // Forced pulled nets with a pull-aware read enable, and the mask of its pulled bits, which
    // is set once the pulls of all modules are known, see newForcedReadEnp
    std::vector<std::pair<AstVar*, AstConst*>> m_forcedPullMasks;
    // Wired net, or element of an unpacked array of wired nets, by net and unpacked indices
    using WiredElem = std::pair<AstVar*, std::vector<int>>;
    std::map<WiredElem, Assigns> m_wiredAssigns;  // Continuous drivers of wired elements
    // The values of the whole drivers of each wired net, merged into its one driver
    std::unordered_map<const AstVar*, std::vector<AstNodeExpr*>> m_wiredDriverps;
    AssignEnableMap m_assignEnps;  // Raw enable expression for each procedural assignment
    ProceduralEnableMap m_proceduralEnables;  // Enable updates to merge into assignments
    int m_unique = 0;
    bool m_alhs = false;  // On LHS of assignment
    bool m_inAlias = false;  // Inside alias statement
    bool m_inForceLhs = false;  // On LHS of force or release
    bool m_forceNeverZ = false;  // On LHS of a force whose value is never z
    bool m_forcedIfacePorts = false;  // Some interface inout port has a force domain
    // Comparisons of forced interface ports reported unsupported, which stay in the tree
    std::unordered_set<const AstNode*> m_unsupCompareps;
    // Input arguments of tasks and functions no call passes a value that may be z
    std::unordered_set<const AstVar*> m_neverZArgps;
    // Forces of nets of interfaces to a value that is never z
    std::unordered_set<const AstAssignForce*> m_neverZForceps;
    // Connections of the inout ports of interfaces, with the modules they connect
    struct IfaceInoutPin final {
        const AstPin* m_pinp;  // The connection
        const AstNodeModule* m_modp;  // Module of the instance
        const AstNodeModule* m_cellModp;  // Interface instantiated
        // The net or outer port the connection joins with its port into one net, or nullptr
        AstVar* joinedp() const { return forceNetp(m_pinp, m_modp, m_cellModp); }
    };
    std::vector<IfaceInoutPin> m_ifaceInoutPins;
    // Inout ports of interfaces a force or release names, and those relays join to them
    std::unordered_set<const AstVar*> m_ifaceNamedps;
    bool m_ifaceNamedInline = false;  // One is named other than in a task or function
    // A force of an inout port of an interface that this pass supports only as far as it forms
    // the enables of its value: any other use of a high impedance of such ports is reported
    bool m_ifaceGuard = false;
    std::unordered_set<const AstVar*> m_anyZForcedps;  // m_zForcedps before findNeverZArgs
    // Variables that support applies to: the nets and inout ports of interfaces such a force
    // names one of, what connections of inout ports join to them, and the nets and ports a high
    // impedance may pass to or from those through assignments, connections and forces. Any other
    // variable is lowered as in a design without such a force.
    std::unordered_set<const AstVar*> m_ifaceScopeps;
    // With m_ifaceGuard, each comparison of enables of a net or port that may be z: where, of
    // what, and the variables those are read from, see rejectUndrivenEnables
    struct ComparedEnable final {
        FileLine* flp;
        const AstVar* varp;
        std::vector<const AstVar*> enVarps;
        std::vector<const AstVar*> readps;  // All of those the value reads
    };
    std::vector<ComparedEnable> m_comparedEnables;
    std::unordered_set<const AstVar*> m_unknownEnps;  // Enables given a value as not known
    std::unordered_set<const AstNodeStmt*> m_pairedForces;  // Forces that force an enable too
    // Input ports with a connection, and nets an output drives, whose enable is not formed
    std::unordered_set<const AstVar*> m_ifaceUnformedps;
    // Not of m_ifaceScopeps, but may be z, a force not taken as a driver as without the support
    std::unordered_set<const AstVar*> m_ifaceOtherZps;
    std::vector<const AstVar*> m_ifaceScopeSeedps;  // Those the forces are of
    // Nets of m_ifaceScopeps of interfaces a force overrides the drivers of; and those that are
    // if of it
    std::unordered_set<const AstVar*> m_ifaceOverrideps;
    std::unordered_set<const AstVar*> m_ifaceMayOverrideps;
    bool m_ifaceNamedConstZ = false;  // One is forced to a constant with z bits
    // With m_ifaceGuard, a force or release of a net of an interface, or a driver of one released,
    // out of m_ifaceScopeps
    struct OutsideForce final {
        const AstNode* m_nodep;  // The statement, or pin
        AstNodeModule* m_modp;  // Module of that
        AstVar* m_varp;  // The net
        string m_path;  // Resolved path of its interface, if not that module
    };
    std::vector<OutsideForce> m_outsideForces;
    std::vector<OutsideForce> m_outsideReleases;
    std::vector<OutsideForce> m_outsideDrivers;
    std::unordered_set<const AstVar*> m_ifaceNamedNetps;  // Nets of interfaces so named
    // Nets of modules, not ports, that may be z and the value of a forced inout port or net of an
    // interface reaches through continuous assignments
    std::unordered_set<const AstVar*> m_ifaceFedps;
    // Nets of interfaces a hierarchical reference forces to a value that may be z
    std::unordered_set<const AstVar*> m_ifaceXrefZps;
    // Inout ports of interfaces without a force domain, lowered as before those: driven through a
    // hierarchical reference, or without a connection that findIfaceInouts gives one
    std::unordered_set<const AstVar*> m_ifaceDomainlessps;
    // Nets of modules joined to a forced inout port of an interface that may be z, tristate so
    // that the port's force also forces their enable
    std::unordered_set<const AstVar*> m_ifaceForcedNetps;
    // Forced interface nets whose read enable is needed by a strength resolver.
    std::unordered_set<const AstVar*> m_forceStrengthSourceps;
    // Forces of ports whose value passes through a construct not modeled, see
    // rejectUnmodeledForcePorts: node, what, forced port
    std::vector<std::tuple<const AstNode*, const char*, const AstVar*>> m_unmodeledForces;
    std::vector<std::tuple<const AstNode*, const char*, const AstVar*>> m_guardedForces;
    // Force or release of a net whose enable is forced with it, and the enable of a constant
    // force value
    std::vector<std::pair<AstNodeStmt*, AstNodeExpr*>> m_forceEnables;
    bool m_processedIfaces = false;  // Interface modules already processed (interfaces-first pass)
    VStrength m_currentStrength0 = VStrength::STRONG;  // Current strength for 0s, if unequal
    VStrength m_currentStrength1 = VStrength::STRONG;  // Current strength for 1s, if unequal
    VStrength m_currentStrength = VStrength::STRONG;  // Current strength of assignment,
                                                      // Used only on LHS of assignment
    AstDelay* m_currentDelayp = nullptr;  // Delay of assignment currently collecting LHS drivers
    const AstNode* m_logicp = nullptr;  // Current logic being built
    AstNodeAssign* m_assignp = nullptr;  // Current assignment
    const AstNodeProcedure* m_procedurep = nullptr;  // Current procedural process
    TristateGraph m_tgraph;  // Logic graph
    struct IfaceRankBucket final {
        AstNodeExpr* datap = nullptr;  // Scratch roots consumed by the rank assignments
        AstNodeExpr* enp = nullptr;
    };
    struct IfaceExportContext final {
        AstNodeModule* modp;  // Module containing the driver
        AstVar* targetp;  // Canonical interface net
        string dotted;
        AstModport* modportp;
        std::array<IfaceRankBucket, VStrength::SUPPLY + 1> ranks{};
    };
    struct IfaceContribution final {
        VStrength strength;  // Rank preserved until all instance drivers meet
        AstVar* enVarp;  // Packed active-driver mask, owned by the interface
        AstVar* outVarp;  // Packed drive data for this rank, owned by the interface
    };
    // The key groups interface templates; slot VarXRefs retain actual instance identity.
    std::unordered_map<AstVar*, std::vector<IfaceContribution>> m_ifaceContribs;
    // Retain first-discovery order instead of iterating the unordered lookup map.
    // No absolute address-independent traversal order is claimed here.
    std::vector<AstVar*> m_ifaceContribVarps;
    // Drivers of an interface net that decide whether its own drivers become contributions
    struct IfaceOwn final {
        std::vector<AstNodeAssign*> driverps;  // Its own drivers (see file header)
        bool otherDriver = false;  // A driver that is neither own nor a contribution
        // A contribution an own driver of the whole net cannot disconnect: one that is no
        // continuous assignment of the whole net without delay
        bool fixedContrib = false;
        bool pinContrib = false;  // Driven by a port connection's output through a reference
        bool converted = false;  // Its own drivers were made contributions
    };
    std::unordered_map<const AstVar*, IfaceOwn> m_ifaceOwn;  // Per interface net
    // Of ports of interfaces driven through references, the nets with more than one driver
    std::unordered_map<const AstVar*, std::vector<AstVar*>> m_multiDriverNets;
    // Case equalities and case statements reading interface variables, by the variable they
    // read, to compare its enable when it is resolved (compareIfaceCaseEnables)
    std::unordered_map<const AstNode*, AstVar*> m_ifaceCaseVarps;
    std::unordered_set<const AstVar*> m_ifaceDrivenps;  // Always driven, see findIfaceDriven
    int m_eventNets = 0;  // Number of nets made for event controls, see addEnableEvent
    // Events added for another, whose condition they get once its comparisons are lowered
    std::vector<std::pair<AstSenItem*, AstSenItem*>> m_eventConds;
    std::unordered_map<const AstNodeFTask*, bool> m_forceFuncNoZ;  // Cached return-state proofs
    // Propagated child port-to-port alias slices, keyed by child module
    VNUser3Allocator<AstNodeModule, std::vector<PortAlias>> m_modPortAliases;
    // Ordered aliased variables and their canonical slice mappings in current module
    std::vector<std::pair<AstVar*, std::vector<AliasMapping>>> m_aliasEntries;
    std::unordered_map<const AstVar*, size_t> m_aliasMap;  // Index in m_aliasEntries
    // First and end index in m_aliasEntries of the variables of each module with some
    std::unordered_map<const AstNodeModule*, std::pair<size_t, size_t>> m_modAliasRange;
    std::unordered_map<const AstVar*, AstVarRef*>
        m_aliasTriLhs;  // Emitted tristate assign LHS for aliased non-IO nets
    std::unordered_set<const AstVar*> m_allAliasedVars;  // Rewritten vars across modules

    // STATS
    VDouble0 m_statTriSigs;  // stat tracking
    // The module m_modportsByName is of, see findModportForDotted
    const AstNodeModule* m_modportsModp = nullptr;
    std::unordered_map<string, AstModport*> m_modportsByName;  // Modport of each variable name
    // Statements scanned finding the modports and instances of interface paths
    VDouble0 m_statPathScans;
    // Instances of each module, see childScopes
    std::unordered_map<const AstNode*, std::unordered_map<string, const AstCell*>> m_childScopes;
    // An instance in the design, of a module or an interface, see ifaceTargets
    struct IfaceInst final {
        const AstCell* cellp;  // Its cell, nullptr for the top module
        const AstNodeModule* modp;  // Its module or interface
        const IfaceInst* parentp;  // Instance holding it
        std::unordered_map<const AstCell*, const IfaceInst*> children;  // Instances in it
    };
    std::deque<IfaceInst> m_ifaceInsts;  // Every instance, see ifaceTargets
    // The instances of each module, see ifaceTargets
    std::unordered_map<const AstNodeModule*, std::vector<const IfaceInst*>> m_ifaceModInsts;
    bool m_ifaceInstsMade = false;  // m_ifaceInsts made
    // The contribution slots of each net, by interface instance, written by drivers whose
    // interface instances are found, see colorIfaceSlot
    struct IfaceSlotUse final {
        std::vector<int> slots;  // Slots any such driver may share, in the order made
        // The slots of them written of each interface instance, a bit for each in 'slots'
        std::unordered_map<const IfaceInst*, std::vector<uint64_t>> written;
        // The index in 'slots' below which each interface instance writes every slot, so need
        // not be probed again, see colorIfaceSlot
        std::unordered_map<const IfaceInst*, size_t> written_below;
    };
    std::map<std::pair<const AstVar*, int>, IfaceSlotUse> m_ifaceSlotUses;
    // Interface instances found written, once for each instance of a module writing one through
    // each path of each net, see ifaceTargets
    VDouble0 m_statIfaceTargets;
    VDouble0 m_statPinsScanned;  // Pins of cells scanned finding interface ports' connections
    VDouble0 m_statSlotProbes;  // Slots, or words of 64, tested for being free, see colorIfaceSlot
    // The expression connected to each port of each cell, see cellPins
    std::unordered_map<const AstCell*, std::unordered_map<string, const AstNode*>> m_cellPins;
    // The interface instances the drivers of the current path write, see ifaceTargets
    std::vector<const IfaceInst*> m_ifaceTargets;
    // Groups of paths that may share a contribution slot, see ifaceShareGroup
    static constexpr int SHARE_NONE = -1;  // Through an interface port or modport
    static constexpr int SHARE_MODULE = 0;  // Down from the module
    static constexpr int SHARE_TOP = 1;  // Down from the top
    // The group of each module and path, see ifaceShareGroup
    std::unordered_map<const AstNodeModule*, std::unordered_map<string, int>> m_ifaceShareGroups;
    // Variables, of each strength, a module holds the drive and enable of the drivers of one
    // path in, for the instance holding an interface instance some instances of the module
    // write through the path to combine, see combineIfaceWriters
    using IfaceStrengthVars = std::vector<std::tuple<VStrength, AstVar*, AstVar*>>;
    // Where exportIfaceStrength gives them, instead of writing a slot, if not nullptr
    IfaceStrengthVars* m_ifaceWriterStrengthsp = nullptr;
    VDouble0 m_statIfaceWriterSlots;  // Slots combining instances of a module, see above
    VDouble0 m_statValueAssigns;  // Stat: assignments of tristate variables to nets
    VDouble0 m_statDrivenNetEns;  // Stat: read enables formed through nets' drivers
    VDouble0 m_statFormedPorts;  // Stat: forced ports given their connections' enables
    VDouble0 m_statForwardedEns;  // Stat: enables of outputs forwarding a drive state
    VDouble0 m_statModuleSearches;  // Stat: module lookups by walking the module
    VDouble0 m_statValueNetReads;  // Stat: nets read by those, found tristate one by one
    VDouble0 m_statIfacePairs;  // External rank pairs, not individual drivers
    VDouble0 m_statIfaceOwnContribs;  // Stat: own drivers of interface nets made contributions
    VDouble0 m_statIfacePortContribs;  // Stat: interface inout ports driven through references
    VDouble0 m_statIfaceCaseEnables;  // Stat: interface variable enables compared
    VDouble0 m_statSharedDrivers;  // Stat: continuous select drivers sharing variables
    VDouble0 m_statForceDomainPins;  // Stat: pins sharing a force domain with their connection
    VDouble0 m_statReadEnPins;  // Stat: INOUT read enable pins added

    // METHODS
    string dbgState() const {
        string o = (m_graphing ? " gr " : " ng ");
        if (m_alhs) o += "alhs ";
        return o;
    }
    void modAddStmtp(AstNode* nodep, AstNode* newp) {
        if (!m_modp) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Creating tristate signal not underneath a module: "
                              << nodep->prettyNameQ());
        } else {
            m_modp->addStmtsp(newp);
            if (const AstVar* const varp = VN_CAST(newp, Var)) m_modTempps.emplace(varp);
        }
    }
    void associateLogic(AstNode* fromp, AstNode* top) {
        if (m_logicp) m_tgraph.associate(fromp, top);
    }
    AstConst* newAllZerosOrOnes(AstNode* nodep, bool ones) {
        V3Number num{nodep, nodep->width()};
        if (ones) num.setAllBits1();
        AstConst* const newp = new AstConst{nodep->fileline(), num};
        return newp;
    }
    // Create AstVarXRef with inlinedDots copied from a source xref
    AstVarXRef* newVarXRef(FileLine* fl, AstVar* varp, const string& dotted, VAccess access,
                           const string& inlinedDots) {
        AstVarXRef* const xrefp = new AstVarXRef{fl, varp, dotted, access};
        xrefp->inlinedDots(inlinedDots);
        return xrefp;
    }
    // The instances of module 'modp' by name, found once. An instance in a generate block is
    // named with its path within the module, as "g__DOT__a".
    const std::unordered_map<string, const AstCell*>& childScopes(const AstNodeModule* modp) {
        const auto pair
            = m_childScopes.emplace(modp, std::unordered_map<string, const AstCell*>{});
        if (pair.second) {
            for (AstNode* stmtp = modp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                ++m_statPathScans;
                if (const AstCell* const cellp = VN_CAST(stmtp, Cell)) {
                    pair.first->second.emplace(cellp->name(), cellp);
                }
            }
        }
        return pair.first->second;
    }
    // The instances of the design, made once, as each instance of a module, in its order
    void makeIfaceInsts() {
        if (m_ifaceInstsMade) return;
        m_ifaceInstsMade = true;
        AstNodeModule* const topp = v3Global.rootp()->topModulep();
        // The top module, made by V3LinkLevel, is always there
        UASSERT(topp, "No top module");
        m_ifaceInsts.push_back({nullptr, topp, nullptr, {}});
        m_ifaceModInsts[topp].push_back(&m_ifaceInsts.back());
        for (size_t n = 0; n < m_ifaceInsts.size(); ++n) {
            IfaceInst& inst = m_ifaceInsts[n];
            // Every cell has its module once linked and parameterized
            UASSERT(inst.modp, "Instance of no module");
            std::vector<const AstCell*> cellps;
            for (const auto& kv : childScopes(inst.modp)) cellps.push_back(kv.second);
            // In the order of the cells, so the instances are made the same way each time
            std::sort(cellps.begin(), cellps.end(), [](const AstCell* ap, const AstCell* bp) {
                return ap->name() < bp->name();
            });
            for (const AstCell* const cellp : cellps) {
                m_ifaceInsts.push_back({cellp, cellp->modp(), &inst, {}});
                const IfaceInst* const childp = &m_ifaceInsts.back();
                inst.children.emplace(cellp, childp);
                if (cellp->modp()) m_ifaceModInsts[cellp->modp()].push_back(childp);
            }
        }
    }
    // The instance named by 'names' from 'i' on down from instance 'fromp', of a module whose
    // instances ifaceShareGroup found the same names down from, so each is found
    const IfaceInst* ifaceInstDown(const IfaceInst* fromp, const std::vector<string>& names,
                                   size_t i) {
        while (i < names.size()) {
            UASSERT(fromp->modp, "Interface path through an instance of no module");
            const AstCell* const cellp = findCell(fromp->modp, names, i);
            UASSERT(cellp, "Interface path not found down from an instance");
            const auto it = fromp->children.find(cellp);
            UASSERT(it != fromp->children.end(), "Instance of a cell not made");
            fromp = it->second;
        }
        return fromp;
    }
    // The expression connected to each port of cell 'cellp', found once
    const std::unordered_map<string, const AstNode*>& cellPins(const AstCell* cellp) {
        const auto pair = m_cellPins.emplace(cellp, std::unordered_map<string, const AstNode*>{});
        if (pair.second) {
            for (const AstPin* pinp = cellp->pinsp(); pinp; pinp = VN_AS(pinp->nextp(), Pin)) {
                ++m_statPinsScanned;
                if (pinp->modVarp()) pair.first->second[pinp->modVarp()->name()] = pinp->exprp();
            }
        }
        return pair.first->second;
    }
    // The interface instance bound to interface port 'portName' of instance 'instp', through
    // the ports of the instances above, or nullptr if not found so
    const IfaceInst* ifaceInstOfPort(const IfaceInst* instp, string portName) {
        while (instp && instp->cellp && instp->parentp) {
            const std::unordered_map<string, const AstNode*>& pins = cellPins(instp->cellp);
            const auto pit = pins.find(portName);
            if (pit == pins.end()) return nullptr;
            // A dotted name, as of an interface instance in a generate block, is a cross reference
            const AstNodeVarRef* const refp = VN_CAST(pit->second, NodeVarRef);
            if (!refp || !refp->varp()) return nullptr;
            // An upward name is resolved from an instance above, not the module above: not found
            const AstVarXRef* const xrefp = VN_CAST(refp, VarXRef);
            if (xrefp && xrefp->upward()) return nullptr;
            const IfaceInst* const parentp = instp->parentp;
            // An interface instance of the module above, else a port of it bound above
            const AstIfaceRefDType* const dtypep
                = VN_CAST(refp->varp()->dtypep()->skipRefp(), IfaceRefDType);
            // An interface port, which the path names, is connected to an interface instance or
            // port, an element of an array of them being named by a path of more than a name
            UASSERT_OBJ(dtypep, refp, "Interface port connected to no interface");
            if (dtypep->cellp()) {
                // One a cross reference names inside other instances is below them
                const IfaceInst* holderp = parentp;
                if (const AstVarXRef* const xrefp = VN_CAST(refp, VarXRef)) {
                    const std::vector<string> names = splitPath(xrefp->dotted());
                    for (size_t i = 0; holderp && i < names.size();) {
                        const AstCell* const cellp = findCell(holderp->modp, names, i);
                        const auto cit
                            = cellp ? holderp->children.find(cellp) : holderp->children.end();
                        holderp = cit != holderp->children.end() ? cit->second : nullptr;
                    }
                    if (!holderp || !holderp->children.count(dtypep->cellp())) holderp = parentp;
                }
                const auto it = holderp->children.find(dtypep->cellp());
                if (it != holderp->children.end()) {
                    // The cell of an interface reference is of an interface
                    UASSERT_OBJ(VN_IS(it->second->modp, Iface), refp,
                                "Interface reference to a cell of no interface");
                    return it->second;
                }
            }
            // Only a port of the module above is bound further up
            if (!VN_IS(refp, VarRef)) return nullptr;
            instp = parentp;
            portName = refp->varp()->name();
        }
        // A port of a module above is found as its own instance there, so no walk passes the top,
        // whose interface ports also have instances, nor starts at it, as its paths are found down
        // from it (ifaceShareGroup)
        v3fatalSrc("Interface port walk reached the top module");
    }
    // The interface instances the drivers in module 'modp' through resolved path 'path' write,
    // from all instances of the module, or empty if not all are found: down from the module, or
    // the top, or through an interface port of the module bound to one in each instance
    std::vector<const IfaceInst*> ifaceTargets(AstNodeModule* modp, const string& path) {
        makeIfaceInsts();
        const std::vector<string> names = splitPath(path);
        const int group = ifaceShareGroup(modp, path);
        std::vector<const IfaceInst*> targets;
        const auto mit = m_ifaceModInsts.find(modp);
        if (mit == m_ifaceModInsts.end() || mit->second.empty()) return {};
        for (const IfaceInst* const instp : mit->second) {
            const IfaceInst* targetp = nullptr;
            if (group == SHARE_MODULE) {
                targetp = ifaceInstDown(instp, names, 0);
            } else if (group == SHARE_TOP) {
                targetp = ifaceInstDown(&m_ifaceInsts.front(), names, 0);
            } else if (names.size() == 1) {
                targetp = ifaceInstOfPort(instp, names[0]);
            }
            if (!targetp || !VN_IS(targetp->modp, Iface)) return {};
            targets.push_back(targetp);
        }
        m_statIfaceTargets += targets.size();
        return targets;
    }
    // The index of the lowest zero bit of 'bits', which has one
    static int firstZeroBit(uint64_t bits) {
#if defined(__GNUC__) && !defined(VL_NO_BUILTINS)
        return __builtin_ctzll(~bits);
#else
        int bit = 0;
        while (bits & 1) {
            bits >>= 1;
            ++bit;
        }
        return bit;
#endif
    }
    // The contribution slot of net 'invarp', of strength 'strength' if ranked so, for drivers
    // writing interface instances 'targets', among 'nslots' made: one no other driver writes
    // of any of them, or 'nslots' if none, a new one
    int colorIfaceSlot(const AstVar* invarp, int strength,
                       const std::vector<const IfaceInst*>& targets, int nslots) {
        IfaceSlotUse& use = m_ifaceSlotUses[std::make_pair(invarp, strength)];
        const auto writes = [](const std::vector<uint64_t>& bits, size_t index) {
            return index / 64 < bits.size() && ((bits[index / 64] >> (index % 64)) & 1);
        };
        // The first slot, in the order made, none of 'targets' writes. Each target skips the
        // slots it writes from the start once, keeping where it stopped, so many drivers each
        // writing one interface instance, as many modules writing one through their ports, take
        // time linear in their number. Past that, the slots its targets write are found 64 at
        // a time, for a driver of several targets, as one per instance of its module.
        size_t index = 0;
        for (const IfaceInst* const targetp : targets) {
            const std::vector<uint64_t>& bits = use.written[targetp];
            size_t& below = use.written_below[targetp];
            while (below < use.slots.size() && writes(bits, below)) {
                ++below;
                ++m_statSlotProbes;
            }
            index = std::max(index, below);
        }
        if (targets.size() > 1) {
            for (size_t word = index / 64; word * 64 < use.slots.size(); ++word) {
                ++m_statSlotProbes;
                uint64_t taken = 0;
                for (const IfaceInst* const targetp : targets) {
                    const std::vector<uint64_t>& bits = use.written[targetp];
                    if (word < bits.size()) taken |= bits[word];
                }
                if (~taken) {
                    index = word * 64 + firstZeroBit(taken);
                    break;
                }
                index = (word + 1) * 64;
            }
        }
        if (index == use.slots.size()) use.slots.push_back(nslots);
        for (const IfaceInst* const targetp : targets) {
            std::vector<uint64_t>& bits = use.written[targetp];
            if (bits.size() <= index / 64) bits.resize(index / 64 + 1);
            bits[index / 64] |= uint64_t{1} << (index % 64);
        }
        return use.slots[index];
    }
    // The names of resolved path 'path', split at its dots
    static std::vector<string> splitPath(const string& path) {
        std::vector<string> names;
        for (size_t pos = 0; pos <= path.size();) {
            const size_t dot = std::min(path.find('.', pos), path.size());
            names.push_back(path.substr(pos, dot - pos));
            pos = dot + 1;
        }
        return names;
    }
    // The instance named by 'names' from 'i' on in module 'scopep', through generate blocks, with
    // 'i' set past its names, or nullptr
    const AstCell* findCell(const AstNodeModule* scopep, const std::vector<string>& names,
                            size_t& i) {
        const std::unordered_map<string, const AstCell*>& children = childScopes(scopep);
        string name;
        for (size_t j = i; j < names.size(); ++j) {
            name += (j == i ? "" : "__DOT__") + names[j];
            const auto it = children.find(name);
            if (it != children.end()) {
                i = j + 1;
                return it->second;
            }
        }
        return nullptr;
    }
    // The | of 'exprps', as a tree of depth logarithmic in their number, as there may be many
    static AstNodeExpr* orBalanced(FileLine* fl, std::vector<AstNodeExpr*> exprps) {
        UASSERT(!exprps.empty(), "No terms");
        while (exprps.size() > 1) {
            std::vector<AstNodeExpr*> pairs;
            for (size_t i = 0; i + 1 < exprps.size(); i += 2) {
                pairs.push_back(new AstOr{fl, exprps[i], exprps[i + 1]});
            }
            if (exprps.size() % 2) pairs.push_back(exprps.back());
            exprps.swap(pairs);
        }
        return exprps.front();
    }
    static string joinDotted(const std::vector<string>& names) {
        string dotted;
        for (const string& name : names) dotted += (dotted.empty() ? "" : ".") + name;
        return dotted;
    }
    // The cells from instance 'fromp' down to instance 'instp', below it, or false if not below
    static bool cellsDown(const IfaceInst* fromp, const IfaceInst* instp,
                          std::vector<string>& names) {
        names.clear();
        for (; instp && instp != fromp; instp = instp->parentp) {
            if (!instp->cellp) return false;
            names.push_back(instp->cellp->name());
        }
        std::reverse(names.begin(), names.end());
        return instp == fromp;
    }
    // Combine, for drivers in module 'modp' through path 'path' of net 'invarp', which in some
    // instance of the interface are of several instances of the module, so cannot write one
    // contribution slot from the code of the module, the variables 'strengths' they write in
    // each instance of it, in the instance holding each interface instance written,
    // 'targets', or the top for a path from it, writing one slot of each strength there, as one
    // driver of that strength of all the instances. The instances holding one interface
    // instance, of one module, have its writers at the same paths below them, as the module's
    // instances are alike once parameterized, so its code combines them.
    void combineIfaceWriters(AstNodeModule* modp, const string& path, AstVar* invarp,
                             const std::vector<const IfaceInst*>& targets,
                             const IfaceStrengthVars& strengths) {
        const bool fromTop = ifaceShareGroup(modp, path) == SHARE_TOP;
        const std::vector<const IfaceInst*>& writers = m_ifaceModInsts[modp];
        UASSERT_OBJ(writers.size() == targets.size(), modp, "Writer per interface target");
        // Paths below the holder of the writers of each interface instance, by its holding
        // module and cell, the same in every instance of that module
        struct Holder final {
            const AstNodeModule* modp;  // The module holding the interface instance
            string ifacePath;  // The interface instance, down from the module
            std::set<std::vector<string>> writerPaths;  // The writers, down from it
            std::vector<const IfaceInst*> ifaceInsts;  // The interface instances written
        };
        std::map<std::pair<const AstNodeModule*, string>, Holder> holders;
        std::map<const IfaceInst*, std::set<std::vector<string>>> pathsOfIface;
        std::vector<string> names;
        // The holder of each interface instance written: the instance holding it, or one above
        // that also holds its writers, as for one inside another instance beside them
        std::map<const IfaceInst*, const IfaceInst*> holderOf;
        for (size_t i = 0; i < writers.size(); ++i) {
            const IfaceInst* const ifacep = targets[i];
            const auto pair
                = holderOf.emplace(ifacep, fromTop ? &m_ifaceInsts.front() : ifacep->parentp);
            const IfaceInst*& holderp = pair.first->second;
            while (!cellsDown(holderp, writers[i], names)) holderp = holderp->parentp;
        }
        // The interface instances of one cell are written by the code of the module holding
        // them, for all its instances, so a cell whose instances have holders a different number
        // of instances above them has all of them held by the top
        std::map<const AstCell*, std::set<size_t>> levelsOfCell;
        for (const auto& kv : holderOf) {
            size_t levels = 0;
            for (const IfaceInst* p = kv.first->parentp; p != kv.second; p = p->parentp) ++levels;
            levelsOfCell[kv.first->cellp].insert(levels);
        }
        for (auto& kv : holderOf) {
            if (levelsOfCell[kv.first->cellp].size() > 1) kv.second = &m_ifaceInsts.front();
        }
        for (size_t i = 0; i < writers.size(); ++i) {
            const IfaceInst* const ifacep = targets[i];
            const bool below = cellsDown(holderOf[ifacep], writers[i], names);
            UASSERT_OBJ(below, modp, "Writer of an interface instance not below its holder");
            pathsOfIface[ifacep].insert(names);
        }
        for (const auto& kv : pathsOfIface) {
            const IfaceInst* const ifacep = kv.first;
            const IfaceInst* const holderp = holderOf[ifacep];
            const bool below = cellsDown(holderp, ifacep, names);
            // Not the holder itself, as that is its parent, or the top, which is a module, as is
            // the module of the writers below it, which an interface cannot hold
            UASSERT_OBJ(below && !names.empty(), modp, "Interface instance not below its holder");
            const string ifacePath = joinDotted(names);
            const auto pair = holders.emplace(std::make_pair(holderp->modp, ifacePath), Holder{});
            Holder& holder = pair.first->second;
            if (pair.second) {
                holder.modp = holderp->modp;
                holder.ifacePath = ifacePath;
                holder.writerPaths = kv.second;
            } else {
                UASSERT_OBJ(holder.writerPaths == kv.second, modp,
                            "Instances of one module with writers of an interface instance at "
                            "different paths below them");
            }
            holder.ifaceInsts.push_back(ifacep);
        }
        FileLine* const fl = invarp->fileline();
        for (auto& kv : holders) {
            Holder& holder = kv.second;
            AstNodeModule* const holderModp = const_cast<AstNodeModule*>(holder.modp);
            for (const auto& strength : strengths) {
                ++m_statIfaceWriterSlots;
                const IfaceContribution contrib
                    = ifaceStrengthSlot(invarp, std::get<0>(strength), holder.ifaceInsts, nullptr);
                std::vector<AstNodeExpr*> outps;
                std::vector<AstNodeExpr*> enps;
                for (const std::vector<string>& writerPath : holder.writerPaths) {
                    const string dotted = joinDotted(writerPath);
                    outps.push_back(
                        new AstVarXRef{fl, std::get<1>(strength), dotted, VAccess::READ});
                    enps.push_back(
                        new AstVarXRef{fl, std::get<2>(strength), dotted, VAccess::READ});
                }
                for (const bool isEn : {false, true}) {
                    AstVar* const contribp = isEn ? contrib.enVarp : contrib.outVarp;
                    AstVarXRef* const lhsp
                        = new AstVarXRef{fl, contribp, holder.ifacePath, VAccess::WRITE};
                    AstAssignW* const assp
                        = new AstAssignW{fl, lhsp, orBalanced(fl, isEn ? enps : outps)};
                    assp->user2Or(U2_BOTH);
                    holderModp->addStmtsp(new AstAlways{assp});
                }
            }
        }
    }
    // The group of partitions of drivers in module 'modp' of interface nets through the
    // resolved path 'path' whose targets are other interface instances from each other in every
    // instance of the module, so may share a contribution slot: SHARE_MODULE for a path through
    // instances and generate blocks only, down from the module, SHARE_TOP for one down from the
    // top, otherwise SHARE_NONE.
    // An interface port, or a modport, may name the instance another path names.
    int ifaceShareGroup(AstNodeModule* modp, const string& path) {
        // As if none while finding it, which may find others, invalidating iterators
        std::unordered_map<string, int>& groups = m_ifaceShareGroups[modp];
        const auto pair = groups.emplace(path, SHARE_NONE);
        if (!pair.second) return pair.first->second;
        const int group = findIfaceShareGroup(modp, path);
        groups[path] = group;
        return group;
    }
    int findIfaceShareGroup(AstNodeModule* modp, const string& path) {
        const std::vector<string> names = splitPath(path);
        const AstNodeModule* scopep = modp;
        int group = SHARE_MODULE;
        size_t i = 0;
        const AstCell* cellp = findCell(scopep, names, i);
        if (!cellp) {
            // Down from the top, as found upward, through the instance of the top module, not an
            // interface instance made for a port of the top module
            scopep = v3Global.rootp()->topModulep();
            if (!scopep) return SHARE_NONE;
            i = 0;
            cellp = findCell(scopep, names, i);
            if (!cellp || !VN_IS(cellp->modp(), Module)) return SHARE_NONE;
            group = SHARE_TOP;
        }
        while (true) {
            if (!cellp->modp()) return SHARE_NONE;
            if (i == names.size()) return VN_IS(cellp->modp(), Iface) ? group : SHARE_NONE;
            scopep = cellp->modp();
            cellp = findCell(scopep, names, i);
            if (!cellp) return SHARE_NONE;
        }
    }
    // Check if a module accesses an interface through a modport, by looking up
    // the first component of the dotted path among the module's interface port vars.
    AstModport* findModportForDotted(AstNodeModule* modp, const string& dottedPath) {
        if (dottedPath.empty()) return nullptr;
        // The modport of the first variable of each name of the module, found once for the
        // module, as scanning its statements for each of many paths would take time quadratic
        // in their number
        if (m_modportsModp != modp) {
            m_modportsModp = modp;
            m_modportsByName.clear();
            for (AstNode* const stmtp : modp->stmtspList()) {
                ++m_statPathScans;
                AstVar* const ivarp = VN_CAST(stmtp, Var);
                if (!ivarp) continue;
                const AstIfaceRefDType* const ifaceDtp
                    = VN_CAST(ivarp->dtypep()->skipRefp(), IfaceRefDType);
                m_modportsByName.emplace(ivarp->name(), ifaceDtp ? ifaceDtp->modportp() : nullptr);
            }
        }
        const auto it = m_modportsByName.find(dottedPath.substr(0, dottedPath.find('.')));
        return it == m_modportsByName.end() ? nullptr : it->second;
    }
    static VVarType canonicalNetType(const AstVar* varp) {
        // The kind of a port declared without one is a wire (IEEE 1800-2023 23.2.2.3)
        return varp->varType() == VVarType::TRIWIRE || varp->varType() == VVarType::PORT
                   ? VVarType{VVarType::WIRE}
                   : varp->varType();
    }
    static bool extractSliceRangeRecurse(AstNodeExpr* exprp, int lsb, int width,
                                         std::vector<SlicePiece>& outPieces,
                                         AstNodeExpr*& badNodep,
                                         const std::unordered_map<const AstVar*, size_t>* localVars
                                         = nullptr) {
        if (lsb >= 0 && width >= 0 && width <= exprp->width() - lsb) {
            if (AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
                if (!localVars
                    || (localVars->count(refp->varp()) && refp->varp()->isNetOrNetPort())) {
                    outPieces.push_back(SlicePiece{refp->varp(), lsb, width});
                    return true;
                }
            }
            if (const AstConcat* const concatp = VN_CAST(exprp, Concat)) {
                const int rhsW = concatp->rhsp()->width();
                const int end = lsb + width;
                bool ok = true;
                if (lsb < rhsW) {
                    const int takeR = std::min(end, rhsW) - lsb;
                    ok = extractSliceRangeRecurse(concatp->rhsp(), lsb, takeR, outPieces, badNodep,
                                                  localVars);
                }
                if (ok && end > rhsW) {
                    const int loL = std::max(lsb, rhsW);
                    ok = extractSliceRangeRecurse(concatp->lhsp(), loL - rhsW, end - loL,
                                                  outPieces, badNodep, localVars);
                }
                return ok;
            }
            if (AstSel* const selp = VN_CAST(exprp, Sel)) {
                const AstConst* const lsbp = VN_CAST(selp->lsbp(), Const);
                if (lsbp && !lsbp->num().isFourState()) {
                    const int selLsb = lsbp->toSInt();
                    if (selLsb >= 0 && selp->widthConst() <= selp->fromp()->width() - selLsb) {
                        return extractSliceRangeRecurse(selp->fromp(), selLsb + lsb, width,
                                                        outPieces, badNodep, localVars);
                    }
                }
            }
        }
        badNodep = exprp;
        return false;
    }
    static void appendAlignedSlicePairs(const std::vector<SlicePiece>& a,
                                        const std::vector<SlicePiece>& b, AstAlias* aliasp,
                                        std::vector<SlicePair>& out) {
        size_t ia = 0;
        size_t ib = 0;
        int offA = 0;
        int offB = 0;
        while (ia < a.size() && ib < b.size()) {
            const int step = std::min(a[ia].m_width - offA, b[ib].m_width - offB);
            out.push_back(SlicePair{aliasp, SlicePiece{a[ia].m_varp, a[ia].m_lsb + offA, step},
                                    SlicePiece{b[ib].m_varp, b[ib].m_lsb + offB, step}});
            offA += step;
            offB += step;
            if (offA == a[ia].m_width) {
                ++ia;
                offA = 0;
            }
            if (offB == b[ib].m_width) {
                ++ib;
                offB = 0;
            }
        }
        UASSERT(ia == a.size(), "Left alias slice width mismatch");
        UASSERT(ib == b.size(), "Right alias slice width mismatch");
    }
    static void warnBadPortAliasExpr(AstNodeExpr* badNodep) {
        UASSERT(badNodep, "Missing bad node for port alias warning");
        badNodep->v3warn(E_UNSUPPORTED,
                         "Unsupported: Aliased port connected to " << badNodep->prettyTypeNameQ());
    }
    static AstNodeExpr* makeSliceExpr(FileLine* fl, const SlicePiece& p, VAccess access) {
        AstVarRef* const refp = new AstVarRef{fl, p.m_varp, access};
        if (p.m_lsb == 0 && p.m_width == p.m_varp->width()) return refp;
        return new AstSel{fl, refp, new AstConst{fl, static_cast<uint32_t>(p.m_lsb)}, p.m_width};
    }
    static bool cmpAliasEnd(int pos, const AliasMapping& m) {
        return pos < m.m_local.m_lsb + m.m_local.m_width;
    }
    AstNodeExpr* buildCanonicalExpr(FileLine* fl, AstVar* varp, int lsb, int width,
                                    VAccess access) const {
        const auto it = m_aliasMap.find(varp);
        UASSERT_OBJ(it != m_aliasMap.end(), varp, "Missing alias map entry");
        const std::vector<AliasMapping>& mappings = m_aliasEntries[it->second].second;
        std::vector<SlicePiece> pieces;
        const int end = lsb + width;
        auto mit = std::upper_bound(mappings.begin(), mappings.end(), lsb, cmpAliasEnd);
        for (; mit != mappings.end() && mit->m_local.m_lsb < end; ++mit) {
            const int mEnd = mit->m_local.m_lsb + mit->m_local.m_width;
            const int lo = std::max(mit->m_local.m_lsb, lsb);
            const int len = std::min(mEnd, end) - lo;
            const int canonLsb = mit->m_canon.m_lsb + (lo - mit->m_local.m_lsb);
            pieces.push_back(SlicePiece{mit->m_canon.m_varp, canonLsb, len});
        }
        if (pieces.size() == 1 && pieces[0].m_varp == varp && pieces[0].m_lsb == lsb) {
            UASSERT_OBJ(pieces[0].m_width == width, varp, "Canonical slice width mismatch");
            return nullptr;
        }
        AstNodeExpr* resultp = nullptr;
        for (const SlicePiece& piece : pieces) {
            AstNodeExpr* const partp = makeSliceExpr(fl, piece, access);
            resultp
                = resultp ? static_cast<AstNodeExpr*>(new AstConcat{fl, partp, resultp}) : partp;
        }
        return resultp;
    }
    //######################################################################
    // Rewrite local references of lowered slice, concat, and port aliases
    // to their canonical variable slices, splitting concatenated pulls.
    // Variables the module drives with a value which may be z, or pulls
    static std::unordered_set<const AstVar*> collectZDrivens(AstNodeModule* modp) {
        std::unordered_set<const AstVar*> varps;
        const auto addVars = [&](const AstNode* lhsp) {
            lhsp->foreach([&](const AstVarRef* refp) { varps.emplace(refp->varp()); });
        };
        modp->foreach([&](const AstNode* nodep) {
            if (const AstPull* const pullp = VN_CAST(nodep, Pull)) {
                addVars(pullp->lhsp());
            } else if (const AstNodeAssign* const assignp = VN_CAST(nodep, NodeAssign)) {
                if (assignp->rhsp()->exists([](const AstNode* np) {
                        const AstConst* const constp = VN_CAST(np, Const);
                        return VN_IS(np, BufIf1) || (constp && constp->num().isAnyZ());
                    })) {
                    addVars(assignp->lhsp());
                }
            }
        });
        return varps;
    }
    class TristateAliasRewriteVisitor final : public VNVisitor {
        TristateVisitor& m_tri;  // Owning TristateVisitor with alias mappings

        void visit(AstSel* nodep) override {
            const AstVarRef* const refp = VN_CAST(nodep->fromp(), VarRef);
            const AstConst* const lsbp = VN_CAST(nodep->lsbp(), Const);
            if (!refp || !lsbp || lsbp->num().isFourState()
                || !m_tri.m_aliasMap.count(refp->varp()) || lsbp->toSInt() < 0
                || nodep->widthConst() > refp->varp()->width() - lsbp->toSInt()) {
                iterateChildren(nodep);
                return;
            }
            AstNodeExpr* const newp
                = m_tri.buildCanonicalExpr(nodep->fileline(), refp->varp(), lsbp->toSInt(),
                                           nodep->widthConst(), refp->access());
            if (!newp) return;
            if (refp->access().isReadOnly()) newp->dtypeFrom(nodep);
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
        void visit(AstVarRef* nodep) override {
            if (!m_tri.m_aliasMap.count(nodep->varp())) return;
            AstNodeExpr* const newp = m_tri.buildCanonicalExpr(
                nodep->fileline(), nodep->varp(), 0, nodep->varp()->width(), nodep->access());
            if (nodep->access().isReadOnly()) newp->dtypeFrom(nodep);
            nodep->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
        void splitPullConcatRecurse(AstPull* pullp, AstNodeExpr* lhsp, int dir) {
            if (AstConcat* const concatp = VN_CAST(lhsp, Concat)) {
                AstNodeExpr* const lExprp = concatp->lhsp()->unlinkFrBack();
                AstNodeExpr* const rExprp = concatp->rhsp()->unlinkFrBack();
                splitPullConcatRecurse(pullp, lExprp, dir);
                splitPullConcatRecurse(pullp, rExprp, dir);
                VL_DO_DANGLING(pushDeletep(concatp), concatp);
                return;
            }
            pullp->addNextHere(new AstPull{pullp->fileline(), lhsp, dir != 0});
        }
        void visit(AstPull* nodep) override {
            iterateChildren(nodep);
            if (!VN_IS(nodep->lhsp(), Concat)) return;
            AstNodeExpr* const lhsp = nodep->lhsp()->unlinkFrBack();
            splitPullConcatRecurse(nodep, lhsp, nodep->direction());
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
        }
        void visit(AstRtmdVar* nodep) override {
            AstVarRef* const refp = nodep->refp();
            if (!refp || !m_tri.m_aliasMap.count(refp->varp())) return;
            AstNodeExpr* newp = m_tri.buildCanonicalExpr(refp->fileline(), refp->varp(), 0,
                                                         refp->varp()->width(), refp->access());
            newp->dtypeFrom(refp);
            // Must reference a whole variable
            if (!VN_IS(newp, VarRef)) {
                FileLine* const flp = refp->fileline();
                AstVar* const tempp = new AstVar{flp, VVarType::MODULETEMP,
                                                 "__Valias__" + refp->name(), refp->dtypep()};
                refp->varp()->addNextHere(tempp);
                AstAssignW* const assignp
                    = new AstAssignW{flp, new AstVarRef{flp, tempp, VAccess::WRITE}, newp};
                tempp->addNextHere(new AstAlways{assignp});
                newp = new AstVarRef{flp, tempp, VAccess::READ};
            }
            refp->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(refp), refp);
        }
        void checkForceLhs(AstNode* nodep, const AstNode* lhsp) {
            while (const AstSel* const selp = VN_CAST(lhsp, Sel)) lhsp = selp->fromp();
            if (!VN_IS(lhsp, Concat)) return;
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Force/release of net joined to parts of nets in alias");
        }
        void visit(AstAssignForce* nodep) override {
            iterateChildren(nodep);
            checkForceLhs(nodep, nodep->lhsp());
        }
        void visit(AstRelease* nodep) override {
            iterateChildren(nodep);
            checkForceLhs(nodep, nodep->lhsp());
        }
        void visit(AstNode* nodep) override { iterateChildren(nodep); }

    public:
        TristateAliasRewriteVisitor(TristateVisitor& tri, AstNodeModule* modp)
            : m_tri{tri} {
            iterate(modp);
        }
    };
    //######################################################################
    // Report hierarchical references in any direction to alias-rewritten nets.
    class TristateAliasXRefCheckVisitor final : public VNVisitorConst {
        const std::unordered_set<const AstVar*>& m_aliasedVars;  // Rewritten alias vars

        void visit(AstVarXRef* nodep) override {
            if (m_aliasedVars.count(nodep->varp())) {
                nodep->v3warn(E_UNSUPPORTED, "Unsupported: Hierarchical reference to aliased net: "
                                                 << nodep->prettyNameQ());
            }
        }
        void visit(AstNode* nodep) override { iterateChildrenConst(nodep); }

    public:
        TristateAliasXRefCheckVisitor(const std::unordered_set<const AstVar*>& aliasedVars,
                                      AstNetlist* netlistp)
            : m_aliasedVars{aliasedVars} {
            iterateConst(netlistp);
        }
    };
    static void validateAliasPairs(const std::vector<SlicePair>& aliasPairs) {
        if (aliasPairs.empty()) return;
        struct OffsetPairKey final {
            size_t m_idLo;  // Lower deterministic variable ID
            size_t m_idHi;  // Higher deterministic variable ID
            int m_offset;  // lsbHi - lsbLo along aligned bit pairs
            bool operator==(const OffsetPairKey& o) const {
                return m_idLo == o.m_idLo && m_idHi == o.m_idHi && m_offset == o.m_offset;
            }
        };
        struct OffsetPairHash final {
            size_t operator()(const OffsetPairKey& k) const {
                static constexpr size_t HASH_MIX = 0x9e3779b9;
                size_t h = std::hash<size_t>{}(k.m_idLo);
                h ^= std::hash<size_t>{}(k.m_idHi) + HASH_MIX + (h << 6) + (h >> 2);
                h ^= std::hash<int>{}(k.m_offset) + HASH_MIX + (h << 6) + (h >> 2);
                return h;
            }
        };
        std::unordered_map<const AstVar*, size_t> varIds;
        std::unordered_map<OffsetPairKey, std::map<int, int>, OffsetPairHash> seenIntervals;
        std::unordered_set<const AstAlias*> reportedType;
        std::unordered_set<const AstAlias*> reportedDup;
        for (const SlicePair& sp : aliasPairs) {
            UASSERT_OBJ(sp.m_aliasp, sp.m_a.m_varp, "Missing source alias node");
            const VVarType typeA = canonicalNetType(sp.m_a.m_varp);
            const VVarType typeB = canonicalNetType(sp.m_b.m_varp);
            if (typeA != typeB) {
                if (reportedType.emplace(sp.m_aliasp).second) {
                    sp.m_aliasp->v3error("Incompatible net types used for net alias"
                                         " (IEEE 1800-2023 10.11): '"
                                         << VString::downcase(typeA.ascii()) << "' and '"
                                         << VString::downcase(typeB.ascii()) << "'.");
                }
                continue;
            }
            const size_t idA = varIds.emplace(sp.m_a.m_varp, varIds.size()).first->second;
            const size_t idB = varIds.emplace(sp.m_b.m_varp, varIds.size()).first->second;
            size_t idLo = idA;
            size_t idHi = idB;
            int lsbLo = sp.m_a.m_lsb;
            int lsbHi = sp.m_b.m_lsb;
            if (idB < idA || (idB == idA && sp.m_b.m_lsb < sp.m_a.m_lsb)) {
                idLo = idB;
                idHi = idA;
                lsbLo = sp.m_b.m_lsb;
                lsbHi = sp.m_a.m_lsb;
            }
            bool isDup = (idLo == idHi && lsbLo == lsbHi);
            if (!isDup) {
                std::map<int, int>& intervals
                    = seenIntervals[OffsetPairKey{idLo, idHi, lsbHi - lsbLo}];
                int lo = lsbLo;
                int hi = lsbLo + sp.m_a.m_width;
                auto it = intervals.upper_bound(lo);
                isDup = (it != intervals.begin() && std::prev(it)->second > lo)
                        || (it != intervals.end() && it->first < hi);
                if (it != intervals.begin()) {
                    const auto prev = std::prev(it);
                    if (prev->second >= lo) {
                        lo = prev->first;
                        hi = std::max(hi, prev->second);
                        intervals.erase(prev);
                    }
                }
                while (it != intervals.end() && it->first <= hi) {
                    hi = std::max(hi, it->second);
                    it = intervals.erase(it);
                }
                intervals.emplace_hint(it, lo, hi);
            }
            if (isDup && reportedDup.emplace(sp.m_aliasp).second) {
                sp.m_aliasp->v3error("Alias is specified more than once (IEEE 1800-2023 10.11): "
                                     << sp.m_a.m_varp->prettyNameQ());
            }
        }
    }
    void collectCellAliasPairs(const std::vector<AstCell*>& cells,
                               std::unordered_map<const AstVar*, size_t>& declRank,
                               size_t& nextRank, std::vector<SlicePair>& slicePairs) {
        for (AstCell* const cellp : cells) {
            UASSERT_OBJ(!cellp->rangep(), cellp, "Arrayed cell should be expanded in V3Param");
            std::unordered_map<const AstVar*, AstPin*> pinByPort;
            for (AstPin* const pinp : cellp->pinspList()) {
                if (pinp->modVarp()) pinByPort.emplace(pinp->modVarp(), pinp);
            }
            std::unordered_map<AstPin*, int> mergedBits;
            std::vector<AstPin*> deletePins;
            for (const PortAlias& pa : m_modPortAliases(cellp->modp())) {
                const auto it2 = pinByPort.find(pa.m_port2p);
                AstPin* const pin2p = it2 != pinByPort.end() ? it2->second : nullptr;
                if (!pin2p || !pin2p->exprp()) continue;
                std::vector<SlicePiece> pieces1;
                std::vector<SlicePiece> pieces2;
                AstNodeExpr* badNodep = nullptr;
                const bool ok2
                    = extractSliceRangeRecurse(VN_AS(pin2p->exprp(), NodeExpr), pa.m_lsb2,
                                               pa.m_width, pieces2, badNodep, &declRank);
                const auto it1 = pinByPort.find(pa.m_port1p);
                AstPin* const pin1p = it1 != pinByPort.end() ? it1->second : nullptr;
                UASSERT_OBJ(pin1p, cellp, "Missing linked pin for aliased port");
                if (ok2 && !pin1p->exprp()) {
                    // Not the name of those made later, which are numbered from 0 again
                    AstVar* const ucVarp
                        = getCreateUnconnVarp(pin1p, pa.m_port1p->dtypep(),
                                              canonicalNetType(pa.m_port1p), "__Valiasunconn");
                    declRank.emplace(ucVarp, nextRank++);
                    const VAccess acc = pa.m_port1p->declDirection().isWritable() ? VAccess::WRITE
                                                                                  : VAccess::READ;
                    pin1p->exprp(new AstVarRef{pin1p->fileline(), ucVarp, acc});
                }
                if (!ok2
                    || !extractSliceRangeRecurse(VN_AS(pin1p->exprp(), NodeExpr), pa.m_lsb1,
                                                 pa.m_width, pieces1, badNodep, &declRank)) {
                    warnBadPortAliasExpr(badNodep);
                    continue;
                }
                std::vector<SlicePair> portPairs;
                appendAlignedSlicePairs(pieces1, pieces2, nullptr, portPairs);
                bool typeMismatch = false;
                for (const SlicePair& sp : portPairs) {
                    const VVarType typeA = canonicalNetType(sp.m_a.m_varp);
                    const VVarType typeB = canonicalNetType(sp.m_b.m_varp);
                    if (typeA != typeB) {
                        pin2p->v3warn(
                            E_UNSUPPORTED,
                            "Unsupported: Aliased ports connected to incompatible net types '"
                                << VString::downcase(typeA.ascii()) << "' and '"
                                << VString::downcase(typeB.ascii()) << "'");
                        typeMismatch = true;
                        break;
                    }
                }
                if (typeMismatch) continue;
                slicePairs.insert(slicePairs.end(), portPairs.begin(), portPairs.end());
                if ((mergedBits[pin2p] += pa.m_width) == pin2p->modVarp()->width()) {
                    deletePins.push_back(pin2p);
                }
            }
            for (AstPin* const pinp : deletePins) {
                VL_DO_DANGLING(pushDeletep(pinp->unlinkFrBack()), pinp);
            }
        }
    }
    static std::vector<std::vector<int>>
    computeAliasCutSegments(const std::vector<AstVar*>& vars,
                            const std::unordered_map<const AstVar*, size_t>& varToIdx,
                            const std::vector<SlicePair>& slicePairs) {
        const size_t numVars = vars.size();
        std::vector<CutEdgeTree> edgeTrees(numVars);
        std::vector<std::set<int>> cuts(numVars);
        std::vector<std::pair<size_t, int>> worklist;
        for (size_t v = 0; v < numVars; ++v) {
            cuts[v].emplace(0);
            cuts[v].emplace(vars[v]->width());
        }
        const auto addSliceCuts = [&](const SlicePiece& sp, size_t v) {
            if (cuts[v].emplace(sp.m_lsb).second) worklist.emplace_back(v, sp.m_lsb);
            const int end = sp.m_lsb + sp.m_width;
            if (cuts[v].emplace(end).second) worklist.emplace_back(v, end);
        };
        for (const SlicePair& sp : slicePairs) {
            const size_t idxA = varToIdx.at(sp.m_a.m_varp);
            const size_t idxB = varToIdx.at(sp.m_b.m_varp);
            edgeTrees[idxA].m_edges.push_back(
                CutEdge{idxB, sp.m_a.m_lsb, sp.m_a.m_lsb + sp.m_a.m_width, sp.m_b.m_lsb});
            edgeTrees[idxB].m_edges.push_back(
                CutEdge{idxA, sp.m_b.m_lsb, sp.m_b.m_lsb + sp.m_b.m_width, sp.m_a.m_lsb});
            addSliceCuts(sp.m_a, idxA);
            addSliceCuts(sp.m_b, idxB);
        }
        for (CutEdgeTree& tree : edgeTrees) tree.build();
        for (size_t wi = 0; wi < worklist.size(); ++wi) {
            const size_t v = worklist[wi].first;
            const int pos = worklist[wi].second;
            edgeTrees[v].propagate(pos, cuts, worklist);
        }
        std::vector<std::vector<int>> cutVec(numVars);
        for (size_t v = 0; v < numVars; ++v) {
            cutVec[v].assign(cuts[v].begin(), cuts[v].end());
            UASSERT_OBJ(cutVec[v].size() >= 2, vars[v], "Aliased variable has no segments");
        }
        return cutVec;
    }
    void solveAliasCanonicals(AstNodeModule* modp, const std::vector<SlicePair>& slicePairs,
                              const std::unordered_map<const AstVar*, size_t>& declRank) {
        if (slicePairs.empty()) return;
        std::vector<AstVar*> vars;
        std::unordered_map<const AstVar*, size_t> varToIdx;
        const auto addVar = [&](AstVar* varp) {
            const auto empl = varToIdx.emplace(varp, vars.size());
            if (empl.second) {
                UASSERT_OBJ(declRank.count(varp), varp, "Aliased var missing declaration rank");
                vars.push_back(varp);
            }
        };
        for (const SlicePair& sp : slicePairs) {
            addVar(sp.m_a.m_varp);
            addVar(sp.m_b.m_varp);
        }
        const std::vector<std::vector<int>> cutVec
            = computeAliasCutSegments(vars, varToIdx, slicePairs);
        const size_t numVars = vars.size();
        std::vector<size_t> varSegBase(numVars);
        size_t totalSegs = 0;
        for (size_t v = 0; v < numVars; ++v) {
            varSegBase[v] = totalSegs;
            totalSegs += cutVec[v].size() - 1;
        }
        std::vector<size_t> ufParent(totalSegs);
        std::vector<AstVar*> segVar(totalSegs);
        std::vector<int> segLsb(totalSegs);
        std::vector<int> segWidth(totalSegs);
        for (size_t v = 0; v < numVars; ++v) {
            const std::vector<int>& cv = cutVec[v];
            const size_t base = varSegBase[v];
            for (size_t s = 0; s + 1 < cv.size(); ++s) {
                const size_t id = base + s;
                ufParent[id] = id;
                segVar[id] = vars[v];
                segLsb[id] = cv[s];
                segWidth[id] = cv[s + 1] - cv[s];
            }
        }
        const auto ufFind = [&](size_t x) {
            while (ufParent[x] != x) x = ufParent[x] = ufParent[ufParent[x]];
            return x;
        };
        for (const SlicePair& sp : slicePairs) {
            const size_t idxA = varToIdx.at(sp.m_a.m_varp);
            const size_t idxB = varToIdx.at(sp.m_b.m_varp);
            const std::vector<int>& cvA = cutVec[idxA];
            const std::vector<int>& cvB = cutVec[idxB];
            const auto itA = std::lower_bound(cvA.begin(), cvA.end(), sp.m_a.m_lsb);
            const auto itB = std::lower_bound(cvB.begin(), cvB.end(), sp.m_b.m_lsb);
            UASSERT_OBJ(itA != cvA.end(), sp.m_a.m_varp, "Missing cut for left alias slice LSB");
            UASSERT_OBJ(*itA == sp.m_a.m_lsb, sp.m_a.m_varp,
                        "Unaligned cut for left alias slice LSB");
            UASSERT_OBJ(itB != cvB.end(), sp.m_b.m_varp, "Missing cut for right alias slice LSB");
            UASSERT_OBJ(*itB == sp.m_b.m_lsb, sp.m_b.m_varp,
                        "Unaligned cut for right alias slice LSB");
            size_t segA = varSegBase[idxA] + static_cast<size_t>(itA - cvA.begin());
            size_t segB = varSegBase[idxB] + static_cast<size_t>(itB - cvB.begin());
            int done = 0;
            while (done < sp.m_a.m_width) {
                UASSERT_OBJ(segWidth[segA] == segWidth[segB], sp.m_a.m_varp,
                            "Aligned alias segments have mismatched widths");
                const size_t ra = ufFind(segA);
                const size_t rb = ufFind(segB);
                if (ra != rb) ufParent[rb] = ra;
                done += segWidth[segA];
                ++segA;
                ++segB;
            }
            UASSERT_OBJ(done == sp.m_a.m_width, sp.m_a.m_varp,
                        "Alias slice width mismatch after cuts");
        }
        std::vector<size_t> rootCanon(totalSegs, totalSegs);
        for (size_t i = 0; i < totalSegs; ++i) {
            const size_t r = ufFind(i);
            const size_t b = rootCanon[r];
            if (b == totalSegs) {
                rootCanon[r] = i;
                continue;
            }
            const AstVar* const candp = segVar[i];
            const AstVar* const bestp = segVar[b];
            const bool better = candp->isIO() != bestp->isIO() ? candp->isIO()
                                : declRank.at(candp) != declRank.at(bestp)
                                    ? declRank.at(candp) < declRank.at(bestp)
                                    : segLsb[i] < segLsb[b];
            if (better) rootCanon[r] = i;
        }
        std::vector<PortAlias> modPorts;
        for (size_t v = 0; v < numVars; ++v) {
            AstVar* const varp = vars[v];
            const size_t base = varSegBase[v];
            const size_t nSegs = cutVec[v].size() - 1;
            bool anyRewritten = false;
            std::vector<AliasMapping> mappings;
            for (size_t s = 0; s < nSegs; ++s) {
                const size_t id = base + s;
                const size_t canonId = rootCanon[ufFind(id)];
                AstVar* const canonVarp = segVar[canonId];
                const int localLsb = segLsb[id];
                const int canonLsb = segLsb[canonId];
                const int segW = segWidth[id];
                if (canonVarp != varp || canonLsb != localLsb) anyRewritten = true;
                if (!mappings.empty() && mappings.back().m_canon.m_varp == canonVarp
                    && mappings.back().m_canon.m_lsb + mappings.back().m_canon.m_width
                           == canonLsb) {
                    mappings.back().m_local.m_width += segW;
                    mappings.back().m_canon.m_width += segW;
                } else {
                    mappings.push_back(AliasMapping{SlicePiece{varp, localLsb, segW},
                                                    SlicePiece{canonVarp, canonLsb, segW}});
                }
            }
            if (!anyRewritten) continue;
            if (varp->isPrimaryIO()) {
                varp->v3warn(E_UNSUPPORTED,
                             "Unsupported: Primary IO port in alias: " << varp->prettyNameQ());
                continue;
            }
            if (varp->delayp()) {
                // The drivers become those of a net without this delay
                varp->v3warn(E_UNSUPPORTED,
                             "Unsupported: Net delay of net in alias: " << varp->prettyNameQ());
                continue;
            }
            if (varp->isForceable()) {
                // A force through the VPI would not reach what its references become
                varp->v3warn(E_UNSUPPORTED,
                             "Unsupported: Forceable net in alias: " << varp->prettyNameQ());
                continue;
            }
            if (varp->isIO() && varp->isSigPublic()) {
                // Nothing drives the port in its module, so it would have no value to read
                varp->v3warn(E_UNSUPPORTED,
                             "Unsupported: Public port in alias: " << varp->prettyNameQ());
                continue;
            }
            if (varp->isIO()) {
                for (const AliasMapping& m : mappings) {
                    UASSERT_OBJ(m.m_canon.m_varp->isIO(), varp,
                                "IO port alias canonical must be IO");
                    if (m.m_canon.m_varp != varp || m.m_canon.m_lsb != m.m_local.m_lsb) {
                        modPorts.push_back(PortAlias{m.m_canon.m_varp, varp, m.m_canon.m_lsb,
                                                     m.m_local.m_lsb, m.m_local.m_width});
                    }
                }
            }
            m_aliasMap.emplace(varp, m_aliasEntries.size());
            m_aliasEntries.emplace_back(varp, std::move(mappings));
            m_allAliasedVars.insert(varp);
        }
        if (!modPorts.empty()) m_modPortAliases(modp) = std::move(modPorts);
    }
    void prepareAliases(AstNodeModule* modp) {
        struct DeferredAlias final {
            AstAlias* m_aliasp;  // Bare internal alias kept unlowered unless linked
            std::vector<const AstVar*> m_vars;  // Variables referenced by m_aliasp
            std::vector<SlicePair> m_pairs;  // Aligned slice pairs for m_aliasp
        };
        std::vector<AstAlias*> aliases;
        std::vector<DeferredAlias> deferred;
        std::vector<SlicePair> allAliasPairs;
        std::vector<SlicePair> slicePairs;
        std::unordered_set<const AstVar*> activeVars;
        std::vector<const AstVar*> worklist;
        std::vector<AstCell*> cells;
        std::unordered_set<const AstVar*> zVarps;
        std::unordered_map<const AstVar*, size_t> declRank;
        size_t nextRank = 0;
        const auto markActive = [&](const AstVar* vp) {
            if (activeVars.emplace(vp).second) worklist.push_back(vp);
        };
        for (AstNode* const stmtp : modp->stmtspList()) {
            if (AstAlias* const aliasp = VN_CAST(stmtp, Alias)) {
                if (aliases.empty() && deferred.empty()) zVarps = collectZDrivens(modp);
                bool needsLower = false;
                std::vector<const AstVar*> vars;
                std::vector<SlicePiece> prevPieces;
                std::vector<SlicePair> aliasPairs;
                for (AstNode* const itemp : aliasp->itemspList()) {
                    AstNodeExpr* const exprp = VN_AS(itemp, NodeExpr);
                    if (!VN_IS(exprp, VarRef)) needsLower = true;
                    std::vector<SlicePiece> pieces;
                    AstNodeExpr* badNodep = nullptr;
                    const bool ok
                        = extractSliceRangeRecurse(exprp, 0, exprp->width(), pieces, badNodep);
                    UASSERT_OBJ(ok, badNodep, "Unexpected net alias operand");
                    for (const SlicePiece& piece : pieces) {
                        UASSERT_OBJ(piece.m_varp->isNetOrNetPort(), piece.m_varp,
                                    "Non-net alias operand");
                        // V3LinkDot aliases whole nets, input and output ports
                        if (piece.m_varp->isInout()) needsLower = true;
                        // As it does not support a z of them
                        if (piece.m_varp->isIO() && zVarps.count(piece.m_varp)) needsLower = true;
                        vars.push_back(piece.m_varp);
                    }
                    if (!prevPieces.empty()) {
                        appendAlignedSlicePairs(prevPieces, pieces, aliasp, aliasPairs);
                    }
                    prevPieces = std::move(pieces);
                }
                allAliasPairs.insert(allAliasPairs.end(), aliasPairs.begin(), aliasPairs.end());
                if (needsLower) {
                    aliases.push_back(aliasp);
                    slicePairs.insert(slicePairs.end(), aliasPairs.begin(), aliasPairs.end());
                    for (const AstVar* const vp : vars) markActive(vp);
                } else {
                    deferred.push_back(
                        DeferredAlias{aliasp, std::move(vars), std::move(aliasPairs)});
                }
            } else if (AstCell* const cellp = VN_CAST(stmtp, Cell)) {
                if (cellp->modp()->user3p()) cells.push_back(cellp);
            } else if (const AstVar* const varp = VN_CAST(stmtp, Var)) {
                declRank.emplace(varp, nextRank++);
            }
        }
        validateAliasPairs(allAliasPairs);
        if (aliases.empty() && cells.empty()) return;

        std::vector<SlicePair> cellPairs;
        collectCellAliasPairs(cells, declRank, nextRank, cellPairs);
        if (!deferred.empty()) {
            std::unordered_map<const AstVar*, std::vector<size_t>> varToDeferred;
            for (size_t i = 0; i < deferred.size(); ++i) {
                for (const AstVar* const vp : deferred[i].m_vars) {
                    varToDeferred[vp].push_back(i);
                }
            }
            for (const SlicePair& sp : cellPairs) {
                markActive(sp.m_a.m_varp);
                markActive(sp.m_b.m_varp);
            }
            std::vector<bool> lowered(deferred.size(), false);
            for (size_t wi = 0; wi < worklist.size(); ++wi) {
                const auto it = varToDeferred.find(worklist[wi]);
                if (it == varToDeferred.end()) continue;
                for (const size_t idx : it->second) {
                    if (lowered[idx]) continue;
                    lowered[idx] = true;
                    const DeferredAlias& def = deferred[idx];
                    slicePairs.insert(slicePairs.end(), def.m_pairs.begin(), def.m_pairs.end());
                    aliases.push_back(def.m_aliasp);
                    for (const AstVar* const vp : def.m_vars) markActive(vp);
                }
            }  // LCOV_EXCL_LINE -- gcov artifact on loop closing brace
        }
        slicePairs.insert(slicePairs.end(), cellPairs.begin(), cellPairs.end());
        const size_t begin = m_aliasEntries.size();
        solveAliasCanonicals(modp, slicePairs, declRank);
        for (AstAlias* const aliasp : aliases) {
            VL_DO_DANGLING(pushDeletep(aliasp->unlinkFrBack()), aliasp);
        }
        if (m_aliasEntries.size() == begin) return;
        m_modAliasRange.emplace(modp, std::make_pair(begin, m_aliasEntries.size()));
        for (size_t i = begin; i < m_aliasEntries.size(); ++i) {
            AstVar* const varp = m_aliasEntries[i].first;
            if (!varp->isPullup() && !varp->isPulldown()) continue;
            varp->addNextHere(new AstPull{varp->fileline(),
                                          new AstVarRef{varp->fileline(), varp, VAccess::WRITE},
                                          varp->isPullup()});
        }
        TristateAliasRewriteVisitor{*this, modp};
    }
    void prepareAliasesAll(AstNetlist* netlistp) {
        // A module after those it instantiates, whose aliased ports join the nets it connects
        std::vector<AstNodeModule*> modps;
        for (AstNode* const nodep : netlistp->modulespList()) {
            modps.push_back(VN_AS(nodep, NodeModule));
        }
        for (auto it = modps.rbegin(); it != modps.rend(); ++it) {
            VL_RESTORER(m_modp);
            VL_RESTORER_CLEAR(m_modTempps);
            m_modp = *it;
            prepareAliases(*it);
        }
    }
    void emitAliasShadows(AstNodeModule* modp) {
        const auto rangeIt = m_modAliasRange.find(modp);
        if (rangeIt == m_modAliasRange.end()) return;
        for (size_t i = rangeIt->second.first; i < rangeIt->second.second; ++i) {
            const auto& entry = m_aliasEntries[i];
            AstVar* const varp = entry.first;
            if (varp->isIO()) continue;
            FileLine* const fl = varp->fileline();
            AstVar* triTmpp = nullptr;
            if (m_tgraph.isTristate(varp)) {
                if (VN_IS(modp, Iface)) {
                    varp->v3warn(E_UNSUPPORTED, "Unsupported: Tristate aliased net in interface: "
                                                    << varp->prettyNameQ());
                    continue;
                }
                const auto triIt = m_aliasTriLhs.find(varp);
                UASSERT_OBJ(triIt != m_aliasTriLhs.end(), varp,
                            "Missing tristate assign LHS for aliased net");
                triTmpp = getCreateUnconnVarp(varp, varp->dtypep());
                AstVarRef* const oldp = triIt->second;
                oldp->replaceWith(new AstVarRef{oldp->fileline(), triTmpp, VAccess::WRITE});
                VL_DO_DANGLING(pushDeletep(oldp), oldp);
            }
            for (const AliasMapping& m : entry.second) {
                const bool self = m.m_canon.m_varp == varp && m.m_canon.m_lsb == m.m_local.m_lsb;
                if (!self || triTmpp) {
                    const SlicePiece src
                        = self ? SlicePiece{triTmpp, m.m_local.m_lsb, m.m_local.m_width}
                               : m.m_canon;
                    AstAssignW* const shadowAssp
                        = new AstAssignW{fl, makeSliceExpr(fl, m.m_local, VAccess::WRITE),
                                         makeSliceExpr(fl, src, VAccess::READ)};
                    shadowAssp->user2Or(U2_BOTH);
                    modp->addStmtsp(new AstAlways{shadowAssp});
                }
            }
        }
    }
    // The read of a net not tristate here that may be z, with m_ifaceGuard, else nullptr
    AstVarRef* guardedZRef(AstNode* nodep) const {
        if (!m_ifaceGuard) return nullptr;
        AstVarRef* const refp = VN_CAST(nodep, VarRef);
        const bool guarded = refp && refp->access().isReadOnly() && !refp->varp()->isIO()
                             && mayBeGuardedZ(refp->varp());
        return guarded ? refp : nullptr;
    }
    // Enable of a read of such a net whose value an operator passes on. Where it is not formed,
    // the value counts as driven, but the enable as not known, see rejectUndrivenEnables.
    AstNodeExpr* newPassedEnp(AstVarRef* refp) {
        if (!m_ifaceUnformedps.count(refp->varp())) {
            AstNodeExpr* const enp = getEnExprBasedOnOriginalp(refp);
            noteComparedEnable(refp, refp, enp);
            return enp;
        }
        return newClaimedEnp(refp);
    }
    // Enable of a value taken as driven without following what drives it. With m_ifaceGuard, of
    // one a net or port that may be z passes on, its enable counts as not known, see
    // rejectUndrivenEnables.
    AstNodeExpr* newClaimedEnp(AstNodeExpr* valuep) {
        AstConst* const onesp = newAllZerosOrOnes(valuep, true);
        if (!m_ifaceGuard || !m_modp || !passedGuardedZ(valuep)) return onesp;
        const AstVarRef* const refp = VN_CAST(valuep, VarRef);
        if (refp && (isGuardedTopInput(refp->varp()) || m_drivenNetProvenps.count(refp->varp()))) {
            return onesp;
        }
        FileLine* const flp = valuep->fileline();
        AstVar* const enVarp = new AstVar{flp, VVarType::MODULETEMP,
                                          "__VunknownEn" + cvtToStr(m_unknownEnps.size()),
                                          VFlagBitPacked{}, valuep->width()};
        enVarp->isContinuously(true);
        m_modp->addStmtsp(enVarp);
        AstAssignW* const assignp
            = new AstAssignW{flp, new AstVarRef{flp, enVarp, VAccess::WRITE}, onesp};
        assignp->user2Or(U2_BOTH);
        m_modp->addStmtsp(new AstAlways{assignp});
        m_unknownEnps.emplace(enVarp);
        return new AstVarRef{flp, enVarp, VAccess::READ};
    }
    AstNodeExpr* getEnp(AstNode* nodep) {
        // A port of another instance, whose value an operator passes on, has its enable there
        if (AstVarXRef* const xrefp = VN_CAST(nodep, VarXRef)) {
            if (m_inValueEn && xrefp->varp()->isIO() && xrefp->access().isReadOnly()
                && followableEn(xrefp)) {
                if (nodep->user1p() && !nodep->user1p()->backp()) pushDeletep(nodep->user1p());
                nodep->user1p(getEnExprBasedOnOriginalp(xrefp));
                return VN_AS(nodep->user1p(), NodeExpr);
            }
        }
        if (nodep->user1p()) {
            if (AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
                const AuxAstVar& aux = m_varAux(refp->varp());
                if (refp->varp()->isIO() && !aux.resolvedEnVarp && !aux.forceRhsReadEn) {
                    // A port read with its connection's enable, whose value an operator passes
                    // on, is driven as that and its module drive it; other unprepared ports
                    // retain their value-only path, without the enable built for the port.
                    if (m_inValueEn && refp->access().isReadOnly() && !refp->varp()->isForced()
                        && readsConnectionEn(refp)) {
                        nodep->user1p(newReadEnp(refp, VN_AS(nodep->user1p(), NodeExpr)));
                        return VN_AS(nodep->user1p(), NodeExpr);
                    }
                    if (!nodep->user1p()->backp()) pushDeletep(nodep->user1p());
                    nodep->user1p(nullptr);
                    return newClaimedEnp(refp);
                }
            }
        } else if (AstVarRef* const refp = m_inValueEn ? guardedZRef(nodep) : nullptr) {
            nodep->user1p(newPassedEnp(refp));
        } else {
            // There's no select being built yet, so add what will become a
            // constant output enable driver of all 1's
            nodep->user1p(m_inValueEn ? newClaimedEnp(VN_AS(nodep, NodeExpr))
                                      : newAllZerosOrOnes(nodep, true));
        }
        // Otherwise return the previous output enable
        return VN_AS(nodep->user1p(), NodeExpr);
    }
    // Append a reference when the caller already knows this variable is not listed.
    static void addModportVarRef(AstModport* const modportp, AstVar* const varp,
                                 const VDirection dir) {
        AstModportVarRef* const mvrp = new AstModportVarRef{varp->fileline(), varp->name(), dir};
        mvrp->varp(varp);
        modportp->addVarsp(mvrp);
    }
    // Add a ModportVarRef for varp to modportp if not already present
    void addModportVarRefIfMissing(AstModport* modportp, AstVar* varp, VDirection dir) {
        for (AstNode* const mrp : modportp->varspList()) {
            AstModportVarRef* const mvrp = VN_CAST(mrp, ModportVarRef);
            if (mvrp && mvrp->varp() == varp) return;  // Already present
        }
        addModportVarRef(modportp, varp, dir);
    }
    // Return the module declaring a variable. findParentModule walks back through the module's
    // statements, so for each of many variables it is quadratic; first try the current module.
    AstNodeModule* varModulep(AstVar* varp) {
        if (m_modVarps.count(varp) || m_modTempps.count(varp)) return m_modp;
        ++m_statModuleSearches;
        return findParentModule(varp);
    }
    // Connect the pin of the current cell through a temporary of this module, if not simple,
    // see V3Inst::pinReconnectSimple. Remember that the temporary is of this module, for
    // varModulep to find without a walk, as the enable of the temporary is made later.
    AstAssignW* reconnectPin(AstPin* pinp, bool forTristate, bool alwaysCvt = false) {
        AstAssignW* const assignp
            = V3Inst::pinReconnectSimple(pinp, m_cellp, forTristate, alwaysCvt);
        if (assignp) m_modTempps.emplace(VN_AS(pinp->exprp(), VarRef)->varp());
        return assignp;
    }
    // Add the enable 'envarp' of a variable of module 'modp' to the modports that reference the
    // variable, so VarXRefs through modport paths can resolve it
    void addEnModportVarRefs(AstNodeModule* modp, const AstVar* invarp, AstVar* envarp) {
        for (AstNode* const stmtp : modp->stmtspList()) {
            AstModport* const modportp = VN_CAST(stmtp, Modport);
            if (!modportp) continue;
            for (AstNode* const mrp : modportp->varspList()) {
                AstModportVarRef* const mvrp = VN_CAST(mrp, ModportVarRef);
                if (mvrp && mvrp->varp() == invarp) {
                    addModportVarRefIfMissing(modportp, envarp, VDirection::INPUT);
                    break;
                }
            }
        }
    }
    AstVar* getCreateEnVarp(AstVar* invarp, bool isTop, AstNodeModule* knownOwnerp = nullptr) {
        // Return the master __en for the specified input variable
        if (!invarp->user1p()) {
            AstVar* const newp
                = new AstVar{invarp->fileline(), isTop ? VVarType::VAR : VVarType::MODULETEMP,
                             invarp->name() + "__en", invarp};
            // Inherited VDirection::INPUT
            UINFO(9, "       newenv " << newp);
            // If the variable belongs to a different module (e.g. interface),
            // create __en in that module so VarXRefs with the same dotted path can reach it.
            AstNodeModule* const ownerModp = knownOwnerp ? knownOwnerp : varModulep(invarp);
            if (ownerModp && ownerModp != m_modp) {
                ownerModp->addStmtsp(newp);
                addEnModportVarRefs(ownerModp, invarp, newp);
            } else {
                modAddStmtp(invarp, newp);
            }
            invarp->user1p(newp);  // find envar given invarp
        }
        return VN_AS(invarp->user1p(), Var);
    }
    AstVarRef* newEnVarRefp(const AstVarRef* origp) {
        // Read of the enable of origp, which lives beside the original, e.g. in a package; of a
        // forced inout port, the enable of the net it connects to
        AstVarRef* const refp
            = new AstVarRef{origp->fileline(), getCreateForceEnVarp(origp->varp()), VAccess::READ};
        refp->classOrPackagep(origp->classOrPackagep());
        return refp;
    }
    // Whether the continuous assignment being visited drives a net of the scope
    bool assignsScopeNet() const {
        if (!VN_IS(m_assignp, AssignW)) return false;
        const AstNodeExpr* lhsp = m_assignp->lhsp();
        while (const AstSel* const selp = VN_CAST(lhsp, Sel)) lhsp = selp->fromp();
        const AstNodeVarRef* const refp = VN_CAST(lhsp, NodeVarRef);
        return refp && inIfaceScope(refp->varp());
    }
    // Whether reads of varp in this module take its enable from the instance's connection: an
    // input or inout port of a module instantiated by another module. Its __en is otherwise
    // only the enable of drivers in this module, such as a pull, not of what drives the port.
    // A forced port with a resolved enable already reads the enable of its connection.
    bool readsConnectionEn(const AstNodeVarRef* refp) {
        return VN_IS(refp, VarRef) && readsConnectionEn(refp->varp());
    }
    bool readsConnectionEn(AstVar* varp) {
        const AuxAstVar& aux = m_varAux(varp);
        // So does one of an interface, with m_ifaceGuard, or that feeds a net of the scope
        const bool guardedIface
            = m_ifaceGuard && VN_IS(m_modp, Iface)
              && (inIfaceScope(varp) || m_inScopeWriterEn || assignsScopeNet());
        return (VN_IS(m_modp, Module) || guardedIface) && m_modp->level() > 2
               && !m_modp->hierBlock() && varp->isIO()
               && ((!varp->declDirection().isWritable() && !aux.drivenInside)
                   || varp->declDirection() == VDirection::INOUT)
               && !aux.resolvedEnVarp;
    }
    // Whether port varp is also driven by its module: an inout, or an input it writes, whose
    // drivers V3Width left to be resolved with the incoming value
    static bool drivenByModule(const AstVar* varp) {
        return varp->declDirection() == VDirection::INOUT || varp->resolveWrittenInput();
    }
    AstVar* getCreateRenVarp(AstVar* invarp) {
        AuxAstVar& aux = m_varAux(invarp);
        if (!aux.renVarp) {
            aux.renVarp = new AstVar{invarp->fileline(), VVarType::MODULETEMP,
                                     invarp->name() + "__ren", invarp};
            aux.renVarp->varType2In();
            m_varAux(aux.renVarp).renPortp = invarp;
            UINFO(9, "       newren " << aux.renVarp);
            modAddStmtp(invarp, aux.renVarp);
        }
        return aux.renVarp;
    }
    // Whether varp is an input of this module, one of several tops, which the caller drives,
    // with m_ifaceGuard
    bool isGuardedTopInput(const AstVar* varp) const {
        return m_ifaceGuard && varp->isIO() && varp->direction() == VDirection::INPUT
               && m_modp->level() <= DESIGN_TOP_LEVEL && !VN_IS(m_modp, Iface);
    }
    // Enable of a read given the enable of the drivers of its variable: a top-level input is
    // driven by the caller, an input of an instance as its connection is, and pulled bits are
    // never z
    AstNodeExpr* newReadEnp(const AstNodeVarRef* refp, AstNodeExpr* enp) {
        AstVar* const varp = refp->varp();
        if (VN_IS(refp, VarRef)
            && ((m_modp->isTop() && varp->isIO() && varp->direction() == VDirection::INPUT)
                || isGuardedTopInput(varp))) {
            VL_DO_DANGLING(enp->deleteTree(), enp);
            return newAllZerosOrOnes(varp, true);
        }
        if (readsConnectionEn(refp)) {
            AstVarRef* const renp
                = new AstVarRef{refp->fileline(), getCreateRenVarp(varp), VAccess::READ};
            if (drivenByModule(varp)) {
                // Also as this module drives it, if its connection's enable is not known
                enp = new AstOr{refp->fileline(), renp, enp};
            } else {
                VL_DO_DANGLING(enp->deleteTree(), enp);
                enp = renp;
            }
        }
        return newPulledEnp(varp, enp);
    }
    // Enable enp of a read of varp, with its pulled bits, never z, enabled
    AstNodeExpr* newPulledEnp(AstVar* varp, AstNodeExpr* enp) {
        const AuxAstVar& aux = m_varAux(varp);
        if (!aux.pullp && aux.bitPulls.empty() && aux.graphedPullBits.empty()) return enp;
        V3Number num{varp, varp->width(), 0};
        if (aux.pullp) num.setAllBits1();
        for (const auto& pair : aux.bitPulls) num.setBit(pair.first, 1);
        for (size_t i = 0; i < aux.graphedPullBits.size(); ++i) {
            if (aux.graphedPullBits[i]) num.setBit(static_cast<int>(i), 1);
        }
        return new AstOr{enp->fileline(), enp, new AstConst{enp->fileline(), num}};
    }
    // The default value of an input port that is its initializer, or nullptr
    static AstNodeExpr* portDefaultp(AstVar* portp) {
        if (!portp->isInput() || !portp->hasUserInit()) return nullptr;
        for (AstNode* stmtp = portp->nextp(); stmtp; stmtp = stmtp->nextp()) {
            AstInitialStatic* const initp = VN_CAST(stmtp, InitialStatic);
            AstAssign* const assignp = initp ? VN_CAST(initp->stmtsp(), Assign) : nullptr;
            const AstVarRef* const refp = assignp ? VN_CAST(assignp->lhsp(), VarRef) : nullptr;
            if (refp && refp->varp() == portp) return assignp->rhsp();
        }
        return nullptr;
    }
    // For an instance's input port whose reads take the enable of its connection, add a pin
    // passing it, from origExprp, a copy of the pin's expression before it was reconnected;
    // the enable is formed once the tristate variables are known. An open port that its instance
    // drives, an input port by a default value with z bits, with enable openEnVarp, takes that.
    void addRenPin(AstPin* nodep, AstNodeExpr* origExprp, AstVar* enVarp,
                   AstVar* openEnVarp = nullptr) {
        AstVar* const renModVarp = m_varAux(nodep->modVarp()).renVarp;
        if (!renModVarp) {
            if (origExprp) VL_DO_DANGLING(pushDeletep(origExprp), origExprp);
            return;
        }
        AstNodeExpr* exprp = origExprp;
        if (!exprp && m_ifaceGuard) {
            // With a default value no instance connects another to, see V3Inst, that value
            if (AstNodeExpr* const defaultp = portDefaultp(nodep->modVarp())) {
                exprp = defaultp->cloneTree(false);
            }
        }
        if (!exprp && m_ifaceGuard && openEnVarp) {
            AstPin* const renpinp
                = new AstPin{nodep->fileline(), nodep->pinNum(), renModVarp->name(),
                             new AstVarRef{nodep->fileline(), openEnVarp, VAccess::READ}};
            renpinp->modVarp(renModVarp);
            renpinp->user2Or(U2_BOTH);  // Don't iterate the pin later
            nodep->addNextHere(renpinp);
            m_cellPinps.emplace(renModVarp, renpinp);
            // Not known where a hierarchical reference drives the port too
            if (writtenElsewhere(nodep->modVarp())) m_unknownEnps.emplace(renModVarp);
            return;
        }
        if (!exprp) {  // Unconnected, so z
            V3Number numz{renModVarp, renModVarp->width()};
            numz.setAllBitsZ();
            exprp = new AstConst{nodep->fileline(), numz};
        }
        AstPin* const renpinp
            = new AstPin{nodep->fileline(), nodep->pinNum(), renModVarp->name(), exprp};
        renpinp->modVarp(renModVarp);
        UINFO(9, "       newpin " << renpinp);
        renpinp->user2Or(U2_GRAPHING);
        m_renPins.emplace(renpinp, enVarp);
        nodep->addNextHere(renpinp);
        m_cellPinps.emplace(renModVarp, renpinp);
    }
    // Return the read enable of exprp, an expression connected to an input port, or nullptr if
    // not known, e.g. of a net that is not tristate, but may have been assigned from one
    AstNodeExpr* newConnectionEnp(AstNodeExpr* exprp, bool forcedPort = false) {
        if (AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
            AstVar* const varp = refp->varp();
            // A net written through a hierarchical reference has the enable that writer drives,
            // else reads as driven
            if (AstVar* const xenVarp = m_varAux(varp).xrefWriterEnVarp) {
                return new AstVarRef{refp->fileline(), xenVarp, VAccess::READ};
            }
            if (writtenElsewhere(varp)) return newClaimedEnp(refp);
            if (m_tgraph.isTristate(varp)) {
                return newForcedReadEnp(refp, newReadEnp(refp, newEnVarRefp(refp)));
            }
            if (isGuardedTopInput(varp)) return newAllZerosOrOnes(varp, true);
            // An input passed through, its __en not made, as it is not tristate here
            if (readsConnectionEn(refp)) return newReadEnp(refp, newAllZerosOrOnes(varp, false));
            if (!varp->isNet()) return newAllZerosOrOnes(varp, true);
            // A net only a forwarded output drives has the enable setForwardedOutputEn gives
            // it, whichever pin comes first
            if (m_forwardedNetps.count(varp)) {
                if (m_forwardedNetSeenps.emplace(varp).second)
                    m_forwardedNetReadps.push_back(varp);
                return new AstVarRef{refp->fileline(), getCreateEnVarp(varp, false),
                                     VAccess::READ};
            }
            // An assigned net that is not tristate, as getEnExprBasedOnOriginalp takes it, but
            // unknown, as for any net, if a z may reach it and its driven enable is not formed
            const AuxAstVar& aux = m_varAux(varp);
            if (!varp->isIO() && !aux.cellOutput && (aux.assigned || aliasDriven(varp))) {
                AstNodeExpr* const enp = getEnExprBasedOnOriginalp(refp);
                const AstConst* const constp = VN_CAST(enp, Const);
                if (!forcedPort && constp && constp->num().isEqAllOnes()
                    && m_zCapableps.count(varp) && !writtenElsewhere(varp)
                    && !readsHierWritten(varp)) {
                    VL_DO_DANGLING(enp->deleteTree(), enp);
                    return nullptr;
                }
                return enp;
            }
        } else if (AstVarXRef* const xrefp = VN_CAST(exprp, VarXRef)) {
            // A net of another module whose enable is known there, or an interface net, whose
            // contributions resolve its enable
            if (followableEn(xrefp) || m_varAux(xrefp->varp()).inIface) {
                return getEnExprBasedOnOriginalp(xrefp);
            }
        } else if (AstConst* const constp = VN_CAST(exprp, Const)) {
            return getNonZConstp(constp);
        } else if (AstSel* const selp = VN_CAST(exprp, Sel)) {
            if (VN_IS(selp->lsbp(), Const)) {
                if (AstNodeExpr* const fromEnp = newConnectionEnp(selp->fromp(), forcedPort)) {
                    return new AstSel{selp->fileline(), fromEnp,
                                      VN_AS(selp->lsbp(), Const)->toSInt(), selp->widthConst()};
                }
            }
        } else if (AstConcat* const concatp = VN_CAST(exprp, Concat)) {
            AstNodeExpr* const lhsEnp = newConnectionEnp(concatp->lhsp(), forcedPort);
            AstNodeExpr* const rhsEnp
                = lhsEnp ? newConnectionEnp(concatp->rhsp(), forcedPort) : nullptr;
            if (rhsEnp) return new AstConcat{concatp->fileline(), lhsEnp, rhsEnp};
            if (lhsEnp) VL_DO_DANGLING(pushDeletep(lhsEnp), lhsEnp);
            return nullptr;
        } else if (AstReplicate* const repp = VN_CAST(exprp, Replicate)) {
            if (VN_IS(repp->countp(), Const)) {
                if (AstNodeExpr* const srcEnp = newConnectionEnp(repp->srcp(), forcedPort)) {
                    return new AstReplicate{repp->fileline(), srcEnp,
                                            VN_AS(repp->countp(), Const)->toUInt()};
                }
            }
            return nullptr;
        } else if (AstExtend* const extendp = VN_CAST(exprp, Extend)) {
            // The bits a zero extension adds are driven
            if (AstNodeExpr* const lhsEnp = newConnectionEnp(extendp->lhsp(), forcedPort)) {
                FileLine* const fl = extendp->fileline();
                return new AstNot{fl, new AstExtend{fl, new AstNot{fl, lhsEnp}, extendp->width()}};
            }
        } else if (AstExtendS* const extendp = VN_CAST(exprp, ExtendS)) {
            // Those a sign extension adds copy the sign bit
            if (AstNodeExpr* const lhsEnp = newConnectionEnp(extendp->lhsp(), forcedPort)) {
                return new AstExtendS{extendp->fileline(), lhsEnp, extendp->width()};
            }
        }
        return mayCarryZ(exprp) ? nullptr : newAllZerosOrOnes(exprp, true);
    }
    // See above; with m_ifaceGuard, of all expressions
    bool passesZ(const AstNode* nodep, const std::function<void(const AstVar*)>& readp) const {
        return ::passesZ(nodep, readp, m_ifaceGuard);
    }
    // Whether an operator gives x, never z, for a z operand (IEEE 1800-2023 11.4)
    static bool blocksZ(const AstNode* nodep) {
        return VN_IS(nodep, Not) || VN_IS(nodep, Negate) || VN_IS(nodep, And) || VN_IS(nodep, Or)
               || VN_IS(nodep, Xor) || VN_IS(nodep, RedAnd) || VN_IS(nodep, RedOr)
               || VN_IS(nodep, RedXor) || VN_IS(nodep, LogNot) || VN_IS(nodep, LogAnd)
               || VN_IS(nodep, LogOr) || VN_IS(nodep, LogEq) || VN_IS(nodep, LogIf)
               || VN_IS(nodep, Eq) || VN_IS(nodep, Neq) || VN_IS(nodep, EqCase)
               || VN_IS(nodep, NeqCase) || VN_IS(nodep, EqWild) || VN_IS(nodep, NeqWild)
               || VN_IS(nodep, Lt) || VN_IS(nodep, LtS) || VN_IS(nodep, Gt) || VN_IS(nodep, GtS)
               || VN_IS(nodep, Lte) || VN_IS(nodep, LteS) || VN_IS(nodep, Gte)
               || VN_IS(nodep, GteS) || VN_IS(nodep, Add) || VN_IS(nodep, Sub) || VN_IS(nodep, Mul)
               || VN_IS(nodep, MulS) || VN_IS(nodep, Div) || VN_IS(nodep, DivS)
               || VN_IS(nodep, ModDiv) || VN_IS(nodep, ModDivS) || VN_IS(nodep, Pow)
               || VN_IS(nodep, PowSS) || VN_IS(nodep, PowSU) || VN_IS(nodep, PowUS);
    }
    // Whether an expression may carry a z: it reads a net, which may have a z, or has a constant
    // z, other than through an operator that gives x, never z. An operator with a z constant
    // operand still may, keeping the reading of visitAndOr, which passes the z of '&' or '|'
    // where the other operand is 1 or 0.
    static bool mayCarryZ(const AstNode* nodep) {
        if (const AstConst* const constp = VN_CAST(nodep, Const)) return constp->num().isAnyZ();
        if (const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
            return refp->varp()->isNet();
        }
        if (blocksZ(nodep)) {
            return nodep->exists([](const AstConst* constp) { return constp->num().isAnyZ(); });
        }
        for (const AstNode* childp :
             {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (; childp; childp = childp->nextp()) {
                if (mayCarryZ(childp)) return true;
            }
        }
        return false;
    }
    // Enable of a read of a forced net with a pull: the pulled bits of an undriven net are not z
    // (IEEE 1800-2023 6.6.5, 28.10), but a force overrides the pull (10.6.2), so the read takes
    // the net's pull-aware read enable, which a force or release of the net forces or releases
    AstNodeExpr* newForcedReadEnp(const AstNodeVarRef* refp, AstNodeExpr* enp) {
        AstVar* const varp = refp->varp();
        if (!varp->isForced() || varp->isIO() || !m_inoutPulledps.count(varp)) return enp;
        AuxAstVar& aux = m_varAux(varp);
        if (!aux.pullReadEnVarp) {
            AstVar* const enVarp = getCreateEnVarp(varp, false);
            FileLine* const flp = varp->fileline();
            AstVar* const readEnp
                = new AstVar{flp, VVarType::MODULETEMP, varp->name() + "__VpullReadEn", enVarp};
            readEnp->isContinuously(true);
            AstNodeModule* const modp = findParentModule(varp);
            modp->addStmtsp(readEnp);
            AstConst* const maskp = newAllZerosOrOnes(varp, false);
            AstAssignW* const assignp
                = new AstAssignW{flp, new AstVarRef{flp, readEnp, VAccess::WRITE},
                                 new AstOr{flp, new AstVarRef{flp, enVarp, VAccess::READ}, maskp}};
            assignp->user2Or(U2_BOTH);
            modp->addStmtsp(new AstAlways{assignp});
            aux.pullReadEnVarp = readEnp;
            m_forcedPullMasks.emplace_back(varp, maskp);
        }
        FileLine* const flp = enp->fileline();
        AstNodeExpr* newp;
        if (const AstVarXRef* const xrefp = VN_CAST(refp, VarXRef)) {
            newp = newVarXRef(flp, aux.pullReadEnVarp, xrefp->dotted(), VAccess::READ,
                              xrefp->inlinedDots());
        } else {
            AstVarRef* const newRefp = new AstVarRef{flp, aux.pullReadEnVarp, VAccess::READ};
            newRefp->classOrPackagep(VN_AS(refp, VarRef)->classOrPackagep());
            newp = newRefp;
        }
        VL_DO_DANGLING(enp->deleteTree(), enp);
        return newp;
    }
    AstConst* getNonZConstp(AstConst* const constp) {
        FileLine* const fl = constp->fileline();
        V3Number numz{constp, constp->width()};
        numz.opBitsZ(constp->num());  // Z->1, else 0
        V3Number numz0{constp, constp->width()};
        numz0.opNot(numz);  // Z->0, else 1
        return new AstConst{fl, numz0};
    }
    // True if the variable read by refp may be z
    bool mayBeZ(const AstNodeVarRef* refp) {
        // A port or a cross-hierarchy reference may carry a z from another module, which this
        // module's graph does not show, and an undriven net is z.
        // An element or member written with z reads back two-state, see visitAssign.
        AstVar* const varp = refp->varp();
        return VN_IS(refp, VarXRef) || varp->isIO() || m_tgraph.isTristate(varp)
               || (varp->isNet() && !m_tgraph.isDriven(varp)) || m_varAux(varp).elemZ
               || (m_varAux(varp).cellOutput && varp->user1p());
    }
    // Whether exprp reads a variable that may be z here, or one a z reaches through the
    // design's nets, see findZCapable
    bool mayBeZThroughNets(const AstNodeExpr* exprp) {
        return exprp->exists([&](const AstNodeVarRef* refp) {
            return mayBeZ(refp) || m_zCapableps.count(refp->varp());
        });
    }
    // Whether the enable of nodep, a driver's value, can be formed by getEnExprBasedOnOriginalp
    // without evaluating anything twice that has a side effect, from enables that exist: of
    // variables tristate here, of ports read with their connection's enable, and of nets of this
    // module, whose drivers newDrivenNetEnp follows
    bool followableEn(const AstNodeExpr* nodep) {
        if (VN_IS(nodep, Const)) return true;
        if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
            AstVar* const varp = refp->varp();
            // A net also written through a hierarchical reference has drivers elsewhere, whose
            // enable is known only of its only one
            if (writtenElsewhere(varp)) return m_varAux(varp).xrefWriterEnVarp;
            // A forced port's enable is paired with its force, as its own reads compare it,
            // except a remote one whose connections' enables are not formed
            if (varp->isIO() && varp->isForced()) {
                // Of an interface's inout port, the enable resolved with its connection
                if (m_ifaceGuard && m_varAux(varp).resolvedEnVarp) return true;
                return !VN_IS(m_modp, Iface)
                       && (m_formedRemoteps.count(varp)
                           || (!m_remoteInputps.count(varp) && !m_remoteInoutps.count(varp)));
            }
            return m_tgraph.isTristate(varp) || !varp->isIO() || readsConnectionEn(refp)
                   || isGuardedTopInput(varp);
        }
        if (const AstVarXRef* const xrefp = VN_CAST(nodep, VarXRef)) {
            // A port of another instance, or a tristate interface net, has an enable to read
            const AuxAstVar& aux = m_varAux(xrefp->varp());
            return aux.renVarp || aux.resolvedEnVarp || aux.ifaceTristate || aux.xrefWriterEnVarp
                   || aux.forcedPortEnVarp || aux.xrefReadEnVarp
                   || (aux.xrefNetCaseEn && !xrefp->varp()->isIO() && xrefp->varp()->user1p());
        }
        if (const AstSel* const selp = VN_CAST(nodep, Sel)) {
            return selp->lsbp()->isPure() && followableEn(selp->fromp());
        }
        if (const AstExtend* const extendp = VN_CAST(nodep, Extend)) {
            return followableEn(extendp->lhsp());
        }
        if (const AstExtendS* const extendp = VN_CAST(nodep, ExtendS)) {
            return followableEn(extendp->lhsp());
        }
        return false;
    }
    // The continuous drivers of varp in this module, of the whole nets an alias joins shared,
    // aliases of parts counted as unknown drivers
    const std::vector<AstAssignW*>* netDrivers(const AstVar* varp) {
        if (m_netDriversModp != m_modp) {
            m_netDriversModp = m_modp;
            m_netDriverps.clear();
            m_aliasDriverps.clear();
            m_aliasDrivenps.clear();
            m_modp->foreach([this](AstAssignW* assignp) {
                assignp->lhsp()->foreach([&](const AstNodeVarRef* refp) {
                    m_netDriverps[refp->varp()].push_back(assignp);
                });
            });
            // Each net in the group of the nets aliases join, if all whole: groups found with
            // union-find, so joining them stays linear
            std::unordered_map<const AstVar*, size_t> indexps;
            std::vector<const AstVar*> varps;
            std::vector<size_t> parents;
            const auto indexOf = [&](const AstVar* varp) {
                const auto pair = indexps.emplace(varp, varps.size());
                if (pair.second) {
                    varps.push_back(varp);
                    parents.push_back(parents.size());
                }
                return pair.first->second;
            };
            const auto rootOf = [&](size_t index) {
                while (parents[index] != index) {
                    parents[index] = parents[parents[index]];
                    index = parents[index];
                }
                return index;
            };
            m_modp->foreach([&](const AstAlias* aliasp) {
                std::vector<const AstVar*> itemps;
                bool whole = true;
                for (const AstNode* itemp = aliasp->itemsp(); itemp; itemp = itemp->nextp()) {
                    if (const AstVarRef* const refp = VN_CAST(itemp, VarRef)) {
                        itemps.push_back(refp->varp());
                    } else {
                        whole = false;
                    }
                }
                if (!whole) {
                    aliasp->foreach([&](const AstNodeVarRef* refp) {
                        m_netDriverps[refp->varp()].push_back(nullptr);
                    });
                    return;
                }
                size_t rootIndex = SIZE_MAX;
                for (const AstVar* const itemVarp : itemps) {
                    const size_t index = rootOf(indexOf(itemVarp));
                    if (rootIndex == SIZE_MAX) {
                        rootIndex = index;
                    } else {
                        parents[index] = rootIndex;
                    }
                }
            });
            // Each group's drivers, shared by its members
            std::vector<std::vector<size_t>> membersp(varps.size());
            for (size_t i = 0; i < varps.size(); ++i) membersp[rootOf(i)].push_back(i);
            for (const std::vector<size_t>& members : membersp) {
                if (members.empty()) continue;
                std::vector<AstAssignW*> driverps;
                for (const size_t i : members) {
                    const auto it = m_netDriverps.find(varps[i]);
                    if (it == m_netDriverps.end()) continue;
                    driverps.insert(driverps.end(), it->second.begin(), it->second.end());
                }
                if (driverps.empty()) continue;
                const auto groupp = std::make_shared<const std::vector<AstAssignW*>>(driverps);
                for (const size_t i : members) {
                    m_aliasDriverps[varps[i]] = groupp;
                    m_aliasDrivenps.emplace(varps[i]);
                }
            }
        }
        const auto ait = m_aliasDriverps.find(varp);
        if (ait != m_aliasDriverps.end()) return ait->second.get();
        const auto it = m_netDriverps.find(varp);
        return it == m_netDriverps.end() ? nullptr : &it->second;
    }
    // Whether varp is a net an alias joins to a net of this module with a continuous driver
    bool aliasDriven(const AstVar* varp) {
        netDrivers(varp);
        return m_aliasDrivenps.count(varp);
    }
    // Enable of a read of varp, a net of this module not tristate here, from its only
    // continuous driver, whose value may carry a z from another module (mayBeZ), e.g. through
    // a port or a hierarchical reference; nullptr if there is no such driver
    AstNodeExpr* newDrivenNetEnp(AstVar* varp) {
        if (m_drivenNetDeclinedps.count(varp)) return nullptr;
        const size_t loopsBefore = m_drivenNetLoops;
        AstNodeExpr* const enp = formDrivenNetEnp(varp);
        // Declined for good unless a loop of nets cut it short
        if (!enp && loopsBefore == m_drivenNetLoops && m_modVarps.count(varp)) {
            m_drivenNetDeclinedps.emplace(varp);
        }
        return enp;
    }
    AstNodeExpr* formDrivenNetEnp(AstVar* varp) {
        // A net also written through a hierarchical reference has drivers in other modules
        if (AstVar* const xenVarp = m_varAux(varp).xrefWriterEnVarp) {
            return new AstVarRef{varp->fileline(), xenVarp, VAccess::READ};
        }
        // Formed once per net of this module and held in a variable of it, so readers sharing
        // nets of a driver chain do not expand it again
        const bool ownNet = m_modVarps.count(varp);
        if (ownNet) {
            const auto it = m_drivenNetEnVarps.find(varp);
            if (it != m_drivenNetEnVarps.end()) {
                return new AstVarRef{varp->fileline(), it->second, VAccess::READ};
            }
            // Form first, deepest first, the enables of the nets the drivers read, so forming
            // this one does not recurse down a long chain of nets; through a loop of nets
            // that may form this one too
            if (!m_inDrivenNetPrepass) {
                formDrivenNetDeps(varp);
                const auto fit = m_drivenNetEnVarps.find(varp);
                if (fit != m_drivenNetEnVarps.end()) {
                    return new AstVarRef{varp->fileline(), fit->second, VAccess::READ};
                }
            }
        }
        if (writtenElsewhere(varp)) return nullptr;
        const std::vector<AstAssignW*>* const driverps = netDrivers(varp);
        if (!driverps || driverps->empty()) return nullptr;
        // The value of each driver of the whole net, or of a constant select of it. A wired
        // net's drivers are merged into one by its resolution, which an operator's rule for z
        // does not describe: those of its whole drivers instead, as a bit of a wired net is z
        // where all its drivers are (IEEE 1800-2023 6.6.3)
        std::vector<std::pair<AstNodeExpr*, const AstSel*>> valueps;
        if (varp->isWiredNet()) {
            const auto it = m_wiredDriverps.find(varp);
            if (it == m_wiredDriverps.end()) return nullptr;
            for (AstNodeExpr* const termp : it->second) valueps.emplace_back(termp, nullptr);
        }
        bool carriesZ = false;
        for (const AstAssignW* const assignp : *driverps) {
            if (!assignp || assignp->strengthSpecp() || assignp->timingControlp()) return nullptr;
            const AstNodeExpr* const lhsp = assignp->lhsp();
            const AstSel* const selp = VN_CAST(lhsp, Sel);
            if (selp ? !VN_IS(selp->fromp(), VarRef) || !VN_IS(selp->lsbp(), Const)
                     : !VN_IS(lhsp, VarRef) || driverps->size() != 1) {
                return nullptr;
            }
            if (!varp->isWiredNet()) valueps.emplace_back(assignp->rhsp(), selp);
        }
        for (const auto& value : valueps) {
            if (!followableDriverEn(value.first)) return nullptr;
            if (mayBeZThroughNets(value.first)) carriesZ = true;
        }
        if (!carriesZ) {
            m_drivenNetProvenps.emplace(varp);
            return nullptr;
        }
        if (driverps->size() > 1 && !slicesAgree(*driverps)) return nullptr;
        // A combinational loop of such nets has no enable to form
        if (!m_followedNetps.emplace(varp).second) {
            ++m_drivenNetLoops;
            return nullptr;
        }
        VL_RESTORER(m_inDriverEn);
        m_inDriverEn = true;
        FileLine* const flp = varp->fileline();
        const int width = varp->width();
        // A bit is driven if a driver of it is (IEEE 1800-2023 6.6.1); one no driver drives is z
        AstNodeExpr* enp = nullptr;
        for (const auto& value : valueps) {
            AstNodeExpr* const clonep = value.first->cloneTreePure(false);
            AstNodeExpr* driverEnp = newDriverEnp(clonep);
            VL_DO_DANGLING(clonep->deleteTree(), clonep);
            if (const AstSel* const selp = value.second) {
                const int lsb = VN_AS(selp->lsbp(), Const)->toSInt();
                const int selWidth = selp->widthConst();
                if (lsb < 0 || lsb + selWidth > width) {
                    VL_DO_DANGLING(driverEnp->deleteTree(), driverEnp);
                    if (enp) VL_DO_DANGLING(enp->deleteTree(), enp);
                    m_followedNetps.erase(varp);
                    return nullptr;
                }
                if (lsb > 0) {
                    driverEnp = new AstConcat{flp, driverEnp,
                                              new AstConst{flp, AstConst::WidthedValue{}, lsb, 0}};
                }
                if (lsb + selWidth < width) {
                    driverEnp = new AstConcat{
                        flp,
                        new AstConst{flp, AstConst::WidthedValue{}, width - lsb - selWidth, 0},
                        driverEnp};
                }
            }
            enp = enp ? new AstOr{flp, enp, driverEnp} : driverEnp;
        }
        m_followedNetps.erase(varp);
        ++m_statDrivenNetEns;
        if (!ownNet) return enp;
        AstVar* const enVarp
            = new AstVar{flp, VVarType::MODULETEMP, varp->name() + "__Vden", varp->dtypep()};
        m_modp->addStmtsp(enVarp);
        AstAssignW* const assignp
            = new AstAssignW{flp, new AstVarRef{flp, enVarp, VAccess::WRITE}, enp};
        assignp->user2Or(U2_BOTH);
        m_modp->addStmtsp(new AstAlways{assignp});
        m_drivenNetEnVarps.emplace(varp, enVarp);
        m_varAux(varp).drivenEnVarp = enVarp;
        return new AstVarRef{flp, enVarp, VAccess::READ};
    }
    // Whether the drivers of varp, through nets of this module, read a net also written through
    // a hierarchical reference, whose drivers resolve as driven when no enable is formed. Found
    // once per module, from those nets forward through the nets their values drive.
    bool readsHierWritten(AstVar* varp) {
        if (m_hierReadsModp != m_modp) {
            m_hierReadsModp = m_modp;
            m_hierReadps.clear();
            netDrivers(varp);  // Builds m_netDriverps for this module
            std::unordered_map<const AstVar*, std::vector<const AstVar*>> readersp;
            std::vector<const AstVar*> pending;  // Nets reached, whose readers are next
            for (const auto& pair : m_netDriverps) {
                for (const AstAssignW* const assignp : pair.second) {
                    if (!assignp) continue;
                    foreachValueRef(assignp->rhsp(), [&](const AstNodeVarRef* refp) {
                        AstVar* const readp = refp->varp();
                        if (!VN_IS(refp, VarRef) || !readp->isNet() || readp->isIO()
                            || !m_modVarps.count(readp)) {
                            return;
                        }
                        std::vector<const AstVar*>& readerps = readersp[readp];
                        if (readerps.empty() && writtenElsewhere(readp)) pending.push_back(readp);
                        readerps.push_back(pair.first);
                    });
                }
            }
            while (!pending.empty()) {
                const AstVar* const netp = pending.back();
                pending.pop_back();
                const auto it = readersp.find(netp);
                if (it == readersp.end()) continue;
                for (const AstVar* const readerp : it->second) {
                    if (m_hierReadps.emplace(readerp).second) pending.push_back(readerp);
                }
            }
        }
        return m_hierReadps.count(varp);
    }
    // Form, without recursing, newDrivenNetEnp of each net of this module the drivers of varp
    // read through others, in post order, so each finds the enables it reads already formed
    void formDrivenNetDeps(AstVar* varp) {
        VL_RESTORER(m_inDrivenNetPrepass);
        m_inDrivenNetPrepass = true;
        std::vector<std::pair<AstVar*, bool>> pendingNets{{varp, false}};
        std::unordered_set<const AstVar*> seenps{varp};
        while (!pendingNets.empty()) {
            AstVar* const netp = pendingNets.back().first;
            if (pendingNets.back().second) {
                pendingNets.pop_back();
                if (netp == varp || m_drivenNetEnVarps.count(netp)) continue;
                if (AstNodeExpr* const enp = newDrivenNetEnp(netp)) {
                    VL_DO_DANGLING(enp->deleteTree(), enp);
                }
                continue;
            }
            pendingNets.back().second = true;
            const std::vector<AstAssignW*>* const driverps = netDrivers(netp);
            if (!driverps) continue;
            for (const AstAssignW* const assignp : *driverps) {
                if (!assignp) continue;
                foreachValueRef(assignp->rhsp(), [&](const AstNodeVarRef* refp) {
                    AstVar* const readp = refp->varp();
                    if (VN_IS(refp, VarRef) && readp->isNet() && !readp->isIO()
                        && !m_tgraph.isTristate(readp) && m_modVarps.count(readp)
                        && !m_drivenNetEnVarps.count(readp) && !m_drivenNetDeclinedps.count(readp)
                        && seenps.emplace(readp).second) {
                        pendingNets.emplace_back(readp, false);
                    }
                });
            }
        }
    }
    // Whether driverps, continuous drivers of constant selects of one net, drive each bit with
    // one value: where their selects overlap, all read the same variable at the same offset, so
    // the net's value matches the enable newDrivenNetEnp forms from the slices
    template <typename T_Assign>
    static bool slicesAgree(const std::vector<T_Assign*>& driverps) {
        std::vector<std::pair<int, int>> rangesp;  // Each driver's lsb and msb + 1
        rangesp.reserve(driverps.size());
        for (const AstAssignW* const assignp : driverps) {
            const AstSel* const selp = VN_AS(assignp->lhsp(), Sel);
            const int lsb = VN_AS(selp->lsbp(), Const)->toSInt();
            rangesp.emplace_back(lsb, lsb + selp->widthConst());
        }
        std::sort(rangesp.begin(), rangesp.end());
        bool overlap = false;
        for (size_t i = 1; i < rangesp.size(); ++i) {
            if (rangesp[i].first < rangesp[i - 1].second) overlap = true;
            rangesp[i].second = std::max(rangesp[i].second, rangesp[i - 1].second);
        }
        if (!overlap) return true;
        // The variable and offset each driver's value reads
        const AstVar* fromp = nullptr;
        int offset = 0;
        for (size_t i = 0; i < driverps.size(); ++i) {
            const AstNodeExpr* const rhsp = driverps[i]->rhsp();
            const AstSel* const rhsSelp = VN_CAST(rhsp, Sel);
            const AstVarRef* const refp = VN_CAST(rhsSelp ? rhsSelp->fromp() : rhsp, VarRef);
            const AstConst* const rhsLsbp = rhsSelp ? VN_CAST(rhsSelp->lsbp(), Const) : nullptr;
            if (!refp || (rhsSelp && !rhsLsbp)) return false;
            const int rhsLsb = rhsLsbp ? rhsLsbp->toSInt() : 0;
            const int lhsLsb = VN_AS(VN_AS(driverps[i]->lhsp(), Sel)->lsbp(), Const)->toSInt();
            if (i == 0) {
                fromp = refp->varp();
                offset = rhsLsb - lhsLsb;
            } else if (refp->varp() != fromp || rhsLsb - lhsLsb != offset) {
                return false;
            }
        }
        return true;
    }
    // Whether followableEn holds of exprp, a net's driver, under concatenations, replications and
    // conditions without side effects, which pass on their operands' high impedance
    bool followableDriverEn(const AstNodeExpr* exprp) {
        if (const AstConcat* const concatp = VN_CAST(exprp, Concat)) {
            return followableDriverEn(concatp->lhsp()) && followableDriverEn(concatp->rhsp());
        }
        if (const AstReplicate* const repp = VN_CAST(exprp, Replicate)) {
            return VN_IS(repp->countp(), Const) && followableDriverEn(repp->srcp());
        }
        if (const AstCond* const condp = VN_CAST(exprp, Cond)) {
            return condp->condp()->isPure() && followableDriverEn(condp->thenp())
                   && followableDriverEn(condp->elsep());
        }
        if (const AstNodeStream* const streamp = VN_CAST(exprp, NodeStream)) {
            return VN_IS(streamp->rhsp(), Const) && streamp->width() == streamp->lhsp()->width()
                   && followableDriverEn(streamp->lhsp());
        }
        if (isOperatorValue(exprp)) return true;
        // A net of this module a z may reach, whose drivers' enable is not formed: not followed,
        // so its readers keep the enable resolution gives without one
        const AstNodeExpr* basep = exprp;
        while (true) {
            if (const AstSel* const selp = VN_CAST(basep, Sel)) {
                basep = selp->fromp();
            } else if (const AstExtend* const extendp = VN_CAST(basep, Extend)) {
                basep = extendp->lhsp();
            } else if (const AstExtendS* const extendp = VN_CAST(basep, ExtendS)) {
                basep = extendp->lhsp();
            } else {
                break;
            }
        }
        if (const AstVarRef* const refp = VN_CAST(basep, VarRef)) {
            AstVar* const varp = refp->varp();
            // A net or a variable continuous assignments drive, as a whole or in part
            const bool netLike = (varp->isNet() && m_varAux(varp).assigned) || [&] {
                const std::vector<AstAssignW*>* const driverps = netDrivers(varp);
                return driverps && !driverps->empty();
            }();
            if (netLike && !varp->isIO() && m_modVarps.count(varp) && !m_tgraph.isTristate(varp)
                && !writtenElsewhere(varp) && m_zCapableps.count(varp)
                && !m_drivenNetEnVarps.count(varp)) {
                return false;
            }
        }
        return followableEn(exprp);
    }
    // Whether exprp is the value of an operator, which is never z, as an operator gives x for a
    // z operand (IEEE 1800-2023 11.4); not a select or an extension, which pass a z on
    static bool isOperatorValue(const AstNodeExpr* exprp) {
        return (VN_IS(exprp, NodeUniop) || VN_IS(exprp, NodeBiop) || VN_IS(exprp, NodeTriop))
               && !VN_IS(exprp, Sel) && !VN_IS(exprp, Extend) && !VN_IS(exprp, ExtendS)
               && !VN_IS(exprp, ArraySel);
    }
    // The enable of exprp, a net's driver of which followableDriverEn holds
    AstNodeExpr* newDriverEnp(AstNodeExpr* exprp) {
        FileLine* const flp = exprp->fileline();
        if (AstConcat* const concatp = VN_CAST(exprp, Concat)) {
            return new AstConcat{flp, newDriverEnp(concatp->lhsp()),
                                 newDriverEnp(concatp->rhsp())};
        }
        if (AstReplicate* const repp = VN_CAST(exprp, Replicate)) {
            return new AstReplicate{flp, newDriverEnp(repp->srcp()),
                                    VN_AS(repp->countp(), Const)->toUInt()};
        }
        if (AstCond* const condp = VN_CAST(exprp, Cond)) {
            return new AstCond{flp, condp->condp()->cloneTreePure(false),
                               newDriverEnp(condp->thenp()), newDriverEnp(condp->elsep())};
        }
        // A stream reorders the bits of its operand, and so their enables
        if (AstNodeStream* const streamp = VN_CAST(exprp, NodeStream)) {
            AstNodeStream* const enp = streamp->cloneTree(false);
            enp->lhsp()->unlinkFrBack()->deleteTree();
            enp->lhsp(newDriverEnp(streamp->lhsp()));
            return enp;
        }
        if (isOperatorValue(exprp)) return newAllZerosOrOnes(exprp, true);
        return getEnExprBasedOnOriginalp(exprp);
    }
    // Call fn on each variable reference in a position of exprp whose high impedance its value
    // passes on: not a condition, an index, nor an operand of an operator
    static void foreachValueRef(const AstNode* nodep,
                                const std::function<void(const AstNodeVarRef*)>& fn) {
        if (const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
            fn(refp);
        } else if (const AstCond* const condp = VN_CAST(nodep, Cond)) {
            foreachValueRef(condp->thenp(), fn);
            foreachValueRef(condp->elsep(), fn);
        } else if (const AstSel* const selp = VN_CAST(nodep, Sel)) {
            foreachValueRef(selp->fromp(), fn);
        } else if (const AstArraySel* const aselp = VN_CAST(nodep, ArraySel)) {
            foreachValueRef(aselp->fromp(), fn);
        } else if (const AstConcat* const concatp = VN_CAST(nodep, Concat)) {
            foreachValueRef(concatp->lhsp(), fn);
            foreachValueRef(concatp->rhsp(), fn);
        } else if (const AstNodeUniop* const extp = VN_CAST(nodep, Extend)) {
            foreachValueRef(extp->lhsp(), fn);
        } else if (const AstNodeUniop* const extsp = VN_CAST(nodep, ExtendS)) {
            foreachValueRef(extsp->lhsp(), fn);
        } else if (const AstReplicate* const repp = VN_CAST(nodep, Replicate)) {
            foreachValueRef(repp->srcp(), fn);
        } else if (const AstNodeStream* const streamp = VN_CAST(nodep, NodeStream)) {
            foreachValueRef(streamp->lhsp(), fn);
        }
    }
    // Reject a force of a port whose value comes through a construct whose high impedance the
    // forced ports' enables do not model, rather than give its reads a wrong enable
    void rejectUnmodeledForcePorts(const TristateNodeIndex& nodes) {
        // Variables whose value reaches a forced port, through the values of continuous
        // assignments and port connections, each with that port
        std::unordered_map<const AstVar*, const AstVar*> feedps;
        std::vector<const AstVar*> pendingps;
        const auto feeds = [&](const AstVar* varp, const AstVar* portp) {
            if (feedps.emplace(varp, portp).second) pendingps.push_back(varp);
        };
        std::unordered_map<const AstVar*, std::vector<const AstNodeAssign*>> writersp;
        nodes.foreach([&](const AstAssignW* assignp) {
            assignp->lhsp()->foreach(
                [&](const AstNodeVarRef* refp) { writersp[refp->varp()].push_back(assignp); });
        });
        std::unordered_map<const AstVar*, std::vector<const AstPin*>> connectionsp;
        nodes.foreach([&](const AstPin* pinp) {
            const AstVar* const portp = pinp->modVarp();
            if (!portp || !pinp->exprp()) return;
            connectionsp[portp].push_back(pinp);
        });
        nodes.foreach([&](const AstVar* varp) {
            if (varp->isIO() && varp->isForced()) feeds(varp, varp);
        });
        for (size_t i = 0; i < pendingps.size(); ++i) {
            const AstVar* const varp = pendingps[i];
            const AstVar* const portp = feedps[varp];
            const auto wit = writersp.find(varp);
            if (wit != writersp.end()) {
                for (const AstNodeAssign* const assignp : wit->second) {
                    foreachValueRef(assignp->rhsp(), [&](const AstNodeVarRef* refp) {
                        feeds(refp->varp(), portp);
                    });
                }
            }
            if (!varp->isIO() || (varp->isWritable() && !varp->isInout())) continue;
            const auto cit = connectionsp.find(varp);
            if (cit == connectionsp.end()) continue;
            for (const AstPin* const pinp : cit->second) {
                foreachValueRef(pinp->exprp(),
                                [&](const AstNodeVarRef* refp) { feeds(refp->varp(), portp); });
            }
        }
        // Nets an output of an instance drives
        std::unordered_set<const AstVar*> outDrivenps;
        nodes.foreach([&](const AstPin* pinp) {
            const AstVarRef* const refp = VN_CAST(pinp->exprp(), VarRef);
            if (refp && pinp->modVarp() && pinp->modVarp()->isWritable()
                && !pinp->modVarp()->isInout()) {
                outDrivenps.emplace(refp->varp());
            }
        });
        const auto zCapable = [&](const AstVar* varp) { return m_zCapableps.count(varp) != 0; };
        // Whether some instance leaves a port open, see connectOpenForcedPorts
        const auto isOpened = [&](const AstVar* varp) {
            const auto it = connectionsp.find(varp);
            return it != connectionsp.end()
                   && std::any_of(it->second.begin(), it->second.end(), [](const AstPin* pinp) {
                          const AstVarRef* const refp = VN_CAST(pinp->exprp(), VarRef);
                          return refp && VString::startsWith(refp->varp()->name(), "__Vopen__");
                      });
        };
        const auto reject = [&](const AstNode* nodep, const char* what, const AstVar* portp) {
            m_unmodeledForces.emplace_back(nodep, what, portp);
        };
        // Of a construct a force of an interface's port that was not supported before passes
        // through; others may build designs that never read what is not modeled
        const auto rejectNew = [&](const AstNode* nodep, const char* what, const AstVar* portp) {
            m_guardedForces.emplace_back(nodep, what, portp);
        };
        // Reject a variable select of a value from a port, which may be z, with an index without
        // side effects, in a position of nodep whose high impedance the value passes on
        std::function<void(const AstNode*, const AstVar*)> checkVarSel
            = [&](const AstNode* nodep, const AstVar* portp) {
                  if (const AstCond* const condp = VN_CAST(nodep, Cond)) {
                      checkVarSel(condp->thenp(), portp);
                      checkVarSel(condp->elsep(), portp);
                  } else if (const AstSel* const selp = VN_CAST(nodep, Sel)) {
                      if (!VN_IS(selp->lsbp(), Const) && selp->lsbp()->isPure()
                          && selp->fromp()->exists([&](const AstNodeVarRef* refp) {
                                 return refp->varp()->isIO() && zCapable(refp->varp());
                             })) {
                          reject(nodep, "through a variable select", portp);
                      } else {
                          checkVarSel(selp->fromp(), portp);
                      }
                  } else if (const AstConcat* const concatp = VN_CAST(nodep, Concat)) {
                      checkVarSel(concatp->lhsp(), portp);
                      checkVarSel(concatp->rhsp(), portp);
                  } else if (const AstNodeUniop* const uniopp = VN_CAST(nodep, Extend)) {
                      checkVarSel(uniopp->lhsp(), portp);
                  } else if (const AstNodeUniop* const extsp = VN_CAST(nodep, ExtendS)) {
                      checkVarSel(extsp->lhsp(), portp);
                  } else if (const AstReplicate* const repp = VN_CAST(nodep, Replicate)) {
                      checkVarSel(repp->srcp(), portp);
                  }
              };
        // An alias passes on no enable of the only driver of the nets it joins, which matters
        // when that driver's value may be z: from a port, or a constant with a z bit
        nodes.foreach([&](const AstAlias* aliasp) {
            const AstVar* portp = nullptr;
            std::vector<const AstNodeAssign*> driverps;
            aliasp->foreach([&](const AstNodeVarRef* refp) {
                const auto it = feedps.find(refp->varp());
                if (it != feedps.end()) portp = it->second;
                const auto wit = writersp.find(refp->varp());
                if (wit != writersp.end()) {
                    driverps.insert(driverps.end(), wit->second.begin(), wit->second.end());
                }
            });
            if (!portp || driverps.size() != 1) return;
            if (m_zForcedps.count(portp) && readsZCapable(driverps.front()->rhsp())) {
                reject(aliasp, "through an alias", portp);
            }
        });
        const std::unordered_set<const AstVar*>& liveForcedps = m_liveForcedps;
        // Variables a force through inout ports of interfaces joined to them reaches, each with
        // the connection joining it and the forced port; those a force of z reaches
        std::unordered_map<const AstVar*, std::pair<const AstPin*, const AstVar*>> joinedps;
        std::unordered_map<const AstVar*, const AstVar*> joinedZps;
        std::vector<std::pair<const AstVar*, const AstVar*>> joinPortps;
        for (const AstVar* const varp : liveForcedps) {
            const AuxAstVar* const auxp = m_varAux.tryGet(varp);
            if (varp->declDirection() == VDirection::INOUT && auxp && auxp->inIface) {
                joinPortps.emplace_back(varp, varp);
            }
        }
        // Seeded in source order, so the connection and port recorded for a variable do not vary
        std::stable_sort(
            joinPortps.begin(), joinPortps.end(), [](const auto& lhs, const auto& rhs) {
                return lhs.first->fileline()->operatorCompare(*rhs.first->fileline()) < 0;
            });
        while (!joinPortps.empty()) {
            const AstVar* const portp = joinPortps.back().first;
            const AstVar* const forcedp = joinPortps.back().second;
            joinPortps.pop_back();
            const auto it = connectionsp.find(portp);
            if (it == connectionsp.end()) continue;
            for (const AstPin* const pinp : it->second) {
                const AstVarRef* const refp = VN_CAST(pinp->exprp(), VarRef);
                if (!refp) continue;
                const bool newVar
                    = joinedps.emplace(refp->varp(), std::make_pair(pinp, forcedp)).second;
                // A force of z reaching a variable already reached carries on past it
                const bool newZ = m_zForcedps.count(forcedp)
                                  && joinedZps.emplace(refp->varp(), forcedp).second;
                if (!newVar && !newZ) continue;
                if (refp->varp()->declDirection() == VDirection::INOUT) {
                    joinPortps.emplace_back(refp->varp(), forcedp);
                }
            }
        }
        std::unordered_map<const AstVar*, const AstVar*> linkedZps;
        for (const IfaceInoutPin& pin : m_ifaceInoutPins) {
            // A force of an inout port with no force domain does not reach the outer port of a
            // relay, which matters if another driver gives that a value
            const AstVar* const portp = pin.m_pinp->modVarp();
            if (!m_ifaceDomainlessps.count(portp) || !liveForcedps.count(portp)) continue;
            if (m_ifaceNamedInline && !VN_IS(pin.m_modp, Iface)) {
                rejectNew(pin.m_pinp,
                          pin.joinedp() && m_unresolvedWriterps.count(portp) ? FORCE_HIER_DRIVEN
                                                                             : FORCE_NOT_PLAIN,
                          portp);
            } else if (!VN_IS(pin.m_modp, Iface)) {
                continue;
            } else if (m_unresolvedWriterps.count(portp)) {
                rejectNew(pin.m_pinp, FORCE_HIER_DRIVEN, portp);
            } else if (pin.m_pinp->exprp()->exists([&](const AstNodeVarRef* refp) {
                           return writersp.count(refp->varp()) != 0;
                       })) {
                rejectNew(pin.m_pinp, FORCE_NOT_PLAIN, portp);
            }
        }
        if (m_ifaceNamedInline) {
            // Nor has such a port left open an enable to hold a forced z
            for (const AstVar* const portp : m_ifaceDomainlessps) {
                if (liveForcedps.count(portp) && m_zForcedps.count(portp)
                    && !connectionsp.count(portp)) {
                    rejectNew(portp, "in some instance left unconnected with local drivers",
                              portp);
                }
            }
        }
        for (const std::vector<const AstVar*>& groupps : ifaceInoutGroups()) {
            // A release through a port with no force domain does not reach a force of the net
            // through another name of it
            const auto forcedIt
                = std::find_if(groupps.begin(), groupps.end(),
                               [&](const AstVar* varp) { return liveForcedps.count(varp) != 0; });
            if (forcedIt != groupps.end()) {
                for (const AstVar* const varp : groupps) {
                    const auto it = m_liveReleasedps.find(varp);
                    if (it == m_liveReleasedps.end() || !m_ifaceDomainlessps.count(varp)
                        || liveForcedps.count(varp)) {
                        continue;
                    }
                    rejectNew(it->second, FORCE_RELEASED_ELSEWHERE, *forcedIt);
                }
            }
            // A force of z reaches all of a group; from an interface's port it is paired only
            // with the enables of plain nets
            const AstVar* zForcedp = nullptr;
            bool named = false;
            for (const AstVar* const varp : groupps) {
                if (!zForcedp && liveForcedps.count(varp) && m_zForcedps.count(varp)) {
                    zForcedp = varp;
                }
                named |= m_ifaceNamedps.count(varp) || m_ifaceXrefZps.count(varp);
                // A net of an interface the inout port of another connects shares its enable
                if (m_ifaceNamedNetps.count(varp) && !varp->isWiredNet() && !varp->isPulldown()
                    && !varp->isPullup() && !m_unresolvedWriterps.count(varp)) {
                    m_forceStrengthSourceps.emplace(varp);
                }
            }
            if (m_ifaceNamedInline) {
                for (const AstVar* const varp : groupps) {
                    if (m_ifaceNamedNetps.count(varp) && m_unresolvedWriterps.count(varp)) {
                        rejectNew(varp, "into a net a hierarchical reference also drives", varp);
                    }
                }
            }
            if (!zForcedp || !named) continue;
            for (const AstVar* const varp : groupps) linkedZps.emplace(varp, zForcedp);
        }
        for (const IfaceInoutPin& pin : m_ifaceInoutPins) {
            const auto it = linkedZps.find(pin.m_pinp->modVarp());
            if (it == linkedZps.end() || !VN_IS(pin.m_modp, Iface)) continue;
            const AstVar* const netp = pin.joinedp();
            if (!netp) {
                rejectNew(pin.m_pinp, FORCE_NOT_PLAIN, it->second);
            } else if ((m_ifaceNamedInline || m_ifaceNamedConstZ)
                       && (m_unresolvedWriterps.count(it->first)
                           || m_unresolvedWriterps.count(netp))) {
                rejectNew(pin.m_pinp, FORCE_HIER_DRIVEN, it->second);
            }
        }
        // A forced net of an interface whose value a force of an interface's port takes passes on
        // its enable
        nodes.foreach([&](AstAssignForce* forcep) {
            const AstNodeVarRef* const targetp = forceTargetRefp(forcep->lhsp());
            if (!targetp || !m_varAux(targetp->varp()).inIface
                || targetp->varp()->declDirection() != VDirection::INOUT) {
                return;
            }
            const AstNodeVarRef* const refp = forceRhsRefp(forcep->rhsp());
            if (!refp || !m_varAux(refp->varp()).inIface) return;
            const AstVar* const varp = refp->varp();
            if (varp->isNet() && !varp->isIO() && liveForcedps.count(varp) && !varp->isWiredNet()
                && !varp->isPulldown() && !varp->isPullup()) {
                m_forceStrengthSourceps.emplace(varp);
            }
        });
        // A forced inout port collapses with the net it connects, and through interface inout
        // ports joined to it with the nets those connect; an operator driving such a net gives a
        // value whose enable a force of z is not paired with
        const auto rejectBitwise = [&](const AstVar* netp, const AstVar* forcedp, bool joined) {
            const auto wit = writersp.find(netp);
            if (wit == writersp.end()) return;
            for (const AstNodeAssign* const assignp : wit->second) {
                const AstNode* const rhsp = assignp->rhsp();
                if ((VN_IS(rhsp, And) || VN_IS(rhsp, Or) || VN_IS(rhsp, Xor))
                    && rhsp->exists(
                        [&](const AstNodeVarRef* refp) { return zCapable(refp->varp()); })) {
                    if (joined) {
                        rejectNew(rhsp, "through a bitwise operator", forcedp);
                    } else {
                        reject(rhsp, "through a bitwise operator", forcedp);
                    }
                }
            }
        };
        for (const auto& pair : connectionsp) {
            const AstVar* const portp = pair.first;
            if (!liveForcedps.count(portp) || !m_zForcedps.count(portp)
                || portp->declDirection() != VDirection::INOUT) {
                continue;
            }
            for (const AstPin* const pinp : pair.second) {
                if (const AstVarRef* const connRefp = VN_CAST(pinp->exprp(), VarRef)) {
                    rejectBitwise(connRefp->varp(), portp, false);
                }
            }
        }
        for (const auto& pair : joinedZps) rejectBitwise(pair.first, pair.second, true);
        // An interface net feeding a forced input port, fed from an inout port, through the inout
        // port it connects resolves its drivers where the enable of a force of z is not paired
        std::unordered_set<const AstVar*> ifaceNetps;
        nodes.foreach([&](const AstIface* ifacep) {
            ifacep->foreach([&](const AstVar* varp) {
                if (varp->isNet()) ifaceNetps.emplace(varp);
            });
        });
        for (const auto& pair : feedps) {
            if (ifaceNetps.count(pair.first) && liveForcedps.count(pair.second)
                && m_zForcedps.count(pair.second) && m_remoteInputps.count(pair.second)
                && zCapable(pair.first)) {
                reject(pair.first, "through an interface net", pair.second);
            }
        }
        // A select with a side effect in its index of an inout port a force that may run
        // targets: forming the read's enable evaluates the index again, so the side effect runs
        // twice per evaluation, where IEEE 1800-2023 10.3.2 evaluates the select once
        nodes.foreach([&](const AstSel* selp) {
            const AstNodeVarRef* const refp = VN_CAST(selp->fromp(), NodeVarRef);
            if (refp && refp->access().isReadOnly() && refp->varp()->isInout()
                && !selp->lsbp()->isPure()) {
                if (liveForcedps.count(refp->varp())) {
                    reject(selp, "through a select with a side effect", refp->varp());
                } else {
                    // Of an inout port a force through an interface inout port joined to it
                    // reaches
                    const auto it = joinedps.find(refp->varp());
                    if (it != joinedps.end()) {
                        rejectNew(selp, "through a select with a side effect", it->second.second);
                    }
                }
            }
        });
        // A port a select with a side effect keeps off force domains, through a connection of
        // one of its instances, is lowered as without them, which misses the drive state of
        // instances of one module connected to different bits of a net
        for (const AstVar* const portp : m_sideBlockedps) {
            if (liveForcedps.count(portp)) {
                reject(portp, "in some instance through a select with a side effect", portp);
            }
        }
        // A net of the module of a forced port, driven from it there and also through a
        // hierarchical reference: the hierarchical writer's contribution is not resolved with
        // the force's enable
        for (const auto& pair : writersp) {
            const AstVar* const varp = pair.first;
            if (varp->isIO() || !varp->isNet()) continue;
            bool xrefWritten = false;
            const AstVar* forcedp = nullptr;
            const AstNodeAssign* localp = nullptr;
            for (const AstNodeAssign* const assignp : pair.second) {
                if (assignp->lhsp()->exists([](const AstVarXRef*) { return true; })) {
                    xrefWritten = true;
                    continue;
                }
                foreachValueRef(assignp->rhsp(), [&](const AstNodeVarRef* refp) {
                    if (!forcedp && refp->varp()->isIO() && liveForcedps.count(refp->varp())) {
                        forcedp = refp->varp();
                        localp = assignp;
                    }
                });
            }
            if (xrefWritten && forcedp && (zCapable(forcedp) || m_zForcedps.count(forcedp))) {
                reject(localp, "into a net a hierarchical reference also drives", forcedp);
            }
        }
        // A forced inout port connected to a net only an output of another instance drives:
        // its release does not drive the net again, except from an interface's port
        for (const auto& pair : connectionsp) {
            const AstVar* const portp = pair.first;
            if (!liveForcedps.count(portp) || portp->declDirection() != VDirection::INOUT) {
                continue;
            }
            for (const AstPin* const pinp : pair.second) {
                const AstVarRef* const refp = VN_CAST(pinp->exprp(), VarRef);
                if (refp && outDrivenps.count(refp->varp()) && !writersp.count(refp->varp())
                    && zCapable(refp->varp())) {
                    if (m_ifaceNamedps.count(portp) && !m_ifaceDomainlessps.count(portp)) {
                        m_ifaceGuard = true;
                        m_ifaceScopeSeedps.push_back(portp);
                        continue;
                    }
                    reject(pinp, "into a net an output drives", portp);
                }
            }
        }
        // So does a force through interface inout ports joined to such a net, whatever its value
        for (const auto& pair : joinedps) {
            if (outDrivenps.count(pair.first) && !writersp.count(pair.first)
                && (!m_ifaceNamedps.count(pair.second.second)
                    || m_ifaceDomainlessps.count(pair.second.second))) {
                rejectNew(pair.second.first, "into a net an output drives", pair.second.second);
            }
        }
        // A forced net driving a net that a driver of another strength also drives: the force's
        // value is not resolved with that driver
        const auto strengthsOf = [this](const AstNodeAssign* assignp) {
            const AstAssignW* const assignwp = VN_AS(assignp, AssignW);
            return std::make_pair(getStrength(assignwp, false), getStrength(assignwp, true));
        };
        for (const auto& pair : writersp) {
            if (pair.second.size() < 2) continue;
            const bool ifaceStrength
                = ifaceNetps.count(pair.first) && isStrengthGroupNet(pair.first);
            const auto firstStrengths = strengthsOf(pair.second.front());
            const bool differ = std::any_of(
                pair.second.begin(), pair.second.end(), [&](const AstNodeAssign* assignp) {
                    const auto strengths = strengthsOf(assignp);
                    return strengths.first != firstStrengths.first
                           || strengths.second != firstStrengths.second;
                });
            if (!differ) continue;
            for (const AstNodeAssign* const assignp : pair.second) {
                const bool rhsDrivesZ = drivesZ(assignp->rhsp());
                if (const AstBufIf1* const bufp = VN_CAST(assignp->rhsp(), BufIf1)) {
                    foreachValueRef(bufp->rhsp(), [&](const AstNodeVarRef* refp) {
                        const auto it = linkedZps.find(refp->varp());
                        if (it == linkedZps.end()) return;
                        rejectNew(assignp, FORCE_INTO_STRENGTHS, it->second);
                    });
                }
                foreachValueRef(assignp->rhsp(), [&](const AstNodeVarRef* refp) {
                    // Only a force or a drive with a z lets a weaker driver win
                    const AstVar* const varp = refp->varp();
                    if (!varp->isNet()) return;
                    if (liveForcedps.count(varp)
                        && (zCapable(varp) || m_anyZForcedps.count(varp) || isOpened(varp))) {
                        m_ifaceGuard = true;
                        m_ifaceScopeSeedps.push_back(varp);
                        m_ifaceScopeSeedps.push_back(pair.first);
                    }
                    // An interface strength group resolves the value and enable of a net a
                    // force names, read by a driver already resolved with its enable; a force
                    // of z through a joined inout port is not resolved
                    const bool ifaceSource = rhsDrivesZ && assignp->rhsp()->isPure()
                                             && ifaceStrength && ifaceNetps.count(varp)
                                             && !varp->isIO() && !varp->isWiredNet()
                                             && !varp->isPulldown() && !varp->isPullup();
                    if (joinedZps.count(varp)
                        || (linkedZps.count(varp)
                            && (!varp->isIO() || pair.first->isWiredNet()))) {
                        rejectNew(assignp, FORCE_INTO_STRENGTHS, varp);
                        return;
                    }
                    if (!liveForcedps.count(varp)) return;
                    if (!zCapable(varp) && !m_zForcedps.count(varp)) return;
                    if (ifaceSource) {
                        m_forceStrengthSourceps.emplace(varp);
                        return;
                    }
                    reject(assignp, FORCE_INTO_STRENGTHS, varp);
                });
            }
        }
        for (const auto& pair : writersp) {
            const auto it = feedps.find(pair.first);
            if (it == feedps.end()) continue;
            if (pair.first->isWiredNet() && !pair.first->isIO() && m_zForcedps.count(it->second)
                && std::any_of(pair.second.begin(), pair.second.end(),
                               [&](const AstNodeAssign* assignp) {
                                   return readsZCapable(assignp->rhsp());
                               })) {
                reject(pair.first, "through a wired net", it->second);
            }
            // A force that may run with a value that is not a constant
            if (!liveForcedps.count(it->second) || !m_varForcedps.count(it->second)) continue;
            for (const AstNodeAssign* const assignp : pair.second) {
                checkVarSel(assignp->rhsp(), it->second);
            }
        }
    }
    // Drive the enable of a net that nodep, its only driver, drives through a hierarchical
    // reference, with the enable of nodep's value
    void visitXrefWriterEn(AstNodeAssign* nodep) {
        const AstVarXRef* const xrefp = VN_CAST(nodep->lhsp(), VarXRef);
        if (!VN_IS(nodep, AssignW) || !xrefp) return;
        AstVar* const enVarp = m_varAux(xrefp->varp()).xrefWriterEnVarp;
        if (!enVarp) return;
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* enp;
        if (AstNodeExpr* const rhsEnp = VN_AS(nodep->rhsp()->user1p(), NodeExpr)) {
            enp = rhsEnp->cloneTreePure(false);
        } else if (followableEn(nodep->rhsp())) {
            VL_RESTORER(m_inDriverEn);
            VL_RESTORER(m_inScopeWriterEn);
            m_inDriverEn = true;
            m_inScopeWriterEn = inIfaceScope(xrefp->varp());
            AstNodeExpr* const clonep = nodep->rhsp()->cloneTreePure(false);
            enp = getEnExprBasedOnOriginalp(clonep);
            VL_DO_DANGLING(clonep->deleteTree(), clonep);
        } else {
            // An operator's result is never z (IEEE 1800-2023 11.4)
            enp = nodep->rhsp()->width() == xrefp->varp()->width()
                      ? newClaimedEnp(nodep->rhsp())
                      : newAllZerosOrOnes(xrefp->varp(), true);
        }
        AstAssignW* const newp = new AstAssignW{
            flp, newVarXRef(flp, enVarp, xrefp->dotted(), VAccess::WRITE, xrefp->inlinedDots()),
            enp};
        newp->user2Or(U2_NONGRAPH);
        m_modp->addStmtsp(new AstAlways{newp});
    }
    // Record an output port that nodep, its only driver, assigns the value of a port read with
    // its connection's enable, or of a port of another instance: the output carries the drive
    // state of that connection
    void recordForwardedOutput(AstNodeAssign* nodep) {
        const AstAssignW* const assignp = VN_CAST(nodep, AssignW);
        const AstVarRef* const lhsRefp = VN_CAST(nodep->lhsp(), VarRef);
        AstNodeVarRef* const rhsRefp = VN_CAST(nodep->rhsp(), NodeVarRef);
        if (!assignp || !lhsRefp || !rhsRefp) return;
        AstVar* const outVarp = lhsRefp->varp();
        AstVar* const srcVarp = rhsRefp->varp();
        AstVarXRef* const xrefp = VN_CAST(rhsRefp, VarXRef);
        // The parent reads the enable through the same path: one found by searching upward
        // from here is found from there too, one into an instance here is not
        if (xrefp && !xrefp->upward()) return;
        const bool srcReadsEn = xrefp ? srcVarp->isIO()
                                            && (!srcVarp->declDirection().isWritable()
                                                || srcVarp->declDirection() == VDirection::INOUT)
                                      : readsConnectionEn(rhsRefp);
        if (!outVarp->isIO() || outVarp->declDirection() != VDirection::OUTPUT
            || m_tgraph.isTristate(outVarp) || !srcReadsEn || srcVarp->isForced()
            || outVarp->isForced() || outVarp->width() != srcVarp->width()
            || assignp->strengthSpecp() || assignp->timingControlp()) {
            return;
        }
        if (!outVarp->dtypep()->skipRefp()->isIntegralOrPacked()) return;
        // A two-state port never passes a z on
        if (!srcVarp->dtypep()->skipRefp()->isFourstate()) return;
        const std::vector<AstAssignW*>* const driverps = netDrivers(outVarp);
        if (!driverps || driverps->size() != 1) return;
        if (xrefp) {
            m_forwardedXrefOutps.emplace(outVarp, xrefp);
        } else {
            m_forwardedOutps.emplace(outVarp, srcVarp);
        }
    }
    // Enable of the value of nodep, a continuous assignment to a tristate net, whose value
    // reads no tristate variable here but may carry a z from another module: through a port or
    // a hierarchical reference, or a net of this module assigned one (newDrivenNetEnp), also
    // under operators passing it on; nullptr if always driven
    AstNodeExpr* newDriverValueEnp(AstNodeAssign* nodep) {
        const AstVarRef* const lhsRefp = VN_CAST(nodep->lhsp(), VarRef);
        AstNodeExpr* const rhsp = nodep->rhsp();
        // Else under operators passing a z on, from the enables of their operands
        const bool viaOperators = !followableEn(rhsp);
        if (!VN_IS(nodep, AssignW) || !lhsRefp || !m_tgraph.isTristate(lhsRefp->varp())
            || (viaOperators && !followableDriverEn(rhsp))) {
            return nullptr;
        }
        VL_RESTORER(m_inDriverEn);
        m_inDriverEn = true;
        AstNodeExpr* const clonep = rhsp->cloneTreePure(false);
        AstNodeExpr* const enp
            = viaOperators ? newDriverEnp(clonep) : getEnExprBasedOnOriginalp(clonep);
        VL_DO_DANGLING(clonep->deleteTree(), clonep);
        const AstConst* const constp = VN_CAST(enp, Const);
        if (constp && constp->num().isEqAllOnes()) {
            VL_DO_DANGLING(enp->deleteTree(), enp);
            return nullptr;
        }
        return enp;
    }
    AstNodeExpr* getEnExprBasedOnOriginalp(AstNodeExpr* const nodep) {
        if (AstVarRef* const varrefp = VN_CAST(nodep, VarRef)) {
            AstVar* const varp = varrefp->varp();
            // A variable, or an assigned net, that is not tristate, nor a port or connected to a
            // cell's port that may carry a z, is always driven, unless its driver carries a z
            // from another module. (Its __en would never be assigned, which is right only for an
            // undriven net.)
            const AuxAstVar& aux = m_varAux(varp);
            // A net written through a hierarchical reference has the enable that writer drives
            if (aux.xrefWriterEnVarp) {
                return new AstVarRef{varrefp->fileline(), aux.xrefWriterEnVarp, VAccess::READ};
            }
            // A forced port of this module, as its force domain drives it
            if (varp->isIO() && aux.forcedPortEnVarp) {
                return newPulledEnp(
                    varp, new AstVarRef{varrefp->fileline(), aux.forcedPortEnVarp, VAccess::READ});
            }
            // So is an unconnected input its module drives, see drivenInside
            if ((!varp->isIO() || aux.drivenInside) && !aux.cellOutput
                && !m_tgraph.isTristate(varp)) {
                if ((aux.assigned || aliasDriven(varp)) && varp->isNet()) {
                    if (AstNodeExpr* const enp = newDrivenNetEnp(varp)) return enp;
                }
                if (aux.assigned || !varp->isNet()) return newClaimedEnp(varrefp);
                // A net driven on some bits only by constant selects: z on the others. Like a
                // whole assignment, a select's driver counts even if its value may be z, e.g. of
                // an undriven net
                if (aux.selBitCount) {
                    V3Number num{nodep, nodep->width(), 0};
                    for (size_t i = 0; i < aux.selBits.size(); ++i) {
                        if (aux.selBits[i]) num.setBit(static_cast<int>(i), 1);
                    }
                    return new AstConst{nodep->fileline(), num};
                }
            }
            // In a driver's value, a port with no drivers here has only its connection's enable
            if (m_inDriverEn && varp->isIO() && !m_tgraph.isTristate(varp)
                && readsConnectionEn(varrefp)) {
                return newReadEnp(varrefp, newAllZerosOrOnes(varrefp, false));
            }
            return newForcedReadEnp(varrefp, newReadEnp(varrefp, newEnVarRefp(varrefp)));
        } else if (AstVarXRef* const xrefp = VN_CAST(nodep, VarXRef)) {
            AstVar* const varp = xrefp->varp();
            // Match the local two-state value for non-tristate variables. A read
            // can reach a module whose graph has not yet established the variable's state.
            if (!varp->isNet() && !varp->isIO()) {
                if (!(varp->user2() & U2_GRAPHING)) {
                    m_varAux(varp).caseEnBeforeGraph = true;
                } else if (!isTristateVar(varp) && !m_tgraph.isTristate(varp)) {
                    return newAllZerosOrOnes(xrefp, true);
                }
            }
            // A port of another instance reads the resolved enable of its connection
            const AuxAstVar& aux = m_varAux(varp);
            if (aux.xrefWriterEnVarp) {
                return newVarXRef(xrefp->fileline(), aux.xrefWriterEnVarp, xrefp->dotted(),
                                  VAccess::READ, xrefp->inlinedDots());
            }
            if (aux.xrefReadEnVarp) {
                return newVarXRef(xrefp->fileline(), aux.xrefReadEnVarp, xrefp->dotted(),
                                  VAccess::READ, xrefp->inlinedDots());
            }
            if (aux.forcedPortEnVarp) {
                return newPulledEnp(varp, newVarXRef(xrefp->fileline(), aux.forcedPortEnVarp,
                                                     xrefp->dotted(), VAccess::READ,
                                                     xrefp->inlinedDots()));
            }
            if (aux.renVarp && !aux.resolvedEnVarp && !varp->isForced()
                && !varp->resolveWrittenInput()) {
                return newPulledEnp(varp,
                                    newVarXRef(xrefp->fileline(), aux.renVarp, xrefp->dotted(),
                                               VAccess::READ, xrefp->inlinedDots()));
            }
            // An inout port of another instance with no force domain, or an input its module
            // drives, is driven as its connection is, or by its module, whose enable a force of
            // the port forces
            if (aux.renVarp && !aux.resolvedEnVarp && drivenByModule(varp)) {
                AstVar* const enVarp = getCreateForceEnVarp(varp);
                return newPulledEnp(
                    varp, new AstOr{xrefp->fileline(),
                                    newVarXRef(xrefp->fileline(), aux.renVarp, xrefp->dotted(),
                                               VAccess::READ, xrefp->inlinedDots()),
                                    newVarXRef(xrefp->fileline(), enVarp, xrefp->dotted(),
                                               VAccess::READ, xrefp->inlinedDots())});
            }
            AstVar* const enVarp = getCreateForceEnVarp(varp);
            return newForcedReadEnp(
                xrefp, newReadEnp(xrefp, newVarXRef(xrefp->fileline(), enVarp, xrefp->dotted(),
                                                    VAccess::READ, xrefp->inlinedDots())));
        } else if (AstConst* const constp = VN_CAST(nodep, Const)) {
            return getNonZConstp(constp);
        } else if (AstExtend* const extendp = VN_CAST(nodep, Extend)) {
            // Extend inserts 0 at the beginning. 0 in __en variable means that this bit equals z,
            // so in order to preserve the value of the original AstExtend node we should insert 1
            // instead of 0. To extend __en expression we have to negate its lhsp() and then negate
            // whole extend.

            // Unlink lhsp before copying to save unnecessary copy of lhsp
            AstNodeExpr* const lhsp = extendp->lhsp()->unlinkFrBack();
            AstExtend* const enExtendp = extendp->cloneTree(false);
            extendp->lhsp(lhsp);
            AstNodeExpr* const enLhsp = getEnExprBasedOnOriginalp(lhsp);
            enExtendp->lhsp(new AstNot{enLhsp->fileline(), enLhsp});
            return new AstNot{enExtendp->fileline(), enExtendp};
        } else if (AstSel* const selp = VN_CAST(nodep, Sel)) {
            AstNodeExpr* const fromp = selp->fromp()->unlinkFrBack();
            AstSel* const enSelp = selp->cloneTree(false);
            selp->fromp(fromp);
            AstNodeExpr* enFromp = getEnExprBasedOnOriginalp(fromp);
            // A bit selected out of range reads x, which is driven, see visit(AstSel)
            if (VN_IS(selp->lsbp(), Const)) {
                enSelp->fromp(enFromp);
                return enSelp;
            }
            enFromp = new AstNot{enFromp->fileline(), enFromp};
            enFromp->dtypeSetBitSized(fromp->width(), VSigning::UNSIGNED);
            enSelp->fromp(enFromp);
            AstNot* const enp = new AstNot{enSelp->fileline(), enSelp};
            enp->dtypeSetBitSized(enSelp->width(), VSigning::UNSIGNED);
            return enp;
        } else if (AstExtendS* const extendp = VN_CAST(nodep, ExtendS)) {
            // ExtendS copies the sign bit, so extend its enable likewise
            AstNodeExpr* const lhsp = extendp->lhsp()->unlinkFrBack();
            AstExtendS* const enExtendp = extendp->cloneTree(false);
            extendp->lhsp(lhsp);
            enExtendp->lhsp(getEnExprBasedOnOriginalp(lhsp));
            return enExtendp;
        } else {
            // Other expressions can only be z through a variable they read that may be z, e.g.
            // '^a' or '{a, a}' with a driven, non-tristate 'a' is never z, so is fully enabled.
            if (nodep->exists([this](const AstNodeVarRef* refp) { return mayBeZ(refp); })) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported tristate construct: " << nodep->prettyTypeNameQ()
                                                                 << " in function " << __func__);
            }
            return newClaimedEnp(nodep);
        }
    }
    AstVar* getCreateOutVarp(AstVar* invarp, bool isTop) {
        // Return the master __out for the specified input variable
        if (!m_varAux(invarp).outVarp) {
            AstVar* const newp
                = new AstVar{invarp->fileline(), isTop ? VVarType::VAR : VVarType::MODULETEMP,
                             invarp->name() + "__out", invarp};
            // Inherited VDirection::OUTPUT
            UINFO(9, "       newout " << newp);
            modAddStmtp(invarp, newp);
            m_varAux(invarp).outVarp = newp;  // find outvar given invarp
        }
        return m_varAux(invarp).outVarp;
    }
    AstVar* getCreateUnconnVarp(AstNode* fromp, AstNodeDType* dtypep,
                                VVarType varType = VVarType::MODULETEMP,
                                const char* namep = "__Vtriunconn") {
        AstVar* const newp
            = new AstVar{fromp->fileline(), varType, namep + cvtToStr(m_unique++), dtypep};
        UINFO(9, "       newunc " << newp);
        modAddStmtp(newp, newp);
        return newp;
    }

    LhsProjection newLhsProjection(AstNodeExpr* lhsp, AstNodeVarRef* targetp, AstNodeExpr* enp) {
        // LHS concatenations are split before V3Tristate. Clone the remaining LHS expression so
        // the data and enable assignments update the same footprint.
        AstNodeExpr* const newLhsp = lhsp->cloneTreePure(false);
        // user1p carries pass-local enable ownership, not semantic AST state. Sharing those
        // pointers with the projected LHS would leave the clone referring to enable nodes owned
        // by the original assignment.
        newLhsp->foreach([](AstNode* nodep) { nodep->user1p(nullptr); });
        AstNodeVarRef* const newVarrefp = targetp->clonep();
        UASSERT_OBJ(newVarrefp, targetp, "Procedural tristate LHS clone lost variable reference");
        return LhsProjection{newLhsp, newVarrefp, enp};
    }

    void mapInsertLhsVarRef(AstNodeVarRef* nodep) {
        UINFO(9, "    mapInsertLhsVarRef " << nodep);
        AstVar* const keyp = nodep->varp();
        const auto pair = m_lhsmap.emplace(keyp, nullptr);
        if (pair.second) pair.first->second = new RefStrengthVec;
        AstNodeExpr* enLhsp = nullptr;
        AstNodeVarRef* enVarrefp = nullptr;
        AstNodeExpr* enRhsp = nullptr;
        const auto enIt = m_assignEnps.find(m_assignp);
        // Struct and union resolver expressions require member-wise lowering. Keep their
        // established per-assignment path until procedural coalescing provides that
        // representation.
        const bool canCombineProcedural = !VN_IS(keyp->dtypep()->skipRefp(), NodeUOrStructDType);
        const AstNodeProcedure* const procedurep
            = enIt != m_assignEnps.end() && canCombineProcedural ? m_procedurep : nullptr;
        if (procedurep) {
            LhsProjection projection
                = newLhsProjection(m_assignp->lhsp(), nodep, enIt->second->cloneTreePure(false));
            enLhsp = projection.m_lhsp;
            enVarrefp = projection.m_varrefp;
            enRhsp = projection.m_enp;
        }
        pair.first->second->push_back(RefStrength{nodep, m_assignp, procedurep, enLhsp, enVarrefp,
                                                  enRhsp, m_currentStrength, m_currentDelayp});
        if (m_currentStrength0 != m_currentStrength1) {
            pair.first->second->back().m_strength0 = m_currentStrength0;
            pair.first->second->back().m_strength1 = m_currentStrength1;
        }
    }

    AstDelay* newEnableDelay(AstDelay* delayp, AstNodeExpr* datap) {
        // Return the delay for the enable of a driver with data 'datap' and delay 'delayp'
        AstDelay* const newp = delayp->cloneTree(false);
        if (!newp->fallDelay()) return newp;
        // IEEE 1800-2023 28.16: Enabling the driver takes the fall delay if it drives 0, else
        // the rise delay. Disabling it takes the lesser delay. Disabling makes the enable 0, so
        // selects the fall delay of the enable assignment, which is set to the lesser delay.
        FileLine* const fl = delayp->fileline();
        AstNodeExpr* risep = newp->lhsp()->unlinkFrBack();
        AstNodeExpr* fallp = newp->fallDelay()->unlinkFrBack();
        if (!risep->isDouble() && fallp->isDouble()) risep = new AstIToRD{fl, risep};
        if (risep->isDouble() && !fallp->isDouble()) fallp = new AstIToRD{fl, fallp};
        AstNodeExpr* const riseGtp
            = risep->isDouble()
                  ? static_cast<AstNodeExpr*>(
                        new AstGtD{fl, risep->cloneTreePure(false), fallp->cloneTreePure(false)})
                  : new AstGt{fl, risep->cloneTreePure(false), fallp->cloneTreePure(false)};
        newp->fallDelay(
            new AstCond{fl, riseGtp, fallp->cloneTreePure(false), risep->cloneTreePure(false)});
        AstNodeExpr* const zerop = new AstConst{fl, AstConst::WidthedValue{}, datap->width(), 0};
        newp->lhsp(
            new AstCond{fl, new AstEq{fl, zerop, datap->cloneTreePure(false)}, fallp, risep});
        return newp;
    }
    AstNodeExpr* newEnableDeposit(AstSel* selp, AstNodeExpr* enp) {
        // Form a "deposit" instruction for given enable, using existing select as a template.
        // Would be nicer if we made this a new AST type
        AstNodeExpr* const newp = new AstShiftL{
            selp->fileline(), new AstExtend{selp->fileline(), enp, selp->fromp()->width()},
            selp->lsbp()->cloneTreePure(false), selp->fromp()->width()};
        return newp;
    }

    // Record the strength of a pull of varp; the weakest of its pulls is used for all of them,
    // also for bits pulled with different strengths
    void notePullStrength(AstVar* varp, VStrength strength) {
        AuxAstVar& aux = m_varAux(varp);
        if (strength < aux.pullStrength) aux.pullStrength = strength;
    }

    void setPullDirection(AstVar* varp, AstPull* pullp) {
        const AstPull* const oldpullp = m_varAux(varp).pullp;
        if (!oldpullp) {
            m_varAux(varp).pullp = pullp;  // save off to indicate the pull direction
        } else {
            if (oldpullp->direction() != pullp->direction()) {
                pullp->v3warn(E_UNSUPPORTED, "Unsupported: Conflicting pull directions.\n"
                                                 << pullp->warnContextPrimary() << '\n'
                                                 << oldpullp->warnOther()
                                                 << "... Location of conflicting pull.\n"
                                                 << oldpullp->warnContextSecondary());
            }
        }
    }

    static bool constSelPosition(const AstSel* selp, int64_t& pos) {
        // Set 'pos' to the exact constant position of 'selp'; false if it is unknown or so far
        // outside any variable that no bit is selected
        const V3Number& num = VN_AS(selp->lsbp(), Const)->num();
        if (num.isFourState()) return false;
        if (num.isSigned() && num.isNegative()) {
            V3Number magnitude{num};
            magnitude.opNegate(num);
            if (!magnitude.fitsInUInt()) return false;
            pos = -static_cast<int64_t>(magnitude.toUInt());
            return true;
        }
        if (num.mostSetBitP1() >= VL_IDATASIZE) return false;
        pos = num.toUInt();
        return true;
    }
    void setBitPullDirection(AstVar* varp, int64_t bitIndex, int direction) {
        // Set pull direction for a specific bit of a bus.
        // direction: 1 = pullup, 0 = pulldown
        // A selection partly outside the bus has no bits there to pull
        if (bitIndex < 0 || bitIndex >= varp->width()) return;
        auto& bitPulls = m_varAux(varp).bitPulls;
        auto it = bitPulls.find(bitIndex);
        if (it != bitPulls.end() && it->second != direction) {
            varp->v3warn(E_UNSUPPORTED, "Conflicting pullup/pulldown direction on bit "
                                            << bitIndex << " of " << varp->prettyNameQ());
        }
        bitPulls[bitIndex] = direction;
    }

    void propagatePulls(AstNodeExpr* const targetp, const AuxAstVar& source,
                        const int sourceOffset = 0) {
        if (!source.pullp && source.bitPulls.empty()) return;
        if (const AstNodeStream* const streamp = VN_CAST(targetp, NodeStream)) {
            if (VN_IS(streamp, StreamR)) {
                propagatePulls(streamp->lhsp(), source, sourceOffset);
            } else {
                const int width = streamp->width();
                const int slice
                    = std::min<uint32_t>(VN_AS(streamp->rhsp(), Const)->toUInt(), width);
                // Bit of the target taking each bit of the stream: the target packs, slicing
                // from its right, into the stream (IEEE 1800-2023 11.4.14.2, 11.4.14.3)
                std::vector<int> targetBits(width);
                for (int bit = 0; bit < width; ++bit) {
                    const int start = (bit / slice) * slice;
                    const int bits = std::min(slice, width - start);
                    targetBits[width - start - bits + (bit - start)] = bit;
                }
                AuxAstVar reordered;
                reordered.pullp = source.pullp;
                reordered.pullStrength = source.pullStrength;
                for (auto it = source.bitPulls.lower_bound(sourceOffset);
                     it != source.bitPulls.end() && it->first < sourceOffset + width; ++it) {
                    reordered.bitPulls.emplace(targetBits[it->first - sourceOffset], it->second);
                }
                propagatePulls(streamp->lhsp(), reordered);
            }
            return;
        }
        if (const AstConcat* const concatp = VN_CAST(targetp, Concat)) {
            // The right operand maps to the lower bits of the original port.
            propagatePulls(concatp->rhsp(), source, sourceOffset);
            propagatePulls(concatp->lhsp(), source, sourceOffset + concatp->rhsp()->width());
            return;
        }
        AstNodeExpr* basep = targetp;
        int64_t offset = 0;
        while (const AstSel* const selp = VN_CAST(basep, Sel)) {
            // V3Width normalizes packed indices to zero-based bit offsets and requires
            // constant selection indices on output/inout connections. A position outside the
            // variable connects no bits there to pull.
            int64_t pos = 0;
            if (!constSelPosition(selp, pos)) return;
            offset += pos;
            basep = selp->fromp();
        }
        if (VN_IS(basep, ArraySel) || VN_IS(basep, Replicate) || VN_IS(basep, SliceSel)
            || VN_IS(basep, StructSel) || VN_IS(basep, VarXRef)) {
            basep->v3warn(E_UNSUPPORTED, "Unsupported: Pull propagation through port connection: "
                                             << basep->prettyTypeNameQ() << ".");
            basep->user2Or(U2_PULL_UNSUPPORTED);
            return;
        }
        AstVarRef* const refp = VN_AS(basep, VarRef);
        const int bits = targetp->width();
        notePullStrength(refp->varp(), source.pullStrength);
        if (AstPull* const pullp = source.pullp) {
            if (basep == targetp) {
                setPullDirection(refp->varp(), pullp);
            } else {
                for (int64_t i = 0; i < bits; ++i) {
                    setBitPullDirection(refp->varp(), offset + i, pullp->direction());
                }
            }
        }
        for (auto it = source.bitPulls.lower_bound(sourceOffset);
             it != source.bitPulls.end() && it->first < sourceOffset + bits; ++it) {
            setBitPullDirection(refp->varp(), offset + it->first - sourceOffset, it->second);
        }
    }

    AstConst* createPerBitPullConst(AstVar* const varp) {
        // Create a constant with per-bit pull values.
        // Bits without explicit pull retain the whole-variable pull direction.
        // V3Number::setBit silently no-ops if bitIndex exceeds the variable width.
        const auto& bitPulls = m_varAux(varp).bitPulls;
        const AstPull* const pullp = m_varAux(varp).pullp;
        V3Number num{varp, varp->width(), 0};
        if (pullp && pullp->direction() == 1) num.setAllBits1();
        for (const auto& pair : bitPulls) {
            num.setBit(pair.first, pair.second);
        }  // LCOV_EXCL_LINE
        return new AstConst{varp->fileline(), num};
    }

    // A constant with the pulled bits set
    AstConst* createPullMaskConst(AstVar* const varp) {
        V3Number num{varp, varp->width(), 0};
        if (m_varAux(varp).pullp) num.setAllBits1();
        for (const auto& pair : m_varAux(varp).bitPulls) num.setBit(pair.first, 1);
        return new AstConst{varp->fileline(), num};
    }

    bool hasPerBitPulls(AstVar* varp) {
        // Note: Not const - m_varAux allocates on access
        return !m_varAux(varp).bitPulls.empty();
    }

    void checkUnhandled(AstNode* nodep) {
        // Check for unsupported tristate constructs. This is not a 100% check.
        // The best way would be to visit the tree again and find any user1p()
        // pointers that did not get picked up and expanded.
        // Keep the specific pull diagnostic instead of diagnosing the same LHS again.
        if (m_alhs && nodep->user1p() && !(nodep->user2() & U2_PULL_UNSUPPORTED)) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported LHS tristate construct: " << nodep->prettyTypeNameQ());
        }
        // Ignore Var because they end up adjacent to statements
        if ((nodep->op1p() && nodep->op1p()->user1p() && !VN_IS(nodep->op1p(), Var))
            || (nodep->op2p() && nodep->op2p()->user1p() && !VN_IS(nodep->op2p(), Var))
            || (nodep->op3p() && nodep->op3p()->user1p() && !VN_IS(nodep->op3p(), Var))
            || (nodep->op4p() && nodep->op4p()->user1p() && !VN_IS(nodep->op4p(), Var))) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported tristate construct: " << nodep->prettyTypeNameQ());
        }
    }

    void insertTristates(AstNodeModule* nodep) {
        // Go through all the vars and find any that are outputs without drivers
        // or inouts without high-Z logic and put a 1'bz driver on them and add
        // them to the lhs map so they get expanded correctly.
        const TristateGraph::VarVec vars = m_tgraph.tristateVars();
        for (auto varp : vars) {
            if (!m_tgraph.isTristate(varp)) continue;
            const auto it = m_lhsmap.find(varp);
            if (it != m_lhsmap.end()) {
                if (varp->isInout()) m_varAux(varp).hasLocalInoutDriver = true;
                continue;
            }
            // Such an input drives nothing, unless it has a pull
            if (m_zInputs.count(varp) && !m_varAux(varp).pullp
                && m_varAux(varp).bitPulls.empty()) {
                continue;
            }
            // A top-level input with no driver has the value the caller writes
            if (nodep->isTop() && varp->isIO() && varp->direction() == VDirection::INPUT) {
                continue;
            }
            // A prepared read-only input gets its resolved enable from its parent.
            const AuxAstVar& aux = m_varAux(varp);
            if (varp->isInput() && varp->declDirection() == VDirection::INPUT
                && (aux.resolvedEnVarp || aux.forceRhsReadEn)) {
                continue;
            }
            // This variable is floating, set output enable to always be off on this assign.
            // For pullup/pulldown vars, use pull value with en=0 - the final resolution will
            // apply the pull formula: final = (driven_value & en) | (~en & pull_value)
            UINFO(8, "  Adding driver to var " << varp);
            const AstPull* const pullp = m_varAux(varp).pullp;
            const bool pullValue = pullp && pullp->direction() == 1;
            AstConst* const constp = newAllZerosOrOnes(varp, pullValue);
            AstVarRef* const varrefp = new AstVarRef{varp->fileline(), varp, VAccess::WRITE};
            AstAssignW* const newp = new AstAssignW{varp->fileline(), varrefp, constp};
            UINFO(9, "       newoev " << newp);
            varrefp->user1p(newAllZerosOrOnes(varp, false));  // en=0 for floating/pullup vars
            nodep->addStmtsp(new AstAlways{newp});
            mapInsertLhsVarRef(varrefp);  // insertTristates will convert
            //                               // to a varref to the __out# variable
        }

        // Now go through the lhs driver map and generate the output
        // enable logic for any tristates.
        // Note there might not be any drivers.
        for (AstVar* varp : vars) {  // Use vector instead of m_lhsmap iteration for stability
            const std::map<AstVar*, RefStrengthVec*>::iterator it = m_lhsmap.find(varp);
            if (it == m_lhsmap.end()) continue;
            AstVar* const invarp = it->first;
            RefStrengthVec* refsp = it->second;
            // Figure out if this var needs tristate expanded.
            if (m_tgraph.isTristate(invarp)) {
                // Check if the var is owned by a different module (cross-module reference).
                // For interface vars and input ports driven across hierarchy (portContrib)
                // this is expected; for other vars of regular modules it's unsupported.
                AstNodeModule* const ownerModp = varModulep(invarp);
                const bool isCrossModule = ownerModp && ownerModp != nodep;
                const bool isIfaceTri
                    = isCrossModule && (VN_IS(ownerModp, Iface) || m_varAux(invarp).portContrib);

                if (isCrossModule && !isIfaceTri) {
                    // Hierarchical writes to non-interface module tri wires are unsupported
                    for (const RefStrength& rs : *refsp) {
                        if (VN_IS(rs.m_varrefp, VarXRef)) {
                            rs.m_varrefp->v3warn(
                                E_UNSUPPORTED,
                                "Unsupported tristate construct: hierarchical driver"
                                " of non-interface tri signal: "
                                    << invarp->prettyNameQ());
                            break;
                        }
                    }
                } else if (isIfaceTri) {
                    // Mark here too, so a net made tristate only by an external 'z driver
                    // still captures a plain cross-hierarchy driver processed later.
                    if (VN_IS(ownerModp, Iface)) m_varAux(invarp).ifaceTristate = true;
                    // Interface tristate vars: drivers are partitioned by the path they write.
                    // E.g. io_ifc.d and io_ifc_local.d both target the same AstVar d in the ifc
                    // interface. Drivers of one path share a slot, so writes from named scopes
                    // of one process resolve as one driver; partitions of paths through
                    // instances only, all from the module or all from the top (ifaceShareGroup),
                    // writing no interface instance in common in any instance of the module,
                    // share one too, colored greedily by the instances written (colorIfaceSlot).
                    std::map<string, RefStrengthVec> partitions;
                    for (const RefStrength& rs : *refsp) {
                        // Before V3Inline, a driver in another module is a hierarchical reference
                        const AstVarXRef* const xrefp = VN_CAST(rs.m_varrefp, VarXRef);
                        UASSERT_OBJ(
                            xrefp, rs.m_varrefp,
                            "Cross-module interface driver must be a hierarchical reference");
                        UASSERT_OBJ(!xrefp->resolvedDotted().empty(), xrefp,
                                    "Interface driver without a resolved scope path");
                        partitions[xrefp->resolvedDotted()].push_back(rs);
                    }
                    VL_RESTORER_COPY(m_ifaceTargets);
                    for (auto& kv : partitions) {
                        m_ifaceTargets = ifaceTargets(nodep, kv.first);
                        // A path down from the top names no port of this module, whatever the
                        // name of its first instance
                        AstModport* const modportp = ifaceShareGroup(nodep, kv.first) == SHARE_TOP
                                                         ? nullptr
                                                         : findModportForDotted(nodep, kv.first);
                        // Several instances of the module writing one interface instance
                        // through the path cannot write one slot from the code of the module,
                        // so the instance holding it combines what each drives
                        const std::unordered_set<const IfaceInst*> distinct{m_ifaceTargets.begin(),
                                                                            m_ifaceTargets.end()};
                        if (distinct.size() < m_ifaceTargets.size()) {
                            IfaceStrengthVars strengths;
                            VL_RESTORER(m_ifaceWriterStrengthsp);
                            m_ifaceWriterStrengthsp = &strengths;
                            insertTristatesSignal(nodep, invarp, &kv.second, true, kv.first,
                                                  modportp);
                            m_ifaceWriterStrengthsp = nullptr;
                            combineIfaceWriters(nodep, kv.first, invarp, m_ifaceTargets,
                                                strengths);
                            continue;
                        }
                        insertTristatesSignal(nodep, invarp, &kv.second, true, kv.first, modportp);
                    }
                } else if (VN_IS(nodep, Iface) && !invarp->isIO()) {
                    // Local driver in an interface module - use contribution mechanism
                    // so it can be combined with any external drivers later. Record that
                    // this interface net is tristate, so a module that drives it across
                    // hierarchy with a plain (non-Z) assign is also routed through the
                    // contribution mechanism (its own graph has no Z to mark it tristate).
                    m_varAux(invarp).ifaceTristate = true;
                    insertTristatesSignal(nodep, invarp, refsp, true, "", nullptr);
                } else {
                    insertTristatesSignal(nodep, invarp, refsp, false, "", nullptr);
                }
            } else {
                UINFO(8, "  NO TRISTATE ON:" << invarp);
            }
            // Delete the map and vector list now that we have expanded it.
            m_lhsmap.erase(invarp);
            VL_DO_DANGLING(delete refsp, refsp);
        }
    }

    // Continuous drivers of disjoint constant part selects of a variable share one data and one
    // enable variable, so the resolution logic is linear, not quadratic, in the drivers
    struct SelDriverBin final {
        AstVar* m_lhsp = nullptr;  // Shared data variable
        AstVar* m_enLhsp = nullptr;  // Shared enable variable
        std::map<int, AstNodeExpr*> m_enps;  // Enable of each driver, by LSB
    };
    static AstSel* sharedSelp(const RefStrength* refStrengthp) {
        // Constant part select a continuous driver assigns, with its enable, or nullptr; a write
        // other than by an assignment, as of a force or release, is not one
        AstSel* const selp = VN_CAST(refStrengthp->m_varrefp->backp(), Sel);
        const AstAssignW* const assignp = VN_CAST(refStrengthp->m_assignp, AssignW);
        if (!selp || !assignp || refStrengthp->m_delayp || !VN_IS(refStrengthp->m_varrefp, VarRef)
            || selp != assignp->lhsp() || !VN_IS(selp->lsbp(), Const)
            || VN_AS(selp->lsbp(), Const)->num().isFourState()
            || selp->lsbConstOutOfRange(selp->fromp()->width() - 1)) {
            return nullptr;
        }
        const AstShiftL* const depositp = VN_CAST(refStrengthp->m_varrefp->user1p(), ShiftL);
        return depositp && VN_IS(depositp->lhsp(), Extend) ? selp : nullptr;
    }
    static std::vector<size_t> selDriverBins(const std::vector<AstSel*>& selps) {
        // Bin of each select (nullptr: none), so no two in a bin overlap: in the order of their
        // LSBs, each goes to the lowest bin free from its LSB, so the bins are as many as the
        // selects overlapping at one bit, whatever the order of the drivers
        std::vector<size_t> order;
        for (size_t i = 0; i < selps.size(); ++i) {
            if (selps[i]) order.push_back(i);
        }
        const auto lsbOf = [&](size_t i) { return VN_AS(selps[i]->lsbp(), Const)->toSInt(); };
        std::stable_sort(order.begin(), order.end(),
                         [&](size_t a, size_t b) { return lsbOf(a) < lsbOf(b); });
        using EndBin = std::pair<int, size_t>;  // One past the bits of a bin's last select, bin
        std::priority_queue<EndBin, std::vector<EndBin>, std::greater<EndBin>> busy;
        std::priority_queue<size_t, std::vector<size_t>, std::greater<size_t>> freeBins;
        std::vector<size_t> binsOf(selps.size());
        size_t nBins = 0;
        for (const size_t i : order) {
            const int lsb = lsbOf(i);
            while (!busy.empty() && busy.top().first <= lsb) {
                freeBins.push(busy.top().second);
                busy.pop();
            }
            size_t bin = nBins;
            if (freeBins.empty()) {
                ++nBins;
            } else {
                bin = freeBins.top();
                freeBins.pop();
            }
            binsOf[i] = bin;
            busy.emplace(lsb + selps[i]->widthConst(), bin);
        }
        return binsOf;
    }
    static AstNodeExpr* newConcat(FileLine* fl, const std::vector<AstNodeExpr*>& partps, size_t lo,
                                  size_t hi) {
        // Concatenation of partps[lo, hi), LSB part first, balanced to limit its depth
        if (hi - lo == 1) return partps[lo];
        const size_t mid = (lo + hi) / 2;
        return new AstConcat{fl, newConcat(fl, partps, mid, hi), newConcat(fl, partps, lo, mid)};
    }
    static AstNodeExpr* newBinEnable(FileLine* fl, const SelDriverBin& bin, int width) {
        // Enable of a bin's drivers, zero for bits no driver selects
        std::vector<AstNodeExpr*> partps;
        int bit = 0;
        const auto addZeros = [&](int upto) {
            if (upto > bit)
                partps.push_back(new AstConst{fl, AstConst::WidthedValue{}, upto - bit, 0});
        };
        for (const auto& lsbEnp : bin.m_enps) {
            addZeros(lsbEnp.first);
            partps.push_back(lsbEnp.second);
            bit = lsbEnp.first + lsbEnp.second->width();
        }
        addZeros(width);
        return newConcat(fl, partps, 0, partps.size());
    }

    void aggregateTriSameStrength(AstNodeModule* nodep, AstVar* const varp, AstVar* const envarp,
                                  RefStrengthVec::iterator beginStrength,
                                  RefStrengthVec::iterator endStrength,
                                  IfaceExportContext* const ifacep = nullptr,
                                  bool wiredAnd = false) {
        // Separate procedural processes are independent drivers, but ordered assignments within
        // one process form a single driver. Create data and enable variables for each driver, then
        // aggregate independent drivers using | to form assignments to varp and envarp.
        struct DriverGroup final {
            const AstNodeProcedure* m_procedurep;  // Process owning these assignments
            std::vector<RefStrength*> m_refsp;  // Ordered assignments in this driver
        };
        std::vector<DriverGroup> drivers;
        std::map<const AstNodeProcedure*, size_t> procedureToDriver;
        for (auto it = beginStrength; it != endStrength; ++it) {
            if (it->m_procedurep) {
                const auto emplaced = procedureToDriver.emplace(it->m_procedurep, drivers.size());
                if (!emplaced.second) {
                    drivers[emplaced.first->second].m_refsp.push_back(&*it);
                    continue;
                }
            }  // LCOV_EXCL_LINE -- GCC exception cleanup branch
            drivers.push_back(DriverGroup{it->m_procedurep, {&*it}});
        }

        AstNodeExpr* orp = nullptr;
        AstNodeExpr* enp = nullptr;
        std::vector<AstSel*> selps;  // Select each driver shares a bin by, if any
        for (const DriverGroup& driver : drivers) {
            selps.push_back(driver.m_procedurep || ifacep ? nullptr
                                                          : sharedSelp(driver.m_refsp[0]));
        }
        const std::vector<size_t> binsOf = selDriverBins(selps);
        std::vector<SelDriverBin> bins;

        for (size_t driverIndex = 0; driverIndex < drivers.size(); ++driverIndex) {
            DriverGroup& driver = drivers[driverIndex];
            AstSel* const selp = selps[driverIndex];
            const size_t binIndex = binsOf[driverIndex];
            if (selp && binIndex >= bins.size()) bins.resize(binIndex + 1);
            SelDriverBin* const binp = selp ? &bins[binIndex] : nullptr;
            const bool newVars = !binp || !binp->m_lhsp;
            // Create the new LHS data and enable variables for this driver.
            AstVar* const newLhsp
                = newVars ? new AstVar{varp->fileline(), VVarType::MODULETEMP,
                                       varp->name() + "__out" + cvtToStr(m_unique), varp}
                          // 2-state ok; sep enable
                          : binp->m_lhsp;
            AstVar* const newEnLhsp
                = newVars ? new AstVar{varp->fileline(), VVarType::MODULETEMP,
                                       varp->name() + "__en" + cvtToStr(m_unique++), envarp}
                          // 2-state ok
                          : binp->m_enLhsp;
            if (newVars) {
                newLhsp->setDfgTriLowered();
                UINFO(9, "       newout " << newLhsp);
                nodep->addStmtsp(newLhsp);
                newEnLhsp->setDfgTriLowered();
                UINFO(9, "       newenlhsp " << newEnLhsp);
                nodep->addStmtsp(newEnLhsp);
            }
            if (binp) {
                binp->m_lhsp = newLhsp;
                binp->m_enLhsp = newEnLhsp;
            }

            for (RefStrength* const refStrengthp : driver.m_refsp) {
                AstNodeVarRef* refp = refStrengthp->m_varrefp;

                // When retargeting a VarXRef to a local __out var, the dotted path becomes
                // inconsistent. Replace the VarXRef with a local VarRef.
                if (VN_IS(refp, VarXRef)) {
                    AstVarRef* const localRefp
                        = new AstVarRef{refp->fileline(), newLhsp, VAccess::WRITE};
                    // Preserve ownership of any detached enable tree for the existing end-of-pass
                    // cleanup, regardless of whether this is a procedural driver.
                    localRefp->user1p(refp->user1p());
                    refp->user1p(nullptr);
                    refp->replaceWith(localRefp);
                    VL_DO_DANGLING(pushDeletep(refp), refp);
                    refp = localRefp;
                    refStrengthp->m_varrefp = localRefp;
                } else {
                    refp->varp(newLhsp);
                }

                if (driver.m_procedurep) {
                    UASSERT_OBJ(refStrengthp->m_assignp, refp,
                                "Procedural tristate driver without assignment");
                    UASSERT_OBJ(refStrengthp->m_enLhsp && refStrengthp->m_enVarrefp
                                    && refStrengthp->m_enRhsp,
                                refp, "Procedural tristate driver without projected enable");

                    AstNodeExpr* enLhsp = refStrengthp->m_enLhsp;
                    AstNodeVarRef* const enVarrefp = refStrengthp->m_enVarrefp;
                    if (VN_IS(enVarrefp, VarXRef)) {
                        AstVarRef* const localRefp
                            = new AstVarRef{enVarrefp->fileline(), newEnLhsp, VAccess::WRITE};
                        if (enLhsp == enVarrefp) {
                            enLhsp = localRefp;
                            VL_DO_DANGLING(enVarrefp->deleteTree(), enVarrefp);
                        } else {
                            enVarrefp->replaceWith(localRefp);
                            VL_DO_DANGLING(pushDeletep(enVarrefp), enVarrefp);
                        }
                    } else {
                        enVarrefp->varp(newEnLhsp);
                    }
                    UINFO(9, "       new procedural enable LHS " << enLhsp);
                    m_proceduralEnables[refStrengthp->m_assignp].push_back(
                        ProceduralEnable{enLhsp, refStrengthp->m_enRhsp});
                    refStrengthp->m_enLhsp = nullptr;
                    refStrengthp->m_enVarrefp = nullptr;
                    refStrengthp->m_enRhsp = nullptr;
                } else if (binp) {
                    // The select's enable, out of its deposit into the whole variable, which
                    // the bin's enable replaces
                    AstShiftL* const depositp = VN_AS(refp->user1p(), ShiftL);
                    refp->user1p(nullptr);
                    AstNodeExpr* const selEnp
                        = VN_AS(depositp->lhsp(), Extend)->lhsp()->unlinkFrBack();
                    VL_DO_DANGLING(pushDeletep(depositp), depositp);
                    const bool inserted
                        = binp->m_enps.emplace(VN_AS(selp->lsbp(), Const)->toSInt(), selEnp)
                              .second;
                    UASSERT_OBJ(inserted, selp, "Overlapping selects in one bin");
                } else {
                    // A driver with no enable of its own counts as driven: not known, if its
                    // value may be z; an output that is a variable has none
                    if (m_ifaceGuard && !refp->user1p()) {
                        const AstPin* const pinp = VN_CAST(refp->backp(), Pin);
                        const AstNodeExpr* const valuep
                            = refStrengthp->m_assignp ? refStrengthp->m_assignp->rhsp() : nullptr;
                        if ((pinp && pinp->modVarp() && pinp->modVarp()->isNet()
                             && mayBeGuardedZ(pinp->modVarp()))
                            || (valuep && passedGuardedZ(valuep))) {
                            m_unknownEnps.emplace(newEnLhsp);
                        }
                    }
                    AstAssignW* const enLhspAssignp = new AstAssignW{
                        refp->fileline(),
                        new AstVarRef{refp->fileline(), newEnLhsp, VAccess::WRITE}, getEnp(refp)};
                    if (refStrengthp->m_delayp) {
                        enLhspAssignp->timingControlp(newEnableDelay(
                            refStrengthp->m_delayp, refStrengthp->m_assignp->rhsp()));
                    }
                    UINFO(9, "       newenlhspAssignp " << enLhspAssignp);
                    nodep->addStmtsp(new AstAlways{enLhspAssignp});
                }
            }

            if (ifacep) {
                // Split each driver before accumulating components at their actual ranks.
                collectIfaceDriver(*ifacep, *driver.m_refsp.front(), newLhsp, newEnLhsp);
                continue;
            }
            if (!newVars) {
                ++m_statSharedDrivers;
                continue;  // Already in the resolution logic
            }
            // Append this driver to the resolution logic.
            FileLine* const fl = driver.m_refsp.front()->m_varrefp->fileline();
            AstNodeExpr* const ref1p = new AstVarRef{fl, newLhsp, VAccess::READ};
            AstNodeExpr* const ref2p = new AstVarRef{fl, newEnLhsp, VAccess::READ};
            if (wiredAnd) {
                // A wand or triand ands its drivers, a driver's z bits taking no part (IEEE
                // 1800-2023 6.6.3, Table 6-3), so as 1s
                AstNodeExpr* const termp = new AstOr{fl, ref1p, new AstNot{fl, ref2p}};
                orp = (!orp) ? termp : new AstAnd{fl, orp, termp};
            } else {
                AstNodeExpr* const andp = new AstAnd{fl, ref1p, ref2p};
                // or this to the others
                orp = (!orp) ? andp : new AstOr{fl, orp, andp};
            }

            AstNodeExpr* const ref3p = new AstVarRef{fl, newEnLhsp, VAccess::READ};
            enp = (!enp) ? ref3p : new AstOr{ref3p->fileline(), enp, ref3p};
        }
        if (ifacep) return;  // Interface drivers already have separate rank contributions.
        // Bits no driver of a wand drives are z, so 0 as those of other nets
        if (wiredAnd) orp = new AstAnd{orp->fileline(), orp, enp->cloneTreePure(false)};
        for (const SelDriverBin& bin : bins) {
            FileLine* const fl = bin.m_enLhsp->fileline();
            nodep->addStmtsp(
                new AstAlways{new AstAssignW{fl, new AstVarRef{fl, bin.m_enLhsp, VAccess::WRITE},
                                             newBinEnable(fl, bin, varp->width())}});
        }
        AstAssignW* const assp = new AstAssignW{
            varp->fileline(), new AstVarRef{varp->fileline(), varp, VAccess::WRITE}, orp};
        UINFO(9, "       newassp " << assp);
        nodep->addStmtsp(new AstAlways{assp});

        AstAssignW* const enAssp = new AstAssignW{
            envarp->fileline(), new AstVarRef{envarp->fileline(), envarp, VAccess::WRITE}, enp};
        UINFO(9, "       newenassp " << enAssp);
        nodep->addStmtsp(new AstAlways{enAssp});
    }

    // Whether a procedural assignment samples data and enables into a temporary
    static bool samplesEnables(const AstNodeAssign* assignp) {
        return !VN_IS(assignp, AssignDly) && assignp->timingControlp();
    }
    // Merge enable updates into a procedural assignment; see samplesEnables for sampleName
    void mergeProceduralEnables(AstNodeModule* nodep, AstNodeAssign* assignp,
                                std::vector<ProceduralEnable>& enables, const string& sampleName) {
        AstNodeExpr* combinedLhsp = assignp->lhsp()->unlinkFrBack();
        AstNodeExpr* combinedRhsp = assignp->rhsp()->unlinkFrBack();
        for (ProceduralEnable& enable : enables) {
            combinedLhsp = new AstConcat{assignp->fileline(), enable.m_lhsp, combinedLhsp};
            combinedRhsp = new AstConcat{assignp->fileline(), enable.m_rhsp, combinedRhsp};
        }

        if (samplesEnables(assignp)) {
            // A blocking intra-assignment timing control must suspend only once. Sample data
            // and enables together, then apply both after the timing control completes.
            AstVar* const sampledp = new AstVar{assignp->fileline(), VVarType::MODULETEMP,
                                                sampleName, combinedRhsp->dtypep()};
            nodep->addStmtsp(sampledp);
            assignp->lhsp(new AstVarRef{assignp->fileline(), sampledp, VAccess::WRITE});
            assignp->rhsp(combinedRhsp);
            assignp->dtypeFrom(combinedRhsp);
            AstAssign* const applyp
                = new AstAssign{assignp->fileline(), combinedLhsp,
                                new AstVarRef{assignp->fileline(), sampledp, VAccess::READ}};
            UINFO(9, "       new timed procedural tristate apply " << applyp);
            assignp->addNextHere(applyp);
        } else {
            // Keeping data and enables in one assignment preserves NBA scheduling and makes
            // every partial LHS update affect the identical enable footprint.
            assignp->lhsp(combinedLhsp);
            assignp->rhsp(combinedRhsp);
            assignp->dtypeFrom(combinedRhsp);
            UINFO(9, "       augmented procedural tristate assignment " << assignp);
        }
    }
    void insertProceduralEnableAssignments(AstNodeModule* nodep) {
        for (auto& assignEnables : m_proceduralEnables) {
            AstNodeAssign* const assignp = assignEnables.first;
            const string sampleName
                = samplesEnables(assignp) ? "__VtriSample" + cvtToStr(m_unique++) : "";
            mergeProceduralEnables(nodep, assignp, assignEnables.second, sampleName);
        }
        m_proceduralEnables.clear();
    }

    void exportIfaceStrength(const IfaceExportContext& ctx, const VStrength strength,
                             AstVar* const outVarp, AstVar* const enVarp) {
        AstNodeModule* const nodep = ctx.modp;
        AstVar* const invarp = ctx.targetp;
        const string& dotted = ctx.dotted;
        AstModport* const modportp = ctx.modportp;
        invarp->setDfgAllowMultidriveTri();
        const auto inserted = m_ifaceContribs.emplace(invarp, std::vector<IfaceContribution>{});
        if (inserted.second) m_ifaceContribVarps.push_back(invarp);
        std::vector<IfaceContribution>& contribs = inserted.first->second;
        if (dotted.empty()) {
            // A local strength group already lives in the interface; preserve its rank.
            UASSERT_OBJ(nodep == varModulep(invarp), invarp,
                        "Local interface driver has another owning module");
            contribs.push_back({strength, enVarp, outVarp});
            return;
        }
        if (m_ifaceWriterStrengthsp) {
            m_ifaceWriterStrengthsp->emplace_back(strength, outVarp, enVarp);
            return;
        }
        const IfaceContribution contrib
            = ifaceStrengthSlot(invarp, strength, m_ifaceTargets, modportp);
        writeIfaceSlot(nodep, invarp->fileline(), contrib.outVarp, contrib.enVarp, dotted, outVarp,
                       enVarp);
    }
    // The contribution slot of strength 'strength' of net 'invarp' for drivers writing the
    // interface instances 'targets', if found: one of those made no other driver writes of
    // any of them, else a new one; through modport 'modportp' if not nullptr
    IfaceContribution ifaceStrengthSlot(AstVar* invarp, const VStrength strength,
                                        const std::vector<const IfaceInst*>& targets,
                                        AstModport* modportp) {
        std::vector<IfaceContribution>& contribs = m_ifaceContribs.at(invarp);
        AstNodeModule* const ifaceModp = varModulep(invarp);
        UASSERT_OBJ(ifaceModp, invarp, "Interface contribution without owning module");
        FileLine* const fl = invarp->fileline();
        // A slot of this strength no other driver writes of the interface instances these do,
        // if they are found
        if (!targets.empty()) {
            const int nslots = static_cast<int>(contribs.size());
            const int slot = colorIfaceSlot(invarp, static_cast<int>(strength), targets, nslots);
            if (slot < nslots) {
                const IfaceContribution& contrib = contribs.at(slot);
                UASSERT_OBJ(contrib.strength == strength, invarp,
                            "Shared interface contribution slot of another strength");
                if (modportp) {
                    addModportVarRefIfMissing(modportp, contrib.outVarp, VDirection::OUTPUT);
                    addModportVarRefIfMissing(modportp, contrib.enVarp, VDirection::OUTPUT);
                }
                return contrib;
            }
        }
        ++m_statIfacePairs;
        const string name = invarp->name() + "__VtriContrib" + cvtToStr(contribs.size());
        // These slots exist in every instance of the template, including idle siblings.
        // Bit-packed enables reset explicitly to zero even under randomized X initialization.
        AstVar* const contribEnp = new AstVar{fl, VVarType::MODULETEMP, name + "__en",
                                              VFlagBitPacked{}, invarp->width()};
        AstVar* const contribOutp = new AstVar{fl, VVarType::MODULETEMP, name + "__out", invarp};
        contribEnp->setDfgTriLowered();
        contribOutp->setDfgTriLowered();
        ifaceModp->addStmtsp(contribEnp);
        ifaceModp->addStmtsp(contribOutp);
        if (modportp) {
            // Both slot variables are newly allocated, so no membership scan is necessary.
            addModportVarRef(modportp, contribOutp, VDirection::OUTPUT);
            addModportVarRef(modportp, contribEnp, VDirection::OUTPUT);
        }
        contribs.push_back({strength, contribEnp, contribOutp});
        return contribs.back();
    }
    // Write the contribution slot 'contribOutp'/'contribEnp' of the interface instance 'dotted'
    // from module 'nodep' with the value 'outVarp' and enable 'enVarp'
    static void writeIfaceSlot(AstNodeModule* nodep, FileLine* fl, AstVar* contribOutp,
                               AstVar* contribEnp, const string& dotted, AstVar* outVarp,
                               AstVar* enVarp) {
        AstAssignW* const outp
            = new AstAssignW{fl, new AstVarXRef{fl, contribOutp, dotted, VAccess::WRITE},
                             new AstVarRef{fl, outVarp, VAccess::READ}};
        AstAssignW* const enp
            = new AstAssignW{fl, new AstVarXRef{fl, contribEnp, dotted, VAccess::WRITE},
                             new AstVarRef{fl, enVarp, VAccess::READ}};
        outp->user2Or(U2_BOTH);
        enp->user2Or(U2_BOTH);
        nodep->addStmtsp(new AstAlways{outp});
        nodep->addStmtsp(new AstAlways{enp});
    }

    static void addIfaceRank(IfaceExportContext& ctx, const VStrength strength,
                             AstVar* const datap, AstVar* const enp) {
        IfaceRankBucket& bucket = ctx.ranks[strength];
        FileLine* const fl = ctx.targetp->fileline();
        AstNodeExpr* const dataTermp = new AstAnd{fl, new AstVarRef{fl, datap, VAccess::READ},
                                                  new AstVarRef{fl, enp, VAccess::READ}};
        AstNodeExpr* const enTermp = new AstVarRef{fl, enp, VAccess::READ};
        bucket.datap = bucket.datap ? new AstOr{fl, bucket.datap, dataTermp} : dataTermp;
        bucket.enp = bucket.enp ? new AstOr{fl, bucket.enp, enTermp} : enTermp;
    }

    void flushIfaceRanks(IfaceExportContext& ctx) {
        FileLine* const fl = ctx.targetp->fileline();
        for (int rank = VStrength::SUPPLY; rank >= VStrength::HIGHZ; --rank) {
            IfaceRankBucket& bucket = ctx.ranks[rank];
            if (!bucket.enp) continue;
            const string name = "__VtriRank" + cvtToStr(m_unique++);
            AstVar* const datap = new AstVar{fl, VVarType::MODULETEMP, name, ctx.targetp};
            AstVar* const enp = new AstVar{fl, VVarType::MODULETEMP, name + "__en",
                                           VFlagBitPacked{}, ctx.targetp->width()};
            datap->setDfgTriLowered();
            enp->setDfgTriLowered();
            ctx.modp->addStmtsp(datap);
            ctx.modp->addStmtsp(enp);
            AstAssignW* const dataAssignp
                = new AstAssignW{fl, new AstVarRef{fl, datap, VAccess::WRITE}, bucket.datap};
            AstAssignW* const enAssignp
                = new AstAssignW{fl, new AstVarRef{fl, enp, VAccess::WRITE}, bucket.enp};
            bucket.datap = nullptr;  // The assignments now own both scratch roots.
            bucket.enp = nullptr;
            dataAssignp->user2Or(U2_BOTH);
            enAssignp->user2Or(U2_BOTH);
            ctx.modp->addStmtsp(new AstAlways{dataAssignp});
            ctx.modp->addStmtsp(new AstAlways{enAssignp});
            exportIfaceStrength(ctx, VStrength{rank}, datap, enp);
        }
    }

    void collectIfaceDriver(IfaceExportContext& ctx, const RefStrength& ref, AstVar* const datap,
                            AstVar* const enp) {
        if (ref.m_procedurep || ref.m_strength0 == ref.m_strength1
            || ref.m_strength0 == VStrength::HIGHZ || ref.m_strength1 == VStrength::HIGHZ) {
            addIfaceRank(ctx, ref.m_strength, datap, enp);
            return;
        }
        // Split each continuous driver's actual value before same-rank OR can erase a zero.
        // Only sampled data/enable variables are read; the user's RHS is never reevaluated.
        FileLine* const fl = ctx.targetp->fileline();
        for (int value = 0; value != 2; ++value) {
            AstNodeExpr* valuep = new AstVarRef{fl, datap, VAccess::READ};
            if (!value) valuep = new AstNot{fl, valuep};
            AstVar* const maskp
                = new AstVar{fl, VVarType::MODULETEMP, "__VtriPolarity" + cvtToStr(m_unique++),
                             VFlagBitPacked{}, ctx.targetp->width()};
            maskp->setDfgTriLowered();
            ctx.modp->addStmtsp(maskp);
            AstAssignW* const maskAssignp
                = new AstAssignW{fl, new AstVarRef{fl, maskp, VAccess::WRITE},
                                 new AstAnd{fl, new AstVarRef{fl, enp, VAccess::READ}, valuep}};
            maskAssignp->user2Or(U2_BOTH);
            ctx.modp->addStmtsp(new AstAlways{maskAssignp});
            addIfaceRank(ctx, value ? ref.m_strength1 : ref.m_strength0, datap, maskp);
        }
    }

    // Assign the resolved value of an inout of the top, which the design drives where drivep is
    // one. Its other bits keep what is written from outside the model, except that those no
    // longer driven get the resolved value once, and all do at the start if pulled.
    void addTopInoutAssign(AstNodeModule* modp, AstVar* varp, AstNodeExpr* valuep,
                           AstNodeExpr* drivep, bool pulled) {
        FileLine* const fl = varp->fileline();
        const auto newTemp = [&](const char* const prefix) {
            AstVar* const tempp = new AstVar{fl, VVarType::MODULETEMP, prefix + varp->name(),
                                             VFlagBitPacked{}, varp->width()};
            modp->addStmtsp(tempp);
            return tempp;
        };
        const auto newOperand = [&](const char* const prefix, AstNodeExpr* exprp) {
            AstVar* const tempp = newTemp(prefix);
            AstAssignW* const assp
                = new AstAssignW{fl, new AstVarRef{fl, tempp, VAccess::WRITE}, exprp};
            assp->user2Or(U2_BOTH);  // Don't process further; already resolved
            modp->addStmtsp(new AstAlways{assp});
            return new AstVarRef{fl, tempp, VAccess::READ};
        };
        AstVar* const drovep = newTemp("__VinoutDrove__");
        drovep->setIgnoreSchedWrite();
        if (pulled) {
            modp->addStmtsp(new AstInitialStatic{
                fl, new AstAssign{fl, new AstVarRef{fl, drovep, VAccess::WRITE},
                                  newAllZerosOrOnes(varp, true)}});
        }
        // Only writes the inout as far as scheduling knows, as its other bits are not an input of
        // the logic driving it
        AstCStmt* const stmtp = new AstCStmt{fl, "VL_ASSIGN_DRIVEN("};
        stmtp->add(new AstVarRef{fl, varp, VAccess::WRITE});
        stmtp->add(", ");
        stmtp->add(new AstVarRef{fl, drovep, VAccess::READWRITE});
        stmtp->add(", ");
        stmtp->add(newOperand("__VinoutDrive__", drivep));
        stmtp->add(", ");
        stmtp->add(newOperand("__VinoutValue__", valuep));
        stmtp->add(");");
        modp->addStmtsp(new AstAlways{fl, VAlwaysKwd::CONT_ASSIGN, nullptr, stmtp});
    }

    void addResolvedAssigns(AstNodeModule* modp, AstVar* invarp, AstVar* envarp, AstNodeExpr* enp,
                            AstVar* lhsp, AstNodeExpr* orp, AstNodeExpr* topDrivep = nullptr) {
        // Assign a resolved net's enable (if envarp) and value (to lhsp). The net delay of
        // invarp applies to the resolved value, including changes to and from z
        // (IEEE 1800-2023 28.16), so both go through one delayed assignment, which then
        // carries the delay instead of the net. Of an inout of the top, topDrivep is where the
        // design drives it (see addTopInoutAssign), else nullptr.
        FileLine* const fl = invarp->fileline();
        AstNodeExpr* valuep = orp;
        AstNodeExpr* enValuep = enp;
        if (AstDelay* const delayp = invarp->delayp()) {
            const int width = invarp->width();
            AstVar* const tmpp
                = new AstVar{fl, VVarType::MODULETEMP, "__VnetDelay__" + invarp->name(),
                             VFlagBitPacked{}, envarp ? 2 * width : width};
            modp->addStmtsp(tmpp);
            AstAssignW* const tmpAssp = new AstAssignW{
                fl, new AstVarRef{fl, tmpp, VAccess::WRITE},
                envarp ? static_cast<AstNodeExpr*>(new AstConcat{fl, enp, orp}) : orp,
                delayp->unlinkFrBack()};
            tmpAssp->user2Or(U2_BOTH);
            modp->addStmtsp(new AstAlways{tmpAssp});
            valuep = new AstSel{fl, new AstVarRef{fl, tmpp, VAccess::READ}, 0, width};
            if (envarp) {
                enValuep = new AstSel{fl, new AstVarRef{fl, tmpp, VAccess::READ}, width, width};
            }
        }
        if (envarp) {
            AstAssignW* const enAssp
                = new AstAssignW{fl, new AstVarRef{fl, envarp, VAccess::WRITE}, enValuep};
            UINFOTREE(9, enAssp, "", "enAssp");
            modp->addStmtsp(new AstAlways{enAssp});
            m_varAux(envarp).resolvedAssignp = enAssp;
        }
        if (topDrivep) {
            const bool pulled = m_varAux(lhsp).pullp || hasPerBitPulls(lhsp);
            addTopInoutAssign(modp, lhsp, valuep, topDrivep, pulled);
            return;
        }
        AstAssignW* const assp
            = new AstAssignW{fl, new AstVarRef{fl, lhsp, VAccess::WRITE}, valuep};
        assp->user2Or(U2_BOTH);  // Don't process further; already resolved
        UINFOTREE(9, assp, "", "lhsp-eqn");
        modp->addStmtsp(new AstAlways{assp});
        m_varAux(lhsp).resolvedAssignp = assp;
    }

    // Whether the drivers of varp, a net of packed bits, can split by value
    static bool packedNet(const AstVar* varp) {
        return varp->dtypep()->skipRefp()->isIntegralOrPacked();
    }
    // Whether ref is a continuous driver with unequal strengths for 0 and 1
    static bool unequalStrengths(const RefStrength& ref) {
        return !ref.m_procedurep && ref.m_strength0 != ref.m_strength1
               && ref.m_strength0 != VStrength::HIGHZ && ref.m_strength1 != VStrength::HIGHZ;
    }
    // The unequal strengths for 0 and 1 all of a port's drivers drive with, if any, which its
    // connections drive the outside net with
    static void noteUnequalStrengths(AuxAstVar& aux, const RefStrengthVec& refs) {
        if (refs.empty() || !unequalStrengths(refs.front())) return;
        for (const RefStrength& ref : refs) {
            if (!unequalStrengths(ref) || ref.m_strength0 != refs.front().m_strength0
                || ref.m_strength1 != refs.front().m_strength1) {
                return;
            }
        }
        aux.outStrength0 = refs.front().m_strength0;
        aux.outStrength1 = refs.front().m_strength1;
    }
    // The strength all the drivers drive both values with, or strong if they differ
    static VStrength commonStrength(const RefStrengthVec& refs) {
        if (refs.empty()) return VStrength::STRONG;
        const VStrength strength = refs.front().m_strength;
        for (const RefStrength& ref : refs) {
            if (ref.m_strength != strength || ref.m_strength0 != strength
                || ref.m_strength1 != strength) {
                return VStrength::STRONG;
            }
        }
        return strength;
    }
    // Drive the net a port connects to with the strength of the port's drivers
    static void addPortStrength(AstAssignW* reconnectp, VStrength strength) {
        if (!reconnectp || !VN_IS(reconnectp->lhsp(), VarRef) || strength == VStrength::STRONG)
            return;
        reconnectp->strengthSpecp(new AstStrengthSpec{reconnectp->fileline(), strength, strength});
    }
    // Aggregate each continuous driver of unequal strengths in [beginp, endp) alone, and return
    // its driven 0s and 1s as terms of their strengths, strongest first
    std::vector<StrengthTerm> unequalStrengthTerms(AstNodeModule* nodep, AstVar* invarp,
                                                   RefStrengthVec::iterator beginp,
                                                   RefStrengthVec::iterator endp) {
        std::vector<StrengthTerm> terms;
        terms.reserve(2 * (endp - beginp));
        for (RefStrengthVec::iterator it = beginp; it != endp; ++it) {
            FileLine* const fl = it->m_varrefp->fileline();
            const string name = "__VtriUnequal" + std::to_string(m_unique++);
            AstVar* const datap = new AstVar{fl, VVarType::MODULETEMP, name, invarp};
            AstVar* const unequalEnp = new AstVar{fl, VVarType::MODULETEMP, name + "__en", invarp};
            datap->setDfgTriLowered();
            unequalEnp->setDfgTriLowered();
            nodep->addStmtsp(datap);
            nodep->addStmtsp(unequalEnp);
            aggregateTriSameStrength(nodep, datap, unequalEnp, it, it + 1);
            // The driven 1s, which datap holds alone, and the driven 0s; both read the driver's
            // aggregated value and enable, so its RHS is evaluated once
            terms.push_back({it->m_strength1, datap, new AstVarRef{fl, datap, VAccess::READ}});
            terms.push_back({it->m_strength0, nullptr,
                             new AstAnd{fl, new AstVarRef{fl, unequalEnp, VAccess::READ},
                                        new AstNot{fl, new AstVarRef{fl, datap, VAccess::READ}}}});
        }
        std::stable_sort(terms.begin(), terms.end(),
                         [](const StrengthTerm& a, const StrengthTerm& b) {
                             return a.m_strength > b.m_strength;
                         });
        return terms;
    }

    // isIfaceTri: true when the var is a tristate in an interface module (local or external).
    // ifaceDottedPath/ifaceModportp are non-empty only for external (cross-module) drivers;
    // empty for local drivers within the interface itself. ifaceDottedPath is the interface
    // instance path relative to nodep, recorded by V3LinkDot.
    void insertTristatesSignal(AstNodeModule* nodep, AstVar* const invarp, RefStrengthVec* refsp,
                               bool isIfaceTri, const string& ifaceDottedPath,
                               AstModport* ifaceModportp) {
        UINFO(8, "  TRISTATE EXPANDING:" << invarp);
        ++m_statTriSigs;
        m_varAux(invarp).resolvedTristate = true;
        m_tgraph.didProcess(invarp);
        AstDelay* const netDelayp = invarp->delayp();
        if (netDelayp && netDelayp->fallDelay()) {
            // A change to or from z needs its own delay (IEEE 1800-2023 28.16)
            netDelayp->v3warn(E_UNSUPPORTED, "Unsupported: Tristate net with separate rise and"
                                             " fall net delays: "
                                                 << invarp->prettyNameQ());
            VL_DO_DANGLING(pushDeletep(netDelayp->fallDelay()->unlinkFrBack()), netDelayp);
        }

        // If the lhs var is a port, then we need to create ports for
        // the output (__out) and output enable (__en) signals. The
        // original port gets converted to an input. Don't tristate expand
        // if this is the top level so that we can force the final
        // tristate resolution at the top.
        // Top-level inouts are also expanded for pinsInoutEnables() or library generation.
        // Resolution is then performed by the caller or the library's SV wrapper.
        // Interface tristate vars skip port conversion (they use contribution vars instead).
        AstVar* envarp = nullptr;
        AstVar* outvarp = nullptr;  // __out
        AstVar* lhsp = invarp;  // Variable to assign drive-value to (<in> or __out)
        const bool isTopInout = !isIfaceTri && (invarp->direction() == VDirection::INOUT)
                                && invarp->isIO() && nodep->isTop();
        if (!isIfaceTri) {
            if (((v3Global.opt.pinsInoutEnables() || !v3Global.opt.libCreate().empty())
                 && isTopInout)
                || (!nodep->isTop() && invarp->isIO())) {
                // This var becomes an input
                invarp->varType2In();  // convert existing port to type input
                // Create an output port (__out)
                outvarp = getCreateOutVarp(invarp, isTopInout);
                outvarp->varType2Out();
                lhsp = outvarp;  // Must assign to __out, not to normal input signal
                UINFO(9, "     TRISTATE propagates up with " << lhsp);
                // Create an output enable port (__en)
                // May already be created if have foo === 1'bz somewhere
                envarp = getCreateEnVarp(invarp, isTopInout);  // dir set in visit(AstPin*)
                outvarp->user1p(envarp);
                m_varAux(outvarp).pullp = m_varAux(invarp).pullp;  // AstPull* propagation
                m_varAux(outvarp).bitPulls
                    = m_varAux(invarp).bitPulls;  // Per-bit pull propagation
                m_varAux(outvarp).pullStrength = m_varAux(invarp).pullStrength;
                m_varAux(invarp).outStrength = commonStrength(*refsp);
                m_varAux(invarp).strongDrivers
                    = std::all_of(refsp->begin(), refsp->end(), [](const RefStrength& ref) {
                          return ref.m_strength0 == VStrength::STRONG
                                 && ref.m_strength1 == VStrength::STRONG;
                      });
                if (!m_varAux(invarp).pullp && !hasPerBitPulls(invarp) && packedNet(invarp)) {
                    noteUnequalStrengths(m_varAux(invarp), *refsp);
                }
                if (m_varAux(invarp).pullp) UINFO(9, "propagate pull to " << outvarp);
                if (!m_varAux(invarp).bitPulls.empty()) {
                    UINFO(9, "propagate per-bit pulls to " << outvarp);
                }
            } else if (invarp->user1p() || m_varAux(invarp).hierReadEn
                       || (m_varAux(invarp).xrefNetCaseEn && !writtenElsewhere(invarp))) {
                envarp = getCreateEnVarp(invarp, false);
            }
        }

        AstNodeExpr* orp = nullptr;
        AstNodeExpr* enp = nullptr;

        // A continuous driver of unequal strengths drives its 0s with one and its 1s with the
        // other (IEEE 1800-2023 10.3.4): resolve each with the drivers and pulls of its strength
        const RefStrengthVec::iterator unequalBegin
            = isIfaceTri || invarp->isWiredNet() || !packedNet(invarp)
                  ? refsp->end()
                  : std::stable_partition(
                        refsp->begin(), refsp->end(),
                        [](const RefStrength& ref) { return !unequalStrengths(ref); });
        std::sort(refsp->begin(), unequalBegin, [](const RefStrength& a, const RefStrength& b) {
            return a.m_strength > b.m_strength;
        });
        // Each value of those drivers, strongest first
        std::vector<StrengthTerm> unequalTerms
            = unequalStrengthTerms(nodep, invarp, unequalBegin, refsp->end());

        // Keep actual-rank accumulation across every nominal source-strength group in this
        // target/path partition. Only the interface route uses these scratch roots.
        IfaceExportContext ctx{nodep, invarp, ifaceDottedPath, ifaceModportp};
        // A pull drives with its strength, by default pull strength (IEEE 1800-2023 28.11), so
        // it overrides the drivers weaker than it: apply it before the first of them, and mask
        // their values with it.
        const bool hasPull = m_varAux(lhsp).pullp || hasPerBitPulls(lhsp);
        const VStrength pullStrength = m_varAux(lhsp).pullStrength;
        bool pullApplied = false;
        AstNodeExpr* maskEnp = nullptr;  // Enable of the stronger drivers and the pull, if any
        RefStrengthVec::iterator beginStrength = refsp->begin();
        std::vector<StrengthTerm>::iterator termIt = unequalTerms.begin();
        while (beginStrength != unequalBegin || termIt != unequalTerms.end()) {
            // The strongest remaining drivers, the drivers being sorted strongest first
            VStrength strength
                = beginStrength != unequalBegin ? beginStrength->m_strength : termIt->m_strength;
            if (termIt != unequalTerms.end() && strength < termIt->m_strength) {
                strength = termIt->m_strength;
            }
            RefStrengthVec::iterator endStrength = beginStrength;
            while (endStrength != unequalBegin && endStrength->m_strength == strength)
                ++endStrength;

            if (isIfaceTri) {
                aggregateTriSameStrength(nodep, invarp, invarp, beginStrength, endStrength, &ctx);
                beginStrength = endStrength;
                continue;
            }
            FileLine* const fl = beginStrength != endStrength
                                     ? beginStrength->m_varrefp->fileline()
                                     : invarp->fileline();
            if (hasPull && !pullApplied && strength < pullStrength) {
                pullApplied = true;
                AstNodeExpr* pullValuep = createPerBitPullConst(lhsp);
                if (enp) {
                    pullValuep
                        = new AstAnd{fl, pullValuep, new AstNot{fl, enp->cloneTreePure(false)}};
                }
                orp = orp ? new AstOr{fl, orp, pullValuep} : pullValuep;
                AstConst* const pullMaskp = createPullMaskConst(lhsp);
                maskEnp = pullMaskp;
                if (enp) maskEnp = new AstOr{fl, enp->cloneTreePure(false), maskEnp};
            }
            AstNodeExpr* valuep = nullptr;  // Value of the drivers of this strength
            AstNodeExpr* strengthEnp = nullptr;  // Their enable
            if (beginStrength != endStrength) {
                const string strengthVarName = lhsp->name() + "__" + strength.ascii();

                // var__strength variable
                AstVar* const varStrengthp = new AstVar{fl, VVarType::MODULETEMP, strengthVarName,
                                                        invarp};  // 2-state ok; sep enable;
                varStrengthp->setDfgTriLowered();
                UINFO(9, "       newstrength " << varStrengthp);
                nodep->addStmtsp(varStrengthp);

                // var__strength__en variable
                AstVar* const enVarStrengthp = new AstVar{
                    fl, VVarType::MODULETEMP, strengthVarName + "__en", invarp};  // 2-state ok;
                enVarStrengthp->setDfgTriLowered();
                UINFO(9, "       newenstrength " << enVarStrengthp);
                nodep->addStmtsp(enVarStrengthp);

                aggregateTriSameStrength(nodep, varStrengthp, enVarStrengthp, beginStrength,
                                         endStrength, nullptr,
                                         invarp->isWiredNet() && !invarp->isWor());
                valuep = new AstVarRef{fl, varStrengthp, VAccess::READ};
                strengthEnp = new AstVarRef{fl, enVarStrengthp, VAccess::READ};
            }
            for (; termIt != unequalTerms.end() && termIt->m_strength == strength; ++termIt) {
                if (termIt->m_datap) {
                    AstNodeExpr* const termValuep
                        = new AstVarRef{fl, termIt->m_datap, VAccess::READ};
                    valuep = valuep ? new AstOr{fl, valuep, termValuep} : termValuep;
                }
                strengthEnp
                    = strengthEnp ? new AstOr{fl, strengthEnp, termIt->m_enp} : termIt->m_enp;
            }
            if (!valuep) valuep = newAllZerosOrOnes(invarp, false);

            AstNodeExpr* exprCurrentStrengthp;
            if (AstNodeExpr* const strongerEnp = maskEnp ? maskEnp : enp) {
                // If weaker driver should be overwritten by a stronger, replace its value with z
                exprCurrentStrengthp
                    = new AstAnd{fl, valuep, new AstNot{fl, strongerEnp->cloneTreePure(false)}};
            } else {
                exprCurrentStrengthp = valuep;
            }
            orp = (!orp) ? exprCurrentStrengthp : new AstOr{fl, orp, exprCurrentStrengthp};

            if (maskEnp) maskEnp = new AstOr{fl, maskEnp, strengthEnp->cloneTreePure(false)};
            enp = (!enp) ? strengthEnp : new AstOr{fl, enp, strengthEnp};

            beginStrength = endStrength;
        }
        if (maskEnp) VL_DO_DANGLING(pushDeletep(maskEnp), maskEnp);

        if (isIfaceTri) {
            flushIfaceRanks(ctx);  // Export at most one pair per actual rank in this partition.
            return;
        }

        AstNodeExpr* const topDrivep = isTopInout && !outvarp && enp && !invarp->delayp()
                                               && packedNet(invarp) && !invarp->isSc()
                                           ? enp->cloneTreePure(false)
                                           : nullptr;

        // Apply pull formula: final = orp | (~enp & pull_value)
        // Always run at top level (!outvarp) so that the strength-enable expression (enp)
        // is consumed into orp even when no pull is present; pull_value is then all-zeros
        // so this is semantically a no-op but it links enp into the tree.
        // Also run at intermediate levels when there's a pull, so the pull is baked into
        // the contribution flowing up the hierarchy.
        if (!outvarp || hasPull) {
            AstNodeExpr* undrivenp;
            if (envarp && enp) {
                // Not envarp, which the net delay delays
                undrivenp = new AstNot{enp->fileline(), enp->cloneTreePure(false)};
            } else if (envarp) {
                undrivenp = new AstNot{envarp->fileline(),
                                       new AstVarRef{envarp->fileline(), envarp, VAccess::READ}};
            } else if (enp) {
                undrivenp = new AstNot{enp->fileline(), enp};
                enp = nullptr;  // moved into undrivenp
            } else {
                undrivenp = newAllZerosOrOnes(invarp, true);  // LCOV_EXCL_LINE
            }

            // A pull applied before weaker drivers is already in orp
            AstConst* const pullConstp
                = pullApplied ? newAllZerosOrOnes(invarp, false) : createPerBitPullConst(lhsp);

            undrivenp = new AstAnd{invarp->fileline(), undrivenp, pullConstp};
            orp = orp ? new AstOr{invarp->fileline(), orp, undrivenp} : undrivenp;
        }

        // Ensure enp is valid when envarp exists (pullup/pulldown only = no active driver)
        if (envarp && !enp) enp = newAllZerosOrOnes(invarp, false);

        // __out (child) or <in> (parent) = drive-value expression
        addResolvedAssigns(nodep, invarp, envarp, enp, lhsp, orp, topDrivep);
        if (!isIfaceTri && !invarp->isIO() && m_aliasMap.count(invarp)) {
            m_aliasTriLhs.emplace(invarp, VN_AS(m_varAux(lhsp).resolvedAssignp->lhsp(), VarRef));
        }

        // If this is a top-level inout, make sure that the INOUT pins get __en and __out
        if ((v3Global.opt.pinsInoutEnables() || !v3Global.opt.libCreate().empty()) && isTopInout) {
            if (envarp) {
                envarp->primaryIO(true);
                envarp->direction(VDirection::OUTPUT);
                envarp->protect(invarp->protect());
            }
            if (outvarp) {
                outvarp->primaryIO(true);
                outvarp->direction(VDirection::OUTPUT);
                outvarp->protect(invarp->protect());
            }
            if (!v3Global.opt.libCreate().empty()) {
                const int id = ++m_unique;
                invarp->libInoutId(id);
                outvarp->libInoutId(id);
                envarp->libInoutId(id);
                envarp->libInoutEnable(true);
            }
        }
    }

    bool isOnlyAssignmentIsToLhsVar(const AstAssignW* const nodep) {
        if (const AstVarRef* const varRefp = VN_CAST(nodep->lhsp(), VarRef)) {
            auto foundIt = m_assigns.find(varRefp->varp());
            if (foundIt != m_assigns.end()) {
                auto const& assignsToVar = foundIt->second;
                if (assignsToVar.size() == 1 && assignsToVar[0] == nodep) return true;
            }
        }
        return false;
    }

    // In an interface, a net whose drivers keep their strength groups until rank resolution
    static bool isStrengthGroupNet(const AstVar* varp) {
        return varp->isNet() && !varp->isWiredNet() && !varp->isIO()
               && varp->hasStrengthAssignment();
    }

    // Strength-group net of an interface; ifaceTristate limits isStrengthGroupNet to interfaces
    bool isIfaceStrengthNet(AstVar* varp) {
        return m_varAux(varp).ifaceTristate && isStrengthGroupNet(varp);
    }
    // Variable known to have an enable
    bool isTristateVar(AstVar* varp) { return varp->user1p() || m_varAux(varp).ifaceTristate; }
    // Variable never z: not tristate, not a port or a net connected to a cell's port that may
    // carry a z from another module, and not a net with bits no driver writes
    bool isNeverZVar(AstVar* varp) {
        const AuxAstVar& aux = m_varAux(varp);
        return !isTristateVar(varp) && !aux.resolvedTristate && !varp->isIO() && !aux.cellOutput
               && (aux.assigned || !varp->isNet());
    }
    // A net of an interface whose drivers in other modules are resolved, that a force names
    bool isForcedIfaceTri(AstVar* varp) {
        return m_varAux(varp).ifaceTristate
               && (m_ifaceOverrideps.count(varp)
                   || (m_ifaceNamedNetps.count(varp) && inIfaceScope(varp)));
    }
    // Net a force or release of which overrides its drivers rather than driving it
    // (IEEE 1800-2023 10.6.2): an interface strength net, a forced interface net a strength
    // resolver reads, a net of a module that is not a port, or a forced port with the enable
    // of the net it connects to
    bool isForceOverrideNet(AstVar* varp) {
        const AuxAstVar& aux = m_varAux(varp);
        return isIfaceStrengthNet(varp) || (varp->isNet() && !varp->isIO() && !aux.inIface)
               || m_forceStrengthSourceps.count(varp) || aux.resolvedEnVarp
               || isForcedIfaceTri(varp);
    }
    // A force value keeps the value-only lowering of a module net with an alias or a
    // hierarchical writer, as making the net tristate would reject that writer
    bool hasUnresolvedWriter(AstVar* varp) {
        return !m_varAux(varp).inIface && m_unresolvedWriterps.count(varp);
    }
    // Whether varp, not of an interface, is also written through a hierarchical reference, so
    // has drivers its module's enable does not include
    bool writtenElsewhere(AstVar* varp) {
        return !m_varAux(varp).inIface && m_varAux(varp).xrefWritten;
    }
    // Enable forced with a net: of a forced port, the enable of the net it connects to
    AstVar* getCreateForceEnVarp(AstVar* varp) {
        const AuxAstVar& aux = m_varAux(varp);
        if (aux.forcedPortEnVarp) return aux.forcedPortEnVarp;
        if (aux.resolvedEnVarp) return aux.resolvedEnVarp;
        if (forcesWriterEn(varp)) return aux.xrefWriterEnVarp;
        if (isForcedIfaceTri(varp)) return getCreateIfaceEnVarp(findParentModule(varp), varp);
        return getCreateEnVarp(varp, false);
    }
    // A forced port of an instance, read hierarchically, with neither a force domain nor its
    // own enable: give it an enable continuously driven by its connection's read enable, which
    // a force of the port forces with the forced value's enable, and a release releases
    void makeForcedPortEn(AstVar* varp) {
        AstVar* const renVarp = getCreateRenVarp(varp);
        FileLine* const flp = varp->fileline();
        AstVar* const enVarp
            = new AstVar{flp, VVarType::MODULETEMP, varp->name() + "__Vfen", renVarp};
        enVarp->varType2In();
        enVarp->varType(VVarType::MODULETEMP);
        enVarp->isContinuously(true);
        enVarp->setForcedByCode();
        modAddStmtp(varp, enVarp);
        m_modp->addStmtsp(
            new AstAlways{new AstAssignW{flp, new AstVarRef{flp, enVarp, VAccess::WRITE},
                                         new AstVarRef{flp, renVarp, VAccess::READ}}});
        m_varAux(varp).forcedPortEnVarp = enVarp;
    }
    // The name, in the module that has it, of the instance a hierarchical reference is through,
    // also one in a generate block of that module
    static string instanceName(const AstVarXRef* xrefp) {
        const string& path = xrefp->resolvedDotted();
        return path.empty() ? xrefp->dotted() : VString::replaceSubstr(path, ".", "__DOT__");
    }
    // Whether the given drivers of a net of an interface each drive it in another instance: each
    // through the name of an instance in the driver's own module, which no other driver there has
    static bool writtenOncePerInstance(AstVar* varp,
                                       const std::vector<const AstAssignW*>& assignps) {
        std::set<std::pair<const AstNodeModule*, string>> instances;
        for (const AstAssignW* const assignp : assignps) {
            const AstVarXRef* const xrefp = VN_AS(assignp->lhsp(), VarXRef);
            const AstNodeModule* const modp = findParentModule(const_cast<AstAssignW*>(assignp));
            if (assignp->timingControlp() || !modp) return false;
            const string name = instanceName(xrefp);
            bool found = false;
            for (const AstNode* stmtp = modp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                const AstCell* const cellp = VN_CAST(stmtp, Cell);
                if (!cellp || cellp->name() != name) continue;
                found = !cellp->rangep() && cellp->modp() == findParentModule(varp);
                break;
            }
            if (!found || !instances.emplace(modp, name).second) return false;
        }
        return true;
    }
    // Whether a force of an interface's net forces the enable its only driver, in another
    // module, drives, as the net's readers take it, see xrefWriterEnVarp. That driver drives the
    // net of one instance, and the force may be of another.
    bool forcesWriterEn(AstVar* varp) {
        return m_ifaceGuard && m_varAux(varp).inIface && m_varAux(varp).xrefWriterEnVarp
               && inIfaceScope(varp);
    }
    // Whether a force of a net also forces its enable, known once every module is processed:
    // an interface strength net, a net that is not a port and has an enable, or a forced port
    // with the enable of its connection
    bool isForcedEnableNet(AstVar* varp) {
        const AuxAstVar& aux = m_varAux(varp);
        return isIfaceStrengthNet(varp) || aux.resolvedEnVarp || aux.forcedPortEnVarp
               || forcesWriterEn(varp) || isForcedIfaceTri(varp)
               || ((isForceOverrideNet(varp) || forcesCarriedEn(varp)) && varp->user1p());
    }
    // Whether each bit of a net comes from a constant that is not z, through nets each assigned
    // once, as a whole and continuously, with values that select, concatenate, replicate or
    // extend: each bit then has one source bit, so following them is linear in the bits
    class BitsConst final {
        std::unordered_map<const AstVar*, const AstNodeExpr*> m_valueps;  // Of the only driver
        // Bits found constant (1), not (0), or being followed (2)
        std::map<std::pair<const AstVar*, int>, int> m_states;
        // The variable and bit nodep's bit 'bit' comes from, or nullptr with whether a constant
        static std::pair<const AstVar*, int> sourceOf(const AstNodeExpr* nodep, int bit,
                                                      bool& isConst) {
            isConst = false;
            while (true) {
                if (const AstConst* const constp = VN_CAST(nodep, Const)) {
                    isConst = !constp->num().bitIsZ(bit);
                    return {nullptr, 0};
                }
                if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
                    return {refp->varp(), bit};
                }
                if (const AstSel* const selp = VN_CAST(nodep, Sel)) {
                    const AstConst* const lsbp = VN_CAST(selp->lsbp(), Const);
                    if (!lsbp) return {nullptr, 0};
                    bit += lsbp->toSInt();
                    nodep = selp->fromp();
                } else if (const AstConcat* const concatp = VN_CAST(nodep, Concat)) {
                    const int rhsWidth = concatp->rhsp()->width();
                    if (bit < rhsWidth) {
                        nodep = concatp->rhsp();
                    } else {
                        bit -= rhsWidth;
                        nodep = concatp->lhsp();
                    }
                } else if (const AstReplicate* const repp = VN_CAST(nodep, Replicate)) {
                    bit %= repp->srcp()->width();
                    nodep = repp->srcp();
                } else if (const AstExtend* const extendp = VN_CAST(nodep, Extend)) {
                    if (bit >= extendp->lhsp()->width()) {
                        isConst = true;  // The bits a zero extension adds
                        return {nullptr, 0};
                    }
                    nodep = extendp->lhsp();
                } else {
                    return {nullptr, 0};
                }
            }
        }
        bool bitConst(const AstVar* varp, int bit) {
            // Follow the source bits to a constant, an unknown or a bit already found, then give
            // each bit on the path that answer; a bit on the path again is a loop, not driven
            std::vector<std::pair<const AstVar*, int>> pathps;
            int result = 0;
            std::pair<const AstVar*, int> at{varp, bit};
            while (true) {
                const auto pair = m_states.emplace(at, 2);
                if (!pair.second) {
                    result = pair.first->second == 1;
                    break;
                }
                pathps.push_back(at);
                const auto it = m_valueps.find(at.first);
                if (it == m_valueps.end() || !it->second) break;
                bool isConst = false;
                const std::pair<const AstVar*, int> next
                    = sourceOf(it->second, at.second, isConst);
                if (!next.first) {
                    result = isConst;
                    break;
                }
                at = next;
            }
            for (const auto& item : pathps) m_states[item] = result;
            return result;
        }

    public:
        explicit BitsConst(const TristateNodeIndex& nodes) {
            // The value of each net's driver, null for a net with another writer
            nodes.foreach([&](const AstNodeAssign* assignp) {
                const AstVarRef* const refp = VN_CAST(assignp->lhsp(), VarRef);
                const bool whole = refp && VN_IS(assignp, AssignW) && !assignp->timingControlp();
                assignp->lhsp()->foreach([&](const AstNodeVarRef* lhsRefp) {
                    const auto pair
                        = m_valueps.emplace(lhsRefp->varp(), whole ? assignp->rhsp() : nullptr);
                    if (!pair.second) pair.first->second = nullptr;
                });
            });
            nodes.foreach([&](const AstPin* pinp) {
                if (!pinp->exprp() || !pinp->modVarp() || !pinp->modVarp()->isWritable()) return;
                pinp->exprp()->foreach(
                    [&](const AstNodeVarRef* refp) { m_valueps[refp->varp()] = nullptr; });
            });
            nodes.foreach([&](const AstAlias* aliasp) {
                aliasp->foreach(
                    [&](const AstNodeVarRef* refp) { m_valueps[refp->varp()] = nullptr; });
            });
        }
        bool operator()(const AstVar* varp) {
            for (int bit = 0; bit < varp->width(); ++bit) {
                if (!bitConst(varp, bit)) return false;
            }
            return true;
        }
    };
    // Find the variables whose value may hold a z, see m_zCapableps: those a z reaches by value
    // from a z of its own (see passesZ), an undriven net, an unconnected input or inout port, or
    // a port of the top, through continuous and procedural assignments, forces, initial
    // values, port connections, aliases and hierarchical references. One walk of the
    // value-flow graph from those sources, linear in its size.
    void findZCapable(AstNetlist* netlistp, const TristateNodeIndex& nodes) {
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> succsp;
        std::unordered_set<const AstVar*> drivenps;
        std::vector<const AstVar*> sourceps;
        // Variables a value that is not z drives, other than through the value-flow graph
        std::vector<const AstVar*> originps;
        // Nets an inout connection or an alias joins into one net, which is driven if one of
        // them is: union-find over their indices
        std::unordered_map<const AstVar*, size_t> indexps;
        std::vector<size_t> parents;
        const auto indexOf = [&](const AstVar* varp) {
            const auto pair = indexps.emplace(varp, parents.size());
            if (pair.second) parents.push_back(parents.size());
            return pair.first->second;
        };
        const auto rootOf = [&](size_t index) {
            while (parents[index] != index) {
                parents[index] = parents[parents[index]];
                index = parents[index];
            }
            return index;
        };
        const auto join = [&](const AstVar* ap, const AstVar* bp) {
            const size_t aRoot = rootOf(indexOf(ap));
            const size_t bRoot = rootOf(indexOf(bp));
            if (aRoot != bRoot) parents[aRoot] = bRoot;
        };
        // The value of srcp drives each variable of dstps: through one junction per value, so a
        // wide assignment costs its operands, not their product
        std::vector<std::vector<const AstVar*>> junctionDstps;
        std::unordered_map<const AstVar*, std::vector<size_t>> junctionsp;
        const auto flows = [&](const AstNode* srcp, const std::vector<const AstVar*>& dstps) {
            std::vector<const AstVar*> readps;
            std::unordered_set<const AstVar*> seenps;
            const bool z = passesZ(srcp, [&](const AstVar* varp) {
                if (seenps.emplace(varp).second) readps.push_back(varp);
            });
            for (const AstVar* const varp : dstps) {
                if (!m_ifaceGuard || !VN_IS(srcp->backp(), AssignForce)) drivenps.emplace(varp);
                if (z) sourceps.push_back(varp);
                if (!z && readps.empty()) originps.push_back(varp);
            }
            if (readps.empty()) return;
            const size_t junction = junctionDstps.size();
            junctionDstps.push_back(dstps);
            for (const AstVar* const readVarp : readps) junctionsp[readVarp].push_back(junction);
        };
        const auto varsOf = [](const AstNode* nodep) {
            std::vector<const AstVar*> varps;
            nodep->foreach([&](const AstNodeVarRef* refp) { varps.push_back(refp->varp()); });
            return varps;
        };
        nodes.foreach([&](const AstNodeAssign* assignp) {
            flows(assignp->rhsp(), varsOf(assignp->lhsp()));
            // A strength of highz0 or highz1 drives z for that value
            if (m_ifaceGuard && drivesHighz(assignp)) {
                for (const AstVar* const varp : varsOf(assignp->lhsp())) sourceps.push_back(varp);
            }
        });
        nodes.foreach([&](const AstPull* pullp) {
            for (const AstVar* const varp : varsOf(pullp->lhsp())) {
                drivenps.emplace(varp);
                originps.push_back(varp);
            }
        });
        nodes.foreach([&](const AstAlias* aliasp) {
            const std::vector<const AstVar*> itemps = varsOf(aliasp);
            for (size_t i = 1; i < itemps.size(); ++i) {
                succsp[itemps[i - 1]].push_back(itemps[i]);
                succsp[itemps[i]].push_back(itemps[i - 1]);
                join(itemps[i - 1], itemps[i]);
            }
        });
        nodes.foreach([&](const AstVar* varp) {
            if (const AstNode* const valuep = varp->valuep()) flows(valuep, {varp});
        });
        // Copies of a static task's arguments in its module, which look like input ports of it
        std::unordered_set<const AstVar*> argCopyps;
        if (m_ifaceGuard) {
            nodes.foreach([&](const AstNodeAssign* assignp) {
                const AstVarRef* const lhsRefp = VN_CAST(assignp->lhsp(), VarRef);
                const AstVarRef* const rhsRefp = VN_CAST(assignp->rhsp(), VarRef);
                if (lhsRefp && rhsRefp && lhsRefp->varp()->direction() == VDirection::INPUT
                    && !lhsRefp->varp()->isFuncLocal() && rhsRefp->varp()->isFuncLocal()) {
                    argCopyps.emplace(lhsRefp->varp());
                }
            });
        }
        // The inputs and inouts of each module, found once per module, not once per instance
        std::unordered_map<const AstNodeModule*, std::vector<const AstVar*>> inputsp;
        const auto inputsOf = [&](const AstNodeModule* modp) -> const std::vector<const AstVar*>& {
            const auto pair = inputsp.emplace(modp, std::vector<const AstVar*>{});
            if (pair.second) {
                for (const AstNode* stmtp = modp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                    const AstVar* const varp = VN_CAST(stmtp, Var);
                    if (varp && varp->isIO() && (!varp->isWritable() || varp->isInout())) {
                        pair.first->second.push_back(varp);
                    }
                }
            }
            return pair.first->second;
        };
        nodes.foreach([&](const AstCell* cellp) {
            std::unordered_set<const AstVar*> connectedps;
            for (const AstPin* pinp = cellp->pinsp(); pinp; pinp = VN_AS(pinp->nextp(), Pin)) {
                const AstVar* const portp = pinp->modVarp();
                if (!portp || !pinp->exprp()) continue;
                connectedps.emplace(portp);
                if (portp->isInout()) {
                    // An inout joins its connection: their values flow both ways, and either is
                    // driven by the drivers of both
                    std::vector<const AstVar*> readps;
                    const bool z = passesZ(pinp->exprp(),
                                           [&](const AstVar* varp) { readps.push_back(varp); });
                    if (z) sourceps.push_back(portp);
                    for (const AstVar* const varp : varsOf(pinp->exprp())) {
                        succsp[portp].push_back(varp);
                        join(portp, varp);
                    }
                    for (const AstVar* const varp : readps) succsp[varp].push_back(portp);
                } else if (portp->isWritable()) {
                    for (const AstVar* const varp : varsOf(pinp->exprp())) {
                        drivenps.emplace(varp);
                        succsp[portp].push_back(varp);
                    }
                } else {
                    flows(pinp->exprp(), {portp});
                }
            }
            // An input or inout left unconnected is z
            for (const AstVar* const varp : inputsOf(cellp->modp())) {
                if (!connectedps.count(varp) && !argCopyps.count(varp)) sourceps.push_back(varp);
            }
        });
        // Whether a net joined to varp is driven
        std::unordered_set<size_t> drivenRootps;
        for (const AstVar* const varp : drivenps) {
            const auto it = indexps.find(varp);
            if (it != indexps.end()) drivenRootps.emplace(rootOf(it->second));
        }
        const auto joinDriven = [&](const AstVar* varp) {
            const auto it = indexps.find(varp);
            return it != indexps.end() && drivenRootps.count(rootOf(it->second));
        };
        for (AstNode* modp = netlistp->modulesp(); modp; modp = modp->nextp()) {
            const AstNodeModule* const nodeModp = VN_AS(modp, NodeModule);
            for (const AstNode* stmtp = nodeModp->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                const AstVar* const varp = VN_CAST(stmtp, Var);
                if (!varp) continue;
                if (argCopyps.count(varp)) {
                    originps.push_back(varp);
                    continue;
                }
                // A port of the top is driven from outside; a net driven nowhere is z
                if ((varp->isIO() && nodeModp->level() <= DESIGN_TOP_LEVEL)
                    || (varp->isNet() && !drivenps.count(varp) && !joinDriven(varp))) {
                    sourceps.push_back(varp);
                }
                // A variable holds the values written to it, never z unless written one
                if (!varp->isNet() || (varp->isIO() && nodeModp->level() <= DESIGN_TOP_LEVEL)) {
                    originps.push_back(varp);
                }
            }
        }
        // A net that no value other than its own initial z reaches, e.g. in a loop of nets
        // with no other driver, keeps that z. A value drives its nets once every variable whose
        // bits it passes on is driven, as a condition may select, and a concatenation passes, any
        // of them; or once each of its bits comes from a constant, see bitsConst
        {
            std::unordered_set<const AstVar*> originatedps{originps.begin(), originps.end()};
            std::vector<size_t> junctionPending(junctionDstps.size(), 0);
            for (const auto& pair : junctionsp) {
                for (const size_t junction : pair.second) ++junctionPending[junction];
            }
            const auto originate = [&]() {
                while (!originps.empty()) {
                    const AstVar* const varp = originps.back();
                    originps.pop_back();
                    const auto it = succsp.find(varp);
                    if (it != succsp.end()) {
                        for (const AstVar* const succp : it->second) {
                            if (originatedps.emplace(succp).second) originps.push_back(succp);
                        }
                    }
                    const auto jit = junctionsp.find(varp);
                    if (jit == junctionsp.end()) continue;
                    for (const size_t junction : jit->second) {
                        if (--junctionPending[junction]) continue;
                        for (const AstVar* const succp : junctionDstps[junction]) {
                            if (originatedps.emplace(succp).second) originps.push_back(succp);
                        }
                    }
                }
            };
            originate();
            BitsConst bitsConst{nodes};
            for (const AstVar* const varp : drivenps) {
                if (varp->isNet() && !originatedps.count(varp) && bitsConst(varp)
                    && originatedps.emplace(varp).second) {
                    originps.push_back(varp);
                    originate();
                }
            }
            for (const AstVar* const varp : drivenps) {
                if (varp->isNet() && !originatedps.count(varp)) sourceps.push_back(varp);
            }
        }
        // A variable of a two-state type never holds z
        const auto canHoldZ = [this](const AstVar* varp) {
            const AstNodeDType* const dtypep = varp->dtypep()->skipRefp();
            // An unpacked structure or union may have a four-state member
            return dtypep->isFourstate() || (m_ifaceGuard && !dtypep->isIntegralOrPacked());
        };
        for (const AstVar* const varp : sourceps) {
            if (canHoldZ(varp)) m_zCapableps.emplace(varp);
        }
        std::vector<const AstVar*> pendingps{m_zCapableps.begin(), m_zCapableps.end()};
        std::vector<bool> junctionDone(junctionDstps.size(), false);
        const auto reach = [&](const AstVar* succp) {
            if (canHoldZ(succp) && m_zCapableps.emplace(succp).second) pendingps.push_back(succp);
        };
        while (!pendingps.empty()) {
            const AstVar* const varp = pendingps.back();
            pendingps.pop_back();
            const auto it = succsp.find(varp);
            if (it != succsp.end()) {
                for (const AstVar* const succp : it->second) reach(succp);
            }
            const auto jit = junctionsp.find(varp);
            if (jit == junctionsp.end()) continue;
            for (const size_t junction : jit->second) {
                if (junctionDone[junction]) continue;
                junctionDone[junction] = true;
                for (const AstVar* const succp : junctionDstps[junction]) reach(succp);
            }
        }
    }
    // Whether nodep's value is that of a net a z reaches through the design, whose enable
    // newDrivenNetEnp forms (a variable's z is resolved where it is written)
    bool readsZCapableNet(const AstNode* nodep) const {
        bool zNet = false;
        passesZ(nodep, [&](const AstVar* varp) {
            if (varp->isNet() && m_zCapableps.count(varp)) zNet = true;
        });
        return zNet;
    }
    // Whether nodep's value may pass on a z, see findZCapable
    bool readsZCapable(const AstNode* nodep) const {
        bool readZ = false;
        const bool ownZ = passesZ(nodep, [&](const AstVar* varp) {
            if (m_zCapableps.count(varp)) readZ = true;
        });
        return ownZ || readZ;
    }
    // Unless otherwise rejected already, reject the forces no enable here models, before any
    // node they name is lowered: in source order, as the checks find them in hash order, each
    // once
    void reportUnmodeledForces() {
        if (V3Error::errorCount()) return;
        std::unordered_set<const AstNode*> guardedps;
        for (const auto& item : m_guardedForces) guardedps.emplace(std::get<0>(item));
        if (m_ifaceGuard) {
            m_unmodeledForces.insert(m_unmodeledForces.end(), m_guardedForces.begin(),
                                     m_guardedForces.end());
        }
        using Unmodeled = std::tuple<const AstNode*, const char*, const AstVar*>;
        const auto compare = [](const Unmodeled& ap, const Unmodeled& bp) {
            const int cmp
                = std::get<0>(ap)->fileline()->operatorCompare(*std::get<0>(bp)->fileline());
            if (cmp != 0) return cmp;
            const int whatCmp = std::strcmp(std::get<1>(ap), std::get<1>(bp));
            if (whatCmp != 0) return whatCmp;
            return std::get<2>(ap)->name().compare(std::get<2>(bp)->name());
        };
        std::stable_sort(
            m_unmodeledForces.begin(), m_unmodeledForces.end(),
            [&](const Unmodeled& ap, const Unmodeled& bp) { return compare(ap, bp) < 0; });
        m_unmodeledForces.erase(std::unique(m_unmodeledForces.begin(), m_unmodeledForces.end(),
                                            [&](const Unmodeled& ap, const Unmodeled& bp) {
                                                return compare(ap, bp) == 0;
                                            }),
                                m_unmodeledForces.end());
        for (const auto& item : m_unmodeledForces) {
            const AstVar* const forcedp = std::get<2>(item);
            const AstNode* const nodep = std::get<0>(item);
            const char* suggestp = nullptr;
            if (!std::strcmp(std::get<1>(item), FORCE_INTO_STRENGTHS)) {
                suggestp = "drive the net at one strength, with the weaker driver's value where"
                           " the forced net is 'z";
            } else if (!std::strcmp(std::get<1>(item), FORCE_RELEASED_ELSEWHERE)) {
                suggestp = "release it by the name that was forced";
            }
            string suggest = suggestp ? suggestp : "";
            if (guardedps.count(nodep) && isIfaceVar(forcedp)
                && (!std::strcmp(std::get<1>(item), FORCE_NOT_PLAIN)
                    || !std::strcmp(std::get<1>(item), FORCE_HIER_DRIVEN))) {
                // One variable of the interface is that of all its instances
                const auto pinIt = std::find_if(
                    m_ifaceInoutPins.begin(), m_ifaceInoutPins.end(),
                    [&](const IfaceInoutPin& pin) { return pin.m_pinp->modVarp() == forcedp; });
                const string name = pinIt == m_ifaceInoutPins.end()
                                        ? "it is of"
                                        : pinIt->m_cellModp->prettyNameQ();
                suggest = "connect every instance of interface " + name
                          + " to one plain net and drive that net, or force an instance of a copy"
                            " of it under another name (copy the interfaces inside it, too)";
            }
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Force of "
                              << (forcedp->isIO() ? "port " : "net ") << forcedp->prettyNameQ()
                              << " whose value passes " << std::get<1>(item) << "."
                              << (!suggest.empty()
                                      ? "\n" + nodep->warnMore() + "... Suggest " + suggest
                                      : ""));
        }
        m_unmodeledForces.clear();
    }
    // Find the variables a force that may run targets: forces only in a task or function never
    // called are dormant
    void findLiveForces(AstNetlist* netlistp, const TristateNodeIndex& nodes) {
        std::unordered_set<const AstNodeFTask*> calledps;
        nodes.foreach([&](const AstNodeFTaskRef* refp) {
            if (refp->taskp()) calledps.emplace(refp->taskp());
        });
        std::unordered_set<const AstNodeStmt*> dormantps;
        nodes.foreach([&](const AstNodeFTask* ftaskp) {
            if (calledps.count(ftaskp)) return;
            ftaskp->foreach([&](const AstNodeStmt* stmtp) {
                if (VN_IS(stmtp, AssignForce) || VN_IS(stmtp, Release)) dormantps.emplace(stmtp);
            });
        });
        netlistp->foreach([&](const AstRelease* releasep) {
            if (dormantps.count(releasep)) return;
            const AstNodeVarRef* const refp = forceTargetRefp(releasep->lhsp());
            if (!refp || !m_ifaceNamedps.count(refp->varp())) return;
            m_liveReleasedps.emplace(refp->varp(), releasep);
        });
        nodes.foreach([&](AstAssignForce* forcep) {
            if (dormantps.count(forcep)) return;
            if (const AstNodeVarRef* const refp = forceTargetRefp(forcep->lhsp())) {
                m_liveForcedps.emplace(refp->varp());
            }
        });
    }
    // Find the forced input ports fed from an inout port each connection of which reads, through
    // nets of its module with continuous drivers of whole nets or constant selects, only ports,
    // variables and constants, through operators passing their high impedance on: their enable
    // is formed from the connection's. With 'scoped', once m_ifaceScopeps is known, the input
    // ports of modules in it instead, and the nets an output that passes one on drives.
    void findFormedRemotes(const TristateNodeIndex& nodes, bool scoped = false) {
        std::unordered_map<const AstVar*, std::vector<const AstAssignW*>> writersp;
        nodes.foreach([&](const AstAssignW* assignp) {
            assignp->lhsp()->foreach(
                [&](const AstNodeVarRef* refp) { writersp[refp->varp()].push_back(assignp); });
        });
        std::unordered_set<const AstVar*> aliasedps;
        nodes.foreach([&](const AstAlias* aliasp) {
            aliasp->foreach([&](const AstNodeVarRef* refp) { aliasedps.emplace(refp->varp()); });
        });
        // The output pins connecting each variable, with their cells, and each cell's pins by
        // port
        std::unordered_map<const AstVar*, std::vector<std::pair<const AstCell*, const AstPin*>>>
            outPinsp;
        std::unordered_map<const AstCell*, std::unordered_map<const AstVar*, const AstPin*>>
            cellPinsp;
        // With 'scoped', nets joined to an inout port of an interface, whose resolution forms it
        std::unordered_set<const AstVar*> resolvedps;
        if (scoped) {
            for (const IfaceInoutPin& pin : m_ifaceInoutPins) {
                if (const AstVarRef* const refp = VN_CAST(pin.m_pinp->exprp(), VarRef)) {
                    resolvedps.emplace(refp->varp());
                }
            }
        }
        nodes.foreach([&](const AstCell* cellp) {
            auto& pinsp = cellPinsp[cellp];
            for (const AstPin* pinp = cellp->pinsp(); pinp; pinp = VN_AS(pinp->nextp(), Pin)) {
                if (!pinp->modVarp()) continue;
                pinsp.emplace(pinp->modVarp(), pinp);
                const AstVarRef* const refp = VN_CAST(pinp->exprp(), VarRef);
                if (refp && pinp->modVarp()->isWritable()) {
                    outPinsp[refp->varp()].emplace_back(cellp, pinp);
                }
            }
        });
        // Whether a connection checked reads an output of an instance driven by an output of an
        // instance inside it
        bool nestedOutput = false;
        // Nets on the path being checked, which a combinational loop would revisit, and the
        // result for each net checked, so a net reached on several paths is checked once
        std::unordered_set<const AstVar*> onPathps;
        std::unordered_map<const AstVar*, bool> netFormedps;
        // Of those, the nets that read an output an instance inside its instance drives
        std::unordered_set<const AstVar*> netNestedps;
        // Each net formed through a forwarded output, see m_forwardedNetps
        std::unordered_set<const AstVar*> forwardedps;
        std::function<bool(const AstNode*)> formed;
        std::function<bool(const AstVar*)> netFormed;
        // Whether varp, a net no continuous assignment drives, is driven only by an output of an
        // instance that assigns it a port of the instance of the output's width, as
        // setForwardedOutputEn takes it, with that port's connection formed
        const auto forwardedFormed = [&](const AstVar* varp) {
            const auto pit = outPinsp.find(varp);
            if (pit == outPinsp.end() || pit->second.size() != 1 || varp->isForced()) {
                return false;
            }
            const AstCell* const outCellp = pit->second.front().first;
            const AstVar* const outPortp = pit->second.front().second->modVarp();
            const auto oit = writersp.find(outPortp);
            if (oit == writersp.end()) {
                // An output an instance inside that instance drives carries no enable
                if (outPinsp.count(outPortp) && m_zCapableps.count(outPortp)) {
                    nestedOutput = true;
                }
                return false;
            }
            if (oit->second.size() != 1) return false;
            const AstAssignW* const assignp = oit->second.front();
            // An output with a z of its own has a separate enable
            if (scoped && VN_IS(assignp->lhsp(), VarRef) && !assignp->strengthSpecp()
                && passesZ(assignp->rhsp(), [](const AstVar*) {})) {
                return true;
            }
            const AstVarRef* const srcRefp = VN_CAST(assignp->rhsp(), VarRef);
            const AstVar* const srcp = srcRefp ? srcRefp->varp() : nullptr;
            if (!VN_IS(assignp->lhsp(), VarRef) || assignp->strengthSpecp()
                || assignp->timingControlp() || !srcp || !srcp->isIO()
                || (srcp->isWritable() && !srcp->isInout()) || srcp->isForced()
                || outPortp->isForced() || srcp->width() != outPortp->width()
                || !outPortp->dtypep()->skipRefp()->isIntegralOrPacked()
                || !srcp->dtypep()->skipRefp()->isFourstate()) {
                return false;
            }
            const auto& pinsp = cellPinsp[outCellp];
            const auto sit = pinsp.find(srcp);
            if (sit == pinsp.end() || !sit->second->exprp() || !formed(sit->second->exprp())) {
                return false;
            }
            forwardedps.emplace(varp);
            return true;
        };
        // Whether varp, a net, reads only formed values, see formed; memoized
        netFormed = [&](const AstVar* varp) -> bool {
            const auto mit = netFormedps.find(varp);
            if (mit != netFormedps.end()) {
                if (netNestedps.count(varp)) nestedOutput = true;
                return mit->second;
            }
            if (resolvedps.count(varp)) {
                netFormedps.emplace(varp, true);
                return true;
            }
            if (aliasedps.count(varp) || varp->delayp()) {
                netFormedps.emplace(varp, false);
                return false;
            }
            // A net on the current path is part of a loop; not memoized, as its result is not
            // yet known
            if (!onPathps.emplace(varp).second) return false;
            bool result = true;
            const bool nestedBefore = nestedOutput;
            nestedOutput = false;
            const auto it = writersp.find(varp);
            if (it == writersp.end()) {
                result = forwardedFormed(varp);
            } else {
                for (const AstAssignW* const assignp : it->second) {
                    const AstSel* const selp = VN_CAST(assignp->lhsp(), Sel);
                    if (assignp->strengthSpecp() || assignp->timingControlp()
                        || !(selp ? VN_IS(selp->lsbp(), Const) : VN_IS(assignp->lhsp(), VarRef))
                        || (!selp && it->second.size() > 1) || !formed(assignp->rhsp())) {
                        result = false;
                        break;
                    }
                }
                if (result && it->second.size() > 1 && !slicesAgree(it->second)) result = false;
            }
            onPathps.erase(varp);
            netFormedps.emplace(varp, result);
            // cppcheck-suppress knownConditionTrueFalse  // Set by formed, through the capture
            if (nestedOutput) netNestedps.emplace(varp);
            nestedOutput = nestedOutput || nestedBefore;
            return result;
        };
        formed = [&](const AstNode* nodep) -> bool {
            if (VN_IS(nodep, Const)) return true;
            if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
                const AstVar* const varp = refp->varp();
                // A forced port with a force domain is read with its enable
                if (varp->isIO()) {
                    return !varp->isForced()
                           || (!m_remoteInputps.count(varp) && !m_remoteInoutps.count(varp));
                }
                // A variable continuous assignments drive with a z is no net with an enable
                if (!varp->isNet()) return !writersp.count(varp) || !m_zCapableps.count(varp);
                return netFormed(varp);
            }
            if (const AstSel* const selp = VN_CAST(nodep, Sel)) {
                return VN_IS(selp->lsbp(), Const) && formed(selp->fromp());
            }
            if (const AstConcat* const concatp = VN_CAST(nodep, Concat)) {
                return formed(concatp->lhsp()) && formed(concatp->rhsp());
            }
            if (const AstReplicate* const repp = VN_CAST(nodep, Replicate)) {
                return VN_IS(repp->countp(), Const) && formed(repp->srcp());
            }
            if (const AstExtend* const extendp = VN_CAST(nodep, Extend)) {
                return formed(extendp->lhsp());
            }
            if (const AstExtendS* const extendp = VN_CAST(nodep, ExtendS)) {
                return formed(extendp->lhsp());
            }
            if (const AstCond* const condp = VN_CAST(nodep, Cond)) {
                return condp->condp()->isPure() && formed(condp->thenp())
                       && formed(condp->elsep());
            }
            if (const AstNodeStream* const streamp = VN_CAST(nodep, NodeStream)) {
                return VN_IS(streamp->rhsp(), Const) && formed(streamp->lhsp());
            }
            return false;
        };
        // Check, without recursing, the nets rootp reads through other nets and forwarded
        // outputs, deepest first, so formed finds each already checked
        const auto prefill = [&](const AstNode* rootp) {
            std::vector<std::pair<const AstVar*, bool>> pendingNets;
            std::unordered_set<const AstVar*> seenps;
            const auto pushRefs = [&](const AstNode* nodep) {
                nodep->foreach([&](const AstVarRef* refp) {
                    const AstVar* const varp = refp->varp();
                    if (varp->isNet() && !varp->isIO() && !netFormedps.count(varp)
                        && seenps.emplace(varp).second) {
                        pendingNets.emplace_back(varp, false);
                    }
                });
            };
            pushRefs(rootp);
            while (!pendingNets.empty()) {
                const AstVar* const varp = pendingNets.back().first;
                if (pendingNets.back().second) {
                    pendingNets.pop_back();
                    if (!netFormedps.count(varp)) netFormed(varp);
                    continue;
                }
                pendingNets.back().second = true;
                const auto it = writersp.find(varp);
                if (it != writersp.end()) {
                    for (const AstAssignW* const assignp : it->second) pushRefs(assignp->rhsp());
                    continue;
                }
                const auto pit = outPinsp.find(varp);
                if (pit == outPinsp.end() || pit->second.size() != 1) continue;
                const AstVar* const outPortp = pit->second.front().second->modVarp();
                const auto oit = writersp.find(outPortp);
                if (oit == writersp.end() || oit->second.size() != 1) continue;
                const AstVarRef* const srcRefp = VN_CAST(oit->second.front()->rhsp(), VarRef);
                if (!srcRefp) continue;
                const auto& pinsp = cellPinsp[pit->second.front().first];
                const auto sit = pinsp.find(srcRefp->varp());
                if (sit != pinsp.end() && sit->second->exprp()) pushRefs(sit->second->exprp());
            }
        };
        if (scoped) {
            nodes.foreach([&](const AstPin* pinp) {
                const AstVar* const portp = pinp->modVarp();
                if (!portp || !pinp->exprp() || isIfaceVar(portp)) return;
                if (portp->declDirection() == VDirection::INPUT) {
                    if (!readsZCapable(pinp->exprp())) return;
                    prefill(pinp->exprp());
                    if (!formed(pinp->exprp())) m_ifaceUnformedps.emplace(portp);
                } else if (portp->declDirection() == VDirection::OUTPUT) {
                    const AstVarRef* const refp = VN_CAST(pinp->exprp(), VarRef);
                    if (!refp || !m_zCapableps.count(portp)) return;
                    prefill(refp);
                    if (!formed(refp)) m_ifaceUnformedps.emplace(refp->varp());
                }
            });
            for (const AstVar* const varp : forwardedps) {
                if (netFormedps[varp]) m_forwardedNetps.emplace(varp);
            }
            return;
        }
        std::unordered_map<const AstVar*, bool> portps;
        std::unordered_map<const AstVar*, bool> unformedps;  // See m_unformedForcedps
        nodes.foreach([&](const AstPin* pinp) {
            const AstVar* const portp = pinp->modVarp();
            if (!portp || !portp->isForced()) return;
            // An input with no force domain of its own, each connection of which may carry a z
            // through drivers whose enables are not formed, reads the enables of its connections
            // as an input that is not forced does
            if (!m_remoteInputps.count(portp) && !m_remoteInoutps.count(portp)) {
                if (!portp->isInput()) return;
                bool unformed = false;
                if (pinp->exprp() && readsZCapable(pinp->exprp())) {
                    prefill(pinp->exprp());
                    unformed = !formed(pinp->exprp());
                }
                const auto it = unformedps.emplace(portp, unformed);
                if (!unformed) it.first->second = false;
                return;
            }
            if (pinp->exprp()) prefill(pinp->exprp());
            nestedOutput = false;
            const bool ok = pinp->exprp() && formed(pinp->exprp());
            const auto it = portps.emplace(portp, ok);
            if (!ok) it.first->second = false;
            // cppcheck-suppress knownConditionTrueFalse  // Set by formed, through the capture
            if (nestedOutput && m_remoteInputps.count(portp)) {
                m_unmodeledForces.emplace_back(pinp, "through outputs of nested instances", portp);
            }
        });
        for (const auto& pair : unformedps) {
            if (pair.second) m_unformedForcedps.emplace(pair.first);
        }
        for (const auto& pair : portps) {
            if (pair.second) m_formedRemoteps.emplace(pair.first);
        }
        // Only nets a formed port's connections read
        for (const AstVar* const varp : forwardedps) {
            if (netFormedps[varp]) m_forwardedNetps.emplace(varp);
        }
    }
    // Whether a force of varp, an input port fed from an inout port, forces its carried enable:
    // when every force of it has a value that is never z
    bool forcesCarriedEn(const AstVar* varp) const {
        return m_remoteInputps.count(varp) && !m_zForcedps.count(varp);
    }
    // Reference under the constant selects of a force/release target, else nullptr. V3Const
    // already split concatenated targets.
    static AstNodeVarRef* forceTargetRefp(AstNodeExpr* lhsp) {
        while (AstSel* const selp = VN_CAST(lhsp, Sel)) lhsp = selp->fromp();
        return VN_CAST(lhsp, NodeVarRef);
    }
    static bool isRepeatableForceIndex(AstNodeExpr* const indexp) {
        return indexp->isRepeatable()
               && !indexp->exists([](const AstNodeFTaskRef*) { return true; });
    }
    static AstNodeVarRef* forceRhsRefp(AstNodeExpr* rhsp) {
        while (const AstSel* const selp = VN_CAST(rhsp, Sel)) {
            // DATA and ENABLE each evaluate the index, so it must give the same value each
            // time. A call is not followed into its function body, so none is accepted.
            if (!isRepeatableForceIndex(selp->lsbp())) return nullptr;
            rhsp = selp->fromp();
        }
        return VN_CAST(rhsp, NodeVarRef);
    }
    // Give a forced inout port a new input for the enable of the net it connects to, and a
    // forced input net port that may be one net with its connections its own enable, which they
    // drive
    void createResolvedEnVarp(AstVar* varp, const std::unordered_set<const AstVar*>& inputps) {
        if (inputps.count(varp)) {
            m_varAux(varp).resolvedEnVarp = getCreateEnVarp(varp, false, m_modp);
            return;
        }
        // A driver through an interface reference is not part of the parent net resolver
        if (VN_IS(m_modp, Iface)
            && (!inIfaceScope(varp) || m_unresolvedWriterps.count(varp)
                || m_ifaceDomainlessps.count(varp))) {
            return;
        }
        if (m_modp->level() <= DESIGN_TOP_LEVEL || !varp->isInout() || !varp->isForced()
            || varp->isForceable() || !varp->dtypep()->skipRefp()->isIntegralOrPacked()
            || m_remoteInoutps.count(varp)) {
            return;
        }
        AstVar* const newp
            = new AstVar{varp->fileline(), VVarType::MODULETEMP, varp->name() + "__ren", varp};
        newp->varType2In();
        m_modp->addStmtsp(newp);
        m_varAux(varp).resolvedEnVarp = newp;
        if (VN_IS(m_modp, Iface)) m_forcedIfacePorts = true;
    }
    // Find m_neverZArgps and m_neverZForceps
    void findNeverZArgs(const TristateNodeIndex& nodes) {
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> passedps;  // To others
        std::vector<const AstVar*> zArgps;
        nodes.foreach([&](const AstNodeFTask* ftaskp) {
            const bool known
                = !ftaskp->isVirtual() && !ftaskp->dpiExport() && !ftaskp->dpiImport();
            for (const AstNode* stmtp = ftaskp->declsp(); stmtp; stmtp = stmtp->nextp()) {
                const AstVar* const varp = VN_CAST(stmtp, Var);
                if (!varp || varp->direction() != VDirection::INPUT) continue;
                if (known && !m_zCapableps.count(varp)) {
                    m_neverZArgps.emplace(varp);
                } else {
                    zArgps.push_back(varp);
                }
            }
        });
        nodes.foreach([&](const AstNodeFTaskRef* callp) {
            if (!callp->taskp()) return;
            const AstNode* stmtp = callp->taskp()->declsp();
            for (const AstArg* argp = callp->argsp(); argp; argp = VN_AS(argp->nextp(), Arg)) {
                // V3Width put the arguments in the order of the ports
                while (stmtp && !(VN_IS(stmtp, Var) && VN_AS(stmtp, Var)->isIO())) {
                    stmtp = stmtp->nextp();
                }
                if (!stmtp) break;
                const AstVar* const portp = VN_AS(stmtp, Var);
                stmtp = stmtp->nextp();
                if (!argp->exprp()) continue;
                bool readZ = false;
                const bool ownZ = passesZ(argp->exprp(), [&](const AstVar* varp) {
                    readZ |= m_zCapableps.count(varp) != 0;
                    if (varp->isFuncLocal()) passedps[varp].push_back(portp);
                });
                if (ownZ || readZ) zArgps.push_back(portp);
            }
        });
        // A static task's argument is copied to a variable of the module, a port to findZCapable
        std::unordered_map<const AstVar*, const AstNodeAssign*> copiesp;
        nodes.foreach([&](const AstNodeAssign* assignp) {
            const AstVarRef* const lhsRefp = VN_CAST(assignp->lhsp(), VarRef);
            const AstVarRef* const rhsRefp = VN_CAST(assignp->rhsp(), VarRef);
            const AstVar* const lhsVarp = lhsRefp ? lhsRefp->varp() : nullptr;
            if (!lhsVarp || !lhsVarp->isIO() || !lhsVarp->lifetime().isStatic() || !rhsRefp
                || !rhsRefp->varp()->isFuncLocal()) {
                return;
            }
            copiesp.emplace(lhsVarp, assignp);
            m_neverZArgps.emplace(lhsVarp);
            passedps[rhsRefp->varp()].push_back(lhsVarp);
        });
        nodes.foreach([&](const AstNodeAssign* assignp) {
            assignp->lhsp()->foreach([&](const AstNodeVarRef* refp) {
                const auto it = copiesp.find(refp->varp());
                if (it != copiesp.end() && it->second != assignp) zArgps.push_back(refp->varp());
            });
        });
        while (!zArgps.empty()) {
            const AstVar* const varp = zArgps.back();
            zArgps.pop_back();
            m_neverZArgps.erase(varp);
            const auto it = passedps.find(varp);
            if (it == passedps.end()) continue;
            zArgps.insert(zArgps.end(), it->second.begin(), it->second.end());
            passedps.erase(it);
        }
        // Input ports each instance connects to a value that is never z
        const auto mayBeZ = [&](const AstNodeExpr* exprp, const auto& neverZps) {
            bool readZ = false;
            const bool ownZ = passesZ(exprp, [&](const AstVar* varp) {
                readZ |= varp->isNet() ? !neverZps.count(varp)
                                       : ((varp->isIO() || m_zCapableps.count(varp))
                                          && !m_neverZArgps.count(varp) && !neverZps.count(varp));
            });
            return ownZ || readZ;
        };
        std::unordered_map<const AstVar*, size_t> connections;
        const std::unordered_set<const AstVar*> noneps;
        nodes.foreach([&](const AstPin* pinp) {
            const AstVar* const portp = pinp->modVarp();
            if (!portp || portp->declDirection() != VDirection::INPUT) return;
            if (pinp->exprp() && !mayBeZ(VN_AS(pinp->exprp(), NodeExpr), noneps)) {
                ++connections[portp];
            }
        });
        std::unordered_map<const AstNodeModule*, size_t> instances;
        nodes.foreach([&](const AstCell* cellp) { ++instances[cellp->modp()]; });
        std::unordered_set<const AstVar*> neverZInputps;
        for (const auto& pair : instances) {
            for (const AstNode* stmtp = pair.first->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                const AstVar* const portp = VN_CAST(stmtp, Var);
                if (!portp || portp->isForced() || portp->isForceable()
                    || m_unresolvedWriterps.count(portp)) {
                    continue;
                }
                const auto it = connections.find(portp);
                if (it != connections.end() && it->second == pair.second) {
                    neverZInputps.emplace(portp);
                }
            }
        }
        // Forces of nets of interfaces to a value of no constant, net, variable or argument that
        // may be z
        nodes.foreach([&](const AstAssignForce* forcep) {
            const AstNodeVarRef* const targetp = forceTargetRefp(forcep->lhsp());
            if (!targetp || !m_varAux(targetp->varp()).inIface) return;
            // What a virtual interface reads is not followed
            std::unordered_set<const AstVar*> memberps;
            forcep->rhsp()->foreach([&](const AstMemberRef* refp) {
                const AstVar* const varp = refp->varp();
                if (varp && (varp->isNet() || varp->isIO())) memberps.emplace(varp);
            });
            bool readsMember = false;
            if (!memberps.empty()) {
                ::passesZ(
                    forcep->rhsp(),
                    [&](const AstVar* varp) { readsMember |= memberps.count(varp) != 0; }, true);
            }
            if (!readsMember && !mayBeZ(forcep->rhsp(), neverZInputps)) {
                m_neverZForceps.emplace(forcep);
            }
        });
    }
    void findIfaceInoutPins(AstNetlist* netlistp) {
        for (AstNode* const nodep : netlistp->modulespList()) {
            const AstNodeModule* const modp = VN_AS(nodep, NodeModule);
            modp->foreach([&](const AstCell* cellp) {
                if (!VN_IS(cellp->modp(), Iface)) return;
                for (const AstPin* pinp = cellp->pinsp(); pinp; pinp = VN_AS(pinp->nextp(), Pin)) {
                    const AstVar* const portp = pinp->modVarp();
                    if (portp && portp->declDirection() == VDirection::INOUT && pinp->exprp()) {
                        m_ifaceInoutPins.push_back({pinp, modp, cellp->modp()});
                    }
                }
            });
        }
    }
    // Find m_ifaceInoutPins, m_ifaceNamedps and m_ifaceDomainlessps
    void findIfaceInouts(AstNetlist* netlistp, const TristateNodeIndex& nodes) {
        std::unordered_set<const AstNode*> ftaskStmtps;  // Forces and releases in tasks
        std::vector<const AstVar*> ownForcedNetps;  // Nets of interfaces they force themselves
        nodes.foreach([&](const AstNodeFTask* ftaskp) {
            ftaskp->foreach([&](const AstNodeStmt* stmtp) {
                if (VN_IS(stmtp, AssignForce) || VN_IS(stmtp, Release)) ftaskStmtps.emplace(stmtp);
            });
        });
        std::vector<const AstVar*> pendingps;
        std::unordered_set<const AstVar*> netForcedps;  // Forced to the value of nets or ports
        const auto name = [&](AstNodeStmt* stmtp, AstNodeExpr* lhsp, AstNodeExpr* rhsp) {
            const AstNodeVarRef* const refp = forceTargetRefp(lhsp);
            if (!refp || !m_varAux(refp->varp()).inIface) return;
            AstVar* const varp = refp->varp();
            const bool constZ = rhsp && rhsp->exists([](const AstConst* constp) {
                return constp->num().hasZ();
            });
            if (varp->declDirection() == VDirection::INOUT) {
                if (m_ifaceNamedps.emplace(varp).second) pendingps.push_back(varp);
                if (!ftaskStmtps.count(stmtp)) {
                    m_ifaceNamedInline = m_ifaceGuard = true;
                    m_ifaceScopeSeedps.push_back(varp);
                }
                if (constZ) m_ifaceNamedConstZ = true;
            } else if (varp->isNet() && !varp->isIO()) {
                m_ifaceNamedNetps.emplace(varp);
                if (!ftaskStmtps.count(stmtp)) {
                    // A strength net's force to z was supported before
                    if (constZ && !isStrengthGroupNet(varp)) {
                        m_ifaceGuard = true;
                        m_ifaceScopeSeedps.push_back(varp);
                    }
                    if (VN_IS(refp, VarRef)) ownForcedNetps.push_back(varp);
                }
                if (rhsp) {
                    ::passesZ(rhsp, [&](const AstVar* rhsVarp) {
                        if (rhsVarp->isNet() || rhsVarp->isIO()) netForcedps.emplace(varp);
                    });
                }
                if (rhsp && VN_IS(refp, VarXRef) && !forceExprNeverZ(rhsp)) {
                    m_ifaceXrefZps.emplace(varp);
                }
            }
        };
        netlistp->foreach([&](AstNodeStmt* stmtp) {
            if (AstAssignForce* const forcep = VN_CAST(stmtp, AssignForce)) {
                name(forcep, forcep->lhsp(), forcep->rhsp());
            } else if (AstRelease* const releasep = VN_CAST(stmtp, Release)) {
                name(releasep, releasep->lhsp(), nullptr);
            }
        });
        // Ports with a driver in their interface or through a hierarchical reference
        std::unordered_set<const AstVar*> drivenps;
        std::unordered_set<const AstVar*> selfDrivenps;  // Not by a hierarchical reference
        nodes.foreach([&](const AstNodeAssign* assignp) {
            if (VN_IS(assignp, AssignForce)) return;
            assignp->lhsp()->foreach([&](const AstNodeVarRef* refp) {
                drivenps.emplace(refp->varp());
                if (VN_IS(refp, VarRef)) selfDrivenps.emplace(refp->varp());
            });
        });
        findIfaceInoutPins(netlistp);
        std::unordered_set<const AstVar*> openps;  // Ports some instance leaves open
        std::unordered_set<const AstVar*> relayedps;  // Ports connecting an instance within
        for (AstNode* const nodep : netlistp->modulespList()) {
            const AstNodeModule* const modp = VN_AS(nodep, NodeModule);
            modp->foreach([&](const AstCell* cellp) {
                if (!VN_IS(cellp->modp(), Iface)) return;
                std::unordered_set<const AstVar*> connectedps;
                for (const AstPin* pinp = cellp->pinsp(); pinp; pinp = VN_AS(pinp->nextp(), Pin)) {
                    const AstVar* const portp = pinp->modVarp();
                    if (!portp || portp->declDirection() != VDirection::INOUT || !pinp->exprp()) {
                        continue;
                    }
                    connectedps.emplace(portp);
                    pinp->exprp()->foreach(
                        [&](const AstNodeVarRef* refp) { relayedps.emplace(refp->varp()); });
                }
                for (const AstNode* stmtp = cellp->modp()->stmtsp(); stmtp;
                     stmtp = stmtp->nextp()) {
                    const AstVar* const portp = VN_CAST(stmtp, Var);
                    if (!portp || portp->declDirection() != VDirection::INOUT) continue;
                    m_ifaceDomainlessps.emplace(portp);
                    if (!connectedps.count(portp)) openps.emplace(portp);
                }
            });
        }
        // So is an interface's own force of a net of it that is tristate: joined to an inout port,
        // or with a driver that may be z
        std::unordered_set<const AstVar*> tristateps{relayedps};
        std::unordered_set<const AstVar*> strengthps;
        nodes.foreach([&](const AstAssignW* assignp) {
            assignp->lhsp()->foreach([&](const AstNodeVarRef* refp) {
                if (drivesZ(assignp->rhsp())) tristateps.emplace(refp->varp());
                if (assignp->strengthSpecp()) strengthps.emplace(refp->varp());
            });
        });
        for (const AstVar* const varp : ownForcedNetps) {
            if (tristateps.count(varp) && !strengthps.count(varp)) {
                m_ifaceGuard = true;
                m_ifaceScopeSeedps.push_back(varp);
            }
        }
        // Where this applies, a force of a net of an interface overrides its drivers, resolved or
        // z themselves, net outputs of instances, or none; also one of the interface itself that
        // is always on, for a value that may be z
        std::unordered_set<const AstVar*> outputDrivenps;
        nodes.foreach([&](const AstPin* pinp) {
            const AstVar* const portp = pinp->modVarp();
            if (!portp || !pinp->exprp() || portp->direction() != VDirection::OUTPUT
                || !portp->isNet()) {
                return;
            }
            pinp->exprp()->foreach(
                [&](const AstNodeVarRef* refp) { outputDrivenps.emplace(refp->varp()); });
        });
        for (const AstVar* const varp : m_ifaceNamedNetps) {
            if (strengthps.count(varp) || isStrengthGroupNet(varp)) continue;
            if (m_varAux(varp).ifaceTristate || tristateps.count(varp)
                || outputDrivenps.count(varp) || !drivenps.count(varp)
                || (netForcedps.count(varp) && selfDrivenps.count(varp))) {
                m_ifaceMayOverrideps.emplace(varp);
            }
        }
        // Ports with a force domain: of an instance open and without drivers, or joined to a net,
        // or connected to an outer port that has one; also where a relay makes a connection to
        // other than one plain net, for a force to be reported there
        std::vector<const AstVar*> domainps;
        // A hierarchical reference that drives a port of a relay keeps all of its ports off
        std::unordered_set<const AstVar*> writtenps{m_unresolvedWriterps.begin(),
                                                    m_unresolvedWriterps.end()};
        for (bool changed = true; changed;) {
            changed = false;
            for (const IfaceInoutPin& pin : m_ifaceInoutPins) {
                const AstVar* const portp = pin.m_pinp->modVarp();
                const AstVar* const outerp = VN_IS(pin.m_modp, Iface) ? pin.joinedp() : nullptr;
                if (!outerp || writtenps.count(portp) == writtenps.count(outerp)) continue;
                writtenps.emplace(portp);
                writtenps.emplace(outerp);
                changed = true;
            }
        }
        const auto addDomain = [&](const AstVar* portp) {
            if (writtenps.count(portp)) return;
            if (m_ifaceDomainlessps.erase(portp)) domainps.push_back(portp);
        };
        for (const AstVar* const portp : openps) {
            if (!drivenps.count(portp) && !relayedps.count(portp)) addDomain(portp);
        }
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> innerps;
        for (const IfaceInoutPin& pin : m_ifaceInoutPins) {
            const AstVar* const portp = pin.m_pinp->modVarp();
            const AstVarRef* const refp = VN_CAST(pin.m_pinp->exprp(), VarRef);
            if (!VN_IS(pin.m_modp, Iface)) {
                if (pin.joinedp() || relayedps.count(portp)) addDomain(portp);
            } else if (refp && refp->varp()->declDirection() == VDirection::INOUT) {
                innerps[refp->varp()].push_back(portp);
            } else {
                addDomain(portp);
            }
        }
        for (size_t i = 0; i < domainps.size(); ++i) {
            for (const AstVar* const portp : innerps[domainps[i]]) addDomain(portp);
        }
        // A force through a relay names the ports it joins too
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> relaysp;
        for (const IfaceInoutPin& pin : m_ifaceInoutPins) {
            const AstVar* const netp = VN_IS(pin.m_modp, Iface) ? pin.joinedp() : nullptr;
            if (!netp) continue;
            relaysp[pin.m_pinp->modVarp()].push_back(netp);
            relaysp[netp].push_back(pin.m_pinp->modVarp());
        }
        while (!pendingps.empty()) {
            const AstVar* const varp = pendingps.back();
            pendingps.pop_back();
            for (const AstVar* const relayp : relaysp[varp]) {
                if (m_ifaceNamedps.emplace(relayp).second) pendingps.push_back(relayp);
            }
        }
    }
    // The nets and ports that connections of the inout ports of interfaces, plain or not, link
    // to each other
    std::vector<std::vector<const AstVar*>> ifaceInoutGroups() const {
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> linksp;
        for (const IfaceInoutPin& pin : m_ifaceInoutPins) {
            const AstVar* const portp = pin.m_pinp->modVarp();
            linksp[portp];
            pin.m_pinp->exprp()->foreach([&](const AstNodeVarRef* refp) {
                linksp[portp].push_back(refp->varp());
                linksp[refp->varp()].push_back(portp);
            });
        }
        std::vector<std::vector<const AstVar*>> result;
        std::unordered_set<const AstVar*> seenps;
        for (const IfaceInoutPin& pin : m_ifaceInoutPins) {
            const AstVar* const portp = pin.m_pinp->modVarp();
            if (!seenps.emplace(portp).second) continue;
            std::vector<const AstVar*> groupps{portp};
            for (size_t i = 0; i < groupps.size(); ++i) {
                for (const AstVar* const varp : linksp.at(groupps[i])) {
                    if (seenps.emplace(varp).second) groupps.push_back(varp);
                }
            }
            result.push_back(std::move(groupps));
        }
        return result;
    }
    bool inIfaceScope(const AstVar* varp) const { return m_ifaceScopeps.count(varp) != 0; }
    // Find m_ifaceScopeps from m_ifaceScopeSeedps, m_zCapableps and m_ifaceInoutPins
    void findIfaceScope(const TristateNodeIndex& nodes) {
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> joinsp;  // One net
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> flowsp;  // A value passes
        // From the data input of a gate to its output, whose high impedance the gate decides
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> gatesp;
        const auto link = [](auto& linksp, const AstVar* ap, const AstVar* bp) {
            linksp[ap].push_back(bp);
            linksp[bp].push_back(ap);
        };
        const auto flow = [&](const AstNode* srcp, const AstNode* dstp) {
            // Also of an assignment pattern or read through a virtual interface; not through a
            // call, whose arguments and result are variables, so have no z
            const bool calls = srcp->exists([](const AstNodeFTaskRef*) { return true; });
            const auto reads = [&](const AstVar* varp) {
                if (calls) return;
                dstp->foreach([&](const AstNodeVarRef* dstRefp) {
                    if (dstRefp->access().isWriteOrRW()) link(flowsp, varp, dstRefp->varp());
                });
            };
            ::passesZ(srcp, reads, true);
            const AstBufIf1* const bufp = VN_CAST(srcp, BufIf1);
            foreachValueRef(bufp ? bufp->rhsp() : srcp, [&](const AstNodeVarRef* refp) {
                dstp->foreach([&](const AstNodeVarRef* dstRefp) {
                    if (!dstRefp->access().isWriteOrRW()) return;
                    link(flowsp, refp->varp(), dstRefp->varp());
                    if (bufp) gatesp[refp->varp()].push_back(dstRefp->varp());
                });
            });
        };
        nodes.foreach([&](const AstAssignW* assignp) { flow(assignp->rhsp(), assignp->lhsp()); });
        nodes.foreach([&](const AstAssignForce* forcep) { flow(forcep->rhsp(), forcep->lhsp()); });
        nodes.foreach([&](const AstAlias* aliasp) {
            const AstVar* firstp = nullptr;
            aliasp->foreach([&](const AstNodeVarRef* refp) {
                if (firstp) link(joinsp, firstp, refp->varp());
                firstp = refp->varp();
            });
        });
        nodes.foreach([&](const AstPin* pinp) {
            const AstVar* const portp = pinp->modVarp();
            if (!portp || !pinp->exprp() || pinp->param()) return;
            auto& linksp = portp->declDirection() == VDirection::INOUT ? joinsp : flowsp;
            pinp->exprp()->foreach(
                [&](const AstNodeVarRef* refp) { link(linksp, portp, refp->varp()); });
            pinp->exprp()->foreach([&](const AstMemberRef* refp) {
                if (refp->varp()) link(flowsp, portp, refp->varp());
            });
        });
        m_ifaceScopeps.clear();
        std::vector<const AstVar*> pendingps;
        const auto add = [&](const AstVar* varp) {
            if (m_ifaceScopeps.emplace(varp).second) pendingps.push_back(varp);
        };
        for (const AstVar* const varp : m_ifaceScopeSeedps) add(varp);
        const std::unordered_set<const AstVar*> seedps = m_ifaceScopeps;
        // All nets and inout ports of the interfaces those are of
        nodes.foreach([&](const AstIface* ifacep) {
            std::vector<const AstVar*> varps;
            for (const AstNode* stmtp = ifacep->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                const AstVar* const varp = VN_CAST(stmtp, Var);
                if (!varp
                    || !(varp->declDirection() == VDirection::INOUT
                         || (varp->isNet() && !varp->isIO()))) {
                    continue;
                }
                varps.push_back(varp);
            }
            if (std::none_of(varps.begin(), varps.end(),
                             [&](const AstVar* varp) { return seedps.count(varp) != 0; })) {
                return;
            }
            for (const AstVar* const varp : varps) add(varp);
        });
        const auto carriesZ = [&](const AstVar* varp) {
            return (varp->isNet() || varp->isIO()) && !varp->isFuncLocal()
                   && (m_zCapableps.count(varp) || m_zForcedps.count(varp));
        };
        while (!pendingps.empty()) {
            const AstVar* const varp = pendingps.back();
            pendingps.pop_back();
            const auto joinIt = joinsp.find(varp);
            if (joinIt != joinsp.end()) {
                for (const AstVar* const otherp : joinIt->second) add(otherp);
            }
            if (!carriesZ(varp)) continue;
            const auto gateIt = gatesp.find(varp);
            if (gateIt != gatesp.end()) {
                for (const AstVar* const otherp : gateIt->second) add(otherp);
            }
            const auto flowIt = flowsp.find(varp);
            if (flowIt == flowsp.end()) continue;
            for (const AstVar* const otherp : flowIt->second) {
                if (carriesZ(otherp)) add(otherp);
            }
        }
    }
    static bool isTwoState(const AstNode* nodep) {
        const AstNodeDType* const dtypep = nodep->dtypep() ? nodep->dtypep()->skipRefp() : nullptr;
        return dtypep && dtypep->isIntegralOrPacked() && !dtypep->isFourstate();
    }
    // Whether an expression passes on bits of its operands as they are
    static bool passesBits(const AstNodeExpr* exprp) {
        return VN_IS(exprp, NodeVarRef) || VN_IS(exprp, Sel) || VN_IS(exprp, Concat)
               || VN_IS(exprp, Replicate) || VN_IS(exprp, Cond) || VN_IS(exprp, Extend)
               || VN_IS(exprp, ExtendS) || VN_IS(exprp, NodeStream) || VN_IS(exprp, ArraySel)
               || VN_IS(exprp, StructSel) || VN_IS(exprp, MemberRef);
    }
    // A cast to a two-state type gives 0 for z (IEEE 1800-2023 6.24.1), and is left as that type
    // of the value cast. Of values that read a net or port of m_ifaceScopeps, make it an operator,
    // whose result has no z.
    void lowerTwoStateCasts(AstNetlist* netlistp) {
        std::vector<AstNodeExpr*> castps;
        netlistp->foreach([&](AstNodeExpr* exprp) {
            if (!passesBits(exprp) || !isTwoState(exprp)) return;
            const AstNode* const abovep = exprp->backp();
            // Only the outermost of a value cast as a whole
            if (const AstNodeExpr* const aboveExprp = VN_CAST(abovep, NodeExpr)) {
                if (passesBits(aboveExprp) && isTwoState(aboveExprp)) return;
            }
            if (VN_IS(abovep, SenItem)) return;
            bool reads = false;
            bool writes = false;
            passesZ(exprp,
                    [&](const AstVar* varp) { reads |= inIfaceScope(varp) && !isTwoState(varp); });
            if (!reads) return;
            exprp->foreach(
                [&](const AstNodeVarRef* refp) { writes |= refp->access().isWriteOrRW(); });
            if (!writes) castps.push_back(exprp);
        });
        for (AstNodeExpr* const exprp : castps) {
            FileLine* const flp = exprp->fileline();
            VNRelinker relinker;
            exprp->unlinkFrBack(&relinker);
            AstNodeExpr* const newp = new AstOr{
                flp, new AstConst{flp, AstConst::WidthedValue{}, exprp->width(), 0}, exprp};
            newp->dtypeFrom(exprp);
            relinker.relink(newp);
        }
    }
    // Find m_ifaceOverrideps. Out of m_ifaceScopeps, a force of a net joins the drivers, as
    // without the support
    void findOverrides() {
        for (const AstVar* const varp : m_ifaceMayOverrideps) {
            if (!inIfaceScope(varp)) continue;
            m_ifaceOverrideps.emplace(varp);
            // Also one no driver drives is resolved, so the force overrides that, as it is none
            m_varAux(const_cast<AstVar*>(varp)).ifaceTristate = true;
        }
    }
    // Find m_outsideForces, m_outsideReleases and m_outsideDrivers
    void findOutsideForces(AstNetlist* netlistp) {
        std::unordered_set<const AstVar*> releasedps;
        const auto add = [](std::vector<OutsideForce>& toRef, const AstNode* nodep,
                            AstNodeModule* modp, const AstNodeVarRef* refp) {
            const AstVarXRef* const xrefp = VN_CAST(refp, VarXRef);
            toRef.push_back({nodep, modp, refp->varp(), xrefp ? xrefp->resolvedDotted() : ""});
        };
        const auto foreachModule = [&](const auto& func) {
            for (AstNode* const nodep : netlistp->modulespList()) {
                AstNodeModule* const modp = VN_AS(nodep, NodeModule);
                modp->foreach([&](const AstNode* subp) { func(modp, subp); });
            }
        };
        foreachModule([&](AstNodeModule* modp, const AstNode* nodep) {
            const AstAssignForce* const forcep = VN_CAST(nodep, AssignForce);
            const AstRelease* const releasep = VN_CAST(nodep, Release);
            if (!forcep && !releasep) return;
            const AstNodeVarRef* const refp
                = forceTargetRefp(forcep ? forcep->lhsp() : releasep->lhsp());
            const AstVar* const varp = refp ? refp->varp() : nullptr;
            // A force of a net with a driver strength overrides its drivers without this
            if (!varp || !isIfaceVar(varp) || !varp->isNet() || varp->isIO() || inIfaceScope(varp)
                || isStrengthGroupNet(varp)) {
                return;
            }
            add(forcep ? m_outsideForces : m_outsideReleases, nodep, modp, refp);
            if (releasep) releasedps.emplace(varp);
        });
        if (releasedps.empty()) return;
        foreachModule([&](AstNodeModule* modp, const AstNode* nodep) {
            const AstNodeExpr* lhsp = nullptr;
            if (const AstNodeAssign* const assignp = VN_CAST(nodep, NodeAssign)) {
                if (!VN_IS(assignp, AssignForce)) lhsp = assignp->lhsp();
            } else if (const AstPin* const pinp = VN_CAST(nodep, Pin)) {
                if (pinp->modVarp() && pinp->modVarp()->direction().isWritable()) {
                    lhsp = VN_CAST(pinp->exprp(), NodeExpr);
                }
            }
            if (!lhsp) return;
            lhsp->foreach([&](const AstNodeVarRef* refp) {
                if (releasedps.count(refp->varp())) add(m_outsideDrivers, nodep, modp, refp);
            });
        });
    }
    // Report forces of nets of interfaces that no forced inout port reaches, so are lowered as
    // without the support, where that joins the force with a driver, or keeps the forced value
    // after a release
    void rejectOutsideForces() {
        for (const OutsideForce& force : m_outsideForces) {
            if (!m_ifaceContribs.count(force.m_varp)) continue;
            force.m_nodep->v3warn(E_UNSUPPORTED,
                                  "Unsupported: Force of net "
                                      << force.m_varp->prettyNameQ()
                                      << " of an interface with a driver that may be high"
                                         " impedance, which no forced inout port reaches.");
        }
        for (const OutsideForce& release : m_outsideReleases) {
            AstVar* const varp = release.m_varp;
            if (m_ifaceContribs.count(varp)) continue;  // Its force is reported
            std::unordered_set<const IfaceInst*> drivenps;
            bool driven = false;  // Every instance
            for (const OutsideForce& driver : m_outsideDrivers) {
                if (driver.m_varp != varp) continue;
                if (driver.m_path.empty()) driven = true;
                for (const IfaceInst* const instp : outsideTargets(driver)) {
                    drivenps.emplace(instp);
                }
            }
            if (driven) continue;
            const std::vector<const IfaceInst*> targetps = outsideTargets(release);
            if (!targetps.empty()
                && std::all_of(targetps.begin(), targetps.end(),
                               [&](const IfaceInst* instp) { return drivenps.count(instp); })) {
                continue;
            }
            release.m_nodep->v3warn(E_UNSUPPORTED,
                                    "Unsupported: Release of net "
                                        << varp->prettyNameQ()
                                        << " of an interface only a force drives, which no forced"
                                           " inout port reaches.");
        }
    }
    // The instances of the interface of a net of m_outsideForces and the like, empty if not found
    std::vector<const IfaceInst*> outsideTargets(const OutsideForce& force) {
        if (!force.m_path.empty()) return ifaceTargets(force.m_modp, force.m_path);
        makeIfaceInsts();
        const auto it = m_ifaceModInsts.find(force.m_modp);
        if (it == m_ifaceModInsts.end()) return {};
        return {it->second.begin(), it->second.end()};
    }
    // Find the nets of interfaces that a driver of never z drives as a whole, in every instance,
    // and that no force makes z, so are never z whatever their other drivers
    void findIfaceDriven(AstNetlist* netlistp, const TristateNodeIndex& nodes) {
        std::unordered_map<const AstNodeModule*, int> cells;
        netlistp->foreach([&](const AstCell* cellp) {
            if (VN_IS(cellp->modp(), Iface)) cells[cellp->modp()] += cellp->rangep() ? 2 : 1;
        });
        nodes.foreach([&](const AstAssignW* assignp) {
            const AstNodeVarRef* const refp = VN_CAST(assignp->lhsp(), NodeVarRef);
            if (!refp || assignp->timingControlp() || !isIfaceVar(refp->varp())
                || m_zForcedps.count(refp->varp()) || drivesZ(assignp->rhsp())) {
                return;
            }
            // A hierarchical reference drives one instance only
            if (VN_IS(refp, VarXRef) && cells[findParentModule(refp->varp())] != 1) return;
            bool readsZ = false;
            const bool ownZ = ::passesZ(assignp->rhsp(), [&](const AstVar* varp) {
                readsZ |= m_zCapableps.count(varp) || m_zForcedps.count(varp) || isOtherZ(varp);
            });
            if (!ownZ && !readsZ) m_ifaceDrivenps.emplace(refp->varp());
        });
    }
    // With m_ifaceGuard, once every force is seen, keep the support to m_ifaceScopeps
    void limitIfaceSupport(AstNetlist* netlistp, const TristateNodeIndex& nodes) {
        // A net only a force drives is z without it
        std::unordered_set<const AstVar*> zCapableps;
        zCapableps.swap(m_zCapableps);  // As without the support
        findZCapable(netlistp, nodes);
        addPartlyDriven(nodes);
        findIfaceScope(nodes);
        lowerTwoStateCasts(netlistp);
        m_zCapableps.clear();
        findZCapable(netlistp, nodes);
        addPartlyDriven(nodes);
        for (auto it = m_zCapableps.begin(); it != m_zCapableps.end();) {
            if (inIfaceScope(*it)) {
                ++it;
                continue;
            }
            m_ifaceOtherZps.emplace(*it);
            it = m_zCapableps.erase(it);
        }
        for (const AstVar* const varp : zCapableps) {
            if (!inIfaceScope(varp)) m_zCapableps.emplace(varp);
        }
        // Members of classes a value that may be z is assigned to
        for (size_t found = 1; found;) {
            found = 0;
            nodes.foreach([&](const AstNodeAssign* assignp) {
                const AstMemberRef* const memberp
                    = VN_CAST(selectBasep(assignp->lhsp()), MemberRef);
                if (!memberp || inIfaceScope(memberp->varp()) || isOtherZ(memberp->varp())) return;
                bool readsZ = false;
                const bool ownZ = passesZ(assignp->rhsp(), [&](const AstVar* varp) {
                    readsZ |= inIfaceScope(varp) ? mayBeGuardedZ(varp) : isOtherZ(varp);
                });
                if (ownZ || readsZ) found += m_ifaceOtherZps.emplace(memberp->varp()).second;
            });
        }
        const auto limit = [this](std::unordered_set<const AstVar*>& varps) {
            for (auto it = varps.begin(); it != varps.end();) {
                it = inIfaceScope(*it) ? std::next(it) : varps.erase(it);
            }
        };
        findOutsideForces(netlistp);
        findOverrides();
        findIfaceDriven(netlistp, nodes);
        limit(m_ifaceNamedps);
        limit(m_ifaceNamedNetps);
        limit(m_ifaceXrefZps);
        limit(m_forceStrengthSourceps);
        for (const IfaceInoutPin& pin : m_ifaceInoutPins) {
            if (!inIfaceScope(pin.m_pinp->modVarp())) {
                m_ifaceDomainlessps.emplace(pin.m_pinp->modVarp());
            }
        }
        m_ifaceInoutPins.erase(std::remove_if(m_ifaceInoutPins.begin(), m_ifaceInoutPins.end(),
                                              [this](const IfaceInoutPin& pin) {
                                                  return !inIfaceScope(pin.m_pinp->modVarp());
                                              }),
                               m_ifaceInoutPins.end());
        nodes.foreach([&](AstAssignForce* forcep) {
            const AstNodeVarRef* const refp = forceTargetRefp(forcep->lhsp());
            if (refp && inIfaceScope(refp->varp())) return;
            m_neverZForceps.erase(forcep);
            forcep->rhsp()->foreach(
                [&](const AstNodeVarRef* rhsRefp) { m_neverZArgps.erase(rhsRefp->varp()); });
        });
        m_guardedForces.erase(
            std::remove_if(m_guardedForces.begin(), m_guardedForces.end(),
                           [this](const auto& item) { return !inIfaceScope(std::get<2>(item)); }),
            m_guardedForces.end());
    }
    // Whether a variable is of an interface
    bool isIfaceVar(const AstVar* varp) const {
        const AuxAstVar* const auxp = m_varAux.tryGet(varp);
        return auxp && auxp->inIface;
    }
    // With m_ifaceGuard, report the uses of a high impedance whose enable is not formed: of an
    // inout port of an interface without a force domain, of the nets and input ports its value
    // reaches, and of a net or input port of an interface where drivers are resolved
    void rejectLostEnables(AstNetlist* netlistp, const TristateNodeIndex& nodes) {
        std::unordered_map<const AstVar*, const AstVar*> lostps;  // Each with the port it is of
        std::vector<const AstVar*> pendingps;
        const auto lose = [&](const AstVar* varp, const AstVar* portp) {
            if (!inIfaceScope(varp)) return;
            if (lostps.emplace(varp, portp).second) pendingps.push_back(varp);
        };
        std::unordered_set<const AstNode*> reportedps;
        const auto report = [&](const AstNode* nodep, const AstVar* varp, bool other = false) {
            if ((!other && !inIfaceScope(varp)) || !reportedps.emplace(nodep).second) return;
            const auto it = lostps.find(varp);
            const AstVar* const ofp = it == lostps.end() ? varp : it->second;
            const AuxAstVar* const auxp = m_varAux.tryGet(ofp);
            const bool domainless
                = ofp->declDirection() == VDirection::INOUT && !(auxp && auxp->resolvedEnVarp);
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Use of a high impedance of "
                              << (ofp->isIO()    ? "port "
                                  : ofp->isNet() ? "net "
                                                 : "variable ")
                              << ofp->prettyNameQ()
                              << ", with a force of an inout port of an interface."
                              << (domainless ? "\n" + nodep->warnMore()
                                                   + "... Suggest drive and read the net the port"
                                                     " connects"
                                  : other ? "\n" + nodep->warnMore()
                                                + "... Suggest compare each side with the value"
                                                  " expected of it, a constant if with z bits"
                                          : ""));
        };
        const auto isIfaceInout = [&](const AstVar* varp) {
            return varp->declDirection() == VDirection::INOUT && isIfaceVar(varp);
        };
        // The readers of each variable, and the number of its continuous drivers and pulls, a
        // driver with a strength counting as two
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> readersp;
        std::unordered_map<const AstVar*, size_t> drivers;
        std::unordered_set<const AstVar*> fedps;  // Nets of interfaces a net or port with z feeds
        // Of those, through a hierarchical reference and without a strength
        std::unordered_set<const AstVar*> xrefFedps;
        // Outputs, each with the output of the instance's module that connects it, or a net
        std::vector<std::pair<const AstVar*, const AstVar*>> outerOutputps;
        nodes.foreach([&](const AstAssignW* assignp) {
            const AstNodeVarRef* const lhsRefp = VN_CAST(selectBasep(assignp->lhsp()), NodeVarRef);
            if (!lhsRefp || lhsRefp->varp()->isIO() || !isIfaceVar(lhsRefp->varp())) return;
            foreachValueRef(assignp->rhsp(), [&](const AstNodeVarRef* refp) {
                if (!m_zCapableps.count(refp->varp())) return;
                fedps.emplace(lhsRefp->varp());
                if (VN_IS(lhsRefp, VarXRef) && !isStrengthGroupNet(lhsRefp->varp())) {
                    xrefFedps.emplace(lhsRefp->varp());
                }
            });
        });
        const auto isModuleInOrInout = [&](const AstVar* varp) {
            return (varp->declDirection() == VDirection::INPUT
                    || varp->declDirection() == VDirection::INOUT)
                   && !isIfaceVar(varp) && m_zCapableps.count(varp);
        };
        nodes.foreach([&](const AstAssignW* assignp) {
            std::vector<const AstVar*> dstps;
            assignp->lhsp()->foreach([&](const AstNodeVarRef* refp) {
                if (!refp->access().isWriteOrRW()) return;
                dstps.push_back(refp->varp());
                size_t& count = drivers[refp->varp()];
                if (assignp->strengthSpecp()) {
                    count += 2;
                } else if (!count || !m_varAux(refp->varp()).xrefWriterEnVarp) {
                    ++count;  // Of a net driven once in each instance only one
                }
            });
            const AstNodeVarRef* const lhsRefp = VN_CAST(selectBasep(assignp->lhsp()), NodeVarRef);
            const bool ifaceOwn = lhsRefp && VN_IS(lhsRefp, VarRef) && isIfaceVar(lhsRefp->varp());
            // A gate passes on no high impedance of its data input
            if (const AstBufIf1* const bufp = VN_CAST(assignp->rhsp(), BufIf1)) {
                bufp->rhsp()->foreach([&](const AstNodeVarRef* refp) {
                    if (m_zCapableps.count(refp->varp())) report(assignp, refp->varp());
                });
            }
            foreachValueRef(assignp->rhsp(), [&](const AstNodeVarRef* refp) {
                const AstVar* const varp = refp->varp();
                for (const AstVar* const dstp : dstps) readersp[varp].push_back(dstp);
                if (!m_zCapableps.count(varp)) return;
                // A whole input or inout port of a module passes its enable on to a whole net, and
                // so does a net of an interface that a hierarchical reference feeds a high
                // impedance
                const bool plain
                    = VN_IS(assignp->rhsp(), NodeVarRef) && VN_IS(assignp->lhsp(), VarRef);
                if (!plain
                    && (isModuleInOrInout(varp)
                        || (xrefFedps.count(varp) && !(lhsRefp && isIfaceVar(lhsRefp->varp()))))) {
                    for (const AstVar* const dstp : dstps) lose(dstp, varp);
                }
                // An interface forms the enable of its nets from those of its own ports, and a
                // net of another module is read by a hierarchical reference without one, as is
                // an element of an array of nets
                if ((ifaceOwn && (VN_IS(refp, VarXRef) || fedps.count(varp)))
                    || (VN_IS(refp, VarXRef) && !isIfaceVar(varp)) || !lhsRefp) {
                    for (const AstVar* const dstp : dstps) lose(dstp, varp);
                }
            });
        });
        std::unordered_map<const AstVar*, const AstPull*> pullps;
        std::unordered_map<const AstVar*, int> pulledBits;  // Number of bits of each pulled
        nodes.foreach([&](const AstPull* pullp) {
            pullp->lhsp()->foreach([&](const AstNodeVarRef* refp) {
                drivers[refp->varp()] += 2;
                pullps[refp->varp()] = pullp;
                pulledBits[refp->varp()] += pullp->lhsp()->width();
            });
        });
        nodes.foreach([&](AstVar* varp) {
            const bool pullup = varp->isPullup() || varp->varType() == VVarType::TRI1;
            const bool pulldown = varp->isPulldown() || varp->varType() == VVarType::TRI0;
            if (varp->isNet() && (pullup || pulldown)) {
                drivers[varp] += 2;
                const auto it = pullps.find(varp);
                if (inIfaceScope(varp) && it != pullps.end()
                    && it->second->direction() != pullup) {
                    it->second->v3warn(E_UNSUPPORTED,
                                       "Unsupported: Pull of net "
                                           << varp->prettyNameQ()
                                           << " against the pull of its type, with a force of"
                                              " an inout port of an interface.");
                }
            }
            if (isIfaceInout(varp) && !isForcedIfacePort(varp)) lose(varp, varp);
            if (varp->isNet() && VN_IS(varp->dtypep()->skipRefp(), UnpackArrayDType)
                && m_zCapableps.count(varp)) {
                lose(varp, varp);
            }
        });
        // The enable of a port of a module is formed if every instance connects a whole variable
        nodes.foreach([&](const AstCell* cellp) {
            if (VN_IS(cellp->modp(), Iface)) return;
            std::unordered_set<const AstVar*> connectedps;
            for (const AstPin* pinp = cellp->pinsp(); pinp; pinp = VN_AS(pinp->nextp(), Pin)) {
                const AstVar* const portp = pinp->modVarp();
                if (!portp || !pinp->exprp()) continue;
                connectedps.emplace(portp);
                const bool input = portp->declDirection() == VDirection::INPUT;
                const AuxAstVar* const auxp = m_varAux.tryGet(portp);
                // That of an input is the one its connection has, see readsConnectionEn
                if (VN_IS(pinp->exprp(), VarRef) && !cellp->rangep()
                    && (!input || (auxp && auxp->resolvedEnVarp)
                        || (!cellp->modp()->hierBlock() && !(auxp && auxp->drivenInside)
                            && !m_ifaceUnformedps.count(portp)))) {
                    continue;
                }
                pinp->exprp()->foreach([&](const AstNodeVarRef* refp) {
                    if (!m_zCapableps.count(input ? refp->varp() : portp)) return;
                    lose(portp, input ? refp->varp() : portp);
                    if (!input) lose(refp->varp(), portp);
                });
            }
            for (const AstNode* stmtp = cellp->modp()->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                const AstVar* const portp = VN_CAST(stmtp, Var);
                if (portp && portp->declDirection() == VDirection::OUTPUT
                    && m_zCapableps.count(portp) && !connectedps.count(portp)) {
                    lose(portp, portp);
                }
            }
        });
        nodes.foreach([&](const AstPin* pinp) {
            const AstVar* const portp = pinp->modVarp();
            if (!portp || !pinp->exprp()) return;
            if (portp->declDirection() == VDirection::INPUT) {
                foreachValueRef(pinp->exprp(), [&](const AstNodeVarRef* refp) {
                    AstVar* const varp = refp->varp();
                    if (isIfaceInout(varp)
                        || (isIfaceVar(portp) && varp->isNet() && m_zCapableps.count(varp))) {
                        lose(portp, varp);
                    }
                    readersp[varp].push_back(portp);
                });
                return;
            }
            if (portp->declDirection() == VDirection::OUTPUT) {
                // What an output passes on from an input
                pinp->exprp()->foreach([&](const AstNodeVarRef* refp) {
                    readersp[portp].push_back(refp->varp());
                    if (refp->varp()->isIO() || m_ifaceUnformedps.count(refp->varp())) {
                        outerOutputps.emplace_back(portp, refp->varp());
                    }
                });
            }
            if (!isIfaceVar(portp)) {
                // An output of an instance driving such a port through a hierarchical reference
                pinp->exprp()->foreach([&](const AstVarXRef* refp) {
                    if (isIfaceInout(refp->varp())) report(pinp, refp->varp());
                });
            }
        });
        // An output that another one connects passes on a value of an input without its enable
        {
            std::unordered_set<const AstVar*> passedps;
            std::vector<const AstVar*> reachedps;
            nodes.foreach([&](const AstVar* varp) {
                if (isModuleInOrInout(varp) && !varp->isFuncLocal()
                    && passedps.emplace(varp).second) {
                    reachedps.push_back(varp);
                }
            });
            while (!reachedps.empty()) {
                const AstVar* const varp = reachedps.back();
                reachedps.pop_back();
                for (const AstVar* const readerp : readersp[varp]) {
                    if (passedps.emplace(readerp).second) reachedps.push_back(readerp);
                }
            }
            for (const auto& pair : outerOutputps) {
                if (passedps.count(pair.first) && m_zCapableps.count(pair.first)) {
                    lose(pair.second, pair.first);
                }
            }
        }
        while (!pendingps.empty()) {
            const AstVar* const varp = pendingps.back();
            pendingps.pop_back();
            for (const AstVar* const readerp : readersp[varp]) {
                if (readerp->isNet() || readerp->isIO()) lose(readerp, lostps.at(varp));
            }
        }
        // A comparison with a constant with z needs the enable whether or not the value may be z
        const auto hasZ = [](const AstNode* nodep) {
            return nodep->exists([](const AstConst* constp) { return constp->num().hasZ(); });
        };
        const auto checkCompare = [&](const AstNode* nodep, const AstNode* valuep) {
            const bool z = hasZ(nodep);
            valuep->foreach([&](const AstNodeExpr* exprp) {
                const AstVar* varp = nullptr;
                if (const AstNodeVarRef* const refp = VN_CAST(exprp, NodeVarRef)) {
                    varp = refp->varp();
                } else if (const AstMemberRef* const memberp = VN_CAST(exprp, MemberRef)) {
                    varp = memberp->varp();
                }
                if (varp && lostps.count(varp) && (z || m_zCapableps.count(varp))) {
                    report(nodep, varp);
                }
            });
        };
        netlistp->foreach([&](const AstNodeExpr* exprp) {
            const bool eq = VN_IS(exprp, EqCase) || VN_IS(exprp, NeqCase);
            if (eq || VN_IS(exprp, IsUnknown)) checkCompare(exprp, exprp);
            // Nor is the enable of a port read through a virtual interface
            if (VN_IS(exprp, IsUnknown)) {
                exprp->foreach([&](const AstMemberRef* memberp) {
                    if (mayBeGuardedZ(memberp->varp())) report(exprp, memberp->varp());
                });
            }
            // Compared with a net or port not of the scope, whose enable is formed for some only
            if ((!eq && !VN_IS(exprp, IsUnknown)) || !readsGuardedZ(exprp)) return;
            // Through an operator that forms no enable
            const auto checkFormed = [&](const AstNodeExpr* valuep) {
                if (formsGuardedEn(valuep)) return;
                valuep->foreach([&](const AstNodeVarRef* refp) {
                    if (mayBeGuardedZ(refp->varp())) report(exprp, refp->varp());
                });
            };
            if (const AstNodeBiop* const biopp = VN_CAST(exprp, NodeBiop)) {
                checkFormed(biopp->lhsp());
                checkFormed(biopp->rhsp());
            } else if (const AstIsUnknown* const unknownp = VN_CAST(exprp, IsUnknown)) {
                checkFormed(unknownp->lhsp());
            }
            if (!eq) return;
            foreachOtherZ(exprp, [&](const AstVar* varp) { report(exprp, varp, true); });
        });
        nodes.foreach([&](const AstAssignForce* forcep) {
            foreachValueRef(forcep->rhsp(), [&](const AstNodeVarRef* refp) {
                if (lostps.count(refp->varp()) && m_zCapableps.count(refp->varp())) {
                    report(forcep, refp->varp());
                }
            });
        });
        nodes.foreach([&](const AstCase* casep) {
            checkCompare(casep, casep->exprp());
            // A case statement does not compare the enable of a net with a pull of some bits, of
            // an input or inout port of a module, or of a net of an interface a hierarchical
            // reference feeds one
            const AstNodeVarRef* const basep = VN_CAST(selectBasep(casep->exprp()), NodeVarRef);
            if (basep && (isModuleInOrInout(basep->varp()) || xrefFedps.count(basep->varp()))) {
                report(casep, basep->varp());
            }
            const auto it = basep ? pulledBits.find(basep->varp()) : pulledBits.end();
            if (it != pulledBits.end() && it->second < basep->varp()->width()) {
                report(casep, basep->varp());
            }
            // Nor one read through a virtual interface, but with constant items
            if (const AstVar* const varp = passedMemberZ(casep->exprp())) {
                for (const AstCaseItem* itemp = casep->itemsp(); itemp;
                     itemp = VN_AS(itemp->nextp(), CaseItem)) {
                    for (const AstNode* condp = itemp->condsp(); condp; condp = condp->nextp()) {
                        if (!VN_IS(condp, Const)) report(casep, varp);
                    }
                }
            }
            const bool guarded = readsGuardedZ(casep->exprp());
            if (guarded && !basep) {
                casep->exprp()->foreach([&](const AstNodeVarRef* refp) {
                    if (mayBeGuardedZ(refp->varp())) report(casep, refp->varp());
                });
            }
            bool other = false;
            foreachOtherZ(casep->exprp(), [&](const AstVar*) { other = true; });
            // An item's enable is not compared
            for (const AstCaseItem* itemp = casep->itemsp(); itemp;
                 itemp = VN_AS(itemp->nextp(), CaseItem)) {
                for (const AstNode* condp = itemp->condsp(); condp; condp = condp->nextp()) {
                    if (guarded) {
                        foreachOtherZ(condp,
                                      [&](const AstVar* varp) { report(casep, varp, true); });
                    } else if (other) {
                        condp->foreach([&](const AstNodeVarRef* refp) {
                            if (mayBeGuardedZ(refp->varp())) report(casep, refp->varp());
                        });
                    }
                    condp->foreach([&](const AstNodeBiop* cmpp) {
                        if (!VN_IS(cmpp, EqCase) && !VN_IS(cmpp, NeqCase)) return;
                        if (!VN_IS(cmpp->lhsp(), Const) && !VN_IS(cmpp->rhsp(), Const)) return;
                        cmpp->foreach([&](const AstNodeVarRef* refp) {
                            if (mayBeGuardedZ(refp->varp())) report(casep, refp->varp());
                        });
                    });
                    foreachValueRef(condp, [&](const AstNodeVarRef* refp) {
                        if (mayBeGuardedZ(refp->varp()) && !isForcedIfacePort(refp->varp())) {
                            report(casep, refp->varp());
                        }
                    });
                }
            }
        });
        // Nor does a case statement on a value with a side effect, which is read into a variable
        nodes.foreach([&](const AstNodeAssign* assignp) {
            const AstVarRef* const refp = VN_CAST(assignp->lhsp(), VarRef);
            if (!refp || !VString::startsWith(refp->varp()->name(), "__VCase")) return;
            if (const AstVar* const varp = passedGuardedZ(assignp->rhsp())) report(assignp, varp);
        });
        std::unordered_set<const AstVar*> joinedps;  // Joined to an inout port of an interface
        for (const IfaceInoutPin& pin : m_ifaceInoutPins) {
            joinedps.emplace(pin.m_pinp->modVarp());
            pin.m_pinp->exprp()->foreach(
                [&](const AstNodeVarRef* refp) { joinedps.emplace(refp->varp()); });
        }
        nodes.foreach([&](const AstAssignW* assignp) {
            bool resolved = false;
            bool ifaceDst = false;
            assignp->lhsp()->foreach([&](const AstNodeVarRef* refp) {
                if (!refp->access().isWriteOrRW()) return;
                resolved |= drivers[refp->varp()] > 1 || joinedps.count(refp->varp());
                ifaceDst |= isIfaceVar(refp->varp());
            });
            if (!resolved) return;
            // Nor is the enable of a value a function or a bitwise operator gives
            assignp->rhsp()->foreach([&](const AstNodeExpr* exprp) {
                if (!VN_IS(exprp, NodeFTaskRef) && !VN_IS(exprp, And) && !VN_IS(exprp, Or)
                    && !VN_IS(exprp, Xor) && !VN_IS(exprp, Not)) {
                    return;
                }
                exprp->foreach([&](const AstNodeVarRef* refp) {
                    if (m_zCapableps.count(refp->varp())) report(assignp, refp->varp());
                });
            });
            foreachValueRef(assignp->rhsp(), [&](const AstNodeVarRef* refp) {
                const AstVar* const varp = refp->varp();
                if (!m_zCapableps.count(varp)) return;
                // The enable of a variable of an interface reaches drivers of a net of an
                // interface that are z themselves, that of a port those of a net of a module too
                const bool unreached = isIfaceVar(varp)
                                       && (ifaceDst ? !drivesZ(assignp->rhsp())
                                                    : (!varp->isIO() && VN_IS(refp, VarXRef)));
                if (lostps.count(varp) || unreached || isModuleInOrInout(varp))
                    report(assignp, varp);
            });
        });
    }
    static void reportUnformedUse(FileLine* flp, const AstVar* varp, bool replaced = false) {
        flp->v3warn(E_UNSUPPORTED,
                    "Unsupported: Use of a high impedance of "
                        << (varp->isIO() ? "port " : "net ") << varp->prettyNameQ()
                        << ", with a force of an inout port of an interface."
                        << (replaced ? "\n" + flp->warnMore()
                                           + "... Suggest compare the net the output connects"
                                     : ""));
    }
    // Record that the enable enp of valuep is compared at nodep
    void noteComparedEnable(const AstNode* nodep, const AstNodeExpr* valuep,
                            const AstNodeExpr* enp) {
        if (!m_ifaceGuard) return;
        std::vector<const AstVar*> readps;
        valuep->foreach([&](const AstNodeVarRef* refp) {
            if (mayBeGuardedZ(refp->varp())) readps.push_back(refp->varp());
        });
        const AstVar* const varp = readps.empty() ? passedMemberZ(valuep) : readps.front();
        if (!varp) return;
        if (readps.empty()) readps.push_back(varp);
        m_comparedEnables.push_back({nodep->fileline(), varp, {}, readps});
        enp->foreach([&](const AstNodeVarRef* refp) {
            m_comparedEnables.back().enVarps.push_back(refp->varp());
        });
        enp->foreach([&](const AstMemberRef* refp) {
            m_comparedEnables.back().enVarps.push_back(refp->varp());
        });
    }
    // Once all is lowered, report the comparisons that read an enable nothing drives, or one
    // given a value as it is not known, following it back through assignments and connections:
    // it would take each value for a high impedance, or each high impedance for a value
    void rejectUndrivenEnables(AstNetlist* netlistp) {
        if (m_comparedEnables.empty()) return;
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> sourcesp;
        // Outputs whose value a force of the net they connect replaces, but not their enable,
        // with these enables
        std::unordered_set<const AstVar*> replacedps;
        std::unordered_set<const AstVar*> replacedEnps;
        findReplacedOutputs(netlistp, replacedps);
        for (const AstVar* const varp : replacedps) {
            foreachEnable(varp, [&](const AstVar* enVarp) { replacedEnps.emplace(enVarp); });
        }
        // Enables connected to a port whose enable a force forces, with that port
        std::vector<std::pair<const AstVar*, const AstVar*>> forcedPinps;
        // The instances a variable is written in through hierarchical references
        std::unordered_map<const AstVar*, std::unordered_set<string>> writtenPaths;
        const auto isEnable
            = [](const AstVar* varp) { return varp->varType() == VVarType::MODULETEMP; };
        const auto drives = [&](const AstNode* srcp, const AstNode* dstp) {
            dstp->foreach([&](const AstNodeVarRef* dstRefp) {
                const AstVarXRef* const xrefp = VN_CAST(dstRefp, VarXRef);
                if (xrefp && xrefp->access().isWriteOrRW()) {
                    // References in turns of a generate loop differ only in the names of its
                    // blocks
                    writtenPaths[xrefp->varp()].emplace(xrefp->inlinedDots() + " "
                                                        + xrefp->dotted());
                }
                if (!dstRefp->access().isWriteOrRW() || !isEnable(dstRefp->varp())) return;
                auto& sources = sourcesp[dstRefp->varp()];
                srcp->foreach([&](const AstNodeVarRef* refp) {
                    if (isEnable(refp->varp())) sources.push_back(refp->varp());
                    if (replacedEnps.count(refp->varp())) m_unknownEnps.emplace(dstRefp->varp());
                });
            });
        };
        netlistp->foreach([&](const AstNode* nodep) {
            if (const AstNodeAssign* const assignp = VN_CAST(nodep, NodeAssign)) {
                drives(assignp->rhsp(), assignp->lhsp());
            } else if (const AstCell* const cellp = VN_CAST(nodep, Cell)) {
                std::unordered_set<const AstVar*> connectedps;
                for (const AstPin* pinp = cellp->pinsp(); pinp; pinp = VN_AS(pinp->nextp(), Pin)) {
                    const AstVar* const portp = pinp->modVarp();
                    if (!portp || !pinp->exprp()) continue;
                    connectedps.emplace(portp);
                    if (portp->declDirection() == VDirection::INPUT || portp->isNonOutput()) {
                        if (!isEnable(portp)) continue;
                        auto& sources = sourcesp[portp];
                        pinp->exprp()->foreach([&](const AstNodeVarRef* refp) {
                            if (isEnable(refp->varp())) sources.push_back(refp->varp());
                            if (replacedEnps.count(refp->varp())) m_unknownEnps.emplace(portp);
                            // A force of the port forces the net connected too
                            if (portp->isForced() && isEnable(refp->varp())) {
                                forcedPinps.emplace_back(refp->varp(), portp);
                            }
                        });
                    } else {
                        pinp->exprp()->foreach([&](const AstNodeVarRef* refp) {
                            if (isEnable(refp->varp())) sourcesp[refp->varp()].push_back(portp);
                        });
                    }
                }
                for (const AstNode* stmtp = cellp->modp()->stmtsp(); stmtp;
                     stmtp = stmtp->nextp()) {
                    const AstVar* const portp = VN_CAST(stmtp, Var);
                    if (portp && isEnable(portp) && portp->isNonOutput()
                        && !connectedps.count(portp)) {
                        m_unknownEnps.emplace(portp);
                    }
                }
            }
        });
        for (const auto& pair : forcedPinps) sourcesp[pair.first].push_back(pair.second);
        // Those not known, or that nothing drives, and those they reach
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> reachedps;
        std::unordered_set<const AstVar*> lostps;
        std::vector<const AstVar*> pendingps;
        const auto lose = [&](const AstVar* varp) {
            if (lostps.emplace(varp).second) pendingps.push_back(varp);
        };
        const auto check = [&](const AstVar* varp) {
            if (m_unknownEnps.count(varp) || (!sourcesp.count(varp) && !varp->valuep())) {
                lose(varp);
            }
        };
        for (const auto& pair : sourcesp) {
            check(pair.first);
            for (const AstVar* const sourcep : pair.second) {
                check(sourcep);
                reachedps[sourcep].push_back(pair.first);
            }
        }
        while (!pendingps.empty()) {
            const AstVar* const varp = pendingps.back();
            pendingps.pop_back();
            const auto it = reachedps.find(varp);
            if (it == reachedps.end()) continue;
            for (const AstVar* const reachedp : it->second) lose(reachedp);
        }
        const auto known = [&](const AstVar* varp) {
            return !isEnable(varp)
                   || (!lostps.count(varp) && !m_unknownEnps.count(varp)
                       && (sourcesp.count(varp) || varp->valuep()));
        };
        for (const ComparedEnable& compared : m_comparedEnables) {
            const auto& enVarps = compared.enVarps;
            // Each instance the value is written in has its enable written there too
            const auto paired = [&](const AstVar* varp) {
                if (replacedps.count(varp)) return false;
                const auto it = writtenPaths.find(varp);
                if (it == writtenPaths.end()) return true;
                return std::all_of(it->second.begin(), it->second.end(), [&](const string& path) {
                    return std::any_of(enVarps.begin(), enVarps.end(), [&](const AstVar* enVarp) {
                        const auto enIt = writtenPaths.find(enVarp);
                        return enIt != writtenPaths.end() && enIt->second.count(path);
                    });
                });
            };
            if (std::all_of(enVarps.begin(), enVarps.end(), known)
                && std::all_of(compared.readps.begin(), compared.readps.end(), paired)) {
                continue;
            }
            const auto replacedIt
                = std::find_if(compared.readps.begin(), compared.readps.end(),
                               [&](const AstVar* varp) { return replacedps.count(varp) != 0; });
            const bool replaced = replacedIt != compared.readps.end();
            reportUnformedUse(compared.flp, replaced ? *replacedIt : compared.varp, replaced);
        }
    }
    // With m_ifaceGuard, form the enables of the nets and ports of other modules that a comparison
    // reads, with a constant or not, or an event, see guardedEnp
    void readComparedEnables(AstNetlist* netlistp) {
        netlistp->foreach([this](const AstNode* const cmpp) {
            if (!VN_IS(cmpp, EqCase) && !VN_IS(cmpp, NeqCase) && !VN_IS(cmpp, IsUnknown)
                && !VN_IS(cmpp, SenItem)) {
                return;
            }
            cmpp->foreach([this](const AstVarXRef* refp) {
                AstVar* const varp = refp->varp();
                if (!inIfaceScope(varp)) return;
                if (varp->isIO()) m_varAux(varp).xrefRead = true;
                if (varp->isNet() && !varp->isIO()) m_varAux(varp).xrefNetCaseEn = true;
            });
        });
    }
    // Add to m_zCapableps the nets no driver drives as a whole, whose other bits are z, and those
    // their values reach
    void addPartlyDriven(const TristateNodeIndex& nodes) {
        std::unordered_set<const AstVar*> partps;
        std::unordered_set<const AstVar*> wholeps;
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> readersp;
        const auto drive = [&](const AstNodeExpr* lhsp) {
            if (const AstVarRef* const refp = VN_CAST(lhsp, VarRef)) {
                wholeps.emplace(refp->varp());
                return;
            }
            // A hierarchical reference drives one instance only
            lhsp->foreach([&](const AstNodeVarRef* refp) {
                if (refp->access().isWriteOrRW()) partps.emplace(refp->varp());
            });
        };
        nodes.foreach([&](const AstAssignW* assignp) {
            drive(assignp->lhsp());
            assignp->lhsp()->foreach([&](const AstNodeVarRef* lhsRefp) {
                if (!lhsRefp->access().isWriteOrRW()) return;
                foreachValueRef(assignp->rhsp(), [&](const AstNodeVarRef* refp) {
                    readersp[refp->varp()].push_back(lhsRefp->varp());
                });
            });
        });
        nodes.foreach([&](const AstPull* pullp) { drive(pullp->lhsp()); });
        nodes.foreach([&](const AstPin* pinp) {
            const AstVar* const portp = pinp->modVarp();
            const AstNodeExpr* const exprp = VN_CAST(pinp->exprp(), NodeExpr);
            if (!portp || !exprp) return;
            if (portp->declDirection() == VDirection::OUTPUT) {
                drive(exprp);
                exprp->foreach(
                    [&](const AstNodeVarRef* refp) { readersp[portp].push_back(refp->varp()); });
            } else {
                foreachValueRef(exprp, [&](const AstNodeVarRef* refp) {
                    readersp[refp->varp()].push_back(portp);
                });
            }
        });
        std::vector<const AstVar*> pendingps;
        const auto add = [&](const AstVar* varp) {
            if ((varp->isNet() || varp->isIO()) && m_zCapableps.emplace(varp).second) {
                pendingps.push_back(varp);
            }
        };
        // Of each net an inout port of an interface connects, on its own: the port is one variable
        // for all instances, of which others may be driven
        for (size_t found = 1; found;) {  // A port the whole of a port within drives is driven
            found = 0;
            for (const IfaceInoutPin& pin : m_ifaceInoutPins) {
                const AstVarRef* const refp = VN_CAST(pin.m_pinp->exprp(), VarRef);
                if (VN_IS(pin.m_modp, Iface) && refp && wholeps.count(pin.m_pinp->modVarp())) {
                    found += wholeps.emplace(refp->varp()).second;
                }
            }
        }
        for (const IfaceInoutPin& pin : m_ifaceInoutPins) {
            const AstVar* const portp = pin.m_pinp->modVarp();
            if (wholeps.count(portp)) continue;
            pin.m_pinp->exprp()->foreach([&](const AstNodeVarRef* refp) {
                if (refp->varp()->isIO() || wholeps.count(refp->varp())) return;
                add(refp->varp());
                add(portp);
            });
        }
        for (const AstVar* const varp : partps) {
            if (!wholeps.count(varp)) add(varp);
        }
        while (!pendingps.empty()) {
            const AstVar* const varp = pendingps.back();
            pendingps.pop_back();
            for (const AstVar* const readerp : readersp[varp]) add(readerp);
        }
    }
    // Find m_ifaceFedps
    void findIfaceFedNets(const TristateNodeIndex& nodes) {
        std::vector<const AstVar*> pendingps;
        std::unordered_set<const AstVar*> seenps;
        const auto add = [&](const AstVar* varp) {
            if (seenps.emplace(varp).second) pendingps.push_back(varp);
        };
        for (const AstVar* const varp : m_ifaceNamedps) {
            if (m_varAux(varp).resolvedEnVarp) add(varp);
        }
        for (const AstVar* const varp : m_forceStrengthSourceps) add(varp);
        for (const AstVar* const varp : m_ifaceForcedNetps) add(varp);
        if (pendingps.empty()) return;
        std::unordered_map<const AstVar*, std::vector<AstVar*>> readersp;
        nodes.foreach([&](const AstAssignW* assignp) {
            const AstNodeExpr* lhsp = assignp->lhsp();
            while (const AstSel* const selp = VN_CAST(lhsp, Sel)) lhsp = selp->fromp();
            const AstVarRef* const lhsRefp = VN_CAST(lhsp, VarRef);
            if (!lhsRefp) return;
            foreachValueRef(assignp->rhsp(), [&](const AstNodeVarRef* refp) {
                readersp[refp->varp()].push_back(lhsRefp->varp());
            });
        });
        while (!pendingps.empty()) {
            const auto it = readersp.find(pendingps.back());
            pendingps.pop_back();
            if (it == readersp.end()) continue;
            for (AstVar* const varp : it->second) {
                if (varp->isNet() && !varp->isIO() && !m_varAux(varp).inIface) {
                    m_ifaceFedps.emplace(varp);
                    add(varp);
                }
            }
        }
    }
    // Find m_ifaceForcedNetps, the nets joined to an inout port of an interface with a force
    // domain, except those with an alias or a hierarchical writer, which cannot be tristate
    void findIfaceForcedNets(const TristateNodeIndex& nodes) {
        // Nets a continuous assignment drives as a whole, so not undriven without a force
        std::unordered_set<const AstVar*> wholeps;
        nodes.foreach([&](const AstAssignW* assignp) {
            if (const AstVarRef* const refp = VN_CAST(assignp->lhsp(), VarRef)) {
                wholeps.emplace(refp->varp());
            }
        });
        for (const IfaceInoutPin& pin : m_ifaceInoutPins) {
            AstVar* const netp = pin.joinedp();
            if (netp && !netp->isIO() && !VN_IS(pin.m_modp, Iface)
                && isForcedIfacePort(pin.m_pinp->modVarp())
                && (m_zCapableps.count(netp) || !wholeps.count(netp))
                && !hasUnresolvedWriter(netp)) {
                m_ifaceForcedNetps.emplace(netp);
            }
        }
    }
    // Clone of a reference under selects, with the reference retargeted to enVarp, by default
    // the enable forced with it
    AstNodeExpr* newEnSelp(AstNodeExpr* exprp, AstNodeVarRef* refp, VAccess access,
                           AstVar* enVarp = nullptr) {
        FileLine* const flp = refp->fileline();
        if (!enVarp) enVarp = getCreateForceEnVarp(refp->varp());
        AstNodeVarRef* enRefp;
        if (const AstVarXRef* const xrefp = VN_CAST(refp, VarXRef)) {
            enRefp = newVarXRef(flp, enVarp, xrefp->dotted(), access, xrefp->inlinedDots());
        } else {
            enRefp = new AstVarRef{flp, enVarp, access};
        }
        if (exprp == refp) return enRefp;
        AstNodeExpr* const enExprp = exprp->cloneTree(false);
        AstNodeExpr* basep = enExprp;
        while (AstSel* const selp = VN_CAST(basep, Sel)) basep = selp->fromp();
        basep->replaceWith(enRefp);
        VL_DO_DANGLING(basep->deleteTree(), basep);
        return enExprp;
    }

    bool isIfaceNetLhs(AstNodeExpr* lhsp) {
        while (AstSel* const selp = VN_CAST(lhsp, Sel)) lhsp = selp->fromp();
        AstNodeVarRef* const refp = VN_CAST(lhsp, NodeVarRef);
        return refp && refp->varp()->isNet() && !refp->varp()->isWiredNet()
               && !refp->varp()->isIO() && VN_IS(varModulep(refp->varp()), Iface);
    }

    void addToAssignmentList(AstAssignW* nodep) {
        int lsb;
        int width;
        AstVarRef* const varRefp = VN_CAST(nodep->lhsp(), VarRef);
        if (AstNodeExpr* const elemp = wiredElemp(nodep->lhsp(), lsb, width)) {
            // Merged with the other drivers of the element in mergeWiredNetsAssignments; a
            // driver of part of an element with a strength is unsupported below
            if (varRefp || !nodep->strengthSpecp()) {
                m_wiredAssigns[wiredElem(elemp)].push_back(nodep);
            }
        }
        if (varRefp) {
            if (varRefp->varp()->isNet()) {
                m_assigns[varRefp->varp()].push_back(nodep);
            } else if (nodep->strengthSpecp()) {
                nodep->strengthSpecp()->unlinkFrBack()->deleteTree();
            }
        } else if (nodep->strengthSpecp()) {
            // Interface NET contributions retain strength until the instance resolver. Packed
            // selects already carry their enable footprint through the ordinary tristate path.
            if (isIfaceNetLhs(nodep->lhsp())) return;
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: Assignments with signal strength with LHS of type: "
                              << nodep->lhsp()->prettyTypeNameQ());
        }
    }

    bool drivesHighz(const AstNodeAssign* nodep) {
        const AstAssignW* const assignWp = VN_CAST(nodep, AssignW);
        if (!assignWp || !assignWp->strengthSpecp()) return false;
        return getStrength(assignWp, false) == VStrength::HIGHZ
               || getStrength(assignWp, true) == VStrength::HIGHZ;
    }
    static AstStrengthSpec* highzStrengthSpecp(AstNodeAssign* nodep) {
        // Strength specification with highz0 or highz1, if any
        AstAssignW* const assignWp = VN_CAST(nodep, AssignW);
        AstStrengthSpec* const specp = assignWp ? assignWp->strengthSpecp() : nullptr;
        if (specp
            && (specp->strength0() == VStrength::HIGHZ || specp->strength1() == VStrength::HIGHZ))
            return specp;
        return nullptr;
    }

    static AstNodeExpr* wiredElemp(AstNode* lhsp, int& lsb, int& width) {
        // The wired net, or element of an unpacked array of wired nets, of which lhsp writes
        // constant bits [lsb +: width], else nullptr
        lsb = 0;
        width = 0;
        AstNode* nodep = lhsp;
        while (const AstSel* const selp = VN_CAST(nodep, Sel)) {
            // A select partly or wholly outside its storage is not yet split by V3Unknown
            const AstConst* const lsbp = VN_CAST(selp->lsbp(), Const);
            if (!lsbp || lsbp->num().isFourState()
                || selp->lsbConstOutOfRange(selp->fromp()->width() - 1)) {
                return nullptr;
            }
            lsb += lsbp->toSInt();
            if (!width) width = selp->widthConst();
            nodep = selp->fromp();
        }
        AstNodeExpr* const elemp = VN_CAST(nodep, NodeExpr);
        while (const AstArraySel* const aselp = VN_CAST(nodep, ArraySel)) {
            if (!VN_IS(aselp->bitp(), Const)) return nullptr;
            nodep = aselp->fromp();
        }
        const AstVarRef* const refp = VN_CAST(nodep, VarRef);
        // The element is a packed value, not an unpacked array the drivers write whole
        if (!refp || !refp->varp()->isWiredNet()
            || !elemp->dtypep()->skipRefp()->isIntegralOrPacked()) {
            return nullptr;
        }
        if (!width) width = elemp->width();
        return lsb + width <= elemp->width() ? elemp : nullptr;
    }
    static WiredElem wiredElem(AstNodeExpr* elemp) {
        // Net and unpacked indices of an element wiredElemp returned
        std::vector<int> indices;
        while (const AstArraySel* const aselp = VN_CAST(elemp, ArraySel)) {
            indices.insert(indices.begin(), VN_AS(aselp->bitp(), Const)->toSInt());
            elemp = aselp->fromp();
        }
        return {VN_AS(elemp, VarRef)->varp(), indices};
    }

    uint8_t getStrength(const AstAssignW* const nodep, bool value) {
        if (AstStrengthSpec* const strengthSpecp = nodep->strengthSpecp()) {
            return value ? strengthSpecp->strength1() : strengthSpecp->strength0();
        }
        return VStrength::STRONG;  // default strength is strong
    }

    bool assignmentOfValueOnAllBits(const AstAssignW* const nodep, bool value) {
        if (const AstConst* const constp = VN_CAST(nodep->rhsp(), Const)) {
            const V3Number num = constp->num();
            return value ? num.isEqAllOnes() : num.isEqZero();
        }
        return false;
    }

    AstAssignW* getStrongestAssignmentOfValue(const Assigns& assigns, bool value) {
        auto maxIt = std::max_element(
            assigns.begin(), assigns.end(), [&](const AstAssignW* ap, const AstAssignW* bp) {
                const bool valuesOnRhsA = assignmentOfValueOnAllBits(ap, value);
                const bool valuesOnRhsB = assignmentOfValueOnAllBits(bp, value);
                if (!valuesOnRhsA) return valuesOnRhsB;
                if (!valuesOnRhsB) return false;
                return getStrength(ap, value) < getStrength(bp, value);
            });
        // If not all assignments have const with all bits equal to value on the RHS,
        // std::max_element will return one of them anyway, so it has to be checked before
        // returning
        return assignmentOfValueOnAllBits(*maxIt, value) ? *maxIt : nullptr;
    }

    bool isAssignmentNotStrongerThanStrength(const AstAssignW* assignp, uint8_t strength) {
        // If the value of the RHS is known and has all bits equal, only strength corresponding to
        // its value is taken into account. In opposite case, both strengths are compared.
        const uint8_t strength0 = getStrength(assignp, 0);
        const uint8_t strength1 = getStrength(assignp, 1);
        return (strength0 <= strength && strength1 <= strength)
               || (strength0 <= strength && assignmentOfValueOnAllBits(assignp, 0))
               || (strength1 <= strength && assignmentOfValueOnAllBits(assignp, 1));
    }

    // The merge of the drivers' terms, by '|' for a wor, else '&', as a balanced tree, so that
    // walking it recurses only to the log2 of the drivers' number
    static AstNodeExpr* newMergeExpr(std::vector<AstNodeExpr*> termps, FileLine* fl, bool isWor) {
        while (termps.size() > 1) {
            std::vector<AstNodeExpr*> mergeps;
            for (size_t i = 0; i + 1 < termps.size(); i += 2) {
                AstNodeExpr* const mergep
                    = isWor ? static_cast<AstNodeExpr*>(new AstOr{fl, termps[i], termps[i + 1]})
                            : new AstAnd{fl, termps[i], termps[i + 1]};
                mergep->user2Or(U2_WIRED_MERGE);
                mergeps.push_back(mergep);
            }
            if (termps.size() % 2) mergeps.push_back(termps.back());
            termps.swap(mergeps);
        }
        return termps.front();
    }

    void graphWiredAssign(AstAssignW* nodep) {
        // Its terms are clones of the drivers' values, vertices of which are deleted
        nodep->foreach([](AstNode* np) { np->user4p(nullptr); });
        VL_RESTORER(m_graphing);
        VL_RESTORER(m_logicp);
        m_graphing = true;
        m_logicp = nodep;
        nodep->user2Or(U2_GRAPHING);
        iterateAndNextNull(nodep->rhsp());
        m_alhs = true;
        iterateAndNextNull(nodep->lhsp());
        m_alhs = false;
        associateLogic(nodep->rhsp(), nodep);
        associateLogic(nodep, nodep->lhsp());
    }
    void mergeWiredNetsAssignments() {
        // Support for WOR/TRIOR/WAND/TRIAND, by merging the Assignments for the
        // same Net (merge by or for WOR/TIOR and merge by and for WAND/TRIAND), or the same
        // element of an unpacked array of them.
        // A driver of a part select only affects its own bits; the other bits of the
        // driver's term are 0 for an or, 1 for an and.
        std::unordered_set<const AstVar*>
            elemDrivenps;  // Unpacked wired arrays with element drivers
        for (const auto& elemAssigns : m_wiredAssigns) {
            if (!elemAssigns.first.second.empty()) elemDrivenps.insert(elemAssigns.first.first);
        }
        // A driver of a whole unpacked array of wired nets is not split into its elements
        std::vector<const AstAssignW*> unsupps;
        for (const auto& varpAssigns : m_assigns) {
            const AstVar* const varp = varpAssigns.first;
            const Assigns& assigns = varpAssigns.second;
            if (!varp->isWiredNet() || varp->dtypep()->skipRefp()->isIntegralOrPacked()) continue;
            if (assigns.size() <= 1 && !elemDrivenps.count(varp)) continue;
            unsupps.push_back(assigns.back());
        }
        // In source order, not the map's
        std::sort(unsupps.begin(), unsupps.end(), [](const AstAssignW* ap, const AstAssignW* bp) {
            return ap->fileline()->operatorCompare(*bp->fileline()) < 0;
        });
        for (const AstAssignW* const assignp : unsupps) {
            assignp->v3warn(E_UNSUPPORTED,
                            "Unsupported: Driver of a whole unpacked array of wired nets,"
                            " with other drivers of the array: "
                                << VN_AS(assignp->lhsp(), VarRef)->varp()->prettyNameQ());
        }
        for (auto& elemAssigns : m_wiredAssigns) {
            Assigns& assigns = elemAssigns.second;
            if (assigns.size() <= 1) continue;
            AstVar* const varp = elemAssigns.first.first;
            int lsb;
            int selWidth;
            AstNodeExpr* const elemp = wiredElemp(assigns[0]->lhsp(), lsb, selWidth);
            const int width = elemp->width();
            FileLine* const fl = assigns[0]->fileline();
            V3Number driven{fl, width, 0};  // Bits with any driver
            std::vector<AstNodeExpr*> mergeps;  // Terms of the drivers
            std::vector<AstNodeExpr*> termps;  // Values of whole drivers
            for (AstAssignW* const assignp : assigns) {
                AstNodeExpr* termp = assignp->rhsp()->cloneTreePure(false);
                wiredElemp(assignp->lhsp(), lsb, selWidth);
                termps.push_back(selWidth == width ? termp : nullptr);
                V3Number mask{fl, width, 0};
                mask.setMask(selWidth, lsb);
                driven.opOr(V3Number{driven}, mask);
                if (selWidth != width) {
                    termp = new AstShiftL{fl, new AstExtend{fl, termp, width},
                                          new AstConst{fl, static_cast<uint32_t>(lsb)}, width};
                    if (!varp->isWor()) {
                        V3Number notMask{fl, width, 0};
                        notMask.opNot(mask);
                        termp = new AstOr{fl, termp, new AstConst{fl, notMask}};
                    }
                    termp->user2Or(U2_WIRED_PART);
                }
                mergeps.push_back(termp);
            }
            AstNodeExpr* wExp = newMergeExpr(mergeps, fl, varp->isWor());
            // Undriven bits of an and are not driven to 1
            if (!varp->isWor() && !driven.isEqAllOnes()) {
                wExp = new AstAnd{fl, wExp, new AstConst{fl, driven}};
                wExp->user2Or(U2_WIRED_PART);
            }
            AstAssignW* const wAssignp = new AstAssignW{fl, elemp->cloneTreePure(false), wExp};
            assigns[0]->replaceWith(wAssignp);
            for (AstAssignW* const assignp : assigns) {
                m_tgraph.deleteVerticesFromSubtreeRecurse(assignp);
            }
            VL_DO_DANGLING(pushDeletep(assigns[0]), assigns[0]);
            for (size_t i = 1; i < assigns.size(); ++i) {
                VL_DO_DANGLING(pushDeletep(assigns[i]->unlinkFrBack()), assigns[i]);
            }
            // Graphed in place of the drivers, so a z of theirs reaches the net
            graphWiredAssign(wAssignp);
            if (elemAssigns.first.second.empty()) {
                m_assigns[varp] = {wAssignp};
                if (std::find(termps.begin(), termps.end(), nullptr) == termps.end()) {
                    m_wiredDriverps.emplace(varp, std::move(termps));
                }
            }
        }
    }

    void removeNotStrongerAssignments(Assigns& assigns, const AstAssignW* strongestp,
                                      uint8_t greatestKnownStrength, bool keepTristate = false) {
        // Weaker assignments are these assignments that can't change the final value of the net.
        // They can be safely removed. Assignments of the same strength are also removed, because
        // duplicates aren't needed. One problem is with 2 assignments of different values and
        // equal strengths. It should result in assignment of x value, but these values aren't
        // supported now.
        auto removedIt = std::remove_if(assigns.begin(), assigns.end(), [&](AstAssignW* assignp) {
            if (assignp == strongestp) return false;
            if (keepTristate && m_tgraph.isTristate(assignp)) return false;
            if (isAssignmentNotStrongerThanStrength(assignp, greatestKnownStrength)) {
                // Vertices corresponding to nodes from removed assignment's subtree have to be
                // removed.
                m_tgraph.deleteVerticesFromSubtreeRecurse(assignp);
                VL_DO_DANGLING(pushDeletep(assignp->unlinkFrBack()), assignp);
                return true;
            }
            return false;
        });
        assigns.erase(removedIt, assigns.end());
    }

    void removeAssignmentsNotStrongerThanUniformConstant() {
        // If a stronger assignment of a constant with all bits equal to the same
        // value (0 or 1), is found, all weaker assignments can be safely removed.
        for (auto& varpAssigns : m_assigns) {
            Assigns& assigns = varpAssigns.second;
            if (assigns.size() <= 1) continue;
            if (varpAssigns.first->isWiredNet()) continue;
            const AstAssignW* const strongest0p = getStrongestAssignmentOfValue(assigns, 0);
            const AstAssignW* const strongest1p = getStrongestAssignmentOfValue(assigns, 1);
            const AstAssignW* strongestp = nullptr;
            uint8_t greatestKnownStrength = 0;
            const auto getIfStrongest
                = [&](const AstAssignW* const strongestCandidatep, bool value) {
                      if (!strongestCandidatep) return;
                      const uint8_t strength = getStrength(strongestCandidatep, value);
                      if (strength >= greatestKnownStrength) {
                          greatestKnownStrength = strength;
                          strongestp = strongestCandidatep;
                      }
                  };
            getIfStrongest(strongest0p, 0);
            getIfStrongest(strongest1p, 1);

            if (strongestp) {
                removeNotStrongerAssignments(assigns, strongestp, greatestKnownStrength);
            }
        }
    }

    // Whether nodep shifts by a constant amount, moving the bits of its operand, z ones too
    static bool isConstShift(const AstNode* nodep) {
        const AstNodeBiop* const biopp = VN_CAST(nodep, NodeBiop);
        return biopp && (VN_IS(biopp, ShiftL) || VN_IS(biopp, ShiftR) || VN_IS(biopp, ShiftRS))
               && VN_IS(biopp->rhsp(), Const);
    }
    // Variables whose value, z included, nodep's value carries, through the expressions whose
    // enables are built (see getEnExprBasedOnOriginalp); false if it also has other operands
    bool enabledValueReads(const AstNode* nodep, std::vector<AstVar*>& varps) {
        if (const AstVarRef* const refp = VN_CAST(nodep, VarRef)) {
            varps.push_back(refp->varp());
            return true;
        }
        // An inout port of an interface with a force domain has the enable of its net
        if (const AstVarXRef* const refp = VN_CAST(nodep, VarXRef)) {
            if (!isForcedIfacePort(refp->varp())) return false;
            varps.push_back(refp->varp());
            return true;
        }
        if (const AstSel* const selp = VN_CAST(nodep, Sel)) {
            return VN_IS(selp->lsbp(), Const) && enabledValueReads(selp->fromp(), varps);
        }
        if (const AstConcat* const concatp = VN_CAST(nodep, Concat)) {
            return enabledValueReads(concatp->lhsp(), varps)
                   && enabledValueReads(concatp->rhsp(), varps);
        }
        if (const AstCond* const condp = VN_CAST(nodep, Cond)) {
            return enabledValueReads(condp->thenp(), varps)
                   && enabledValueReads(condp->elsep(), varps);
        }
        if (const AstExtend* const extendp = VN_CAST(nodep, Extend)) {
            return enabledValueReads(extendp->lhsp(), varps);
        }
        if (const AstExtendS* const extendp = VN_CAST(nodep, ExtendS)) {
            return enabledValueReads(extendp->lhsp(), varps);
        }
        // A driver of a wired net placed in the bits it drives, see visitWiredPart
        if (nodep->user2() & U2_WIRED_PART) {
            // And's merge, Or's shift, or shift's extend
            const AstNode* termp = VN_AS(nodep, NodeBiop)->lhsp();
            if (const AstShiftL* const shiftp = VN_CAST(termp, ShiftL)) termp = shiftp->lhsp();
            if (const AstExtend* const extendp = VN_CAST(termp, Extend)) termp = extendp->lhsp();
            return enabledValueReads(termp, varps);
        }
        // The merge of a wired net's drivers carries each one's value, z included
        if (nodep->user2() & U2_WIRED_MERGE) {
            const AstNodeBiop* const biopp = VN_AS(nodep, NodeBiop);
            return enabledValueReads(biopp->lhsp(), varps)
                   && enabledValueReads(biopp->rhsp(), varps);
        }
        if (isConstShift(nodep)) return enabledValueReads(VN_AS(nodep, NodeBiop)->lhsp(), varps);
        return VN_IS(nodep, Const);
    }
    void markTristateValueAssigns(AstNodeModule* nodep) {
        // A continuous assignment of a variable's value, z included, to a net drives the net with
        // that variable's enable (IEEE 1800-2023 10.3.2), so the net is tristate if the variable
        // is; so does a blocking one, the update of a net from the clockvar of a clocking block
        // output (IEEE 1800-2023 14.16). The graph does not propagate a tristate variable to the
        // logic reading it, so mark these assignments, then walk the graph again. So too for a
        // tristate net of this module, whose enable is resolved from its drivers, including a net
        // that a marked assignment makes tristate; but not for a port or a pulled net, whose
        // enable does not include its pulls and other modules' drivers, nor for another net, which
        // may be undriven. Only the assignments graphed, and not removed for a stronger driver.
        std::unordered_set<const AstVar*> pulledps;
        nodep->foreach([&](const AstPull* pullp) {
            const AstNode* lhsp = pullp->lhsp();
            if (const AstSel* const selp = VN_CAST(lhsp, Sel)) lhsp = selp->fromp();
            if (const AstVarRef* const refp = VN_CAST(lhsp, VarRef)) pulledps.insert(refp->varp());
        });
        struct Candidate final {
            AstNodeAssign* m_assp;  // The assignment
            const AstVar* m_lhsVarp;  // The net it assigns
            size_t m_pendingNets = 0;  // Nets it reads not yet tristate
            bool m_tristateRead = false;  // Reads something tristate
        };
        std::vector<Candidate> candidates;
        // Candidates by each net they read not yet tristate
        std::unordered_map<const AstVar*, std::vector<size_t>> readerIndexes;
        nodep->foreach([&](AstNodeAssign* assp) {
            if (!VN_IS(assp, AssignW) && !VN_IS(assp, Assign)) return;
            if (!m_tgraph.isGraphed(assp) || m_tgraph.isTristate(assp)) return;
            const AstNode* lhsp = assp->lhsp();
            if (const AstSel* const selp = VN_CAST(lhsp, Sel)) lhsp = selp->fromp();
            const AstVarRef* const lhsRefp = VN_CAST(lhsp, VarRef);
            if (!lhsRefp || !lhsRefp->varp()->isNet()) return;
            // A net also written through a hierarchical reference resolves its other drivers
            // in their modules, so its enable here would miss them
            if (writtenElsewhere(lhsRefp->varp())) return;
            std::vector<AstVar*> readps;
            if (!enabledValueReads(assp->rhsp(), readps)) return;
            for (AstVar* const readp : readps) {
                if (isForcedIfacePort(readp) && !VN_IS(m_modp, Iface)) continue;
                if (readp->isIO() || (readp->isNet() && pulledps.count(readp))) return;
            }
            const size_t index = candidates.size();
            candidates.push_back({assp, lhsRefp->varp()});
            Candidate& cand = candidates.back();
            std::unordered_set<const AstVar*> pendingps;
            for (AstVar* const readp : readps) {
                if (m_tgraph.isTristate(readp) || isForcedIfacePort(readp)) {
                    cand.m_tristateRead = true;
                } else if (readp->isNet() && pendingps.insert(readp).second) {
                    readerIndexes[readp].push_back(index);
                }
            }
            cand.m_pendingNets = pendingps.size();
        });
        // Mark each candidate once all the nets it reads are tristate, and it reads something
        // tristate; a net it makes tristate may let others be marked
        std::vector<size_t> readyIndexes;
        for (size_t i = candidates.size(); i-- > 0;) {
            if (!candidates[i].m_pendingNets && candidates[i].m_tristateRead) {
                readyIndexes.push_back(i);
            }
        }
        std::unordered_set<const AstVar*> tristatedps;  // Nets made tristate by the marking
        bool marked = false;
        while (!readyIndexes.empty()) {
            const Candidate& cand = candidates[readyIndexes.back()];
            readyIndexes.pop_back();
            UINFO(9, "     value of tristate variable " << cand.m_assp);
            m_tgraph.setTristate(cand.m_assp);
            ++m_statValueAssigns;
            marked = true;
            if (!tristatedps.insert(cand.m_lhsVarp).second) continue;
            const auto it = readerIndexes.find(cand.m_lhsVarp);
            if (it == readerIndexes.end()) continue;
            for (const size_t index : it->second) {
                Candidate& readerr = candidates[index];
                readerr.m_tristateRead = true;
                ++m_statValueNetReads;
                if (!--readerr.m_pendingNets) readyIndexes.push_back(index);
            }
        }
        if (marked) m_tgraph.graphWalk(nodep);
    }
    // A forced net has the forced value, z included (IEEE 1800-2023 10.6.2), so a net of this
    // module forced with the value of a tristate variable is tristate too
    void markForcedFromTristate(AstNodeModule* nodep) {
        bool marked = false;
        nodep->foreach([&](const AstAssignForce* forcep) {
            const AstNodeVarRef* const targetp = forceTargetRefp(forcep->lhsp());
            if (!targetp || !VN_IS(targetp, VarRef)) return;
            AstVar* const varp = targetp->varp();
            if (m_tgraph.isTristate(varp) || !varp->isNet() || varp->isIO()
                || m_varAux(varp).inIface || writtenElsewhere(varp) || hasUnresolvedWriter(varp)) {
                return;
            }
            std::vector<AstVar*> readps;
            valueReads(forcep->rhsp(), readps);
            if (std::none_of(readps.begin(), readps.end(),
                             [&](const AstVar* readp) { return m_tgraph.isTristate(readp); })) {
                return;
            }
            UINFO(9, "     forced from a tristate variable " << forcep);
            m_tgraph.setTristate(varp);
            marked = true;
        });
        if (marked) m_tgraph.graphWalk(nodep);
    }
    static void valueReads(AstNode* nodep, std::vector<AstVar*>& varps) {
        // Variables whose value, z included, nodep's value carries: a z read only as e.g. a
        // condition or operator operand gives x, not z (IEEE 1800-2023 11.4)
        if (const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
            varps.push_back(refp->varp());
        } else if (const AstSel* const selp = VN_CAST(nodep, Sel)) {
            valueReads(selp->fromp(), varps);
        } else if (const AstArraySel* const aselp = VN_CAST(nodep, ArraySel)) {
            valueReads(aselp->fromp(), varps);
        } else if (const AstStructSel* const sselp = VN_CAST(nodep, StructSel)) {
            valueReads(sselp->fromp(), varps);
        } else if (const AstConcat* const concatp = VN_CAST(nodep, Concat)) {
            valueReads(concatp->lhsp(), varps);
            valueReads(concatp->rhsp(), varps);
        } else if (const AstReplicate* const repp = VN_CAST(nodep, Replicate)) {
            valueReads(repp->srcp(), varps);
        } else if (const AstExtend* const extendp = VN_CAST(nodep, Extend)) {
            valueReads(extendp->lhsp(), varps);
        } else if (const AstExtendS* const extendsp = VN_CAST(nodep, ExtendS)) {
            valueReads(extendsp->lhsp(), varps);
        } else if (isConstShift(nodep)) {
            valueReads(VN_AS(nodep, NodeBiop)->lhsp(), varps);
        } else if (const AstCond* const condp = VN_CAST(nodep, Cond)) {
            valueReads(condp->thenp(), varps);
            valueReads(condp->elsep(), varps);
        }
    }
    void propagateResolvedInoutReads(AstNodeModule* modp) {
        // A prepared INOUT can carry Z from the parent even when no local driver supplies it.
        // Mark value-transparent forwarding destinations so the read enable follows the data.
        // Create their enables now, which resolution drives; a hierarchical reader in a later
        // module would otherwise create an undriven one. A net with a hierarchical writer
        // keeps none, as the enable would make that writer an unsupported tristate driver.
        std::vector<AstVar*> pendingps;
        std::unordered_set<const AstVar*> visitedps;
        for (AstNode* const itemp : modp->stmtspList()) {
            AstVar* const varp = VN_CAST(itemp, Var);
            if (varp && varp->isInout() && m_varAux(varp).resolvedEnVarp) {
                pendingps.push_back(varp);
                visitedps.emplace(varp);
            }
        }
        for (size_t index = 0; index < pendingps.size(); ++index) {
            const auto it = m_valueReaders.find(pendingps[index]);
            if (it == m_valueReaders.end()) continue;
            for (AstVar* const destp : it->second) {
                if (!destp->isNet() || !destp->dtypep()->skipRefp()->isIntegralOrPacked())
                    continue;
                if (!visitedps.emplace(destp).second) continue;
                m_tgraph.setTristate(destp);
                if (!hasUnresolvedWriter(destp)) getCreateEnVarp(destp, false, modp);
                pendingps.push_back(destp);
            }
        }
    }

    std::unordered_set<const AstVar*> mayBeZVars() {
        // Tristate variables, and variables an assignment in the module forwards one of them
        // to. The graph does not propagate a tristate variable to the logic reading it.
        std::unordered_set<const AstVar*> mayBeZ;
        std::vector<const AstVar*> pending;
        for (const auto& readWriters : m_valueReaders) {
            if (m_tgraph.isTristate(readWriters.first)
                && mayBeZ.insert(readWriters.first).second) {
                pending.push_back(readWriters.first);
            }
        }
        while (!pending.empty()) {
            const AstVar* const varp = pending.back();
            pending.pop_back();
            const auto it = m_valueReaders.find(varp);
            if (it == m_valueReaders.end()) continue;
            for (const AstVar* const writtenp : it->second) {
                if (mayBeZ.insert(writtenp).second) pending.push_back(writtenp);
            }
        }
        return mayBeZ;
    }

    void removeAssignmentsNotStrongerThanNonTristate() {
        // Similar function as removeAssignmentsNotStrongerThanUniformConstant, but here the
        // assignments that have strength not stronger than the strongest assignment with
        // non-tristate RHS are removed. Strengths are compared according to their smaller values,
        // because the values of RHSs are unknown. (Assignments not stronger than strongest
        // constant are already removed.)
        const std::unordered_set<const AstVar*> mayBeZ = mayBeZVars();
        for (auto& varpAssigns : m_assigns) {
            Assigns& assigns = varpAssigns.second;
            if (assigns.size() <= 1) continue;
            if (varpAssigns.first->isWiredNet()) continue;
            auto maxIt = std::max_element(
                assigns.begin(), assigns.end(), [&](const AstAssignW* ap, const AstAssignW* bp) {
                    if (m_tgraph.isTristate(ap)) return !m_tgraph.isTristate(bp);
                    if (m_tgraph.isTristate(bp)) return false;
                    const uint8_t minStrengthA = std::min(getStrength(ap, 0), getStrength(ap, 1));
                    const uint8_t minStrengthB = std::min(getStrength(bp, 0), getStrength(bp, 1));
                    return minStrengthA < minStrengthB;
                });
            // If RHSs of all assignments are tristate, 1st element is returned, so it is
            // needed to check if it is non-tristate.
            const AstAssignW* const strongestp = m_tgraph.isTristate(*maxIt) ? nullptr : *maxIt;
            if (strongestp) {
                // A strongest driver whose value is a variable that may be z does not override
                // the tristate drivers, which win while it is z
                std::vector<AstVar*> readps;
                valueReads(strongestp->rhsp(), readps);
                // So may a net or port of another instance
                const bool strongestMayBeZ
                    = std::any_of(readps.begin(), readps.end(),
                                  [&](const AstVar* varp) { return mayBeZ.count(varp); })
                      || strongestp->rhsp()->exists([](const AstVarXRef* xrefp) {
                             return xrefp->varp()->isIO() || xrefp->varp()->isNet();
                         })
                      || readsZCapableNet(strongestp->rhsp());
                const uint8_t greatestKnownStrength
                    = std::min(getStrength(strongestp, 0), getStrength(strongestp, 1));
                removeNotStrongerAssignments(assigns, strongestp, greatestKnownStrength,
                                             strongestMayBeZ);
            }
        }
    }

    void notePortStrengths(AstNodeModule* nodep) {
        // The strength an output port's drivers all drive both values with, which its
        // connections drive the outside net with (IEEE 1800-2023 28.11); strong if they differ
        for (AstNode* stmtp = nodep->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            AstVar* const varp = VN_CAST(stmtp, Var);
            if (!varp || !varp->isIO() || !varp->direction().isWritable()) continue;
            AuxAstVar& aux = m_varAux(varp);
            if (aux.selBitCount || aux.cellStrengthMixed) continue;
            VStrength strength = aux.cellOutput ? aux.cellStrength : VStrength{VStrength::HIGHZ};
            const auto it = m_assigns.find(varp);
            if (it != m_assigns.end()) {
                for (const AstAssignW* const assignp : it->second) {
                    const VStrength strength0{getStrength(assignp, 0)};
                    const VStrength strength1{getStrength(assignp, 1)};
                    if (strength0 != strength1
                        || (strength != VStrength::HIGHZ && strength0 != strength)) {
                        strength = VStrength::STRONG;
                        break;
                    }
                    strength = strength0;
                }
                // The unequal strengths for 0 and 1 all of its drivers drive with, if any
                const AstAssignW* const firstp = it->second.front();
                const VStrength strength0{getStrength(firstp, 0)};
                const VStrength strength1{getStrength(firstp, 1)};
                if (!aux.cellOutput && packedNet(varp) && strength0 != strength1
                    && strength0 != VStrength::HIGHZ && strength1 != VStrength::HIGHZ
                    && std::all_of(it->second.begin(), it->second.end(),
                                   [&](const AstAssignW* const assignp) {
                                       return getStrength(assignp, 0) == strength0
                                              && getStrength(assignp, 1) == strength1;
                                   })) {
                    aux.outStrength0 = strength0;
                    aux.outStrength1 = strength1;
                }
            }
            if (strength != VStrength::HIGHZ) aux.outStrength = strength;
        }
    }

    // VISITORS
    void visit(AstConst* nodep) override {
        UINFO(9, dbgState() << nodep);
        if (m_graphing) {
            if (!m_alhs && nodep->num().hasZ()) {
                const AstNode* const parentp = nodep->firstAbovep();
                const bool ordinaryComparison = VN_IS(parentp, Eq) || VN_IS(parentp, Neq)
                                                || VN_IS(parentp, Lt) || VN_IS(parentp, LtS)
                                                || VN_IS(parentp, Lte) || VN_IS(parentp, LteS)
                                                || VN_IS(parentp, Gt) || VN_IS(parentp, GtS)
                                                || VN_IS(parentp, Gte) || VN_IS(parentp, GteS);
                // In ordinary comparisons, literal Z is a value, not a tristate driver.
                if (!ordinaryComparison) m_tgraph.setTristate(nodep);
            }
        } else {
            // Detect any Z consts and convert them to 0's with an enable that is also 0.
            if (m_alhs && nodep->user1p()) {
                // A pin with 1'b0 or similar connection results in an assign with constant on LHS
                // due to the pinReconnectSimple call in visit AstPin.
                // We can ignore the output override by making a temporary
                AstVar* const varp = getCreateUnconnVarp(nodep, nodep->dtypep());
                AstNode* const newp = new AstVarRef{nodep->fileline(), varp, VAccess::WRITE};
                UINFO(9, " const->" << newp);
                nodep->replaceWith(newp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            } else if (m_tgraph.isTristate(nodep)) {
                m_tgraph.didProcess(nodep);
                FileLine* const fl = nodep->fileline();
                AstConst* const enp = getNonZConstp(nodep);
                V3Number num1{nodep, nodep->width()};
                num1.opAnd(nodep->num(), enp->num());  // 01X->01X, Z->0
                AstConst* const newconstp = new AstConst{fl, num1};
                nodep->replaceWith(newconstp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
                newconstp->user1p(enp);  // Propagate up constant with non-Z bits as 1
            }
        }
    }

    void visit(AstCond* nodep) override {
        if (m_graphing) {
            iterateChildren(nodep);
            if (m_alhs) {
                associateLogic(nodep, nodep->thenp());
                associateLogic(nodep, nodep->elsep());
            } else {
                associateLogic(nodep->thenp(), nodep);
                associateLogic(nodep->elsep(), nodep);
            }
        } else {
            if (m_alhs && nodep->user1p()) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported LHS tristate construct: " << nodep->prettyTypeNameQ());
                return;
            }
            iterateChildren(nodep);
            UINFO(9, dbgState() << nodep);
            // Generate the new output enable signal for this cond if either
            // expression 1 or 2 have an output enable '__en' signal. If the
            // condition has an enable, not sure what to do, so generate an
            // error.
            AstNodeExpr* const condp = nodep->condp();
            if (condp->user1p()) {
                condp->v3warn(E_UNSUPPORTED, "Unsupported: don't know how to deal with "
                                             "tristate logic in the conditional expression");
            }
            AstNodeExpr* const thenp = nodep->thenp();
            AstNodeExpr* const elsep = nodep->elsep();
            if (thenp->user1p() || elsep->user1p()) {  // else no tristates
                m_tgraph.didProcess(nodep);
                VL_RESTORER(m_inValueEn);
                m_inValueEn = !m_inGateInput;
                AstNodeExpr* const en1p = getEnp(thenp);
                AstNodeExpr* const en2p = getEnp(elsep);
                // The output enable of a cond is a cond of the output enable of the
                // two expressions with the same conditional.
                AstNodeExpr* const enp
                    = new AstCond{nodep->fileline(), condp->cloneTree(false), en1p, en2p};
                UINFO(9, "       newcond " << enp);
                nodep->user1p(enp);  // propagate up COND(lhsp->enable, rhsp->enable)
                if (thenp->user1p() && !thenp->user1p()->backp()) pushDeletep(thenp->user1p());
                if (elsep->user1p() && !elsep->user1p()->backp()) pushDeletep(elsep->user1p());
                thenp->user1p(nullptr);
                elsep->user1p(nullptr);
            }
        }
    }

    void visit(AstExprStmt* nodep) override {
        {
            // Not an lvalue, so on an LHS only as an index, which is read
            VL_RESTORER(m_alhs);
            m_alhs = false;
            iterateChildren(nodep);
        }
        if (m_graphing) {
            associateLogic(nodep->resultp(), nodep);
        } else if (nodep->resultp()->user1p()) {
            nodep->user1p(getEnp(nodep->resultp()));
            nodep->resultp()->user1p(nullptr);
            m_tgraph.didProcess(nodep);
        }
    }

    void visit(AstSel* nodep) override {
        if (m_graphing) {
            iterateChildren(nodep);
            if (m_alhs) {
                associateLogic(nodep, nodep->fromp());
            } else {
                associateLogic(nodep->fromp(), nodep);
            }
        } else {
            if (m_alhs) {
                UINFO(9, dbgState() << nodep);
                if (nodep->user1p()) {
                    // Form a "deposit" instruction.  Would be nicer if we made this a new AST type
                    AstNodeExpr* const newp
                        = newEnableDeposit(nodep, VN_AS(nodep->user1p(), NodeExpr));
                    nodep->fromp()->user1p(newp);  // Push to varref (etc)
                    UINFOTREE(9, newp, "", "assign-sel");
                    m_tgraph.didProcess(nodep);
                }
                iterateChildren(nodep);
            } else {
                // A gate's input in the gate's place has the gate's enable already
                if (nodep->user1p()) return;
                iterateChildren(nodep);
                UINFO(9, dbgState() << nodep);
                if (nodep->lsbp()->user1p()) {
                    nodep->v3warn(E_UNSUPPORTED, "Unsupported RHS tristate construct: "
                                                     << nodep->prettyTypeNameQ());
                }
                if (nodep->fromp()->user1p()) {  // SEL(VARREF, lsb)
                    FileLine* const flp = nodep->fileline();
                    VL_RESTORER(m_inValueEn);
                    m_inValueEn = !m_inGateInput;
                    AstNodeExpr* en1p = getEnp(nodep->fromp());
                    // A bit selected out of range reads x, which is driven (IEEE 1800-2023
                    // 11.5.1), so select from the inverted enable, whose out of range bits read
                    // 0, and invert back
                    const bool mayBeOutOfRange = !VN_IS(nodep->lsbp(), Const);
                    if (mayBeOutOfRange) {
                        en1p = new AstNot{flp, en1p};
                        en1p->dtypeSetBitSized(en1p->op1p()->width(), VSigning::UNSIGNED);
                    }
                    AstNodeExpr* enp = new AstSel{flp, en1p, nodep->lsbp()->cloneTreePure(true),
                                                  nodep->widthConst()};
                    if (mayBeOutOfRange) {
                        enp = new AstNot{flp, enp};
                        enp->dtypeSetBitSized(nodep->widthConst(), VSigning::UNSIGNED);
                    }
                    UINFO(9, "       newsel " << enp);
                    nodep->user1p(enp);  // propagate up SEL(fromp->enable, value)
                    m_tgraph.didProcess(nodep);
                }
            }
        }
    }

    void visit(AstNodeStream* nodep) override {
        if (!nodep->lhsp()->dtypep()->skipRefp()->isIntegralOrPacked()) {
            visit(static_cast<AstNode*>(nodep));
            return;
        }
        if (m_graphing) {
            iterateChildren(nodep);
            if (m_alhs) {
                associateLogic(nodep, nodep->lhsp());
            } else {
                associateLogic(nodep->lhsp(), nodep);
            }
        } else {
            if (!m_alhs) iterateChildren(nodep);
            AstNodeExpr* const sourcep = m_alhs ? nodep : nodep->lhsp();
            AstNodeExpr* const targetp = m_alhs ? nodep->lhsp() : nodep;
            if (sourcep->user1p()) {
                // Keep the data stream on the LHS for V3Const to lower after this pass.
                // Permute the enable as a whole vector instead of splitting it into bits.
                VL_RESTORER(m_inValueEn);
                m_inValueEn = !m_inGateInput;
                AstNodeExpr* enp = getEnp(sourcep);
                sourcep->user1p(nullptr);
                if (VN_IS(nodep, StreamL)) {
                    AstStreamL* const streamp = new AstStreamL{
                        nodep->fileline(), enp, nodep->rhsp()->cloneTreePure(false)};
                    streamp->dtypeFrom(nodep);
                    // As the data, unpacked into a target by the inverse of the packing
                    // (IEEE 1800-2023 11.4.14.3)
                    enp = m_alhs ? V3Const::unpackStreamL(streamp) : streamp;
                }
                targetp->user1p(enp);
                m_tgraph.didProcess(nodep);
            }
            if (m_alhs) iterateChildren(nodep);
        }
    }

    void visit(AstExtend* nodep) override {
        iterateChildren(nodep);
        if (m_graphing) {
            associateLogic(nodep->lhsp(), nodep);
        } else if (AstNodeExpr* const enp = VN_CAST(nodep->lhsp()->user1p(), NodeExpr)) {
            UINFO(9, dbgState() << nodep);
            // The bits a zero extension adds are driven, so the enable extends with ones
            FileLine* const fl = nodep->fileline();
            nodep->lhsp()->user1p(nullptr);
            nodep->user1p(new AstNot{fl, new AstExtend{fl, new AstNot{fl, enp}, nodep->width()}});
            m_tgraph.didProcess(nodep);
        }
    }
    void visit(AstExtendS* nodep) override {
        iterateChildren(nodep);
        if (m_graphing) {
            associateLogic(nodep->lhsp(), nodep);
        } else if (AstNodeExpr* const enp = VN_CAST(nodep->lhsp()->user1p(), NodeExpr)) {
            UINFO(9, dbgState() << nodep);
            // The bits a sign extension adds copy the sign bit, so its enable too
            FileLine* const fl = nodep->fileline();
            nodep->lhsp()->user1p(nullptr);
            nodep->user1p(new AstExtendS{fl, enp, nodep->width()});
            m_tgraph.didProcess(nodep);
        }
    }
    // The bits of a shifted operand move, z ones too, and the bits a shift brings in are driven
    // (IEEE 1800-2023 11.4.10), so the enable of a shift is the enable shifted alike: the
    // complement of the shifted complement for a logical shift, which brings in ones. Only by a
    // constant amount, as only that carries a net's value (see isConstShift)
    template <typename T_Shift>
    void visitShift(T_Shift* nodep, bool logical) {
        if (visitWiredPart(nodep)) return;
        if (!isConstShift(nodep)) {
            visit(static_cast<AstNode*>(nodep));
            return;
        }
        iterateChildren(nodep);
        if (m_graphing) {
            associateLogic(nodep->lhsp(), nodep);
        } else if (AstNodeExpr* const enp = VN_CAST(nodep->lhsp()->user1p(), NodeExpr)) {
            UINFO(9, dbgState() << nodep);
            FileLine* const fl = nodep->fileline();
            nodep->lhsp()->user1p(nullptr);
            AstNodeExpr* const amountp = nodep->rhsp()->cloneTreePure(false);
            T_Shift* const shiftp = new T_Shift{fl, logical ? new AstNot{fl, enp} : enp, amountp};
            shiftp->dtypeFrom(nodep);
            nodep->user1p(logical ? static_cast<AstNodeExpr*>(new AstNot{fl, shiftp}) : shiftp);
            m_tgraph.didProcess(nodep);
        }
    }
    void visit(AstShiftL* nodep) override { visitShift(nodep, true); }
    void visit(AstShiftR* nodep) override { visitShift(nodep, true); }
    // An arithmetic right shift brings in copies of the sign bit, so of its enable too
    void visit(AstShiftRS* nodep) override { visitShift(nodep, false); }
    void visit(AstConcat* nodep) override {
        if (m_graphing) {
            iterateChildren(nodep);
            if (m_alhs) {
                associateLogic(nodep, nodep->lhsp());
                associateLogic(nodep, nodep->rhsp());
            } else {
                associateLogic(nodep->lhsp(), nodep);
                associateLogic(nodep->rhsp(), nodep);
            }
        } else {
            if (m_alhs) {
                UINFO(9, dbgState() << nodep);
                if (nodep->user1p()) {
                    // Each half of the concat gets a select of the enable expression
                    AstNodeExpr* const enp = VN_AS(nodep->user1p(), NodeExpr);
                    nodep->user1p(nullptr);
                    nodep->lhsp()->user1p(new AstSel{nodep->fileline(), enp->cloneTreePure(true),
                                                     nodep->rhsp()->width(),
                                                     nodep->lhsp()->width()});
                    nodep->rhsp()->user1p(
                        new AstSel{nodep->fileline(), enp, 0, nodep->rhsp()->width()});
                    m_tgraph.didProcess(nodep);
                }
                iterateChildren(nodep);
            } else {
                iterateChildren(nodep);
                UINFO(9, dbgState() << nodep);
                // Generate the new output enable signal, just as a concat
                // identical to the data concat
                AstNodeExpr* const expr1p = nodep->lhsp();
                AstNodeExpr* const expr2p = nodep->rhsp();
                if (expr1p->user1p() || expr2p->user1p()) {  // else no tristates
                    m_tgraph.didProcess(nodep);
                    VL_RESTORER(m_inValueEn);
                    m_inValueEn = !m_inGateInput;
                    AstNodeExpr* const en1p = getEnp(expr1p);
                    AstNodeExpr* const en2p = getEnp(expr2p);
                    AstNodeExpr* const enp = new AstConcat{nodep->fileline(), en1p, en2p};
                    UINFO(9, "       newconc " << enp);
                    nodep->user1p(enp);  // propagate up CONCAT(lhsp->enable, rhsp->enable)
                    expr1p->user1p(nullptr);
                    expr2p->user1p(nullptr);
                }
            }
        }
    }

    void visit(AstReplicate* nodep) override {
        if (m_alhs) {
            visit(static_cast<AstNode*>(nodep));
            return;
        }
        iterateChildren(nodep);
        if (m_graphing) {
            associateLogic(nodep->srcp(), nodep);
            return;
        }
        // The enable of a replication with a constant count is the replicated enable
        AstNodeExpr* const srcp = nodep->srcp();
        const AstConst* const countp = VN_CAST(nodep->countp(), Const);
        if (!srcp->user1p() || !countp) return;
        m_tgraph.didProcess(nodep);
        VL_RESTORER(m_inValueEn);
        m_inValueEn = !m_inGateInput;
        AstNodeExpr* const enp
            = new AstReplicate{nodep->fileline(), getEnp(srcp), countp->toUInt()};
        UINFO(9, "       newrep " << enp);
        nodep->user1p(enp);
        srcp->user1p(nullptr);
    }

    void visit(AstNodeConsItem* nodep) override {
        iterateChildren(nodep);
        // Unpacked aggregates have no enables, so Z bits of an item read as 0,
        // as they do for a Z assigned to a non-tristate variable
        if (m_graphing) return;
        if (AstNode* const enp = nodep->valuep()->user1p()) {
            nodep->valuep()->user1p(nullptr);
            VL_DO_DANGLING(pushDeletep(enp), enp);
        }
    }

    void visit(AstBufIf1* nodep) override {
        // For BufIf1, the enable is the LHS expression
        {
            VL_RESTORER(m_inGateInput);
            m_inGateInput = true;
            iterateChildren(nodep);
        }
        UINFO(9, dbgState() << nodep);
        if (m_graphing) {
            associateLogic(nodep->rhsp(), nodep);
            m_tgraph.setTristate(nodep);
        } else {
            UINFOTREE(9, nodep->backp(), "", "bufif");
            if (m_alhs) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported LHS tristate construct: " << nodep->prettyTypeNameQ());
                return;
            }
            m_tgraph.didProcess(nodep);
            AstNodeExpr* const expr1p = nodep->lhsp()->unlinkFrBack();
            AstNodeExpr* const expr2p = nodep->rhsp()->unlinkFrBack();
            AstNodeExpr* enp;
            if (AstNodeExpr* const en2p = VN_AS(expr2p->user1p(), NodeExpr)) {
                enp = new AstAnd{nodep->fileline(), expr1p, en2p};
            } else {
                enp = expr1p;
            }
            expr1p->user1p(nullptr);
            expr2p->user1p(enp);  // Becomes new node
            // Don't need the BufIf any more, can just have the data direct
            nodep->replaceWith(expr2p);
            UINFO(9, "   bufif  datap=" << expr2p);
            UINFO(9, "   bufif  enp=" << enp);
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
    }

    // The merge of two drivers of a wired net: a driver's z bits do not take part (IEEE
    // 1800-2023 6.6.3, Tables 6-3 and 6-4), so are taken as the identity of the merge, 1 for
    // wand and 0 for wor, and a bit of the net is z only where both drivers' are
    void visitWiredMerge(AstNodeBiop* nodep, bool isAnd, AstNodeExpr* en1p, AstNodeExpr* en2p) {
        FileLine* const fl = nodep->fileline();
        AstNodeExpr* const expr1p = nodep->lhsp();
        AstNodeExpr* const expr2p = nodep->rhsp();
        const auto relinkTerm = [&](AstNodeExpr* exprp, AstNodeExpr* enp) {
            VNRelinker relinker;
            exprp->unlinkFrBack(&relinker);
            AstNodeExpr* termp;
            if (isAnd) {
                termp = new AstOr{fl, exprp, new AstNot{fl, enp->cloneTreePure(false)}};
            } else {
                termp = new AstAnd{fl, exprp, enp->cloneTreePure(false)};
            }
            relinker.relink(termp);
        };
        relinkTerm(expr1p, en1p);
        relinkTerm(expr2p, en2p);
        expr1p->user1p(nullptr);
        expr2p->user1p(nullptr);
        nodep->user1p(new AstOr{fl, en1p, en2p});
    }

    // The bits of a wired net a driver of a part drives, see visitWiredPart
    static AstConst* newWiredPartMaskp(AstNodeExpr* nodep) {
        const AstShiftL* const shiftp = VN_IS(nodep, ShiftL)
                                            ? VN_AS(nodep, ShiftL)
                                            : VN_AS(VN_AS(nodep, Or)->lhsp(), ShiftL);
        V3Number mask{nodep, nodep->width(), 0};
        mask.setMask(VN_AS(shiftp->lhsp(), Extend)->lhsp()->width(),
                     VN_AS(shiftp->rhsp(), Const)->toSInt());
        return new AstConst{nodep->fileline(), mask};
    }
    // The bits a driver of a part with no z, or a merge of only such drivers, drives, or nullptr
    // if it is neither
    static AstConst* newWiredPartsMaskp(AstNodeExpr* nodep) {
        if (nodep->user2() & U2_WIRED_PART) return newWiredPartMaskp(nodep);
        if (!(nodep->user2() & U2_WIRED_MERGE) || nodep->user1p()) return nullptr;
        AstNodeBiop* const mergep = VN_AS(nodep, NodeBiop);
        AstConst* const lhsMaskp = newWiredPartsMaskp(mergep->lhsp());
        if (!lhsMaskp) return nullptr;
        AstConst* const rhsMaskp = newWiredPartsMaskp(mergep->rhsp());
        if (!rhsMaskp) {
            VL_DO_DANGLING(lhsMaskp->deleteTree(), lhsMaskp);
            return nullptr;
        }
        lhsMaskp->num().opOr(V3Number{lhsMaskp->num()}, rhsMaskp->num());
        VL_DO_DANGLING(rhsMaskp->deleteTree(), rhsMaskp);
        return lhsMaskp;
    }
    // The drivers of a wired net merged by mergeWiredNetsAssignments with the bits of the net
    // each drives: as one drives z on the other bits, its enable there is 0, and the net's bits
    // no driver drives are z. Its value there is the identity of the merge, which visitWiredMerge
    // takes where the enable is 0.
    bool visitWiredPart(AstNodeExpr* nodep) {
        if (m_graphing || !(nodep->user2() & U2_WIRED_PART)) return false;
        FileLine* const fl = nodep->fileline();
        if (AstAnd* const andp = VN_CAST(nodep, And)) {
            // The merge, and the bits any driver drives
            iterate(andp->lhsp());
            if (AstNodeExpr* const enp = VN_CAST(andp->lhsp()->user1p(), NodeExpr)) {
                andp->lhsp()->user1p(nullptr);
                nodep->user1p(new AstAnd{fl, enp, andp->rhsp()->cloneTreePure(false)});
                m_tgraph.didProcess(nodep);
            }
            return true;
        }
        // A driver of a part, (extended driver << lsb), and for a wand '| bits not driven'
        AstShiftL* const shiftp = VN_IS(nodep, ShiftL) ? VN_AS(nodep, ShiftL)
                                                       : VN_AS(VN_AS(nodep, Or)->lhsp(), ShiftL);
        AstExtend* const extendp = VN_AS(shiftp->lhsp(), Extend);
        AstNodeExpr* const termp = extendp->lhsp();
        iterate(termp);
        if (termp->user1p()) {
            AstNodeExpr* const enp = getEnp(termp);
            termp->user1p(nullptr);
            nodep->user1p(new AstShiftL{fl, new AstExtend{fl, enp, nodep->width()},
                                        shiftp->rhsp()->cloneTreePure(false), nodep->width()});
            m_tgraph.didProcess(nodep);
            m_tgraph.didProcess(shiftp, true);
            m_tgraph.didProcess(extendp, true);
        }
        return true;
    }

    void visitAndOr(AstNodeBiop* nodep, bool isAnd) {
        if (visitWiredPart(nodep)) return;
        iterateChildren(nodep);
        UINFO(9, dbgState() << nodep);
        if (m_graphing) {
            associateLogic(nodep->lhsp(), nodep);
            associateLogic(nodep->rhsp(), nodep);
        } else {
            if (m_alhs && nodep->user1p()) {
                nodep->v3warn(E_UNSUPPORTED,
                              "Unsupported LHS tristate construct: " << nodep->prettyTypeNameQ());
                return;
            }
            // ANDs and Z's have issues. Earlier optimizations convert
            // expressions like "(COND) ? 1'bz : 1'b0" to "COND & 1'bz". So we
            // have to define what is means to AND 1'bz with other
            // expressions. I don't think this is spec, but here I take the
            // approach that when one expression is 1, that the Z passes. This
            // makes the COND's work. It is probably better to not perform the
            // conditional optimization if the bits are Z.
            //
            // ORs have the same issues as ANDs. Earlier optimizations convert
            // expressions like "(COND) ? 1'bz : 1'b1" to "COND | 1'bz". So we
            // have to define what is means to OR 1'bz with other
            // expressions. Here I take the approach that when one expression
            // is 0, that is passes the other.
            AstNodeExpr* const expr1p = nodep->lhsp();
            AstNodeExpr* const expr2p = nodep->rhsp();
            if (!expr1p->user1p() && !expr2p->user1p()) {
                return;  // no tristates in either expression, so nothing to do
            }
            m_tgraph.didProcess(nodep);
            if (nodep->user2() & U2_WIRED_MERGE) {
                // A driver of a part with no z, or a merge of only such drivers, drives its bits
                // alone
                for (AstNodeExpr* const exprp : {expr1p, expr2p}) {
                    if (!exprp->user1p()) {
                        if (AstConst* const maskp = newWiredPartsMaskp(exprp)) {
                            exprp->user1p(maskp);
                        }
                    }
                }
                // A port read keeps its enable here, as its z takes no part in the merge
                const auto mergeEnp = [&](AstNodeExpr* exprp) {
                    return exprp->user1p() && VN_IS(exprp, NodeVarRef)
                               ? VN_AS(exprp->user1p(), NodeExpr)
                               : getEnp(exprp);
                };
                AstNodeExpr* const en1p = mergeEnp(expr1p);
                AstNodeExpr* const en2p = mergeEnp(expr2p);
                visitWiredMerge(nodep, isAnd, en1p, en2p);
                return;
            }
            // That is only for those conditions: an operator gives x, never z, for a z operand
            // (IEEE 1800-2023 11.4), so without a z constant operand the result is driven
            const auto isZConst = [](const AstNodeExpr* exprp) {
                const AstConst* const constp = VN_CAST(exprp, Const);
                return constp && constp->num().hasZ();
            };
            if (!isZConst(expr1p) && !isZConst(expr2p)) {
                for (AstNodeExpr* const exprp : {expr1p, expr2p}) {
                    if (AstNode* const enp = exprp->user1p()) {
                        exprp->user1p(nullptr);
                        VL_DO_DANGLING(pushDeletep(enp), enp);
                    }
                }
                nodep->user1p(newAllZerosOrOnes(nodep, true));
                return;
            }
            AstNodeExpr* en1p = getEnp(expr1p);
            AstNodeExpr* en2p = getEnp(expr2p);
            AstNodeExpr* subexpr1p = expr1p->cloneTreePure(false);
            AstNodeExpr* subexpr2p = expr2p->cloneTreePure(false);
            if (isAnd) {
                subexpr1p = new AstNot{nodep->fileline(), subexpr1p};
                subexpr2p = new AstNot{nodep->fileline(), subexpr2p};
            }
            // The new output enable is en1&en2 | en1&sub1 | en2&sub2, which factors to
            // en1&(en2|sub1) | en2&sub2. That references en1 once and en2 twice. Chained
            // gates (e.g. a many-input primitive) nest on one side, so make the nested
            // (non-leaf) side en1 to keep the enable linear in size.
            if (!en1p->op1p() && en2p->op1p()) {
                std::swap(en1p, en2p);
                std::swap(subexpr1p, subexpr2p);
            }
            // calc new output enable
            AstNodeExpr* const enp = new AstOr{
                nodep->fileline(),
                new AstAnd{nodep->fileline(), en1p, new AstOr{nodep->fileline(), en2p, subexpr1p}},
                new AstAnd{nodep->fileline(), en2p->cloneTree(false), subexpr2p}};
            UINFO(9, "       neweqn " << enp);
            nodep->user1p(enp);
            expr1p->user1p(nullptr);
            expr2p->user1p(nullptr);
        }
    }
    void visit(AstAnd* nodep) override { visitAndOr(nodep, true); }
    void visit(AstOr* nodep) override { visitAndOr(nodep, false); }

    static void clipPartialDriver(AstAssignW* nodep) {
        // A continuous assignment to a constant select partly outside its storage drives only
        // the bits within it (IEEE 1800-2023 11.5.1), so it is resolved as a driver of those
        // bits, from the corresponding bits of its value
        AstSel* const selp = VN_CAST(nodep->lhsp(), Sel);
        if (!selp || !VN_IS(selp->lsbp(), Const)) return;
        int64_t pos = 0;
        if (!constSelPosition(selp, pos)) return;
        const int64_t width = selp->widthConst();
        const int64_t first = std::max<int64_t>(pos, 0);
        const int64_t pastLast = std::min<int64_t>(pos + width, selp->fromp()->width());
        if (first >= pastLast || (first == pos && pastLast == pos + width)) return;
        FileLine* const flp = selp->fileline();
        const int bits = static_cast<int>(pastLast - first);
        AstNodeExpr* const valuep = nodep->rhsp()->unlinkFrBack();
        nodep->rhsp(new AstSel{flp, valuep, static_cast<int>(first - pos), bits});
        AstNodeExpr* const fromp = selp->fromp()->unlinkFrBack();
        selp->replaceWith(new AstSel{flp, fromp, static_cast<int>(first), bits});
        VL_DO_DANGLING(selp->deleteTree(), selp);
    }
    void visitAssign(AstNodeAssign* nodep) {
        if (AstAssignW* const assignWp = VN_CAST(nodep, AssignW)) {
            if (m_graphing) clipPartialDriver(assignWp);
        }
        VL_RESTORER(m_alhs);
        VL_RESTORER(m_assignp);
        VL_RESTORER(m_currentStrength);
        VL_RESTORER(m_currentDelayp);
        m_assignp = nodep;
        if (!m_graphing && m_ifaceGuard && nodep->timingControlp()) {
            std::vector<AstSenItem*> itemps;  // Of an event control within the assignment
            nodep->timingControlp()->foreach([&](AstSenItem* itemp) { itemps.push_back(itemp); });
            for (AstSenItem* const itemp : itemps) visit(itemp);
        }
        if (VN_IS(nodep->rhsp(), CReset)) return;
        if (AstAssignW* const assignWp = VN_CAST(nodep, AssignW)) {
            m_currentDelayp = VN_CAST(assignWp->timingControlp(), Delay);
        }
        if (m_graphing) {
            std::vector<AstVar*> readps;
            valueReads(nodep->rhsp(), readps);
            nodep->lhsp()->foreach([&](const AstVarRef* refp) {
                if (!refp->access().isWriteOrRW()) return;
                for (const AstVar* const readp : readps) {
                    m_valueReaders[readp].push_back(refp->varp());
                }
            });
            if (AstAssignW* assignWp = VN_CAST(nodep, AssignW)) {
                if (assignWp->timingControlp() && !m_currentDelayp) return;
                if (!assignWp->timingControlp()) addToAssignmentList(assignWp);
            }

            // A procedurally written element of an unpacked array, queue or structure, or member
            // of an object, has no enable to hold z, so a z written to it is stored as two-state
            // like x bits, as in functions and tasks. A z compared with ===, !==, ==? or !=? is
            // not written; one compared with === or !== is a test of an enable.
            const auto writesZ = [](const AstConst* constp) {
                const AstNode* const backp = constp->backp();
                return constp->num().hasZ()
                       && !(VN_IS(backp, EqCase) || VN_IS(backp, NeqCase) || VN_IS(backp, EqWild)
                            || VN_IS(backp, NeqWild));
            };
            const AstNodeExpr* lhsBasep = nodep->lhsp();
            while (const AstSel* const selp = VN_CAST(lhsBasep, Sel)) lhsBasep = selp->fromp();
            if (m_procedurep
                && (VN_IS(lhsBasep, ArraySel) || VN_IS(lhsBasep, AssocSel)
                    || VN_IS(lhsBasep, DynArraySel) || VN_IS(lhsBasep, QueueSel)
                    || VN_IS(lhsBasep, WildcardSel) || VN_IS(lhsBasep, CMethodHard)
                    || VN_IS(lhsBasep, StructSel) || VN_IS(lhsBasep, MemberRef))
                && nodep->rhsp()->exists(writesZ)) {
                for (const AstNode* basep = lhsBasep; basep; basep = basep->op1p()) {
                    if (const AstNodeVarRef* const refp = VN_CAST(basep, NodeVarRef)) {
                        m_varAux(refp->varp()).elemZ = true;  // Its base variable
                    }
                }
                // A z compared with === or !== there is still a test of an enable
                nodep->rhsp()->foreach([&](AstNodeBiop* cmpp) {
                    if (VN_IS(cmpp, EqCase) || VN_IS(cmpp, NeqCase)) iterate(cmpp);
                });
                return;
            }
            if (nodep->user2() & U2_GRAPHING) return;
            VL_RESTORER(m_logicp);
            m_logicp = nodep;
            nodep->user2Or(U2_GRAPHING);
            // A highz0/highz1 strength drives z in place of that value
            if (highzStrengthSpecp(nodep)) m_tgraph.setTristate(nodep);
            iterateAndNextNull(nodep->rhsp());
            m_alhs = true;
            iterateAndNextNull(nodep->lhsp());
            m_alhs = false;
            associateLogic(nodep->rhsp(), nodep);
            associateLogic(nodep, nodep->lhsp());
        } else {
            if (nodep->user2() & U2_NONGRAPH) {
                return;  // Iterated here, or created assignment to ignore
            }
            nodep->user2Or(U2_NONGRAPH);
            iterateAndNextNull(nodep->rhsp());
            if (AstStrengthSpec* const specp = highzStrengthSpecp(nodep)) {
                // Drive only bits whose value is not highz strength (IEEE 1800-2023 28.3.2)
                FileLine* const fl = nodep->fileline();
                AstNodeExpr* enp = nodep->rhsp()->cloneTreePure(false);
                if (specp->strength1() == VStrength::HIGHZ) enp = new AstNot{fl, enp};
                if (AstNodeExpr* const rhsEnp = VN_AS(nodep->rhsp()->user1p(), NodeExpr)) {
                    enp = new AstAnd{fl, rhsEnp, enp};
                }
                nodep->rhsp()->user1p(enp);
            }
            if (!nodep->rhsp()->user1p()) {
                if (AstNodeExpr* const enp = newDriverValueEnp(nodep)) nodep->rhsp()->user1p(enp);
                recordForwardedOutput(nodep);
            }
            visitXrefWriterEn(nodep);
            UINFO(9, dbgState() << nodep);
            UINFOTREE(9, nodep, "", "assign");
            if (m_procedurep) {
                UASSERT_OBJ(!VN_IS(nodep, AssignW), nodep,
                            "Continuous assignment inside procedural process");
                AstNodeExpr* const enp
                    = nodep->rhsp()->user1p()
                          ? VN_AS(nodep->rhsp()->user1p(), NodeExpr)->cloneTreePure(false)
                          : newAllZerosOrOnes(nodep->lhsp(), true);
                const bool inserted = m_assignEnps.emplace(nodep, enp).second;
                UASSERT_OBJ(inserted, nodep, "Procedural assignment enable recorded twice");
            }
            // if the rhsp of this assign statement has an output enable driver,
            // then propagate the corresponding output enable assign statement.
            // down the lvalue tree by recursion for eventual attachment to
            // the appropriate output signal's VarRef.
            if (nodep->rhsp()->user1p()) {
                nodep->lhsp()->user1p(nodep->rhsp()->user1p());
                nodep->rhsp()->user1p(nullptr);
                UINFO(9, "   enp<-rhs " << nodep->lhsp()->user1p());
                m_tgraph.didProcess(nodep);
            } else {
                // Non-tristate RHS. For SEL assigns to tristate variables, we still
                // need to track which bits are driven by creating a proper enable.
                if (AstSel* const selp = VN_CAST(nodep->lhsp(), Sel)) {
                    if (AstNodeVarRef* const varrefp = VN_CAST(selp->fromp(), NodeVarRef)) {
                        if (m_tgraph.isTristate(varrefp->varp())) {
                            // Create an all-1s enable for the SEL width - this will be
                            // deposited into the correct bit positions by newEnableDeposit
                            nodep->lhsp()->user1p(nodep->rhsp()->width() == nodep->lhsp()->width()
                                                      ? newClaimedEnp(nodep->rhsp())
                                                      : newAllZerosOrOnes(nodep->lhsp(), true));
                            UINFO(9, "   enp<-nonTri SEL " << nodep->lhsp()->user1p());
                            m_tgraph.didProcess(nodep);
                        } else {
                            m_tgraph.didProcess(nodep, true);
                        }
                    } else {
                        m_tgraph.didProcess(nodep, true);  // LCOV_EXCL_LINE
                    }
                } else {
                    // Don't set user1p here as there are no handlers for many LHS node types
                    // (ArraySel, MemberRef, StructSel, etc.) and checkUnhandled() would error.
                    m_tgraph.didProcess(nodep, true);
                }
            }
            m_alhs = true;  // And user1p() will indicate tristate equation, if any
            if (AstAssignW* const assignWp = VN_CAST(nodep, AssignW)) {
                if (AstStrengthSpec* const specp = assignWp->strengthSpecp()) {
                    if (highzStrengthSpecp(assignWp)) {
                        // Only drives the value whose strength is not highz
                        m_currentStrength = std::max(specp->strength0(), specp->strength1());
                    } else if (specp->strength0() != specp->strength1()) {
                        // Interface drivers retain both source ranks and split their sampled
                        // data/enable before aggregation. The legacy non-interface boundary stays.
                        if (!isIfaceNetLhs(assignWp->lhsp())
                            && !isOnlyAssignmentIsToLhsVar(assignWp)) {
                            assignWp->v3warn(
                                E_UNSUPPORTED,
                                "Unsupported: Unable to resolve unequal strength specifier");
                        }
                    } else {
                        m_currentStrength = specp->strength0();
                    }
                }
            }
            iterateAndNextNull(nodep->lhsp());
        }
    }
    void visit(AstAssignW* nodep) override { visitAssign(nodep); }
    void visit(AstAssign* nodep) override { visitAssign(nodep); }
    void visit(AstAssignDly* nodep) override { visitAssign(nodep); }

    // Whether a z constant in 'nodep' passes to its value: through the operands that select or
    // place bits, not those that are tested or counted, like a z compared with ===
    static bool zReachesValue(const AstNode* nodep) {
        if (const AstConst* const constp = VN_CAST(nodep, Const)) return constp->num().hasZ();
        if (const AstCond* const condp = VN_CAST(nodep, Cond)) {
            return zReachesValue(condp->thenp()) || zReachesValue(condp->elsep());
        }
        if (const AstConcat* const concatp = VN_CAST(nodep, Concat)) {
            return zReachesValue(concatp->lhsp()) || zReachesValue(concatp->rhsp());
        }
        if (const AstReplicate* const repp = VN_CAST(nodep, Replicate)) {
            return zReachesValue(repp->srcp());
        }
        if (const AstSel* const selp = VN_CAST(nodep, Sel)) return zReachesValue(selp->fromp());
        if (isConstShift(nodep)) return zReachesValue(VN_AS(nodep, NodeBiop)->lhsp());
        if (const AstNodeUniop* const uniopp = VN_CAST(nodep, NodeUniop)) {
            return (VN_IS(uniopp, Extend) || VN_IS(uniopp, ExtendS))
                   && zReachesValue(uniopp->lhsp());
        }
        return false;
    }
    static bool forceExprNeverZ(const AstNodeExpr* exprp) {
        if (!exprp->dtypep()->skipRefp()->isFourstate()) return true;
        if (const AstConst* const constp = VN_CAST(exprp, Const)) return !constp->num().hasZ();
        return VN_IS(exprp, NodeBiCom) || VN_IS(exprp, Not)
               || (VN_IS(exprp, CReset) && VN_IS(exprp->dtypep()->skipRefp(), BasicDType));
    }
    bool forceFunctionNeverZ(const AstNodeFTaskRef* callp) {
        AstNodeFTask* const taskp = callp->taskp();
        if (!taskp || !taskp->isFunction() || taskp->dpiImport() || taskp->isVirtual()) {
            return false;
        }
        const auto cached = m_forceFuncNoZ.find(taskp);
        if (cached != m_forceFuncNoZ.end()) return cached->second;
        bool sawValue = false;
        bool unknown = false;
        std::unordered_set<const AstNodeVarRef*> resultWrites;
        taskp->foreach([&](const AstNodeAssign* assignp) {
            const AstNodeVarRef* const refp = forceTargetRefp(assignp->lhsp());
            if (refp && refp->varp() == taskp->fvarp()) {
                sawValue = true;
                unknown |= assignp->lhsp() != refp || !forceExprNeverZ(assignp->rhsp());
                resultWrites.emplace(refp);
            }
        });
        taskp->foreach([&](const AstNodeVarRef* refp) {
            if (refp->varp() == taskp->fvarp() && refp->access().isWriteOrRW()
                && !resultWrites.count(refp)) {
                unknown = true;
            }
        });
        const bool neverZ = sawValue && !unknown;
        m_forceFuncNoZ.emplace(taskp, neverZ);
        return neverZ;
    }
    // Whether a force value may be z. A two-state value, and the result of an operator that
    // turns z into x, never is. Z bits not lowered here (in functions), calls and class members
    // may be; any other node passes on the z of its operands.
    bool mayBeZ(const AstNode* nodep) {
        if (const AstNodeExpr* const exprp = VN_CAST(nodep, NodeExpr)) {
            if (!exprp->dtypep()->skipRefp()->isFourstate()) return false;
        }
        if (const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef)) {
            return !isNeverZVar(refp->varp()) && !m_neverZArgps.count(refp->varp());
        }
        if (const AstConst* const constp = VN_CAST(nodep, Const)) return constp->num().hasZ();
        if (const AstNodeFTaskRef* const callp = VN_CAST(nodep, NodeFTaskRef)) {
            return !forceFunctionNeverZ(callp);
        }
        if (VN_IS(nodep, CMethodHard) || VN_IS(nodep, MemberRef)) return true;
        if (const AstSel* const selp = VN_CAST(nodep, Sel)) return mayBeZ(selp->fromp());
        if (VN_IS(nodep, NodeBiCom) || VN_IS(nodep, Not)) return false;
        for (const AstNode* const opp :
             {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (const AstNode* itemp = opp; itemp; itemp = itemp->nextp()) {
                if (mayBeZ(itemp)) return true;
            }
        }
        return false;
    }
    // Enable of a force value read from a net through selects. An out of range bit reads as x
    // (IEEE 1800-2023 11.5.1), which the force drives, so the enable is selected from its
    // 2-state inverse, whose out of range bits read as 0.
    AstNodeExpr* newForceValueSelEnp(AstNodeExpr* rhsp, AstNodeVarRef* refp) {
        AstNodeExpr* const enp = newEnSelp(rhsp, refp, VAccess::READ);
        if (rhsp == refp) return enp;
        AstNodeExpr* basep = enp;
        while (AstSel* const selp = VN_CAST(basep, Sel)) {
            selp->dtypeSetBitSized(selp->widthConst(), VSigning::UNSIGNED);
            basep = selp->fromp();
        }
        FileLine* const flp = refp->fileline();
        VNRelinker relinker;
        basep->unlinkFrBack(&relinker);
        AstNot* const invertedp = new AstNot{flp, basep};
        invertedp->dtypeSetBitSized(basep->width(), VSigning::UNSIGNED);
        relinker.relink(invertedp);
        AstNot* const resultp = new AstNot{flp, enp};
        resultp->dtypeSetBitSized(enp->width(), VSigning::UNSIGNED);
        return resultp;
    }
    // A forced net bit has the forced value, so it is driven unless that value is z (IEEE
    // 1800-2023 10.6.2). A force of a tristate net therefore also forces those bits of its
    // enable to the enable of the value, and a release releases both. Returns the enable
    // of the value, or nullptr when the value may be z in a way not tracked here.
    AstNodeExpr* newForceValueEnp(AstNodeExpr* rhsp, AstNodeExpr* lhsp) {
        if (!mayBeZ(rhsp)) return newAllZerosOrOnes(lhsp, true);
        AstNodeExpr* basep = rhsp;
        while (AstSel* const selp = VN_CAST(basep, Sel)) basep = selp->fromp();
        AstNodeVarRef* const refp = VN_CAST(basep, NodeVarRef);
        if (refp && isTristateVar(refp->varp())) {
            if (!forceRhsRefp(rhsp)) return nullptr;
            AstVar* const varp = refp->varp();
            const AuxAstVar& aux = m_varAux(varp);
            if (varp->isIO()) {
                return rhsp == basep && aux.forceRhsReadEn && !aux.outVarp
                           ? newEnSelp(rhsp, refp, VAccess::READ)
                           : nullptr;
            }
            // The enable of a net excludes its pull, which a force of the net overrides. Of a
            // forced net, only the enable of an interface strength net, or of a forced net a
            // strength resolver reads, is taken here
            if (!aux.bitPulls.empty()) return nullptr;
            if (!varp->isForced()) {
                return aux.pullp ? newAllZerosOrOnes(lhsp, true) : newForceValueSelEnp(rhsp, refp);
            }
            if (!aux.pullp && (isIfaceStrengthNet(varp) || m_forceStrengthSourceps.count(varp))) {
                return newForceValueSelEnp(rhsp, refp);
            }
            return nullptr;
        }
        return nullptr;
    }
    void addForceEnable(AstNodeStmt* stmtp, AstNodeExpr* lhsp, AstNodeVarRef* refp,
                        AstNodeExpr* enValuep) {
        // The enable has a continuous driver, so its release restores the driven value; being
        // forced, it must not be folded into its readers
        AstVar* const enVarp = getCreateForceEnVarp(refp->varp());
        enVarp->isContinuously(true);
        enVarp->setForcedByCode();
        // A release of a net restores the resolved value of its drivers; a port's value is
        // its connection's, see makeForcedPortEn
        if (!m_varAux(refp->varp()).forcedPortEnVarp && !refp->varp()->isIO()) {
            refp->varp()->isContinuously(true);
        }
        AstNodeExpr* const enLhsp = newEnSelp(lhsp, refp, refp->access());
        // A force overrides a pull, so the pull-aware read enable is forced the same way
        if (AstVar* const readEnVarp = m_varAux(refp->varp()).pullReadEnVarp) {
            readEnVarp->setForcedByCode();
            AstNodeExpr* const readEnLhsp = newEnSelp(lhsp, refp, refp->access(), readEnVarp);
            if (enValuep) {
                stmtp->addNextHere(new AstAssignForce{stmtp->fileline(), readEnLhsp,
                                                      enValuep->cloneTreePure(false)});
            } else {
                stmtp->addNextHere(new AstRelease{stmtp->fileline(), readEnLhsp});
            }
        }
        if (enValuep) {
            stmtp->addNextHere(new AstAssignForce{stmtp->fileline(), enLhsp, enValuep});
        } else {
            stmtp->addNextHere(new AstRelease{stmtp->fileline(), enLhsp});
        }
    }
    void visitForceLhs(AstNodeStmt* nodep, AstNodeExpr* lhsp) {
        VL_RESTORER(m_inForceLhs);
        m_inForceLhs = true;
        iterateAndNextNull(lhsp);
        checkUnhandled(nodep);
    }
    // Queue a force or release of a net whose enable may be forced with it for
    // pairForceEnables, with the enable of a constant force value, which this pass lowers in
    // place
    void queueForceEnable(AstNodeStmt* stmtp) {
        AstAssignForce* const forcep = VN_CAST(stmtp, AssignForce);
        AstNodeExpr* const lhsp = forcep ? forcep->lhsp() : VN_AS(stmtp, Release)->lhsp();
        AstNodeVarRef* const refp = forceTargetRefp(lhsp);
        if (!refp) return;
        if (!isForceOverrideNet(refp->varp()) && !m_varAux(refp->varp()).forcedPortEnVarp
            && !forcesCarriedEn(refp->varp()) && !forcesWriterEn(refp->varp())) {
            return;
        }
        AstVar* const varp = refp->varp();
        // The resolution of a net of this module drives its enable only if it exists by then
        if (m_tgraph.isTristate(varp)) getCreateEnVarp(varp, false);
        // Of a value lowered here, only a constant's enable is exactly its z bits
        AstNodeExpr* enp = forcep ? VN_AS(forcep->rhsp()->user1p(), NodeExpr) : nullptr;
        if (enp) {
            forcep->rhsp()->user1p(nullptr);
            if (!VN_IS(forcep->rhsp(), Const)) VL_DO_CLEAR(enp->deleteTree(), enp = nullptr);
        }
        m_forceEnables.emplace_back(stmtp, enp);
        // The value of a port this module reads has its connection's enable, see
        // newForcedValueEnp
        if (forcep && m_ifaceGuard && inIfaceScope(varp)) {
            forcep->rhsp()->foreach([this](const AstVarRef* refp) {
                if (mayBeGuardedZ(refp->varp()) && readsConnectionEn(refp)) {
                    getCreateRenVarp(refp->varp());
                }
            });
        }
        // A tristate variable of this module read by the value needs its enable variable
        // before insertTristates
        if (forcep) {
            forcep->rhsp()->foreach([this](const AstVarRef* refp) {
                if (m_tgraph.isTristate(refp->varp())) getCreateEnVarp(refp->varp(), false);
            });
        }
    }
    // Enable of the value of a force, with m_ifaceGuard, through selects, concatenations and
    // conditions; nullptr if a net or port it reads may be z and its enable is not known here
    AstNodeExpr* newForcedValueEnp(AstNodeExpr* valuep) {
        if (!passedGuardedZ(valuep)) return newAllZerosOrOnes(valuep, true);
        FileLine* const flp = valuep->fileline();
        if (AstCond* const condp = VN_CAST(valuep, Cond)) {
            if (!condp->condp()->isPure()) return nullptr;
            AstNodeExpr* const thenEnp = newForcedValueEnp(condp->thenp());
            AstNodeExpr* const elseEnp = thenEnp ? newForcedValueEnp(condp->elsep()) : nullptr;
            if (elseEnp) {
                return new AstCond{flp, condp->condp()->cloneTreePure(false), thenEnp, elseEnp};
            }
            if (thenEnp) VL_DO_DANGLING(thenEnp->deleteTree(), thenEnp);
            return nullptr;
        }
        if (AstConcat* const concatp = VN_CAST(valuep, Concat)) {
            AstNodeExpr* const lhsEnp = newForcedValueEnp(concatp->lhsp());
            AstNodeExpr* const rhsEnp = lhsEnp ? newForcedValueEnp(concatp->rhsp()) : nullptr;
            if (rhsEnp) return new AstConcat{flp, lhsEnp, rhsEnp};
            if (lhsEnp) VL_DO_DANGLING(lhsEnp->deleteTree(), lhsEnp);
            return nullptr;
        }
        AstNodeExpr* basep = valuep;
        while (AstSel* const selp = VN_CAST(basep, Sel)) basep = selp->fromp();
        AstNodeVarRef* const refp = VN_CAST(basep, NodeVarRef);
        if (!refp) return nullptr;
        const AuxAstVar& aux = m_varAux(refp->varp());
        AstVar* enVarp = aux.resolvedEnVarp ? aux.resolvedEnVarp : aux.xrefWriterEnVarp;
        if (!enVarp && refp->varp()->isIO()) {
            // A port is driven as its connection is, not only as its module drives it
            if (!VN_IS(refp, VarRef) || !aux.renVarp) return nullptr;
            AstNodeExpr* enp = newEnSelp(valuep, refp, VAccess::READ, aux.renVarp);
            if (drivenByModule(refp->varp())) {
                enp = new AstOr{flp, enp, newEnSelp(valuep, refp, VAccess::READ)};
            }
            return enp;
        }
        if (!enVarp) enVarp = contribEnVarp(refp->varp());
        return enVarp ? newEnSelp(valuep, refp, VAccess::READ, enVarp) : nullptr;
    }
    // Pair each queued force or release with one of the enable; the z-ness of a value is
    // known only once every module is processed
    void pairForceEnables() {
        for (const auto& pair : m_forceEnables) {
            AstNodeStmt* const stmtp = pair.first;
            AstAssignForce* const forcep = VN_CAST(stmtp, AssignForce);
            AstNodeExpr* const lhsp = forcep ? forcep->lhsp() : VN_AS(stmtp, Release)->lhsp();
            AstNodeVarRef* const refp = forceTargetRefp(lhsp);
            AstNodeExpr* enp = pair.second;
            AstVar* const varp = refp->varp();
            // A net with no enable, as neither its module drives it high impedance nor any
            // module reads its high impedance state, cannot hold a forced z
            if (!isForcedEnableNet(varp)) {
                // A z constant, lowered or in a task
                const AstConst* const enConstp = VN_CAST(enp, Const);
                const AstConst* const constp = forcep ? VN_CAST(forcep->rhsp(), Const) : nullptr;
                if ((enConstp && !enConstp->num().isEqAllOnes())
                    || (constp && constp->num().hasZ())) {
                    stmtp->v3warn(E_UNSUPPORTED,
                                  "Unsupported: Force of high impedance bits of a net with no"
                                  " tristate driver or high impedance read: "
                                      << refp->prettyNameQ());
                }
                if (enp) VL_DO_DANGLING(enp->deleteTree(), enp);
                continue;
            }
            if (AstConst* const constp = forcep ? VN_CAST(forcep->rhsp(), Const) : nullptr) {
                if (constp->num().hasZ()) {
                    // A z constant in a task is not lowered yet; its z bits drive 0
                    enp = getNonZConstp(constp);
                    V3Number num{constp, constp->width()};
                    num.opAnd(constp->num(), VN_AS(enp, Const)->num());
                    constp->replaceWith(new AstConst{constp->fileline(), num});
                    VL_DO_DANGLING(pushDeletep(constp), constp);
                }
            }
            if (forcep && !enp) {
                enp = newForceValueEnp(forcep->rhsp(), lhsp);
                // A net taken as never z may be z by what drives it
                if (m_ifaceGuard && !m_neverZForceps.count(forcep) && (!enp || VN_IS(enp, Const))
                    && passedGuardedZ(forcep->rhsp())
                    && (enp || forcesWriterEn(varp)
                        || (isForcedIfaceTri(varp) && !isIfaceStrengthNet(varp)))) {
                    if (enp) VL_DO_CLEAR(enp->deleteTree(), enp = nullptr);
                    enp = newForcedValueEnp(forcep->rhsp());
                    if (!enp) {
                        m_unknownEnps.emplace(getCreateForceEnVarp(varp));
                        enp = newAllZerosOrOnes(lhsp, true);
                    }
                }
            }
            // The value of nets and ports known never to be z is driven, and one of m_ifaceScopeps
            // not taken as such; without the rest of the support, any value is
            if (forcep && !enp && m_ifaceGuard && isForcedIfaceTri(varp)
                && !isIfaceStrengthNet(varp) && !passedGuardedZ(forcep->rhsp())) {
                bool other = ::passesZ(forcep->rhsp(), [](const AstVar*) {});
                foreachOtherZ(forcep->rhsp(), [&](const AstVar*) { other = true; });
                if (!other || !inIfaceScope(varp)) enp = newAllZerosOrOnes(lhsp, true);
            }
            // A forced port's own enable takes a value whose z is not tracked as driven, as the
            // port's value lowering does; so does a value found never to be z
            if (forcep && !enp
                && (m_varAux(varp).forcedPortEnVarp
                    || (m_neverZForceps.count(forcep) && !isIfaceStrengthNet(varp)))) {
                enp = newAllZerosOrOnes(lhsp, true);
            }
            if (forcep && !enp) {
                if (isIfaceStrengthNet(refp->varp())) {
                    forcep->rhsp()->v3warn(E_UNSUPPORTED,
                                           "Unsupported: Force of interface strength net with a "
                                           "value that may be high impedance: "
                                               << refp->prettyNameQ());
                } else {
                    forcep->rhsp()->v3warn(E_UNSUPPORTED,
                                           "Unsupported: Force of tristate net with a value that "
                                           "may be high impedance: "
                                               << refp->prettyNameQ());
                }
                continue;
            }
            addForceEnable(stmtp, lhsp, refp, enp);
            m_pairedForces.emplace(stmtp);
        }
    }
    // With m_ifaceGuard, take the enables of a net or port as not known if a force of it, in any
    // instance, does not force one of them, see rejectUndrivenEnables
    void findUnpairedForces(AstNetlist* netlistp) {
        if (!m_ifaceGuard) return;
        netlistp->foreach([&](const AstAssignForce* forcep) {
            if (m_pairedForces.count(forcep)) return;
            const AstNodeVarRef* const refp = forceTargetRefp(forcep->lhsp());
            if (!refp || !mayBeGuardedZ(refp->varp())) return;
            const AuxAstVar& aux = m_varAux(refp->varp());
            foreachEnable(refp->varp(),
                          [&](const AstVar* enVarp) { m_unknownEnps.emplace(enVarp); });
        });
    }
    // Visit the enables a variable may have
    // What reads a net of an interface through a virtual interface, or in a method called through
    // one, depends on the net's enables as on the net. A read is of the bits not driven, which as
    // the net's value start as those of a net driven to 0: that is what a block sees that runs
    // before they are first evaluated, and not again.
    void keepIfaceEnables(AstNetlist* netlistp) {
        std::unordered_map<const AstVar*, AstVar*> enabledps;  // Net of each enable
        std::vector<AstNode*> waitRootps;  // Events and conditions waited for
        // The interfaces of virtual interfaces, and those within them
        std::vector<const AstNode*> pendingps;
        netlistp->foreach([&](const AstIfaceRefDType* dtypep) {
            if (dtypep->isVirtual()) pendingps.push_back(dtypep->ifaceViaCellp());
        });
        std::unordered_set<const AstNode*> virtualps;
        while (!pendingps.empty()) {
            const AstNode* const ifacep = pendingps.back();
            pendingps.pop_back();
            if (!ifacep || !virtualps.emplace(ifacep).second) continue;
            ifacep->foreach([&](const AstCell* cellp) {
                if (VN_IS(cellp->modp(), Iface)) pendingps.push_back(cellp->modp());
            });
        }
        netlistp->foreach([&](AstIface* ifacep) {
            if (!virtualps.count(ifacep)) return;
            for (AstNode* stmtp = ifacep->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                AstVar* const varp = VN_CAST(stmtp, Var);
                if (!varp || !mayBeGuardedZ(varp)) continue;
                varp->isIfaceTristate(true);
                if (!varp->sensIfacep()) varp->sensIfacep(ifacep);
                foreachEnable(varp, [&](const AstVar* constEnVarp) {
                    AstVar* const enVarp = const_cast<AstVar*>(constEnVarp);
                    if (!VN_IS(findParentModule(enVarp), Iface)) return;
                    enVarp->isIfaceTristate(true);
                    enVarp->sensIfacep(ifacep);
                    enabledps.emplace(enVarp, varp);
                });
            }
        });
        // What waits for a net reads its value and enable from one net, as they may be updated one
        // after the other, so a change of both would be two, or one to a value it never has
        std::unordered_map<const AstVar*, AstVar*> stateVarps;
        const auto waitFor = [&](AstNode* rootp) {
            std::vector<AstMemberRef*> readps;
            std::unordered_map<const AstVar*, const AstVar*> enVarps;
            rootp->foreach([&](AstMemberRef* refp) {
                if (!refp->access().isReadOnly()) return;
                readps.push_back(refp);
                const auto it = enabledps.find(refp->varp());
                if (it != enabledps.end()) enVarps.emplace(it->second, refp->varp());
            });
            for (AstMemberRef* const refp : readps) {
                const auto netIt = enabledps.find(refp->varp());
                const bool isEn = netIt != enabledps.end();
                const auto it = enVarps.find(isEn ? netIt->second : refp->varp());
                if (it == enVarps.end() || (isEn && it->second != refp->varp())) continue;
                AstVar* const netVarp = isEn ? netIt->second : refp->varp();
                AstVar* const enVarp = const_cast<AstVar*>(it->second);
                FileLine* const flp = refp->fileline();
                const int width = netVarp->width();
                AstVar*& stateVarpr = stateVarps[enVarp];
                if (!stateVarpr) {
                    stateVarpr
                        = new AstVar{enVarp->fileline(), VVarType::MODULETEMP,
                                     enVarp->name() + "__Vstate", VFlagBitPacked{}, 2 * width};
                    stateVarpr->setDfgTriLowered();
                    stateVarpr->isIfaceTristate(true);
                    stateVarpr->sensIfacep(enVarp->sensIfacep());
                    AstNodeModule* const ifacep = findParentModule(enVarp);
                    ifacep->addStmtsp(stateVarpr);
                    ifacep->addStmtsp(new AstAlways{new AstAssignW{
                        flp, new AstVarRef{flp, stateVarpr, VAccess::WRITE},
                        new AstConcat{flp,
                                      new AstNot{flp, new AstVarRef{flp, enVarp, VAccess::READ}},
                                      new AstVarRef{flp, netVarp, VAccess::READ}}}});
                }
                VNRelinker relinker;
                refp->unlinkFrBack(&relinker);
                AstNodeExpr* newp = new AstSel{
                    flp, new AstMemberRef{flp, refp->fromp()->unlinkFrBack(), stateVarpr},
                    isEn ? width : 0, width};
                if (isEn) newp = new AstNot{flp, newp};
                relinker.relink(newp);
                VL_DO_DANGLING(pushDeletep(refp), refp);
            }
        };
        netlistp->foreach([&](AstNode* nodep) {
            if (VN_IS(nodep, SenTree)) {
                waitRootps.push_back(nodep);
            } else if (AstWait* const waitp = VN_CAST(nodep, Wait)) {
                waitRootps.push_back(waitp->condp());
            }
        });
        for (AstNode* const rootp : waitRootps) waitFor(rootp);
        std::vector<AstMemberRef*> refps;
        netlistp->foreach([&](AstMemberRef* refp) {
            const AstVar* const varp = refp->varp();
            if (varp && varp->isIfaceTristate() && varp->isTemp() && refp->access().isReadOnly()) {
                refps.push_back(refp);
            }
        });
        std::unordered_map<const AstVar*, AstVar*> floatVarps;
        for (AstMemberRef* const refp : refps) {
            AstVar* const enVarp = refp->varp();
            FileLine* const flp = refp->fileline();
            AstVar*& floatVarpr = floatVarps[enVarp];
            if (!floatVarpr) {
                floatVarpr = new AstVar{enVarp->fileline(), VVarType::MODULETEMP,
                                        enVarp->name() + "__Vfloat", enVarp};
                floatVarpr->setDfgTriLowered();
                floatVarpr->isIfaceTristate(true);
                floatVarpr->sensIfacep(enVarp->sensIfacep());
                AstNodeModule* const ifacep = findParentModule(enVarp);
                ifacep->addStmtsp(floatVarpr);
                ifacep->addStmtsp(new AstAlways{
                    new AstAssignW{flp, new AstVarRef{flp, floatVarpr, VAccess::WRITE},
                                   new AstNot{flp, new AstVarRef{flp, enVarp, VAccess::READ}}}});
            }
            AstNodeExpr* const newp = new AstNot{
                flp, new AstMemberRef{flp, refp->fromp()->unlinkFrBack(), floatVarpr}};
            refp->replaceWith(newp);
            VL_DO_DANGLING(pushDeletep(refp), refp);
        }
    }
    // Mark the enables of nets that are never z, which never change
    void keepDrivenEnables(AstNetlist* netlistp) {
        netlistp->foreach([&](const AstVar* varp) {
            if (!inIfaceScope(varp) || !(varp->isNet() || varp->isIO()) || varp->isFuncLocal()
                || mayBeGuardedZ(varp)) {
                return;
            }
            foreachEnable(varp, [](const AstVar* enVarp) {
                const_cast<AstVar*>(enVarp)->isDrivenEnable(true);
            });
        });
    }
    void foreachEnable(const AstVar* varp, const std::function<void(const AstVar*)>& f) {
        const AuxAstVar* const auxp = m_varAux.tryGet(varp);
        if (const AstVar* const enVarp = VN_CAST(varp->user1p(), Var)) f(enVarp);
        if (!auxp) return;
        for (const AstVar* const enVarp :
             {auxp->resolvedEnVarp, auxp->forcedPortEnVarp, auxp->renVarp, auxp->xrefWriterEnVarp,
              auxp->xrefReadEnVarp, auxp->pullReadEnVarp, auxp->drivenEnVarp}) {
            if (enVarp) f(enVarp);
        }
    }
    // The outputs that connect a net a force names, itself or through an inout port, or a net
    // with another driver, or that connect such an output: that changes the value read of them,
    // but not their enable, which is of their own drivers
    void findReplacedOutputs(AstNetlist* netlistp, std::unordered_set<const AstVar*>& outputps) {
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> joinsp;
        std::unordered_map<const AstVar*, std::vector<const AstVar*>> connectingps;
        std::vector<const AstVar*> pendingps;
        std::unordered_set<const AstVar*> seenps;
        const auto add = [&](const AstVar* varp) {
            if (seenps.emplace(varp).second) pendingps.push_back(varp);
        };
        netlistp->foreach([&](const AstNode* nodep) {
            if (const AstAssignForce* const forcep = VN_CAST(nodep, AssignForce)) {
                forcep->lhsp()->foreach([&](const AstNodeVarRef* refp) {
                    if (refp->access().isWriteOrRW()) add(refp->varp());
                });
            } else if (const AstPin* const pinp = VN_CAST(nodep, Pin)) {
                const AstVar* const portp = pinp->modVarp();
                if (!portp || !pinp->exprp()) return;
                const bool joined = portp->declDirection() == VDirection::INOUT;
                if (!joined && portp->declDirection() != VDirection::OUTPUT) return;
                pinp->exprp()->foreach([&](const AstNodeVarRef* refp) {
                    if (joined) {
                        joinsp[portp].push_back(refp->varp());
                        joinsp[refp->varp()].push_back(portp);
                    } else {
                        connectingps[refp->varp()].push_back(portp);
                    }
                });
            }
        });
        // So does another driver of the net, whose value an output reads as well
        std::unordered_set<const AstVar*> drivenps;
        netlistp->foreach([&](const AstAssignW* assignp) {
            assignp->lhsp()->foreach([&](const AstNodeVarRef* refp) {
                if (refp->access().isWriteOrRW()) drivenps.emplace(refp->varp());
            });
        });
        for (const auto& pair : connectingps) {
            if (pair.second.size() > 1 || drivenps.count(pair.first) || joinsp.count(pair.first)) {
                add(pair.first);
            }
        }
        while (!pendingps.empty()) {
            const AstVar* const varp = pendingps.back();
            pendingps.pop_back();
            const auto joinIt = joinsp.find(varp);
            if (joinIt != joinsp.end()) {
                for (const AstVar* const otherp : joinIt->second) add(otherp);
            }
            const auto it = connectingps.find(varp);
            if (it == connectingps.end()) continue;
            for (const AstVar* const portp : it->second) {
                outputps.emplace(portp);
                add(portp);
            }
        }
    }
    void visit(AstAssignForce* nodep) override {
        if (m_graphing) {
            const AstVarRef* const rhsRefp = VN_CAST(nodep->rhsp(), VarRef);
            const AstVarRef* const targetp = VN_CAST(forceTargetRefp(nodep->lhsp()), VarRef);
            if (rhsRefp && rhsRefp->varp()->isInput() && m_varAux(rhsRefp->varp()).forceRhsReadEn
                && targetp && !targetp->varp()->isIO() && isForceOverrideNet(targetp->varp())
                && !hasUnresolvedWriter(targetp->varp())) {
                // The force can introduce Z even if all normal drivers are always driven.
                m_tgraph.setTristate(targetp->varp());
            }
        }
        iterateAndNextNull(nodep->rhsp());
        if (!m_graphing) queueForceEnable(nodep);
        // A force of an unconnected input its module drives, with a value that may be z, has
        // no net to carry the z
        if (AstNode* enp = nodep->rhsp()->user1p()) {
            const AstVarXRef* const xrefp = VN_CAST(forceTargetRefp(nodep->lhsp()), VarXRef);
            if (xrefp && m_varAux(xrefp->varp()).drivenInside
                && !m_tgraph.isTristate(xrefp->varp())) {
                nodep->v3warn(
                    E_UNSUPPORTED,
                    "Unsupported: Force of input port "
                        << AstNode::prettyNameQ(xrefp->dotted() + "." + xrefp->varp()->name())
                        << " left unconnected with local drivers to a value that may"
                           " be z.");
                nodep->rhsp()->user1p(nullptr);
                VL_DO_DANGLING(enp->deleteTree(), enp);
            }
        }
        VL_RESTORER(m_forceNeverZ);
        m_forceNeverZ = forceExprNeverZ(nodep->rhsp());
        visitForceLhs(nodep, nodep->lhsp());
    }
    void visit(AstRelease* nodep) override {
        if (!m_graphing) queueForceEnable(nodep);
        visitForceLhs(nodep, nodep->lhsp());
    }

    void visit(AstNodeProcedure* nodep) override {
        VL_RESTORER(m_procedurep);
        const AstAlways* const alwaysp = VN_CAST(nodep, Always);
        m_procedurep = alwaysp && alwaysp->keyword() == VAlwaysKwd::CONT_ASSIGN ? nullptr : nodep;
        iterateChildren(nodep);
        checkUnhandled(nodep);
    }
    void visit(AstAlias* nodep) override {
        VL_RESTORER(m_alhs);
        VL_RESTORER(m_inAlias);
        m_inAlias = true;
        if (m_graphing) {
            if (nodep->user2() & U2_GRAPHING) return;
            m_alhs = true;  // In AstAlias all operands should be considered as lhs
            iterateChildren(nodep);
            for (AstNode* const itemp : nodep->itemspList()) {
                associateLogic(itemp, nodep);
                associateLogic(nodep, itemp);
            }
        } else {
            iterateChildren(nodep);
        }
    }

    // A net or port that may be z whose z the value of an expression passes on, or nullptr
    const AstVar* passedGuardedZ(const AstNodeExpr* exprp) const {
        const AstVar* resultp = nullptr;
        passesZ(exprp, [&](const AstVar* varp) {
            if (mayBeGuardedZ(varp)) resultp = varp;
        });
        return resultp ? resultp : passedMemberZ(exprp);
    }
    // One read through a virtual interface, or nullptr
    const AstVar* passedMemberZ(const AstNode* nodep) const {
        if (const AstMemberRef* const refp = VN_CAST(nodep, MemberRef)) {
            return refp->varp() && mayBeGuardedZ(refp->varp()) ? refp->varp() : nullptr;
        }
        if (blocksZ(nodep) || VN_IS(nodep, NodeFTaskRef)) return nullptr;
        for (const AstNode* childp :
             {nodep->op1p(), nodep->op2p(), nodep->op3p(), nodep->op4p()}) {
            for (; childp; childp = childp->nextp()) {
                if (const AstVar* const varp = passedMemberZ(childp)) return varp;
            }
        }
        return nullptr;
    }
    // Whether guardedEnp forms the enable of a value: of no net or port that may be z, or of
    // those through selects, concatenations, replications, extensions and conditions only
    bool formsGuardedEn(const AstNodeExpr* exprp) {
        if (VN_IS(exprp, ShiftL) || VN_IS(exprp, ShiftR) || VN_IS(exprp, ShiftRS)) {
            return !readsGuardedZ(exprp);
        }
        // Other operators give x, never z, for a z
        if (!passedGuardedZ(exprp)) return true;
        if (const AstSampled* const sampledp = VN_CAST(exprp, Sampled)) {
            const AstNodeExpr* const valuep = VN_CAST(sampledp->exprp(), NodeExpr);
            return valuep && formsGuardedEn(valuep);
        }
        if (const AstConcat* const concatp = VN_CAST(exprp, Concat)) {
            return formsGuardedEn(concatp->lhsp()) && formsGuardedEn(concatp->rhsp());
        }
        if (const AstReplicate* const repp = VN_CAST(exprp, Replicate)) {
            return VN_IS(repp->countp(), Const) && formsGuardedEn(repp->srcp());
        }
        if (const AstExtend* const extendp = VN_CAST(exprp, Extend)) {
            return formsGuardedEn(extendp->lhsp());
        }
        if (const AstExtendS* const extendp = VN_CAST(exprp, ExtendS)) {
            return formsGuardedEn(extendp->lhsp());
        }
        if (const AstCond* const condp = VN_CAST(exprp, Cond)) {
            return !readsGuardedZ(condp->condp()) && formsGuardedEn(condp->thenp())
                   && formsGuardedEn(condp->elsep());
        }
        while (const AstSel* const selp = VN_CAST(exprp, Sel)) {
            if (readsGuardedZ(selp->lsbp())) return false;
            exprp = selp->fromp();
        }
        if (const AstMemberRef* const memberRefp = VN_CAST(exprp, MemberRef)) {
            return forcesWriterEn(memberRefp->varp());
        }
        return VN_IS(exprp, NodeVarRef);
    }
    // Enable of a value compared, with m_ifaceGuard, see formsGuardedEn: that of the nets and
    // ports it passes on, all ones for a constant with no z or a variable
    AstNodeExpr* guardedEnp(AstNodeExpr* exprp) {
        FileLine* const flp = exprp->fileline();
        if (AstSampled* const sampledp = VN_CAST(exprp, Sampled)) {
            // Sampled with the value
            if (AstNodeExpr* const valuep = VN_CAST(sampledp->exprp(), NodeExpr)) {
                AstNodeExpr* const enp = guardedEnp(valuep);
                return new AstSampled{flp, enp, enp->dtypep(), true};
            }
        }
        if (AstConcat* const concatp = VN_CAST(exprp, Concat)) {
            return new AstConcat{flp, guardedEnp(concatp->lhsp()), guardedEnp(concatp->rhsp())};
        }
        if (AstReplicate* const repp = VN_CAST(exprp, Replicate)) {
            if (VN_IS(repp->countp(), Const)) {
                return new AstReplicate{flp, guardedEnp(repp->srcp()),
                                        VN_AS(repp->countp(), Const)->toUInt()};
            }
        }
        if (AstExtend* const extendp = VN_CAST(exprp, Extend)) {
            // The bits a zero extension adds are driven
            return new AstNot{flp, new AstExtend{flp, new AstNot{flp, guardedEnp(extendp->lhsp())},
                                                 extendp->width()}};
        }
        if (AstExtendS* const extendp = VN_CAST(exprp, ExtendS)) {
            return new AstExtendS{flp, guardedEnp(extendp->lhsp()), extendp->width()};
        }
        if (AstCond* const condp = VN_CAST(exprp, Cond)) {
            return new AstCond{flp, condp->condp()->cloneTreePure(false),
                               guardedEnp(condp->thenp()), guardedEnp(condp->elsep())};
        }
        const AstNodeVarRef* const refp = VN_CAST(selectBasep(exprp), NodeVarRef);
        const AstVar* const varp = refp ? refp->varp() : nullptr;
        if (const AstMemberRef* const memberRefp = VN_CAST(selectBasep(exprp), MemberRef)) {
            if (forcesWriterEn(memberRefp->varp())) {
                return newIfaceEnp(exprp, writerEnThroughVif(memberRefp->varp()));
            }
        }
        if (!varp || !mayBeGuardedZ(varp)) return newAllZerosOrOnes(exprp, true);
        return getEnExprBasedOnOriginalp(exprp);
    }
    // The net of an interface that may be z a side of a comparison reads through a virtual
    // interface and selects, or nullptr
    AstVar* vifNetVarp(AstNodeBiop* nodep) const {
        for (AstNodeExpr* const sidep : {nodep->lhsp(), nodep->rhsp()}) {
            const AstMemberRef* const refp = VN_CAST(selectBasep(sidep), MemberRef);
            if (refp && mayBeGuardedZ(refp->varp()) && !refp->varp()->isIO()) return refp->varp();
        }
        return nullptr;
    }
    // Whether nodep, a case equality of two values that are not constants, reads such a net and
    // on the other side another, or no net or port that may be z
    bool vifComparable(AstNodeBiop* nodep) const {
        if (!m_ifaceGuard || (nodep->user2() & U2_NONGRAPH) || !nodep->isPure()
            || VN_IS(nodep->lhsp(), Const) || nodep->lhsp()->user1p() || nodep->rhsp()->user1p()
            || !vifNetVarp(nodep)) {
            return false;
        }
        for (AstNodeExpr* const sidep : {nodep->lhsp(), nodep->rhsp()}) {
            const AstMemberRef* const refp = VN_CAST(selectBasep(sidep), MemberRef);
            if (passedGuardedZ(sidep) && (!refp || refp->varp()->isIO())) return false;
        }
        return true;
    }
    // Compare the enables of such a comparison, or report it if one is not known
    void compareVifEnables(AstNodeBiop* nodep) {
        FileLine* const flp = nodep->fileline();
        std::vector<AstNodeExpr*> enps;
        for (AstNodeExpr* const sidep : {nodep->lhsp(), nodep->rhsp()}) {
            if (!passedGuardedZ(sidep)) {
                enps.push_back(newAllZerosOrOnes(sidep, true));
                continue;
            }
            AstVar* const varp = VN_AS(selectBasep(sidep), MemberRef)->varp();
            AstVar* const enVarp
                = forcesWriterEn(varp) ? m_varAux(varp).xrefWriterEnVarp : contribEnVarp(varp);
            if (!enVarp) {
                reportUnformedUse(flp, varp);
                enps.push_back(newAllZerosOrOnes(sidep, true));
                continue;
            }
            enVarp->sensIfacep(VN_AS(findParentModule(varp), Iface));
            enps.push_back(newIfaceEnp(sidep, enVarp));
            noteComparedEnable(nodep, sidep, enps.back());
        }
        AstEqCase* const eqp
            = new AstEqCase{flp, nodep->lhsp()->unlinkFrBack(), nodep->rhsp()->unlinkFrBack()};
        AstNodeExpr* newp = new AstLogAnd{flp, new AstEq{flp, enps[0], enps[1]}, eqp};
        if (VN_IS(nodep, NeqCase)) newp = new AstLogNot{flp, newp};
        nodep->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    // The enable of a net of an interface resolved from its drivers in other modules, if it has
    // no others and every module is processed, else nullptr
    AstVar* contribEnVarp(AstVar* varp) {
        if (m_varAux(varp).pulled) return nullptr;
        const auto it = m_ifaceOwn.find(varp);
        if (it != m_ifaceOwn.end() && !it->second.converted
            && (!it->second.driverps.empty() || it->second.otherDriver)) {
            return nullptr;
        }
        // That of a net only a force drives is forced with it
        if (!m_ifaceContribs.count(varp)) {
            return m_varAux(varp).assigned || m_varAux(varp).cellOutput
                       ? nullptr
                       : getCreateForceEnVarp(varp);
        }
        return getCreateIfaceEnVarp(findParentModule(varp), varp);
    }
    // The enable a net of an interface has by its only driver, see forcesWriterEn, read through
    // a virtual interface, so kept and updated like the net
    AstVar* writerEnThroughVif(AstVar* varp) {
        AstVar* const enVarp = m_varAux(varp).xrefWriterEnVarp;
        enVarp->sensIfacep(VN_AS(findParentModule(varp), Iface));
        return enVarp;
    }
    // Whether a net or port not of the scope, or a variable, which has no enable, may be z
    bool isOtherZ(const AstVar* varp) const {
        return !inIfaceScope(varp) && m_ifaceOtherZps.count(varp);
    }
    // Visit those an expression reads, itself, as a member of a class or in a function it calls
    void foreachOtherZ(const AstNode* nodep, const std::function<void(const AstVar*)>& f) const {
        const auto visit = [&](const AstVar* varp) {
            if (varp && isOtherZ(varp)) f(varp);
        };
        nodep->foreach([&](const AstNodeExpr* exprp) {
            if (const AstNodeVarRef* const refp = VN_CAST(exprp, NodeVarRef)) {
                visit(refp->varp());
            } else if (const AstMemberRef* const memberp = VN_CAST(exprp, MemberRef)) {
                visit(memberp->varp());
            } else if (const AstNodeFTaskRef* const callp = VN_CAST(exprp, NodeFTaskRef)) {
                passesZ(callp, visit);
            }
        });
    }
    bool mayBeGuardedZ(const AstVar* varp) const {
        return inIfaceScope(varp) && (varp->isNet() || varp->isIO()) && !varp->isFuncLocal()
               && (m_zCapableps.count(varp) || m_zForcedps.count(varp));
    }
    bool readsGuardedZ(const AstNode* nodep) const {
        return nodep->exists(
            [this](const AstNodeVarRef* refp) { return mayBeGuardedZ(refp->varp()); });
    }
    // Report a count of bits, other than only of ones, of a value that may be high impedance, as z
    // has the value 0 and the enables are not counted
    bool unsupportedCountBits(const AstCountBits* nodep) {
        if (!m_ifaceGuard) return false;
        const auto countsOnes = [](const AstNodeExpr* controlp) {
            const AstConst* const constp = VN_CAST(controlp, Const);
            return constp && constp->num().isEqOne();
        };
        if (countsOnes(nodep->rhsp()) && countsOnes(nodep->thsp()) && countsOnes(nodep->fhsp())) {
            return false;
        }
        const AstVar* const varp = passedGuardedZ(nodep->lhsp());
        if (varp) reportUnformedUse(nodep->fileline(), varp);
        return varp != nullptr;
    }
    // Report a use of the high impedance of a value with a side effect, which forming its enable
    // would run again
    bool unsupportedImpureUse(AstNode* nodep, AstNodeExpr* valuep) {
        if (!m_ifaceGuard || (nodep->user2() & U2_NONGRAPH) || valuep->isPure()) return false;
        const AstVar* const varp = passedGuardedZ(valuep);
        if (varp) reportUnformedUse(nodep->fileline(), varp);
        return varp != nullptr;
    }
    void visitCaseEq(AstNodeBiop* nodep, bool neq) {
        if (m_graphing) {
            iterateChildren(nodep);
        } else {
            checkUnhandled(nodep);
            // Unsupported: A === 3'b000 should compare with the enables, but we don't do
            // so at present, other than for a tristate variable, we only compare if there is
            // a z in the equation. Otherwise we'd need to attach an enable to every signal,
            // then optimize them away later when we determine the signal has no tristate
            const bool unsupported = unsupportedForcedIfaceCompare(nodep)
                                     || unsupportedImpureUse(nodep, nodep->lhsp())
                                     || unsupportedImpureUse(nodep, nodep->rhsp());
            iterateChildren(nodep);
            UINFO(9, dbgState() << nodep);
            if (unsupported) return;
            // Constification always moves const to LHS
            AstConst* const constp = VN_CAST(nodep->lhsp(), Const);
            AstVar* const vifVarp = constp && !(nodep->user2() & U2_NONGRAPH)
                                            && VN_IS(selectBasep(nodep->rhsp()), MemberRef)
                                        ? ifaceCaseVarp(nodep->rhsp())
                                        : nullptr;
            if (vifVarp) {
                // An interface net read through a virtual interface: its enable is known once
                // the contributions are combined (compareIfaceCaseEnables), with or without z
                if (AstConst* const enp = VN_AS(constp->user1p(), Const)) {
                    // Put back the z bits the constant's lowering took out
                    V3Number num{constp, constp->width()};
                    num.opAssign(constp->num());
                    for (int i = 0; i < constp->width(); ++i) {
                        if (!enp->num().bitIs1(i)) num.setBit(i, 'z');
                    }
                    constp->replaceWith(new AstConst{constp->fileline(), num});
                    VL_DO_DANGLING(pushDeletep(constp), constp);
                    VL_DO_DANGLING(pushDeletep(enp), enp);
                }
                m_ifaceCaseVarps.emplace(nodep, vifVarp);
                nodep->user2Or(U2_IFACE_CASE);
                checkUnhandled(nodep);
            } else if (constp && constp->user1p()) {
                // 3'b1z0 -> ((3'b101 == in__en) && (3'b100 == in))
                AstNodeExpr* const rhsp = nodep->rhsp();
                rhsp->unlinkFrBack();
                FileLine* const fl = nodep->fileline();
                AstNodeExpr* enRhsp;
                if (rhsp->user1p()) {
                    enRhsp = VN_AS(rhsp->user1p(), NodeExpr);
                    rhsp->user1p(nullptr);
                } else {
                    enRhsp = getEnExprBasedOnOriginalp(rhsp);
                }
                noteComparedEnable(nodep, rhsp, enRhsp);
                AstEqCase* const eqp = new AstEqCase{fl, new AstConst{fl, constp->num()}, rhsp};
                eqp->user2Or(U2_NONGRAPH);  // Enable compared, so not again below
                AstNodeExpr* newp
                    = new AstLogAnd{fl, new AstEq{fl, VN_AS(constp->user1p(), Const), enRhsp},
                                    // Keep the caseeq if there are X's present
                                    eqp};
                constp->user1p(nullptr);
                if (neq) newp = new AstLogNot{fl, newp};
                UINFO(9, "       newceq " << newp);
                UINFOTREE(9, nodep, "", "caseeq-old");
                UINFOTREE(9, newp, "", "caseeq-new");
                nodep->replaceWith(newp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            } else if (constp && nodep->rhsp()->user1p()) {
                FileLine* const fl = nodep->fileline();
                constp->unlinkFrBack();
                AstNodeExpr* const rhsp = nodep->rhsp()->unlinkFrBack();
                noteComparedEnable(nodep, rhsp, VN_AS(rhsp->user1p(), NodeExpr));
                AstEqCase* const eqp = new AstEqCase{fl, constp, rhsp};
                eqp->user2Or(U2_NONGRAPH);  // Enable compared, so not again below
                AstNodeExpr* newp = new AstLogAnd{fl,
                                                  new AstEq{fl, newAllZerosOrOnes(constp, false),
                                                            VN_AS(rhsp->user1p(), NodeExpr)},
                                                  // Keep the caseeq if there are X's present
                                                  eqp};
                if (neq) newp = new AstLogNot{fl, newp};
                rhsp->user1p(nullptr);
                UINFO(9, "       newceq " << newp);
                UINFOTREE(9, nodep, "", "caseeq-old");
                UINFOTREE(9, newp, "", "caseeq-new");
                nodep->replaceWith(newp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            } else if (constp && !(nodep->user2() & U2_NONGRAPH) && !constp->num().isAnyXZ()
                       && (readsTristateVar(nodep->rhsp(), false)
                           || readsGuardedNet(nodep->rhsp()))) {
                // 3'b100 -> ((3'b111 == in__en) && (3'b100 == in)), as z matches only z
                FileLine* const fl = nodep->fileline();
                constp->unlinkFrBack();
                AstNodeExpr* const rhsp = nodep->rhsp()->unlinkFrBack();
                AstNodeExpr* const enRhsp = getEnExprBasedOnOriginalp(rhsp);
                noteComparedEnable(nodep, rhsp, enRhsp);
                AstNodeExpr* newp
                    = new AstLogAnd{fl, new AstEq{fl, newAllZerosOrOnes(constp, true), enRhsp},
                                    AstEq::newTyped(fl, constp, rhsp)};
                if (neq) newp = new AstLogNot{fl, newp};
                UINFO(9, "       newceq " << newp);
                nodep->replaceWith(newp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            } else if (constp && !(nodep->user2() & U2_NONGRAPH) && !constp->num().isAnyXZ()
                       && ifaceCaseVarp(nodep->rhsp())) {
                m_ifaceCaseVarps.emplace(nodep, ifaceCaseVarp(nodep->rhsp()));
                nodep->user2Or(U2_IFACE_CASE);
                checkUnhandled(nodep);
            } else if (vifComparable(nodep)) {
                // Its enable is known once the contributions are combined, as above
                m_ifaceCaseVarps.emplace(nodep, vifNetVarp(nodep));
                nodep->user2Or(U2_IFACE_CASE);
                checkUnhandled(nodep);
            } else if (m_ifaceGuard && (!constp || !constp->num().isAnyXZ())
                       && !(nodep->user2() & U2_NONGRAPH) && formsGuardedEn(nodep->lhsp())
                       && formsGuardedEn(nodep->rhsp())
                       && (passedGuardedZ(nodep->lhsp()) || passedGuardedZ(nodep->rhsp()))
                       && nodep->isPure() && !nodep->lhsp()->user1p()
                       && !nodep->rhsp()->user1p()) {
                // a === b -> ((a__en == b__en) && (a === b)), as z has the value 0
                FileLine* const fl = nodep->fileline();
                AstNodeExpr* const enLhsp = guardedEnp(nodep->lhsp());
                AstNodeExpr* const enRhsp = guardedEnp(nodep->rhsp());
                noteComparedEnable(nodep, nodep->lhsp(), enLhsp);
                noteComparedEnable(nodep, nodep->rhsp(), enRhsp);
                AstEqCase* const eqp = new AstEqCase{fl, nodep->lhsp()->unlinkFrBack(),
                                                     nodep->rhsp()->unlinkFrBack()};
                eqp->user2Or(U2_NONGRAPH);  // Enable compared, so not again below
                AstNodeExpr* newp = new AstLogAnd{fl, new AstEq{fl, enLhsp, enRhsp}, eqp};
                if (neq) newp = new AstLogNot{fl, newp};
                UINFO(9, "       newceq " << newp);
                nodep->replaceWith(newp);
                VL_DO_DANGLING(pushDeletep(nodep), nodep);
            } else {
                // Compared without an enable, unless a constant has an x, which equals no value
                if (m_ifaceGuard && !(nodep->user2() & U2_NONGRAPH)
                    && !(constp && constp->num().isAnyX())) {
                    const AstVar* const lhsZp = passedGuardedZ(nodep->lhsp());
                    const AstVar* const varp = lhsZp ? lhsZp : passedGuardedZ(nodep->rhsp());
                    if (varp) reportUnformedUse(nodep->fileline(), varp);
                }
                checkUnhandled(nodep);
            }
        }
    }
    void visitEqNeqWild(AstNodeBiop* nodep) {
        if (!VN_IS(nodep->rhsp(), Const) && nodep->rhsp()->dtypep()->isFourstate()) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: RHS of ==? or !=? is fourstate but not a constant");
            // rhs we want to keep X/Z intact, so otherwise ignore
        }
        iterateAndNextNull(nodep->lhsp());
        if (nodep->lhsp()->user1p()) {
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported LHS tristate construct: " << nodep->prettyTypeNameQ());
            return;
        }
    }
    void visitEqNeq(AstNodeBiop* nodep) {
        // IEEE 1800-2023 11.4.5: z bits in an operand of == or != act as x bits, so leave
        // a constant operand unconverted; V3Unknown handles its z bits as x bits.
        // Constification always moves const to LHS
        if (!VN_IS(nodep->lhsp(), Const)) iterateAndNextNull(nodep->lhsp());
        iterateAndNextNull(nodep->rhsp());
        checkUnhandled(nodep);
    }
    void visit(AstEq* nodep) override { visitEqNeq(nodep); }
    void visit(AstNeq* nodep) override { visitEqNeq(nodep); }
    void visit(AstEqCase* nodep) override { visitCaseEq(nodep, false); }
    void visit(AstNeqCase* nodep) override { visitCaseEq(nodep, true); }
    void visit(AstIsUnknown* nodep) override {
        if (m_graphing || !m_ifaceGuard || (nodep->user2() & U2_NONGRAPH) || !readsGuardedZ(nodep)
            || !nodep->isPure()) {
            if (!m_graphing) unsupportedImpureUse(nodep, nodep->lhsp());
            iterateChildren(nodep);
            if (!m_graphing) checkUnhandled(nodep);
            return;
        }
        iterateChildren(nodep);
        checkUnhandled(nodep);
        if (nodep->lhsp()->user1p()) return;
        // $isunknown(a) -> ((a__en != '1) || $isunknown(a)), as z has the value 0
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* const enp = guardedEnp(nodep->lhsp());
        noteComparedEnable(nodep, nodep->lhsp(), enp);
        VNRelinker relinker;
        nodep->unlinkFrBack(&relinker);
        nodep->user2Or(U2_NONGRAPH);  // Enable compared, so not again below
        relinker.relink(new AstLogOr{
            flp, new AstNeq{flp, newAllZerosOrOnes(nodep->lhsp(), true), enp}, nodep});
    }
    // An event control of a net a force reaches is also triggered where only its enable changes,
    // as z has the value 0. By IEEE 1800-2023 9.4.2 a change from 0 to z is a posedge, and one
    // from z to 0 a negedge, which are edges of the value with 1 for z.
    void visit(AstSenItem* nodep) override {
        iterateChildren(nodep);
        AstNodeExpr* const sensp = nodep->sensp();
        if (m_graphing || !m_ifaceGuard || !sensp
            || (nodep->user2() & (U2_NONGRAPH | U2_IFACE_CASE))) {
            return;
        }
        const AstVar* const varp = passedGuardedZ(sensp);
        if (!varp) return;
        const VEdgeType edge = nodep->edgeType();
        const bool isEdge = edge == VEdgeType::ET_POSEDGE || edge == VEdgeType::ET_NEGEDGE;
        if (!isEdge && edge != VEdgeType::ET_CHANGED && edge != VEdgeType::ET_BOTHEDGE) return;
        if (!sensp->isPure() || sensp->user1p() || (nodep->condp() && !nodep->condp()->isPure())) {
            reportUnformedUse(nodep->fileline(), varp);
        } else if (formsGuardedEn(sensp)) {
            addEnableEvent(nodep, guardedEnp(sensp));
        } else if (AstVar* const vifVarp
                   = VN_IS(selectBasep(sensp), MemberRef) ? ifaceCaseVarp(sensp) : nullptr) {
            // Its enable is known once the contributions are combined, as for a comparison
            m_ifaceCaseVarps.emplace(nodep, vifVarp);
            nodep->user2Or(U2_IFACE_CASE);
        } else {
            reportUnformedUse(nodep->fileline(), varp);
        }
    }
    // Whether an expression is the same for all of a module, so can be the value of a net of it
    static bool isOfModule(const AstNodeExpr* exprp) {
        return !exprp->exists([](const AstNodeExpr* nodep) {
            const AstNodeVarRef* const refp = VN_CAST(nodep, NodeVarRef);
            return refp ? refp->varp()->isFuncLocal() || refp->varp()->isClassMember()
                        : !passesBits(nodep) && !VN_IS(nodep, Const);
        });
    }
    // Trigger an event control also by its value's enable
    void addEnableEvent(AstSenItem* nodep, AstNodeExpr* enp) {
        FileLine* const flp = nodep->fileline();
        AstNodeExpr* sensp = nodep->sensp();
        const VEdgeType edge = nodep->edgeType();
        noteComparedEnable(nodep, sensp, enp);
        const int width = sensp->width();
        if (m_modp && !VN_IS(m_modp, Class) && isOfModule(sensp)) {
            // Wait for one net with both. The value and enable themselves may be updated one after
            // the other, as where one is a copy of a variable, so a change of both would be two.
            // It has the bits not driven, so starts as a net driven to 0, as its value does.
            AstVar* const varp
                = new AstVar{flp, VVarType::MODULETEMP, "__VtriEvent" + cvtToStr(m_eventNets++),
                             VFlagBitPacked{}, 2 * width};
            varp->setDfgTriLowered();
            varp->isEventNet(true);
            m_modp->addStmtsp(varp);
            VNRelinker relinker;
            sensp->unlinkFrBack(&relinker);
            AstAssignW* const assp
                = new AstAssignW{flp, new AstVarRef{flp, varp, VAccess::WRITE},
                                 new AstConcat{flp, new AstNot{flp, enp}, sensp}};
            assp->user2Or(U2_BOTH);
            m_modp->addStmtsp(new AstAlways{assp});
            AstVarRef* const refp = new AstVarRef{flp, varp, VAccess::READ};
            refp->user2Or(U2_NONGRAPH);
            if (edge == VEdgeType::ET_CHANGED) {
                relinker.relink(refp);
                nodep->user2Or(U2_NONGRAPH);
                return;
            }
            sensp = new AstSel{flp, refp, 0, width};
            relinker.relink(sensp);
            enp = new AstNot{flp, new AstSel{flp, refp->cloneTree(false), width, width}};
        }
        if (edge == VEdgeType::ET_POSEDGE || edge == VEdgeType::ET_NEGEDGE) {
            enp = new AstOr{flp, sensp->cloneTreePure(false), new AstNot{flp, enp}};
        }
        AstSenItem* const itemp = new AstSenItem{flp, edge, enp};
        itemp->foreach([](AstNode* newNodep) { newNodep->user2Or(U2_NONGRAPH); });
        nodep->user2Or(U2_NONGRAPH);
        if (nodep->condp()) m_eventConds.emplace_back(itemp, nodep);
        nodep->addNextHere(itemp);
    }
    void visit(AstEqWild* nodep) override { visitEqNeqWild(nodep); }
    void visit(AstNeqWild* nodep) override { visitEqNeqWild(nodep); }

    void visit(AstCountBits* nodep) override {
        if (!m_graphing && unsupportedCountBits(nodep)) {
            iterateChildren(nodep);
            return;
        }
        std::array<bool, 3> dropop;
        dropop[0] = VN_IS(nodep->rhsp(), Const) && VN_AS(nodep->rhsp(), Const)->num().isAnyZ();
        dropop[1] = VN_IS(nodep->thsp(), Const) && VN_AS(nodep->thsp(), Const)->num().isAnyZ();
        dropop[2] = VN_IS(nodep->fhsp(), Const) && VN_AS(nodep->fhsp(), Const)->num().isAnyZ();
        UINFO(4, " COUNTBITS(" << dropop[0] << dropop[1] << dropop[2] << " " << nodep);
        if (m_graphing) {
            iterateAndNextNull(nodep->lhsp());
            if (!dropop[0]) iterateAndNextNull(nodep->rhsp());
            if (!dropop[1]) iterateAndNextNull(nodep->thsp());
            if (!dropop[2]) iterateAndNextNull(nodep->fhsp());
        } else {
            AstNodeExpr* nonXp = nullptr;
            if (!dropop[0]) {
                nonXp = nodep->rhsp();
            } else if (!dropop[1]) {
                nonXp = nodep->thsp();
            } else if (!dropop[2]) {
                nonXp = nodep->fhsp();
            }
            // Replace 'z with non-Z
            if (dropop[0] || dropop[1] || dropop[2]) {
                // Unsupported: A $countones('0) should compare with the enables, but we don't
                // do so at present, we only compare if there is a z in the equation. Otherwise
                // we'd need to attach an enable to every signal, then optimize them away later
                // when we determine the signal has no tristate
                const AstVarRef* const varrefp = VN_CAST(nodep->lhsp(), VarRef);  // Input variable
                if (!varrefp) {
                    nodep->v3warn(E_UNSUPPORTED, "Unsupported LHS tristate construct: "
                                                     << nodep->prettyTypeNameQ());
                    return;
                }
                // If any drops, we need to add in the count of Zs (from __en)
                UINFO(4, " COUNTBITS('z)-> " << nodep);
                AstNodeExpr* const enp = newEnVarRefp(varrefp);
                VNRelinker relinkHandle;
                nodep->unlinkFrBack(&relinkHandle);
                AstNodeExpr* newp = new AstCountOnes{nodep->fileline(), enp};
                if (nonXp) {  // Need to still count '0 or '1 or 'x's
                    if (dropop[0]) {
                        nodep->rhsp()->unlinkFrBack()->deleteTree();
                        nodep->rhsp(nonXp->cloneTreePure(true));
                    }
                    if (dropop[1]) {
                        nodep->thsp()->unlinkFrBack()->deleteTree();
                        nodep->thsp(nonXp->cloneTreePure(true));
                    }
                    if (dropop[2]) {
                        nodep->fhsp()->unlinkFrBack()->deleteTree();
                        nodep->fhsp(nonXp->cloneTreePure(true));
                    }
                    newp = new AstAdd{nodep->fileline(), nodep, newp};
                } else {
                    pushDeletep(nodep);  // TODO: looks dubious that we still iterate this below...
                }
                UINFOTREE(9, newp, "", "countout");
                relinkHandle.relink(newp);
            }
            iterateChildren(nodep);
        }
    }
    void visit(AstPull* nodep) override {
        UINFO(9, dbgState() << nodep);
        AstVarRef* varrefp = nullptr;
        if (VN_IS(nodep->lhsp(), VarRef)) {
            varrefp = VN_AS(nodep->lhsp(), VarRef);
        } else if (VN_IS(nodep->lhsp(), Sel)
                   && VN_IS(VN_AS(nodep->lhsp(), Sel)->fromp(), VarRef)) {
            varrefp = VN_AS(VN_AS(nodep->lhsp(), Sel)->fromp(), VarRef);
        }
        if (!varrefp) {
            UINFOTREE(4, nodep, "", "");
            nodep->v3warn(E_UNSUPPORTED, "Unsupported pullup/down (weak driver) construct.");
        } else {
            if (m_graphing) {
                VL_RESTORER(m_logicp);
                m_logicp = nodep;
                varrefp->access(VAccess::WRITE);
                m_tgraph.setTristate(nodep);
                associateLogic(nodep, varrefp->varp());
                AuxAstVar& aux = m_varAux(varrefp->varp());
                aux.pulled = true;
                const int width = varrefp->varp()->width();
                aux.graphedPullBits.resize(width);
                const AstSel* const selp = VN_CAST(nodep->lhsp(), Sel);
                int64_t lsb = 0;
                if (!selp) {
                    aux.graphedPullBits.assign(width, true);
                } else if (VN_IS(selp->lsbp(), Const) && constSelPosition(selp, lsb)) {
                    for (int64_t i = std::max<int64_t>(lsb, 0);
                         i < std::min<int64_t>(lsb + selp->widthConst(), width); ++i) {
                        aux.graphedPullBits[i] = true;
                    }
                }
            } else {
                // Replace any pullup/pulldowns with assignw logic and set the
                // direction of the pull in the var aux data.  A pull on a
                // constant part select is recorded per bit, so different bits
                // of a bus may be pulled in opposite directions.  Otherwise
                // the pull applies to all bits of the variable.
                varrefp->access(VAccess::WRITE);
                m_tgraph.didProcess(nodep);
                m_tgraph.didProcess(varrefp->varp());
                notePullStrength(varrefp->varp(), nodep->strength());
                const AstSel* const selp = VN_CAST(nodep->lhsp(), Sel);
                const AstConst* const lsbp = selp ? VN_CAST(selp->lsbp(), Const) : nullptr;
                if (lsbp) {
                    int64_t lsb = 0;
                    if (constSelPosition(selp, lsb)) {
                        for (int64_t i = 0; i < selp->widthConst(); ++i) {
                            setBitPullDirection(varrefp->varp(), lsb + i, nodep->direction());
                        }
                    }
                } else {
                    setPullDirection(varrefp->varp(), nodep);
                }
            }
        }
        if (!m_graphing) {
            nodep->unlinkFrBack();
            // Node must persist as var aux data points to it
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        }
    }

    // An output that forwards a port of the instance drives the pin's net with the drive state
    // of that port's connection
    void setForwardedOutputEn(AstPin* nodep) {
        AstVarRef* const refp = VN_CAST(nodep->exprp(), VarRef);
        if (!refp || refp->user1p()) return;
        AstNodeExpr* enp = nullptr;
        const auto it = m_forwardedOutps.find(nodep->modVarp());
        const auto xit = m_forwardedXrefOutps.find(nodep->modVarp());
        if (it != m_forwardedOutps.end()) {
            const AstPin* const pinp = cellPinp(it->second);
            if (pinp && pinp->exprp()) {
                AstNodeExpr* const srcp = VN_AS(pinp->exprp(), NodeExpr)->cloneTreePure(false);
                enp = newConnectionEnp(srcp);
                VL_DO_DANGLING(srcp->deleteTree(), srcp);
            }
        } else if (xit != m_forwardedXrefOutps.end() && followableEn(xit->second)) {
            AstVarXRef* const srcp = xit->second->cloneTree(false);
            enp = getEnExprBasedOnOriginalp(srcp);
            VL_DO_DANGLING(srcp->deleteTree(), srcp);
        }
        if (!enp) return;
        AstVar* const varp = refp->varp();
        if (m_tgraph.isTristate(varp)) {
            refp->user1p(enp);
            ++m_statForwardedEns;
            return;
        }
        // A net not tristate here, whose only driver is the output, reads as that drives it
        const std::vector<AstAssignW*>* const driverps = netDrivers(varp);
        if (varp->isIO() || (!varp->isNet() && !varp->isTemp()) || (driverps && !driverps->empty())
            || writtenElsewhere(varp) || varp->isForced()) {
            VL_DO_DANGLING(pushDeletep(enp), enp);
            return;
        }
        FileLine* const flp = refp->fileline();
        // A narrower output extends into the net as its value does
        if (enp->width() < varp->width()) {
            if (nodep->modVarp()->isSigned()) {
                enp = new AstExtendS{flp, enp, varp->width()};
            } else {
                enp = new AstNot{flp, new AstExtend{flp, new AstNot{flp, enp}, varp->width()}};
            }
        } else if (enp->width() > varp->width()) {
            enp = new AstSel{flp, enp, 0, varp->width()};
        }
        AstAssignW* const assignp = new AstAssignW{
            flp, new AstVarRef{flp, getCreateEnVarp(varp, false), VAccess::WRITE}, enp};
        assignp->user2Or(U2_NONGRAPH);
        m_modp->addStmtsp(new AstAlways{assignp});
        m_forwardedNetDrivenps.emplace(varp);
        ++m_statForwardedEns;
    }
    void iteratePinGuts(AstPin* nodep) {
        if (m_graphing) {
            VL_RESTORER(m_logicp);
            m_logicp = nodep;
            if (nodep->exprp()) {
                associateLogic(nodep->exprp(), nodep);
                associateLogic(nodep, nodep->exprp());
            }
            iterateChildren(nodep);
        } else {
            // All heavy lifting completed in graph visitor.
            if (nodep->exprp()) m_tgraph.didProcess(nodep);
            iterateChildren(nodep);
        }
    }

    // .tri(SEL(trisig,x)) becomes
    //   INPUT:   -> (VARREF(trisig__pinin)),
    //               trisig__pinin = SEL(trisig,x)       // via pinReconnectSimple
    //   OUTPUT:  -> (VARREF(trisig__pinout))
    //               SEL(trisig,x) = trisig__pinout
    //                                  ^-- ->user1p() == trisig__pinen
    //   ENABLE:  -> (VARREF(trisig__pinen)
    // Added complication is the signal may be an output/inout or just
    // input with tie off (or not) up top
    //     PIN  PORT    NEW PORTS AND CONNECTIONS
    //     N/C  input   in(from-resolver), __en(to-resolver-only), __out(to-resolver-only)
    //     N/C  inout   Spec says illegal
    //     N/C  output  Unsupported; Illegal?
    //     wire input   in(from-resolver-with-wire-value), __en(from-resolver-wire),
    //                     __out(to-resolver-only)
    //     wire inout   in, __en, __out
    //     wire output  in, __en, __out
    //     const input  in(from-resolver-with-const-value), __en(from-resolver-const),
    //                     __out(to-resolver-only)
    //     const inout  Spec says illegal
    //     const output Unsupported; Illegal?
    void visit(AstPin* nodep) override {
        // A port an instance connects to a wired net, which resolves its drivers with its function
        if (nodep->modVarp() && nodep->exprp()) {
            const AstNodeVarRef* const refp
                = VN_CAST(selectBasep(VN_AS(nodep->exprp(), NodeExpr)), NodeVarRef);
            if (refp && refp->varp()->isWiredNet()) {
                m_varAux(nodep->modVarp()).wiredConnection = true;
            }
        }
        if (m_graphing) {
            if (nodep->user2() & U2_GRAPHING) return;  // This pin is already expanded
            nodep->user2Or(U2_GRAPHING);
            // Find child module's new variables.
            AstVar* const enModVarp = static_cast<AstVar*>(nodep->modVarp()->user1p());
            if (!enModVarp) {
                // A copy only to find its enable from, never evaluated
                AstNodeExpr* const origExprp
                    = nodep->exprp() ? VN_AS(nodep->exprp(), NodeExpr)->cloneTree(false) : nullptr;
                // May have an output only that later connects to a tristate, so simplify now.
                // An output to a wired net becomes an assignment merged with the net's other
                // drivers.
                int lsb;
                int width;
                const bool toWiredNet
                    = nodep->modVarp()->isWritable() && wiredElemp(nodep->exprp(), lsb, width);
                const VStrength outStrength = m_varAux(nodep->modVarp()).outStrength;
                addPortStrength(reconnectPin(nodep, false, toWiredNet), outStrength);
                addRenPin(nodep, origExprp, nullptr);
                iteratePinGuts(nodep);
                return;  // No __en signals on this pin
            }
            // Tristate exists:
            UINFO(9, dbgState() << nodep);
            UINFOTREE(9, nodep, "", "pin-pre");
            // The connection, before it is reconnected; a copy only to find its enable from,
            // never evaluated
            AstNodeExpr* const origExprp
                = nodep->exprp() ? VN_AS(nodep->exprp(), NodeExpr)->cloneTree(false) : nullptr;

            // Empty/in-only; need Z to propagate
            const bool inDeclProcessing = (nodep->exprp()
                                           && nodep->modVarp()->direction() == VDirection::INPUT
                                           // Need to consider the original state
                                           // instead of current state as we converted
                                           // tristates to inputs, which do not want
                                           // to have this.
                                           && !nodep->modVarp()->declDirection().isWritable());
            const bool resolveWritten = nodep->modVarp()->resolveWrittenInput();
            // A forced port and a plain wire it connects to are one net, see connectForcedInout
            const AuxAstVar& portAux = m_varAux(nodep->modVarp());
            AstVar* forceNetVarp
                = portAux.resolvedEnVarp ? forceNetp(nodep, m_modp, m_cellp->modp()) : nullptr;
            if (forceNetVarp && nodep->modVarp()->declDirection() == VDirection::INOUT
                && (m_inoutPulledps.count(forceNetVarp)
                    || (forceNetVarp->declDirection() == VDirection::INOUT
                        && !m_varAux(forceNetVarp).resolvedEnVarp))) {
                forceNetVarp = nullptr;
            }
            // Prevent constant folding before the force-domain aliases resolve. As a net, a
            // release restores its drivers' value rather than keeping the forced one.
            if (inDeclProcessing && forceNetVarp) {
                m_tgraph.setTristate(forceNetVarp);
                forceNetVarp->setForcedByCode();
                forceNetVarp->isContinuously(true);
                getCreateEnVarp(forceNetVarp, false, m_modp)->setForcedByCode();
            }
            const bool unconnected = !nodep->exprp();
            const bool bufferInput
                = inDeclProcessing && !nodep->returnWrittenInput() && !forceNetVarp;
            // Tristate variable connected to an input port
            AstVar* inVarp = inDeclProcessing ? forceNetVarp : nullptr;
            if (unconnected) {  // No-connect; covert to empty connection
                UINFO(5, "Unconnected pin terminate " << nodep);
                AstVar* const ucVarp = getCreateUnconnVarp(nodep, nodep->modVarp()->dtypep());
                // We converted, so use declaration output state
                const bool isInput = !nodep->modVarp()->declDirection().isWritable();
                nodep->exprp(new AstVarRef{nodep->fileline(), ucVarp,
                                           isInput ? VAccess::READ : VAccess::WRITE});
                m_tgraph.setTristate(ucVarp);
                // We don't need a driver on the wire; the lack of one will default to tristate
                if (isInput) inVarp = ucVarp;
            } else if (bufferInput) {  // Not an input that was a converted tristate
                // Input only may have driver in underneath module which would stomp
                // the input value.  So make a temporary connection.
                const AstAssignW* const reAssignp = reconnectPin(nodep, true, true);
                UINFO(5, "Input pin buffering: " << reAssignp);
                m_tgraph.setTristate(reAssignp->lhsp());
                inVarp = VN_AS(reAssignp->lhsp(), VarRef)->varp();
            }

            // pinReconnectSimple needs to presume input or output behavior; we need both
            // Therefore, create the enable, output and separate input pin,
            // then pinReconnectSimple all
            // Create the output enable pin, connect to new signal
            AstVar* const outModVarp = m_varAux(nodep->modVarp()).outVarp;
            const VStrength outStrength = m_varAux(nodep->modVarp()).outStrength;
            // Below the top, an input that is only read below (e.g. compared with z) takes the
            // enable of its connection. At the top the enable is driven externally.
            const bool inOnly = inVarp && !outModVarp && !m_modp->isTop();
            AstVar* const enVarp = inOnly
                                       ? getCreateEnVarp(inVarp, false, m_modp)
                                       : new AstVar{nodep->fileline(), VVarType::MODULETEMP,
                                                    nodep->name() + "__en" + cvtToStr(m_unique++),
                                                    VFlagBitPacked{}, enModVarp->width()};
            // One shared enable direction, regardless of how this instance routes feedback:
            // an output when the module drives the port, as it then drives the enable too
            const bool enIsInput = !outModVarp && (resolveWritten || inDeclProcessing || inOnly);
            if (enIsInput) {  // __en(from-resolver-const) or __en(from-resolver-wire)
                enModVarp->varType2In();
            } else {
                enModVarp->varType2Out();
            }
            UINFO(9, "       newenv " << enVarp);
            AstPin* const enpinp
                = new AstPin{nodep->fileline(), nodep->pinNum(),
                             enModVarp->name(),  // should be {var}"__en"
                             new AstVarRef{nodep->fileline(), enVarp,
                                           enIsInput ? VAccess::READ : VAccess::WRITE}};
            enpinp->modVarp(enModVarp);
            UINFO(9, "       newpin " << enpinp);
            enpinp->user2Or(U2_BOTH);  // don't iterate the pin later
            if (inDeclProcessing && forceNetVarp) {
                nodep->setForceNet();
                enpinp->setForceNet();
                ++m_statForceDomainPins;
            }
            nodep->addNextHere(enpinp);
            m_cellPinps.emplace(enpinp->modVarp(), enpinp);
            if (!inOnly) m_modp->addStmtsp(enVarp);
            UINFOTREE(9, enpinp, "", "pin-ena");

            // Create new output pin
            AstAssignW* outAssignp = nullptr;  // If reconnected, the related assignment
            AstPin* outpinp = nullptr;
            if (!outModVarp) {
                // The port has an enable, e.g. as its 'z' value is read, but no tristate
                // driver. Under the top wrapper the enable is a top-level input, and for an input
                // port it comes from the connection; otherwise it would have to come from the
                // instantiating module, which is not implemented.
                if (!m_modp->isTop() && !inOnly) {
                    nodep->v3warn(E_UNSUPPORTED,
                                  "Unsupported: tristate enable on a port below the top-level "
                                  "module: "
                                      << nodep->modVarp()->prettyNameQ());
                }
            } else {
                AstNodeExpr* const outexprp = VN_AS(nodep->exprp(), NodeExpr)
                                                  ->cloneTreePure(false);  // Note has lvalue() set
                outpinp = new AstPin{nodep->fileline(), nodep->pinNum(),
                                     outModVarp->name(),  // should be {var}"__out"
                                     outexprp};
                outpinp->modVarp(outModVarp);
                UINFO(9, "       newpin " << outpinp);
                outpinp->user2Or(U2_BOTH);  // don't iterate the pin later
                nodep->addNextHere(outpinp);
                m_cellPinps.emplace(outModVarp, outpinp);
                // Simplify
                if (bufferInput || unconnected) {  // Not an input that was a converted tristate
                    // The pin is an input, but we need an output
                    // The if() above is needed because the Visitor is
                    // simple, it will flip ArraySel's and such, but if the
                    // pin is an input the earlier reconnectSimple made it,
                    // and the no-connect above, a VarRef without any ArraySel, etc
                    TristatePinVisitor{outexprp, m_tgraph, true};
                }
                UINFOTREE(9, outpinp, "", "pin-opr");
                AstAssignW* const reconnectp = V3Inst::pinReconnectSimple(
                    outpinp, m_cellp, true);  // Note may change outpinp->exprp()
                addPortStrength(reconnectp, outStrength);
                outAssignp = reconnectp;
                // A port connection is no continuous assignment the own drivers of an
                // interface net could disconnect (IfaceOwn::fixedContrib)
                if (outAssignp) outAssignp->user2Or(U2_PIN_ASSIGN);
                UINFOTREE(9, outpinp, "", "pin-out");
                UINFOTREE(9, outAssignp, "", "pin-oas");
                // Must still iterate the outAssignp, as need to build output equation
            }

            // Existing pin becomes an input, and we mark each resulting signal as tristate
            const TristatePinVisitor visitor{nodep->exprp(), m_tgraph, false};
            if (nodep->modVarp()->declDirection().isOutput()) {
                TristateStreamReadVisitor::apply(VN_AS(nodep->exprp(), NodeExpr));
            }
            if (nodep->modVarp()->declDirection() == VDirection::INOUT) {
                if (portAux.resolvedEnVarp) {
                    connectForcedInout(nodep, forceNetVarp, enVarp, unconnected);
                } else if (portAux.inoutReadRelayp) {
                    connectOrdinaryInoutRead(nodep, portAux.inoutReadRelayp, enVarp);
                }
            }
            const AstNode* const inAssignp = V3Inst::pinReconnectSimple(
                nodep, m_cellp, true);  // Note may change nodep->exprp()
            UINFOTREE(9, nodep, "", "pin-in:");
            UINFOTREE(9, inAssignp, "", "pin-as:");
            addRenPin(nodep, origExprp, inDeclProcessing ? enVarp : nullptr,
                      unconnected && outpinp
                              && (nodep->modVarp()->declDirection() == VDirection::INOUT
                                  || inIfaceScope(nodep->modVarp()))
                          ? enVarp
                          : nullptr);

            // Connect enable to output signal
            AstVarRef* exprrefp;  // Tristate variable that the Pin's expression refers to
            if (!outAssignp) {
                if (!outpinp) {
                    exprrefp = nullptr;  // Primary input only
                } else {
                    // pinReconnect should have converted this
                    exprrefp = VN_CAST(outpinp->exprp(), VarRef);
                    if (!exprrefp) {
                        nodep->v3warn(E_UNSUPPORTED, "Unsupported tristate port expression: "
                                                         << nodep->exprp()->prettyTypeNameQ());
                    }
                }
            } else {
                // pinReconnect should have converted this
                exprrefp = VN_CAST(outAssignp->rhsp(),
                                   VarRef);  // This should be the same var as the output pin
                // Tristate stream data, enables, and pulls require matching widths.
                if (VN_IS(outAssignp->lhsp(), NodeStream)
                    && outAssignp->lhsp()->width() != outAssignp->rhsp()->width()) {
                    outAssignp->lhsp()->v3warn(
                        E_UNSUPPORTED,
                        "Unsupported: Tristate streaming port connection with width mismatch.");
                    exprrefp = nullptr;
                } else if (!exprrefp) {
                    nodep->v3warn(E_UNSUPPORTED, "Unsupported tristate port expression: "
                                                     << nodep->exprp()->prettyTypeNameQ());
                }
            }
            if (exprrefp) {
                UINFO(9, "outref " << exprrefp);
                // Mark as now tristated; iteration will pick it up from there
                exprrefp->user1p(new AstVarRef{nodep->fileline(), enVarp, VAccess::READ});
                if (!outAssignp) {
                    VL_RESTORER(m_currentStrength);
                    VL_RESTORER(m_currentStrength0);
                    VL_RESTORER(m_currentStrength1);
                    m_currentStrength = outStrength;
                    m_currentStrength0 = m_varAux(nodep->modVarp()).outStrength0;
                    m_currentStrength1 = m_varAux(nodep->modVarp()).outStrength1;
                    mapInsertLhsVarRef(exprrefp);  // insertTristates will convert
                    //                     // to a varref to the __out# variable
                }  // else the assignment deals with the connection

                // Propagate any pullups/pulldowns upwards if necessary
                propagatePulls(exprrefp, m_varAux(nodep->modVarp()));
                if (outAssignp) propagatePulls(outAssignp->lhsp(), m_varAux(nodep->modVarp()));
            }
            // Don't need to visit the created assigns, as it was added at
            // the end of the next links and normal iterateChild recursion
            // will come back to them eventually.
            // Mark the original signal as tristated
            iteratePinGuts(nodep);
        }
        // Not graph building
        else {
            const auto it = m_renPins.find(nodep);
            if (it != m_renPins.end()) {
                // The enable of the net the pin's expression reads, now that it is known; if not
                // known, the enable the instance's input otherwise has, if any
                AstVar* const enVarp = it->second;
                m_renPins.erase(it);
                AstNodeExpr* const exprp = VN_AS(nodep->exprp()->unlinkFrBack(), NodeExpr);
                // A net that is not tristate here, connected to an input that is, has the
                // enable that the input's own enable connection carries
                const AstVarRef* const connRefp = VN_CAST(exprp, VarRef);
                AstVar* const portp = m_varAux(nodep->modVarp()).renPortp;
                const AstVar* const portEnVarp = portp ? VN_CAST(portp->user1p(), Var) : nullptr;
                AstNodeExpr* enp = nullptr;
                if (portEnVarp && connRefp && !connRefp->varp()->isIO()
                    && !m_tgraph.isTristate(connRefp->varp())) {
                    const AstPin* const enPinp = cellPinp(portEnVarp);
                    if (enPinp && enPinp->exprp()) {
                        enp = VN_AS(enPinp->exprp(), NodeExpr)->cloneTreePure(false);
                    }
                }
                // Of a forced port, the force pairs with its connection's enable as resolved,
                // unless the enable of a driver of the connection is not formed
                if (!enp) {
                    // A port of an interface passed on to one that feeds a net of the scope does
                    // too
                    VL_RESTORER(m_inScopeWriterEn);
                    m_inScopeWriterEn |= m_ifaceGuard;
                    enp = newConnectionEnp(exprp, portp && portp->isForced()
                                                      && !m_unformedForcedps.count(portp));
                }
                // Of a connection not of the port's width, e.g. a stream of a queue, only the
                // port's width says whether driven
                if (enp && enp->width() != nodep->modVarp()->width()) {
                    const AstConst* const constp = VN_CAST(enp, Const);
                    const bool driven = constp && constp->num().isEqAllOnes();
                    VL_DO_DANGLING(pushDeletep(enp), enp);
                    enp = driven ? newAllZerosOrOnes(nodep->modVarp(), true) : nullptr;
                }
                // Nor is that known of what a virtual interface reads
                if (!enp || (m_ifaceGuard && passedMemberZ(exprp))) {
                    m_unknownEnps.emplace(nodep->modVarp());
                }
                // Nor whether a hierarchical reference drives what the connection leaves z
                if (enp && m_ifaceGuard && portp && writtenElsewhere(portp)) {
                    const AstConst* const constp = VN_CAST(enp, Const);
                    if (!constp || !constp->num().isEqAllOnes()) {
                        m_unknownEnps.emplace(nodep->modVarp());
                    }
                }
                if (!enp && enVarp) enp = new AstVarRef{exprp->fileline(), enVarp, VAccess::READ};
                nodep->exprp(enp ? enp : newAllZerosOrOnes(nodep->modVarp(), false));
                VL_DO_DANGLING(pushDeletep(exprp), exprp);
                nodep->user2Or(U2_NONGRAPH);
                return;
            }
            if (nodep->user2() & U2_NONGRAPH) return;  // This pin is already expanded
            nodep->user2Or(U2_NONGRAPH);
            UINFO(9, " " << nodep);
            if (nodep->exprp() && m_tgraph.isTristate(nodep->exprp())
                && nodep->modVarp()->isInput()) {
                m_varAux(nodep->modVarp()).zSource = true;
            }
            // An output drives the connected net with the strength of its drivers
            VL_RESTORER(m_currentStrength);
            VL_RESTORER(m_currentStrength0);
            VL_RESTORER(m_currentStrength1);
            m_currentStrength = m_varAux(nodep->modVarp()).outStrength;
            m_currentStrength0 = m_varAux(nodep->modVarp()).outStrength0;
            m_currentStrength1 = m_varAux(nodep->modVarp()).outStrength1;
            setForwardedOutputEn(nodep);
            iteratePinGuts(nodep);
        }
    }

    // Record a driver of an interface net, see IfaceOwn
    void recordPlainDriver(AstNodeVarRef* nodep) {
        IfaceOwn& own = m_ifaceOwn[nodep->varp()];
        // The update of the whole net from the clockvar of a clocking block output, which
        // V3AssertPre generates and marks on the clockvar, drives the net from when it is done
        const AstAssign* const updatep = VN_CAST(m_assignp, Assign);
        const AstVarRef* const cvRefp = updatep ? VN_CAST(updatep->rhsp(), VarRef) : nullptr;
        if (VN_IS(nodep, VarRef) && cvRefp && updatep->lhsp() == nodep
            && cvRefp->varp()->clockvarOutput()) {
            own.driverps.push_back(m_assignp);
            return;
        }
        AstAssignW* const assignp = VN_CAST(m_assignp, AssignW);
        // A delayed driver would need a delayed enable
        if (VN_IS(nodep, VarRef) && assignp && !assignp->strengthSpecp()
            && !assignp->timingControlp()) {
            if (assignp->lhsp() == nodep || VN_IS(assignp->lhsp(), Sel)) {
                own.driverps.push_back(assignp);
                return;
            }
        }
        own.otherDriver = true;
    }
    AstVarRef* newInoutPinEnRefp(const AstVarRef* refp) {
        if (refp->classOrPackagep()) return newEnVarRefp(refp);
        AstVar* const varp = refp->varp();
        AstVar* const resolvedp = m_varAux(varp).resolvedEnVarp;
        return new AstVarRef{refp->fileline(),
                             resolvedp ? resolvedp : getCreateEnVarp(varp, false, m_modp),
                             VAccess::READ};
    }

    // A downstream ordinary pin needs the resolved value of its upstream INOUT, not that
    // port's outbound contribution. This relay is never a force-domain endpoint.
    AstNodeExpr* getInoutReadRelayp(const AstVarRef* refp) {
        AstVar* const varp = refp->varp();
        AuxAstVar& aux = m_varAux(varp);
        if (!varp->isInout() || aux.resolvedEnVarp) return nullptr;
        if (m_modp->level() <= DESIGN_TOP_LEVEL) {
            // No upstream enable: the drivers and pulls of this module resolve the net. A
            // primary input carries no enable, but a nonzero data bit cannot be Z.
            AstNodeExpr* const enp = newInoutPinEnRefp(refp);
            m_inoutReadEnps.emplace_back(varp, enp);
            return new AstOr{refp->fileline(), enp,
                             new AstVarRef{refp->fileline(), varp, VAccess::READ}};
        }
        if (!aux.inoutReadRelayp) {
            aux.inoutReadRelayp = new AstVar{varp->fileline(), VVarType::MODULETEMP,
                                             varp->name() + "__VpinReadEn", varp};
            aux.inoutReadRelayp->varType2In();
            m_modp->addStmtsp(aux.inoutReadRelayp);
        }
        return new AstVarRef{refp->fileline(), aux.inoutReadRelayp, VAccess::READ};
    }

    // Read back the parent resolver's drive state with the same bit mapping as DATA.
    // The child contribution is already included in that resolution.
    AstNodeExpr* newInoutPinReadEnp(AstNodeExpr* exprp) {
        FileLine* const flp = exprp->fileline();
        if (VN_IS(exprp, NodeVarRef) && exprp->dtypep()->skipRefp()->isIntegralOrPacked()) {
            if (const AstVarRef* const refp = VN_CAST(exprp, VarRef)) {
                if (AstNodeExpr* const relayp = getInoutReadRelayp(refp)) return relayp;
                AstNodeExpr* const enp = newInoutPinEnRefp(refp);
                AstVar* const varp = refp->varp();
                if (!varp->isIO()) m_inoutReadEnps.emplace_back(varp, enp);
                return enp;
            }
            return getEnExprBasedOnOriginalp(exprp);
        }
        if (const AstSel* const selp = VN_CAST(exprp, Sel)) {
            AstNodeExpr* const enp = newInoutPinReadEnp(selp->fromp());
            return enp ? new AstSel{flp, enp, selp->lsbp()->cloneTreePure(false),
                                    selp->widthConst()}
                       : nullptr;
        }
        if (const AstConcat* const concatp = VN_CAST(exprp, Concat)) {
            AstNodeExpr* const lhsp = newInoutPinReadEnp(concatp->lhsp());
            if (!lhsp) return nullptr;
            if (AstNodeExpr* const rhsp = newInoutPinReadEnp(concatp->rhsp())) {
                return new AstConcat{flp, lhsp, rhsp};
            }
            VL_DO_DANGLING(lhsp->deleteTree(), lhsp);
        }
        // Other connections, such as unpacked array elements, are unsupported tristate pins.
        return nullptr;
    }

    // An eligible port and its whole local connection share DATA and resolved ENABLE aliases
    // (IEEE 1800-2023 23.3.3.7). Otherwise lower the ordinary pin and defer any rejection until
    // the force or release target is bound to a concrete instance.
    void connectForcedInout(AstPin* pinp, AstVar* forceNetVarp, AstVar* enVarp, bool unconnected) {
        const AuxAstVar& aux = m_varAux(pinp->modVarp());
        AstVar* const readVarp = aux.resolvedEnVarp;
        if (forceNetVarp) {
            const AstVarRef* const actualp = VN_AS(pinp->exprp(), VarRef);
            AstVar* const parentReadEnp = m_varAux(forceNetVarp).resolvedEnVarp;
            AstVar* const actualEnp
                = parentReadEnp ? parentReadEnp
                                : getCreateEnVarp(forceNetVarp, false,
                                                  actualp->classOrPackagep() ? nullptr : m_modp);
            // A force of an interface's port forces this enable, so it must not be folded into
            // its readers
            const bool forces
                = isForcedIfacePort(pinp->modVarp()) || pinp->modVarp()->isForceRelay();
            if (forces) actualEnp->setForcedByCode();
            AstVarRef* const enRefp = new AstVarRef{pinp->fileline(), actualEnp, VAccess::READ};
            addInoutReadEnPin(pinp, readVarp, enRefp)->setForceNet();
            pinp->setForceNet();
            // A release of the net restores its drivers' value, z if it has none, rather than
            // keeping the forced one
            if (forces) forceNetVarp->isContinuously(true);
            ++m_statForceDomainPins;
            return;
        }

        if (!unconnected) {
            pinp->forcePin(VForcePin::UNSUPPORTED_CONNECTION, inIfaceScope(pinp->modVarp()));
        } else if (aux.hasLocalInoutDriver || aux.pullp || !aux.bitPulls.empty()) {
            pinp->forcePin(VForcePin::UNSUPPORTED_OPEN_DRIVER, inIfaceScope(pinp->modVarp()));
        } else {
            addInoutReadEnPin(pinp, readVarp, newAllZerosOrOnes(pinp->modVarp(), false));
            return;
        }
        connectOrdinaryInoutRead(pinp, readVarp, enVarp);
    }
    void connectOrdinaryInoutRead(AstPin* pinp, AstVar* readVarp, AstVar* enVarp) {
        const size_t firstEnable = m_inoutReadEnps.size();
        AstNodeExpr* enp = newInoutPinReadEnp(VN_AS(pinp->exprp(), NodeExpr));
        if (!enp) {
            // A partially built expression was discarded. Its leaves must not be revisited.
            m_inoutReadEnps.resize(firstEnable);
            enp = new AstVarRef{pinp->fileline(), enVarp, VAccess::READ};
        }
        addInoutReadEnPin(pinp, readVarp, enp);
    }
    void addInoutReadPullMasks() {
        // Materialize one effective read enable per pulled source in this module. Do not
        // change the raw driver enable, which is also used for port contributions.
        for (const auto& entry : m_inoutReadEnps) {
            AuxAstVar& aux = m_varAux(entry.first);
            if (!aux.pullp && aux.bitPulls.empty()) continue;
            AstNodeExpr* const enp = entry.second;
            FileLine* const flp = enp->fileline();
            AstVar*& readEnp = aux.pullReadEnVarp;
            if (!readEnp) {
                readEnp = new AstVar{flp, VVarType::MODULETEMP,
                                     "__VinoutReadEn" + cvtToStr(m_unique++), enp->dtypep()};
                readEnp->isContinuously(true);
                m_modp->addStmtsp(readEnp);
                AstConst* const maskp = newAllZerosOrOnes(enp, aux.pullp != nullptr);
                for (const auto& pull : aux.bitPulls) maskp->num().setBit(pull.first, 1);
                AstAssignW* const assignp
                    = new AstAssignW{flp, new AstVarRef{flp, readEnp, VAccess::WRITE},
                                     new AstOr{flp, enp->cloneTreePure(false), maskp}};
                m_modp->addStmtsp(new AstAlways{assignp});
            }
            enp->replaceWith(new AstVarRef{flp, readEnp, VAccess::READ});
            VL_DO_DANGLING(pushDeletep(enp), enp);
        }
    }
    AstPin* addInoutReadEnPin(AstPin* pinp, AstVar* enVarp, AstNodeExpr* enExprp) {
        AstPin* const enPinp
            = new AstPin{pinp->fileline(), pinp->pinNum(), enVarp->name(), enExprp};
        enPinp->modVarp(enVarp);
        enPinp->user2Or(U2_BOTH);  // Don't iterate the pin later
        pinp->addNextHere(enPinp);
        m_cellPinps.emplace(enVarp, enPinp);
        ++m_statReadEnPins;
        return enPinp;
    }

    void handleNodeVarRef(AstNodeVarRef* nodep) {
        UINFO(9, dbgState() << nodep);
        UASSERT_OBJ(nodep->varp(), nodep, "Unlinked");
        // V3Force lowers a force or release that overrides the drivers of a net
        if (m_inForceLhs && isForceOverrideNet(nodep->varp())) return;
        if (m_graphing) {
            if (nodep->access().isWriteOrRW()) associateLogic(nodep, nodep->varp());
            if (nodep->access().isWriteOrRW() && VN_IS(nodep, VarXRef) && isIfaceNetLhs(nodep)) {
                m_tgraph.setIfaceXrefDriver(nodep);
            }
            if (nodep->access().isReadOrRW()) associateLogic(nodep->varp(), nodep);
            if (nodep->access().isWriteOrRW()) {
                AuxAstVar& aux = m_varAux(nodep->varp());
                if (m_cellp) {
                    aux.cellOutput = true;
                    // The strength the port drives the variable with; strong for a part of it
                    const AstPin* const pinp = VN_CAST(m_logicp, Pin);
                    const VStrength strength = pinp && nodep->backp() == pinp
                                                   ? m_varAux(pinp->modVarp()).outStrength
                                                   : VStrength{VStrength::STRONG};
                    if (aux.cellStrength == VStrength::HIGHZ) {
                        aux.cellStrength = strength;
                    } else if (aux.cellStrength != strength) {
                        aux.cellStrengthMixed = true;
                    }
                } else if (const AstSel* const selp = VN_CAST(nodep->backp(), Sel)) {
                    // Bits a select does not write stay undriven; constant selects writing
                    // every bit write the whole variable
                    if (VN_IS(selp->lsbp(), Const)) {
                        aux.selBits.resize(nodep->width());
                        // Bits out of range are ignored
                        const std::pair<uint64_t, int> bits = selp->constSelectedBits();
                        const uint64_t lsb = bits.first;
                        const uint64_t end = std::min<uint64_t>(lsb + bits.second, nodep->width());
                        for (uint64_t i = lsb; i < end; ++i) {
                            if (!aux.selBits[i]) {
                                aux.selBits[i] = true;
                                ++aux.selBitCount;
                            }
                        }
                        aux.assigned |= aux.selBitCount == nodep->width();
                    } else {
                        // Any bit a select with a varying index writes may be driven
                        aux.assigned = true;
                    }
                } else if (!VN_IS(nodep->backp(), NodeSel)) {
                    aux.assigned = true;
                }
            }
            // A plain (non-Z) cross-hierarchy driver has no Z in its own module's graph, so
            // mark a net already known tristate (interface net, or a net whose module already
            // created its __en) tristate here. Interface nets and input ports driven across
            // hierarchy collect the driver as a contribution; another non-interface
            // cross-module tri driver is rejected (E_UNSUPPORTED) later in insertTristates.
            if (nodep->access().isWriteOrRW() && VN_IS(nodep, VarXRef)
                && (m_varAux(nodep->varp()).ifaceTristate || m_varAux(nodep->varp()).portContrib
                    || (nodep->varp()->user1p()
                        && !(m_inForceLhs && m_forceNeverZ
                             && nodep->varp()->declDirection() != VDirection::INOUT)))) {
                m_tgraph.setTristate(nodep->varp());
            }
        } else {
            if (nodep->user2() & U2_NONGRAPH) return;  // Processed
            nodep->user2Or(U2_NONGRAPH);
            // A force that overrides the drivers of a net is none
            if (nodep->access().isWriteOrRW() && (VN_IS(m_modp, Iface) || VN_IS(nodep, VarXRef))
                && !(m_inForceLhs && isForcedIfaceTri(nodep->varp()))) {
                if (!m_tgraph.isTristate(nodep->varp())) {
                    recordPlainDriver(nodep);
                } else if (VN_IS(nodep, VarXRef)) {
                    IfaceOwn& own = m_ifaceOwn[nodep->varp()];
                    if (VN_IS(m_assignp, AssignW) && !m_assignp->lhsp()->user1p()
                        && !m_assignp->timingControlp() && isForcedIfaceTri(nodep->varp())) {
                        // A contribution, as the net is known tristate from the start
                    } else if (!VN_IS(m_assignp, AssignW) || !m_assignp->lhsp()->user1p()) {
                        // A force, a procedural driver (of a net only with PROCASSWIRE off),
                        // or a plain driver across hierarchy: a contribution if processed after
                        // external drivers made the net tristate, else a plain write
                        own.otherDriver = true;
                    } else if (m_assignp->lhsp() != nodep || m_assignp->timingControlp()
                               || (m_assignp->user2() & U2_PIN_ASSIGN)) {
                        own.fixedContrib = true;
                    }
                    if (m_assignp && (m_assignp->user2() & U2_PIN_ASSIGN)) own.pinContrib = true;
                }
            }
            // Detect all var lhs drivers and adds them to the
            // VarMap so that after the walk through the module we can expand
            // any tristate logic on the driver.
            if (nodep->access().isWriteOrRW() && m_tgraph.isTristate(nodep->varp())) {
                UINFO(9, "     Ref-to-lvalue " << nodep);
                // A force of an unconnected input its module drives, there with a value that
                // may be z, has no net to resolve with the driver
                if (m_inForceLhs && VN_IS(nodep, VarXRef)
                    && m_varAux(nodep->varp()).drivenInside) {
                    const AstVarXRef* const xrefp = VN_AS(nodep, VarXRef);
                    nodep->v3warn(
                        E_UNSUPPORTED,
                        "Unsupported: Force/release of input port "
                            << AstNode::prettyNameQ(xrefp->dotted() + "." + nodep->varp()->name())
                            << " left unconnected with local drivers that may drive z.");
                    m_tgraph.didProcess(nodep, true);
                    m_tgraph.didProcess(nodep->varp(), true);
                    return;
                }
                if (m_inAlias) {
                    nodep->v3warn(E_UNSUPPORTED,
                                  "Unsupported: Tristate variable referenced in alias: "
                                      << nodep->prettyNameQ());
                    return;
                }
                // A write that is not the target of the enclosing assignment comes from an
                // output, inout or ref argument, or a system function, and has no enable.
                // This relies on earlier passes marking only real writes as WRITE; a read
                // left with a stale WRITE access would also be reported here.
                if (nodep->access().isRW() || (m_assignp && !m_alhs)) {
                    nodep->v3warn(E_UNSUPPORTED,
                                  "Unsupported: Tristate variable written by subroutine argument "
                                  "or system function: "
                                      << nodep->prettyNameQ());
                    m_tgraph.didProcess(nodep, true);
                    return;
                }
                m_tgraph.didProcess(nodep);
                mapInsertLhsVarRef(nodep);
            } else if (nodep->access().isReadOnly()
                       // Not already processed, nor varref from visit(AstPin) creation
                       && !nodep->user1p()
                       // Reference to a tristate variable, including a forced interface net
                       // whose enable is resolved in its own module
                       && (m_tgraph.isTristate(nodep->varp())
                           || (VN_IS(nodep, VarXRef)
                               && (m_forceStrengthSourceps.count(nodep->varp())
                                   || isForcedIfacePort(nodep->varp()))))
                       // whose enable here has all its drivers, unlike one also written
                       // through a hierarchical reference, which reads as driven
                       && !writtenElsewhere(nodep->varp())
                       // and in a position where it feeds upstream to another tristate
                       && m_tgraph.feedsTri(nodep)) {
                // Reads follow the resolved force domain, not an outbound contribution.
                UINFO(9, "     Ref-to-tri " << nodep);
                FileLine* const fl = nodep->fileline();
                AstVar* const enVarp = getCreateForceEnVarp(nodep->varp());
                if (AstVarXRef* const xrefp = VN_CAST(nodep, VarXRef)) {
                    nodep->user1p(newVarXRef(fl, enVarp, xrefp->dotted(), VAccess::READ,
                                             xrefp->inlinedDots()));
                } else {
                    nodep->user1p(newForcedReadEnp(
                        nodep, newReadEnp(nodep, new AstVarRef{fl, enVarp, VAccess::READ})));
                }
            }
        }
    }

    void visit(AstVarRef* nodep) override { handleNodeVarRef(nodep); }
    void visit(AstVarXRef* nodep) override { handleNodeVarRef(nodep); }

    void visit(AstVar* nodep) override {
        iterateChildren(nodep);
        UINFO(9, dbgState() << nodep);
        if (!m_graphing && m_tgraph.isTristate(nodep)) m_varAux(nodep).zSource = true;
        if (m_graphing) {
            // If tri0/1 force a pullup
            if (nodep->user2() & U2_GRAPHING) return;  // Already processed
            nodep->user2Or(U2_GRAPHING);

            if ((nodep->isPulldown() || nodep->isPullup()) && !m_aliasMap.count(nodep)) {
                AstNode* const newp = new AstPull{
                    nodep->fileline(), new AstVarRef{nodep->fileline(), nodep, VAccess::WRITE},
                    nodep->isPullup()};
                UINFO(9, "       newpul " << newp);
                nodep->addNextHere(newp);
                // We'll iterate on the new AstPull later
            }
            if (VN_IS(m_modp, Iface) && isStrengthGroupNet(nodep)) {
                // Parent modules must see this net before any plain strong driver is visited.
                m_varAux(nodep).ifaceTristate = true;
                m_tgraph.setTristate(nodep);
            }
            if (nodep->isInout() || nodep->resolveWrittenInput() || m_zInputs.count(nodep)
                || (nodep->isInput() && m_varAux(nodep).forceRhsReadEn)) {
                // Resolve local port drivers or read the incoming drive state for a force.
                UINFO(9, "  setTristate-port " << nodep);
                m_tgraph.setTristate(nodep);
            }
            if (m_forceStrengthSourceps.count(nodep) || m_ifaceForcedNetps.count(nodep)) {
                m_tgraph.setTristate(nodep);
            }
            if (m_zInputWiredps.count(nodep)) {
                UINFO(9, "  setTristate-wired " << nodep);
                m_tgraph.setTristate(nodep);
            }
        } else {  // !graphing
            if (m_tgraph.isTristate(nodep)) {
                // A hierarchical force also needs the local resolver to drive its enable.
                if ((nodep->isForced() && !nodep->isIO() && isForceOverrideNet(nodep))
                    || (m_varAux(nodep).forceRhsReadEn && !nodep->isIO())) {
                    getCreateEnVarp(nodep, false, m_modp);
                }
                // nodep->isPulldown() || nodep->isPullup() handled in TristateGraphVisitor
                m_tgraph.didProcess(nodep);
            } else if (m_varAux(nodep).caseEnBeforeGraph) {
                // A forward enable request for an always-driven variable has no graph driver.
                FileLine* const flp = nodep->fileline();
                AstVar* const enVarp = VN_AS(nodep->user1p(), Var);
                AstAssign* const assignp
                    = new AstAssign{flp, new AstVarRef{flp, enVarp, VAccess::WRITE},
                                    newAllZerosOrOnes(nodep, true)};
                m_modp->addStmtsp(new AstAlways{flp, VAlwaysKwd::CONT_ASSIGN, nullptr, assignp});
            }
            // A net compared through a hierarchical reference from a module processed later
            // reads the enable its module forms for it
            AuxAstVar& aux = m_varAux(nodep);
            if (aux.xrefNetCaseEn && !aux.xrefReadEnVarp && nodep->isNet() && !nodep->isIO()
                && !aux.inIface && !writtenElsewhere(nodep) && !nodep->isForced()
                && !m_tgraph.isTristate(nodep) && aux.assigned) {
                // Where the enable of its drivers is not formed: driven if no z reaches it, else
                // the reference compares as without this enable
                AstNodeExpr* enp = newDrivenNetEnp(nodep);
                if (!enp && (!m_zCapableps.count(nodep) || readsHierWritten(nodep))) {
                    enp = newAllZerosOrOnes(nodep, true);
                }
                if (enp) {
                    FileLine* const flp = nodep->fileline();
                    AstVar* const enVarp
                        = new AstVar{flp, VVarType::MODULETEMP, nodep->name() + "__Vxren", nodep};
                    m_modp->addStmtsp(enVarp);
                    aux.xrefReadEnVarp = enVarp;
                    AstAssignW* const assignp
                        = new AstAssignW{flp, new AstVarRef{flp, enVarp, VAccess::WRITE}, enp};
                    assignp->user2Or(U2_NONGRAPH);
                    m_modp->addStmtsp(new AstAlways{assignp});
                }
            }
        }
    }

    void visit(AstNodeModule* nodep) override {
        // Interfaces are processed first in the constructor; skip the duplicate visit
        // during the later iterateChildrenBackwardsConst() pass over all modules.
        if (m_processedIfaces && VN_IS(nodep, Iface)) return;
        UINFO(8, dbgState() << nodep);
        VL_RESTORER(m_modp);
        VL_RESTORER(m_graphing);
        VL_RESTORER(m_unique);
        VL_RESTORER_CLEAR(m_lhsmap);
        VL_RESTORER_CLEAR(m_assigns);
        VL_RESTORER_CLEAR(m_valueReaders);
        VL_RESTORER_CLEAR(m_inoutReadEnps);
        VL_RESTORER_CLEAR(m_wiredAssigns);
        VL_RESTORER_CLEAR(m_wiredDriverps);
        VL_RESTORER_CLEAR(m_assignEnps);
        VL_RESTORER_CLEAR(m_proceduralEnables);
        VL_RESTORER_CLEAR(m_modVarps);
        UASSERT_OBJ(m_modTempps.empty(), nodep, "Temporaries of another module");
        VL_RESTORER_CLEAR(m_modTempps);
        VL_RESTORER_CLEAR(m_aliasTriLhs);
        // Not preserved, needs pointer instead: TristateGraph origTgraph = m_tgraph;
        UASSERT_OBJ(m_tgraph.empty(), nodep, "Unsupported: NodeModule under NodeModule");

        // Clear state
        m_graphing = false;
        m_tgraph.clearAndCheck();
        m_drivenNetEnVarps.clear();
        m_drivenNetDeclinedps.clear();
        m_unique = 0;
        m_logicp = nullptr;
        m_modp = nodep;
        for (AstNode* stmtp = nodep->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            if (AstVar* const varp = VN_CAST(stmtp, Var)) {
                m_modVarps.emplace(varp);
                // A port read hierarchically reads its connection's enable, so make it now, for
                // the instances to connect, see getEnExprBasedOnOriginalp
                if (m_varAux(varp).xrefRead && readsConnectionEn(varp)) {
                    if (!varp->isForced()) {
                        getCreateRenVarp(varp);
                    } else if (!varp->user1p()
                               && ((!m_remoteInputps.count(varp) && !m_remoteInoutps.count(varp))
                                   || m_formedRemoteps.count(varp))) {
                        makeForcedPortEn(varp);
                        if (m_formedRemoteps.count(varp)) ++m_statFormedPorts;
                    }
                }
            }
        }
        // Walk the graph, finding all variables and tristate constructs
        m_graphing = true;
        UINFO(9, dbgState() << "graphing mod " << nodep);
        iterateChildren(nodep);
        m_graphing = false;
        UINFO(9, dbgState() << "processing mod " << nodep);

        // Merge the assignments for very Wired net LHS : wor, trior, wand and triand
        mergeWiredNetsAssignments();
        // Remove all assignments not stronger than the strongest uniform constant
        removeAssignmentsNotStrongerThanUniformConstant();
        // Use graph to find tristate signals, including forwards of a prepared INOUT read.
        propagateResolvedInoutReads(nodep);
        m_tgraph.graphWalk(nodep);
        markTristateValueAssigns(nodep);
        markForcedFromTristate(nodep);

        // Remove all assignments not stronger than the strongest non-tristate RHS
        removeAssignmentsNotStrongerThanNonTristate();
        notePortStrengths(nodep);

        // Build the LHS drivers map for this module
        iterateChildren(nodep);
        addInoutReadPullMasks();
        // Insert new logic for all tristates
        insertTristates(nodep);
        insertProceduralEnableAssignments(nodep);
        // A forwarded output whose enable could not be given reads as driven
        for (AstVar* const varp : m_forwardedNetReadps) {
            if (m_forwardedNetDrivenps.count(varp)) continue;
            FileLine* const flp = varp->fileline();
            m_unknownEnps.emplace(VN_AS(varp->user1p(), Var));
            AstAssignW* const assignp = new AstAssignW{
                flp, new AstVarRef{flp, VN_AS(varp->user1p(), Var), VAccess::WRITE},
                newAllZerosOrOnes(varp, true)};
            assignp->user2Or(U2_NONGRAPH);
            nodep->addStmtsp(new AstAlways{assignp});
        }
        m_forwardedNetReadps.clear();
        m_forwardedNetSeenps.clear();
        m_forwardedNetDrivenps.clear();
        emitAliasShadows(nodep);

        for (auto& assignEnp : m_assignEnps) {
            VL_DO_DANGLING(assignEnp.second->deleteTree(), assignEnp.second);
        }
        m_assignEnps.clear();

        m_tgraph.clearAndCheck();  // Recursion not supported
    }

    void visit(AstClass* nodep) override {
        // Classes are not otherwise processed, but a force of a net there still needs its
        // enable
        if (m_graphing) return;
        // Found in one walk, which queueing does not change
        std::vector<AstNodeStmt*> forceps;
        std::vector<AstNodeStmt*> releaseps;
        std::vector<AstNodeBiop*> caseEqps;
        std::vector<AstCase*> caseps;
        nodep->foreach([&](AstNode* np) {
            if (VN_IS(np, AssignForce)) {
                forceps.push_back(VN_AS(np, NodeStmt));
            } else if (VN_IS(np, Release)) {
                releaseps.push_back(VN_AS(np, NodeStmt));
            } else if (VN_IS(np, EqCase) || VN_IS(np, NeqCase)) {
                caseEqps.push_back(VN_AS(np, NodeBiop));
            } else if (AstCase* const casep = VN_CAST(np, Case)) {
                caseps.push_back(casep);
            }
        });
        for (AstNodeStmt* const forcep : forceps) queueForceEnable(forcep);
        for (AstNodeStmt* const relp : releaseps) queueForceEnable(relp);
        recordVifCaseEqs(caseEqps, caseps, true);
        if (m_ifaceGuard) compareInProcedures(nodep, true);
    }
    // With m_ifaceGuard, compare the enables of nets and ports that may be z in the case
    // equalities and $isunknown of a class, or the $isunknown of a task or function, see
    // visit(AstNodeFTask)
    void compareInProcedures(AstNode* nodep, bool inClass) {
        const auto passed = [this](const AstNodeExpr* exprp) { return passedGuardedZ(exprp); };
        std::vector<AstNodeBiop*> caseEqps;
        std::vector<AstIsUnknown*> unknownps;
        std::unordered_set<const AstNode*> withinps;  // Within one collected
        nodep->foreach([&](AstNodeExpr* exprp) {
            if (exprp->user2() & (U2_IFACE_CASE | U2_NONGRAPH)) return;
            AstNodeBiop* const cmpp
                = VN_IS(exprp, EqCase) || VN_IS(exprp, NeqCase) ? VN_AS(exprp, NodeBiop) : nullptr;
            AstIsUnknown* const unknownp = VN_CAST(exprp, IsUnknown);
            if (cmpp ? !inClass || (!passed(cmpp->lhsp()) && !passed(cmpp->rhsp()))
                           || m_unsupCompareps.count(cmpp)
                     : !unknownp || !passed(unknownp->lhsp())) {
                return;
            }
            if (withinps.count(exprp)) return;
            exprp->foreach([&](const AstNodeExpr* innerp) { withinps.emplace(innerp); });
            if (cmpp) {
                // A z constant is lowered as the graph would mark it
                AstConst* const constp = VN_CAST(cmpp->lhsp(), Const);
                if (constp && constp->num().hasZ()) m_tgraph.setTristate(constp);
                caseEqps.push_back(cmpp);
            } else {
                unknownps.push_back(unknownp);
            }
        });
        for (AstNodeBiop* const cmpp : caseEqps) visitCaseEq(cmpp, VN_IS(cmpp, NeqCase));
        for (AstIsUnknown* const unknownp : unknownps) visit(unknownp);
        nodep->foreach([this](const AstCountBits* countp) { unsupportedCountBits(countp); });
        std::vector<AstSenItem*> itemps;
        nodep->foreach([&](AstSenItem* itemp) {
            if (itemp->sensp() && passed(itemp->sensp())) itemps.push_back(itemp);
        });
        for (AstSenItem* const itemp : itemps) visit(itemp);
        if (!inClass) return;
        std::vector<AstCase*> caseps;
        nodep->foreach([&](AstCase* casep) {
            if ((casep->user2() & U2_IFACE_CASE) || casep->caseInside()
                || m_unsupCompareps.count(casep) || !passed(casep->exprp())) {
                return;
            }
            caseps.push_back(casep);
        });
        for (AstCase* const casep : caseps) compareCaseEnables(casep, false);
    }
    void visit(AstNodeFTask* nodep) override {
        // Functions are not otherwise processed, but a force of a strength net there still
        // needs its enable
        if (m_graphing) return;
        nodep->foreach([this](AstAssignForce* forcep) { queueForceEnable(forcep); });
        nodep->foreach([this](AstRelease* relp) { queueForceEnable(relp); });
        recordVifCaseEqs(nodep);
        // A case equality with a constant compares enables too (IEEE 1800-2023 11.4.5), in a
        // task or function as elsewhere, a forced port's included, as in the module's own
        // logic; but not of the value of an argument or local variable of a task or function,
        // which holds no z (one used as an index is fine)
        const auto keepsValueCompare = [this](const AstNodeExpr* exprp) {
            bool local = false;
            passesZ(exprp, [&](const AstVar* varp) {
                if (varp->isFuncLocal()) local = true;
            });
            return local;
        };
        // Only the outermost: visitCaseEq lowers those within, as in a module
        std::vector<AstNodeBiop*> caseEqps;
        std::unordered_set<const AstNodeBiop*> withinps;  // Within one collected
        nodep->foreach([&](AstNodeBiop* cmpp) {
            if (!VN_IS(cmpp, EqCase) && !VN_IS(cmpp, NeqCase)) return;
            if (cmpp->user2() & U2_IFACE_CASE) return;
            if (unsupportedForcedIfaceCompare(cmpp)) return;
            AstConst* const constp = VN_CAST(cmpp->lhsp(), Const);
            if (constp ? keepsValueCompare(cmpp->rhsp())
                       : (!readsGuardedZ(cmpp) && !passedMemberZ(cmpp->lhsp())
                          && !passedMemberZ(cmpp->rhsp()))) {
                return;
            }
            // The graph does not reach here; a z constant is lowered as it would mark it
            if (constp && constp->num().hasZ()) m_tgraph.setTristate(constp);
            if (withinps.count(cmpp)) return;
            for (const AstNodeExpr* const sidep : {cmpp->lhsp(), cmpp->rhsp()}) {
                sidep->foreach([&](const AstNodeBiop* innerp) { withinps.emplace(innerp); });
            }
            caseEqps.push_back(cmpp);
        });
        for (AstNodeBiop* const cmpp : caseEqps) visitCaseEq(cmpp, VN_IS(cmpp, NeqCase));
        // So does a case statement
        std::vector<AstCase*> casesps;
        nodep->foreach([&](AstCase* casep) {
            if (!unsupportedForcedIfaceCompare(casep) && !casep->caseInside()
                && !(casep->user2() & U2_IFACE_CASE) && !keepsValueCompare(casep->exprp())) {
                casesps.push_back(casep);
            }
        });
        for (AstCase* const casep : casesps) compareCaseEnables(casep, false);
        if (m_ifaceGuard) compareInProcedures(nodep, false);
    }
    // Record for compareIfaceCaseEnables the case equalities and case statements under 'nodep',
    // a class or function this pass does not otherwise process, that compare an interface net
    // read through a virtual interface
    void recordVifCaseEqs(AstNode* nodep) {
        std::vector<AstNodeBiop*> caseEqps;
        nodep->foreach([&](AstNodeBiop* cmpp) {
            if (VN_IS(cmpp, EqCase) || VN_IS(cmpp, NeqCase)) caseEqps.push_back(cmpp);
        });
        std::vector<AstCase*> caseps;
        nodep->foreach([&](AstCase* casep) { caseps.push_back(casep); });
        recordVifCaseEqs(caseEqps, caseps);
    }
    // Of the given case equalities and case statements
    void recordVifCaseEqs(const std::vector<AstNodeBiop*>& caseEqps,
                          const std::vector<AstCase*>& caseps, bool inClass = false) {
        const auto record = [this](AstNode* cmpp, AstNodeExpr* exprp) {
            if (!VN_IS(selectBasep(exprp), MemberRef)) return;
            if (AstVar* const varp = ifaceCaseVarp(exprp)) {
                m_ifaceCaseVarps.emplace(cmpp, varp);
                cmpp->user2Or(U2_IFACE_CASE);
            }
        };
        for (AstNodeBiop* const cmpp : caseEqps) {
            if (unsupportedForcedIfaceCompare(cmpp, inClass)) continue;
            if (VN_IS(cmpp->lhsp(), Const)) record(cmpp, cmpp->rhsp());
        }
        for (AstCase* const casep : caseps) {
            if (unsupportedForcedIfaceCompare(casep, inClass) || casep->caseInside()) continue;
            record(casep, casep->exprp());
        }
    }

    void visit(AstCaseItem* nodep) override {
        // don't deal with casez compare '???? values
        iterateAndNextNull(nodep->stmtsp());
    }
    void visit(AstCase* nodep) override {
        const bool compare
            = !m_graphing && !unsupportedForcedIfaceCompare(nodep) && !nodep->caseInside();
        iterateAndNextNull(nodep->exprp());
        if (compare) compareCaseEnables(nodep);
        iterateAndNextNull(nodep->itemsp());
        iterateAndNextNull(nodep->notParallelp());
        iterateAndNextNull(nodep->coverDefaultp());
        checkUnhandled(nodep);
    }
    // Whether the item condition 'condp' of case statement 'nodep' matches its expression
    // 'exprp' with enable 'enp' (IEEE 1800-2023 12.5): in a case statement, z matches only z, so
    // an item with z needs '(en == bits not z) && ((value & bits not z) == item with z as 0)',
    // another '(en == all ones) && (value == item)', and one with x never matches; in casez or
    // casex, z in either matches any bit, and in casex x too, so an item needs
    // '((((value ^ item bits) & bits not x or z) | x bits in casez) & en) == 0'.
    AstNodeExpr* newCaseMatchp(const AstCase* nodep, AstNodeExpr* exprp, AstNodeExpr* enp,
                               AstNodeExpr* condp) {
        FileLine* const flp = condp->fileline();
        AstConst* const constp = VN_CAST(condp, Const);
        if (nodep->casez() || nodep->casex()) {
            AstNodeExpr* diffp;
            if (constp) {
                V3Number maskNum{constp, constp->width()};
                maskNum.opBitsNonXZ(constp->num());
                V3Number bitsNum{constp, constp->width()};
                bitsNum.opBitsOne(constp->num());
                diffp = new AstAnd{
                    flp, new AstXor{flp, exprp->cloneTreePure(false), new AstConst{flp, bitsNum}},
                    new AstConst{flp, maskNum}};
                if (nodep->casez() && constp->num().isAnyX()) {
                    // A bit with x matches only z
                    V3Number zNum{constp, constp->width()};
                    zNum.opBitsZ(constp->num());
                    V3Number notZNum{constp, constp->width()};
                    notZNum.opNot(zNum);
                    V3Number xzNum{constp, constp->width()};
                    xzNum.opBitsXZ(constp->num());
                    V3Number xNum{constp, constp->width()};
                    xNum.opAnd(xzNum, notZNum);
                    diffp = new AstOr{flp, diffp, new AstConst{flp, xNum}};
                }
                VL_DO_DANGLING(pushDeletep(condp), condp);
            } else {
                diffp = new AstXor{flp, exprp->cloneTreePure(false), condp};
            }
            return new AstEq{flp, newAllZerosOrOnes(exprp, false),
                             new AstAnd{flp, diffp, enp->cloneTreePure(false)}};
        }
        if (constp && constp->num().isAnyX()) {
            VL_DO_DANGLING(pushDeletep(condp), condp);
            return new AstConst{flp, AstConst::BitFalse{}};
        }
        if (constp && constp->num().hasZ()) {
            AstConst* const maskp = getNonZConstp(constp);
            V3Number valueNum{constp, constp->width()};
            valueNum.opAnd(constp->num(), maskp->num());  // Z->0
            VL_DO_DANGLING(pushDeletep(condp), condp);
            return new AstLogAnd{
                flp, new AstEq{flp, maskp, enp->cloneTreePure(false)},
                new AstEq{flp, new AstConst{flp, valueNum},
                          new AstAnd{flp, exprp->cloneTreePure(false), maskp->cloneTree(false)}}};
        }
        return new AstLogAnd{
            flp, new AstEq{flp, newAllZerosOrOnes(condp, true), enp->cloneTreePure(false)},
            AstEq::newTyped(flp, exprp->cloneTreePure(false), condp)};
    }
    // The expression a select or extension, or a chain of them, reads
    static AstNodeExpr* selectBasep(AstNodeExpr* exprp) {
        while (true) {
            if (AstSel* const selp = VN_CAST(exprp, Sel)) {
                exprp = selp->fromp();
            } else if (AstExtend* const extendp = VN_CAST(exprp, Extend)) {
                exprp = extendp->lhsp();
            } else if (AstExtendS* const extendp = VN_CAST(exprp, ExtendS)) {
                exprp = extendp->lhsp();
            } else {
                return exprp;
            }
        }
    }
    // The interface net an expression reads through selects and extensions, in its interface
    // or from another module. Whether it is tristate, and its enable, are resolved when the
    // contributions are combined, so comparing it waits until then (compareIfaceCaseEnables).
    // Not a variable, which writes not followed here may set, as through a virtual interface;
    // nor a port or a pulled net, whose enable leaves out drivers in other modules or the pull.
    AstVar* ifaceCaseVarp(AstNodeExpr* exprp) {
        if (!exprp->isPure() || exprp->user1p()) return nullptr;
        const AstNodeExpr* const basep = selectBasep(exprp);
        AstVar* varp = nullptr;
        if (const AstNodeVarRef* const refp = VN_CAST(basep, NodeVarRef)) {
            varp = refp->varp();
        } else if (const AstMemberRef* const memberRefp = VN_CAST(basep, MemberRef)) {
            varp = memberRefp->varp();  // Through a virtual interface
        }
        if (!varp || !varp->isNet() || varp->isIO() || m_varAux(varp).pulled) return nullptr;
        return VN_IS(varModulep(varp), Iface) ? varp : nullptr;
    }
    // Whether a variable is an interface inout port with a force domain
    bool isForcedIfacePort(AstVar* varp) {
        return varp->declDirection() == VDirection::INOUT && m_varAux(varp).resolvedEnVarp
               && VN_IS(varModulep(varp), Iface);
    }
    // Whether an expression reads, through selects, an interface inout port with a force
    // domain
    bool readsForcedIfacePort(AstNodeExpr* exprp) {
        const AstNodeVarRef* const refp = VN_CAST(selectBasep(exprp), NodeVarRef);
        return refp && isForcedIfacePort(refp->varp());
    }
    // Whether an expression reads, through selects and a virtual interface, an interface inout
    // port with a force domain, whose enable a comparison does not read
    bool readsForcedVifPort(AstNodeExpr* exprp) {
        const AstMemberRef* const refp = VN_CAST(selectBasep(exprp), MemberRef);
        return refp && refp->varp()->declDirection() == VDirection::INOUT
               && m_varAux(refp->varp()).resolvedEnVarp;
    }
    // Whether a forced interface inout port is read under a node, directly or through a
    // virtual interface; unless 'withinCaseEq', not within a case equality under it, which is
    // checked on its own
    bool mentionsForcedIfacePort(AstNode* nodep, bool withinCaseEq) {
        std::unordered_set<const AstNode*> nestedps;
        if (!withinCaseEq) {
            nodep->foreach([&](const AstNodeBiop* cmpp) {
                if (!VN_IS(cmpp, EqCase) && !VN_IS(cmpp, NeqCase)) return;
                cmpp->foreach([&](const AstNode* np) { nestedps.emplace(np); });
            });
        }
        return nodep->exists([&](AstNodeExpr* exprp) {
            if (nestedps.count(exprp)) return false;
            if (const AstNodeVarRef* const refp = VN_CAST(exprp, NodeVarRef)) {
                return isForcedIfacePort(refp->varp());
            }
            return VN_IS(exprp, MemberRef) && readsForcedVifPort(exprp);
        });
    }
    // Whether an operand reads a forced interface inout port other than as the whole operand
    // through selects
    bool composesForcedIfacePort(AstNodeExpr* exprp) {
        return !readsForcedIfacePort(exprp) && !readsForcedVifPort(exprp)
               && mentionsForcedIfacePort(exprp, false);
    }
    // Report a comparison of a forced interface inout port whose enable it does not compare: a
    // case equality or case statement reading the port through a virtual interface, in a class,
    // or other than as a whole operand against a constant. Decided before its operands are
    // lowered.
    bool unsupportedForcedIfaceCompare(AstNode* nodep, bool inClass = false) {
        if (!m_forcedIfacePorts) return false;
        if (m_unsupCompareps.count(nodep)) return true;
        AstCase* const casep = VN_CAST(nodep, Case);
        // The expression and items of a case statement, or both sides of a case equality
        bool mentioned = !casep && mentionsForcedIfacePort(nodep, true);
        if (casep) {
            mentioned = mentionsForcedIfacePort(casep->exprp(), true);
            for (AstCaseItem* itemp = casep->itemsp(); itemp;
                 itemp = VN_AS(itemp->nextp(), CaseItem)) {
                for (AstNode* condp = itemp->condsp(); condp; condp = condp->nextp()) {
                    mentioned |= mentionsForcedIfacePort(condp, true);
                }
            }
        }
        if (mentioned && m_ifaceGuard && (inClass || (casep && casep->caseInside()))) {
            m_unsupCompareps.emplace(nodep);
            nodep->v3warn(E_UNSUPPORTED,
                          "Unsupported: " << (inClass ? "Comparison of a forced interface"
                                                        " inout port in a class."
                                                      : "Case inside statement on a forced"
                                                        " interface inout port."));
            return true;
        }
        bool vif = false;
        bool nonConst = false;
        if (AstNodeBiop* const cmpp = VN_CAST(nodep, NodeBiop)) {
            vif = readsForcedVifPort(cmpp->lhsp()) || readsForcedVifPort(cmpp->rhsp());
            // Two values that are not constants compare their enables, see guardedEnp
            nonConst = (VN_IS(cmpp->lhsp(), Const) || VN_IS(cmpp->rhsp(), Const))
                       && (composesForcedIfacePort(cmpp->lhsp())
                           || composesForcedIfacePort(cmpp->rhsp()));
        } else {
            vif = readsForcedVifPort(casep->exprp());
            const bool forcedExpr = readsForcedIfacePort(casep->exprp());
            nonConst = composesForcedIfacePort(casep->exprp());
            for (AstCaseItem* itemp = casep->itemsp(); itemp;
                 itemp = VN_AS(itemp->nextp(), CaseItem)) {
                for (AstNode* condp = itemp->condsp(); condp; condp = condp->nextp()) {
                    // An item's condition is not lowered, so it may not read such a port at all
                    if ((forcedExpr && !VN_IS(condp, Const))
                        || mentionsForcedIfacePort(condp, true)) {
                        nonConst = true;
                    }
                }
            }
        }
        if (!vif && !nonConst) return false;
        // Without an enable the comparison is of the values, as before
        if (!m_ifaceGuard) return false;
        m_unsupCompareps.emplace(nodep);
        nodep->v3warn(E_UNSUPPORTED, "Unsupported: " << (VN_IS(nodep, Case) ? "Case statement on"
                                                                            : "Case equality of")
                                                     << " a forced interface inout port "
                                                     << (vif ? "read through a virtual interface."
                                                             : "other than against a constant."));
        return true;
    }
    // Whether an expression reads, through selects, a net of a module that may be z, in a design
    // with m_ifaceGuard: a comparison with a constant without z compares its enable too
    bool readsGuardedNet(AstNodeExpr* exprp) {
        if (!m_ifaceGuard || !exprp->isPure() || exprp->user1p()) return false;
        const AstNodeVarRef* const refp = VN_CAST(selectBasep(exprp), NodeVarRef);
        return refp && inIfaceScope(refp->varp()) && refp->varp()->isNet() && !refp->varp()->isIO()
               && !isIfaceVar(refp->varp()) && m_zCapableps.count(refp->varp())
               && !m_varAux(refp->varp()).pulled;
    }
    // Whether an expression reads, through selects and extensions, a variable whose enable
    // can be compared: a tristate variable, or if otherModule, a variable of another module,
    // whose enable is resolved there as for '==='. Not a port, an interface variable or a
    // pulled variable, whose enable can leave out drivers in other modules or the pull.
    bool readsTristateVar(AstNodeExpr* exprp, bool otherModule) {
        if (!exprp->isPure() || exprp->user1p()) return false;
        // An interface inout port with a force domain compares the enable that domain gives
        if (readsForcedIfacePort(exprp)) return true;
        if (VN_IS(m_modp, Iface)) return false;
        const AstNodeVarRef* const refp = VN_CAST(selectBasep(exprp), NodeVarRef);
        if (!refp) return false;
        AstVar* const varp = refp->varp();
        // A net the value of a forced interface port or net reaches has the enable of its
        // drivers' values, as '=== z' takes it
        if (m_ifaceFedps.count(varp) && !m_varAux(varp).pulled && !writtenElsewhere(varp)) {
            return true;
        }
        // A port of another instance with the read enable of its connection, see
        // getEnExprBasedOnOriginalp
        if (const AstVarXRef* const xrefp = VN_CAST(refp, VarXRef)) {
            // A port of another instance a force that may run targets compares the enable its
            // force domain gives, whichever module reads it, unless it reads its connection's
            // enable as an input that is not forced does
            if (varp->isIO() && m_liveForcedps.count(varp) && !m_unformedForcedps.count(varp)
                && (m_formedRemoteps.count(varp)
                    || (!m_remoteInputps.count(varp) && !m_remoteInoutps.count(varp)
                        && followableEn(xrefp)))) {
                return true;
            }
            return otherModule
                   && ((!varp->isNet() && !varp->isIO())
                       || (varp->isIO() && m_varAux(varp).renVarp));
        }
        // A forced port of this module compares the enable its force domain gives; a port of
        // the top module has no connection to form one
        if (varp->isIO() && varp->isForced() && !VN_IS(m_modp, Iface)
            && m_modp->level() > DESIGN_TOP_LEVEL) {
            return true;
        }
        return m_tgraph.isTristate(varp) && !varp->isIO() && !m_varAux(varp).pulled
               && !m_varAux(varp).ifaceTristate;
    }
    // Whether an expression reads, through selects and extensions, a net of a module whose
    // drivers may pass on a z of another net and whose enable newDrivenNetEnp forms from them,
    // so that a case equality with z takes it. Of m_ifaceScopeps only, empty without the support
    bool readsPassedZNet(AstNodeExpr* exprp) {
        if (!exprp->isPure() || exprp->user1p()) return false;
        const AstNodeVarRef* const refp = VN_CAST(selectBasep(exprp), NodeVarRef);
        if (!refp) return false;
        AstVar* const varp = refp->varp();
        if (!inIfaceScope(varp)) return false;
        const AuxAstVar& aux = m_varAux(varp);
        if (!varp->isNet() || varp->isIO() || aux.inIface || aux.pulled || aux.cellOutput
            || varp->hasStrengthAssignment() || !m_zCapableps.count(varp)
            || writtenElsewhere(varp)) {
            return false;
        }
        // A net of another module takes the enable that module forms, see xrefReadEnVarp
        if (VN_IS(refp, VarXRef)) return true;
        AstNodeExpr* const enp = newDrivenNetEnp(varp);
        const bool formed = enp;
        if (enp) VL_DO_DANGLING(enp->deleteTree(), enp);
        return formed;
    }
    // Whether an item of a case statement is a constant with z bits
    static bool hasZItem(const AstCase* nodep) {
        for (const AstCaseItem* itemp = nodep->itemsp(); itemp;
             itemp = VN_AS(itemp->nextp(), CaseItem)) {
            for (const AstNode* condp = itemp->condsp(); condp; condp = condp->nextp()) {
                const AstConst* const constp = VN_CAST(condp, Const);
                if (constp && constp->num().hasZ()) return true;
            }
        }
        return false;
    }
    // Make a case statement whose expression reads a tristate variable, or a variable of
    // another module, compare the expression's enable too, as 'case (1'b1)' with a condition
    // for each item, and the same in the checks of 'unique' V3Assert made from the items;
    // 'graphed' as for compareCaseEnablesWith
    void compareCaseEnables(AstCase* nodep, bool graphed = true) {
        AstNodeExpr* const exprp = nodep->exprp();
        if (unsupportedImpureUse(nodep, exprp)) return;
        if (!readsTristateVar(exprp, true) && !readsGuardedNet(exprp)
            && !(hasZItem(nodep) && readsPassedZNet(exprp))) {
            if (AstVar* const varp = ifaceCaseVarp(exprp)) {
                m_ifaceCaseVarps.emplace(nodep, varp);
                nodep->user2Or(U2_IFACE_CASE);
            }
            return;
        }
        if (!caseItemsMatchWidth(nodep)) return;
        UINFO(9, "       case on tristate " << nodep);
        // Warn of the items as V3Case would, before they become conditions
        V3Case::caseLint(nodep);
        AstNodeExpr* const enp = getEnExprBasedOnOriginalp(exprp);
        if (const AstConst* const enConstp = VN_CAST(enp, Const)) {
            // Never z, as a variable of another module that is not tristate
            if (enConstp->num().isEqAllOnes()) {
                VL_DO_DANGLING(pushDeletep(enp), enp);
                return;
            }
        }
        noteComparedEnable(nodep, exprp, enp);
        compareCaseEnablesWith(nodep, enp, graphed);
    }
    // Whether each item of a case statement has its expression's width
    static bool caseItemsMatchWidth(const AstCase* nodep) {
        for (const AstCaseItem* itemp = nodep->itemsp(); itemp;
             itemp = VN_AS(itemp->nextp(), CaseItem)) {
            for (const AstNode* condp = itemp->condsp(); condp; condp = condp->nextp()) {
                if (condp->width() != nodep->exprp()->width()) return false;
            }
        }
        return true;
    }
    // Make a case statement compare the enable 'enp' of its expression; 'graphed' if in the
    // module being processed, whose graph saw the items' constants
    void compareCaseEnablesWith(AstCase* nodep, AstNodeExpr* enp, bool graphed) {
        AstNodeExpr* const exprp = nodep->exprp();
        for (AstCaseItem* itemp = nodep->itemsp(); itemp;
             itemp = VN_AS(itemp->nextp(), CaseItem)) {
            for (AstNodeExpr *condp = itemp->condsp(), *nextp; condp; condp = nextp) {
                nextp = VN_AS(condp->nextp(), NodeExpr);
                VNRelinker relinker;
                condp->unlinkFrBack(&relinker);
                relinker.relink(newCaseMatchp(nodep, exprp, enp, condp));
            }
        }
        // V3Assert compares the expression with each item, as '==' or '==?', constant first
        if (AstNode* const checksp = nodep->notParallelp()) {
            std::vector<AstNodeBiop*> cmpps;
            checksp->foreachAndNext([&](AstNodeBiop* cmpp) {
                if ((VN_IS(cmpp, Eq) || VN_IS(cmpp, EqWild))
                    && (cmpp->lhsp()->sameTree(exprp) || cmpp->rhsp()->sameTree(exprp))) {
                    cmpps.push_back(cmpp);
                }
            });
            for (AstNodeBiop* const cmpp : cmpps) {
                // The graph saw the items' constants here
                if (graphed) {
                    cmpp->foreach([&](AstConst* constp) { m_tgraph.didProcess(constp, true); });
                }
                AstNodeExpr* const condp
                    = cmpp->lhsp()->sameTree(exprp) ? cmpp->rhsp() : cmpp->lhsp();
                cmpp->replaceWith(newCaseMatchp(nodep, exprp, enp, condp->unlinkFrBack()));
                VL_DO_DANGLING(pushDeletep(cmpp), cmpp);
            }
        }
        VL_DO_DANGLING(pushDeletep(enp), enp);
        exprp->unlinkFrBack();
        nodep->exprp(new AstConst{exprp->fileline(), AstConst::BitTrue{}});
        VL_DO_DANGLING(pushDeletep(exprp), exprp);
    }

    void visit(AstCell* nodep) override {
        VL_RESTORER(m_cellp);
        VL_RESTORER(m_alhs);
        m_cellp = nodep;
        m_alhs = false;
        m_cellPinps.clear();
        for (AstPin* pinp = nodep->pinsp(); pinp; pinp = VN_AS(pinp->nextp(), Pin)) {
            if (pinp->modVarp()) m_cellPinps.emplace(pinp->modVarp(), pinp);
        }
        iterateChildren(nodep);
    }
    // The pin of m_cellp connecting portp, if any
    AstPin* cellPinp(const AstVar* portp) const {
        const auto it = m_cellPinps.find(portp);
        return it == m_cellPinps.end() ? nullptr : it->second;
    }

    // Default: Just iterate
    // A constant index of a dynamic, queue or associative array element drives nothing, so its
    // Z bits are left to V3Unknown, which reads such an index as invalid; likewise a constant
    // converted to the key of a wildcard associative array
    void visitDynElement(AstNode* nodep, AstNodeExpr* fromp, AstNodeExpr* indexp) {
        iterateAndNextNull(fromp);
        const AstCvtWildcardKey* const cvtp = VN_CAST(indexp, CvtWildcardKey);
        if (!VN_IS(cvtp ? cvtp->lhsp() : indexp, Const)) iterate(indexp);
        iterateAndNextNull(indexp->nextp());
        checkUnhandled(nodep);
    }
    void visit(AstAssocSel* nodep) override {
        visitDynElement(nodep, nodep->fromp(), nodep->bitp());
    }
    void visit(AstWildcardSel* nodep) override {
        visitDynElement(nodep, nodep->fromp(), nodep->bitp());
    }
    void visit(AstDynArraySel* nodep) override {
        visitDynElement(nodep, nodep->fromp(), nodep->bitp());
    }
    void visit(AstQueueSel* nodep) override {
        visitDynElement(nodep, nodep->fromp(), nodep->bitp());
    }
    void visit(AstCMethodHard* nodep) override {
        // Likewise a constant key of an associative array method
        if (nodep->method() != VCMethod::ASSOC_EXISTS
            && nodep->method() != VCMethod::ASSOC_ERASE) {
            iterateChildren(nodep);
            checkUnhandled(nodep);
            return;
        }
        visitDynElement(nodep, nodep->fromp(), nodep->pinsp());
    }
    void visit(AstNode* nodep) override {
        iterateChildren(nodep);
        checkUnhandled(nodep);
    }

    // Whether a variable may be 'z where read, before writes are considered: a net, an
    // interface tristate signal, or a variable marked AuxAstVar::zSource
    bool isMayZSource(AstVar* varp) {
        return (varp->user3p() && m_varAux(varp).zSource) || m_ifaceContribs.count(varp)
               || varp->isNet();
    }
    // Whether the own drivers of an unwired interface net may become contributions, before the
    // variables they read (queryps, needsMayZ) are known not to be 'z (TristateMayZVisitor)
    bool isOwnCandidate(AstVar* invarp, bool& needsMayZ, std::vector<AstVar*>& queryps) {
        const auto it = m_ifaceOwn.find(invarp);
        if (it == m_ifaceOwn.end()) return false;
        const IfaceOwn& own = it->second;
        if (own.driverps.empty() || own.otherDriver || invarp->isWiredNet()) return false;
        if (own.fixedContrib && hasWholeOwnDriver(own)) return false;
        bool reads = false;
        for (const AstNodeAssign* const assignp : own.driverps) {
            if (!VN_IS(assignp, AssignW)) {
                reads = true;
                continue;
            }
            if (VN_AS(assignp, AssignW)->rhsp()->exists([&](const AstNodeVarRef* refp) {
                    reads = true;
                    queryps.push_back(refp->varp());
                    return isMayZSource(refp->varp());
                })) {
                return false;
            }
        }
        needsMayZ = reads;
        return true;
    }
    // Whether the own drivers of a candidate (isOwnCandidate) read no variable written a value
    // that may be 'z
    bool isOwnContrib(const TristateMayZVisitor& mayZ, AstVar* invarp) {
        for (const AstNodeAssign* const assignp : m_ifaceOwn.at(invarp).driverps) {
            if (VN_IS(assignp, AssignW)) {
                if (assignp->rhsp()->exists([&](const AstNodeVarRef* refp) {
                        return mayZ.isWrittenMayZ(refp->varp());
                    })) {
                    return false;
                }
                continue;
            }
            // A procedural update: the variable, and, if external drivers made it tristate, its
            // contributions
            AstVar* const cvp = VN_AS(assignp->rhsp(), VarRef)->varp();
            if (mayZ.isWrittenMayZ(cvp)) return false;
            const auto it = m_ifaceContribs.find(cvp);
            if (it == m_ifaceContribs.end()) continue;
            for (const IfaceContribution& contrib : it->second) {
                if (mayZ.isWrittenMayZ(contrib.outVarp)) return false;
            }
        }
        return true;
    }
    // Whether an own driver writes the whole net. As in a module, where it already removed the
    // other own drivers of the whole net (removeAssignmentsNotStrongerThanNonTristate), it
    // disconnects the external contributions, which are not stronger.
    static bool hasWholeOwnDriver(const IfaceOwn& own) {
        return std::any_of(own.driverps.begin(), own.driverps.end(),
                           [](const AstNodeAssign* assignp) {
                               return VN_IS(assignp, AssignW) && !VN_IS(assignp->lhsp(), Sel);
                           });
    }
    // Make each own driver of an interface net a contribution, enabled for the bits it drives
    void addOwnContribs(AstNodeModule* ifaceModp, AstVar* invarp,
                        std::vector<IfaceContribution>& contribs) {
        FileLine* const fl = invarp->fileline();
        size_t n = contribs.size();  // Names after those of the external contributions
        const IfaceOwn& own = m_ifaceOwn.at(invarp);
        // Own drivers have the default strong strength
        if (hasWholeOwnDriver(own)) {
            contribs.erase(std::remove_if(contribs.begin(), contribs.end(),
                                          [](const IfaceContribution& contrib) {
                                              return contrib.strength <= VStrength::STRONG;
                                          }),
                           contribs.end());
        }
        for (AstNodeAssign* const assignp : own.driverps) {
            ++m_statIfaceOwnContribs;
            const string suffix = cvtToStr(n++);
            AstVar* const outVarp
                = new AstVar{fl, VVarType::MODULETEMP, invarp->name() + "__out" + suffix, invarp};
            outVarp->setDfgTriLowered();
            ifaceModp->addStmtsp(outVarp);
            AstVar* const enVarp
                = new AstVar{fl, VVarType::MODULETEMP, invarp->name() + "__en" + suffix,
                             VFlagBitPacked{}, invarp->width()};
            enVarp->setDfgTriLowered();
            ifaceModp->addStmtsp(enVarp);
            AstNodeExpr* enp;
            if (!VN_IS(assignp, AssignW)) {
                // A procedural update, enabled from when it is done, by the enable of the
                // variable if tristate lowering made it tristate
                AstVar* const cvp = VN_AS(assignp->rhsp(), VarRef)->varp();
                VN_AS(assignp->lhsp(), VarRef)->varp(outVarp);
                AstNodeExpr* enRhsp;
                if (m_ifaceContribs.count(cvp)) {
                    enRhsp
                        = new AstVarRef{fl, getCreateIfaceEnVarp(ifaceModp, cvp), VAccess::READ};
                } else {
                    enRhsp = newAllZerosOrOnes(invarp, true);
                }
                std::vector<ProceduralEnable> enables{
                    ProceduralEnable{new AstVarRef{fl, enVarp, VAccess::WRITE}, enRhsp}};
                mergeProceduralEnables(ifaceModp, assignp, enables,
                                       "__V" + invarp->name() + "Sample" + suffix);
                contribs.push_back({VStrength::STRONG, enVarp, outVarp});
                continue;
            }
            if (AstSel* const selp = VN_CAST(assignp->lhsp(), Sel)) {
                VN_AS(selp->fromp(), VarRef)->varp(outVarp);
                enp = newEnableDeposit(selp, newAllZerosOrOnes(selp, true));
            } else {
                VN_AS(assignp->lhsp(), VarRef)->varp(outVarp);
                enp = newAllZerosOrOnes(invarp, true);
            }
            if (m_ifaceGuard && passedGuardedZ(assignp->rhsp())) m_unknownEnps.emplace(enVarp);
            ifaceModp->addStmtsp(
                new AstAlways{new AstAssignW{fl, new AstVarRef{fl, enVarp, VAccess::WRITE}, enp}});
            contribs.push_back({VStrength::STRONG, enVarp, outVarp});
        }
    }

    // Enable of an interface tristate signal, as combining its contributions always made it.
    // getCreateEnVarp serves the module being processed, and adds the enable to the modports of
    // the signal's interface; this runs after all modules, for an enable only the interface uses.
    static AstVar* getCreateIfaceEnVarp(AstNodeModule* ifaceModp, AstVar* invarp) {
        if (!invarp->user1p()) {
            AstVar* const envarp = new AstVar{invarp->fileline(), VVarType::MODULETEMP,
                                              invarp->name() + "__en", invarp};
            envarp->setDfgTriLowered();
            ifaceModp->addStmtsp(envarp);
            invarp->user1p(envarp);
        }
        return VN_AS(invarp->user1p(), Var);
    }
    // The enable of an expression reading an interface variable through selects and extensions
    // (see ifaceCaseVarp), from the variable's enable 'envarp'
    AstNodeExpr* newIfaceEnp(AstNodeExpr* exprp, AstVar* envarp) {
        FileLine* const fl = exprp->fileline();
        if (AstSel* const selp = VN_CAST(exprp, Sel)) {
            return new AstSel{fl, newIfaceEnp(selp->fromp(), envarp),
                              selp->lsbp()->cloneTreePure(false), selp->widthConst()};
        }
        if (AstExtend* const extendp = VN_CAST(exprp, Extend)) {
            // The bits a zero extension adds are driven
            AstNodeExpr* const enp = newIfaceEnp(extendp->lhsp(), envarp);
            return new AstNot{fl, new AstExtend{fl, new AstNot{fl, enp}, extendp->width()}};
        }
        if (AstExtendS* const extendp = VN_CAST(exprp, ExtendS)) {
            return new AstExtendS{fl, newIfaceEnp(extendp->lhsp(), envarp), extendp->width()};
        }
        if (const AstVarXRef* const xrefp = VN_CAST(exprp, VarXRef)) {
            return newVarXRef(fl, envarp, xrefp->dotted(), VAccess::READ, xrefp->inlinedDots());
        }
        if (const AstMemberRef* const memberRefp = VN_CAST(exprp, MemberRef)) {
            if (m_ifaceGuard) envarp->isIfaceTristate(true);  // See keepIfaceEnables
            return new AstMemberRef{fl, memberRefp->fromp()->cloneTreePure(false), envarp};
        }
        return new AstVarRef{fl, envarp, VAccess::READ};
    }
    // Make the case equalities and case statements recorded in m_ifaceCaseVarps compare the
    // enables of the interface variables they read, now resolved from the contributions: only
    // where all of a variable's drivers are contributions, as kept own drivers or other drivers
    // are left out of its enable
    void compareIfaceCaseEnables() {
        lowerIfaceCases();
        for (const auto& pair : m_eventConds) {
            pair.first->condp(pair.second->condp()->cloneTreePure(false));
        }
        m_eventConds.clear();
    }
    void lowerIfaceCases() {
        if (m_ifaceCaseVarps.empty()) return;
        // In tree order, so the result does not depend on pointers; flagged, as a recorded node
        // may have been deleted and its address reused
        std::vector<AstNode*> nodeps;
        v3Global.rootp()->foreach([&](AstNode* nodep) {
            if ((nodep->user2() & U2_IFACE_CASE) && m_ifaceCaseVarps.count(nodep)) {
                nodeps.push_back(nodep);
            }
        });
        // An event's condition is compared before it is copied
        std::stable_partition(nodeps.begin(), nodeps.end(),
                              [](const AstNode* nodep) { return !VN_IS(nodep, SenItem); });
        for (AstNode* const nodep : nodeps) {
            AstVar* const varp = m_ifaceCaseVarps.at(nodep);
            if (AstSenItem* const itemp = VN_CAST(nodep, SenItem)) {
                AstVar* const enVarp
                    = forcesWriterEn(varp) ? m_varAux(varp).xrefWriterEnVarp : contribEnVarp(varp);
                if (!enVarp) {
                    reportUnformedUse(itemp->fileline(), varp);
                    continue;
                }
                enVarp->sensIfacep(VN_AS(findParentModule(varp), Iface));
                addEnableEvent(itemp, newIfaceEnp(itemp->sensp(), enVarp));
                continue;
            }
            if (AstNodeBiop* const cmpp = VN_CAST(nodep, NodeBiop)) {
                if (!VN_IS(cmpp->lhsp(), Const)) {
                    compareVifEnables(cmpp);
                    continue;
                }
            }
            const auto ownIt = m_ifaceOwn.find(varp);
            // A class may be recorded before the interface is graphed, so its pulls known
            if (!m_ifaceContribs.count(varp) || m_varAux(varp).pulled
                || (ownIt != m_ifaceOwn.end() && !ownIt->second.converted
                    && (!ownIt->second.driverps.empty() || ownIt->second.otherDriver))) {
                if (m_ifaceGuard && mayBeGuardedZ(varp) && !m_ifaceDrivenps.count(varp)) {
                    // Its only driver or force has its enable, or it is not known
                    AstCase* const casep = VN_CAST(nodep, Case);
                    AstNodeExpr* const valuep
                        = casep ? casep->exprp() : VN_AS(nodep, NodeBiop)->rhsp();
                    const bool vif = VN_IS(selectBasep(valuep), MemberRef);
                    AstVar* enVarp = nullptr;
                    if (!forcesWriterEn(varp)) {
                        enVarp = contribEnVarp(varp);
                    } else if (vif) {
                        enVarp = writerEnThroughVif(varp);
                    } else {
                        enVarp = m_varAux(varp).xrefWriterEnVarp;
                    }
                    if (!enVarp || (casep && !caseItemsMatchWidth(casep))) {
                        reportUnformedUse(nodep->fileline(), varp);
                        continue;
                    }
                    if (vif) enVarp->sensIfacep(VN_AS(findParentModule(varp), Iface));
                    AstNodeExpr* const enp = newIfaceEnp(valuep, enVarp);
                    noteComparedEnable(nodep, valuep, enp);
                    if (casep) {
                        V3Case::caseLint(casep);
                        compareCaseEnablesWith(casep, enp, false);
                    } else {
                        replaceIfaceCaseEq(VN_AS(nodep, NodeBiop), enp);
                    }
                    continue;
                }
                // A comparison with z read through a virtual interface compares a full enable,
                // as of a variable that is not tristate
                AstNodeBiop* const cmpp = VN_CAST(nodep, NodeBiop);
                if (cmpp && VN_AS(cmpp->lhsp(), Const)->num().hasZ()) {
                    replaceIfaceCaseEq(cmpp, newAllZerosOrOnes(cmpp->rhsp(), true));
                }
                continue;
            }
            AstNodeModule* const ifaceModp = findParentModule(varp);
            AstVar* const envarp = getCreateIfaceEnVarp(ifaceModp, varp);
            addEnModportVarRefs(ifaceModp, varp, envarp);
            // Read through a virtual interface, so kept and updated like the net it enables
            if (VN_IS(selectBasep(VN_IS(nodep, Case) ? VN_AS(nodep, Case)->exprp()
                                                     : VN_AS(nodep, NodeBiop)->rhsp()),
                      MemberRef)) {
                envarp->sensIfacep(VN_AS(ifaceModp, Iface));
            }
            if (AstCase* const casep = VN_CAST(nodep, Case)) {
                if (!caseItemsMatchWidth(casep)) continue;
                ++m_statIfaceCaseEnables;
                UINFO(9, "       case on interface tristate " << casep);
                V3Case::caseLint(casep);
                compareCaseEnablesWith(casep, newIfaceEnp(casep->exprp(), envarp), false);
                continue;
            }
            ++m_statIfaceCaseEnables;
            AstNodeBiop* const cmpp = VN_AS(nodep, NodeBiop);
            replaceIfaceCaseEq(cmpp, newIfaceEnp(cmpp->rhsp(), envarp));
        }
    }
    // Replace the case equality 'cmpp' of a constant with an expression whose enable is 'enp':
    // 3'b100 -> ((3'b111 == in__en) && (3'b100 == in)), as z matches only z, and
    // 3'b1z0 -> ((3'b101 == in__en) && (3'b1z0 === in))
    void replaceIfaceCaseEq(AstNodeBiop* cmpp, AstNodeExpr* enp) {
        FileLine* const fl = cmpp->fileline();
        AstConst* const constp = VN_AS(cmpp->lhsp()->unlinkFrBack(), Const);
        AstNodeExpr* const rhsp = cmpp->rhsp()->unlinkFrBack();
        AstNodeExpr* newp;
        if (constp->num().hasZ()) {
            AstConst* const enConstp = getNonZConstp(constp);
            V3Number num{constp, constp->width()};
            num.opAnd(constp->num(), enConstp->num());  // 01X->01X, Z->0
            newp = new AstLogAnd{fl, new AstEq{fl, enConstp, enp},
                                 new AstEqCase{fl, new AstConst{fl, num}, rhsp}};
            VL_DO_DANGLING(pushDeletep(constp), constp);
        } else {
            newp = new AstLogAnd{fl, new AstEq{fl, newAllZerosOrOnes(constp, true), enp},
                                 AstEq::newTyped(fl, constp, rhsp)};
        }
        if (VN_IS(cmpp, NeqCase)) newp = new AstLogNot{fl, newp};
        UINFO(9, "       interface newceq " << newp);
        cmpp->replaceWith(newp);
        VL_DO_DANGLING(pushDeletep(cmpp), cmpp);
    }
    void combineIfaceContribs() {
        // After all modules have been processed, combine per-module contributions
        // for each interface tristate signal or input port into final resolution logic.
        // Key is the canonical AstVar in the interface module (shared across instances).
        // A net a force overrides the drivers of may have only its interface's own, whose enable
        // is not formed yet
        std::vector<AstVar*> ownOverrideps;
        if (!m_ifaceOverrideps.empty()) {
            for (AstNode* modp = v3Global.rootp()->modulesp(); modp; modp = modp->nextp()) {
                for (AstNode* stmtp = VN_AS(modp, NodeModule)->stmtsp(); stmtp;
                     stmtp = stmtp->nextp()) {
                    AstVar* const varp = VN_CAST(stmtp, Var);
                    if (!varp || !m_ifaceOverrideps.count(varp) || !m_ifaceOwn.count(varp)) {
                        continue;
                    }
                    ownOverrideps.push_back(varp);
                    if (m_ifaceContribs.count(varp)) continue;
                    m_ifaceContribs[varp];
                    m_ifaceContribVarps.push_back(varp);
                }
            }
        }
        // External drivers made these nets tristate after their interfaces were processed: make
        // their own drivers contributions where possible. Candidates, and whether only
        // TristateMayZVisitor decides that.
        std::vector<std::pair<AstVar*, bool>> candidates;
        bool needsMayZ = false;
        std::vector<AstVar*> queryps;  // The variables whose may-'z decides them
        // The variables their procedural updates read, and whether tristate
        std::unordered_map<AstVar*, bool> clockvarps;
        for (AstVar* const invarp : m_ifaceContribVarps) {
            bool needs = false;
            if (!isOwnCandidate(invarp, needs, queryps)) continue;
            candidates.emplace_back(invarp, needs);
            needsMayZ |= needs;
            for (const AstNodeAssign* const assignp : m_ifaceOwn.at(invarp).driverps) {
                if (VN_IS(assignp, AssignW)) continue;
                AstVar* const cvp = VN_AS(assignp->rhsp(), VarRef)->varp();
                const auto it = m_ifaceContribs.find(cvp);
                clockvarps.emplace(cvp, it != m_ifaceContribs.end());
                queryps.push_back(cvp);
                if (it == m_ifaceContribs.end()) continue;
                for (const IfaceContribution& contrib : it->second) {
                    queryps.push_back(contrib.outVarp);
                }
            }
        }
        std::unique_ptr<const TristateMayZVisitor> mayZp;
        if (needsMayZ) {
            mayZp = std::make_unique<const TristateMayZVisitor>(
                v3Global.rootp(), [this](AstVar* varp) { return isMayZSource(varp); }, clockvarps,
                queryps);
        }
        for (const std::pair<AstVar*, bool>& candidate : candidates) {
            AstVar* const invarp = candidate.first;
            if (!candidate.second || isOwnContrib(*mayZp, invarp)) {
                m_ifaceOwn.at(invarp).converted = true;
                addOwnContribs(findParentModule(invarp), invarp, m_ifaceContribs.at(invarp));
            }
        }
        // Where that cannot be, a comparison cannot know whether the net is driven
        for (const AstVar* const varp : ownOverrideps) {
            const IfaceOwn& own = m_ifaceOwn.at(varp);
            if (own.converted || (own.driverps.empty() && !own.otherDriver)) continue;
            foreachEnable(varp, [&](const AstVar* enVarp) { m_unknownEnps.emplace(enVarp); });
        }
        // An input port resolves to a net, read instead of it in its module and across
        // hierarchy; the port, driven by its connection, is one more driver
        std::unordered_map<const AstVar*, AstVar*> portNets;
        for (AstVar* const invarp : m_ifaceContribVarps) {
            if (!m_varAux(invarp).portContrib) continue;
            AstVar* const netp = new AstVar{invarp->fileline(), VVarType::MODULETEMP,
                                            invarp->name() + "__VtriNet", invarp};
            netp->setDfgTriLowered();
            findParentModule(invarp)->addStmtsp(netp);
            portNets.emplace(invarp, netp);
        }
        if (!portNets.empty()) {
            v3Global.rootp()->foreach([&](AstNodeVarRef* refp) {
                if (!refp->access().isReadOnly()) return;
                const auto it = portNets.find(refp->varp());
                if (it == portNets.end()) return;
                refp->varp(it->second);
                if (AstVarXRef* const xrefp = VN_CAST(refp, VarXRef)) {
                    xrefp->name(it->second->name());
                }
            });
        }
        std::unordered_set<const AstVar*> warnedNetps;
        for (AstVar* const invarp : m_ifaceContribVarps) {
            std::vector<IfaceContribution>& contribs = m_ifaceContribs.at(invarp);
            AstNodeModule* const ifaceModp = findParentModule(invarp);
            UASSERT_OBJ(ifaceModp, invarp, "Interface tristate var has no parent module");
            FileLine* const fl = invarp->fileline();
            AstVar* netp = invarp;  // The resolved net
            if (m_varAux(invarp).portContrib) {
                netp = portNets.at(invarp);
                addPortConnection(ifaceModp, invarp, contribs);
            }

            UINFO(8, "  IFACE COMBINE " << contribs.size() << " contribs for " << invarp);
            // Resolve packed bits at the highest active rank (IEEE 1800-2023 28.12.1).
            // Same-rank OR retains the existing two-state contention approximation.
            std::array<std::vector<const IfaceContribution*>, VStrength::SUPPLY + 1> ranks;
            for (const IfaceContribution& contrib : contribs) {
                ranks[contrib.strength].push_back(&contrib);
            }
            // The pull of the net beats its weaker drivers (IEEE 1800-2023 28.12.1)
            const AstPull* const pullp = m_varAux(invarp).pullp;
            AstNodeExpr* orp = nullptr;
            AstVar* seenVarp = nullptr;
            for (int rank = VStrength::SUPPLY; rank >= VStrength::HIGHZ; --rank) {
                if (ranks[rank].empty() || (pullp && rank < VStrength::PULL)) continue;
                AstNodeExpr* rankDatap = nullptr;
                AstNodeExpr* rankEnp = nullptr;
                for (const IfaceContribution* const contribp : ranks[rank]) {
                    AstNodeExpr* const datap
                        = new AstAnd{fl, new AstVarRef{fl, contribp->outVarp, VAccess::READ},
                                     new AstVarRef{fl, contribp->enVarp, VAccess::READ}};
                    rankDatap = rankDatap ? new AstOr{fl, rankDatap, datap} : datap;
                    AstNodeExpr* const enp = new AstVarRef{fl, contribp->enVarp, VAccess::READ};
                    rankEnp = rankEnp ? new AstOr{fl, rankEnp, enp} : enp;
                }
                if (seenVarp) {
                    rankDatap = new AstAnd{
                        fl, rankDatap, new AstNot{fl, new AstVarRef{fl, seenVarp, VAccess::READ}}};
                    rankEnp = new AstOr{fl, rankEnp, new AstVarRef{fl, seenVarp, VAccess::READ}};
                }
                orp = orp ? new AstOr{fl, orp, rankDatap} : rankDatap;
                // Materialize the cumulative mask once; never clone a growing prefix tree.
                seenVarp = new AstVar{fl, VVarType::MODULETEMP,
                                      invarp->name() + "__VtriSeen" + cvtToStr(rank),
                                      VFlagBitPacked{}, invarp->width()};
                seenVarp->setDfgTriLowered();
                ifaceModp->addStmtsp(seenVarp);
                AstAssignW* const seenAssp
                    = new AstAssignW{fl, new AstVarRef{fl, seenVarp, VAccess::WRITE}, rankEnp};
                seenAssp->user2Or(U2_BOTH);
                ifaceModp->addStmtsp(new AstAlways{seenAssp});
            }
            AstNodeExpr* enp
                = seenVarp ? static_cast<AstNodeExpr*>(new AstVarRef{fl, seenVarp, VAccess::READ})
                           : newAllZerosOrOnes(invarp, false);

            AstVar* const envarp = getCreateIfaceEnVarp(ifaceModp, netp);

            // An inout port whose own drivers are strong drives its connection with them and
            // the contributions, the enabled contributions winning, and reads the net its
            // connection resolves to; a wired port's would resolve with its function
            AstVar* const outVarp = m_varAux(invarp).outVarp;
            const auto ownIt = m_ifaceOwn.find(invarp);
            if (outVarp && m_varAux(invarp).strongDrivers && !invarp->isWiredNet()
                && !m_varAux(invarp).wiredConnection
                && (ownIt == m_ifaceOwn.end() || !ownIt->second.pinContrib
                    || !m_varAux(invarp).unequalNet)) {
                mergePortContribs(outVarp, envarp, enp, orp);
                ++m_statIfacePortContribs;
                if (ownIt == m_ifaceOwn.end() || !ownIt->second.pinContrib) continue;
                for (AstVar* const netp : m_multiDriverNets[invarp]) {
                    if (!warnedNetps.emplace(netp).second) continue;
                    netp->v3warn(MULTIDRIVEN,
                                 "Signal " << netp->prettyNameQ()
                                           << " has more than one driver, which may conflict, "
                                              "some through port "
                                           << invarp->prettyNameQ() << " of an interface\n"
                                           << invarp->warnOther()
                                           << "... Location of interface port\n"
                                           << netp->warnContextPrimary() << '\n'
                                           << invarp->warnContextSecondary());
                }
                continue;
            }

            // Pull resolution
            const bool pull1 = pullp && pullp->direction() == 1;  // Else default is down

            // Not envarp, which the net delay delays
            AstNodeExpr* undrivenp = new AstNot{fl, enp->cloneTreePure(false)};
            undrivenp = new AstAnd{fl, undrivenp, newAllZerosOrOnes(invarp, pull1)};
            orp = orp ? new AstOr{fl, orp, undrivenp} : undrivenp;
            // The pull of a net drives its every bit, so a reader of the net sees it driven; not
            // of a port, which is resolved with its connection
            if (pullp && !invarp->isIO()) {
                VL_DO_DANGLING(enp->deleteTree(), enp);
                enp = newAllZerosOrOnes(invarp, true);
            }

            // Assign combined enable and final value to invarp
            addResolvedAssigns(ifaceModp, invarp, envarp, enp, netp, orp);
        }
        compareIfaceCaseEnables();
    }
    // Drive the connection of the inout port of outVarp with the contributions 'orp', zero where
    // not enabled ('enp'), else with the port's own drivers
    void mergePortContribs(AstVar* outVarp, AstVar* envarp, AstNodeExpr* enp, AstNodeExpr* orp) {
        FileLine* const fl = outVarp->fileline();
        AstAssignW* const outAssp = m_varAux(outVarp).resolvedAssignp;
        AstAssignW* const enAssp = m_varAux(envarp).resolvedAssignp;
        UASSERT_OBJ(outAssp, outVarp, "Inout port without the assignment of its drivers");
        UASSERT_OBJ(enAssp, envarp, "Inout port without the assignment of its enable");
        outAssp->rhsp(new AstOr{fl, orp,
                                new AstAnd{fl, outAssp->rhsp()->unlinkFrBack(),
                                           new AstNot{fl, enp->cloneTreePure(false)}}});
        enAssp->rhsp(new AstOr{fl, enp, enAssp->rhsp()->unlinkFrBack()});
    }
    // Whether a driver of value exprp drives all bits or none, by an enable which is no constant
    static bool isEnabledDriver(const AstNodeExpr* exprp) {
        const auto isAllZ = [](const AstNodeExpr* valuep) {
            // Branch coverage counts in the value
            if (const AstExprStmt* const stmtp = VN_CAST(valuep, ExprStmt))
                valuep = stmtp->resultp();
            const AstConst* const constp = VN_CAST(valuep, Const);
            return constp && constp->num().isAllZ();
        };
        if (const AstCond* const condp = VN_CAST(exprp, Cond)) {
            return isAllZ(condp->thenp()) != isAllZ(condp->elsep())
                   && !VN_IS(condp->condp(), Const);
        }
        const AstBufIf1* const bufp = VN_CAST(exprp, BufIf1);
        return bufp && !VN_IS(bufp->lhsp(), Const);
    }
    // The nets with more than one driver, over all modules they are connected through. Of the
    // drivers of an interface's net through instances of that in one module, those of the
    // instance with the most count.
    class DriverCounter final {
        // TYPES
        struct Driver final {
            const AstVar* portp;  // Port of an instance, or nullptr for an assignment or pull
            std::string instance;  // Interface instance of the net it is through, if any
            bool local;  // In the module declaring the net
        };
        // STATE
        std::unordered_map<const AstVar*, std::vector<Driver>> m_drivers;  // By net
        std::unordered_map<const AstVar*, std::vector<AstVar*>> m_outerps;  // Nets ports are on
        std::unordered_map<const AstVar*, size_t> m_counts;  // Results of count
        std::unordered_map<const AstNode*, std::string> m_instances;  // Of references through one
        std::unordered_set<const AstVar*> m_readps;  // Variables read

        // METHODS
        void addDrivers(const AstNode* nodep, const AstVar* portp) {
            nodep->foreach([&](const AstNodeVarRef* refp) {
                if (!refp->access().isWriteOrRW()) return;
                const auto it = m_instances.find(refp);
                m_drivers[refp->varp()].push_back(
                    {portp, it == m_instances.end() ? "" : it->second, VN_IS(refp, VarRef)});
            });
        }
        // The number of drivers of net varp in its module and below, and through interfaces
        size_t count(const AstVar* varp) {
            const auto pair = m_counts.emplace(varp, 0);
            if (!pair.second) return pair.first->second;
            size_t sum = 0;
            std::map<std::string, size_t> sums;  // Of each instance
            size_t most = 0;  // Of these
            const auto it = m_drivers.find(varp);
            if (it != m_drivers.end()) {
                for (const Driver& driver : it->second) {
                    const size_t drivers = !driver.portp
                                               ? 1
                                               : std::max<size_t>(count(driver.portp),
                                                                  driver.portp->isInout() ? 0 : 1);
                    if (driver.instance.empty()) {
                        sum += drivers;
                    } else {
                        most = std::max(most, sums[driver.instance] += drivers);
                    }
                }
            }
            return m_counts[varp] = sum + most;
        }

        // Whether net varp is driven in its module, or else assigned through a reference
        bool hasAssignment(const AstVar* varp, bool local) const {
            const auto it = m_drivers.find(varp);
            return it != m_drivers.end()
                   && std::any_of(it->second.begin(), it->second.end(), [&](const Driver& driver) {
                          return driver.local == local && (local || !driver.portp);
                      });
        }
        // Whether net varp, or a port on it, is read
        bool isRead(const AstVar* varp) const {
            std::unordered_set<const AstVar*> visited{varp};
            std::vector<const AstVar*> netps{varp};
            for (size_t i = 0; i < netps.size(); ++i) {
                if (m_readps.count(netps[i])) return true;
                const auto it = m_drivers.find(netps[i]);
                if (it == m_drivers.end()) continue;
                for (const Driver& driver : it->second) {
                    if (driver.portp && visited.emplace(driver.portp).second) {
                        netps.push_back(driver.portp);
                    }
                }
            }
            return false;
        }

    public:
        explicit DriverCounter(const TristateNodeIndex& nodes) {
            for (const AstNode* modp = v3Global.rootp()->modulesp(); modp; modp = modp->nextp()) {
                std::unordered_set<std::string> cells;
                modp->foreach([&](const AstCell* cellp) { cells.emplace(cellp->name()); });
                modp->foreach([&](const AstNodeVarRef* refp) {
                    if (refp->access().isReadOnly()) m_readps.emplace(refp->varp());
                    const AstVarXRef* const xrefp = VN_CAST(refp, VarXRef);
                    if (xrefp && cells.count(xrefp->dotted())) {
                        m_instances.emplace(xrefp, modp->name() + "." + xrefp->dotted());
                    }
                });
            }
            nodes.foreach(
                [this](const AstNodeAssign* assignp) { addDrivers(assignp->lhsp(), nullptr); });
            nodes.foreach([this](const AstPull* pullp) { addDrivers(pullp->lhsp(), nullptr); });
            nodes.foreach([this](const AstPin* pinp) {
                const AstVar* const portp = pinp->modVarp();
                if (!portp || !portp->isWritable() || !pinp->exprp()) return;
                addDrivers(pinp->exprp(), portp);
                pinp->exprp()->foreach(
                    [&](const AstNodeVarRef* refp) { m_outerps[portp].push_back(refp->varp()); });
            });
        }
        // The outermost nets port varp is on that have more than one driver, and which V3Dfg
        // warned of where the port was not resolved with them (see dfgAllowMultidriveTri). That
        // did not of a net not read. Where nothing in its interface drives the port, nor did it of
        // a wire of an interface, nor of a net of a tristate type, unless the port is on that
        // through another one, not driven by an assignment through a reference, and one is read.
        std::vector<AstVar*> findMultiDriverNets(AstVar* varp) {
            std::vector<AstVar*> multiDriverps;
            const bool local = hasAssignment(varp, true);
            struct Net final {
                AstVar* varp;
                size_t ports;  // Number of ports before it
                bool read;  // One of these is read
                bool assigned;  // The last of these is assigned through a reference
            };
            std::unordered_set<const AstVar*> visited{varp};
            std::vector<Net> nets{{varp, 0, false, false}};
            for (size_t i = 0; i < nets.size(); ++i) {
                const Net net = nets[i];
                const auto it = m_outerps.find(net.varp);
                if (it == m_outerps.end()) {
                    bool warned = local;
                    if (!warned && net.varp->varType() == VVarType::WIRE) {
                        warned = !VN_IS(findParentModule(net.varp), Iface);
                    } else if (!warned) {
                        warned = net.ports > 1 && net.read && !net.assigned;
                    }
                    if (warned && isRead(net.varp) && count(net.varp) > 1) {
                        multiDriverps.push_back(net.varp);
                    }
                    continue;
                }
                const bool read = net.read || m_readps.count(net.varp);
                // With several instances, which one is assigned isn't known
                const bool assigned = it->second.size() == 1 && hasAssignment(net.varp, false);
                for (AstVar* const outerp : it->second) {
                    if (visited.emplace(outerp).second) {
                        nets.push_back({outerp, net.ports + 1, read, assigned});
                    }
                }
            }
            return multiDriverps;
        }
    };
    // Mark the nets, over all modules they are connected through, which are wired, or have a pull,
    // or a driver of other than strong strength, or one not enabled as a whole. Drivers of these
    // can't be resolved as equals, or conflict, which MULTIDRIVEN might tell of.
    void markUnequalNets(const TristateNodeIndex& nodes) {
        // Only looked at for ports of interfaces connected to ports of modules writing them
        std::vector<AstVar*> portps;
        nodes.foreach([&](const AstPin* pinp) {
            if (!pinp->modVarp() || !pinp->modVarp()->isWritable() || !pinp->exprp()) return;
            pinp->exprp()->foreach([&](const AstVarXRef* refp) {
                if (refp->varp()->isIO()) portps.push_back(refp->varp());
            });
        });
        if (portps.empty()) return;
        // Warn of these, as V3Dfg does of the drivers of such a port where not resolved here, as
        // whether more than one is on at a time isn't known
        if (v3Global.opt.fDfg()) {
            DriverCounter counter{nodes};
            for (AstVar* const portp : portps) {
                std::vector<AstVar*>& multiDriverps = m_multiDriverNets[portp];
                if (multiDriverps.empty()) multiDriverps = counter.findMultiDriverNets(portp);
            }
        }
        std::vector<AstVar*> varps;  // Marked
        const auto mark = [&](AstVar* varp) {
            bool& marked = m_varAux(varp).unequalNet;
            if (!marked) varps.push_back(varp);
            marked = true;
        };
        nodes.foreach([&](AstNodeAssign* assignp) {
            bool equal = isEnabledDriver(assignp->rhsp());
            if (AstAssignW* const assignWp = VN_CAST(assignp, AssignW)) {
                if (AstStrengthSpec* const specp = assignWp->strengthSpecp()) {
                    equal &= specp->strength0() == VStrength::STRONG
                             && specp->strength1() == VStrength::STRONG;
                }
            }
            if (equal) return;
            assignp->lhsp()->foreach([&](const AstNodeVarRef* refp) {
                if (refp->access().isWriteOrRW()
                    && (refp->varp()->isNet() || refp->varp()->isIO())) {
                    mark(refp->varp());
                }
            });
        });
        nodes.foreach([&](const AstPull* pullp) {
            pullp->lhsp()->foreach([&](const AstNodeVarRef* refp) { mark(refp->varp()); });
        });
        std::unordered_map<const AstVar*, std::vector<AstVar*>> outerps;  // By port
        std::unordered_map<const AstVar*, std::vector<AstVar*>> innerps;  // Ports, by connection
        nodes.foreach([&](const AstPin* pinp) {
            AstVar* const portp = pinp->modVarp();
            if (!portp || !pinp->exprp()) return;
            if (portp->isWiredNet()) mark(portp);
            pinp->exprp()->foreach([&](const AstNodeVarRef* refp) {
                if (refp->varp()->isWiredNet()) mark(refp->varp());
                if (portp->isWritable()) outerps[portp].push_back(refp->varp());
                innerps[refp->varp()].push_back(portp);
            });
        });
        // To the outermost nets, then from these to all ports on them
        for (const auto* const mapp : {&outerps, &innerps}) {
            for (size_t i = 0; i < varps.size(); ++i) {
                const auto it = mapp->find(varps[i]);
                if (it == mapp->end()) continue;
                for (AstVar* const varp : it->second) mark(varp);
            }
        }
    }
    // An input port driven across hierarchy, driven by its connection, is a strong driver of
    // the net it resolves to, enabled where the connection's enable is, if it has one (see
    // m_zInputs)
    void addPortConnection(AstNodeModule* modp, AstVar* portp,
                           std::vector<IfaceContribution>& contribs) {
        FileLine* const fl = portp->fileline();
        AstVar* enVarp = VN_CAST(portp->user1p(), Var);
        if (!enVarp) {
            enVarp = new AstVar{fl, VVarType::MODULETEMP, portp->name() + "__VtriConn__en",
                                VFlagBitPacked{}, portp->width()};
            enVarp->setDfgTriLowered();
            modp->addStmtsp(enVarp);
            if (m_ifaceGuard && mayBeGuardedZ(portp)) m_unknownEnps.emplace(enVarp);
            AstAssignW* const enAssp = new AstAssignW{
                fl, new AstVarRef{fl, enVarp, VAccess::WRITE}, newAllZerosOrOnes(portp, true)};
            enAssp->user2Or(U2_BOTH);
            modp->addStmtsp(new AstAlways{enAssp});
        }
        contribs.push_back({VStrength::STRONG, enVarp, portp});
    }

public:
    // CONSTRUCTORS
    TristateVisitor(AstNetlist* netlistp, const V3TristateForcePorts& forcePorts) {
        m_tgraph.clearAndCheck();
        // Before the analyses, so these see what the aliased nets are mapped to
        prepareAliasesAll(netlistp);
        // Valid until the netlist is iterated: before that, only the __Vxen variables below are
        // added, and the analyses reading variables pass over those, as neither ports nor
        // initialized
        const TristateNodeIndex nodes{netlistp};
        markUnequalNets(nodes);
        // Resolve an enable in the variable's own module even when its first observer is
        // a case comparison in a module processed later. Do not make ordinary variables
        // tristate merely because they are compared with Z.
        netlistp->foreach([this](AstNodeBiop* const cmpp) {
            if (!VN_IS(cmpp, EqCase) && !VN_IS(cmpp, NeqCase)) return;
            const AstConst* const constp = VN_CAST(cmpp->lhsp(), Const);
            if (!constp) return;
            AstNodeExpr* basep = cmpp->rhsp();
            while (true) {
                if (AstSel* const selp = VN_CAST(basep, Sel)) {
                    basep = selp->fromp();
                } else if (AstExtend* const extendp = VN_CAST(basep, Extend)) {
                    basep = extendp->lhsp();
                } else {
                    break;
                }
            }
            if (const AstVarXRef* const refp = VN_CAST(basep, VarXRef)) {
                AstVar* const varp = refp->varp();
                if (!varp->isNet() && !varp->isIO() && constp->num().hasZ()) {
                    m_varAux(varp).hierReadEn = true;
                }
                // A port of another instance compares the enable of its connection
                if (varp->isIO()) m_varAux(varp).xrefRead = true;
                if (varp->isNet() && !varp->isIO()) m_varAux(varp).xrefNetCaseEn = true;
            }
        });
        // So does a case statement, see compareCaseEnables
        nodes.foreach([this](const AstCase* const casep) {
            if (casep->caseInside()) return;
            const AstNodeExpr* basep = casep->exprp();
            while (true) {
                if (const AstSel* const selp = VN_CAST(basep, Sel)) {
                    basep = selp->fromp();
                } else if (const AstExtend* const extendp = VN_CAST(basep, Extend)) {
                    basep = extendp->lhsp();
                } else if (const AstExtendS* const extendp = VN_CAST(basep, ExtendS)) {
                    basep = extendp->lhsp();
                } else {
                    break;
                }
            }
            if (const AstVarXRef* const refp = VN_CAST(basep, VarXRef)) {
                AstVar* const varp = refp->varp();
                if (!varp->isNet() && !varp->isIO()) m_varAux(varp).hierReadEn = true;
                if (varp->isIO()) m_varAux(varp).xrefRead = true;
                if (varp->isNet() && !varp->isIO()) m_varAux(varp).xrefNetCaseEn = true;
            }
        });
        // An inout port read through a hierarchical reference in a continuous assignment's value
        // carries the enable of its connection, see newDriverValueEnp
        // A net driven through a hierarchical reference has drivers in another module
        std::unordered_map<AstVar*, std::vector<const AstAssignW*>> xrefWholeWriters;
        std::unordered_map<const AstVar*, int> writerCounts;
        // Input ports an instance connects
        std::unordered_set<const AstVar*> connectedPortps;
        nodes.foreach([&](const AstPin* pinp) {
            if (pinp->exprp() && pinp->modVarp()) connectedPortps.emplace(pinp->modVarp());
        });
        nodes.foreach([&](const AstAssignW* assignp) {
            assignp->rhsp()->foreach([this](const AstVarXRef* xrefp) {
                if (xrefp->varp()->isInout()) m_varAux(xrefp->varp()).xrefRead = true;
            });
            // An input port that no instance connects and a continuous assignment of its module
            // writes whole, which V3Width so does not coerce to an inout, takes its value and
            // enable from that driver, as it has no connection
            assignp->lhsp()->foreach([&](const AstVarRef* refp) {
                if (refp->access().isWriteOrRW() && refp->varp()->isInput()
                    && !connectedPortps.count(refp->varp()) && !VN_IS(refp->backp(), Sel)
                    && !VN_IS(refp->backp(), NodeSel)) {
                    m_varAux(refp->varp()).drivenInside = true;
                }
            });
            assignp->lhsp()->foreach([&](const AstNodeVarRef* refp) {
                if (VN_IS(refp, VarXRef)) {
                    m_varAux(refp->varp()).xrefWritten = true;
                    // Whole-net writers only carry their enable, see visitXrefWriterEn
                    if (assignp->lhsp() == refp) xrefWholeWriters[refp->varp()].push_back(assignp);
                }
                ++writerCounts[refp->varp()];
            });
        });
        nodes.foreach([&](const AstPin* pinp) {
            if (!pinp->modVarp() || !pinp->modVarp()->isWritable() || !pinp->exprp()) return;
            pinp->exprp()->foreach(
                [&](const AstNodeVarRef* refp) { ++writerCounts[refp->varp()]; });
        });
        // Modules under an instance are processed before it, so first find the inputs its
        // connections make tristate
        nodes.foreach([&](const AstPin* pinp) {
            const AstVar* const varp = pinp->modVarp();
            const AstConst* const constp = VN_CAST(pinp->exprp(), Const);
            if (varp && varp->direction() == VDirection::INPUT
                && !varp->declDirection().isWritable() && constp && constp->num().hasZ()) {
                m_zInputs.emplace(varp);
            }
        });
        // So are the inputs driving a wired-AND net, which a z of the connection takes no part
        // in (IEEE 1800-2023 6.6.3), unlike a 0 (for a wired-OR net a z, read as 0, is the
        // same as no part)
        // Only of an instance, whose reads of the input take the enable of its connection
        nodes.foreach([&](const AstModule* modp) {
            if (modp->level() <= 2 || modp->hierBlock()) return;
            modp->foreach([&](const AstAssignW* assp) {
                const AstVarRef* const lhsp = VN_CAST(assp->lhsp(), VarRef);
                const AstVarRef* const rhsp = VN_CAST(assp->rhsp(), VarRef);
                if (!lhsp || !rhsp || !lhsp->varp()->isWiredNet() || lhsp->varp()->isWor()) {
                    return;
                }
                const AstVar* const varp = rhsp->varp();
                if (varp->direction() == VDirection::INPUT
                    && !varp->declDirection().isWritable()) {
                    m_zInputs.emplace(varp);
                    m_zInputWiredps.emplace(lhsp->varp());
                }
            });
        });
        // A z written across hierarchy to an interface net makes it tristate for every module
        // driving it, so record those nets before any module is processed; a module driving
        // the net with a plain assign may come before the one writing the z
        nodes.foreach([&](const AstNodeAssign* assp) {
            // A force is no driver: its value is paired with the read state by the force
            if (VN_IS(assp, AssignForce) || !zReachesValue(assp->rhsp())) return;
            assp->lhsp()->foreach([&](const AstVarXRef* xrefp) {
                if (!xrefp->access().isWriteOrRW()) return;
                AstVar* const varp = xrefp->varp();
                if (VN_IS(findParentModule(varp), Iface)) {
                    m_varAux(varp).ifaceTristate = true;
                } else if (varp->direction() == VDirection::INPUT && !varp->isForced()) {
                    // A forced input's drivers across hierarchy are its force domain's
                    m_varAux(varp).portContrib = true;
                }
            });
        });
        // Interface identity must be known while force RHS connections are classified.
        std::vector<AstNodeModule*> ifacesp;
        for (AstNode* const nodep : netlistp->modulespList()) {
            AstIface* const ifacep = VN_CAST(nodep, Iface);
            if (!ifacep) continue;
            ifacesp.push_back(ifacep);
            for (AstNode* const stmtp : ifacep->stmtspList()) {
                if (AstVar* const varp = VN_CAST(stmtp, Var)) {
                    m_varAux(varp).inIface = true;
                    if (isStrengthGroupNet(varp)) m_varAux(varp).ifaceTristate = true;
                }
            }
        }
        // The only driver of a net, through a hierarchical reference, also drives an enable
        // of the net, which reads of the net take (IEEE 1800-2023 10.3.2), see
        // visitXrefWriterEn; made now, as either module may be processed first
        std::vector<AstVar*> xenNetps;
        for (const auto& pair : xrefWholeWriters) {
            AstVar* const varp = pair.first;
            // Not of a net with a delay, nor one an interface resolves
            if (pair.second.size() != 1 || writerCounts[varp] != 1 || !varp->isNet()
                || varp->isIO() || varp->delayp() || pair.second.front()->timingControlp()
                || m_varAux(varp).ifaceTristate) {
                continue;
            }
            xenNetps.push_back(varp);
        }
        const auto makeWriterEns = [&]() {
            if (xenNetps.empty()) return;
            // Made in source order, not the hash order found
            std::stable_sort(xenNetps.begin(), xenNetps.end(),
                             [](const AstVar* ap, const AstVar* bp) {
                                 const int cmp = ap->fileline()->operatorCompare(*bp->fileline());
                                 return cmp != 0 ? cmp < 0 : ap->name() < bp->name();
                             });
            // Each module's variables, found once rather than walking up from each net
            std::unordered_map<const AstVar*, AstNodeModule*> ownersp;
            for (AstNode* modp = netlistp->modulesp(); modp; modp = modp->nextp()) {
                for (AstNode* stmtp = VN_AS(modp, NodeModule)->stmtsp(); stmtp;
                     stmtp = stmtp->nextp()) {
                    if (const AstVar* const varp = VN_CAST(stmtp, Var)) {
                        ownersp.emplace(varp, VN_AS(modp, NodeModule));
                    }
                }
            }
            for (AstVar* const varp : xenNetps) {
                const auto it = ownersp.find(varp);
                if (it == ownersp.end()) continue;
                AstVar* const enVarp = new AstVar{varp->fileline(), VVarType::MODULETEMP,
                                                  varp->name() + "__Vxen", varp};
                it->second->addStmtsp(enVarp);
                m_varAux(varp).xrefWriterEnVarp = enVarp;
            }
        };
        makeWriterEns();
        // Before any module is processed, give each forced port the enable of its connection,
        // so every reader finds it
        const bool haveForce = netlistp->exists([](const AstNode* nodep) {
            return VN_IS(nodep, AssignForce) || VN_IS(nodep, Release);
        });
        // What the support of a force of an interface's port applies to, as far as its other
        // connections are concerned
        V3TristateForcePorts scopedForcePorts;
        const V3TristateForcePorts* forcePortsp = &forcePorts;
        std::unordered_set<const AstVar*> relayScopeps;
        if (haveForce && forcePorts.ifaceForces) {
            for (const AstVar* const varp :
                 TristatePrepareForceVisitor::inlineIfaceInouts(netlistp)) {
                m_ifaceScopeSeedps.push_back(varp);
            }
            findIfaceInoutPins(netlistp);
            m_ifaceGuard = true;
            findZCapable(netlistp, nodes);
            addPartlyDriven(nodes);
            findIfaceScope(nodes);
            relayScopeps = m_ifaceScopeps;
            m_ifaceGuard = false;
            m_zCapableps.clear();
            m_ifaceScopeps.clear();
            m_ifaceScopeSeedps.clear();
            scopedForcePorts = forcePorts;
            forcePortsp = &scopedForcePorts;
            // Relays elsewhere are as without the support
            for (const AstVar* const portp : forcePorts.relayInoutps) {
                if (!relayScopeps.count(portp)) scopedForcePorts.inoutps.emplace(portp);
            }
            for (const IfaceInoutPin& pin : m_ifaceInoutPins) {
                const AstVar* const portp = pin.m_pinp->modVarp();
                const AstVarRef* const refp = VN_CAST(pin.m_pinp->exprp(), VarRef);
                if (!refp || !VN_IS(pin.m_modp, Iface) || relayScopeps.count(portp)) continue;
                scopedForcePorts.plainPins.erase(std::make_pair(portp, refp->varp()));
            }
            m_ifaceInoutPins.clear();
        }
        TristateForcedInputVisitor::Eligible eligible
            = haveForce ? TristateForcedInputVisitor::eligible(
                              netlistp, forcePortsp, forcePorts.ifaceForces, &relayScopeps)
                        : TristateForcedInputVisitor::Eligible{};
        // The connections marked forced before constant folding are marked again for the ports
        // eligible after it, and eligibility decided again with those marks, until they agree
        std::unordered_set<AstVar*> markedps = forcePorts.markedps;
        if (haveForce) {
            // Marks disable merges and clearing them enables merges again, so the two may keep
            // changing each other; then every port the marks disagree on keeps the mark the
            // check of force values made, and stays separate as it was then
            constexpr int ROUNDS = 4;
            int round = 0;
            for (; round < ROUNDS; ++round) {
                if (!TristatePrepareForceVisitor::remark(netlistp, eligible, markedps,
                                                         forcePorts.ifaceForces, &relayScopeps)) {
                    break;
                }
                eligible = TristateForcedInputVisitor::eligible(
                    netlistp, forcePortsp, forcePorts.ifaceForces, &relayScopeps);
            }
            if (round == ROUNDS) {
                UINFO(4, "Forced input ports: marks and eligibility disagree, keeping the marks"
                         " of their check");
                for (AstVar* const varp : forcePorts.markedps) varp->setForcedByCode();
                for (AstVar* const varp : markedps) {
                    if (!forcePorts.markedps.count(varp)) varp->clearForcedByCode();
                }
                eligible = TristateForcedInputVisitor::eligible(
                    netlistp, forcePortsp, forcePorts.ifaceForces, &relayScopeps);
            }
        }
        m_inoutPulledps = std::move(eligible.pulledps);
        m_remoteInoutps = std::move(eligible.remote.inoutps);
        m_sideBlockedps = std::move(eligible.remote.sideps);
        m_remoteInputps = std::move(eligible.remote.inputps);
        m_unresolvedWriterps = std::move(eligible.xrefWrittenps);
        m_unresolvedWriterps.insert(eligible.aliasps.begin(), eligible.aliasps.end());
        nodes.foreach([this, &eligible](AstAssignForce* forcep) {
            const AstNodeVarRef* const refp = forceTargetRefp(forcep->lhsp());
            if (!refp) return;
            // An eligible input forced to a variable read through a hierarchical reference takes
            // the resolved enable of that variable
            const AstVarXRef* const rhsXrefp = VN_CAST(forceRhsRefp(forcep->rhsp()), VarXRef);
            if (rhsXrefp && eligible.inputps.count(refp->varp())) {
                m_varAux(rhsXrefp->varp()).hierReadEn = true;
            }
            if (!VN_IS(forcep->rhsp(), Const)) m_varForcedps.emplace(refp->varp());
            if (!forceExprNeverZ(forcep->rhsp())) m_zForcedps.emplace(refp->varp());
        });
        findZCapable(netlistp, nodes);
        if (haveForce) {
            m_anyZForcedps = m_zForcedps;
            findNeverZArgs(nodes);
            findIfaceInouts(netlistp, nodes);
            for (AstVar* const varp : markedps) {
                if (m_ifaceDomainlessps.count(varp)) varp->clearForcedByCode();
            }
            findLiveForces(netlistp, nodes);
            rejectUnmodeledForcePorts(nodes);
            findFormedRemotes(nodes);
            if (!m_ifaceGuard) {
                // Supported before, so lowered as before
                m_ifaceInoutPins.clear();
                m_ifaceNamedps.clear();
                m_ifaceNamedNetps.clear();
                m_ifaceXrefZps.clear();
                m_forceStrengthSourceps.clear();
                m_neverZArgps.clear();
                m_neverZForceps.clear();
            } else {
                limitIfaceSupport(netlistp, nodes);
                findFormedRemotes(nodes, true);
                // So does the only driver in each instance of an interface, each in the module
                // that instantiates it
                xenNetps.clear();
                for (const auto& pair : xrefWholeWriters) {
                    AstVar* const varp = pair.first;
                    if (pair.second.size() > 1 && inIfaceScope(varp)
                        && writerCounts[varp] == static_cast<int>(pair.second.size())
                        && varp->isNet() && !varp->isIO() && !varp->delayp()
                        && !m_varAux(varp).ifaceTristate && !m_varAux(varp).xrefWriterEnVarp
                        && writtenOncePerInstance(varp, pair.second)) {
                        xenNetps.push_back(varp);
                    }
                }
                makeWriterEns();
            }
            reportUnmodeledForces();
        }
        std::unordered_set<const AstVar*> inputps;
        for (const AstVar* const varp : eligible.inputps) {
            if (varp->isForced()) inputps.emplace(varp);
        }
        for (AstNode* const nodep : netlistp->modulespList()) {
            if (!haveForce) continue;
            VL_RESTORER(m_modp);
            VL_RESTORER_CLEAR(m_modTempps);
            m_modp = VN_AS(nodep, NodeModule);
            for (AstNode* const stmtp : m_modp->stmtspList()) {
                if (AstVar* const varp = VN_CAST(stmtp, Var)) createResolvedEnVarp(varp, inputps);
            }
        }
        if (m_forcedIfacePorts) findIfaceForcedNets(nodes);
        if (haveForce) findIfaceFedNets(nodes);
        if (m_ifaceGuard) {
            rejectLostEnables(netlistp, nodes);
            readComparedEnables(netlistp);
        }
        // Seed read demand only for force targets that use the RHS drive state.
        std::vector<AstVar*> inputReadps;
        const std::unordered_set<const AstVar*>& aliasps = eligible.aliasps;
        for (AstNode* const nodep : netlistp->modulespList()) {
            if (!haveForce) continue;
            VL_RESTORER(m_modp);
            m_modp = VN_AS(nodep, NodeModule);
            m_modp->foreach(
                [this, &eligible, &aliasps, &inputReadps](const AstAssignForce* forcep) {
                    AstNodeVarRef* const targetp = forceTargetRefp(forcep->lhsp());
                    if (!targetp || !isForceOverrideNet(targetp->varp())) return;
                    const AstVarRef* const rhsRefp = VN_CAST(forcep->rhsp(), VarRef);
                    if (rhsRefp && rhsRefp->dtypep()->skipRefp()->isFourstate()
                        && eligible.rhsInputps.count(rhsRefp->varp())
                        && !hasUnresolvedWriter(targetp->varp())) {
                        inputReadps.push_back(rhsRefp->varp());
                    }
                    if (const AstNodeVarRef* const refp = forceRhsRefp(forcep->rhsp())) {
                        AstVar* const varp = refp->varp();
                        if (varp->isNet() && !varp->isIO() && !varp->isFuncLocalSticky()
                            && !varp->isForced() && !varp->isForceable() && !aliasps.count(varp)) {
                            m_varAux(varp).forceRhsReadEn = true;
                        }
                    }
                });
        }
        // Walk upstream once per demanded input, then create enable ports in declaration order.
        for (size_t index = 0; index < inputReadps.size(); ++index) {
            AstVar* const varp = inputReadps[index];
            if (m_varAux(varp).forceRhsReadEn) continue;
            m_varAux(varp).forceRhsReadEn = true;
            const auto it = eligible.rhsInputActualps.find(varp);
            if (it != eligible.rhsInputActualps.end()) {
                inputReadps.insert(inputReadps.end(), it->second.begin(), it->second.end());
            }
        }
        for (AstNode* const nodep : netlistp->modulespList()) {
            VL_RESTORER(m_modp);
            VL_RESTORER_CLEAR(m_modTempps);
            m_modp = VN_AS(nodep, NodeModule);
            for (AstNode* const stmtp : m_modp->stmtspList()) {
                AstVar* const varp = VN_CAST(stmtp, Var);
                if (varp && varp->isInput() && m_varAux(varp).forceRhsReadEn) {
                    getCreateEnVarp(varp, false, m_modp);
                }
            }
        }
        // Process interfaces first, in reverse declaration order, before their external drivers.
        for (auto it = ifacesp.rbegin(); it != ifacesp.rend(); ++it) iterate(*it);
        m_processedIfaces = true;
        // Then the rest in the historical order; interfaces are skipped (already done).
        iterateChildrenBackwardsConst(netlistp);
        if (!m_allAliasedVars.empty()) TristateAliasXRefCheckVisitor{m_allAliasedVars, netlistp};

        for (const auto& pair : m_forcedPullMasks) {
            const AuxAstVar& aux = m_varAux(pair.first);
            if (aux.pullp) pair.second->num().setAllBits1();
            for (const auto& pull : aux.bitPulls) pair.second->num().setBit(pull.first, 1);
        }
        pairForceEnables();
        findUnpairedForces(netlistp);
        // Combine interface tristate contributions after all modules processed
        combineIfaceContribs();
        rejectOutsideForces();
        rejectUndrivenEnables(netlistp);
        if (m_ifaceGuard) {
            keepIfaceEnables(netlistp);
            keepDrivenEnables(netlistp);
        }
#ifdef VL_LEAK_CHECKS
        // It's a bit chaotic up there
        std::vector<AstNode*> unusedRootps;
        netlistp->foreach([&](AstNode* nodep) {
            AstNode* const enp = nodep->user1p();
            if (!enp) return;
            if (enp->backp()) return;
            unusedRootps.emplace_back(enp);
        });
        for (AstNode* const nodep : unusedRootps) VL_DO_DANGLING(nodep->deleteTree(), nodep);
#endif
    }
    ~TristateVisitor() override {
        UASSERT(m_renPins.empty(), "__ren pin left without its enable");
        V3Stats::addStat("Tristate, Tristate resolved nets", m_statTriSigs);
        V3Stats::addStat("Tristate, Interface path statements scanned", m_statPathScans);
        V3Stats::addStat("Tristate, Interface instance writes found", m_statIfaceTargets);
        V3Stats::addStat("Tristate, Interface port pins scanned", m_statPinsScanned);
        V3Stats::addStat("Tristate, Interface slot probes", m_statSlotProbes);
        V3Stats::addStat("Tristate, Assignments of tristate variables", m_statValueAssigns);
        V3Stats::addStat("Tristate, Read enables through net drivers", m_statDrivenNetEns);
        V3Stats::addStat("Tristate, Forced ports with connection enables", m_statFormedPorts);
        V3Stats::addStat("Tristate, Forwarded output enables", m_statForwardedEns);
        V3Stats::addStat("Tristate, Variable module searches", m_statModuleSearches);
        V3Stats::addStat("Tristate, Nets read by assignments resolved", m_statValueNetReads);
        V3Stats::addStat("Tristate, External interface rank pairs", m_statIfacePairs);
        V3Stats::addStat("Tristate, Interface slots combining instances of a module",
                         m_statIfaceWriterSlots);
        V3Stats::addStat("Tristate, Interface own drivers as contributions",
                         m_statIfaceOwnContribs);
        V3Stats::addStat("Tristate, Interface inout ports driven through references",
                         m_statIfacePortContribs);
        V3Stats::addStat("Tristate, Interface enables compared", m_statIfaceCaseEnables);
        V3Stats::addStat("Tristate, Select drivers sharing variables", m_statSharedDrivers);
        V3Stats::addStat("Tristate, Force domain pins", m_statForceDomainPins);
        V3Stats::addStat("Tristate, INOUT read enable pins", m_statReadEnPins);
    }
};

//######################################################################
// Connect forced inout ports of interfaces left open to a net

// With a force of an inout port of an interface, report the drivers not resolved by strength on
// what is joined to inout ports of interfaces. As what drives those joined into one port is
// resolved as one driver of what is further out, those are there any with a strength other than
// strong, and pulls. On a net too, those of high impedance for one value, and gates passing on the
// strength of a net, which are lowered as drivers of both values, and strong ones.
static void rejectJoinedStrengths(AstNetlist* netlistp) {
    std::unordered_map<const AstVar*, std::vector<const AstVar*>> joinedps;  // Both ways
    const auto join = [&](const AstVar* ap, const AstVar* bp) {
        joinedps[ap].push_back(bp);
        joinedps[bp].push_back(ap);
    };
    std::unordered_set<const AstVar*> throughps;  // Nets joined into a port by an alias
    std::unordered_set<const AstVar*> weakps;  // Nets maybe with a weaker driver than strong
    const auto addWeak = [&](const AstNode* lhsp) {
        lhsp->foreach([&](const AstNodeVarRef* refp) { weakps.emplace(refp->varp()); });
    };
    const auto isWeak = [](AstStrengthSpec* specp) {
        return specp
               && (specp->strength0() != VStrength::STRONG
                   || specp->strength1() != VStrength::STRONG);
    };
    std::vector<const AstVar*> ifacePortps;
    netlistp->foreach([&](AstNode* nodep) {
        if (const AstAlias* const aliasp = VN_CAST(nodep, Alias)) {
            const AstVar* firstp = nullptr;
            aliasp->foreach([&](const AstNodeVarRef* refp) {
                throughps.emplace(refp->varp());
                if (firstp) join(firstp, refp->varp());
                firstp = refp->varp();
            });
            addWeak(aliasp);
        } else if (const AstCell* const cellp = VN_CAST(nodep, Cell)) {
            for (const AstPin* pinp = cellp->pinsp(); pinp; pinp = VN_AS(pinp->nextp(), Pin)) {
                const AstVar* const portp = pinp->modVarp();
                if (!portp || !pinp->exprp() || !portp->declDirection().isWritable()) continue;
                pinp->exprp()->foreach(
                    [&](const AstNodeVarRef* refp) { join(portp, refp->varp()); });
                addWeak(pinp->exprp());
                if (VN_IS(cellp->modp(), Iface)) ifacePortps.push_back(portp);
            }
        } else if (const AstPull* const pullp = VN_CAST(nodep, Pull)) {
            addWeak(pullp->lhsp());
        } else if (AstAssignW* const assignp = VN_CAST(nodep, AssignW)) {
            if (isWeak(assignp->strengthSpecp())
                || assignp->rhsp()->exists([](const AstBufIf1*) { return true; })) {
                addWeak(assignp->lhsp());
            }
        }
    });
    // What is joined to an inout port of an interface, and with 'nets' also through nets
    const auto reach = [&](bool nets) {
        const auto through
            = [&](const AstVar* varp) { return nets || varp->isIO() || throughps.count(varp); };
        std::unordered_set<const AstVar*> reachedps;
        std::vector<const AstVar*> pendingps;
        for (const AstVar* const portp : ifacePortps) {
            const std::vector<const AstVar*>& toRef = joinedps[portp];
            if (std::any_of(toRef.begin(), toRef.end(), through)) pendingps.push_back(portp);
        }
        while (!pendingps.empty()) {
            const AstVar* const varp = pendingps.back();
            pendingps.pop_back();
            if (!reachedps.emplace(varp).second) continue;
            for (const AstVar* const joinp : joinedps[varp]) {
                if (through(joinp)) pendingps.push_back(joinp);
            }
        }
        return reachedps;
    };
    const std::unordered_set<const AstVar*> portReachedps = reach(false);
    const std::unordered_set<const AstVar*> netReachedps = reach(true);
    const auto report = [](const std::unordered_set<const AstVar*>& reachedps,
                           const AstNode* nodep, const AstNode* lhsp, const char* whatp) {
        lhsp->foreach([&](const AstNodeVarRef* refp) {
            if (!reachedps.count(refp->varp())) return;
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: Force of an interface inout port, with "
                                             << whatp << " " << refp->varp()->prettyNameQ()
                                             << ", joined to inout ports of interfaces.");
        });
    };
    netlistp->foreach([&](AstNode* nodep) {
        if (const AstPull* const pullp = VN_CAST(nodep, Pull)) {
            report(portReachedps, pullp, pullp->lhsp(), "a pull of");
            return;
        }
        AstAssignW* const assignp = VN_CAST(nodep, AssignW);
        if (!assignp) return;
        AstStrengthSpec* const specp = assignp->strengthSpecp();
        if (isWeak(specp)) {
            const bool highz
                = specp->strength0() == VStrength::HIGHZ || specp->strength1() == VStrength::HIGHZ;
            report(highz ? netReachedps : portReachedps, assignp, assignp->lhsp(),
                   "a driver strength on");
            return;
        }
        // An nmos, pmos or cmos passes the strength of its input on, and is lowered as a bufif
        const bool passes = assignp->rhsp()->exists([&](const AstBufIf1* gatep) {
            return gatep->rhsp()->exists([&](const AstNodeVarRef* refp) {
                const AstVar* const varp = refp->varp();
                return varp->isIO() || weakps.count(varp)
                       || (varp->isNet() && !varp->varType().isWireNet()
                           && varp->varType() != VVarType::TRIWIRE);
            });
        });
        if (passes) {
            report(netReachedps, assignp, assignp->lhsp(),
                   "a gate that may pass a strength on to");
        }
    });
}

// A force of an inout port of an interface forces the net it connects, also from a port of an
// interface inside it that it relays to, and through the ports of the modules around it. A port
// left open is such a net itself (IEEE 1800-2023 23.3.3.2), so connect it to one, as an instance
// connected to a net is. An input port connected to a value is a net assigned that value (IEEE
// 1800-2023 23.3.3.2), so connect it to one that is. Only if a force or release names the port or
// one it relays to.
static void joinForcedPorts(AstNetlist* netlistp,
                            const std::unordered_set<const AstVar*>& inlineNamedps) {
    // Whether a port may be one net with what it connects
    const auto isPortNet = [](const AstVar* varp) {
        return varp->isIO() && !varp->isFuncLocalSticky() && forceIsNet(varp)
               && (varp->varType().isPort() || varp->varType().isWireNet()
                   || varp->varType() == VVarType::TRIWIRE)
               && varp->dtypep()->skipRefp()->isIntegralOrPacked() && !varp->isSigPublic()
               && !varp->isForceable() && !varp->delayp();
    };
    struct Conn final {
        AstCell* cellp;  // The instance
        AstNodeModule* modp;  // Its parent
    };
    std::vector<Conn> conns;
    std::unordered_set<const AstVar*> ifacePortps;  // Inout nets of interfaces
    // Each port, with the ports it is joined to: outer ones it connects, and inout ports of
    // interfaces connected to it
    std::unordered_map<AstVar*, std::vector<AstVar*>> joinsp;
    std::unordered_set<const AstVar*> relayps;  // Those connecting an interface inside
    for (AstNode* nodep = netlistp->modulesp(); nodep; nodep = nodep->nextp()) {
        AstNodeModule* const modp = VN_AS(nodep, NodeModule);
        const bool isIface = VN_IS(modp, Iface);
        modp->foreach([&](AstCell* cellp) {
            const bool ofIface = VN_IS(cellp->modp(), Iface);
            conns.push_back({cellp, modp});
            for (AstNode* stmtp = cellp->modp()->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
                AstVar* const portp = VN_CAST(stmtp, Var);
                if (ofIface && portp && portp->declDirection() == VDirection::INOUT
                    && isPortNet(portp)) {
                    ifacePortps.emplace(portp);
                }
            }
            if (!isIface && modp->level() <= DESIGN_TOP_LEVEL) return;
            for (AstPin* pinp = cellp->pinsp(); pinp; pinp = VN_AS(pinp->nextp(), Pin)) {
                AstVar* const portp = pinp->modVarp();
                const AstVarRef* const refp = VN_CAST(pinp->exprp(), VarRef);
                AstVar* const outerp = refp ? refp->varp() : nullptr;
                if (!portp || !outerp || !isPortNet(portp) || !isPortNet(outerp)
                    || !outerp->dtypep()->skipRefp()->sameTree(portp->dtypep()->skipRefp())) {
                    continue;
                }
                joinsp[portp].push_back(outerp);
                if (ofIface && portp->declDirection() == VDirection::INOUT) {
                    joinsp[outerp].push_back(portp);
                    if (isIface) relayps.emplace(outerp);
                }
            }
        });
    }
    if (ifacePortps.empty()) return;
    rejectJoinedStrengths(netlistp);
    std::vector<AstVar*> pendingps;
    std::unordered_set<const AstVar*> reachedps;
    const auto reach = [&](AstVar* varp) {
        if (reachedps.emplace(varp).second) pendingps.push_back(varp);
    };
    for (const Conn& conn : conns) {
        for (AstNode* stmtp = conn.cellp->modp()->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            AstVar* const varp = VN_CAST(stmtp, Var);
            if (varp && ifacePortps.count(varp) && inlineNamedps.count(varp)) reach(varp);
        }
    }
    std::unordered_set<const AstVar*> inputps;  // Those that were input ports
    while (!pendingps.empty()) {
        AstVar* const varp = pendingps.back();
        pendingps.pop_back();
        if (varp->declDirection() == VDirection::INPUT) inputps.emplace(varp);
        varp->declDirection(VDirection::INOUT);
        varp->direction(VDirection::INOUT);
        varp->isForceRelay(true);
        for (AstVar* const joinp : joinsp[varp]) reach(joinp);
    }
    for (const Conn& conn : conns) {
        AstCell* const cellp = conn.cellp;
        const bool ofIface = VN_IS(cellp->modp(), Iface);
        std::unordered_map<const AstVar*, AstPin*> pinps;
        for (AstPin* pinp = cellp->pinsp(); pinp; pinp = VN_AS(pinp->nextp(), Pin)) {
            if (pinp->modVarp()) pinps.emplace(pinp->modVarp(), pinp);
        }
        for (AstNode* stmtp = cellp->modp()->stmtsp(); stmtp; stmtp = stmtp->nextp()) {
            AstVar* const portp = VN_CAST(stmtp, Var);
            if (!portp || !reachedps.count(portp)) continue;
            const auto it = pinps.find(portp);
            AstPin* pinp = it == pinps.end() ? nullptr : it->second;
            AstNodeExpr* const exprp = pinp ? VN_CAST(pinp->exprp(), NodeExpr) : nullptr;
            if (exprp) {
                AstVarRef* const refp = VN_CAST(exprp, VarRef);
                if (refp && refp->varp()->isNetOrNetPort()) {
                    refp->access(VAccess::WRITE);
                    refp->varp()->icoMaybeWritten(true);
                    continue;
                }
                if (!inputps.count(portp)) continue;
            }
            // A net of an interface is not joined to a port of an interface inside it, which
            // is supported left open without that, but reported if it relays
            if (!exprp && ofIface && VN_IS(conn.modp, Iface) && !relayps.count(portp)) continue;
            FileLine* const flp = pinp ? pinp->fileline() : cellp->fileline();
            AstVar* const netp
                = new AstVar{flp, VVarType::WIRE,
                             "__Vopen__" + cellp->name() + "__" + portp->name(), portp->dtypep()};
            conn.modp->addStmtsp(netp);
            if (exprp) {
                conn.modp->addStmtsp(new AstAlways{new AstAssignW{
                    flp, new AstVarRef{flp, netp, VAccess::WRITE}, exprp->unlinkFrBack()}});
            }
            AstVarRef* const refp = new AstVarRef{flp, netp, VAccess::WRITE};
            if (pinp) {
                pinp->exprp(refp);
            } else {
                pinp = new AstPin{flp, 0, portp->name(), refp};
                pinp->modVarp(portp);
                cellp->addPinsp(pinp);
            }
        }
    }
}

//######################################################################
// Tristate class functions

void V3Tristate::prepareForcePorts(AstNetlist* nodep, V3TristateForcePorts& forcePorts) {
    // Without a forced port, no port is kept off force domains
    forcePorts = V3TristateForcePorts{};
    if (!nodep->exists([](const AstVar* varp) {
            return varp->isIO() && varp->isForced() && !varp->isForceable()
                   && !varp->isFuncLocalSticky();
        })) {
        return;
    }
    const std::unordered_set<const AstVar*> ifaceNamedps
        = TristatePrepareForceVisitor::inlineIfaceInouts(nodep);
    const bool ifaceForces = !ifaceNamedps.empty();
    if (ifaceForces) joinForcedPorts(nodep, ifaceNamedps);
    TristatePrepareForceVisitor::apply(nodep, forcePorts, ifaceForces);
}

void V3Tristate::tristateAll(AstNetlist* nodep, const V3TristateForcePorts& forcePorts) {
    UINFO(2, __FUNCTION__ << ":");
    { TristateVisitor{nodep, forcePorts}; }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("tristate", 0, dumpTreeEitherLevel() >= 3);
}
