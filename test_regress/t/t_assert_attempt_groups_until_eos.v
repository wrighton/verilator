// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An implication into a strong until fails each attempt still pending at the end of simulation
// (IEEE 1800-2023 16.12.12), once for each attempt; an antecedent ending on the last tick
// starts no attempt of a '|=>' consequent (16.12.7). The golden holds 30, 32 and 33 failures,
// those of a per-attempt reference.

module t (
    input clk
);
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] & crc[3] & crc[7];
  wire b = crc[5] | crc[9] | crc[11];
  wire c = crc[13] | crc[17];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 40) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  assert property (@(posedge clk) (c [->1:2]) |=> (b s_until a))
  else $write("fail0\n");
  assert property (@(posedge clk) (c [->1:2]) |=> (b s_until_with a))
  else $write("fail1\n");
  assert property (@(posedge clk) (c [->1:2]) |-> (b s_until a))
  else $write("fail2\n");
endmodule
