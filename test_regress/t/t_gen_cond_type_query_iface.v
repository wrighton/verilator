// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A type query in a generate condition through an instance connected to an interface reads
// the instance's specialized declaration, also one sized by the interface

package tq_pkg;
  typedef logic [5:0] w6_t;
  // Of the name of a parameter the instance overrides
  localparam int P = 6;
  function automatic int p_less_1();
    return P - 1;
  endfunction
endpackage
typedef logic [2:0] tq_u3_t;

interface bus ();
  logic d;
endinterface

module ileaf #(
    parameter int P = 9
) (
    bus b
);
  logic [P-1:0] x;
  assign b.d = 1'b1;
endmodule

interface pbus #(
    parameter int W = 4
);
  typedef logic [W-1:0] word_t;
  logic [W-1:0] d;
  logic [W-1:0] arr[W];
endinterface

// Sized by the interface, without parameters of their own
module jbits (
    pbus b
);
  logic [$bits(b.d)-1:0] x;
endmodule
module jparam (
    pbus b
);
  logic [b.W-1:0] x;
endmodule
module jsize (
    pbus b
);
  logic [$size(b.arr)-1:0] x;
endmodule
module jtdef (
    pbus b
);
  typedef b.word_t w_t;
  w_t x;
endmodule
module jtype (
    pbus b
);
  var type(b.d) x;
endmodule

module kleaf #(
    parameter int P = 9
) (
    pbus b
);
  logic [P-1:0] x;
  logic [$bits(b.d)-1:0] y;
endmodule
module karr #(
    parameter int P = 9
) (
    pbus b[2]
);
  logic [P-1:0] x;
endmodule

// Below another module, so read before it is specialized
module kfixed #(
    parameter int P = 9,
    parameter int Q = 3
) (
    pbus b
);
  import tq_pkg::*;
  localparam int L = Q + 1;
  typedef logic [Q-1:0] q_t;
  logic [P-1:0] x;
  logic [14:0] fixed_value;
  logic [Q-1:0] qdep;
  logic [L-1:0] ldep;
  tq_pkg::w6_t pdep;
  w6_t idep;
  tq_u3_t udep;
  function automatic int width_of_3();
    return 3;
  endfunction
  logic [width_of_3()-1:0] fdep;
  logic [tq_pkg::P-1:0] pkdep;
  logic [tq_pkg::p_less_1()-1:0] pfdep;
  q_t tdep;
endmodule
module kmid;
  pbus #(.W(5)) mb ();
  kfixed #(.P(19)) k (.b(mb));
endmodule
module kport_td #(
    parameter int P = 9
) (
    pbus b
);
  typedef b.word_t w_t;
  logic [P-1:0] x;
  w_t wdep;
endmodule
module kmid_td;
  pbus mb ();
  kport_td #(.P(7)) k (.b(mb));
endmodule

// Sized through an element of an interface array port
module kport (
    pbus b[2]
);
  logic [$bits(b[0].d)-1:0] y;
endmodule

module kmid_port;
  pbus darr[2] ();
  kport k (.b(darr));
endmodule

