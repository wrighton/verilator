// DESCRIPTION: Verilator: Verilog Test module
//
// A ref port of a queue with another bound than the connection is
// unsupported, though the types are equivalent (IEEE 1800-2023 6.22.2).
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

typedef int q1_t[$:1];

module sub_bounded (
    ref int r[$:1]
);
endmodule

module sub_unbounded (
    ref int r[$]
);
endmodule

module sub_typedef (
    ref q1_t r
);
endmodule

module sub_nested (
    ref int r[$:1][$]
);
endmodule

module sub_inner (
    ref int r[$][$:1]
);
endmodule

module sub_array (
    ref int r[2][$:1]
);
endmodule

module sub_dyn (
    ref int r[][$:1]
);
endmodule

module sub_assoc (
    ref int r[string][$:1]
);
endmodule

module sub_expr (
    ref int r[$:1+1]
);
endmodule

module sub_same (
    ref int r[$:4]
);
endmodule

module t;
  localparam int FOUR = 4;
  typedef int q4_t[$:4];
  int q4[$:4];
  int q[$];
  int q0[$:0];
  int qq[$][$];
  int qa[2][$];
  int qd[][$];
  int qs[string][$];
  int qe[$:2+2];
  int qp[$:FOUR];
  int qw[$:32'hffff_ffff];
  int qv[$:32'hffff_fffe];
  q4_t qx[2];
  wire sel = 1'b0;
  sub_bounded b (.r(q4));  // Another bound
  sub_unbounded u (.r(q4));  // Bounded connection, unbounded port
  sub_bounded bu (.r(q));  // Unbounded connection, bounded port
  sub_unbounded u0 (.r(q0));  // A bound of zero is a bound
  sub_typedef td (.r(q4));  // Port type by a typedef
  sub_nested n (.r(qq));  // Another bound of the outer queue
  sub_inner i (.r(qq));  // Another bound of the inner queue
  sub_array a (.r(qa));  // Queues in an unpacked array
  sub_dyn d (.r(qd));  // Queues in a dynamic array
  sub_assoc s (.r(qs));  // Queues in an associative array
  sub_expr e (.r(qe));  // Bounds given by expressions
  sub_unbounded uw (.r(qw));  // The largest bound is a bound
  sub_bounded bv (.r(qv));  // Another bound, large
  sub_bounded x (.r(qx[sel]));  // Element selected by a net
  sub_same sm (.r(q4));  // Same bound, supported
  sub_same se (.r(qe));  // Same bound by an expression, supported
  sub_same sp (.r(qp));  // Same bound by a parameter, supported
endmodule
