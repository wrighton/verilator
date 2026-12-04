// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An implication whose antecedent matches with several lengths, into a consequent with a wait
// of no length bound, as a[*1:2] |-> c[->1] ##0 d, starts a consequent at the end of each match
// (IEEE 1800-2023 16.12.7), and passes or fails once each attempt (16.14.1), each attempt
// waiting apart, against a model of each attempt; a cover of it under $assertvacuousoff counts
// its nonvacuous passes (16.14.8, 20.11).

module t (
    input clk
);
  localparam int END = 300;

  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire c = crc[13] & crc[17];
  wire d = crc[21] | crc[29];
  bit ha[END + 4], hb[END + 4], hc[END + 4], hd[END + 4];

  int n_pass[4], n_fail[4], n_cover0 = 0;

  assert property (@(posedge clk) disable iff (cyc > END) a[*1:2] |-> c[->1] ##0 d)
    ++n_pass[0];
  else ++n_fail[0];
  assert property (@(posedge clk) disable iff (cyc > END) a[*1:3] |=> c[->1] ##0 d)
    ++n_pass[1];
  else ++n_fail[1];
  assert property (@(posedge clk) disable iff (cyc > END) (a ##[1:2] b) |-> c[->1] ##0 d)
    ++n_pass[2];
  else ++n_fail[2];
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b)[*1:2] |-> c[->1] ##0 d)
    ++n_pass[3];
  else ++n_fail[3];
  nonvac: cover property (@(posedge clk) disable iff (cyc > END) a[*1:2] |-> c[->1] ##0 d)
    ++n_cover0;
  initial $assertvacuousoff(0, nonvac);

  // The outcome and the tick deciding it of the attempt started on cycle s of row i, 0 if it
  // is not decided by END: a fail on the first tick a consequent fails, else a pass once the
  // antecedent has no more matches and each consequent passed, vacuous with no match; END + 1
  // is a tick not reached
  function automatic void attempt(int i, int s, output int res, output int tick,
                                  output bit nonvac);
    int ends[$];
    int last = s;
    int fail = END + 1;
    int done = s;
    res = 0;
    tick = 0;
    nonvac = 0;
    if (i <= 1) begin
      // a[*1:2], a[*1:3]
      for (int k = 0; k < (i == 0 ? 2 : 3); ++k) begin
        if (s + k > END) begin
          last = END + 1;
          break;
        end
        last = s + k;
        if (!ha[s + k]) break;
        ends.push_back(s + k);
      end
    end else if (i == 2) begin
      // a ##[1:2] b
      if (ha[s]) begin
        for (int k = 1; k <= 2; ++k) begin
          if (s + k > END) begin
            last = END + 1;
            break;
          end
          last = s + k;
          if (hb[s + k]) ends.push_back(s + k);
        end
      end
    end else begin
      // (a ##1 b)[*1:2]
      for (int k = 0; k < 2; ++k) begin
        if (s + 2 * k > END) begin
          last = END + 1;
          break;
        end
        last = s + 2 * k;
        if (!ha[s + 2 * k]) break;
        if (s + 2 * k + 1 > END) begin
          last = END + 1;
          break;
        end
        last = s + 2 * k + 1;
        if (!hb[s + 2 * k + 1]) break;
        ends.push_back(s + 2 * k + 1);
      end
    end
    done = last;
    // c[->1] ##0 d from each match, on its end or the tick after it for |=>
    foreach (ends[n]) begin
      automatic int j = i == 1 ? ends[n] + 1 : ends[n];
      while (j <= END && !hc[j]) ++j;
      if (j > END) begin
        done = END + 1;
      end else if (!hd[j]) begin
        if (j < fail) fail = j;
      end else if (done <= END && j > done) begin
        done = j;
      end
    end
    nonvac = ends.size() != 0;
    if (fail <= END) begin
      res = 2;
      tick = fail;
    end else if (done <= END) begin
      res = 1;
      tick = done;
    end
  endfunction

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc <= END + 3) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
    end
    if (cyc == END + 3) begin
      automatic int p[4] = '{0, 0, 0, 0}, e[4] = '{0, 0, 0, 0}, v = 0;
      for (int i = 0; i < 4; ++i) begin
        for (int s = 0; s <= END; ++s) begin
          automatic int res, tick;
          automatic bit nonvac;
          attempt(i, s, res, tick, nonvac);
          if (res == 1) begin
            ++p[i];
            if (i == 0 && nonvac) ++v;
          end
          if (res == 2) ++e[i];
        end
      end
      for (int i = 0; i < 4; ++i) begin
        `checkd(n_pass[i], p[i]);
        `checkd(n_fail[i], e[i]);
      end
      `checkd(n_cover0, v);
      // The models on this stimulus
      `checkd(e[0], 92);
      `checkd(e[1], 106);
      `checkd(e[2], 96);
      `checkd(e[3], 75);
      `checkd(v, 135);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
