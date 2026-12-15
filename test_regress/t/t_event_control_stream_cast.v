// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Bit-stream casts of a queue to a fixed-size type in event controls, iff guards and wait
// conditions
module t;
  typedef logic [63:0] w_t;
  int q[$] = '{1, 2};
  logic clk = 0;
  int events_stream = 0;
  initial forever begin
    @(w_t'({>>{q}}));
    ++events_stream;
  end
  int ticks_stream = 0;
  always @(posedge clk iff (w_t'({>>{q}}) == 64'h3_0000_0002)) ++ticks_stream;
  bit waited_stream = 0;
  initial begin
    wait (w_t'({>>{q}}) == 64'h3_0000_0005);
    waited_stream = 1;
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
    `checkd(events_stream, 2);
    `checkd(ticks_stream, 1);
    `checkd(waited_stream, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
