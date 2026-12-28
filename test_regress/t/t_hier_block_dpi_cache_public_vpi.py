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
test.top_filename = "t/t_hier_block_dpi_cache_public.v"
test.pli_filename = "t/t_hier_block_dpi_cache_public.cpp"

# Only the VPI writes public_flat_rw variables, so these keep no results from being reused
test.compile(make_main=False,
             verilator_flags2=[
                 '--exe', '--vpi', '-fvpi-write-invalidation', '-fhier-reuse', '--hierarchical',
                 '--stats', '-CFLAGS', '-DTEST_VPI_ONLY', test.pli_filename
             ])

test.file_grep(test.obj_dir + '/Vflat/Vflat__stats.txt',
               r'library combinational results not reused, reads a variable C code may write')
test.file_grep_not(test.obj_dir + '/Vflat_rw/Vflat_rw__stats.txt',
                   r'library combinational results not reused')

test.execute()

test.passes()
