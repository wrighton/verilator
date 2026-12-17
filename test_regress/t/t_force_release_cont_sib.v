// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A released part of a variable keeps its forced value until the next procedural assignment
// (IEEE 1800-2023 10.6.2), also when another part of the variable is continuously assigned

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  logic clk = 0;
  int cyc = 0;
  always #1 clk = ~clk;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 9) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Elements of arrays of structures, a member of each forced and released, another continuously
  // assigned
  typedef struct {
    logic [6:0] a;
    logic [32:0] b;
  } a7_t;
  typedef struct {
    logic [32:0] a;
    logic [64:0] b;
  } a33_t;
  typedef struct {
    logic [64:0] a;
    logic [6:0] b;
  } a65_t;
  a7_t e7[3:1];
  a33_t e33[0:2];
  a65_t e65[2];
  logic [32:0] d33;
  logic [64:0] d65;
  logic [6:0] d7;
  logic [6:0] f7;
  logic [32:0] f33;
  logic [64:0] f65;
  assign e7[2].b = d33;
  assign e33[1].b = d65;
  assign e65[0].b = d7;
  always @(posedge clk) begin
    d33 <= 33'(cyc) * 33'h1_0000_0003;
    d65 <= {1'b1, 64'(cyc) * 64'h0101_0101_0101_0101};
    d7 <= 7'(cyc * 5);
    f7 <= 7'(cyc + 7'h40);
    f33 <= {1'b1, 32'(cyc) * 32'h0101_0101};
    f65 <= {cyc[0], 64'(cyc) * 64'h1111_1111_1111_1111};
    if (cyc == 1) begin
      e7[2].a = 7'h22;
      e33[1].a = 33'h0_2222_2222;
      e65[0].a = 65'h0_2222_2222_2222_2222;
      force e7[2].a = f7;
      force e33[1].a = f33;
      force e65[0].a = f65;
    end
    else if (cyc == 2) begin
      `checkh(e7[2].a, f7);
      `checkh(e33[1].a, f33);
      `checkh(e65[0].a, f65);
      release e7[2].a;
      release e33[1].a;
      release e65[0].a;
    end
    else if (cyc >= 3 && cyc <= 4) begin
      // Kept, while the continuously assigned members follow their drivers
      `checkh(e7[2].a, 7'(1 + 7'h40));
      `checkh(e33[1].a, {1'b1, 32'h0101_0101});
      `checkh(e65[0].a, {1'b1, 64'h1111_1111_1111_1111});
      `checkh(e7[2].b, d33);
      `checkh(e33[1].b, d65);
      `checkh(e65[0].b, d7);
      if (cyc == 4) begin
        e7[2].a = 7'h55;
        e33[1].a = 33'h1_5555_5555;
        e65[0].a = 65'h0_5555_5555_5555_5555;
      end
    end
    else if (cyc == 5) begin
      `checkh(e7[2].a, 7'h55);
      `checkh(e33[1].a, 33'h1_5555_5555);
      `checkh(e65[0].a, 65'h0_5555_5555_5555_5555);
    end
  end

  // A structure variable, two members forced and released, another continuously assigned
  typedef struct {
    logic [6:0] a;
    logic [32:0] b;
    logic [64:0] c;
  } s_t;
  s_t s;
  logic [32:0] sd;
  assign s.b = sd;
  always @(posedge clk) begin
    sd <= 33'(cyc) * 33'h1_0000_0005;
    if (cyc == 1) begin
      s.a = 7'h22;
      s.c = 65'h1_2222_2222_2222_2222;
      force s.a = f7;
      force s.c = f65;
    end
    else if (cyc == 2) begin
      `checkh(s.a, f7);
      `checkh(s.c, f65);
      release s.a;
    end
    else if (cyc == 3) begin
      `checkh(s.a, 7'(1 + 7'h40));
      `checkh(s.c, f65);
      `checkh(s.b, sd);
      release s.c;
    end
    else if (cyc == 4) begin
      `checkh(s.c, {1'b0, 64'h2222_2222_2222_2222});
      `checkh(s.a, 7'(1 + 7'h40));
      `checkh(s.b, sd);
      s.a = 7'h66;
      s.c = 65'h6;
    end
    else if (cyc == 5) begin
      `checkh(s.a, 7'h66);
      `checkh(s.c, 65'h6);
    end
  end

  // A whole element forced and released, a member of it continuously assigned
  a7_t w[2];
  a7_t wsrc;
  logic [32:0] wd;
  assign w[1].b = wd;
  always @(posedge clk) begin
    wd <= 33'(cyc) * 33'h1_0000_0007;
    wsrc <= '{7'(cyc + 7'h30), 33'(cyc)};
    if (cyc == 1) begin
      w[1].a = 7'h22;
      force w[1] = wsrc;
    end
    else if (cyc == 2) begin
      `checkh(w[1].a, wsrc.a);
      `checkh(w[1].b, wsrc.b);
      release w[1];
    end
    else if (cyc >= 3 && cyc <= 4) begin
      `checkh(w[1].a, 7'(1 + 7'h30));
      `checkh(w[1].b, wd);
    end
  end

  // Bits of a packed structure and of a vector forced and released, other bits continuously
  // assigned
  typedef struct packed {
    logic [6:0] a;
    logic [32:0] b;
  } p_t;
  p_t p;
  logic [64:0] v;
  logic [32:0] pd;
  assign p.b = pd;
  assign v[32:0] = pd;
  always @(posedge clk) begin
    pd <= 33'(cyc) * 33'h1_0000_0009;
    if (cyc == 1) begin
      p.a = 7'h22;
      v[64:33] = 32'h2222_2222;
      force p.a = f7;
      force v[64:33] = f33[31:0];
    end
    else if (cyc == 2) begin
      release p.a;
      release v[64:33];
    end
    else if (cyc >= 3 && cyc <= 4) begin
      `checkh(p.a, 7'(1 + 7'h40));
      `checkh(p.b, pd);
      `checkh(v[64:33], 32'h0101_0101);
      `checkh(v[32:0], pd);
    end
  end

  // Continuously assigned parts released take their drivers' values: bits of a vector, of one
  // driven at a varying position, and the driven member of a released packed structure; bits
  // below the driven ones keep their forced value
  logic [64:0] vd;
  logic [13:0] vl;
  int vl_lsb = 7;
  p_t pw;
  p_t pwsrc;
  assign vd[40:2] = {pd, 6'h2a};
  assign vl[vl_lsb+:7] = d7;
  assign pw.b = pd;
  always @(posedge clk) begin
    pwsrc <= '{7'(cyc + 7'h30), 33'(cyc)};
    if (cyc == 1) begin
      vd[1:0] = 2'b01;
      force vd[1:0] = 2'b10;
      force vd[35:4] = 32'h1234_5678;
      force vl[13:7] = 7'h77;
      force pw = pwsrc;
    end
    else if (cyc == 2) begin
      `checkh(vd[35:4], 32'h1234_5678);
      `checkh(vl[13:7], 7'h77);
      `checkh(pw.b, pwsrc.b);
      release vd[1:0];
      release vd[35:4];
      release vl[13:7];
      release pw;
    end
    else if (cyc >= 3 && cyc <= 4) begin
      `checkh(vd[40:0], {pd, 6'h2a, 2'b10});
      `checkh(vl[13:7], d7);
      `checkh(pw.b, pd);
    end
  end
endmodule
