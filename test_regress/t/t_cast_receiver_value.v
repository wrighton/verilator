// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

// Methods called on a cast whose value is not its operand: a method reading the cast reads its
// value, and one writing the cast writes a copy (IEEE 1800-2023 6.24.1, 7.12)
module t;
  typedef int q_t[$];
  typedef int d_t[];
  typedef int r_t[2:0];
  typedef string s_t;

  typedef struct {int a[3][2];} st_t;

  class C;
    int q[$];
    static int sq[$];
    int aa[int];
  endclass

  function automatic q_t countdown(int n);
    for (int i = n; i > 0; --i) countdown.push_back(i);
  endfunction

  initial begin
    begin : queue_cast
      int q[$];
      int r[$];
      q = '{3, 1, 2};
      // Writing methods leave the operand unchanged
      q_t'(q).sort();
      `checkp(q, "'{'h3, 'h1, 'h2}");
      type(q)'(q).rsort();
      `checkp(q, "'{'h3, 'h1, 'h2}");
      q_t'(q).sort() with (-item);
      `checkp(q, "'{'h3, 'h1, 'h2}");
      q_t'(q).reverse();
      q_t'(q).push_back(4);
      q_t'(q).insert(0, 5);
      q_t'(q).delete(1);
      q_t'(q).delete();
      `checkp(q, "'{'h3, 'h1, 'h2}");
      // Popping returns the element of the copy
      `checkh(q_t'(q).pop_front(), 3);
      `checkh(q_t'(q).pop_back(), 2);
      `checkp(q, "'{'h3, 'h1, 'h2}");
      // Reading methods read the value
      `checkh(q_t'(q).sum(), 6);
      `checkh(type(q)'(q).product(), 6);
      `checkh(q_t'(q).size(), 3);
      r = q_t'(q).min();
      `checkp(r, "'{'h1}");
      r = q_t'(q).max();
      `checkp(r, "'{'h3}");
      r = q_t'(q).unique();
      `checkp(r, "'{'h3, 'h1, 'h2}");
      r = q_t'(q).find(x) with (x > 1);
      `checkp(r, "'{'h3, 'h2}");
      r = q_t'(q).find_first_index(x) with (x == 2);
      `checkp(r, "'{'h2}");
    end
    begin : dynamic_from_queue
      int q[$];
      q = '{6, 4, 5};
      d_t'(q).sort();
      `checkp(q, "'{'h6, 'h4, 'h5}");
      `checkh(d_t'(q).sum(), 15);
    end
    begin : reordered_fixed
      int f[0:2];
      f = '{3, 1, 2};
      // The cast reverses the order of the elements
      r_t'(f).sort();
      r_t'(f).reverse();
      `checkp(f, "'{'h3, 'h1, 'h2}");
      `checkh(r_t'(f).sum(), 6);
    end
    begin : conditional_operand
      int a[];
      int b[];
      a = '{1, 2};
      b = '{5, 8};
      // The cast of a conditional array is its value
      d_t'($test$plusargs("b") ? b : a).reverse();
      `checkp(a, "'{'h1, 'h2}");
      `checkh(d_t'($test$plusargs("b") ? b : a).sum(), 3);
    end
    begin : function_result
      `checkh(q_t'(countdown(4)).sum(), 10);
      `checkh(q_t'(countdown(4)).pop_front(), 4);
      q_t'(countdown(2)).sort();
    end
    begin : string_cast
      string str;
      logic [23:0] packed_str;
      str = "abc";
      packed_str = "xyz";
      string'(str).putc(0, "x");
      s_t'(str).putc(1, "y");
      type(str)'(str).putc(2, "z");
      string'(str).itoa(5);
      s_t'(str).hextoa(255);
      `checks(str, "abc");
      `checkh(string'(str).len(), 3);
      `checks(s_t'(str).toupper(), "ABC");
      `checks(string'(str).substr(1, 2), "bc");
      `checkh(string'(packed_str).getc(0), "x");
      `checks(string'(packed_str).toupper(), "XYZ");
    end
    begin : struct_from_bits
      bit [191:0] raw;
      for (int i = 0; i < 6; ++i) raw[i*32+:32] = i + 1;
      // The first element of the cast is the most significant bits
      st_t'(raw).a[1].reverse();
      `checkh(raw[63:0], 64'h00000002_00000001);
      `checkh(st_t'(raw).a[1].sum(), 7);
      `checkh(st_t'(raw).a[2].sum() with (item * 2), 6);
    end
    begin : class_handle
      C h;
      int k;
      h = new;
      h.q = '{2, 3, 1};
      // A cast of a handle refers to the same object
      C'(h).q.sort();
      `checkp(h.q, "'{'h1, 'h2, 'h3}");
      C'(h).q.push_back(4);
      `checkp(h.q, "'{'h1, 'h2, 'h3, 'h4}");
      C'(h).sq.push_back(5);
      `checkp(C::sq, "'{'h5}");
      h.aa[7] = 70;
      h.aa[2] = 20;
      k = 3;
      // A reference argument is written
      `checkh(C'(h).aa.first(k), 1);
      `checkh(k, 2);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
