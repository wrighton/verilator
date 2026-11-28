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

#include <unordered_set>

class AstClass;
class AstFunc;
class AstNetlist;
class AstNodeDType;
class AstNodeModule;
class AstVar;

class VMemberMap;

class V3Randomize final {
public:
    static void randomizeNetlist(AstNetlist* nodep) VL_MT_DISABLED;

    // Whether a rand member of this type of the objects of a rand handle array is a variable of
    // the solve of an object holding the array that solves the objects' value members: a
    // fixed-size unpacked array of integral values
    static bool isSolverElemArray(const AstNodeDType* dtypep);
    // The variables the constraints of nodep read, inline ones included, before their lowering
    static void constraintReadVars(AstNetlist* nodep, std::unordered_set<const AstVar*>& readpsr);
    static AstFunc* newRandomizeFunc(VMemberMap& memberMap, AstClass* nodep,
                                     const std::string& name = "randomize",
                                     bool allowVirtual = true,
                                     bool childDType = false) VL_MT_DISABLED;
    static AstFunc* newRandomizeStdFunc(AstNodeModule* nodep,
                                        const std::string& name) VL_MT_DISABLED;
    static AstFunc* newSRandomFunc(VMemberMap& memberMap, AstClass* nodep) VL_MT_DISABLED;
};

#endif  // Guard
