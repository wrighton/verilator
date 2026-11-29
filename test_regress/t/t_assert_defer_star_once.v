// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An 'always @*' process waits for a change of what it reads (IEEE 1800-2023 9.4.2.2), so a
// deferred assertion in it reports only in time steps where it runs (IEEE 1800-2023 16.4)
module t;
  bit clk;
  bit [1:0] p, q, nxt, flip;
  int reports[8];
  function automatic void report(int idx);
    ++reports[idx];
  endfunction

  // Each clock edge writes p and q, with the same value when the inputs are held
  always @(posedge clk) p = nxt;
  always @(posedge clk) q <= nxt ^ flip;

  always @* assert #0 (p == q) else report(0);
  always @* assert final (p == q) else report(1);
  always @(*) begin : blk
    assume #0 (p == q)
    else report(2);
  end

  // Inputs failing from their initialization, which is no change (IEEE 1800-2023 6.8), and are
  // never changed, or written with the same value
  bit c = 1'b0, d = 1'b1;
  bit e = 1'b0, f = 1'b1;
  always @* assert final (c == d) else report(3);
  always @* assume #0 (c == d) else report(4);
  always @* assert #0 (e == f) else report(5);
  always @* assert final (e == f) else report(6);
  always @* cover final (e != f) report(7);

  task automatic step(bit [1:0] n, bit [1:0] f);
    nxt = n;
    flip = f;
    #2 clk = 1;
    #3 clk = 0;
    #5;
  endtask

  initial begin
    e = 1'b0;
    // Test: a change to a failure reports once, and not again while the inputs are held
    step(0, 2);
    step(0, 2);
    step(0, 2);
    for (int i = 0; i < 3; ++i) `checkd(reports[i], 1);
    // Test: a change to a pass, then held, reports nothing
    step(1, 0);
    step(1, 0);
    for (int i = 0; i < 3; ++i) `checkd(reports[i], 1);
    // Test: another change to a failure, then held
    step(1, 3);
    step(1, 3);
    step(1, 3);
    for (int i = 0; i < 3; ++i) `checkd(reports[i], 2);
    // Test: unchanged inputs report nothing, even failing from time zero
    for (int i = 3; i < 8; ++i) `checkd(reports[i], 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
