// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d: got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// Marks of connections disabling merges, and merges enabling marks, that do not settle: two
// sibling instances forcing each other's connection, kept as the check of force values decided;
// and a chain of six, each forcing the connection of the next, which settles
module force_rk_injector #(
    parameter int D = 1
) (
    input wire [6:0] p,
    input wire [6:0] r
);
  initial begin
    #D force p = r;
    #1 release p;
  end
endmodule

module force_rk_wrapper (
    input wire [6:0] w,
    input wire [6:0] x
);
  force_rk_injector #(.D(1)) a (
      w,
      x
  );
  force_rk_injector #(.D(3)) b (
      x,
      w
  );
endmodule

module t;
  force_rl_top crl ();
  initial begin
    #20;
    $write("*-* All Finished *-*\n");
    $finish;
  end
  logic [6:0] a = 7'h53, b = 7'h39;
  wire [6:0] w = a, x = b;
  force_rk_wrapper u (
      w,
      x
  );
  initial begin
    #0.5;
    `checkh(u.w, 7'h53);
    `checkh(u.x, 7'h39);
    #1;
    `checkh(u.w, 7'h53);
    `checkh(u.a.p, 7'h39);
    #2;
    `checkh(u.x, 7'h39);
    `checkh(u.b.p, 7'h53);
  end
endmodule

module force_rl_layer5 (
    input wire [6:0] p,
    input wire [6:0] r
);
  initial begin
    #16 force p = r;
    #1 release p;
  end
endmodule

module force_rl_layer4 (
    input wire [6:0] p,
    input wire [6:0] r,
    input wire [6:0] src
);
  initial begin
    #13 force p = r;
    #1 release p;
  end
  wire [6:0] spare = src ^ 7'h05;
  force_rl_layer5 u (
      r,
      spare
  );
endmodule

module force_rl_layer3 (
    input wire [6:0] p,
    input wire [6:0] r,
    input wire [6:0] src
);
  initial begin
    #10 force p = r;
    #1 release p;
  end
  wire [6:0] spare = src ^ 7'h04;
  force_rl_layer4 u (
      r,
      spare,
      src
  );
endmodule

module force_rl_layer2 (
    input wire [6:0] p,
    input wire [6:0] r,
    input wire [6:0] src
);
  initial begin
    #7 force p = r;
    #1 release p;
  end
  wire [6:0] spare = src ^ 7'h03;
  force_rl_layer3 u (
      r,
      spare,
      src
  );
endmodule

module force_rl_layer1 (
    input wire [6:0] p,
    input wire [6:0] r,
    input wire [6:0] src
);
  initial begin
    #4 force p = r;
    #1 release p;
  end
  wire [6:0] spare = src ^ 7'h02;
  force_rl_layer2 u (
      r,
      spare,
      src
  );
endmodule

module force_rl_layer0 (
    input wire [6:0] p,
    input wire [6:0] r,
    input wire [6:0] src
);
  initial begin
    #1 force p = r;
    #1 release p;
  end
  wire [6:0] spare = src ^ 7'h01;
  force_rl_layer1 u (
      r,
      spare,
      src
  );
endmodule

module force_rl_top;
  logic [6:0] raw_p = 7'h53, raw_r = 7'h38, src = 7'h20;
  initial forever #0.8 src += 7'd1;
  wire [6:0] p = raw_p, r = raw_r;
  force_rl_layer0 u (
      p,
      r,
      src
  );
  initial begin
    #1.5;
    `checkh(u.p, u.r);
    #3;
    `checkh(u.u.p, u.u.r);
    #3;
    `checkh(u.u.u.p, u.u.u.r);
    #3;
    `checkh(u.u.u.u.p, u.u.u.u.r);
    #3;
    `checkh(u.u.u.u.u.p, u.u.u.u.u.r);
  end
endmodule
