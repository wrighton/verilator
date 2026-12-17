// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The updates of nonblocking assignments with an intra-assignment delay an
// assertion action executes are Re-NBAs (IEEE 1800-2023 4.4.2.8), made also in
// a design without programs, as are the later ones of its actions

module t;
  logic clk = 1'b0;
  int q = 0;
  int k = 0;
  int v = 0;
  int z = 0;
  int w = 0;
  int r = 0;
  int n = 0;
  int y = 0;

  initial repeat (30) #1 clk = ~clk;

  assert property (@(posedge clk) 1) begin
    if ($time == 1) q <= #2 1;
    if ($time == 11) k <= 1;
    if ($time == 11) v <= #2 int'($time);
    if ($time == 1) z <= #0 1;
    if ($time == 3) w <= #2 7;
    // Due in a time slot no reactive logic runs in
    if ($time == 1) y <= #3 1;
    n <= #1 n + 1;
  end
  always @(posedge clk) if ($time == 5) r <= 1;

  initial begin
    #4;
    `checkd(q, 1);
    `checkd(z, 1);
    #1;
    `checkd(y, 1);
    #2;
    `checkd(w, 7);
    `checkd(r, 1);
    #8;
    `checkd(k, 1);
    `checkd(v, 11);
    `checkd(n, 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
