// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef struct packed {
  logic a;
  logic [31:0] b;
} s_t;

// Each element of a wide packed array is constrained
class Elems;
  rand s_t [255:0] arr;
  constraint c {foreach (arr[i]) arr[i].a == 0;}
endclass

// Values wider than 64 bits compared with constants, solved for the select of a bit
class WideConst;
  rand bit [1022:0] x;
  constraint c {
    x > 1023'h1_0000_0000_0000_0000_0000;
    x < 1023'h2_0000_0000_0000_0000_0000;
    x[0] == 1'b1;
  }
endclass

module t;
  initial begin
    automatic Elems e = new;
    automatic WideConst w = new;
    int randomize_result;
    randomize_result = e.randomize();
    `checkd(randomize_result, 1);
    foreach (e.arr[i]) `checkd(e.arr[i].a, 0);
    randomize_result = w.randomize();
    `checkd(randomize_result, 1);
    `checkd(w.x > 1023'h1_0000_0000_0000_0000_0000, 1);
    `checkd(w.x < 1023'h2_0000_0000_0000_0000_0000, 1);
    `checkd(w.x[0], 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
