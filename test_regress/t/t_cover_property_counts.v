// DESCRIPTION: Verilator: cover property coverage of the attempts of a tick
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An attempt that accept_on or sync_accept_on accepts succeeds vacuously (IEEE 1800-2023
// 16.14.8 ab, ad), so the coverage of a cover does not count it, with a pass statement or not.
// The coverage counts each attempt succeeding, also two of an or or of a property if/else on
// one tick (16.14.3), as an assertion of a property never vacuous passes them.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  wire a = crc[0] | crc[1];
  wire b = crc[4] ^ crc[6];
  wire r = crc[22] & crc[23];

  // With no pass statement
  c_impl: cover property (@(posedge clk) accept_on (r) (a |=> b));
  c_seq: cover property (@(posedge clk) accept_on (r) (a ##1 b));
  c_sync: cover property (@(posedge clk) sync_accept_on (r) (a |=> b));
  // With one, which also runs on the accepted attempts, as the pass action of an assertion
  int cpass = 0, apass = 0;
  c_impl_pass: cover property (@(posedge clk) accept_on (r) (a |=> b)) cpass++;
  assert property (@(posedge clk) accept_on (r) (a |=> b)) apass++;
  else;
  // An or of operands of several ticks, with no pass statement and with one
  int orpass = 0, aorpass = 0;
  c_or: cover property (@(posedge clk) (a ##1 b) or r);
  c_or_pass: cover property (@(posedge clk) (a ##1 b) or r) orpass++;
  assert property (@(posedge clk) (a ##1 b) or r) aorpass++;
  else;
  // A property if/else, also in an 'and'
  int aifpass = 0, aandpass = 0;
  c_if: cover property (@(posedge clk) if (a) 1'b1 ##1 b else 1'b1 ##2 r);
  assert property (@(posedge clk) if (a) 1'b1 ##1 b else 1'b1 ##2 r) aifpass++;
  else;
  c_and: cover property (@(posedge clk) (if (a) 1'b1 ##1 b else 1'b1 ##2 r) and (r ##[1:2] b));
  assert property (@(posedge clk) (if (a) 1'b1 ##1 b else 1'b1 ##2 r) and (r ##[1:2] b))
    aandpass++;
  else;

  // The attempts of a, then b, with r on neither tick, and those of r or of a, then b
  int nonvac = 0, ors = 0;
  bit a1 = 0, r1 = 0;
  always @(posedge clk) begin
    nonvac += int'(a1 && !r1 && !r && b);
    ors += int'(r) + int'(a1 && !r1 && b);
    a1 <= a;
    r1 <= r;
  end

  initial begin
    repeat (200) @(negedge clk);
    `checkd(cpass, apass);
    `checkd(orpass, aorpass);
    $display("COVEXP c_impl %0d", nonvac);
    $display("COVEXP c_seq %0d", nonvac);
    $display("COVEXP c_sync %0d", nonvac);
    $display("COVEXP c_impl_pass %0d", nonvac);
    $display("COVEXP c_or %0d", ors);
    $display("COVEXP c_or_pass %0d", ors);
    `checkd(aorpass, ors);
    $display("COVEXP c_if %0d", aifpass);
    $display("COVEXP c_and %0d", aandpass);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
