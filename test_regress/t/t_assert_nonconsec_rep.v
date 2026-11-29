// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  int cyc;
  reg [63:0] crc;

  // Derive signals from non-adjacent CRC bits to avoid LFSR shift correlation
  wire a = crc[0];
  wire b = crc[4];
  wire c = crc[8];
  wire d = crc[12];
  wire dis = crc[20] & crc[23];

  int count_fail1 = 0;
  int count_fail2 = 0;
  int count_fail3 = 0;
  int count_fail4 = 0;
  int count_pass5 = 0;
  int count_fail5 = 0;
  int count_pass6 = 0;
  int count_fail6 = 0;

  // a[=N] matches on the tick of the Nth a and on each tick after it until the next a (IEEE
  // 1800-2023 16.9.2), and the consequent must hold after each match, so an attempt fails at
  // the first that does not, once (16.12.7). Failures up to LAST are counted on each tick.
  localparam int LAST = 90;
  int fail1[LAST + 1], fail2[LAST + 1], fail3[LAST + 1];

  // Test: a[=2] |-> b (overlapping implication, 2 non-consecutive occurrences)
  assert property (@(posedge clk) a [= 2] |-> b)
  else if ($sampled(cyc) <= LAST) ++fail1[$sampled(cyc)];

  // Test: a[=1] |-> c (single occurrence, overlapping)
  assert property (@(posedge clk) a [= 1] |-> c)
  else if ($sampled(cyc) <= LAST) ++fail2[$sampled(cyc)];

  // Test: a[=3] |=> d (3 occurrences, non-overlapping implication)
  assert property (@(posedge clk) a [= 3] |=> d)
  else if ($sampled(cyc) <= LAST) ++fail3[$sampled(cyc)];

  // A disabled attempt neither passes nor fails (IEEE 1800-2023 16.12): one starting while dis
  // holds, or running on a tick it holds, also on the first or last tick of its window
  int pass_d[3][LAST + 1], fail_d[3][LAST + 1];
  assert property (@(posedge clk) disable iff (dis) a [= 1] |-> c)
  begin
    if ($sampled(cyc) <= LAST) ++pass_d[0][$sampled(cyc)];
  end else if ($sampled(cyc) <= LAST) ++fail_d[0][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (dis) a [= 1] |=> c)
  begin
    if ($sampled(cyc) <= LAST) ++pass_d[1][$sampled(cyc)];
  end else if ($sampled(cyc) <= LAST) ++fail_d[1][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (dis) a [= 2] |=> d)
  begin
    if ($sampled(cyc) <= LAST) ++pass_d[2][$sampled(cyc)];
  end else if ($sampled(cyc) <= LAST) ++fail_d[2][$sampled(cyc)];

  // Model of each attempt of the three above: the occurrences of a so far, and whether the
  // window of matches is open
  localparam int MAXA = 128;
  int cnt1[MAXA], cnt2[MAXA], cnt3[MAXA];
  bit win1[MAXA], win2[MAXA], win3[MAXA], live1[MAXA], live2[MAXA], live3[MAXA];
  int exp1[LAST + 1], exp2[LAST + 1], exp3[LAST + 1];
  // And of each attempt of the disabled ones, also counting the attempts disabled while
  // counting, on the first tick of the window, on the tick closing it, and else in it
  int cnt_d[3][MAXA], exp_pass_d[3][LAST + 1], exp_fail_d[3][LAST + 1];
  bit win_d[3][MAXA], first_d[3][MAXA], live_d[3][MAXA];
  int disabled_d[4];
  int npass_d = 0, nfail_d = 0;
  function automatic bit rhs_d(int i);
    return i == 2 ? d : c;
  endfunction
  always @(posedge clk) begin
    if (cyc < MAXA) begin
      live1[cyc] = 1;
      live2[cyc] = 1;
      live3[cyc] = 1;
    end
    if (cyc < MAXA && !dis) begin
      for (int i = 0; i < 3; ++i) live_d[i][cyc] = 1;
    end
    for (int k = 0; k <= cyc && k < MAXA; ++k) begin
      for (int i = 0; i < 3; ++i) begin
        // i == 0 is overlapped and closes the window before checking; the others check the
        // consequent of the last match on the closing tick
        automatic int n = i == 2 ? 2 : 1;
        if (!live_d[i][k]) continue;
        if (k < cyc && dis) begin
          live_d[i][k] = 0;
          if (cyc <= LAST) begin
            if (!win_d[i][k]) ++disabled_d[a && cnt_d[i][k] + 1 == n && i == 0 ? 1 : 0];
            else if (first_d[i][k]) ++disabled_d[1];
            else if (a) ++disabled_d[2];
            else ++disabled_d[3];
          end
          continue;
        end
        if (win_d[i][k]) begin
          first_d[i][k] = 0;
          if (i == 0 && a) begin
            if (cyc <= LAST) ++exp_pass_d[i][cyc];
            live_d[i][k] = 0;
          end else if (!rhs_d(i)) begin
            if (cyc <= LAST) ++exp_fail_d[i][cyc];
            live_d[i][k] = 0;
          end else if (a) begin
            if (cyc <= LAST) ++exp_pass_d[i][cyc];
            live_d[i][k] = 0;
          end
        end else if (a && ++cnt_d[i][k] == n) begin
          if (i == 0) begin
            if (!rhs_d(i)) begin
              if (cyc <= LAST) ++exp_fail_d[i][cyc];
              live_d[i][k] = 0;
            end
          end else begin
            first_d[i][k] = 1;
          end
          win_d[i][k] = 1;
        end
      end
      // a[=2] |-> b: b is checked on the tick of the second a and until the next a
      if (live1[k]) begin
        if (win1[k] && a) begin
          live1[k] = 0;
        end else begin
          if (!win1[k] && a && ++cnt1[k] == 2) win1[k] = 1;
          if (win1[k] && !b) begin
            if (cyc <= LAST) ++exp1[cyc];
            live1[k] = 0;
          end
        end
      end
      // a[=1] |-> c
      if (live2[k]) begin
        if (win2[k] && a) begin
          live2[k] = 0;
        end else begin
          if (!win2[k] && a && ++cnt2[k] == 1) win2[k] = 1;
          if (win2[k] && !c) begin
            if (cyc <= LAST) ++exp2[cyc];
            live2[k] = 0;
          end
        end
      end
      // a[=3] |=> d: d is checked the tick after the third a and each match after it, the last
      // on the tick of the next a
      if (live3[k]) begin
        if (win3[k]) begin
          if (!d) begin
            if (cyc <= LAST) ++exp3[cyc];
            live3[k] = 0;
          end else if (a) begin
            live3[k] = 0;
          end
        end else if (a && ++cnt3[k] == 3) begin
          win3[k] = 1;
        end
      end
    end
  end

  // Test: standalone nonconsec rep (no implication)
  assert property (@(posedge clk) b [= 2])
  else count_fail4 <= count_fail4 + 1;

  // Test: nonconsec rep as consequent of an overlapping implication (#8612).
  // The antecedent holds every cycle, so no attempt is vacuous. Passes use a
  // blocking increment, as several attempts can pass on the same edge.
  assert property (@(posedge clk) cyc >= 0 |-> b [= 2]) count_pass5++;
  else count_fail5 <= count_fail5 + 1;

  // Test: nonconsec rep as consequent of a non-overlapping implication
  assert property (@(posedge clk) cyc >= 0 |=> d [= 2]) count_pass6++;
  else count_fail6 <= count_fail6 + 1;

  always @(posedge clk) begin
