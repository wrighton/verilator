// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A deep hierarchy of classes, each with a rand handle of its base class, with no constraints
// to clone from the objects reached through the handles

class C0;
  rand bit [3:0] w;
endclass

class C1 extends C0;
  rand C0 h;
endclass

class C2 extends C1;
  rand C1 h;
endclass

class C3 extends C2;
  rand C2 h;
endclass

class C4 extends C3;
  rand C3 h;
endclass

class C5 extends C4;
  rand C4 h;
endclass

class C6 extends C5;
  rand C5 h;
endclass

class C7 extends C6;
  rand C6 h;
endclass

class C8 extends C7;
  rand C7 h;
endclass

class C9 extends C8;
  rand C8 h;
endclass

class C10 extends C9;
  rand C9 h;
endclass

class C11 extends C10;
  rand C10 h;
endclass

class C12 extends C11;
  rand C11 h;
endclass

class C13 extends C12;
  rand C12 h;
endclass

class C14 extends C13;
  rand C13 h;
endclass

class C15 extends C14;
  rand C14 h;
endclass

class C16 extends C15;
  rand C15 h;
endclass

class C17 extends C16;
  rand C16 h;
endclass

class C18 extends C17;
  rand C17 h;
endclass

class C19 extends C18;
  rand C18 h;
endclass

class C20 extends C19;
  rand C19 h;
endclass

class C21 extends C20;
  rand C20 h;
endclass

class C22 extends C21;
  rand C21 h;
endclass

class C23 extends C22;
  rand C22 h;
endclass

class C24 extends C23;
  rand C23 h;
endclass

class C25 extends C24;
  rand C24 h;
endclass

class C26 extends C25;
  rand C25 h;
endclass

class C27 extends C26;
  rand C26 h;
endclass

class C28 extends C27;
  rand C27 h;
endclass

class C29 extends C28;
  rand C28 h;
endclass

class C30 extends C29;
  rand C29 h;
endclass

class C31 extends C30;
  rand C30 h;
endclass

class C32 extends C31;
  rand C31 h;
endclass

class C33 extends C32;
  rand C32 h;
endclass

class C34 extends C33;
  rand C33 h;
endclass

class C35 extends C34;
  rand C34 h;
endclass

class C36 extends C35;
  rand C35 h;
endclass

class C37 extends C36;
  rand C36 h;
endclass

class C38 extends C37;
  rand C37 h;
endclass

class C39 extends C38;
  rand C38 h;
endclass

module t;
  initial begin
    automatic C39 c = new;
    automatic int randomize_result;
    c.h = new;
    repeat (8) begin
      randomize_result = c.randomize();
      `checkd(randomize_result, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
