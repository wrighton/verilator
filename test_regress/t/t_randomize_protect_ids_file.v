// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Under --protect-ids, the file name of each constraint, hard, soft or of a dist, is protected
// as a file name, also where a variable has the name of a word of it, as 't' and 'v' here

class C;
  rand bit [3:0] v;
  rand bit [3:0] t;
  constraint c_soft {soft v == 4'd9;}
  constraint c_dist {t dist {4'd2 := 1, 4'd5 := 1};}
  constraint c_hard {v + t < 4'd15;}
endclass

module t;
  initial begin
    automatic C c = new;
    int randomize_result;
    repeat (10) begin
      randomize_result = c.randomize();
      `checkd(randomize_result, 1)
      `checkd(c.v, 4'd9)
      `checkd(c.t == 4'd2 || c.t == 4'd5, 1'b1)
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
