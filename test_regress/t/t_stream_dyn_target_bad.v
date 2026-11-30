// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// IEEE 1800-2023 11.4.14.4, 6.24.3: a dynamically sized stream target takes all of its source,
// which must be whole elements
module t;
  byte q8[$];
  bit [2:0] d3[];
  bit [3:0] qb[$:3];
  bit [1:0] qa[$][2];
  bit [4:0] qq[$][$];
  logic [11:0] s12;
  logic [7:0] s8;

  initial begin
    {<<8{q8}} = s12;
    {>>{d3}} = s8;
    {>>{qb}} = 6'b101010;
    {<<3{qa}} = s12[10:0];
    {>>{qq}} = s12;
  end
endmodule
