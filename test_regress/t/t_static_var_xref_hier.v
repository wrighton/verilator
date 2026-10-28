// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Static variables of tasks and functions referenced through a hierarchical path

interface ifc;
  function int ifunc(input int b);
    int fv;
    fv = b * 2;
    return fv;
  endfunction
endinterface

module sub;
  task stask(input int a);
    int tv;
    begin : blk
      int bv;
      bv = a + 1;
    end
    tv = a * 3;
  endtask

  // From a task, its variable in another instance
  int r_other;
  task other(input int a);
    static int ov;
    ov = a;
    r_other = t.ua[1].other.ov;
  endtask

  initial begin
    #1;
    `checkd(t.tfunc.fv, 70);
  end
endmodule

module t;
  int fv = 77;  // Same name as the static variables

  function int tfunc(input int b);
    int fv;
    fv = b * 10;
    return fv + 1;
  endfunction

  if (1) begin : g
    function int gfunc(input int b);
      int fv;
      fv = b * 4;
      return fv + 1;
    endfunction
  end

  // From a fork branch of an automatic task, a static variable of its block, also written
  // before the block
  int r_fork;
  task automatic tfork(input int k);
    fork
      begin
        #1 vb.x = vb.x + k;
      end
    join_none
    begin : vb
      static int x;
      #2 r_fork = x;
    end
  endtask

  // From a fork branch in nested blocks of an automatic task, by a path from the inner block
  int r_fork_nested;
  task automatic tfork_nested(input int k);
    begin : na
      begin : nb
        static int x;
        fork
          begin
            #1 nb.x = nb.x + k;
          end
        join_none
      end
    end
    #2 r_fork_nested = na.nb.x;
  endtask

  // The result variable of a static function
  function int sres(input int v);
    sres = v * 2;
  endfunction

  // A parameter of a block of a task, not folded to a constant
  task tparam;
    begin : pb
      localparam int P[3] = '{5, 6, 7};
    end
  endtask

  ifc i ();
  sub u ();
  sub ua[2] ();

  initial begin : ib
    int r;
    r = tfunc(7);
    `checkd(t.tfunc.fv, 70);
    `checkd(tfunc.fv, 70);
    `checkd(fv, 77);
    u.stask(5);
    `checkd(u.stask.tv, 15);
    `checkd(u.stask.blk.bv, 6);
    ua[1].stask(2);
    ua[0].stask(4);
    `checkd(ua[1].stask.tv, 6);
    `checkd(ua[0].stask.blk.bv, 5);
    r = g.gfunc(6);
    `checkd(g.gfunc.fv, 24);
    `checkd(t.g.gfunc.fv, 24);
    r = i.ifunc(4);
    `checkd(i.ifunc.fv, 8);
    ua[1].other(3);
    ua[0].other(8);
    `checkd(ua[0].r_other, 3);
    tfork(2);
    `checkd(r_fork, 2);
    tfork(3);
    `checkd(r_fork, 5);
    for (int i = 0; i < 3; ++i) `checkd(t.tparam.pb.P[i], i + 5);
    tfork_nested(2);
    tfork_nested(3);
    `checkd(r_fork_nested, 5);
    r = sres(4);
    `checkd(t.sres.sres, 8);
    #2;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
