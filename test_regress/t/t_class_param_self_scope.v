// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Inside a class extending a parameterized base, a member named through the bare class name is
// the current specialization's (IEEE 1800-2023 8.25.1); with '#()' it is the default one's
class B #(
    int W = 3
);
  static int sx = W;
  localparam int LX = W;
  typedef logic [W-1:0] BT;
  static function int bw();
    return W;
  endfunction
endclass

class C #(
    int K = 3
) extends B #(K);
  localparam int LK = K;
  static int sk = K;
  function int own_param();
    return C::K;
  endfunction
  function int own_local();
    return C::LK;
  endfunction
  function int own_static();
    return C::sk;
  endfunction
  function int base_static();
    return C::sx;
  endfunction
  function int base_local();
    return C::LX;
  endfunction
  function int base_func();
    return C::bw();
  endfunction
  function int base_type();
    C::BT v;
    return $bits(v);
  endfunction
  function int dflt_local();
    return C#()::LK;
  endfunction
endclass

module t;
  initial begin
    C #(7) c7;
    C #(9) c9;
    C #() c3;
    c7 = new;
    c9 = new;
    c3 = new;
    `checkd(c7.own_param(), 7);
    `checkd(c7.own_local(), 7);
    `checkd(c7.own_static(), 7);
    `checkd(c7.base_static(), 7);
    `checkd(c7.base_local(), 7);
    `checkd(c7.base_func(), 7);
    `checkd(c7.base_type(), 7);
    `checkd(c7.dflt_local(), 3);
    `checkd(c9.own_local(), 9);
    `checkd(c9.base_local(), 9);
    `checkd(c3.own_local(), 3);
    `checkd(c3.base_local(), 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
