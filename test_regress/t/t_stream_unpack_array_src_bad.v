// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A stream of a fixed-size unpacked array of elements that are not bit-stream types, chandles or
// events, assigned to a stream: the array is not converted to a packed value (IEEE 1800-2023
// 6.24.3, 11.4.14)
module t;
  bit [63:0] a[0:1];
  chandle ca[0:1];
  event ea[0:1];

  initial begin
    {>>{a}} = {>>{ca}};
    {>>{a}} = {>>{ea}};
  end
endmodule
