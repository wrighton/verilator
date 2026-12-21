#!/usr/bin/env python3
# DESCRIPTION: Verilator: fake SMT solver wrapper for solver resilience tests
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3,
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
#
# Forwards the SMT-LIB conversation to a real solver, tampering the replies.
#
# Input arguments from environment variables:
# TAMPER: bad_base | bad_digits | bad_index | bad_value | bare_hash | bin_literals
#         | binary | bv_digits | bv_literals | bv_long | bv_overflow | bv_sort | bv_spaced
#         | close_stdin_at | core_junk | crlf | csa_unsupported | cut_poisons | die_assuming
#         | die_at
#         | die_status_at
#         | die_lazy
#         | diversity_model | dup_model | err_assume | err_cell | err_core | err_extra
#         | err_marker | err_multiline | err_mute | err_once | err_phase | err_reply | err_trunc
#         | err_unbal | err_unbal_cont | false_values | frozen_value
#         | garbage_assume | garbage_at | garbage_model | garbage_status | garbage_values
#         | high_digit | indent | lift_ignored | limit_unsupported | low_digit
#         | model_trunc | multiline
#         | mute_at
#         | no_digits | none | octal | oor_assume | outer_all | outer_asarray | outer_extra
#         | outer_lets | outer_narrow | outer_twice | phase_bare | phase_dup | phase_elem_bin
#         | phase_elem_dup | phase_elem_h | phase_elem_other | phase_hex_h | phase_junk
#         | phase_model | phase_narrow | phase_partial | phase_short | phase_trunc | phase_var
#         | phase_whole_asarray | phase_whole_bv | phase_whole_bv_bad | phase_whole_bv_open
#         | phase_whole_chain | phase_whole_compact | phase_whole_const_open | phase_whole_deep
#         | phase_whole_elem | phase_whole_extra | phase_whole_extra_store | phase_whole_index
#         | phase_whole_junk | phase_whole_let | phase_whole_let_dup | phase_whole_let_empty
#         | phase_whole_let_free | phase_whole_let_lit | phase_whole_let_nul | phase_whole_let_num
#         | phase_whole_let_quoted | phase_whole_let_reserved | phase_whole_let_seq
#         | phase_whole_let_sort | phase_whole_let_spare | phase_whole_let_unused
#         | phase_whole_lines | phase_whole_select | phase_whole_shadow_bv
#         | phase_whole_shadow_const | phase_whole_shadow_store | phase_whole_sort
#         | phase_whole_store | phase_whole_store_let | phase_whole_trail
#         | select_arity | select_carry | select_digit | select_dup | select_empty
#         | select_extra | select_lead | select_narrow | select_octal | select_prefix
#         | select_scalar | select_unknown | select_whole | select_wide
#         | short_model | slow_match | stale_assume | strict_limit | success | unknown_limited
#         | unknown_once
#         | unknown_or | unknown_reason_once | unknown_thrice | unknown_twice
#         | unknown_var | unsat_recheck | unsupported_once | upper_hex | value_digit
#         | value_lead | value_narrow | value_wide | whole_asarray | whole_chain
#         | whole_cycle | whole_dup_let | whole_error | whole_fail | whole_lambda
#         | whole_let_alias | whole_let_scalar | whole_lets | whole_narrow | whole_twice
#         | wide_core | wide_core_cut
#   bad_base         - replace the Nth model reply with a base character that is not b, o, x or h
#   bad_digits       - replace the Nth model reply with one value holding digits outside its base
#   bad_index        - replace the first array model reply with a bad select index
#   bad_value        - replace the Nth model reply with one well-formed value lacking a base
#   bare_hash        - replace the Nth model reply with one value that is only "#"
#   bin_literals     - write every hex literal as the same-width binary one, as cvc5 does
#   binary           - replace the Nth model reply with binary values
#   bv_digits        - replace the Nth model reply with an indexed literal of non-decimal digits
#   bv_literals      - write every hex and binary literal as an indexed (_ bvX n) literal
#   bv_long          - replace the Nth model reply with an indexed literal of too many digits
#   bv_overflow      - replace the Nth model reply with an indexed literal too big for its width
#   bv_sort          - replace the Nth model reply with an indexed literal of another width
#   bv_spaced        - write every hex literal as an indexed one split by tabs and newlines
#   close_stdin_at   - kill and reap the solver, close stdin, then forward the Nth status
#   core_junk        - prepend garbage to the core reply and close the pipe
#   crlf             - end every line with CRLF
#   csa_unsupported  - answer every check-sat-assuming with unsupported
#   cut_poisons      - answer the Nth check under a resource limit with unknown, then every
#                      later check with unknown until the next (reset), as z3 may
#   die_at           - kill the solver at the Nth model reply and exit, closing every pipe end
#   die_status_at    - kill the solver at the Nth status line and exit, closing every pipe end
#   die_assuming     - kill the solver when a check-sat-assuming is sent and exit, closing
#                      every pipe end
#   die_lazy         - as die_assuming, at a check-sat-assuming of a solve sent no distinct
#                      since the last reset: the spreading of a lazy uniqueness round
#   diversity_model  - replace the Nth array model reply with one holding an unusable value
#   dup_model        - replace the Nth model reply with one answering a variable twice
#   err_assume       - replace the first unsat-assumptions reply with (error ...)
#   err_cell         - as err_extra, at the Nth status of the unigen2 sampler's first cell
#                      enumeration, counted from the first push scope opened after the
#                      estimate's last scope, the first one to find a solution and run out;
#                      it never acts when the estimate ends on a large space with no such scope
#   err_core         - replace the first unsat-core reply with (error ...)
#   err_extra        - send an (error ...) line ahead of the Nth status, as for a rejected
#                      earlier command; echo the runtime's marker quoted, as SMT-LIB 2.6 does
#   err_marker       - answer the Nth status with (error ...), then send a multiline (error ...)
#                      holding a line that is only the runtime's marker ahead of the next status
#   err_multiline    - answer the Nth status with an (error ...) split over two lines
#   err_mute         - answer the Nth status with (error ...), then close the reply pipe as mute_at
#   err_once         - answer the Nth status with one (error ...) line
#   err_phase        - replace the first phase value reply with (error ...)
#   err_reply        - replace the Nth S-expression reply with (error ...)
#   err_trunc        - answer the Nth status with an unterminated (error and close the pipe
#   err_unbal        - answer the Nth status with an error closing an extra paren
#   err_unbal_cont   - answer the Nth status with an error, the extra paren on a continuation line
#   false_values     - answer the values of softs asked after the first check of a
#                      disjunction of them that is sat with every value #b0, however
#                      written, the terms kept; TAMPER_ONCE marks that it acted
#   frozen_value     - replace the Nth model reply with a bad value for a variable not written
#   garbage_assume   - answer the unsat assumptions with a non-S-expression word
#   garbage_at       - replace every Nth model reply with a non-S-expression line
#   garbage_model    - replace the Nth model reply with a partly valid one
#   garbage_status   - replace the Nth status with a word that is not a status
#   garbage_values   - replace the Nth model reply with a non-S-expression line, then a
#                      status line, so that the runtime's replies are out of step after it
#   high_digit       - replace the Nth model reply with a digit valid only in a wider base
#   indent           - prepend whitespace to every reply line
#   lift_ignored     - answer unknown to a check without a resource limit in a scope pushed
#                      under a limit, until a (pop) out of it, as z3 keeps the limit set when
#                      a scope is pushed for every check in it
#   limit_unsupported - answer every set-option of :reproducible-resource-limit with
#                      unsupported
#   low_digit        - replace the Nth model reply with a character below any digit or letter
#   model_trunc      - answer the Nth model with an unterminated reply and close the pipe
#   multiline        - split every S-expression reply one token per line
#   mute_at          - close the reply pipe at the Nth model reply but keep this wrapper running
#   no_digits        - replace the Nth model reply with a value whose base has no digits
#   none             - forward every reply unchanged
#   octal            - replace the Nth model reply with octal values
#   oor_assume       - answer the unsat assumptions with an out-of-range literal
#   outer_all        - answer each array of g as all 7 in every reply asking g by array
#   outer_asarray    - as whole_asarray, for g[0] in the Nth reply asking g by array
#   outer_extra      - as outer_lets, answering also g[99], not asked
#   outer_lets       - as whole_lets, for g[0] in the Nth reply asking g by array
#   outer_narrow     - as outer_lets, naming g[0] by a narrower index
#   outer_twice      - answer g[0] twice in the Nth reply asking g by array
#   phase_bare       - replace the Nth x phase value reply with a pair that is not in a list
#   phase_dup        - replace the Nth x phase value reply with x answered twice
#   phase_elem_bin   - replace the Nth e/w phase value reply with binary indices
#   phase_elem_dup   - replace the Nth e/w phase value reply with one element in two notations
#   phase_elem_h     - replace the Nth e/w phase value reply with #h indices
#   phase_elem_other - replace the Nth e/w phase value reply with an index naming no element
#   phase_hex_h      - replace the Nth x phase value reply with a value in #h notation
#   phase_junk       - replace the Nth x phase value reply with a value that is not a literal
#   phase_model      - replace the final phased model reply with (error ...)
#   phase_narrow     - replace the Nth x phase value reply with a value narrower than x
#   phase_partial    - replace the Nth e/w phase value reply with one whose last value is unusable
#   phase_short      - replace the Nth x phase value reply with one answering nothing
#   phase_trunc      - answer an unterminated phase value reply and close the pipe
#   phase_var        - replace the Nth x phase value reply with one naming the later layer's y
#   phase_whole_asarray - replace the Nth e/w phase value reply with a non-constant array form
#   phase_whole_bv   - replace the Nth e/w phase value reply with indexed literals in an array
#   phase_whole_bv_bad - replace the Nth e/w phase value reply with a bad indexed literal in it
#   phase_whole_bv_open - replace the Nth e/w phase value reply with an open indexed literal
#   phase_whole_chain - replace the Nth e/w phase value reply with 3000 nested lets
#   phase_whole_compact - replace the Nth e/w phase value reply with a whole array spaced tightly
#   phase_whole_const_open - replace the Nth e/w phase value reply with junk in a constant
#   phase_whole_deep - replace the Nth e/w phase value reply with lets 100000 deep
#   phase_whole_elem - replace the Nth e/w phase value reply with a whole array of narrow elements
#   phase_whole_extra - replace the Nth e/w phase value reply with a constant array of two elements
#   phase_whole_extra_store - replace the Nth e/w phase value reply with a store of an extra term
#   phase_whole_index - replace the Nth e/w phase value reply with a store of a narrow index
#   phase_whole_junk - replace the Nth e/w phase value reply with a whole array that is not one
#   phase_whole_let  - replace the Nth e/w phase value reply with a whole array in a let
#   phase_whole_let_dup - replace the Nth e/w phase value reply with a let binding one name twice
#   phase_whole_let_empty - replace the Nth e/w phase value reply with a let binding nothing
#   phase_whole_let_free - replace the Nth e/w phase value reply with a let bound to junk
#   phase_whole_let_lit - replace the Nth e/w phase value reply with a literal let name
#   phase_whole_let_nul - replace the Nth e/w phase value reply with a NUL in a let name
#   phase_whole_let_num - replace the Nth e/w phase value reply with a numeral let name
#   phase_whole_let_quoted - replace the Nth e/w phase value reply with a quoted let name
#   phase_whole_let_reserved - replace the Nth e/w phase value reply with a reserved let name
#   phase_whole_let_seq - replace the Nth e/w phase value reply with a let binding read in sequence
#   phase_whole_let_sort - replace the Nth e/w phase value reply with a let of a bit-vector
#   phase_whole_let_spare - replace the Nth e/w phase value reply with a binding left unused
#   phase_whole_let_unused - replace the Nth e/w phase value reply with a junk unused let binding
#   phase_whole_lines - replace the Nth e/w phase value reply with a whole array over three lines
#   phase_whole_select - replace the Nth e/w phase value reply with an element of e
#   phase_whole_shadow_bv - replace the Nth e/w phase value reply with a let naming bv0
#   phase_whole_shadow_const - replace the Nth e/w phase value reply with a let naming const
#   phase_whole_shadow_store - replace the Nth e/w phase value reply with a let naming store
#   phase_whole_sort - replace the Nth e/w phase value reply with a whole array of another sort
#   phase_whole_store - replace the Nth e/w phase value reply with a store into a whole array
#   phase_whole_store_let - replace the Nth e/w phase value reply with a store into a let
#   phase_whole_trail - replace the Nth e/w phase value reply with a term after a whole array
#   select_arity     - replace the Nth array model reply with a select of too many indices
#   select_carry     - replace the Nth array model reply with an indexed index of 2^width
#   select_digit     - replace the Nth array model reply with a select of an extra digit
#   select_dup       - replace the Nth array model reply with one element in two notations
#   select_empty     - replace the Nth array model reply with a select of an array with no element
#   select_extra     - replace the Nth array model reply with a select of an extra term
#   select_lead      - replace the Nth array model reply with a select of a digit before its index
#   select_narrow    - replace the Nth array model reply with an index narrower than its sort
#   select_octal     - replace the Nth array model reply with an octal index of another width
#   select_prefix    - replace the Nth array model reply with a misspelled select
#   select_scalar    - replace the Nth array model reply with a select of a scalar
#   select_unknown   - replace the Nth array model reply with an index naming no element
#   select_whole     - replace the Nth array model reply with a whole array answered as a value
#   select_wide      - replace the Nth array model reply with an index wider than the index's sort
#   short_model      - replace the Nth model reply with one omitting a requested variable
#   slow_match       - answer a check under a resource limit with unknown when it holds
#                      commands with TAMPER_MATCH, alternatives split by '|', each of parts
#                      split by '&' that all must be held, or with '~' not be held: an
#                      assertion in scope, (=> L e) once
#                      L is asserted or assumed, or one assumed, a function it names counting
#                      as its definition; after a check answered so, every later check until
#                      the next (reset), as z3 may
#   stale_assume     - answer every unsat assumptions reply from the Nth with the literal __Va0
#   strict_limit     - take back the resource limit at each (reset), as SMT-LIB has a solver do,
#                      answer the Nth check under a limit (if N > 0), or one holding TAMPER_MATCH
#                      as slow_match tells, with unknown; with an error, a check the runtime
#                      last limited but that the (reset) left unlimited, and an unlimited
#                      check-sat-assuming after a limited check since the last (reset), as checks
#                      spreading a solution are; and with unsat, an unlimited check of the solver
#                      of +verilator+solver+persist+check, which starts with a (reset)
#   success          - echo a print-success line before every reply
#   unknown_limited  - answer every check under a resource limit with unknown; with
#                      TAMPER_LIMIT, only the first status after each resource limit of
#                      that value, as a check cut short by it
#   unknown_once     - answer the Nth status with unknown
#   unknown_or       - answer unknown to the first check of a disjunction of softs, which
#                      the relaxation of many softs sends to drop those that conflict
#   unknown_reason_once - answer one status with unknown and its reason, as cvc5
#   unknown_twice    - answer two statuses with unknown
#   unknown_thrice   - answer three statuses with unknown
#   unknown_var      - replace the Nth model reply with one naming a variable never requested
#   unsat_recheck    - answer the status that follows an unsat with sat
#   unsupported_once - answer the Nth status with unsupported
#   upper_hex        - replace the Nth model reply with uppercase hex digits
#   value_digit      - replace the Nth model reply with an extra digit after a value
#   value_lead       - replace the Nth model reply with an extra digit before a value
#   value_narrow     - replace the Nth model reply with a value narrower than its variable
#   value_wide       - replace the Nth model reply with a value wider than its variable
#   whole_asarray    - replace the value of d in the Nth reply asking d whole with an as-array
#   whole_chain      - as whole_asarray, with stores written as cvc5 does, binary and no lets
#   whole_cycle      - as whole_asarray, with lets binding names to each other
#   whole_dup_let    - as whole_asarray, with lets binding one name twice
#   whole_error      - replace the Nth reply asking d whole with an error
#   whole_fail       - as whole_asarray, then replace the next reply with an unknown variable
#   whole_lambda     - as whole_asarray, with a lambda
#   whole_let_alias  - as whole_lets, with a name bound to a let of a value
#   whole_let_scalar - as whole_lets, with the default, an index and a value in lets
#   whole_lets       - as whole_asarray, with stores in lets as z3 writes them
#   whole_narrow     - as whole_asarray, with a store index narrower than the index sort
#   whole_twice      - answer d twice in the Nth reply asking d whole
#   wide_core        - answer every unsat assumptions reply with all the literals assumed, as
#                      a solver may (cvc5 nearly does)
#   wide_core_cut    - as wide_core, and answer the status after the first such reply unknown
# TAMPER_AT: reply index to act on (default 3)
# TAMPER_EXIT: exit status of die_assuming, die_at, die_status_at and model_trunc (default
#   0); z3 exits with 101 when out of memory
# TAMPER_LIMIT: the resource limit after which unknown_limited acts once (default every
#   check under a limit)
# TAMPER_MATCH: text a check-sat-assuming must hold for die_assuming to act (default any)
# TAMPER_RESET_DEFAULTS: 1 to take the options back to their defaults at each (reset)
# TAMPER_FRESH: for slow_match, the (reset) from which the first check after each is answered
#   as the solver does (default 0, none)
# TAMPER_BV: 1 to write the replies' literals as indexed (_ bvX n) ones, with any mode
# TAMPER_LIFT: 1 to answer as lift_ignored does too, with slow_match or another limit mode
# TAMPER_SIDE: 1 to act only as the runtime's second solver, which starts with a (reset), 0 only
#   as its first (default both)
# TAMPER_WORK: N, the work of a check slow_match matches: answered unknown under a limit below
# it, else as z3 does, adding N to :rlimit-count; a TAMPER_MATCH alternative ending in @N takes
# that work instead
# TAMPER_GET_UNSUPPORTED: text; answer each (get-value ...) holding it with unsupported, with
#   any mode, as a solver may for a value it does not give
# TAMPER_GET_MATCH, TAMPER_GET_REPLY: answer each (get-value ...) holding TAMPER_GET_MATCH
#   with the line TAMPER_GET_REPLY, with a mode reading the commands; with TAMPER_GET_DIE 1,
#   kill the solver at the first instead and exit, closing every pipe end, as die_assuming does
# TAMPER_GET_AFTER_UNKNOWN: 1 to answer a (get-value ...) of one term after an unknown status,
#   for which a solver has no model, with the term #b1, with a mode reading the commands
# TAMPER_NAME: the name to answer (get-info :name) with, as another solver would
# TAMPER_STATUSES: N,N...; answer the statuses of these numbers, from 1, with unknown, with
#   mode none
# TAMPER_SIZES_OVER: NAME|NAME=VALUE; answer the values of these sizes with VALUE until the
#   runtime checks the sizes it keeps (__Vsz), and with slow_match cut every spreading check
#   after that
# TAMPER_ONCE: file marking that the tamper already acted. The runtime restarts
#   a solver that died, which starts this wrapper again, so without the file a
#   mode acts once per solver rather than once per simulation.

