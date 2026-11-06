// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Antmicro Ltd
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

static int counts[10];

class Foo;
  static task do_something();
    for (int i = 0; i < 10; i++)
      frk :
      fork
        int ii = i;
        #(10 + i) begin
          $display("i: %d, ii: %d", i, ii);
          if (counts[ii]++ != 0) $stop;
        end
      join_none : frk
    #1;
  endtask
endclass

module t;
  // Initializers in the declarations of a fork run once, in order, when the fork is entered,
  // also of a call or a $sformatf
  class Box;
    int v;
    function new(int x);
      v = x;
    endfunction
  endclass
  int init_n;
  string init_order;
  function automatic int init_next(string tag);
    init_order = {init_order, tag};
    init_n += 1;
    return init_n;
  endfunction
  task automatic init_task(int x);
    fork : tf
      automatic Box b = new(x + init_next("t"));
      automatic string s = $sformatf("%m");
      #1 begin
        `checkd(b.v, x + 7);
        `checks(s, "t.init_task.tf");
      end
    join_none
    #2;
  endtask
  initial begin : inits
    fork : ij
      automatic int a = init_next("a");
      automatic Box b = new(init_next("b"));
      automatic string s = $sformatf("%m");
      automatic int c = init_next("c");
      begin
        `checks(init_order, "abc");
        `checkd(a + 10 * b.v + 100 * c, 321);
        `checks(s, "t.inits.ij");
      end
    join
    fork : ia
      automatic string s = $sformatf("%m");
      automatic string d = $sformatf("%0d", init_next("d"));
      #1 begin
        `checks(d, "4");
        `checks(s, "t.inits.ia");
      end
    join_any
    fork : in
      automatic int e = init_next("e");
      automatic Box b = new(e + init_next("f"));
      `checks(init_order, "abcdef");
      #1 `checkd(b.v, 11);
    join_none
    `checks(init_order, "abcdef");
    #2;
    init_task(init_n);
    `checks(init_order, "abcdeft");
  end

  initial begin
    automatic int desired_counts[10] = '{10{1}};
    counts = '{10{0}};

    Foo::do_something();
    #20;

    if (counts != desired_counts) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
