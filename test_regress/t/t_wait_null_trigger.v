// DESCRIPTION: Verilator: wait trigger evaluation through null references
/*
 * This file ONLY is placed under the Creative Commons Public Domain.
 * SPDX-FileCopyrightText: 2026 Xia Chao
 * SPDX-License-Identifier: CC0-1.0
 */

// A wait on a null class or fork dynamic-scope member must not fault.

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t;
  class Cls;
    int x = 0;

    function bit ready();
      return x == 1;
    endfunction

    function Cls self();
      return this;
    endfunction
  endclass

  int checks = 0;

  task automatic finish_if_done();
    if (checks == 10) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  endtask

  Cls c;

  // Wait on a class member before the handle is assigned.
  initial begin
    wait (c != null);
    wait (c.x == 1);
    `checkd(c.x, 1);
    checks++;
    finish_if_done();
  end

  initial begin
    c = new;
    c.x = 1;
  end

  // A method call through a null handle must not fault.
  Cls e;

  initial begin
    wait (e.ready());
    checks++;
    finish_if_done();
  end

  // A method returning a class can form another nullable base.
  initial begin
    wait (e.self().x == 1);
    checks++;
    finish_if_done();
  end

  initial begin
    #1 e = new;
    #1 e.x = 1;
  end

  // Two independent null handles in one wait.
  Cls d;

  initial begin
    wait (c != null);
    wait (d != null);
    wait (c.x == d.x);
    checks++;
    finish_if_done();
  end

  initial begin
    d = new;
    d.x = 1;
  end

  class Outer;
    Cls inner;
  endclass

  // A wait through a nested null class chain must not fault.
  Outer o;

  initial begin
    wait (o != null);
    wait (o.inner != null);
    wait (o.inner.x == 2);
    checks++;
    finish_if_done();
  end

  initial begin
    o = new;
    o.inner = new;
    o.inner.x = 2;
  end

  // A handle the expression checks itself before reading through it, never set, does not
  // keep it from firing
  Cls never;
  int never_in = 0;
  int cond_changes = 0;
  int chain_changes = 0;

  int never_init = 5;
  int init_changes = 0;
  int always_init_changes = 0;
  int bitand_changes = 0;

  initial forever @((never == null) ? never_in : never.x)++cond_changes;
  initial forever @(never_in == 1 || never != null && never.x == 1)++chain_changes;
  initial forever @((never == null) ? never_init : never.x)++init_changes;
  always @((never == null) ? never_init : never.x)++always_init_changes;
  int bitor_changes = 0;
  // Both operands of '&' and '|' are evaluated
  initial forever @((never != null) & (never.x == 1))++bitand_changes;
  initial forever @((never == null) | (never.x == 1))++bitor_changes;

  initial begin
    #1 never_in = 1;
    never_init = 6;
    #1 never_in = 2;
    never_init = 7;
    #1;
    `checkd(cond_changes, 2);
    `checkd(chain_changes, 2);
    `checkd(init_changes, 2);
    `checkd(always_init_changes, 2);
    `checkd(bitand_changes, 0);
    `checkd(bitor_changes, 0);
    checks++;
    finish_if_done();
  end

  // An operand drawing a random value is not drawn again by the checks
  Cls rand_h = new;
  int rand_n = 0;

  initial
    forever begin
      wait ((($urandom & 1) == 0) || rand_h.x == 1);
      ++rand_n;
      #1;
    end

  // Nor is an operand popping a queue popped again
  bit pop_q[$];
  int pop_n = 0;

  initial begin
    for (int i = 0; i < 200; ++i) pop_q.push_back(i % 3 == 0);
    forever begin
      wait (pop_q.pop_front() || rand_h.x == 1);
      ++pop_n;
      #1;
    end
  end

  // Likewise while the handle the other operand reads through is null
  bit pop_null_q[$];

  initial begin
    for (int i = 0; i < 200; ++i) pop_null_q.push_back(i % 3 == 0);
    forever begin
      wait (pop_null_q.pop_front() || never.x == 1);
      #1;
    end
  end

  // An operand that has a conditional operator of its own is not copied into the checks
  int nest_in = 0;
  int nest_changes = 0;

  initial
    forever
      @((nest_in == 1 || never != null && never.x == 3) && nest_in != 2
        || never != null && never.x == 1)
        ++nest_changes;

  // Nor is one with a conditional operator in an operation of its own
  int nest_sel = 0;
  int nest_other = 3;
  int nest_or_changes = 0;
  int nest_cond_changes = 0;

  initial forever @((nest_sel == 1 || rand_h.x == 1) && never.x == 1)++nest_or_changes;
  initial
    forever @(((nest_sel != 0) ? nest_in : nest_other) == 3 && never.x == 1)++nest_cond_changes;

  // An event selected through a handle that is null keeps no region from converging
  class Evs;
    event ev;
  endclass

  Evs ev_null;
  Evs ev_set = new;

  initial forever @((ev_null != null) ? ev_null.ev : ev_set.ev);

  initial begin
    #1 nest_in = 1;
    ->ev_set.ev;
    #1 nest_in = 3;
    nest_sel = 1;
    nest_other = 2;
    ->ev_set.ev;
    #18;
    `checkd(rand_n > 0, 1'b1);
    `checkd(pop_q.size(), 142);
    `checkd(pop_n, 20);
    checks++;
    finish_if_done();
  end

  // Likewise for a wait on a function local, and on a chain too long to check each operand
  // only where it is evaluated
  bit local_or_woke = 0;
  Cls long_hs[48];
  bit long_set[48];
  int long_in = 0;
  bit long_woke = 0;

  class Waiter;
    Cls h;
    task run();
      wait (h == null || h.x == 1);
    endtask
  endclass

  Waiter waiter = new;
  bit waiter_done = 0;

  initial begin
    waiter.run();
    waiter_done = 1;
  end

  task automatic local_or_wait();
    int loc = 0;
    fork
      #1 loc = 1;
    join_none
    wait (loc == 1 || never != null && never.x == 1);
    local_or_woke = 1;
  endtask

  initial local_or_wait();
  initial begin
    wait (long_in == 2 ||
      long_set[0] && long_hs[0].x == 0 && long_set[1] && long_hs[1].x == 1 &&
      long_set[2] && long_hs[2].x == 2 && long_set[3] && long_hs[3].x == 3 &&
      long_set[4] && long_hs[4].x == 4 && long_set[5] && long_hs[5].x == 5 &&
      long_set[6] && long_hs[6].x == 6 && long_set[7] && long_hs[7].x == 7 &&
      long_set[8] && long_hs[8].x == 8 && long_set[9] && long_hs[9].x == 9 &&
      long_set[10] && long_hs[10].x == 10 &&
      long_set[11] && long_hs[11].x == 11 &&
      long_set[12] && long_hs[12].x == 12 &&
      long_set[13] && long_hs[13].x == 13 &&
      long_set[14] && long_hs[14].x == 14 &&
      long_set[15] && long_hs[15].x == 15 &&
      long_set[16] && long_hs[16].x == 16 &&
      long_set[17] && long_hs[17].x == 17 &&
      long_set[18] && long_hs[18].x == 18 &&
      long_set[19] && long_hs[19].x == 19 &&
      long_set[20] && long_hs[20].x == 20 &&
      long_set[21] && long_hs[21].x == 21 &&
      long_set[22] && long_hs[22].x == 22 &&
      long_set[23] && long_hs[23].x == 23 &&
      long_set[24] && long_hs[24].x == 24 &&
      long_set[25] && long_hs[25].x == 25 &&
      long_set[26] && long_hs[26].x == 26 &&
      long_set[27] && long_hs[27].x == 27 &&
      long_set[28] && long_hs[28].x == 28 &&
      long_set[29] && long_hs[29].x == 29 &&
      long_set[30] && long_hs[30].x == 30 &&
      long_set[31] && long_hs[31].x == 31 &&
      long_set[32] && long_hs[32].x == 32 &&
      long_set[33] && long_hs[33].x == 33 &&
      long_set[34] && long_hs[34].x == 34 &&
      long_set[35] && long_hs[35].x == 35 &&
      long_set[36] && long_hs[36].x == 36 &&
      long_set[37] && long_hs[37].x == 37 &&
      long_set[38] && long_hs[38].x == 38 &&
      long_set[39] && long_hs[39].x == 39 &&
      long_set[40] && long_hs[40].x == 40 &&
      long_set[41] && long_hs[41].x == 41 &&
      long_set[42] && long_hs[42].x == 42 &&
      long_set[43] && long_hs[43].x == 43 &&
      long_set[44] && long_hs[44].x == 44 &&
      long_set[45] && long_hs[45].x == 45 &&
      long_set[46] && long_hs[46].x == 46 &&
      long_set[47] && long_hs[47].x == 47);
    long_woke = 1;
  end
  initial begin
    #1 long_in = 2;
    #1;
    `checkd(local_or_woke, 1'b1);
    `checkd(waiter_done, 1'b1);
    `checkd(long_woke, 1'b1);
    checks++;
    finish_if_done();
  end

  int flag = 0;
  bit dyn_done = 0;

  // Wait on an automatic task local inside a deferred fork branch.
  task automatic dyn_wait();
    automatic int id = 1;
    fork
      begin
        wait (flag == id);
        dyn_done = 1;
      end
    join_none
    wait fork;
  endtask

  initial begin
    flag = 1;
    dyn_wait();
    `checkd(dyn_done, 1);
    checks++;
    finish_if_done();
  end

  bit enabled = 0;

  // A fork that is never entered must not fault.
  task automatic unreached();
    if (!enabled) return;
    fork
      wait (c.x == 2);
    join
  endtask

  initial begin
    unreached();
    checks++;
    finish_if_done();
  end
endmodule
