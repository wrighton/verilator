// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Methods inherited on 2**40 paths through diamonds of interface classes, which a walk over each
// path does not finish verilating
interface class A0;
  pure virtual function int f();
endclass
interface class B0;
  pure virtual function int g();
endclass
interface class A1 extends A0, B0;
endclass
interface class B1 extends A0, B0;
endclass
interface class A2 extends A1, B1;
endclass
interface class B2 extends A1, B1;
endclass
interface class A3 extends A2, B2;
endclass
interface class B3 extends A2, B2;
endclass
interface class A4 extends A3, B3;
endclass
interface class B4 extends A3, B3;
endclass
interface class A5 extends A4, B4;
endclass
interface class B5 extends A4, B4;
endclass
interface class A6 extends A5, B5;
endclass
interface class B6 extends A5, B5;
endclass
interface class A7 extends A6, B6;
endclass
interface class B7 extends A6, B6;
endclass
interface class A8 extends A7, B7;
endclass
interface class B8 extends A7, B7;
endclass
interface class A9 extends A8, B8;
endclass
interface class B9 extends A8, B8;
endclass
interface class A10 extends A9, B9;
endclass
interface class B10 extends A9, B9;
endclass
interface class A11 extends A10, B10;
endclass
interface class B11 extends A10, B10;
endclass
interface class A12 extends A11, B11;
endclass
interface class B12 extends A11, B11;
endclass
interface class A13 extends A12, B12;
endclass
interface class B13 extends A12, B12;
endclass
interface class A14 extends A13, B13;
endclass
interface class B14 extends A13, B13;
endclass
interface class A15 extends A14, B14;
endclass
interface class B15 extends A14, B14;
endclass
interface class A16 extends A15, B15;
endclass
interface class B16 extends A15, B15;
endclass
interface class A17 extends A16, B16;
endclass
interface class B17 extends A16, B16;
endclass
interface class A18 extends A17, B17;
endclass
interface class B18 extends A17, B17;
endclass
interface class A19 extends A18, B18;
endclass
interface class B19 extends A18, B18;
endclass
interface class A20 extends A19, B19;
endclass
interface class B20 extends A19, B19;
endclass
interface class A21 extends A20, B20;
endclass
interface class B21 extends A20, B20;
endclass
interface class A22 extends A21, B21;
endclass
interface class B22 extends A21, B21;
endclass
interface class A23 extends A22, B22;
endclass
interface class B23 extends A22, B22;
endclass
interface class A24 extends A23, B23;
endclass
interface class B24 extends A23, B23;
endclass
interface class A25 extends A24, B24;
endclass
interface class B25 extends A24, B24;
endclass
interface class A26 extends A25, B25;
endclass
interface class B26 extends A25, B25;
endclass
interface class A27 extends A26, B26;
endclass
interface class B27 extends A26, B26;
endclass
interface class A28 extends A27, B27;
endclass
interface class B28 extends A27, B27;
endclass
interface class A29 extends A28, B28;
endclass
interface class B29 extends A28, B28;
endclass
interface class A30 extends A29, B29;
endclass
interface class B30 extends A29, B29;
endclass
interface class A31 extends A30, B30;
endclass
interface class B31 extends A30, B30;
endclass
interface class A32 extends A31, B31;
endclass
interface class B32 extends A31, B31;
endclass
interface class A33 extends A32, B32;
endclass
interface class B33 extends A32, B32;
endclass
interface class A34 extends A33, B33;
endclass
interface class B34 extends A33, B33;
endclass
interface class A35 extends A34, B34;
endclass
interface class B35 extends A34, B34;
endclass
interface class A36 extends A35, B35;
endclass
interface class B36 extends A35, B35;
endclass
interface class A37 extends A36, B36;
endclass
interface class B37 extends A36, B36;
endclass
interface class A38 extends A37, B37;
endclass
interface class B38 extends A37, B37;
endclass
interface class A39 extends A38, B38;
endclass
interface class B39 extends A38, B38;
endclass
interface class A40 extends A39, B39;
endclass
interface class B40 extends A39, B39;
endclass
class Leaf implements A40, B40;
  virtual function int f();
    return 1;
  endfunction
  virtual function int g();
    return 2;
  endfunction
endclass
// An interface class inherited second, after the diamonds
interface class Second;
  pure virtual function int h();
endclass
interface class Top extends A40, Second;
endclass
class TopLeaf implements Top;
  virtual function int f();
    return 3;
  endfunction
  virtual function int g();
    return 4;
  endfunction
  virtual function int h();
    return 5;
  endfunction
endclass

class Other;
endclass
module t;
  function automatic int viaSecond(Second s);
    return s.h();
  endfunction

  initial begin
    automatic Leaf l = new;
    automatic A40 deep = l;
    automatic Other o;
    automatic A0 a = l;
    automatic B0 b = l;
    `checkd(l.f(), 1);
    `checkd(l.g(), 2);
    `checkd(a.f(), 1);
    `checkd(b.g(), 2);
    // A cast to an unrelated class searches each base class once
    `checkd($cast(o, deep), 0);
    // An assignment and an argument converting to the interface class inherited second search
    // each base class once
    begin
      automatic TopLeaf tl = new;
      automatic Top top = tl;
      automatic Second sec = top;
      `checkd(sec.h(), 5);
      `checkd(viaSecond(top), 5);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
