// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Generate randomization procedures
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

#ifndef VERILATOR_V3RANDOMIZE_METHOD_H_
#define VERILATOR_V3RANDOMIZE_METHOD_H_

#include "config_build.h"
#include "verilatedos.h"

class AstClass;
class AstFunc;
class AstNetlist;
class AstNodeDType;
class AstNodeExpr;
class AstNodeModule;
class AstStructSel;

class VMemberMap;

class V3Randomize final {
public:
    static void randomizeNetlist(AstNetlist* nodep) VL_MT_DISABLED;

    static AstFunc* newRandomizeFunc(VMemberMap& memberMap, AstClass* nodep,
                                     const std::string& name = "randomize",
                                     bool allowVirtual = true,
                                     bool childDType = false) VL_MT_DISABLED;
    static AstFunc* newRandomizeStdFunc(AstNodeModule* nodep,
                                        const std::string& name) VL_MT_DISABLED;
    static AstFunc* newSRandomFunc(VMemberMap& memberMap, AstClass* nodep) VL_MT_DISABLED;
    // Whether dtypep holds class handles, as one, or in an array or an unpacked struct
    static bool holdsClassHandles(const AstNodeDType* dtypep) VL_MT_DISABLED;
    // Whether the variable and every member and struct member that exprp, a chain of selects,
    // selects through are rand, so the object it selects is randomized (IEEE 1800-2023 18.4)
    static bool isRandPath(const AstNodeExpr* exprp) VL_MT_DISABLED;
    // The class handle in an unpacked struct that exprp, a chain of member selects, reads
    // through, which selects of rand struct members reach from a rand member variable, as 's.o'
    // of 's.o.v', if its object can be solved with the object holding the struct: its class
    // holds no rand class handles. Else nullptr.
    static const AstStructSel* solvedStructHandlep(const AstNodeExpr* exprp) VL_MT_DISABLED;
    // Name of the handle selp of solvedStructHandlep, the same for each reference to it. It
    // holds the address of the variable, so it only tests membership: nothing is ordered by it.
    static std::string structHandleKey(const AstStructSel* selp) VL_MT_DISABLED;
};

#endif  // Guard
