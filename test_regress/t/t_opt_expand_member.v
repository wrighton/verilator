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

class Inner;
  logic [1299:0] v;
endclass
class Middle;
  Inner inner = new;
endclass
class Outer;
  Middle middle = new;
endclass
class Cls;
  Outer a = new;
  Outer b = new;

  // The third constant is wider than the others
  function automatic bit is_equal();
    return (a.middle.inner.v == 1300'd6 && b.middle.inner.v == 1300'd9)
        || a.middle.inner.v == 1300'h5_0000_0001;
  endfunction
  function automatic bit is_unequal();
    return a.middle.inner.v != b.middle.inner.v;
  endfunction
  function automatic bit reduce_or();
    return |b.middle.inner.v;
  endfunction
  function automatic bit reduce_xor();
    return ^a.middle.inner.v;
  endfunction
  function automatic bit is_inside();
    return a.middle.inner.v inside {1300'd21, 1300'h7_0000_0000_0000};
  endfunction
endclass

module t;
  Cls c;

  initial begin
    c = new;
    c.a.middle.inner.v = 6;
    c.b.middle.inner.v = 9;
    `checkd(c.is_equal(), 1);
    `checkd(c.is_unequal(), 1);
    `checkd(c.reduce_or(), 1);
    `checkd(c.reduce_xor(), 0);
    `checkd(c.is_inside(), 0);

    // A bit above those of the constants
    c.a.middle.inner.v[1187] = 1;
    `checkd(c.is_equal(), 0);
    `checkd(c.reduce_xor(), 1);
    c.a.middle.inner.v = 1300'h5_0000_0001;
    `checkd(c.is_equal(), 1);
    c.a.middle.inner.v[70] = 1;
    `checkd(c.is_equal(), 0);

    c.a.middle.inner.v = 21;
    `checkd(c.is_inside(), 1);
    c.a.middle.inner.v[1299] = 1;
    `checkd(c.is_inside(), 0);
    c.a.middle.inner.v = 1300'h7_0000_0000_0000;
    `checkd(c.is_inside(), 1);

    // A bit of the last word
    c.b.middle.inner.v = c.a.middle.inner.v;
    `checkd(c.is_unequal(), 0);
    c.b.middle.inner.v[1290] = 1;
    `checkd(c.is_unequal(), 1);
    c.b.middle.inner.v = 0;
    `checkd(c.reduce_or(), 0);
    c.b.middle.inner.v[1299] = 1;
    `checkd(c.reduce_or(), 1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
