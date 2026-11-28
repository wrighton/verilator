// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// IEEE 1800-2023 16.5, 9.4.2.1: an event expression with 'or' as the clocking
// event of an assertion; each is compared with a model ticking on either edge.
module t;
  bit clk = 0, clk2 = 0;
  always #5 clk = ~clk;
  always #7 clk2 = ~clk2;

  int unsigned crc = 32'h1;
  bit a, b;
  int cyc = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[30:0], crc[31] ^ crc[21] ^ crc[1] ^ crc[0]};
    a <= crc[0];
    b <= crc[2] | crc[4];
    if (cyc == 60) $finish;
  end

  int fails1 = 0, fails2 = 0, fails3 = 0, fails4 = 0, fails5 = 0;
  assert property (@(posedge clk or posedge clk2) a |-> b)
  else fails1++;
  assert property (@(posedge clk or posedge clk2) a |-> ##1 b)
  else fails2++;
  assert property (@(posedge clk, posedge clk2) a |-> b)
  else fails3++;
  assert property (@(posedge clk or posedge clk2) disable iff (cyc < 2) a |-> b)
  else fails4++;
  property p_or;
    @(posedge clk or posedge clk2) a |-> b;
  endproperty
  assert property (p_or)
  else fails5++;

  // Model: a and b change only in the NBA region, so read on either edge they are the sampled
  // values of that tick
  int exp1 = 0, exp2 = 0, exp4 = 0;
  bit a_prev = 0;
  always @(posedge clk or posedge clk2) begin
    if (a && !b) ++exp1;
    if (a_prev && !b) ++exp2;
    if (!(cyc < 2) && a && !b) ++exp4;
    a_prev = a;
  end

  // Counts read in final (Postponed) to avoid same-timestep races.
  final begin
    `checkd(fails1, exp1);
    `checkd(fails2, exp2);
    `checkd(fails3, exp1);
    `checkd(fails4, exp4);
    `checkd(fails5, exp1);
    `checkd(exp1, 8);
    `checkd(exp2, 8);
    `checkd(exp4, 6);
    $write("*-* All Finished *-*\n");
  end
endmodule
