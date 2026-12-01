// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Aborts in the consequent of an implication, nested, or over a |=> implication into a further
// implication, of a wait of no length bound: each abort starts with its operand at each match of
// the antecedent and ends it on a tick its condition holds, from that start, the outer one on a
// tick both hold, also where an implication under it starts vacuously (IEEE 1800-2023 16.12.7,
// 16.12.14); each attempt passes or fails once (16.14.1), the pass statement of a cover runs as
// the pass action and its coverage counts the nonvacuous successes (16.14.3, 16.14.8; see the
// .py). The counts are those of a per-attempt reference; with VACUOUS_OFF, under
// $assertvacuousoff, the passes are the nonvacuous ones.

/* verilator lint_off ASYNCABORT */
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
  wire r = crc[22] & crc[23] & crc[25];
  wire r2 = crc[28] & crc[30] & crc[31];
  localparam int END = 250;
  localparam int N = 13;
  int ap[N], af[N], cp[N];
  // An assertion, a cover with a pass statement and one without of each property
`define ROW(k, name, prop) \
  assert property (@(posedge clk) disable iff (cyc > END) prop) ap[k]++; else af[k]++; \
  name: cover property (@(posedge clk) disable iff (cyc > END) prop) cp[k]++; \
  name``_q: cover property (@(posedge clk) disable iff (cyc > END) prop);
  `ROW(0, n_acc, a |-> accept_on (r2) (c |=> (d |-> d [-> 2])))
  `ROW(1, n_rej, a [-> 1] ##1 b |-> reject_on (r) (a |-> (c |=> (d |-> b ##[1:$] c))))
  `ROW(2, n_outer, accept_on (r2) (b [-> 2] |=> reject_on (r) (b |=> (d |=> (d |-> c ##[2:$] d)))))
  `ROW(3, n_sync, a ##[1:2] b |=> sync_accept_on (r2) (a |=> (b |-> c ##[2:$] d)))
  `ROW(4, n_rej2, a |-> reject_on (r2) (c |=> (d |=> c ##[2:$] d)))
  `ROW(5, n_chain, a |=> reject_on (r) (a |=> (a |=> (b |=> d [-> 2]))))
  `ROW(6, n_same, a [-> 1] ##1 b |-> accept_on (r) (d |-> (d |=> (b |-> c [-> 1] ##[1:2] d))))
  `ROW(7, n_last, a [-> 1] ##1 b |-> reject_on (r2) (c |=> (a |=> d)))
  `ROW(8, n_both, reject_on (r2) (a ##[1:2] b |-> accept_on (r2) (d |=> (c |-> b [*2:$]))))
  `ROW(9, n_noncons, a ##[1:$] b |=> accept_on (r) (a |=> (d |=> d [= 1:2])))
  `ROW(10, x_accrej, a |-> accept_on (r) (reject_on (r2) (d [-> 2])))
  `ROW(11, x_rejacc, a |-> reject_on (r2) (accept_on (r) (d [-> 2])))
  `ROW(12, x_accacc, a |-> accept_on (r) (accept_on (r2) (d [-> 2])))
`undef ROW
  // Of the attempts started by END: passes, failures and nonvacuous passes
  int expPasses[N] = '{251, 212, 213, 243, 212, 182, 242, 183, 178, 67, 201, 194, 251};
  int expFails[N] = '{0, 35, 35, 8, 39, 69, 5, 64, 73, 0, 50, 57, 0};
  int expNonvacuous[N] = '{19, 4, 0, 29, 13, 22, 3, 11, 4, 0, 53, 53, 53};
`ifdef VACUOUS_OFF
  initial $assertvacuousoff;
`endif
  initial begin
    repeat (END + 10) @(negedge clk);
    for (int k = 0; k < N; ++k) begin
`ifdef VACUOUS_OFF
      `checkd(ap[k], expNonvacuous[k]);
`else
      `checkd(ap[k], expPasses[k]);
`endif
      `checkd(af[k], expFails[k]);
      `checkd(cp[k], ap[k]);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
