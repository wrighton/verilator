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

# A negative count taken as unsigned would make 2**32 copies, needing gigabytes. Bound the
# verilation, then the run, to 3 GiB of address space unless its program is sanitized (shadow
# memory needs a large address space), and check the peak memory of both.
LIMIT = 3 << 30
SOFT, HARD = resource.getrlimit(resource.RLIMIT_AS)


def sanitized(filename):
    with open(filename, 'rb') as fh, mmap.mmap(fh.fileno(), 0, access=mmap.ACCESS_READ) as mm:
        return re.search(rb'__(asan|hwasan|lsan|msan|tsan)_init', mm) is not None


def bound(filenames):
    unbounded = not filenames or any(sanitized(filename) for filename in filenames)
    lower = SOFT != resource.RLIM_INFINITY and SOFT <= LIMIT
    resource.setrlimit(resource.RLIMIT_AS, (SOFT if unbounded or lower else LIMIT, HARD))


bindir = os.environ['VERILATOR_ROOT'] + "/bin/"
bound([
    bindir + name
    for name in (os.environ.get('VERILATOR_BIN'), 'verilator_bin', 'verilator_bin_dbg')
    if name and os.path.isfile(bindir + name)
])
test.compile()

bound([test.obj_dir + "/" + test.vm_prefix])
test.execute()

# ru_maxrss counts bytes on macOS, else kilobytes
peak = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
if platform.system() != 'Darwin':
    peak *= 1024
if peak > LIMIT:
    test.error("Peak memory of " + str(peak) + " bytes, expected under 3 GiB")

test.passes()
