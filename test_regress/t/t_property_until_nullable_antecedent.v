// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An implication in the consequent of an implication of the other form, of an antecedent that
// can match empty, into an until: an empty match starts no consequent of |->, and one on its
// start tick of |=> (IEEE 1800-2023 16.12.7), against a model of each attempt.

module t (
    input clk
);
  localparam int END = 300;

  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9] | crc[11];
  wire c = crc[13] | crc[17];
  wire d = crc[21] & crc[29];
  wire e = crc[33] & crc[37];
  bit ha[END + 4], hb[END + 4], hc[END + 4], hd[END + 4], he[END + 4];

  int n_pass[10], n_fail[10];

  assert property (@(posedge clk) disable iff (cyc > END) a |=> c[*0:1] |-> (b until d))
    ++n_pass[0];
  else ++n_fail[0];
  assert property (@(posedge clk) disable iff (cyc > END) a |-> c[*0:1] |=> (b until d))
    ++n_pass[1];
  else ++n_fail[1];
  assert property (@(posedge clk) disable iff (cyc > END) a[*1:2] |-> c[*0:2] |=> (b until d))
    ++n_pass[2];
  else ++n_fail[2];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |-> (c ##1 e)[*0:1] |=> (b until d)) ++n_pass[3];
  else ++n_fail[3];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |-> (c[*0:1] or e) |=> (b until d)) ++n_pass[4];
  else ++n_fail[4];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |=> c[*0:1] |-> (b s_until_with d)) ++n_pass[5];
  else ++n_fail[5];
  // Antecedents matching empty whose nonempty matches are no repetition or 'or' of such
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |-> (c[*0:1] ##1 e[*0:1]) |=> (b until d)) ++n_pass[6];
  else ++n_fail[6];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |-> (c[*0:1])[*2] |=> (b until d)) ++n_pass[7];
  else ++n_fail[7];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |-> (c[*0:1] or (c[*0:1] ##1 e[*0:1])) |=> (b until d)) ++n_pass[8];
  else ++n_fail[8];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |=> (c[*0:1] ##1 e[*0:1]) |-> (b until d)) ++n_pass[9];
  else ++n_fail[9];

  // The ends of the matches from st of the antecedent of kind k, st - 1 for an empty match:
  // a, a[*1:2], c[*0:1], c[*0:2], (c ##1 e)[*0:1], (c[*0:1] or e), (c[*0:1] ##1 e[*0:1]),
  // (c[*0:1])[*2], (c[*0:1] or (c[*0:1] ##1 e[*0:1])); last is the tick deciding the last,
  // END + 1 if not reached
  int m_ends[$];
  function automatic int matchEnds(int k, int st);
    int last = st;
    m_ends = {};
    if (k >= 2) m_ends.push_back(st - 1);
    if (st > END) return END + 1;
    if (k <= 1) begin
      for (int n = 0; n < (k == 0 ? 1 : 2); ++n) begin
        if (st + n > END) return END + 1;
        last = st + n;
        if (!ha[st + n]) break;
        m_ends.push_back(st + n);
      end
    end else if (k <= 3) begin
      for (int n = 0; n < (k == 2 ? 1 : 2); ++n) begin
        if (st + n > END) return END + 1;
        last = st + n;
        if (!hc[st + n]) break;
        m_ends.push_back(st + n);
      end
    end else if (k == 4) begin
      if (hc[st]) begin
        if (st + 1 > END) return END + 1;
        last = st + 1;
        if (he[st + 1]) m_ends.push_back(st + 1);
      end
    end else if (k == 5) begin
      if (hc[st] || he[st]) m_ends.push_back(st);
    end else begin
      // c, or e after an empty c[*0:1], end on st; c ##1 e, or c c, on st + 1
      if (hc[st] || (k != 7 && he[st])) m_ends.push_back(st);
      if (hc[st]) begin
        if (st + 1 > END) return END + 1;
        last = st + 1;
        if (k == 7 ? hc[st + 1] : he[st + 1]) m_ends.push_back(st + 1);
      end
    end
    return last;
  endfunction

  // The outcome of the until from st, b until d or b s_until_with d, and its tick; 0 if not
  // decided by END
  function automatic int untilFrom(bit with_, int st, output int tick);
    for (int j = st; j <= END; ++j) begin
      tick = j;
      if (!with_ && hd[j]) return 1;
      if (!hb[j]) return 2;
      if (with_ && hd[j]) return 1;
    end
    return 0;
  endfunction

  // The outcome of the attempt started on cycle s of row i, whose inner implication is of the
  // other form than its outer one: a fail on the first tick an until fails, else a pass once
  // each antecedent has no more matches and each until passed
  function automatic int attempt(int i, int s);
    const int outer[10] = '{0, 0, 1, 0, 0, 0, 0, 0, 0, 0};
    const int inner[10] = '{2, 2, 3, 4, 5, 2, 6, 7, 8, 6};
    const bit outerOv[10] = '{0, 1, 1, 1, 1, 0, 1, 1, 1, 0};
    int ends[$];
    int fail = END + 1;
    int done = matchEnds(outer[i], s);
    ends = m_ends;
    foreach (ends[n]) begin
      automatic int st = outerOv[i] ? ends[n] : ends[n] + 1;
      automatic int last = matchEnds(inner[i], st);
      if (last > done) done = last;
      foreach (m_ends[m]) begin
        automatic int cst = outerOv[i] ? m_ends[m] + 1 : m_ends[m];
        automatic int res, tick;
        // An empty match (m_ends[m] == st - 1) starts no consequent of |->
        if (!outerOv[i] && m_ends[m] == st - 1) continue;
        res = untilFrom(i == 5, cst, tick);
        if (res == 2 && tick < fail) fail = tick;
        if (res == 0) done = END + 1;
        if (res == 1 && tick > done) done = tick;
      end
    end
    if (fail <= END) return 2;
    return done <= END ? 1 : 0;
  endfunction

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc <= END + 3) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
      he[cyc] = e;
    end
    if (cyc == END + 3) begin
      automatic int p[10] = '{default: 0}, f[10] = '{default: 0};
      for (int i = 0; i < 10; ++i) begin
        for (int s = 0; s <= END; ++s) begin
          automatic int res = attempt(i, s);
          if (res == 1) ++p[i];
          if (res == 2) ++f[i];
        end
      end
      for (int i = 0; i < 10; ++i) begin
        `checkd(n_pass[i], p[i]);
        `checkd(n_fail[i], f[i]);
      end
      // The models on this stimulus
      `checkd(f[0], 41);
      `checkd(f[1], 63);
      `checkd(f[2], 75);
      `checkd(f[3], 56);
      `checkd(f[4], 66);
      `checkd(f[5], 50);
      `checkd(f[6], 67);
      `checkd(f[7], 68);
      `checkd(f[8], 67);
      `checkd(f[9], 44);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
