// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An empty match of the antecedent of |=> starts the consequent on the first tick of the attempt
// (IEEE 1800-2023 16.12.7), as R |=> P is (R ##1 1) |-> P (F.3.4.3.3) and an empty match of R
// followed by ##1 1 is ##0 1 (16.9.2.1); one of |-> starts none. So such a |=> property fails on
// each tick its consequent alone fails, and on no other, as each attempt starting then fails:
// the counters, of nonblocking updates, count the ticks with a failure.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0];
  wire b = crc[4];
  wire c = crc[9];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  int fail_b = 0;
  assert property (@(posedge clk) b)
  else fail_b <= fail_b + 1;
  int fail_next = 0;
  assert property (@(posedge clk) a[*0:1] |=> b)
  else fail_next <= fail_next + 1;
  int fail_next_or = 0;
  assert property (@(posedge clk) (a[*0:1] or c[->1]) |=> b)
  else fail_next_or <= fail_next_or + 1;
  int fail_next_two = 0;
  assert property (@(posedge clk) a[*0:2] |=> b)
  else fail_next_two <= fail_next_two + 1;
  // With |-> only a match of a fails the attempt
  int fail_now = 0, model_now = 0;
  assert property (@(posedge clk) a[*0:1] |-> b)
  else fail_now <= fail_now + 1;
  always @(posedge clk) if (a && !b) model_now <= model_now + 1;

  initial begin
    repeat (100) @(negedge clk);
    `checkd(fail_b, 49);
    `checkd(fail_next, fail_b);
    `checkd(fail_next_or, fail_b);
    `checkd(fail_next_two, fail_b);
    `checkd(fail_now, model_now);
    `checkd(model_now, 20);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
