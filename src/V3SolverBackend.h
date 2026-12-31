// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Interface between randomize() lowering and constraint solvers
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
// V3Randomize is split into a solver-neutral front end (V3Randomize.cpp) and
// a constraint solver back-end. See V3SolverBackend.cpp for the contract
// between them.
//
//*************************************************************************

#ifndef VERILATOR_V3SOLVERBACKEND_H_
#define VERILATOR_V3SOLVERBACKEND_H_

#include "config_build.h"
#include "verilatedos.h"

#include "V3Ast.h"

#include <functional>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

class V3UniqueNames;
class VMemberMap;

//######################################################################
// Definitions shared by the randomize front end and the back-ends

// Separates the levels of the name of a global constraint flattened into a class
static constexpr const char* GLOBAL_CONSTRAINT_SEPARATOR = "__DT__";
// Name of the method randomizing the variables the solver does not
static constexpr const char* BASIC_RANDOMIZE_FUNC_NAME = "__VBasicRand";

// ######################################################################
// Stores info about a variable's rand_mode state/a constraint's constraint_mode state

union RandomizeMode final {
    // MEMBERS
    struct {
        bool usesMode : 1;  // Variable/constraint uses rand_mode/constraint_mode
        uint32_t index : 31;  // Index of var/constraint in rand_mode/constraint_mode vector
    };
    uint64_t asUQuad;  // Representation as int to be stored in nodep->user*
};

// A constraint made by cloning the constraint of an object, or of the objects of an array
struct ClonedConstraint final {
    AstNodeExpr* objp;  // The object, or object array, it was cloned for
    AstConstraint* origp;  // The constraint it was cloned from
    // Whether its reads through non-rand class handles are compared with every object that
    // may hold what they read, as the object was coupled for them (see coupleStateReads in
    // V3Randomize), not only with those of the class's own rand class handles
    bool allHolders;
};
using ClonedConstraints = std::map<const AstConstraint*, ClonedConstraint>;

// The per-element rand_mode() state of arrays, created on first use
class ElemRandModes final {
    // MEMBERS
    const std::unordered_set<AstVar*>& m_arrays;  // Arrays with per-element rand_mode()
    std::unordered_map<const AstVar*, AstVar*> m_modeVars;  // Array -> its element modes
    AstAssocArrayDType* m_dtypep = nullptr;  // Type of the element modes

public:
    // CONSTRUCTORS
    explicit ElemRandModes(const std::unordered_set<AstVar*>& arrays)
        : m_arrays{arrays} {}
    // METHODS
    // Whether no array has per-element rand_mode()
    bool empty() const { return m_arrays.empty(); }
    // Whether arrVarp has per-element rand_mode()
    bool hasModes(AstVar* arrVarp) const { return m_arrays.count(arrVarp); }
    // Get or create the per-element rand_mode state of an array, nullptr if it has none
    AstVar* modeVarp(AstVar* arrVarp) VL_MT_DISABLED;
};

// The rand_mode/constraint_mode state arrays created by the front end
class RandModeVars final {
    // MEMBERS
    // The static constraint_mode array holding the mode of each static constraint with one, of
    // the class declaring it, also for a clone of such a constraint
    std::unordered_map<const AstConstraint*, AstVar*> m_staticConstraintModeOf;
    // Static rand_mode array per root class
    std::unordered_map<AstClass*, AstVar*> m_staticRandModeVars;

public:
    // METHODS
    void addStaticConstraintMode(const AstConstraint* constrp, AstVar* varp) {
        m_staticConstraintModeOf.emplace(constrp, varp);
    }
    void addStaticRandModeVar(AstClass* classp, AstVar* varp) {
        m_staticRandModeVars.emplace(classp, varp);
    }
    // Static constraint_mode array of the class declaring static constraint constrp
    AstVar* staticConstraintModeVarp(const AstConstraint* constrp) const VL_MT_DISABLED;
    // Static rand_mode array of classp, or of its nearest base class with one
    AstVar* staticRandModeVarp(AstClass* classp) const VL_MT_DISABLED;
    // Per-instance constraint_mode array (AstClass::user4p) of classp or its nearest base
    static AstVar* constraintModeVarp(AstClass* classp) VL_MT_DISABLED;
    // Per-instance rand_mode array (__Vrandmode, AstNodeModule::user2p) of classp or its
    // nearest base. user2p is only set on the root class where __Vrandmode was created.
    static AstVar* randModeVarp(AstNodeModule* classp) VL_MT_DISABLED;
    // Guard stmtp by the mode bit, if the variable/constraint uses one
    static AstNodeStmt* wrapIfMode(const RandomizeMode mode, AstVar* modeVarp,
                                   AstNodeStmt* stmtp) VL_MT_DISABLED;
    // Read of the mode at index of the static constraint_mode array modeVarp: on while the
    // array is empty, before a setter sizes it, as every constraint is on until set off
    // (IEEE 1800-2023 18.9)
    static AstNodeExpr* newStaticModeReadp(FileLine* fl, AstVar* modeVarp,
                                           uint32_t index) VL_MT_DISABLED;
};

