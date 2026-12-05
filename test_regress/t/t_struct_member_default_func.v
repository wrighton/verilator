// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Default member values of unpacked structures calling constant functions (IEEE 1800-2023
// 7.2.2, 13.4.3)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package pkg;
  function automatic bit [7:0] triple(int x);
    return 8'(x * 3);
  endfunction
endpackage

function automatic bit [7:0] double(int x);
  return 8'(x * 2);
endfunction

typedef struct {
  bit [7:0] a = pkg::triple(2);
  bit [7:0] b = double(5) + 8'd1;
  int c = $clog2(64);
} s_t;

typedef struct {bit [7:0] sub[2] = '{pkg::triple(1), double(4)};} arr_t;

class C;
  static function bit [7:0] quad(int x);
    return 8'(x * 4);
  endfunction
  typedef struct {
    bit [7:0] q = quad(3);
    bit [7:0] t = pkg::triple(int'(quad(1)));
  } cs_t;
  cs_t cs;
  s_t s;
  arr_t items[3];
endclass

module t;
  s_t s;
  arr_t arr;
  initial begin
    automatic C c = new;
    `checkd(s.a, 6);
    `checkd(s.b, 11);
    `checkd(s.c, 6);
    `checkd(c.cs.q, 12);
    `checkd(c.cs.t, 12);
    `checkd(c.s.b, 11);
    `checkd(arr.sub[0], 3);
    `checkd(arr.sub[1], 8);
    `checkd(c.items[2].sub[0], 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