# pylint: disable=C0103,C0114,C0302,consider-using-with

import collections
import os
import re
import shutil
import subprocess
import sys
import threading
import time
import types

mode = os.environ.get("TAMPER", "none")
at = int(os.environ.get("TAMPER_AT", "3"))
sizes_over = os.environ.get("TAMPER_SIZES_OVER", "")
unknown_statuses = {int(n) for n in os.environ.get("TAMPER_STATUSES", "").split(",") if n}
statuses = 0  # TAMPER_STATUSES: the statuses answered
sizes_seen = {"seen": False}  # TAMPER_SIZES_OVER: the runtime checked the sizes it keeps
once = os.environ.get("TAMPER_ONCE", "")
exit_status = int(os.environ.get("TAMPER_EXIT", "0"))
limit_value = os.environ.get("TAMPER_LIMIT", "")
match = os.environ.get("TAMPER_MATCH", "")
# A fresh solver may decide a check in time that an incremental one does not
fresh = int(os.environ.get("TAMPER_FRESH", "0"))
side = os.environ.get("TAMPER_SIDE", "")
# TAMPER_BV: 1 to write every literal of the replies as bv_literals does, with any mode
bv_replies = os.environ.get("TAMPER_BV", "") == "1"
get_unsupported = os.environ.get("TAMPER_GET_UNSUPPORTED", "")
get_match = os.environ.get("TAMPER_GET_MATCH", "")
get_reply = os.environ.get("TAMPER_GET_REPLY", "")
get_die = os.environ.get("TAMPER_GET_DIE", "") == "1"
get_after_unknown = os.environ.get("TAMPER_GET_AFTER_UNKNOWN", "") == "1"
solver_name = os.environ.get("TAMPER_NAME", "")
last_status = {"status": ""}  # The last status written downstream
# TAMPER_LIFT: 1 to act as lift_ignored too, with any mode of LIMIT_MODES
lift_ignored = mode == "lift_ignored" or os.environ.get("TAMPER_LIFT", "") == "1"
# TAMPER_WORK: N, the work a check slow_match matches takes: one under a limit below it is
# answered unknown, one under none or a limit of at least N as z3 does, N added to the
# :rlimit-count z3 reports; unset, every one under a limit is answered unknown
slow_work = int(os.environ.get("TAMPER_WORK", "0"))

