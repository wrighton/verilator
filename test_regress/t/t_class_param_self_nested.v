// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Inside the class, a nested class named through the bare class name is the current
// specialization's (IEEE 1800-2023 8.25.1); with '#()' it is the default one's
class Outer #(
    int P = 1
);
  class Inner;
    function int f();
      return P;
    endfunction
  endclass
  Outer::Inner m;
  function int g();
    Outer::Inner i;
    i = new;
    return i.f();
  endfunction
  extern function int h();
  function int k(Outer::Inner a);
    return a.f();
  endfunction
  function int d();
    Outer#()::Inner i;
    i = new;
    return i.f();
  endfunction
  function int b();
    Inner i;
    i = new;
    return i.f();
  endfunction
endclass

function int Outer::h();
  Outer::Inner i;
  i = new;
  return i.f();
endfunction

module t;
  initial begin
    Outer #(4) o4;
    Outer #(6) o6;
    Outer #() o1;
    o4 = new;
    o6 = new;
    o1 = new;
    `checkd(o4.g(), 4);
    `checkd(o6.g(), 6);
    `checkd(o1.g(), 1);
    `checkd(o4.h(), 4);
    `checkd(o6.h(), 6);
    o4.m = new;
    `checkd(o4.m.f(), 4);
    `checkd(o4.k(o4.m), 4);
    `checkd(o4.d(), 1);
    `checkd(o4.b(), 4);
    `checkd(o6.b(), 6);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
