// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Replace return/continue with jumps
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
// V3LinkJump's Transformations:
//
// Each module:
//   Look for BEGINs
//      BEGIN(VAR...) -> VAR ... {renamed}
//   FOR -> WHILEs
//
//   Add JumpLabel which branches to after statements within JumpLabel
//      RETURN -> JUMPBLOCK(statements with RETURN changed to JUMPGO, ..., JUMPLABEL)
//      WHILE(... BREAK) -> JUMPBLOCK(WHILE(... statements with BREAK changed to JUMPGO),
//                                    ... JUMPLABEL)
//      WHILE(... CONTINUE) -> WHILE(JUMPBLOCK(... statements with CONTINUE changed to JUMPGO,
//                                    ... JUMPPABEL))
//      RANDSEQUENCE(... DISABLE(target around it)) ->
//          BEGIN(VAR(flag), RANDSEQUENCE(... flag = 1, RSBREAK), IF(flag, DISABLE(target)))
//
//*************************************************************************

#include "V3PchAstNoMT.h"  // VL_MT_DISABLED_CODE_UNIT

#include "V3LinkJump.h"

#include "V3Error.h"
#include "V3Stats.h"
#include "V3UniqueNames.h"
#include "V3VNUserAllocator.h"

#include <algorithm>
#include <unordered_map>
#include <unordered_set>
#include <vector>

VL_DEFINE_DEBUG_FUNCTIONS;

//######################################################################

// The depth of nodes, each found once, the node above each node walked past recorded, as walking
// up past the nodes before each node in its list for each of many nodes would take time quadratic
// in their number. Only for a tree that does not change while in use.
class LinkJumpDepths final {
    std::unordered_map<const AstNode*, int> m_depths;  // Depth of each node walked past
    size_t m_steps = 0;  // Nodes walked past

public:
    // The number of nodes above nodep and nodep, as counted by AstNode::aboveLoopp
    int depth(const AstNode* nodep) {
        std::vector<const AstNode*> walkedps;  // Nodes walked past, nodep first
        std::vector<bool> firsts;  // Whether each is the first in its list
        int depth = 0;
        for (const AstNode* curp = nodep; curp;) {
            const auto it = m_depths.find(curp);
            if (it != m_depths.end()) {
                depth = it->second;
                break;
            }
            const AstNode* const backp = curp->backp();
            const bool first = !backp || backp->nextp() != curp;
            walkedps.push_back(curp);
            firsts.push_back(first);
            if (!first) ++m_steps;
            curp = backp;
        }
        // From the top: the first in a list is one deeper than the node above it, and the others
        // as deep as the first
        for (size_t i = walkedps.size(); i-- > 0;) {
            if (firsts[i]) ++depth;
            m_depths.emplace(walkedps[i], depth);
        }
        return m_depths.at(nodep);
    }
    size_t steps() const { return m_steps; }
};

class LinkJumpVisitor final : public VNVisitor {
    // NODE STATE
    //  AstBegin/etc::user1()  -> AstJumpBlock*, for body of this loop
    //  AstFinish::user1()     -> bool, processed
    //  AstNode::user2()       -> AstJumpBlock*, for this block
    //  AstNodeBlock/AstForkItem::user3()  -> bool, true if contains a fork
    //  AstBegin::user4()      -> bool, true if body of a disable target is wrapped
    const VNUser1InUse m_user1InUse;
    const VNUser2InUse m_user2InUse;
    const VNUser3InUse m_user3InUse;
    const VNUser4InUse m_user4InUse;

    // STATE
    AstNodeModule* m_modp = nullptr;  // Current module
    AstNodeFTask* m_ftaskp = nullptr;  // Current function/task
    AstNode* m_loopp = nullptr;  // Current loop
    AstNode* m_forkLoopp = nullptr;  // Loop enclosing the current fork
    AstRandSequence* m_randsequencep = nullptr;  // Current randsequence
    AstNode* m_randsequenceLoopp = nullptr;  // Loop around m_randsequencep
    bool m_randsequenceFork = false;  // In a fork in a production of m_randsequencep
    size_t m_randsequenceDepth = 0;  // Size of m_blockStack at m_randsequencep
    AstNodeStmt* m_randsequenceEndsp = nullptr;  // Statements to add after m_randsequencep
    AstVar* m_randsequenceVarsp = nullptr;  // Variables these use
    bool m_loopInc = false;  // In loop increment
    bool m_inFork = false;  // Under fork
    int m_modRepeatNum = 0;  // Repeat counter
    int m_modRsDisableNum = 0;  // Counter for names of __VrsDisable flags
    VOptionBool m_unrollFull;  // Pragma full, disable, or default unrolling
    std::vector<AstNode*> m_blockStack;  // All blocks and fork items above current node
    // Blocks directly under a procedure or a fork item that is not a disable wrapper, so
    // possibly the outermost scope of a process, see isOutermostBlock
    std::unordered_set<const AstBegin*> m_processBegins;
    // Owner of each node walked past finding the owner of a node, see findOwnerp. Nodes freed by
    // this visitor are freed only by pushDeletep, after it, so none here is freed and its address
    // taken by another node with another owner before it ends
    std::unordered_map<const AstNode*, AstNode*> m_ownerps;
    uint64_t m_aboveSteps = 0;  // Nodes walked past finding nodes above others
    uint64_t m_outermostSteps = 0;  // Nodes walked recording and looking up m_processBegins
    uint64_t m_ownerCheckSteps = 0;  // Nodes walked checking findOwnerp results, see there
    // Names for queues needed for 'disable' handling
    V3UniqueNames m_queueNames{"__VprocessQueue"};
    std::unordered_map<const AstTask*, AstVar*> m_taskDisableQueues;  // Per-task process queues
    std::unordered_map<const AstBegin*, AstVar*> m_beginDisableQueues;  // Per-begin process queues
    std::unordered_map<const AstFork*, AstVar*> m_forkDisableQueues;  // Per-fork process queues
    // Tasks and named blocks to run in a process of their own, with their process queues
    std::vector<std::pair<AstNode*, AstVar*>> m_disableProcesses;
    std::unordered_set<const AstBegin*> m_disableProcessBegins;  // Named blocks of the above
    V3UniqueNames m_jumpNames{"__VdisableJump"};  // Names for jumps out of these processes
    V3UniqueNames m_disableCountNames{"__VdisableCount"};  // Names for disable counts
    // Blocks whose disables need no count, found at their first disable
    std::unordered_set<const AstBegin*> m_uncountedBegins;
    std::unordered_set<const AstTask*> m_forkTrackedTasks;  // Tasks whose queue has fork items
    bool m_inCombo = false;  // In an always_comb or always_latch, which cannot suspend
    bool m_inFinal = false;  // In a final block, which cannot suspend
    bool m_inOtherInstance = false;  // Under a test that a disable is of another instance
    std::unordered_map<const AstNodeModule*, AstVar*> m_instanceMarkers;  // Per-module variables
    // Whether each disable target may suspend, found at its first disable
    std::unordered_map<const AstNode*, bool> m_maySuspends;
    VDouble0 m_statSearched;  // Blocks searched for statements making deferred reports

