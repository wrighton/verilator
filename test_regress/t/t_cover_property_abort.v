// DESCRIPTION: Verilator: cover property coverage of attempts of aborts
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An attempt an accept_on or sync_accept_on accepts succeeds vacuously
// (IEEE 1800-2023 16.12.14, 16.14.8 ab), and one a reject_on or sync_reject_on rejects fails: the
// pass statement of a cover runs as the pass action of an assertion of the same property does, and
// its coverage, with a pass statement or not, counts the nonvacuous successes (16.14.3), also of
// attempts matching on one tick, of nested aborts and of property operators under an abort. With
// VACUOUS_OFF, under $assertvacuousoff, the pass actions count the nonvacuous successes, which the
// coverage counts (see the .py). A cover of a strong sequence covers the attempts matching, as of
// the weak one.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  wire a = crc[0] | crc[1];
  wire b = crc[4] ^ crc[6];
  wire c = crc[8] | crc[9];
  wire d = crc[12] & crc[13];
  wire r = crc[22] & crc[23];

  localparam int N = 18;
  int cpass[N];
  int apass[N];
  // A cover with a pass statement, one without, and an assertion of each property
`define ROW(k, name, prop) \
  name: cover property (@(posedge clk) prop) cpass[k]++; \
  name``_q: cover property (@(posedge clk) prop); \
  assert property (@(posedge clk) prop) apass[k]++; else ;
  `ROW(0, c_impl, accept_on (r) (a |=> b))
  `ROW(1, c_seq, accept_on (r) (a ##1 b))
  `ROW(2, c_implrange, accept_on (r) (a |=> b ##[1:2] c))
  `ROW(3, c_seqrange, accept_on (r) (a ##[1:2] b))
  `ROW(4, c_ante, accept_on (r) ((a ##[1:2] b) |-> c))
  `ROW(5, c_sync, sync_accept_on (r) (a |=> b))
  `ROW(6, c_syncrange, sync_accept_on (r) (a |-> ##[1:2] b))
  `ROW(7, c_rep, accept_on (r) (a [* 1:2] |=> b))
  `ROW(8, c_disable, disable iff (d) accept_on (r) (a |=> b))
  `ROW(9, c_cat, accept_on (r) (a ##1 b ##1 c))
  // Nested aborts, the outermost holding deciding
  `ROW(10, c_nest, accept_on (r) reject_on (d) (a |=> b))
  `ROW(11, c_nestrej, reject_on (d) accept_on (r) (a ##1 b))
  // Rejects of attempts matching on one tick
  `ROW(12, c_rejseq, reject_on (r) (a ##[1:2] b))
  `ROW(13, c_rejrange, reject_on (r) (d |=> ##[1:2] b))
  `ROW(14, c_syncrej, sync_reject_on (r) (a ##[1:3] b))
  // Property operators under an abort
  `ROW(15, c_or, accept_on (r) ((a |=> b) or (c |-> d)))
  `ROW(16, c_notor, accept_on (r) not ((a |=> b) or (c |-> d)))
  `ROW(17, c_notand, reject_on (r) not ((a |=> b) and (c |=> d)))
`undef ROW
  int strongPass = 0, weakPass = 0;
  c_strong: cover property (@(posedge clk) strong (a ##[1:2] b)) strongPass++;
  c_strong_q: cover property (@(posedge clk) strong (a ##[1:2] b));
  c_weak: cover property (@(posedge clk) a ##[1:2] b) weakPass++;

`ifdef VACUOUS_OFF
  initial $assertvacuousoff;
`endif
  initial begin
    repeat (300) @(negedge clk);
    for (int k = 0; k < N; ++k) `checkd(cpass[k], apass[k]);
    `checkd(strongPass, weakPass);
`ifdef VACUOUS_OFF
    $display("COVEXP c_impl %0d", apass[0]);
    $display("COVEXP c_seq %0d", apass[1]);
    $display("COVEXP c_implrange %0d", apass[2]);
    $display("COVEXP c_seqrange %0d", apass[3]);
    $display("COVEXP c_ante %0d", apass[4]);
    $display("COVEXP c_sync %0d", apass[5]);
    $display("COVEXP c_syncrange %0d", apass[6]);
    $display("COVEXP c_rep %0d", apass[7]);
    $display("COVEXP c_disable %0d", apass[8]);
    $display("COVEXP c_cat %0d", apass[9]);
    $display("COVEXP c_nest %0d", apass[10]);
    $display("COVEXP c_nestrej %0d", apass[11]);
    $display("COVEXP c_rejseq %0d", apass[12]);
    $display("COVEXP c_rejrange %0d", apass[13]);
    $display("COVEXP c_syncrej %0d", apass[14]);
    $display("COVEXP c_or %0d", apass[15]);
    $display("COVEXP c_notor %0d", apass[16]);
    $display("COVEXP c_notand %0d", apass[17]);
`endif
    $display("COVEXP c_strong %0d", weakPass);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
