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
import shutil
import vltest_bootstrap

test.scenarios('vlt')

test.compile(verilator_flags2=['--hierarchical', '--make json', '--vpi'],
             verilator_make_gmake=False,
             verilator_make_cmake=False)

with open(test.obj_dir + '/' + test.vm_prefix + '.json', 'r', encoding='utf8') as fh:
    submodules = json.load(fh)['submodules']
blocks = submodules[:-1]
top = submodules[-1]

# The top's run reads the export list each block's run writes, from under the top's directory
lists = [block['directory'] + '/lib' + block['top'] + '.dynamic.list' for block in blocks]
if sorted(top.get('needed_inputs', [])) != sorted(lists):
    test.error('needed_inputs: got ' + str(top.get('needed_inputs')) + ' expected ' + str(lists))

# Each run in a directory of its own, not the one the plan gives, from the object directory
block_dirs = {block['directory']: 'build/' + block['prefix'] for block in blocks}
shutil.rmtree(test.obj_dir + '/build', ignore_errors=True)
os.makedirs(test.obj_dir + '/build')


def built(filename):
    for plan_dir, block_dir in block_dirs.items():
        if filename.startswith(plan_dir + '/'):
            return block_dir + filename[len(plan_dir):]
    return filename


def verilate(submodule, mdir, sources, fails=False):
    test.run(logfile=test.obj_dir + '/' + os.path.basename(mdir) + '__verilate.log',
             cmd=[
                 '(cd', test.obj_dir, '&&', os.environ['VERILATOR_ROOT'] + '/bin/verilator',
                 '-Mdir', mdir, '--prefix', submodule['prefix'], '--top-module', submodule['top'],
                 *sources, '-f', submodule['verilator_args'], ')'
             ],
             fails=fails,
             expect_filename=test.golden_filename if fails else None,
             verilator_run=True)


for block in blocks:
    verilate(block, block_dirs[block['directory']], [built(s) for s in block['needed_sources']])

# The top without the export lists
top_sources = [built(s) for s in top['needed_sources']]
verilate(top, 'build/top', top_sources, fails=True)
if os.path.exists(test.obj_dir + '/build/top/' + top['prefix'] + '__dynamic.list'):
    test.error('Export list written without the lists of the hierarchical blocks')

# The top with the export lists put where needed_inputs gives, relative to its directory
for filename in top['needed_inputs']:
    staged = test.obj_dir + '/build/top/' + os.path.relpath(filename, top['directory'])
    os.makedirs(os.path.dirname(staged), exist_ok=True)
    shutil.copy(test.obj_dir + '/' + built(filename), staged)
verilate(top, 'build/top', top_sources)
for name in ('leaf_get', 'mid_get'):
    test.file_grep(test.obj_dir + '/build/top/' + top['prefix'] + '__dynamic.list',
                   r'^  ' + name + ';$')

test.passes()
