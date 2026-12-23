// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each specialization of a parameterized class is a class of its own (IEEE 1800-2023 8.25), so a
// disable in one leaves the tasks, blocks and forks of the others running. Within one class one
// from outside of its target ends all activations of that (IEEE 1800-2023 9.6.2).
class Cls #(
    int K = 0,
    type T = int
);
  static int n_task = 0;
  static int n_static = 0;
  static int n_outside = 0;
  int n_fork = 0;
  int n_block = 0;
  T val = 5;
  task run_task();
    #10;
    ++n_task;
    #10;
    ++n_task;
  endtask
  task kill_task();
    disable run_task;
  endtask
  static task run_static();
    #10;
    ++n_static;
    #10;
    ++n_static;
  endtask
  static task kill_static();
    disable run_static;
  endtask
  extern task run_outside();
  // With a timeout
  task run_fork();
    fork : f
      begin
        #(10 * K);
        n_fork += 1;
        disable f;
      end
      begin
        #25;
        n_fork += 10;
        disable f;
      end
    join
    n_fork += 100;
  endtask
  task run_block();
    begin : b
      fork
        begin
          #(10 * K);
          n_block += 1;
          disable b;
        end
        begin
          #25;
          n_block += 10;
          disable b;
        end
      join
    end
    n_block += 100;
  endtask
endclass

task Cls::run_outside();
  fork : fo
    begin
      #(10 * K);
      n_outside += 1;
      disable fo;
    end
    #25 n_outside += 10;
  join
  n_outside += 100;
endtask

class Outer #(
    int K = 0
);
  class Inner;
    static int n = 0;
    task run();
      #10;
      ++n;
      #10;
      ++n;
    endtask
    task kill();
      disable run;
    endtask
  endclass
endclass

// Each version of a parameterized module has its own version of a class it declares
module sub #(
    parameter int K = 0
) ();
  class InMod;
    static int n = 0;
    task run();
      #10;
      ++n;
      #10;
      ++n;
    endtask
    task kill();
      disable run;
    endtask
  endclass
  int n_mod;
  initial begin
    automatic InMod c = new;
    fork
      c.run();
      begin
        #15;
        if (K == 1) c.kill();
      end
    join
    n_mod = InMod::n;
  end
endmodule

module t;
  sub #(.K(1)) u_sub1 ();
  sub #(.K(2)) u_sub2 ();

  initial begin
    automatic Cls #(1) c1 = new;
    automatic Cls #(1) c1b = new;
    automatic Cls #(2) c2 = new;
    automatic Cls #(1, byte) c1t = new;
    automatic Cls #(1) copy;
    automatic Outer #(1)::Inner o1 = new;
    automatic Outer #(2)::Inner o2 = new;

    // Both activations of the task in one class end, and none in the others
    fork
      c1.run_task();
      c1b.run_task();
      c2.run_task();
      c1t.run_task();
      Cls#(1)::run_static();
      Cls#(2)::run_static();
      o1.run();
      o2.run();
      begin
        #15;
        c1.kill_task();
        Cls#(1)::kill_static();
        o1.kill();
      end
    join
    `checkd(Cls#(1)::n_task, 2);
    `checkd(Cls#(2)::n_task, 2);
    `checkd(Cls#(1, byte)::n_task, 2);
    `checkd(Cls#(1)::n_static, 1);
    `checkd(Cls#(2)::n_static, 2);
    `checkd(Outer#(1)::Inner::n, 1);
    `checkd(Outer#(2)::Inner::n, 2);

    fork
      c1.run_fork();
      c2.run_fork();
      c1.run_block();
      c2.run_block();
      c1.run_outside();
      c2.run_outside();
    join
    `checkd(c1.n_fork, 101);
    `checkd(c2.n_fork, 101);
    `checkd(c1.n_block, 101);
    `checkd(c2.n_block, 101);
    `checkd(Cls#(1)::n_outside, 101);
    `checkd(Cls#(2)::n_outside, 101);

    // A copy has the class's properties and no others
    copy = new c1;
    `checks($sformatf("%p", copy), $sformatf("%p", c1));
    `checks($sformatf("%p", copy), "'{n_fork:'h65, n_block:'h65, val:'h5}");

    `checkd(u_sub1.n_mod, 1);
    `checkd(u_sub2.n_mod, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
