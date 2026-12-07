#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import re
import shutil
import vltest_bootstrap
import randomize_uniform_common

test.scenarios('simulator')

SOLUTIONS = [i for i in range(64) if (i >> 3) != (i & 7)]  # 56 pairs with b != a


def check(logfile):
    observed = {}
    with open(logfile, 'r', encoding='latin-1') as fh:
        for line in fh:
            line = line.strip()
            if re.fullmatch(r'\d+', line):
                observed[int(line)] = observed.get(int(line), 0) + 1
    jsd = randomize_uniform_common.jensen_shannon_divergence_pct(observed, SOLUTIONS)
    if jsd > randomize_uniform_common.JSD_MAX:
        test.error("JSD %.6f exceeds max %.6f -- distribution is not uniform enough" %
                   (jsd, randomize_uniform_common.JSD_MAX))


if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile()

test.execute()
check(test.run_log_filename)

# Likewise solved with QF_BV, as a solve its probe finds hard is: the first status is the
# solver's startup check, the second the probe
if shutil.which('z3') and test.vlt:
    forced_log = test.obj_dir + '/sim_forced.log'
    solver_log = test.obj_dir + '/solver_forced.log'
    test.execute(logfile=forced_log,
                 all_run_flags=['+verilator+solver+file+' + solver_log],
                 run_env='VERILATOR_SOLVER="' + test.t_dir + '/randomize_solver_tamper.py" ' +
                 'TAMPER=unknown_once TAMPER_AT=2')
    check(forced_log)
    with open(solver_log, encoding="utf8") as fh:
        text = fh.read()
    if text.count('; phased logic probe') != 1 or text.count('; phased logic QF_BV') != 1400:
        test.error("Expected one probe, then 1400 solves with QF_BV")

test.passes()
