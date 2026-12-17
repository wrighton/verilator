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

  // A static variable of a function of the package, from a class in it
  function int pf();
    static int pc;
    ++pc;
    return pc;
  endfunction
  class pf_peek;
    static function int peek();
      return pf.pc;
    endfunction
  endclass
endpackage

// A static variable of a function of the compilation unit, referenced from a module
function int unit_func();
  static int cnt;
  ++cnt;
  return cnt;
endfunction

// Static variables in named blocks of tasks and functions can be referenced
// hierarchically
// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Static variables in an automatic task retain storage after a call.
// A name through a function of the instantiating module, in a generate block not built
module dead_sub;
  int r;
  if (0) begin : g
    initial r = mf.mc;
  end
endmodule

// Names into an instance, downwards, through a function of its module
module down_sub;
  function int df();
    static int dc;
    ++dc;
    return dc;
  endfunction
endmodule

module t;
  down_sub u_down ();
  dead_sub u_dead ();
  // A static variable of a function of the module, from a class in it
  function int mf();
    static int mc;
    ++mc;
    return mc;
  endfunction
  class C;
    function int peek();
      return mf.mc;
    endfunction
  endclass
  C c;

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

  // A static variable of a function in a generate block, from within the block
  if (1) begin : g
    function int gf();
      static int n;
      ++n;
      return n;
    endfunction
    function int gn();
      return gf.n;
    endfunction
  end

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
      r = unit_func();
      r = unit_func();
      `checkd(unit_func.cnt, 2);
      r = g.gf();
      r = g.gf();
      `checkd(g.gn(), 2);
      c = new;
      r = mf();
      r = mf();
      `checkd(c.peek(), 2);
      r = u_down.df();
      r = u_down.df();
      `checkd(u_down.df.dc, 2);
      `checkd(t.mf.mc, 2);
      r = test_pkg::pf();
      `checkd(test_pkg::pf_peek::peek(), 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
