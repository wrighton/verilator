// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A bounded ranged cycle delay before a wait that cannot fail, of a property counting only its
// failures, which are none (IEEE 1800-2023 16.9.2)

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire b = crc[3] & crc[4], c = crc[5] ^ crc[7];
  int fails = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  assert property (@(posedge clk) c |-> ##[1:3] b [-> 1])
  else ++fails;
  assert property (@(posedge clk) c |-> ##[1:3] b [-> 2])
  else ++fails;
  assert property (@(posedge clk) c |-> ##[1:3] b [-> 1:2])
  else ++fails;
  assert property (@(posedge clk) c |-> ##[1:3] (1'b1 ##1 b [-> 1]))
  else ++fails;
  assert property (@(posedge clk) c |-> ##[1:3] (1'b1 throughout b [-> 1]))
  else ++fails;
  assert property (@(posedge clk) c |-> ##[1:3] (##[1:$] b))
  else ++fails;

  always @(negedge clk) begin
    if (cyc == 300) begin
      if (fails != 0) $stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
