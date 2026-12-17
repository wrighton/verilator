// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An accept_on in the consequent of an implication, also through implications of booleans, of
// a wait of no length bound: the accept starts with its operand at each match of the antecedent
// and ends it as a vacuous success on a tick its condition holds, also where it would match
// (IEEE 1800-2023 16.12.7, 16.12.14, 16.14.8); also a reject_on or accept_on over an implication
// whose consequent starts a tick later, `c |=> q`, which the abort covers from the tick of c. Each
// attempt passes or fails once (16.14.1), the pass statement of a cover runs as the pass action
// and its coverage counts the nonvacuous successes (16.14.3; see the .py). The counts are those of
// a per-attempt reference; with VACUOUS_OFF, under $assertvacuousoff, the passes are the
// nonvacuous ones.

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
  wire f = crc[22] & crc[23] & crc[25];
  localparam int END = 250;
  localparam int N = 9;
  int ap[N], af[N], cp[N];
  // An assertion, a cover with a pass statement and one without of each property
`define ROW(k, name, prop) \
  assert property (@(posedge clk) disable iff (cyc > END) prop) ap[k]++; else af[k]++; \
  name: cover property (@(posedge clk) disable iff (cyc > END) prop) cp[k]++; \
  name``_q: cover property (@(posedge clk) disable iff (cyc > END) prop);
  `ROW(0, a_cdel, a |-> accept_on (f) (c |=> ##[1:$] d))
  `ROW(1, a_cgoto, a |-> accept_on (f) (c |-> d [-> 2]))
  `ROW(2, a_range, a ##[1:2] b |-> accept_on (f) (d [-> 2]))
  `ROW(3, a_goto, a |-> accept_on (f) (d [-> 2]))
  `ROW(4, a_rangeimpl, a ##[1:2] b |-> accept_on (f) (c |-> d [-> 2]))
  `ROW(5, r_cdel, a |-> reject_on (f) (c |=> ##[1:$] d))
  `ROW(6, a_outer, a |=> accept_on (f) (c |-> d [-> 2]))
  `ROW(7, a_inner, a |-> (c |=> accept_on (f) (d [-> 2])))
  `ROW(8, r_outer, a |=> reject_on (f) (c |=> d [-> 1]))
`undef ROW
  // Of the attempts started by END: passes, failures and nonvacuous passes
  int expPasses[N] = '{251, 251, 251, 251, 251, 185, 251, 251, 190};
  int expFails[N] = '{0, 0, 0, 0, 0, 66, 0, 0, 61};
  int expNonvacuous[N] = '{72, 72, 64, 90, 49, 72, 73, 71, 82};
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
    $display("COVEXP a_cdel %0d", expNonvacuous[0]);
    $display("COVEXP a_cgoto %0d", expNonvacuous[1]);
    $display("COVEXP a_range %0d", expNonvacuous[2]);
    $display("COVEXP a_goto %0d", expNonvacuous[3]);
    $display("COVEXP a_rangeimpl %0d", expNonvacuous[4]);
    $display("COVEXP r_cdel %0d", expNonvacuous[5]);
    $display("COVEXP a_outer %0d", expNonvacuous[6]);
    $display("COVEXP a_inner %0d", expNonvacuous[7]);
    $display("COVEXP r_outer %0d", expNonvacuous[8]);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
