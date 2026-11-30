// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An implication into a consequent of several match lengths, as of a consecutive repetition
// range, passes an attempt once, at the first match of its consequent (IEEE 1800-2023 16.12.6,
// 16.14.1), not again at a longer match, and a cover of it covers the attempt once; its pass
// statement runs on a vacuous success too (16.14.3). Each tick's passes, failures and covers
// are checked against a model of each attempt.
module t (
    input clk
);
  localparam int END = 90;
  localparam int ROWS = 7;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[1];
  wire b = crc[3] | crc[4];
  wire c = crc[5] ^ crc[7];
  bit ha[END + 8], hb[END + 8], hc[END + 8];
  int passes[ROWS][END + 1];
  int fails[ROWS][END + 1];
  int covers[2][END + 1];
  assert property (@(posedge clk) disable iff (cyc > END) c |-> a ##1 b [*1:2])
    ++passes[0][$sampled(cyc)];
  else ++fails[0][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) c |=> a ##1 b [*1:2])
    ++passes[1][$sampled(cyc)];
  else ++fails[1][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) c |-> ##2 a ##1 b [*0:3])
    ++passes[2][$sampled(cyc)];
  else ++fails[2][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) c |-> b [*2:4])
    ++passes[3][$sampled(cyc)];
  else ++fails[3][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) c |-> ##[1:2] a ##1 b [*1:2])
    ++passes[4][$sampled(cyc)];
  else ++fails[4][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) c |-> a ##[1:2] b [*1:2])
    ++passes[5][$sampled(cyc)];
  else ++fails[5][$sampled(cyc)];
  // A repetition range followed by a later element
  assert property (@(posedge clk) disable iff (cyc > END) c |-> b [*1:3] ##1 a)
    ++passes[6][$sampled(cyc)];
  else ++fails[6][$sampled(cyc)];
  // The shape of covers in use, and one of the assertions above
  cover property (@(posedge clk) disable iff (cyc > END) c |-> b [*2:4]) ++covers[0][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END) c |-> a ##1 b [*1:2])
    ++covers[1][$sampled(cyc)];

  // The tick an attempt of `b [*lo:hi] ##1 a` from t resolves on, passed set if it passes: on
  // the first match, or when the last thread fails
  function automatic int repThen(input int t, input int lo, input int hi, output bit passed);
    int last = -1;
    for (int k = lo; k <= hi; ++k) begin
      int dies = -1;
      for (int u = t; u < t + k; ++u) begin
        if (!hb[u]) begin
          dies = u;
          break;
        end
      end
      if (dies < 0 && ha[t + k]) begin
        passed = 1;
        return t + k;
      end
      if (dies < 0) dies = t + k;
      if (dies > last) last = dies;
    end
    passed = 0;
    return last;
  endfunction
  // The first tick on which x [*lo:hi] from t matches, or -1 if it fails, with its failing
  // tick in failr; x is b
  function automatic int repMatch(input int t, input int lo, input int hi, output int failr);
    failr = -1;
    if (lo == 0) return t - 1;  // An empty match ends on the tick before
    for (int u = t; u < t + hi; ++u) begin
      if (!hb[u]) begin
        failr = u;
        return -1;
      end
      if (u - t + 1 >= lo) return u;
    end
    return -1;
  endfunction
  // The tick an attempt of `##d0 a ##[d1:d2] b [*lo:hi]` from t resolves on, passed set if it
  // passes; a range d1:d2 starts a thread at each delay, the attempt passing at the first match
  // and failing when every thread has failed
  function automatic int resolve(input int t, input int d0, input int d1, input int d2,
                                 input int lo, input int hi, input bit noA, output bit passed);
    int first = 1 << 20, last = -1;
    for (int k = d1; k <= d2; ++k) begin
      int s = t + k, m, f;
      if (!noA) begin
        if (!ha[s]) begin
          if (s > last) last = s;
          continue;
        end
        s = s + d0;
      end
      m = repMatch(s, lo, hi, f);
      if (m >= 0) begin
        if (m < first) first = m;
      end else if (f > last) last = f;
    end
    passed = first != (1 << 20);
    return passed ? first : last;
  endfunction

  always @(posedge clk) begin
    if (cyc < END + 8) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 7) begin
      int expPasses[ROWS][END + 1];
      int expFails[ROWS][END + 1];
      int expCovers[2][END + 1];
      for (int s = 0; s <= END; ++s) begin
        int r;
        bit passed;
        for (int i = 0; i < ROWS; ++i) begin
          if (!hc[s]) begin
            ++expPasses[i][s];  // A vacuous success
            if (i == 3) ++expCovers[0][s];
            if (i == 0) ++expCovers[1][s];
            continue;
          end
          case (i)
            0: r = resolve(s, 1, 0, 0, 1, 2, 0, passed);
            1: r = resolve(s + 1, 1, 0, 0, 1, 2, 0, passed);
            2: r = resolve(s, 1, 2, 2, 0, 3, 0, passed);
            3: r = resolve(s, 0, 0, 0, 2, 4, 1, passed);
            4: r = resolve(s, 1, 1, 2, 1, 2, 0, passed);
            5: begin
              // a ##[1:2] b [*1:2]: a on s, then a thread at each delay
              if (!ha[s]) begin
                r = s;
                passed = 0;
              end else begin
                r = resolve(s, 0, 1, 2, 1, 2, 1, passed);
              end
            end
            default: r = repThen(s, 1, 3, passed);
          endcase
          if (r > END) continue;
          if (passed) ++expPasses[i][r];
          else ++expFails[i][r];
          if (passed && i == 3) ++expCovers[0][r];
          if (passed && i == 0) ++expCovers[1][r];
        end
      end
      for (int i = 0; i < ROWS; ++i) begin
        for (int k = 0; k <= END; ++k) begin
          `checkd(passes[i][k], expPasses[i][k]);
          `checkd(fails[i][k], expFails[i][k]);
        end
      end
      for (int i = 0; i < 2; ++i) begin
        for (int k = 0; k <= END; ++k) `checkd(covers[i][k], expCovers[i][k]);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
