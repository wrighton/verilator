// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A cover property of a negation of a multi-cycle sequence: an attempt succeeds as its operand can
// no longer match, also of several attempts on one tick, and fails at its first match (IEEE
// 1800-2023 16.12.3); the pass statement of a cover runs once for each attempt succeeding, as
// the pass action of an assertion does, and its coverage counts the nonvacuous successes
// (16.14.3, 16.14.8; see the .py). The counts are those of a per-attempt reference; with
// VACUOUS_OFF, under $assertvacuousoff, the passes are the nonvacuous ones.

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
  wire e = crc[16] & crc[19];
  wire r = crc[22] & crc[23];
  localparam int END = 250;
  localparam int N = 7;
  int ap[N], af[N], cp[N];
  // An assertion, a cover with a pass statement and one without of each property
`define ROW(k, name, prop) \
  assert property (@(posedge clk) disable iff (cyc > END) prop) ap[k]++; else af[k]++; \
  name: cover property (@(posedge clk) disable iff (cyc > END) prop) cp[k]++; \
  name``_q: cover property (@(posedge clk) disable iff (cyc > END) prop);
  `ROW(0, n_cat, not (a ##1 b))
  `ROW(1, n_cat2, not (a ##2 b))
  `ROW(2, n_cat3, not (a ##1 b ##1 c))
  `ROW(3, n_rep, not (a [* 2]))
  `ROW(4, n_ante, a |-> not (b ##1 c))
  `ROW(5, n_bool, not a)
  `ROW(6, n_range, not (a ##[1:2] b))
`undef ROW
  // Of the attempts started by END: passes, failures and nonvacuous passes
  int expPasses[N] = '{157, 158, 175, 100, 175, 67, 112};
  int expFails[N] = '{94, 93, 76, 151, 76, 184, 139};
  int expNonvacuous[N] = '{157, 158, 175, 100, 108, 67, 112};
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
