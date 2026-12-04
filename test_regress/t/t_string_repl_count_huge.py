#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import mmap
import os
import platform
import re
import resource

import vltest_bootstrap

test.scenarios('simulator')

# The run must fail at once; one that instead grows the string would use all memory. Bound the
# verilation, then the run, to 3 GiB of address space unless its program is sanitized (shadow
# memory needs a large address space), and check the peak memory of the run.
LIMIT = 3 << 30
SOFT, HARD = resource.getrlimit(resource.RLIMIT_AS)


def sanitized(filename):
    with open(filename, 'rb') as fh, mmap.mmap(fh.fileno(), 0, access=mmap.ACCESS_READ) as mm:
        return re.search(rb'__(asan|hwasan|lsan|msan|tsan)_init', mm) is not None


def bound(filenames):
    unbounded = not filenames or any(sanitized(filename) for filename in filenames)
    lower = SOFT != resource.RLIM_INFINITY and SOFT <= LIMIT
    resource.setrlimit(resource.RLIMIT_AS, (SOFT if unbounded or lower else LIMIT, HARD))


def peak():
    # ru_maxrss counts bytes on macOS, else kilobytes
    maxrss = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
    return maxrss if platform.system() == 'Darwin' else maxrss * 1024


bindir = os.environ['VERILATOR_ROOT'] + "/bin/"
bound([
    bindir + name
    for name in (os.environ.get('VERILATOR_BIN'), 'verilator_bin', 'verilator_bin_dbg')
    if name and os.path.isfile(bindir + name)
])
test.compile()

compiled = peak()
bound([test.obj_dir + "/" + test.vm_prefix])
test.execute(fails='any')

# The run's peak shows only if it is above the verilation's and the C++ compiler's
run = peak()
if run > compiled and run > 1 << 30:
    test.error("Peak memory of the run is " + str(run) + " bytes, expected it to fail at once")

test.passes()
