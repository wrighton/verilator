// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH.
// SPDX-License-Identifier: CC0-1.0

// Test static constraint_mode() support per IEEE 1800-2023 18.4, 18.8
// Static constraint mode should be shared across all instances.

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class StaticConstraintTest;
  rand bit [7:0] value;

  // Static constraint - shared across all instances
  static constraint static_con {value inside {[10 : 15]};}

  // Non-static constraint for comparison
  constraint instance_con {value > 5;}
endclass

// constraint_mode() through the class scope, as 'C::c' (IEEE 1800-2023 8.23, 18.9): of a static
// constraint (18.5.10) from a module, from a method of a derived class and of an unrelated
// class; of a constraint that is not static on 'this' from a method of a derived class
class D;
  rand bit [8:0] w;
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
  // On an object, also in a static method
  static function void setk_of(D o, bit on);
    o.k.constraint_mode(on);
  endfunction
  static function void set_all_of(D o, bit on);
    o.constraint_mode(on);
  endfunction
endclass

module t;
  StaticConstraintTest obj1, obj2;

  initial begin
    // Before any object
    `checkd(StaticConstraintTest::static_con.constraint_mode(), 1);
    `checkd(D::sc.constraint_mode(), 1);

    obj1 = new();
    obj2 = new();

    // Test: Verify static constraint_mode getter works
    if (obj1.static_con.constraint_mode() != 1) $stop;
    if (obj2.static_con.constraint_mode() != 1) $stop;

    // Test: Disable static constraint on one instance
    obj1.static_con.constraint_mode(0);

    // Verify the state is shared across all instances
    if (obj1.static_con.constraint_mode() != 0) $stop;
    if (obj2.static_con.constraint_mode() != 0) $stop;

    // Test: Re-enable static constraint via different instance
    obj2.static_con.constraint_mode(1);

    // Verify state is updated for all instances
    if (obj1.static_con.constraint_mode() != 1) $stop;
    if (obj2.static_con.constraint_mode() != 1) $stop;

    // Test: Verify randomization respects constraint mode when enabled
    obj1.static_con.constraint_mode(1);
    obj1.instance_con.constraint_mode(1);
    for (int i = 0; i < 10; i++) begin
      void'(obj1.randomize());
      if (!(obj1.value inside {[10 : 15]})) $stop;
      if (!(obj1.value > 5)) $stop;
    end

    // Test: Disable static constraint and verify randomization changes
    obj1.static_con.constraint_mode(0);
    // With static_con disabled, value only needs to be > 5
    for (int i = 0; i < 10; i++) begin
      obj1.value = 1;  // Reset to low value
      void'(obj1.randomize());
      if (!(obj1.value > 5)) $stop;
    end

    begin
      automatic D d;
      automatic E e;
      automatic E e2;
      int randomize_result;
      // Off before the first object, so for the objects made after
      D::sc.constraint_mode(0);
      d = new;
      e = new;
      e2 = new;
      `checkd(D::sc.constraint_mode(), 0);
      `checkd(d.sc.constraint_mode(), 0);
      `checkd(e.get(), 0);
      repeat (20) begin
        randomize_result = d.randomize() with {w < 100;};
        `checkd(randomize_result, 1);
        `checkd(d.w < 100, 1);
      end
      D::sc.constraint_mode(1);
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
      // Of 'this', through the class scope from a derived class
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
      // On an object, in a static method
      Other::setk_of(e2, 0);
      `checkd(e2.getk(), 0);
      `checkd(e.getk(), 1);
      Other::set_all_of(e2, 1);
      `checkd(e2.getk(), 1);
      `checkd(D::sc.constraint_mode(), 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
