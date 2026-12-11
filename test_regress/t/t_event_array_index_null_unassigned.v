// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An event read from an event array at an index out of range is null (IEEE 1800-2023 7.4.6),
// read as a value in a design assigning no event
class Cls;
  event a[3];
  int idx = 23;
  function bit isNull(event e);
    return e == null;
  endfunction
endclass

module t;
  initial begin
    Cls c;
    c = new;
    `checkd(c.a[c.idx] == null, 1'b1);
    `checkd(c.isNull(c.a[c.idx]), 1'b1);
    c.idx = 1;
    `checkd(c.a[c.idx] == null, 1'b0);
    `checkd(c.isNull(c.a[c.idx]), 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