//######################################################################
// Helpers shared by the randomize front end and the back-ends

class RandDispatch;

class RandomizeUtil final {
public:
    // Look through unpacked array dimensions to the element type
    static AstNodeDType* arrayElementDTypep(AstNodeDType* dtypep) VL_MT_DISABLED;
    // Offset of the element at declared index idxp of array arrDtp, as selects and the solver
    // use
    static AstNodeExpr* newElemOffsetp(FileLine* fl, const AstNodeDType* arrDtp,
                                       AstNodeExpr* idxp) VL_MT_DISABLED;
    // Element of array arrp at declared index idxVarp
    static AstNodeExpr* newIdxSelp(FileLine* fl, AstNodeExpr* arrp,
                                   AstVar* idxVarp) VL_MT_DISABLED;
    // Element of array arrp at the declared indices idxVarps, one for each dimension
    static AstNodeExpr* newElemSelp(FileLine* fl, AstNodeExpr* arrp,
                                    const std::vector<AstVar*>& idxVarps) VL_MT_DISABLED;
    // Whether varp is an unpacked array of class handles
    static bool isClassHandleArray(const AstVar* varp) VL_MT_DISABLED;
    // The most rand class handles of a class whose objects a constraint read through a
    // non-rand class handle is compared with, each comparison adding code to every such read:
    // a class rarely holds more than a few objects of one class read so
    static constexpr size_t RAND_HOLDERS_MAX = 8;
    // The declared class of handlep, if it reads a non-rand class handle variable
    static const AstClass* nonRandHandleClassp(const AstNodeExpr* handlep) VL_MT_DISABLED;
    // The rand class handle variable handlep reads, else nullptr
    static AstVar* randHandleVarp(const AstNodeExpr* handlep) VL_MT_DISABLED;
    // Return whether a value of dtypep holds class handles.
    static bool holdsClassHandles(const AstNodeDType* dtypep) VL_MT_DISABLED;
    // Return whether the variable and every member and struct member that exprp, a chain of
    // selects, selects through are rand, so the object it selects is randomized
    // (IEEE 1800-2023 18.4).
    static bool isRandPath(const AstNodeExpr* exprp) VL_MT_DISABLED;
    // Whether nodep reads a rand integral member of at most VL_QUADSIZE bits through a class
    // handle reached through a non-rand class handle, so of an object the randomize() may
    // randomize through rand class handles (IEEE 1800-2023 18.5.8), read by that object; only
    // through class members, or elements of arrays of them at indices of class members and
    // constants, as another path is read once, under the null guards of the read
    static bool isObjectRead(const AstMemberRef* nodep) VL_MT_DISABLED;
    // Whether nodep reads, as isObjectRead() but not integral or wider than VL_QUADSIZE bits, a
    // member not read by its object, so warned of where its object is randomized (UNSATCONSTR)
    static bool isSkippedObjectRead(const AstMemberRef* nodep) VL_MT_DISABLED;
    // Whether any constraint of the netlist, also of a randomize() with, makes an
    // isObjectRead() or isSkippedObjectRead() read
    static bool readsByObject(AstNetlist* nodep) VL_MT_DISABLED;
    // Whether the constraint items itemsp, and those after it, make an isObjectRead() or
    // isSkippedObjectRead() read
    static bool readsByObject(const AstNode* itemsp) VL_MT_DISABLED;
    // Return the class handle in an unpacked struct that exprp, a chain of member selects,
    // reads through, as 's.o' of 's.o.v', if rand struct member selects reach it from a rand
    // member of the object randomized, and its class neither holds rand class handles nor has
    // a dispatching descendant (RandDispatch::hasDispatchingDescendant). Its object is then
    // solved with that object (IEEE 1800-2023 18.5.8). Otherwise return nullptr.
    static const AstStructSel* solvedStructHandlep(const AstNodeExpr* exprp,
                                                   const RandDispatch& dispatch) VL_MT_DISABLED;
    // The rand class handles, outermost first, through which an object holds another, which
    // its randomize() then solves with it (IEEE 1800-2023 18.5.8); none for the object itself
    using HolderPath = std::vector<AstVar*>;
    // The most handles on a HolderPath, and the most handles holderPaths() visits beyond the
    // class's own
    static constexpr size_t RAND_HOLDER_DEPTH = 4;
    static constexpr size_t RAND_HOLDER_VISITS = 256;
    // The objects an object of classp holds that may be those a non-rand class handle of
    // class readClassp holds: the paths through rand class handles (not arrays of them) of at
    // most RAND_HOLDER_DEPTH handles, not through an object of a class twice, to an object of
    // readClassp or of a class extending it, the shorter first, then in declaration order,
    // the object itself, if classp is or extends readClassp, after those of one handle. The
    // first RAND_HOLDERS_MAX of them, with every handle globally constrained if
    // requireGlobal; candidatesr counts the paths of one handle found. With readClassp
    // nullptr, all the paths to objects of any class, not the object itself. With ownHandles,
    // only the paths of one handle.
    static std::vector<HolderPath> holderPaths(AstClass* classp, const AstClass* readClassp,
                                               bool requireGlobal, size_t& candidatesr,
                                               bool ownHandles = false) VL_MT_DISABLED;
    // Return the random index select into a non-random array that exprp reads through
    static AstNodeExpr*
    randIndexSelp(AstNodeExpr* exprp,
                  bool (*isRandIndexp)(const AstNodeExpr* indexp)) VL_MT_DISABLED;
    // Return the random index select into a random array that exprp reads through
    static AstNodeExpr* randArrayIndexSelp(
        AstNodeExpr* exprp,
        const std::function<bool(const AstNodeExpr* indexp)>& isRandIndexp) VL_MT_DISABLED;
    // Whether the array element at indexp has rand_mode off, given the array's modesp
    static AstNodeExpr* newElemModeOffp(AstNodeExpr* modesp, AstNodeExpr* indexp) VL_MT_DISABLED;
    // Read reference to member varp of objp, or of 'this' if objp is nullptr
    static AstNodeExpr* newMemberRefp(FileLine* fl, AstNodeExpr* objp,
                                      AstVar* varp) VL_MT_DISABLED;
};

