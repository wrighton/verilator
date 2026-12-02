// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A property 'and' of an implication of a boolean and an operand of no fixed length passes an
// attempt once both have passed, also where the implication succeeds vacuously, and fails it
// where either fails (IEEE 1800-2023 16.12.5, 16.12.7, 16.14.1), as each attempt is counted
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
  wire a = crc[0];
  wire b = crc[3] & crc[5];
  wire c = crc[7] | crc[8];
  wire e = crc[11] | crc[13];
  wire r = crc[17] & crc[19] & crc[21];
  localparam int N = 400;
  bit done = 0;
  always @(negedge clk) if (cyc >= N) done <= 1;

  int passes[5], fails[5], hits[5];
`define ROW(k, prop) \
  assert property (@(posedge clk) disable iff (done) prop) ++passes[k]; else ++fails[k]; \
  cover property (@(posedge clk) disable iff (done) prop) ++hits[k];
  `ROW(0, (b [-> 2]) and (a |-> (c ##1 e)))
  `ROW(1, (a |-> (c ##1 e)) and (b [-> 2]))
  `ROW(2, (c ##1 b [-> 2]) and (a |=> e))
  `ROW(3, (sync_reject_on (r) (b [-> 2])) and (a |-> (c ##1 e)))
  // Negated, as the 'and' of an implication and a boolean
  int negPasses[2], negFails[2];
  assert property (@(posedge clk) disable iff (done) not (((a |-> b) and a) or (a ##[1:$] c)))
    ++negPasses[0];
  else ++negFails[0];
  assert property (@(posedge clk) disable iff (done) not ((a && b) or (a ##[1:$] c)))
    ++negPasses[1];
  else ++negFails[1];
  // verilator lint_off ASYNCABORT
  `ROW(4, (reject_on (r) (b [-> 3])) and (a |-> c))
  // verilator lint_on ASYNCABORT

  // Reference
  bit ha[N + 2];
  bit hb[N + 2];
  bit hc[N + 2];
  bit he[N + 2];
  bit hr[N + 2];
  always @(posedge clk) begin
    if (cyc < N + 2) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      he[cyc] = e;
      hr[cyc] = r;
    end
  end
  // Of an operand of the attempt starting on tick t, whose outcome is on tick at: 1 pass,
  // 2 fail, 0 none before N
  function automatic int gotoOutcome(int t, int count, bit lead, bit rejects, output int at);
    int seen = 0;
    if (lead) begin
      at = t;
      if (!hc[t]) return 2;
    end
    for (int j = lead ? t + 1 : t; j < N; ++j) begin
      at = j;
      if (rejects && hr[j]) return 2;
      if (hb[j]) begin
        ++seen;
        if (seen == count) return 1;
      end
    end
    return 0;
  endfunction
  function automatic int implOutcome(int k, int t, output int at);
    at = t;
    if (!ha[t]) return 1;
    if (k == 2) begin
      at = t + 1;
      return at >= N ? 0 : he[t + 1] ? 1 : 2;
    end
    if (!hc[t]) return 2;
    if (k == 4) return 1;
    at = t + 1;
    return at >= N ? 0 : he[t + 1] ? 1 : 2;
  endfunction
  function automatic int outcome(int k, int t);
    int gat;
    int iat;
    int g;
    int i;
    g = gotoOutcome(t, k == 4 ? 3 : 2, k == 2, k >= 3, gat);
    i = implOutcome(k, t, iat);
    if (g == 2 || i == 2) return 2;
    if (g == 1 && i == 1) return 1;
    return 0;
  endfunction

  int refPasses;
  int refFails;
  initial begin
    repeat (N + 4) @(negedge clk);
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
    `checkd(negPasses[0], negPasses[1]);
    `checkd(negFails[0], negFails[1]);
    `checkd(negFails[1] > 0, 1'b1);
    // The counts of the reference on this stimulus
    `checkd(passes[0], 307);
    `checkd(fails[0], 88);
    `checkd(passes[1], 307);
    `checkd(fails[1], 88);
    `checkd(passes[2], 256);
    `checkd(fails[2], 139);
    `checkd(passes[3], 140);
    `checkd(fails[3], 255);
    `checkd(passes[4], 125);
    `checkd(fails[4], 267);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
