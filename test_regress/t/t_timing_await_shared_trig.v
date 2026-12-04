// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Processes each awaiting their own event, which shares an edge with half of the others, are each
// readied once by an edge of their event, and not by an edge made just before awaiting it

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  localparam int Size = 8;

  logic [Size-1:0] c = '1;
  logic tick = 0;
  int wakes[Size];
  for (genvar i = 0; i < Size; ++i) begin : s
    if (i % 2 == 0) begin : rise
      initial forever begin
        @(posedge tick or negedge c[i]);
        ++wakes[i];
      end
    end
    else begin : fall
      initial forever begin
        @(negedge tick or negedge c[i]);
        ++wakes[i];
      end
    end
  end

  // The shared edge made just before awaiting it does not ready this process
  initial begin
    #5 tick = 1;
    @(posedge tick);
    `stop;
  end

  initial begin
    #1 c = '0;
    #1;
    for (int i = 0; i < Size; ++i) `checkd(wakes[i], 1);
    #1 tick = 1;
    #1;
    for (int i = 0; i < Size; ++i) `checkd(wakes[i], i % 2 == 0 ? 2 : 1);
    tick = 0;
    #0.5;
    for (int i = 0; i < Size; ++i) `checkd(wakes[i], 2);
    #1;
    for (int i = 0; i < Size; ++i) `checkd(wakes[i], i % 2 == 0 ? 3 : 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
