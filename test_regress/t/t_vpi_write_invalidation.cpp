// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilated.h"
#include "verilated_vpi.h"

#include "TestCheck.h"

#include <cstdio>
#include <memory>
#include VM_PREFIX_INCLUDE
#include VM_PREFIX_ROOT_INCLUDE
#define T_STR2(x) #x
#define T_STR(x) T_STR2(x)
#define T_CAT2(a, b) a##b
#define T_CAT(a, b) T_CAT2(a, b)
#include T_STR(T_CAT(VM_PREFIX, __Syms).h)
#include T_STR(T_CAT(VM_PREFIX, __Dpi).h)

// With -fvpi-write-invalidation (TEST_INVAL=1) the readers of variables written only through the
// VPI run when the VPI wrote into the model; without it they run at every evaluation. All values
// printed are the same either way.

int errors = 0;
static VM_PREFIX* s_topp = nullptr;
static int s_counts[4] = {};
static int s_step = 0;

extern "C" int count(int which, int value) {
    ++s_counts[which];
    return value;
}

static void put(const char* namep, int value, int flags);

static bool s_poked = false;
extern "C" void poke_pair(int value) {
    if (s_poked) return;
    s_poked = true;
    put("top.t.pubA2", value, vpiNoDelay);
    put("top.t.pubB2", value, vpiNoDelay);
}

static vpiHandle handle(const char* namep) {
    const vpiHandle h = vpi_handle_by_name(const_cast<PLI_BYTE8*>(namep), nullptr);
    if (!h) {
        printf("%%Error: cannot find %s\n", namep);
        exit(1);
    }
    return h;
}

static void put(const char* namep, int value, int flags) {
    const vpiHandle h = handle(namep);
    s_vpi_value v;
    v.format = vpiIntVal;
    v.value.integer = value;
    vpi_put_value(h, &v, nullptr, flags);
    vpi_release_handle(h);
}

static int get(const char* namep) {
    const vpiHandle h = handle(namep);
    s_vpi_value v;
    v.format = vpiIntVal;
    vpi_get_value(h, &v);
    vpi_release_handle(h);
    return v.value.integer;
}

static QData epoch() { return s_topp->rootp->vlSymsp->__Vm_vpiWriteEpoch; }

// Evaluate, print the outputs, and check how often the readers ran: 'top' is whether the reader
// of a variable written only through the VPI runs with the option, 'cpp' that of the variable C++
// may write, which runs at every evaluation
static void step(const char* whatp, bool top) {
    int prev[4];
    for (int i = 0; i < 4; ++i) prev[i] = s_counts[i];
    s_topp->eval();
    VM_PREFIX* const t = s_topp;
    printf("[%d] %-22s top=%d a=%d b=%d wide=%d arr=%d cpp=%d force=%d dpi=%d time=%d keep=%d "
           "dep=%d part=%d flat=%d wr=%d trig=%d help=%d cls=%d pair=%d hold=%d loop=%d feed=%d "
           "mix=%d seed=%d ref=%d cyc=%d\n",
           s_step++, whatp, t->obsTop, t->obsA, t->obsB, t->obsWide, t->obsArr, t->obsCpp,
           t->obsForce, t->obsDpi, t->obsTime, t->obsKeep, t->obsDep, t->obsPart, t->obsFlat,
           t->obsWr, t->obsTrig, t->obsHelp, t->obsCls, t->obsPair, t->obsHold, t->obsLoop,
           t->obsFeed, t->obsMix, t->obsSeed, t->obsRef, t->obsCyc);
    // Each reader computes from its variable's current value
    TEST_CHECK_EQ(t->obsTop, get("top.t.pubTop") * 3 + 1);
    TEST_CHECK_EQ(t->obsA, get("top.t.u_a.pubSub") + 1);
    TEST_CHECK_EQ(t->obsB, get("top.t.u_b.pubSub") + 2);
    TEST_CHECK_EQ(t->obsTime, get("top.t.pubTime") + static_cast<int>(t->contextp()->time()));
#ifdef TEST_COUNTS
    const int ranTop = s_counts[0] - prev[0];
    const int ranCpp = s_counts[3] - prev[3];
    TEST_CHECK_EQ(ranTop, (top || !TEST_INVAL) ? 1 : 0);
    // Sibling instances of one model: a write through the VPI into the model runs both
    TEST_CHECK_EQ(s_counts[1] - prev[1], ranTop);
    TEST_CHECK_EQ(s_counts[2] - prev[2], ranTop);
    TEST_CHECK_EQ(ranCpp, 1);
#endif
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    contextp->randSeed(17);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get(), "top"}};
    s_topp = topp.get();

    topp->clk = 0;
    topp->in = 1;
    topp->inEff = 0;
    topp->eval();
    step("quiet", false);

    // Test: a write through the VPI, then evaluations without a write (cached results)
    QData e = epoch();
    put("top.t.pubTop", 11, vpiNoDelay);
    TEST_CHECK_EQ(epoch(), e + 1);
    step("put pubTop", true);
    step("quiet", false);
    put("top.t.pubTop", 11, vpiNoDelay);  // The same value
    step("put same pubTop", true);

    // Test: sibling instances, each written in turn
    int before[2] = {s_counts[1], s_counts[2]};
    put("top.t.u_a.pubSub", 21, vpiNoDelay);
    step("put u_a.pubSub", true);
