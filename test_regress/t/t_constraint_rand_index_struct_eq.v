// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Comparisons of unpacked structs of integral values of rand_mode(0), and of unpacked arrays and
// structs holding a string

typedef struct {
  rand bit [3:0] a;
  bit [5:0] b;
} rec_t;

typedef struct {rec_t sub[2];} outer_t;

typedef struct {
  int v;
  string s;
} str_t;

// An unpacked struct of rand_mode(0) compares to a struct by all its values
class PinStruct;
  rand rec_t s;
  rec_t want;
  rand bit [3:0] x;
  constraint c {
    s == want -> x == 4'd9;
    !(s == want) -> x == 4'd1;
  }
endclass

class PinNested;
  rand outer_t o;
  outer_t want;
  rand bit [3:0] x;
  constraint c {
    o == want -> x == 4'd9;
    !(o == want) -> x == 4'd1;
  }
endclass

// The same in an object randomized through the handle of its parent, so a global constraint
// names it
class PinItem;
  rand rec_t s;
  rec_t want;
  rand bit [3:0] x;
  constraint c {
    s == want -> x == 4'd9;
    !(s == want) -> x == 4'd1;
  }
endclass

class PinTop;
  rand PinItem it;
  constraint c {it.x < 4'd10;}
  function new;
    it = new;
  endfunction
endclass

// A struct a function returns, read each time it is called, is not concatenated
class ImpureRead;
  static int calls;
  rand rec_t s;
  rand bit [3:0] x;
  function rec_t made();
    ++calls;
    return '{a: 4'd3, b: 6'd4};
  endfunction
  constraint c {s == made() -> x == 4'd9;}
endclass

// A string held by an unpacked array or struct, which the model passed as a variadic argument
class StrStruct;
  str_t a[4];
  str_t u;
  rand bit [1:0] k;
  constraint c {a[k] == u;}
endclass

class StrArray;
  string a[4][2];
  string u[2];
  rand bit [1:0] k;
  constraint c {a[k] == u;}
endclass

module t;
  initial begin
    automatic PinStruct pst = new;
    automatic PinNested pnd = new;
    automatic PinTop ptp = new;
    automatic ImpureRead ir = new;
    automatic StrStruct ss = new;
    automatic StrArray sa = new;
    int ok;
    pst.want = '{a: 4'd3, b: 6'd4};
    pst.s = pst.want;
    pst.s.rand_mode(0);
    ok = pst.randomize();
    `checkd(ok, 1);
    `checkd(pst.x, 9);
    pst.s.b = 6'd5;
    ok = pst.randomize();
    `checkd(ok, 1);
    `checkd(pst.x, 1);
    pnd.want.sub[0] = '{a: 4'd1, b: 6'd2};
    pnd.want.sub[1] = '{a: 4'd3, b: 6'd4};
    pnd.o = pnd.want;
    pnd.o.rand_mode(0);
    ok = pnd.randomize();
    `checkd(ok, 1);
    `checkd(pnd.x, 9);
    pnd.o.sub[1].b = 6'd5;
    ok = pnd.randomize();
    `checkd(ok, 1);
    `checkd(pnd.x, 1);
    ptp.it.want = '{a: 4'd3, b: 6'd4};
    ptp.it.s = ptp.it.want;
    ptp.it.s.rand_mode(0);
    ok = ptp.randomize();
    `checkd(ok, 1);
    `checkd(ptp.it.x, 9);
    ptp.it.s.b = 6'd5;
    ok = ptp.randomize();
    `checkd(ok, 1);
    `checkd(ptp.it.x, 1);
    ir.s = '{a: 4'd3, b: 6'd4};
    ir.s.rand_mode(0);
    // Exercises the non-pure fallback; result unsupported, not checked
    void'(ir.randomize());
    foreach (ss.a[i]) ss.a[i] = '{v: i, s: "x"};
    ss.u = ss.a[2];
    // Exercises the non-integral fallback; result unsupported, not checked
    void'(ss.randomize());
    foreach (sa.a[i, j]) sa.a[i][j] = "y";
    sa.a[2][1] = "z";
    sa.u = sa.a[2];
    // Exercises the non-integral fallback; result unsupported, not checked
    void'(sa.randomize());
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
