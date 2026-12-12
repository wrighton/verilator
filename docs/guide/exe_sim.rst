..
   SPDX-FileCopyrightText: 2003-2026 Wilson Snyder
   SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

.. _simulation runtime arguments:

Simulation Runtime Arguments
============================

The following are the arguments that may be passed to a Verilated
executable, provided that executable calls
``VerilatedContext*->commandArgs(argc, argv)``.

All simulation runtime arguments begin with "+verilator", so that the
user's executable may skip over all "+verilator" arguments when parsing its
command line.

Summary:

   .. include:: ../_build/gen/args_verilated.rst

Options:

.. option:: +verilator+assert+lock

   Only allow command line options to disable / enable assertions.
   Disables RTL from changing assertion handling via ``$asserton``,
   ``$assertoff``, and ``$assertcontrol``. Also prevents ``VerilatedContext*``
   assertion control functions from updating assertion handling.

.. option:: +verilator+converge+limit+<value>

   Set how many iterations each scheduling region loop may take within one
   evaluation before the model fails with a :option:`DIDNOTCONVERGE`
   error, overriding the :vlopt:`--converge-limit` the model was Verilated
   with. Must be between 1 and 2147483647. The C++ equivalent is
   ``VerilatedContext::convergeLimit()``. Either takes effect at each
   model's first evaluation, and at its first evaluation after it is
   restored from a :vlopt:`--savable` checkpoint. A very large limit delays
   the error for a design that never converges, which then appears to hang.

.. option:: +verilator+coverage+file+<filename>

   When a model was Verilated using :vlopt:`--coverage`, sets the filename
   to write coverage data into. Defaults to :file:`coverage.dat`.

.. option:: +verilator+debug

   Enable simulation runtime debugging. Equivalent to
   :vlopt:`+verilator+debugi+4 <+verilator+debugi+\<value\>>`.

   To be useful, the model typically must first be compiled with debug
   capabilities by Verilating with :vlopt:`--runtime-debug` or `-CFLAGS
   -DVL_DEBUG=1`.

.. option:: +verilator+debugi+<value>

   Enable simulation runtime debugging at the provided level.

.. option:: +verilator+error+limit+<value>

   Set number of non-fatal errors (e.g. assertion failures) before exiting
   simulation runtime. Also affects number of `$stop` calls needed before
   exit. Does not affect `$fatal`. Defaults to 1.

.. option:: +verilator+help

   Display help and exit.

.. option:: +verilator+log+file+<filename>

   Log all stdout and stderr to the specified output filename. If not specified
   the normal stdout/stderr streams are used.

.. option:: +verilator+noassert

   Disable assert checking per runtime argument. This is the same as
   calling ``VerilatedContext*->assertOn(false)`` in the model.

.. option:: +verilator+prof+exec+file+<filename>

   When a model was Verilated using :vlopt:`--prof-exec`, sets the
   simulation runtime filename to dump to. Defaults to
   :file:`profile_exec.dat`.

.. option:: +verilator+prof+exec+start+<value>

   When a model was Verilated using :vlopt:`--prof-exec`, the simulation
   runtime will wait until $time is at this value (expressed in units of
   the time precision), then start the profiling warmup, then
   capturing. Generally this should be set to some time that is well within
   the normal operation of the simulation, i.e. outside of reset. If 0, the
   dump is disabled. Defaults to 1.

.. option:: +verilator+prof+exec+window+<value>

   When a model was Verilated using :vlopt:`--prof-exec`, after $time
   reaches :vlopt:`+verilator+prof+exec+start+\<value\>`, Verilator will
   warm up the profiling for this number of eval() calls, then will capture
   the profiling of this number of eval() calls. Defaults to 2, which makes
   sense for a single-clock-domain module where it's typical to want to
   capture one posedge eval() and one negedge eval().

.. option:: +verilator+prof+threads+file+<filename>

   Removed in 5.020. Was an alias for
   :vlopt:`+verilator+prof+exec+file+\<filename\>`

.. option:: +verilator+prof+threads+start+<value>

   Removed in 5.020. Was an alias for
   :vlopt:`+verilator+prof+exec+start+\<value\>`

.. option:: +verilator+prof+threads+window+<value>

   Removed in 5.020. Was an alias for
   :vlopt:`+verilator+prof+exec+window+\<value\>`

.. option:: +verilator+prof+vlt+file+<filename>

   When a model was Verilated using :vlopt:`--prof-pgo`, sets the
   profile-guided optimization data runtime filename to dump to. Defaults
   to :file:`profile.vlt`.

.. option:: +verilator+quiet

   Disable printing the simulation summary report, see :ref:`Simulation
   Summary Report`.

.. option:: +verilator+rand+array+max+<value>

   Sets the most elements ``randomize()`` may give a dynamic array or
   queue. When the solver picks a size over this, as it may for a size the
   constraints leave unbounded, the array instead keeps its size if the
   constraints allow it, else takes the least size they allow (IEEE
   1800-2023 18.4 leaves the size the solver picks to the implementation).
   If they allow no size within this, ``randomize()`` reports a warning
   naming the array, and returns 0 without changing any variable. Default
   is 1048576.

.. option:: +verilator+rand+reset+<value>

   When a model was Verilated using :vlopt:`--x-initial unique
   <--x-initial>`, sets the simulation runtime initialization technique. 0
   = Reset to zeros. 1 = Reset to all-ones. 2 = Randomize. See
   :ref:`Unknown States`.  Default is 0.

