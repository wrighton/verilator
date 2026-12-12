// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A soft constraint the hard constraints allow is kept (IEEE 1800-2023 18.5.13), also when a
// sum drawn first conflicts with it and the session is built again without the draw, and
// whether or not the solver takes a resource limit.

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Cls;
  rand bit [3:0] d[6];
  constraint c_sum {
    d.sum() with (32'(item)) == 30;
    foreach (d[i])
    d[i] dist {
      4'd5 := 1,
      [0 : 15] :/ 1
    };
  }
  constraint c_soft {soft d[0] == 4'd15;}
endclass

module t;
  initial begin
    automatic Cls c = new;
    automatic int kept = 0;
    automatic int randomize_result;
    for (int i = 0; i < 40; ++i) begin
      randomize_result = c.randomize();
      `checkd(randomize_result, 1);
      `checkd(c.d.sum() with (32'(item)), 30);
      if (c.d[0] == 4'd15) kept = kept + 1;
    end
    `checkd(kept, 40);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
