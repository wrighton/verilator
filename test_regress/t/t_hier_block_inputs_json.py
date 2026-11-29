#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import json
import os
import vltest_bootstrap

test.scenarios('vlt')
test.top_filename = "t/t_hier_block_inputs.v"
dir_name = test.t_dir + '/t_hier_block_inputs'

inputs = [
    'defs', 'vlt', 'unit', 'unit2', 'pkg', 'cls', 'ifc', 'dep', 'imp', 'mac', 'fifo', 'leaf',
    'suba', 'bind', 'a', 'subb', 'b', 'out', 'outbind'
]
test.compile(verilator_flags2=[
    '--hierarchical', '--make json', '-I' + dir_name,
    *[dir_name + '/t_hier_block_inputs_' + i + '.v' for i in inputs]
],
             verilator_make_gmake=False,
             verilator_make_cmake=False)

with open(test.obj_dir + '/' + test.vm_prefix + '.json', 'r', encoding='utf8') as fh:
    submodules = json.load(fh)['submodules']


# The file names, with '' for the top module's file
def names(files):
    return ['t_hier_block_inputs' + ('_' + i if i else '') + '.v' for i in files]


# Each Verilation needs only the input files of what it elaborates, but rebuilds when any changes
def check_sources(top, expected):
    matches = [
        submodule for submodule in submodules
        if submodule['top'] == top or submodule['top'].startswith(top + '_')
    ]
    if len(matches) != 1:
        test.error(top + ': ' + str(len(matches)) + ' Verilations')
    for submodule in matches:
        for key, files in (('sources', names(inputs + [''])), ('needed_sources', expected)):
            got = [
                source.split('/')[-1] for source in submodule[key]
                if source.split('/')[-1].startswith('t_hier_block_inputs')
            ]
            if got != files:
                test.error(top + ': got ' + key + ' ' + str(got) + ' expected ' + str(files))


check_sources('tbi_blk_a', names(['defs', 'vlt', 'unit2', 'pkg', 'cls', 'suba', 'bind', 'a']))
check_sources('tbi_leaf', names(['defs', 'vlt', 'unit', 'leaf']))
check_sources(
    'tbi_blk_b',
    names(['defs', 'vlt', 'unit', 'cls', 'ifc', 'dep', 'imp', 'mac', 'fifo', 'subb', 'b']))
check_sources(
    't', names(['defs', 'vlt', 'unit', 'unit2', 'pkg', 'cls', 'fifo', 'a', 'out', 'outbind', '']))

# The Verilations succeed with only those, the blocks first
verilator = os.environ['VERILATOR_ROOT'] + '/bin/verilator'
for submodule in submodules:
    test.run(logfile=test.obj_dir + '/' + submodule['prefix'] + '__verilate.log',
             cmd=[
                 verilator, '-Mdir', submodule['directory'], '--prefix', submodule['prefix'],
                 '--top-module', submodule['top'], *submodule['needed_sources'], '-f',
                 submodule['verilator_args']
             ])

test.passes()