module t;
  bus b22 ();
  ileaf #(.P(22)) ipre (.b(b22));
  if ($bits(ipre.x) == 22) begin : g_before
    localparam int OK = 1;
  end else begin : g_before
    localparam int OK = 0;
  end
  // The instance after the condition
  if ($bits(ipost.x) == 23) begin : g_after
    localparam int OK = 1;
  end else begin : g_after
    localparam int OK = 0;
  end
  ileaf #(.P(23)) ipost (.b(b23));
  // The interface after the condition
  ileaf #(.P(14)) late (.b(blate));
  if ($bits(late.x) == 14) begin : g_late
    localparam int OK = 1;
  end else begin : g_late
    localparam int OK = 0;
  end
  bus b23 ();
  bus blate ();
  // The interface in a generate block
  if (1) begin : gb
    bus bg ();
  end
  ileaf #(.P(15)) viagen (.b(gb.bg));
  if ($bits(viagen.x) == 15) begin : g_gen
    localparam int OK = 1;
  end else begin : g_gen
    localparam int OK = 0;
  end

  // Sized by the interface
  pbus #(.W(6)) p6 ();
  jbits b6 (.b(p6));
  jparam q6 (.b(p6));
  jsize s6 (.b(p6));
  jtdef t6 (.b(p6));
  jtype y6 (.b(p6));
  if ($bits(b6.x) == 6 && $bits(q6.x) == 6 && $bits(s6.x) == 6) begin : g_sized
    localparam int OK = 1;
  end else begin : g_sized
    localparam int OK = 0;
  end
  if ($bits(t6.x) == 6 && $bits(y6.x) == 6) begin : g_typed
    localparam int OK = 1;
  end else begin : g_typed
    localparam int OK = 0;
  end
  pbus #(.W(2)) p2 ();
  jbits b2 (.b(p2));
  jparam q2 (.b(p2));
  jsize s2 (.b(p2));
  jtdef t2 (.b(p2));
  jtype y2 (.b(p2));

  // Through an element of an interface instance array, and the whole array
  pbus #(.W(5)) parr[2] ();
  kleaf #(.P(7)) elem (.b(parr[1]));
  karr #(.P(8)) whole (.b(parr));
  if ($bits(elem.y) == 5 && $bits(elem.x) == 7 && $bits(whole.x) == 8) begin : g_arr
    localparam int OK = 1;
  end else begin : g_arr
    localparam int OK = 0;
  end
  kport pelem (.b(parr));
  if ($bits(pelem.y) == 5) begin : g_port
    localparam int OK = 1;
  end else begin : g_port
    localparam int OK = 0;
  end
  // The same, connected to an array with its default parameters, so not specialized, below
  // another module, also first, or at this module, also to one declared later
  kmid_port pmid ();
  if ($bits(pmid.k.y) == 4) begin : g_port_mid
    localparam int OK = 1;
  end else begin : g_port_mid
    localparam int OK = 0;
  end
  pbus darr[2] ();
  kport pdflt (.b(darr));
  kport plater (.b(darr_later));
  if ($bits(pdflt.y) == 4 && $bits(plater.y) == 4 && $bits(pmid.k.y) == 4) begin : g_port_dflt
    localparam int OK = 1;
  end else begin : g_port_dflt
    localparam int OK = 0;
  end
  pbus darr_later[2] ();

  // From a generate loop
  for (genvar k = 0; k < 2; ++k) begin : g_for
    kleaf #(.P(11)) ak (.b(parr[k]));
    if ($bits(ak.y) == 5 && $bits(ak.x) == 11) begin : g
      localparam int OK = 1;
    end else begin : g
      localparam int OK = 0;
    end
  end

  // Through an interface instance array declared later, with its default parameters
  karr dlwhole (.b(dlarr));
  jbits dlbits (.b(dlarr[1]));
  if ($bits(dlwhole.x) == 9 && $bits(dlbits.x) == 4) begin : g_later
    localparam int OK = 1;
  end else begin : g_later
    localparam int OK = 0;
  end
  pbus dlarr[2] ();

  // Below another module, of declarations that what the instance overrides cannot change
  kmid km ();
  if ($bits(km.k.fixed_value) == 15 && $bits(km.k.qdep) == 3 && $bits(km.k.ldep) == 4
      && $bits(km.k.pdep) == 6 && $bits(km.k.idep) == 6 && $bits(km.k.udep) == 3
      && $bits(km.k.fdep) == 3 && $bits(km.k.pkdep) == 6 && $bits(km.k.pfdep) == 5
      && $bits(km.k.tdep) == 3)
  begin : g_below
    localparam int OK = 1;
  end else begin : g_below
    localparam int OK = 0;
  end

  // Of types declared in the module, the instance and its interface not changing them
  kmid_td kmt ();
  if ($bits(kmt.k.wdep) == 4) begin : g_below_td
    localparam int OK = 1;
  end else begin : g_below_td
    localparam int OK = 0;
  end

  // Negative indices
  pbus #(.W(6)) narr[-2:-3] ();
  kleaf #(.P(9)) nelem (.b(narr[-2]));
  karr #(.P(10)) nwhole (.b(narr));
  if ($bits(nelem.y) == 6 && $bits(nelem.x) == 9 && $bits(nwhole.x) == 10) begin : g_neg
    localparam int OK = 1;
  end else begin : g_neg
    localparam int OK = 0;
  end
  pbus #(.W(3)) parr3[2] ();
  kleaf #(.P(2)) elem2 (.b(parr3[0]));
  karr #(.P(4)) whole4 (.b(parr3));
  kport pelem3 (.b(parr3));

  // Specialized after the queries
  bus b3 ();
  bus bd ();
  ileaf #(.P(3)) three (.b(b3));
  ileaf dflt (.b(bd));

  initial begin
    `checkd(g_before.OK, 1);
    `checkd(g_after.OK, 1);
    `checkd(g_late.OK, 1);
    `checkd(g_gen.OK, 1);
    `checkd(g_sized.OK, 1);
    `checkd(g_typed.OK, 1);
    `checkd(g_arr.OK, 1);
    `checkd(g_neg.OK, 1);
    `checkd(g_for[0].g.OK, 1);
    `checkd(g_for[1].g.OK, 1);
    `checkd(g_later.OK, 1);
    `checkd(g_below.OK, 1);
    `checkd(g_below_td.OK, 1);
    `checkd($bits(kmt.k.x), 7);
    `checkd($bits(km.k.x), 19);
    `checkd(g_port.OK, 1);
    `checkd(g_port_mid.OK, 1);
    `checkd(g_port_dflt.OK, 1);
    `checkd($bits(pdflt.y), 4);
    `checkd($bits(pelem3.y), 3);
    `checkd($bits(elem2.x), 2);
    `checkd($bits(elem2.y), 3);
    `checkd($bits(whole4.x), 4);
    `checkd($bits(b2.x), 2);
    `checkd($bits(q2.x), 2);
    `checkd($bits(s2.x), 2);
    `checkd($bits(t2.x), 2);
    `checkd($bits(y2.x), 2);
    `checkd($bits(b6.x), 6);
    `checkd($bits(ipre.x), 22);
    `checkd($bits(ipost.x), 23);
    `checkd($bits(late.x), 14);
    `checkd($bits(viagen.x), 15);
    `checkd($bits(three.x), 3);
    `checkd($bits(dflt.x), 9);
    `checkd(b22.d, 1'b1);
    `checkd(gb.bg.d, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
