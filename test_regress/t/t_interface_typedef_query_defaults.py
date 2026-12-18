#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('simulator')

# Each case alone, as the specializations another case makes would hide what it checks
for case in ("VALUE_PARAM", "LOCAL", "TYPEDEF", "ARRAY", "PORT", "GEN_PIN", "NONDEFAULT",
             "NONDEFAULT_NESTED", "NONDEFAULT_INDEX", "NONDEFAULT_PORT", "SELF_PIN", "SHADOW",
             "CONST_FUNC", "MODULE_PATH", "PIN_VALUE", "INDEX_MULTI", "INDEX_NEG", "INDEX_WIDE",
             "CONST_FUNC_PIN", "PIN_PARAM", "FORWARD_SHADOW", "FORWARD_SHADOW_BLOCK", "PKG_TYPE",
             "PKG_ENUM", "PACKED_FIXED", "LOCALPARAM_FIXED", "INDEX_PARAM_NEG", "PKG_CLASS",
             "LOCAL_ALIAS", "UNPACKED_FIXED"):
    test.compile(verilator_flags2=["--binary", "--timing", "+define+T_" + case])
    test.execute()

test.passes()
