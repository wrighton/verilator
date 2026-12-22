// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

class class_a;
  typedef logic [31:0] type_1;
endclass

class class_b;
  typedef logic [31:0] type_1;
  typedef logic [63:0] type_2;
endclass

class Holder;
  class Item #(
      int N = 1
  );
    localparam int W = N + 100;
    static function int width();
      return W;
    endfunction
  endclass
endclass

class Sized #(
    int N = 1
);
  typedef logic [N-1:0] value_t;
endclass

typedef Holder holder_t;
// A typedef naming a class through a typedef of a class
typedef holder_t::Item#(5) top_item_t;
typedef Sized#(9) sized9_t;
typedef sized9_t::value_t sized9_value_t;

class Scoped;
  typedef Holder scope_t;
  typedef scope_t::Item#(7) item_t;
  class Derived extends item_t;
    static function int derivedWidth();
      return width();
    endfunction
  endclass
endclass

module top #(
    parameter type class_t = class_a
) (
    input logic in_val
);

  typedef class_t::type_2 local_type_2;
  local_type_2 internal_sig;

endmodule

module t;

  top #(.class_t(class_b)) dut (.in_val('0));

  initial begin
    `checkd(top_item_t::W, 105);
    `checkd(Scoped::item_t::W, 107);
    `checkd(Scoped::Derived::derivedWidth(), 107);
    `checkd($bits(sized9_value_t), 9);
    dut.internal_sig = $c(1);
    `checkd(dut.internal_sig, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
