// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// 1000 conjuncts of 'foreach'es over a queue whose size is solved, each reading only the index

// verilog_format: off
`define T1(n) foreach (q[i]) i < (n);
`define T10(n) `T1(n) `T1(n+1) `T1(n+2) `T1(n+3) `T1(n+4) `T1(n+5) `T1(n+6) `T1(n+7) `T1(n+8) `T1(n+9)
`define T100(n) `T10(n) `T10(n+10) `T10(n+20) `T10(n+30) `T10(n+40) `T10(n+50) `T10(n+60) `T10(n+70) `T10(n+80) `T10(n+90)
`define T1000(n) `T100(n) `T100(n+100) `T100(n+200) `T100(n+300) `T100(n+400) `T100(n+500) `T100(n+600) `T100(n+700) `T100(n+800) `T100(n+900)
// verilog_format: on

class C;
  rand bit [15:0] q[$];
  // verilog_format: off
  constraint index_c {
    q.size() inside {[1 : 4]};
    `T1000(5)
  }
  // verilog_format: on
endclass

module t;
  initial begin
    automatic C c = new;
    void'(c.randomize());
    $finish;
  end
endmodule