//######################################################################
// Lowering of the randomize sites of one V3Randomize pass, created by
// V3SolverBackend::newLowering()

// The rand class handles whose objects' constraints are those of the object's class, as a
// class derived from the handle's declares constraints (IEEE 1800-2023 18.5.2), so are solved
// at runtime by the object (see V3SolverSmt), not cloned from the handle's class
class RandDispatch final {
public:
    // Of a class whose own solve solves the objects of some of its rand class handles, as its
    // constraints read them, those handles, and those of its rand class handles whose objects
    // are randomized each by its own randomize() that may reach an object one of them does, or
    // that another of them does: when an object is reached twice, the latter are solved in its
    // own solve too (IEEE 1800-2023 18.4), see findJointSolves
    struct OwnJoin final {
        std::vector<AstVar*> globalps;  // Of the objects its constraints read
        std::vector<AstVar*> memberps;  // Of the objects solved in its solve when shared
    };

private:
    // Classes with a descendant declaring constraints or rand class handles, including those
    // that cannot be merged.
    std::unordered_set<const AstClass*> m_hasDispatchingDescendantps;
    // Classes with a derived class declaring constraints or rand class handles
    std::unordered_set<const AstClass*> m_dispatchps;
    // Classes whose objects reach objects of them through rand class handles (see
    // findSelfReaching)
    std::unordered_set<const AstClass*> m_selfReachingps;
    // Classes whose objects may reach objects of them, also through objects of derived classes
    std::unordered_set<const AstClass*> m_reachingps;
    // Of each of those, its cycle: the classes of a cycle have the same number
    std::unordered_map<const AstClass*, uint32_t> m_cycleps;
    // Merged classes whose merges are keyed (see keysMerges)
    std::unordered_set<const AstClass*> m_keyedps;
    // Classes reaching a class whose objects cannot be merged, by merging (see unmergedWhy):
    // that class, and why
    std::unordered_map<const AstClass*, std::pair<const AstClass*, const char*>> m_unmergedps;
    // Classes whose objects may be merged by their own class: those and their derived
    // classes, and the classes of their rand class handles, and so on
    std::unordered_set<const AstClass*> m_mergedps;
    // The directly derived classes of each class
    std::unordered_map<const AstClass*, std::vector<const AstClass*>> m_derivedps;
    std::vector<const AstClass*> m_pending;  // Merged classes whose relations to merge
    // Classes solving the objects of their arrays of class handles of dispatching classes, and
    // the arrays: the objects are merged, not solved by clones (see V3SolverSmt)
    mutable std::set<std::pair<const AstClass*, const AstVar*>> m_elemMergeps;
    // Of each class, the arrays of class handles of member objects whose objects its solve
    // merges so too, each by the path of rand class handles to it from a member of the class,
    // ending with the array, in the order made
    mutable std::unordered_map<const AstClass*, std::vector<std::vector<AstVar*>>>
        m_pathElemMergeps;
    // The same, to find whether made
    mutable std::set<std::pair<const AstClass*, std::vector<AstVar*>>> m_pathElemMergeSet;
    // Of each class, the rand class handles whose objects it randomizes each by its own
    // randomize() and that may reach one object along two of them, see findJointSolves
    std::unordered_map<const AstClass*, std::vector<AstVar*>> m_jointps;
    // The classes of the objects such handles reach that declare or inherit constraints, or
    // have a derived class that does, merged by their own class into one solve
    std::unordered_set<const AstClass*> m_jointMergedps;
    // The classes of the objects such handles reach, whose objects are walked to find one
    // reached twice, then to merge them, randomizing their basic members once
    std::unordered_set<const AstClass*> m_jointReachps;
    // Of each class, those of such handles that may reach an object its own solve solves too,
    // see findJointSolves
    std::unordered_map<const AstClass*, OwnJoin> m_ownJoinps;

