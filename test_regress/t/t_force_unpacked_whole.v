// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Force and release of a whole unpacked array

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  logic clk = 0;

  // Updated by a nonblocking assignment
  logic [6:0] m[0:2] = '{0, 0, 0};
  logic [6:0] fm[0:2] = '{7'h1, 7'h2, 7'h3};
  always_ff @(posedge clk) m <= '{7'h4, 7'h5, 7'h6};

  // Two dimensions, with a descending range
  logic [6:0] md[1:0][3];
  logic [6:0] fmd[1:0][3];

  // A nested pattern
  logic [6:0] mn[2][0:1];

  // A pattern with function calls, one in the argument of another
  logic [6:0] mc[3];
  logic [6:0] mca = 7'h3;
  function automatic logic [6:0] inc(logic [6:0] v);
    return v + 7'h1;
  endfunction

  // A function returning an unpacked array, whose force follows its operand
  typedef logic [6:0] gen_t[2];
  gen_t mg;
  logic [6:0] mga = 7'h3;
  function automatic gen_t gen(logic [6:0] v);
    gen_t r;
    r[0] = v + 7'h1;
    r[1] = v + 7'h2;
    return r;
  endfunction
  initial begin
    force mg = gen(mga);
    #1;
    `checkh({mg[0], mg[1]}, {7'h4, 7'h5});
    mga = 7'h10;
    #1;
    `checkh({mg[0], mg[1]}, {7'h11, 7'h12});
    release mg;
    mga = 7'h20;
    #1;
    `checkh({mg[0], mg[1]}, {7'h11, 7'h12});
  end

  // A pattern with random draws, evaluated again only when an operand changes
  logic [7:0] mr[3];
  logic [7:0] mra = 8'h3;
  logic [7:0] mr0;
  logic [7:0] mr2;
  integer mrseed = 5;
  initial begin
    force mr = '{mra + 8'($urandom % 200), mra, 8'($random(mrseed))};
    #1;
    mr0 = mr[0];
    mr2 = mr[2];
    #1;
    `checkh({mr[0], mr[1], mr[2]}, {mr0, 8'h3, mr2});
    mra = 8'h10;
    #1;
    `checkh(mr[1], 8'h10);
    mr0 = mr[0];
    mr2 = mr[2];
    #1;
    `checkh({mr[0], mr[2]}, {mr0, mr2});
    release mr;
    #1;
    `checkh({mr[0], mr[1], mr[2]}, {mr0, 8'h10, mr2});
  end

  // Continuously driven
  logic [14:0] src[2:4];
  logic [14:0] fsrc[2:4];
  wire [14:0] w[2:4];
  assign w = src;

  initial begin
    force m = fm;
    #1 clk = 1;
    #1;
    `checkh(m[2], 7'h3);
    // The force follows its right-hand side
    fm[0] = 7'h9;
    #1;
    `checkh(m[0], 7'h9);
    // A released variable keeps its value until next assigned
    release m;
    #1;
    `checkh(m[2], 7'h3);
    clk = 0;
    #1 clk = 1;
    #1;
    `checkh(m[0], 7'h4);
    `checkh(m[2], 7'h6);

    foreach (md[i, j]) md[i][j] = 7'(i * 3 + j);
    foreach (fmd[i, j]) fmd[i][j] = 7'(7'h40 + i * 3 + j);
    force md = fmd;
    #1;
    md[0][1] = 7'h7f;
    `checkh(md[0][1], 7'h41);
    `checkh(md[1][2], 7'h45);
    release md;
    md[1][2] = 7'h11;
    #1;
    `checkh(md[1][2], 7'h11);
    `checkh(md[0][1], 7'h41);

    force mn = '{'{7'h21, 7'h22}, '{7'h23, 7'h24}};
    #1;
    `checkh(mn[0][1], 7'h22);
    `checkh(mn[1][0], 7'h23);
    release mn;

    force mc = '{inc(mca), 7'h2, inc(inc(7'h5)) + 7'h1};
    #1;
    `checkh({mc[0], mc[1], mc[2]}, {7'h4, 7'h2, 7'h8});
    mca = 7'h10;
    #1;
    `checkh(mc[0], 7'h11);
    release mc;
    mc[0] = 7'h55;
    #1;
    `checkh({mc[0], mc[2]}, {7'h55, 7'h8});

    src = '{15'h1, 15'h2, 15'h3};
    fsrc = '{15'h7001, 15'h7002, 15'h7003};
    force w = fsrc;
    #1;
    `checkh(w[3], 15'h7002);
    // A released net takes the value of its driver
    release w;
    #1;
    `checkh(w[3], 15'h2);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
