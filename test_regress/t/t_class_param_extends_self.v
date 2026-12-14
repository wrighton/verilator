// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Base classes specialized with the derived class or its parameters
// (IEEE 1800-2023 8.25, 8.25.1)
class Base #(
    type T = int
);
  T peer;
  static function int id();
    return 5;
  endfunction
endclass

class ValBase #(
    int P = 0
);
  int p = P;
endclass

class ValueCls #(
    int N = 3
) extends Base #(ValueCls #(N));
  int n = N;
endclass

class TypeCls #(
    type U = int
) extends Base #(TypeCls #(U));
  U u;
endclass

// A bare class name is the current specialization
class BareCls #(
    int N = 3
) extends Base #(BareCls);
  int n = N;
endclass

class BareValueCls #(
    int N = 1
) extends ValBase #(BareValueCls::N);
endclass

class BareTypeCls #(
    type U = int
) extends Base #(BareTypeCls::U);
endclass

// Another specialization of the class itself
class DefaultCls #(
    int N = 1
) extends ValBase #(DefaultCls#()::N);
endclass

class FixedCls #(
    int N = 0
) extends Base #(FixedCls #(0));
endclass

module t;
  initial begin
    automatic ValueCls #(13) v13 = new;
    automatic ValueCls v3 = new;
    v13.peer = v13;
    v3.peer = v3;
    `checkd(v13.peer.n, 13);
    `checkd(v3.peer.n, 3);
    `checkd(ValueCls#(13)::id(), 5);
  end

  initial begin
    automatic TypeCls #(byte) tb = new;
    automatic TypeCls #(byte) tb2 = new;
    tb2.u = -7;
    tb.peer = tb2;
    `checkd(tb.peer.u, -7);
    `checkd($bits(tb.peer.u), 8);
  end

  initial begin
    automatic BareCls #(5) b5 = new;
    b5.peer = b5;
    `checkd(b5.peer.n, 5);
  end

  initial begin
    automatic BareValueCls #(7) bv = new;
    automatic BareTypeCls #(byte) bt = new;
    `checkd(bv.p, 7);
    `checkd($bits(bt.peer), 8);
  end

  initial begin
    automatic DefaultCls #(7) d7 = new;
    automatic FixedCls #(5) f5 = new;
    automatic FixedCls #(0) f0 = new;
    `checkd(d7.p, 1);
    f5.peer = f0;
    `checkd(f5.peer == f0, 1'b1);
  end

  initial begin
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
