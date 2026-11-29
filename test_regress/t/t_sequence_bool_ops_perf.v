// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define P1 (
`define S1 and a)
`define P2 `P1 `P1
`define S2 `S1 `S1
`define P4 `P2 `P2
`define S4 `S2 `S2
`define P8 `P4 `P4
`define S8 `S4 `S4
`define P16 `P8 `P8
`define S16 `S8 `S8
`define P32 `P16 `P16
`define S32 `S16 `S16
`define P64 `P32 `P32
`define S64 `S32 `S32
`define P128 `P64 `P64
`define S128 `S64 `S64
`define P256 `P128 `P128
`define S256 `S128 `S128
`define P512 `P256 `P256
`define S512 `S256 `S256
`define P1024 `P512 `P512
`define S1024 `S512 `S512
`define P2048 `P1024 `P1024
`define S2048 `S1024 `S1024
`define Q1 (b and (a and (a and
`define T1 )))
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
// verilog_format: on

// A sequence 'and' of booleans is lowered to the logical 'and' visiting each node once, and a
// chain of them to a balanced one, so neither the lowering nor the later optimization of a long
// chain takes a time growing with the square of its length
module t (
    input clk,
    input a,
    input b
);
  assert property (@(posedge clk) not (`P2048 b `S2048));
  assert property (@(posedge clk) not (`Q512 a `T512));
endmodule
