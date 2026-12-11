// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

module t;
  typedef struct {
    int x;
    int y;
  } point_t;

  initial begin
    point_t points[$];
    point_t unique_points[$];
    int indices[$];
    points.push_back('{1, 2});
    unique_points = points.unique();  // <--- Warning: ARRAYWITH
    indices = points.unique_index ();  // <--- Warning: ARRAYWITH
    if (unique_points.size() != indices.size()) `stop;
  end
endmodule
