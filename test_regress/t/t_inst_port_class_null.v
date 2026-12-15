// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class C;
  int v;
  function new(int x);
    v = x;
  endfunction
endclass

typedef C c_t;

interface class IC;
endclass

class D extends C;
  function new();
    super.new(0);
  endfunction
endclass

class P #(
    type T = int
);
  T v;
endclass

module sub (
    input C c,
    output int o
);
  always_comb o = (c == null) ? -1 : c.v;
endmodule

module sub_param (
    input P#(int) p,
    output int o
);
  always_comb o = (p == null) ? -1 : 1;
endmodule

module sub_noinl (
    input C c,
    output int o
);
  /*verilator no_inline_module*/
  always_comb o = (c == null) ? -1 : c.v;
endmodule

module sub_kinds (
    input c_t c,
    input IC ic,
    input D d,
    output int o
);
  always_comb o = (c == null && ic == null && d == null) ? -1 : 1;
endmodule

// A null connected to an input port of a class type, as to a class handle connected
module t;
  C h;
  int o_handle, o_null, o_arr[2], o_param, o_noinl, o_kinds;
  sub u_handle (
      .c(h),
      .o(o_handle)
  );
  sub u_null (
      .c(null),
      .o(o_null)
  );
  sub u_arr[1:0] (
      .c(null),
      .o(o_arr)
  );
  sub_param u_param (
      .p(null),
      .o(o_param)
  );
  sub_kinds u_kinds (
      .c(null),
      .ic(null),
      .d(null),
      .o(o_kinds)
  );
  sub_noinl u_noinl (
      .c(null),
      .o(o_noinl)
  );

  initial begin
    h = new(5);
    #1;
    `checkd(o_handle, 5);
    `checkd(o_null, -1);
    `checkd(o_arr[0], -1);
    `checkd(o_arr[1], -1);
    `checkd(o_param, -1);
    `checkd(o_noinl, -1);
    `checkd(o_kinds, -1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
