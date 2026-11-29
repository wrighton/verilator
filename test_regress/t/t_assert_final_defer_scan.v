// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Final deferred assertions whose actions reach the same chain of subroutines, which are each
// looked at once for nonblocking writes
module t;
  bit clk;
  int in = 100;
  int sum;
  function automatic void note(int v);
    sum += v;
  endfunction
  function automatic int f0(int v);
    return v + 1;
  endfunction
  function automatic int f1(int v);
    return f0(v) + 1;
  endfunction
  function automatic int f2(int v);
    return f1(v) + 1;
  endfunction
  function automatic int f3(int v);
    return f2(v) + 1;
  endfunction
  function automatic int f4(int v);
    return f3(v) + 1;
  endfunction
  function automatic int f5(int v);
    return f4(v) + 1;
  endfunction
  function automatic int f6(int v);
    return f5(v) + 1;
  endfunction
  function automatic int f7(int v);
    return f6(v) + 1;
  endfunction
  always @(posedge clk) assert final (in != 0) note(f7(in));
  always @(posedge clk) assert final (in != 1) note(f7(in));
  always @(posedge clk) assert final (in != 2) note(f7(in));
  always @(posedge clk) assert final (in != 3) note(f7(in));
  always @(posedge clk) assert final (in != 4) note(f7(in));
  always @(posedge clk) assert final (in != 5) note(f7(in));
  always @(posedge clk) assert final (in != 6) note(f7(in));
  always @(posedge clk) assert final (in != 7) note(f7(in));

  initial begin
    #1 clk = 1;
    #1;
    `checkd(sum, 8 * 108);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
