// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An event control on an expression calling a function beside a read through a handle that may
// be null, where an operand is evaluated only if those before it hold, sees every edge of the
// expression
module t;
  class Allow;
    bit allow = 1'b1;
  endclass
  Allow allowh = new;
  logic readySig = 1'b0;
  int readyCount = 0;
  int readyAfterCount = 0;
  int readyCondCount = 0;
  function automatic bit ready(logic s);
    bit r;
    r = s;
    return r;
  endfunction
  always @(posedge (ready(readySig) && allowh.allow)) readyCount++;
  always @(posedge (allowh.allow && ready(readySig))) readyAfterCount++;
  always @(posedge (allowh.allow ? ready(readySig) : 1'b0)) readyCondCount++;

  // A variable set in an operand evaluated only under a condition keeps its other value
  logic c;
  int x;
  int setCount = 0;
  function automatic int setx();
    x = 1;
    return 1;
  endfunction

  initial begin
    repeat (2) begin
      #1 readySig = 1'b1;
      #1 readySig = 1'b0;
    end
    x = 0;
    c = 1'($urandom_range(0, 0));
    if ((c ? setx() : 0) != 0 && x != 0) setCount = setCount + 1;
    #1;
    `checkd(readyCount, 2);
    `checkd(readyAfterCount, 2);
    `checkd(readyCondCount, 2);
    `checkd(setCount, 0);
    `checkd(x, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