    // METHODS
    // The predicates of findJointSolves, see there
    struct JointFind final {
        // The classes an object of a class may reach, see reachedClasses
        std::function<const std::unordered_set<const AstClass*>&(const AstClass*)> reachOf;
        std::function<bool(const AstClass*)> joinable;  // Objects can be solved in one solve
        std::function<bool(const AstClass*)> constrained;  // Declares or inherits constraints
    };
    // Find the OwnJoin of classp, if any, of its rand class handles candidateps whose objects
    // it randomizes each by its own randomize(), reachCounts counting those reaching each class
    void findOwnJoin(AstClass* classp, const std::vector<AstVar*>& candidateps,
                     const std::unordered_map<const AstClass*, size_t>& reachCounts,
                     const JointFind& find) VL_MT_DISABLED;
    // The classes an object of classp may reach through rand class handles, with its own
    std::unordered_set<const AstClass*>
    reachedClasses(const AstClass* classp) const VL_MT_DISABLED;
    // classp and the classes derived from it
    void addDerived(const AstClass* classp,
                    std::unordered_set<const AstClass*>& classesr) const VL_MT_DISABLED;
    static bool declaresDispatch(const AstClass* classp) VL_MT_DISABLED;
    // The classes of the rand class handles of each class, declared or inherited, each once
    using HandleClassMap = std::unordered_map<const AstClass*, std::vector<const AstClass*>>;
    HandleClassMap m_handleClassps;  // While constructing
    static const std::vector<const AstClass*>&
    handleClasses(const AstClass* classp, HandleClassMap& handleClassps) VL_MT_DISABLED;
    // Fill m_selfReachingps and m_reachingps from the rand class handles of classps
    void findSelfReaching(const std::vector<const AstClass*>& classps,
                          const HandleClassMap& handleClassps) VL_MT_DISABLED;
    // Why objects of classp cannot be merged into a solve, or nullptr if they can
    static const char* unmergeableWhy(const AstClass* classp) VL_MT_DISABLED;
    static bool isMergeable(const AstClass* classp) VL_MT_DISABLED {
        return !unmergeableWhy(classp);
    }
    // Fill m_keyedps from the merged classes
    void findKeyed() VL_MT_DISABLED;
    static void addDispatchBases(const AstClass* classp,
                                 std::unordered_set<const AstClass*>& basesr) VL_MT_DISABLED;
    std::unordered_set<const AstClass*>
    mergedClosure(const std::unordered_set<const AstClass*>& dispatchps) VL_MT_DISABLED;
    void addMerged(const AstClass* classp) VL_MT_DISABLED;
    void mergePending() VL_MT_DISABLED;

public:
    explicit RandDispatch(AstNetlist* netlistp) VL_MT_DISABLED;
    // Merge the objects of the rand class handles of classps too, each where it and the
    // classes merged with it can be merged; return the classes so made to dispatch
    std::vector<const AstClass*>
    addDispatch(const std::vector<const AstClass*>& classps) VL_MT_DISABLED;
    // The number of the cycle of rand class handles of classp, also through objects of
    // derived classes, the same for all its classes, or 0 if none
    uint32_t cycleOf(const AstClass* classp) const {
        const auto it = m_cycleps.find(classp);
        return it == m_cycleps.end() ? 0 : it->second;
    }
    // Whether objects of classp may be merged by their own class (has __Vnested_merge)
    bool isMerged(const AstClass* classp) const { return m_mergedps.count(classp); }
    // Whether the object of a rand class handle of handleClassp, held by an object of
    // holderClassp, is merged by its own class, rather than solved by clones of the
    // constraints of handleClassp: if objects of a derived class declare constraints, or if
    // the holder's object is merged, as its handles' constraints are not cloned into it
    bool mergesHandle(const AstClass* holderClassp, const AstClass* handleClassp) const {
        return m_dispatchps.count(handleClassp) || m_mergedps.count(holderClassp);
    }
    // Whether objects of classp may be of a derived class declaring constraints, so dispatch
    bool dispatches(const AstClass* classp) const { return m_dispatchps.count(classp); }
    // Return whether a descendant of classp declares constraints or rand class handles, whether
    // or not the objects of classp dispatch.
    bool hasDispatchingDescendant(const AstClass* classp) const {
        return m_hasDispatchingDescendantps.count(classp);
    }
    // Make the solve of holderClassp merge each object of its array arrVarp of class handles
    void mergeElements(const AstClass* holderClassp, const AstVar* arrVarp) const {
        m_elemMergeps.emplace(holderClassp, arrVarp);
    }
    // Whether the solve of holderClassp merges the objects of its array arrVarp
    bool mergesElements(const AstClass* holderClassp, const AstVar* arrVarp) const {
        return m_elemMergeps.count({holderClassp, arrVarp});
    }
    // Make the solve of holderClassp merge each object of the array of class handles of a
    // member object at the end of pathps, the rand class handles to it from a member of
    // holderClassp
    void mergePathElements(const AstClass* holderClassp,
                           const std::vector<AstVar*>& pathps) const {
        if (m_pathElemMergeSet.emplace(holderClassp, pathps).second) {
            m_pathElemMergeps[holderClassp].push_back(pathps);
        }
    }
    // The paths to the arrays of member objects whose objects the solve of holderClassp
    // merges (see mergePathElements)
    const std::vector<std::vector<AstVar*>>&
    pathElementMerges(const AstClass* holderClassp) const {
        static const std::vector<std::vector<AstVar*>> s_none;
        const auto it = m_pathElemMergeps.find(holderClassp);
        return it == m_pathElemMergeps.end() ? s_none : it->second;
    }
    // Class of a rand class handle member, else nullptr
    static AstClass* randHandleClassp(const AstVar* varp) VL_MT_DISABLED;
    // Whether objects of classp reach objects of classp through rand class handles
    bool reachesItself(const AstClass* classp) const { return m_selfReachingps.count(classp); }
    // Whether the merge of an object of classp is keyed, so the objects it reaches are merged
    // under keys in reach order (see VlRandomizer::nested_into), as it may be as deep as the
    // objects are many: of a merged class whose objects may reach objects of it, also through
    // objects of derived classes, or a class that such a dispatching class merges
    bool keysMerges(const AstClass* classp) const { return m_keyedps.count(classp); }
    // Why objects classp reaches cannot be merged into a solve by their own class, as a phrase
    // ending a message, or empty if they can
    std::string unmergedWhy(const AstClass* classp) const VL_MT_DISABLED;
    // The paths of rand class handles, from classp through the handles of unmerged objects, to
    // the handles of merged objects, which classp's randomizer merges
    std::vector<std::vector<AstVar*>> mergedPaths(AstClass* classp) const VL_MT_DISABLED;
    // Find the classes randomizing objects of rand class handles each by its own randomize(),
    // as no constraint of theirs reads them (IEEE 1800-2023 18.5.8), where two such handles
    // may reach one object: as the objects are solved together (18.4), a call reaching one
    // twice solves them, and all the objects they reach, in one solve. Once the handles are
    // marked globally constrained.
    void findJointSolves(AstNetlist* netlistp) VL_MT_DISABLED;
    // The handles of classp solved in one solve when they reach an object twice, else nullptr
    const std::vector<AstVar*>* jointMembers(const AstClass* classp) const {
        const auto it = m_jointps.find(classp);
        return it == m_jointps.end() ? nullptr : &it->second;
    }
    // The handles of classp solved in its own solve when they reach an object it solves, or
    // one another does, else nullptr
    const OwnJoin* ownJoin(const AstClass* classp) const {
        const auto it = m_ownJoinps.find(classp);
        return it == m_ownJoinps.end() ? nullptr : &it->second;
    }
    // Whether objects of classp are merged into such a solve, so have __Vnested_merge
    bool jointMerges(const AstClass* classp) const { return m_jointMergedps.count(classp); }
    // Whether objects of classp are reached by such handles, so have __VreachObjs and
    // __VjointObjs
    bool jointReaches(const AstClass* classp) const { return m_jointReachps.count(classp); }
};

