// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An empty match of the antecedent of |-> starts no consequent (IEEE 1800-2023 F.5.3), so each
// such property with a zero-minimum repetition fails on the same ticks as with a minimum of one.
// An empty match of the antecedent of |=> starts the consequent at the tick the antecedent starts
// (16.12.7), so each such property fails on the ticks its consequent alone does.

module t;
  bit clk = 0;
  always #5 clk = ~clk;

  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0];
  wire b = crc[4];
  wire c = crc[9];

  int fail_star = 0;
  int fail_plus = 0;
  assert property (@(posedge clk) a[*] |-> b)
  else fail_star <= fail_star + 1;
  assert property (@(posedge clk) a[+] |-> b)
  else fail_plus <= fail_plus + 1;

  int fail_range0 = 0;
  int fail_range1 = 0;
  assert property (@(posedge clk) a[*0:2] |-> b)
  else fail_range0 <= fail_range0 + 1;
  assert property (@(posedge clk) a[*1:2] |-> b)
  else fail_range1 <= fail_range1 + 1;

  int fail_or0 = 0;
  int fail_or1 = 0;
  assert property (@(posedge clk) (a[*0:1] or c[*0:1]) |-> b)
  else fail_or0 <= fail_or0 + 1;
  assert property (@(posedge clk) (a or c) |-> b)
  else fail_or1 <= fail_or1 + 1;

  int fail_b = 0;
  assert property (@(posedge clk) b)
  else fail_b <= fail_b + 1;
  int fail_next = 0;
  assert property (@(posedge clk) a[*0:1] |=> b)
  else fail_next <= fail_next + 1;
  int fail_next_or = 0;
  assert property (@(posedge clk) (a[*0:1] or c[->1]) |=> b)
  else fail_next_or <= fail_next_or + 1;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 99) begin
      `checkd(fail_plus, 20);
      `checkd(fail_star, fail_plus);
      `checkd(fail_range1, 20);
      `checkd(fail_range0, fail_range1);
      `checkd(fail_or1, 35);
      `checkd(fail_or0, fail_or1);
      `checkd(fail_b, 48);
      `checkd(fail_next, fail_b);
      `checkd(fail_next_or, fail_b);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
