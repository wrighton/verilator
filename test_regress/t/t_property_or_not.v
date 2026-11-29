// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A property 'or' or 'and' of a 'not' of an overlapped implication of booleans, and of a
// boolean, such an implication, or a 'not' of one, or an 'and' of such 'not's with booleans or
// a sequence 'or' of booleans, or an 'or' of booleans and one such 'not', fails where its
// operands do (IEEE 1800-2023 16.12.3-16.12.5): each check is the number of attempts failing on
// each tick.
module t;
  localparam int N = 300;
  localparam int NPROP = 11;

  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0];
  wire b = crc[5] | crc[7];
  wire c = crc[9];
  wire d = crc[13];
  wire e = crc[21];
  wire g = crc[30] & crc[31];

  int got[NPROP][N];
  function automatic void count(int i);
    if (cyc > 0 && cyc <= N) ++got[i][cyc-1];
  endfunction
  assert property (@(posedge clk) g or (not (c |-> b))) else count(0);
  assert property (@(posedge clk) (not (c |-> b)) or g) else count(1);
  assert property (@(posedge clk) (e |-> b) or (not (c |-> b))) else count(2);
  assert property (@(posedge clk) (e ##1 b) or (not (not c))) else count(3);
  assert property (@(posedge clk) g and (not (c |-> b))) else count(4);
  assert property (@(posedge clk) (not (c |-> b)) and (not (d |-> e))) else count(5);
  assert property (@(posedge clk) (e |-> b) and (not (c |-> b))) else count(6);
  assert property (@(posedge clk) g or ((not (c |-> b)) and d)) else count(7);
  assert property (@(posedge clk) (a or e) and (not (c |-> d))) else count(8);
  assert property (@(posedge clk) (g or (not (c |-> b))) or d) else count(9);
  assert property (@(posedge clk) ((not g) or (not (not (c |-> b)))) or d) else count(10);

  bit ha[N+2], hb[N+2], hc[N+2], hd[N+2], he[N+2], hg[N+2];
  always @(posedge clk) begin
    if (cyc < N + 2) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
      he[cyc] = e;
      hg[cyc] = g;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  always @(negedge clk) begin
    if (cyc == N) begin
      int exp[NPROP][N];
      for (int i = 0; i < NPROP; ++i) for (int s = 0; s < N; ++s) exp[i][s] = 0;
      for (int s = 0; s < N - 1; ++s) begin
        // 'not (c |-> b)' holds on its tick where c && !b
        if (!hg[s] && !(hc[s] && !hb[s])) begin
          ++exp[0][s];
          ++exp[1][s];
        end
        if (he[s] && !hb[s] && !hc[s]) ++exp[2][s];
        if (!hc[s]) begin
          if (!he[s]) ++exp[3][s];
          else if (!hb[s+1]) ++exp[3][s+1];
        end
        if (!(hg[s] && hc[s] && !hb[s])) ++exp[4][s];
        if (!(hc[s] && !hb[s] && hd[s] && !he[s])) ++exp[5][s];
        if (!((!he[s] || hb[s]) && hc[s] && !hb[s])) ++exp[6][s];
        if (!(hg[s] || (hc[s] && !hb[s] && hd[s]))) ++exp[7][s];
        if (!((ha[s] || he[s]) && hc[s] && !hd[s])) ++exp[8][s];
        if (!(hg[s] || (hc[s] && !hb[s]) || hd[s])) ++exp[9][s];
        if (!(!hg[s] || !hc[s] || hb[s] || hd[s])) ++exp[10][s];
      end
      // The attempts of the last tick may still be running
      for (int i = 0; i < NPROP; ++i) for (int s = 0; s < N - 1; ++s) `checkd(got[i][s], exp[i][s]);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