`ifdef TEST_VERBOSE
    $write("[%0t] cyc==%0d crc=%x a=%b b=%b c=%b d=%b\n", $time, cyc, crc, a, b, c, d);
`endif
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 0) begin
      crc <= 64'h5aef0c8d_d70a4497;
    end
    else if (cyc == 99) begin
      `checkh(crc, 64'hc77bb9b3784ea091);
      for (int k = 0; k <= LAST; ++k) begin
        `checkd(fail1[k], exp1[k]);
        `checkd(fail2[k], exp2[k]);
        `checkd(fail3[k], exp3[k]);
        count_fail1 += fail1[k];
        count_fail2 += fail2[k];
        count_fail3 += fail3[k];
      end
      `checkd(count_fail1, 59);
      `checkd(count_fail2, 58);
      `checkd(count_fail3, 50);
      for (int i = 0; i < 3; ++i) begin
        for (int k = 0; k <= LAST; ++k) begin
          `checkd(pass_d[i][k], exp_pass_d[i][k]);
          `checkd(fail_d[i][k], exp_fail_d[i][k]);
          npass_d += exp_pass_d[i][k];
          nfail_d += exp_fail_d[i][k];
        end
      end
      // Actions and disabled attempts expected, so each case above is exercised
      `checkd(npass_d, 28);
      `checkd(nfail_d, 67);
      `checkd(disabled_d[0], 59);
      `checkd(disabled_d[1], 23);
      `checkd(disabled_d[2], 7);
      `checkd(disabled_d[3], 11);
      `checkd(count_fail4, 0);
      `checkd(count_pass5, 91);
      `checkd(count_fail5, 0);
      `checkd(count_pass6, 96);
      `checkd(count_fail6, 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
