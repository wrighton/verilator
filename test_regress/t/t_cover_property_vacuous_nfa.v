// DESCRIPTION: Verilator: multi-cycle cover property pass statements on vacuous successes
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// As t_cover_property_vacuous, for implications whose consequent takes several ticks: the pass
// statement of a cover runs on each successful attempt, a vacuous one too, as the pass action
// of an assertion of the same property does; the coverage counts only the nonvacuous
// successes (IEEE 1800-2023 16.14.3, 16.14.8, 20.11).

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

  localparam int N = 21;
  int cpass[N];
  int apass[N];
  int x = 0;
  always @(posedge clk) x <= x + int'(a);
  property p_local;
    int v;
    (a, v = x) |=> (x == v + 1);
  endproperty
  // A cover and an assertion of each property
`define PAIR(k, name, prop) \
  name: cover property (@(posedge clk) prop) cpass[k]++; \
  assert property (@(posedge clk) prop) apass[k]++; else ;
  `PAIR(0, c_nimpl, d |=> b)
  `PAIR(1, c_cat1, c |-> (d ##1 c))
  `PAIR(2, c_catk, c |=> (a ##2 a))
  `PAIR(3, c_range, e |=> (c ##[2:3] a))
  `PAIR(4, c_unb, (e && a) |-> (b ##[0:$] a))
  `PAIR(5, c_rep, c |-> c [* 2])
  `PAIR(6, c_reprange, e |-> a [* 1:1])
  `PAIR(7, c_lead, b |-> ##[0:1] b)
  `PAIR(8, c_leadn, b |=> ##[1:3] c)
  `PAIR(9, c_leadunb, b |=> ##[0:$] (a ##1 e))
  `PAIR(10, c_and, d |=> (e and a))
  `PAIR(11, c_or, d |-> ((e or c) ##[1:2] b))
  `PAIR(12, c_thru, d |-> (b throughout c [* 2]))
  `PAIR(13, c_always, a |-> always [0:2] e)
  `PAIR(14, c_disable, disable iff (r) (e |=> d))
  `PAIR(15, c_cat0, d |-> (a ##0 b))
  `PAIR(16, c_local, p_local)
  // Vacuous also where the nested antecedent does not hold
  `PAIR(17, c_nested, a |-> (b |=> (c ##1 d)))
  // Also of a delay as the consequent
  `PAIR(18, c_delay1, a |-> ##1 b)
  `PAIR(19, c_delay3, a |-> ##3 b)
  `PAIR(20, c_next, a |=> b)
`undef PAIR

  // Nonvacuous successes of c_nimpl, which the coverage counts (see the .py), and its vacuous
  // ones, which run its pass statement
  int nonvac_nimpl = 0, vac_nimpl = 0;
  bit d1 = 0;
  always @(posedge clk) begin
    nonvac_nimpl += int'(d1 && b);
    vac_nimpl += int'(!d);
    d1 <= d;
  end
  // And those of the delays, which the coverage counts too
  int nonvac_delay1 = 0, nonvac_delay3 = 0;
  bit [2:0] ahist = 0;
  always @(posedge clk) begin
    nonvac_delay1 += int'(ahist[0] && b);
    nonvac_delay3 += int'(ahist[2] && b);
    ahist <= {ahist[1:0], a};
  end

  int passes0, nonvac0;
  initial begin
    // Pass statements run on vacuous successes by default
    repeat (100) @(negedge clk);
    `checkd(cpass[0], nonvac_nimpl + vac_nimpl);
    // Then only on nonvacuous ones
    passes0 = cpass[0];
    nonvac0 = nonvac_nimpl;
    $assertvacuousoff;
    repeat (100) @(negedge clk);
    `checkd(cpass[0] - passes0, nonvac_nimpl - nonvac0);
    $assertpasson;
    repeat (100) @(negedge clk);
    for (int k = 0; k < N; ++k) begin
      if (cpass[k] !== apass[k]) $write("cover %0d passes %0d, assert %0d\n", k, cpass[k],
                                        apass[k]);
    end
    for (int k = 0; k < N; ++k) `checkd(cpass[k], apass[k]);
    $display("COVEXP c_nimpl %0d", nonvac_nimpl);
    $display("COVEXP c_delay1 %0d", nonvac_delay1);
    $display("COVEXP c_delay3 %0d", nonvac_delay3);
    $display("COVEXP c_next %0d", nonvac_delay1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
