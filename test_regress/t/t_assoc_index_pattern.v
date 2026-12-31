// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An assignment pattern given as an index argument takes the index type (IEEE 1800-2023 10.9)
module t;
  typedef struct packed {
    logic signed [3:0] a;
    logic [3:0] b;
  } key_t;
  int by_key[key_t];

  initial begin
    by_key[8'h12] = 1;
    by_key[8'hf3] = 2;
    `checkd(by_key.exists('{1, 2}), 1);
    `checkd(by_key.exists('{a: -1, b: 3}), 1);
    `checkd(by_key.exists('{2, 1}), 0);
    by_key.delete('{1, 2});
    `checkd(by_key.num(), 1);
    `checkd(by_key.exists('{1, 2}), 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
