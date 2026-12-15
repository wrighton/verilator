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

localparam bit UNIT_ON = 1'b0;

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

// Of a defparam selecting a generate loop iteration and defparams of the same instance from
// different modules, by its module name, before or after it in the source text, the one last in
// the source text gives the value

module sel_mid_a (
    output int o
);
  leaf x (.o(o));
  sel_wrap_a w ();
  sel_late_a l ();
endmodule

module sel_deep_a;
  defparam sel_mid_a.x.P = 1;
endmodule

module sel_wrap_a;
  sel_deep_a d ();
endmodule

module sel_late_a;
  defparam sel_mid_a.x.P = 2;
endmodule

module sel_mid_d (
    output int o
);
  leaf x (.o(o));
  sel_wrap_d w ();
  sel_late_d l ();
endmodule

module sel_mid_b (
    output int o
);
  leaf x (.o(o));
  sel_wrap_b w ();
  sel_late_b l ();
endmodule

module sel_deep_b;
  defparam sel_mid_b.x.P = 2;
endmodule

module sel_wrap_b;
  sel_deep_b d ();
endmodule

module sel_late_b;
  defparam sel_mid_b.x.P = 1;
endmodule

module sel_mid_e (
    output int o
);
  leaf x (.o(o));
  sel_wrap_e w ();
  sel_late_e l ();
endmodule

module sel_deep_e;
  defparam sel_mid_e.x.P = 1;
endmodule

module sel_wrap_e;
  sel_deep_e d ();
endmodule

// Defparams of the same instance by one path, by its module name, from modules at different
// depths, the later one of a different value, and two selecting a generate loop iteration
module same_deep;
  defparam same_mid.x.P = 2;
endmodule

module same_side;
  same_deep d ();
  defparam same_mid.x.P = 1;
endmodule

module same_mid (
    output int o
);
  leaf x (.o(o));
  same_side s ();
endmodule

module same_sel;
  defparam t.gsame[0].m.x.P = 2;
endmodule

// Three defparams nested, the last in the source text not a literal, the middle one of a
// different value
module three_deep;
  defparam t.tr.x.P = 41;
endmodule

module three_mid;
  three_deep d ();
  defparam t.tr.x.P = 42;
endmodule

module three_side;
  three_mid m ();
  defparam t.tr.x.P = 40 + 1;
endmodule

// A parameter in a named block of an instance in one of two generate alternatives, set by a
// defparam in the other alternative, not built, later in the source text
module nb_leaf (
    output int o
);
  initial begin : blk
    parameter int P = 0;
  end
  assign o = blk.P;
endmodule

module nb_mid (
    output int o
);
  nb_leaf x (.o(o));
endmodule

module nb_deep;
  defparam $root.t.g_nb.m.x.blk.P = 51;
endmodule

module nb_wrap;
  nb_deep d ();
endmodule

module nb_late;
  defparam $root.t.g_nb.m.x.blk.P = 52;
endmodule

// In a generate block not built by the compilation-unit parameter its condition names, which
// the instantiating module's own parameter of the same name does not hide
module u_deep;
  defparam $root.t.ux.x.P = 61;
endmodule

module u_wrap;
  u_deep d ();
endmodule

module u_wrap2;
  u_wrap w ();
endmodule

module u_late;
  defparam $root.t.ux.x.P = 62;
endmodule

module u_host;
  if (UNIT_ON) begin : g
    u_late s ();
  end
endmodule

// One instance not in a generate block of a module whose defparam, by the name of a module
// above it, from its instance in a generate block not built, would name another instance
module o_d;
  defparam x.P = 71;
endmodule

module o_w;
  o_d d ();
endmodule

module o_s;
  defparam o_h.x.P = 72;
endmodule

module o_h (
    output int o
);
  leaf x (.o(o));
  o_w w ();
  if (UNIT_ON) begin : g
    o_s s ();
  end
endmodule

// A defparam whose path names an instance in a generate block not built, and one later in the
// source text whose path also names it, or upwards another instance of the same name
module ub_d;
  defparam ub_b.gub.x.P = 82;
endmodule

module ub_w;
  ub_d d ();
endmodule

module ub_s;
  defparam gub.x.P = 81;
endmodule

module ub_b #(
    parameter bit ON = 1'b0
);
  if (ON) begin : gub
    leaf x (.o());
    ub_w w ();
  end
  ub_s s ();
endmodule

module ub_g (
    output int o
);
  leaf x (.o(o));
