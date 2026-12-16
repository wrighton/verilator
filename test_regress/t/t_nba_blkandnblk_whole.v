// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkh(gotv,
               expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkd(gotv,
               expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);

// A variable written whole by a blocking assignment in an always procedure, and in part at a
// run-time index by a nonblocking assignment, or the other way round, in IEEE 1800-2023 order
// (4.9.3, 4.9.4)
module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [6:0] i = 0;
  int j = 0;
  logic c = 0;
  logic [6:0] x;  // Written whole by the blocking assignment
  int k2 = 0;
  logic b = 0;
  logic [6:0] v = 0;
  logic [6:0] y = 0;  // Written whole by the nonblocking assignment
  int checks = 0;

  always @(i) x = i;
  always @(posedge clk) x[j] <= c;
  always @(k2 or b) y[k2] = b;
  always @(posedge clk) y <= v;

  initial begin
    for (int k = 0; k < 7; ++k) begin
      logic [6:0] e;
      j = k;
      c = ~k[0];
      v = 7'(k * 9 + 1);
      #STEP;
      i = 7'(k * 3 + 2);
      k2 = k;
      b = 1;
      #STEP;
      `checkh(x, 7'(k * 3 + 2));
      `checkh(y[k], 1'b1);
      clk = 1;  // Nonblocking updates, after the blocking writes in the same time step
      i = 7'(k * 5 + 64);
      b = 0;
      #STEP;
      e = 7'(k * 5 + 64);
      e[k] = ~k[0];
      `checkh(x, e);
      `checkh(y, 7'(k * 9 + 1));
      clk = 0;
      checks += 4;
    end
    `checkd(checks, 28);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