# Modes acting on the TAMPER_AT'th status line rather than the Nth model reply
STATUS_MODES = ("close_stdin_at", "die_status_at", "err_extra", "err_marker", "err_multiline",
                "err_mute", "err_once", "err_trunc", "err_unbal", "err_unbal_cont",
                "garbage_status", "unknown_once", "unknown_reason_once", "unknown_thrice",
                "unknown_twice", "unsupported_once")
# Modes acting on the TAMPER_AT'th S-expression reply of any kind
REPLY_MODES = ("err_reply", )
# Modes acting on an array model reply, which arrives as (select ...) terms
SELECT_MODES = ("bad_index", "diversity_model", "select_arity", "select_carry", "select_digit",
                "select_dup", "select_empty", "select_extra", "select_lead", "select_narrow",
                "select_octal", "select_prefix", "select_scalar", "select_unknown", "select_whole",
                "select_wide")
# Modes replacing the value of the array d of 100 8-bit elements, in the Nth reply asking it
# whole: d[5] is 0x0b, d[6] 3 and the others 7 in the store forms, which also store into d[5]
# under the outer store and past the size
WA = "((as const (Array (_ BitVec 32) (_ BitVec 8))) #x07)"
WHOLE_MODES = {
    "whole_asarray":
    "(_ as-array k!0)",
    "whole_chain":
    "(store (store (store ((as const (Array (_ BitVec 32) (_ BitVec 8)))"
    " #b00000111) #b" + "0" * 29 + "101 #b00001001) #x00000006 #x03) #x00000005 #x0b)",
    "whole_cycle":
    "(let ((a!1 a!2) (a!2 a!1)) (store " + WA + " #x00000005 a!1))",
    "whole_dup_let":
    "(let ((a!1 " + WA + ")) (let ((a!1 (store a!1 #x00000005 #x09))) a!1))",
    "whole_error":
    "",
    "whole_fail":
    "(_ as-array k!0)",
    "whole_lambda":
    "(lambda ((x!1 (_ BitVec 32))) #x07)",
    "whole_let_alias":
    "(let ((a!1 (let ((w (_ bv3 8))) w))) (store (store " + WA +
    " #x00000006 a!1) #x00000005 #x0b))",
    "whole_let_scalar":
    "(store (store (store ((as const (Array (_ BitVec 32) (_ BitVec 8)))"
    " (let ((d0 #x07)) d0)) #x00000005 #x09) #x00000006 (let ((d6 (_ bv3 8))) d6))"
    " (let ((i5 (_ bv5 32))) i5) #x0b)",
    "whole_lets":
    "(let ((a!1 (store " + WA + " #x00000005 #x09))) (let ((a!2 (_ bv3 8)))"
    " (store (store (store a!1 #x00000006 a!2) #x000000c8 #x01) #x00000005 #x0b)))",
    "whole_narrow":
    "(store " + WA + " #x005 #x09)",
    "whole_twice":
    "",
}
# Modes acting on g[0] of the array of arrays g, as the WHOLE_MODES of the same names on d
OUTER_MODES = tuple("outer_" + m for m in ("all", "asarray", "extra", "lets", "narrow", "twice"))
# Modes acting on a status found from the push scopes of the commands
CELL_MODES = ("err_cell", )
# Modes acting on the status the solver sends after answering unsat
RECHECK_MODES = ("unsat_recheck", )
# phase_model acts on the final phased model; the others on any phase value reply
PHASE_MODES = ("err_phase", "phase_model", "phase_trunc")
# Modes replacing the Nth phase value reply of Phased's x layer or PhasedArr's e and w layer:
# (first line of the reply, what a final model of every layer also holds, replacement)
E5 = "(Array (_ BitVec 32) (_ BitVec 5))"
EW = " ((select w #x00000000) #b00011) ((select w #x00000001) #b00101))"
PHASE_VALUE_MODES = {
    "phase_bare": ("((x", "(y ", "(x #x1)"),
    "phase_dup": ("((x", "(y ", "((x #x0000001) (x (_ bv1 28)))"),
    "phase_elem_bin": ("((e ", "(k ", "((e ((as const " + E5 + ") #b00000))"
                       " ((select w #b" + "0" * 32 + ") #b00011)"
                       " ((select w #b" + "0" * 31 + "1) #b00101))"),
    "phase_elem_dup":
    ("((e ", "(k ", "((e ((as const " + E5 + ") #b00000))"
     " ((select w #x00000000) #b00011) ((select w #b" + "0" * 32 + ") #b00011))"),
    "phase_elem_h": ("((e ", "(k ", "((e ((as const " + E5 + ") #b00000))"
                     " ((select w #h00000000) #b00011) ((select w #h00000001) #b00101))"),
    "phase_elem_other": ("((e ", "(k ", "((e ((as const " + E5 + ") #b00000))"
                         " ((select w #x00000000) #b00011) ((select w #x00000002) #b00101))"),
    "phase_hex_h": ("((x", "(y ", "((x #h0000003))"),
    "phase_junk": ("((x", "(y ", "((x junk))"),
    "phase_narrow": ("((x", "(y ", "((x #b1))"),
    "phase_partial": ("((e ", "(k ", "((e ((as const " + E5 + ") #b00000))"
                      " ((select w #x00000000) #b10101) ((select w #x00000002) #b00101))"),
    "phase_short": ("((x", "(y ", "()"),
    "phase_var": ("((x", "(y ", "((y #x5))"),
    "phase_whole_asarray": ("((e ", "(k ", "((e (_ as-array k!0))" + EW),
    "phase_whole_bv": ("((e ", "(k ", "((e (store ((as const " + E5 + ") (_ bv0 5)) (_ bv0 32)"
                       " (_ bv3 5)))" + EW),
    "phase_whole_bv_bad": ("((e ", "(k ", "((e ((as const " + E5 + ") (_ bv0 5 junk)))" + EW),
    "phase_whole_bv_open":
    ("((e ", "(k ", "((e (let ((x (_ bv0 5 z))) ((as const " + E5 + ") x)))" + EW),
    "phase_whole_chain": ("((e ", "(k ", "((e (let ((a0 ((as const " + E5 + ") #b00000))) " +
                          "".join(f"(let ((a{k} (store a{k - 1} #x{k:08x} #b00001))) "
                                  for k in range(1, 3000)) + "a2999" + ")" * 3000 + ")" + EW),
    "phase_whole_compact": ("((e ", "(k ", "((e (store((as const(Array(_ BitVec 32)(_ BitVec 5)))"
                            "#b00000)#x00000000 #b00011))" + EW),
    "phase_whole_const_open":
    ("((e ", "(k ", "((e (let ((a ((as const " + E5 + " x #b00000) junk))) a))" + EW),
    "phase_whole_deep": ("((e ", "(k ", "((e " + "(let ((a " * 100000 + "((as const " + E5 +
                         ") #b00000)" + ")) a)" * 100000 + ")" + EW),
    "phase_whole_elem": ("((e ", "(k ", "((e ((as const " + E5 + ") #b0000))" + EW),
    "phase_whole_extra": ("((e ", "(k ", "((e ((as const " + E5 + ") #b00000 #b00001))" + EW),
    "phase_whole_extra_store": ("((e ", "(k ", "((e (store ((as const " + E5 + ") #b00000)"
                                " #x00000000 #b00011 #b00001))" + EW),
    "phase_whole_index":
    ("((e ", "(k ", "((e (store ((as const " + E5 + ") #b00000) #b0 #b00011))" + EW),
    "phase_whole_junk": ("((e ", "(k ", "((e junk)" + EW),
    "phase_whole_let": ("((e ", "(k ", "((e (let ((a ((as const " + E5 + ") #b00000)))"
                        " (store a #x00000000 #b00011)))" + EW),
    "phase_whole_let_dup": ("((e ", "(k ", "((e (let ((a ((as const " + E5 +
                            ") #b00000)) (a ((as const " + E5 + ") #b00000))) a))" + EW),
    "phase_whole_let_empty": ("((e ", "(k ", "((e (let () ((as const " + E5 + ") #b00000)))" + EW),
    "phase_whole_let_free": ("((e ", "(k ", "((e (let ((a junk)) a))" + EW),
    "phase_whole_let_lit": ("((e ", "(k ",
                            "((e (let ((#b00000 ((as const " + E5 + ") #b00000))) #b00000))" + EW),
    "phase_whole_let_nul": ("((e ", "(k ",
                            "((e (let ((a\0b ((as const " + E5 + ") #b00000))) a\0b))" + EW),
    "phase_whole_let_num": ("((e ", "(k ",
                            "((e (let ((0 ((as const " + E5 + ") #b00000))) 0))" + EW),
    "phase_whole_let_quoted": ("((e ", "(k ",
                               "((e (let ((|a| ((as const " + E5 + ") #b00000))) |a|))" + EW),
    "phase_whole_let_reserved": ("((e ", "(k ",
                                 "((e (let ((as ((as const " + E5 + ") #b00000))) as))" + EW),
    "phase_whole_let_seq": ("((e ", "(k ",
                            "((e (let ((a ((as const " + E5 + ") #b00000)) (b a)) b))" + EW),
    "phase_whole_let_sort": ("((e ", "(k ", "((e (let ((a #b00000)) a))" + EW),
    "phase_whole_let_spare": ("((e ", "(k ",
                              "((e (let ((b #b00000)) ((as const " + E5 + ") #b00000)))" + EW),
    "phase_whole_let_unused": ("((e ", "(k ",
                               "((e (let ((b junk)) ((as const " + E5 + ") #b00000)))" + EW),
    "phase_whole_lines": ("((e ", "(k ", "((e ((as const\n (Array (_ BitVec 32)\n (_ BitVec 5)))"
                          " #b00000))" + EW),
    "phase_whole_select": ("((e ", "(k ", "(((select e #x00000000) #b00000)" + EW),
    "phase_whole_shadow_bv":
    ("((e ", "(k ",
     "((e (let ((bv0 #b00000)) (store ((as const " + E5 + ") bv0) #x00000000 (_ bv0 5))))" + EW),
    "phase_whole_shadow_const":
    ("((e ", "(k ", "((e (let ((const #b00000)) ((as const " + E5 + ") const)))" + EW),
    "phase_whole_shadow_store": ("((e ", "(k ", "((e (let ((store ((as const " + E5 +
                                 ") #b00000))) (store store #x00000000 #b00011)))" + EW),
    "phase_whole_sort": ("((e ", "(k ", "((e ((as const (Array (_ BitVec 16) (_ BitVec 5)))"
                         " #b00000))" + EW),
    "phase_whole_store": ("((e ", "(k ", "((e (store ((as const " + E5 + ") #b00000) #x00000000"
                          " #b00011))" + EW),
    "phase_whole_store_let": ("((e ", "(k ", "((e (store (let ((a ((as const " + E5 +
                              ") #b00000))) a) #x00000000 #b00011))" + EW),
    "phase_whole_trail": ("((e ", "(k ", "((e ((as const " + E5 + ") #b00000) junk)" + EW),
}
# Modes acting on an unsat-assumptions reply, which lists __Va<N> literals
ASSUME_MODES = ("err_assume", "garbage_assume", "oor_assume", "stale_assume")
# Modes acting on an unsat-core reply, which lists __Vcons<N> names
CORE_MODES = ("core_junk", "err_core")
# Modes rewriting every line, so they never consume the index
STREAM_MODES = ("bin_literals", "bv_literals", "bv_spaced", "crlf", "csa_unsupported", "indent",
                "limit_unsupported", "multiline", "success", "wide_core", "wide_core_cut")
