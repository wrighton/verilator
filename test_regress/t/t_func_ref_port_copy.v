// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A const ref argument bound to an element of a queue or dynamic array of a port, a copy of the
// variable connected to it, keeps the element's value once the variable changes, as the copy is
// then replaced (IEEE 1800-2023 7.10.3, 13.5.2)

typedef struct {
  int q[$];
  int k;
} sq_t;

task automatic watch(const ref int e, output int last);
  #10;
  last = e;
endtask
task automatic forward(const ref int q[$], output int last);
  watch(q[1], last);
endtask
task automatic count(const ref int q[$], output int n);
  #10;
  n = q.size();
endtask

module sub (
    input var int in_q[$],
    input var int in_d[],
    input var sq_t in_s,
    input var int in_fq[2][$],
    input var int in_f[3]
);
  int last_q, last_d, last_s, last_fq, last_f, last_fwd, n;
  initial begin
    #1;
    fork
      watch(in_q[1], last_q);
      watch(in_d[1], last_d);
      watch(in_s.q[1], last_s);
      watch(in_fq[1][1], last_fq);
      watch(in_f[1], last_f);
      forward(in_q, last_fwd);
      count(in_q, n);
    join_none
  end
endmodule

// The variable connected to the port, changed after the argument is bound in one way per mode
module row #(
    parameter int MODE = 0
);
  int src_q[$];
  int src_d[];
  sq_t src_s;
  int src_fq[2][$];
  int src_f[3];
  sub s (
      .in_q(src_q),
      .in_d(src_d),
      .in_s(src_s),
      .in_fq(src_fq),
      .in_f(src_f)
  );
  int own;
  initial begin
    src_q = '{11, 31, 41};
    src_d = '{11, 31, 41};
    src_s.q = '{11, 31, 41};
    src_fq[1] = '{11, 31, 41};
    src_f = '{11, 31, 41};
    #1;
    fork
      watch(src_q[1], own);
    join_none
    #2;
    case (MODE)
      0: begin
        src_q[1] = 54;
        src_d[1] = 54;
        src_s.q[1] = 54;
        src_fq[1][1] = 54;
      end
      1: begin
        src_q = '{12, 54, 64};
        src_d = '{12, 54, 64};
        src_s = '{'{12, 54, 64}, 1};
        src_fq = '{'{}, '{12, 54, 64}};
      end
      2: begin
        src_q.push_front(54);
        src_d = new[5] (src_d);
        src_s.q.push_front(54);
        src_fq[1].push_front(54);
      end
      3: begin
        src_q.pop_front();
        src_d.delete();
        void'(src_s.q.pop_front());
        src_fq[1].delete(0);
      end
      4: begin
        src_q.insert(1, 54);
        src_d.reverse();
        src_s.q.insert(0, 54);
        src_fq[1].reverse();
      end
      5: begin
        src_q.reverse();
        src_d.sort() with (-item);
        src_s.q.delete();
        src_fq[1].sort() with (-item);
      end
      default: begin
        src_q.delete(1);
        src_d = new[1];
        src_s.q[1]++;
        src_fq[1].delete();
      end
    endcase
    src_f[1] = 54;
    #20;
    `checkd(s.last_q, 31);
    `checkd(s.last_d, 31);
    `checkd(s.last_s, 31);
    `checkd(s.last_fq, 31);
    `checkd(s.last_fwd, 31);
    // An element of a fixed-size array stays one of the port, which follows the variable
    `checkd(s.last_f, 54);
    // A reference to the whole port follows the variable
    `checkd(s.n, src_q.size());
  end
endmodule

// A module instantiated once, whose port can share the storage of the variable it copies
module once (
    input var int in_q[$]
);
  int last;
  initial begin
    #1;
    fork
      watch(in_q[1], last);
    join_none
  end
endmodule

// A port connected to a variable, which is the copy, of an output port
module drv (
    output int out_q[$]
);
  initial begin
    out_q = '{11, 31, 41};
    #3;
    out_q[1] = 54;
  end
endmodule

module t;
  row #(0) r0 ();
  row #(1) r1 ();
  row #(2) r2 ();
  row #(3) r3 ();
  row #(4) r4 ();
  row #(5) r5 ();
  row #(6) r6 ();

  int once_q[$];
  once o (.in_q(once_q));
  initial begin
    once_q = '{11, 31, 41};
    #3;
    once_q[1] = 54;
  end

  int conn_q[$];
  drv d (.out_q(conn_q));
  int last_out, last_hier;
  initial begin
    #1;
    fork
      watch(conn_q[1], last_out);
      // Also through a hierarchical reference to the port
      watch(r0.s.in_q[1], last_hier);
    join_none
    #25;
    `checkd(last_out, 31);
    `checkd(last_hier, 31);
    `checkd(o.last, 31);
    // The connected variable's own references see its changes
    `checkd(r0.own, 54);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
