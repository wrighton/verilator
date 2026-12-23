// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Disables of tasks in classes extending a parameterized class: of the class's own tasks, which
// hide those of the same name in a super class, and of inherited ones, in the specialization the
// class extends (IEEE 1800-2023 8.13, 8.25, 9.6.2)
package Pkg;
  int n_pkg = 0;
  task automatic run_pkg();
    #10;
    ++n_pkg;
    #10;
    ++n_pkg;
  endtask
endpackage

interface class Icls;
  pure virtual task stop();
endclass

interface class IclsParam #(
    int K = 0
);
  pure virtual task stop_param();
endclass

class Base #(
    int K = 0
);
  static int n_inherited = 0, n_extern = 0, n_same = 0, n_virt = 0;
  task run_inherited();
    #10;
    ++n_inherited;
    #10;
    ++n_inherited;
  endtask
  extern task run_extern();
  task run_same();
    #10;
    ++n_same;
    #10;
    ++n_same;
  endtask
  virtual task run_virt();
    #10;
    ++n_virt;
    #10;
    ++n_virt;
  endtask
  static int n_local = 0;
  local task run_local();
    #10;
    ++n_local;
    #10;
    ++n_local;
  endtask
  task start_local();
    run_local();
  endtask
endclass

task Base::run_extern();
  #10;
  ++n_extern;
  #10;
  ++n_extern;
endtask

class Empty #(
    int K = 0
);
endclass

class Mid #(
    int K = 0
) extends Base #(K);
endclass

// Extends 'Base#(K + 1)' through another class
class Derived #(
    int K = 0
) extends Mid #(K + 1);
  static int n_own = 0, n_own_extern = 0, n_same = 0, n_virt = 0;
  int n_self = 0, n_fork = 0;
  task run_own();
    #10;
    ++n_own;
    #10;
    ++n_own;
  endtask
  extern task run_own_extern();
  task run_same();
    #10;
    ++n_same;
    #10;
    ++n_same;
  endtask
  virtual task run_virt();
    #10;
    ++n_virt;
    #10;
    ++n_virt;
  endtask
  task kill();
    disable run_own;
    disable run_own_extern;
    disable run_same;
    disable run_virt;
    disable run_inherited;
    disable run_extern;
  endtask
  task run_self();
    #1;
    ++n_self;
    if (K == 1) disable run_self;
    ++n_self;
  endtask
  task kill_pkg();
    import Pkg::*;
    disable run_pkg;
  endtask
  task run_fork();
    fork
      #10 ++n_fork;
    join_none
    #1;
    disable fork;
  endtask
endclass

task Derived::run_own_extern();
  #10;
  ++n_own_extern;
  #10;
  ++n_own_extern;
endtask

// Not parameterized itself
class Plain extends Base #(9) implements Icls;
  virtual task stop();
    disable run_virt;
  endtask
endclass

// Of tasks of a class that is not parameterized, inherited through one that is
class Bottom;
  int n = 0;
  static int n_static = 0;
  task run_bottom(int count);
    #10;
    n += count;
    #10;
    n += count;
  endtask
  static task automatic run_bottom_static(int count);
    #10;
    n_static += count;
    #10;
    n_static += count;
  endtask
endclass
class Between #(
    int R = 1
) extends Bottom;
endclass
class Top extends Between #(5);
  task kill();
    disable run_bottom;
    disable run_bottom_static;
  endtask
endclass

// Never used, so what its disable names is not needed
class Unused #(
    type T = Base #(1)
) extends T;
  task kill();
    disable run_same;
  endtask
endclass

// A class in the class it extends another specialization of
class Nest #(
    int K = 0
);
  static int n = 0;
  static task run_nest();
    #10;
    ++n;
    #10;
    ++n;
  endtask
  class Inner extends Nest #(5);
    task kill();
      disable run_nest;
    endtask
  endclass
endclass

module sub;
  int n = 0;
  task run_sub();
    #10;
    ++n;
    #10;
    ++n;
  endtask
  initial run_sub();
endmodule

