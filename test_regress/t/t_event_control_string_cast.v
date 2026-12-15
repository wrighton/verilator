// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Casts of a string to a queue or dynamic array of bytes, and of an array of bytes to a string, in
// event controls, iff guards and wait conditions
module t;
  typedef byte bq_t[$];
  typedef byte bd_t[];
  logic clk = 0;
  string s = "a";
  bq_t bq = '{8'h61};
  byte ua[2] = '{8'h61, 8'h61};
  bq_t want = '{8'h61, 8'h62};
  bd_t want_d = '{8'h61, 8'h62};

  bit waited_to_queue = 0;
  initial begin
    wait (bq_t'(s) == want);
    waited_to_queue = 1;
  end
  bit waited_to_dyn = 0;
  initial begin
    wait (bd_t'(s) == want_d);
    waited_to_dyn = 1;
  end
  bit waited_from_queue = 0;
  initial begin
    wait (string'(bq) == "ab");
    waited_from_queue = 1;
  end
  bit waited_from_unpacked = 0;
  initial begin
    wait (string'(ua) == "ab");
    waited_from_unpacked = 1;
  end
  int events_to_queue = 0;
  initial
    forever begin
      @(bq_t'(s) == want);
      ++events_to_queue;
    end
  int ticks_from_queue = 0;
  realtime tick_time;
  // verilog_format: off
  always @(posedge clk iff (string'(bq) == "ab")) begin ++ticks_from_queue; tick_time = $realtime; end
  // verilog_format: on
  realtime edge_time;

  initial begin
    #1 clk = 1;
    #1 clk = 0;
    // Changes that leave each comparison false wake nothing
    s = "b";
    bq[0] = 8'h62;
    ua[1] = 8'h63;
    #1;
    `checkd(waited_to_queue, 0);
    `checkd(waited_to_dyn, 0);
    `checkd(waited_from_queue, 0);
    `checkd(waited_from_unpacked, 0);
    `checkd(events_to_queue, 0);
    `checkd(ticks_from_queue, 0);
    s = "ab";
    bq = '{8'h61, 8'h62};
    ua[1] = 8'h62;
    #1;
    `checkd(waited_to_queue, 1);
    `checkd(waited_to_dyn, 1);
    `checkd(waited_from_queue, 1);
    `checkd(waited_from_unpacked, 1);
    `checkd(events_to_queue, 1);
    `checkd(ticks_from_queue, 0);
    #1 clk = 1;
    edge_time = $realtime;
    #1 clk = 0;
    `checkd(ticks_from_queue, 1);
    // At the qualifying edge, not later
    `checkd(tick_time == edge_time, 1);
    s = "a";
    #1;
    `checkd(events_to_queue, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
