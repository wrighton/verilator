// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Methods called on the result of a system function call
module t;
  int cnt;
  int q[$] = '{1, 22, 333};
  int found[$];
  string s = "xy";

  function automatic int count(int x);
    cnt++;
    return x;
  endfunction

  initial begin
    int r;
    int zero;
    string tn;
    zero = 0;
    `checkh($sformatf("%0d", 12).len(), 2);
    `checkh($psprintf("%0d", 123).len(), 3);
    `checks($sformatf("ab%0d", 7).toupper(), "AB7");
    `checkh($sformatf("%0d", 42).atoi(), 42);
    `checkh($sformatf("%s", "hello").getc(1), "e");
    `checks($sformatf("%s", "hello").substr(1, 3), "ell");
    `checkh($sformatf("%s", "hello").substr(1, 3).len(), 3);
    `checkh($sformatf("%s", s).compare("xy"), 0);
    `checkh($sformatf("%0d", 1234).len, 4);
    `checks($typename(r).toupper(), "INT");
    `checkh({s, s}.len(), 4);
    // An argument that is a function call
    `checkh($sformatf("%0d", count(9)).len(), 1);
    `checkh(cnt, 1);
    tn = $typename(r + count(2));
    `checkh($typename(r + count(2)).len(), tn.len());
    `checkh($typename(r + 1).len, tn.len());
    // Inside a 'with' clause
    r = q.sum with ($sformatf("%0d", item).len());
    `checkh(r, 6);
    r = q.sum with ($sformatf("%0d%0d", item, count(item)).len());
    `checkh(r, 12);
    `checkh(cnt, 4);
    found = q.find with ($sformatf("%0d", item).len() == 2);
    `checkh(found.size(), 1);
    `checkh(found[0], 22);
    r = (q.sum with ($sformatf("%0d%0d", item, count(item)).len())) * zero;
    `checkh(r, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
