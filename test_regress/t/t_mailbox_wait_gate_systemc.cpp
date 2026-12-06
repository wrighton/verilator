// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "svdpi.h"

extern "C" int put_from_c();

static svScope s_scope = nullptr;  // Scope of the design calling save_scope()

extern "C" void save_scope() { s_scope = svGetScope(); }

// Called by the C++ constructor code of a class, outside any DPI call, so sets the scope
void t_mailbox_wait_gate_hook() {
    svSetScope(s_scope);
    put_from_c();
}

int t_mailbox_wait_gate_hook_int() {
    t_mailbox_wait_gate_hook();
    return 0;
}

struct TMailboxWaitGateCopyHook final {
    TMailboxWaitGateCopyHook() = default;
    TMailboxWaitGateCopyHook(const TMailboxWaitGateCopyHook&);
};

TMailboxWaitGateCopyHook::TMailboxWaitGateCopyHook(const TMailboxWaitGateCopyHook&) {
    t_mailbox_wait_gate_hook();
}

struct TMailboxWaitGateCtorHook final {
    TMailboxWaitGateCtorHook();
};

TMailboxWaitGateCtorHook::TMailboxWaitGateCtorHook() { t_mailbox_wait_gate_hook(); }
