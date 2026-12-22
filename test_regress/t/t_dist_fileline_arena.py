#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import re

import vltest_bootstrap

test.scenarios('dist')

# ParseArenaVisitor moves each FileLine a node holds out of the parse arena. That is
# AstNode::m_fileline and any FileLine member of a node class, moved in the visit of that class.
# A FileLine it misses would be used after the arena is dropped.

# Classes whose FileLine members are set only after parsing, so never point into the arena
AFTER_PARSE = {'VHidableScope'}  # Made by V3LinkDot

with open(test.root + "/src/V3ParseImp.cpp", encoding="utf8") as fh:
    source = fh.read()
if "class ParseArenaVisitor" not in source:
    test.error("ParseArenaVisitor not found")
visitor = source[source.index("class ParseArenaVisitor"):]
visitor = visitor[:visitor.index("\n};\n")]


# The body of the visitor's visit of a class, or None
def visit_body(cls):
    m = re.search(r'void visit\(' + cls + r'\* nodep\) override \{(.*?)\n    \}', visitor, re.S)
    return m.group(1) if m else None


# The accessor of a member, e.g. modportFileline for m_modportFileline
def accessor(member):
    return member[2].lower() + member[3:]


def check(where, body, pattern, what):
    if body is None or not re.search(pattern, body):
        test.error_keep_going(where + ": " + what + " is not replaced by a copy out of the parse"
                              " arena in ParseArenaVisitor")


generic = visit_body('AstNode')
check("AstNode", generic, r'nodep->fileline\(FileLine::parseArenaMoved\(nodep->fileline\(\)\)\)',
      "m_fileline")

# The AST classes holding a V3Number by value, by the accessor of the number
numbers = {}
headers = test.glob_some(test.root + "/src/V3AstNode*.h")
for filename in headers:
    cls = None
    with open(filename, encoding="utf8") as fh:
        for line in fh:
            m = re.match(r'(?:class|struct) (\w+) (?:final|VL_NOT_FINAL)', line)
            if m:
                cls = m.group(1)
            m = re.match(r'\s*V3Number\s+(m_\w+)\s*;', line)
            if m and cls:
                numbers[cls] = accessor(m.group(1))

found = 0
for filename in headers + [test.root + "/src/V3Number.h"]:
    cls = None
    with open(filename, encoding="utf8") as fh:
        for lineno, line in enumerate(fh, 1):
            m = re.match(r'(?:class|struct) (\w+) (?:final|VL_NOT_FINAL)', line)
            if m:
                cls = m.group(1)
            where = re.sub(r'.*/src/', 'src/', filename) + ":" + str(lineno)
            m = re.match(r'\s*(?:const\s+)?FileLine\*\s+(?:const\s+)?(m_\w+)\b', line)
            if m and cls not in AFTER_PARSE:
                found += 1
                if cls == 'V3Number':
                    # Each AST class holding a V3Number by value moves the number's FileLine
                    for holder in sorted(numbers):
                        acc = numbers[holder]
                        check(where + " (in " + holder + ")", visit_body(holder),
                              r'nodep->' + acc + r'\(\)\.fileline\(', "V3Number::m_fileline")
                    continue
                body = visit_body(cls)
                check(
                    where, body, r'nodep->' + accessor(m.group(1)) +
                    r'\(FileLine::parseArenaMoved\(nodep->' + accessor(m.group(1)) + r'\(\)\)\)',
                    cls + "::" + m.group(1))
            if re.search(r'\bFileLine\*', line) and re.search(r'std::|\[', line) \
                    and re.match(r'\s*\S.*\bm_\w+', line) and cls not in AFTER_PARSE \
                    and not re.search(r'\(', line):
                test.error_keep_going(where + ": container of FileLine* in " + str(cls) +
                                      ", which ParseArenaVisitor cannot check")

# Each visit of a class also visits the node as an AstNode, for its own FileLine and its children
for m in re.finditer(r'void visit\((\w+)\* nodep\) override \{(.*?)\n    \}', visitor, re.S):
    if m.group(1) != 'AstNode' and 'visit(static_cast<AstNode*>(nodep))' not in m.group(2):
        test.error_keep_going("ParseArenaVisitor: visit of " + m.group(1) +
                              " does not also visit the node as an AstNode")

if not found:
    test.error("No FileLine members found, so nothing is checked")
if not numbers:
    test.error("No AST class holding a V3Number found, so its FileLine is not checked")

test.passes()
