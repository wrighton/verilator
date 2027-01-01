// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkh(gotv, expv) \
  do if ((gotv) !== (expv)) begin \
    $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); \
    `stop; \
  end while (0)

// Which assignments a following loop overwrites are removed: only those of module and automatic
// variables, of a constant or in an always_comb, and nothing else may name or read them. The
// width of an automatic variable has to fill its storage.
module t;
  logic [31:0] d = 32'h12345678;
  // Removed: a module variable of 32 bits
  logic [31:0] m32;
  always_comb begin
    m32 = '0;
    for (int i = 0; i < 32; ++i) m32[i] = d[31-i];
  end
  // Removed: an automatic variable of 64 bits
  function automatic logic [63:0] a64(input logic [31:0] x);
    logic [63:0] r = '1;
    for (int i = 0; i < 64; ++i) r[i] = x[i%32];
    return r;
  endfunction
  // Removed: a module variable of 96 bits
  logic [95:0] m96;
  always_comb begin
    m96 = '0;
    for (int i = 0; i < 96; ++i) m96[i] = d[i%32];
  end
  // Removed: a module variable of any other width
  logic [30:0] m31;
  always_comb begin
    m31 = '0;
    for (int i = 0; i < 31; ++i) m31[i] = d[i];
  end
  // Removed: read only where the same iteration wrote before
  logic [70:0] msame;
  logic [70:0] msame_xor;
  always_comb begin
    msame = '1;
    for (int i = 0; i < 71; ++i) begin
      msame[i] = d[i%32];
      msame_xor[i] = msame[i] ^ d[(i+5)%32];
    end
  end
  // Kept: read where it is written, but before
  logic [70:0] mbf;
  logic [70:0] mbf_was;
  always_comb begin
    mbf = '1;
    for (int i = 0; i < 71; ++i) begin
      mbf_was[i] = mbf[i];
      mbf[i] = d[i%32];
    end
  end
  // Kept: read where only some iterations wrote
  logic [70:0] mcw;
  logic [70:0] mcw_was;
  always_comb begin
    mcw = '1;
    for (int i = 0; i < 71; ++i) begin
      if (d[i%32]) mcw[i] = 1'b0;
      mcw_was[i] = mcw[i];
      mcw[i] = d[i%32];
    end
  end
  // Kept: read by another loop, which gets to what is not written yet
  logic [71:0] msb;
  logic [8:0][15:0] msb_was;
  always_comb begin
    msb = '1;
    for (int i = 0; i < 9; ++i) begin
      for (int j = 0; j < 8; ++j) msb[i*8+j] = 1'b0;
      for (int k = 0; k < 16; ++k) msb_was[i][k] = i < 8 ? msb[i*8+k] : 1'b1;
    end
  end
  // Kept: reading a file, as the second of the conditions of a case item
  logic [95:0] mfile;
  bit no_char;
  initial begin
    mfile = '0;
    for (int i = 0; i < 96; ++i) begin
      mfile[i] = d[i%32];
      case (d[3:0])
        4'd1, 4'($fgetc(0)): no_char = 1'b0;
        default: no_char = 1'b1;
      endcase
    end
  end
  // Kept: only with the assignment the one before is found to be dead, and no loop is reported
  logic [31:0] mdead;
  always @* begin
    mdead = mdead + 32'd1;
    mdead = '0;
    for (int i = 0; i < 32; ++i) mdead[i] = d[i];
  end
  // Removed: the variable is written before, but that is read
  logic [31:0] mtwice;
  logic [31:0] mtwice_was;
  always_comb begin
    mtwice = ~d;
    mtwice_was = mtwice;
    mtwice = '0;
    for (int i = 0; i < 32; ++i) mtwice[i] = d[i];
  end
  // Removed: a value that is not constant, in an always_comb of nothing else
  logic [31:0] w = 0;
  logic [31:0] mvar;
  always_comb begin
    mvar = w;
    for (int i = 0; i < 32; ++i) mvar[i] = d[i];
  end
  // Kept: an automatic variable whose width leaves bits in its storage
  function automatic logic [70:0] a71(input logic [31:0] x);
    logic [70:0] r;
    r = '0;
    for (int i = 0; i < 71; ++i) r[i] = x[i%32];
    return r;
  endfunction
  // Kept: a write under a condition
  logic [31:0] mif;
  always_comb begin
    mif = 32'h5a5a5a5a;
    for (int i = 0; i < 32; ++i) if (d[i]) mif[i] = 1'b0;
  end
  // Kept: the loop reads the variable
  logic [31:0] mrd;
  always_comb begin
    mrd = 32'hffffffff;
    for (int i = 0; i < 32; ++i) mrd[i] = mrd[31-i] & d[i];
  end
  // Kept: a ref formal, and a ref formal read by the loop
  task automatic copy(ref logic [31:0] dst, ref logic [31:0] src);
    dst = '1;
    for (int i = 0; i < 32; ++i) dst[i] = src[i];
  endtask
  logic [31:0] mref;
  task automatic fill(ref logic [31:0] src);
    mref = '1;
    for (int i = 0; i < 32; ++i) mref[i] = src[i];
  endtask
  // Kept: an output formal
  task automatic outp(output logic [31:0] o);
    o = '0;
    for (int i = 0; i < 32; ++i) o[i] = d[i];
  endtask
  // Kept: a call between the assignment and the loop's end
  function automatic logic [31:0] ident(input logic [31:0] x);
    return x;
  endfunction
  logic [31:0] mcall;
  always_comb begin
    mcall = '0;
    for (int i = 0; i < 32; ++i) mcall[i] = ident(d)[i];
  end
  // Kept: public and forceable variables
  logic [31:0] mpub  /*verilator public_flat_rw*/;
  always_comb begin
    mpub = '0;
    for (int i = 0; i < 32; ++i) mpub[i] = d[i];
  end
  logic [31:0] mfrc  /*verilator forceable*/;
  always_comb begin
    mfrc = '0;
    for (int i = 0; i < 32; ++i) mfrc[i] = d[i];
  end
  // Kept: a member of a class, and a static variable of a function
  class C;
    logic [31:0] m;
    function void f(input logic [31:0] x);
      m = '0;
      for (int i = 0; i < 32; ++i) m[i] = x[i];
    endfunction
  endclass
  function static logic [31:0] st(input logic [31:0] x);
    logic [31:0] r;
    r = '0;
    for (int i = 0; i < 32; ++i) r[i] = x[i];
    return r;
  endfunction

  logic [31:0] x, y;
  initial begin
    C c;
    #1;
    `checkh(m32, 32'h1e6a2c48);
    `checkh(a64(d), {d, d});
    `checkh(m96, {d, d, d});
    `checkh(m31, d[30:0]);
    `checkh(a71(d), {d[6:0], d, d});
    `checkh(mif, 32'h5a5a5a5a & ~d);
    `checkh(msame, {d[6:0], d, d});
    `checkh(msame_xor, {d[6:0], d, d} ^ 71'({d, d, d} >> 5));
    `checkh(mbf, {d[6:0], d, d});
    `checkh(mbf_was, '1);
    `checkh(mcw, {d[6:0], d, d});
    `checkh(mcw_was, ~{d[6:0], d, d});
    `checkh(mdead, d);
    `checkh(mtwice, d);
    `checkh(mtwice_was, ~d);
    `checkh(mvar, d);
    `checkh(mfile, {d, d, d});
    `checkh(no_char, 1'b1);
    `checkh(msb, 0);
    `checkh(msb_was, {16'hffff, {8{16'hff00}}});
    x = 32'h0;
    copy(x, x);
    `checkh(x, 32'hffffffff);
    mref = '0;
    fill(mref);
    `checkh(mref, 32'hffffffff);
    outp(y);
    `checkh(y, d);
    `checkh(mcall, d);
    `checkh(mpub, d);
    `checkh(mfrc, d);
    c = new;
    c.f(d);
    `checkh(c.m, d);
    `checkh(st(d), d);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
