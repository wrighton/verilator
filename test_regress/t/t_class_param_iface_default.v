// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2027 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An interface is given the type parameter of a module. The default of that is a class with its
// own default written out, which is another class with parameters.

class Value #(
    int VALUE = 2
);
  static function int get();
    return VALUE;
  endfunction
endclass

class Derived #(
    type base_t = Value#(4)
) extends base_t;
endclass

class Member #(
    type member_t = Value#(4)
);
  member_t member;
  static function int get();
    return member_t::get() + 10;
  endfunction
endclass

interface Iface #(
    parameter type param_t = int
);
  function automatic int get();
    return param_t::get();
  endfunction
endinterface

module Sub #(
    parameter type derived_t = Derived#(Value#(4)),
    parameter type member_t = Member#(Value#(4))
);
  Iface #(.param_t(derived_t)) derived ();
  Iface #(.param_t(member_t)) member ();
endmodule

module t;
  Sub sub_default ();
  Sub #(.derived_t(Derived#(Value#(5)))) sub_derived ();
  Sub #(.member_t(Member#(Value#(6)))) sub_member ();

  initial begin
    `checkd(sub_default.derived.get(), 4);
    `checkd(sub_default.member.get(), 14);
    `checkd(sub_derived.derived.get(), 5);
    `checkd(sub_derived.member.get(), 14);
    `checkd(sub_member.derived.get(), 4);
    `checkd(sub_member.member.get(), 16);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
