// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Wide operations on class members read through handles are not expanded per word

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Field;
  logic [2046:0] value;
endclass
class Reg;
  Field fa;
  Field fb;
  function new();
    fa = new;
    fb = new;
  endfunction
endclass
class Model;
  Reg r0;
  Reg r1;
  function new();
    r0 = new;
    r1 = new;
  endfunction
endclass
// verilator lint_off WIDTHEXPAND
class Checker;
  Model m;
  function new();
    m = new;
  endfunction
  function bit match();
    return ((m.r0.fa.value == 16'h9100 && m.r0.fb.value == 1)
            && (m.r1.fa.value == 16'h8100 && m.r1.fb.value == 1))
        || ((m.r0.fa.value == 16'h8100 && m.r0.fb.value == 1)
            && (m.r1.fa.value == 16'h9100 && m.r1.fb.value == 1));
  endfunction
  function bit differs();
    return m.r0.fa.value != m.r1.fa.value;
  endfunction
  function bit any();
    return |m.r1.fb.value;
  endfunction
  function bit tag();
    return m.r0.fa.value inside {16'h8847, 16'h8848};
  endfunction
endclass

module t;
  initial begin
    automatic Checker c = new;
    c.m.r0.fa.value = 16'h9100;
    c.m.r0.fb.value = 1;
    c.m.r1.fa.value = 16'h8100;
    c.m.r1.fb.value = 1;
    `checkd(c.match(), 1);
    `checkd(c.differs(), 1);
    `checkd(c.any(), 1);
    // A bit beyond the constant's width makes the values differ
    c.m.r1.fa.value[2046] = 1'b1;
    `checkd(c.match(), 0);
    c.m.r1.fa.value[2046] = 1'b0;
    c.m.r0.fa.value = 16'h8100;
    c.m.r1.fa.value = 16'h9100;
    `checkd(c.match(), 1);
    c.m.r1.fb.value = 0;
    `checkd(c.match(), 0);
    `checkd(c.any(), 0);
    `checkd(c.tag(), 0);
    c.m.r0.fa.value = 16'h8848;
    `checkd(c.tag(), 1);
    c.m.r1.fa.value = c.m.r0.fa.value;
    `checkd(c.differs(), 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
// verilator lint_on WIDTHEXPAND
