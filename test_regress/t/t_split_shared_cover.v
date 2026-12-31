// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Coverage of the terms of an expression leaves an 'if' with nothing under it that writes, whose
// condition is a temporary variable that several of the blocks made of this one access
module t;
  logic clk = 0;
  int first = 0;
  int second = 4;  // So the set below is only 1
  int seen = 0;

  function automatic bit signed [64:0] limit(input bit [99:0] unused);
    return 5;
  endfunction

  always @(negedge clk) begin
    if ((65'(first) <= limit(100'(second))) inside {1'(96'h1 - 96'(second)), [1'b1:1'b1]}) begin
      $display("In %0d", first);
      seen = seen + 1;
    end
  end

  initial begin
    for (int i = 0; i < 10; ++i) begin
      #1 clk = 1;
      first = i;
      #1 clk = 0;
    end
    #1;
    `checkd(seen, 6);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
