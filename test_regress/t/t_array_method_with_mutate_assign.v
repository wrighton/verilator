// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

typedef class Node;

class Holder;
  Node q[$];
  Node aa[int];
endclass

class Node;
  Holder h;
  int v;
endclass

// An array changed by an assignment through the 'with' item
module t;
  localparam int N = 200;  // Elements, over several blocks of the queue's storage

  initial begin
    Holder hh;
    Node n;
    Node rn[$];
    Node nq[$];
    Node one[int];
    hh = new;
    for (int i = 0; i < N; ++i) begin
      n = new;
      n.h = hh;
      n.v = i;
      hh.q.push_back(n);
      hh.aa[i] = n;
    end
    nq = '{hh.q[0]};
    one[0] = hh.q[0];
    // verilator lint_off ASSIGNEQEXPR
    hh.q.sort with ($size((item.h.q = nq)) * 0 - item.v);
    `checkd(hh.q.size(), 1);
    // Of the associative array: the keys removed are not visited
    rn = hh.aa.find with (int'((item.h.aa = one) != one) + item.v >= 0);
    `checkd(rn.size(), 1);
    for (int i = 0; i < N; ++i) hh.aa[i] = n;
    rn = hh.aa.max with (int'((item.h.aa = one) != one) + item.v);
    `checkd(rn.size(), 1);
    // verilator lint_on ASSIGNEQEXPR
    // Break the cycles of handles, so no element is left unfreed
    hh.q.delete();
    hh.aa.delete();
    if (rn[0] != one[0]) `stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
