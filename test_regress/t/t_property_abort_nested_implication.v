// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An abort over an implication into an implication of a boolean antecedent ends each attempt
// as over the implication of both antecedents, a ##0 c for |-> c and a ##1 c for |=> c (IEEE
// 1800-2023 16.12.7, 16.12.14), so its attempts pass and fail once. The counts are those of a
// per-attempt reference.

module t (
    input clk
);
  localparam int END = 250;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[9];
  wire b = crc[4] | crc[17];
  wire c = crc[8] | crc[23];
  wire d = crc[12] | crc[30];
  wire f = crc[16] & crc[37];
  wire r = crc[20] & crc[41];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  localparam int N = 4;
  int passes[N], fails[N];
  // Of each property: the last antecedent tick after a (0, 1 or 2, of a ##[1:2] b); its
  // abort is an accept_on (r), else a reject_on (f); its inner implication is overlapped; the
  // number of d its goto waits for
  localparam int ANTE[N] = '{2, 0, 2, 1};
  localparam bit ACCEPT[N] = '{0, 0, 1, 0};
  localparam bit OVERLAPPED[N] = '{1, 0, 1, 0};
  localparam int GOTO[N] = '{1, 2, 1, 0};
`define PROP0 reject_on (f) (a ##[1:2] b |-> c |-> d [-> 1])
`define PROP1 reject_on (f) (a |-> c |=> d [-> 2])
`define PROP2 accept_on (r) (a ##[1:2] b |-> c |-> d [-> 1])
`define PROP3 reject_on (f) (a ##1 b |-> c |=> d)
  assert property (@(posedge clk) disable iff (cyc > END) `PROP0) ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) disable iff (cyc > END) `PROP1) ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) disable iff (cyc > END) `PROP2) ++passes[2];
  else ++fails[2];
  assert property (@(posedge clk) disable iff (cyc > END) `PROP3) ++passes[3];
  else ++fails[3];

  // Sampled values of each tick
  bit ah[END + 8], bh[END + 8], ch[END + 8], dh[END + 8], fh[END + 8], rh[END + 8];
  always @(posedge clk) begin
    if (cyc <= END + 6) begin
      ah[cyc] = a;
      bh[cyc] = b;
      ch[cyc] = c;
      dh[cyc] = d;
      fh[cyc] = f;
      rh[cyc] = r;
    end
  end

  // The tick of an obligation started on tick e of property p passing, -1 pending at END;
  // vacuous of !c
  function automatic int obligation(int p, int e, output bit vacuous);
    int n = 0;
    vacuous = !ch[e];
    if (vacuous) return e;
    if (GOTO[p] == 0) return OVERLAPPED[p] ? e : e + 1;
    for (int u = OVERLAPPED[p] ? e : e + 1; u <= END; ++u) begin
      n += dh[u];
      if (n == GOTO[p]) return u;
    end
    return -1;
  endfunction

  // Outcome of the attempt of property p started on tick s: 1 passing, 2 passing vacuously, 0
  // failing, -1 no outcome by END; t is the tick it is decided on
  function automatic int outcome(int p, int s, output int t);
    int last = s;
    bit nonvacuous = 0;
    bit pending = 0;
    int inner = 1;
    if (ah[s]) begin
      last = s + ANTE[p];
      for (int e = s + (ANTE[p] == 2 ? 1 : ANTE[p]); e <= s + ANTE[p]; ++e) begin
        bit vacuous;
        int u;
        if (ANTE[p] != 0 && !bh[e]) continue;
        u = obligation(p, e, vacuous);
        if (u < 0) pending = 1;
        else if (u > last) last = u;
        nonvacuous |= !vacuous;
      end
    end
    // A pass of the property 3 consequent tests d on its tick
    if (p == 3 && ah[s] && bh[s + 1] && ch[s + 1] && !dh[s + 2]) inner = 0;
    if (pending) last = END;
    for (t = s; t <= last; ++t) begin
      if (ACCEPT[p] ? rh[t] : fh[t]) return ACCEPT[p] ? 2 : 0;
    end
    t = last;
    if (pending) return -1;
    if (inner == 0) return 0;
    return nonvacuous ? 1 : 2;
  endfunction

  function automatic int expCount(int p, int outc);
    int count = 0;
    int t;
    for (int s = 0; s <= END; ++s) begin
      const int o = outcome(p, s, t);
      if (t > END) continue;
      if (outc == 3 ? o == 1 || o == 2 : o == outc) ++count;
    end
    return count;
  endfunction

  always @(negedge clk) begin
    if (cyc == END + 6) begin
      for (int p = 0; p < N; ++p) begin
        `checkd(passes[p], expCount(p, 3));
        `checkd(fails[p], expCount(p, 0));
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