endmodule

// Defparams by hierarchical paths, then one without a path in the module of the parameter; the
// one by a path visited last has the same value as the last
module pl_d;
  defparam t.plx.P = 91;
endmodule

module pl_s;
  pl_d d ();
  defparam t.plx.P = 92;
endmodule

module pl_leaf (
    output int o
);
  parameter int P = 0;
  defparam P = 91;
  assign o = P;
endmodule

// Four defparams: one kept for being later in the source text than the next visited, then
// one later than it visited, which in turn is kept for the last visited
module four_b;
  defparam $root.t.ofour.x.P = 102;
endmodule

module four_a;
  defparam $root.t.ofour.x.P = 101;
endmodule

module four_d;
  defparam $root.t.ofour.x.P = 104;
endmodule

module four_c;
  defparam $root.t.ofour.x.P = 103;
endmodule

module four_d3;
  four_d u ();
endmodule

module four_d2;
  four_d3 u ();
endmodule

module four_d1;
  four_d2 u ();
endmodule

module four_c2;
  four_c u ();
endmodule

module four_c1;
  four_c2 u ();
endmodule

module four_b1;
  four_b u ();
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
  mid dk (.o(odk));
  named_after sna ();
  parameter bit ON = 1'b1;
  int onb;
  nb_wrap nbw ();
  if (ON) begin : g_nb
    nb_mid m (.o(onb));
  end else begin : g_nb
    nb_mid m (.o(onb));
    nb_late l ();
  end
  localparam bit UNIT_ON = 1'b1;
  int oux;
  mid ux (.o(oux));
  u_host uh ();
  u_wrap2 uw ();
  int oh1;
  int oh2;
  o_s os ();
  o_h o_h (.o(oh1));
  o_h o_other (.o(oh2));
  defparam $root.t.o_h.x.P = 72;
  int oub;
  ub_b ubb ();
  ub_g gub (.o(oub));
  defparam gub.x.P = 83;
  int opl;
  pl_leaf plx (.o(opl));
  pl_s pls ();
  int ofourv;
  mid ofour (.o(ofourv));
  four_a fa ();
  four_b1 fb ();
  four_c1 fc ();
  four_d1 fd ();
  int oda;
  if (ON) begin : g_alt
    mid da (.o(oda));
  end else begin : g_alt
    mid da (.o(oda));
    alt_after aa ();
  end
  int osel_a;
  int osel_d;
  for (genvar i = 0; i < 1; ++i) begin : gsel_a
    sel_mid_a m (.o(osel_a));
  end
  defparam gsel_a[0].m.x.P = 1;
  for (genvar i = 0; i < 1; ++i) begin : gsel_d
    sel_mid_d m (.o(osel_d));
  end
  defparam gsel_d[0].m.x.P = 1;
  int osel_b;
  int osel_e;
  for (genvar i = 0; i < 1; ++i) begin : gsel_b
    sel_mid_b m (.o(osel_b));
  end
  defparam gsel_b[0].m.x.P = 2;
  for (genvar i = 0; i < 1; ++i) begin : gsel_e
    sel_mid_e m (.o(osel_e));
  end
  defparam gsel_e[0].m.x.P = 1;
  int osame;
  same_sel ssl ();
  for (genvar i = 0; i < 1; ++i) begin : gsame
    same_mid m (.o(osame));
  end
  defparam gsame[0].m.x.P = 2;
  int otr;
  mid tr (.o(otr));
  three_side ts ();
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
    `checkd(oda, 35);
    `checkd(onb, 51);
    `checkd(oux, 61);
    `checkd(oh1, 72);
    `checkd(oh2, 71);
    `checkd(oub, 83);
    `checkd(opl, 91);
    `checkd(ofourv, 103);
    `checkd(osel_a, 1);
    `checkd(osel_d, 1);
    `checkd(osel_b, 2);
    `checkd(osel_e, 1);
    `checkd(osame, 2);
    `checkd(otr, 41);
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


// In a generate alternative not built, later in the source text than deep_before
module alt_after;
  defparam $root.t.g_alt.da.x.P = 36;
endmodule

module sel_deep_d;
  defparam sel_mid_d.x.P = 1;
endmodule

module sel_wrap_d;
  sel_deep_d d ();
endmodule

module sel_late_d;
  defparam sel_mid_d.x.P = 1;
endmodule

module sel_late_e;
  defparam sel_mid_e.x.P = 1;
endmodule
