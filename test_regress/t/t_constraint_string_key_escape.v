// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Constraints with constant string keys that have quotes and backslashes

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Mid;
  rand bit [3:0] w;
endclass

class Keyed;
  rand Mid a[string];
  rand bit [3:0] v[string];
  constraint c_obj {a["q\"uote"].w == 4'd3;}
  constraint c_val {v["b\\s"] == 4'd2; v["\\\""] == 4'd9;}
  function new;
    a["q\"uote"] = new;
    v["b\\s"] = 0;
    v["\\\""] = 0;
  endfunction
endclass

module t;
  initial begin
    automatic Keyed k = new;
    automatic int randomize_result;
    randomize_result = k.randomize();
    `checkd(randomize_result, 1);
    `checkd(k.a["q\"uote"].w, 4'd3);
    `checkd(k.v["b\\s"], 4'd2);
    `checkd(k.v["\\\""], 4'd9);
    randomize_result = k.randomize() with {v["b\\s"] < 4'd5;};
    `checkd(randomize_result, 1);
    `checkd(k.v["b\\s"], 4'd2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
