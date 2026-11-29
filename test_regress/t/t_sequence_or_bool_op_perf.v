// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define Q1 ((c and a) or
`define T1 )
`define Q2 `Q1 `Q1
`define T2 `T1 `T1
`define Q4 `Q2 `Q2
`define T4 `T2 `T2
`define Q8 `Q4 `Q4
`define T8 `T4 `T4
`define Q16 `Q8 `Q8
`define T16 `T8 `T8
`define Q32 `Q16 `Q16
`define T32 `T16 `T16
`define Q64 `Q32 `Q32
`define T64 `T32 `T32
`define Q128 `Q64 `Q64
`define T128 `T64 `T64
`define Q256 `Q128 `Q128
`define T256 `T128 `T128
`define Q512 `Q256 `Q256
`define T512 `T256 `T256
`define Q1024 `Q512 `Q512
`define T1024 `T512 `T512
// verilog_format: on

// The 'and's of booleans in a long chain of sequence 'or's are found visiting each node once
module t (
    input clk,
    input a,
    input b,
    input c,
    input g
);
  assert property (@(posedge clk) c |-> ((a ##1 b) or `Q1024 g `T1024));
endmodule
