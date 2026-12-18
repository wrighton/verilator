// DESCRIPTION: Verilator: Verilog Test module
//
// Disables of named blocks after a repeat, in a task of a class in a package and in modules,
// where lowering the repeat frees nodes: each disable stops the block of its own module and
// instance only
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package pk;
  class C;
    int v;
    task automatic run();
      v = 0;
      fork
        begin
          #1 disable cb;
        end
      join_none
      repeat (1) v = v + 1;
      begin : cb
        #5 v = v + 10;
      end
    endtask
  endclass
endpackage

// Two instances, only one disabling its blocks
module m (
    input int id,
    output int y,
    output int z
);
  initial begin : p
    z = 0;
    #50;
    disable q.c;
    begin : f
      #10 z = z + 1;
    end
  end
  initial begin
    #5;
    if (id == 0) disable q.c.e;
    #50;
    if (id == 0) disable p.f;
  end
  initial begin : q
    y = 0;
    begin : c
      begin : e
        #10 y = y + 100;
      end
    end
  end
endmodule

// Two modules, each with a repeat before a block disabled from another process
module m0 (
    output int y,
    output int z
);
  initial begin : p
    z = 0;
    #4;
    disable q.c;
    begin : f
      #10 z = z + 1;
    end
  end
  initial begin
    #5 disable q.c.e;
    #1;
    disable p.f;
  end
  initial begin : q
    y = 0;
    repeat (1) y = y + 1;
    begin : c
      begin : e
        #10 y = y + 100;
      end
    end
  end
endmodule

module m1 (
    output int y,
    output int z
);
  initial begin : p
    z = 0;
    #4;
    disable q.c;
    begin : f
      #10 z = z + 1;
    end
  end
  initial begin
    #5 disable q.c.e;
    #1;
    disable p.f;
  end
  initial begin : q
    y = 0;
    repeat (1) y = y + 1;
    begin : c
      begin : e
        #10 y = y + 100;
      end
    end
  end
endmodule

module t;
  int y0, z0, y1, z1, ya, za, yb, zb;
  m u0 (
      0,
      y0,
      z0
  );
  m u1 (
      1,
      y1,
      z1
  );
  m0 a (
      ya,
      za
  );
  m1 b (
      yb,
      zb
  );
  pk::C o;
  initial begin
    o = new;
    o.run();
    #100;
    `checkh(o.v, 1);
    `checkh(y0, 0);
    `checkh(z0, 0);
    `checkh(y1, 100);
    `checkh(z1, 1);
    `checkh(ya, 1);
    `checkh(za, 0);
    `checkh(yb, 1);
    `checkh(zb, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
