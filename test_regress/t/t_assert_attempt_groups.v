// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Pass, fail and cover counts of properties whose attempts have several threads at a time,
// against a model of each attempt. An attempt starts on every tick (IEEE 1800-2023 16.14.6).
// An implication attempt fails once if the consequent fails for some match of the
// antecedent, and passes once when no more matches can come and each consequent matched
// (IEEE 1800-2023 16.12.7). A cover counts the attempts passing nonvacuously, and runs its
// pass statement on each attempt passing, as the pass action of an assertion runs (16.14.3).

module t;
  logic clk = 0;
  always #5 clk = ~clk;

  int cyc = 0;
  logic a = 0, b = 0, c = 0, d = 0, w = 0, x = 0, y = 0, z = 0, q = 0, r = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    a <= cyc % 4 == 1;
    b <= cyc % 3 != 0;
    c <= cyc % 5 != 2;
    d <= cyc % 7 < 4;
    w <= ((cyc * 31 + 2) % 9) < 2;
    x <= ((cyc * 23 + 1) % 6) < 2;
    y <= ((cyc * 19 + 4) % 7) < 3;
    z <= ((cyc * 43 + 6) % 5) < 4;
    q <= ((cyc * 47 + 9) % 8) < 6;
    r <= cyc % 23 == 7 || cyc % 31 == 12;
  end

  // Antecedents of several matches, then a later step
  int p_goto_range = 0, f_goto_range = 0;
  assert property (@(posedge clk) a [-> 1:2] ##2 b |-> c) p_goto_range++;
  else f_goto_range++;
  int p_noncons = 0, f_noncons = 0;
  assert property (@(posedge clk) a [= 2] ##1 b |-> c) p_noncons++;
  else f_noncons++;
  int p_goto = 0, f_goto = 0;
  assert property (@(posedge clk) a [-> 2] ##1 b |-> c) p_goto++;
  else f_goto++;
  // Without a pass action, each failing attempt still fails once
  int f_goto_fail_only = 0, f_goto_cons_fail_only = 0;
  assert property (@(posedge clk) a [-> 2] ##1 b |-> c)
  else f_goto_fail_only++;
  assert property (@(posedge clk) a [-> 2] |-> b ##1 c)
  else f_goto_cons_fail_only++;
  int p_goto_end = 0, f_goto_end = 0;
  assert property (@(posedge clk) a [-> 1:2] |-> c) p_goto_end++;
  else f_goto_end++;
  int p_nonoverlap = 0, f_nonoverlap = 0;
  assert property (@(posedge clk) a [-> 1:2] ##2 b |=> c) p_nonoverlap++;
  else f_nonoverlap++;
  int p_disable = 0, f_disable = 0;
  assert property (@(posedge clk) disable iff (r) a [-> 1:2] ##2 b |-> c) p_disable++;
  else f_disable++;

  // Consequents of a later step after a nonconsecutive repetition
  int p_cons_range = 0, f_cons_range = 0;
  assert property (@(posedge clk) a |-> b [= 2:3] ##1 c) p_cons_range++;
  else f_cons_range++;
  int p_cons_fused = 0, f_cons_fused = 0;
  assert property (@(posedge clk) a |-> b [= 2] ##0 c) p_cons_fused++;
  else f_cons_fused++;
  int p_cons_zero = 0, f_cons_zero = 0;
  assert property (@(posedge clk) a |-> b [= 0:1] ##0 !c) p_cons_zero++;
  else f_cons_zero++;
  int p_seq = 0, f_seq = 0;
  assert property (@(posedge clk) b [= 2] ##1 c) p_seq++;
  else f_seq++;

  // An intersect with an operand of no length bound
  property p_intersect;
    logic s;
    (x, s = 0) ##1 ((y) [-> 1] intersect ((z) [* 1:$] or (w) [-> 1])) |-> q;
  endproperty
  int p_isect = 0, f_isect = 0;
  assert property (@(posedge clk) p_intersect) p_isect++;
  else f_isect++;

  // Consequents of several threads after a goto repetition
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;
  logic ca = 0, cb = 0, cc = 0;
  always @(posedge clk) begin
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    ca <= crc[0];
    cb <= crc[4];
    cc <= crc[8];
  end
  int p_goto_delay = 0, f_goto_delay = 0, f_goto_delay_only = 0, c_goto_delay = 0;
  assert property (@(posedge clk) ca |-> cb [-> 2] ##[0:1] cc) p_goto_delay++;
  else f_goto_delay++;
  assert property (@(posedge clk) ca |-> cb [-> 2] ##[0:1] cc)
  else f_goto_delay_only++;
  cover property (@(posedge clk) ca |-> cb [-> 2] ##[0:1] cc) c_goto_delay++;
  int p_goto_nonover = 0, f_goto_nonover = 0, f_goto_nonover_only = 0, c_goto_nonover = 0;
  assert property (@(posedge clk) ca |=> cb [-> 1] ##[1:2] cc) p_goto_nonover++;
  else f_goto_nonover++;
  assert property (@(posedge clk) ca |=> cb [-> 1] ##[1:2] cc)
  else f_goto_nonover_only++;
  cover property (@(posedge clk) ca |=> cb [-> 1] ##[1:2] cc) c_goto_nonover++;

  // An even number of 'not's cancel
  int p_not_not = 0, f_not_not = 0, f_not_not_fail_only = 0, c_not_not = 0;
  assert property (@(posedge clk) a [-> 2] |=> not not (b ##1 c)) p_not_not++;
  else f_not_not++;
  assert property (@(posedge clk) a [-> 2] |=> not not (b ##1 c))
  else f_not_not_fail_only++;
  cover property (@(posedge clk) a [-> 2] |=> not not (b ##1 c)) c_not_not++;
  // An empty match of the antecedent of |=> starts the consequent on the first tick of the
  // attempt (IEEE 1800-2023 16.12.7)
  int p_empty_ante = 0, f_empty_ante = 0, c_empty_ante = 0;
  assert property (@(posedge clk) (a [* 0:1] or b [-> 1]) |=> c) p_empty_ante++;
  else f_empty_ante++;
  cover property (@(posedge clk) (a [* 0:1] or b [-> 1]) |=> c) c_empty_ante++;
  int c_goto_range = 0, c_noncons = 0, c_cons_fused = 0, c_seq = 0, c_isect = 0;
  cover property (@(posedge clk) a [-> 1:2] ##2 b |-> c) c_goto_range++;
  cover property (@(posedge clk) a [= 2] ##1 b |-> c) c_noncons++;
  cover property (@(posedge clk) a |-> b [= 2] ##0 c) c_cons_fused++;
  cover property (@(posedge clk) b [= 2] ##1 c) c_seq++;
  cover property (@(posedge clk) p_intersect) c_isect++;

  always @(posedge clk) begin
    if (cyc == 80) begin
      `checkd(p_goto_range, 48);
      `checkd(f_goto_range, 23);
      `checkd(p_noncons, 32);
      `checkd(f_noncons, 39);
      `checkd(p_goto, 67);
      `checkd(f_goto, 8);
      `checkd(f_goto_fail_only, 8);
      `checkd(f_goto_cons_fail_only, 32);
      `checkd(p_goto_end, 47);
      `checkd(f_goto_end, 32);
      `checkd(p_nonoverlap, 47);
      `checkd(f_nonoverlap, 24);
      `checkd(p_disable, 16);
      `checkd(f_disable, 10);
      `checkd(p_cons_range, 79);
      `checkd(f_cons_range, 0);
      `checkd(p_cons_fused, 77);
      `checkd(f_cons_fused, 2);
      `checkd(p_cons_zero, 66);
      `checkd(f_cons_zero, 14);
      `checkd(p_seq, 73);
      `checkd(f_seq, 5);
      `checkd(p_isect, 72);
      `checkd(f_isect, 7);
      `checkd(p_goto_delay, 69);
      `checkd(f_goto_delay, 10);
      `checkd(f_goto_delay_only, 10);
      `checkd(c_goto_delay, p_goto_delay);
      `checkd(p_goto_nonover, 70);
      `checkd(f_goto_nonover, 9);
      `checkd(f_goto_nonover_only, 9);
      `checkd(c_goto_nonover, p_goto_nonover);
      `checkd(c_goto_range, 48);
      `checkd(c_noncons, 32);
      `checkd(c_cons_fused, p_cons_fused);
      `checkd(c_seq, 73);
      `checkd(c_isect, p_isect);
      `checkd(p_empty_ante, 44);
      `checkd(f_empty_ante, 35);
      `checkd(c_empty_ante, p_empty_ante);
      `checkd(p_not_not, 40);
      `checkd(f_not_not, 35);
      `checkd(f_not_not_fail_only, 35);
      `checkd(c_not_not, 40);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
