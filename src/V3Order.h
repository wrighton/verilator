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

#ifndef VERILATOR_V3ORDER_H_
#define VERILATOR_V3ORDER_H_

#include "config_build.h"
#include "verilatedos.h"

#include <functional>
#include <set>
#include <vector>

class AstCFunc;
class AstVarScope;

namespace V3Sched {
class ProcessList;
class CovergroupRefBindings;
class TriggerKit;
class VirtIfaceClockedReads;
};  // namespace V3Sched

//============================================================================

namespace V3Order {

// The external triggers of a variable, if any. Variables with the same have the same address.
using ExternalTriggersProvider = std::function<const std::set<uint32_t>*(const AstVarScope*)>;

AstCFunc* order(const std::vector<V3Sched::ProcessList*>& logic,  //
                const V3Sched::TriggerKit& trigKit,  //
                AstVarScope* trigVscp,  //
                const V3Sched::CovergroupRefBindings& cgRefBindings,  //
                const V3Sched::VirtIfaceClockedReads& vifReads,  //
                const string& tag,  //
                bool parallel,  //
                bool slow,  //
                const ExternalTriggersProvider& externalTriggers) VL_MT_DISABLED;

// Order combinational logic, running all of it unconditionally
AstCFunc* orderUntriggered(const std::vector<V3Sched::ProcessList*>& logic,  //
                           const V3Sched::CovergroupRefBindings& cgRefBindings,  //
                           const V3Sched::VirtIfaceClockedReads& vifReads,  //
                           const string& tag) VL_MT_DISABLED;

};  // namespace V3Order

#endif  // Guard
