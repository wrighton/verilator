// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Waiting on an event of an element of a queue or dynamic array, or of an element selected
// through one, does not change the array: it neither appends an element, nor inserts a key of an
// associative array it is selected from, nor recreates an element deleted while armed.

module t;
  event e0;
  event ex;
  event ec;
  event el0;
  event el1;
  event eu0;
  event eu1;
  event et;
  // Element of an existing empty queue, in an associative array
  event cq[int][$];
  int cqSeen = 0;
  always @(cq[5][0]) cqSeen = cqSeen + 1;
  // Element of an associative array in an empty queue
  event dq[$][int];
  int dqSeen = 0;
  always @(dq[0][5]) dqSeen = dqSeen + 1;
  // Element of a dynamic array, under a missing key
  event de[int][];
  int deSeen = 0;
  always @(de[5][0]) deSeen = deSeen + 1;
  // Element of a missing queue, under a missing key
  event mq[int][$];
  int mqSeen = 0;
  always @(mq[6][0]) mqSeen = mqSeen + 1;
  // Last element of an empty queue
  event lq[$];
  int lqSeen = 0;
  always @(lq[$]) lqSeen = lqSeen + 1;
  // Element of a queue deleted while the wait is armed
  event fq[$];
  int fqSeen = 0;
  always @(fq[0]) fqSeen = fqSeen + 1;
  // Element of a dynamic array deleted while the wait is armed
  event fd[];
  int fdSeen = 0;
  always @(fd[0]) fdSeen = fdSeen + 1;
  // Element of an associative array deleted while the wait is armed
  event fa[int];
  int faSeen = 0;
  always @(fa[3]) faSeen = faSeen + 1;
  // Out of range element of a queue in a fixed size array
  event uq[2][$];
  int uqSeen = 0;
  always @(uq[1][2]) uqSeen = uqSeen + 1;
  // Wait on the triggered state of an element of a missing queue
  event tq[int][$];
  int tqSeen = 0;
  initial begin
    wait (tq[4][0].triggered);
    tqSeen = 1;
  end
  initial begin
    cq[5] = {};
    fq.push_back(e0);
    fd = new[1];
    ->fa[3];
    #1;
    `checkd(cq.num(), 1);
    `checkd(cq[5].size(), 0);
    `checkd(dq.size(), 0);
    `checkd(de.num(), 0);
    `checkd(mq.num(), 0);
    `checkd(lq.size(), 0);
    `checkd(uq[1].size(), 0);
    `checkd(tq.num(), 0);
    // Deleting while armed, then an evaluation of the triggers; the trigger that created the
    // associative array element woke its waiter
    faSeen = 0;
    fq.delete();
    fd.delete();
    fa.delete(3);
    ->ex;
    #1;
    `checkd(fq.size(), 0);
    `checkd(fd.size(), 0);
    `checkd(fa.num(), 0);
    `checkd(fa.exists(3), 0);
    `checkd(cq.num(), 1);
    `checkd(cq[5].size(), 0);
    `checkd(dq.size(), 0);
    `checkd(de.num(), 0);
    `checkd(mq.num(), 0);
    `checkd(lq.size(), 0);
    `checkd(uq[1].size(), 0);
    `checkd(tq.num(), 0);
    `checkd(cqSeen + dqSeen + deSeen + mqSeen + lqSeen + fqSeen + fdSeen + faSeen, 0);
    `checkd(uqSeen + tqSeen, 0);
    // Elements that exist are still waited on
    cq[5].push_back(ec);
    dq.push_back(dq[0]);
    de[5] = new[1];
    lq.push_back(el0);
    lq.push_back(el1);
    uq[1] = '{eu0, eu0, eu1};
    tq[4].push_back(et);
    #1;
    ->cq[5][0];
    #1;
    `checkd(cqSeen, 1);
    `checkd(cq[5].size(), 1);
    ->dq[0][5];
    #1;
    `checkd(dqSeen, 1);
    `checkd(dq.size(), 1);
    `checkd(dq[0].num(), 1);
    ->de[5][0];
    #1;
    `checkd(deSeen, 1);
    `checkd(de.num(), 1);
    `checkd(de[5].size(), 1);
    ->lq[1];
    #1;
    `checkd(lqSeen, 1);
    `checkd(lq.size(), 2);
    ->uq[1][2];
    #1;
    `checkd(uqSeen, 1);
    `checkd(uq[1].size(), 3);
    ->tq[4][0];
    #1;
    `checkd(tqSeen, 1);
    `checkd(tq[4].size(), 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
