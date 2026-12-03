// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  typedef enum bit [6:0] {
    A = 2,
    B = 4
  } e_t;

  class Cls;
    int x;
  endclass

  initial begin
    // Width and sign follow the formal
    int got_q[$];
    byte signed sb;
    bit signed [6:0] s7;
    int i;
    for (int n = -3; n < 3; ++n) begin
      sb = 8'(n);
      s7 = 7'(n);
      i = n + 20;
      got_q = {};
      // verilog_format: off
      randsequence(main)
        main : wide(sb) wide(s7) narrow(i) narrow(37) fill('1) fill;
        void wide(int v) : { got_q.push_back(v); };
        void narrow(bit [3:0] v) : { got_q.push_back(int'(v)); };
        void fill(bit [14:0] v = '1) : { got_q.push_back(int'(v)); };
      endsequence
      // verilog_format: on
      `checkd(got_q.size(), 6);
      `checkd(got_q[0], n);
      `checkd(got_q[1], n);
      `checkd(got_q[2], (n + 20) % 16);
      `checkd(got_q[3], 5);
      `checkh(got_q[4], 32'h7fff);
      `checkh(got_q[5], 32'h7fff);
    end
  end

  initial begin
    real r;
    int i;
    real rgot;
    int igot;
    string s;
    string sgot;
    e_t e;
    e_t egot;
    Cls c;
    Cls cgot;
    r = 2.75;
    i = 3;
    s = "ab";
    e = B;
    c = new;
    // verilog_format: off
    randsequence(main)
      main : to_int(r) to_real(i) to_str(s) to_enum(e) to_cls(c);
      void to_int(int v) : { igot = v; };
      void to_real(real v) : { rgot = v; };
      void to_str(string v) : { sgot = v; };
      void to_enum(e_t v) : { egot = v; };
      void to_cls(Cls v) : { cgot = v; };
    endsequence
    // verilog_format: on
    `checkd(igot, 3);
    `checkr(rgot, 3.0);
    `checkd(sgot == "ab", 1'b1);
    `checkd(egot, B);
    `checkd(cgot == c, 1'b1);
    // verilog_format: off
    randsequence(main)
      main : to_int(1.5) to_real(2) to_str("cd") to_enum(A) to_cls(null);
      void to_int(int v) : { igot = v; };
      void to_real(real v) : { rgot = v; };
      void to_str(string v) : { sgot = v; };
      void to_enum(e_t v) : { egot = v; };
      void to_cls(Cls v) : { cgot = v; };
    endsequence
    // verilog_format: on
    `checkd(igot, 2);
    `checkr(rgot, 2.0);
    `checkd(sgot == "cd", 1'b1);
    `checkd(egot, A);
    `checkd(cgot == null, 1'b1);
  end

  initial begin
    // An expression takes the formal's width, keeping the carry
    bit [6:0] a;
    bit [6:0] b;
    int got;
    a = 127;
    b = 1;
    // verilog_format: off
    randsequence(main)
      main : sum(a + b);
      void sum(bit [14:0] v) : { got = int'(v); };
    endsequence
    // verilog_format: on
    `checkd(got, 128);
  end

  initial begin
    // Named and skipped arguments
    byte signed sb;
    int a_got;
    int b_got;
    sb = -1;
    // verilog_format: off
    randsequence(main)
      main : named(.b(sb), .a(sb)) skipped(, sb);
      void named(int a, int b) : { a_got = a; b_got = b; };
      void skipped(int a = 7, int b = 0) : { a_got = a * 100; b_got = b; };
    endsequence
    // verilog_format: on
    `checkd(a_got, 700);
    `checkd(b_got, -1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