module t;
  sub u_sub0 ();
  sub u_sub1 ();

  // Of tasks outside of the class, by a path and by a plain name
  int n_module = 0;
  task run_module();
    #10;
    ++n_module;
    #10;
    ++n_module;
  endtask
  // Not hidden in the class by the local task of the same name of the class it extends
  int n_not_hidden = 0;
  task run_local();
    #10;
    ++n_not_hidden;
    #10;
    ++n_not_hidden;
  endtask
  // Hidden in the class by the inherited task of the same name
  int n_hidden = 0;
  initial begin : run_same
    #10;
    ++n_hidden;
    #10;
    ++n_hidden;
  end
  class Outside extends Base #(7);
    task kill();
      disable u_sub1.run_sub;
      disable run_module;
      disable run_same;
      disable run_local;
    endtask
  endclass

  // Of a task inherited by the class around, and of a block hiding an inherited task
  class Around extends Base #(8);
    static int n_block = 0;
    class Inner extends Empty #(1);
      task kill();
        disable run_inherited;
      endtask
    endclass
    task run_block();
      begin : run_virt
        ++n_block;
        disable run_virt;
        ++n_block;
      end
    endtask
  endclass

  // Of a class that only implements interface classes
  int n_implements = 0;
  task run_implements();
    #10;
    ++n_implements;
    #10;
    ++n_implements;
  endtask
  class Implements implements IclsParam #(3), Icls;
    virtual task stop_param();
      disable run_implements;
    endtask
    virtual task stop();
      disable run_implements;
    endtask
  endclass

  initial begin
    automatic Top top = new;
    automatic Bottom bottom = new;
    fork
      top.run_bottom(1);
      bottom.run_bottom(1);
      top.run_bottom_static(1);
    join_none
    #15 top.kill();
    #10;
    `checkd(top.n, 1);
    `checkd(bottom.n, 1);
    `checkd(Bottom::n_static, 1);
  end

  initial begin
    automatic Implements impl = new;
    automatic Outside o = new;
    automatic Around a = new;
    automatic Around::Inner i = new;
    automatic Nest #(1)::Inner i_nest = new;
    fork
      run_implements();
      Nest#(1)::run_nest();
      Nest#(5)::run_nest();
      run_module();
      run_local();
      o.start_local();
      o.run_same();
      a.run_inherited();
      a.run_virt();
    join_none
    #15;
    o.kill();
    i.kill();
    i_nest.kill();
    impl.stop_param();
    a.run_block();
    #10;
    `checkd(Base#(7)::n_same, 1);
    `checkd(n_hidden, 2);
    `checkd(n_not_hidden, 1);
    `checkd(Base#(7)::n_local, 2);
    `checkd(Base#(8)::n_inherited, 1);
    `checkd(Base#(8)::n_virt, 2);
    `checkd(Around::n_block, 1);
    `checkd(Nest#(1)::n, 2);
    `checkd(n_implements, 1);
    `checkd(Nest#(5)::n, 1);
    `checkd(u_sub0.n, 2);
    `checkd(u_sub1.n, 1);
    `checkd(n_module, 1);
  end

  initial begin
    automatic Derived #(1) d1 = new;
    automatic Derived #(4) d4 = new;
    automatic Base #(2) b2 = new;
    automatic Plain p = new;
    fork
      d1.run_own();
      d4.run_own();
      d1.run_own_extern();
      d4.run_own_extern();
      d1.run_same();
      d4.run_same();
      b2.run_same();
      d1.run_virt();
      d4.run_virt();
      b2.run_virt();
      p.run_virt();
      d1.run_inherited();
      d4.run_inherited();
      d1.run_extern();
      d4.run_extern();
      d1.run_self();
      d4.run_self();
      Pkg::run_pkg();
      d1.run_fork();
      begin
        #15;
        d1.kill();
        p.stop();
        d1.kill_pkg();
      end
    join
    #20;
    `checkd(Derived#(1)::n_own, 1);
    `checkd(Derived#(4)::n_own, 2);
    `checkd(Derived#(1)::n_own_extern, 1);
    `checkd(Derived#(4)::n_own_extern, 2);
    `checkd(Derived#(1)::n_same, 1);
    `checkd(Derived#(4)::n_same, 2);
    `checkd(Base#(2)::n_same, 2);
    `checkd(Derived#(1)::n_virt, 1);
    `checkd(Derived#(4)::n_virt, 2);
    `checkd(Base#(2)::n_virt, 2);
    `checkd(Base#(9)::n_virt, 1);
    `checkd(Base#(2)::n_inherited, 1);
    `checkd(Base#(5)::n_inherited, 2);
    `checkd(Base#(2)::n_extern, 1);
    `checkd(Base#(5)::n_extern, 2);
    `checkd(d1.n_self, 1);
    `checkd(d4.n_self, 2);
    `checkd(Pkg::n_pkg, 1);
    `checkd(d1.n_fork, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
