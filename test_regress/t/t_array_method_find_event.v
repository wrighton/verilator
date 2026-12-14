// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

// The find methods with an event 'with' expression, true unless the event is null
// (IEEE 1800-2023 7.12.1, 15.5.5.3)
class Cls;
  event m_e;
  event m_n = null;

  function void check();
    int q[$];
    int d[];
    int f[3];
    int a[int unsigned];
    bit [99:0] w[int unsigned];
    int x[*];
    int r[$];
    int unsigned k[$];
    bit [99:0] wr[$];
    q = '{1, 2, 3};
    d = q;
    f = '{1, 2, 3};
    a = '{1: 1, 2: 2};
    w = '{1: 1, 2: 2};
    x = '{"a": 1, "b": 2};
    r = q.find() with (item == 2 ? m_e : m_n);
    `checkp(r, "'{'h2}");
    r = q.find() with (m_n);
    `checkp(r, "'{}");
    r = d.find_index() with (m_e);
    `checkp(r, "'{'h0, 'h1, 'h2}");
    r = d.find_last() with (m_n);
    `checkp(r, "'{}");
    r = f.find_first() with (m_n);
    `checkp(r, "'{}");
    r = f.find_last_index() with (m_e);
    `checkp(r, "'{'h2}");
    r = a.find_last() with (m_e);
    `checkp(r, "'{'h2}");
    k = a.find_first_index() with (m_n);
    `checkp(k, "'{}");
    wr = w.find() with (item == 1 ? m_e : m_n);
    `checkp(wr, "'{'h1}");
    k = w.find_last_index() with (m_e);
    `checkp(k, "'{'h2}");
    k = w.find_first_index() with (m_n);
    `checkp(k, "'{}");
    // verilator lint_off NONSTD
    r = x.find() with (item == 2 ? m_e : m_n);
    // verilator lint_on NONSTD
    `checkp(r, "'{'h2}");
  endfunction
endclass

module t;
  initial begin
    Cls c;
    c = new;
    c.check();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