    // METHODS
    // Get (and create if necessary) the JumpBlock for this statement
    AstJumpBlock* getJumpBlock(AstNode* nodep, bool endOfIter) {
        // Wrap 'nodep' in JumpBlock. If loop, wrap the body instead if endOfIter is true
        UINFO(4, "Create JumpBlock for " << nodep);

        // Made it previously?  We always jump to the end, so this works out
        if (endOfIter) {
            if (nodep->user1p()) return VN_AS(nodep->user1p(), JumpBlock);
        } else {
            if (nodep->user2p()) return VN_AS(nodep->user2p(), JumpBlock);
        }

        AstNode* underp = nullptr;
        bool under_and_next = true;
        if (AstBegin* const blockp = VN_CAST(nodep, Begin)) {
            UASSERT_OBJ(!endOfIter, nodep, "No endOfIter for Begin");
            underp = blockp->stmtsp();
        } else if (AstForkItem* const itemp = VN_CAST(nodep, ForkItem)) {
            UASSERT_OBJ(!endOfIter, nodep, "No endOfIter for ForkItem");
            underp = itemp->stmtsp();
        } else if (AstNodeFTask* const fTaskp = VN_CAST(nodep, NodeFTask)) {
            UASSERT_OBJ(!endOfIter, nodep, "No endOfIter for FTask");
            underp = fTaskp->stmtsp();
        } else if (AstForeach* const foreachp = VN_CAST(nodep, Foreach)) {
            if (endOfIter) {
                underp = foreachp->bodyp();
                // Keep a LoopTest **at the front** outside the jump block
                if (VN_IS(underp, LoopTest)) underp = underp->nextp();
            } else {
                underp = nodep;
                under_and_next = false;  // IE we skip the entire foreach
            }
        } else if (AstLoop* const loopp = VN_CAST(nodep, Loop)) {
            if (endOfIter) {
                underp = loopp->stmtsp();
            } else {
                underp = nodep;
                under_and_next = false;  // IE we skip the entire loop
            }
        } else {
            nodep->v3fatalSrc("Unknown jump point for break/disable/continue");
            return nullptr;
        }
        UASSERT_OBJ(underp, nodep, "Break/disable/continue not under expected statement");
        UINFO(5, "  Underpoint is " << underp);

        // If already wrapped, we are done ...
        if (!underp->nextp() || !under_and_next) {
            if (AstJumpBlock* const blockp = VN_CAST(underp, JumpBlock)) return blockp;
        }

        // Move underp stuff to be under a new AstJumpBlock
        VNRelinker repHandle;
        if (under_and_next) {
            underp->unlinkFrBackWithNext(&repHandle);
        } else {
            underp->unlinkFrBack(&repHandle);
        }
        // No block recorded as directly under a procedure or fork item is moved, see
        // isOutermostBlock
        for (AstNode* movedp = underp; movedp;
             movedp = under_and_next ? movedp->nextp() : nullptr) {
            const AstBegin* const movedBeginp = VN_CAST(movedp, Begin);
            UASSERT_OBJ(!movedBeginp || !m_processBegins.count(movedBeginp), movedp,
                        "Block directly under a process moved under a jump block");
        }
        AstJumpBlock* const blockp = new AstJumpBlock{nodep->fileline(), VN_AS(underp, NodeStmt)};
        if (endOfIter) {
            nodep->user1p(blockp);
        } else {
            nodep->user2p(blockp);
        }
        repHandle.relink(blockp);
        return blockp;
    }
    void addPrefixToBlocksRecurse(const std::string& prefix, AstNode* const nodep) {
        // Add a prefix to blocks
        // Used to not have blocks with duplicated names
        if (AstBegin* const beginp = VN_CAST(nodep, Begin)) {
            if (beginp->name() != "") beginp->name(prefix + beginp->name());
        }

        if (AstNode* const refp = nodep->op1p()) addPrefixToBlocksRecurse(prefix, refp);
        if (AstNode* const refp = nodep->op2p()) addPrefixToBlocksRecurse(prefix, refp);
        if (AstNode* const refp = nodep->op3p()) addPrefixToBlocksRecurse(prefix, refp);
        if (AstNode* const refp = nodep->op4p()) addPrefixToBlocksRecurse(prefix, refp);
        if (AstNode* const refp = nodep->nextp()) addPrefixToBlocksRecurse(prefix, refp);
    }
    // Whether a block or task body may suspend, fork, or call a task
    static bool maySuspend(const AstNode* nodep) {
        // Otherwise it runs to completion once entered, so a disable in another process never
        // finds it executing, and has nothing to terminate. A function call does not suspend,
        // nor does a disable in the body, also once replaced by a process::killQueue call. A
        // method call is not linked yet, so it may suspend.
        const AstClass* const processClassp = v3Global.rootp()->stdPackageProcessp();
        return nodep->exists([&](const AstNode* itemp) {
            if (itemp->isTimingControl() || VN_IS(itemp, Fork)) return true;
            const AstNodeFTaskRef* const refp = VN_CAST(itemp, NodeFTaskRef);
            if (!refp || (refp->taskp() && refp->taskp()->verilogFunction())) return false;
            return !(refp->classOrPackagep() && refp->classOrPackagep() == processClassp);
        });
    }
    // As maySuspend, once for each target: lowering its disables adds nothing that suspends
    bool targetMaySuspend(const AstNode* nodep) {
        // The target is around the disable then. Without --timing nothing suspends, though a call
        // of a task may look like it.
        if (m_inOtherInstance && (m_inCombo || !v3Global.opt.timing().isSetTrue())) return false;
        const auto pair = m_maySuspends.emplace(nodep, false);
        if (pair.second) pair.first->second = maySuspend(nodep);
        return pair.first->second;
    }
    // Whether inside a user function
    bool inFunction() const { return m_ftaskp && m_ftaskp->verilogFunction(); }
    // Whether a disable is inside of its target
    bool isInTarget(const AstNode* const targetp) const {
        if (m_inOtherInstance) return false;
        if (targetp == m_ftaskp) return true;
        for (const AstNode* const stackp : vlstd::reverse_view(m_blockStack)) {
            if (stackp == targetp) return true;
        }
        return false;
    }
    // Lower a disable inside of its target, but with a path that may be to another instance of the
    // module, as all have the same target node: test at run time if it is to the own one
    bool splitByInstance(AstDisable* const nodep) {
        const std::string path = targetInstancePath(nodep);
        if (path.empty() || !isInTarget(nodep->targetp())) return false;
        FileLine* const fl = nodep->fileline();
        // Never set, as only its address is used, which is another one in each instance
        AstVar*& markerp = m_instanceMarkers[m_modp];
        if (!markerp) {
            FileLine* const varFl = new FileLine{fl};
            varFl->modifyWarnOff(V3ErrorCode::UNDRIVEN, true);
            markerp = new AstVar{varFl, VVarType::MODULETEMP, "__VdisableInstance",
                                 m_modp->findBitDType()};
            markerp->lifetime(VLifetime::STATIC_EXPLICIT);
            m_modp->addStmtsp(markerp);
        }
        AstCExpr* const isOwnp = new AstCExpr{fl, AstCExpr::Pure{}, "(&", 1};
        isOwnp->add(newQueueRefp(fl, markerp, VAccess::READ, path));
        isOwnp->add(" == &");
        isOwnp->add(newQueueRefp(fl, markerp, VAccess::READ));
        isOwnp->add(")");
        AstDisable* const ownp = nodep->cloneTree(false);
        pushDeletep(ownp->targetRefp()->unlinkFrBack());
        AstIf* const ifp = new AstIf{fl, isOwnp, ownp};
        nodep->replaceWith(ifp);
        ifp->addElsesp(nodep);
        iterateAndNextNull(ifp->thensp());
        VL_RESTORER(m_inOtherInstance);
        m_inOtherInstance = true;
        iterateAndNextNull(ifp->elsesp());
        return true;
    }
    // The generate loop nodep is in, or else its module: what a variable for nodep goes under, as
    // V3Param copies the loop's items for each iteration. Walking up past the nodes before each
    // node in its list for each of many targets would take time quadratic in their number, so the
    // owner of each node walked past is recorded, which stays so as statements are moved only
    // within their owner.
    AstNode* findOwnerp(AstNode* nodep) {
        std::vector<const AstNode*> walkedps;
        AstNode* ownerp = nullptr;
        for (AstNode* curp = nodep; curp;) {
            const auto it = m_ownerps.find(curp);
            if (it != m_ownerps.end()) {
                ownerp = it->second;
                break;
            }
            walkedps.push_back(curp);
            AstNode* const backp = curp->backp();
            // Stop at the node above, not at one before in the list, as a class declared before
            if (backp && backp->nextp() != curp && isOwner(backp)) {
                ownerp = backp;
                break;
            }
            curp = backp;
            ++m_aboveSteps;
        }
        UASSERT_OBJ(ownerp, nodep, "Disable target is not under a module");
        for (const AstNode* const walkedp : walkedps) m_ownerps.emplace(walkedp, ownerp);
        // With --debug-check, results are checked against the owner found walking up from nodep
        // past every node before, a walk too slow for every result, while the nodes walked so
        // stay within a bound linear in those walked finding the results
        if (VL_UNLIKELY(v3Global.opt.debugCheck())
            && m_ownerCheckSteps <= 4 * m_aboveSteps + 4096) {
            AstNode* abovep = nullptr;
            for (AstNode* curp = nodep; curp;) {
                ++m_ownerCheckSteps;
                AstNode* const backp = curp->backp();
                if (backp && backp->nextp() != curp && isOwner(backp)) {
                    abovep = backp;
                    break;
                }
                curp = backp;
            }
            UASSERT_OBJ(abovep == ownerp, nodep, "Recorded owner of a node is not its owner");
        }
        return ownerp;
    }
    static bool isOwner(const AstNode* nodep) {
        return VN_IS(nodep, NodeModule) || VN_IS(nodep, GenFor);
    }
    static void addOwnerVarp(AstNode* ownerp, AstVar* varp) {
        if (AstGenFor* const forp = VN_CAST(ownerp, GenFor)) {
            forp->addItemsp(varp);
        } else {
            VN_AS(ownerp, NodeModule)->addStmtsp(varp);
        }
    }
    // Whether beginp is directly under a procedure, or a fork item that is not a disable wrapper
    // (which runs part of the enclosing process), so may be a process's outermost scope. Found
    // from the blocks recorded so before the visit, as finding the node above each block may walk
    // past many nodes. None is moved under a jump block: no jump goes to the end of a procedure,
    // and one to the end of such a fork item, holding one statement, goes to the end of the
    // block when that statement is one, see innerForkItemEndp.
    bool isOutermostBlock(const AstBegin* beginp) {
        ++m_outermostSteps;
        return m_processBegins.count(beginp);
    }
    void addProcessBegins(const AstNode* stmtsp) {
        for (const AstNode* stmtp = stmtsp; stmtp; stmtp = stmtp->nextp()) {
            ++m_outermostSteps;
            if (const AstBegin* const beginp = VN_CAST(stmtp, Begin)) {
                m_processBegins.emplace(beginp);
            }
        }
    }
    static std::string targetInstancePath(const AstDisable* const nodep) {
        if (const AstVarXRef* const xrefp = VN_CAST(nodep->targetRefp(), VarXRef)) {
            return xrefp->dotted();
        }
        return "";
    }
    static std::string queueDotted(const AstDisable* const nodep,
                                   const AstVar* const processQueuep) {
        return processQueuep->isTemp() ? targetInstancePath(nodep) : "";
    }
    // What to jump to the end of to end the process of the innermost fork item under 'targetp', or
    // under the current task if nullptr: the fork item, or the block that is its last statement,
    // so the jump moves with the block's body if a disable by name of the block later puts that in
    // a process of its own
    AstNode* innerForkItemEndp(const AstNodeBlock* const targetp) const {
        AstNode* endp = nullptr;
        AstNode* innerp = nullptr;  // Entry inside the current one
        for (AstNode* const blockp : vlstd::reverse_view(m_blockStack)) {
            if (blockp == targetp) return endp;
            if (!endp && VN_IS(blockp, ForkItem)) {
                const bool lastBlock
                    = VN_IS(innerp, Begin) && !innerp->nextp() && innerp->aboveLoopp() == blockp;
                endp = lastBlock ? innerp : blockp;
            }
            innerp = blockp;
        }
        return targetp ? nullptr : endp;
    }
    static AstStmtExpr* getQueuePushProcessSelfp(AstVarRef* const queueRefp) {
        // Constructs queue.push_back(std::process::self()) statement
        FileLine* const flp = queueRefp->fileline();
        return new AstStmtExpr{
            flp,
            new AstMethodCall{flp, queueRefp, "push_back",
                              new AstArg{flp, "", v3Global.rootp()->stdPackageProcessSelfp(flp)}}};
    }
    AstNodeVarRef* newQueueRefp(FileLine* const fl, AstVar* const processQueuep,
                                const VAccess& access, const std::string& dotted = "") {
        if (dotted != "") return new AstVarXRef{fl, processQueuep, dotted, access};
        if (!processQueuep->lifetime().isStatic() || processQueuep->isTemp()) {
            return new AstVarRef{fl, processQueuep, access};
        }
        AstNodeModule* const ownerp = processQueuep->isClassMember()
                                          ? VN_AS(findOwnerp(processQueuep), NodeModule)
                                          : v3Global.rootp()->dollarUnitPkgp();
        return new AstVarRef{fl, ownerp, processQueuep, access};
    }
    AstStmtExpr* getQueuePushProcessSelfp(FileLine* const fl, AstVar* const processQueuep) {
        AstVarRef* const queueWriteRefp
            = VN_AS(newQueueRefp(fl, processQueuep, VAccess::WRITE), VarRef);
        return getQueuePushProcessSelfp(queueWriteRefp);
    }
    AstStmtExpr* getQueueKillStmtp(FileLine* const fl, AstVar* const processQueuep,
                                   const std::string& dotted = "") {
        // The queue of a super class is linked after V3Param, which may specialize that class
        AstNodeExpr* const queueRefp
            = processQueuep->isClassMember() && findOwnerp(processQueuep) != m_modp
                  ? static_cast<AstNodeExpr*>(new AstParseRef{fl, processQueuep->name()})
                  : newQueueRefp(fl, processQueuep, VAccess::READWRITE, dotted);
        AstTaskRef* killQueueCallp = nullptr;
        for (AstNode* const itemp : v3Global.rootp()->stdPackageProcessp()->memberspList()) {
            if (itemp->name() == "killQueue") {
                killQueueCallp
                    = new AstTaskRef{fl, VN_AS(itemp, Task), new AstArg{fl, "", queueRefp}};
                break;
            }
        }
        UASSERT(killQueueCallp, "Should be found");
        killQueueCallp->classOrPackagep(v3Global.rootp()->stdPackageProcessp());
        return new AstStmtExpr{fl, killQueueCallp};
    }
    static void requireTiming(FileLine* const fl) {
        // The detached process the disable kills needs the timing runtime (VlProcess)
        if (v3Global.opt.timing().isSetTrue()) {
            v3Global.setUsesTiming();
        } else {
            fl->v3warn(E_NOTIMING,
                       "Support for disable by name of task or block requires --timing");
        }
    }
    void makeDisableProcess(AstNode* const nodep, AstVar* const processQueuep) {
        // Move the statements of a task or named block into a process of their own, which
        // disable can kill
        FileLine* const fl = nodep->fileline();
        AstForkItem* const bodyp = new AstForkItem{fl, nullptr};
        // Disable-by-name rewrites kill this detached process, so mark it as process
        // backed to ensure fork/join kill-accounting hooks are always emitted.
        bodyp->setNeedsVlProcess();
        bodyp->setDisableWrapper();
        bodyp->addStmtsp(getQueuePushProcessSelfp(fl, processQueuep));
        AstFork* const forkp = new AstFork{fl, VJoinType::JOIN};
        forkp->addForksp(bodyp);
        // The ports of a task are in its declarations, so stay in the task for calls to see them
        AstNodeBlock* const blockp = VN_CAST(nodep, NodeBlock);
        AstNodeFTask* const taskp = VN_CAST(nodep, NodeFTask);
        AstNodeStmt* const stmtsp = blockp ? blockp->stmtsp() : taskp->stmtsp();
        if (stmtsp) bodyp->addStmtsp(stmtsp->unlinkFrBackWithNext());
        if (blockp) {
            blockp->addStmtsp(forkp);
        } else {
            taskp->addStmtsp(forkp);
        }
        moveJumpsOutOfProcess(bodyp, nodep->name());
    }
    void moveJumpsOutOfProcess(AstForkItem* const bodyp, const std::string& name) {
        // A jump can't leave a process, so a jump from inside the process to outside it sets a
        // flag and jumps to the end of the process instead, and is taken after the process ends
        std::unordered_set<const AstJumpBlock*> innerBlockps;
        bodyp->foreach([&](const AstJumpBlock* blockp) { innerBlockps.emplace(blockp); });
        std::vector<AstJumpGo*> outerGops;
        bodyp->foreach([&](AstJumpGo* gop) {
            if (!innerBlockps.count(gop->blockp())) outerGops.push_back(gop);
        });
        if (outerGops.empty()) return;
        FileLine* const fl = bodyp->fileline();
        AstFork* const forkp = VN_AS(bodyp->backp(), Fork);
        // The flag is declared in a block around the process
        AstBegin* const wrapp = new AstBegin{fl, "", nullptr, true};
        forkp->replaceWith(wrapp);
        AstVar* const flagp
            = new AstVar{fl, VVarType::BLOCKTEMP, m_jumpNames.get(name), bodyp->findIntDType()};
        flagp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        wrapp->addDeclsp(flagp);
        wrapp->addStmtsp(
            new AstAssign{fl, new AstVarRef{fl, flagp, VAccess::WRITE}, new AstConst{fl, 0}});
        wrapp->addStmtsp(forkp);
        AstJumpBlock* const endBlockp = getJumpBlock(bodyp, false);
        uint32_t jumpNum = 0;
        for (AstJumpGo* const gop : outerGops) {
            ++jumpNum;
            FileLine* const gopFl = gop->fileline();
            gop->addHereThisAsNext(new AstAssign{
                gopFl, new AstVarRef{gopFl, flagp, VAccess::WRITE}, new AstConst{gopFl, jumpNum}});
            wrapp->addStmtsp(new AstIf{gopFl,
                                       new AstEq{gopFl, new AstVarRef{gopFl, flagp, VAccess::READ},
                                                 new AstConst{gopFl, jumpNum}},
                                       new AstJumpGo{gopFl, gop->blockp()}});
            gop->replaceWith(new AstJumpGo{gopFl, endBlockp});
            VL_DO_DANGLING(pushDeletep(gop), gop);
        }
    }
    AstVar* newProcessQueuep(AstNode* const nodep, FileLine* const fl, const VVarType& varType) {
        AstVar* const processQueuep = new AstVar{
            fl, varType, m_queueNames.get(nodep->name()), VFlagChildDType{},
            new AstQueueDType{
                fl, VFlagChildDType{},
                new AstClassRefDType{fl, v3Global.rootp()->stdPackageProcessp(), nullptr},
                nullptr}};
        processQueuep->processQueue(true);
        processQueuep->setIgnoreSchedWrite();
        return processQueuep;
    }
    AstVar* getProcessQueuep(AstNode* const nodep, FileLine* const fl) {
        AstNode* const ownerp = findOwnerp(nodep);

        if (AstClass* const classp = VN_CAST(ownerp, Class)) {
            // A static member, as V3Param copies the class for each specialization
            AstVar* const processQueuep = newProcessQueuep(nodep, fl, VVarType::MEMBER);
            processQueuep->lifetime(VLifetime::STATIC_EXPLICIT);
            classp->addMembersp(processQueuep);
            return processQueuep;
        }
        if (VN_IS(ownerp, Package)) {
            AstPackage* const topPkgp = v3Global.rootp()->dollarUnitPkgp();
            AstVar* const processQueuep = newProcessQueuep(nodep, fl, VVarType::VAR);
            processQueuep->lifetime(VLifetime::STATIC_EXPLICIT);
            topPkgp->addStmtsp(processQueuep);
            return processQueuep;
        }

        AstVar* const processQueuep = newProcessQueuep(nodep, fl, VVarType::MODULETEMP);
        processQueuep->lifetime(VLifetime::STATIC_EXPLICIT);
        addOwnerVarp(ownerp, processQueuep);
        return processQueuep;
    }
    AstVar* getOrCreateTaskDisableQueuep(AstTask* const taskp, FileLine* const fl) {
        const auto it = m_taskDisableQueues.find(taskp);
        if (it != m_taskDisableQueues.end()) return it->second;

        requireTiming(fl);
        AstVar* const processQueuep = getProcessQueuep(taskp, fl);
        m_disableProcesses.emplace_back(taskp, processQueuep);
        m_taskDisableQueues.emplace(taskp, processQueuep);
        return processQueuep;
    }
    void needBeginDisableProcess(AstBegin* const beginp, FileLine* const fl) {
        if (m_disableProcessBegins.emplace(beginp).second) {
            m_disableProcesses.emplace_back(beginp, getOrCreateBeginDisableQueuep(beginp, fl));
        }
    }
    void prependForkBranchQueuePushes(AstFork* const forkp, AstVar* const processQueuep,
                                      FileLine* const fl, bool needsVlProcess) {
        for (AstForkItem* const branchp : forkp->forkspList()) {
            if (needsVlProcess) branchp->setNeedsVlProcess();
            branchp->prependStmtsp(getQueuePushProcessSelfp(fl, processQueuep));
        }
    }
    void prependNestedForkBranchQueuePushes(AstNode* const nodep, AstVar* const processQueuep,
                                            FileLine* const fl, bool needsVlProcess) {
        nodep->foreach([&](AstFork* const forkp) {
            prependForkBranchQueuePushes(forkp, processQueuep, fl, needsVlProcess);
        });
    }
    AstVar* getOrCreateBeginDisableQueuep(AstBegin* const beginp, FileLine* const fl) {
        const auto it = m_beginDisableQueues.find(beginp);
        if (it != m_beginDisableQueues.end()) return it->second;

        requireTiming(fl);
        AstVar* const processQueuep = getProcessQueuep(beginp, fl);
        // Named-block disable must also terminate detached descendants created by forks
        // under the block, so track each fork branch process in the same queue.
        prependNestedForkBranchQueuePushes(beginp, processQueuep, fl, false);
        m_beginDisableQueues.emplace(beginp, processQueuep);
        return processQueuep;
    }
    AstVar* getOrCreateForkDisableQueuep(AstFork* const forkp, FileLine* const fl) {
        const auto it = m_forkDisableQueues.find(forkp);
        if (it != m_forkDisableQueues.end()) return it->second;

        AstVar* const processQueuep = getProcessQueuep(forkp, fl);
        prependForkBranchQueuePushes(forkp, processQueuep, fl, true);
        // Disabling a fork must also terminate detached descendants created by nested forks
        // under each branch, so track nested fork branch processes in the same queue.
        for (AstForkItem* const branchp : forkp->forkspList()) {
            prependNestedForkBranchQueuePushes(branchp, processQueuep, fl, true);
        }
        m_forkDisableQueues.emplace(forkp, processQueuep);
        return processQueuep;
    }
    static bool isDeferredAssertion(const AstNode* nodep) {
        const AstNodeCoverOrAssert* const assertp = VN_CAST(nodep, NodeCoverOrAssert);
        return assertp
               && assertp->userType().containsAny(VAssertType::OBSERVED_DEFERRED_IMMEDIATE
                                                  | VAssertType::FINAL_DEFERRED_IMMEDIATE);
    }
    // Whether a statement may make a deferred report: a deferred assertion, or a unique, unique0
    // or priority check, whose violation report is deferred too
    static bool makesDeferredReport(const AstNode* nodep) {
        if (const AstIf* const ifp = VN_CAST(nodep, If)) {
            return ifp->uniquePragma() || ifp->unique0Pragma() || ifp->priorityPragma();
        }
        if (const AstCase* const casep = VN_CAST(nodep, Case)) {
            return casep->uniquePragma() || casep->unique0Pragma() || casep->priorityPragma();
        }
        return isDeferredAssertion(nodep);
    }
    // Whether a disable target is a block with statements that may make deferred reports
    bool mayMakeReports(const AstNode* const targetp) {
        const AstBegin* const beginp = VN_CAST(targetp, Begin);
        if (!beginp || m_uncountedBegins.count(beginp)) return false;
        if (beginp->exists([](const AstNode* np) { return makesDeferredReport(np); })) return true;
        m_uncountedBegins.emplace(beginp);
        return false;
    }
    // Count the disables of a block that may own deferred reports: the outermost scope of a
    // process, or the label of a deferred assertion. V3Assert drops the reports pending at a
    // disable of either (IEEE 1800-2023 16.4.4).
    void countDisable(AstDisable* const nodep, AstBegin* const beginp, bool outermost) {
        if (!beginp->disableCountp()) {
            // Searching the block for each of its disables would take time quadratic in its size
            if (m_uncountedBegins.count(beginp)) return;
            const bool label = beginp->stmtLabel() && isDeferredAssertion(beginp->stmtsp());
            const auto makesReport = [](const AstNode* np) { return makesDeferredReport(np); };
            if (!label && outermost) ++m_statSearched;
            if (!label && !(outermost && beginp->exists(makesReport))) {
                m_uncountedBegins.emplace(beginp);
                return;
            }
            // Packages and classes have no process with such reports
            AstNode* const ownerp = findOwnerp(beginp);
            if (VN_IS(ownerp, Package) || VN_IS(ownerp, Class)) {
                m_uncountedBegins.emplace(beginp);
                return;
            }
            // May look unused, as V3Param may remove all disables with generate branches that are
            // not built, and an upwards reference in a disable is linked to one instance's count
            FileLine* const fl = new FileLine{beginp->fileline()};
            fl->modifyWarnOff(V3ErrorCode::UNUSEDSIGNAL, true);
            AstVar* const countp
                = new AstVar{fl, VVarType::MODULETEMP, m_disableCountNames.get(beginp->name()),
                             beginp->findUInt32DType()};
            countp->lifetime(VLifetime::STATIC_EXPLICIT);
            countp->setIgnoreSchedWrite();
            countp->setDisableCount();
            addOwnerVarp(ownerp, countp);
            beginp->disableCountp(countp);
        }
        FileLine* const fl = nodep->fileline();
        AstVar* const countp = beginp->disableCountp();
        const std::string dotted = targetInstancePath(nodep);
        nodep->addHereThisAsNext(new AstAssign{
            fl, newQueueRefp(fl, countp, VAccess::WRITE, dotted),
            new AstAdd{fl, newQueueRefp(fl, countp, VAccess::READ, dotted), new AstConst{fl, 1}}});
    }
    AstStmtExpr* insertKillStmtp(AstDisable* const nodep, AstVar* const processQueuep) {
        FileLine* const fl = nodep->fileline();
        AstStmtExpr* const killStmtp
            = getQueueKillStmtp(fl, processQueuep, queueDotted(nodep, processQueuep));
        nodep->addNextHere(killStmtp);
        return killStmtp;
    }
    void addJumpAfterKill(AstStmtExpr* const killStmtp, AstNode* const targetp) {
        AstJumpBlock* const jmpBlockp = getJumpBlock(targetp, false);
        killStmtp->addNextHere(new AstJumpGo{killStmtp->fileline(), jmpBlockp});
    }
    // Report and delete a disable that kills processes, if --no-std left out std::process
    bool stdProcessMissing(AstDisable* const nodep) {
        if (v3Global.rootp()->stdPackageProcessp()) return false;
        nodep->v3warn(E_UNSUPPORTED, "Unsupported: disable of "
                                         << nodep->targetp()->prettyNameQ()
                                         << " without the std package (--no-std)");
        VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
        return true;
    }
    void handleDisableOnFork(AstDisable* const nodep) {
        // The support utilizes the process::kill()` method. For each disabled fork a queue of
        // processes is declared. At the beginning of each fork branch (and each nested fork
        // branch) its process handle is pushed to the queue. The `disable` statement is replaced
        // with calling `kill()` on each element of the queue.
        FileLine* const fl = nodep->fileline();
        AstFork* const targetp = VN_AS(nodep->targetp(), Fork);
        // Functions cannot call the process::killQueue task.
        if (m_ftaskp && m_ftaskp->verilogFunction()) {
            nodep->v3warn(E_UNSUPPORTED, "Unsupported: disabling fork from function");
            return;
        }
        AstVar* const processQueuep = getOrCreateForkDisableQueuep(targetp, fl);
        AstStmtExpr* const killStmtp = insertKillStmtp(nodep, processQueuep);

        // 'process::kill' does not immediately kill the current process executing the disable
        // statement (because it's in the running state). If the disable runs under the target
        // fork, jump to the end of the innermost enclosing fork branch (the branch that holds the
        // running process) so statements after the disable do not execute. Targeting the innermost
        // branch keeps the jump inside a single emitted coroutine even when the disable sits in a
        // nested sub-fork; targeting the outer target fork's branch would cross a coroutine
        // boundary once forks are split into separate functions.
        if (!isInTarget(targetp)) return;
        if (AstNode* const endp = innerForkItemEndp(targetp)) addJumpAfterKill(killStmtp, endp);
    }
    // VISITORS
    void visit(AstNodeModule* nodep) override {
        if (nodep->dead()) return;
        VL_RESTORER(m_modp);
        VL_RESTORER(m_modRepeatNum);
        VL_RESTORER(m_modRsDisableNum);
        m_modp = nodep;
        m_modRepeatNum = 0;
        m_modRsDisableNum = 0;
        iterateChildren(nodep);
    }
    void visit(AstNodeFTask* nodep) override {
        VL_RESTORER(m_ftaskp);
        m_ftaskp = nodep;
        iterateChildren(nodep);
    }
    void visit(AstBegin* nodep) override {
        UINFO(8, "  " << nodep);
        VL_RESTORER(m_unrollFull);
        m_blockStack.push_back(nodep);
        iterateChildren(nodep);
        m_blockStack.pop_back();
    }
    void visit(AstFork* nodep) override {
        UINFO(8, "  " << nodep);
        VL_RESTORER(m_unrollFull);
        VL_RESTORER(m_inFork);
        VL_RESTORER(m_forkLoopp);
        VL_RESTORER(m_randsequenceFork);
        m_inFork = true;
        m_forkLoopp = m_loopp;
        m_randsequenceFork = true;
        // Mark all upper blocks, can stop once see one set to avoid O(n^2)
        for (AstNode* const blockp : vlstd::reverse_view(m_blockStack)) {
            if (blockp->user3SetOnce()) break;
        }
        m_blockStack.push_back(nodep);
        iterateChildren(nodep);
        m_blockStack.pop_back();
    }
    void visit(AstFinal* nodep) override {
        VL_RESTORER(m_inFinal);
        m_inFinal = true;
        iterateChildren(nodep);
    }
    void visit(AstAlways* nodep) override {
        VL_RESTORER(m_inCombo);
        m_inCombo = nodep->keyword() == VAlwaysKwd::ALWAYS_COMB
                    || nodep->keyword() == VAlwaysKwd::ALWAYS_LATCH;
        iterateChildren(nodep);
    }
    void visit(AstForkItem* nodep) override {
        m_blockStack.push_back(nodep);
        iterateChildren(nodep);
        m_blockStack.pop_back();
    }
    void visit(AstStmtPragma* nodep) override {
        if (nodep->pragp()->pragType() == VPragmaType::UNROLL_DISABLE) {
            m_unrollFull = VOptionBool::OPT_FALSE;
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
        } else if (nodep->pragp()->pragType() == VPragmaType::UNROLL_FULL) {
            m_unrollFull = VOptionBool::OPT_TRUE;
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
        } else {
            iterateChildren(nodep);
        }
    }
    // True if targetp encloses the randsequence, and no fork in the randsequence encloses the
    // current node, as the 'disable' kills its process then and does not jump
    bool isAroundRandSequence(const AstNode* const targetp) const {
        if (!m_randsequencep || !isInTarget(targetp)) return false;
        for (size_t i = m_blockStack.size(); i-- > 0;) {
            if (i < m_randsequenceDepth) {
                if (m_blockStack[i] == targetp) return true;
            } else if (VN_IS(m_blockStack[i], ForkItem)) {
                return false;
            }
        }
        return m_ftaskp == targetp;
    }
    // Productions become functions, which cannot jump out to the end of a disabled block. So exit
    // the randsequence as 'break' does, then do the 'disable' after it.
    void disableAfterRandSequence(AstDisable* const nodep) {
        FileLine* const flp = nodep->fileline();
        AstVar* const varp = new AstVar{flp, VVarType::BLOCKTEMP,
                                        "__VrsDisable" + std::to_string(m_modRsDisableNum++),
                                        nodep->findBitDType()};
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        m_randsequenceVarsp = AstNode::addNext(m_randsequenceVarsp, varp);
        nodep->addHereThisAsNext(new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE},
                                               new AstConst{flp, AstConst::BitTrue{}}});
        nodep->replaceWith(new AstRSBreak{flp});
        m_randsequenceEndsp = AstNode::addNext(
            m_randsequenceEndsp, new AstIf{flp, new AstVarRef{flp, varp, VAccess::READ}, nodep});
    }
    void visit(AstRandSequence* nodep) override {
        AstNodeStmt* endsp = nullptr;
        AstVar* varsp = nullptr;
        {
            VL_RESTORER(m_loopp);
            VL_RESTORER(m_randsequencep);
            VL_RESTORER(m_randsequenceLoopp);
            VL_RESTORER(m_randsequenceFork);
            VL_RESTORER(m_randsequenceDepth);
            VL_RESTORER(m_randsequenceEndsp);
            VL_RESTORER(m_randsequenceVarsp);
            m_randsequenceLoopp = m_loopp;
            m_loopp = nullptr;  // Productions cannot jump in a loop around the randsequence
            m_randsequenceFork = false;
            m_randsequencep = nodep;
            m_randsequenceDepth = m_blockStack.size();
            m_randsequenceEndsp = nullptr;
            m_randsequenceVarsp = nullptr;
            iterateChildren(nodep);
            endsp = m_randsequenceEndsp;
            varsp = m_randsequenceVarsp;
        }
        if (!endsp) return;
        FileLine* const flp = nodep->fileline();
        AstBegin* const beginp = new AstBegin{flp, "", nullptr, true};
        beginp->addDeclsp(varsp);
        for (AstVar* const varp : VNList<AstVar>{varsp}) {
            beginp->addStmtsp(new AstAssign{flp, new AstVarRef{flp, varp, VAccess::WRITE},
                                            new AstConst{flp, AstConst::BitFalse{}}});
        }
        nodep->replaceWith(beginp);
        beginp->addStmtsp(nodep);
        beginp->addStmtsp(endsp);
        iterateAndNextNull(endsp);
    }
    void visit(AstRepeat* nodep) override {
        // So later optimizations don't need to deal with them,
        //    REPEAT(count,body) -> loop=count,WHILE(loop>0) { body, loop-- }
        // Note var can be signed or unsigned based on original number.
        AstNodeExpr* const countp = nodep->countp()->unlinkFrBackWithNext();
        const string name = "__Vrepeat"s + cvtToStr(m_modRepeatNum++);
        AstBegin* const beginp = new AstBegin{nodep->fileline(), "", nullptr, true};
        // Spec says value is integral, if negative is ignored
        AstVar* const varp
            = new AstVar{nodep->fileline(), VVarType::BLOCKTEMP, name, nodep->findIntDType()};
        varp->lifetime(VLifetime::AUTOMATIC_EXPLICIT);
        varp->usedLoopIdx(true);
        beginp->addDeclsp(varp);
        AstNodeStmt* const initsp = new AstAssign{
            nodep->fileline(), new AstVarRef{nodep->fileline(), varp, VAccess::WRITE}, countp};
        AstNodeStmt* const decp = new AstAssign{
            nodep->fileline(), new AstVarRef{nodep->fileline(), varp, VAccess::WRITE},
            new AstSub{nodep->fileline(), new AstVarRef{nodep->fileline(), varp, VAccess::READ},
                       new AstConst{nodep->fileline(), 1}}};
        AstNodeExpr* const zerosp = new AstConst{nodep->fileline(), AstConst::Signed32{}, 0};
        AstNodeExpr* const condp = new AstGtS{
            nodep->fileline(), new AstVarRef{nodep->fileline(), varp, VAccess::READ}, zerosp};
        AstNodeStmt* const bodysp = nodep->stmtsp();
        if (bodysp) bodysp->unlinkFrBackWithNext();
        FileLine* const flp = nodep->fileline();
        AstLoop* const loopp = new AstLoop{flp};
        loopp->addStmtsp(new AstLoopTest{flp, loopp, condp});
        loopp->addStmtsp(bodysp);
        loopp->addContsp(decp);
        if (!m_unrollFull.isDefault()) loopp->unroll(m_unrollFull);
        m_unrollFull = VOptionBool::OPT_DEFAULT_FALSE;
        beginp->addStmtsp(initsp);
        beginp->addStmtsp(loopp);
        // Replacement AstBegin will be iterated next
        nodep->replaceWith(beginp);
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstLoop* nodep) override {
        if (!m_unrollFull.isDefault()) nodep->unroll(m_unrollFull);
        if (m_modp->hasParameterList() || m_modp->hasGParam()) {
            nodep->fileline()->modifyWarnOff(V3ErrorCode::UNUSEDLOOP, true);
        }
        m_unrollFull = VOptionBool::OPT_DEFAULT_FALSE;
        VL_RESTORER(m_loopp);
        VL_RESTORER(m_loopInc);
        m_loopp = nodep;
        m_loopInc = false;
        iterateAndNextNull(nodep->stmtsp());
        m_loopInc = true;
        iterateAndNextNull(nodep->contsp());
        // Move contsp into stmtsp, no longer needed to keep separately
        if (nodep->contsp()) nodep->addStmtsp(nodep->contsp()->unlinkFrBackWithNext());
    }
    void visit(AstForeach* nodep) override {
        VL_RESTORER(m_loopp);
        m_loopp = nodep;
        iterateAndNextNull(nodep->bodyp());
    }
    void visit(AstReturn* nodep) override {
        iterateChildren(nodep);
        const AstFunc* const funcp = VN_CAST(m_ftaskp, Func);
        if (m_randsequencep) {
            nodep->replaceWith(new AstRSReturn{nodep->fileline()});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        } else if (m_inFork) {
            nodep->v3error("Return isn't legal under fork (IEEE 1800-2023 9.2.3)");
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        } else if (!m_ftaskp) {
            nodep->v3error("Return isn't underneath a task or function (IEEE 1800-2023 12.8)");
        } else if (funcp && !nodep->lhsp() && !funcp->isConstructor()) {
            nodep->v3error(
                "Return underneath a function should have return value (IEEE 1800-2023 12.8)");
        } else if (!funcp && nodep->lhsp()) {
            nodep->v3error("Return underneath a task shouldn't have return value");
        } else {
            if (funcp && nodep->lhsp()) {
                // Set output variable to return value
                nodep->addHereThisAsNext(
                    new AstAssign{nodep->fileline(),
                                  new AstVarRef{nodep->fileline(), funcp->fvarp(), VAccess::WRITE},
                                  nodep->lhsp()->unlinkFrBackWithNext()});
            }
            // Jump to the end of the function call
            AstJumpBlock* const blockp = getJumpBlock(m_ftaskp, false);
            nodep->addHereThisAsNext(new AstJumpGo{nodep->fileline(), blockp});
        }
        nodep->unlinkFrBack();
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstBreak* nodep) override {
        iterateChildren(nodep);
        if (!m_loopp && m_randsequencep) {
            if (m_randsequenceFork) {
                nodep->v3warn(
                    E_UNSUPPORTED,
                    "Unsupported: break inside fork to end a randsequence outside the fork");
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return;
            }
            nodep->replaceWith(new AstRSBreak{nodep->fileline()});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
            return;
        } else if (!m_loopp) {
            nodep->v3error("break isn't underneath a loop (IEEE 1800-2023 12.8)");
        } else if (m_loopp == m_forkLoopp) {
            nodep->v3error("break cannot be used inside fork to control a loop outside the fork"
                           " (IEEE 1800-2023 12.8)");
        } else {
            // Jump to the end of the loop
            AstJumpBlock* const blockp = getJumpBlock(m_loopp, false);
            nodep->addNextHere(new AstJumpGo{nodep->fileline(), blockp});
        }
        nodep->unlinkFrBack();
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstContinue* nodep) override {
        iterateChildren(nodep);
        if (!m_loopp) {
            nodep->v3error("continue isn't underneath a loop (IEEE 1800-2023 12.8)");
        } else if (m_loopp == m_forkLoopp) {
            nodep->v3error("continue cannot be used inside fork to control a loop outside the"
                           " fork (IEEE 1800-2023 12.8)");
        } else {
            // Jump to the end of this iteration
            // If a "for" loop then need to still do the post-loop increment
            AstJumpBlock* const blockp = getJumpBlock(m_loopp, true);
            nodep->addNextHere(new AstJumpGo{nodep->fileline(), blockp});
        }
        nodep->unlinkFrBack();
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstDisable* nodep) override {
        UINFO(8, "   DISABLE " << nodep);
        AstNode* const targetp = nodep->targetp();
        if (!targetp) {
            // Leave one unsupported for V3LinkDot to report after V3Param, if still there then
            if (!nodep->unsupported().empty()) return;
            // Linking errors on the disable target are already reported upstream.
            // Drop this node to avoid cascading into an internal assertion.
            VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
            return;
        }
        if (!nodep->unsupported().empty()
            && (VN_IS(targetp, Fork) || inFunction() || targetMaySuspend(targetp)
                || mayMakeReports(targetp))) {
            nodep->targetp(nullptr);  // Leave it to report, as above
            return;
        }
        if (splitByInstance(nodep)) return;
        if (isAroundRandSequence(targetp)) {
            disableAfterRandSequence(nodep);
            return;
        }
        if (AstTask* const taskp = VN_CAST(targetp, Task)) {
            // Drop it, unless the target can be executing it: the disable is in the target
            // itself, or in a function it calls (calling a task makes the target suspendable)
            if (!isInTarget(taskp) && !inFunction() && !targetMaySuspend(taskp)) {
                VL_DO_DANGLING(pushDeletep(nodep->unlinkFrBack()), nodep);
                return;
            }
            if (stdProcessMissing(nodep)) return;
            AstVar* const processQueuep = getOrCreateTaskDisableQueuep(taskp, nodep->fileline());
            AstStmtExpr* const killStmtp = insertKillStmtp(nodep, processQueuep);

            // process::kill does not terminate the currently running process immediately.
            // If we disable the current task by name from inside itself, jump to its end, or if in
            // a fork in it, to the end of the fork item.
            if (isInTarget(taskp)) {
                AstNode* const branchEndp = innerForkItemEndp(nullptr);
                // Track the fork items too, as some may not have started yet
                if (branchEndp && m_forkTrackedTasks.emplace(taskp).second) {
                    prependNestedForkBranchQueuePushes(taskp, processQueuep, nodep->fileline(),
                                                       false);
                }
                addJumpAfterKill(killStmtp, branchEndp ? branchEndp : taskp);
            }
        } else if (VN_IS(targetp, Fork)) {
            if (stdProcessMissing(nodep)) return;
            handleDisableOnFork(nodep);
        } else if (AstBegin* const beginp = VN_CAST(targetp, Begin)) {
            // A block directly under a procedure or fork item may be a process's outermost
            // scope. Wrap its body before the disable is lowered below, so later passes can tell
            // whether the block ran to its end.
            const bool outermost = isOutermostBlock(beginp);
            if (beginp->stmtsp()) countDisable(nodep, beginp, outermost);
            if (outermost && beginp->stmtsp() && !beginp->user4SetOnce()) {
                // Relinked, as the body may be under iteration
                VNRelinker relinker;
                AstNodeStmt* const stmtsp = beginp->stmtsp()->unlinkFrBackWithNext(&relinker);
                relinker.relink(new AstDisableTargetBody{beginp->fileline(), stmtsp});
            }
            if (isInTarget(beginp)) {
                if (!beginp->user3()) {
                    // Jump to the end of the named block
                    AstJumpBlock* const blockp = getJumpBlock(beginp, false);
                    nodep->addNextHere(new AstJumpGo{nodep->fileline(), blockp});
                } else {
                    if (stdProcessMissing(nodep)) return;
                    // Disable inside a fork branch of this named block must also kill the
                    // process running the block, so the block needs a process of its own
                    AstNode* const branchEndp = innerForkItemEndp(beginp);
                    if (branchEndp) needBeginDisableProcess(beginp, nodep->fileline());
                    AstVar* const processQueuep
                        = getOrCreateBeginDisableQueuep(beginp, nodep->fileline());
                    AstStmtExpr* const killStmtp = insertKillStmtp(nodep, processQueuep);

                    // process::kill does not terminate the currently running process immediately.
                    // Jump to the end of the fork item or block it runs to prevent statements
                    // after disable from executing.
                    addJumpAfterKill(killStmtp, branchEndp ? branchEndp : beginp);
                }
            } else if (inFunction() || targetMaySuspend(beginp)) {  // As for a task target
                if (stdProcessMissing(nodep)) return;
                needBeginDisableProcess(beginp, nodep->fileline());
                AstVar* const processQueuep
                    = getOrCreateBeginDisableQueuep(beginp, nodep->fileline());
                insertKillStmtp(nodep, processQueuep);
            }
        } else {
            nodep->v3fatalSrc("Disable linked with node of unhandled type "
                              << targetp->prettyTypeNameQ());
        }
        nodep->unlinkFrBack();
        VL_DO_DANGLING(pushDeletep(nodep), nodep);
    }
    void visit(AstFinish* nodep) override {
        if (nodep->user1SetOnce()) return;  // Process once
        iterateChildren(nodep);
        if (m_inFork) {
            nodep->replaceWith(new AstFinishFork{nodep->fileline()});
            VL_DO_DANGLING(pushDeletep(nodep), nodep);
        } else if (m_randsequencep) {
            // Productions will be tasks of their own, which cannot jump to the end of the process
            // (post-finish), so the process waits there for ever. A task that does not wait
            // otherwise may be called where nothing may wait, so it waits only in a loop around
            // the randsequence, which would go on; elsewhere the randsequence ends.
            FileLine* const flp = nodep->fileline();
            if (v3Global.opt.timing().isSetTrue() && !inFunction() && !m_inCombo && !m_inFinal
                && (!m_ftaskp || m_randsequenceLoopp || targetMaySuspend(m_ftaskp))) {
                FileLine* const waitFlp = new FileLine{flp};
                waitFlp->warnOff(V3ErrorCode::WAITCONST, true);
                nodep->addNextHere(
                    new AstWait{waitFlp, new AstConst{waitFlp, AstConst::BitFalse{}}, nullptr});
            } else if (!m_randsequenceLoopp) {
                nodep->addNextHere(new AstRSBreak{flp});
            } else {
                nodep->v3warn(E_UNSUPPORTED, "Unsupported: $finish in a production of a"
                                             " randsequence in a loop, where the process cannot"
                                             " wait (in a function, a final block, an"
                                             " always_comb or without --timing)");
            }
        } else if (m_loopp) {
            // Jump to the end of the loop (post-finish)
            AstJumpBlock* const blockp = getJumpBlock(m_loopp, false);
            nodep->addNextHere(new AstJumpGo{nodep->fileline(), blockp});
        }
    }
    void visit(AstVarRef* nodep) override {
        if (m_loopInc && nodep->varp()) nodep->varp()->usedLoopIdx(true);
    }
    void visit(AstConst*) override {}
    void visit(AstNode* nodep) override { iterateChildren(nodep); }

