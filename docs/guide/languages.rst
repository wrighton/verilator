..
   SPDX-FileCopyrightText: 2003-2026 Wilson Snyder
   SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

***************
Input Languages
***************

This section describes the languages Verilator takes as input. See also
:ref:`Verilator Control Files`.


Language Standard Support
=========================

Verilog 2001 (IEEE 1364-2001) Support
-------------------------------------

Verilator supports most Verilog 2001 language features. This includes
signed numbers, "always @\*", generate statements, multidimensional arrays,
localparam, and C-style declarations inside port lists.


Verilog 2005 (IEEE 1364-2005) Support
-------------------------------------

Verilator supports most Verilog 2005 language features. This includes the
\`begin_keywords and \`end_keywords compiler directives, $clog2, and the
uwire keyword.


SystemVerilog 2005 (IEEE 1800-2005) Support
-------------------------------------------

Verilator supports ==? and !=? operators, ++ and -- in some contexts,
$bits, $countbits, $countones, $error, $fatal, $info, $isunknown, $onehot,
$onehot0, $unit, $warning, always_comb, always_ff, always_latch, bit, byte,
chandle, const, do-while, enum, export, final, import, int, interface,
logic, longint, modport, package, program, shortint, struct, time, typedef,
union, var, void, priority case/if, and unique case/if.


SystemVerilog 2012 (IEEE 1800-2012) Support
-------------------------------------------

Verilator implements a full SystemVerilog-compliant preprocessor, including
function call-like preprocessor defines, default define arguments,
\`__FILE__, \`__LINE__ and \`undefineall.


SystemVerilog 2017 (IEEE 1800-2017) Support
-------------------------------------------

Verilator supports the 2017 "for" loop constructs and several cleanups IEEE
made in 1800-2017.


SystemVerilog 2023 (IEEE 1800-2023) Support
-------------------------------------------

Verilator supports some of the 2023 improvements, including triple-quoted
string blocks that may include newlines and single quotes.

Verilator implements a full IEEE 1800-2023 compliant preprocessor,
including triple-quoted strings, and \`ifdef expressions.

A ``dist`` range item weighs as a whole, counting values that other
constraints exclude, as IEEE 1800-2023 18.5.3 requires: the range size
times the weight for ``:=``, or the weight for ``:/``. In files processed
as IEEE 1800-2017 or earlier, selected by :vlopt:`--default-language` or a
``+<lang>ext+`` option, each value of the range that remains keeps its own
weight instead. A ``\`begin_keywords`` directive selects only keywords, not
these semantics. In either, a ``dist`` whose items all have a weight of
zero has no member, so the constraint is not satisfied.

``randomize()`` draws the values of ``dist`` constraints by their weights
with solver checks under a resource limit, where the solver takes one. When
the solver cannot draw a ``dist`` within it, the ``dist`` keeps the value
of the solution found before, which satisfies the hard constraints and the
soft constraints kept but is not drawn by the weights, a deviation from
IEEE 1800-2023 18.5.3, and a warning, "Solver took too long drawing this
dist by its weights", is given once per ``dist``. This is a simulator
policy for a slow draw, not a finding that the weighted values are
infeasible.

When the solver cannot spread a solution within the limit, nor find it
again with random hashes, ``randomize()`` returns the solution found, which
satisfies the constraints but is not spread: every value, those of members
that no constraint names included, keeps the solution's value, and the
warning "Solver took too long spreading the solution" is given once per
class.

When the solver takes a resource limit and the solve has a hard constraint,
the selection of the soft constraints, including the picks of ``dist``
constraints, is checked under the same resource limit, for a group of many
soft constraints multiplied by one per 64 of them, up to 32; otherwise
without one. A soft constraint the solver cannot decide within it is
checked alone in a fresh session under 16 times that limit, until one is
cut short under it, after which under that limit. A soft constraint the
solver cannot decide within that either is dropped, with the warning
"Solver took too long deciding this soft constraint", given once per
constraint, and the soft constraints of lower priority are selected as
before, so ``randomize()`` gives values that satisfy every hard constraint:
IEEE 1800-2023 18.5.13 discards only a soft constraint that no solution
satisfies, and not deciding in time is no proof of that, so dropping it is
a simulator policy. :vlopt:`+verilator+solver+soft+fail` makes
``randomize()`` return 0 and leave the object as it was instead. When the
hard constraints with the soft constraints kept cannot be decided within
the limit, the hard constraints are checked alone without a limit, and the
solver's work for them (z3's ``:rlimit-count``) sizes the limit of that
call's remaining soft constraint checks: four times that work, at least the
usual limit, multiplied as above for large groups, at most the solver's
largest. The solve that follows the selection, of the hard constraints and
the soft constraints kept, is made first under a limit and then, if cut
short, without one; of a flat solve whose hard constraints that call found
slow, without one at once; and not at all when a model of an earlier check
already satisfies them.


Verilog AMS Support
-------------------

Verilator implements a very small subset of Verilog AMS (Verilog Analog and
Mixed-Signal Extensions) with the subset corresponding to those VMS
keywords with near-equivalents in Verilog IEEE 1364 or SystemVerilog IEEE
1800.

AMS parsing is enabled with :vlopt:`--language VAMS <--language>` or
:vlopt:`--language 1800+VAMS <--language>`.

Verilator implements ceil, exp, floor, ln, log, pow, sqrt, string, and
wreal.


Synthesis Directive Assertion Support
-------------------------------------

Verilator reads any ``//synopsys full_case`` or ``//synopsys
parallel_case`` directives. The same applies to any ``//ambit synthesis``,
``//cadence`` or ``//pragma`` directives of the same form.

When these synthesis directives are discovered, unless
:vlopt:`--no-assert-case` option is used, Verilator will either formally
prove the directive to be true, or, failing that, will insert the
appropriate code to detect failing cases at simulation runtime and print an
"Assertion failed" error message.

Verilator likewise also asserts any "unique" or "priority" SystemVerilog
keywords on case statements, as well as "unique" on if statements. However,
"priority if" is currently ignored.


Time
====

With :vlopt:`--timing`, all timing controls are supported:

- delay statements,
- event control statements not only at the top of a process,
- implicit event expressions (``@*``) of event control statements, and of
  ``always @*`` blocks that contain a timing control, which wait for the
  variables the statement reads,
- intra-assignment timing controls,
- net delays,
- ``wait`` statements,

as well as all flavors of ``fork``.

With :vlopt:`--timing`, processes started by ``initial`` procedures in a
``program`` run in the Reactive region (IEEE 1800-2023 24.3.1), as does
code they call and the processes they fork. Such processes resuming after a
``#0`` delay, and the processes they fork, run in the Reactive region
before the Active region runs again. Without :vlopt:`--timing`, they run in
the Active region like module processes.

The processes that a ``fork..join_none`` forks start in the region the
forking procedure runs in, before the nonblocking assignment updates of the
time step (IEEE 1800-2023 9.3.2), except when the forking procedure is
combinational (``always @*``, ``always_comb``). These start after the
nonblocking assignment updates.

Each occurrence of a named event wakes every process waiting on it when it
occurs (IEEE 1800-2023 15.5.1). The ``iff`` condition of a statically
scheduled event control in a module, naming directly an event variable that
only ``->`` statements of the variable itself trigger, and that is not
otherwise used, as when assigned, passed to a subroutine or named in
another event expression such as ``@(sel ? e : f)``, qualifies an
occurrence by its value when the event is triggered (IEEE 1800-2023
9.4.2.3). Otherwise, as for an event control in a class method, a compound
event expression such as ``@(sel ? e : f)``, an array element or an
interface event, or an event also triggered with ``->>`` or passed by
``ref``, the condition is evaluated together with the event control, and a
later wait that clears the shared fired state of the event can hide an
occurrence from such a statically scheduled event control that has not yet
observed it.

Compiling a Verilated design that uses these features requires a compiler
with C++20 coroutine support, e.g. Clang 5, GCC 10, or newer.

Rising/falling/turn-off delays are currently unsupported and cause the
:option:`RISEFALLDLY` warning.

Minimum/typical/maximum delays are currently unsupported. The typical delay
is always the one chosen. Such expressions cause the :option:`MINTYPMAXDLY`
warning.

Another consequence of using :vlopt:`--timing` is that the :vlopt:`--main`
option generates a main file with a proper timing eval loop, eliminating
the need for writing any driving C++ code. You can simply compile the
simulation (perhaps using :vlopt:`--build`) and run it.

With :vlopt:`--no-timing`, all timing controls cause the :option:`NOTIMING`
error, except:

- delay statements - they are ignored (as they are in synthesis), though
  they do issue a :option:`STMTDLY` warning,
- intra-assignment timing controls - they are ignored, though they do issue
  an :option:`ASSIGNDLY` warning,
- net delays - they are ignored,
- event controls at the top of the procedure,

Forks cause this error as well, except:

- forks with no statements,
- ``fork..join`` or ``fork..join_any`` with one statement,
- forks with :vlopt:`--bbox-unsup`.

If neither :vlopt:`--timing` nor :vlopt:`--no-timing` is specified, all
timing controls cause the :option:`NEEDTIMINGOPT` error, except event
controls at the top of the process. Forks cause this error as well, except:

- forks with no statements,
- ``fork..join`` or ``fork..join_any`` with one statement,
- forks with :vlopt:`--bbox-unsup`.

Timing controls and forks can also be ignored in specific files or parts of
files. The :option:`/*verilator&32;timing_off*/` and
:option:`/*verilator&32;timing_off*/` metacomments will make Verilator
ignore the encompassed timing controls and forks, regardless of the chosen
:vlopt:`--timing` or :vlopt:`--no-timing` option. This can also be achieved
using the :option:`timing_off` and :option:`timing_off` options in
Verilator Control Files.


.. _language limitations:

Language Limitations
====================

This section describes the language limitations of Verilator. Many of these
restrictions are by intent.

Synthesis Subset
----------------

Verilator supports the Synthesis subset with other verification constructs
being added over time. Verilator also simulates events as Synopsys's Design
Compiler would, namely given a block of the form:

.. code-block:: sv

   always @(x) y = x & z;

This will recompute y when there is a potential for change in x or a change
in z; that is when the flops computing x or z evaluate (which is what
Design Compiler will synthesize.) A compliant simulator will only calculate
y if x changes. We recommend using always_comb to make the code run the
same everywhere. Also avoid putting $displays in combo blocks, as they may
print multiple times when not desired, even on compliant simulators as
event ordering is not specified.


Signal Naming
-------------

To avoid conflicts with C symbol naming, any character in a signal name
that is not alphanumeric nor a single underscore will be replaced by
`__0hh` where `hh` is the hex code of the character. To avoid conflicts
with Verilator's internal symbols, any double underscore is replaced with
`___05F` (5F is the hex code of an underscore.)


Bind
----

Verilator supports bind to a target module name, and to an instance path,
e.g. ``bind top.gen[1].u_sub monitor u_monitor (.*);``, which binds into
that instance only (IEEE 1800-2023 23.11). A bind to an instance path is
not supported inside a generate construct; into a hierarchical block;
through an arrayed instance, an unnamed generate block, or generate blocks
sharing a name; starting at a module that is neither a top module nor the
module containing the bind; with a generate loop index that is not made of
literals; binding instances of different modules with the same name into
iterations of one generate loop; or, in a bind inside a module, with a path
that is not below that module.


Class
-----

Verilator class support is limited but in active development. Verilator
supports members, methods, class extend, and class parameters.

A class declared in a module refers to the variables and tasks of the
instance it is declared in. When such a class refers to them and the module
is instantiated more than once, Verilator makes a copy of the module, and
of the modules above it, for each instance, so the class's static members
are then also per instance; otherwise one class serves all instances. A
class declared in an interface is not copied, as a virtual interface may
refer to any instance, so when the interface is instantiated more than
once, the class may not refer to the interface's variables, or call its
tasks that use them.


Dotted cross-hierarchy references
---------------------------------

Verilator supports dotted references to variables, functions, and tasks in
different modules. The portion before the dot must have a constant value;
for example a[2].b is acceptable, while a[x].b is generally not.

References into generated and arrayed instances use the instance names
specified in the Verilog standard; arrayed instances are named
``{instanceName}[{instanceNumber}]`` in Verilog, which becomes
``{instanceName}__BRA__{instanceNumber}__KET__`` inside the generated C++
code.


Latches
-------

Verilator is optimized for edge-sensitive (flop-based) designs. It will
attempt to do the correct thing for latches, but most performance
optimizations will be disabled around the latch.


Structures and Unions
---------------------

All structures and unions are scheduled together, which means that
generating one member of a structure from blocking, and another from
non-blocking assignments is unsupported.


.. _unknown states:

Unknown States
--------------

Verilator is mostly a two-state simulator, not a four-state simulator.
However, it has two features that uncover most initialization bugs
(including many that a four-state simulator will miss.)

Identity comparisons (=== or !==) are converted to standard ==/!= when
neither side is a constant. This may make the expression yield a different
result than a four-state simulator. An === comparison to X will always be
false, so that Verilog code which checks for uninitialized logic will not
fire.

Assigning X to a variable will assign a constant value as determined by the
:vlopt:`--x-assign` option. This allows runtime randomization; thus, if the
value is used, the random value should cause downstream errors. Integers
also get randomized, even though the Verilog 2001 specification says they
initialize to zero. However, randomization happens at initialization time;
hence, during a single simulation run, the same constant (but random) value
will be used every time the assignment is executed.

All variables, depending on :vlopt:`--x-initial` setting, are typically
randomly initialized using a function. You can determine that reset is
working correctly by running several random simulation runs. On the first
run, have the function initialize variables to zero. On the second, have it
initialize variables to one. On the third and following runs, have it
initialize them randomly. If the results match, reset works. (Note that
this is what the hardware will do.) In practice, setting all variables to
one at startup finds the most problems (since control signals are typically
active-high).

:vlopt:`--x-assign` applies to variables explicitly initialized or assigned
an X. Uninitialized clocks are initialized to zero, while all other state
holding variables are initialized to a random value. Event-driven
simulators will generally trigger an edge on a transition from X to 1
(posedge) or X to 0 (negedge). However, by default, since clocks are
initialized to zero, Verilator will not trigger an initial negedge. Some
code (particularly for reset) may rely on X->0 triggering an edge. The
:vlopt:`--x-initial-edge` option enables this behavior. Comparing runs with
and without this option will find such problems.


Tri/Inout
---------

Verilator converts some simple tristate structures into two state. Pullup,
pulldown, bufif0, bufif1, notif0, notif1, pmos, nmos, tri0 and tri1 are
also supported. Simple comparisons with ``=== 1'bz`` are also supported.

An assignment of the form:

.. code-block:: sv

   inout driver;
   wire driver = (enable) ? output_value : 1'bz;

Will be converted to:

.. code-block:: sv

   input driver;        // Value being driven in from "external" drivers
   output driver__en;   // True if driven from this module
   output driver__out;  // Value being driven from this module

External logic will be needed to combine these signals with any external
drivers.

A top-level input port has the value the caller writes to it, also if it is
declared tri0 or tri1 or connected to a pullup or pulldown, so before the
first write it has the default value of the model's input, not the pulled
value.

Tristate drivers are not supported inside functions and tasks; an inout
there will be considered a two-state variable that is read and written
instead of a four-state variable. Likewise, a z procedurally assigned to an
element of an unpacked array, queue, or structure, or to a member of a
class object, is stored as a two-state value, the same as an x.

An input port of net kind that is driven inside its module, by a continuous
assignment, an output port connection, or a clocking block output, is
coerced to inout (IEEE 1800-2023 23.3.3.1), so its drivers also reach the
connected net, and are resolved with the other drivers of that net. An
input net port of the parent that such a port is connected to is coerced as
well. The :option:`ASSIGNIN` warning is not reported on a continuous
assignment, gate primitive, or clocking block output driving such a port,
nor a port no instance connects, which needs no coercion. It is still
reported on an output or inout port connection writing the port, including
a user-defined primitive's output, and on any driver of a coerced port that
is not resolved right in all cases, as strengths are not kept across ports
in all cases, nor high impedance across a change of data type or from a
clocking block: one with a driver of an explicit strength specifier, a MOS
switch or other gate of an enable reading a net with a driver of a
strength, a pull or a net type other than wire or tri, as a tri1 net has,
or resolved with such a net, which it may pass on, also through other such
gates, a clocking block output given a value with z of a constant or
parameter, a pull, including one of ```unconnected_drive`` on an
unconnected port, bits its module does not drive where it drives the port
in part, a default value, a net type other than wire or tri (a uwire is
handled as a wire), a force or release, or a port connection writing it;
one that an instance connects to other than a whole net of the instance's
module of its data type with its bits numbered alike; and one connected to
a net with any of these, directly, through aliases, or through the
connections of other ports of any direction to nets, including through
casts, or, where the port is forced or released, to other values. A
clocking block output given z held in a variable or returned by a function
is not reported, and drives 0 in those bits, as through an explicit inout
port. A port written only by a constant z is not coerced, as such a driver
drives nothing, so the warning is reported on it, as on every such driver
if another error is reported first, when coercion is not decided. A port is
not coerced if it is a port of the top-level module, has an unpacked type,
is also written procedurally, or if any instance connects it to something
other than nets, constant bit or part selects of them, concatenations of
those, and supported typed positional net assignment patterns (e.g. to a
variable, a constant, a narrower net, an unpacked array element, or a net
of a module other than an interface by a hierarchical reference), or to an
input port that is not coerced. A supported pattern is positional,
describes a packed structure whose members have basic integral types, and
maps each member to constant bits of a local net declared with a basic
integral type, disjoint from the other members, without changing their
width or state type (IEEE 1800-2023 10.9 and A.8.5). Members backed by a
packed array or packed structure net, or by a nested member, are not
supported. Member-keyed, type-keyed, default and untyped patterns are input
values, not coercion destinations.

