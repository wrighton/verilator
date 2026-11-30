// DESCRIPTION: Verilator: cover property pass statements on vacuous successes
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The pass statement of a cover property runs on each successful attempt, a vacuous one too,
// as the pass action of an assertion of the same property does; the coverage counts only the
// nonvacuous successes. $assertvacuousoff stops the pass statements on vacuous successes until
// $assertpasson, and changes no counter (IEEE 1800-2023 16.14.3, 16.14.8, 20.11).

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

  localparam int N = 16;
  int cpass[N];
  int apass[N];
  // A cover and an assertion of each property
`define PAIR(k, name, prop) \
  name: cover property (@(posedge clk) prop) cpass[k]++; \
  assert property (@(posedge clk) prop) apass[k]++; else ;
  `PAIR(0, c_impl, b |-> a)
  `PAIR(1, c_past, e |-> $past(d))
  `PAIR(2, c_if, if (d) a)
  `PAIR(3, c_and, (a |-> b) and (c |-> d))
  `PAIR(4, c_iff, e |-> (b iff (a |-> c)))
  `PAIR(5, c_or, (a |-> b) or (c |-> d))
  `PAIR(6, c_accept, accept_on (r) (a |-> b))
  `PAIR(7, c_not, a |-> (not d))
  `PAIR(8, c_notimpl, not (c |-> d))
  `PAIR(9, c_fm, a |-> first_match(b))
  `PAIR(10, c_reject, c |-> (reject_on (r) a))
  `PAIR(11, c_saccept, a |-> (sync_accept_on (r) b))
  `PAIR(12, c_sreject, sync_reject_on (r) (d |-> a))
  `PAIR(13, c_sev, e |-> s_eventually c)
  // Never vacuous, as b is not
  `PAIR(14, c_iffnv, b iff (a |-> c))
  `PAIR(15, c_iffnv2, (a |-> c) iff b)
`undef PAIR

  // Nonvacuous successes of c_impl, c_notimpl, c_and and c_iffnv, which the coverage counts
  // (see the .py), and the vacuous ones of c_impl, which run its pass statement
  int nonvac_impl = 0, nonvac_notimpl = 0, nonvac_and = 0, vac_impl = 0, succ_iffnv = 0;
  always @(posedge clk) begin
    nonvac_impl += int'(b && a);
    nonvac_notimpl += int'(c && !d);
    nonvac_and += int'((!a || b) && (!c || d) && (a || c));
    vac_impl += int'(!b);
    succ_iffnv += int'(b == (!a || c));
  end

  int passes0, nonvac0;
  initial begin
    // Pass statements run on vacuous successes by default
    repeat (100) @(negedge clk);
    `checkd(cpass[0], nonvac_impl + vac_impl);
    // Then only on nonvacuous ones
    passes0 = cpass[0];
    nonvac0 = nonvac_impl;
    $assertvacuousoff;
    repeat (100) @(negedge clk);
    `checkd(cpass[0] - passes0, nonvac_impl - nonvac0);
    $assertpasson;
    repeat (100) @(negedge clk);
    for (int k = 0; k < N; ++k) begin
      if (cpass[k] !== apass[k]) $write("cover %0d passes %0d, assert %0d\n", k, cpass[k],
                                        apass[k]);
    end
    for (int k = 0; k < N; ++k) `checkd(cpass[k], apass[k]);
    $display("COVEXP c_impl %0d", nonvac_impl);
    $display("COVEXP c_notimpl %0d", nonvac_notimpl);
    $display("COVEXP c_and %0d", nonvac_and);
    $display("COVEXP c_iffnv %0d", succ_iffnv);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
