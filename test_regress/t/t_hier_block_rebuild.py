#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import itertools
import os
import time

import vltest_bootstrap

test.scenarios('vlt')
test.clean_objs()

source = test.obj_dir + "/t.v"
mdir = test.obj_dir + "/build"
text = test.file_contents(test.top_filename)
run_numbers = itertools.count(1)


def build(*flags, fails=False, binary=True, expect="1e 0a"):
    # Build and run as a user does, always in the same directory. Return whether Verilator ran
    # for the blocks or the model using them
    n_run = next(run_numbers)
    logfile = f"{test.obj_dir}/build_{n_run}.log"
    test.run(logfile=logfile,
             fails=fails,
             cmd=[
                 os.environ["VERILATOR_ROOT"] + "/bin/verilator",
                 *(["--binary"] if binary else ["--cc", "--exe", "--main", "--timing"]),
                 "--hierarchical", "--prefix", "Vt", "--top-module", "t", "-j", "2", "--Mdir",
                 mdir, "-CFLAGS", "-O0", *flags, source
             ])
    test.file_grep_not(logfile, r"re-entered")
    if binary and not fails:
        run(n_run, expect)
    return "hierMkArgs.f" in test.file_contents(logfile)


def run(n_run, expect):
    logfile = f"{test.obj_dir}/sim_{n_run}.log"
    test.run(logfile=logfile, cmd=[mdir + "/Vt"])
    test.file_grep(logfile, r"RESULT (.*)", expect)


def make(expect="1e 0a"):
    # Build by the makefile, without Verilator
    n_run = next(run_numbers)
    logfile = f"{test.obj_dir}/make_{n_run}.log"
    test.run(logfile=logfile, cmd=[os.environ["MAKE"], "-C", mdir, "-f", "Vt_hier.mk"])
    test.file_grep_not(logfile, r"re-entered")
    run(n_run, expect)
    return "hierMkArgs.f" in test.file_contents(logfile)


def write(contents):
    time.sleep(1.1)  # So the time of the file changes also where counted in seconds
    test.write_wholefile(source, contents)


def check(got, expected, what):
    if got != expected:
        test.error(f"Verilator {'ran' if got else 'did not run'} again {what}")


write(text)
build()
check(build(), False, "with nothing changed")
# The same contents, but newer than what was made
write(text)
check(build(), True, "for a newer source")
check(build(), False, "after a run for a newer source")
write(text)
check(make(), True, "for a newer source, by make")
check(make(), False, "after a run for a newer source, by make")
# A changed block
changed = text.replace("y = a ^ c", "y = a - c")
write(changed)
build(expect="0a f6")
# A failed run, after which all is as before, or the block is another one
write("`define TEST_ERROR\n" + changed)
build(fails='any')
write(changed)
build(expect="0a f6")
write("`define TEST_ERROR\n" + changed)
build(fails='any')
write(text)
build()
# An option changing the wrappers of the blocks, refused for the model using them
build("--threads", "2")
build("--threads", "2", "-fhier-reuse", fails='any')
build("--threads", "3")
build("--threads", "2", "-fhier-reuse", fails='any')
build("--threads", "3")
check(build("--threads", "3"), False, "after a refused option")
build()
# An interrupted run leaves no makefile for the model
os.unlink(mdir + "/Vt.mk")
check(build(), True, "without a makefile")
check(build(), False, "after a run without a makefile")
# Not skipping runs for identical sources, and only making the C++
write(text)
build("--no-skip-identical")
build(binary=False)
write(text)
build(binary=False)
make()

test.passes()
