#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt_all')

test.compile(v_flags2=["t/" + test.name + ".cpp", "--stats", "--instr-count-dpi", "50000"],
             threads=(2 if test.vltmt else 1))

test.file_grep(test.stats, r'Optimizations, Hierarchical DPI wrappers with costs\s+(\d+)', 4)

# Two >INT_MAX profiled imports in the same clocked process clamp to INT_MAX
# each and sum in 64 bits without wrapping uint32_t.
nba_sched = int(test.file_grep(test.stats, r"Size of eval, instr - 'nba', sched\s+(\d+)")[0])
nba_emitc = int(test.file_grep(test.stats, r"Size of eval, instr - 'nba', emitc\s+(\d+)")[0])
if nba_sched < 4294967294 or nba_sched >= 4310000000:
    test.error(f"Unexpected nba sched instr count: {nba_sched}")
if nba_emitc < 4294967294 or nba_emitc >= 4310000000:
    test.error(f"Unexpected nba emitc instr count: {nba_emitc}")

if test.vltmt:
    mtask_total = int(
        test.file_grep(test.stats, r"MTask graph, final, total graph cost\s+(\d+)")[0])
    # The largest MTask cost is normalized to 10,000,000.
    if mtask_total < 10000000 or mtask_total >= 15000000:
        test.error(f"Unexpected MTask total graph cost: {mtask_total}")
    # The clocked trigger's 32-bit cost table entry saturates instead of wrapping.
    test.file_grep(test.obj_dir + "/" + test.vm_prefix + "__ConstPool__0__Slow.cpp",
                   r'IData/\*31:0\*/, \d+> \w+__CONSARRAY_\d+\{\{\s+0xffffffffU\b')

# final calls dpi_task (70000), dpi_light (1, replacing 50000), and unprofiled
# dpi_plain (50000), plus one _eval_final CFunc (50000) -> ~170000.
final_emitc = int(test.file_grep(test.stats, r"Size of eval, instr - 'final', emitc\s+(\d+)")[0])
if final_emitc < 165000 or final_emitc >= 200000:
    test.error(f"Unexpected final emitc instr count: {final_emitc}")

test.execute()

test.passes()
