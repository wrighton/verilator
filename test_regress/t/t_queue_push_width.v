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
    // An insert() or delete() index is an integer argument: a narrower index gives no
    // WIDTHEXPAND, a wider one truncates with a warning
    lq.insert(sbyte + ubyte, 1);
    lq.delete(ubyte);
    // An index holding an assignment pattern is evaluated as before, so warns when narrower
    lq.delete(byte '{0: 1'b1, default: 1'b0});
  end
  initial begin
    longint wideIndex;
    wideIndex = {$urandom, $urandom};
    lq.insert(wideIndex, 2);
    lq.delete(wideIndex);
    lq.push_back(wideIndex[63:32]);
  end
endmodule
