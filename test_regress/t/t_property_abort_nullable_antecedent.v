// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An abort of an implication or followed-by whose antecedent a[*0:n], of a bounded n, also
// matches empty (IEEE 1800-2023 16.9.2): of |-> and #-# the empty match starts no consequent,
// of |=> and #=# it starts one on the first tick of the attempt (16.12.7, 16.12.9). Each attempt
// passes or fails once (16.14.1), the abort condition firing on a tick of its evaluation
// deciding it (16.12.14), against a model of each attempt; also negated (16.12.3). Also such
// an antecedent with no abort, also of a sequence.

module t (
    input clk
);
  localparam int END = 300;

  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire e = crc[13] & crc[17];
  wire f = crc[21] & crc[29];
  wire c = crc[33] & crc[35];
  wire d = crc[37] | crc[41];
  bit ha[END + 4], hb[END + 4], hc[END + 4], hd[END + 4], he[END + 4], hf[END + 4];

  int n_fail1 = 0, n_pass1 = 0, n_fail2 = 0, n_pass2 = 0, n_fail3 = 0, n_pass3 = 0;
  int n_fail4 = 0, n_pass4 = 0, n_fail5 = 0, n_pass5 = 0, n_fail6 = 0, n_pass6 = 0;
  int n_fail7 = 0, n_pass7 = 0, n_fail8 = 0, n_pass8 = 0, n_fail9 = 0, n_pass9 = 0;

  assert property (@(posedge clk) disable iff (cyc > END) reject_on (f) (a[*0:1] |=> b))
    ++n_pass1;
  else ++n_fail1;
  assert property (@(posedge clk) disable iff (cyc > END) accept_on (f) (a[*0:1] |=> b))
    ++n_pass2;
  else ++n_fail2;
  assert property (@(posedge clk) disable iff (cyc > END) sync_reject_on (f) (a[*0:1] |-> b))
    ++n_pass3;
  else ++n_fail3;
  assert property (@(posedge clk) disable iff (cyc > END) not (reject_on (f) (a[*0:2] |=> b)))
    ++n_pass4;
  else ++n_fail4;
  assert property (@(posedge clk) disable iff (cyc > END)
                   reject_on (f) (accept_on (e) (a[*0:1] |=> b)))
    ++n_pass5;
  else ++n_fail5;
  assert property (@(posedge clk) disable iff (cyc > END) reject_on (f) (a[*0:1] #=# b))
    ++n_pass6;
  else ++n_fail6;
  assert property (@(posedge clk) disable iff (cyc > END) a[*0:1] |-> c[->1] ##0 d) ++n_pass7;
  else ++n_fail7;
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b)[*0:1] |-> c) ++n_pass8;
  else ++n_fail8;
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b)[*0:1] |-> c[->1]) ++n_pass9;
  else ++n_fail9;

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
    end
    if (cyc == END + 3) begin
      automatic int e1 = 0, p1 = 0, e2 = 0, p2 = 0, e3 = 0, p3 = 0;
      automatic int e4 = 0, p4 = 0, e5 = 0, p5 = 0, e6 = 0, p6 = 0;
      automatic int e7 = 0, p7 = 0, e8 = 0, p8 = 0, p9 = 0;
      // Count the outcomes of attempts started on cycle s, up to END
      for (int s = 0; s <= END; ++s) begin
        // The empty match checks b on s, a match of a checks b on s + 1
        if (hf[s] || !hb[s]) ++e1;
        else if (!ha[s]) ++p1;
        else if (s < END) begin
          if (hf[s+1] || !hb[s+1]) ++e1;
          else ++p1;
        end
        if (hf[s]) ++p2;
        else if (!hb[s]) ++e2;
        else if (!ha[s]) ++p2;
        else if (s < END) begin
          if (hf[s+1] || hb[s+1]) ++p2;
          else ++e2;
        end
        // The empty match checks nothing
        if (hf[s] || (ha[s] && !hb[s])) ++e3;
        else ++p3;
        // Each match of a[*0:2] checks b on the next tick, negated
        if (hf[s] || !hb[s]) ++p4;
        else if (!ha[s]) ++e4;
        else if (s < END) begin
          if (hf[s+1] || !hb[s+1]) ++p4;
          else if (!ha[s+1]) ++e4;
          else if (s + 1 < END) begin
            if (hf[s+2] || !hb[s+2]) ++p4;
            else ++e4;
          end
        end
        // The outer abort first on each tick
        if (hf[s]) ++e5;
        else if (he[s]) ++p5;
        else if (!hb[s]) ++e5;
        else if (!ha[s]) ++p5;
        else if (s < END) begin
          if (hf[s+1]) ++e5;
          else if (he[s+1] || hb[s+1]) ++p5;
          else ++e5;
        end
        // A match whose consequent passes passes it
        if (hf[s]) ++e6;
        else if (hb[s]) ++p6;
        else if (!ha[s]) ++e6;
        else if (s < END) begin
          if (hf[s+1] || !hb[s+1]) ++e6;
          else ++p6;
        end
        // d on the first tick with c from the match of a, decided there
        if (!ha[s]) ++p7;
        else begin
          for (int j = s; j <= END; ++j) begin
            if (hc[j]) begin
              if (hd[j]) ++p7;
              else ++e7;
              break;
            end
          end
        end
        // c at the end of the match, ending on s + 1, or on a later tick
        if (!ha[s]) begin
          ++p8;
          ++p9;
        end else if (s < END) begin
          if (!hb[s+1] || hc[s+1]) ++p8;
          else ++e8;
          if (!hb[s+1]) ++p9;
          else begin
            for (int j = s + 1; j <= END; ++j) begin
              if (hc[j]) begin
                ++p9;
                break;
              end
            end
          end
        end
      end
      `checkd(n_fail1, e1);
      `checkd(n_pass1, p1);
      `checkd(n_fail2, e2);
      `checkd(n_pass2, p2);
      `checkd(n_fail3, e3);
      `checkd(n_pass3, p3);
      `checkd(n_fail4, e4);
      `checkd(n_pass4, p4);
      `checkd(n_fail5, e5);
      `checkd(n_pass5, p5);
      `checkd(n_fail6, e6);
      `checkd(n_pass6, p6);
      `checkd(n_fail7, e7);
      `checkd(n_pass7, p7);
      `checkd(n_fail8, e8);
      `checkd(n_pass8, p8);
      `checkd(n_fail9, 0);
      `checkd(n_pass9, p9);
      // The models on this stimulus
      `checkd(e7, 120);
      `checkd(e8, 122);
      // The models on this stimulus
      `checkd(e1, 173);
      `checkd(p2, 226);
      `checkd(e4, 106);
      `checkd(p6, 203);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
