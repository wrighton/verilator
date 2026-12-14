// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Antmicro Ltd
// SPDX-License-Identifier: CC0-1.0

module t;
  initial begin
    int q[5];

    q.mex;

    $write("*-* All Finished *-*\n");
    $finish;
  end

  // Reduction 'with' expressions must be integral or real; unique 'with' expressions need
  // relational operators; find 'with' expressions must be Boolean
  class Cls;
  endclass
  initial begin
    typedef struct {int a;} us_t;
    int qi[$];
    int di[];
    int ui[2];
    int wci[*];
    int qn[int unsigned];
    bit [64:0] wi[int unsigned];
    Cls qc[$];
    string sq[$];
    int r[$];
    int n;
    longint ln;
    bit [64:0] wr[$];
    string s;
    Cls h;
    chandle c;
    event e;
    us_t us;
    $display(qi.sum() with (item == 1 ? s : "b"));
    $display(wi.sum() with (s));
    $display(wi.product() with (s));
    $display(wi.and() with (s));
    $display(wi.or() with (s));
    $display(wi.xor() with (s));
    $display(qi.and() with (real'(item)));
    $display(qc.or() with (item));
    n = qi.sum() with (h);
    n = qc.sum() with (h);
    n = sq.sum() with (h);
    ln = qi.product() with (s);
    if (qi.sum() with (s)) $stop;
    h = qi.sum() with (s);
    us = qi.sum() with (us);
    $display(di.xor() with (s));
    $display(ui.sum() with (s));
    $display(wci.product() with (s));
    r = qi.unique() with (item == 1 ? h : null);
    r = qi.unique_index with (c);
    wr = wi.unique() with (e);
    r = wi.unique_index with (h);
    r = qi.find() with (us);
    r = qi.find_index() with (us);
    r = qi.find_first() with (s);
    wr = wi.find_last() with (s);
    r = wi.find_first_index() with (us);
    r = wci.find() with (us);
    // Legal
    $display(qi.sum() with (real'(item)));
    $display(wi.sum() with (item.index));
    r = qi.unique() with ($sformatf("%0d", item));
    r = wi.unique_index with (real'(item));
    r = qi.find() with (real'(item));
    r = qi.find_last() with (c);
    r = qn.find() with (e);
    r = qi.find() with (e);
    r = wr.find_index() with (e);
  end
endmodule
