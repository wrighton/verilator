// DESCRIPTION: Verilator: cover property pass statements on vacuous successes of attempts
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// As t_cover_property_vacuous, for properties whose attempts are told apart: of antecedents or
// consequents of several matches, and of property operators over implications. The pass
// statement of a cover runs on each successful attempt, a vacuous one too, as the pass action of
// an assertion of the same property does (IEEE 1800-2023 16.14.3, 16.14.8, 20.11).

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
  wire c = crc[8] & crc[9];
  wire d = crc[12] | crc[14];
  wire e = crc[16] ^ crc[19];
  wire r = crc[22] & crc[23] & crc[24];

  localparam int N = 18;
  int cpass[N];
  int apass[N];
  // A cover and an assertion of each property
`define PAIR(k, name, prop) \
  name: cover property (@(posedge clk) prop) cpass[k]++; \
  assert property (@(posedge clk) prop) apass[k]++; else ;
  `PAIR(0, c_or, (a |=> b) or (c |-> b))
  `PAIR(1, c_rep, a [* 1:3] |-> e)
  `PAIR(2, c_wait, (a ##[1:3] b) |-> c)
  `PAIR(3, c_star, (a ##[*] e) |-> !a)
  `PAIR(4, c_goto, (e [-> 1:2] ##1 !a) |-> a)
  `PAIR(5, c_gotoc, d |-> (b [-> 2] ##1 c))
  `PAIR(6, c_and, (a |-> b) and (c |=> d))
  `PAIR(7, c_nested, a |-> (b |=> c [* 1:2]))
  `PAIR(8, c_rej, reject_on (r) (d |=> ##[1:2] e))
  `PAIR(9, c_orrep, d |-> ((e or c) ##[1:2] b [* 1:2]))
  // Consequents of several matches, which attempt groups lower
  `PAIR(10, c_range, e |=> (c ##[2:3] a))
  `PAIR(11, c_unb, (e && a) |-> (b ##[0:$] a))
  `PAIR(12, c_reprange, e |-> a [* 1:1])
  `PAIR(13, c_lead, b |-> ##[0:1] b)
  `PAIR(14, c_leadn, b |=> ##[1:3] c)
  `PAIR(15, c_leadunb, b |=> ##[0:$] (a ##1 e))
  `PAIR(16, c_seqand, d |=> (e and a))
  `PAIR(17, c_orseq, d |-> ((e or c) ##[1:2] b))
`undef PAIR

  initial begin
    // The pass statements of vacuous successes run, then not, then again
    repeat (100) @(negedge clk);
    $assertvacuousoff;
    repeat (100) @(negedge clk);
    $assertpasson;
    repeat (100) @(negedge clk);
    for (int k = 0; k < N; ++k) begin
      if (cpass[k] !== apass[k]) $write("cover %0d passes %0d, assert %0d\n", k, cpass[k],
                                        apass[k]);
    end
    for (int k = 0; k < N; ++k) `checkd(cpass[k], apass[k]);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
