// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Processes waiting on conditions on class objects, on events, on events through handles and on
// mailboxes are killed, disabled or finish, with and without other references to them kept, and
// a process awaiting one of them resumes once it is killed.

class Cfg;
  int tick = -1;
  function int getTick();
    return tick;
  endfunction
endclass

class Waiter;
  Cfg cfg;
  int id;
  int hits = 0;
  process proc;
  function new(Cfg c, int i);
    cfg = c;
    id = i;
  endfunction
  // Polls until the tick is its id, either directly or through a function
  task run(bit viaFunction, bit once);
    proc = process::self();
    do begin
      if (viaFunction) wait (cfg.getTick() == id);
      else wait (cfg.tick == id);
      hits++;
      wait (cfg.tick != id);
    end while (!once);
  endtask
endclass

class Hub;
  event ev;
  mailbox #(int) mb = new;
endclass

class ListWaiter;
  Hub hub;
  event own;
  int kind;
  int hits = 0;
  process proc;
  function new(Hub h, int k);
    hub = h;
    kind = k;
  endfunction
  // Waits on its own event, on the hub's event through its handle, or on the hub's mailbox
  task run(bit once);
    int v;
    proc = process::self();
    do begin
      if (kind == 0) @own;
      else if (kind == 1) @(hub.ev);
      else hub.mb.get(v);
      hits++;
    end while (!once);
  endtask
endclass

module t;
  localparam int N = 12;
  Cfg cfg = new;
  Waiter w[N];
  Hub hub = new;
  ListWaiter lw[N];

  // Wakes every waiter once: its own event, the hub's event, and a message per mailbox waiter,
  // one at a time, so each goes to the waiter that waited longest
  task automatic wakeAll(int messages);
    foreach (lw[i]) begin
      ->lw[i].own;
    end
    ->hub.ev;
    #1;
    repeat (messages) begin
      void'(hub.mb.try_put(1));
      #1;
    end
  endtask

  task automatic step(int tick);
    cfg.tick = tick;
    #1;
  endtask

  initial begin
    automatic process killed;
    automatic process awaiter;
    automatic bit awaited = 0;

    foreach (w[i]) w[i] = new(cfg, i);
    // Waiters 0..5 have process handles kept; 6..11 drop theirs below, so only the coroutines
    // own their processes. Even waiters poll directly, odd ones through a function.
    for (int i = 0; i < N; ++i) begin
      fork
        automatic int k = i;
        w[k].run(k % 2 == 1, k >= 10);
      join_none
    end
    #1;
    foreach (w[i]) `checkh(w[i].proc.status(), process::WAITING);

    // Kill while suspended in the polled wait, with and without the handle kept
    killed = w[2].proc;
    fork
      begin
        awaiter = process::self();
        killed.await();
        awaited = 1;
      end
    join_none
    #1;
    w[2].proc.kill();
    w[3].proc.kill();
    w[7].proc.kill();
    w[8].proc.kill();
    for (int i = 6; i < N; ++i) w[i].proc = null;
    step(2);
    `checkh(killed.status(), process::KILLED);
    `checkh(awaited, 1);
    `checkh(awaiter.status(), process::FINISHED);
    `checkh(w[2].hits, 0);
    step(3);
    step(7);
    step(8);
    `checkh(w[3].hits, 0);
    `checkh(w[7].hits, 0);
    `checkh(w[8].hits, 0);

    // Survivors still poll; waiters 10 and 11 finish after one hit
    for (int i = 0; i < N; ++i) step(i);
    step(-1);
    foreach (w[i]) begin
      if (i == 2 || i == 3 || i == 7 || i == 8) `checkh(w[i].hits, 0)
      else `checkh(w[i].hits, 1)
    end

    // Disable a fork of polling waiters, some finishing at the same time
    fork
      begin
        automatic Waiter d[4];
        foreach (d[i]) begin
          d[i] = new(cfg, 100 + i);
          fork
            automatic int k = i;
            d[k].run(k % 2 == 1, k == 0);
          join_none
        end
        #1;
        step(100);
        step(-1);
        `checkh(d[0].hits, 1);
        `checkh(d[0].proc.status(), process::FINISHED);
        disable fork;
        step(101);
        foreach (d[i]) begin
          if (i == 0) `checkh(d[i].proc.status(), process::FINISHED)
          else `checkh(d[i].proc.status(), process::KILLED);
          if (i != 0) `checkh(d[i].hits, 0);
        end
        wait fork;
      end
    join

    step(-1);

    // Waiters on events, on events through handles and on mailboxes
    begin
      automatic process killed2;
      automatic process awaiter2;
      automatic bit awaited2 = 0;
      foreach (lw[i]) lw[i] = new(hub, i % 3);
      // Waiters 0..5 have process handles kept; 6..11 drop theirs below, so only the coroutines
      // own their processes. Waiters 9..11 finish after one wake.
      for (int i = 0; i < N; ++i) begin
        fork
          automatic int k = i;
          lw[k].run(k >= 9);
        join_none
      end
      #1;
      foreach (lw[i]) `checkh(lw[i].proc.status(), process::WAITING);

      // Kill while suspended in each kind of wait, with and without the handle kept
      killed2 = lw[2].proc;
      fork
        begin
          awaiter2 = process::self();
          killed2.await();
          awaited2 = 1;
        end
      join_none
      #1;
      lw[2].proc.kill();
      lw[3].proc.kill();
      lw[4].proc.kill();
      lw[6].proc.kill();
      lw[7].proc.kill();
      lw[8].proc.kill();
      for (int i = 6; i < N; ++i) lw[i].proc = null;
      #1;
      `checkh(killed2.status(), process::KILLED);
      `checkh(awaited2, 1);
      `checkh(awaiter2.status(), process::FINISHED);

      // Survivors wake once each: mailbox waiters 5 and 11 get the two messages
      wakeAll(2);
      foreach (lw[i]) begin
        if (i >= 2 && i <= 4 || i >= 6 && i <= 8) `checkh(lw[i].hits, 0)
        else `checkh(lw[i].hits, 1)
      end
      `checkh(hub.mb.num(), 0);

      // Disable a fork of waiters of each kind, one finishing at the same time
      fork
        begin
          automatic ListWaiter d[3];
          foreach (d[i]) begin
            d[i] = new(hub, i);
            fork
              automatic int k = i;
              d[k].run(k == 0);
            join_none
          end
          #1;
          ->d[0].own;
          #1;
          `checkh(d[0].hits, 1);
          `checkh(d[0].proc.status(), process::FINISHED);
          disable fork;
          wakeAll(1);
          foreach (d[i]) begin
            if (i == 0) `checkh(d[i].proc.status(), process::FINISHED)
            else `checkh(d[i].proc.status(), process::KILLED);
            if (i != 0) `checkh(d[i].hits, 0);
          end
          wait fork;
        end
      join

    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
