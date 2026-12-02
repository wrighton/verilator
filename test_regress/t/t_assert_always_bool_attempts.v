// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// The attempts of 'always [1:$] b' and of 'a |-> always b' or 'a |=> always b', with b a
// boolean, are pending until b fails, so all those pending fail together on a tick b does not
// hold, each once (IEEE 1800-2023 16.12.11, 16.14.1), against a model counting them; and so
// do those of 'always [m:$] b' from m ticks after their start.
module t (
    input clk
);
  int cyc = 0;
  bit [31:0] crc = 32'h1;
  bit a, b;
  int fails[6];
  int exp[6];
  int pend[3];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[30:0], crc[31] ^ crc[21] ^ crc[1] ^ crc[0]};
    b <= crc[0] | crc[3];
    a <= crc[5];
    if (cyc == 99) begin
      `checkd(fails[0], exp[0]);
      `checkd(fails[1], exp[1]);
      `checkd(fails[2], exp[2]);
      `checkd(fails[3], exp[3]);
      `checkd(fails[4], exp[4]);
      `checkd(fails[5], exp[5]);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  assert property (@(posedge clk) always [1:$] b)
  else ++fails[0];
  assert property (@(posedge clk) a |-> always b)
  else ++fails[1];
  assert property (@(posedge clk) a |=> always b)
  else ++fails[2];
  assert property (@(posedge clk) always [2:$] b)
  else ++fails[3];
  assert property (@(posedge clk) a |-> always [2:$] b)
  else ++fails[4];
  assert property (@(posedge clk) a |=> always [3:$] b)
  else ++fails[5];
  // Of those of a lower bound, the tick from which each attempt pending checks b
  int from[6][$];
  always @(posedge clk) begin
    for (int k = 3; k < 6; ++k) begin
      for (int i = from[k].size() - 1; i >= 0; --i) begin
        if (cyc >= from[k][i] && !b) begin
          ++exp[k];
          from[k].delete(i);
        end
      end
    end
    from[3].push_back(cyc + 2);
    if (a) from[4].push_back(cyc + 2);
    if (a) from[5].push_back(cyc + 4);
  end
  // The attempts pending on each tick, of each property
  bit a_1 = 0;
  always @(posedge clk) begin
    pend[1] += int'(a);
    pend[2] += int'(a_1);
    for (int k = 0; k < 3; ++k) begin
      if (!b) begin
        exp[k] += pend[k];
        pend[k] = 0;
      end
    end
    ++pend[0];
    a_1 = a;
  end
endmodule
