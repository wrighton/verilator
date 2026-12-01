// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A reject_on in the consequent of an implication starts with the consequent, on each match of
// the antecedent, and fails it on any tick from its start to its decision its condition holds
// (IEEE 1800-2023 16.12.7, 16.12.14); each attempt passes or fails once (16.14.1), and the pass
// statement of a cover runs as the pass action of the assertion, also on a vacuous success. The
// counts are those of a per-attempt reference; with VACUOUS_OFF, under $assertvacuousoff, the
// passes are the nonvacuous ones.

module t (
    input clk
);
  localparam int END = 250;
  localparam int N = 6;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire a = crc[0] | crc[1];
  wire b = crc[4] ^ crc[6];
  wire c = crc[8] | crc[9];
  wire d = crc[12] & crc[13];
  wire f = crc[16] & crc[19];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

`ifdef VACUOUS_OFF
  initial $assertvacuousoff;
`endif

  int passes[N], fails[N], coverPasses[2];
  assert property (@(posedge clk) disable iff (cyc > END)
      a ##[1:2] b |-> reject_on (f) (c |-> d [-> 2])) ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) disable iff (cyc > END) a ##1 b |-> reject_on (f) (c ##1 d))
    ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) disable iff (cyc > END) a |-> reject_on (f) (d [-> 2]))
    ++passes[2];
  else ++fails[2];
  assert property (@(posedge clk) disable iff (cyc > END)
      a ##[1:2] b |-> reject_on (f) (c ##1 d)) ++passes[3];
  else ++fails[3];
  assert property (@(posedge clk) disable iff (cyc > END)
      (a ##1 b or c) |-> reject_on (f) (d ##1 d)) ++passes[4];
  else ++fails[4];
  assert property (@(posedge clk) disable iff (cyc > END) a |=> reject_on (f) (c |=> d))
    ++passes[5];
  else ++fails[5];
  cov_seq :
  cover property (@(posedge clk) disable iff (cyc > END) a ##1 b |-> reject_on (f) (c ##1 d))
    ++coverPasses[0];
  cov_range :
  cover property (@(posedge clk) disable iff (cyc > END)
      a ##[1:2] b |-> reject_on (f) (c ##1 d)) ++coverPasses[1];

  // Sampled values of each tick
  bit ah[END + 8], bh[END + 8], ch[END + 8], dh[END + 8], fh[END + 8];
  always @(posedge clk) begin
    if (cyc < END + 8) begin
      ah[cyc] = a;
      bh[cyc] = b;
      ch[cyc] = c;
      dh[cyc] = d;
      fh[cyc] = f;
    end
  end

  // Outcome of the consequent of property p starting on tick u: 1 passing nonvacuously, 2
  // passing vacuously, 0 failing, -1 pending after END; t is the tick it is decided on
  function automatic int consequent(int p, int u, output int t);
    int count = 0;
    t = u;
    if (fh[u]) return 0;
    case (p)
      0, 2: begin
        if (p == 0 && !ch[u]) return 2;
        for (t = u; t <= END; ++t) begin
          if (fh[t]) return 0;
          count += int'(dh[t]);
          if (count == 2) return 1;
        end
        return -1;
      end
      1, 3: begin
        if (!ch[u]) return 0;
        t = u + 1;
        return fh[t] || !dh[t] ? 0 : 1;
      end
      4: begin
        if (!dh[u]) return 0;
        t = u + 1;
        return fh[t] || !dh[t] ? 0 : 1;
      end
      default: begin
        if (!ch[u]) return 2;
        t = u + 1;
        return fh[t] || !dh[t] ? 0 : 1;
      end
    endcase
  endfunction

  // Outcome of the attempt of property p started on tick s, as consequent; t is its tick
  function automatic int outcome(int p, int s, output int t);
    int ends[2];
    int nEnds = 0;
    int last = s;
    int failAt = -1;
    bit pending = 0;
    bit nonvacuous = 0;
    case (p)
      0, 3: begin
        if (ah[s]) begin
          last = s + 2;
          if (bh[s+1]) ends[nEnds++] = s + 1;
          if (bh[s+2]) ends[nEnds++] = s + 2;
        end
      end
      1: begin
        if (ah[s]) begin
          last = s + 1;
          if (bh[s+1]) ends[nEnds++] = s + 1;
        end
      end
      4: begin
        if (ch[s]) ends[nEnds++] = s;
        if (ah[s]) begin
          last = s + 1;
          if (bh[s+1]) ends[nEnds++] = s + 1;
        end
      end
      default: if (ah[s]) ends[nEnds++] = p == 5 ? s + 1 : s;
    endcase
    for (int k = 0; k < nEnds; ++k) begin
      int u;
      const int o = consequent(p, ends[k], u);
      if (o < 0) pending = 1;
      else if (o == 0) begin
        if (failAt < 0 || u < failAt) failAt = u;
      end
      else begin
        if (u > last) last = u;
        if (o == 1) nonvacuous = 1;
      end
    end
    if (failAt >= 0) begin
      t = failAt;
      return 0;
    end
    t = last;
    if (pending || last > END) return -1;
    return nonvacuous ? 1 : 2;
  endfunction

  // Attempts of property p decided by END: passing (of the vacuous ones too, unless off or
  // nonvacuous), or failing
  function automatic int expCount(int p, bit pass, bit nonvacuous = 0);
    int count = 0;
    int t;
`ifdef VACUOUS_OFF
    nonvacuous = 1;
`endif
    for (int s = 0; s <= END; ++s) begin
      const int o = outcome(p, s, t);
      if (t <= END && (pass ? o == 1 || (o == 2 && !nonvacuous) : o == 0)) ++count;
    end
    return count;
  endfunction

  always @(negedge clk) begin
    if (cyc == END + 6) begin
      for (int p = 0; p < N; ++p) begin
        `checkd(passes[p], expCount(p, 1));
        `checkd(fails[p], expCount(p, 0));
      end
      `checkd(coverPasses[0], passes[1]);
      `checkd(coverPasses[1], passes[3]);
      // The coverage of a cover counts its nonvacuous successes, checked by the driver
      $write("COVEXP cov_seq %0d\nCOVEXP cov_range %0d\n", expCount(1, 1, 1), expCount(3, 1, 1));
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
