// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// IEEE 1800-2023 16.14.6: a procedural concurrent assertion whose own clocking
// event is the event of its always procedure is reached on each tick of that
// clock; each is compared with the same assertion at module scope, under a
// default clocking with another clock.
module t (
  input clk
);
  int unsigned crc = 32'h1;
  bit a, b, c, en;
  bit clk2 = 0;
  int cyc = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[30:0], crc[31] ^ crc[21] ^ crc[1] ^ crc[0]};
    a <= crc[0];
    b <= crc[2];
    c <= crc[5];
    en <= crc[7];
    clk2 <= ~clk2;
    if (cyc == 40) $finish;
  end

  default clocking @(posedge clk2);
  endclocking

  int fails1 = 0, fails2 = 0, fails3 = 0, fails4 = 0, fails5 = 0;
  always @(posedge clk) begin
    assert property (@(posedge clk) a |-> ##1 b)
    else fails1++;
    assert property (@(posedge clk) a |-> b)
    else fails2++;
    assert property (@(posedge clk) $rose(a) |=> c)
    else fails3++;
    assert property (@(posedge clk) $past(a) |-> b)
    else fails4++;
    // An attempt of one tick starts and ends where the procedure reaches it
    if (en) begin
      assert property (@(posedge clk) a |-> b)
      else fails5++;
    end
  end

  int ref_fails1 = 0, ref_fails2 = 0, ref_fails3 = 0, ref_fails4 = 0, ref_fails5 = 0;
  assert property (@(posedge clk) a |-> ##1 b)
  else ref_fails1++;
  assert property (@(posedge clk) a |-> b)
  else ref_fails2++;
  assert property (@(posedge clk) $rose(a) |=> c)
  else ref_fails3++;
  assert property (@(posedge clk) $past(a) |-> b)
  else ref_fails4++;
  assert property (@(posedge clk) en && a |-> b)
  else ref_fails5++;

  // Attempts of 'a |-> ##1 b' that fail, each failing on the tick after it starts
  int exp_fails1 = 0;
  bit a_prev = 0;
  always @(posedge clk) begin
    if (a_prev && !b) ++exp_fails1;
    a_prev = a;
  end

  // Counts read in final (Postponed) to avoid same-timestep races.
  final begin
    `checkd(fails1, ref_fails1);
    `checkd(fails1, exp_fails1);
    `checkd(fails2, ref_fails2);
    `checkd(fails3, ref_fails3);
    `checkd(fails4, ref_fails4);
    `checkd(fails5, ref_fails5);
    `checkd(ref_fails1, 12);
    `checkd(ref_fails2, 13);
    `checkd(ref_fails3, 9);
    `checkd(ref_fails4, 12);
    `checkd(ref_fails5, 8);
    $write("*-* All Finished *-*\n");
  end
endmodule
