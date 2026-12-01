// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An abort over a sequence of several match lengths ends each attempt in flight once its
// condition holds (IEEE 1800-2023 16.12.14), so the attempts matching on one tick pass apart:
// each attempt passes once, at its first match, or fails once (16.14.1), the pass statement of a
// cover runs as the pass action, and its coverage counts it once if nonvacuous (16.14.3, 16.14.8;
// see the .py), an attempt an abort ends being vacuous. Also of a repetition of a multi-cycle
// sequence, and of a negation under or over an abort. The counts are those of a per-attempt
// reference.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  wire a = crc[0] | crc[1];
  wire b = crc[4] ^ crc[6];
  wire c = crc[8] | crc[9];
  wire d = crc[12] & crc[13];
  wire r = crc[22] & crc[23];
  localparam int END = 250;
  localparam int N = 10;
  int ap[N], af[N], cp[N];
  // An assertion, a cover with a pass statement and one without of each property
`define ROW(k, name, prop) \
  assert property (@(posedge clk) disable iff (cyc > END) prop) ap[k]++; else af[k]++; \
  name: cover property (@(posedge clk) disable iff (cyc > END) prop) cp[k]++; \
  name``_q: cover property (@(posedge clk) disable iff (cyc > END) prop);
  `ROW(0, r_seq, reject_on (r) (a ##[1:2] b))
  `ROW(1, r_sync, sync_reject_on (r) (a ##[1:3] b))
  `ROW(2, r_cat, reject_on (r) (a ##1 b ##[1:2] c))
  `ROW(3, r_lead, reject_on (r) (a ##[0:2] b))
  `ROW(4, r_rep, reject_on (r) (a ##1 b [* 1:2]))
  `ROW(5, r_or, sync_reject_on (r) ((a ##1 b) or (c ##2 d)))
  `ROW(6, a_rep, sync_accept_on (r) ((b ##1 c) [* 1:2]))
  `ROW(7, a_not, accept_on (r) not (a ##[1:2] b))
  `ROW(8, r_not, reject_on (r) not (a ##[1:2] b))
  `ROW(9, n_rej, not reject_on (r) (a ##[1:2] b))
`undef ROW
  // Of the attempts started by END: passes, failures and nonvacuous passes
  int expPasses[N] = '{89, 101, 43, 118, 63, 81, 134, 162, 74, 162};
  int expFails[N] = '{162, 150, 208, 133, 188, 168, 116, 89, 177, 89};
  int expCovers[N] = '{89, 101, 43, 118, 63, 81, 58, 74, 74, 74};
  initial begin
    repeat (END + 10) @(negedge clk);
    for (int k = 0; k < N; ++k) begin
      `checkd(ap[k], expPasses[k]);
      `checkd(af[k], expFails[k]);
      `checkd(cp[k], ap[k]);
    end
    $display("COVEXP r_seq %0d", expCovers[0]);
    $display("COVEXP r_sync %0d", expCovers[1]);
    $display("COVEXP r_cat %0d", expCovers[2]);
    $display("COVEXP r_lead %0d", expCovers[3]);
    $display("COVEXP r_rep %0d", expCovers[4]);
    $display("COVEXP r_or %0d", expCovers[5]);
    $display("COVEXP a_rep %0d", expCovers[6]);
    $display("COVEXP a_not %0d", expCovers[7]);
    $display("COVEXP r_not %0d", expCovers[8]);
    $display("COVEXP n_rej %0d", expCovers[9]);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
