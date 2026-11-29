// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A 'within' of operands of one tick holds on one tick where both hold (IEEE 1800-2023
// 16.9.10): each check is the number of attempts failing, or for the cover matching, on each
// tick, against the values of that tick. An inner operand longer than the outer never matches.
module t;
  localparam int N = 300;

  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0];
  wire b = crc[5];
  wire c = crc[9];
  wire d = crc[13];
  wire e = crc[21];

  // Count of the attempts failing, or for the cover matching, on each tick
  int got[11][N];
  function automatic void count(int i);
    if (cyc > 0 && cyc <= N) ++got[i][cyc-1];
  endfunction
  // verilator lint_off NEVERMATCH
  assert property (@(posedge clk) c within b) else count(0);
  assert property (@(posedge clk) b within (d or e)) else count(1);
  assert property (@(posedge clk) (a ##1 c) within b) else count(3);
  cover property (@(posedge clk) c within b) count(4);
  assert property (@(posedge clk) (c [* 1]) within b) else count(5);
  assert property (@(posedge clk) (a ##0 b) within e) else count(6);
  assert property (@(posedge clk) (a ##0 b) within (c or d)) else count(7);
  assert property (@(posedge clk) (c or d) within (a ##0 b)) else count(8);
  assert property (@(posedge clk) (a and b) within (c or (d ##0 e))) else count(9);
  assert property (@(posedge clk) ((a or b) intersect c) within (d or e)) else count(10);
  // verilator lint_on NEVERMATCH

  bit ha[N], hb[N], hc[N], hd[N], he[N];
  always @(posedge clk) begin
    if (cyc < N) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
      he[cyc] = e;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  always @(negedge clk) begin
    if (cyc == N) begin
      int exp[11][N];
      for (int i = 0; i < 11; ++i) for (int s = 0; s < N; ++s) exp[i][s] = 0;
      for (int s = 0; s < N - 1; ++s) begin
        if (!(hc[s] && hb[s])) ++exp[0][s];
        if (!(hb[s] && (hd[s] || he[s]))) ++exp[1][s];
        ++exp[3][s];
        if (hc[s] && hb[s]) ++exp[4][s];
        if (!(hc[s] && hb[s])) ++exp[5][s];
        if (!(ha[s] && hb[s] && he[s])) ++exp[6][s];
        if (!(ha[s] && hb[s] && (hc[s] || hd[s]))) ++exp[7][s];
        if (!(ha[s] && hb[s] && (hc[s] || hd[s]))) ++exp[8][s];
        if (!(ha[s] && hb[s] && (hc[s] || (hd[s] && he[s])))) ++exp[9][s];
        if (!((ha[s] || hb[s]) && hc[s] && (hd[s] || he[s]))) ++exp[10][s];
      end
      // The attempts of the last tick, still running for row 2, are not compared
      for (int i = 0; i < 11; ++i) for (int s = 0; s < N - 1; ++s) `checkd(got[i][s], exp[i][s]);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
