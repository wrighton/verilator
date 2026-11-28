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

#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

class AstClass;
class AstFunc;
class AstMemberRef;
class AstNetlist;
class AstNodeDType;
class AstNodeModule;
class AstVar;

class VMemberMap;

// The functions V3Randomize::getCreateHandleFunc makes in one randomization of the netlist, by
// class and the variables on the path, and the number of them in each family of classes, which
// names them
class V3RandomizeHandleFuncs final {
    friend class V3Randomize;
    using Key = std::pair<const AstClass*, std::vector<const AstVar*>>;
    struct KeyHash final {
        size_t operator()(const Key& key) const {
            size_t hash = std::hash<const void*>{}(key.first);
            for (const AstVar* const varp : key.second) {
                hash = hash * 31 + std::hash<const void*>{}(varp);
            }
            return hash;
        }
    };
    std::unordered_map<Key, AstFunc*, KeyHash> m_funcps;  // Looked up, never iterated
    std::unordered_map<const AstClass*, size_t> m_counts;  // By base-most class; looked up only
};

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
    // Handles on a path from which its null checks read the object through getCreateHandleFunc:
    // below, checking each handle from the variable takes less code than the functions of a path
    // no other read shares
    static constexpr size_t HANDLE_FUNC_MIN = 8;
    // Function of classp returning the object of handle pathp, a member read through the class
    // handles of a path from a member variable of classp, or null if a handle on the path is
    // null; nullptr if pathp is not such a path
    static AstFunc* getCreateHandleFunc(VMemberMap& memberMap, V3RandomizeHandleFuncs& handleFuncs,
                                        AstClass* classp, AstMemberRef* pathp) VL_MT_DISABLED;
};

#endif  // Guard
