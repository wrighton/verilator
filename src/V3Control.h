// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
// DESCRIPTION: Verilator: Verilator Control Files (.vlt) handling
//
// Code available from: https://verilator.org
//
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2010-2026 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************

#ifndef VERILATOR_V3CONFIG_H_
#define VERILATOR_V3CONFIG_H_

#include "config_build.h"
#include "verilatedos.h"

#include "V3Ast.h"
#include "V3Error.h"
#include "V3FileLine.h"
#include "V3Mutex.h"

//######################################################################

class V3Control final {
public:
    struct FsmRegisterWrapper final {
        string moduleName;
        string d;
        string q;
        string clock;
        string reset;
        string resetValue;
    };

    enum class VarSpecKind : uint8_t {
        PARAM,  // Select only matching parameters
        PORT,  // Select only matching ports
        VAR  // Select any matching AstVar (including params and ports)
    };

    static void addCaseFull(const string& file, int lineno);
    static void addCaseParallel(const string& file, int lineno);
    static void addCoverageBlockOff(const string& file, int lineno);
    static void addCoverageBlockOff(const string& module, const string& blockname);
    static void addHierWorkers(FileLine* fl, const string& model, int workers);
    static void addFsmRegisterWrapper(FileLine* fl, const string& module, const string& d,
                                      const string& q, const string& clock, const string& reset,
                                      const string& resetValue);
    static void addIgnore(V3ErrorCode code, bool on, const string& filename, int min, int max);
    static void addIgnoreMatch(V3ErrorCode code, const string& filename, const string& contents,
                               const string& match);
    static void addInline(FileLine* fl, const string& module, const string& ftask, bool on);
    static void addModulePragma(const string& module, VPragmaType pragma);
    static void addThreadsGroupWorkers(FileLine* fl, const string& module, uint32_t instances,
                                       uint32_t threads, AstNodeExpr* workersp);
    static void addProfileData(FileLine* fl, const string& hierDpi, uint64_t cost);
    static void addProfileData(FileLine* fl, const string& model, const string& key,
                               uint64_t cost);
    // Runtime effect summary flags recorded for a verilator_lib module's eval
    static constexpr uint8_t LIB_EFFECT_KNOWN = 1U << 0;
    static constexpr uint8_t LIB_EFFECT_SIDE_EFFECT = 1U << 1;
    static constexpr uint8_t LIB_EFFECT_FOREIGN = 1U << 2;
    static constexpr uint8_t LIB_EFFECT_CONTEXT_DPI = 1U << 3;
    static constexpr uint8_t LIB_EFFECT_PUBLIC = 1U << 4;
    static constexpr uint8_t LIB_EFFECT_ENDS_TIME_STEP = 1U << 5;
    static constexpr uint8_t LIB_EFFECT_LATE = 1U << 6;
    static constexpr uint8_t LIB_EFFECT_ASSERT_CTL = 1U << 7;
    static constexpr uint8_t LIB_EFFECT_ALL = (1U << 8) - 1U;
    static void addVerilatorLibEffects(FileLine* fl, const string& module, const V3Number& num);
    static void markVerilatorLibEffectsUnknown(const string& module);
    static uint8_t getVerilatorLibEffects(const AstNodeModule* modp);
    static void addScopeTraceOn(bool on, const string& scope, int levels);
    static void addVarAttr(FileLine* fl, const string& module, const string& ftask,
                           VarSpecKind kind, const string& pattern, VAttrType type,
                           AstSenTree* nodep);

    static void applyCase(AstCase* nodep);
    static void applyCoverageBlock(AstNodeModule* modulep, AstBegin* nodep);
    static void applyCoverageBlock(AstNodeModule* modulep, AstGenBlock* nodep);
    static void applyFTask(AstNodeModule* modulep, AstNodeFTask* ftaskp);
    static void applyIgnores(FileLine* filelinep);
    // Add the statistics of the lookups of the rules
    static void addStats();
    static void applyModule(AstNodeModule* modulep);
    static void applyVarAttr(const AstNodeModule* modulep, const AstNodeFTask* ftaskp,
                             AstVar* varp);

    static int getHierWorkers(const string& model);
    static FileLine* getHierWorkersFileLine(const string& model);
    static const FsmRegisterWrapper* getFsmRegisterWrapper(const string& module);
    static uint64_t getProfileData(const string& hierDpi);
    static uint64_t getProfileData(const string& model, const string& key);
    static FileLine* getProfileDataFileLine();
    static bool getScopeTraceOn(const string& scope);
    // Whether the module is a threads_group at --threads: always without -workers lists,
    // else only at the thread counts they name
    static bool isThreadsGroupAtThreads(const AstNodeModule* modulep);
    // Set the worker of threads_group instances, given all scopes in hierarchy order
    static void applyThreadsGroupWorkers(const std::vector<AstScope*>& scopes);

    static void contentsPushText(const string& text);

    static bool containsMTaskProfileData();
    static uint64_t getCurrentHierBlockCost();

    static bool waive(const FileLine* filelinep, V3ErrorCode code, const string& message);

    static void selfTest();
};

#endif  // Guard