#ifdef TEST_HIER_COUNTS
    // Each hierarchical block is its own model: only the one written runs its reader
    TEST_CHECK_EQ(s_counts[1] - before[0], 1);
    TEST_CHECK_EQ(s_counts[2] - before[1], 0);
#endif
    before[0] = s_counts[1];
    before[1] = s_counts[2];
    put("top.t.u_b.pubSub", 22, vpiNoDelay);
    step("put u_b.pubSub", true);
#ifdef TEST_HIER_COUNTS
    TEST_CHECK_EQ(s_counts[1] - before[0], 0);
    TEST_CHECK_EQ(s_counts[2] - before[1], 1);
#endif
    before[0] = s_counts[1];
    before[1] = s_counts[2];
    step("quiet", false);
#ifdef TEST_HIER_COUNTS
    TEST_CHECK_EQ(s_counts[1] - before[0], 0);
    TEST_CHECK_EQ(s_counts[2] - before[1], 0);
#endif

    // Test: a wide value and an unpacked array
    {
        const vpiHandle h = handle("top.t.pubWide");
        s_vpi_vecval vec[3] = {{0x12345678, 0}, {0x0, 0}, {0x40000000, 0}};
        s_vpi_value v;
        v.format = vpiVectorVal;
        v.value.vector = vec;
        vpi_put_value(h, &v, nullptr, vpiNoDelay);
        vpi_release_handle(h);
    }
    step("put pubWide", true);
    {
        const vpiHandle h = handle("top.t.pubArr");
        PLI_INT32 vals[4] = {10, 20, 30, 40};
        s_vpi_arrayvalue av;
        av.format = vpiIntVal;
        av.flags = 0;
        av.value.integers = vals;
        PLI_INT32 index[1] = {0};
        e = epoch();
        vpi_put_value_array(h, &av, index, 4);
        TEST_CHECK_EQ(epoch(), e + 1);
        vpi_release_handle(h);
    }
    step("put_array pubArr", true);

    // Test: an inertial write, applied by VerilatedVpi::doInertialPuts()
    e = epoch();
    put("top.t.pubTop", 33, vpiInertialDelay);
    TEST_CHECK_EQ(epoch(), e);
    step("inertial pending", false);
    VerilatedVpi::doInertialPuts();
    TEST_CHECK_EQ(epoch(), e + 1);
    step("inertial applied", true);

    // Test: force and release through the VPI
    put("top.t.pubForce", 60, vpiForceFlag);
    step("force pubForce", true);
    put("top.t.pubForce", 0, vpiReleaseFlag);
    step("release pubForce", true);
    put("top.t.pubForce", 61, vpiNoDelay);
    step("put pubForce", true);

    // Test: a DPI export writing a public variable
    svSetScope(svGetScopeFromName("top.t"));
    set_dpi(70);
    step("dpi set_dpi", false);

    // Test: a DPI export writing through a function it calls
    set_help(30);
    step("dpi set_help", false);

    // Test: a DPI export writing, through a class method, a private variable read together with
    // a variable only the VPI writes
    set_priv(40);
    step("dpi set_priv", false);

    // Test: C++ writing a variable a class method writes through a reference argument
    topp->rootp->t->pubRef = 77;
    step("cpp pubRef", false);

    // Test: a change of the random seed
    contextp->randSeed(40);
    step("seed 40", false);

    // Test: C++ writing a variable declared public
    topp->rootp->t->pubCpp = 50;
    step("cpp pubCpp", false);

    // Test: C++ writing a variable declared public_flat
    topp->rootp->t->pubFlat = 51;
    step("cpp pubFlat", false);

    // Test: C++ depositing into a public variable logic writes, which the logic overwrites
    topp->rootp->t->pubWr = 52;
    step("cpp pubWr", false);

    // Test: logic with an effect, at every evaluation
    put("top.t.pubEff", 3, vpiNoDelay);
    step("put pubEff", true);
    step("quiet", false);
    put("top.t.pubEff", 0, vpiNoDelay);
    step("put pubEff 0", true);
    topp->inEff = 4;
    step("in inEff", false);
    step("quiet", false);
    topp->inEff = 0;
    step("in inEff 0", false);

    // Test: logic reading the time
    contextp->timeInc(5);
    step("time +5", false);
    contextp->timeInc(5);
    step("time +5", false);

    // Test: logic that keeps state
    put("top.t.u_keep.pubKeep", 2, vpiNoDelay);
    step("put pubKeep", true);
    step("quiet", false);
    put("top.t.u_keep.pubKeep", 0, vpiNoDelay);
    step("put pubKeep 0", true);
    step("quiet", false);
    put("top.t.u_part.pubPart", 1, vpiNoDelay);
    step("put pubPart", true);
    step("quiet", false);
    put("top.t.u_part.pubPart", 0, vpiNoDelay);
    step("put pubPart 0", true);

    // Test: a deposit into a variable the design writes from an input
    put("top.t.pubDep", 99, vpiNoDelay);
    step("deposit pubDep", true);
    step("quiet", false);
    topp->in = 5;
    step("in in", false);
    put("top.t.pubDep", 98, vpiNoDelay);
    step("deposit pubDep", true);

    // Test: clocked logic reading a variable written only through the VPI
    for (int i = 0; i < 2; ++i) {
        topp->clk = 1;
        contextp->timeInc(1);
        step("posedge", false);
        topp->clk = 0;
        contextp->timeInc(1);
        step("negedge", false);
    }

    // Test: a DPI import writing two variables through the VPI during an evaluation. Which
    // readers see the writes in that evaluation depends on their order, with the option on and
    // off alike; all see them in the next one.
    put("top.t.pubGo", 1, vpiNoDelay);
    topp->eval();
    step("after poke", false);

    // Test: a variable read together with a member of a class object, at every evaluation
    put("top.t.pubHold", 5, vpiNoDelay);
    step("put pubHold", true);

    // Test: a loop bound
    put("top.t.pubN", 7, vpiNoDelay);
    step("put pubN", true);

    // Test: a variable feeding logic with an effect, at every evaluation
    put("top.t.pubFeed", 9, vpiNoDelay);
    step("put pubFeed", true);

    // Test: the write count wraps around
    topp->rootp->vlSymsp->__Vm_vpiWriteEpoch = ~0ULL - 1;
    step("epoch near wrap", true);
    put("top.t.pubTop", 44, vpiNoDelay);
    TEST_CHECK_EQ(epoch(), ~0ULL);
    step("put pubTop", true);
    put("top.t.pubTop", 45, vpiNoDelay);
    TEST_CHECK_EQ(epoch(), 0ULL);
    step("put pubTop wrapped", true);
    step("quiet", false);

    // Test: documented contract. With the option, a direct C++ write of a variable written only
    // through the VPI is not seen until the next write through the VPI into the model
    topp->rootp->t->pubTop = 55;
    topp->eval();
    TEST_CHECK_EQ(topp->obsTop, TEST_INVAL ? 45 * 3 + 1 : 55 * 3 + 1);
    put("top.t.u_keep.pubKeep", 0, vpiNoDelay);
    step("cpp pubTop, then put", true);

    topp->final();
    printf("*-* All Finished *-*\n");
    return errors ? 10 : 0;
}
