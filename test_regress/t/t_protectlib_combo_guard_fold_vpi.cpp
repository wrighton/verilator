// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************

// The output of a library that is not evaluated again for unchanged inputs follows a register in
// it that the VPI writes, and new inputs, in any order

#include "verilated.h"
#include "verilated_vpi.h"

#include VM_PREFIX_INCLUDE

#include <cstdint>
#include <iostream>
#include <memory>

namespace {

class Bench final {
    VerilatedContext m_context;
    std::unique_ptr<VM_PREFIX> m_modelp;
    vpiHandle m_maskp = nullptr;
    uint32_t m_mask = 0xffff0000;  // Due value of the register
    int m_errors = 0;

    // Due value of the output, from the number of the bits taken in the even and odd steps
    uint32_t due() const {
        int taken[2] = {1, 0};
        for (int n = 0; n < 96; ++n) {
            if ((m_modelp->word >> (n * 7 % 32)) & (m_mask >> (n % 32)) & 1) ++taken[n % 2];
        }
        return (m_modelp->word >> 30) << 2 | (taken[1] % 2) << 1 | (taken[0] % 2);
    }

public:
    Bench(int argc, char** argv) {
        m_context.commandArgs(argc, argv);
        m_modelp = std::make_unique<VM_PREFIX>(&m_context);
        m_modelp->clk = 0;
        m_modelp->take = 0;
        m_modelp->word = 0;
        m_modelp->eval();
        static char s_name[] = "TOP.t.folding.mask";
        m_maskp = vpi_handle_by_name(s_name, nullptr);
        expect("handle", m_maskp != nullptr, true);
    }
    ~Bench() {
        if (m_maskp) vpi_release_handle(m_maskp);
        m_modelp->final();
    }
    void expect(const char* whatp, uint32_t got, uint32_t exp) {
        if (got == exp) return;
        std::cout << "%Error: " << whatp << ": got=" << got << " exp=" << exp << std::endl;
        ++m_errors;
    }
    // Evaluate, the second time with nothing changed
    void settle() {
        for (int i = 0; i < 2; ++i) {
            m_modelp->eval();
            expect("folded", m_modelp->folded, due());
        }
    }
    void writeMask(uint32_t mask) {
        s_vpi_vecval bits;
        bits.aval = mask;
        bits.bval = 0;
        s_vpi_value value;
        value.format = vpiVectorVal;
        value.value.vector = &bits;
        vpi_put_value(m_maskp, &value, nullptr, vpiNoDelay);
        m_mask = mask;
    }
    void checkMask() {
        s_vpi_value value;
        value.format = vpiVectorVal;
        vpi_get_value(m_maskp, &value);
        expect("mask", value.value.vector[0].aval, m_mask);
    }
    void word(uint32_t value) { m_modelp->word = value; }
    void clock(bool take) {
        m_modelp->take = take;
        m_modelp->clk = 1;
        if (take) m_mask = m_modelp->word;
        settle();
        m_modelp->clk = 0;
        settle();
        checkMask();
    }
    int errors() const { return m_errors; }
    bool usable() const { return m_maskp; }
};

}  // namespace

int main(int argc, char** argv) {
    Bench bench{argc, argv};
    if (!bench.usable()) return 1;
    uint32_t random = 0x6b8b4567;
    const auto next = [&random]() { return random = random * 1103515245U + 12345U; };
    for (int round = 0; round < 50; ++round) {
        // Each way to change the output by itself, then two at once
        bench.writeMask(next());
        bench.settle();
        bench.word(next());
        bench.settle();
        bench.clock(round % 3 == 0);
        bench.word(next());
        bench.writeMask(next());
        bench.settle();
    }
    if (bench.errors()) return 10;
    std::cout << "*-* All Finished *-*" << std::endl;
    return 0;
}
