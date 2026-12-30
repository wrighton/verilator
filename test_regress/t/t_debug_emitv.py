#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2024 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import json

import vltest_bootstrap

test.scenarios("vlt")

test.lint(
    # We also have dump-tree turned on, so hit a lot of AstNode*::dump() functions
    # Likewise XML
    v_flags=[
        "--lint-only",
        "--coverage-expr",
        # This also hides the goto-repetition bin's COVERIGN, checked by t_debug_emitv_addrids
        "--bbox-unsup",  # Continue after the set-expression bin to cover its dump and emission
        "--timing",
        "-Wno-ASYNCABORT",
        "--rtmd",  # Also dump the run time model descriptors
        "--dumpi-tree 9 --dumpi-V3EmitV 9 --debug-emitv",  # Dev coverage of the V3EmitV code
        "--dump-graph --dumpi-tree-json 9 --no-json-ids"
    ])

output_vs = test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_widthcommit.tree.v")

for output_v in output_vs:
    test.files_identical(output_v, test.golden_filename)

# Retained assertion-control nodes describe the resolved selection in both dump formats.
seen = set()
queries = set()
force_pins = set()
for filename in test.glob_some(test.obj_dir + "/*.tree.json"):
    with open(filename, encoding='utf-8') as fh:
        pending = [json.load(fh)]
    while pending:
        node = pending.pop()
        if isinstance(node, list):
            pending.extend(node)
        elif isinstance(node, dict):
            kind = node.get('type')
            if kind == 'ASSERTCTLARGS':
                if node.get('scoped'):
                    seen.add('scoped')
                if node.get('instanceDependent'):
                    seen.add('instance_dependent')
            elif kind == 'ASSERTCTLTARGET':
                seen.add(kind)
                if node.get('ordinal', 0) > 0:
                    seen.add('ordinal')
                if node.get('moduleRelative'):
                    seen.add('module_relative')
            elif kind == 'ASSERTCTLAPPLY':
                if not node.get('directives'):
                    test.error('Assertion operation JSON is missing its directive filter')
                seen.add(kind)
            elif kind == 'ASSERTCTLREAD':
                queries.add(node.get('query'))
            elif kind == 'FUNCREF':
                if node.get('noParens'):
                    seen.add('no_parens')
            elif kind == 'IFACEREFDTYPE':
                if node.get('connModport'):
                    seen.add('conn_modport')
            elif kind == 'PIN':
                if node.get('explicitModport') and node.get('modportName'):
                    seen.add('modport')
                if node.get('forcePin'):
                    force_pins.add(node['forcePin'])
            pending.extend(node.values())
required = {
    'scoped', 'instance_dependent', 'ASSERTCTLTARGET', 'ordinal', 'module_relative',
    'ASSERTCTLAPPLY', 'modport', 'conn_modport', 'no_parens'
}
if not required <= seen:
    test.error('Missing assertion-control JSON fields: ' + str(sorted(required - seen)))
required_queries = {
    'ASSERT_CTL_ON', 'ASSERT_CTL_KILL', 'ASSERT_CTL_PASS_ON_NONVACUOUS', 'ASSERT_CTL_FAIL_ON'
}
if not required_queries <= queries:
    test.error('Missing assertion-control JSON queries: ' +
               str(sorted(required_queries - queries)))
required_force_pins = {'ALIAS', 'UNSUPPORTED_CONNECTION', 'UNSUPPORTED_OPEN_DRIVER'}
if force_pins != required_force_pins:
    test.error('Unexpected force pin JSON statuses: ' + str(sorted(force_pins)))

test.file_grep_any(test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_task.tree"),
                   r'CRESET .*\[NULLS\]')
test.file_grep_any(test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_task.tree"),
                   r'VAR .*\[RDONCE\]')
test.file_grep_any(test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_task.tree.json"),
                   r'"nullsHandles":true')
test.file_grep_any(test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_task.tree.json"),
                   r'"readOnce":true')

if test.verbose:
    # Print if that the output Verilog is clean
    # TODO not yet round-trip clean
    test.run(
        cmd=[
            os.environ["VERILATOR_ROOT"] + "/bin/verilator",
            "--lint-only",
            output_vs[0],
        ],
        logfile=test.obj_dir + "/sim_roundtrip.log",
        fails=True,
        verilator_run=True,
    )

# A hierarchical reference into another instance is marked so in the tree dumps
test.file_grep_any(test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_widthcommit.tree"),
                   r'VARXREF .* \[VIAINST\]')
test.file_grep_any(
    test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_widthcommit.tree.json"),
    r'"type":"VARXREF"[^}]*"viaInstance":true')
# A tolerance range, as parsed, before it is made a range
test.file_grep_any(test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_linkparse.tree.v"),
                   r"\['sh14 \+/- 'sh2\]")
# The write keeping the forced value on a release
test.file_grep_any(test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_force.tree"),
                   r'VARREF .* \[RELEASE\]')
test.file_grep_any(test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_force.tree.json"),
                   r'"type":"VARREF"[^}]*"releaseWrite":true')
# The element passed by const ref, its source line numbered to warn if read as a copy
test.file_grep_any(test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_widthcommit.tree"),
                   r'ASSOCSEL .* \[REFCOPY1\]')
test.file_grep_any(
    test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_widthcommit.tree.json"),
    r'"type":"ASSOCSEL"[^}]*"refCopySite":1')
# The size check of an unpacked array concatenation of a fixed-size target
test.file_grep_any(test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_widthcommit.tree"),
                   r'CVTQUEUETOUNPACK .* \[SIZECHECKED\]')
test.file_grep_any(
    test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_widthcommit.tree.json"),
    r'"type":"CVTQUEUETOUNPACK"[^}]*"sizeChecked":true')
# Bit-stream conversions, as they order and slice their sources' bits: an unpack into a left
# stream, and a pack of a queue's elements
test.file_grep_any(test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_const.tree.v"),
                   r"ev_ud = bit \[3:0\] \[\]'\(\$_CVTARRAY\(q, reverse, block 3, unpack\)\);")
test.file_grep_any(test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_const.tree.v"),
                   r"ev_pw = logic \[63:0\] '\(\$_CVTARRAY\(__VlemExpr_\d+\)\);")

test.passes()
