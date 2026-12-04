#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import os
import subprocess
import time

import vltest_bootstrap

test.scenarios('vlt')

if not test.have_solver:
    test.skip("No constraint solver installed")

# Linear time gives 4x
MAX_TIME_RATIO = 6
# Memory grows not at all for the loop, and linearly for the objects kept
MAX_LOOP_RSS_RATIO = 2
MAX_CHAIN_RSS_RATIO = 6
# Seconds a run may take
RUN_TIMEOUT = 300

test.compile(verilator_flags2=["--stats"])
test.file_grep(test.stats, r'Randomize, Variable registration tasks\s+(\d+)', 9)
test.file_grep(test.stats, r'Randomize, Variable registrations again by new\(\)\s+(\d+)', 9)


def run(*args):
    # The elapsed time and peak memory of this run alone, so run directly rather than through
    # test.execute(), with the harness's run flags and a time limit
    logname = test.obj_dir + "/scale_" + "_".join(a.strip("+").replace("=", "")
                                                  for a in args) + ".log"
    start = time.monotonic()
    with open(logname, "w", encoding="utf8") as logfh, subprocess.Popen(
        [test.obj_dir + "/" + test.vm_prefix, *args] + test.driver_verilated_flags,
            stdout=logfh,
            stderr=subprocess.STDOUT) as proc:
        while True:
            pid, status, usage = os.wait4(proc.pid, os.WNOHANG)
            if pid:
                # Reaped here, for its resource usage, so not by the with statement
                proc.returncode = os.waitstatus_to_exitcode(status)
                break
            if time.monotonic() - start > RUN_TIMEOUT:
                proc.kill()
                proc.wait()
                test.error(f"Run {' '.join(args)} timed out after {RUN_TIMEOUT}s")
                return RUN_TIMEOUT, 0
            time.sleep(0.01)
    elapsed = time.monotonic() - start
    with open(logname, "r", encoding="utf8") as logfh:
        output = logfh.read()
    if status != 0 or "*-* All Finished *-*" not in output:
        test.error(f"Run {' '.join(args)} failed: {output}")
    return elapsed, usage.ru_maxrss


def check(what, small_args, large_args, max_rss_ratio):
    small_time, small_rss = run(*small_args)
    large_time, large_rss = run(*large_args)
    if large_time > max(small_time, 0.05) * MAX_TIME_RATIO:
        test.error(f"{what}: time grows from {small_time:.2f}s to {large_time:.2f}s for 4x the"
                   f" count: over {MAX_TIME_RATIO}x")
    if large_rss > small_rss * max_rss_ratio:
        test.error(f"{what}: peak memory grows from {small_rss} KiB to {large_rss} KiB for 4x the"
                   f" count: over {max_rss_ratio}x")


check("Loop", ["+count=1000000"], ["+count=4000000"], MAX_LOOP_RSS_RATIO)
check("Chain", ["+chain", "+count=2"], ["+chain", "+count=8"], MAX_CHAIN_RSS_RATIO)

test.passes()
