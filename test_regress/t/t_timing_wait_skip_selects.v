// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Waits reading elements of dynamic arrays and queues, sizes of queues, and parts of wide
// values resume as when their conditions are evaluated at every step: written by a task through
// a reference, by another process, by a DPI export, through another handle, with an index
// another process or a nonblocking assignment writes, an index out of range, a handle null when
// the wait starts, and a handle written while waiting; also bits of wide elements of queues and
// dynamic arrays, levels and edges, selects nested in selects, of an ascending range, and of a
// variable of the module; elements of fixed arrays of sizes not a power of two, and bits of a
// wide value, with indices out of range; an element changing at each step; and a wait still
// waiting when the model finishes. Each case has variables of its own, and waits long before
// what it reads changes.

interface w_if;
  logic [99:0] bits;
endinterface

class Box;
  bit flags[];
  int q[$];
  int fixed[8];
  int n = 0;
  function new();
    flags = new[8];
  endfunction
endclass

class Waiter;
  Box box;
  virtual w_if vif;
  int idx = 2;
  int n_flag = 0, n_size = 0, n_elem = 0, n_part = 0;
  task wait_flag();
    wait (box.flags[idx]);
    ++n_flag;
  endtask
  task wait_size();
    wait (box.q.size() > 1);
    ++n_size;
  endtask
  task wait_elem();
    wait (box.q[idx] == 7);
    ++n_elem;
  endtask
  task wait_part();
    wait (vif.bits[idx+:2] == 2'b11);
    ++n_part;
  endtask
endclass

// Wide elements of a queue and of a dynamic array, of a width not a power of two
class WideWaiter;
  logic [98:0] q[$];
  logic [98:0] d[];
  int i = 0;
  int n_level_q = 0, n_level_d = 0, n_edge = 0;
  function new();
    q.push_back('0);
    q.push_back('0);
    d = new[1];
  endfunction
  task wait_level_q();
    wait (q[i][70]);
    ++n_level_q;
  endtask
  task wait_level_d();
    wait (d[i][70:68] == 3'b111);
    ++n_level_d;
  endtask
  task wait_edge();
    forever begin
      @(posedge q[i+1][3]);
      ++n_edge;
    end
  endtask
endclass

// Selects nested in selects, and bits of an ascending range
class NestWaiter;
  int qq[$][$];
  bit fd[2][];
  int q[$];
  int q2[$];
  // verilator lint_off ASCRANGE
  bit [0:69] asc;
  // verilator lint_on ASCRANGE
  int i = 0, j = 1;
  int n_qq = 0, n_fd = 0, n_qi = 0, n_asc = 0;
  function new();
    qq.push_back('{0, 0});
    fd[0] = new[2];
    fd[1] = new[2];
    q = '{0, 0, 0, 0};
    q2.push_back(3);
  endfunction
  task wait_qq();
    wait (qq[i][j] == 5);
    ++n_qq;
  endtask
  task wait_fd();
    wait (fd[j][i]);
    ++n_fd;
  endtask
  task wait_qi();
    wait (q[q2[0]] == 9);
    ++n_qi;
  endtask
  task wait_asc();
    wait (asc[j+:2] == 2'b11);
    ++n_asc;
  endtask
endclass

// Elements of fixed arrays of sizes not a power of two, and bits of a wide value, whose indices
// may be out of range
class RangeWaiter;
  int fa[129];
  logic [98:0] wf[3];
  logic [130:0] wv;
  int i = 0, j = 0;
  int n_fa = 0, n_wf = 0, n_wv = 0;
  task wait_fa();
    wait (fa[i] == 3 && fa[i+1] == 4);
    ++n_fa;
  endtask
  task wait_wf();
    wait (wf[i][70]);
    ++n_wf;
  endtask
  task wait_wv();
    wait (wv[j+:3] == 3'b111);
    ++n_wv;
  endtask
endclass

// An element written at each step
class ChurnWaiter;
  int q[$] = '{0};
  int k = 0;
  int n = 0;
  task wait_elem();
    wait (q[k] == 3);
    ++n;
  endtask
endclass

// Its index is only written as a whole, so it is tracked
class FixedWaiter;
  Box box;
  int idx = 2;
  int n_fixed = 0;
  task wait_fixed();
    wait (box.fixed[idx] == 3);
    ++n_fixed;
  endtask
endclass

module t;
  export "DPI-C" function dpi_set_flag;
  import "DPI-C" context function void dpi_call_set_flag(int i);

  w_if i1 ();
  w_if i2 ();
  Box b_ref = new, b_nba = new, b_proc = new, b_dpi = new, b_idx = new, b_oor = new;
  Box b_null, b_new = new, b_old = new, b_size = new, b_elem = new, b_fixed = new;
  Waiter w_ref = new, w_nba = new, w_proc = new, w_dpi = new, w_idx = new, w_oor = new;
  Waiter w_null = new, w_hdl = new, w_size = new, w_elem = new, w_part = new, w_vif = new;
  FixedWaiter w_fixed = new;
  WideWaiter ww = new;
  NestWaiter nw = new;
  NestWaiter nw_pending = new;  // Never satisfied
  RangeWaiter r_fa = new, r_wf = new, r_wv = new;
  ChurnWaiter cw = new;
  // An element of a queue of the module, with the index of a task
  int mq[$] = '{0, 0, 0};
  int n_mq = 0;
  task automatic wait_mq(int k);
    wait (mq[k] == 4);
    ++n_mq;
  endtask

  function void dpi_set_flag(int i);
    b_dpi.flags[i] = 1'b1;
  endfunction

  task automatic set_later(ref bit r);
    #1 r = 1'b1;
  endtask
  // Lets the waiters wait long
  task automatic settle();
    #100;
  endtask

  initial begin
    i1.bits = '0;
    i2.bits = '0;
    w_ref.box = b_ref;
    w_nba.box = b_nba;
    w_proc.box = b_proc;
    w_dpi.box = b_dpi;
    w_idx.box = b_idx;
    w_oor.box = b_oor;
    w_oor.idx = 20;
    w_null.box = b_null;
    w_hdl.box = b_old;
    w_size.box = b_size;
    w_elem.box = b_elem;
    w_fixed.box = b_fixed;
    w_part.vif = i1;
    w_part.idx = 31;
    w_vif.vif = i2;
    w_vif.idx = 31;
    fork
      w_ref.wait_flag();
      w_nba.wait_flag();
      w_proc.wait_flag();
      w_dpi.wait_flag();
      w_idx.wait_flag();
      w_oor.wait_flag();
      w_null.wait_flag();
      w_hdl.wait_flag();
      w_size.wait_size();
      w_elem.wait_elem();
      w_fixed.wait_fixed();
      w_part.wait_part();
      w_vif.wait_part();
      ww.wait_level_q();
      ww.wait_level_d();
      ww.wait_edge();
      nw.wait_qq();
      nw.wait_fd();
      nw.wait_qi();
      nw.wait_asc();
      wait_mq(2);
      nw_pending.wait_qq();
      r_fa.wait_fa();
      r_wf.wait_wf();
      r_wv.wait_wv();
      cw.wait_elem();
    join_none
    settle();
    // Written through a reference by a task that may suspend
    set_later(b_ref.flags[2]);
    #1;
    `checkd(w_ref.n_flag, 1);
    // An index written by a nonblocking assignment, to an element already set
    b_nba.flags[6] = 1'b1;
    settle();
    `checkd(w_nba.n_flag, 0);
    w_nba.idx <= 6;
    #1;
    `checkd(w_nba.n_flag, 1);
    // Written by another process
    fork
      #1 b_proc.flags[2] = 1'b1;
    join
    #1;
    `checkd(w_proc.n_flag, 1);
    // Written by a DPI export
    dpi_call_set_flag(2);
    #1;
    `checkd(w_dpi.n_flag, 1);
    // An index another process writes, to an element already set
    b_idx.flags[5] = 1'b1;
    settle();
    `checkd(w_idx.n_flag, 0);
    fork
      #1 w_idx.idx = 5;
    join
    #1;
    `checkd(w_idx.n_flag, 1);
    // An index out of range reads the default, until it is in range
    settle();
    `checkd(w_oor.n_flag, 0);
    w_oor.idx = 3;
    settle();
    `checkd(w_oor.n_flag, 0);
    b_oor.flags[3] = 1'b1;
    #1;
    `checkd(w_oor.n_flag, 1);
    // A handle null when the wait starts, then set
    settle();
    `checkd(w_null.n_flag, 0);
    b_new.flags[2] = 1'b1;
    w_null.box = b_new;
    #1;
    `checkd(w_null.n_flag, 1);
    // A handle written while waiting: the old object no longer wakes the waiter
    w_hdl.box = new;
    settle();
    b_old.flags[2] = 1'b1;
    #1;
    `checkd(w_hdl.n_flag, 0);
    w_hdl.box.flags[2] = 1'b1;
    #1;
    `checkd(w_hdl.n_flag, 1);
    // The size of a queue, with a push and a pop in the same step keeping it
    b_size.q.push_back(1);
    settle();
    b_size.q.push_back(2);
    void'(b_size.q.pop_front());
    #1;
    `checkd(w_size.n_size, 0);
    b_size.q.push_back(3);
    #1;
    `checkd(w_size.n_size, 1);
    // An element of a queue, out of range, then shifted into place by a push to the front
    b_elem.q.push_back(7);
    settle();
    `checkd(w_elem.n_elem, 0);
    b_elem.q.push_front(0);
    b_elem.q.push_front(0);
    #1;
    `checkd(w_elem.n_elem, 1);
    // An element of a fixed array
    settle();
    `checkd(w_fixed.n_fixed, 0);
    b_fixed.fixed[2] = 3;
    #1;
    `checkd(w_fixed.n_fixed, 1);
    // Two bits of a wide value across words, set one after the other
    i1.bits[31] = 1'b1;
    settle();
    `checkd(w_part.n_part, 0);
    i1.bits[32] = 1'b1;
    #1;
    `checkd(w_part.n_part, 1);
    // A virtual interface handle written while waiting
    w_vif.vif = i1;
    #1;
    `checkd(w_vif.n_part, 1);
    // Bits of wide elements of a queue and of a dynamic array
    ww.q[0][70] = 1'b1;
    #1;
    `checkd(ww.n_level_q, 1);
    ww.d[0][70:68] = 3'b011;
    settle();
    `checkd(ww.n_level_d, 0);
    ww.d[0][70] = 1'b1;
    #1;
    `checkd(ww.n_level_d, 1);
    ww.q[1][3] = 1'b1;
    #1;
    `checkd(ww.n_edge, 1);
    settle();
    ww.q[1][3] = 1'b0;
    settle();
    ww.q[1][3] = 1'b1;
    #1;
    `checkd(ww.n_edge, 2);
    // Selects nested in selects, and bits of an ascending range
    nw.qq[0][1] = 5;
    #1;
    `checkd(nw.n_qq, 1);
    nw.fd[1][0] = 1'b1;
    #1;
    `checkd(nw.n_fd, 1);
    nw.q[2] = 9;
    settle();
    `checkd(nw.n_qi, 0);
    nw.q2[0] = 2;
    #1;
    `checkd(nw.n_qi, 1);
    nw.asc[1] = 1'b1;
    settle();
    `checkd(nw.n_asc, 0);
    nw.asc[2] = 1'b1;
    #1;
    `checkd(nw.n_asc, 1);
    // An element of a queue of the module
    mq[2] = 4;
    #1;
    `checkd(n_mq, 1);
    `checkd(nw_pending.n_qq, 0);
    // Indices out of range, then in range
    r_fa.i = 200;
    r_wf.i = 3;
    r_wv.j = 140;
    settle();
    r_fa.fa[0] = 3;
    r_fa.fa[1] = 4;
    r_wf.wf[1][70] = 1'b1;
    r_wv.wv[2:0] = 3'b111;
    settle();
    `checkd(r_fa.n_fa, 0);
    `checkd(r_wf.n_wf, 0);
    `checkd(r_wv.n_wv, 0);
    r_fa.i = 0;
    r_wf.i = 1;
    r_wv.j = 0;
    #1;
    `checkd(r_fa.n_fa, 1);
    `checkd(r_wf.n_wf, 1);
    `checkd(r_wv.n_wv, 1);
    // An element written at each step, then to the value waited for
    repeat (300) begin
      cw.q[0] = cw.q[0] == 1 ? 2 : 1;
      #1;
    end
    `checkd(cw.n, 0);
    cw.q[0] = 3;
    #1;
    `checkd(cw.n, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
