// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Width warnings of values pushed onto or inserted into a queue
module t;
  byte sbyte;
  bit [7:0] ubyte;
  logic [31:0] lq[$];
  bit [3:0] nq[$];
  byte bq[$];
  initial begin
    lq.push_back(sbyte);
    lq.push_front(ubyte);
    lq.insert(0, sbyte);
    nq.push_back(sbyte);
    nq.push_front(ubyte);
    nq.insert(0, ubyte);
    bq.push_back(ubyte);
    bq.insert(0, sbyte);
    lq.push_back(sbyte + ubyte);
    nq.insert(0, sbyte + ubyte);
  end
endmodule
