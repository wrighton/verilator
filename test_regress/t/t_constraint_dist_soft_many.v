// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// A soft dist of the lowest priority among many softs, those of p conflicting with the
// constraints: once they are dropped, the softs left all hold, and the dist keeps its weights
class Many;
  rand bit x;
  rand bit p[40];
  rand bit [5:0] w[40];
  constraint c_x {soft x dist {1'b0 := 1, 1'b1 := 9};}
  constraint c_pin {foreach (p[i]) p[i] == 1'b0;}
  constraint c_p {foreach (p[i]) soft p[i] == 1'b1;}
  constraint c_w {foreach (w[i]) soft w[i] == 6'(i);}
endclass

module t;
  initial begin
    automatic Many m = new;
    int randomize_result;
    int ones;
    ones = 0;
    repeat (300) begin
      randomize_result = m.randomize();
      `checkd(randomize_result, 1);
      foreach (m.p[i]) `checkd(m.p[i], 1'b0);
      foreach (m.w[i]) `checkd(m.w[i], 6'(i));
      ones += m.x;
    end
    // 9 in 10 of 300, at more than 5 sigma from half
    `check_range(ones, 240, 290);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