public:
    // CONSTRUCTORS
    explicit LinkJumpVisitor(AstNetlist* nodep) {
        // No fork item is a disable wrapper yet, as they are made by the visit
        nodep->foreach([&](const AstNode* np) {
            if (const AstNodeProcedure* const procp = VN_CAST(np, NodeProcedure)) {
                addProcessBegins(procp->stmtsp());
            } else if (const AstForkItem* const itemp = VN_CAST(np, ForkItem)) {
                addProcessBegins(itemp->stmtsp());
            }
        });
        iterate(nodep);
        // Make the processes after the visit, so it does not move statements being visited.
        // Inner processes first, as moving jumps out of them adds jumps to the outer ones.
        std::vector<std::pair<int, size_t>> depths;  // Depth and index of each
        {
            LinkJumpDepths nodeDepths;
            for (size_t i = 0; i < m_disableProcesses.size(); ++i) {
                depths.emplace_back(nodeDepths.depth(m_disableProcesses[i].first), i);
            }
            m_aboveSteps += nodeDepths.steps();
        }
        std::stable_sort(depths.begin(), depths.end(),
                         [](const std::pair<int, size_t>& a, const std::pair<int, size_t>& b) {
                             return a.first > b.first;
                         });
        for (const auto& itr : depths) {
            makeDisableProcess(m_disableProcesses[itr.second].first,
                               m_disableProcesses[itr.second].second);
        }
    }
    ~LinkJumpVisitor() override {
        V3Stats::addStatSum("LinkJump, Nodes walked past finding nodes above",
                            static_cast<double>(m_aboveSteps));
        V3Stats::addStatSum("LinkJump, Nodes walked finding outermost blocks",
                            static_cast<double>(m_outermostSteps));
        V3Stats::addStat("Link jump, blocks searched for deferred reports", m_statSearched);
    }
};

//######################################################################
// Task class functions

void V3LinkJump::linkJump(AstNetlist* nodep) {
    UINFO(2, __FUNCTION__ << ":");
    { LinkJumpVisitor{nodep}; }  // Destruct before checking
    V3Global::dumpCheckGlobalTree("linkjump", 0, dumpTreeEitherLevel() >= 3);
}
