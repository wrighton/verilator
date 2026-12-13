#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt_all')

test.compile(verilator_flags2=['--binary', '--hierarchical'])

test.execute()

# Equal values as of the type of the parameter, or that they give it, share a library
libraries = (
    ('mid_signed', 2),
    ('mid_typed', 3),
    ('mid_byte', 1),
    ('mid_s8', 2),
    ('mid_str', 3),
    ('mid_str2', 2),
    ('mid_tdef', 7),
    ('mid_f7', 4),
    ('mid_f100', 2),
    ('mid_fint', 2),
    ('mid_x7', 2),
    ('mid_xb', 2),
    ('mid_dep', 1),
    ('mid_udep', 1),
    ('mid_strc', 2),
    ('mid_rdef', 3),
    ('mid_tfill', 2),
    ('mid_dbits', 2),
    ('mid_narrow', 2),
    ('mid_range', 2),
    ('mid_unk', 5),
    ('mid_sdep', 3),
    ('mid_rint', 2),
    ('mid_lpb', 2),
    ('mid_lpx', 2),
    ('mid_sx', 1),
    ('mid_sxx', 2),
    ('mid_chain', 2),
    ('mid_sfill', 5),
    ('mid_stdep', 2),
    ('mid_ewidth', 3),
    ('mid_strq', 2),
    ('mid_pkdef', 2),
    ('mid_pkreal', 3),
    ('mid_two', 3),
)
for name, count in libraries:
    libs = test.glob_some(test.obj_dir + '/V' + name + '_*__hierMkArgs.f')
    if len(libs) != count:
        test.error(name + ' has ' + str(len(libs)) + ' libraries, expected ' + str(count))

test.passes()
