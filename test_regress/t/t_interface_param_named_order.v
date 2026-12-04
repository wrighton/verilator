// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Named parameter assignments may be in any order (IEEE 1800-2023 23.10.2.2), and interfaces
// and virtual interfaces with the same parameter values are of the same type (25.9)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc #(
    parameter int A = 15,
    parameter int B = A,
    parameter int D = 33,
    parameter type T = logic [6:0]
);
  logic [B-1:0] b;
  logic [D-1:0] d;
  T t;
endinterface

// Gives its parameters to an instance in declaration order
interface wrap #(
    parameter int A = 15,
    parameter int B = A,
    parameter int D = 33
);
  ifc #(A, B, D) inner ();
endinterface

class Res #(
    type V = int
);
  static V stored;
  static function void set(V value);
    stored = value;
  endfunction
endclass

class Db #(
    type V = int
);
  static function void set(V value);
    Res#(V)::set(value);
  endfunction
endclass

class Cls #(
    int A = 15,
    int D = 33
);
  int sum = A + D;
endclass

module sub (
    ifc i
);
  initial `checkd($bits(i.d), 65);
endmodule

module t;
  ifc #(.A(9), .D(65)) i1 ();
  ifc #(.D(65), .A(9)) i2 ();
  ifc #(.T(byte), .A(9)) it1 ();
  ifc #(.A(9), .T(byte)) it2 ();
  wrap #(.D(65), .A(9)) w ();

  sub u_sub (.i(i2));

  initial begin
    virtual ifc #(.D(65), .A(9)) v1;
    virtual ifc #(.A(9), .D(65)) v2;
    virtual ifc #(.A(9), .T(byte)) vt;

    v1 = i1;
    `checkd($bits(v1.b), 9);
    v1 = i2;
    v2 = v1;
    v1 = w.inner;
    `checks($typename(v1), $typename(v2));
    `checkd($bits(v2.b), 9);
    `checkd($bits(v2.d), 65);

    vt = it1;
    vt = it2;
    `checkd($bits(vt.t), 8);

    // Both spellings name one specialization of each class
    Db#(virtual ifc #(.D(65), .A(9)))::set(w.inner);
    `checkd(Res#(virtual ifc #(.A(9), .D(65)))::stored == w.inner, 1);
    Db#(virtual ifc #(.A(9), .D(65)))::set(i2);
    i2.d = 65'h1_2345_6789_abcd_ef01;
    `checkd(Res#(virtual ifc #(.D(65), .A(9)))::stored.d, 65'h1_2345_6789_abcd_ef01);
  end

  initial begin
    Cls #(.D(65), .A(9)) c1;
    Cls #(.A(9), .D(65)) c2;
    c2 = new;
    c1 = c2;
    `checkd(c1.sum, 74);
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
