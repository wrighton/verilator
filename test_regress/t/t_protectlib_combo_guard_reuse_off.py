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

# Without -fhier-reuse, nothing of the reuse with that option applies
test.compile(verilator_flags2=['--binary', '--timing', '--hierarchical', '--vpi', '--stats'])

# Its judgement of what the logic reads, which refuses the 'real'
test.file_grep(test.obj_dir + '/Vsub/Vsub__stats.txt',
               r'Scheduling, library combo eval guard enabled\s+(\d+)', 1)
test.file_grep_not(test.obj_dir + '/Vsub/Vsub__stats.txt', r'combo eval guard refused')

# The flags of the guard are set after each evaluation, and not before
wrapper = test.obj_dir + '/Vsub/sub.cpp'
test.file_grep(
    wrapper, r'handlep__V->eval\(\);\s+handlep__V->__Vm_didEval = true;\s+'
    r'handlep__V->__Vm_vpiDirty = false;')
test.file_grep_not(wrapper, r'__Vm_didEval = false;\s+handlep__V->eval')

test.execute()

test.passes()
