// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package p_pkg;
  typedef struct packed {
    int Q;
    int G;
  } prm_t;
  parameter prm_t MAX = '{Q: 17, G: 8};
  typedef struct packed {
    logic [7:0] x;
    prm_t inner;
  } nest_t;
  parameter nest_t NEST = '{x: 8'd5, inner: '{Q: 21, G: 22}};
  typedef struct {
    int a;
    int b;
  } unp_t;
  parameter unp_t UNP = '{a: 31, b: 32};
endpackage

// Parameters defaulting to members of package parameters of struct types
interface harn #(
    int NQ = p_pkg::MAX.Q,
    int NG = p_pkg::MAX.G
) ();
endinterface

module sub #(
    logic [7:0] X = p_pkg::NEST.x,
    int IQ = p_pkg::NEST.inner.Q,
    int IG = p_pkg::NEST.inner.G,
    int UB = p_pkg::UNP.b
) ();
  // Not a parameter port: a body localparam reading the same members
  localparam int L = p_pkg::MAX.Q + p_pkg::NEST.inner.G;
endmodule

// So do defaults reading a struct parameter of the module itself
interface own #(
    p_pkg::prm_t P = '{Q: 1, G: 2},
    int NQ = P.Q,
    int NG = P.G
) ();
endinterface

class Cls #(
    int NQ = p_pkg::MAX.Q
);
  int v = NQ;
endclass

module t;
  harn #(.NQ(3)) h_q ();
  harn #(.NG(4)) h_g ();
  harn #(.NQ(5), .NG(6)) h_qg ();
  harn h_none ();
  harn #(.NQ(17)) h_same ();
  sub #(.X(1)) s_x ();
  sub #(.IG(2)) s_ig ();
  sub #(.UB(7)) s_ub ();
  sub s_none ();
  own #(.P('{Q: 5, G: 6})) o_p ();
  own #(.NQ(9)) o_q ();
  own #(.P('{Q: 7, G: 8}), .NG(3)) o_pg ();

  initial begin
    // A pin of the default's value names the default's specialization
    automatic Cls #() c_default = new;
    automatic Cls #(17) c_same = c_default;
    automatic Cls #(9) c_other = new;
    `checkd(h_q.NQ, 3);
    `checkd(h_q.NG, 8);
    `checkd(h_g.NQ, 17);
    `checkd(h_g.NG, 4);
    `checkd(h_qg.NQ, 5);
    `checkd(h_qg.NG, 6);
    `checkd(h_none.NQ, 17);
    `checkd(h_none.NG, 8);
    `checkd(h_same.NQ, 17);
    `checkd(h_same.NG, 8);
    `checkd(s_x.X, 1);
    `checkd(s_x.IQ, 21);
    `checkd(s_x.IG, 22);
    `checkd(s_x.UB, 32);
    `checkd(s_ig.X, 5);
    `checkd(s_ig.IG, 2);
    `checkd(s_ub.UB, 7);
    `checkd(s_ub.IQ, 21);
    `checkd(s_none.X, 5);
    `checkd(s_none.L, 39);
    `checkd(s_x.L, 39);
    `checkd(o_p.NQ, 5);
    `checkd(o_p.NG, 6);
    `checkd(o_q.NQ, 9);
    `checkd(o_q.NG, 2);
    `checkd(o_pg.NQ, 7);
    `checkd(o_pg.NG, 3);
    `checkd(c_same.v, 17);
    `checkd(c_other.v, 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
