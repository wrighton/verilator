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

// A disabled attempt of an implication with a nonconsecutive repetition antecedent neither
// passes nor fails (IEEE 1800-2023 16.12): one starting while the disable condition holds, or
// running on a tick it holds, also on the first or last tick of the window of matches. a[=N]
// matches on the tick of the Nth a and on each tick after it until the next a (16.9.2), and
// the consequent must hold after each match (16.12.7). The passes and failures on each tick
// are checked against a model of each attempt.
module t (
    input clk
);

  int cyc;
  reg [63:0] crc;

  // Derive signals from non-adjacent CRC bits to avoid LFSR shift correlation
  wire a = crc[0];
  wire c = crc[8];
  wire d = crc[12];
  wire dis = crc[20] & crc[23];

  // Failures up to LAST are counted on each tick
  localparam int LAST = 90;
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
  // window of matches is open, also counting the attempts disabled while counting, on the
  // first tick of the window, on the tick closing it, and else in it
  localparam int MAXA = 128;
  int cnt_d[3][MAXA], exp_pass_d[3][LAST + 1], exp_fail_d[3][LAST + 1];
  bit win_d[3][MAXA], first_d[3][MAXA], live_d[3][MAXA];
  int disabled_d[4];
  int npass_d = 0, nfail_d = 0;
  function automatic bit rhs_d(int i);
    return i == 2 ? d : c;
  endfunction
  always @(posedge clk) begin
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
    end
  end

  always @(posedge clk) begin
`ifdef TEST_VERBOSE
    $write("[%0t] cyc==%0d crc=%x a=%b c=%b d=%b dis=%b\n", $time, cyc, crc, a, c, d, dis);
`endif
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 0) begin
      crc <= 64'h5aef0c8d_d70a4497;
    end
    else if (cyc == 99) begin
      `checkh(crc, 64'hc77bb9b3784ea091);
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
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
