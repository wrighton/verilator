// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An implication into an implication after an antecedent of a repetition with no maximum
// count, as a[+] |-> c |-> b, which is (a[+] ##0 c) |-> b, and a[+] |=> c |-> b, which is
// (a[+] ##1 c) |-> b (IEEE 1800-2023 16.12.7), passes or fails once each attempt (16.14.1),
// and a cover of it under $assertvacuousoff counts its nonvacuous passes (16.14.8, 20.11),
// against a model of each attempt;
// also over long runs of a, with an attempt for each tick. An inner antecedent that may match
// empty does not start the consequent of |-> (16.12.7), unlike in a concatenation (16.9.2.1).

module t (
    input clk
);
  localparam int END = 300;

  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  // a holds for runs of up to 31 ticks
  int run = 0;
  wire a = run != 0;
  wire b = crc[5] | crc[9];
  wire c = crc[13];
  bit ha[END + 2], hb[END + 2], hc[END + 2];
  // a and c on the first tick only, b on the others
  wire da = cyc == 0;
  wire dc = cyc == 0;
  wire db = cyc != 0;

  int n_pass0 = 0, n_fail0 = 0, n_cover0 = 0, n_pass1 = 0, n_fail1 = 0, n_cover1 = 0;
  int n_pass2 = 0, n_fail2 = 0, n_cover2 = 0, n_pass3 = 0, n_fail3 = 0, n_cover3 = 0;
  int n_pass4 = 0, n_fail4 = 0, n_cover4 = 0, n_fail_empty = 0;

  assert property (@(posedge clk) disable iff (cyc > END) a[+] |-> c |-> b) ++n_pass0;
  else ++n_fail0;
  cover0: cover property (@(posedge clk) disable iff (cyc > END) a[+] |-> c |-> b) ++n_cover0;
  assert property (@(posedge clk) disable iff (cyc > END) a[+] |-> c |=> b) ++n_pass1;
  else ++n_fail1;
  cover1: cover property (@(posedge clk) disable iff (cyc > END) a[+] |-> c |=> b) ++n_cover1;
  assert property (@(posedge clk) disable iff (cyc > END) a[*2:$] |-> c |-> b) ++n_pass2;
  else ++n_fail2;
  cover2: cover property (@(posedge clk) disable iff (cyc > END) a[*2:$] |-> c |-> b) ++n_cover2;
  assert property (@(posedge clk) disable iff (cyc > END) (a[+] ##1 c) |-> c |-> b) ++n_pass3;
  else ++n_fail3;
  cover3: cover property (@(posedge clk) disable iff (cyc > END) (a[+] ##1 c) |-> c |-> b)
    ++n_cover3;
  assert property (@(posedge clk) disable iff (cyc > END) a[+] |=> c |-> b) ++n_pass4;
  else ++n_fail4;
  cover4: cover property (@(posedge clk) disable iff (cyc > END) a[+] |=> c |-> b) ++n_cover4;
  // The empty match of dc[*0:1] starts no consequent, so each attempt passes, vacuously
  assert property (@(posedge clk) disable iff (cyc > END) da[+] |=> dc[*0:1] |-> db)
  else ++n_fail_empty;

  initial begin
    $assertvacuousoff(0, cover0);
    $assertvacuousoff(0, cover1);
    $assertvacuousoff(0, cover2);
    $assertvacuousoff(0, cover3);
    $assertvacuousoff(0, cover4);
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    run <= run != 0 ? run - 1 : crc[0] ? int'(crc[20:16]) : 0;
    if (cyc <= END + 1) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
    end
    if (cyc == END + 3) begin
      automatic int p[5] = '{0, 0, 0, 0, 0}, e[5] = '{0, 0, 0, 0, 0}, v[5] = '{0, 0, 0, 0, 0};
      // Count the outcomes of the attempts started on cycle s decided by END: a fail on
      // the first failing consequent, else a pass where the run of a ends, as the
      // antecedent matches no more, nonvacuous if a consequent was
      for (int s = 0; s <= END; ++s) begin
        for (int i = 0; i < 5; ++i) begin
          automatic int k = s;
          automatic bit failed = 0, pending = 0, nonvac = 0;
          if (!ha[s]) begin
            ++p[i];
            continue;
          end
          while (k <= END && ha[k]) begin
            // The end of a match of the antecedent, and the tick its consequent checks b
            automatic int m = i >= 3 ? k + 1 : k;
            automatic bit ends = i == 3 ? hc[k + 1] : i != 2 || k > s;
            automatic int d = i == 1 ? m + 1 : m;
            if (ends && hc[m]) begin
              if (d > END) begin
                pending = 1;
                break;
              end
              if (!hb[d]) begin
                failed = 1;
                break;
              end
              nonvac = 1;
            end
            ++k;
          end
          if (failed) begin
            ++e[i];
          end else if (!pending && k <= END) begin
            ++p[i];
            if (nonvac) ++v[i];
          end
        end
      end
      `checkd(n_pass0, p[0]);
      `checkd(n_fail0, e[0]);
      `checkd(n_cover0, v[0]);
      `checkd(n_pass1, p[1]);
      `checkd(n_fail1, e[1]);
      `checkd(n_cover1, v[1]);
      `checkd(n_pass2, p[2]);
      `checkd(n_fail2, e[2]);
      `checkd(n_cover2, v[2]);
      `checkd(n_pass3, p[3]);
      `checkd(n_fail3, e[3]);
      `checkd(n_cover3, v[3]);
      `checkd(n_pass4, p[4]);
      `checkd(n_fail4, e[4]);
      `checkd(n_cover4, v[4]);
      `checkd(n_fail_empty, 0);
      // The models on this stimulus
      `checkd(p[0], 115);
      `checkd(e[0], 185);
      `checkd(v[0], 44);
      `checkd(v[1], 86);
      `checkd(v[2], 42);
      `checkd(v[3], 57);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
