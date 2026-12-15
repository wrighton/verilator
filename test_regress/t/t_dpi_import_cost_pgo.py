#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import re

import vltest_bootstrap

test.scenarios('vltmt')
test.top_filename = "t/t_dpi_import_cost_order.v"
test.pli_filename = "t/t_dpi_import_cost_order.cpp"


def profiled_mtasks(name, defines):
    test.compile(v_flags2=[test.pli_filename, "--prof-pgo"] + defines, threads=2)
    test.execute(all_run_flags=[
        "+verilator+prof+exec+start+0",
        " +verilator+prof+exec+file+/dev/null",
        " +verilator+prof+vlt+file+" + test.obj_dir + "/" + name])  # yapf:disable
    return re.findall(r'^profile_data -model "[^"]+" -mtask "([^"]+)"',
                      test.file_contents(test.obj_dir + "/" + name), re.MULTILINE)


# Only MTasks without an import call change between these two builds. Give
# them huge profiled costs, whose sum is beyond 64 bits, so the unprofiled
# import MTasks' estimates are rescaled far beyond 64 bits before costs are
# normalized.
alt_mtasks = profiled_mtasks("profile_alt.vlt", ["+define+T_XOR=5"])
mtasks = profiled_mtasks("profile.vlt", [])
changed = [mtask for mtask in mtasks if mtask not in alt_mtasks]
if not changed or len(mtasks) - len(changed) < 2:
    test.error(f"Expected MTasks without import calls to differ, got {changed} of {mtasks}")
test.write_wholefile(
    test.obj_dir + "/huge.vlt", "`verilator_config\n" + "".join(
        f"profile_data -model \"{test.vm_prefix}\" -mtask \"{mtask}\" -cost 64'd18000000000000000000\n"
        for mtask in changed))

test.compile(v_flags2=[test.pli_filename, "--stats", "-Wno-fatal", test.obj_dir + "/huge.vlt"],
             threads=2)

# The huge profiles were used: only the other MTasks lack profile data
test.file_grep(test.obj_dir + "/vlt_compile.log",
               r'Profile data for mtasks may be out of date. (\d+) of \d+ mtasks had no data',
               len(mtasks) - len(changed))

total = int(test.file_grep(test.stats, r"MTask graph, final, total graph cost\s+(\d+)")[0])
critical = int(test.file_grep(test.stats, r"MTask graph, final, critical path cost\s+(\d+)")[0])
# The costlier import's MTask cost is normalized to 10,000,000, the import that
# is 10 times cheaper keeps 1,000,000, and the other MTasks cost almost nothing.
if total < 11000000 or total >= 11001000:
    test.error(f"Unexpected MTask total graph cost: {total}")
if critical < 10000000 or critical >= 11000000:
    test.error(f"Unexpected MTask critical path cost: {critical}")

test.execute()

test.passes()