// The tasks registering the variables of objects with their randomizers, which new() ran before:
// the first randomize() of an object runs them, once, so a randomize() before the end of new(),
// as from new() or an initializer of a property, solves with them (IEEE 1800-2023 18.6, 8.20).
// See V3Randomize's addRandSetupGuards.
class RandSetupTasks final {
    VMemberMap& m_memberMap;  // Member names cached for fast lookup
    std::vector<std::pair<AstClass*, AstTask*>> m_taskps;  // Per class, in the order made
    std::unordered_map<const AstClass*, AstTask*> m_taskOf;  // As m_taskps
    // The variables of an object that each task registers, or the setup of a constraint
    std::unordered_map<const AstNodeFTask*, std::unordered_set<const AstVar*>> m_registeredps;

public:
    explicit RandSetupTasks(VMemberMap& memberMap)
        : m_memberMap{memberMap} {}
    // The task of classp, made if needed. Each class's registers the variables it declares.
    AstTask* getCreate(AstClass* classp);
    AstTask* find(const AstClass* classp) const {
        const auto it = m_taskOf.find(classp);
        return it == m_taskOf.end() ? nullptr : it->second;
    }
    const std::vector<std::pair<AstClass*, AstTask*>>& all() const { return m_taskps; }
    void addRegistered(const AstNodeFTask* taskp, const AstVar* varp) {
        m_registeredps[taskp].insert(varp);
    }
    // Add the variables of an object that taskp registers to varps
    void getRegistered(const AstNodeFTask* taskp, std::unordered_set<const AstVar*>& varps) const {
        const auto it = m_registeredps.find(taskp);
        if (it != m_registeredps.end()) varps.insert(it->second.begin(), it->second.end());
    }
};

