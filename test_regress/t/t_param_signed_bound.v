// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Bounds of ranges given by signed constants, whose numbers may be narrower or wider than their
// type, or not signed as it is

// verilator lint_off WIDTH

// A parameter takes the value of a narrower unsigned literal, also where an enum item reads it
// (IEEE 1800-2023 6.20.2, 23.10.2)
module sub #(
    parameter int signed P = 1
);
  enum logic [9:0] {ITEM = P} item;
  logic [P:0] vec;
  logic [P:P-3] top;
  int arr[P:0];
  logic [P:0][1:0] multi;
  logic [(P > 0 ? P : 5):0] cond;
  logic [(P < 0 ? 5 : P):0] cond2;
endmodule

// Of a value wider than the parameter, the parameter has the lower bits
module narrow #(
    parameter logic [3:0] P = 5,
    parameter logic signed [3:0] S = 2
);
  enum logic [9:0] {ITEM = P + 1, SITEM = S + 40} item;
  typedef struct packed {
    logic [P:0] p;
    logic [S:0] s;
  } struct_t;
  struct_t val;
  int arr[P:0];
  int sarr[S:0];
endmodule

// A value of all ones, x or z that is given is of the width of the parameter
class Elem #(
    int WIDTH = 5
);
endclass
class Fill #(
    int ONES = '1,
    integer UNKNOWN = 'x,
    type elem_t = Elem#(ONES + UNKNOWN)
);
  localparam int ONES_COPY = ONES;
  localparam integer UNKNOWN_COPY = UNKNOWN;
endclass

module t;
  sub #(.P(4'hf)) u ();
  narrow #(.P(-65'sd1), .S(20)) w1 ();
  narrow #(.P(4'hf), .S(-65'sd3)) w2 ();
  localparam int W_ITEM_BITS = $bits(type(w1.ITEM));
  typedef type(w1.val) w1_t;
  typedef type(w2.val) w2_t;
  localparam int W1_BITS = $bits(w1_t);
  localparam int W2_BITS = $bits(w2_t);
  localparam int W1_ARR_BITS = $bits(type(w1.arr));
  localparam int W1_SARR_BITS = $bits(type(w1.sarr));
  localparam int VEC_BITS = $bits(type(u.vec));
  localparam int ITEM_BITS = $bits(type(u.ITEM));
  localparam int COND_BITS = $bits(type(u.cond));
  localparam int ARR_BITS = $bits(type(u.arr));
  localparam int MULTI_BITS = $bits(type(u.multi));

  // A function returning a narrow negative value
  function automatic bit signed [3:0] minus7();
    return -7;
  endfunction
  function automatic logic signed [7:0] minus(int by);
    return -by;
  endfunction
  localparam logic signed [3:0] MINUS8 = -8;
  logic [minus7():MINUS8] func_vec;
  logic [minus(2):minus(5)] func2_vec;
  logic [3:minus7()] func3_vec;
  int func_arr[minus7():MINUS8];
  int func2_arr[minus7():3];
  int copy_arr[-7:3];
  logic [0:minus7()] func4_vec;

  // Of types wider than an integer
  localparam logic signed [64:0] WIDE7 = 7;
  localparam logic signed [64:0] WIDE_M3 = -3;
  localparam logic signed [128:0] WIDE_M4 = -4;
  localparam longint LONG_M3 = -3;
  logic [WIDE7:0] wide_vec;
  logic [WIDE_M3:WIDE_M4] wide2_vec;
  int wide_arr[WIDE_M3:WIDE7];
  int long_arr[LONG_M3:7];

  initial begin
    `checkd(VEC_BITS, 16);
    `checkd(ITEM_BITS, 10);
    `checkd(u.P, 15);
    `checkd($bits(u.vec), 16);
    `checkd($bits(u.top), 4);
    `checkd($left(u.top), 15);
    `checkd($size(u.arr), 16);
    `checkd(ARR_BITS, 16 * 32);
    `checkd($bits(u.multi), 32);
    `checkd(MULTI_BITS, 32);
    `checkd(COND_BITS, 16);
    `checkd($bits(u.cond), 16);
    `checkd($bits(u.cond2), 16);

    `checkd(W_ITEM_BITS, 10);
    `checkd(W1_BITS, 16 + 5);
    `checkd(W2_BITS, 16 + 4);
    `checkd($bits(w1.val.p), 16);
    `checkd($bits(w1.val.s), 5);
    `checkd($bits(w2.val.s), 4);
    `checkd(W1_ARR_BITS, 16 * 32);
    `checkd($size(w1.arr), 16);
    `checkd(W1_SARR_BITS, 5 * 32);
    `checkd($size(w1.sarr), 5);

    `checkd($bits(func_vec), 2);
    `checkd($left(func_vec), -7);
    `checkd($right(func_vec), -8);
    `checkd($bits(func2_vec), 4);
    `checkd($left(func2_vec), -2);
    `checkd($bits(func3_vec), 11);
    `checkd($size(func_arr), 2);
    `checkd($size(func2_arr), 11);
    foreach (func2_arr[i]) func2_arr[i] = i;
    `checkd(func2_arr[-7], -7);
    `checkd(func2_arr[minus7()], -7);
    `checkd(func2_arr[3], 3);
    `checkd(func2_arr.sum(), -22);
    copy_arr = func2_arr;
    foreach (copy_arr[i]) `checkd(copy_arr[i], i);
    // Prints the elements the array was made with
    `checks($sformatf("%p", func2_arr), $sformatf("%p", copy_arr));
    `checkd($bits(wide_vec), 8);
    `checkd($left(wide_vec), 7);
    `checkd($bits(wide2_vec), 2);
    `checkd($left(wide2_vec), -3);
    `checkd($size(wide_arr), 11);
    `checkd($size(long_arr), 11);
    foreach (wide_arr[i]) wide_arr[i] = i;
    foreach (long_arr[i]) long_arr[i] = i;
    `checkd(wide_arr.sum(), 22);
    `checkd(long_arr.sum(), 22);
    `checkd(wide_arr[WIDE_M3], -3);
    `checkd(long_arr[7], 7);
    func4_vec = 8'b0011_0110;
    `checkd(func4_vec[-2:minus7()], 6'b110110);
    func_vec = '0;
    func_vec[-8] = 1'b1;
    `checkd(func_vec, 2'b01);
    u.top = 4'b1000;
    `checkd(u.top[15], 1'b1);
    `checkd(Fill#('1, 'x, Elem#(4'b0010))::ONES_COPY, -1);
    `checkd(Fill#('1, 'x, Elem#(4'b0010))::UNKNOWN_COPY, 32'hxxxxxxxx);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
