// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A reject_on in the consequent of an implication, also through implications of booleans, and
// one over an implication into an implication, of a wait of no length bound: the reject starts
// with its operand at each match of the antecedent and fails it on a tick its condition holds,
// also where it would match, or where an implication under it starts vacuously (IEEE 1800-2023
// 16.12.7, 16.12.14); each attempt passes or fails once (16.14.1), the pass statement of a cover
// runs as the pass action and its coverage counts the nonvacuous successes (16.14.3, 16.14.8;
// see the .py). The counts are those of a per-attempt reference; with VACUOUS_OFF, under
// $assertvacuousoff, the passes are the nonvacuous ones.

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
  localparam int N = 7;
  int ap[N], af[N], cp[N];
  // An assertion, a cover with a pass statement and one without of each property
`define ROW(k, name, prop) \
  assert property (@(posedge clk) disable iff (cyc > END) prop) ap[k]++; else af[k]++; \
  name: cover property (@(posedge clk) disable iff (cyc > END) prop) cp[k]++; \
  name``_q: cover property (@(posedge clk) disable iff (cyc > END) prop);
  `ROW(0, c_cimpl, a |-> reject_on (f) (c |-> d [-> 2]))
  `ROW(1, c_cat, a ##1 b |-> reject_on (f) (d [-> 2]))
  `ROW(2, c_range, a ##[1:2] b |-> reject_on (f) (d [-> 2]))
  `ROW(3, c_rangeimpl, a ##[1:2] b |-> reject_on (f) (c |-> d [-> 2]))
  `ROW(4, c_goto, a |-> reject_on (f) (d [-> 2]))
  `ROW(5, c_seq, a ##[1:2] b |-> reject_on (f) (c ##1 d))
  `ROW(6, c_outer, reject_on (f) (a ##[1:2] b |-> c |-> d [-> 1]))
`undef ROW
  // Of the attempts started by END: passes, failures and nonvacuous passes
  int expPasses[N] = '{185, 199, 174, 188, 157, 127, 174};
  int expFails[N] = '{66, 52, 77, 63, 94, 124, 77};
  int expNonvacuous[N] = '{72, 42, 62, 48, 90, 15, 57};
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
    $display("COVEXP c_cimpl %0d", expNonvacuous[0]);
    $display("COVEXP c_cat %0d", expNonvacuous[1]);
    $display("COVEXP c_range %0d", expNonvacuous[2]);
    $display("COVEXP c_rangeimpl %0d", expNonvacuous[3]);
    $display("COVEXP c_goto %0d", expNonvacuous[4]);
    $display("COVEXP c_seq %0d", expNonvacuous[5]);
    $display("COVEXP c_outer %0d", expNonvacuous[6]);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