.. option:: +verilator+rand+sampler+<name>

   Choose which component implements sampling for the values that
   ``randomize()`` returns.

   With ``default`` (the default unless changed as below), Verilator
   uses an internal algorithm to sample results provided by the solver
   to achieve well-distributed results.

   With ``solver``, the solver is responsible for providing well-distributed
   results according to the supplied seed. Verilator passes the seed with
   the SMT-LIB ``:random-seed`` option, so results only vary if the solver
   uses that seed to randomize its solutions. A solver that does not may
   return the same solution for every ``randomize()`` call. Constraints that
   the default would sample without the solver (see
   :vlopt:`-fno-constraint-fast`) are also given to the solver.

   A ``dist`` constraint given to the solver whose weights, bounds and
   guards read no random variable, and whose class solves in one phase (no
   ``solve before``, random array size, or function of random arguments),
   is drawn by its weights against the solver, before the other values are
   picked: an item by its weight among the items holding a value the other
   constraints allow, then a value of the item by uniform trials (see
   :ref:`SystemVerilog 2023 (IEEE 1800-2023) Support` for files of earlier
   editions). Other ``dist`` constraints keep their bucket drawn before the
   solve, which other constraints may override. The solver checks a draw
   takes are limited, as are the values it tries in the item drawn, so a
   draw that is unusually hard to satisfy may stop early, keeping the item
   drawn: the constraint still holds, but its values may not follow its
   weights. :option:`+verilator+debug` reports such a draw. With
   ``solver``, the draw is still taken, and the other values are left to
   the solver.

   The default sampler can also be specified using the
   :option:`VERILATOR_RAND_SAMPLER` environment variable.

.. option:: +verilator+seed+<value>

   For $random and :vlopt:`--x-initial unique <--x-initial>`, set the
   simulation runtime random seed value. If not specified, the seed
   defaults to 1. If specified as 0, a non-zero seed is generated at
   startup; the picked value is exposed through ``$get_initial_random_seed``
   so the run can be reproduced later by passing
   ``+verilator+seed+<that_value>``.

.. option:: +verilator+solver+file+<filename>

   If specified, when the randomization solver is used, open the given
   filename for writing, and log all random solver commands and responses
   to it.

.. option:: +verilator+solver+persist

   With the z3 solver, keep the constraints that consecutive randomize()
   calls share asserted in the solver across calls, instead of building
   every call's problem again, which makes classes randomized many times
   faster to solve. The solver's answers then depend on the calls before,
   so a call's results depend on the randomize() calls made before it, not
   only on its object's random state; a run stays reproducible for a given
   seed. Used only in a model verilated without threads; if randomize() is
   called from a second thread or simulation context, a warning is given
   and every later call is solved afresh. Off by default.

.. option:: +verilator+solver+soft+drop

   When the randomization solver cannot decide within its resource limit
   whether a soft constraint can hold, drop that soft constraint and every
   soft constraint of lower priority, and warn once per constraint, instead
   of making randomize() return 0. A dist the solver cannot draw by its
   weights in time is given a value of the solution found, with a warning,
   in either case. The values given then satisfy every hard constraint, but
   may leave out soft constraints that could hold (IEEE 1800-2023 18.5.13
   discards only those that no solution satisfies). Off by default.

.. option:: +verilator+V

   Shows the verbose version, including configuration information.

.. option:: +verilator+version

   Displays program version and exits.

.. option:: +verilator+vpi+<library>[:<bootstrap>]

   Load a VPI shared library before simulation starts. Only available when the
   model was Verilated with :vlopt:`--vpi` and :vlopt:`--main` (or
   :vlopt:`--binary`). ``<library>`` is the path to the shared library. If
   ``:<bootstrap>`` is given, that named no-argument function is called;
   otherwise the library's ``vlog_startup_routines`` array (IEEE 1800 38.37.2) is
   invoked. May be repeated to load multiple libraries.

   Runtime loading is supported on POSIX platforms only (it relies on the
   executable exporting its VPI symbols to the loaded library); on Windows the
   argument is rejected and the VPI code must instead be statically linked
   into the model. Where the linker supports a dynamic list
   (``-Wl,--dynamic-list``), the executable exports only the VPI and svdpi
   functions, the model's DPI export functions, and the functions and data of
   the :vlopt:`--exe` sources and of the object and archive files given to
   the link, which a loaded library may call; otherwise it exports all its
   symbols (``-rdynamic``). Of an archive made by :vlopt:`--lib-create`, only
   the DPI export functions, listed in the :file:`lib<name>.dynamic.list` file
   beside it, are exported. The symbols of libraries given as ``-l<name>`` are
   not exported; add ``-LDFLAGS -rdynamic`` to export all symbols. The same
   holds for an executable built with the CMake ``verilate()`` command, for
   its own sources, the object and archive files it links by path, and the
   library targets made by :vlopt:`--lib-create` it links directly: the
   symbols of other library targets it links by name, or indirectly, are not
   exported; configure with ``-DVERILATOR_LINKER_DYNAMIC_LIST=OFF`` to export
   all symbols, as it does also without ``nm``. A model verilated into a
   library target gets neither the export nor the dl library, which the
   executable linking it must then provide. Where the linker takes no
   dynamic list, a DPI export function in an archive member nothing in the
   executable references, as with :vlopt:`--output-split` or for a
   hierarchical block in a CMake build, is not linked, so a loaded library
   cannot call it.

.. option:: +verilator+wno+unsatconstr+<value>

   Disable unsatisfied constraint warnings at simulation runtime. When set to
   1, warnings about unsatisfied constraints during ``randomize()`` calls will
   not be displayed. Defaults to 0 (warnings enabled). This can also be
   controlled via the C++ API using
   ``Verilated::threadContextp()->warnUnsatConstr(false)``.
