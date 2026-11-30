// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A local variable value with side effects is evaluated only where an attempt reaches its match
// item (IEEE 1800-2023 16.10), so not while an assertion with no action is off, which starts no
// attempt (20.11), and once on each tick its attempt reaches it while it is on
module t;
  logic clk = 0;
  logic b = 1;
  logic [3:0] x = 0;
  int calls[2];
  int fails = 0;
  int off_calls = 0;
  function automatic logic [3:0] g(int i);
    ++calls[i];
    return 4'(calls[i]);
  endfunction
  // verilator lint_off SIDEEFFECT
  property p0;
    logic [3:0] v;
    (1, v = g(0)) ##0 ((v[0] == x[0]) | b);
  endproperty
  property p1;
    logic [3:0] v;
    (1, v = g(1)) ##0 ((v[0] == x[0]) | b);
  endproperty
  assert property (@(posedge clk) p0);
  assert property (@(posedge clk) p1)
  else ++fails;
  // verilator lint_on SIDEEFFECT
  initial begin
    $assertoff;
    repeat (10) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    `checkd(calls[0], 0);
    off_calls = calls[1];
    $asserton;
    repeat (10) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    `checkd(calls[0], 10);
    `checkd(calls[1] - off_calls, 10);
    `checkd(fails, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
