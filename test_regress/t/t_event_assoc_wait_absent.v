// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Waiting on an event of an element of an associative or wildcard array that does not exist
// does not insert the element, which triggering the event does. A missing element is the
// array's default value, also as the event waited on, as an explicit default may be, but not
// as a copy of the implicit default. Events of queue and dynamic array elements are waited on
// as before.

class Alias;
  event a;
  event b;
  function void merge();
    a = b;
  endfunction
endclass

class Cls;
  event a[int];
  int seen = 0;
  int trig = 0;
  task wait23();
    @(a[23]);
    seen = 1;
  endtask
  task waitTrig();
    wait (a[24].triggered);
    trig = 1;
  endtask
endclass

class Holder;
  event q[int];
  event cp;
  function void grab();
    cp = q[99];
  endfunction
endclass

module t;
  event q[int];
  int key = 5;
  int qSeen = 0;
  always @(q[key]) qSeen = qSeen + 1;
  event n[int][int];
  event fa[int][2];
  int nSeen = 0;
  int faSeen = 0;
  always @(n[1][key]) nSeen = nSeen + 1;
  always @(fa[key][1]) faSeen = faSeen + 1;
  event m[string];
  int mSeen = 0;
  initial begin
    @(m["x"]);
    mSeen = 1;
  end
  event qw[*];
  // verilog_format: off
  event aw[int][*];
  // verilog_format: on
  int qwSeen = 0;
  int awSeen = 0;
  always @(qw[7]) qwSeen = qwSeen + 1;
  always @(aw[3][7]) awSeen = awSeen + 1;
  // An explicit default event, whose state its copies share as events are assigned
  event seed;
  event qd[int] = '{default: seed};
  Alias aliased = new;
  int qdSeen = 0;
  time qdAt = 0;
  always @(qd[7]) begin
    qdSeen = qdSeen + 1;
    qdAt = $time;
  end
  // A key with an effect does not make the wait insert an element for another key
  event kq[int];
  int keys[$];
  int kqSeen = 0;
  always @(kq[keys.pop_front()]) kqSeen = kqSeen + 1;
  event tq[int];
  int tqSeen = 0;
  initial begin
    wait (tq[9].triggered);
    tqSeen = 1;
  end
  // Likewise for waits with a condition starting on a missing element
  event ci[int];
  event cw[*];
  event cs[string];
  bit cond = 1'b1;
  int ciSeen = 0;
  initial begin
    @(ci[3] iff cond);
    ciSeen = 1;
  end
  initial @(cw[3] iff cond);
  initial @(cs["y"] iff cond);
  // Copying a missing element and triggering the copy wakes no waiter on a missing element
  Holder h = new;
  int h5Seen = 0;
  int h6Seen = 0;
  always @(h.q[5]) h5Seen = h5Seen + 1;
  always @(h.q[6]) h6Seen = h6Seen + 1;
  // Elements of queues and dynamic arrays
  event l0;
  event l1;
  event lq[int][$];
  event ld[int][];
  int lqSeen = 0;
  int ldSeen = 0;
  int llSeen = 0;
  always @(lq[1][0]) lqSeen = lqSeen + 1;
  always @(ld[1][0]) ldSeen = ldSeen + 1;
  always @(lq[1][$]) llSeen = llSeen + 1;
  Cls c = new;
  initial begin
    lq[1].push_back(l0);
    lq[1].push_back(l1);
    ld[1] = new[1];
    aliased.merge();
    for (int i = 0; i < 32; i++) keys.push_back(i % 2 == 0 ? 0 : 55);
    ->kq[0];
    fork
      c.wait23();
      c.waitTrig();
    join_none
    #1;
    `checkd(kq.exists(55), 0);
    `checkd(kq.num(), 1);
    `checkd(qw.num(), 0);
    `checkd(aw.num(), 0);
    `checkd(tq.num(), 0);
    `checkd(qd.num(), 0);
    `checkd(q.num(), 0);
    `checkd(m.num(), 0);
    `checkd(c.a.num(), 0);
    `checkd(n.num(), 0);
    `checkd(fa.num(), 0);
    `checkd(ci.num(), 0);
    `checkd(cw.num(), 0);
    `checkd(cs.num(), 0);
    ->ci[3];
    #1;
    `checkd(ciSeen, 1);
    h.grab();
    ->h.cp;
    #1;
    `checkd(h5Seen, 0);
    `checkd(h6Seen, 0);
    `checkd(h.q.num(), 0);
    ->ld[1][0];
    #1;
    `checkd(ldSeen, 1);
    `checkd(ld[1].size(), 1);
    ->lq[1][0];
    #1;
    `checkd(lqSeen, 1);
    ->lq[1][1];
    #1;
    `checkd(llSeen, 1);
    `checkd(lq[1].size(), 2);
    `checkd(lq.num(), 1);
    ->q[key];
    #1;
    `checkd(q.num(), 1);
    `checkd(qSeen, 1);
    ->n[1][key];
    #1;
    `checkd(nSeen, 1);
    `checkd(n.num(), 1);
    ->fa[key][1];
    #1;
    `checkd(faSeen, 1);
    `checkd(fa.num(), 1);
    ->q[key];
    #1;
    `checkd(qSeen, 2);
    ->m["x"];
    #1;
    `checkd(mSeen, 1);
    `checkd(m.num(), 1);
    ->c.a[23];
    #1;
    `checkd(c.seen, 1);
    `checkd(c.a.num(), 1);
    `checkd(c.trig, 0);
    ->c.a[24];
    #1;
    `checkd(c.trig, 1);
    `checkd(c.a.num(), 2);
    ->qw[7];
    #1;
    `checkd(qwSeen, 1);
    `checkd(qw.num(), 1);
    ->aw[3][7];
    #1;
    `checkd(awSeen, 1);
    `checkd(aw.num(), 1);
    ->tq[9];
    #1;
    `checkd(tqSeen, 1);
    `checkd(tq.num(), 1);
    // Waking on the default event clears its fired state, not inserting the element, and a
    // missing element still reads the default
    ->seed;
    #1;
    `checkd(qdSeen, 1);
    `checkd(qdAt, $time - 1);
    `checkd(qd.num(), 0);
    `checkd(qd[8] == seed, 1'b1);
    ->seed;
    #1;
    `checkd(qdSeen, 2);
    `checkd(qd.num(), 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