class V3SolverLowering VL_NOT_FINAL {
protected:
    // MEMBERS, shared with the front end for one V3Randomize pass
    VMemberMap& m_memberMap;  // Member names cached for fast lookup
    V3UniqueNames& m_uniqueNames;  // Unique names of temporaries, and of blocks holding them
    const RandModeVars& m_modeVars;  // rand_mode/constraint_mode state arrays
    ElemRandModes& m_elemModes;  // Per-element rand_mode() state
    const ClonedConstraints& m_cloneObjps;  // Constraints cloned from objects
    const RandDispatch& m_dispatch;  // Rand class handles whose objects' constraints dispatch
    VNDeleter& m_deleter;  // Deferred deletion of nodes removed by the back-end

public:
    // Directly derived classes of each class
    using DerivedClassMap = std::unordered_map<const AstClass*, std::vector<AstClass*>>;

protected:
    // Variables the constraints read, before their lowering (see
    // V3Randomize::constraintReadVars), which a back-end sets
    std::unordered_set<const AstVar*> m_constraintReadps;
    DerivedClassMap m_derivedClassps;  // Directly derived classes, see addFailureRestore
    bool m_derivedBuilt = false;  // m_derivedClassps is built
    std::unordered_set<const AstClass*> m_savedClasses;  // Classes copying their variables
    std::vector<AstClass*> m_restoreClassps;  // Classes of addFailureRestore, in call order
    std::unordered_set<const AstVar*> m_savedStateVarps;  // See addSavedState
    RandSetupTasks m_randSetups;  // Tasks registering objects' variables with randomizers
    // Methods of a class that read its randomizer's registrations when another object calls
    // them, apart from a randomize(): its merge into the solve of a holder (__Vnested_merge)
    std::vector<std::pair<AstClass*, AstNodeFTask*>> m_registrationReaderps;
    // Per class, the function registering the variables of a copy of an object instead
    std::vector<std::pair<AstClass*, AstFunc*>> m_updateRandVarsFuncps;
    // The randomize() calls of objects by the walks of objects holding them, see noteWalkCall
    std::vector<std::pair<AstClass*, AstNodeStmt*>> m_walkCalls;
    std::unordered_set<const AstClass*> m_walkedClasses;  // Classes leaving post phases

    // CONSTRUCTORS
    V3SolverLowering(VMemberMap& memberMap, V3UniqueNames& uniqueNames,
                     const RandModeVars& modeVars, ElemRandModes& elemModes,
                     const ClonedConstraints& cloneObjps, const RandDispatch& dispatch,
                     VNDeleter& deleter)
        : m_memberMap{memberMap}
        , m_uniqueNames{uniqueNames}
        , m_modeVars{modeVars}
        , m_elemModes{elemModes}
        , m_cloneObjps{cloneObjps}
        , m_dispatch{dispatch}
        , m_deleter{deleter}
        , m_randSetups{memberMap} {}

    // METHODS
    void pushDeletep(AstNode* nodep) { m_deleter.pushDeletep(nodep); }

public:
    virtual ~V3SolverLowering() = default;

    const std::unordered_set<const AstVar*>& constraintReadps() const {
        return m_constraintReadps;
    }
    AstTask* getCreateRandSetupTask(AstClass* classp) { return m_randSetups.getCreate(classp); }
    AstTask* randSetupTaskp(const AstClass* classp) const { return m_randSetups.find(classp); }
    const RandSetupTasks& randSetups() const { return m_randSetups; }
    const std::vector<std::pair<AstClass*, AstNodeFTask*>>& registrationReaders() const {
        return m_registrationReaderps;
    }
    const std::vector<std::pair<AstClass*, AstFunc*>>& updateRandVarsFuncs() const {
        return m_updateRandVarsFuncps;
    }

