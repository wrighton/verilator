// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An implication of a sequence or boolean antecedent in the consequent of an implication, as
// 'a |-> (c ##1 c |-> b [-> 1])' or 'a |-> (c |-> b [-> 1])', passes each attempt once,
// vacuously where either antecedent has no match (IEEE 1800-2023 16.12.7, 16.14.1), against a
// model of the attempts
module t (
    input clk
);
  int cyc = 0;
  bit [31:0] crc = 32'h1;
  bit a, b, c, d;
  localparam int N = 8;  // Properties
  localparam int CYCLES = 100;
  int fails[N], passes[N], expFails[N], expPasses[N];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[30:0], crc[31] ^ crc[21] ^ crc[1] ^ crc[0]};
    a <= crc[0];
    b <= crc[3] & crc[5];
    c <= crc[7] | crc[9];
    d <= crc[15];
    if (cyc == CYCLES - 1) begin
      for (int i = 0; i < N; ++i) begin
        `checkd(fails[i], expFails[i]);
        `checkd(passes[i], expPasses[i]);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  assert property (@(posedge clk) a |-> (c ##1 c |-> b [-> 1])) ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) a |=> (c ##2 d |-> b [-> 1])) ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) a |-> (c ##1 d |=> b [-> 1])) ++passes[2];
  else ++fails[2];
  assert property (@(posedge clk) a |-> (##1 c |-> b [-> 1])) ++passes[3];
  else ++fails[3];
  assert property (@(posedge clk) a |-> (c |-> b [-> 1])) ++passes[4];
  else ++fails[4];
  assert property (@(posedge clk) a |=> (c |-> b [-> 1])) ++passes[5];
  else ++fails[5];
  assert property (@(posedge clk) a |-> (c |=> b [-> 1])) ++passes[6];
  else ++fails[6];
  assert property (@(posedge clk) a |-> (c [*2] |-> b [-> 1])) ++passes[7];
  else ++fails[7];

  // The model: of each property, whether its inner antecedent starts a tick after a, its
  // ticks first and last (a 1 for none at the first), and whether the consequent starts a tick
  // after the inner antecedent
  bit outerNext[N] = '{0, 1, 0, 0, 0, 1, 0, 0};
  bit firstIsC[N] = '{1, 1, 1, 0, 1, 1, 1, 1};
  bit lastIsC[N] = '{1, 0, 0, 1, 1, 1, 1, 1};
  int lastAt[N] = '{1, 2, 1, 1, 0, 0, 0, 1};
  bit next[N] = '{0, 0, 1, 0, 0, 0, 1, 0};
  // Of each attempt started with a, the tick its inner antecedent starts, if in flight
  int startOf[N][CYCLES + 1];
  bit inFlight[N][CYCLES + 1];
  always @(posedge clk) begin
    for (int p = 0; p < N; ++p) begin
      if (a) begin
        startOf[p][cyc] = cyc + int'(outerNext[p]);
        inFlight[p][cyc] = 1;
      end else begin
        ++expPasses[p];
      end
      for (int s = 0; s <= cyc; ++s) begin
        int k;
        if (!inFlight[p][s]) continue;
        k = cyc - startOf[p][s];
        if (k < 0) continue;
        if ((k == 0 && firstIsC[p] && !c) || (k == lastAt[p] && !(lastIsC[p] ? c : d))) begin
          // The inner antecedent has no match: vacuous
          ++expPasses[p];
          inFlight[p][s] = 0;
        end else if (k >= lastAt[p] + int'(next[p]) && b) begin
          ++expPasses[p];
          inFlight[p][s] = 0;
        end
      end
    end
  end
endmodule
