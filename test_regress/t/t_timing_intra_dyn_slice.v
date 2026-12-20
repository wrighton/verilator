// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Cls;
  int q[$] = '{0, 0, 0};
  task automatic set(int v);
    q[1:2] = #2 '{v, v + 1};
  endtask
endclass

// A blocking assignment to a slice of a dynamic array or queue with an intra-assignment timing
// control evaluates the source, waits, then writes the slice (IEEE 1800-2023 9.4.5)
module t;
  // Dynamic array: the slice is written after the delay, over a write made meanwhile
  bit done_dyn;
  initial begin
    int d[];
    int s[2];
    d = '{1, 0, 0, 0};
    s = '{7, 8};
    fork
      begin
        d[1:2] = #2 s;
        `checkd($time, 2);
      end
      begin
        #1;
        `checkd(d[1], 0);
        d[1] = 6;
      end
    join
    `checkd(d[0], 1);
    `checkd(d[1], 7);
    `checkd(d[2], 8);
    `checkd(d[3], 0);
    done_dyn = 1;
  end

  // Queue: the source is evaluated before the delay, the bounds after it
  bit done_queue;
  initial begin
    int q[$];
    int s[$];
    int lo, hi;
    q = '{0, 0, 0, 0, 0};
    s = '{3, 4};
    lo = 0;
    hi = 1;
    fork
      q[lo:hi] = #2 s;
      begin
        #1;
        s = '{5, 6};
        lo = 2;
        hi = 3;
      end
    join
    `checkd($time, 2);
    `checkd(q[0], 0);
    `checkd(q[1], 0);
    `checkd(q[2], 3);
    `checkd(q[3], 4);
    `checkd(q[4], 0);
    // Slices bounded by $
    q = '{0, 0, 0, 0};
    q[2:$] = #1 '{1, 2};
    `checkd($time, 3);
    q[$-3:$-2] = #1 '{3, 4};
    `checkd($time, 4);
    `checkd(q[0], 3);
    `checkd(q[1], 4);
    `checkd(q[2], 1);
    `checkd(q[3], 2);
    done_queue = 1;
  end

  // Event control
  bit done_event;
  initial begin
    event ev;
    int q[$];
    int s[2];
    q = '{0, 0, 0};
    s = '{1, 2};
    fork
      q[0:1] = @(ev) s;
      begin
        #1;
        s = '{3, 4};
        `checkd(q[0], 0);
        ->ev;
      end
    join
    `checkd($time, 1);
    `checkd(q[0], 1);
    `checkd(q[1], 2);
    done_event = 1;
  end

  // Concurrent activations of one assignment, in a module and in a task
  int fq[$] = '{0, 0, 0};
  task automatic tset(int i);
    fq[i:i] = #4 '{i + 10};
  endtask
  bit done_concurrent;
  initial begin
    int mq[$];
    mq = '{0, 0, 0};
    for (int i = 0; i < 3; ++i) begin
      fork
        automatic int k = i;
        mq[k:k] = #2 '{k + 1};
        tset(k);
      join_none
    end
    #1;
    `checkd(mq[0], 0);
    `checkd(mq[1], 0);
    `checkd(mq[2], 0);
    #2;
    `checkd(mq[0], 1);
    `checkd(mq[1], 2);
    `checkd(mq[2], 3);
    `checkd(fq[0], 0);
    #2;
    `checkd(fq[0], 10);
    `checkd(fq[1], 11);
    `checkd(fq[2], 12);
    done_concurrent = 1;
  end

  // Class method
  bit done_class;
  initial begin
    Cls c;
    c = new;
    fork
      c.set(5);
      begin
        #1;
        `checkd(c.q[1], 0);
        c.q[1] = 9;
      end
    join
    `checkd($time, 2);
    `checkd(c.q[0], 0);
    `checkd(c.q[1], 5);
    `checkd(c.q[2], 6);
    done_class = 1;
  end

  initial begin
    #10;
    `checkd(done_dyn, 1'b1);
    `checkd(done_queue, 1'b1);
    `checkd(done_event, 1'b1);
    `checkd(done_concurrent, 1'b1);
    `checkd(done_class, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
