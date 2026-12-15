// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Typed queue patterns, and packed values streamed to a queue, in event controls, iff guards and
// wait conditions
module t;
  typedef int q_t[$];
  typedef int bq_t[$:1];
  typedef logic [1:0] row_t[3:2];
  typedef row_t mat_t[$];
  function automatic q_t q_id(q_t x);
    return x;
  endfunction
  int q[$] = '{1, 2};
  logic clk = 0;
  int events_pattern = 0;
  initial
    forever begin
      @(q == q_t'{3, 2});
      ++events_pattern;
    end
  int ticks_pattern = 0;
  // verilog_format: off
  always @(posedge clk iff (q == q_t'{3, 2})) ++ticks_pattern;
  // verilog_format: on
  bit waited_pattern = 0;
  initial begin
    wait (q == q_t'{3, 5});
    waited_pattern = 1;
  end
  logic [63:0] w = 64'h1_0000_0002;
  q_t want = '{3, 5};
  bit waited_stream = 0;
  initial begin
    wait (q_t'({>>{w}}) == want);
    waited_stream = 1;
  end
  int events_stream = 0;
  initial
    forever begin
      @(q_t'({>>{w}}) == q_t'{3, 2});
      ++events_stream;
    end
  int ticks_stream = 0;
  // verilog_format: off
  always @(posedge clk iff (q_t'({>>{w}}) == q_t'{3, 2})) ++ticks_stream;
  // verilog_format: on
  bit waited_stream_pattern = 0;
  initial begin
    wait (q_t'({>>{w}}) == q_t'{3, 5});
    waited_stream_pattern = 1;
  end
  bit waited_keyed = 0;
  initial begin
    wait (q == q_t'{1: 5, default: 3});
    waited_keyed = 1;
  end

  // A bounded queue's pattern, an element of another unpacked array type, a splice, and empty
  bq_t bq;
  bit waited_bounded = 0;
  initial begin
    wait (bq == bq_t'{3});
    waited_bounded = 1;
  end
  mat_t m;
  logic [1:0] row_other[1:0] = '{2'd1, 2'd2};
  bit waited_elem = 0;
  initial begin
    wait (m == mat_t'{row_other});
    waited_elem = 1;
  end
  bit waited_elem_keyed = 0;
  initial begin
    wait (m == mat_t'{0: row_other});
    waited_elem_keyed = 1;
  end
  q_t r, r2;
  int a[2] = '{7, 8};
  bit waited_splice = 0;
  initial begin
    wait (r.size() != 0 && r == q_id({r2, a}));
    waited_splice = 1;
  end
  bit waited_empty = 0;
  initial begin
    wait (r == q_id({}));
    waited_empty = 1;
  end

  initial begin
    #1 clk = 1;
    #1 clk = 0;
    `checkd(waited_bounded, 0);
    `checkd(waited_elem, 0);
    `checkd(waited_elem_keyed, 0);
    `checkd(waited_splice, 0);
    `checkd(waited_empty, 1);
    `checkd(waited_stream, 0);
    `checkd(waited_stream_pattern, 0);
    // A change of the packed value that leaves each comparison false wakes nothing
    w[63:32] = 2;
    #1;
    `checkd(events_stream, 0);
    `checkd(waited_stream, 0);
    `checkd(waited_stream_pattern, 0);
    bq = '{3};
    m = '{row_other};
    r2 = '{4};
    r = '{4, 7, 8};
    q[0] = 3;
    w[63:32] = 3;
    `checkd(ticks_stream, 0);
    #1 clk = 1;
    #1 clk = 0;
    `checkd(events_stream, 1);
    `checkd(ticks_stream, 1);
    `checkd(waited_stream, 0);
    `checkd(waited_stream_pattern, 0);
    q[1] = 5;
    w[31:0] = 5;
    #1 clk = 1;
    #1 clk = 0;
    `checkd(events_pattern, 2);
    `checkd(ticks_pattern, 1);
    `checkd(waited_pattern, 1);
    `checkd(waited_bounded, 1);
    `checkd(waited_elem, 1);
    `checkd(waited_elem_keyed, 1);
    `checkd(waited_splice, 1);
    `checkd(waited_keyed, 1);
    `checkd(waited_stream, 1);
    `checkd(waited_stream_pattern, 1);
    `checkd(events_stream, 2);
    `checkd(ticks_stream, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
