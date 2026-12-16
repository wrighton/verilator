// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_within(gotv,lov,hiv) do if ((gotv) < (lov) || (gotv) > (hiv)) begin $write("%%Error: %s:%0d:  got=%0d not in [%0d:%0d]\n", `__FILE__,`__LINE__, (gotv), (lov), (hiv)); `stop; end while(0);
// verilog_format: on

// A wide signed random variable whose only constraints bound it takes each value between its
// bounds with equal probability (IEEE 1800-2023 18.5.9), without the solver, which this test's
// run does not have

class Signed;
  rand bit signed [127:0] value;
  constraint bound_c {
    value >= -(128'sh1 << 100);
    value < (128'sh1 << 100);
  }
endclass

module t;
  localparam int N = 1000;
  localparam int LO = N / 2 - 87;
  localparam int HI = N / 2 + 87;

  int negative;
  int low;
  int randomize_result;
  Signed obj;

  initial begin
    obj = new;
    obj.srandom(5151);
    negative = 0;
    low = 0;
    for (int n = 0; n < N; ++n) begin
      randomize_result = obj.randomize();
      `checkd(randomize_result, 1);
      if (obj.value < -(128'sh1 << 100) || obj.value >= (128'sh1 << 100)) `stop;
      negative += int'(obj.value < 0);
      low += int'(obj.value[0]);
    end
    `check_within(negative, LO, HI);
    `check_within(low, LO, HI);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
