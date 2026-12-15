#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap
import time

test.scenarios('vlt')

saved = ["+define+BOUND=3", "+define+ROWS=2", "+define+COLS=3", "+define+AROWS=2"]

test.compile(v_flags2=["--savable"] + saved, save_time=500)

test.execute(check_finished=False, all_run_flags=['+save_time=500'])

if not os.path.exists(test.obj_dir + "/saved.vltsv"):
    test.error("Saved.vltsv not created")

# Each model differs from the one saved in one of its queues, which none of the checks of the
# variables themselves shows: the bound of the queues a queue holds, then the shape of the fixed
# arrays a queue holds, then that of those an associative array holds
for changed in (["+define+BOUND=1", "+define+ROWS=2", "+define+COLS=3", "+define+AROWS=2"
                 ], ["+define+BOUND=3", "+define+ROWS=3", "+define+COLS=2", "+define+AROWS=2"],
                ["+define+BOUND=3", "+define+ROWS=2", "+define+COLS=3", "+define+AROWS=3"]):
    time.sleep(1)
    # Avoid make getting confused by very fast build
    test.compile(v_flags2=["--savable"] + changed, save_time=500)
    test.execute(all_run_flags=['+save_restore=1'],
                 fails=True,
                 expect_filename=test.golden_filename)

test.passes()