# Modes that read or change the commands on their way to the solver
INPUT_MODES = ("csa_unsupported", "cut_at", "cut_poisons", "die_assuming", "die_lazy", "err_cell",
               "false_values", "lift_ignored", "limit_unsupported", "slow_match", "strict_limit",
               "unknown_limited", "unknown_or", "wide_core", "wide_core_cut")
# Modes answering checks by the resource limit they are under
LIMIT_MODES = ("cut_at", "cut_poisons", "lift_ignored", "slow_match", "strict_limit",
               "unknown_limited")
# cut_at: the checks under a resource limit answered unknown, by their count from 1, as
# z3 cuts them short, each answering unknown to the later checks until a (reset)
CUTS = {int(n) for n in os.environ.get("TAMPER_CUTS", "").split(",") if n}
# Echoed in place of a command, to mark where in the replies its answer belongs
TAMPER_MARK = "vl_tamper"
# Echoed in place of (get-unsat-assumptions) with the option off, for TAMPER_RESET_DEFAULTS
UNSAT_MARK = "vl_tamper_unsat"
# Echoed in place of a (get-value ...) holding TAMPER_GET_MATCH
GET_MARK = "vl_tamper_get"


def real_solver():
    """Return argv for the first SMT solver found in PATH"""
    for cmd in (["z3", "-in"], ["cvc5", "--incremental"], ["cvc4", "--lang=smt2",
                                                           "--incremental"]):
        if shutil.which(cmd[0]):
            return cmd
    sys.exit("randomize_solver_tamper.py: no SMT solver found")


