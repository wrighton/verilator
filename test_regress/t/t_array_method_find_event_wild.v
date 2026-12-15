// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The find methods of a wildcard associative array, a non-standard extension
// (IEEE 1800-2023 7.8.1), with an event 'with' expression, true unless the event is null
class Cls;
  event m_e;
  event m_n = null;

  function void check();
    int x[*];
    int r[$];
    x = '{"a": 1, "b": 2};
    // verilator lint_off NONSTD
    r = x.find() with (item == 2 ? m_e : m_n);
    // verilator lint_on NONSTD
    `checkh(r.size(), 1);
    `checkh(r[0], 2);
    // verilator lint_off NONSTD
    r = x.find_first() with (m_n);
    // verilator lint_on NONSTD
    `checkh(r.size(), 0);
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
