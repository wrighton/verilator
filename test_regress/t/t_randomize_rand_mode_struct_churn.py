#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import mmap
import re
import subprocess
import time

import vltest_bootstrap

test.scenarios('vlt')

if not test.have_solver:
    test.skip("No constraint solver installed")

# The disabled members held at a time are those of the keys of one call
MAX_RSS_RATIO = 1.5
# Seconds a run may take
RUN_TIMEOUT = 300

test.compile()


def sanitized(filename):
    # A sanitizer's allocator keeps freed memory a while, so its peak tells nothing of what
    # the run holds
    with open(filename, 'rb') as fh, mmap.mmap(fh.fileno(), 0, access=mmap.ACCESS_READ) as mm:
        return re.search(rb'__(asan|hwasan|lsan|msan|tsan)_init', mm) is not None


def peak_rss(pid):
    # The peak resident memory of the process itself, in KiB. Not ru_maxrss, which includes
    # the solver it runs, larger than the growth looked for.
    try:
        with open(f"/proc/{pid}/status", "r", encoding="utf8") as fh:
            for line in fh:
                if line.startswith("VmHWM:"):
                    return int(line.split()[1])
    except OSError:
        pass
    return 0


def run(*args):
    # The peak memory of this run alone, so run directly rather than through test.execute(),
    # with the harness's run flags and a time limit
    logname = test.obj_dir + "/churn_" + "_".join(a.strip("+").replace("=", "")
                                                  for a in args) + ".log"
    start = time.monotonic()
    rss = 0
    with open(logname, "w", encoding="utf8") as logfh, subprocess.Popen(
        [test.obj_dir + "/" + test.vm_prefix, *args] + test.driver_verilated_flags,
            stdout=logfh,
            stderr=subprocess.STDOUT) as proc:
        while proc.poll() is None:
            # The peak only grows, so the last reading is the peak up to it
            rss = max(rss, peak_rss(proc.pid))
            if time.monotonic() - start > RUN_TIMEOUT:
                proc.kill()
                proc.wait()
                test.error(f"Run {' '.join(args)} timed out after {RUN_TIMEOUT}s")
                return 0
            time.sleep(0.01)
    with open(logname, "r", encoding="utf8") as logfh:
        output = logfh.read()
    if proc.returncode != 0 or "*-* All Finished *-*" not in output:
        test.error(f"Run {' '.join(args)} failed: {output}")
    if not rss:
        test.skip("No peak memory of a process to read")
    return rss


small_rss = run("+keys=20000")
large_rss = run("+keys=200000")
if sanitized(test.obj_dir + "/" + test.vm_prefix):
    pass  # The runs still check the values held
elif large_rss > small_rss * MAX_RSS_RATIO:
    test.error(f"Peak memory grows from {small_rss} KiB to {large_rss} KiB for 10x the keys:"
               f" over {MAX_RSS_RATIO}x")

test.passes()
