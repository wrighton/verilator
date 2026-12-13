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

#include "svdpi.h"

#include <cstdio>

extern "C" void* sub_protectlib_create(const char* scopep__V);
extern "C" void sub_protectlib_delete(void* vhandlep__V);
extern "C" unsigned long long sub_protectlib_seq_update(void* vhandlep__V, svLogic fire,
                                                        svLogic sample, unsigned long long settled,
                                                        svLogic* out);
extern "C" void sub_protectlib_final(void* vhandlep__V);

int main(int argc, char** argv) {
    // The library's host, as another simulator, does not give it the time
    void* const handlep = sub_protectlib_create("top.sub");
    svLogic out = 1;
    sub_protectlib_seq_update(handlep, 0, 0, 0, &out);
    sub_protectlib_seq_update(handlep, 1, 0, 0, &out);
    // A later update, as in a later time step of the host
    sub_protectlib_seq_update(handlep, 1, 1, 0, &out);
    sub_protectlib_final(handlep);
    sub_protectlib_delete(handlep);
    if (out != 0) {
        printf("%%Error: event still triggered in a later update\n");
        return 1;
    }
    printf("*-* All Finished *-*\n");
    return 0;
}
