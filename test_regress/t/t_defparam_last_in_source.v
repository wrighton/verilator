// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Of defparams of one parameter, the one last in the source text gives its value, whichever
// module is deeper (IEEE 1800-2023 23.10.1).

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module leaf #(
    parameter int P = 0
) (
    output int o
);
  assign o = P;
endmodule

module mid (
    output int o
);
  leaf x (.o(o));
endmodule

package pkg;
  class C #(
      parameter int N = 5
  );
    localparam int V = N + 8;
  endclass
endpackage

// With a value through a parameterized class, that a later defparam of t replaces
module mid_cls #(
    parameter int M = 17
) (
    output int o
);
  leaf x (.o(o));
  defparam x.P = pkg::C#(M)::V;
endmodule

// Declared before the defparam of t setting the same parameter
module inner_before (
    output int o
);
  mid s (.o(o));
  defparam s.x.P = 2;
endmodule

// Sets a parameter of an instance not under it, before the defparam of t setting it
module side_before;
  defparam t.sb.x.P = 4;
endmodule

// Deeper in the hierarchy than side_deep_after, earlier in the source text
module deep_before;
  defparam t.dl.x.P = 21;
  defparam t.dt.x.P = 25;
  defparam $root.t.dg.x.P = 28;
  defparam t.dk.x.P = 32;
  defparam $root.t.g_alt.da.x.P = 35;
endmodule

// In a generate block with the instance it sets, deeper and earlier in the source text than
// side_gen_after
module gen_before;
  defparam $root.t.g_on.ds.x.P = 33;
endmodule

module wrap_gen_before;
  gen_before d ();
endmodule

module wrap_deep_before;
  deep_before d ();
endmodule

// Earlier in the source text than deep_after, which is deeper in the hierarchy
module side_shallow_before;
  defparam t.dd.x.P = 23;
endmodule

// Instantiated only in a generate block not built, so gives no value
module dead_before;
  defparam $root.t.de.x.P = 30;
endmodule

module wrap_dead_before;
  dead_before d ();
endmodule

module t;
  int ob;
  int oa;
  int osb;
  int osa;
  int oc;
  inner_before b (.o(ob));
  inner_after a (.o(oa));
  defparam b.s.x.P = 8;
  defparam a.u.x.P = 9;
  mid sb (.o(osb));
  side_before sdb ();
  defparam sb.x.P = 6;
  mid sa (.o(osa));
  side_after sda ();
  defparam sa.x.P = 7;
  mid_cls sc (.o(oc));
  defparam sc.x.P = 47;
  int odl;
  int odd;
  int odt;
  int odg;
  int ode;
  mid dl (.o(odl));
  mid dd (.o(odd));
  mid dt (.o(odt));
  defparam dt.x.P = 26;
  mid dg (.o(odg));
  mid de (.o(ode));
  wrap_deep_before wdb ();
  side_shallow_before ssb ();
  side_deep_after sdd ();
  wrap_deep_after wda ();
  if (0) begin : g_off
    dead_after dda ();
    wrap_dead_before wdd ();
  end
  int odk;
  int ods;
  mid dk (.o(odk));
  named_after sna ();
  parameter bit ON = 1'b1;
  if (ON) begin : g_on
    mid ds (.o(ods));
    wrap_gen_before wgb ();
    side_gen_after sga ();
  end
  int oda;
  if (ON) begin : g_alt
    mid da (.o(oda));
  end else begin : g_alt
    mid da (.o(oda));
    alt_after aa ();
  end
  initial begin
    #1;
    `checkd(ob, 8);
    `checkd(oa, 3);
    `checkd(osb, 6);
    `checkd(osa, 11);
    `checkd(oc, 47);
    `checkd(odl, 22);
    `checkd(odd, 24);
    `checkd(odt, 27);
    `checkd(odg, 28);
    `checkd(ode, 31);
    `checkd(odk, 32);
    `checkd(ods, 34);
    `checkd(oda, 35);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

// Declared after the defparam of t setting the same parameter
module inner_after (
    output int o
);
  mid u (.o(o));
  defparam u.x.P = 3;
endmodule

// Sets a parameter of an instance not under it, after the defparam of t setting it
module side_after;
  defparam t.sa.x.P = 11;
endmodule

// Later in the source text than deep_before and the defparam of t setting dt.x.P
module side_deep_after;
  defparam t.dl.x.P = 22;
  defparam t.dt.x.P = 27;
  defparam $root.t.de.x.P = 31;
endmodule

// Deeper in the hierarchy than side_shallow_before, later in the source text
module deep_after;
  defparam t.dd.x.P = 24;
endmodule

module wrap_deep_after;
  deep_after d ();
endmodule

// Instantiated only in a generate block not built, so gives no value
module dead_after;
  defparam $root.t.dg.x.P = 29;
endmodule

// Later in the source text than deep_before, with the same value of a name of this module
module named_after;
  localparam int K = 32;
  defparam t.dk.x.P = K;
endmodule

// In a generate block with the instance it sets, later in the source text than gen_before
module side_gen_after;
  defparam $root.t.g_on.ds.x.P = 34;
endmodule

// In a generate alternative not built, later in the source text than deep_before
module alt_after;
  defparam $root.t.g_alt.da.x.P = 36;
endmodule
