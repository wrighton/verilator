// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A loop variable named as a constraint of the randomized object, read in a 'with' constraint
// through 'local::' (IEEE 1800-2023 18.7.1), plain and in nested loops

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class D;
  rand bit [7:0] w;
  constraint k {w < 100;}
endclass

module t;
  int randomize_result;

  initial begin
    automatic D d = new;
    for (bit [7:0] k = 0; k < 3; k++) begin
      randomize_result = d.randomize() with {w > local::k;};
      `checkd(randomize_result, 1);
      `checkd(d.w > k && d.w < 100, 1);
      for (bit [7:0] j = 0; j < 2; j++) begin
        randomize_result = d.randomize() with {w > j + local::k;};
        `checkd(randomize_result, 1);
        `checkd(d.w > j + k && d.w < 100, 1);
      end
    end
    d.k.constraint_mode(0);
    randomize_result = d.randomize() with {w > 150;};
    `checkd(randomize_result, 1);
    `checkd(d.w > 150, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
