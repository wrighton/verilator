// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Waits on one element of an unpacked array, or one value, reached through class and virtual
// interface handles, resume as when their conditions are evaluated at every step

interface q_if;
  logic rst[7:1];
  logic [6:0] err[1:5];
endinterface

class Mon;
  virtual q_if vif;
  int log[$];
  // One process per element, as a per-queue monitor
  task run();
    for (int q = 1; q <= 7; ++q) begin
      automatic int qid = q;
      fork
        forever begin
          wait (vif.rst[qid]);
          log.push_back(qid);
          wait (!vif.rst[qid]);
        end
      join_none
    end
  endtask
endclass

interface p_if;
  bit [3:0] st[16];
endinterface

class PMon;
  virtual p_if vif;
  int hits[16];
  process procs[32];

  task run(int k, int i);
    procs[k] = process::self();
    wait (vif.st[i] == 4'd5);
    ++hits[i];
  endtask
endclass

class Box;
  bit [6:0] v[3];
endclass

class Cell;
  bit [3:0] v[1:3];
endclass

class Nest;
  Cell c;
endclass

class Ord;
  bit [3:0] st[1:3];
  bit [3:0] lv[1:3];
  int idx = 1;
  int cnt = 0;
  int other = 0;
  int ord[$];
  // A wait evaluated every time, one watching its value, and one watching another value until
  // the index of its element changes
  task all();
    fork
      begin
        wait (cnt == 1 && other == 0);
        ord.push_back(1);
      end
      begin
        wait (st[2] == 4'd3);
        ord.push_back(2);
      end
      begin
        wait (lv[idx] == 4'd5);
        ord.push_back(3);
      end
    join_none
  endtask
endclass

class Wide;
  bit [3:0] st[1:3];
  bit [127:0] gate = '1;
  int hits = 0;
  // Reads a tracked variable too large for each waiter to keep a copy of: evaluated every time
  task run();
    fork
      begin
        wait (st[2] == 4'd6 && gate == '0);
        ++hits;
      end
    join_none
  endtask
endclass

class Holder;
  Cell c;
  Nest n;
  int hitsC = 0;
  int hitsN = 0;
  task watch();
    fork
      begin
        wait (c.v[2] == 4'd9);
        ++hitsC;
      end
      begin
        wait (n.c.v[2] == 4'd9);
        ++hitsN;
      end
    join_none
  endtask
endclass

class Qd;
  bit [2:0] err[2];
  bit done;
endclass

class Waiter;
  virtual q_if vif;
  int idx;
  bit flags[3:0];
  int hits;
  task wait_rst();
    wait (vif.rst[idx]);
    ++hits;
  endtask
  task wait_flag();
    wait (flags[idx]);
    ++hits;
  endtask
endclass

class Flag;
  event ev;
endclass

class Cov;
  logic [32:0] wide[1:3];
  Flag h;
  bit en = 0;
  bit [3:0] vals[1:3];
  Flag hq[$];
  Flag gq[$];
  bit [3:0] q[$];
  int got[$];
  // Waits on 33-bit elements, one also woken with a wait on an event, on an element with an iff
  // qualifier, and, evaluated every time, on an element and a comparison of queues of handles,
  // and through a method call
  task all();
    fork
      begin
        wait (wide[2] == 33'h1_0000_0005);
        got.push_back(1);
      end
      begin
        @(posedge vals[1][0] iff en);
        got.push_back(2);
      end
      begin
        @(h.ev);
        got.push_back(3);
      end
      begin
        wait (wide[3] == 33'h1_ffff_fff7);
        got.push_back(4);
      end
      begin
        wait (vals[2] == 4'd1 && hq == gq);
        got.push_back(5);
      end
      begin
        wait (q.size() == 2);
        got.push_back(6);
      end
    join_none
  endtask
endclass

interface ca_if;
  logic clks[2];
  logic [7:0] o;
  clocking cb @(posedge clks[1]);
    output o;
  endclocking
endinterface

interface cs_if;
  logic clk;
  logic [7:0] o;
  clocking cb @(posedge clk);
    output o;
  endclocking
endinterface

// Cycle-delayed drives through a virtual interface, its clocking event on an array element or a
// variable: the trigger of the delay drives through the handle, so it is not watched
class CDrvA;
  virtual ca_if v;
  int n = 0;
  task run();
    repeat (3) begin
      v.cb.o <= ##2 8'(n);
      ++n;
      @(v.cb);
    end
  endtask
endclass

class CDrvS;
  virtual cs_if v;
  int n = 0;
  task run();
    repeat (3) begin
      v.cb.o <= ##2 8'(n + 4);
      ++n;
      @(v.cb);
    end
  endtask
endclass

module t;
  q_if a ();
  q_if b ();

  // Test: elements set together resume their waiters in the order they waited
  initial begin
    automatic Mon m = new;
    foreach (a.rst[k]) a.rst[k] = 0;
    m.vif = a;
    m.run();
    #10;
    a.rst[5] = 1;
    a.rst[2] = 1;
    a.rst[7] = 1;
    #10;
    `checkd(m.log.size(), 3);
    `checkd(m.log[0], 2);
    `checkd(m.log[1], 5);
    `checkd(m.log[2], 7);
    a.rst[2] = 0;
    a.rst[3] = 1;
    #10;
    a.rst[2] = 1;
    a.rst[3] = 0;
    a.rst[3] = 1;  // Written back within the step: no change
    #10;
    `checkd(m.log.size(), 5);
    `checkd(m.log[3], 3);
    `checkd(m.log[4], 2);
    // An element set and cleared within a step resumes no waiter
    a.rst[1] = 1;
    a.rst[1] = 0;
    #10;
    `checkd(m.log.size(), 5);
  end

  // Test: an element of a member of a class object selected from an array of handles
  Qd qds[5];
  initial begin
    automatic int hits[10];
    automatic Qd old;
    foreach (qds[k]) qds[k] = new;
    for (int q = 0; q < 10; ++q) begin
      fork
        automatic int qid = q;
        begin
          wait (qds[qid/2].err[qid%2] == 3'd5);
          ++hits[qid];
          @(posedge qds[qid/2].err[qid%2][1]);
          ++hits[qid];
        end
      join_none
    end
    #15;
    qds[3].err[1] = 3'd5;
    qds[1].err[0] = 3'd4;
    #10;
    `checkd(hits[7], 1);
    `checkd(hits[2], 0);
    qds[3].err[1] = 3'd7;
    qds[1].err[0] = 3'd5;
    #10;
    `checkd(hits[7], 2);
    `checkd(hits[2], 1);
    // The object waited on is no longer reached: writing it resumes no waiter
    old = qds[4];
    qds[4] = null;
    #10;
    old.err[0] = 3'd5;
    #10;
    `checkd(hits[8], 0);
    // Another object reached instead, with the element already set, resumes the waiter
    qds[4] = new;
    qds[4].err[0] = 3'd5;
    #10;
    `checkd(hits[8], 1);
    `checkd(hits[9], 0);
  end

  // Test: one value of a class object selected from an array of handles
  initial begin
    automatic Qd ds[3];
    automatic int hits = 0;
    foreach (ds[k]) ds[k] = new;
    fork
      for (int k = 0; k < 3; ++k) begin
        wait (ds[k].done);
        ++hits;
      end
    join_none
    #12;
    ds[1].done = 1;
    #10;
    `checkd(hits, 0);
    ds[0].done = 1;
    #1;
    `checkd(hits, 2);
    ds[2] = ds[1];
    #1;
    `checkd(hits, 3);
  end

  // Test: the handle and the index selecting the element written while waiting
  initial begin
    automatic Waiter w = new;
    foreach (b.rst[k]) b.rst[k] = 0;
    b.rst[6] = 1;
    w.vif = a;
    w.idx = 4;
    fork
      w.wait_rst();
    join_none
    #13;
    `checkd(w.hits, 0);
    w.idx = 6;  // a.rst[6] is not set
    #10;
    `checkd(w.hits, 0);
    w.vif = b;  // b.rst[6] is set
    #1;
    `checkd(w.hits, 1);
    // An element of an array of the class object of the process
    w.idx = 2;
    fork
      w.wait_flag();
    join_none
    #10;
    w.flags[1] = 1;
    #10;
    `checkd(w.hits, 1);
    w.idx = 3;
    #10;
    w.flags[3] = 1;
    #1;
    `checkd(w.hits, 2);
    // An index past the array, then within it
    w.vif = b;
    w.idx = 8;
    fork
      w.wait_rst();
    join_none
    #10;
    `checkd(w.hits, 2);
    w.idx = 6;  // b.rst[6] is set
    #1;
    `checkd(w.hits, 3);
  end

  // Test: an element set at the step the wait started, before and after it evaluated
  initial begin
    automatic int hits = 0;
    automatic time at = 0;
    #100;
    b.err[2] = 0;
    b.err[4] = 0;
    fork
      begin
        wait (b.err[2][3]);
        ++hits;
      end
      begin
        wait (b.err[4] != 0);
        ++hits;
        at = $time;
      end
    join_none
    b.err[2] = 7'h8;
    #0;
    `checkd(hits, 1);
    #0;
    b.err[4] = 7'h41;
    #0;
    #0;
    `checkd(hits, 2);
    `checkd(at, 100);
  end

  // Test: an element of a module array selected by a task argument
  bit [14:0] ready[6:2];
  task automatic wait_ready(int i, ref int hits);
    @(ready[i]);
    ++hits;
  endtask
  initial begin
    automatic int hits = 0;
    foreach (ready[k]) ready[k] = '0;
    #200;
    fork
      wait_ready(3, hits);
      wait_ready(5, hits);
    join_none
    #1;
    ready[4] = 15'h7fff;
    #1;
    `checkd(hits, 0);
    ready[5] = 15'h4000;
    #1;
    `checkd(hits, 1);
    ready[3] = 15'h1;
    #1;
    `checkd(hits, 2);
  end

  // Test: an element written by a nonblocking assignment wakes its waiter at that step
  bit [30:0] late[3];
  task automatic wait_late(int i, ref time at);
    wait (late[i] == 31'h5);
    at = $time;
  endtask
  initial begin
    automatic time at = 0;
    foreach (late[k]) late[k] = '0;
    #250;
    fork
      wait_late(1, at);
    join_none
    #1;
    late[1] <= 31'h5;
    #1;
    `checkd(at, 251);
  end

  // Test: elements of dynamic arrays, queues and associative arrays are evaluated at every step
  class Bag;
    bit [4:0] dq[$];
    bit [4:0] da[];
    bit [4:0] aa[int];
  endclass
  initial begin
    automatic Bag g = new;
    automatic int hits = 0;
    g.dq = '{0, 0, 0};
    g.da = new[3];
    g.aa[7] = 0;
    #270;
    fork
      automatic int k = 2;
      begin
        wait (g.dq[k] == 5'd9);
        ++hits;
      end
      begin
        wait (g.da[k] == 5'd9);
        ++hits;
      end
      begin
        wait (g.aa[k+5] == 5'd9);
        ++hits;
      end
    join_none
    #1;
    g.dq[2] = 5'd9;
    g.da[2] = 5'd9;
    g.aa[7] = 5'd9;
    #1;
    `checkd(hits, 3);
  end

  // Test: a wait on two elements is evaluated at every step
  initial begin
    automatic Qd d = new;
    automatic int hits = 0;
    #300;
    fork
      begin
        wait (d.err[0] == 3'd1 && d.err[1] == 3'd2);
        ++hits;
      end
    join_none
    #1;
    d.err[0] = 3'd1;
    #1;
    `checkd(hits, 0);
    d.err[1] = 3'd2;
    #1;
    `checkd(hits, 1);
  end

  // Test: an element written while evaluating a trigger is evaluated at every step
  bit [6:0] marks[3];
  function automatic bit mark(int i);
    marks[i] = marks[i] + 7'd1;
    return marks[i] == 7'd4;
  endfunction
  initial begin
    automatic int hits = 0;
    foreach (marks[k]) marks[k] = '0;
    #320;
    fork
      automatic int k = 1;
      begin
        wait (marks[k] == 7'd2);
        ++hits;
      end
      begin
        wait (mark(1));
        ++hits;
      end
    join_none
    #5;
    `checkd(hits, 2);
  end

  // Processes waiting on one element are killed and disabled while they wait
  p_if pif ();
  initial begin
    automatic PMon pm = new;
    pm.vif = pif;
    // Four waiters on one element, two killed while waiting
    for (int k = 0; k < 4; ++k) begin
      fork
        automatic int kk = k;
        pm.run(kk, 0);
      join_none
    end
    #1;
    pm.procs[1].kill();
    pm.procs[2].kill();
    #1;
    pif.st[0] = 4'd5;
    #1;
    `checkd(pm.hits[0], 2);
    `checkd(pm.procs[0].status(), process::FINISHED);
    `checkd(pm.procs[1].status(), process::KILLED);
    // A waiter per element, every other one killed, then all elements set
    for (int k = 0; k < 12; ++k) begin
      fork
        automatic int kk = k;
        pm.run(4 + kk, 1 + kk);
      join_none
    end
    #1;
    for (int k = 0; k < 12; k += 2) pm.procs[4+k].kill();
    #1;
    for (int i = 1; i <= 12; ++i) pif.st[i] = 4'd5;
    #1;
    for (int i = 1; i <= 12; ++i) `checkd(pm.hits[i], (i % 2 == 0) ? 1 : 0);
    // A waiter disabled with its fork while waiting
    fork : f_dis
      pm.run(17, 14);
    join_none
    #1;
    disable f_dis;
    #1;
    pif.st[14] = 4'd5;
    #1;
    `checkd(pm.hits[14], 0);
    // An element changing at every step for a while, then set, resumes its waiter once
    fork
      pm.run(18, 15);
    join_none
    for (int n = 0; n < 40; ++n) begin
      pif.st[15] = 4'(n % 4);
      #1;
    end
    `checkd(pm.hits[15], 0);
    pif.st[15] = 4'd5;
    #1;
    `checkd(pm.hits[15], 1);
    // Waiters left waiting when finishing
    fork
      pm.run(19, 0);
      pm.run(20, 3);
    join_none
    pif.st[0] = 4'd0;
    pif.st[3] = 4'd0;
  end

  // Two waits on one element of an object reached through a handle resume together
  initial begin
    automatic Box bx = new;
    automatic int hits = 0;
    fork
      automatic int k = 1;
      begin
        wait (bx.v[k] == 7'd9);
        ++hits;
      end
      begin
        wait (bx.v[k] == 7'd9);
        ++hits;
      end
    join_none
    #2;
    bx.v[1] = 7'd8;
    #2;
    `checkd(hits, 0);
    bx.v[1] = 7'd9;
    #2;
    `checkd(hits, 2);
  end

  // All met at once, they resume in the order they waited
  initial begin
    automatic Ord o = new;
    o.lv[2] = 4'd5;
    o.all();
    #3;
    o.st[2] = 4'd3;
    o.cnt = 1;
    o.idx = 2;
    #1;
    `checkd(o.ord.size(), 3);
    `checkd(o.ord[0], 1);
    `checkd(o.ord[1], 2);
    `checkd(o.ord[2], 3);
  end

  initial begin
    automatic Wide wd = new;
    wd.run();
    #3;
    wd.st[2] = 4'd6;
    #1;
    `checkd(wd.hits, 0);
    wd.gate = '0;
    #1;
    `checkd(wd.hits, 1);
  end

  // Waits on an element of an object, also through a nested object, see the only handles to
  // the objects replaced while they wait, with their values changed in the same step, then meet
  // their conditions through the new objects
  initial begin
    automatic Holder hd = new;
    hd.c = new;
    hd.n = new;
    hd.n.c = new;
    hd.watch();
    #1;
    hd.c.v[2] = 4'd9;
    hd.c = new;
    hd.n.c.v[2] = 4'd9;
    hd.n = new;
    hd.n.c = new;
    #1;
    `checkd(hd.hitsC, 0);
    `checkd(hd.hitsN, 0);
    hd.n.c.v[2] = 4'd8;
    hd.n.c = new;
    #1;
    hd.c.v[2] = 4'd9;
    hd.n.c.v[2] = 4'd9;
    #1;
    `checkd(hd.hitsC, 1);
    `checkd(hd.hitsN, 1);
  end

  initial begin
    automatic Cov c = new;
    c.h = new;
    c.hq.push_back(c.h);
    foreach (c.wide[k]) c.wide[k] = '0;
    foreach (c.vals[k]) c.vals[k] = '0;
    c.all();
    #1;
    c.wide[2] = 33'h1_0000_0005;
    #1;
    c.en = 1;
    c.vals[1] = 4'd1;
    #1;
    ->c.h.ev;
    c.wide[3] = 33'h1_ffff_fff7;
    #1;
    c.vals[2] = 4'd1;
    c.gq = c.hq;
    #1;
    c.q.push_back(4'd1);
    c.q.push_back(4'd2);
    #1;
    // In the order evaluating every condition resumes them: the wait on the value, then the
    // wait on the event
    `checkd(c.got.size(), 6);
    `checkd(c.got[0], 1);
    `checkd(c.got[1], 2);
    `checkd(c.got[2], 4);
    `checkd(c.got[3], 3);
    `checkd(c.got[4], 5);
    `checkd(c.got[5], 6);
  end

  ca_if cai ();
  cs_if csi ();
  initial begin
    automatic CDrvA da = new;
    automatic CDrvS ds = new;
    cai.clks[0] = 0;
    cai.clks[1] = 0;
    csi.clk = 0;
    da.v = cai;
    ds.v = csi;
    fork
      da.run();
      ds.run();
    join_none
    repeat (40) begin
      #1;
      cai.clks[1] = ~cai.clks[1];
      csi.clk = ~csi.clk;
    end
    `checkd(da.n, 3);
    `checkd(cai.o, 2);
    `checkd(ds.n, 3);
    `checkd(csi.o, 6);
  end

  initial begin
    #400;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
