// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A repetition of a boolean after a ranged delay, of a range and a count too long to count with
// a bit for each tick, fails each attempt once, on the tick its last candidate misses, with no
// candidate matched (IEEE 1800-2023 16.7, 16.9.2, 16.12.2, 16.12.7, 16.14.1)
module t;
  localparam int NCYC = 6000;
  localparam int LAST = 1000;  // Last attempt of the overlapping ones
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire c0 = 1'b0;
  wire b1 = cyc == 2;
  wire b2 = cyc == 10;
  wire r2 = cyc == 14;
  wire r3 = cyc == 11;
  wire b5 = cyc == 20;
  wire c5 = cyc >= 20 && cyc <= 5020;
  wire b6 = cyc == 100;
  wire c6 = cyc >= 100 && cyc <= 5050;
  wire e7 = crc[5:4] == 0 && cyc < LAST;
  wire x7 = crc[11:0] != 0;
  wire e8 = crc[7:4] == 0 && cyc < 1500;
  // A run long enough to match only from tick 4471 on
  wire x8 = cyc % 30 != 0 || (cyc >= 4500 && cyc < 4600);
  bit he7[NCYC];
  bit hx7[NCYC];
  bit he8[NCYC];
  bit hx8[NCYC];
  always @(posedge clk) begin
    he7[cyc] = e7;
    hx7[cyc] = x7;
    he8[cyc] = e8;
    hx8[cyc] = x8;
  end

  int attempts8 = 0;
  always @(posedge clk) if (e8) ++attempts8;
  int fails[12];
  int failTick[12];
  // Of the count just over the ring, and just under it
  assert property (@(posedge clk) b1 |-> ##[0:1] c0 [* 4095])
  else begin
    ++fails[0];
    failTick[0] = $sampled(cyc);
  end
  assert property (@(posedge clk) b1 |-> ##[0:1] c0 [* 4094])
  else begin
    ++fails[1];
    failTick[1] = $sampled(cyc);
  end
  // Disabled after the last candidate failed, and before
  assert property (@(posedge clk) disable iff (r2) b2 |-> ##[0:2] c0 [* 5000])
  else begin
    ++fails[2];
    failTick[2] = $sampled(cyc);
  end
  assert property (@(posedge clk) disable iff (r3) b2 |-> ##[0:2] c0 [* 5000])
  else ++fails[3];
  // A variable count
  assert property (@(posedge clk) b1 |-> ##[0:1] c0 [* 4095:5000])
  else ++fails[4];
  // The first candidate matches, and none does, on the tick after the last one misses
  assert property (@(posedge clk) b5 |-> ##[0:1] c5 [* 5000])
  else ++fails[5];
  assert property (@(posedge clk) b6 |-> ##[0:1] c6 [* 5000])
  else begin
    ++fails[6];
    failTick[6] = $sampled(cyc);
  end
  // Overlapping attempts, of a long count, and of a long range
  assert property (@(posedge clk) e7 |-> ##[1:3] x7 [* 4500])
  else ++fails[7];
  assert property (@(posedge clk) e8 |-> ##[0:4200] x8 [* 40])
  else ++fails[8];
  // An attempt on each tick
  assert property (@(posedge clk) cyc < 50 |-> ##[0:1] c0 [* 4095])
  else ++fails[9];

  // The attempts failing of e |-> ##[m:n] x [*count], each determined before the end
  function automatic int attemptFails(ref bit he[NCYC], ref bit hx[NCYC], input int m, n, count);
    int nextMiss[NCYC];
    int miss = NCYC;
    int fails = 0;
    for (int t = NCYC - 1; t >= 0; --t) begin
      if (!hx[t]) miss = t;
      nextMiss[t] = miss;
    end
    for (int t = 0; t < NCYC; ++t) begin
      if (he[t]) begin
        bit matched = 0;
        for (int s = t + m; s <= t + n; ++s) if (nextMiss[s] > s + count - 1) matched = 1;
        if (!matched) ++fails;
      end
    end
    return fails;
  endfunction

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == NCYC - 1) begin
      `checkd(fails[0], 1);
      `checkd(failTick[0], 3);
      `checkd(fails[1], 1);
      `checkd(failTick[1], 3);
      `checkd(fails[2], 1);
      `checkd(failTick[2], 12);
      `checkd(fails[3], 0);
      `checkd(fails[4], 1);
      `checkd(fails[5], 0);
      `checkd(fails[6], 1);
      `checkd(failTick[6], 5051);
      `checkd(fails[7], attemptFails(he7, hx7, 1, 3, 4500));
      `checkd(fails[7] > 0, 1'b1);
      `checkd(fails[8], attemptFails(he8, hx8, 0, 4200, 40));
      `checkd(fails[8] > 0, 1'b1);
      `checkd(fails[8] < attempts8, 1'b1);
      `checkd(fails[9], 50);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
