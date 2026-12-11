// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A fire qualifies the occurrence by the 'iff' of a trigger on its event as of the fire (IEEE
// 1800-2023 9.4.2.3), also when the fire is in a list under a statement, and a later statement of
// the enclosing list writes the condition

module t;
  logic clk = 1'b0;
  int cyc = 0;
  logic c = 1'b0;
  event ev;
  logic [7:0] g = 8'd0;
  logic [7:0] w = 8'd0;
  logic [7:0] x = 8'd0;
  int hits = 0;
  int fires = 0;

  always #5 clk = ~clk;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    c <= ~c;
  end

  always @(ev iff g[0]) hits += 1;
  always @(ev) fires += 1;

  always @(posedge clk) begin
    w <= x;
    if (c) begin
      ->ev;
      x <= x + 8'd1;
    end
    g = 8'(cyc);
  end

  always @(negedge clk) begin
    if (cyc == 20) begin
      // At each fire 'g' holds the even count of the cycle before
      `checkd(fires, 10);
      `checkd(hits, 0);
      `checkd(w, 8'd9);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
