// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An always[m:n] or s_always[m:n] of a boolean after an antecedent of several matches an
// attempt: the attempt fails where an obligation of any match fails, and passes once all of
// them have passed (IEEE 1800-2023 16.12.7, 16.12.11, 16.14.1), as each attempt is counted
// apart. The reference evaluates each attempt from the sampled history of the inputs; the
// attempts not decided before 'done' disables them are not counted.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  wire b = crc[0];
  wire c = crc[4];
  wire d = crc[7] | crc[9] | crc[12];
  localparam int N = 400;
  bit done = 0;
  always @(negedge clk) if (cyc >= N) done <= 1;

  int passes[10], fails[10], hits[10];
`define ROW(k, prop) \
  assert property (@(posedge clk) disable iff (done) prop) ++passes[k]; else ++fails[k]; \
  cover property (@(posedge clk) disable iff (done) prop) ++hits[k];
  `ROW(0, (b ##[1:2] c) |-> s_always[1:3] d)
  `ROW(1, (b [*0:1] ##[1:2] c) |-> s_always[1:3] d)
  `ROW(2, (b ##[0:2] c) |=> s_always[0:2] d)
  `ROW(3, (b ##[1:2] c) |-> s_always[0:5] d)
  `ROW(4, (b ##[1:2] c) |-> always[1:3] d)

  // Reference
  bit hb[N + 8];
  bit hc[N + 8];
  bit hd[N + 8];
  always @(posedge clk) begin
    if (cyc < N + 8) begin
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
    end
  end
  // The outcome of the attempt of row k starting on tick t: 1 pass, 2 fail, 0 none before N
  function automatic int outcome(int k, int t);
    int mins;  // Delays from t to the antecedent's ticks of c
    int maxs;
    int lo;
    int hi;
    int shift;  // Of |=>
    int last;  // The last tick the antecedent may match
    int failAt = -1;
    int endAt = -1;
    bit undecided = 0;
    bit matched = 0;
    mins = k == 2 ? 0 : 1;
    maxs = 2;
    lo = k == 2 ? 0 : k == 3 ? 0 : 1;
    hi = k == 2 ? 2 : k == 3 ? 5 : 3;
    shift = k == 2 ? 1 : 0;
    last = hb[t] ? t + maxs : (k == 1 ? t + 1 : t);
    for (int u = t; u <= t + maxs; ++u) begin
      bit ends;
      ends = hc[u] && ((hb[t] && u - t >= mins) || (k == 1 && u - t <= 1));
      if (ends) begin
        matched = 1;
        for (int j = u + shift + lo; j <= u + shift + hi; ++j) begin
          if (j >= N) begin
            undecided = 1;
            break;
          end
          if (!hd[j]) begin
            if (failAt < 0 || j < failAt) failAt = j;
            break;
          end
          if (j == u + shift + hi && j > endAt) endAt = j;
        end
      end
    end
    if (failAt >= 0 && failAt < N) return 2;
    if (undecided || last >= N) return 0;
    if (!matched) return 1;
    return endAt < N ? 1 : 0;
  endfunction

  int refPasses;
  int refFails;
  initial begin
    repeat (N + 12) @(negedge clk);
    for (int k = 0; k < 5; ++k) begin
      refPasses = 0;
      refFails = 0;
      for (int t = 0; t < N; ++t) begin
        case (outcome(k, t))
          1: ++refPasses;
          2: ++refFails;
          default: ;
        endcase
      end
      `checkd(passes[k], refPasses);
      `checkd(fails[k], refFails);
      `checkd(hits[k], refPasses);
    end
    // The counts of the reference on this stimulus
    `checkd(passes[0], 351);
    `checkd(fails[0], 45);
    `checkd(passes[1], 302);
    `checkd(fails[1], 94);
    `checkd(passes[2], 335);
    `checkd(fails[2], 61);
    `checkd(passes[3], 326);
    `checkd(fails[3], 69);
    `checkd(passes[4], 351);
    `checkd(fails[4], 45);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
