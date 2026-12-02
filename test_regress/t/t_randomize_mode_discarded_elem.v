// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A rand_mode() call of an element of a rand array whose value is not used still evaluates the
// object and the index of the element (IEEE 1800-2023 13.4.1)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Obj;
  rand bit [6:0] a[2];
  rand bit [6:0] q[$];
endclass

class Getter;
  static Obj obj;
  static int calls;
  static int indexes;
  static function Obj get();
    ++calls;
    if (obj == null) obj = new;
    return obj;
  endfunction
  static function int index();
    ++indexes;
    return 1;
  endfunction
endclass

module t;
  initial begin
    void'(Getter::get().a[0].rand_mode());
    `checkd(Getter::calls, 1);
    void'(Getter::obj.a[Getter::index()].rand_mode());
    `checkd(Getter::indexes, 1);
    Getter::obj.q.push_back(7'd1);
    Getter::obj.q.push_back(7'd2);
    /* verilator lint_off IGNOREDRETURN */
    Getter::get().q[Getter::index()].rand_mode();
    /* verilator lint_on IGNOREDRETURN */
    `checkd(Getter::calls, 2);
    `checkd(Getter::indexes, 2);
    // The modes are unchanged
    `checkd(Getter::obj.a[1].rand_mode(), 1);
    `checkd(Getter::obj.q[1].rand_mode(), 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