proc = subprocess.Popen(real_solver(),
                        stdin=subprocess.PIPE if mode in INPUT_MODES or side else sys.stdin,
                        stdout=subprocess.PIPE,
                        text=True)

# err_cell: count is the push, pop and reset commands sent so far, pushed is
# whether the last of them was a push, and cell_after the scope the estimate
# ended in, once known
scopes = types.SimpleNamespace(count=0, pushed=False, cell_after=None)
# wide_core: the literals of the last check-sat-assuming sent
assumed = types.SimpleNamespace(literals=[])
# Whether the solve has been sent a distinct, for die_lazy
sent = types.SimpleNamespace(distinct=False, unsat_assumptions=False)
# TAMPER_RESET_DEFAULTS: restore the options to their defaults at each (reset), as SMT-LIB 2.6
# specifies, answering (get-unsat-assumptions) with an error while produce-unsat-assumptions
# is not set again
reset_defaults = os.environ.get("TAMPER_RESET_DEFAULTS", "") == "1"
# unknown_or: whether the last command asserted a disjunction of softs, and whether the
# status of its check is still to be answered; false_values: whether the last command was
# that check, and whether values asked after it are still to be answered
ors = types.SimpleNamespace(asserted=False, pending=False, checked=False, values=False)
# LIMIT_MODES: the limit the runtime last set, the limit the solver has, the (reset)s sent, and
# of each check sent, in order, those limits and (reset)s when it was sent; unknown_limited with
# TAMPER_LIMIT: whether a limit was set whose first status is still to be answered
limits = types.SimpleNamespace(runtime=0,
                               solver=0,
                               resets=0,
                               checks=collections.deque(),
                               checker=None,
                               spreading=False,
                               scopes=[[]],
                               depth=0,
                               limited_at=None,
                               since_reset=0,
                               work=0,
                               guarded={},
                               defs={},
                               pending=False)


def note_command(text):
    """Note from a command the state the reply modes act on: the push, pop and reset
    commands for err_cell, the literals assumed for wide_core, the disjunctions of softs
    for unknown_or and false_values, and the resource limits for unknown_limited"""
    if (mode == "unknown_limited" and limit_value
            and text.startswith("(set-option :reproducible-resource-limit ")):
        if text.split()[2].rstrip(")") == limit_value:
            limits.pending = True
    # The runtime reads each status before it sends the next push, pop or reset,
    # so a status is read while the count is still that of its check-sat
    if text.startswith(("(push", "(pop", "(reset)")):
        scopes.count += 1
        scopes.pushed = text.startswith("(push")
    if text.startswith("(reset)"):
        scopes.cell_after = None
    if text.startswith("(check-sat-assuming"):
        assumed.literals = re.findall(r"__Va\d+", text)
    # The runtime reads that status before it sends anything else
    if text.startswith("(check-sat)") and ors.asserted:
        ors.pending = True
    if text.startswith("(get-value") and ors.checked:
        ors.values = True
    ors.checked = text.startswith("(check-sat)") and ors.asserted
    ors.asserted = text.startswith("(assert (or false (= #b1 ")


def slow_text(text):
    """A command with the definitions of the functions it names, for slow_match"""
    soft_names = re.findall(r"__Vsoft\d+_\d+", text)
    return text + " ".join(limits.defs.get(name, "") for name in soft_names)


def slow_feed(text):
    """Track for slow_match the assertions in scope, those guarded by a literal apart"""
    if text.startswith("(push"):
        limits.scopes.append([])
    elif text.startswith("(pop") and len(limits.scopes) > 1:
        limits.scopes.pop()
    elif text.startswith("(define-fun "):
        limits.defs[text.split()[1]] = text
    elif text.startswith("(assert "):
        guard = re.match(r"\(assert \(=> (\S+) ", text)
        if guard:
            limits.guarded[guard.group(1)] = text
        else:
            literal = re.match(r"\(assert (\S+)\)$", text.rstrip())
            limits.scopes[-1].append(
                limits.guarded.get(literal.group(1), text) if literal else text)


def slow_check(text):
    """The work of a check sent that holds, for slow_match, a command with TAMPER_MATCH, the
    largest of the alternatives it holds; None if it holds none"""
    assumed_terms = [limits.guarded.get(lit, lit) for lit in re.findall(r"[^\s()]+", text)[1:]]
    held = [slow_text(t) for t in assumed_terms + [t for scope in limits.scopes for t in scope]]
    works = []
    for alternative in match.split("|"):
        conds, _, work = alternative.partition("@")
        if all((not any(part[1:] in t
                        for t in held)) if part.startswith("~") else any(part in t for t in held)
               for part in conds.split("&")):
            works.append(int(work) if work else slow_work)
    return max(works) if works else None


