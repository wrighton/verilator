// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Functions that are not inlined, as recursive or by request, called in the sensitivity lists of
// processes and in an event control, with timing: each process runs when the value of its
// expression changes

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  // verilog_format: off
  function automatic int fact(int n);
    return (n <= 1) ? 1 : n * fact(n - 1);
  endfunction
  function automatic bit inv(bit b); /*verilator no_inline_task*/
    return !b;
  endfunction
  // verilog_format: on
  int x = 0;
  bit b = 0;
  int seen_fact = 0;
  int seen_inv = 0;
  int seen_event = 0;

  always @(fact(x)) seen_fact = seen_fact + 1;
  always @(inv(b)) seen_inv = seen_inv + 1;
  initial begin
    repeat (3) begin
      @(fact(x));
      seen_event = seen_event + 1;
    end
  end

  initial begin
    #1 x = 1;  // fact(1) == fact(0), no change
    #1 x = 2;
    #1 x = 3;
    #1 x = 3;  // No change
    #1 b = 1;
    #1 b = 0;
    #1 x = 4;
    #1;
    `checkd(seen_fact, 3);
    `checkd(seen_inv, 2);
    `checkd(seen_event, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
