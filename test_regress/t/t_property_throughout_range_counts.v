// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Failures of an implication whose consequent has a throughout after a range delay, against a
// model of each attempt (IEEE 1800-2023 16.9.9, 16.12.7)

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [15:0] lfsr = 16'hace1;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
  end
  wire b = lfsr[0] & lfsr[4];
  wire c = lfsr[2] | (lfsr[7] & lfsr[8]);
  wire d = lfsr[5] | lfsr[9];

  // One attempt: the guard fails for candidate ##0 only, and candidate ##1 matches
  bit b1 = 0, g1 = 1, c1 = 0;
  int fails1 = 0;
  assert property (@(posedge clk) b1 |-> ##[0:1] (g1 throughout c1 [* 2]))
  else fails1++;
  initial begin
    repeat (4) @(negedge clk);
    {b1, g1, c1} = 3'b101;
    @(negedge clk);
    {b1, g1, c1} = 3'b011;
  end

  localparam int END = 60;
  int fails2 = 0, fails3 = 0;
  assert property (@(posedge clk) disable iff (cyc > END) b |-> ##[0:1] (d throughout c))
  else fails2++;
  assert property (@(posedge clk) disable iff (cyc > END) b |-> ##[1:2] (d throughout c [* 1:2]))
  else fails3++;
  bit hb[END + 1], hc[END + 1], hd[END + 1];
  always @(posedge clk) begin
    if (cyc <= END) begin
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
    end
  end

  initial begin
    repeat (END + 4) @(posedge clk);
    #1;
    begin : chk
      // An attempt at s fails when neither candidate matches, unless disabled before
      automatic int expected2 = 0, expected3 = 0;
      for (int s = 0; s < END; ++s) begin
        if (hb[s] && !(hc[s] && hd[s]) && !(hc[s+1] && hd[s+1])) ++expected2;
      end
      for (int s = 0; s + 2 <= END; ++s) begin
        if (hb[s] && !(hc[s+1] && hd[s+1]) && !(hc[s+2] && hd[s+2])) ++expected3;
      end
      `checkd(expected2, 5);
      `checkd(fails1, 0);
      `checkd(fails2, expected2);
      `checkd(fails3, expected3);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