def feed():  # pylint: disable=too-many-branches,too-many-statements
    """Pass the runtime's commands on, replacing check-sat-assuming with a marker echo
    for csa_unsupported, or the resource-limit option for limit_unsupported, and noting
    each (see note_command)"""
    for cmd in sys.stdin:
        text = cmd.lstrip()
        if mode == "csa_unsupported" and text.startswith("(check-sat-assuming"):
            cmd = '(echo "' + TAMPER_MARK + '")\n'
        if "__Vsz" in text:
            sizes_seen["seen"] = True
        if text.startswith("(reset)"):
            sent.distinct = False
            sent.unsat_assumptions = False
        elif "(distinct " in text:
            sent.distinct = True
        if text.startswith("(set-option :produce-unsat-assumptions true)"):
            sent.unsat_assumptions = True
        if (reset_defaults and text.startswith("(get-unsat-assumptions)")
                and not sent.unsat_assumptions):
            cmd = '(echo "' + UNSAT_MARK + '")\n'

        dies = mode == "die_assuming" or (mode == "die_lazy" and not sent.distinct)
        dies = dies and text.startswith("(check-sat-assuming") and match in text
        dies |= get_die and text.startswith("(get-value (") and get_match in text
        if dies and not (once and os.path.exists(once)):
            if once:
                with open(once, "w", encoding="utf-8"):
                    pass
            proc.kill()
            proc.wait()
            sys.stdout.flush()
            os._exit(exit_status)  # pylint: disable=protected-access
        if limits.checker is None and text.startswith("("):
            limits.checker = text.startswith("(reset)")
        if text.startswith("(set-option :reproducible-resource-limit "):
            limits.runtime = limits.solver = int(text.split()[-1].rstrip(")"))
        if text.startswith("(reset)"):
            limits.resets += 1
            limits.work = 0
            limits.spreading = False
            limits.scopes = [[]]
            limits.guarded = {}
            limits.defs = {}
            if mode == "strict_limit":
                limits.solver = 0
                cmd += "(set-option :reproducible-resource-limit 0)\n"
        if mode in ("slow_match", "strict_limit") and match:
            slow_feed(text)
        if text.startswith("(reset)"):
            limits.depth = 0
            limits.limited_at = None
            limits.since_reset = 0
        elif text.startswith("(push"):
            limits.depth += int(re.findall(r"\d+", text)[0])
            if limits.solver and limits.limited_at is None:
                limits.limited_at = limits.depth
        elif text.startswith("(pop"):
            limits.depth -= int(re.findall(r"\d+", text)[0])
            if limits.limited_at is not None and limits.depth < limits.limited_at:
                limits.limited_at = None
        if text.startswith("(check-sat"):
            check_ignored = (lift_ignored and not limits.solver and limits.limited_at is not None)
            check_after = limits.spreading and text.startswith("(check-sat-assuming")
            work = slow_check(text) if match else None
            check_slow = (work is not None
                          and not (fresh and limits.resets >= fresh and not limits.since_reset))
            if check_slow and work and (not limits.solver or limits.solver >= work):
                check_slow = False
                limits.work += work
            limits.since_reset += 1
            check_slow |= bool(sizes_over and sizes_seen["seen"]
                               and text.startswith("(check-sat-assuming") and "__Va" in text)
            limits.checks.append((limits.runtime, limits.solver, limits.resets, check_after,
                                  check_slow, check_ignored))
            limits.spreading |= limits.solver != 0
        if mode == "limit_unsupported" and text.startswith(
                "(set-option :reproducible-resource-limit"):
            cmd = '(echo "' + TAMPER_MARK + '")\n'
        note_command(text)
        if get_unsupported and text.startswith("(get-value (") and get_unsupported in text:
            cmd = '(echo "unsupported")\n'
        if get_match and not get_die and text.startswith("(get-value (") and get_match in text:
            cmd = '(echo "' + GET_MARK + '")\n'
        if get_after_unknown and text.startswith(
                "(get-value (") and last_status["status"] == "unknown":
            cmd = '(echo "((' + text[len("(get-value ("):-2] + ' #b1))")\n'
        proc.stdin.write(cmd)
        proc.stdin.flush()
    proc.stdin.close()


if mode in INPUT_MODES or side:
    threading.Thread(target=feed, daemon=True).start()


def emit(text):
    """Write one reply line downstream, unbuffered"""
    if text in ("sat", "unsat", "unknown"):
        last_status["status"] = text
    sys.stdout.write(text + ("\r\n" if mode == "crlf" else "\n"))
    sys.stdout.flush()


def forward(text, at_start):
    """Pass a real reply through, applying the whole-stream rewrites"""
    # Other SMT-LIB 2.6 spellings of the same bit-vector values, select indices included
    if mode == "bin_literals":
        text = re.sub(r"#x([0-9a-fA-F]+)",
                      lambda m: "#b" + bin(int(m[1], 16))[2:].zfill(4 * len(m[1])), text)
    if mode == "bv_literals" or bv_replies:
        text = re.sub(r"#x([0-9a-fA-F]+)", lambda m: f"(_ bv{int(m[1], 16)} {4 * len(m[1])})",
                      text)
        text = re.sub(r"#b([01]+)", lambda m: f"(_ bv{int(m[1], 2)} {len(m[1])})", text)
    if mode == "bv_spaced":
        text = re.sub(r"#x([0-9a-fA-F]+)", lambda m: f"( _\tbv{int(m[1], 16)}\n{4 * len(m[1])} )",
                      text)
    # Solvers echo success per command, so never inside a wrapped S-expression
    if mode == "success" and at_start:
        emit("success")
    if limits.work:
        text = re.sub(r"(:rlimit-count\s+)(\d+)", lambda m: m[1] + str(int(m[2]) + limits.work),
                      text)
    if mode == "multiline" and text.startswith("(") and not text.startswith("(error"):
        for tok in text.split():
            emit(tok)
    elif mode == "indent":
        emit(" \t" + text)
    else:
        emit(text)


def scan_depth(text, left, in_string):
    """Paren depth of text, ignoring parens inside SMT string literals"""
    for char in text:
        if in_string:
            in_string = char != '"'
        elif char == '"':
            in_string = True
        elif char == "(":
            left += 1
        elif char == ")":
            left -= 1
    return left, in_string


def read_full(first):
    """Return the complete S-expression reply that starts at first"""
    chunks = [first]
    left, in_string = scan_depth(first, 0, False)
    while left > 0:
        cont = proc.stdout.readline()
        if not cont:
            break
        chunks.append(cont.rstrip("\n"))
        left, in_string = scan_depth(cont, left, in_string)
    return chunks


def term_end(text, first):
    """The end of the SMT-LIB term of text that starts at first"""
    if text[first] != "(":
        last = first
        while last < len(text) and not text[last].isspace() and text[last] != ")":
            last += 1
        return last
    level = 0
    for last in range(first, len(text)):
        level += {"(": 1, ")": -1}.get(text[last], 0)
        if level == 0:
            return last + 1
    return len(text)


def false_values(text):
    """A (get-value) reply with the value of each (term value) pair made #b0, the terms kept"""
    out = []
    pos = text.index("(") + 1
    out.append(text[:pos])
    while pos < len(text):
        if text[pos] != "(":
            out.append(text[pos])
            pos += 1
            continue
        pair_end = term_end(text, pos)
        # The term, then the value: the last term before the pair's closing parenthesis
        term_start = pos + 1
        while text[term_start].isspace():
            term_start += 1
        value_start = term_end(text, term_start)
        out.append(text[pos:value_start] + " #b0)")
        pos = pair_end
    return "".join(out)


def mute():
    """Close the reply pipe but keep running until the runtime gives up on this solver"""
    os.close(1)
    proc.kill()
    proc.wait()
    parent = os.getppid()
    while os.getppid() == parent:
        time.sleep(0.05)
    sys.exit(0)


def swallow(first):
    """Drop the rest of a real S-expression reply that was replaced"""
    read_full(first)


replies = 0
limited_checks = 0  # LIMIT_MODES: checks under a resource limit answered
poisoned = None  # cut_poisons: the (reset)s sent when the check answered unknown was
seen_unsat = False
done = bool(once) and os.path.exists(once)
marker_next = False  # err_marker: the next status follows an error holding the marker
junk_next = False  # whole_fail: the next reply is replaced too
cut_next = False  # wide_core_cut: the next status is answered unknown
whole_seen = 0  # Replies asking d whole, or g by array
sat_scope = None  # err_cell: the scope of the last sat
depth = 0  # Paren depth of the reply being forwarded, so wrapped ones stay intact
inside = False  # Inside an SMT string literal, where parens do not nest

