// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Failures of implications whose antecedent waits in a goto repetition, on each tick, against a
// model of each attempt: attempts waiting together for the second 'a' each fail on their own
// (IEEE 1800-2023 16.12.7), also under 'not not', which is its operand (16.12.3)
module t (
    input clk
);
  localparam int NPROP = 4;
  localparam int END = 100;
  int cyc = 0;
  int tick = 0;  // cyc of the tick an action runs on
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] & crc[1];
  wire b = crc[9] | crc[11];
  wire c = crc[13] | crc[14] | crc[15];

  int gotf[NPROP][END + 8], expf[NPROP][END + 8];
  function automatic void fail(int i);
    if (tick < END + 8) ++gotf[i][tick];
  endfunction

  // verilog_format: off
  assert property (@(posedge clk) disable iff (cyc > END) a [-> 2] |=> c) else fail(0);
  assert property (@(posedge clk) disable iff (cyc > END) (b ##1 a [-> 2]) |=> c) else fail(1);
  assert property (@(posedge clk) disable iff (cyc > END) a [-> 2] |=> (c ##1 b)) else fail(2);
  assert property (@(posedge clk) disable iff (cyc > END) a [-> 2] |=> not not (c ##1 b)) else fail(3);
  // verilog_format: on

  bit ha[END + 8], hb[END + 8], hc[END + 8];
  // The tick of the second 'a' from tick s, if before the end of the history
  function automatic int nthA(int s);
    for (int t = s, n = 0; t < END + 5; ++t) begin
      if (ha[t] && ++n == 2) return t;
    end
    return -1;
  endfunction
  always @(negedge clk) tick <= cyc;
  always @(posedge clk) begin
    if (cyc < END + 8) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  always @(negedge clk) begin
    if (cyc == END + 6) begin
      automatic int total = 0;
      for (int s = 0; s < END; ++s) begin
        automatic int m = nthA(s);
        // Failures on ticks the disable holds are cancelled
        if (m >= 0 && m + 1 <= END && !hc[m + 1]) ++expf[0][m + 1];
        for (int i = 2; i <= 3; ++i) begin
          if (m >= 0 && m + 1 <= END && !hc[m + 1]) ++expf[i][m + 1];
          else if (m >= 0 && m + 2 <= END && !hb[m + 2]) ++expf[i][m + 2];
        end
        m = hb[s] ? nthA(s + 1) : -1;
        if (m >= 0 && m + 1 <= END && !hc[m + 1]) ++expf[1][m + 1];
      end
      for (int i = 0; i < NPROP; ++i) begin
        for (int k = 0; k < END + 8; ++k) begin
          `checkd(gotf[i][k], expf[i][k]);
          total += expf[i][k];
        end
      end
      // So the checks above are exercised, with attempts failing together
      `checkd(total, 67);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
