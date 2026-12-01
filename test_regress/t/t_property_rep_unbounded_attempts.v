// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Properties of a consecutive repetition of no length bound, also of a sequence of several ticks,
// in a sequence, a consequent or an antecedent: each attempt passes or fails once, at its first
// match or when no match can come
// (IEEE 1800-2023 16.9.2, 16.12.7, 16.14.1), the pass statement of a cover runs as the pass
// action and its coverage counts the nonvacuous successes (16.14.3; see the .py). The counts
// are those of a per-attempt reference; with VACUOUS_OFF, under $assertvacuousoff, the passes
// are the nonvacuous ones.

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
  localparam int END = 250;
  localparam int N = 16;
  int ap[N], af[N], cp[N];
  // An assertion, a cover with a pass statement and one without of each property
`define ROW(k, name, prop) \
  assert property (@(posedge clk) disable iff (cyc > END) prop) ap[k]++; else af[k]++; \
  name: cover property (@(posedge clk) disable iff (cyc > END) prop) cp[k]++; \
  name``_q: cover property (@(posedge clk) disable iff (cyc > END) prop);
  `ROW(0, s_cat, a ##1 b [+] ##1 c)
  `ROW(1, s_lead, b [+] ##1 c)
  `ROW(2, i_tail, d |-> b [+] ##1 c)
  `ROW(3, s_min2, a ##1 b [* 2:$] ##1 c)
  `ROW(4, s_two, (a ##1 b [+]) ##1 c ##1 d)
  `ROW(5, s_end, a ##1 b [+])
  `ROW(6, i_ante, b [+] |-> c)
  `ROW(7, i_ante2, a ##1 b [+] |=> c)
  `ROW(8, i_cat, d |-> a ##1 b [+] ##1 c)
  `ROW(9, s_range, a ##1 b [+] ##1 c ##[1:2] d)
  `ROW(10, p_or, (a ##1 b [+] ##1 c) or d)
  `ROW(11, s_twice, a ##1 b [+] ##1 c ##1 b [+] ##1 d)
  `ROW(12, p_orrange, a or (b [* 1:$] ##[1:2] c))
  `ROW(13, i_reps, d |-> (b [* 1:$] ##1 c [* 2]))
  `ROW(14, i_seqrep, (a ##1 b) [* 2:$] |-> c)
  `ROW(15, i_consrep, d |-> (a ##1 b) [* 2:$])
`undef ROW
  // Of the attempts started by END: passes, failures and nonvacuous passes
  int expPasses[N] = '{81, 109, 215, 43, 23, 94, 209, 219, 212, 36, 120, 23, 214, 212, 241, 199};
  int expFails[N] = '{170, 141, 36, 208, 226, 157, 38, 30, 39, 213, 131, 224, 36, 39, 10, 52};
  int expNonvacuous[N] = '{81, 109, 27, 43, 23, 94, 83, 62, 24, 36, 120, 23, 214, 24, 27, 11};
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
    $display("COVEXP s_cat %0d", expNonvacuous[0]);
    $display("COVEXP s_lead %0d", expNonvacuous[1]);
    $display("COVEXP i_tail %0d", expNonvacuous[2]);
    $display("COVEXP s_min2 %0d", expNonvacuous[3]);
    $display("COVEXP s_two %0d", expNonvacuous[4]);
    $display("COVEXP s_end %0d", expNonvacuous[5]);
    $display("COVEXP i_ante %0d", expNonvacuous[6]);
    $display("COVEXP i_ante2 %0d", expNonvacuous[7]);
    $display("COVEXP i_cat %0d", expNonvacuous[8]);
    $display("COVEXP s_range %0d", expNonvacuous[9]);
    $display("COVEXP p_or %0d", expNonvacuous[10]);
    $display("COVEXP s_twice %0d", expNonvacuous[11]);
    $display("COVEXP p_orrange %0d", expNonvacuous[12]);
    $display("COVEXP i_reps %0d", expNonvacuous[13]);
    $display("COVEXP i_seqrep %0d", expNonvacuous[14]);
    $display("COVEXP i_consrep %0d", expNonvacuous[15]);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
