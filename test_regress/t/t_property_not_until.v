// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// 'not p' passes where p fails and fails where p passes (IEEE 1800-2023 16.12.3), also for an
// until property, and fails where p succeeds vacuously: each row is checked tick by tick
// against the attempts of its operand
module t;
  bit clk = 0;
  always #5 clk = ~clk;
  localparam int END = 80;
  localparam int CYCLES = END + 20;
  localparam int ROWS = 8;

  int cyc = 0;
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;

  wire a = crc[0] && crc[1];
  wire b = crc[4] || crc[5] || crc[6];
  wire c = crc[8] && crc[9];

  bit ha[CYCLES], hb[CYCLES], hc[CYCLES];
  int passes[ROWS][CYCLES];
  int fails[ROWS][CYCLES];

`define ROW(r, prop) \
  assert property (@(posedge clk) disable iff (cyc > END) prop) passes[r][$sampled(cyc)]++; \
  else fails[r][$sampled(cyc)]++;

  `ROW(0, not (b until c))
  `ROW(1, not (b until_with c))
  `ROW(2, not (b s_until c))
  `ROW(3, not (b s_until_with c))
  `ROW(4, not (not (b until c)))
  // Implications, failing the negation where they succeed vacuously
  `ROW(5, not (a |=> c))
  `ROW(6, not (a |-> b [* 2]))
  `ROW(7, not (a |-> b))

  // Known limit: an attempt of a negated weak until still pending at the end of simulation
  // reports nothing, where under the neutral reading of a finite run (IEEE 1800-2023 F.5.3)
  // the until holds, so the negation fails
  bit hold = 1, never = 0;
  int eosFails = 0;
  assert property (@(posedge clk) not (hold until never)) else ++eosFails;
  final `checkd(eosFails, 0);
  // At the end of simulation only failures are reported: an attempt of a negated strong until
  // still pending there holds, as the until fails, so it runs no action (no line in the output)
  assert property (@(posedge clk) not (hold s_until never)) $display("EOS_NOT_S_UNTIL_PASS");
  else $display("EOS_NOT_S_UNTIL_FAIL");
  assert property (@(posedge clk) not (hold s_until_with never))
    $display("EOS_NOT_S_UNTIL_WITH_PASS");
  else $display("EOS_NOT_S_UNTIL_WITH_FAIL");

  // The tick an attempt from s of 'b until c' (withp: until_with) is decided, and whether it
  // holds; -1 if it is not decided by END
  function automatic int untilEnd(int s, bit withp, output bit holds);
    for (int t = s; t <= END; ++t) begin
      if (withp ? hb[t] && hc[t] : hc[t]) begin
        holds = 1;
        return t;
      end
      if (!hb[t]) begin
        holds = 0;
        return t;
      end
    end
    holds = 0;
    return -1;
  endfunction

  always @(posedge clk) begin
    if (cyc < CYCLES) begin
      ha[cyc] <= a;
      hb[cyc] <= b;
      hc[cyc] <= c;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == CYCLES - 1) begin
      int expPasses[ROWS][CYCLES];
      int expFails[ROWS][CYCLES];
      expPasses = '{default: '{default: 0}};
      expFails = '{default: '{default: 0}};
      for (int s = 0; s <= END; ++s) begin
        bit holds;
        int t;
        for (int r = 0; r < 4; ++r) begin
          // Rows 0 and 2, 1 and 3 decide alike before the end
          t = untilEnd(s, r % 2 == 1, holds);
          if (t >= 0) begin
            if (holds) ++expFails[r][t];
            else ++expPasses[r][t];
          end
        end
        t = untilEnd(s, 0, holds);
        if (t >= 0) begin
          if (holds) ++expPasses[4][t];
          else ++expFails[4][t];
        end
        // An implication that holds, also vacuously, fails its negation, on the tick it holds
        if (!ha[s]) begin
          ++expFails[5][s];
          ++expFails[6][s];
          ++expFails[7][s];
        end else begin
          if (s + 1 <= END) begin
            if (hc[s + 1]) ++expFails[5][s + 1];
            else ++expPasses[5][s + 1];
          end
          if (!hb[s]) ++expPasses[6][s];
          else if (s + 1 <= END) begin
            if (hb[s + 1]) ++expFails[6][s + 1];
            else ++expPasses[6][s + 1];
          end
          if (hb[s]) ++expFails[7][s];
          else ++expPasses[7][s];
        end
      end
      for (int r = 0; r < ROWS; ++r) begin
        for (int t = 0; t <= END; ++t) begin
          if (passes[r][t] != expPasses[r][t] || fails[r][t] != expFails[r][t]) begin
            $write("row %0d tick %0d\n", r, t);
            `checkd(passes[r][t], expPasses[r][t]);
            `checkd(fails[r][t], expFails[r][t]);
          end
        end
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
