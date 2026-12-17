// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A cover sequence counts each match of each attempt (IEEE 1800-2023 16.14.3), also of a
// consecutive repetition of no upper bound, also in an 'or', after a goto repetition or in an
// intersect, whose attempts in its state match together: its
// pass statement runs once for each, and its coverage, with a pass statement or not, counts each
// (see the .py, which pins the same counts). The counts are those of a per-attempt reference.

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
  wire b = crc[4] | crc[6];
  wire c = crc[8] & crc[9];
  localparam int END = 200;
  localparam int N = 8;
  int cp[N];
  // A cover sequence with a pass statement and one without of each sequence
`define ROW(k, name, seq) \
  name: cover sequence (@(posedge clk) disable iff (cyc > END) seq) cp[k]++; \
  name``_q: cover sequence (@(posedge clk) disable iff (cyc > END) seq);
  `ROW(0, s_plus, b [+] ##1 c)
  `ROW(1, s_cat, a ##1 b [* 1:$] ##1 c)
  `ROW(2, s_min2, b [* 2:$])
  `ROW(3, s_tail, a ##1 b [+])
  // Also of an 'or', a goto repetition and an intersect with such a repetition
  `ROW(4, s_or, (b [+] ##1 c) or (a ##1 c))
  `ROW(5, s_orgoto, (b [+] ##1 c) or (b [-> 1:2]))
  `ROW(6, s_goto, b [-> 2] ##1 b [+])
  `ROW(7, s_isect, (b [+] ##1 c) intersect (a ##[1:3] c))
`undef ROW
  // Matches of the attempts started by END, ending by END
  int expMatches[N] = '{466, 413, 904, 916, 471, 834, 1132, 98};
  initial begin
    repeat (END + 10) @(negedge clk);
    for (int k = 0; k < N; ++k) `checkd(cp[k], expMatches[k]);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
