// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A type query of a member of an interface instance whose value reaches a parameter value of an
// instance, or a generate condition, through a localparam, a declaration, a typedef or a
// function, reads the declaration of the instance's specialization, and leaves the interface it
// is specialized from as written for its other specializations

interface bus #(
    parameter int W = 4
) ();
  logic [W-1:0] d;
  modport mp(input d);
endinterface

interface outer #(
    parameter int W = 4
) ();
  bus #(.W(W + 1)) inner ();
endinterface

interface outer_np ();
  bus #(.W(5)) inner ();
endinterface

module sizer #(
    parameter int W = 1
) ();
  logic [W-1:0] v;
endmodule

module m_lp;
  bus #(.W(13)) b13 ();
  localparam int LP = $bits(b13.d) + 1;
  bus #(.W(LP)) direct ();
  bus #(.W(14)) other ();
  sizer #(.W(LP)) sz ();
  if (LP == 14) begin : g_cond
    localparam int OK = 1;
  end else begin : g_cond
    localparam int OK = 0;
  end
endmodule

module m_decl;
  bus #(.W(13)) b13 ();
  logic [$bits(b13.d):0] tmp;
  bus #(.W($bits(tmp))) direct ();
  bus #(.W(15)) other ();
endmodule

module m_typedef;
  bus #(.W(13)) b13 ();
  typedef logic [$bits(b13.d):0] t_t;
  bus #(.W($bits(t_t))) direct ();
  bus #(.W(16)) other ();
endmodule

module m_func;
  bus #(.W(13)) b13 ();
  function automatic int k();
    return $bits(b13.d) + 1;
  endfunction
  bus #(.W(k())) direct ();
  bus #(.W(17)) other ();
endmodule

// A localparam folded through a function, before an instance reads it, and instances of the
// interface specialized after, also in another module
module m_func_param;
  bus #(.W(13)) b13 ();
  function automatic int f();
    return $bits(b13.d) * 2;
  endfunction
  localparam int LF = f();
  bus #(.W(LF)) direct ();
  bus #(.W(14)) other ();
  m_param #(.P(6)) e6 ();
endmodule

// An instance sized by a parameter of its module, also declared after
module m_param #(
    parameter int P = 3
);
  bus #(.W(P)) b ();
  localparam int LP = $bits(b.d);
  sizer #(.W(LP)) sz ();
  localparam int LL = $bits(late.d);
  sizer #(.W(LL)) sz_late ();
  bus #(.W(P + 1)) late ();
endmodule

// An instance nested in an interface instance
module m_nested;
  outer #(.W(20)) o ();
  localparam int LP = $bits(o.inner.d);
  sizer #(.W(LP)) sz ();
endmodule

// An instance nested in an interface instance without parameters
module m_nested_np;
  outer_np o ();
  localparam int LP = $bits(o.inner.d);
  sizer #(.W(LP)) sz ();
endmodule

// An instance sized by an interface port
module m_port (
    bus p
);
  bus #(.W($bits(p.d) + 1)) b ();
  localparam int LP = $bits(b.d);
  sizer #(.W(LP)) sz ();
endmodule

// Through a modport
module m_modport;
  bus #(.W(9)) b ();
  localparam int LP = $bits(b.mp.d);
  sizer #(.W(LP)) sz ();
endmodule

// An instance specialized for a type query through it, before it is reached: its own values
// are read as specialized too
module m_chain;
  localparam int LP = $bits(b13.d) + 1;
  if ($bits(direct.d) == 14) begin : g_cond
    localparam int OK = 1;
  end else begin : g_cond
    localparam int OK = 0;
  end
  bus #(.W(LP)) direct ();
  sizer #(.W($bits(direct2.d))) sz ();
  bus #(.W($bits(b13.d) + 2)) direct2 ();
  bus #(.W(13)) b13 ();
endmodule

module t;
  m_lp a ();
  m_decl b ();
  m_typedef c ();
  m_func d ();
  m_func_param d2 ();
  m_param #(.P(5)) e5 ();
  m_param #(.P(9)) e9 ();
  m_param e3 ();
  m_nested f ();
  m_nested_np f2 ();
  bus #(.W(7)) b7 ();
  m_port g (.p(b7));
  m_modport h ();
  m_chain i ();

  initial begin
    `checkd(a.LP, 14);
    `checkd($bits(a.direct.d), 14);
    `checkd($bits(a.other.d), 14);
    `checkd($bits(a.sz.v), 14);
    `checkd(a.g_cond.OK, 1);
    `checkd($bits(b.direct.d), 14);
    `checkd($bits(b.other.d), 15);
    `checkd($bits(c.direct.d), 14);
    `checkd($bits(c.other.d), 16);
    `checkd($bits(d.direct.d), 14);
    `checkd($bits(d.other.d), 17);
    `checkd(d2.LF, 26);
    `checkd($bits(d2.direct.d), 26);
    `checkd($bits(d2.other.d), 14);
    `checkd($bits(d2.e6.b.d), 6);
    `checkd($bits(d2.e6.sz_late.v), 7);
    `checkd($bits(e5.sz.v), 5);
    `checkd($bits(e5.sz_late.v), 6);
    `checkd($bits(e9.sz.v), 9);
    `checkd($bits(e9.sz_late.v), 10);
    `checkd($bits(e3.sz.v), 3);
    `checkd($bits(e3.sz_late.v), 4);
    `checkd($bits(f.sz.v), 21);
    `checkd($bits(f2.sz.v), 5);
    `checkd($bits(g.sz.v), 8);
    `checkd($bits(h.sz.v), 9);
    `checkd(i.g_cond.OK, 1);
    `checkd($bits(i.direct.d), 14);
    `checkd($bits(i.sz.v), 15);
    `checkd($bits(i.direct2.d), 15);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