for line in proc.stdout:
    line = line.rstrip("\n")
    if side and side != str(int(limits.checker)):
        emit(line)
        continue
    if sizes_over and not sizes_seen["seen"]:
        names, value = sizes_over.split("=")
        line = re.sub(r"\((" + names + r") #x[0-9a-f]+\)", r"(\1 " + value + ")", line)
    if solver_name and line.startswith("(:name "):
        line = '(:name "' + solver_name + '")'
    if mode in ("csa_unsupported", "limit_unsupported") and line in (TAMPER_MARK,
                                                                     '"' + TAMPER_MARK + '"'):
        emit("unsupported")
        continue
    if line in (UNSAT_MARK, '"' + UNSAT_MARK + '"'):
        emit('(error "produce-unsat-assumptions is not set")')
        continue
    if line in (GET_MARK, '"' + GET_MARK + '"'):
        emit(get_reply)
        continue
    # z3 prints an echoed string bare; SMT-LIB 2.6 section 4.2.9 keeps its quotes
    if mode in ("err_cell", "err_extra") and line == "vl_resync":
        line = '"vl_resync"'
    at_reply_start = depth == 0
    depth, inside = scan_depth(line, depth, inside)
    is_status = line in ("sat", "unsat", "unknown")
    if is_status and unknown_statuses:
        statuses += 1
        if statuses in unknown_statuses:
            emit("unknown")
            continue
    if mode in LIMIT_MODES and is_status:
        runtime, solver, resets, after, slow, ignored = limits.checks.popleft()
        limited_checks += solver != 0
        if mode == "strict_limit" and (runtime or after) and not solver:
            emit('(error "tamper: a check the runtime limited is not limited")')
        elif ignored or (mode == "lift_ignored" and slow):
            emit("unknown")
        elif mode in ("slow_match", "strict_limit") and slow and solver:
            if mode == "slow_match":
                poisoned = resets
            emit("unknown")
        elif mode == "strict_limit" and limits.checker and not solver:
            emit("unsat")
        elif mode == "unknown_limited" and (limits.pending if limit_value else solver):
            limits.pending = False
            emit("unknown")
        elif solver and limited_checks == at and mode in ("cut_poisons", "strict_limit"):
            poisoned = resets
            emit("unknown")
        elif solver and limited_checks in CUTS and mode == "cut_at":
            poisoned = resets
            emit("unknown")
        elif mode in ("cut_at", "cut_poisons", "slow_match") and poisoned == resets:
            emit("unknown")
        else:
            emit(line)
        continue
    if mode in STATUS_MODES:
        counted = is_status
    elif mode in REPLY_MODES:
        # Only a first line opens a reply; a wrapped continuation is not a new one. The
        # solver's name, asked once as it starts, is not counted.
        counted = at_reply_start and line.startswith("(") and not line.startswith("(:name ")
    elif mode in SELECT_MODES:
        counted = at_reply_start and line.startswith("(((select")
    elif mode in CELL_MODES:
        counted = (is_status and scopes.pushed and scopes.cell_after is not None
                   and scopes.count > scopes.cell_after)
        if is_status and scopes.pushed and scopes.cell_after is None:
            if line == "unsat" and sat_scope == scopes.count:
                scopes.cell_after = scopes.count
            sat_scope = scopes.count if line == "sat" else None
    elif mode in RECHECK_MODES:
        counted = is_status and seen_unsat
    elif mode in PHASE_MODES:
        counted = at_reply_start and line.startswith("((x")
    elif mode in PHASE_VALUE_MODES:
        counted = at_reply_start and line.startswith(PHASE_VALUE_MODES[mode][0])
    elif mode in WHOLE_MODES or mode in OUTER_MODES:
        sizes = ("__Vd_size", ) if mode in WHOLE_MODES else ("select __Vg_elem_", "__Vg_elem_")
        counted = at_reply_start and line.lstrip("(").startswith(sizes)
    elif mode in ASSUME_MODES:
        counted = at_reply_start and re.match(r"\(__Va\d", line) is not None
    elif mode in CORE_MODES:
        counted = at_reply_start and line.startswith("(__Vcons")
    else:
        counted = at_reply_start and line.startswith("((")
    if line == "unsat":
        seen_unsat = True
    if counted:
        replies += 1
    if marker_next and is_status:
        marker_next = False
        emit('(error "injected command rejected, then')
        emit("vl_resync")
        emit('in its text")')
    # The Nth reply asking d whole, or g by array (every one for outer_all), among those of sizes
    if (mode in WHOLE_MODES or mode in OUTER_MODES) and counted and not done:
        whole_text = "\n".join(read_full(line))
        depth, inside = 0, False
        key = "(d " if mode in WHOLE_MODES else "((select g #x00000000) "
        start = whole_text.find("((select g #x" if mode == "outer_all" else key)
        whole_seen += start >= 0
        if start < 0 or whole_seen < at:
            emit(whole_text)
            continue
        done = mode != "outer_all"
        if mode == "whole_error":
            emit('(error "line 1 column 13: unsupported term")')
            continue
        while start >= 0:
            end = start
            nest = 0
            for end in range(start, len(whole_text)):
                nest += {"(": 1, ")": -1}.get(whole_text[end], 0)
                if nest == 0:
                    break
            entry = whole_text[start:end + 1]
            if mode in ("whole_twice", "outer_twice"):
                entry += " " + entry
            elif mode == "outer_all":
                entry = entry[:entry.index(")") + 1] + " " + WA + ")"
            elif mode in ("outer_extra", "outer_narrow"):
                head = "((select g #x0) " if mode == "outer_narrow" else key
                extra = ") ((select g #x00000063) " + WA if mode == "outer_extra" else ""
                entry = head + WHOLE_MODES["whole_lets"] + extra + ")"
            else:
                entry = key + WHOLE_MODES[mode.replace("outer_", "whole_")] + ")"
            whole_text = whole_text[:start] + entry + whole_text[end + 1:]
            start = -1 if done else whole_text.find("((select g #x", start + len(entry))
        emit(whole_text)
        junk_next = mode == "whole_fail"
        continue
    # wide_core: an unsat assumptions reply names every literal assumed
    if mode in ("wide_core", "wide_core_cut") and at_reply_start and line.startswith("(__Va"):
        swallow(line)
        depth, inside = 0, False
        emit("(" + " ".join(assumed.literals) + ")")
        cut_next = mode == "wide_core_cut" and not done
        continue
    if cut_next and is_status:
        cut_next = False
        done = True
        emit("unknown")
        continue
    if mode == "unknown_or" and is_status and ors.pending and not done:
        ors.pending = False
        done = True
        emit("unknown")
        continue
    if mode == "false_values" and at_reply_start and line.startswith("((") and ors.values:
        if not done:
            done = True
            if once:
                with open(once, "w", encoding="utf-8"):
                    pass
            emit(false_values("\n".join(read_full(line))))
            depth, inside = 0, False
            continue
        ors.values = False
    # whole_fail: the reply asking d by element after the one replaced
    if junk_next and at_reply_start and line.startswith("(("):
        junk_next = False
        swallow(line)
        depth, inside = 0, False
        emit("((__Vd_size #x00000064) (zz #x00))")
        continue
    acting = counted and replies >= at and not done and mode not in STREAM_MODES
    if not acting:
        forward(line, at_reply_start)
        continue
    if once:
        with open(once, "w", encoding="utf-8"):
            pass

    done = True

    if mode == "bad_base":
        emit("((a #z01) (b #x12))")
        swallow(line)
        continue
    if mode == "bad_digits":
        emit("((a #x0b) (b #xgg))")
        swallow(line)
        continue
    if mode == "bad_index":
        emit("(((select q #xgg) #x15) ((select q #x00000001) #x15)"
             " ((select q #x00000002) #x15))")
        swallow(line)
        continue
    # A well-formed reply whose second value is unusable: the first must not
    # reach the variable either
    if mode == "bad_value":
        emit("((a #x0b) (b bogus))")
        swallow(line)
        continue
    if mode == "bare_hash":
        emit("((a #x0b) (b #))")
        swallow(line)
        continue
    if mode == "binary":
        emit("((a #b00001011) (b #b00010010))")
        swallow(line)
        continue
    if mode == "frozen_value":
        emit("((f #x0b) (g #x!))")
        swallow(line)
        continue
    # Indexed literals the parser must reject: the first, valid one must not be written either
    bad_bv = {
        "bv_digits": "(_ bvx12 8)",
        "bv_long": "(_ bv123456789 8)",
        "bv_overflow": "(_ bv256 8)",
        "bv_sort": "(_ bv0 2147483647)"
    }
    if mode in bad_bv:
        emit("((a (_ bv11 8)) (b " + bad_bv[mode] + "))")
        swallow(line)
        continue
    if mode == "close_stdin_at":
        proc.kill()
        proc.wait()
        os.close(0)
        forward(line, at_reply_start)
        sys.exit(0)
    if mode == "core_junk":
        emit("junk((__Vcons0))")
        proc.kill()
        proc.wait()
        sys.exit(0)
    # The base model comes first, so a later one belongs to a diversity round
    if mode == "diversity_model":
        emit("(((select q #x00000000) bogus))")
        swallow(line)
        continue
    if mode == "dup_model":
        emit("((a #x0b) (a #x0c) (b #x05))")
        swallow(line)
        continue
    if mode == "err_assume":
        emit('(error "injected assumptions error")')
        swallow(line)
        continue
    if mode == "err_core":
        emit('(error "injected core error")')
        swallow(line)
        continue
    if mode in ("err_cell", "err_extra"):
        emit('(error "injected earlier command rejected")')
        forward(line, at_reply_start)
        continue
    if mode == "err_marker":
        emit('(error "injected command rejected")')
        marker_next = True
        continue
    if mode == "err_multiline":
        emit('(error "injected')
        emit('multiline error")')
        continue
    if mode == "err_once":
        emit('(error "injected command rejected")')
        continue
    if mode == "err_mute":
        emit('(error "injected command rejected")')
        mute()
    # The first phase value reply always precedes the final phased model
    if mode == "err_phase":
        emit('(error "injected phase value error")')
        swallow(line)
        continue
    if mode == "err_reply":
        emit('(error "injected reply error")')
        swallow(line)
        continue
    if mode == "err_trunc":
        emit('(error "unterminated')
        proc.kill()
        proc.wait()
        sys.exit(0)
    if mode == "err_unbal":
        emit('(error "unbalanced"))')
        continue
    if mode == "err_unbal_cont":
        emit('(error "unbalanced"')
        emit('))')
        continue
    if mode == "garbage_assume":
        emit("junk")
        swallow(line)
        continue
    # garbage_at repeats, so it re-arms instead of latching
    if mode == "garbage_at":
        replies = 0
        done = False
        emit("junk")
        continue
    if mode == "garbage_model":
        emit("((a #x0b) junk)")
        swallow(line)
        continue
    if mode == "garbage_status":
        emit("flurble")
        continue
    if mode == "garbage_values":
        emit("junk")
        emit("unsat")
        swallow(line)
        continue
    if mode == "high_digit":
        emit("((a #x0b) (b #b2))")
        swallow(line)
        continue
    if mode == "low_digit":
        emit("((a #x0b) (b #x!))")
        swallow(line)
        continue
    if mode == "model_trunc":
        emit("((a #x0b)")
        proc.kill()
        proc.wait()
        sys.exit(exit_status)
    if mode == "no_digits":
        emit("((a #x0b) (b #x))")
        swallow(line)
        continue
    if mode == "octal":
        emit("((a #o13) (b #o12))")
        swallow(line)
        continue
    if mode == "oor_assume":
        emit("(__Va99999999999999)")
        swallow(line)
        continue
    # Only the final phase queries every variable, so only that reply names y
    if mode == "phase_model":
        replies = 0  # Re-arm until the final phase is seen
        done = False
        parts = read_full(line)
        if "(y " in " ".join(parts):
            emit('(error "injected phased model error")')
        else:
            for part in parts:
                forward(part, part is parts[0])
        continue
    if mode in PHASE_VALUE_MODES:
        parts = read_full(line)
        if PHASE_VALUE_MODES[mode][1] in " ".join(parts):
            # A final model is not a phase value reply; re-arm for the next one
            replies -= 1
            done = False
            for part in parts:
                forward(part, part is parts[0])
        else:
            emit(PHASE_VALUE_MODES[mode][2])
        continue
    if mode == "phase_trunc":
        emit("((x")
        proc.kill()
        proc.wait()
        sys.exit(0)
    # Malformed selects, in a reply that answers each other element. The duplicate takes the
    # place of q[1], so the reply still has as many answers as requested.
    q_rest = (" ((select q #x00000002) #x15)"
              " ((select wide #x0000000123456789abcdef01) #x4d) (z #x00))")
    bad_select = {
        "select_digit": "((select q #x00000000 0) #x15) ((select q #x00000001) #x15)",
        "select_arity":
        "((select (select q #x00000000) #x00000000) #x15) ((select q #x00000001) #x15)",
        "select_carry": "((select q (_ bv4294967296 32)) #x15) ((select q #x00000001) #x15)",
        "select_dup": "((select q #x00000000) #x15) ((select q #b" + "0" * 32 + ") #x16)",
        "select_empty": "((select e #x00000000) #x15) ((select q #x00000001) #x15)",
        "select_lead": "((select q 0 #x00000000) #x15) ((select q #x00000001) #x15)",
        "select_narrow": "((select q #b0) #x15) ((select q #x00000001) #x15)",
        "select_octal": "((select q #o00000000000) #x15) ((select q #x00000001) #x15)",
        "select_wide": "((select q #x100000000) #x15) ((select q #x00000001) #x15)",
        "select_extra": "((select q #x00000000 #x00000001) #x15) ((select q #x00000001) #x15)",
        "select_prefix": "((selectx q #x00000000) #x15) ((select q #x00000001) #x15)",
        "select_scalar": "((select z #x00000000) #x15) ((select q #x00000001) #x15)",
        "select_unknown": "((select q #x00000003) #x15) ((select q #x00000001) #x15)",
        "select_whole": "(q #x15) ((select q #x00000001) #x15)"
    }
    if mode in bad_select:
        emit("(" + bad_select[mode] + q_rest)
        swallow(line)
        continue
    if mode == "short_model":
        emit("((a #x0b))")
        swallow(line)
        continue
    # Naming the already dropped __Va0 leaves the real conflict in place, so every round
    # stays unsat up to the round limit; it keeps acting instead of latching
    if mode == "stale_assume":
        done = False
        emit("(__Va0)")
        swallow(line)
        continue
    if mode == "unknown_once":
        emit("unknown")
        continue
    if mode == "unknown_reason_once":
        emit("unknown (RESOURCEOUT)")
        continue
    if mode == "unknown_twice":
        emit("unknown")
        done = replies >= at + 1
        continue
    if mode == "unknown_thrice":
        emit("unknown")
        done = replies >= at + 2
        continue
    if mode == "unknown_var":
        emit("((zzz #x01) (b #x12))")
        swallow(line)
        continue
    # Every re-solve answers the same way, so this re-arms instead of latching
    if mode == "unsat_recheck":
        replies = 0
        seen_unsat = False
        done = False
        emit("sat")
        continue
    if mode == "unsupported_once":
        emit("unsupported")
        continue
    if mode == "value_digit":
        emit("((a #x0b 0) (b #x12))")
        swallow(line)
        continue
    if mode == "value_lead":
        emit("((a 0 #x0b) (b #x12))")
        swallow(line)
        continue
    if mode == "value_narrow":
        emit("((a #b0) (b #x12))")
        swallow(line)
        continue
    if mode == "value_wide":
        emit("((a #x00b) (b #x12))")
        swallow(line)
        continue
    if mode == "upper_hex":
        emit("((a #xAB) (b #x12))")
        swallow(line)
        continue
    forward(line, at_reply_start)

    if mode in ("die_at", "die_status_at"):
        proc.kill()
        proc.wait()
        sys.exit(exit_status)
    if mode == "mute_at":
        mute()
