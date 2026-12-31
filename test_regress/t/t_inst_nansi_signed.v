// DESCRIPTION: Verilator: signed on only one declaration of a non-ANSI port
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    sp,
    sn,
    sop,
    son
);
  // Signed on either declaration applies to both (IEEE 1800-2023 23.2.2.1)
  input signed [7:0] sp;  // Signed I/O before type
  wire [7:0] sp;
  wire signed [7:0] sn;  // Signed type before I/O
  input [7:0] sn;
  logic [7:0] sop;  // Type before signed I/O
  output signed [7:0] sop;
  output [7:0] son;  // I/O before signed type
  logic signed [7:0] son;

  initial begin
    if ($typename(sp) != "logic signed[7:0]") $stop;
    if ($typename(sn) != "logic signed[7:0]") $stop;
    if ($typename(sop) != "logic signed[7:0]") $stop;
    if ($typename(son) != "logic signed[7:0]") $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
