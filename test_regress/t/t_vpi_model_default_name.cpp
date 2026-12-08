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

#include "verilated.h"
#include "verilated_vpi.h"

#include VM_PREFIX_INCLUDE

#include <cstring>
#include <memory>
#include <set>
#include <string>

// These require the above. Comment prevents clang-format moving them
#include "TestCheck.h"

int errors = 0;
std::set<std::string> visited;  // Full names of the objects reached by iteration

static vpiHandle find(const std::string& name, vpiHandle scopep = nullptr) {
    return vpi_handle_by_name(const_cast<PLI_BYTE8*>(name.c_str()), scopep);
}

static std::string fullName(vpiHandle objp) { return objp ? vpi_get_str(vpiFullName, objp) : ""; }

// Full name of the object found by name, or "" if none
static std::string foundName(const std::string& name, vpiHandle scopep = nullptr) {
    const vpiHandle objp = find(name, scopep);
    const std::string fullname = fullName(objp);
    vpi_release_handle(objp);
    return fullname;
}

static int foundValue(const std::string& name, vpiHandle scopep = nullptr) {
    const vpiHandle objp = find(name, scopep);
    if (!objp) return -1;
    s_vpi_value value;
    value.format = vpiIntVal;
    vpi_get_value(objp, &value);
    vpi_release_handle(objp);
    return value.value.integer;
}

static void putValue(const std::string& name, int v) {
    const vpiHandle objp = find(name);
    TEST_CHECK_NZ(objp);
    if (!objp) return;
    s_vpi_value value;
    value.format = vpiIntVal;
    value.value.integer = v;
    vpi_put_value(objp, &value, nullptr, vpiNoDelay);
    vpi_release_handle(objp);
}

// An object reached by iteration is named under its parent, and found by its full name, and by
// its name in its parent
static void checkObject(vpiHandle objp, vpiHandle parentp) {
    const std::string name = vpi_get_str(vpiName, objp);
    const std::string fullname = vpi_get_str(vpiFullName, objp);
    visited.insert(fullname);
    if (parentp) {
        TEST_CHECK_EQ(fullname, fullName(parentp) + "." + name);
        TEST_CHECK_EQ(foundName(name, parentp), fullname);
    } else {
        TEST_CHECK_EQ(fullname, name);
    }
    TEST_CHECK_EQ(foundName(fullname), fullname);
    TEST_CHECK_EQ(foundName("$root." + fullname), fullname);
}

static void checkModules(vpiHandle parentp) {
    const vpiHandle modIterp = vpi_iterate(vpiModule, parentp);
    if (!modIterp) return;
    while (const vpiHandle modp = vpi_scan(modIterp)) {
        checkObject(modp, parentp);
        for (const PLI_INT32 type : {vpiReg, vpiParameter}) {
            const vpiHandle iterp = vpi_iterate(type, modp);
            if (!iterp) continue;
            while (const vpiHandle objp = vpi_scan(iterp)) {
                checkObject(objp, modp);
                vpi_release_handle(objp);
            }
        }
        checkModules(modp);
        vpi_release_handle(modp);
    }
}

