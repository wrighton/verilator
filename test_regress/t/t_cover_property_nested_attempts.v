// DESCRIPTION: Verilator: cover property coverage of nested implications per attempt
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A cover of an implication in the consequent of an implication of an antecedent of several
// matches covers the attempts succeeding nonvacuously (IEEE 1800-2023 16.14.3), those whose
// inner implication is nonvacuous too (16.14.8 h): the pass actions of assertions of the same
// properties under $assertvacuousoff (see the .py). Its pass statement runs on every success.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  wire a = crc[0] | crc[1];
  wire b = crc[4] ^ crc[6];
  wire c = crc[8] | crc[9];
  wire d = crc[12] & crc[13];
  wire e = crc[16] ^ crc[19];
  wire f = crc[20] | crc[21];

  localparam int N = 3;
  int cpass[N];
  int apass[N];
  int nonvac[N];
  // A count-only cover, a cover with a pass statement, an assertion, and an assertion under
  // $assertvacuousoff of each property
`define ROW(k, name, prop) \
  name: cover property (@(posedge clk) prop); \
  cover property (@(posedge clk) prop) cpass[k]++; \
  assert property (@(posedge clk) prop) apass[k]++; else ; \
  nv_``name: assert property (@(posedge clk) prop) nonvac[k]++; else ;
  `ROW(0, c_nest0, d ##[1:2] b |=> (!d ##[1:2] a |=> (!d) [* 2]))
  `ROW(1, c_nest1, b ##[1:2] b |-> (b ##1 f |-> ##[0:2] c))
  `ROW(2, c_nest2, e ##[1:2] c |-> (!b |=> (b) [* 2]))
`undef ROW

  initial begin
    $assertvacuousoff(0, nv_c_nest0, nv_c_nest1, nv_c_nest2);
    repeat (300) @(negedge clk);
    for (int k = 0; k < N; ++k) `checkd(cpass[k], apass[k]);
    $display("COVEXP c_nest0 %0d", nonvac[0]);
    $display("COVEXP c_nest1 %0d", nonvac[1]);
    $display("COVEXP c_nest2 %0d", nonvac[2]);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
