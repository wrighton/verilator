#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import json
import vltest_bootstrap

test.scenarios('vlt')

test.lint(verilator_flags2=['-Wno-fatal --diagnostics-sarif'],
          expect_filename=test.golden_filename)

sarif_filename = test.obj_dir + "/" + test.vm_prefix + ".sarif"

test.file_grep_not(sarif_filename, r'__WARN')

# Each location the text of a result shows after its first is a related location, in order
with open(sarif_filename, 'r', encoding="utf8") as fh:
    sarif = json.load(fh)
results = sarif['runs'][0]['results']
if [r['ruleId'] for r in results] != ['MULTIDRIVEN']:
    test.error(f"Expected one MULTIDRIVEN result, got {[r['ruleId'] for r in results]}")
for result in results:
    shown = re.findall(r'^ +[^ :]+:(\d+):(\d+): ', result['message']['markdown'], re.M)
    related = [(str(loc['physicalLocation']['region']['startLine']),
                str(loc['physicalLocation']['region']['startColumn']))
               for loc in result.get('relatedLocations', [])]
    if related != shown:
        test.error(f"{result['ruleId']}: related locations {related}, the text shows {shown}")
    if result['ruleId'] == 'MULTIDRIVEN' and related != [('15', '29'), ('14', '29')]:
        test.error(f"MULTIDRIVEN: related locations {related}, expected 15:29 and 14:29")

test.passes()
