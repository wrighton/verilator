// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Add Unknown assigns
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

#ifndef VERILATOR_V3TRISTATE_H_
#define VERILATOR_V3TRISTATE_H_

#include "config_build.h"
#include "verilatedos.h"

#include <map>
#include <memory>
#include <string>
#include <tuple>
#include <unordered_map>
#include <unordered_set>
#include <vector>

class AstNetlist;
class AstVar;

//============================================================================

// Ports every instance of which connects a value carried from an inout port, found by
// V3Tristate::prepareForcePorts before constants fold the expressions carrying them, for
// V3Tristate::tristateAll: input ports that do not collapse with their connections, and inout
// ports that keep the lowering of an ordinary port when forced
class V3TristateForcePorts final {
public:
    std::unordered_set<const AstVar*> inputps;
    std::unordered_set<const AstVar*> inoutps;
    std::unordered_set<const AstVar*> sideps;  // Of those, kept off by a side effect select
    // Input ports whose force value may change with the nets they would be one net with
    std::unordered_set<const AstVar*> feedbackps;
    // When their force values were checked: the number of plain connections of input and inout
    // ports, as port and net; the number of force values of input ports, as port, variable, and
    // hierarchical path and place of the force; and the forced nets and their connections
    std::map<std::pair<const AstVar*, const AstVar*>, size_t> plainPins;
    std::map<std::tuple<const AstVar*, const AstVar*, std::string>, size_t> forceValues;
    std::unordered_set<const AstVar*> forcedNets;
    // A force or release other than in a task or function names an inout port of an interface,
    // which without support for that is reported; else such ports are lowered as without it
    bool ifaceForces = false;
    // With ifaceForces, inout ports of interfaces left out of inoutps as relays share their nets
    std::unordered_set<const AstVar*> relayInoutps;
    // Connections marked forced only for the forces of ports eligible before constant folding
    std::unordered_set<AstVar*> markedps;
    // The variables each check of the force values of an input port relied on not depending
    // on the nets, in sets checks of one force value share; the code reading each variable, by
    // number; and what each code writes
    using VarSets = std::vector<std::shared_ptr<const std::unordered_set<const AstVar*>>>;
    std::unordered_map<const AstVar*, VarSets> queried;
    std::unordered_map<const AstVar*, std::vector<size_t>> readerCodes;
    std::vector<std::vector<const AstVar*>> codeWrites;
};

//============================================================================

class V3Tristate final {
public:
    static void prepareForcePorts(AstNetlist* nodep,
                                  V3TristateForcePorts& forcePorts) VL_MT_DISABLED;
    static void tristateAll(AstNetlist* nodep,
                            const V3TristateForcePorts& forcePorts) VL_MT_DISABLED;
};

#endif  // Guard
