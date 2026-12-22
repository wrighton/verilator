// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The solutions kept for the next calls are only for the same keys of an associative array
// (IEEE 1800-2023 7.8.6, 18.5). The keys 18 and 392374 gave the 64-bit hash that 1 and 2 gave, by
// which alone the solutions were kept. More than 1024 bits to solve keep none, so 'wide' has few
// enough.

class KeyFlags;
  bit [149:0] first;
  rand bit [149:0] wide;
  rand bit flag[int];
  rand int at;
  constraint c_wide {wide inside {[first : first + 3]};}
  constraint c_flag {flag[at] == 1;}
endclass

module t;
  initial begin
    KeyFlags flags;
    int randomize_result;
    flags = new;
    flags.first = 150'd9 << 130;
    flags.flag[1] = 0;
    flags.flag[2] = 0;
    repeat (4) begin
      randomize_result = flags.randomize();
      `checkd(randomize_result, 1);
      `checkd(flags.flag[flags.at], 1);
    end
    flags.flag.delete();
    flags.flag[18] = 0;
    flags.flag[392374] = 0;
    repeat (8) begin
      randomize_result = flags.randomize();
      `checkd(randomize_result, 1);
      `checkd(flags.at inside {18, 392374}, 1'b1);
      `checkd(flags.flag[flags.at], 1);
      `checkd(flags.flag.num(), 2);
      `checkd(flags.wide - flags.first <= 3, 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