// Whether looking up the name is an error of the member access of a forceable struct
static bool forceableError(const std::string& name) {
    const vpiHandle objp = find(name);
    TEST_CHECK_Z(objp);
    s_vpi_error_info info;
    return vpi_chk_error(&info) && std::strstr(info.message, "Unsupported: member access");
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    contextp->fatalOnVpiError(false);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    topp->in = 0x2a;
    topp->eval();

    checkModules(nullptr);
    for (const char* const namep :
         {"t", "t.in", "t.s", "t.used", "t.u_sub", "t.u_sub.P", "t.u_sub.x_q"}) {
        TEST_CHECK_EQ(visited.count(namep), 1);
    }

    // Full names start at the top module
    TEST_CHECK_EQ(foundName("t.u_sub.x_q"), "t.u_sub.x_q");
    TEST_CHECK_EQ(foundName("$root.t.u_sub.x_q"), "t.u_sub.x_q");
    {
        const vpiHandle paramp = find("t.u_sub.P");
        TEST_CHECK_EQ(vpi_get(vpiType, paramp), vpiParameter);
        TEST_CHECK_EQ(fullName(paramp), "t.u_sub.P");
        vpi_release_handle(paramp);
    }
    TEST_CHECK_EQ(foundName("t.u_sub.p"), "t.u_sub.p");
    {
        // A name starting with $root. is from the top level whatever the scope
        const vpiHandle refp = find("t.u_sub.p");
        TEST_CHECK_EQ(foundName("$root.t.used", refp), "t.used");
        TEST_CHECK_EQ(foundName("$root.TOP.t.used", refp), "t.used");
        TEST_CHECK_EQ(foundName("v", refp), "");
        vpi_release_handle(refp);
    }
    TEST_CHECK_EQ(foundName("t.mem[2]"), "t.mem[2]");
    TEST_CHECK_EQ(foundValue("t.mem[2]"), 0x22);
    // Names that include the default model name are found, but not with it added again
    TEST_CHECK_EQ(foundName("TOP.t.u_sub.x_q"), "t.u_sub.x_q");
    TEST_CHECK_EQ(foundName("TOP.t"), "t");
    TEST_CHECK_EQ(foundValue("TOP.TOP.in"), 0x2a);
    // Ports of the model are named under the scope "TOP" of the model
    TEST_CHECK_EQ(foundName("TOP.in"), "TOP.in");
    TEST_CHECK_EQ(foundValue("$root.TOP.in"), 0x2a);
    TEST_CHECK_EQ(foundName("TOP.pa[1].lo"), "TOP.pa[1].lo");
    {
        // A name relative to that scope is within it
        const vpiHandle portsp = find("TOP");
        TEST_CHECK_EQ(foundName("in", portsp), "TOP.in");
        TEST_CHECK_EQ(foundName("t.used", portsp), "");
        vpi_release_handle(portsp);
    }
    // Names that are not VPI names are not found
    TEST_CHECK_Z(vpi_handle_by_name(nullptr, nullptr));
    TEST_CHECK_EQ(foundName("in"), "");
    TEST_CHECK_EQ(foundName("u_sub.x_q"), "");
    TEST_CHECK_EQ(foundName("TOP.u_sub"), "");
    TEST_CHECK_EQ(foundName("t.nonexistent"), "");
    // A name given with a variable that is not a struct is looked up as given, as a name from the
    // top level, but not with the default model name added
    {
        const vpiHandle usedp = find("t.used");
        TEST_CHECK_EQ(foundName("TOP.t.used", usedp), "t.used");
        TEST_CHECK_EQ(foundName("t.used", usedp), "");
        vpi_release_handle(usedp);
    }

    // An error looking up a name is kept
    TEST_CHECK_EQ(forceableError("TOP.t.fp.hi"), true);
    TEST_CHECK_EQ(forceableError("t.fp.hi"), true);

    // Packages
    TEST_CHECK_EQ(foundValue("$unit::unit_value"), 313);
    TEST_CHECK_EQ(foundValue("$unit.unit_value"), 313);
    TEST_CHECK_EQ(foundName("$unit"), "");
    TEST_CHECK_EQ(foundName("$unitx.unit_value"), "");
    TEST_CHECK_EQ(foundValue("pkg::package_value"), 414);
    {
        const vpiHandle pkgp = find("pkg");
        TEST_CHECK_EQ(vpi_get(vpiType, pkgp), vpiPackage);
        TEST_CHECK_EQ(foundValue("package_value", pkgp), 414);
        vpi_release_handle(pkgp);
    }

    // Members of unpacked structs
    TEST_CHECK_EQ(foundName("t.sa[1].arr[2]"), "t.sa[1].arr[2]");
    {
        const vpiHandle tp = find("t");
        TEST_CHECK_EQ(foundValue("sa[1].arr[2]", tp), 0x13);
        vpi_release_handle(tp);
    }
    {
        const vpiHandle sp = find("t.s");
        TEST_CHECK_EQ(fullName(sp), "t.s");
        TEST_CHECK_EQ(foundName("arr[1]", sp), "t.s.arr[1]");
        TEST_CHECK_EQ(foundValue("arr[1]", sp), 0x15);
        vpi_release_handle(sp);
    }

    {
        // With a model with another name, names are found in the model they name, and a name
        // relative to a scope in the model of the scope
        const std::unique_ptr<VM_PREFIX> otherp{new VM_PREFIX{contextp.get(), "other"}};
        otherp->eval();
        putValue("other.t.u_sub.x_q", 0x2e);
        putValue("other.t.s.arr[1]", 0x2f);
        TEST_CHECK_EQ(foundValue("t.u_sub.x_q"), 0x1234);
        TEST_CHECK_EQ(foundValue("other.t.u_sub.x_q"), 0x2e);
        TEST_CHECK_EQ(foundName("other.t.u_sub.x_q"), "other.t.u_sub.x_q");
        const vpiHandle defaultTopp = find("t");
        const vpiHandle otherTopp = find("other.t");
        TEST_CHECK_EQ(foundValue("u_sub.x_q", defaultTopp), 0x1234);
        TEST_CHECK_EQ(foundValue("u_sub.x_q", otherTopp), 0x2e);
        TEST_CHECK_EQ(foundName("u_sub.x_q", otherTopp), "other.t.u_sub.x_q");
        TEST_CHECK_EQ(foundName("nonexistent", defaultTopp), "");
        TEST_CHECK_EQ(foundName("t.u_sub", defaultTopp), "");
        const vpiHandle defaultSp = find("s", defaultTopp);
        const vpiHandle otherSp = find("s", otherTopp);
        TEST_CHECK_EQ(foundValue("arr[1]", defaultSp), 0x15);
        TEST_CHECK_EQ(foundValue("arr[1]", otherSp), 0x2f);
        TEST_CHECK_EQ(foundName("t.used", defaultSp), "");
        vpi_release_handle(otherSp);
        vpi_release_handle(defaultSp);
        vpi_release_handle(otherTopp);
        vpi_release_handle(defaultTopp);
    }

    {
        // A model named as if under the model with the default name, as a library model is
        const std::unique_ptr<VM_PREFIX> libp{new VM_PREFIX{contextp.get(), "TOP.lib"}};
        libp->eval();
        TEST_CHECK_EQ(foundName("lib.t.u_sub.x_q"), "lib.t.u_sub.x_q");
        TEST_CHECK_EQ(foundName("TOP.lib.t.u_sub.x_q"), "lib.t.u_sub.x_q");
    }

    {
        // A model named "$unit", whose names are not those of the compilation unit
        const std::unique_ptr<VM_PREFIX> unitp{new VM_PREFIX{contextp.get(), "$unit"}};
        unitp->eval();
        TEST_CHECK_EQ(foundName("$unit.t"), "$unit.t");
        TEST_CHECK_EQ(foundName("$unit.t.u_sub.x_q"), "$unit.t.u_sub.x_q");
        TEST_CHECK_EQ(foundValue("$unit.unit_value"), 313);
    }

    {
        // A name relative to a scope is found in the context of the scope
        const std::unique_ptr<VerilatedContext> otherContextp{new VerilatedContext};
        const std::unique_ptr<VM_PREFIX> otherp{new VM_PREFIX{otherContextp.get()}};
        otherp->eval();
        Verilated::threadContextp(otherContextp.get());
        putValue("t.u_sub.x_q", 0x2d);
        putValue("t.s.arr[1]", 0x2c);
        putValue("t.sa[1].arr[2]", 0x2b);
        putValue("t.bus.v", 0x2a);
        const vpiHandle otherTopp = find("t");
        const vpiHandle otherSp = find("t.s");
        Verilated::threadContextp(contextp.get());
        TEST_CHECK_EQ(foundValue("t.u_sub.x_q"), 0x1234);
        TEST_CHECK_EQ(foundValue("u_sub.x_q", otherTopp), 0x2d);
        TEST_CHECK_EQ(foundValue("sa[1].arr[2]", otherTopp), 0x2b);
        TEST_CHECK_EQ(foundValue("arr[1]", otherSp), 0x2c);
        const vpiHandle otherSubp = find("u_sub", otherTopp);
        TEST_CHECK_EQ(foundValue("x_q", otherSubp), 0x2d);
        const vpiHandle otherRefp = find("u_sub.p", otherTopp);
        const vpiHandle otherBusp = vpi_handle(vpiActual, otherRefp);
        TEST_CHECK_EQ(foundValue("v", otherBusp), 0x2a);
        // A name from the top level is in the context of the scope given with it
        const vpiHandle otherModportRefp = find("u_sub.pm", otherTopp);
        const vpiHandle otherModportp = vpi_handle(vpiActual, otherModportRefp);
        TEST_CHECK_EQ(vpi_get(vpiType, otherModportp), vpiModport);
        for (const vpiHandle scopep : {otherTopp, otherSp, otherRefp, otherModportp}) {
            TEST_CHECK_EQ(foundValue("$root.t.u_sub.x_q", scopep), 0x2d);
        }
        vpi_release_handle(otherModportp);
        vpi_release_handle(otherModportRefp);
        vpi_release_handle(otherBusp);
        vpi_release_handle(otherRefp);
        vpi_release_handle(otherSubp);
        vpi_release_handle(otherSp);
        vpi_release_handle(otherTopp);
    }

    {
        // Models with an empty name, each in its own context; ports of the top module are found
        // in the context of the scope a name is relative to
        const std::unique_ptr<VerilatedContext> contextAp{new VerilatedContext};
        const std::unique_ptr<VerilatedContext> contextBp{new VerilatedContext};
        contextAp->fatalOnVpiError(false);
        const std::unique_ptr<VM_PREFIX> modelAp{new VM_PREFIX{contextAp.get(), ""}};
        const std::unique_ptr<VM_PREFIX> modelBp{new VM_PREFIX{contextBp.get(), ""}};
        modelAp->eval();
        modelBp->eval();
        Verilated::threadContextp(contextBp.get());
        putValue("t.in", 0x22);
        putValue("t.pa[1].lo", 0x23);
        const vpiHandle topBp = find("t");
        Verilated::threadContextp(contextAp.get());
        putValue("t.in", 0x11);
        putValue("t.pa[1].lo", 0x12);
        TEST_CHECK_EQ(foundValue("t.in"), 0x11);
        TEST_CHECK_EQ(foundValue("in", topBp), 0x22);
        TEST_CHECK_EQ(foundValue("pa[1].lo", topBp), 0x23);
        TEST_CHECK_EQ(foundValue("$root.pa[1].lo", topBp), 0x23);
        vpi_release_handle(topBp);
        TEST_CHECK_EQ(foundValue("$unit::unit_value"), 313);
        TEST_CHECK_EQ(foundValue("$unit.unit_value"), 313);
        TEST_CHECK_EQ(foundName("$unit"), "");
        TEST_CHECK_EQ(forceableError("t.fp.hi"), true);
    }
    Verilated::threadContextp(contextp.get());

    topp->final();
    if (!errors) VL_PRINTF("*-* All Finished *-*\n");
    return errors ? 10 : 0;
}