An input port of net kind that is written but not coerced, including one
written procedurally inside its module, through a virtual interface, or by
a hierarchical reference, drives the net it is connected to if that net has
no other driver, as the port and the net collapse into one net (IEEE
1800-2023 23.3.3.7). A port written only by continuous assignments of a
constant z is not so written, and a variable never written, other than by a
declaration initializer of all z bits, is that constant z as a whole
continuous assignment value or port connection. The connection may be a
hierarchical reference, and a constant bit, part, or element select of the
net. This fallback requires no other driver. A net has another driver if
anything other than force, release, a continuous assignment of a constant
z, or an output port connection writes any bit of it, if it is connected to
an output port that has another driver, if it is declared tri0 or tri1 or
connected to a pullup or pulldown, if it is an input port connected in any
instance to a value other than a net, or to a net that has another driver,
or set by ```unconnected_drive``, if it is a port of the top-level module,
or if it is public writable. An input port so driven in turn drives the
nets it is connected to in the same way. Two or more such ports connected
by hierarchical references to the same bits of a net, as interfaces bound
into the net's module are, share the net: each drives it and still reads
it, and the net takes the last write of any of them, so a port written
through a virtual interface drives the net while the others observe it.
Where several write at once, the net follows the last write rather than
resolving to x, and :option:`ASSIGNIN`, where reported for these ports,
names the ports sharing the net. Otherwise this fallback does not collapse
two ports connected to overlapping bits of the same net, at any level of
the ports they so drive, nor any of these ports. This is decided for a
module port across all instances of the module, so overlapping bits in one
instance also leave the connections of another instance not collapsed, even
to disjoint bits.

A force or release of a non-port net with tracked tristate drive state also
forces or releases whether each bit is high impedance (IEEE 1800-2023
10.6.2), also through a hierarchical reference from any module. Supported
force values include two-state expressions and direct net reads with
tracked drive state, including packed selects whose indices are
deterministic, side-effect-free expressions without user-defined or DPI
function or method calls. A value whose high impedance bits cannot be
represented is unsupported from either a local or hierarchical reference.
Without such an enable, literal high-impedance force values are
unsupported; dynamically produced high-impedance bits are not tracked by
the value-only lowering. A variable continuously assigned from such a net
holds a two-state value without tracked drive state.

An inout net port and its whole local wire or tri connection share a force
domain (IEEE 1800-2023 10.6.2, 23.3.3.7), so forcing or releasing either
name affects the same resolved net. Both sides must be packed nets of the
same type, without delay, drive strength, pulls (including pulls propagated
through another port), public access, or forceable storage. This applies
below the design top; primary inout handling is unchanged. An ineligible
connection is unsupported when a force or release targets that instance's
port. An unconnected forced inout port is supported only without local
drivers; release leaves it floating.

An input or inout net port is not eligible for a force domain when every
instance connects every bit of it to a bit of an inout port carried
unchanged, as the domain would see only the drive state within the port's
module. Such a port behaves as without force domains: it can read as high
impedance while a driven value reaches it, a forced input port can compare
equal to high impedance, and a force of such an inout port, or a read of
such a forced input port, that cannot be represented that way is
unsupported. A bit is carried through continuous assignments without a
strength, buf gates included, to a net or four-state variable of the
module, a constant select of it wholly in range, or a concatenation of
those; through output, input and inout connections; and through
hierarchical references read in those. It may pass constant selects,
concatenations, replications, extensions, streaming concatenations, and
conditionals whose arms both carry it (Verilator does not model the x an
unknown condition gives there, IEEE 1800-2023 11.4.11). A variable that is
pulled, aliased, writable public (``public_flat_rw``), or written
otherwise, including by a procedural block, a hierarchical reference, or
another instance's inout connection whose port is driven or written in its
module, directly or through its own instances, or forced, carries nothing
further on the bits so written, as does any other construct; a port forced
only through hierarchical references does not so count for the connections
of other instances of its module, as the force may name only one of them.
An inout connection writes the bits of its actual when that is a variable,
a constant select of one or a concatenation of those, and the whole of each
variable it names otherwise; and a driven port counts as driving its whole
actual, whichever bits it drives. A forced variable or input port carries
nothing further either, as it is assumed to hold its forced value, while a
forced inout port still carries, as it resolves its force with its other
drivers. Forces are known only per variable of a module, not per instance
or over time, so this holds whenever and wherever the variable is forced: a
port fed through a variable or input port that some force names keeps its
force domain in every instance of the module, before the force runs, after
its release, and in instances never forced, and a port fed through a forced
inout port stays out of a force domain while it is forced. The search does
bounded work, past which ports stay eligible, as do ports with any instance
that is unconnected or does not carry every bit.

A forced net with a pull reads its pull, not high impedance, on its
undriven bits while it is not forced (IEEE 1800-2023 6.6.5, 28.10).

An input net port that is only forced or released can share that domain
with its eligible wire connections (IEEE 1800-2023 23.3.3.1, 23.3.3.7).
This optional collapse applies only when all instances have compatible
whole-net connections without pulls or hierarchical drivers and each force
has a supported drive state, and not when every instance connects a value
carried from an inout port, as described above. Such a value may be a
variable of the module or interface, or one read through a hierarchical
reference such as a member of an interface port, that is not forced. It may
also be a net a whole-net continuous assignment drives with a constant
containing z bits, or with a conditional operator selecting one, as long as
the net is not itself forced or pulled and no instance output or inout
connection drives it. Such a net qualifies in every instance of its module.
An input port declared without a port kind is a net of the default net type
(IEEE 1800-2023 23.2.2.3), taken as a wire when the default net type is
wire or tri. An input port of a design top, driven from outside the design,
does not collapse with the ports it connects to. While the force is active,
every reader of the shared net sees the forced value, including a clocking
block input when it samples, and its drive state, except as described
below. When the force is released, the shared net immediately takes the
value of its drivers again, or high impedance if it has none (IEEE
1800-2023 10.6.2). Otherwise, the input remains a separate port.

When the force value is a net, or a variable read through a hierarchical
reference, the input also requires that the value cannot depend within a
time step on any forced input port or a net joined with one, that each
force and release of the port names the whole port and is in testbench code
or in code that does not depend on those nets, and that nothing forces or
releases another net or port joined with the port, nor through a
hierarchical reference the port of another instance of its module. A
connection of an input or inout port that is a reference, not hierarchical,
to a packed variable of the module of the instance, of the width of the
port, joins the variable with the port, at any depth; a port of a module
with more than one instance, counting instances of the modules around it,
instance arrays and bound instances, joins each connection with itself, not
the connections with each other. Nets joined only by continuous
assignments, or by any other connection, including a hierarchical name of a
variable of the same module, are not joined, and a connection that becomes
a variable only through constant folding, such as a parameter-selected or
shifted expression, or a select or concatenation of all of a variable,
keeps the input a separate port, as does a force value that becomes a net
or a hierarchical reference only through constant folding, or a value that
depends on a net that becomes joined with a forced port only through
constant folding. The value may be written only by:

- clocking blocks whose events are on edges of variables that, like any
  ``iff`` expression, do not depend on those nets within the time step,
  whose outputs are driven by testbench code or by processes that do not
  depend on them, and whose inputs are sampled before the time step, as
  with the default input skew;

- continuous assignments to the same reference reading only: the forced
  port of the same instance, when the module of the port forces it through
  a local net or a net of an instance the module declares, named directly;
  variables written only by clocking blocks; and variables written only
  with one constant without x or z bits, starting with it or changing only
  through testbench code or code that does not depend on those nets.

A process depends on everything it reads, waits on or delays by; a force or
procedural continuous assignment depends on its expression and on the code
installing it. Otherwise the input remains a separate port. A force value
that is an input port, or a variable of the forcing module, a package or a
class read without a hierarchical reference, is an earlier form this rule
does not check. A force from outside the module of the port, through a
hierarchical reference, with a value that is a net, also leaves the input a
separate port.

Verilator assumes, for this rule:

- testbench code does not respond within a time step to changes of the
  forced nets: it does not write variables, trigger events, drive clocking
  block outputs, or force or release nets in response to them. Testbench
  code is initial blocks, static initializers, and the class code,
  functions and tasks no other code of a module reaches through calls,
  where a call of a virtual method other than through ``super`` may reach
  its overrides, a randomization the pre_randomize and post_randomize
  methods and the constraints of the objects randomized, and a DPI import
  any DPI export;

- code outside the design writes only public or forceable variables, and
  through DPI exports, unless the design has ``$c`` code outside the
  standard package, which may write any variable.

A collapsed port and the ports it is one net with carry the forced value,
but not always a drive state, which only ``===``, ``case``, ``$countbits``
and the resolution of a net with more than one driver or a driver of ``z``
read; ``==`` and ordinary reads take the value. Two shapes read the drive
state of such a port wrongly: ``===`` and ``case`` match neither its value
nor ``z``, and a net it drives with another driver resolves as if it did
not drive:

- a port kept separate whose connection is not a net, such as a variable,
  an expression or a constant, while a port below it collapsed with it,
  outside the force, where its value and ``==`` still read the value of its
  connection; and every instance of its module, when another instance has
  such a connection. The port below may be an input port of an interface or
  a bound interface, including one that the interface itself forces to a
  constant;

- an instance below a port forced to a constant, reading it into a net of
  more than one driver, at every time, inside the force as well as outside
  it.

The first also happens without the collapse of this section, of a port
forced to a constant. A port forced to a net or through a hierarchical
reference stays separate when a port of an instance below it passes its
value, through continuous assignments and port connections, to a net that a
``z`` reaches or that has a gate, a strength or a pull, to an inout port,
or to a read of its drive state: ``===`` or ``!==`` with a ``z`` bit, or
``$countbits`` of ``z``.

Limitations: these cases keep the input a separate port even where the
force could not loop:

- writes are collected by declaration: a write in any instance of a module,
  or to a class member through any object, counts for every instance and
  object, and a port kept separate in one instance of its module, including
  one connected to a port kept separate, is kept separate in all of them;

- a process that reads a variable depending on those nets anywhere, even
  after a delay, calls a task or a function with side effects, or has a
  cycle delay;

- clocking events on any change or on expressions, and clocking block
  inputs sampled within the time step, such as with a zero input skew;

- a force or release of part of the port, a force or release of the port
  through a hierarchical reference when its module has more than one
  instance, a force value reading the port through a net other instances
  may reach, such as through an upward or absolute reference, an interface
  port or a nested instance, and a force value reading another input port,
  even one every instance ties to a constant;

- a port forced to a net or through a hierarchical reference under a
  wrapper port whose plain connection is a public, forceable, pulled or
  aliased net or variable, or one written through a hierarchical reference,
  and the ports between them;

- randomization by code other than testbench code, variables code outside
  the design may write, and events of a class, assigned from another event,
  or passed as an argument to a task, function or constructor, which count
  as triggered by any code.

A continuously written net input that any instance connects to a value,
such as a variable, a hierarchical reference to a variable, a select by a
runtime position, or a value expression, can also return a drive through
another instance's eligible local net connection, including to an
already-driven net or an instance array element of one. This route requires
a bit-preserving connection, such as a local net, constant selection,
concatenation, or supported typed positional net assignment pattern. It
does not apply to input assignment conversions or to wired, delayed, or
aliased nets. Where neither return route applies, the connection drives the
port only. A value and the local drivers are resolved on the formal,
without driving the value in reverse. :option:`ASSIGNIN` remains applicable
to writes inside the module, subject to its documented exceptions.


Gate Primitives
---------------

The 2-state gate primitives (and, buf, nand, nor, not, or, xnor, xor) are
directly converted to behavioral equivalents. The 3-state and MOS gate
primitives are not supported. User-defined primitive (UDP) tables are
supported.


Specify blocks
--------------

All specify blocks and timing checks are ignored. All min:typ:max delays
use the typical value.


Array Out of Bounds
-------------------

Writing a memory element outside the bounds specified for the array may
cause a different memory element inside the array to be written instead.
For power-of-2 sized arrays, Verilator will give a width warning and the
address. For non-power-of-2-sizes arrays, index 0 will be written.

Reading a memory element outside the bounds specified for the array will
give a width warning and wrap around the power-of-2 size. For
non-power-of-2 sizes, it will return an unspecified constant of the
appropriate width.


Assertions
----------

Verilator partially supports assertions and assertion-driven functional
coverage.

A strong property, such as ``s_always [m:n]`` or ``s_until``, that is still
pending at the end of simulation fails, and its fail action runs from a
final block (IEEE 1800-2023 16.12.11). A timing control could not resume
there, so for a fail action containing one, the default error is reported
instead. A task with a timing control called by the action is not detected:
the action runs up to that timing control for the first pending attempt
only, and the other pending attempts of that assertion are not reported.

Each attempt of an implication whose antecedent may match several times, as
with a goto or nonconsecutive repetition, a ranged cycle delay, or a
sequence ``or``, is evaluated on its own, so its pass or fail action runs
once for the attempt (IEEE 1800-2023 16.14.1). Where the attempts in flight
of one assertion are in more than 256 different states, or an attempt waits
on more than 64 different matches of its consequent, a run-time warning is
given once, and from then on the attempts of that assertion are no longer
told apart: its actions may run once per tick, and its results may be
incorrect. A property too large for its attempts to be told apart is noted
when it is verilated, and its actions may run once per tick.

Coverage
--------

Verilator partially supports SystemVerilog functional coverage with
``covergroup``, ``coverpoint``, bins, cross coverage, and transition bins.
See :ref:`Covergroup Coverage`.

``$coverage_control`` is supported only as
``$coverage_control(`SV_COV_RESET, `SV_COV_ALL, `SV_COV_HIER, $root)``,
which zeroes all coverage counts, for example once reset has completed.
Other arguments return ``SV_COV_ERROR``. It returns ``SV_COV_NOCOV`` when
the model was built without coverage.


