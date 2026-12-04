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
  wire x = crc[13];
  wire y = crc[17];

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

  int fail_and0 = 0;
  int fail_and1 = 0;
  assert property (@(posedge clk) (a[*0:1] and c) |-> (x or y))
  else fail_and0 <= fail_and0 + 1;
  assert property (@(posedge clk) c |-> (x or y))
  else fail_and1 <= fail_and1 + 1;
  // A consequent that cannot fail, whatever starts it
  int fail_and_hold = 0;
  assert property (@(posedge clk) (a[*0:1] and c[*0:1]) |-> cyc >= 0)
  else fail_and_hold <= fail_and_hold + 1;

  int fail_thru0 = 0;
  int fail_thru1 = 0;
  assert property (@(posedge clk) (b throughout a[*0:2]) |-> (x or y))
  else fail_thru0 <= fail_thru0 + 1;
  assert property (@(posedge clk) (b throughout a[*1:2]) |-> (x or y))
  else fail_thru1 <= fail_thru1 + 1;

  int fail_seq0 = 0;
  int fail_seq1 = 0;
  assert property (@(posedge clk) (a[*0:1] ##1 c) |-> (x or y))
  else fail_seq0 <= fail_seq0 + 1;
  assert property (@(posedge clk) (c or (a ##1 c)) |-> (x or y))
  else fail_seq1 <= fail_seq1 + 1;

  int fail_b = 0;
  assert property (@(posedge clk) b)
  else fail_b <= fail_b + 1;
  int fail_next = 0;
  assert property (@(posedge clk) a[*0:1] |=> b)
  else fail_next <= fail_next + 1;
  int fail_next_or = 0;
  assert property (@(posedge clk) (a[*0:1] or c[->1]) |=> b)
  else fail_next_or <= fail_next_or + 1;
  int fail_xy = 0;
  assert property (@(posedge clk) x or y)
  else fail_xy <= fail_xy + 1;
  int fail_next_xy = 0;
  assert property (@(posedge clk) a[*0:2] |=> (x or y))
  else fail_next_xy <= fail_next_xy + 1;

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
      `checkd(fail_and1, 14);
      `checkd(fail_and0, fail_and1);
      `checkd(fail_and_hold, 0);
      `checkd(fail_thru1, 6);
      `checkd(fail_thru0, fail_thru1);
      `checkd(fail_seq1, 14);
      `checkd(fail_seq0, fail_seq1);
      `checkd(fail_b, 48);
      `checkd(fail_next, fail_b);
      `checkd(fail_next_or, fail_b);
      `checkd(fail_xy, 26);
      `checkd(fail_next_xy, fail_xy);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
