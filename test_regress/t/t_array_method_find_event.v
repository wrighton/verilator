// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The find methods with an event 'with' expression, true unless the event is null
// (IEEE 1800-2023 7.12.1, 15.5.5.3)
class Cls;
  event m_e;
  event m_n = null;
  event m_c;

  // Check the find methods of each kind of array, with 'ev' true and 'nv' null
  function void check(event ev, event nv);
    int q[$];
    int d[];
    int f[3];
    int a[int unsigned];
    bit [99:0] w[int unsigned];
    int r[$];
    int unsigned k[$];
    bit [99:0] wr[$];
    q = '{1, 2, 3};
    d = q;
    f = '{1, 2, 3};
    a = '{1: 1, 2: 2};
    w = '{1: 1, 2: 2};
    r = q.find() with (item == 2 ? ev : nv);
    `checkh(r.size(), 1);
    `checkh(r[0], 2);
    r = q.find() with (nv);
    `checkh(r.size(), 0);
    r = d.find_index() with (ev);
    `checkh(r.size(), 3);
    r.sort();
    `checkh(r[0], 0);
    `checkh(r[1], 1);
    `checkh(r[2], 2);
    r = d.find_last() with (nv);
    `checkh(r.size(), 0);
    r = f.find_first() with (nv);
    `checkh(r.size(), 0);
    r = f.find_last_index() with (ev);
    `checkh(r.size(), 1);
    `checkh(r[0], 2);
    r = a.find_last() with (ev);
    `checkh(r.size(), 1);
    `checkh(r[0], 2);
    k = a.find_first_index() with (nv);
    `checkh(k.size(), 0);
    wr = w.find() with (item == 1 ? ev : nv);
    `checkh(wr.size(), 1);
    `checkh(wr[0], 100'h1);
    k = w.find_last_index() with (ev);
    `checkh(k.size(), 1);
    `checkh(k[0], 2);
    k = w.find_first_index() with (nv);
    `checkh(k.size(), 0);
  endfunction

  function void run();
    check(m_e, m_n);
    // A copy of an event is the same event
    m_c = m_e;
    check(m_c, m_n);
    // An event assigned null is null, and its copy is not
    m_e = null;
    check(m_c, m_e);
  endfunction

  task trigger();
    // A triggered event is not null
    ->m_c;
    check(m_c, m_e);
  endtask
endclass

module t;
  initial begin
    Cls c;
    c = new;
    c.run();
    c.trigger();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