Encrypted Verilog
-----------------

Open-source simulators like Verilator cannot use encrypted RTL (i.e. IEEE
P1735). Talk to your IP vendor about delivering IP blocks using Verilator's
:vlopt:`--protect-lib` feature.


Language Keyword Limitations
============================

This section describes specific limitations for each language keyword.

.. Hack to get long definition list:

.. |cmdslong1| replace:: \`__FILE__, \`__LINE__, \`begin_keywords,
   \`begin_keywords, \`begin_keywords, \`begin_keywords, \`begin_keywords,
   \`define, \`else, \`elsif, \`end_keywords, \`endif, \`error, \`ifdef,
   \`ifndef, \`include, \`line, \`systemc_ctor, \`systemc_dtor,
   \`systemc_header, \`systemc_header_post, \`systemc_imp_header,
   \`systemc_implementation, \`systemc_interface, \`undef, \`verilog

|cmdslong1|
   Fully supported.

.. Hack to get long definition list:

.. |cmdslong2| replace:: always, always_comb, always_ff, always_latch, and,
   assign, begin, buf, byte, case, casex, casez, default, defparam,
   do-while, else, end, endcase, endfunction, endgenerate, endmodule,
   endspecify, endtask, final, for, function, generate, genvar, if,
   initial, inout, input, int, integer, localparam, logic, longint,
   macromodule, module, nand, negedge, nor, not, or, output, parameter,
   posedge, reg, scalared, shortint, signed, supply0, supply1, task, time,
   tri, typedef, var, vectored, while, wire, xnor, xor

|cmdslong2|
   Generally supported.

++, -- operators
   Generally supported. Increment/decrement of a concatenation, e.g. ``{a,
   b}++``, is not supported.

'{} operator
   Assignment patterns with an order based, default, constant integer
   (array) or member identifier (struct/union) keys are supported. Data
   type keys and keys computed from a constant expression are not
   supported.

\`uselib
   Uselib, a vendor-specific library specification method, is ignored along
   with anything following it until the end of that line.

cast operator
   Casting is supported between simple scalar types, signed and unsigned.
   Casts between fixed-size unpacked arrays or structures that are
   assignment compatible (IEEE 1800-2023 6.24.1), e.g. arrays of the same
   elements with other bounds, are supported. Bit-stream casts (IEEE
   1800-2023 6.24.3) to and from unpacked arrays and structures, and of
   streaming concatenations of them, are supported when they have a fixed
   size. Casts between unpacked arrays or structures and class objects,
   strings, or dynamically sized arrays are not supported. A streaming
   concatenation of a dynamically sized array can only be cast when the
   array is alone in it, and not to an unpacked type, and a streaming
   concatenation of a string, class object, or unpacked union cannot be
   cast. As an extension of the standard (IEEE 1800-2023 11.4.14.1), a real
   in an unpacked structure in a streaming concatenation is streamed as its
   64 bits, as by ``$realtobits``, also when the streaming concatenation is
   cast. This is not supported when the structure is in the target of an
   assignment with other values or in a nested streaming concatenation.

chandle
   Treated as a "longint"; does not yet warn about operations specified as
   illegal on chandles.

checker
   Treated as a "module"; does not yet warn about many constructs illegal
   inside a checker.

disable
   A disable statement outside the block or task it disables requires
   :vlopt:`--timing`.

force, release
   Verilator supports the procedural `force` (and corresponding `release`)
   statement. However, the behavior of the `force` statement does not
   entirely comply with IEEE 1800-2023:

   #. Using forced variable as a value to another force statement is
      currently not supported. The dependent force statement is forced by
      an initial constant value.

   #. Force/release with procedural continuous assignment is not supported.
      The assignment is treated as procedural.

   #. Changes to explicit right-hand side dependencies, including function
      arguments, trigger reevaluation (IEEE 1800-2023 10.6). Changes to
      values read only inside a called function do not trigger
      reevaluation. A class-member reference requires a receiver that can
      be evaluated independently of calls on the right-hand side. Whole
      queues, dynamic arrays, and associative arrays, including unpacked
      arrays of those types, are not supported as change-tracked
      dependencies.

   As an extension to IEEE 1800-2023 10.6.2, the left-hand side of a
   `force` or `release` may also be a whole unpacked structure, a member of
   an unpacked structure, or a bit-select or part-select of a variable.
   Releasing a member of an unpacked structure ends only the force of that
   member; while the whole structure is still forced, the member again
   takes the value of that force. Releasing a bit-select or part-select
   ends every force on those bits: the bits of a variable keep their value
   until the next assignment, and the bits of a net take the value of its
   drivers.

inside
   Inside expressions may not include unpacked array traversal or $ as an
   upper bound. Case inside and case matches are also unsupported.

interface
   Interfaces and modports, including generated data types are supported.
   Generate blocks around modports are not supported, nor are virtual
   interfaces nor unnamed interfaces.

shortreal
   Short floating point (shortreal) numbers are converted to real. Most
   other simulators either do not support float, or convert likewise.

specify specparam
   All timing checks and specify blocks (except specparam, which is
   supported) are ignored.

uwire
   Verilator does not perform warning checking on uwires; it treats the
   uwire keyword as if it were the normal wire keyword.

$bits, $countbits, $countones, $finish, $isunknown, $onehot, $onehot0, $signed, $stime, $stop, $time, $unsigned,
   Generally supported.

$dump/$dumpports and related
   $dumpfile or $dumpports will create a VCD or FST file (based on the
   :vlopt:`--trace-vcd` option given when the model was Verilated). This
   will take effect starting at the next eval() call. If you have multiple
   Verilated designs under the same C model, this will dump signals only
   from the design containing the $dumpvars.

   $dumpvars and $dumpports module identifier is ignored; the traced
   instances will always start at the top of the design. The levels
   argument is also ignored; use tracing_on/tracing_off pragmas instead.

   $dumpportson/$dumpportsoff/$dumpportsall/$dumpportslimit filename
   argument is ignored; only a single trace file may be active at once.

   $dumpoff/$dumpportsoff dumps all values as x, except real and event
   values which have no unknown value and are left unchanged, then stops
   dumping until $dumpon/$dumpportson, which dumps all values. Both take
   effect at the end of the time they are executed, and only control the
   file created by $dumpvars or $dumpports, not one opened by the C++ trace
   API. In SAIF files the time between them is counted as the values held
   at $dumpoff.

   $dumpall/$dumpportsall and $dumplimit/$dumpportslimit are currently
   ignored.

$error, $fatal, $info, $warning.
   Generally supported.

$exit, $finish, $stop
   The rarely used optional parameter to $finish and $stop is ignored;
   $exit is aliased to $finish.

$fopen, $fclose, $fdisplay, $ferror, $feof, $fflush, $fgetc, $fgets, $fscanf, $fwrite, $fscanf, $sscanf
   Generally supported.

$fullskew, $hold, $nochange, $period, $recovery, $recrem, $removal, $setup, $setuphold, $skew, $timeskew, $width
   All specify blocks and timing checks are ignored.

$random, $urandom, $urandom_range
   Use :vlopt:`+verilator+seed+\<value\>` runtime option to set the seed if
   there is no $random nor $urandom optional argument to set the seed.
   There is one random seed per C thread, not per module for $random, nor
   per object for random stability of $urandom/$urandom_range.

$readmemb, $readmemh
   Read memory commands are supported, including into an element of a
   multi-dimensional unpacked array, e.g. `mem[i]`. A multi-dimensional
   memory is loaded in row-major order. Reading into a slice of an unpacked
   array, e.g. `mem[3:2]`, or into an element of a dynamic array, queue, or
   associative array, is not supported.

$stacktrace
   The `$stacktrace` system call will show the C++ stack, not the Verilog
   call stack, though the function names typically correlate. To get
   symbolic names, the model must have debug symbols, e.g. compile with
   `-CFLAGS -ggdb -LDFLAGS -ggdb -LDFLAGS -rdynamic`.

$test$plusargs, $value$plusargs
   Supported, but the instantiating C++/SystemC wrapper must call

   .. code-block:: C++

      {VerilatedContext*} ->commandArgs(argc, argv);

   to register the command line before calling $test$plusargs or
   $value$plusargs. Or use :vlopt:`--binary` or :vlopt:`--main`.

$timeformat
   Units outside the IEEE 1800-2023 20.4.3 range of 2 to -15 are replaced
   by the nearest end of that range, and a negative precision prints no
   fractional digits. Precision is limited to 1048576 digits. A warning is
   given once per kind per simulation context when units or precision are
   changed this way.