    // Copy the random variables of the object of funcp, of classp or a derived class, also
    // those of the objects of its rand class handles, which a failed randomize() leaves
    // unchanged (IEEE 1800-2023 18.6.3), adding the call copying them to funcp now, and return
    // the statement, run after the solves, assigning them back if funcp failed, or discarding
    // the copies otherwise
    AstNodeStmt* addFailureRestore(AstFunc* funcp, AstClass* classp);
    // Copy also varp, a member of a class holding state of its randomization, as the cycle of a
    // randc variable, which a failed randomize() leaves unchanged too
    void addSavedState(const AstVar* varp) { m_savedStateVarps.emplace(varp); }
    // Build the methods the statements of addFailureRestore call, once every class is lowered,
    // so they also copy the state addSavedState registered
    void buildFailureRestores();
    // The post-randomize phase of the class randomize() of classp, run if it succeeded by the
    // statements of postIfp: of an object whose variables a call randomizing an object holding it
    // copied, called by the walk of that call, as the local originVarp of the randomize() notes,
    // it is left to that call, whose post-randomize phase reaches the object once all copies are
    // discarded, so runs it only if it succeeded (IEEE 1800-2023 18.6.3); call after
    // buildFailureRestores
    void deferNestedPost(AstClass* classp, AstIf* postIfp, AstVar* originVarp);
    // Note markp, VlRandomizeCall::memberCall() before a randomize() call of an object of
    // classp, or a derived class, by the walk of an object holding it, which the phases of that
    // object reach too
    void noteWalkCall(AstClass* classp, AstNodeStmt* markp) {
        m_walkCalls.emplace_back(classp, markp);
    }
    // Make the calls noteWalkCall noted, of the classes deferNestedPost left post phases of,
    // set VlRandomizeCall::Origin::MEMBER_WALK; call after deferNestedPost for all classes
    void markWalkCalls();

private:
    void addDerivedClass(AstClass* classp);

public:
    // Per class. prepareClass() is called before any class is lowered, for each
    // class that has constraint blocks, declared or inherited.
    virtual void prepareClass(AstClass* classp) = 0;
    // Called when the front end starts lowering classp, and again when it
    // resumes classp after lowering another class (that of a rand member)
    virtual void startClass(AstClass* classp) = 0;
    // Called, as the front end walks the class, for each method call in a
    // constraint block of modp, e.g. to rewrite '.size()' in place
    virtual void lowerConstraintMethod(AstNodeModule* modp, AstConstraint* constrp,
                                       AstCMethodHard* nodep)
        = 0;

