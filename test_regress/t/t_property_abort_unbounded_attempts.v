// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Aborts over a property of a wait of no length bound, a cycle delay, a goto repetition or a
// consecutive repetition, in a sequence, a consequent or an antecedent, also nested: an abort ends
// every attempt in flight once its condition holds, an accept_on as a vacuous success and a
// reject_on as a failure (IEEE 1800-2023 16.12.14, 16.14.8), each attempt passes or fails once
// (16.14.1), the pass statement of a cover runs as the pass action and its coverage counts the
// nonvacuous successes (16.14.3; see the .py). The counts are those of a per-attempt reference;
// with VACUOUS_OFF, under $assertvacuousoff, the passes are the nonvacuous ones.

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
  localparam int N = 12;
  int ap[N], af[N], cp[N];
  // An assertion, a cover with a pass statement and one without of each property
`define ROW(k, name, prop) \
  assert property (@(posedge clk) disable iff (cyc > END) prop) ap[k]++; else af[k]++; \
  name: cover property (@(posedge clk) disable iff (cyc > END) prop) cp[k]++; \
  name``_q: cover property (@(posedge clk) disable iff (cyc > END) prop);
  `ROW(0, u_rej, reject_on (r) (a |-> ##[1:$] b))
  `ROW(1, u_acc, accept_on (r) (a |-> ##[1:$] b))
  `ROW(2, u_rejseq, reject_on (r) (a ##[1:$] b))
  `ROW(3, u_accseq, accept_on (r) (a ##[1:$] b))
  `ROW(4, u_goto, reject_on (r) (a |=> b [-> 2]))
  `ROW(5, u_syncgoto, sync_accept_on (r) (a |-> c [-> 1]))
  `ROW(6, u_syncrej, sync_reject_on (r) (a |-> ##[1:$] d))
  `ROW(7, u_rep, reject_on (r) (a |-> b [* 1:$] ##1 c))
  `ROW(8, u_ante, accept_on (r) (a [+] |-> b))
  `ROW(9, u_nest, reject_on (d) accept_on (r) (a |-> ##[1:$] b))
  `ROW(10, u_cat, accept_on (r) (a |=> ##[1:$] c ##1 d))
  `ROW(11, u_plus, sync_reject_on (r) (b [+]))
`undef ROW
  // Of the attempts started by END: passes, failures and nonvacuous passes
  int expPasses[N] = '{162, 251, 112, 201, 131, 251, 121, 99, 142, 165, 251, 90};
  int expFails[N] = '{89, 0, 139, 50, 120, 0, 130, 152, 109, 86, 0, 161};
  int expNonvacuous[N] = '{112, 112, 112, 112, 81, 127, 71, 49, 15, 62, 39, 90};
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
    $display("COVEXP u_rej %0d", expNonvacuous[0]);
    $display("COVEXP u_acc %0d", expNonvacuous[1]);
    $display("COVEXP u_rejseq %0d", expNonvacuous[2]);
    $display("COVEXP u_accseq %0d", expNonvacuous[3]);
    $display("COVEXP u_goto %0d", expNonvacuous[4]);
    $display("COVEXP u_syncgoto %0d", expNonvacuous[5]);
    $display("COVEXP u_syncrej %0d", expNonvacuous[6]);
    $display("COVEXP u_rep %0d", expNonvacuous[7]);
    $display("COVEXP u_ante %0d", expNonvacuous[8]);
    $display("COVEXP u_nest %0d", expNonvacuous[9]);
    $display("COVEXP u_cat %0d", expNonvacuous[10]);
    $display("COVEXP u_plus %0d", expNonvacuous[11]);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
