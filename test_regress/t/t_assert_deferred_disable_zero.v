// DESCRIPTION: Verilator: Verilog Test module
//
// A disable after a #0 of the outermost scope of a procedure from another process, after the
// procedure ran at the clock edge, flushes its pending deferred assertion report, as in the
// example of IEEE 1800-2023 16.4.4: the Inactive region runs before the Observed region
// (IEEE 1800-2023 4.4.2)
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  logic clk = 0;
  int cyc = 0;
  int fails = 0;
  initial forever #5 clk = ~clk;
  always @(posedge clk) cyc <= cyc + 1;

  function automatic void fail(int n);
    fails += n;
  endfunction

  // Fails at cycle 3, disabled then
  always @(posedge clk) begin : b2
    a2 :
    assert #0 (cyc != 3)
    else fail(1);
  end
  always @(posedge clk) begin
    if (cyc == 3) begin
      #0;
      disable b2;
    end
  end
  // Fails at cycle 7, disabled by logic a write after a #0 triggers
  logic go = 0;
  always @(posedge clk) begin : b6
    a6 :
    assert #0 (cyc != 7)
    else fail(100);
  end
  always @(posedge clk) begin
    if (cyc == 7) begin
      #0;
      go = 1;
    end
  end
  always @(posedge go) disable b6;
  // Fails at cycle 5, not disabled
  always @(posedge clk) begin : b4
    a4 :
    assert #0 (cyc != 5)
    else fail(10);
  end

  initial begin
    #100;
    `checkd(fails, 10);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
