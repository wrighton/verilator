// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// The 'with' clause of an array method calls a function that calls kill(), which a function
// may (IEEE 1800-2023 9.7): directly, through a virtual method, killing a live process, and
// killing the process of the caller.

class base;
  int v;
  function new(int v);
    this.v = v;
  endfunction
  virtual function bit cmp(base o);
    return v == o.v;
  endfunction
endclass

class der extends base;
  process p;
  function new(int v);
    super.new(v);
  endfunction
  virtual function bit cmp(base o);
    if (p != null) p.kill();
    return v == o.v;
  endfunction
endclass

class sb;
  base q[$];
  function int seek(base act);
    int idx[$];
    idx = q.find_first_index(item) with (item.cmp(act));
    return idx.size() != 0 ? idx[0] : -1;
  endfunction
endclass

// Not virtual
class plain;
  int q[$];
  process p;
  function bit is(int x, int y);
    if (p != null) p.kill();
    return x == y;
  endfunction
  function int count(int y);
    return q.sum() with (int'(is(item, y)));
  endfunction
endclass

// Killing the process of its caller through a handle the function gets itself
class selfkill;
  int q[$];
  function bit direct(int x);
    if (x == 2) process::self().kill();
    return x == 3;
  endfunction
  function bit handle(int x);
    process pp;
    if (x == 2) begin
      pp = process::self();
      pp.kill();
    end
    return x == 3;
  endfunction
endclass

module t;
  bit victim_after = 0;
  bit self_after = 0;
  bit direct_after = 0;
  bit handle_after = 0;
  process victim;
  process self_p;
  process direct_p;
  process handle_p;

  initial begin
    automatic sb s = new;
    automatic der d = new(5);
    automatic der e = new(3);
    automatic plain pl = new;
    s.q.push_back(e);
    s.q.push_back(d);
    `checkd(s.seek(d), 1);
    pl.q = '{1, 2, 1, 3};
    `checkd(pl.count(1), 2);

    // Killing another process in the 'with' clause kills it at once
    fork
      begin
        victim = process::self();
        #10;
        victim_after = 1;
      end
    join_none
    #1;
    d.p = victim;
    `checkd(s.seek(d), 1);
    `checkd(victim.status(), process::KILLED);
    pl.p = null;

    // A process killing itself in the 'with' clause ends, at the latest at its next
    // suspension in the same time step
    fork
      begin
        self_p = process::self();
        pl.p = self_p;
        void'(pl.count(2));
        #1;
        self_after = 1;
      end
    join_none
    fork
      begin
        automatic selfkill k = new;
        automatic int r[$];
        direct_p = process::self();
        k.q = '{1, 2, 3};
        r = k.q.find_index(item) with (k.direct(item));
        #1;
        direct_after = 1;
      end
      begin
        automatic selfkill k = new;
        automatic int r[$];
        handle_p = process::self();
        k.q = '{1, 2, 3};
        r = k.q.find_index(item) with (k.handle(item));
        #1;
        handle_after = 1;
      end
    join_none
    #20;
    `checkd(direct_p.status(), process::KILLED);
    `checkd(direct_after, 0);
    `checkd(handle_p.status(), process::KILLED);
    `checkd(handle_after, 0);
    `checkd(self_p.status(), process::KILLED);
    `checkd(self_after, 0);
    `checkd(victim_after, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
