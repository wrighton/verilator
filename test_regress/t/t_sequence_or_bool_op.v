// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// A sequence 'or' with an operand that is an 'and', 'intersect' or 'within' of booleans fails
// where neither operand matches, as with the logical 'and' (IEEE 1800-2023 16.9.5-16.9.7,
// 16.9.10): each check is the number of attempts failing on each tick.
module t (
    input clk
);
  localparam int NPROP = 8;
  localparam int END = 100;
  int cyc = 0;
  int tick = 0;  // cyc of the tick an action runs on
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[1];
  wire b = crc[9] | crc[11];
  wire c = crc[13] | crc[14];
  int got[NPROP][END + 4];
  int exp[NPROP][END + 4];

  function automatic void count(int i);
    ++got[i][tick];
  endfunction

  // verilog_format: off
  assert property (@(posedge clk) disable iff (cyc > END) c |=> ((a ##1 b) or (c and a))) else count(0);
  assert property (@(posedge clk) disable iff (cyc > END) c |=> ((a ##1 b) or (c within a))) else count(1);
  assert property (@(posedge clk) disable iff (cyc > END) c |=> ((a ##1 b) or (c intersect a))) else count(2);
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b) or (c within a)) else count(3);
  assert property (@(posedge clk) disable iff (cyc > END) c |-> (a or (c within a))) else count(4);
  assert property (@(posedge clk) disable iff (cyc > END) a or (c within b)) else count(5);
  assert property (@(posedge clk) disable iff (cyc > END) c |-> (((a ##1 b) or (c and a)) or b)) else count(6);
  assert property (@(posedge clk) disable iff (cyc > END) b or ((a ##1 b) or (c and a))) else count(7);
  // verilog_format: on

  bit ha[END + 4], hb[END + 4], hc[END + 4];
  always @(negedge clk) tick <= cyc;
  always @(posedge clk) begin
    if (cyc <= END + 2) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 3) begin
      for (int s = 0; s < END - 2; ++s) begin
        // An 'or' with a sequence fails on its last tick, when the sequence cannot match
        if (hc[s] && !(hc[s + 1] && ha[s + 1]) && !(ha[s + 1] && hb[s + 2])) begin
          ++exp[0][ha[s + 1] ? s + 2 : s + 1];
          ++exp[1][ha[s + 1] ? s + 2 : s + 1];
          ++exp[2][ha[s + 1] ? s + 2 : s + 1];
        end
        if (!(hc[s] && ha[s]) && !(ha[s] && hb[s + 1])) ++exp[3][ha[s] ? s + 1 : s];
        if (hc[s] && !ha[s]) ++exp[4][s];
        if (!ha[s] && !(hc[s] && hb[s])) ++exp[5][s];
        if (hc[s] && !(hc[s] && ha[s]) && !hb[s] && !(ha[s] && hb[s + 1])) ++exp[6][ha[s] ? s + 1 : s];
        if (!hb[s] && !(hc[s] && ha[s]) && !(ha[s] && hb[s + 1])) ++exp[7][ha[s] ? s + 1 : s];
      end
      for (int i = 0; i < NPROP; ++i) begin
        for (int s = 0; s < END - 2; ++s) `checkd(got[i][s], exp[i][s]);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
