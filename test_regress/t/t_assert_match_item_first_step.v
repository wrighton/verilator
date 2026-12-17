// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A match item of the first step of an attempt runs once for the attempt (IEEE 1800-2023 16.10),
// also when the step is checked more than once, e.g. to advance and to reject, as does one of the
// first step of a consequent, also starting on a later tick, for an attempt whose antecedent
// matches and is not disabled then. A match item does not change the matching, so each property
// passes and fails as its twin without it.

/* verilator lint_off SIDEEFFECT */
/* verilator lint_off IGNOREDRETURN */
module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[1] | crc[9];
  wire b = crc[3] | crc[7];
  wire c = crc[11];
  wire en = crc[11] | crc[5];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  int calls[17];
  int passes[5];
  int fails[5];
  int twin_passes[5];
  int passes_later = 0;
  int passes_next = 0;
  int fails_next = 0;
  int cover_hits = 0;
  int fails_later = 0;
  int twin_fails[5];
  int attempts = 0;
  int attempts_b = 0;
  int attempts_en = 0;
  int attempts_ena = 0;
  int attempts_a = 0;
  int attempts_bc = 0;
  int attempts_pb = 0;
  int attempts_pbc = 0;
  int attempts_pab = 0;
  bit pb = 0;
  bit pa = 0;
  function automatic bit fin(int k);
    ++calls[k];
    return 1;
  endfunction
  sequence s_first(int k);
    (1, fin(k)) ##1 b;
  endsequence
  int calls_or = 0;
  function automatic bit fin_or();
    ++calls_or;
    return 1;
  endfunction
  sequence s_or;
    (1, fin_or()) ##1 b;
  endsequence
  wire x = crc[13] | crc[2];
  int calls_thru = 0;
  int attempts_thru = 0;
  function automatic bit fin_thru();
    ++calls_thru;
    return 1;
  endfunction
  always @(posedge clk) if (!(cyc > 200) && b && x && a && c) ++attempts_thru;
  always @(posedge clk) begin
    if (!(cyc > 200)) begin
      ++attempts;
      if (b) ++attempts_b;
      if (en) ++attempts_en;
      if (en && a) ++attempts_ena;
      if (a) ++attempts_a;
      if (b && c) ++attempts_bc;
      if (pb) ++attempts_pb;
      if (pb && c) ++attempts_pbc;
      if (pa && b) ++attempts_pab;
    end
    pb <= b;
    pa <= a;
  end

  assert property (@(posedge clk) disable iff (cyc > 200) s_first(0))
  else;
  assert property (@(posedge clk) disable iff (cyc > 200) s_first(1)) ++passes[0];
  else;
  assert property (@(posedge clk) disable iff (cyc > 200) s_first(2))
  else ++fails[0];
  // Only an attempt whose first step matches reaches the match item
  assert property (@(posedge clk) disable iff (cyc > 200) (b, fin(3)) ##1 1)
  else;
  assert property (@(posedge clk) disable iff (cyc > 200 || !en) (1, fin(4)) ##[1:2] b)
    ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk iff en) disable iff (cyc > 200) (a, fin(5)) ##1 b) ++passes[2];
  else ++fails[2];

  assert property (@(posedge clk) disable iff (cyc > 200) b |-> (1, fin(6)) ##1 c)
  else;
  assert property (@(posedge clk) disable iff (cyc > 200) b |-> (c, fin(7)) ##1 1)
  else;
  assert property (@(posedge clk) disable iff (cyc > 200) a |-> (1, fin(8)) ##1 b) ++passes[3];
  else ++fails[3];
  assert property (@(posedge clk) disable iff (cyc > 200) b |=> (1, fin(9)) ##1 c)
  else;
  assert property (@(posedge clk) disable iff (cyc > 200) b ##1 c |-> (1, fin(10)) ##1 1)
  else;
  assert property (@(posedge clk) disable iff (cyc > 200) b |=> (1, fin(11)) ##1 a) ++passes[4];
  else ++fails[4];
  // Of a later step, and of a conditioned first step, only where its condition holds
  assert property (@(posedge clk) disable iff (cyc > 200) a ##1 (b, fin(12)))
  else;
  assert property (@(posedge clk) disable iff (cyc > 200) a ##1 (b, fin(13))) ++passes_later;
  else ++fails_later;
  assert property (@(posedge clk) disable iff (cyc > 200) (a, fin(14)) ##1 b)
  else;
  cover property (@(posedge clk) disable iff (cyc > 200) a ##1 (b, fin(15))) ++cover_hits;
  assert property (@(posedge clk) disable iff (cyc > 200) a |=> (b, fin(16))) ++passes_next;
  else ++fails_next;
  // Each operand runs its match item, also when both are of one sequence
  assert property (@(posedge clk) disable iff (cyc > 200) s_or or s_or)
  else;
  // Inside a throughout, only on a tick its condition holds (IEEE 1800-2023 16.9.9)
  assert property (@(posedge clk) disable iff (cyc > 200)
    b |-> (x throughout (a ##0 (c, fin_thru()) ##1 1)))
  else;

  // The twins without the match items
  assert property (@(posedge clk) disable iff (cyc > 200) 1 ##1 b) ++twin_passes[0];
  else ++twin_fails[0];
  assert property (@(posedge clk) disable iff (cyc > 200 || !en) 1 ##[1:2] b) ++twin_passes[1];
  else ++twin_fails[1];
  assert property (@(posedge clk iff en) disable iff (cyc > 200) a ##1 b) ++twin_passes[2];
  else ++twin_fails[2];
  assert property (@(posedge clk) disable iff (cyc > 200) a |-> 1 ##1 b) ++twin_passes[3];
  else ++twin_fails[3];
  assert property (@(posedge clk) disable iff (cyc > 200) b |=> 1 ##1 a) ++twin_passes[4];
  else ++twin_fails[4];

  initial begin
    repeat (203) @(negedge clk);
    `checkd(attempts, 201);
    `checkd(calls[0], attempts);
    `checkd(calls[1], attempts);
    `checkd(calls[2], attempts);
    `checkd(calls[3], attempts_b);
    `checkd(calls[4], attempts_en);
    `checkd(calls[5], attempts_ena);
    `checkd(calls[6], attempts_b);
    `checkd(calls[7], attempts_bc);
    `checkd(calls[8], attempts_a);
    `checkd(calls[9], attempts_pb);
    `checkd(calls[10], attempts_pbc);
    `checkd(calls[11], attempts_pb);
    `checkd(calls[12], attempts_pab);
    `checkd(calls[13], attempts_pab);
    `checkd(passes_later, attempts_pab);
    `checkd(calls[14], attempts_a);
    `checkd(calls[15], attempts_pab);
    `checkd(cover_hits, attempts_pab);
    `checkd(calls[16], attempts_pab);
    `checkd(calls_or, 2 * attempts);
    `checkd(calls_thru, attempts_thru);
    for (int i = 0; i < 5; ++i) begin
      `checkd(passes[i], twin_passes[i]);
      `checkd(fails[i], twin_fails[i]);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
