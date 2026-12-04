// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// Each attempt of an implication whose antecedent has a consecutive repetition with no maximum
// count fails once, also when several attempts fail on one tick (IEEE 1800-2023 16.12.7,
// 16.14.1). The fail actions count the attempts with blocking increments, as nonblocking ones
// would count the failing ticks.

module t;
  bit clk = 0;
  always #5 clk = ~clk;

  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;

  wire a = crc[0];
  wire b = crc[4];
  wire c = crc[9];

  int fail_plus = 0;
  int fail_star = 0;
  int fail_one = 0;
  int fail_two = 0;
  int fail_tail = 0;
  int fail_head = 0;

  assert property (@(posedge clk) a[+] |-> b)
  else if (cyc <= 98) ++fail_plus;
  // An empty match of the antecedent does not start the consequent, so the same failures
  assert property (@(posedge clk) a[*] |-> b)
  else if (cyc <= 98) ++fail_star;
  assert property (@(posedge clk) a[*1:$] |-> b)
  else if (cyc <= 98) ++fail_one;
  assert property (@(posedge clk) a[*2:$] |-> b)
  else if (cyc <= 98) ++fail_two;
  assert property (@(posedge clk) (a ##1 b[+]) |-> c)
  else if (cyc <= 98) ++fail_tail;
  assert property (@(posedge clk) (b[+] ##1 a) |-> c)
  else if (cyc <= 98) ++fail_head;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 99) begin
      // Per attempt, as a model of the attempts of each start tick counts them
      `checkd(fail_plus, 29);
      `checkd(fail_star, 29);
      `checkd(fail_one, 29);
      `checkd(fail_two, 14);
      `checkd(fail_tail, 16);
      `checkd(fail_head, 15);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
