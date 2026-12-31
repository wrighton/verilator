// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%0x exp='h%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t;
  logic [6:0] in;
  logic [6:0] sel;

  // Reads b before writing it, so runs again until y settles
  logic [6:0] b;
  logic [6:0] y;
  // verilator lint_off ALWCOMBORDER
  always_comb begin
    y = b + 7'd1;
    b = in;
  end
  // verilator lint_on ALWCOMBORDER

  // A loop over all elements writes arr before it is read
  logic [6:0] arr[2][3];
  logic [6:0] ya;
  always_comb begin
    for (int i = 0; i < 2; i++)
      for (int j = 0; j < 3; j++) arr[i][j] = in + 7'(3 * i + j);
    ya = arr[sel % 2][sel % 3];
  end

  // A loop too long to unroll writes each element of big before reading it
  logic [6:0] big[100];
  always_comb begin
    big[0] = in;
    for (int i = 1; i < 100; i++) big[i] = big[i - 1] ^ 7'(i);
  end

  // Reads s.b, which only another process writes, so s does not count as written first
  typedef struct packed {
    logic [6:0] a;
    logic [6:0] b;
  } s_t;
  s_t s;
  logic [6:0] ys[100];
  always_comb begin
    s.a = in;
    for (int i = 0; i < 100; i++) ys[i] = s.b + 7'(i);
  end
  always_comb s.b = s.a + 7'd5;

  initial begin
    logic [6:0] exp;
    in = 7'h11;
    sel = 7'h2;
    for (int n = 0; n < 20; n++) begin
      #1;
      `checkh(y, in + 7'd1);
      `checkh(ya, in + 7'(3 * (sel % 2) + sel % 3));
      exp = in;
      for (int i = 0; i < 100; i++) begin
        exp = exp ^ 7'(i);
        `checkh(big[i], exp);
      end
      for (int i = 0; i < 100; i++) `checkh(ys[i], in + 7'd5 + 7'(i));
      `checkh(s, {in, in + 7'd5});
      in = in * 7'd5 + 7'd3;
      sel = sel + 7'd3;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
