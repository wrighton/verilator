// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A repetition after a ranged delay too long to check with a state for each iteration fails
// each attempt on the tick its last candidate misses, with no candidate matched
// (IEEE 1800-2023 16.7, 16.9.2)
module t;
  localparam int NCYC = 200;
  localparam int LAST = 120;  // Last attempt of the overlapping ones
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire c0 = 1'b0;
  wire b1 = cyc == 2;
  wire b2 = cyc == 10;
  wire r2 = cyc == 14;
  wire b3 = cyc == NCYC - 10;
  wire c3 = cyc >= NCYC - 10 && cyc <= NCYC - 6;
  wire b5 = cyc == 20;
  wire c5 = cyc >= 20 && cyc <= 60;
  wire e6 = crc[5:4] == 0 && cyc < LAST;
  wire x6 = crc[3:0] != 0;
  bit he[NCYC];
  bit hx[NCYC];
  always @(posedge clk) begin
    he[cyc] = e6;
    hx[cyc] = x6;
  end

  int fails[7];
  int failTick[7];
  assert property (@(posedge clk) b1 |-> ##[0:1] c0 [* 40])
  else begin
    ++fails[0];
    failTick[0] = $sampled(cyc);
  end
  // Disabled after the last candidate failed, before the last end
  assert property (@(posedge clk) disable iff (r2) b2 |-> ##[0:2] c0 [* 40])
  else ++fails[1];
  // The last candidate fails before the end of the simulation, the last end is after it
  assert property (@(posedge clk) b3 |-> ##[0:1] c3 [* 40])
  else begin
    ++fails[2];
    failTick[2] = $sampled(cyc);
  end
  assert property (@(posedge clk) b1 |-> ##[0:1] c0 [* 33:40])
  else ++fails[3];
  // Both candidates match
  assert property (@(posedge clk) b5 |-> ##[0:1] c5 [* 40])
  else ++fails[4];
  // Overlapping attempts
  assert property (@(posedge clk) e6 |-> ##[1:3] x6 [* 35])
  else ++fails[5];
  // Too wide to count, so rejected once its last candidate could end (known limit)
  assert property (@(posedge clk) b1 |-> ##[0:1] c0 [* 4095])
  else ++fails[6];

  // Attempts of e6 failing before the end
  function automatic int attemptFails();
    int n = 0;
    for (int t = 0; t < LAST; ++t) begin
      if (he[t]) begin
        bit passed = 0;
        for (int s = t + 1; s <= t + 3; ++s) begin
          bit ok = 1;
          for (int i = 0; i < 35; ++i) if (!hx[s+i]) ok = 0;
          if (ok) passed = 1;
        end
        if (!passed) ++n;
      end
    end
    return n;
  endfunction

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == NCYC - 1) begin
      `checkd(fails[0], 1);
      `checkd(failTick[0], 3);
      `checkd(fails[1], 1);
      `checkd(fails[2], 1);
      `checkd(failTick[2], NCYC - 5);
      `checkd(fails[3], 1);
      `checkd(fails[4], 0);
      `checkd(fails[5], attemptFails());
      `checkd(fails[5] > 0, 1'b1);
      `checkd(fails[6], 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
