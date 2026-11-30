// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Propagate constants across AST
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

#ifndef VERILATOR_V3CONST_H_
#define VERILATOR_V3CONST_H_

#include "config_build.h"
#include "verilatedos.h"

#include "V3Ast.h"

//============================================================================

class V3Const final {
public:
    static void constifyParamsEdit(AstNode* nodep) VL_MT_DISABLED;
    static void constifyParamsNoWarnEdit(AstNode* nodep) VL_MT_DISABLED;
    static void constifyGenerateParamsEdit(AstNode* nodep) VL_MT_DISABLED;
    // Only do constant pushing, without removing dead logic
    static void constifyAllLive(AstNetlist* nodep) VL_MT_DISABLED;
    // Everything that's possible
    static void constifyAll(AstNetlist* nodep) VL_MT_DISABLED;
    // Also, warn
    static void constifyAllLint(AstNetlist* nodep) VL_MT_DISABLED;
    // C++ datatypes
    static void constifyCpp(AstNetlist* nodep) VL_MT_DISABLED;
    // Only the current node and lower
    // Return new node that may have replaced nodep
    static AstNode* constifyEditCpp(AstNode* nodep) VL_MT_DISABLED;
    static AstNodeExpr* constifyEditCpp(AstNodeExpr* exprp) VL_MT_DISABLED {
        return VN_AS(constifyEditCpp(static_cast<AstNode*>(exprp)), NodeExpr);
    }
    // Only the current node and lower
    // Return new node that may have replaced nodep
    static AstNode* constifyEdit(AstNode* nodep) VL_MT_DISABLED;
    static AstNodeExpr* constifyEdit(AstNodeExpr* exprp) VL_MT_DISABLED {
        return VN_AS(constifyEdit(static_cast<AstNode*>(exprp)), NodeExpr);
    }
    // Only the current node and lower, with special SenTree optimization
    // Return new node that may have replaced nodep
    static AstNode* constifyExpensiveEdit(AstNode* nodep) VL_MT_DISABLED;
    // Append the leaves of a value to 'termps' leftmost first, as its generic stream takes them
    // (IEEE 1800-2023 11.4.14.1): the elements and members of an unpacked array or struct, those
    // of a constant array, or else selected from copies of it that warn if impure and
    // 'warnImpure', else the value itself, as its 64 bits if a real and 'packReal'
    static void collectFixedAggregateTerms(VNDeleter& deleter, AstNodeExpr* fromp,
                                           std::vector<AstNodeExpr*>& termps, bool packReal,
                                           bool warnImpure = true) VL_MT_DISABLED;
    // Return the re-ordering with which a '<<' stream target unpacks the bits it takes from its
    // source (IEEE 1800-2023 11.4.14.3), given 'streamp', the re-ordering that packs them
    static AstNodeExpr* makeStreamUnpack(AstStreamL* streamp) VL_MT_DISABLED;
    // Return the width of the whole elements in which a queue or dynamic array stream target
    // takes all of its source (IEEE 1800-2023 11.4.14.4, 6.24.3): those of its first dimension
    // that is not a queue or dynamic array, or 0 if they are not of a fixed size
    static int streamWholeWidth(const AstNodeDType* dtypep) VL_MT_DISABLED;
};

#endif  // Guard
