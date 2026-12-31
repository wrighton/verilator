// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include <verilated.h>

#include VM_PREFIX_INCLUDE

#include <array>
#include <cstdint>
#include <cstdio>
#include <memory>

using Words = std::array<uint32_t, 6>;

static constexpr uint32_t DIV = 51329;
static int s_errors = 0;
#define CHECK(got, exp) \
    do { \
        if (uint32_t(got) != uint32_t(exp)) { \
            std::printf("%%Error: %s:%d: got %u, expected %u\n", __FILE__, __LINE__, \
                        uint32_t(got), uint32_t(exp)); \
            ++s_errors; \
        } \
    } while (false)

// x % DIV, by 16 bits at once
static uint32_t modDiv(const Words& x) {
    uint64_t part = 0;
    for (int i = 11; i >= 0; --i) {
        part = (part << 16) | ((x[i / 2] >> (i % 2 * 16)) & 0xffff);
        part %= DIV;
    }
    return static_cast<uint32_t>(part);
}

// The outputs expected, from the inputs
struct Expected final {
    uint32_t rem = 0;
    bool clk = false;
    bool en = false;
    uint32_t edges = 0;
    uint32_t sum = 0;
    uint32_t lsb_edges = 0;
    void step(bool newClk, uint32_t newRem) {
        if ((newRem & 1) && !(rem & 1)) ++lsb_edges;
        if (newClk && !clk && en) {
            ++edges;
            sum += newRem;
        }
        rem = newRem;
        clk = newClk;
        if (!clk) en = rem < DIV / 2;
    }
};

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    Words x{};
    Words y{};
    uint32_t seed = 12345;
    const auto next = [&seed]() { return seed = seed * 1103515245U + 12345U + (seed >> 16); };
    const auto apply = [&](bool clk, bool sel) {
        topp->clk = clk;
        topp->sel = sel;
        for (int i = 0; i < 6; ++i) {
            topp->x[i] = x[i];
            topp->y[i] = y[i];
        }
        topp->eval();
        contextp->timeInc(1);
    };
    Expected expected;
    for (uint32_t& word : x) word = next();
    apply(false, false);
    expected.step(false, modDiv(x));
    CHECK(topp->rem, expected.rem);
    expected.lsb_edges = topp->lsb_edges;  // Whether the first value is an edge is not checked
    uint32_t nOff = 0;
    for (int cycle = 0; cycle < 400; ++cycle) {
        const bool sel = cycle / 7 % 2;
        Words& read = sel ? y : x;
        Words& unread = sel ? x : y;
        const Words saved = read;
        // With clk low, change what is not read, and none, one bit or all of what is read, or
        // all of it and back
        for (uint32_t& word : unread) word = next();
        if (cycle % 5 == 1) read[cycle % 6] ^= 1U << (cycle % 32);
        if (cycle % 5 == 2) {
            for (uint32_t& word : read) word = next();
        }
        apply(false, sel);
        expected.step(false, modDiv(read));
        CHECK(topp->rem, expected.rem);
        if (cycle % 5 == 3) {
            for (uint32_t& word : read) word = next();
            apply(false, sel);
            expected.step(false, modDiv(read));
            CHECK(topp->rem, expected.rem);
            read = saved;
            apply(false, sel);
            expected.step(false, modDiv(read));
            CHECK(topp->rem, expected.rem);
        }
        if (!expected.en) ++nOff;
        apply(true, sel);
        expected.step(true, modDiv(read));
        CHECK(topp->rem, expected.rem);
        CHECK(topp->edges, expected.edges);
        CHECK(topp->sum, expected.sum);
        // With clk high
        if (cycle % 4 == 2) {
            read[0] += 7;
            apply(true, sel);
            expected.step(true, modDiv(read));
            CHECK(topp->rem, expected.rem);
        }
        CHECK(topp->edges, expected.edges);
        CHECK(topp->lsb_edges, expected.lsb_edges);
        if (s_errors > 10) break;
    }
    CHECK(nOff > 80 && expected.edges > 80 && expected.lsb_edges > 80, true);
    topp->final();
    if (!s_errors) std::printf("*-* All Finished *-*\n");
    return s_errors ? 1 : 0;
}
