// DESCRIPTION: Verilator: Dotted reference that uses another dotted reference
// as the select expression
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2020 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package test_pkg;
  class foo;
    virtual function void visit();
      static int compiled_regex;
      compiled_regex = 1;
    endfunction

    function void end_v();
      visit.compiled_regex = 0;
    endfunction
  endclass
endpackage

// Static variables in named blocks of tasks and functions can be referenced
// hierarchically
// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Static variables in an automatic task retain storage after a call.
module t;
  // Static variables of the same name and type are not the same variable
  int count = 6;
  task counter_a;
    static int count = 1000;
  endtask
  task counter_b;
    static int count = 30;
  endtask
  function static void check_block;
    int count = 7;
    begin : inner
      static int count = 3;
      `checkd(check_block.count == count, 0);
      `checkd(check_block.count - count, 4);
    end
  endfunction
  initial begin
    `checkd(counter_a.count == count, 0);
    `checkd(counter_a.count - count, 994);
    `checkd(counter_a.count == counter_b.count, 0);
    `checkd(counter_a.count - counter_b.count, 970);
    check_block();
  end

  task st(input int si);
    begin : blk
      int ba;
      ba = si;
      begin : inner
        static int bi;
        bi = si + 1;
      end
    end
  endtask

  task ts(input int ti);
    fork : f
      int s;
      begin
        s = ti;
        begin : b
          int n;
          n = ti + 1;
        end
      end
    join
  endtask

  function automatic int af(input int fi);
    begin : fblk
      static int fs;
      fs = fi * 2;
    end
    return fi;
  endfunction

  task automatic at(input int ai);
    static int as;
    as = ai;
  endtask

  // Ports of static tasks and functions are static (IEEE 1800-2023 13.3.1)
  task static_task(input int a, inout int io, output int o);
    int loc;
    loc = a * 3;
    io = io + a;
    o = a + 1;
  endtask

  function int static_func(input int b);
    return b * 2;
  endfunction

  initial begin
    st(3);
    `checkd(st.blk.ba, 3);
    `checkd(st.blk.inner.bi, 4);
    st(7);
    `checkd(st.blk.ba, 7);
    `checkd(st.blk.inner.bi, 8);
    ts(3);
    `checkd(ts.f.s, 3);
    `checkd(ts.f.b.n, 4);
    ts(7);
    `checkd(ts.f.s, 7);
    `checkd(ts.f.b.n, 8);
    `checkd(af(5), 5);
    `checkd(af.fblk.fs, 10);
    for (int i = 1; i <= 3; ++i) begin
      at(i);
      `checkd(at.as, i);
    end
    begin
      int io;
      int r;
      io = 10;
      static_task(5, io, r);
      `checkd(static_task.a, 5);
      `checkd(static_task.io, 15);
      `checkd(static_task.o, 6);
      `checkd(static_task.loc, 15);
      `checkd(r, 6);
      r = static_func(7);
      `checkd(static_func.b, 7);
      `checkd(r, 14);
      r = static_func(r);
      `checkd(static_func.b, 14);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
