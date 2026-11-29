// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// constraint_mode() through the class scope, as 'C::c' (IEEE 1800-2023 8.23, 18.9): of a static
// constraint (IEEE 1800-2023 18.5.11) from a module, from a method of a derived class and of an
// unrelated class; of a constraint that is not static on 'this' from a method of a derived class

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class D;
  rand bit [7:0] w;
  static constraint sc {w > 200;}
  constraint k {w < 250;}
endclass

class E extends D;
  function void set(bit on);
    D::sc.constraint_mode(on);
  endfunction
  function int get();
    return D::sc.constraint_mode();
  endfunction
  function void setk(bit on);
    D::k.constraint_mode(on);
  endfunction
  function int getk();
    return D::k.constraint_mode();
  endfunction
endclass

class Other;
  static function void set(bit on);
    D::sc.constraint_mode(on);
  endfunction
endclass

module t;
  int randomize_result;

  initial begin
    automatic D d = new;
    automatic E e = new;
    D::sc.constraint_mode(0);
    `checkd(D::sc.constraint_mode(), 0);
    `checkd(d.sc.constraint_mode(), 0);
    `checkd(e.get(), 0);
    repeat (20) begin
      randomize_result = d.randomize() with {w < 100;};
      `checkd(randomize_result, 1);
      `checkd(d.w < 100, 1);
    end
    D::sc.constraint_mode(1);
    `checkd(D::sc.constraint_mode(), 1);
    `checkd(e.sc.constraint_mode(), 1);
    repeat (20) begin
      randomize_result = d.randomize();
      `checkd(randomize_result, 1);
      `checkd(d.w > 200 && d.w < 250, 1);
    end
    e.set(0);
    `checkd(d.sc.constraint_mode(), 0);
    randomize_result = e.randomize() with {w < 100;};
    `checkd(randomize_result, 1);
    Other::set(1);
    `checkd(e.get(), 1);
    randomize_result = e.randomize();
    `checkd(randomize_result, 1);
    `checkd(e.w > 200 && e.w < 250, 1);
    begin
      automatic E e2 = new;
      D::sc.constraint_mode(0);
      e.setk(0);
      `checkd(e.getk(), 0);
      `checkd(e.k.constraint_mode(), 0);
      `checkd(e2.getk(), 1);
      repeat (20) begin
        randomize_result = e.randomize() with {w > 250;};
        `checkd(randomize_result, 1);
        `checkd(e.w > 250, 1);
        randomize_result = e2.randomize();
        `checkd(randomize_result, 1);
        `checkd(e2.w < 250, 1);
      end
      e.setk(1);
      `checkd(e.getk(), 1);
      repeat (20) begin
        randomize_result = e.randomize();
        `checkd(randomize_result, 1);
        `checkd(e.w < 250, 1);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