    // Per site
    // Class randomize(): add the solver setup to randomizep, and return the
    // solver result (also when the class has no constraints). If keepSolution, basic
    // randomization does not change the solved values, nor a failure of it the variables.
    virtual AstNodeExpr* lowerClassRandomize(AstClass* classp, AstFunc* randomizep,
                                             AstVar* randModeVarp, bool keepSolution)
        = 0;
    // The variables of an object of classp that its solve sets, once classp is lowered
    virtual std::unordered_set<const AstVar*> solvedVars(AstClass* classp) = 0;
    // Class randomize(): add statements that must follow the solver result,
    // after the front end has emitted the assignment that evaluates it
    virtual void addAfterClassSolve(AstClass* classp, AstFunc* randomizep) = 0;
    // Class randomize(), or randomize() with {...}, randomizep, once lowered: merge the objects
    // the statements newMergesp(genp) merge into the randomizer genp of classp, if condp, after
    // the setup of its constraints, before its solve, its variables taking the names of the
    // variables merged of the same storage; unless the setup may run again (a solve of array
    // sizes, or rounds of the calls of the constraints' functions): then return false,
    // deleting condp
    virtual bool addSetupMerges(AstClass* classp, AstFunc* randomizep, AstNodeExpr* condp,
                                const std::function<AstNodeStmt*(AstVar*)>& newMergesp)
        = 0;
    // The randomizer of classp solving the objects of its rand class handles in one solve (see
    // RandDispatch::findJointSolves), with the statements beginning the solve, before the
    // objects are merged into it (see newJointMergep), in beginpr, and those ending it, clearing
    // fvarp if it fails, in endpr
    virtual AstVar* newJointRandomizerp(AstClass* classp, AstVar* fvarp, AstNodeStmt*& beginpr,
                                        AstNodeStmt*& endpr)
        = 0;
    // Statements merging objp, an object of classp or a derived class, into the randomizer of
    // intop at the path pathp, by its own class
    virtual AstNodeStmt* newJointMergep(FileLine* fl, AstNodeExpr* objp, AstClass* classp,
                                        AstNodeExpr* intop, AstNodeExpr* pathp)
        = 0;
    // Complete class solver lowering after the result assignment, before the front end emits
    // post_randomize callbacks, then call basicRandomizep only if the solve succeeded:
    // __VBasicRand, or __VBasicRandVars of a class whose member objects are randomized after
    // the solve, then afterp, if any. If the solve failed, run failp, if any.
    virtual void finishClassRandomize(AstClass* classp, AstFunc* randomizep,
                                      AstFunc* basicRandomizep, AstNodeStmt* afterp,
                                      AstNodeStmt* failp)
        = 0;
    // Before the first 'with' constraint of a randomize() call leaves the tree
    virtual void prepareWith() = 0;
    // Ensure backend-required related classes are lowered before an inline site. The callback
    // remains front-end-owned so its visitor context is restored across nested class lowering.
    virtual void prepareInlineRandomize(AstClass* classp,
                                        const std::function<void(AstClass*)>& lowerClass)
        = 0;
    // randomize() with {...} called by nodep: lower the captured constraints
    // into randomizeFuncp, and assign its return value from the solver result
    // and, after a successful solve, basicp, the basic randomization updating it, and elemsp,
    // if any, then afterp, if any; if the solve failed, failp, and elemsFailp, the pre_randomize
    // of what elemsp randomizes, unless elemsp ran. With a solve of array sizes, elemsp runs after
    // the arrays are resized, in the final function-call round; its failure skips the final solve.
    // thisVarp is the captured 'this' of the caller. With no basicp, of randomize(null) with
    // {...}, the constraints are only checked against the current values (IEEE 1800-2023
    // 18.11.1).
    virtual void lowerInlineRandomize(AstNodeFTaskRef* nodep, AstClass* classp,
                                      AstFunc* randomizeFuncp, AstNode* capturedTreep,
                                      const AstVar* thisVarp, AstNodeStmt* basicp,
                                      AstNodeExpr* elemsp, AstNodeStmt* elemsFailp,
                                      AstNodeStmt* afterp, AstNodeStmt* failp)
        = 0;
    // How the randomize() of classp resizes arrays: 0 not at all, 1 after its solve, 2 after a
    // solve of their sizes, before its final solve
    virtual uint32_t arraySizing(AstClass* classp) const = 0;
    // randomize() with {...} called by nodep through a handle of classp, which classes
    // constraining arrays extend: the statements of sitep having noCbFuncp, the object's own
    // randomization without callbacks, solve with the captured constraints, whose setup each
    // setup of it then runs. captures pairs each variable the constraints capture with the
    // argument of sitep holding it; sizingVarp holds arraySizing() of the object's class.
    virtual AstNodeStmt*
    lowerInlineDelegated(AstNodeFTaskRef* nodep, AstClass* classp, AstFunc* sitep,
                         AstNode* capturedTreep,
                         const std::vector<std::pair<AstVar*, AstVar*>>& captures,
                         AstFunc* noCbFuncp, AstVar* sizingVarp)
        = 0;
    // Have the constraint setup of each of classps run the setup of the 'randomize() with' calls
    // lowered by lowerInlineDelegated through a handle of classp
    virtual void addInlineSetupCalls(AstClass* classp, const std::vector<AstClass*>& classps) = 0;
    // std::randomize() with {...} called by nodep: lower the captured
    // constraints into randomizeFuncp, and return the solver result. stdrandp
    // is the module's std::randomize generator. newBasicp(okVarp, exprp) gives the
    // statements randomizing argument exprp without the solver, clearing okVarp if
    // they fail.
    virtual AstNodeExpr*
    lowerStdRandomizeWith(AstNodeFTaskRef* nodep, AstFunc* randomizeFuncp, AstNode* capturedTreep,
                          AstVar* stdrandp,
                          const std::function<AstNodeStmt*(AstVar*, AstNodeExpr*)>& newBasicp)
        = 0;
    // Complete std::randomize solver lowering after its result assignment, before rollback.
    virtual void finishStdRandomizeWith(AstFunc* randomizep, AstVar* stdrandp) = 0;
    // randomize(null): add the constraint check to funcp, and return its result
    virtual AstNodeExpr* lowerCheckOnly(AstClass* classp, AstFunc* funcp) = 0;
    // After every class and site is lowered
    virtual void finish() = 0;
};

//######################################################################
// Constraint solver back-end selected for the run, see V3Global::solverBackendp()

class V3SolverBackend VL_NOT_FINAL {
public:
    virtual ~V3SolverBackend() = default;

    // Header of the runtime library, included by the generated code
    virtual std::string runtimeHeader() const VL_MT_DISABLED = 0;
    // Runtime C++ files compiled with the model
    virtual std::vector<std::string> runtimeCppFiles() const VL_MT_DISABLED = 0;
    // Flags for VM_USER_CFLAGS of the generated makefile, from the environment
    virtual std::vector<std::string> runtimeCFlags() const VL_MT_DISABLED = 0;

    // Lowering for one V3Randomize pass, sharing the given state with the front end
    virtual std::unique_ptr<V3SolverLowering>
    newLowering(VMemberMap& memberMap, V3UniqueNames& uniqueNames, const RandModeVars& modeVars,
                ElemRandModes& elemModes, const ClonedConstraints& cloneObjps,
                const RandDispatch& dispatch, VNDeleter& deleter) const VL_MT_DISABLED
        = 0;
};

#endif  // Guard
