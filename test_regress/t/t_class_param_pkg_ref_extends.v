// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

package reg_pkg;
  class registry #(
      type T = int
  );
    static function int width();
      return $bits(T);
    endfunction
  endclass
  class object_registry #(
      type T = int
  );
    static function int one();
      return 1;
    endfunction
  endclass
endpackage

package seq_pkg;
  class base #(
      type REQ = int,
      type RSP = REQ
  );
  endclass
  // Package-qualified parameterized classes, also this one, named in a class extending a
  // parameterized class
  class sqr #(
      type REQ = int,
      type RSP = REQ
  ) extends base #(REQ, RSP);
    typedef reg_pkg::object_registry#(seq_pkg::sqr#(REQ, RSP)) type_id;
    typedef reg_pkg::registry#(RSP) rsp_id;
    reg_pkg::registry #(REQ) req_reg;
  endclass
endpackage

// A name an extended class template declares, inherited, shadows a package of that name
package public_t;
  typedef logic [2:0] value_t;
endpackage

package shadow_x;
  typedef logic [31:0] t;
endpackage

class Wrapper #(
    type T = byte
);
  typedef T value_t;
endclass

class Base #(
    type T = byte
);
  typedef Wrapper#(T) public_t;
endclass

class Derived extends Base #(logic [6:0]);
  public_t::value_t value;
endclass

package env;
  class public_t;
    typedef logic [4:0] value_t;
  endclass
  class Derived extends Base #(logic [6:0]);
    public_t::value_t value;
  endclass
endpackage

class holder #(
    int N = 1
);
  typedef logic [N-1:0] t;
endclass

class shadow_base #(
    int P = 1
);
  typedef holder#(P) shadow_x;
endclass

class shadow_derived extends shadow_base #(5);
  shadow_x::t v;
endclass

module t;
  initial begin
    `checkd(seq_pkg::sqr#(logic [6:0])::type_id::one(), 1);
    `checkd(seq_pkg::sqr#(logic [6:0])::rsp_id::width(), 7);
    `checkd(seq_pkg::sqr#(int, logic [4:0])::rsp_id::width(), 5);
    begin
      automatic Derived d = new;
      automatic env::Derived ed = new;
      automatic shadow_derived sd = new;
      `checkd($bits(d.value), 7);
      `checkd($bits(ed.value), 7);
      `checkd($bits(sd.v), 5);
    end
    begin
      automatic seq_pkg::sqr #(logic [2:0]) s = new;
      s.req_reg = new;
      `checkd(s.req_reg.width(), 3);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
