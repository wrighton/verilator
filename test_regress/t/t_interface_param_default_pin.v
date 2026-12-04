// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A parameter given its default value names the same interface type as one left at its default
// (IEEE 1800-2023 25.9), for a type parameter as for a value parameter

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef logic [6:0] b7_t;

interface ifc #(
    parameter int A = 15,
    parameter type T = logic [6:0],
    parameter int B = A * 2
);
  logic [A-1:0] a;
  logic [B-1:0] b;
  T t;
endinterface

// Gives its own type parameter, left at the same default, to an instance
interface wrap #(
    parameter int A = 15,
    parameter type T = logic [6:0]
);
  ifc #(A, T) inner ();
endinterface

// A default reading a parameter through a local parameter is the type it reads in each
// specialization
interface lifc #(
    parameter int A = 15,
    localparam int W = 2 * A,
    parameter type T = logic [W-1:0]
);
  T t;
endinterface

// A multidimensional packed default
interface mifc #(
    parameter type T = logic [1:0][3:0]
);
  T t;
endinterface

// Likewise a default naming a type declared in the interface
interface rifc;
  parameter int A = 1;
  typedef logic [A-1:0] a_t;
  parameter type T = a_t;
  T t;
endinterface

module t;
  ifc #(.A(9)) i0 ();
  ifc #(.A(9), .T(logic [6:0])) i1 ();
  ifc #(.T(b7_t), .A(9)) i2 ();
  ifc #(.A(9), .B(18)) i3 ();
  ifc #(.B(18), .A(9), .T(logic [6:0])) i4 ();
  wrap #(.A(9)) w ();
  ifc #(.A(9), .T(logic [5:0])) j1 ();
  ifc #(.A(9), .T(logic signed [6:0])) j2 ();
  ifc #(.A(9), .T(bit [6:0])) j3 ();
  /* verilator lint_off ASCRANGE */
  ifc #(.A(9), .T(logic [0:6])) j4 ();
  /* verilator lint_on ASCRANGE */
  ifc #(.A(9), .T(logic [7:1])) j5 ();
  mifc #(.T(logic [1:0][3:0])) m1 ();
  /* verilator lint_off ASCRANGE */
  mifc #(.T(logic [0:1][3:0])) m2 ();
  /* verilator lint_on ASCRANGE */
  lifc #(.A(5), .T(logic [29:0])) l1 ();
  lifc #(.A(5)) l2 ();
  rifc #(.A(5), .T(logic [0:0])) r1 ();
  rifc #(.A(5)) r2 ();

  initial begin
    virtual ifc #(.A(9)) v;
    v = i0;
    v = i1;
    v = i2;
    v = i3;
    v = i4;
    v = w.inner;
    `checkd($bits(v.a), 9);
    `checkd($bits(v.b), 18);
    `checkd($bits(v.t), 7);
    `checks($typename(v), "virtual interface ifc#(9,logic[6:0],18)");

    `checks($typename(j1.t), "logic[5:0]");
    `checks($typename(j2.t), "logic signed[6:0]");
    `checks($typename(j3.t), "bit[6:0]");
    // Same width, other bounds or direction: another type
    `checks($typename(j4.t), "logic[0:6]");
    j4.t = 7'b1000000;
    `checkd(j4.t[0], 1'b1);
    `checkd($low(j5.t), 1);
    j5.t = 7'b0000001;
    `checkd(j5.t[1], 1'b1);
    begin
      virtual mifc vm;
      vm = m1;
      `checkd($left(vm.t), 1);
    end
    `checkd($left(m2.t), 0);
    `checkd($bits(l1.t), 30);
    `checkd($bits(l2.t), 10);
    `checkd($bits(r1.t), 1);
    `checkd($bits(r2.t), 5);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
