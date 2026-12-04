// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The antecedent of |=> or #=# may admit only empty matches (IEEE 1800-2023 16.12.22 c)), as
// a[*0]; its empty match starts the consequent on the first tick of the attempt (16.12.7,
// 16.12.9), so the property holds where its consequent does, each attempt nonvacuously
// (16.14.8): a cover counts it, and its pass action runs under $assertvacuousoff.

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

  int pass_b = 0, fail_b = 0;
  assert property (@(posedge clk) b) pass_b++;
  else fail_b++;
  int pass_rep = 0, fail_rep = 0;
  assert property (@(posedge clk) a[*0] |=> b) pass_rep++;
  else fail_rep++;
  int pass_range = 0, fail_range = 0;
  assert property (@(posedge clk) a[*0:0] |=> b) pass_range++;
  else fail_range++;
  int pass_followed = 0, fail_followed = 0;
  assert property (@(posedge clk) a[*0] #=# b) pass_followed++;
  else fail_followed++;
  int cover_rep = 0;
  cover property (@(posedge clk) a[*0] |=> b) cover_rep++;
  int pass_nonvac = 0;
  nonvac: assert property (@(posedge clk) a[*0] |=> b) pass_nonvac++;
  else;
  int pass_seq = 0, fail_seq = 0;
  assert property (@(posedge clk) b ##1 c) pass_seq++;
  else fail_seq++;
  int pass_rep_seq = 0, fail_rep_seq = 0;
  assert property (@(posedge clk) a[*0] |=> (b ##1 c)) pass_rep_seq++;
  else fail_rep_seq++;

  initial begin
    $assertvacuousoff(0, nonvac);
    repeat (100) @(negedge clk);
    `checkd(pass_rep, pass_b);
    `checkd(fail_rep, fail_b);
    `checkd(pass_range, pass_b);
    `checkd(fail_range, fail_b);
    `checkd(pass_followed, pass_b);
    `checkd(fail_followed, fail_b);
    `checkd(cover_rep, pass_b);
    `checkd(pass_nonvac, pass_b);
    `checkd(pass_rep_seq, pass_seq);
    `checkd(fail_rep_seq, fail_seq);
    // The counts on this stimulus
    `checkd(pass_b, 51);
    `checkd(fail_b, 49);
    `checkd(pass_seq, 28);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
