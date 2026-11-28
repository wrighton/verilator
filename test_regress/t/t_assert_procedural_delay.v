// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// IEEE 1800-2023 16.14.6: procedural concurrent assertions with cycle delays
// take the clock inferred from the always; each is compared with the same
// assertion explicitly clocked at module scope.
module t (
  input clk
);
  int unsigned crc = 32'h1;
  bit a, b, c;
  int cyc = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[30:0], crc[31] ^ crc[21] ^ crc[1] ^ crc[0]};
    a <= crc[0];
    b <= crc[2];
    c <= crc[5];
    if (cyc == 40) $finish;
  end

  int fails1 = 0, fails2 = 0, passes3 = 0, fails3 = 0;
  always @(posedge clk) begin
    assert property (a |-> ##1 b)
    else fails1++;
    assert property (a ##1 b)
    else fails2++;
    assert property (a ##1 b |-> c) passes3++;
    else fails3++;
  end

  // Attempts of 'a |-> ##1 b' that fail, each failing on the tick after it starts, and of
  // 'a ##1 b' that match
  int exp_fails1 = 0, exp_covers = 0;
  bit a_prev = 0;
  always @(posedge clk) begin
    if (a_prev && !b) ++exp_fails1;
    if (a_prev && b) ++exp_covers;
    a_prev = a;
  end

  // A loop starts an attempt for each iteration; V3AssertPre lowers a property with no cycle
  // delay or goto or nonconsecutive repetition there, as without the inferred clock
  int fails5 = 0, fails6 = 0, fails7 = 0;
  always @(posedge clk) begin
    for (int i = 0; i < 2; i++) begin
      assert property (a |=> b)
      else fails5++;
    end
  end
  always @(posedge clk) begin
    assert property (a |-> ##[1:2] c)
    else fails6++;
    assert property (a |=> c [* 2])
    else fails7++;
  end

  // A task that does not block, called twice, and a process forked without waiting for it do
  // not prevent inferring the clock (IEEE 1800-2023 16.14.6 a))
  int fails8 = 0, calls = 0;
  task automatic count_call();
    calls++;
  endtask
  always @(posedge clk) begin
    count_call();
    count_call();
    fork
      calls++;
    join_none
    assert property (a |-> ##1 b)
    else fails8++;
  end

  // Through a property and a sequence declaration, and covers
  property p_delay;
    a |-> ##1 b;
  endproperty
  sequence s_delay;
    a ##1 b;
  endsequence
  int fails9 = 0, covers10 = 0, covers11 = 0;
  always @(posedge clk) begin
    assert property (p_delay)
    else fails9++;
    cover property (a ##1 b) covers10++;
    cover property (s_delay) covers11++;
  end

  int fails4 = 0;
  always_ff @(negedge clk) begin
    assert property (a |=> b ##[1:2] c)
    else fails4++;
  end

  int ref_fails1 = 0, ref_fails2 = 0, ref_passes3 = 0, ref_fails3 = 0, ref_fails4 = 0;
  assert property (@(posedge clk) a |-> ##1 b)
  else ref_fails1++;
  assert property (@(posedge clk) a ##1 b)
  else ref_fails2++;
  assert property (@(posedge clk) a ##1 b |-> c) ref_passes3++;
  else ref_fails3++;
  assert property (@(negedge clk) a |=> b ##[1:2] c)
  else ref_fails4++;
  int ref_covers10 = 0;
  cover property (@(posedge clk) a ##1 b) ref_covers10++;
  int ref_fails5 = 0, ref_fails6 = 0, ref_fails7 = 0;
  assert property (@(posedge clk) a |=> b)
  else ref_fails5++;
  assert property (@(posedge clk) a |-> ##[1:2] c)
  else ref_fails6++;
  assert property (@(posedge clk) a |=> c [* 2])
  else ref_fails7++;

  // Counts read in final (Postponed) to avoid same-timestep races.
  final begin
    `checkd(fails1, ref_fails1);
    `checkd(fails2, ref_fails2);
    `checkd(passes3, ref_passes3);
    `checkd(fails3, ref_fails3);
    `checkd(fails4, ref_fails4);
    `checkd(fails5, 2 * ref_fails5);
    `checkd(fails6, ref_fails6);
    `checkd(fails7, ref_fails7);
    `checkd(fails8, ref_fails1);
    `checkd(fails9, ref_fails1);
    `checkd(covers10, ref_covers10);
    `checkd(covers11, ref_covers10);
    `checkd(ref_fails1, 12);
    `checkd(fails1, exp_fails1);
    `checkd(ref_fails2, 26);
    `checkd(ref_passes3, 37);
    `checkd(ref_fails3, 4);
    `checkd(ref_fails4, 13);
    `checkd(ref_covers10, exp_covers);
    `checkd(exp_covers, 11);
    $write("*-* All Finished *-*\n");
  end
endmodule
