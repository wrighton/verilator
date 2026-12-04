// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);
  localparam int END = 300;

  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire c = crc[13] | crc[17];
  wire d = crc[21] | crc[29];
  wire e = crc[33] & crc[37];
  wire f = crc[41] | crc[45];
  wire g = crc[49] & crc[53];
  bit ha[END + 4], hb[END + 4], hc[END + 4], hd[END + 4], he[END + 4], hf[END + 4], hg[END + 4];

  int n_pass[3], n_fail[3];

  // Implications into an until of a nested implication whose antecedent is a sequence 'and',
  // 'intersect' or 'throughout'
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |-> ((b ##1 c) and (d ##1 e)) |-> (f until g)) ++n_pass[0];
  else ++n_fail[0];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |-> ((b ##1 c) intersect (d ##1 e)) |-> (f until g)) ++n_pass[1];
  else ++n_fail[1];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |-> (b throughout (c ##1 e)) |-> (f until g)) ++n_pass[2];
  else ++n_fail[2];

  // The outcome of `f until g` from st, and its tick; 0 if not decided by END
  function automatic int untilFrom(int st, output int tick);
    for (int j = st; j <= END; ++j) begin
      tick = j;
      if (hg[j]) return 1;
      if (!hf[j]) return 2;
    end
    return 0;
  endfunction

  // The outcome of the attempt started on cycle s of row i: 1 pass, 2 fail, 0 not decided by
  // END. Its inner antecedent, of two ticks, matches at most once, ending on s + 1, where the
  // until starts; else the attempt passes vacuously once the antecedent fails.
  function automatic int attempt(int i, int s);
    int res, tick;
    if (!ha[s]) return 1;
    if (i < 2 ? !hb[s] || !hd[s] : !hb[s] || !hc[s]) return 1;
    if (s + 1 > END) return 0;
    if (i < 2 ? !hc[s + 1] || !he[s + 1] : !hb[s + 1] || !he[s + 1]) return 1;
    res = untilFrom(s + 1, tick);
    return res;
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
      hf[cyc] = f;
      hg[cyc] = g;
    end
    if (cyc == END + 3) begin
      automatic int p[3] = '{default: 0}, fl[3] = '{default: 0};
      for (int i = 0; i < 3; ++i) begin
        for (int s = 0; s <= END; ++s) begin
          automatic int res = attempt(i, s);
          if (res == 1) ++p[i];
          if (res == 2) ++fl[i];
        end
      end
      for (int i = 0; i < 3; ++i) begin
        `checkd(n_pass[i], p[i]);
        `checkd(n_fail[i], fl[i]);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
