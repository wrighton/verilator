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

# Save from a model whose queue holds 4 elements
test.compile(v_flags2=["--savable", "+define+BOUND=3"], save_time=500)

test.execute(check_finished=False, all_run_flags=['+save_time=500'])

if not os.path.exists(test.obj_dir + "/saved.vltsv"):
    test.error("Saved.vltsv not created")

# Restore into a model whose queue holds at most 2
test.compile(v_flags2=["--savable", "+define+BOUND=1"], save_time=500)

test.execute(all_run_flags=['+save_restore=1'])

# One warning for each variable whose queues exceed their bounds
warnings = re.findall(r'Bounded queue \[\$:1\] overflow, attempted size 4 exceeds maximum size 2',
                      test.file_contents(test.run_log_filename))
if len(warnings) != 2:
    test.error("Expected 2 bound warnings, got " + str(len(warnings)))

test.passes()
