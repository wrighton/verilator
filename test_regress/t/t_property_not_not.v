// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// 'not not p' is p (IEEE 1800-2023 16.12.3), also in its vacuous successes, which run the pass
// action (16.14.8): each pair of rows is checked tick by tick to agree
module t;
  bit clk = 0;
  always #5 clk = ~clk;
  localparam int END = 60;
  localparam int CYCLES = END + 10;
  localparam int ROWS = 12;

  int cyc = 0;
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;

  wire a = crc[0] && crc[1];
  wire b = crc[4] || crc[5];
  wire c = crc[8] || crc[9];

  int passes[ROWS][CYCLES];
  int fails[ROWS][CYCLES];

`define ROW(r, prop) \
  assert property (@(posedge clk) disable iff (cyc > END) prop) passes[r][$sampled(cyc)]++; \
  else fails[r][$sampled(cyc)]++;

  `ROW(0, a |=> b)
  `ROW(1, not (not (a |=> b)))
  `ROW(2, a |-> b [* 2])
  `ROW(3, not (not (a |-> b [* 2])))
  `ROW(4, a |=> (b ##1 c))
  `ROW(5, not not (a |=> (b ##1 c)))
  `ROW(6, not (a |=> b))
  `ROW(7, not (not (not (a |=> b))))
  `ROW(8, a #=# b)
  `ROW(9, not (not (a #=# b)))
  // A boolean under two 'not's
  `ROW(10, a)
  `ROW(11, not (not a))

  int vacuous = 0;
  int vacuousPasses;
  always @(posedge clk) begin
    if (cyc <= END && !a) ++vacuous;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    cyc <= cyc + 1;
    if (cyc == CYCLES - 1) begin
      for (int r = 0; r < ROWS; r += 2) begin
        for (int t = 0; t < CYCLES; ++t) begin
          `checkd(passes[r + 1][t], passes[r][t]);
          `checkd(fails[r + 1][t], fails[r][t]);
        end
      end
      // The vacuous successes of row 1 run its pass action
      vacuousPasses = 0;
      for (int t = 0; t < CYCLES; ++t) vacuousPasses += passes[1][t];
      if (vacuousPasses < vacuous) `checkd(vacuousPasses, vacuous);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
