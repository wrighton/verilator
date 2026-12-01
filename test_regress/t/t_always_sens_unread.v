// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An always process reading the time runs when a variable of its event control changes, also
// when its body does not read the variable (IEEE 1800-2023 9.4.2)

module t (
    input clk
);
  int cyc = 0;
  int x = 0;
  time tx = 0;
  time a1 = 0;
  time a2 = 0;
  time a3 = 0;
  int a4 = 0;
  int a5 = 0;
  real a6 = 0;
  int a7 = 0;
  int calls = 0;

  function automatic int bump();
    calls++;
    return calls;
  endfunction

  always @(x) a1 = $time;
  always @(x) begin
    a2 = $time;
  end
  always @(x) a3 = $time + 64'(x) * 0;
  always @(x) a4 = 7;
  always @(x) a5 = bump();
  always @(x) a6 = $realtime;
  always @(x) a7 = $stime;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 2 || cyc == 5) begin
      x <= x + 1;
      tx <= $time;
    end
    if (cyc == 4 || cyc == 7) begin
      `checkd(a1, tx);
      `checkd(a2, tx);
      `checkd(a3, tx);
      `checkd(a4, 7);
      `checkd(a5, calls);
      `checkd(int'(a6), int'(tx));
      `checkd(a7, int'(tx));
    end
    if (cyc == 8) begin
      `checkd(calls, 2);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
