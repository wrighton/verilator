// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An abort in the consequent of an implication starts with the consequent, on each match of
// the antecedent, and an attempt whose antecedent does not match succeeds vacuously however the
// abort condition holds (IEEE 1800-2023 16.12.7, 16.12.14). The counts are those of a
// per-attempt reference: the failures of each property, and the passes of those whose
// attempts it tells apart.

module t (
    input clk
);
  localparam int END = 250;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[9];
  wire b = crc[4] | crc[17];
  wire c = crc[8] | crc[23];
  wire d = crc[12] & crc[30];
  wire f = crc[16] & crc[37] & crc[44];
  wire r = crc[20] & crc[41];
  wire z = 1'b0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  localparam int N = 12;
  int passes[N], fails[N];
  // Of each property: its antecedent is a ##1 b, else a; it is overlapped; its abort is a
  // reject_on (f), an accept_on (r) or an accept_on (z), z never holding; its consequent is c,
  // c ##1 d, c ##[1:2] d or c |-> d
  localparam bit ANT2[N] = '{0, 0, 0, 1, 0, 0, 1, 0, 0, 0, 0, 0};
  localparam bit OVERLAPPED[N] = '{1, 0, 1, 1, 1, 1, 1, 0, 0, 1, 0, 1};
  localparam int ABORT[N] = '{0, 0, 0, 0, 1, 1, 1, 1, 1, 0, 2, 0};
  // The last property negates its consequent
  localparam int CONS[N] = '{1, 1, 2, 1, 1, 2, 1, 2, 0, 3, 2, 1};
  assert property (@(posedge clk) disable iff (cyc > END) a |-> reject_on (f) (c ##1 d))
    ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) disable iff (cyc > END) a |=> reject_on (f) (c ##1 d))
    ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) disable iff (cyc > END) a |-> reject_on (f) (c ##[1:2] d))
    ++passes[2];
  else ++fails[2];
  assert property (@(posedge clk) disable iff (cyc > END) a ##1 b |-> reject_on (f) (c ##1 d))
    ++passes[3];
  else ++fails[3];
  assert property (@(posedge clk) disable iff (cyc > END) a |-> accept_on (r) (c ##1 d))
    ++passes[4];
  else ++fails[4];
  assert property (@(posedge clk) disable iff (cyc > END) a |-> accept_on (r) (c ##[1:2] d))
    ++passes[5];
  else ++fails[5];
  assert property (@(posedge clk) disable iff (cyc > END) a ##1 b |-> accept_on (r) (c ##1 d))
    ++passes[6];
  else ++fails[6];
  assert property (@(posedge clk) disable iff (cyc > END) a |=> accept_on (r) (c ##[1:2] d))
    ++passes[7];
  else ++fails[7];
  assert property (@(posedge clk) disable iff (cyc > END) a |=> accept_on (r) (c)) ++passes[8];
  else ++fails[8];
  assert property (@(posedge clk) disable iff (cyc > END) a |-> reject_on (f) (c |-> d))
    ++passes[9];
  else ++fails[9];
  assert property (@(posedge clk) disable iff (cyc > END) a |=> accept_on (z) (c ##[1:2] d))
    ++passes[10];
  else ++fails[10];
  assert property (@(posedge clk) disable iff (cyc > END) a |-> not reject_on (f) (c ##1 d))
    ++passes[11];
  else ++fails[11];

  // Sampled values of each tick
  bit ah[END + 8], bh[END + 8], ch[END + 8], dh[END + 8], fh[END + 8], rh[END + 8];
  always @(posedge clk) begin
    if (cyc <= END + 4) begin
      ah[cyc] = a;
      bh[cyc] = b;
      ch[cyc] = c;
      dh[cyc] = d;
      fh[cyc] = f;
      rh[cyc] = r;
    end
  end

  // Outcome of the attempt of property p started on tick s: 1 passing, 2 passing vacuously, 0
  // failing; t is the tick it is decided on
  function automatic int outcome(int p, int s, output int t);
    if (p == N - 1) begin
      // not of a failure passes, of a success fails (IEEE 1800-2023 16.12.3)
      const int o = consequentOutcome(p, s, t);
      return o == 2 && !ah[s] ? 2 : o == 0 ? 1 : 0;
    end
    return consequentOutcome(p, s, t);
  endfunction

  function automatic int consequentOutcome(int p, int s, output int t);
    int e;
    t = s;
    if (!ah[s]) return 2;
    if (ANT2[p]) begin
      t = s + 1;
      if (!bh[t]) return 2;
    end
    // The consequent and its abort, from the tick after a nonoverlapped antecedent
    e = OVERLAPPED[p] ? t : t + 1;
    for (t = e; t <= e + (CONS[p] == 2 ? 2 : CONS[p] == 1 ? 1 : 0); ++t) begin
      if (ABORT[p] == 0 && fh[t]) return 0;
      if (ABORT[p] == 1 && rh[t]) return 2;
      if (t == e) begin
        if (!ch[t]) return CONS[p] == 3 ? 2 : 0;
        if (CONS[p] == 0) return 1;
        if (CONS[p] == 3) return dh[t] ? 1 : 0;
      end
      else if (dh[t]) begin
        return 1;
      end
    end
    t = t - 1;
    return 0;
  endfunction

  function automatic int expCount(int p, bit pass);
    int count = 0;
    int t;
    for (int s = 0; s <= END; ++s) begin
      const int o = outcome(p, s, t);
      if (t <= END && (pass ? o != 0 : o == 0)) ++count;
    end
    return count;
  endfunction

  always @(negedge clk) begin
    if (cyc == END + 4) begin
      `checkd(passes[0], expCount(0, 1));
      `checkd(passes[1], expCount(1, 1));
      `checkd(passes[2], expCount(2, 1));
      `checkd(passes[3], expCount(3, 1));
      `checkd(passes[8], expCount(8, 1));
      `checkd(passes[9], expCount(9, 1));
      `checkd(passes[10], expCount(10, 1));
      for (int p = 0; p < N; ++p) `checkd(fails[p], expCount(p, 0));
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
