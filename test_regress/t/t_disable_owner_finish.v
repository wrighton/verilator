// DESCRIPTION: Verilator: Verilog Test module
//
// Disables of named blocks after a $finish in a fork branch, in several modules, where lowering
// the $finish frees a node: each disable stops the block of its own module only
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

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
  initial
  fork
    begin : q
      y = 1;
      wait (y == 0);
      $finish;
      begin : c
        begin : e
          #10 y = y + 100;
        end
      end
    end
  join_none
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
  initial
  fork
    begin : q
      y = 1;
      wait (y == 0);
      $finish;
      begin : c
        begin : e
          #10 y = y + 100;
        end
      end
    end
  join_none
endmodule

module m2 (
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
  initial
  fork
    begin : q
      y = 1;
      wait (y == 0);
      $finish;
      begin : c
        begin : e
          #10 y = y + 100;
        end
      end
    end
  join_none
endmodule

module m3 (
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
  initial
  fork
    begin : q
      y = 1;
      wait (y == 0);
      $finish;
      begin : c
        begin : e
          #10 y = y + 100;
        end
      end
    end
  join_none
endmodule

module t;
  int y0, z0, y1, z1, y2, z2, y3, z3;
  m0 u0 (
      y0,
      z0
  );
  m1 u1 (
      y1,
      z1
  );
  m2 u2 (
      y2,
      z2
  );
  m3 u3 (
      y3,
      z3
  );
  initial begin
    #100;
    `checkh(y0, 1);
    `checkh(z0, 0);
    `checkh(y1, 1);
    `checkh(z1, 0);
    `checkh(y2, 1);
    `checkh(z2, 0);
    `checkh(y3, 1);
    `checkh(z3, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
