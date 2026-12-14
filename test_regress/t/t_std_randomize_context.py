#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt')
test.pli_filename = "t/" + test.name + ".cpp"

test.compile(make_main=False, verilator_flags2=['--cc', '--exe', test.pli_filename])

alone = test.obj_dir + "/alone.log"
interleaved = test.obj_dir + "/interleaved.log"
test.execute(logfile=alone)
test.execute(all_run_flags=['+interleave'], logfile=interleaved)


def draws(filename):
    return [line for line in test.file_contents(filename).splitlines() if line.startswith("draw")]


if len(draws(alone)) != 8 or draws(alone) != draws(interleaved):
    test.error("Draws changed by another model's draws")

test.passes()
