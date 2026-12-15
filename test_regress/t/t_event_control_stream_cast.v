// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Bit-stream casts, of a queue to fixed-size types, and the conversion of a queue concatenation to a
// fixed-size array, in event controls, iff guards and wait conditions
// Bit-stream conversions of a queue to a fixed-size type in event controls, iff guards and wait
// conditions
module t;
  typedef logic [63:0] w_t;
  int q[$] = '{1, 2};
  logic clk = 0;
  int events_right = 0;
  initial forever begin
    @(w_t'({>>{q}}));
    ++events_right;
  end
  int events_left = 0;
  initial forever begin
    @(w_t'({<<8{q}}));
    ++events_left;
  end
  int ticks_right = 0;
  always @(posedge clk iff (w_t'({>>{q}}) == 64'h3_0000_0002)) ++ticks_right;
  int ticks_left = 0;
  always @(posedge clk iff (w_t'({<<8{q}}) == 64'h0200_0000_0300_0000)) ++ticks_left;
  bit waited_right = 0;
  initial begin
    wait (w_t'({>>{q}}) == 64'h3_0000_0005);
    waited_right = 1;
  end
  bit waited_left = 0;
  initial begin
    wait (w_t'({<<8{q}}) == 64'h0500_0000_0300_0000);
    waited_left = 1;
  end

  initial begin
    #1 clk = 1;
    #1 clk = 0;
    q[0] = 3;
    #1 clk = 1;
    #1 clk = 0;
    q[1] = 5;
    #1 clk = 1;
    #1 clk = 0;
    `checkd(events_right, 2);
    `checkd(events_left, 2);
    `checkd(ticks_right, 1);
    `checkd(ticks_left, 1);
    `checkd(waited_right, 1);
    `checkd(waited_left, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
