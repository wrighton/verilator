// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each step of a foreach over an associative array takes constant time, whatever the size of
// the array and of its keys, so stepping through it many times finishes within the CPU time limit

// Keys equal but for their low bits, so comparing two reads every word
typedef struct packed {
  logic [225:0] hi;
  logic [30:0] lo;
} key_t;

module t;
  localparam int SIZE = 4096;
  localparam int REPS = 1024;

  initial begin
    int m[key_t];
    key_t key;
    longint sum;
    longint expected;
    sum = 0;
    expected = 0;
    for (int i = 0; i < SIZE; ++i) begin
      key = '{hi: '1, lo: 31'(i * 7919)};
      m[key] = i;
      expected += longint'(key.lo);
    end
    for (int r = 0; r < REPS; ++r) begin
      foreach (m[k]) sum += longint'(k.lo);
    end
    `checkd(sum, longint'(REPS) * expected);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
