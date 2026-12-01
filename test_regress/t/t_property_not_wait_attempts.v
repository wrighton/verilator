// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A negation of a sequence of a wait of no length bound, as of a goto or nonconsecutive
// repetition or a delay or repetition of no upper bound: an attempt fails at the first match of
// its operand and succeeds as it can no longer match (IEEE 1800-2023 16.12.3), each attempt
// once, also of several attempts failing on one tick; the pass statement of a cover runs once for
// each attempt succeeding, and its coverage counts the nonvacuous successes (16.14.3, 16.14.8;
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
  wire e = crc[16] & crc[19];
  wire r = crc[22] & crc[23];
  localparam int END = 250;
  localparam int N = 17;
  int ap[N], af[N], cp[N];
  // An assertion, a cover with a pass statement and one without of each property
`define ROW(k, name, prop) \
  assert property (@(posedge clk) disable iff (cyc > END) prop) ap[k]++; else af[k]++; \
  name: cover property (@(posedge clk) disable iff (cyc > END) prop) cp[k]++; \
  name``_q: cover property (@(posedge clk) disable iff (cyc > END) prop);
  `ROW(0, g_goto2, not (b [-> 2]))
  `ROW(1, g_goto1, not (b [-> 1]))
  `ROW(2, g_goto12, not (b [-> 1:2]))
  `ROW(3, g_rep, not (b [* 2:$]))
  `ROW(4, g_cat, not (a ##[1:$] b))
  `ROW(5, g_impl, a |-> not (b [-> 2]))
  `ROW(6, g_seqg, not (a ##1 b [-> 2]))
  `ROW(7, u_nc, not (a [= 2] ##1 b))
  `ROW(8, u_nc0, not (b [= 0:2] ##0 c))
  `ROW(9, u_gr, not (b [-> 1:2] ##1 a))
  `ROW(10, u_or1, not ((a ##1 b) or (a ##[2:$] c)))
  `ROW(11, u_or2, not (((a ##1 b) or c) ##[1:$] a))
  `ROW(12, g_nc1, not (b [= 1]))
  `ROW(13, g_ncr, not (a ##1 b [= 1:2]))
  `ROW(14, g_un2, not (a ##[2:$] b ##1 c))
  `ROW(15, g_rep2, not (a ##1 b [+]))
  `ROW(16, u_or5, not ((##1 a) or (##2 b) or (##3 c) or (##4 a) or (##[5:$] b)))
`undef ROW
  // Attempts pending at the end of simulation, of operands no attempt matches, do not fail
  // there, the default fail action reporting it otherwise
  wire never = cyc < 0;
  assert property (@(posedge clk) not (a ##[1:$] never));
  assert property (@(posedge clk) not (never [-> 2]));
  // Of the attempts started by END: passes, failures and nonvacuous passes
  int expPasses[N] = '{0, 0, 0, 188, 67, 67, 67, 114, 16, 31, 67, 36, 0, 67, 67, 157, 0};
  int expFails[N] = '{
      250, 251, 251, 62, 184, 184, 184, 132, 235, 218, 184, 210, 251, 184, 184, 94, 249
  };
  int expNonvacuous[N] = '{0, 0, 0, 188, 67, 0, 67, 114, 16, 31, 67, 36, 0, 67, 67, 157, 0};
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
