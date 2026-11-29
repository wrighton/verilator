// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// Sequence operators of booleans that are the whole property, under 'not's, fail on the ticks
// where the logical operators do, as do those of an operand of an implication, which keep
// their lowering (IEEE 1800-2023 16.9.5-16.9.7, 16.9.10): each check is the number of attempts
// failing on each tick.
module t (
    input clk
);
  localparam int NPROP = 6;
  localparam int END = 100;
  int cyc = 0;
  int tick = 0;  // cyc of the tick an action runs on
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[1];
  wire b = crc[9] ^ crc[11];
  wire c = crc[13] & crc[14];
  wire g = crc[21] | crc[22];
  int got[NPROP][END + 2];
  int exp[NPROP][END + 2];

  function automatic void count(int i);
    ++got[i][tick];
  endfunction

  // verilog_format: off
  assert property (@(posedge clk) disable iff (cyc > END) not (a and (g or (a and b)))) else count(0);
  assert property (@(posedge clk) disable iff (cyc > END) not (not (b and (a and g)))) else count(1);
  assert property (@(posedge clk) disable iff (cyc > END) c |-> (a and (b or g))) else count(2);
  assert property (@(posedge clk) disable iff (cyc > END) (a and b) |-> g) else count(3);
  assert property (@(posedge clk) disable iff (cyc > END) not (b intersect (a and g))) else count(4);
  assert property (@(posedge clk) disable iff (cyc > END) (a within b) |=> c) else count(5);
  // verilog_format: on

  bit ha[END + 2], hb[END + 2], hc[END + 2], hg[END + 2];
  always @(negedge clk) tick <= cyc;
  always @(posedge clk) begin
    if (cyc <= END) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      hg[cyc] = g;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 1) begin
      for (int s = 0; s < END; ++s) begin
        if (ha[s] && (hg[s] || (ha[s] && hb[s]))) ++exp[0][s];
        if (!(hb[s] && ha[s] && hg[s])) ++exp[1][s];
        if (hc[s] && !(ha[s] && (hb[s] || hg[s]))) ++exp[2][s];
        if (ha[s] && hb[s] && !hg[s]) ++exp[3][s];
        if (hb[s] && ha[s] && hg[s]) ++exp[4][s];
        if (ha[s] && hb[s] && !hc[s + 1]) ++exp[5][s + 1];
      end
      for (int i = 0; i < NPROP; ++i) begin
        for (int s = 0; s < END; ++s) `checkd(got[i][s], exp[i][s]);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
